import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:lpco_llc/core/storage/storage_service.dart';

void main() {
  group('StorageService user scope matching', () {
    test('matches only the exact structural scope segment', () {
      expect(
        StorageService.userScopedKeyBelongsToScope(
          'p::user_12::987',
          'user_12',
        ),
        isTrue,
      );
      expect(
        StorageService.userScopedKeyBelongsToScope(
          'p::user_123::987',
          'user_12',
        ),
        isFalse,
      );
      expect(
        StorageService.userScopedKeyBelongsToScope(
          'p::user_1234::987',
          'user_12',
        ),
        isFalse,
      );
    });

    test('supports each scoped storage key shape', () {
      for (final key in <String>[
        'cart::user_12',
        'terms::user_12',
        'app_lock::user_12',
        'home_layout::user_12',
        'catalog::user_12',
        'catalog_changes::user_12',
        'p::user_12::42',
        'c::user_12::7',
        'b::user_12::brand-slug',
        'idx_p_all::user_12',
        'idx_p_feat::user_12',
        'idx_p_cat::user_12::7',
        'idx_p_brand::user_12::brand-slug',
        'idx_p_brand_order::user_12::brand-slug',
        'idx_c_all::user_12',
        'idx_b_all::user_12',
        'p_ids::user_12',
        'o_rec::user_12::order-key',
        'o_keys::user_12',
        'orders::user_12',
        'idx_s::user_12::42',
        'idx_s_all::user_12',
      ]) {
        expect(
          StorageService.userScopedKeyBelongsToScope(key, 'user_12'),
          isTrue,
          reason: key,
        );
      }
    });

    test('rejects unknown, guest, malformed, and misleading keys', () {
      for (final key in <Object?>[
        null,
        12,
        'user_12',
        'unknown::user_12',
        'p::user_123::user_12',
        'home_banners_list_user_12',
      ]) {
        expect(
          StorageService.userScopedKeyBelongsToScope(key, 'user_12'),
          isFalse,
          reason: '$key',
        );
      }
      expect(
        StorageService.userScopedKeyBelongsToScope('cart::guest', 'guest'),
        isFalse,
      );
    });
  });

  group('StorageService sync queue scope matching', () {
    test('matches an exact decoded user_scope value', () {
      final payload = jsonEncode(<String, dynamic>{
        'user_scope': 'user_12',
        'body': <String, dynamic>{'customer': 'user_123'},
      });

      expect(
        StorageService.syncQueuePayloadBelongsToScope(payload, 'user_12'),
        isTrue,
      );
      expect(
        StorageService.syncQueuePayloadBelongsToScope(payload, 'user_123'),
        isFalse,
      );
    });

    test('fails closed for malformed payloads containing the scope', () {
      expect(
        StorageService.syncQueuePayloadBelongsToScope(
          '{broken payload for user_12',
          'user_12',
        ),
        isFalse,
      );
    });
  });
}
