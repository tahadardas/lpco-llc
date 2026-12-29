import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:lpco_llc/features/products/data/models/brand_model.dart';
import 'package:lpco_llc/features/products/data/models/category_model.dart';
import 'package:lpco_llc/features/products/data/models/home_banner_model.dart';
import 'package:lpco_llc/features/products/data/models/product_model.dart';
import 'package:lpco_llc/features/products/data/repositories/product_repository.dart';
import 'package:lpco_llc/features/products/presentation/cubit/product_cubit.dart';

class _LocalFirstRepository extends ProductRepository {
  final ProductModel localProduct = _product(1, 'Local product');
  final ProductModel remoteProduct = _product(2, 'Remote product');
  final Completer<bool> revision = Completer<bool>();
  final List<Completer<CatalogProductsPage>> pageRequests =
      <Completer<CatalogProductsPage>>[];
  HomeLayoutConfig cachedHomeLayout = const HomeLayoutConfig(
    latestMode: 'manual',
  );
  HomeLayoutConfig remoteHomeLayout = const HomeLayoutConfig(
    latestMode: 'manual',
  );
  Completer<HomeLayoutConfig>? controlledHomeLayout;
  List<ProductModel> cachedProductsByIds = <ProductModel>[];
  bool controlIdRequests = false;
  bool failIdRequests = false;
  final List<bool> pageBypassHttpCache = <bool>[];
  final List<bool> idBypassHttpCache = <bool>[];
  final Map<int, Completer<List<ProductModel>>> idRequests =
      <int, Completer<List<ProductModel>>>{};

  @override
  Future<List<ProductModel>> getCachedProducts({
    int page = 1,
    int perPage = 12,
    int? categoryId,
    String? search,
    String? brandSlug,
    String stock = 'all',
    String? sortBy,
    bool guest = false,
  }) async => <ProductModel>[localProduct];

  @override
  Future<List<CategoryModel>> getCachedCategories({bool guest = false}) async =>
      <CategoryModel>[];

  @override
  Future<List<BrandModel>> getCachedBrands({bool guest = false}) async =>
      <BrandModel>[];

  @override
  Future<List<HomeBannerSlideData>> getCachedHomeBannersData({
    bool guest = true,
  }) async => <HomeBannerSlideData>[];

  @override
  Future<HomeLayoutConfig> getCachedHomeLayoutConfig({
    bool guest = true,
  }) async => cachedHomeLayout;

  @override
  Future<List<ProductModel>> getCachedProductsByIds(
    List<int> ids, {
    bool guest = false,
  }) async {
    final byId = <int, ProductModel>{
      for (final product in cachedProductsByIds) product.id: product,
    };
    return ids
        .map((id) => byId[id])
        .whereType<ProductModel>()
        .toList(growable: false);
  }

  @override
  Future<bool> syncCatalogRevision({bool guest = false}) => revision.future;

  @override
  Future<bool> refreshHomeBootstrap({
    bool guest = true,
    bool forceRefresh = false,
  }) async => false;

  @override
  Future<CatalogProductsPage> getProductsPage({
    int page = 1,
    int perPage = 12,
    int? categoryId,
    String? search,
    String? brandSlug,
    String stock = 'all',
    String? orderBy,
    String? order,
    bool guest = false,
    bool forceRefresh = false,
    bool bypassHttpCache = false,
  }) {
    pageBypassHttpCache.add(bypassHttpCache);
    final completer = Completer<CatalogProductsPage>();
    pageRequests.add(completer);
    return completer.future;
  }

  @override
  Future<List<CategoryModel>> getCategories({
    bool guest = false,
    bool forceRefresh = false,
  }) async => <CategoryModel>[];

  @override
  Future<List<BrandModel>> getBrands({
    bool guest = false,
    bool forceRefresh = false,
  }) async => <BrandModel>[];

  @override
  Future<List<HomeBannerSlideData>> getHomeBannersData({
    bool guest = true,
    bool forceRefresh = false,
  }) async => <HomeBannerSlideData>[];

  @override
  Future<HomeLayoutConfig> getHomeLayoutConfig({
    bool guest = true,
    bool forceRefresh = false,
  }) async {
    final controlled = controlledHomeLayout;
    if (controlled == null) return remoteHomeLayout;
    return controlled.future;
  }

  @override
  Future<List<ProductModel>> getProductsByIds(
    List<int> ids, {
    bool guest = false,
    bool includeGallery = false,
    bool forceRefresh = false,
    bool bypassHttpCache = false,
  }) async {
    idBypassHttpCache.add(bypassHttpCache);
    if (failIdRequests) throw Exception('home section failed');
    if (!controlIdRequests || ids.isEmpty) return <ProductModel>[];
    return idRequests
        .putIfAbsent(ids.first, Completer<List<ProductModel>>.new)
        .future;
  }
}

