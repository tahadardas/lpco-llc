/// Several parts of the app register the device while it starts. The server
/// only needs to hear each distinct registration once.
class DeviceRegistrationGuard {
  DeviceRegistrationGuard();

  static final DeviceRegistrationGuard instance = DeviceRegistrationGuard();

  String? _registered;
  String? _sendingSignature;
  Future<void>? _sending;

  static String signature(Map<String, dynamic> payload) =>
      '${payload['token']}|${payload['user_id'] ?? ''}|${payload['is_guest']}';

  /// Runs [send] unless the same registration already succeeded or is running.
  /// A failed send is not remembered. Errors reach every waiting caller.
  Future<void> run(
    String signature,
    Future<Object?> Function() send, {
    bool force = false,
  }) {
    final sending = _sending;
    if (sending != null && _sendingSignature == signature) return sending;
    if (!force && _registered == signature) return Future<void>.value();

    late final Future<void> attempt;
    attempt = () async {
      try {
        await send();
        _registered = signature;
      } finally {
        if (identical(_sending, attempt)) {
          _sending = null;
          _sendingSignature = null;
        }
      }
    }();
    _sending = attempt;
    _sendingSignature = signature;
    return attempt;
  }
}
