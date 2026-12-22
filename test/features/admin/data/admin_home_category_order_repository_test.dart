import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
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
    if (options.path != '/dms/v1/admin/term-ordering' || options.method != 'POST') {
      return ResponseBody.fromString('{}', 404);
    }
    postedBody = Map<String, dynamic>.from(options.data as Map);
    return _jsonResponse(<String, dynamic>{
      'data': <String, dynamic>{
        'ordering': <String, dynamic>{postedBody!['scope'] as String: postedBody!['ids']},
      },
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

      expect(adapter.lastGetQuery, isNull);
      expect(adapter.postedBody, <String, dynamic>{
        'scope': 'categories',
        'ids': <int>[46, 497, 659],
      });
    },
  );

  test('home brand save preserves every unrelated ordering setting', () async {
    final adapter = _OrderingAdapter();
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test/wp-json'));
    dio.httpClientAdapter = adapter;
    final repository = AdminRepository(dio: dio);

    await repository.updateHomeBrandOrder(<int>[92, 91]);

    expect(adapter.lastGetQuery, isNull);
    expect(adapter.postedBody, <String, dynamic>{
      'scope': 'brands',
      'ids': <int>[92, 91],
    });
  });
}