void main() {
  test(
    'renders local products before revision and remote requests complete',
    () async {
      final repository = _LocalFirstRepository();
      final cubit = ProductCubit(repository: repository);

      final initialization = cubit.initialize();
      await Future<void>.delayed(Duration.zero);

      expect(cubit.state.status, ProductStatus.loaded);
      expect(cubit.state.products.single.name, 'Local product');
      await _waitUntil(() => repository.pageRequests.isNotEmpty);
      repository.pageRequests.single.complete(_page(repository.remoteProduct));
      await _waitUntil(
        () => cubit.state.products.single.name == 'Remote product',
      );
      repository.revision.complete(false);
      await initialization;

      expect(cubit.state.products.single.name, 'Remote product');
      await cubit.close();
    },
  );

  test('does not block home sections on revision maintenance', () async {
    final repository = _LocalFirstRepository()
      ..controlIdRequests = true
      ..remoteHomeLayout = const HomeLayoutConfig(
        featuredProductIds: <int>[20],
        latestProductIds: <int>[30],
        latestMode: 'manual',
      );
    final cubit = ProductCubit(repository: repository);

    final initialization = cubit.initialize();
    await _waitUntil(
      () =>
          repository.pageRequests.isNotEmpty &&
          repository.idRequests.containsKey(20) &&
          repository.idRequests.containsKey(30),
    );

    expect(repository.revision.isCompleted, isFalse);
    repository.pageRequests.single.complete(_page(repository.remoteProduct));
    repository.idRequests[20]!.complete(<ProductModel>[
      _product(20, 'Featured product'),
    ]);
    repository.idRequests[30]!.complete(<ProductModel>[
      _product(30, 'Latest product'),
    ]);
    await _waitUntil(
      () =>
          cubit.state.featuredProducts.isNotEmpty &&
          cubit.state.latestProducts.isNotEmpty,
    );

    expect(repository.revision.isCompleted, isFalse);
    repository.revision.complete(false);
    await initialization;
    await cubit.close();
  });

  test('ignores a stale response after a newer initialize run', () async {
    final repository = _LocalFirstRepository();
    repository.revision.complete(false);
    final cubit = ProductCubit(repository: repository);

    final first = cubit.initialize();
    await _waitUntil(() => repository.pageRequests.length == 1);
    final second = cubit.initialize();
    await _waitUntil(() => repository.pageRequests.length == 2);

    final newest = _product(3, 'Newest response');
    repository.pageRequests[1].complete(_page(newest));
    await second;
    repository.pageRequests[0].complete(_page(repository.remoteProduct));
    await first;

    expect(cubit.state.products.single.name, 'Newest response');
    await cubit.close();
  });

  test(
    'emits cached featured and latest products before remote work',
    () async {
      final repository = _LocalFirstRepository();
      repository.cachedHomeLayout = const HomeLayoutConfig(
        featuredProductIds: <int>[1],
        latestProductIds: <int>[1],
        latestMode: 'manual',
      );
      repository.cachedProductsByIds = <ProductModel>[repository.localProduct];
      repository.controlledHomeLayout = Completer<HomeLayoutConfig>();
      final cubit = ProductCubit(repository: repository);

      final initialization = cubit.initialize();
      await _waitUntil(() => cubit.state.featuredProducts.isNotEmpty);

      expect(cubit.state.featuredProducts.single.id, 1);
      expect(cubit.state.latestProducts.single.id, 1);
      expect(cubit.state.featuredLoading, isFalse);
      expect(cubit.state.latestLoading, isFalse);

      await _waitUntil(() => repository.pageRequests.isNotEmpty);
      repository.pageRequests.single.complete(_page(repository.remoteProduct));
      repository.controlledHomeLayout!.complete(repository.remoteHomeLayout);
      repository.revision.complete(false);
      await initialization;
      await cubit.close();
    },
  );

  test(
    'refreshes latest independently while featured request is pending',
    () async {
      final repository = _LocalFirstRepository()
        ..controlIdRequests = true
        ..remoteHomeLayout = const HomeLayoutConfig(
          featuredProductIds: <int>[20],
          latestProductIds: <int>[30],
          latestMode: 'manual',
        );
      repository.revision.complete(false);
      final cubit = ProductCubit(repository: repository);

      final initialization = cubit.initialize();
      await _waitUntil(() => repository.pageRequests.isNotEmpty);
      repository.pageRequests.single.complete(_page(repository.remoteProduct));
      await _waitUntil(
        () =>
            repository.idRequests.containsKey(20) &&
            repository.idRequests.containsKey(30),
      );

      final latest = _product(30, 'Latest product');
      repository.idRequests[30]!.complete(<ProductModel>[latest]);
      await _waitUntil(() => cubit.state.latestProducts.isNotEmpty);

      expect(cubit.state.latestProducts.single.id, 30);
      expect(cubit.state.featuredLoading, isTrue);

      repository.idRequests[20]!.complete(<ProductModel>[
        _product(20, 'Featured product'),
      ]);
      await initialization;
      expect(cubit.state.featuredProducts.single.id, 20);
      expect(cubit.state.featuredLoading, isFalse);
      await cubit.close();
    },
  );

  test('terminates home section loading when requests fail', () async {
    final repository = _LocalFirstRepository()
      ..failIdRequests = true
      ..remoteHomeLayout = const HomeLayoutConfig(
        featuredProductIds: <int>[20],
        latestProductIds: <int>[30],
        latestMode: 'manual',
      );
    repository.revision.complete(false);
    final cubit = ProductCubit(repository: repository);

    final initialization = cubit.initialize();
    await _waitUntil(() => repository.pageRequests.isNotEmpty);
    repository.pageRequests.single.complete(_page(repository.remoteProduct));
    await initialization;

    expect(cubit.state.featuredLoading, isFalse);
    expect(cubit.state.latestLoading, isFalse);
    expect(cubit.state.featuredError, isNotEmpty);
    expect(cubit.state.latestError, isNotEmpty);
    await cubit.close();
  });

  test('bypasses HTTP cache for both home product sections', () async {
    final repository = _LocalFirstRepository()
      ..controlIdRequests = true
      ..remoteHomeLayout = const HomeLayoutConfig(
        featuredProductIds: <int>[20],
        latestProductIds: <int>[30],
        latestMode: 'manual',
      );
    repository.revision.complete(false);
    final cubit = ProductCubit(repository: repository);

    final initialization = cubit.initialize();
    await _waitUntil(() => repository.pageRequests.isNotEmpty);
    repository.pageRequests.single.complete(_page(repository.remoteProduct));
    await _waitUntil(
      () =>
          repository.idRequests.containsKey(20) &&
          repository.idRequests.containsKey(30),
    );
    repository.idRequests[20]!.complete(<ProductModel>[
      _product(20, 'Featured product'),
    ]);
    repository.idRequests[30]!.complete(<ProductModel>[
      _product(30, 'Latest product'),
    ]);
    await initialization;

    expect(repository.idBypassHttpCache, isNotEmpty);
    expect(repository.idBypassHttpCache, everyElement(isTrue));
    expect(cubit.state.featuredProducts.single.id, 20);
    expect(cubit.state.latestProducts.single.id, 30);
    await cubit.close();
  });

  test('skips a full snapshot when revision and local cache are current', () {
    expect(
      ProductRepository.shouldRunFullCatalogSync(
        revisionChanged: false,
        hasLocalProducts: true,
      ),
      isFalse,
    );
    expect(
      ProductRepository.shouldRunFullCatalogSync(
        revisionChanged: true,
        hasLocalProducts: true,
      ),
      isTrue,
    );
    expect(
      ProductRepository.shouldRunFullCatalogSync(
        revisionChanged: false,
        hasLocalProducts: false,
      ),
      isTrue,
    );
    expect(
      ProductRepository.shouldRunFullCatalogSync(
        revisionChanged: true,
        hasLocalProducts: true,
        coveredByChanges: true,
      ),
      isFalse,
    );
  });

  test('the change feed replaces a full download only when it is reliable', () {
    final now = DateTime.utc(2026, 12, 29, 12);
    bool covers({
      String revision = '5',
      int applied = 1,
      String syncedAt = 'new',
      Object? lastFull = '2026-12-29T01:00:00Z',
    }) => ProductRepository.changesCoverRevision(
      changes: <String, dynamic>{
        'catalog_revision': revision,
        'applied': applied,
        'synced_at': syncedAt,
      },
      previousSyncedAt: 'old',
      lastFullSyncAt: lastFull,
      now: now,
    );

    expect(covers(), isTrue);
    // Nothing was listed, yet the catalogue revision moved.
    expect(covers(applied: 0), isFalse);
    // The feed stopped half way, or did not run at all.
    expect(covers(revision: ''), isFalse);
    expect(covers(syncedAt: 'old'), isFalse);
    // No full download yet, or the last one is more than a day old.
    expect(covers(lastFull: null), isFalse);
    expect(covers(lastFull: '2026-12-28T11:00:00Z'), isFalse);
  });
}

Future<void> _waitUntil(bool Function() condition) async {
  for (var attempt = 0; attempt < 100; attempt++) {
    if (condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 1));
  }
  fail('Condition was not reached in time.');
}

CatalogProductsPage _page(ProductModel product) {
  return CatalogProductsPage(
    products: <ProductModel>[product],
    meta: const CatalogResponseMeta(
      page: 1,
      perPage: 12,
      count: 1,
      total: 1,
      totalPages: 1,
    ),
  );
}

ProductModel _product(int id, String name) {
  return ProductModel.fromJson(<String, dynamic>{
    'id': id,
    'name': name,
    'slug': 'product-$id',
    'sku': 'SKU-$id',
    'price': '10',
    'regular_price': '10',
    'stock_status': 'instock',
    'in_stock': true,
    'categories': const <dynamic>[],
    'images': const <dynamic>[],
    'unit_options': const <dynamic>[],
  });
}
