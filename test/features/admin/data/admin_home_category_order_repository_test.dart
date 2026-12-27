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
  bool legacy = false;
  int? denial;
  final reads = <String>[];
  List<int> categories = <int>[1, 2];
  List<int> brands = <int>[91, 92];

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream,
      Future<void>? cancelFuture) async {
    const root = '/dms/v1/admin';
    if (options.method == 'GET') reads.add(options.path);
    if (options.path == root) {
      return _json({'routes': {
        '$root/ordering': {},
        '$root/brand-category-layout': {},
        if (!legacy) '$root/term-ordering': {},
      }});
    }
    if (denial != null) return ResponseBody.fromString('{}', denial!);
    if (options.path == '/dms/v1/brands') {
      return _json({'data': [{'id': 92}, {'id': 91}]});
    }
    if (options.path == '$root/brand-category-layout') {
      return _json({'data': {
        'config': {'storage_revision': 'not-valid', 'concurrency_protocol': 1},
        'available': {'brands': [{'id': 91, 'name': 'Demo'}, {'id': 92, 'name': 'Two'}]},
      }});
    }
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
        'available': <String, dynamic>{'brands': <dynamic>[]}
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

  test('legacy server reads protected terms only and never grants writes', () async {
    adapter.legacy = true;
    final config = await repository.fetchBrandOrderingConfig();
    expect(config.availableBrands.first.id, 91);
    expect(config.supportsConcurrency, isFalse);
    expect(config.brands, [92, 91]);
    expect(adapter.reads, ['/dms/v1/admin', '/dms/v1/admin/brand-category-layout', '/dms/v1/brands']);
    await expectLater(repository.updateHomeBrandOrder([91], currentConfig: config),
        throwsFormatException);
    expect(adapter.postedBody, isNull);
    adapter.legacy = false;
    final fresh = await repository.fetchBrandOrderingConfig();
    expect(fresh.supportsConcurrency, isTrue);
    expect(adapter.lastGetQuery!['scope'], 'brands');
  });

  for (final status in [401, 403]) {
    test('HTTP $status blocks ordering without a fallback write', () async {
      adapter.denial = status;
      await expectLater(repository.fetchBrandOrderingConfig(),
        throwsA(isA<BrandOrderingFailure>().having(
          (e) => e.message, 'message', contains('$status'))));
      expect(adapter.postedBody, isNull);
    });
  }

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
