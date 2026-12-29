import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dio_cache_interceptor/dio_cache_interceptor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lpco_llc/core/config/app_config.dart';
import 'package:lpco_llc/core/network/dio_client.dart';
import 'package:lpco_llc/core/session/network_session_context.dart';
import 'package:lpco_llc/core/session/session_manager.dart';
import 'package:lpco_llc/features/auth/data/models/user_model.dart';
import 'package:lpco_llc/features/auth/data/repositories/auth_repository.dart';
import 'package:lpco_llc/features/products/data/repositories/product_repository.dart';

class _FakeDioClient implements DioClient {
  @override
  late Dio dio;

  @override
  late CacheOptions cacheOptions;

  _FakeDioClient(this.dio);

  @override
  Options buildOptions({
    bool skipAuth = false,
    bool skipDeviceToken = false,
    bool includeDeviceToken = false,
    CachePolicy? cachePolicy,
    Duration? maxStale,
    Map<String, dynamic>? extra,
  }) {
    return Options(
      extra: <String, dynamic>{
        if (skipAuth) 'skipAuth': true,
        if (skipDeviceToken) 'skipDeviceToken': true,
        if (includeDeviceToken) 'includeDeviceToken': true,
        ...?extra,
      },
    );
  }

  @override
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

  @override
  Future<void> clearHttpCache() async {}

  @override
  Future<void> init() async {}
}

class _FakeSessionStorage implements SessionStorage {
  String? token;
  String? userId;
  UserModel? user;
  Map<String, dynamic>? metadata;

  @override
  Future<void> clearAuth() async {
    token = null;
    userId = null;
    user = null;
  }

  @override
  Future<void> clearSessionMetadata() async {
    metadata = null;
  }

  @override
  Future<String?> getToken() async => token;

  @override
  Future<UserModel?> getUser() async => user;

  @override
  Map<String, dynamic>? getSessionMetadata() => metadata;

  @override
  Future<void> saveSessionMetadata(Map<String, dynamic> payload) async {
    metadata = Map<String, dynamic>.from(payload);
  }

  @override
  Future<void> saveToken(String token) async {
    this.token = token;
  }

  @override
  Future<void> saveUser(UserModel user) async {
    this.user = user;
  }

  @override
  Future<void> saveUserId(String userId) async {
    this.userId = userId;
  }
}

class _LoginAdapter implements HttpClientAdapter {
  final bool rejectProfile;
  bool tokenTimeout = false;
  int? tokenFailure;
  final List<RequestOptions> requests = <RequestOptions>[];

  _LoginAdapter({this.rejectProfile = false});

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final path = options.uri.path;

    if (path.endsWith('/jwt-auth/v1/token')) {
      if (tokenTimeout) {
        throw DioException.connectionTimeout(
          timeout: const Duration(seconds: 20),
          requestOptions: options,
        );
      }
      if (tokenFailure != null) {
        return ResponseBody.fromString('sensitive response', tokenFailure!);
      }
      return _jsonResponse(<String, dynamic>{
        'token': 'fresh-token',
        'user_id': 42,
      });
    }

    if (path.endsWith('/dms/v1/user/42')) {
      if (rejectProfile) {
        return _jsonResponse(<String, dynamic>{
          'code': 'jwt_auth_invalid_token',
          'message': 'Expired token',
          'data': <String, dynamic>{'status': 401},
        }, statusCode: 401);
      }

      return _jsonResponse(<String, dynamic>{
        'id': 42,
        'username': 'saved-account',
        'email': 'saved@example.test',
        'display_name': 'Saved Account',
        'roles': <String>['customer'],
        'meta': <String, dynamic>{
          'account_company_name': 'Saved Library',
          'dms_account_status': 'active',
          'dms_user_currency': 'syp',
        },
      });
    }

