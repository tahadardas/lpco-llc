import 'package:flutter_test/flutter_test.dart';
import 'package:lpco_llc/core/session/network_session_context.dart';

void main() {
  group('NetworkSessionContext', () {
    final context = NetworkSessionContext.instance;

    setUp(context.clear);

    test('increments generation when account identity changes', () {
      final initialGeneration = context.snapshot.generation;

      context.activateAuthenticated(token: 'token-a', userScope: 'user_10');
      final first = context.snapshot;
      context.activateAuthenticated(token: 'token-b', userScope: 'user_11');
      final second = context.snapshot;

      expect(first.generation, greaterThan(initialGeneration));
      expect(second.generation, greaterThan(first.generation));
      expect(first.requestScope, isNot(second.requestScope));
    });

    test('does not rotate generation for identical activation', () {
      context.activateAuthenticated(token: 'same-token', userScope: 'user_20');
      final generation = context.snapshot.generation;

      context.activateAuthenticated(token: 'same-token', userScope: 'user_20');

      expect(context.snapshot.generation, generation);
    });

    test('loads the device token once and caches it in memory', () async {
      var loads = 0;
      Future<String?> loader() async {
        loads++;
        return 'device-token';
      }

      expect(await context.getDeviceToken(loader), 'device-token');
      expect(await context.getDeviceToken(loader), 'device-token');
      expect(loads, 1);
    });

    test('clear removes credentials and rotates request scope', () {
      context.activateAuthenticated(token: 'token', userScope: 'user_30');
      final authenticatedScope = context.snapshot.requestScope;

      context.clear();

      expect(context.snapshot.token, isEmpty);
      expect(context.snapshot.isGuest, isTrue);
      expect(context.snapshot.requestScope, isNot(authenticatedScope));
    });
  });
}
