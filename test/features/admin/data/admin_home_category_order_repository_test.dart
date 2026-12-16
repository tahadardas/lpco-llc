import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lpco_llc/features/admin/data/repositories/admin_repository.dart';

class _OrderingAdapter implements HttpClientAdapter {
  Map<String, dynamic>? postedBody;
  Map<String, dynamic>? lastGetQuery;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.path != '/dms/v1/admin/ordering') {
      return ResponseBody.fromString('{}', 404);
    }

    if (options.method == 'GET') {
      lastGetQuery = Map<String, dynamic>.from(options.queryParameters);
      return _jsonResponse(<String, dynamic>{
        'data': <String, dynamic>{
          'private_marker': 'TUKA-PRIVATE-CUSTOMER-DATA',
          'config': <String, dynamic>{
            'categories': <int>[1, 2, 3],
            'brands': <int>[91, 92],
            'hidden_categories': <int>[8],
            'hidden_brands': <int>[93],
            'featured_products': <int>[201, 202],
            'slider_products': <int>[301],
            'latest_products': <int>[401, 402],
            'latest_mode': 'manual',
          },
          'available': <String, dynamic>{},
        },
      });
    }

    postedBody = Map<String, dynamic>.from(options.data as Map);
    return _jsonResponse(<String, dynamic>{
      'data': <String, dynamic>{'ordering': postedBody},
    });
  }

  ResponseBody _jsonResponse(Map<String, dynamic> payload) {
    return ResponseBody.fromString(
      jsonEncode(payload),
      200,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>['application/json; charset=utf-8'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test(
    'home category save preserves every unrelated ordering setting',
    () async {
      final adapter = _OrderingAdapter();
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test/wp-json'));
      dio.httpClientAdapter = adapter;
      final repository = AdminRepository(dio: dio);

      await repository.updateHomeCategoryOrder(<int>[46, 497, 659]);

      expect(adapter.lastGetQuery, isEmpty);
      expect(adapter.postedBody?['categories'], <int>[46, 497, 659]);
      expect(adapter.postedBody?['brands'], <int>[91, 92]);
      expect(adapter.postedBody?['hidden_categories'], <int>[8]);
      expect(adapter.postedBody?['hidden_brands'], <int>[93]);
      expect(adapter.postedBody?['featured_products'], <int>[201, 202]);
      expect(adapter.postedBody?['slider_products'], <int>[301]);
      expect(adapter.postedBody?['latest_products'], <int>[401, 402]);
      expect(adapter.postedBody?['latest_mode'], 'manual');
    },
  );

  test('home brand save preserves every unrelated ordering setting', () async {
    final adapter = _OrderingAdapter();
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test/wp-json'));
    dio.httpClientAdapter = adapter;
    final repository = AdminRepository(dio: dio);

    await repository.updateHomeBrandOrder(<int>[92, 91]);

    expect(adapter.lastGetQuery, <String, dynamic>{'scope': 'brands'});
    expect(adapter.postedBody?['categories'], <int>[1, 2, 3]);
    expect(adapter.postedBody?['brands'], <int>[92, 91]);
    expect(adapter.postedBody?['hidden_categories'], <int>[8]);
    expect(adapter.postedBody?['hidden_brands'], <int>[93]);
    expect(adapter.postedBody?['featured_products'], <int>[201, 202]);
    expect(adapter.postedBody?['slider_products'], <int>[301]);
    expect(adapter.postedBody?['latest_products'], <int>[401, 402]);
    expect(adapter.postedBody?['latest_mode'], 'manual');
  });

  test('admin diagnostics never print response payload content', () async {
    final adapter = _OrderingAdapter();
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test/wp-json'));
    dio.httpClientAdapter = adapter;
    final repository = AdminRepository(dio: dio);
    final messages = <String>[];
    final originalDebugPrint = debugPrint;
    debugPrint = (String? message, {int? wrapWidth}) {
      if (message != null) messages.add(message);
    };
    addTearDown(() => debugPrint = originalDebugPrint);

    await repository.updateHomeCategoryOrder(<int>[46, 497, 659]);

    final log = messages.join('\n');
    expect(log, contains('payload=map'));
    expect(log, isNot(contains('TUKA-PRIVATE-CUSTOMER-DATA')));
    expect(log, isNot(contains('featured_products')));
  });
}
