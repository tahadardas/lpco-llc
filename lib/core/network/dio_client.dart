import 'dart:async';

import 'package:dio/dio.dart';
import 'package:dio_cache_interceptor/dio_cache_interceptor.dart';
import 'package:dio_cache_interceptor_hive_store/dio_cache_interceptor_hive_store.dart';
import 'package:path_provider/path_provider.dart';
import 'package:flutter/foundation.dart';

import 'package:lpco_llc/core/config/app_config.dart';
import 'package:lpco_llc/core/network/api_contract.dart';
import 'package:lpco_llc/core/session/network_session_context.dart';
import 'package:lpco_llc/core/storage/storage_service.dart';

class DioClient {
  static final DioClient _instance = DioClient._internal();
  factory DioClient() => _instance;
  static const List<Duration> _retryDelays = <Duration>[
    Duration(seconds: 1),
    Duration(seconds: 2),
  ];

  late Dio dio;
  late CacheOptions cacheOptions;
  final StorageService _storageService = StorageService();
  final NetworkSessionContext _sessionContext = NetworkSessionContext.instance;
  CancelToken _sessionCancelToken = CancelToken();
  bool _initialized = false;

  // In-flight request tracking for deduplication
  final Map<String, Completer<Response<dynamic>>> _inFlightRequests = {};

  DioClient._internal();

