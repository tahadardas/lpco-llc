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
  }) {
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
  }) async => const HomeLayoutConfig(latestMode: 'manual');

  @override
  Future<List<ProductModel>> getProductsByIds(
    List<int> ids, {
    bool guest = false,
    bool includeGallery = false,
    bool forceRefresh = false,
  }) async => <ProductModel>[];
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
      expect(repository.pageRequests, isEmpty);

      repository.revision.complete(false);
      await _waitUntil(() => repository.pageRequests.isNotEmpty);
      repository.pageRequests.single.complete(_page(repository.remoteProduct));
      await initialization;

      expect(cubit.state.products.single.name, 'Remote product');
      await cubit.close();
    },
  );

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
