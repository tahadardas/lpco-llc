import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lpco_llc/core/network/dio_client.dart';
import 'package:lpco_llc/core/session/network_session_context.dart';

void main() {
  group('DioClient authorization policy', () {
    const expiredSession = NetworkSessionSnapshot(
      token: 'expired-token',
      userScope: 'user_42',
      isGuest: false,
      generation: 7,
    );

    test(
      'preserves an explicitly approved fresh JWT during reauthentication',
      () {
        final request = RequestOptions(
          path: '/dms/v1/user/42',
          headers: <String, dynamic>{'Authorization': 'Bearer fresh-token'},
          extra: <String, dynamic>{
            'skipAuth': true,
            'allowExplicitAuthorization': true,
          },
        );

        final hasAuthorization = DioClient.applyAuthorizationPolicy(
          request,
          expiredSession,
        );

        expect(hasAuthorization, isTrue);
        expect(request.headers['Authorization'], 'Bearer fresh-token');
        expect(
          request.headers['Authorization'],
          isNot(contains('expired-token')),
        );
      },
    );

    test('removes authorization from ordinary public skipAuth requests', () {
      final request = RequestOptions(
        path: '/lpco-services/v1/pages',
        headers: <String, dynamic>{'Authorization': 'Bearer should-not-leak'},
        extra: <String, dynamic>{'skipAuth': true},
      );

      final hasAuthorization = DioClient.applyAuthorizationPolicy(
        request,
        expiredSession,
      );

      expect(hasAuthorization, isFalse);
      expect(request.headers, isNot(contains('Authorization')));
    });

    test('continues to inject the active session JWT for private requests', () {
      final request = RequestOptions(
        path: '/dms/v1/products-plus',
        headers: <String, dynamic>{
          'Authorization': 'Bearer unapproved-manual-token',
        },
      );

      final hasAuthorization = DioClient.applyAuthorizationPolicy(
        request,
        expiredSession,
      );

      expect(hasAuthorization, isTrue);
      expect(request.headers['Authorization'], 'Bearer expired-token');
    });

    test('injects the session JWT into customer-services requests', () {
      final request = RequestOptions(
        path: '/lpco-services/v1/pages',
        extra: <String, dynamic>{},
      );

      final hasAuthorization = DioClient.applyAuthorizationPolicy(
        request,
        expiredSession,
      );

      expect(hasAuthorization, isTrue);
      expect(request.headers['Authorization'], 'Bearer expired-token');
    });
  });
}
