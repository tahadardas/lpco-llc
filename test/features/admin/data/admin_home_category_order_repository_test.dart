import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lpco_llc/features/admin/data/models/admin_models.dart';
import 'package:lpco_llc/features/admin/data/repositories/admin_repository.dart';

class _OrderingAdapter implements HttpClientAdapter {
  Map<String, dynamic>? postedBody;
  Map<String, dynamic>? lastGetQuery;
  bool confirm = true;
  bool persist = true;
  List<int> categories = <int>[1, 2];
  List<int> brands = <int>[91, 92];

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream,
      Future<void>? cancelFuture) async {
    if (options.path == '/dms/v1/admin/term-ordering' && options.method == 'POST') {
      postedBody = Map<String, dynamic>.from(options.data as Map);
      final scope = postedBody!['scope'] as String;
      final ids = List<int>.from(postedBody!['ids'] as List);
      if (persist) {
        if (scope == 'categories') { categories = ids; } else { brands = ids; }
      }
      return _json(<String, dynamic>{'data': <String, dynamic>{
        'ordering': <String, dynamic>{
          scope: ids, 'concurrency_protocol': confirm ? 1 : 0, 'storage_revision': 'next'
        }
      }});
    }
    if (options.path == '/dms/v1/admin/ordering' && options.method == 'GET') {
      lastGetQuery = options.queryParameters;
      return _json(<String, dynamic>{'data': <String, dynamic>{
        'config': <String, dynamic>{'categories': categories, 'brands': brands,
          'concurrency_protocol': 1, 'storage_revision': 'next'},
        'available': <String, dynamic>{}
      }});
    }
    return ResponseBody.fromString('{}', 404);
  }

  ResponseBody _json(Map<String, dynamic> payload) => ResponseBody.fromString(
    jsonEncode(payload), 200, headers: <String, List<String>>{
      Headers.contentTypeHeader: <String>['application/json; charset=utf-8']
    },
  );

  @override
  void close({bool force = false}) {}
}

void main() {
  late _OrderingAdapter adapter;
  late AdminRepository repository;
  setUp(() {
    adapter = _OrderingAdapter();
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test/wp-json'));
    dio.httpClientAdapter = adapter;
    repository = AdminRepository(dio: dio);
  });

  test('category save sends revision and verifies a fresh scoped read', () async {
    await repository.updateHomeCategoryOrder(<int>[2, 1],
      storageRevision: 'old', supportsConcurrency: true);
    expect(adapter.postedBody, <String, dynamic>{
      'scope': 'categories', 'ids': <int>[2, 1], 'storage_revision': 'old'
    });
    expect(adapter.lastGetQuery, <String, dynamic>{'scope': 'categories'});
    expect(adapter.brands, <int>[91, 92]);
  });

  test('brand save leaves categories unchanged', () async {
    final config = AdminOrderingConfigModel.fromJson(<String, dynamic>{
      'config': <String, dynamic>{'storage_revision': 'old', 'concurrency_protocol': 1}
    });
    await repository.updateHomeBrandOrder(<int>[92, 91], currentConfig: config);
    expect(adapter.postedBody!['storage_revision'], 'old');
    expect(adapter.lastGetQuery, <String, dynamic>{'scope': 'brands'});
    expect(adapter.categories, <int>[1, 2]);
  });

  test('no safe revision means no write', () async {
    await expectLater(repository.updateHomeCategoryOrder(<int>[2, 1]),
      throwsFormatException);
    expect(adapter.postedBody, isNull);
  });

  test('unconfirmed write and failed readback are reported', () async {
    adapter.confirm = false;
    await expectLater(repository.updateHomeCategoryOrder(<int>[2, 1],
      storageRevision: 'old', supportsConcurrency: true), throwsFormatException);
    adapter.confirm = true;
    adapter.persist = false;
    adapter.categories = <int>[1, 2];
    await expectLater(repository.updateHomeCategoryOrder(<int>[2, 1],
      storageRevision: 'old', supportsConcurrency: true), throwsFormatException);
  });
}
