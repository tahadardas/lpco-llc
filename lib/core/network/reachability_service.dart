import 'dart:async';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:lpco_llc/core/config/app_config.dart';

enum ReachabilityStatus { unknown, offline, networkOnly, online }

class ReachabilitySnapshot {
  final ReachabilityStatus status;
  final bool hasNetworkInterface;
  final bool serverReachable;
  final DateTime checkedAt;

  const ReachabilitySnapshot({
    required this.status,
    required this.hasNetworkInterface,
    required this.serverReachable,
    required this.checkedAt,
  });

  bool get isOnline => status == ReachabilityStatus.online;
}

class ReachabilityService with WidgetsBindingObserver {
  static final ReachabilityService _instance = ReachabilityService._internal();
  factory ReachabilityService() => _instance;
  ReachabilityService._internal();

  final Connectivity _connectivity = Connectivity();
  final StreamController<ReachabilitySnapshot> _controller =
      StreamController<ReachabilitySnapshot>.broadcast();

  Dio? _probeDio;
  Timer? _periodicTimer;
  StreamSubscription<List<ConnectivityResult>>? _connectivitySubscription;
  Future<ReachabilitySnapshot>? _inFlightRefresh;
  bool _initialized = false;
  bool _isForeground = true;
  int _consecutiveFailures = 0;

  ReachabilitySnapshot _current = ReachabilitySnapshot(
    status: ReachabilityStatus.unknown,
    hasNetworkInterface: false,
    serverReachable: false,
    checkedAt: DateTime.fromMillisecondsSinceEpoch(0),
  );

  DateTime? _lastCheckTime;
  static const Duration _cacheTtl = Duration(seconds: 30);
  static const Duration _offlineProbeInterval = Duration(minutes: 1);
  static const Duration _onlineProbeInterval = Duration(minutes: 15);

  ReachabilitySnapshot get current => _current;
  Stream<ReachabilitySnapshot> get stream => _controller.stream;

  Future<void> initialize({Dio? probeDio}) async {
    if (_initialized) return;

    _probeDio = probeDio ?? _buildProbeDio();
    _initialized = true;
    WidgetsBinding.instance.addObserver(this);
    _connectivitySubscription = _connectivity.onConnectivityChanged.listen((
      results,
    ) {
      final hasInterface = !results.contains(ConnectivityResult.none);
      if (!hasInterface) {
        _updateStatus(ReachabilityStatus.offline, false, false);
      } else if (_isForeground) {
        unawaited(refresh(force: true));
      }
    });

    await refresh(force: true);
  }

  void _startTimer() {
    _periodicTimer?.cancel();
    if (!_initialized || !_isForeground) return;
    final interval = _nextProbeInterval();
    _periodicTimer = Timer(interval, () => refresh(force: true));
  }

  Duration _nextProbeInterval() {
    if (_current.status == ReachabilityStatus.online) {
      return _onlineProbeInterval;
    }
    if (_current.status == ReachabilityStatus.networkOnly) {
      final exponent = _consecutiveFailures.clamp(0, 4);
      return Duration(seconds: 15 * (1 << exponent));
    }
    return _offlineProbeInterval;
  }

  Future<ReachabilitySnapshot> refresh({bool force = false}) async {
    final now = DateTime.now();
    if (!force &&
        _lastCheckTime != null &&
        now.difference(_lastCheckTime!) < _cacheTtl) {
      return _current;
    }

    final pending = _inFlightRefresh;
    if (pending != null) return pending;

    final refreshFuture = _refreshInternal();
    _inFlightRefresh = refreshFuture;
    try {
      return await refreshFuture;
    } finally {
      if (identical(_inFlightRefresh, refreshFuture)) {
        _inFlightRefresh = null;
      }
    }
  }

  /// True only when mobile data is the sole connection.
  Future<bool> isOnMobileData() async {
    try {
      final results = await _connectivity.checkConnectivity();
      return results.contains(ConnectivityResult.mobile) &&
          !results.contains(ConnectivityResult.wifi) &&
          !results.contains(ConnectivityResult.ethernet);
    } catch (_) {
      return false;
    }
  }

  Future<ReachabilitySnapshot> _refreshInternal() async {
    final now = DateTime.now();
    _lastCheckTime = now;
    final results = await _connectivity.checkConnectivity();
    final hasInterface = !results.contains(ConnectivityResult.none);

    if (!hasInterface) {
      return _updateStatus(ReachabilityStatus.offline, false, false);
    }

    // Only probe if we really need to know the state
    final reachable = await _probeServerReachability();
    return _updateStatus(
      reachable ? ReachabilityStatus.online : ReachabilityStatus.networkOnly,
      true,
      reachable,
    );
  }

  ReachabilitySnapshot _updateStatus(
    ReachabilityStatus status,
    bool interface,
    bool reachable,
  ) {
    if (status == ReachabilityStatus.online) {
      _consecutiveFailures = 0;
    } else if (interface) {
      _consecutiveFailures++;
    }
    _current = ReachabilitySnapshot(
      status: status,
      hasNetworkInterface: interface,
      serverReachable: reachable,
      checkedAt: DateTime.now().toUtc(),
    );
    _controller.add(_current);
    _startTimer();
    return _current;
  }

  Dio _buildProbeDio() {
    return Dio(
      BaseOptions(
        baseUrl: AppConfig.wpApiBase,
        connectTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 10),
        sendTimeout: const Duration(seconds: 10),
        headers: const {'Accept': 'application/json'},
      ),
    );
  }

  Future<bool> _probeServerReachability() async {
    try {
      final response = await _probeDio?.get(
        '/dms/v2/health',
        options: Options(
          extra: const {'skipAuth': true},
          validateStatus: (status) => status != null,
        ),
      );
      final statusCode = response?.statusCode ?? 0;
      if (statusCode >= 200 && statusCode < 400) {
        final data = response?.data;
        return data is! Map || data['status'] == 'ok';
      }
      if (statusCode != 404 && statusCode != 405 && statusCode != 501) {
        return false;
      }

      // Older production installations may not expose V2 yet. Keep the
      // application usable while the WordPress plugin is rolled out.
      final fallback = await _probeDio?.get(
        '/dms/v1/catalog-version',
        options: Options(
          extra: const {'skipAuth': true},
          validateStatus: (status) => status != null,
        ),
      );
      final fallbackCode = fallback?.statusCode ?? 0;
      return fallbackCode >= 200 && fallbackCode < 400;
    } catch (_) {
      return false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _isForeground = state == AppLifecycleState.resumed;
    if (_isForeground) {
      unawaited(refresh(force: true));
    } else {
      _periodicTimer?.cancel();
    }
  }

  Future<void> dispose() async {
    WidgetsBinding.instance.removeObserver(this);
    await _connectivitySubscription?.cancel();
    _periodicTimer?.cancel();
    await _controller.close();
    _initialized = false;
  }
}
