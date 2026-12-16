import 'dart:async';

class NetworkSessionSnapshot {
  final String token;
  final String userScope;
  final bool isGuest;
  final int generation;

  const NetworkSessionSnapshot({
    required this.token,
    required this.userScope,
    required this.isGuest,
    required this.generation,
  });

  String get requestScope => '$userScope:g$generation';
}

/// In-memory source of truth for the active network identity.
///
/// Durable credentials remain in secure storage. This object prevents every
/// request from reading secure storage and provides a monotonically increasing
/// generation used to reject responses from an older account/session.
class NetworkSessionContext {
  NetworkSessionContext._();

  static final NetworkSessionContext instance = NetworkSessionContext._();

  final StreamController<NetworkSessionSnapshot> _changes =
      StreamController<NetworkSessionSnapshot>.broadcast(sync: true);

  NetworkSessionSnapshot _snapshot = const NetworkSessionSnapshot(
    token: '',
    userScope: 'guest',
    isGuest: true,
    generation: 0,
  );
  String? _deviceToken;
  Future<String?>? _deviceTokenLoad;

  NetworkSessionSnapshot get snapshot => _snapshot;
  Stream<NetworkSessionSnapshot> get changes => _changes.stream;

  void activateAuthenticated({
    required String token,
    required String userScope,
  }) {
    final normalizedToken = token.trim();
    final normalizedScope = userScope.trim();
    if (normalizedToken.isEmpty ||
        normalizedScope.isEmpty ||
        normalizedScope == 'guest') {
      throw ArgumentError('Authenticated network session is incomplete.');
    }
    _transition(
      token: normalizedToken,
      userScope: normalizedScope,
      isGuest: false,
    );
  }

  void activateGuest() {
    _transition(token: '', userScope: 'guest', isGuest: true);
  }

  void clear() {
    _deviceToken = null;
    _deviceTokenLoad = null;
    _transition(
      token: '',
      userScope: 'guest',
      isGuest: true,
      forceGenerationChange: true,
    );
  }

  Future<String?> getDeviceToken(Future<String?> Function() loader) async {
    final cached = _deviceToken;
    if (cached != null) {
      return cached.isEmpty ? null : cached;
    }

    final pending = _deviceTokenLoad;
    if (pending != null) {
      return pending;
    }

    final load = loader()
        .then((value) {
          final normalized = (value ?? '').trim();
          _deviceToken = normalized.isEmpty ? null : normalized;
          return normalized.isEmpty ? null : normalized;
        })
        .whenComplete(() {
          _deviceTokenLoad = null;
        });
    _deviceTokenLoad = load;
    return load;
  }

  void updateDeviceToken(String? token) {
    _deviceToken = (token ?? '').trim();
    _deviceTokenLoad = null;
  }

  void _transition({
    required String token,
    required String userScope,
    required bool isGuest,
    bool forceGenerationChange = false,
  }) {
    final changed =
        forceGenerationChange ||
        _snapshot.token != token ||
        _snapshot.userScope != userScope ||
        _snapshot.isGuest != isGuest;
    if (!changed) {
      return;
    }
    _snapshot = NetworkSessionSnapshot(
      token: token,
      userScope: userScope,
      isGuest: isGuest,
      generation: _snapshot.generation + 1,
    );
    _changes.add(_snapshot);
  }
}
