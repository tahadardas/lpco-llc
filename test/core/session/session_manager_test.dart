import 'package:flutter_test/flutter_test.dart';
import 'package:lpco_llc/core/session/network_session_context.dart';
import 'package:lpco_llc/core/session/session_manager.dart';
import 'package:lpco_llc/features/auth/data/models/user_model.dart';

class FakeSessionStorage implements SessionStorage {
  String? token;
  String? userId;
  UserModel? user;
  Map<String, dynamic>? metadata;

  @override
  Future<void> saveToken(String token) async {
    this.token = token;
  }

  @override
  Future<String?> getToken() async => token;

  @override
  Future<void> saveUserId(String userId) async {
    this.userId = userId;
  }

  @override
  Future<void> saveUser(UserModel user) async {
    this.user = user;
  }

  @override
  Future<UserModel?> getUser() async => user;

  @override
  Future<void> clearAuth() async {
    token = null;
    userId = null;
    user = null;
  }

  @override
  Future<void> saveSessionMetadata(Map<String, dynamic> payload) async {
    metadata = payload;
  }

  @override
  Map<String, dynamic>? getSessionMetadata() => metadata;

  @override
  Future<void> clearSessionMetadata() async {
    metadata = null;
  }
}

UserModel _user({int id = 10, String name = 'taha'}) {
  return UserModel(
    id: id,
    username: name,
    email: '$name@example.com',
    firstName: 'Test',
    lastName: 'User',
    displayName: 'Test User',
    userNicename: name,
    group: 'default',
    currency: 'syp',
    currencySymbol: 'SYP',
    roles: const <String>['customer'],
  );
}

void main() {
  group('SessionManager', () {
    setUp(() {
      NetworkSessionContext.instance.clear();
    });

    test('never persists the JWT inside session metadata', () async {
      final storage = FakeSessionStorage();
      final manager = SessionManager(storage: storage);

      await manager.persistAuthenticatedSession(
        token: 'secret-jwt',
        user: _user(),
      );

      expect(storage.token, 'secret-jwt');
      expect(storage.metadata, isNot(contains('token')));
      expect(storage.metadata.toString(), isNot(contains('secret-jwt')));
    });

    test('migrates a legacy plaintext metadata token on restore', () async {
      final storage = FakeSessionStorage()
        ..token = 'secure-token'
        ..user = _user(id: 12)
        ..metadata = <String, dynamic>{
          'token': 'legacy-plaintext-token',
          'user_scope': 'user_12',
          'is_guest': false,
        };
      final manager = SessionManager(storage: storage);

      final restored = await manager.restore(online: false);

      expect(restored, isNotNull);
      expect(restored!.snapshot.token, 'secure-token');
      expect(storage.metadata, isNot(contains('token')));
    });

    test('never trusts a JWT supplied by plaintext metadata', () {
      final snapshot = SessionSnapshot.fromJson(<String, dynamic>{
        'token': 'plaintext-jwt',
        'user_scope': 'user_12',
        'is_guest': false,
      });

      expect(snapshot.token, isEmpty);
      expect(snapshot.userScope, 'user_12');
    });

    test('restores authenticated user from local data while offline', () async {
      final storage = FakeSessionStorage();
      final manager = SessionManager(storage: storage);
      final user = _user();

      await manager.persistAuthenticatedSession(token: 'token-1', user: user);

      final restored = await manager.restore(online: false);

      expect(restored, isNotNull);
      expect(restored!.user.id, equals(user.id));
      expect(restored.restoredFromLocal, isTrue);
    });

    test('refreshes user remotely when online validation is due', () async {
      final storage = FakeSessionStorage();
      final manager = SessionManager(storage: storage);
      final original = _user(id: 20, name: 'old');

      await manager.persistAuthenticatedSession(
        token: 'token-2',
        user: original,
      );
      storage.metadata = <String, dynamic>{
        ...storage.metadata!,
        'last_online_validated_at': DateTime.now()
            .toUtc()
            .subtract(const Duration(hours: 7))
            .toIso8601String(),
      };

      final restored = await manager.restore(
        online: true,
        refreshRemoteUser: (userId) async => _user(id: userId, name: 'fresh'),
      );

      expect(restored, isNotNull);
      expect(restored!.user.username, equals('fresh'));
      expect(restored.restoredFromLocal, isFalse);
    });

    test('returns null for authenticated user without token', () async {
      final storage = FakeSessionStorage();
      final manager = SessionManager(storage: storage);

      await storage.saveUser(_user(id: 30));
      await storage.saveSessionMetadata(<String, dynamic>{
        'token': '',
        'is_guest': false,
        'user_scope': 'user_30',
      });

      final restored = await manager.restore(online: false);

      expect(restored, isNull);
    });

    test(
      'network authorization failure preserves session and emits an event',
      () async {
        final storage = FakeSessionStorage();
        final manager = SessionManager(storage: storage);

        await manager.persistAuthenticatedSession(
          token: 'token-3',
          user: _user(id: 40),
        );
        final eventFuture = manager.expiredEvents.first;

        await manager.expireFromNetworkFailure(statusCode: 401);
        final event = await eventFuture;

        expect(event.statusCode, 401);
        expect(storage.token, 'token-3');
        expect(storage.user?.id, 40);
        expect(storage.metadata, isNotNull);
      },
    );
  });
}