    return _jsonResponse(<String, dynamic>{
      'code': 'not_found',
      'message': 'Unexpected test endpoint',
    }, statusCode: 404);
  }

  ResponseBody _jsonResponse(
    Map<String, dynamic> payload, {
    int statusCode = 200,
  }) {
    return ResponseBody.fromString(
      jsonEncode(payload),
      statusCode,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>['application/json; charset=utf-8'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

UserModel _savedUser() {
  return UserModel(
    id: 42,
    username: 'saved-account',
    email: 'saved@example.test',
    firstName: 'Saved',
    lastName: 'User',
    displayName: 'Saved Account',
    userNicename: 'saved-account',
    group: 'default',
    currency: 'syp',
    currencySymbol: 'ل.س',
    status: 'active',
    companyName: 'Saved Library',
    phone: '',
    address: '',
    city: '',
    roles: <String>['customer'],
    isGuest: false,
  );
}

({
  AuthRepository repository,
  _FakeSessionStorage storage,
  _LoginAdapter adapter,
})
_buildHarness({bool rejectProfile = false}) {
  final storage = _FakeSessionStorage()
    ..token = 'expired-token'
    ..userId = '42'
    ..user = _savedUser()
    ..metadata = <String, dynamic>{'user_scope': 'user_42', 'is_guest': false};
  final sessionManager = SessionManager(storage: storage);
  final adapter = _LoginAdapter(rejectProfile: rejectProfile);
  final dio = Dio(BaseOptions(baseUrl: AppConfig.wpApiBase));
  dio.httpClientAdapter = adapter;
  final client = _FakeDioClient(dio);

  const expiredSession = NetworkSessionSnapshot(
    token: 'expired-token',
    userScope: 'user_42',
    isGuest: false,
    generation: 3,
  );
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) {
        DioClient.applyAuthorizationPolicy(options, expiredSession);
        handler.next(options);
      },
    ),
  );

  final repository = AuthRepository(
    client: client,
    dio: dio,
    sessionManager: sessionManager,
    productRepository: ProductRepository(dioClient: client),
  );
  return (repository: repository, storage: storage, adapter: adapter);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'token timeout identifies login and does not retry credentials',
    () async {
      final h = _buildHarness();
      h.adapter.tokenTimeout = true;
      await expectLater(
        h.repository.login('saved-account', 'password'),
        throwsA(
          predicate(
            (e) => e.toString().contains('مهلة الاتصال أثناء تسجيل الدخول'),
          ),
        ),
      );
      expect(h.adapter.requests, hasLength(1));
      expect(h.storage.token, 'expired-token');
    },
  );

  test('login failure shows status without response body', () async {
    final h = _buildHarness();
    h.adapter.tokenFailure = 502;
    await expectLater(
      h.repository.login('saved-account', 'password'),
      throwsA(
        predicate(
          (e) =>
              e.toString().contains('502') &&
              !e.toString().contains('sensitive response'),
        ),
      ),
    );
  });

  tearDown(() {
    NetworkSessionContext.instance.clear();
  });

  test(
    'expired saved session can authenticate with and persist a fresh JWT',
    () async {
      final harness = _buildHarness();

      final user = await harness.repository.login('saved-account', 'password');

      expect(user.id, 42);
      expect(user.companyName, 'Saved Library');
      expect(harness.storage.token, 'fresh-token');
      expect(harness.storage.user?.id, 42);
      expect(harness.storage.userId, '42');
      expect(NetworkSessionContext.instance.snapshot.token, 'fresh-token');

      final tokenRequest = harness.adapter.requests.firstWhere(
        (request) => request.uri.path.endsWith('/jwt-auth/v1/token'),
      );
      expect(tokenRequest.headers, isNot(contains('Authorization')));

      final profileRequest = harness.adapter.requests.firstWhere(
        (request) => request.uri.path.endsWith('/dms/v1/user/42'),
      );
      expect(profileRequest.headers['Authorization'], 'Bearer fresh-token');
      expect(
        profileRequest.headers['Authorization'],
        isNot(contains('expired-token')),
      );
    },
  );

  test(
    'failed profile validation keeps the saved account and old session data',
    () async {
      final harness = _buildHarness(rejectProfile: true);

      await expectLater(
        harness.repository.login('saved-account', 'password'),
        throwsA(
          predicate(
            (e) =>
                e.toString().contains('تحميل بيانات الحساب') &&
                e.toString().contains('401'),
          ),
        ),
      );

      expect(harness.storage.token, 'expired-token');
      expect(harness.storage.user?.id, 42);
      expect(harness.storage.userId, '42');
      expect(harness.storage.metadata, isNotNull);
    },
  );

  test(
    'logout clears auth and a following login stores a fresh session',
    () async {
      final harness = _buildHarness();

      await harness.repository.login('saved-account', 'password');
      await harness.repository.logout();

      expect(harness.storage.token, isNull);
      expect(harness.storage.user, isNull);
      expect(harness.storage.userId, isNull);
      expect(harness.storage.metadata, isNull);

      final user = await harness.repository.login('saved-account', 'password');
      expect(user.id, 42);
      expect(harness.storage.token, 'fresh-token');
      expect(harness.storage.user?.id, 42);
    },
  );
}