  /// Call this when the app initializes
  Future<void> init() async {
    if (_initialized) return;

    final storedToken = (await _storageService.getToken() ?? '').trim();
    final storedUser = await _storageService.getUser();
    if (storedToken.isNotEmpty && storedUser != null && !storedUser.isGuest) {
      final userId = storedUser.id;
      final scope = userId != null && userId > 0
          ? 'user_$userId'
          : 'user_${storedUser.username.trim()}';
      _sessionContext.activateAuthenticated(
        token: storedToken,
        userScope: scope,
      );
    } else {
      _sessionContext.activateGuest();
    }

    String? path;
    if (!kIsWeb) {
      // Use ApplicationSupportDirectory instead of TemporaryDirectory for persistent cache
      final dir = await getApplicationSupportDirectory();
      path = dir.path;
    }
    final cacheStore = HiveCacheStore(path, hiveBoxName: 'lpco_api_cache_v2');

    cacheOptions = CacheOptions(
      store: cacheStore,
      policy: CachePolicy.refreshForceCache,
      hitCacheOnErrorExcept: [401, 403],
      maxStale: const Duration(
        hours: 12,
      ), // Increased from 2h to 12h for better offline resilience
      priority: CachePriority.normal,
      cipher: null,
      keyBuilder: (request) {
        final scope = request.extra['session_scope']?.toString() ?? 'public';
        return '$scope:${CacheOptions.defaultCacheKeyBuilder(request)}';
      },
      allowPostMethod: false,
    );

    dio = Dio(
      BaseOptions(
        baseUrl: AppConfig.wpApiBase,
        connectTimeout: const Duration(seconds: 20),
        receiveTimeout: const Duration(seconds: 30),
        sendTimeout: const Duration(seconds: 30),
        headers: {'Accept': 'application/json', if (!kIsWeb) 'User-Agent': _appUserAgent()},
      ),
    );

    _sessionContext.changes.listen(_handleSessionChanged);

    // 0. Session interceptor. It must run before deduplication and cache so
    // both layers receive the authenticated scope.
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          final session = _sessionContext.snapshot;
          final skipAuth = options.extra['skipAuth'] == true;
          options.extra['session_generation'] = session.generation;
          options.extra['session_scope'] = skipAuth
              ? 'public'
              : session.requestScope;
          options.cancelToken ??= _sessionCancelToken;

          final hasAuthorization = applyAuthorizationPolicy(options, session);
          if (hasAuthorization) {
            _disablePrivateDiskCache(options);
          }

          final skipDeviceToken = options.extra['skipDeviceToken'] == true;
          final includeDeviceToken =
              options.extra['includeDeviceToken'] == true;
          if (!skipDeviceToken && includeDeviceToken) {
            final deviceToken = await _sessionContext.getDeviceToken(
              _storageService.getDeviceToken,
            );
            if (deviceToken != null && deviceToken.isNotEmpty) {
              options.headers['X-Device-Token'] = deviceToken;
            }
          }
          handler.next(options);
        },
        onResponse: (response, handler) {
          if (!_belongsToActiveSession(response.requestOptions)) {
            return handler.reject(_staleSessionError(response.requestOptions));
          }
          handler.next(response);
        },
        onError: (error, handler) {
          if (!_belongsToActiveSession(error.requestOptions)) {
            return handler.reject(_staleSessionError(error.requestOptions));
          }
          handler.next(error);
        },
      ),
    );

    // 1. Logging Interceptor.
    if (kDebugMode) {
      dio.interceptors.add(
        LogInterceptor(
          requestHeader: false,
          requestBody: false,
          responseHeader: true,
          responseBody: false,
          error: true,
        ),
      );
    }

    // 2. In-flight deduplication interceptor.
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          if (options.method != 'GET') return handler.next(options);

          final key = _inFlightKey(options);
          options.extra['inflight_key'] = key;
          final existing = _inFlightRequests[key];
          if (existing != null) {
            try {
              final response = await existing.future;
              final replayed = Response<dynamic>(
                requestOptions: options,
                data: response.data,
                headers: response.headers,
                isRedirect: response.isRedirect,
                redirects: response.redirects,
                statusCode: response.statusCode,
                statusMessage: response.statusMessage,
                extra: response.extra,
              );
              return handler.resolve(replayed);
            } catch (e) {
              if (!_belongsToActiveSession(options)) {
                return handler.reject(_staleSessionError(options));
              }
              // If the original request failed, let this one proceed as a new attempt.
              _inFlightRequests.remove(key);
            }
          }

          options.extra['inflight_owner'] = true;
          final completer = Completer<Response<dynamic>>();
          // A request may have no duplicate waiter. Observe the tracking
          // future so completing it with an error never escapes as an
          // unhandled asynchronous exception; duplicate callers still await
          // the same future and receive the original failure normally.
          unawaited(
            completer.future.then<void>(
              (_) {},
              onError: (Object _, StackTrace _) {},
            ),
          );
          _inFlightRequests[key] = completer;
          handler.next(options);
        },
        onResponse: (response, handler) {
          if (_isUnexpectedNonJsonApiResponse(response)) {
            final apiError = DioException(
              requestOptions: response.requestOptions,
              response: response,
              type: DioExceptionType.badResponse,
              message: ApiContract.extractErrorMessage(
                response.data,
                statusCode: response.statusCode,
              ),
            );
            _rejectInFlight(response.requestOptions, apiError);
            return handler.reject(apiError);
          }
          _resolveInFlightResponse(response.requestOptions, response);
          handler.next(response);
        },
        onError: (err, handler) {
          _rejectInFlight(err.requestOptions, err);
          handler.next(err);
        },
      ),
    );

    // 3. Cache interceptor.
    dio.interceptors.add(DioCacheInterceptor(options: cacheOptions));

    // 4. Retry interceptor. Authentication was already attached from memory.
    dio.interceptors.add(
      InterceptorsWrapper(
        onError: (error, handler) async {
          if (!_shouldRetry(error)) {
            return handler.next(error);
          }

          final attempt =
              (error.requestOptions.extra['retry_attempt'] as int? ?? 0) + 1;
          if (attempt > _retryDelays.length) {
            return handler.next(error);
          }

          final delay = _retryDelays[attempt - 1];
          await Future<void>.delayed(delay);

          if (!_belongsToActiveSession(error.requestOptions)) {
            return handler.next(_staleSessionError(error.requestOptions));
          }

          error.requestOptions.extra['retry_attempt'] = attempt;

          try {
            final response = await dio.fetch<dynamic>(error.requestOptions);
            handler.resolve(response);
          } on DioException catch (retryError) {
            handler.next(retryError);
          }
        },
      ),
    );
    _initialized = true;
  }

  String _inFlightKey(RequestOptions options) {
    final scope = options.extra['session_scope']?.toString() ?? 'public';
    return inFlightKeyFor(scope, options.method, options.uri);
  }

  /// `_t` only defeats HTTP caches: two refreshes running at the same moment
  /// ask the server the same question, so they share one request.
  @visibleForTesting
  static String inFlightKeyFor(String scope, String method, Uri uri) {
    final query = Map<String, List<String>>.of(uri.queryParametersAll)
      ..remove('_t');
    final target = query.length == uri.queryParametersAll.length
        ? uri
        : uri.replace(queryParameters: query);
    return '$scope:$method:$target';
  }

  void _resolveInFlightResponse(
    RequestOptions request,
    Response<dynamic> response,
  ) {
    if (request.extra['inflight_owner'] != true) {
      return;
    }

    final key =
        request.extra['inflight_key']?.toString() ?? _inFlightKey(request);
    final completer = _inFlightRequests.remove(key);
    if (completer != null && !completer.isCompleted) {
      completer.complete(response);
    }
  }

  void _rejectInFlight(RequestOptions request, DioException error) {
    if (request.extra['inflight_owner'] != true) {
      return;
    }

    final key =
        request.extra['inflight_key']?.toString() ?? _inFlightKey(request);
    final completer = _inFlightRequests.remove(key);
    if (completer != null && !completer.isCompleted) {
      completer.completeError(error);
    }
  }

  Options buildOptions({
    bool skipAuth = false,
    bool skipDeviceToken = false,
    bool includeDeviceToken = false,
    CachePolicy? cachePolicy,
    Duration? maxStale,
    Map<String, dynamic>? extra,
  }) {
    final resolved = cacheOptions.copyWith(
      policy: cachePolicy ?? cacheOptions.policy,
      maxStale: Nullable<Duration>(maxStale ?? cacheOptions.maxStale),
    );
    final options = resolved.toOptions();
    return options.copyWith(
      extra: <String, dynamic>{
        ...(options.extra ?? const <String, dynamic>{}),
        if (skipAuth) 'skipAuth': true,
        if (skipDeviceToken) 'skipDeviceToken': true,
        if (includeDeviceToken) 'includeDeviceToken': true,
        ...?extra,
      },
    );
  }

  bool _isUnexpectedNonJsonApiResponse(Response<dynamic> response) {
    final status = response.statusCode ?? 0;
    if (status == 204 || status == 304) {
      return false;
    }

    final request = response.requestOptions;
    if (!_isApiRequest(request)) {
      return false;
    }

    final data = response.data;
    if (data == null || data is Map || data is List) {
      return false;
    }

    if (data is String) {
      final text = data.trim();
      if (text.isEmpty) {
        return false;
      }
      if (text.startsWith('{') || text.startsWith('[')) {
        return false;
      }
      final contentType =
          (response.headers.value(Headers.contentTypeHeader) ?? '')
              .toLowerCase();
      final isJsonContentType =
          contentType.contains('application/json') ||
          contentType.contains('application/problem+json') ||
          contentType.contains('application/vnd.api+json');
      if (isJsonContentType) {
        return false;
      }
      return true;
    }

    return false;
  }

  bool _isApiRequest(RequestOptions request) {
    final path = request.path.toLowerCase();
    final uriPath = request.uri.path.toLowerCase();
    return path.contains('/wp-json/') ||
        path.startsWith('/dms/') ||
        path.contains('/jwt-auth/') ||
        uriPath.contains('/wp-json/') ||
        uriPath.contains('/dms/') ||
        uriPath.contains('/jwt-auth/');
  }

  bool _shouldRetry(DioException error) {
    if (error.type == DioExceptionType.cancel ||
        error.requestOptions.extra['manualRetryOnly'] == true) {
      return false;
    }

    final method = error.requestOptions.method.toUpperCase();
    final safeMethod = method == 'GET' || method == 'HEAD';
    final explicitlyIdempotent =
        error.requestOptions.extra['allowIdempotentRetry'] == true &&
        (error.requestOptions.headers['X-Idempotency-Key']
                ?.toString()
                .trim()
                .isNotEmpty ??
            false);
    if (!safeMethod && !explicitlyIdempotent) {
      return false;
    }

    final statusCode = error.response?.statusCode ?? 0;
    if (statusCode >= 400 && statusCode < 500) {
      return statusCode == 408 || statusCode == 429;
    }

    return switch (error.type) {
      DioExceptionType.connectionTimeout => true,
      DioExceptionType.receiveTimeout => true,
      DioExceptionType.sendTimeout => true,
      DioExceptionType.unknown => error.error != null,
      _ => statusCode >= 500,
    };
  }

  Future<void> clearHttpCache() async {
    try {
      final store = cacheOptions.store;
      if (store != null) {
        await store.clean(
          priorityOrBelow: CachePriority.high,
          staleOnly: false,
        );
      }
      if (kDebugMode) {
        debugPrint('[DIO_CLIENT] HTTP cache cleared');
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[DIO_CLIENT] Failed to clear HTTP cache: $e');
      }
    }
  }

  void _handleSessionChanged(NetworkSessionSnapshot snapshot) {
    if (!_sessionCancelToken.isCancelled) {
      _sessionCancelToken.cancel('LPCO session changed');
    }
    _sessionCancelToken = CancelToken();
    final error = DioException(
      requestOptions: RequestOptions(path: ''),
      type: DioExceptionType.cancel,
      message: 'LPCO session changed',
    );
    for (final completer in _inFlightRequests.values) {
      if (!completer.isCompleted) {
        completer.completeError(error);
      }
    }
    _inFlightRequests.clear();
    unawaited(clearHttpCache());
  }

  bool _belongsToActiveSession(RequestOptions options) {
    final requestGeneration = options.extra['session_generation'] as int?;
    return requestGeneration == null ||
        requestGeneration == _sessionContext.snapshot.generation;
  }

  @visibleForTesting
  static bool applyAuthorizationPolicy(
    RequestOptions options,
    NetworkSessionSnapshot session,
  ) {
    final skipAuth = options.extra['skipAuth'] == true;
    final allowExplicitAuthorization =
        skipAuth && options.extra['allowExplicitAuthorization'] == true;

    if (!skipAuth && session.token.isNotEmpty) {
      options.headers['Authorization'] = 'Bearer ${session.token}';
    } else if (!allowExplicitAuthorization) {
      options.headers.remove('Authorization');
    }

    return (options.headers['Authorization']?.toString().trim().isNotEmpty ??
        false);
  }

  DioException _staleSessionError(RequestOptions options) {
    return DioException(
      requestOptions: options,
      type: DioExceptionType.cancel,
      message: 'Response discarded because the LPCO session changed.',
    );
  }

  void _disablePrivateDiskCache(RequestOptions options) {
    final requestCache = CacheOptions.fromExtra(options) ?? cacheOptions;
    options.extra.addAll(
      requestCache.copyWith(policy: CachePolicy.noCache).toExtra(),
    );
  }

  String _appUserAgent() {
    final platform = kIsWeb ? 'Web' : defaultTargetPlatform.name;
    return 'LPCO-LLC/Flutter ($platform)';
  }

  Options buildNoCacheOptions({
    bool skipAuth = false,
    bool skipDeviceToken = false,
    bool includeDeviceToken = false,
    Map<String, dynamic>? extra,
  }) {
    return buildOptions(
      skipAuth: skipAuth,
      skipDeviceToken: skipDeviceToken,
      includeDeviceToken: includeDeviceToken,
      cachePolicy: CachePolicy.noCache,
      extra: extra,
    );
  }
}
