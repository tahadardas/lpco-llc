import 'package:flutter_test/flutter_test.dart';
import 'package:lpco_llc/core/storage/storage_service.dart';

void main() {
  group('StorageService session metadata sanitization', () {
    test('removes legacy authentication secrets case-insensitively', () {
      final sanitized =
          StorageService.sanitizeSessionMetadata(<String, dynamic>{
            'token': 'legacy-token',
            'JWT': 'legacy-jwt',
            'Authorization': 'Bearer legacy-token',
            'access_token': 'legacy-access-token',
            'refresh_token': 'legacy-refresh-token',
            'user_scope': 'user_12',
            'is_guest': false,
            'last_online_validated_at': '2026-12-16T00:00:00Z',
          });

      final normalizedKeys = sanitized.keys
          .map((key) => key.toLowerCase())
          .toSet();
      for (final secretKey in <String>{
        'token',
        'jwt',
        'authorization',
        'access_token',
        'refresh_token',
      }) {
        expect(normalizedKeys, isNot(contains(secretKey)), reason: secretKey);
      }
      expect(sanitized['user_scope'], 'user_12');
      expect(sanitized['is_guest'], isFalse);
      expect(sanitized['last_online_validated_at'], '2026-12-16T00:00:00Z');
    });

    test('does not mutate the source metadata map', () {
      final source = <String, dynamic>{
        'token': 'legacy-token',
        'user_scope': 'user_12',
      };

      final sanitized = StorageService.sanitizeSessionMetadata(source);

      expect(source['token'], 'legacy-token');
      expect(sanitized, isNot(contains('token')));
    });
  });
}
