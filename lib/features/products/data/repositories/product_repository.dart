import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:dio_cache_interceptor/dio_cache_interceptor.dart';
import 'package:flutter/foundation.dart';
import 'package:lpco_llc/core/config/app_config.dart';
import 'package:lpco_llc/core/local/catalog_local_store.dart';
import 'package:lpco_llc/core/network/api_contract.dart';
import 'package:lpco_llc/core/network/dio_client.dart';
import 'package:lpco_llc/core/network/reachability_service.dart';
import 'package:lpco_llc/core/storage/storage_service.dart';
import 'package:lpco_llc/features/products/data/models/brand_model.dart';
import 'package:lpco_llc/features/products/data/models/category_model.dart';
import 'package:lpco_llc/features/products/data/models/product_model.dart';
import 'package:lpco_llc/features/products/data/models/product_search_query.dart';
import 'package:lpco_llc/features/products/data/models/home_banner_model.dart';

class HomeBannerData {
  final bool enabled;
  final String imageUrl;
  final String title;
  final String subtitle;
  final String buttonLabel;
  final String buttonLink;
  final List<int> productIds;

  const HomeBannerData({
    required this.enabled,
    required this.imageUrl,
    required this.title,
    required this.subtitle,
    required this.buttonLabel,
    required this.buttonLink,
    required this.productIds,
  });

  const HomeBannerData.empty()
    : enabled = false,
      imageUrl = '',
      title = '',
      subtitle = '',
      buttonLabel = '',
      buttonLink = '',
      productIds = const [];

  bool get hasImage => imageUrl.isNotEmpty;

  HomeBannerData copyWith({
    bool? enabled,
    String? imageUrl,
    String? title,
    String? subtitle,
    String? buttonLabel,
    String? buttonLink,
    List<int>? productIds,
  }) {
    return HomeBannerData(
      enabled: enabled ?? this.enabled,
      imageUrl: imageUrl ?? this.imageUrl,
      title: title ?? this.title,
      subtitle: subtitle ?? this.subtitle,
      buttonLabel: buttonLabel ?? this.buttonLabel,
      buttonLink: buttonLink ?? this.buttonLink,
      productIds: productIds ?? this.productIds,
    );
  }
}

class CatalogResponseMeta {
  final int page;
  final int perPage;
  final int count;
  final int? total;
  final int? totalPages;
  final String catalogRevision;

  const CatalogResponseMeta({
    required this.page,
    required this.perPage,
    required this.count,
    this.total,
    this.totalPages,
    this.catalogRevision = '',
  });

  bool get hasServerPaging => totalPages != null && totalPages! >= 0;

  bool get hasMore {
    if (totalPages != null) {
      return page < totalPages!;
    }
    return count >= perPage;
  }

  factory CatalogResponseMeta.fromJson(
    Map<String, dynamic> json, {
    required int fallbackPage,
    required int fallbackPerPage,
    required int fallbackCount,
  }) {
    return CatalogResponseMeta(
      page: _intFrom(json['page']) ?? fallbackPage,
      perPage: _intFrom(json['per_page']) ?? fallbackPerPage,
      count: _intFrom(json['count']) ?? fallbackCount,
      total: _intFrom(json['total']),
      totalPages: _intFrom(json['total_pages']),
      catalogRevision: (json['catalog_revision'] ?? '').toString(),
    );
  }
}

class CatalogProductsPage {
  final List<ProductModel> products;
  final CatalogResponseMeta meta;
  final bool fromLocalFallback;

  const CatalogProductsPage({
    required this.products,
    required this.meta,
    this.fromLocalFallback = false,
  });
}

class ProductRepository {
  final DioClient _dioClient;
  final StorageService _storageService = StorageService();
  final CatalogLocalStore _catalogLocalStore = CatalogLocalStore();
  final ReachabilityService _reachabilityService = ReachabilityService();
  static const String _pricingRev = ''; // Empty to force live data
  String _lastResolvedScope = 'guest';

  ProductRepository({DioClient? dioClient})
    : _dioClient = dioClient ?? DioClient();

  void invalidateCache() {
    // Cache invalidation no longer needed - removed static session-sensitive cache
  }

  Future<bool> syncCatalogRevision({bool guest = false}) async {
    final reachability = _reachabilityService.current;
    if (reachability.status == ReachabilityStatus.offline) {
      if (kDebugMode) {
        debugPrint('[CATALOG_REVISION] offline, skipping version check');
      }
      return false;
    }

    try {
      final response = await _dioClient.dio.get(
        '/dms/v1/catalog-version',
        queryParameters: <String, dynamic>{if (guest) 'guest': 1},
        options: _requestOptions(
          skipAuth: true,
          cachePolicy: CachePolicy.refreshForceCache,
        ),
      );

      final payload = response.data;
      if (payload is! Map) {
        if (kDebugMode) {
          debugPrint(
            '[CATALOG_REVISION] invalid payload type: ${payload.runtimeType}',
          );
        }
        return false;
      }

      final map = Map<String, dynamic>.from(payload);
      final revision = (map['catalog_revision'] ?? '').toString().trim();
      if (revision.isEmpty) {
        if (kDebugMode) {
          debugPrint('[CATALOG_REVISION] empty revision in response');
        }
        return false;
      }

      const metaKey = 'catalog_revision::global';
      final previous = _storageService.readSyncMeta(metaKey);
      final previousRevision = (previous?['catalog_revision'] ?? '')
          .toString()
          .trim();
      final scope = await _scopeFor(guest: guest);
      final changeMetaKey = 'catalog_changes::$scope';
      final changeMeta = _storageService.readSyncMeta(changeMetaKey);
      final incrementallySyncedRevision =
          (changeMeta?['catalog_revision'] ?? '').toString().trim();
      if (previousRevision == revision &&
          incrementallySyncedRevision == revision) {
        if (kDebugMode) {
          debugPrint('[CATALOG_REVISION] unchanged: $revision');
        }
        return false;
      }

      if (kDebugMode) {
        debugPrint(
          '[CATALOG_REVISION] CHANGED old="$previousRevision" new="$revision" '
          'products_updated_at="${map['products_updated_at'] ?? ''}" '
          'categories_updated_at="${map['categories_updated_at'] ?? ''}" '
          'brands_updated_at="${map['brands_updated_at'] ?? ''}" '
          'home_updated_at="${map['home_updated_at'] ?? ''}"',
        );
      }

      final incrementalApplied = await _syncCatalogChanges(
        scope: scope,
        guest: guest,
        expectedRevision: revision,
      );
      await _storageService.saveSyncMeta(metaKey, <String, dynamic>{
        'catalog_revision': revision,
        'products_updated_at': (map['products_updated_at'] ?? '').toString(),
        'categories_updated_at': (map['categories_updated_at'] ?? '')
            .toString(),
        'brands_updated_at': (map['brands_updated_at'] ?? '').toString(),
        'home_updated_at': (map['home_updated_at'] ?? '').toString(),
        'incremental_applied': incrementalApplied,
        'synced_at': DateTime.now().toUtc().toIso8601String(),
      });

      if (kDebugMode) {
        debugPrint(
          '[CATALOG_REVISION] local catalog retained; incrementalApplied=$incrementalApplied',
        );
      }
      return previousRevision != revision || incrementalApplied;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[CATALOG_REVISION] check failed: $e');
      }
      return false;
    }
  }

  Future<bool> _syncCatalogChanges({
    required String scope,
    required bool guest,
    required String expectedRevision,
  }) async {
    final metaKey = 'catalog_changes::$scope';
    final previous = _storageService.readSyncMeta(metaKey);
    var cursor = _intFrom(previous?['cursor']) ?? 0;
    var pageCount = 0;
    var applied = 0;

    try {
      while (pageCount < 200) {
        final response = await _dioClient.dio.get(
          '/dms/v2/catalog/changes',
          queryParameters: <String, dynamic>{
            'cursor': cursor,
            'limit': 100,
            if (guest) 'guest': 1,
          },
          options: _requestOptions(
            skipAuth: guest,
            cachePolicy: CachePolicy.noCache,
          ),
        );
        final payload = response.data;
        if (payload is! Map) return false;
        final map = Map<String, dynamic>.from(payload);
        final items = map['items'] is List
            ? List<dynamic>.from(map['items'] as List)
            : const <dynamic>[];
        final upserts = <Map<String, dynamic>>[];
        final deletedIds = <int>[];

        for (final rawItem in items.whereType<Map>()) {
          final item = Map<String, dynamic>.from(rawItem);
          final productId = _intFrom(item['product_id']);
          if (productId == null || productId <= 0) continue;
          if ((item['operation'] ?? '').toString() == 'delete') {
            deletedIds.add(productId);
            continue;
          }
          final rawProduct = item['product'];
          if (rawProduct is Map) {
            upserts.add(
              _normalizeV2Product(
                scope: scope,
                raw: Map<String, dynamic>.from(rawProduct),
              ),
            );
          } else {
            // An upsert without a DTO means the item is no longer visible to
            // this user scope and must not remain in the local catalogue.
            deletedIds.add(productId);
          }
        }

        await _catalogLocalStore.applyCatalogChanges(
          scope: scope,
          upserts: upserts,
          deletedIds: deletedIds,
        );
        applied += upserts.length + deletedIds.length;

        final nextCursor = _intFrom(map['next_cursor']) ?? cursor;
        final hasMore = map['has_more'] == true;
        await _storageService.saveSyncMeta(metaKey, <String, dynamic>{
          'cursor': nextCursor,
          'catalog_revision': hasMore ? '' : expectedRevision,
          'applied': applied,
          'synced_at': DateTime.now().toUtc().toIso8601String(),
        });
        pageCount++;
        if (!hasMore) return true;
        if (nextCursor <= cursor) return false;
        cursor = nextCursor;
      }
    } on DioException catch (error) {
      if (kDebugMode) {
        debugPrint(
          '[CATALOG_CHANGES] unavailable status=${error.response?.statusCode}: $error',
        );
      }
    } catch (error) {
      if (kDebugMode) {
        debugPrint('[CATALOG_CHANGES] failed: $error');
      }
    }
    return false;
  }

  Map<String, dynamic> _normalizeV2Product({
    required String scope,
    required Map<String, dynamic> raw,
  }) {
    final id = _intFrom(raw['id']);
    final existing = id == null
        ? null
        : _catalogLocalStore.getProductById(scope: scope, productId: id);
    final units = raw['unit_options'] is List
        ? List<dynamic>.from(raw['unit_options'] as List)
        : const <dynamic>[];
    final unitMaps = units
        .whereType<Map>()
        .map((unit) => Map<String, dynamic>.from(unit))
        .toList(growable: false);
    Map<String, dynamic>? piece;
    Map<String, dynamic>? package;
    for (final unit in unitMaps) {
      if ((unit['type'] ?? '').toString() == 'package') {
        package ??= unit;
      } else {
        piece ??= unit;
      }
    }
    final primary = piece ?? (unitMaps.isEmpty ? null : unitMaps.first);
    final price = primary?['price'] ?? 0;
    final thumbnail = (raw['thumbnail_url'] ?? '').toString();

    return <String, dynamic>{
      ...?existing,
      ...raw,
      'image_url': thumbnail.isNotEmpty
          ? thumbnail
          : (existing?['image_url'] ?? ''),
      'custom_order': raw['sort_order'] ?? existing?['custom_order'] ?? 999999,
      'is_featured': raw['featured'] == true,
      'price': price,
      'regular_price': price,
      'sale_price': '',
      'price_per_piece': piece?['price'] ?? price,
      'price_per_pack': package?['price'] ?? 0,
      'pack_size': package?['pieces_count'] ?? 0,
      'unit_display_default_ar': primary?['label_display_ar'] ?? '',
      'unit_display_default_en': primary?['label_display_en'] ?? '',
      'unit_options': unitMaps,
    };
  }

  Future<List<ProductModel>> getProducts({
    int page = 1,
    int perPage = AppConfig.productsPerPage,
    int? categoryId,
    String? search,
    String? brandSlug,
    String stock = 'all',
    String? orderBy,
    String? order,
    bool guest = false,
    bool forceRefresh = false,
  }) async {
    final result = await getProductsPage(
      page: page,
      perPage: perPage,
      categoryId: categoryId,
      search: search,
      brandSlug: brandSlug,
      stock: stock,
      orderBy: orderBy,
      order: order,
      guest: guest,
      forceRefresh: forceRefresh,
    );
    return result.products;
  }

  Future<CatalogProductsPage> getProductsPage({
    int page = 1,
    int perPage = AppConfig.productsPerPage,
    int? categoryId,
    String? search,
    String? brandSlug,
    String stock = 'all',
    String? orderBy,
    String? order,
    bool guest = false,
    bool forceRefresh = false,
    bool bypassHttpCache = false,
  }) async {
    final scope = await _scopeFor(guest: guest);
    final reachability = _reachabilityService.current;
    final normalizedBrandSlug = _normalizeBrandSlug(brandSlug);
    final hasBrandScope = normalizedBrandSlug != null;
    final hasSearch = search?.trim().isNotEmpty == true;
    final isBrandDefaultOrder = hasBrandScope && orderBy == null;
    final canCacheOrderedBrand =
        isBrandDefaultOrder &&
        page >= 1 &&
        categoryId == null &&
        !hasSearch &&
        _isAllStock(stock);

    if (reachability.status == ReachabilityStatus.offline) {
      if (kDebugMode && forceRefresh) {
        debugPrint(
          '[REPO] getProductsPage offline, using local fallback despite forceRefresh',
        );
      }
      final fallback = _loadProductsFromLocal(
        scope: scope,
        page: page,
        perPage: perPage,
        categoryId: categoryId,
        search: search,
        brandSlug: brandSlug,
        stock: stock,
        sortBy: orderBy == 'price' ? 'price_$order' : orderBy,
      );
      return CatalogProductsPage(
        products: fallback,
        meta: CatalogResponseMeta(
          page: page,
          perPage: perPage,
          count: fallback.length,
        ),
        fromLocalFallback: true,
      );
    }

    try {
      if (kDebugMode && forceRefresh) {
        debugPrint('[REPO] getProductsPage forceRefresh=true page=$page');
      }
      final query = <String, dynamic>{
        'page': page,
        'per_page': perPage,
        'envelope': 1,
      };
      if (forceRefresh) {
        query['force_refresh'] = 1;
      }
      if (_pricingRev.isNotEmpty) {
        query['pricing_rev'] = _pricingRev;
      }
      query.addAll(await _userScopeQuery(guest: guest));
      if (categoryId != null) {
        query['category'] = categoryId;
      }
      if (search != null && search.trim().isNotEmpty) {
        query['search'] = search.trim();
      }
      if (brandSlug != null && brandSlug.trim().isNotEmpty) {
        query['brand_slug'] = brandSlug.trim();
      }
      if (stock != 'all') {
        query['stock'] = stock;
      }
      if (orderBy == null &&
          !isBrandDefaultOrder &&
          _shouldRequestInStockFirst(stock: stock)) {
        query['stock_order'] = 'in_first';
      }
      if (orderBy != null) {
        query['orderby'] = orderBy;
      }
      if (order != null) {
        query['order'] = order;
      }
      if (guest) {
        query['guest'] = 1;
      }

      if (kDebugMode && hasBrandScope) {
        debugPrint(
          '[BRAND_ORDER] request brand=$normalizedBrandSlug page=$page sortBy=${orderBy ?? 'default'}',
        );
      }

      final response = await _dioClient.dio.get(
        '/dms/v1/products-plus',
        queryParameters: query,
        options: _requestOptions(
          skipAuth: guest,
          cachePolicy: bypassHttpCache
              ? CachePolicy.noCache
              : forceRefresh
              ? CachePolicy.refreshForceCache
              : CachePolicy.request,
        ),
      );

      if (response.statusCode == 200 || response.statusCode == 304) {
        final parsedPage = _extractProductsPage(
          response.data,
          fallbackPage: page,
          fallbackPerPage: perPage,
        );
        final rawProducts = parsedPage.$1;
        final meta = parsedPage.$2;
        if (kDebugMode && hasBrandScope) {
          debugPrint(
            '[BRAND_ORDER] remote ids=${_idsForLog(_rawProductIds(rawProducts))} brand=$normalizedBrandSlug page=$page',
          );
        }
        if (rawProducts.isNotEmpty) {
          if (kDebugMode) {
            final first = rawProducts.first;
            debugPrint(
              '[REPO] getProducts page=$page count=${rawProducts.length} total=${meta.total} totalPages=${meta.totalPages} scope=${guest ? 'guest' : 'user'} params={cat:$categoryId, brand:$brandSlug, search:${search?.trim().isNotEmpty == true}}',
            );
            debugPrint(
              '[REPO] sample product id=${first['id']} sku=${first['sku']}',
            );
          }
        } else if (kDebugMode) {
          debugPrint(
            '[REPO] getProducts page=$page returned 0 products scope=${guest ? 'guest' : 'user'} params={cat:$categoryId, brand:$brandSlug, search:${search?.trim().isNotEmpty == true}}',
          );
        }

        // Background task: If this is the first page of a general query, refresh the local store.
        if (page == 1 &&
            categoryId == null &&
            search == null &&
            brandSlug == null) {
          _catalogLocalStore
              .cacheProducts(scope: scope, products: rawProducts)
              .catchError((e) {
                if (kDebugMode) {
                  debugPrint(
                    '[SYNC_ERROR] Background products cache failed: $e',
                  );
                }
              });
        } else {
          await _catalogLocalStore.cacheProducts(
            scope: scope,
            products: rawProducts,
            orderedBrandSlug: canCacheOrderedBrand ? normalizedBrandSlug : null,
            replaceOrderedBrandIndex: canCacheOrderedBrand && page == 1,
          );
        }

        final products = _toProductModels(
          rawProducts,
          context: 'getProductsPage:/dms/v1/products-plus',
        );
        return CatalogProductsPage(products: products, meta: meta);
      }

      throw Exception('Failed to load products: ${response.statusCode}');
    } on DioException catch (e) {
      final fallback = _loadProductsFromLocal(
        scope: scope,
        page: page,
        perPage: perPage,
        categoryId: categoryId,
        search: search,
        brandSlug: brandSlug,
        stock: stock,
        sortBy: orderBy == 'price' ? 'price_$order' : orderBy,
      );
      if (fallback.isNotEmpty) {
        return CatalogProductsPage(
          products: fallback,
          meta: CatalogResponseMeta(
            page: page,
            perPage: perPage,
            count: fallback.length,
          ),
          fromLocalFallback: true,
        );
      }
      throw Exception(ApiContract.extractErrorMessage(e.response?.data));
    }
  }

  Future<List<ProductModel>> searchProductsWithFilters({
    required ProductSearchQuery query,
    bool guest = false,
    bool forceRefresh = false,
  }) async {
    final result = await searchProductsWithFiltersPage(
      query: query,
      guest: guest,
      forceRefresh: forceRefresh,
    );
    return result.products;
  }

  Future<CatalogProductsPage> searchProductsWithFiltersPage({
    required ProductSearchQuery query,
    bool guest = false,
    bool forceRefresh = false,
  }) async {
    final scope = await _scopeFor(guest: guest);
    final reachability = _reachabilityService.current;

    if (reachability.status == ReachabilityStatus.offline) {
      if (kDebugMode && forceRefresh) {
        debugPrint(
          '[REPO] searchProductsWithFiltersPage offline, using local fallback despite forceRefresh',
        );
      }
      final fallback = _searchProductsFromLocal(scope: scope, query: query);
      return CatalogProductsPage(
        products: fallback,
        meta: CatalogResponseMeta(
          page: query.page,
          perPage: query.perPage,
          count: fallback.length,
        ),
        fromLocalFallback: true,
      );
    }

    try {
      if (kDebugMode && forceRefresh) {
        debugPrint(
          '[REPO] searchProductsWithFiltersPage forceRefresh=true search="${query.search}"',
        );
      }
      final params = <String, dynamic>{
        ...query.toQueryParameters(),
        ...await _userScopeQuery(guest: guest),
        'envelope': 1,
        if (guest) 'guest': 1,
      };
      if (forceRefresh) {
        params['force_refresh'] = 1;
      }
      if (_pricingRev.isNotEmpty) {
        params['pricing_rev'] = _pricingRev;
      }
      final hasExplicitOrdering =
          params['orderby'] != null &&
          params['orderby'].toString().trim().isNotEmpty;
      if (!params.containsKey('stock_order') &&
          !hasExplicitOrdering &&
          !_hasBrandScopeParam(params) &&
          _shouldRequestInStockFirst(
            stock: (params['stock'] ?? params['stock_status'] ?? 'all')
                .toString(),
          )) {
        params['stock_order'] = 'in_first';
      }

      final response = await _dioClient.dio.get(
        '/dms/v1/products-plus',
        queryParameters: params,
        options: _requestOptions(
          skipAuth: guest,
          cachePolicy: forceRefresh
              ? CachePolicy.refreshForceCache
              : CachePolicy.request,
        ),
      );

      if (response.statusCode == 200 || response.statusCode == 304) {
        final parsedPage = _extractProductsPage(
          response.data,
          fallbackPage: query.page,
          fallbackPerPage: query.perPage,
        );
        final rawProducts = parsedPage.$1;
        final meta = parsedPage.$2;
        final brandSlug = _brandScopeFromParams(params);
        if (kDebugMode && brandSlug != null) {
          debugPrint(
            '[BRAND_ORDER] remote ids=${_idsForLog(_rawProductIds(rawProducts))} brand=$brandSlug page=${query.page}',
          );
        }
        final canCacheOrderedBrandSearch =
            brandSlug != null && _isPlainDefaultBrandQuery(query);
        await _catalogLocalStore.cacheProducts(
          scope: scope,
          products: rawProducts,
          orderedBrandSlug: canCacheOrderedBrandSearch ? brandSlug : null,
          replaceOrderedBrandIndex:
              canCacheOrderedBrandSearch && query.page == 1,
        );
        if (kDebugMode) {
          debugPrint(
            '[REPO] search query="${query.search}" count=${rawProducts.length} total=${meta.total} page=${meta.page}/${meta.totalPages ?? 0} scope=${guest ? 'guest' : 'user'} params=$params',
          );
        }
        final products = _toProductModels(
          rawProducts,
          context: 'searchProductsWithFiltersPage:/dms/v1/products-plus',
        );
        return CatalogProductsPage(products: products, meta: meta);
      }

      throw Exception(
        'Failed to load filtered products: ${response.statusCode}',
      );
    } on DioException catch (e) {
      final fallback = _searchProductsFromLocal(scope: scope, query: query);
      if (fallback.isNotEmpty) {
        return CatalogProductsPage(
          products: fallback,
          meta: CatalogResponseMeta(
            page: query.page,
            perPage: query.perPage,
            count: fallback.length,
          ),
          fromLocalFallback: true,
        );
      }
      throw Exception(ApiContract.extractErrorMessage(e.response?.data));
    }
  }

  /// Returns the number of products for a specific brand + category combination.
  /// Returns null if the count cannot be determined. Does not fail the UI.
  Future<int?> getBrandCategoryProductCount({
    required String brandSlug,
    required int categoryId,
    bool guest = true,
  }) async {
    try {
      final query = <String, dynamic>{
        'brand_slug': brandSlug.trim(),
        'category': categoryId,
        'per_page': 1,
        'page': 1,
        'envelope': 1,
        if (guest) 'guest': 1,
      };
      final response = await _dioClient.dio.get(
        '/dms/v1/products-plus',
        queryParameters: query,
        options: _requestOptions(skipAuth: guest),
      );
      final meta = CatalogResponseMeta.fromJson(
        response.data,
        fallbackPage: 1,
        fallbackPerPage: 1,
        fallbackCount: 0,
      );
      return (meta.total ?? 0) > 0 ? meta.total : null;
    } catch (_) {
      return null;
    }
  }

  Future<List<CategoryModel>> getBrandCategories({
    required String brandSlug,
    bool guest = false,
    bool forceRefresh = false,
  }) async {
    final slug = brandSlug.trim();
    if (slug.isEmpty) return <CategoryModel>[];

    final response = await _dioClient.dio.get(
      '/dms/v1/brand-categories',
      queryParameters: <String, dynamic>{
        'brand_slug': slug,
        ...await _userScopeQuery(guest: guest),
        if (guest) 'guest': 1,
        if (forceRefresh) 'force_refresh': 1,
      },
      options: _requestOptions(
        skipAuth: guest,
        cachePolicy: forceRefresh
            ? CachePolicy.refreshForceCache
            : CachePolicy.request,
      ),
    );

    final payload = response.data;
    final rawCategories = payload is Map
        ? (payload['categories'] as List? ??
              (payload['data'] is Map
                  ? (payload['data']['categories'] as List?)
                  : null) ??
              const <dynamic>[])
        : const <dynamic>[];
    return rawCategories
        .whereType<Map>()
        .map((item) => CategoryModel.fromJson(Map<String, dynamic>.from(item)))
        .where((category) => category.id > 0 && category.name.trim().isNotEmpty)
        .toList(growable: false);
  }

  Future<ProductModel?> getProductById(
    int id, {
    bool guest = false,
    bool forceRefresh = false,
  }) async {
    final scope = await _scopeFor(guest: guest);
    final reachability = _reachabilityService.current;
    if (reachability.status == ReachabilityStatus.offline) {
      final local = _catalogLocalStore.getProductById(
        scope: scope,
        productId: id,
      );
      if (local != null && local.isNotEmpty) {
        return _tryParseProduct(local, context: 'getProductById:local-cache');
      }
      return null;
    }

    try {
      final products = await getProductsByIds(
        <int>[id],
        guest: guest,
        includeGallery: true,
        forceRefresh: forceRefresh,
      );
      if (products.isNotEmpty) return products.first;
    } catch (_) {
      final local = _catalogLocalStore.getProductById(
        scope: scope,
        productId: id,
      );
      if (local != null && local.isNotEmpty) {
        return _tryParseProduct(
          local,
          context: 'getProductById:local-fallback',
        );
      }
    }
    return null;
  }

  Future<ProductModel?> getProductBySlug(
    String slug, {
    bool guest = false,
  }) async {
    if (slug.trim().isEmpty) return null;

    final localScope = await _scopeFor(guest: guest);
    final reachability = _reachabilityService.current;

    if (reachability.status == ReachabilityStatus.offline) {
      final local = _catalogLocalStore.getProductBySlug(
        scope: localScope,
        slug: slug,
      );
      return local == null
          ? null
          : _tryParseProduct(local, context: 'getProductBySlug:local-cache');
    }

    try {
      final query = <String, dynamic>{
        'slug': slug,
        'envelope': 1,
        'include_gallery': 1,
        ...await _userScopeQuery(guest: guest),
        if (guest) 'guest': 1,
      };
      if (_pricingRev.isNotEmpty) {
        query['pricing_rev'] = _pricingRev;
      }

      final response = await _dioClient.dio.get(
        '/dms/v1/products-plus',
        queryParameters: query,
        options: _requestOptions(
          skipAuth: guest,
          cachePolicy: CachePolicy.request,
        ),
      );

      if (response.statusCode == 200) {
        final rawProducts = _extractProductsData(response.data);
        if (rawProducts.isNotEmpty) {
          final raw = rawProducts.first;
          await _catalogLocalStore.cacheProducts(
            scope: localScope,
            products: <Map<String, dynamic>>[raw],
          );
          return _tryParseProduct(raw, context: 'getProductBySlug:remote');
        }
      }
      return null;
    } catch (_) {
      final local = _catalogLocalStore.getProductBySlug(
        scope: localScope,
        slug: slug,
      );
      return local == null
          ? null
          : _tryParseProduct(local, context: 'getProductBySlug:local-fallback');
    }
  }

  Future<ProductModel?> getProductByBarcodeExact(
    String code, {
    bool guest = false,
  }) async {
    final barcode = code.trim();
    if (barcode.isEmpty) return null;

    final localScope = await _scopeFor(guest: guest);
    final reachability = _reachabilityService.current;
    if (reachability.status == ReachabilityStatus.offline) {
      return _findBarcodeInLocalCache(scope: localScope, barcode: barcode);
    }

    try {
      final query = <String, dynamic>{
        'barcode': barcode,
        'exact_barcode': 1,
        'force_refresh': 1,
        'envelope': 1,
        'include_gallery': 1,
        'per_page': 5,
        ...await _userScopeQuery(guest: guest),
        if (guest) 'guest': 1,
      };
      if (_pricingRev.isNotEmpty) {
        query['pricing_rev'] = _pricingRev;
      }

      final response = await _dioClient.dio.get(
        '/dms/v1/products-plus',
        queryParameters: query,
        options: _requestOptions(
          skipAuth: guest,
          cachePolicy: CachePolicy.noCache,
        ),
      );
      final rawProducts = _extractProductsData(response.data);
      if (rawProducts.isEmpty) {
        return null;
      }
      await _catalogLocalStore.cacheProducts(
        scope: localScope,
        products: rawProducts,
      );
      return _tryParseProduct(
        rawProducts.first,
        context: 'getProductByBarcodeExact:remote',
      );
    } catch (_) {
      return _findBarcodeInLocalCache(scope: localScope, barcode: barcode);
    }
  }

  ProductModel? _findBarcodeInLocalCache({
    required String scope,
    required String barcode,
  }) {
    final candidates = _barcodeMatchCandidates(barcode);
    if (candidates.isEmpty) return null;

    for (final raw in _catalogLocalStore.getProducts(
      scope: scope,
      page: 1,
      perPage: 3000,
    )) {
      final product = _tryParseProduct(raw, context: 'barcode:local-cache');
      if (product == null) continue;
      if (_productMatchesBarcode(product, candidates)) {
        return product;
      }
    }
    return null;
  }

  bool _productMatchesBarcode(ProductModel product, Set<String> scanned) {
    if (_barcodeMatchCandidates(product.sku).intersection(scanned).isNotEmpty) {
      return true;
    }
    final barcodeValues = <String>[
      product.barcode1,
      product.barcode2,
      product.barcode3,
      product.barcode4,
      ...product.barcodes,
    ];
    if (barcodeValues.any(
      (value) =>
          _barcodeMatchCandidates(value).intersection(scanned).isNotEmpty,
    )) {
      return true;
    }
    return product.metaData.any((item) {
      final key = item.key.toLowerCase();
      if (!<String>{
        'barcode',
        'bar_code',
        '_barcode',
        '_barcode_1',
        '_barcode_2',
        '_barcode_3',
        '_barcode_4',
        'ean',
        'upc',
        'dms_barcode',
        '_dms_barcode',
        'product_barcode',
      }.contains(key)) {
        return false;
      }
      return _barcodeMatchCandidates(
        (item.value ?? '').toString(),
      ).intersection(scanned).isNotEmpty;
    });
  }

  Set<String> _barcodeMatchCandidates(String value) {
    final canonical = value.trim().toLowerCase();
    if (canonical.isEmpty) return <String>{};

    final compact = canonical.replaceAll(RegExp(r'[^a-z0-9]'), '');
    final candidates = <String>{canonical};
    if (compact.isNotEmpty) {
      candidates.add(compact);
      if (compact.length == 13 && compact.startsWith('0')) {
        candidates.add(compact.substring(1));
      } else if (compact.length == 12) {
        candidates.add('0$compact');
      }
    }
    return candidates;
  }

  Future<List<ProductModel>> getProductsByIds(
    List<int> ids, {
    bool guest = false,
    bool includeGallery = false,
    bool forceRefresh = false,
    bool bypassHttpCache = false,
  }) async {
    if (ids.isEmpty) {
      return <ProductModel>[];
    }

    final localScope = await _scopeFor(guest: guest);
    final reachability = _reachabilityService.current;
    if (reachability.status == ReachabilityStatus.offline) {
      final products = _catalogLocalStore
          .getProducts(scope: localScope, page: 1, perPage: 2000)
          .where((product) {
            final rawId = product['id'];
            final productId = rawId is int
                ? rawId
                : int.tryParse('${rawId ?? ''}');
            return productId != null && ids.contains(productId);
          })
          .map(
            (raw) => _tryParseProduct(
              raw,
              context: 'getProductsByIds:offline-local',
            ),
          )
          .whereType<ProductModel>()
          .toList(growable: false);
      final byId = <int, ProductModel>{
        for (final product in products) product.id: product,
      };
      return ids
          .map((id) => byId[id])
          .whereType<ProductModel>()
          .toList(growable: false);
    }

    final scopeQuery = await _userScopeQuery(guest: guest);
    final query = <String, dynamic>{
      'include': ids.join(','),
      'per_page': ids.length,
      'envelope': 1,
      ...scopeQuery,
      if (guest) 'guest': 1,
      if (includeGallery) 'include_gallery': 1,
      if (forceRefresh) 'force_refresh': 1,
    };
    if (_pricingRev.isNotEmpty) {
      query['pricing_rev'] = _pricingRev;
    }

    if (kDebugMode && forceRefresh) {
      debugPrint('[REPO] getProductsByIds forceRefresh=true ids=$ids');
    }

    final response = await _dioClient.dio.get(
      '/dms/v1/products-plus',
      queryParameters: query,
      options: _requestOptions(
        skipAuth: guest,
        cachePolicy: bypassHttpCache
            ? CachePolicy.noCache
            : forceRefresh
            ? CachePolicy.refreshForceCache
            : CachePolicy.request,
      ),
    );

    final rawProducts = _extractProductsData(response.data);
    await _catalogLocalStore.cacheProducts(
      scope: localScope,
      products: rawProducts,
    );
    final products = _toProductModels(
      rawProducts,
      context: 'getProductsByIds:/dms/v1/products-plus',
    );
    final byId = <int, ProductModel>{
      for (final product in products) product.id: product,
    };
    return ids
        .map((id) => byId[id])
        .whereType<ProductModel>()
        .toList(growable: false);
  }

  Future<List<CategoryModel>> getCategories({
    bool guest = false,
    bool forceRefresh = false,
  }) async {
    final scope = await _scopeFor(guest: guest);
    final reachability = _reachabilityService.current;

    // Fast path: if we are definitely offline, return local immediately
    if (reachability.status == ReachabilityStatus.offline && !forceRefresh) {
      final local = _catalogLocalStore.getCategories(scope: scope);
      if (local.isNotEmpty) {
        final categories = local
            .where((entry) => !_isCategoryHidden(entry))
            .map(CategoryModel.fromJson)
            .where((category) => category.name.isNotEmpty)
            .toList(growable: false);
        _logCategoryCounts('local cached', categories);
        return categories;
      }
    }

    Future<List<CategoryModel>> fromEndpoint(
      String endpoint, {
      required bool skipAuth,
    }) async {
      final response = await _dioClient.dio.get(
        endpoint,
        queryParameters: <String, dynamic>{
          'per_page': AppConfig.categoriesPerPage,
          ...await _userScopeQuery(guest: guest),
          if (guest) 'guest': 1,
          if (forceRefresh) 'force_refresh': 1,
          if (forceRefresh) '_t': DateTime.now().millisecondsSinceEpoch,
        },
        options: _requestOptions(
          skipAuth: skipAuth,
          cachePolicy: forceRefresh
              ? CachePolicy.refreshForceCache
              : CachePolicy.request,
        )..responseType = ResponseType.plain,
      );
      final payload = _decodeJsonPayload(response.data);
      late final List<dynamic> list;
      try {
        list = ApiContract.expectList(
          payload,
          endpoint: endpoint,
          envelopeKeys: const <String>['data', 'items', 'categories'],
        );
      } on ApiContractException {
        if (payload is Map && payload.values.every((e) => e is Map)) {
          if (kDebugMode) {
            debugPrint(
              '[API_CONTRACT_WARNING] $endpoint returned map-object categories payload; applying compatibility normalization.',
            );
          }
          list = payload.values.toList();
        } else {
          rethrow;
        }
      }

      return list
          .whereType<Map>()
          .map((entry) => Map<String, dynamic>.from(entry))
          .where((entry) => !_isCategoryHidden(entry))
          .map(CategoryModel.fromJson)
          .where((category) => category.name.isNotEmpty)
          .toList();
    }

    try {
      final categories = await fromEndpoint(
        guest ? '/dms/v1/categories-guest' : '/dms/v1/categories',
        skipAuth: guest,
      );
      _logCategoryCounts('remote', categories);
      await _catalogLocalStore.cacheCategories(
        scope: scope,
        categories: categories
            .map(
              (category) => <String, dynamic>{
                'id': category.id,
                'name': category.name,
                'slug': category.slug,
                'parent': category.parentId,
                'count': category.count,
                'image_url': category.imageUrl,
                'menu_order': category.menuOrder,
              },
            )
            .toList(growable: false),
      );
      return categories;
    } on DioException catch (_) {
      try {
        final categories = await fromEndpoint(
          guest ? '/dms/v1/categories' : '/dms/v1/categories-guest',
          skipAuth: true,
        );
        _logCategoryCounts('remote', categories);
        await _catalogLocalStore.cacheCategories(
          scope: scope,
          categories: categories
              .map(
                (category) => <String, dynamic>{
                  'id': category.id,
                  'name': category.name,
                  'slug': category.slug,
                  'parent': category.parentId,
                  'count': category.count,
                  'image_url': category.imageUrl,
                  'menu_order': category.menuOrder,
                },
              )
              .toList(growable: false),
        );
        return categories;
      } catch (_) {
        final local = _catalogLocalStore.getCategories(scope: scope);
        if (local.isNotEmpty) {
          final categories = local
              .where((entry) => !_isCategoryHidden(entry))
              .map(CategoryModel.fromJson)
              .where((category) => category.name.isNotEmpty)
              .toList(growable: false);
          _logCategoryCounts('local fallback', categories);
          return categories;
        }
        rethrow;
      }
    }
  }

  Future<List<BrandModel>> getBrands({
    bool guest = false,
    bool forceRefresh = false,
  }) async {
    final scope = await _scopeFor(guest: guest);
    final reachability = _reachabilityService.current;

    if (reachability.status == ReachabilityStatus.offline && !forceRefresh) {
      final local = _catalogLocalStore.getBrands(scope: scope);
      if (local.isNotEmpty) {
        final brands = local
            .where((entry) => !_isCategoryHidden(entry))
            .map(BrandModel.fromJson)
            .where((brand) => brand.name.isNotEmpty)
            .toList(growable: false);
        _logBrandCounts('local cached', brands);
        return brands;
      }
    }

    Future<List<BrandModel>> fromEndpoint(
      String endpoint, {
      required bool skipAuth,
    }) async {
      final brands = <BrandModel>[];
      final seen = <int>{};
      for (var page = 1; ; page++) {
        final response = await _dioClient.dio.get(
          endpoint,
          queryParameters: <String, dynamic>{
            'per_page': AppConfig.brandsPerPage,
            'page': page,
            ...await _userScopeQuery(guest: guest),
            if (guest) 'guest': 1,
            if (forceRefresh) 'force_refresh': 1,
          },
          options: _requestOptions(
            skipAuth: skipAuth,
            cachePolicy: forceRefresh
                ? CachePolicy.refreshForceCache
                : CachePolicy.refresh,
          ),
        );
        final payload = response.data;
        late final List<dynamic> list;
        try {
          list = ApiContract.expectList(
            payload,
            endpoint: endpoint,
            envelopeKeys: const <String>['data', 'items', 'brands'],
          );
        } on ApiContractException {
          if (payload is Map && payload.values.every((e) => e is Map)) {
            if (kDebugMode) {
              debugPrint(
                '[API_CONTRACT_WARNING] $endpoint returned map-object brands payload; applying compatibility normalization.',
              );
            }
            list = payload.values.toList();
          } else {
            rethrow;
          }
        }

        // Stop if an older endpoint ignores pagination, even for hidden terms.
        final before = seen.length;
        final pageBrands = list
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .where((entry) {
              final id = _intFrom(entry['id']);
              return id != null && id > 0 && seen.add(id);
            })
            .where((entry) => !_isCategoryHidden(entry))
            .map(BrandModel.fromJson)
            .where((brand) => brand.name.isNotEmpty)
            .toList(growable: false);
        brands.addAll(pageBrands);

        if (seen.length == before || list.length < AppConfig.brandsPerPage) {
          break;
        }
      }

      return brands;
    }

    Future<List<BrandModel>> fetchAndCache(
      String endpoint, {
      required bool skipAuth,
    }) async {
      final brands = await fromEndpoint(endpoint, skipAuth: skipAuth);
      _logBrandCounts('remote', brands);
      await _catalogLocalStore.cacheBrands(
        scope: scope,
        brands: brands
            .map(
              (brand) => <String, dynamic>{
                'id': brand.id,
                'name': brand.name,
                'slug': brand.slug,
                'count': brand.count,
                'image_url': brand.imageUrl,
                'linked_category_ids': brand.linkedCategoryIds,
                'linked_category_slugs': brand.linkedCategorySlugs,
                'categories': brand.linkedCategories
                    .map(
                      (category) => <String, dynamic>{
                        'id': category.id,
                        'name': category.name,
                        'slug': category.slug,
                        'parent': category.parentId,
                        'count': category.count,
                        'product_count': category.count,
                        'image_url': category.imageUrl,
                        'menu_order': category.menuOrder,
                      },
                    )
                    .toList(growable: false),
                'show_in_app': true,
                'hidden': false,
              },
            )
            .toList(growable: false),
      );
      return brands;
    }

    try {
      if (guest) {
        return await fetchAndCache('/dms/v1/brands-guest', skipAuth: true);
      }
      return await fetchAndCache('/dms/v1/brands', skipAuth: false);
    } on DioException catch (_) {
      try {
        return await fetchAndCache(
          guest ? '/dms/v1/brands' : '/dms/v1/brands-guest',
          skipAuth: true,
        );
      } catch (_) {
        final local = _catalogLocalStore.getBrands(scope: scope);
        if (local.isNotEmpty) {
          final brands = local
              .where((entry) => !_isCategoryHidden(entry))
              .map(BrandModel.fromJson)
              .where((brand) => brand.name.isNotEmpty)
              .toList(growable: false);
          _logBrandCounts('local fallback', brands);
          return brands;
        }
        rethrow;
      }
    }
  }

  Future<Set<int>> getCategoryIdsForBrand(
    String brandSlug, {
    bool guest = false,
  }) async {
    final scope = await _scopeFor(guest: guest);
    return _catalogLocalStore.getCategoryIdsForBrand(
      scope: scope,
      brandSlug: brandSlug,
    );
  }

  /// Synchronous version for UI filtering.
  /// Falls back to the most recently resolved scope if none is provided.
  Set<int> getActiveCategoryIdsForBrand(String brandSlug, {String? scope}) {
    final resolvedScope = (scope ?? _lastResolvedScope).trim().isEmpty
        ? 'guest'
        : (scope ?? _lastResolvedScope).trim();
    return _catalogLocalStore.getCategoryIdsForBrand(
      scope: resolvedScope,
      brandSlug: brandSlug,
    );
  }

  Future<bool> refreshHomeBootstrap({
    bool guest = true,
    bool forceRefresh = false,
  }) async {
    final scope = await _scopeFor(guest: guest);
    try {
      final response = await _dioClient.dio.get(
        '/dms/v2/home-bootstrap',
        queryParameters: <String, dynamic>{
          'include': 'categories,brands,featured,latest,slider',
          'category_limit': 30,
          'brand_limit': 30,
          'product_limit': 20,
          if (guest) 'guest': 1,
          if (forceRefresh) 'force_refresh': 1,
          if (forceRefresh) '_t': DateTime.now().millisecondsSinceEpoch,
        },
        options: _requestOptions(
          skipAuth: guest,
          cachePolicy: forceRefresh
              ? CachePolicy.refreshForceCache
              : CachePolicy.request,
        )..responseType = ResponseType.plain,
      );
      final decodedPayload = _decodeJsonPayload(response.data);
      if (decodedPayload is! Map) return false;
      final payload = Map<String, dynamic>.from(decodedPayload);

      final categories = _mapList(payload['categories']);
      final brands = _mapList(payload['brands']);
      if (categories.isNotEmpty) {
        await _catalogLocalStore.cacheCategories(
          scope: scope,
          categories: categories,
        );
      }
      // A capped bootstrap preview must not truncate the full offline directory.
      if (brands.isNotEmpty && brands.length < 30) {
        await _catalogLocalStore.cacheBrands(scope: scope, brands: brands);
      }

      final productById = <int, Map<String, dynamic>>{};
      for (final key in const <String>[
        'slider_products',
        'featured_products',
        'latest_products',
      ]) {
        for (final product in _mapList(payload[key])) {
          final normalized = _normalizeV2Product(scope: scope, raw: product);
          final id = _intFrom(normalized['id']);
          if (id != null && id > 0) productById[id] = normalized;
        }
      }
      if (productById.isNotEmpty) {
        await _catalogLocalStore.cacheProducts(
          scope: scope,
          products: productById.values.toList(growable: false),
        );
      }

      final banners = _mapList(payload['banners'])
          .map((raw) => _parseSlideData(raw))
          .where((banner) => banner.enabled)
          .take(30)
          .toList(growable: false);
      final bannerKey = 'home_banners_list_${guest ? 'guest' : 'user'}';
      if (banners.isEmpty) {
        await _storageService.settingsBox.delete(bannerKey);
      } else {
        await _storageService.settingsBox.put(
          bannerKey,
          jsonEncode(banners.map((banner) => banner.toJson()).toList()),
        );
      }

      final layout = payload['layout'] is Map
          ? Map<String, dynamic>.from(payload['layout'] as Map)
          : <String, dynamic>{};
      layout['layout_config'] = payload['layout_config'] is Map
          ? Map<String, dynamic>.from(payload['layout_config'] as Map)
          : <String, dynamic>{};
      await _storageService.settingsBox.put(
        _homeLayoutCacheKey(scope),
        jsonEncode(layout),
      );
      return true;
    } on DioException catch (error) {
      if (kDebugMode) {
        debugPrint(
          '[HOME_BOOTSTRAP] V2 unavailable status=${error.response?.statusCode}',
        );
      }
      return false;
    } catch (error) {
      if (kDebugMode) {
        debugPrint('[HOME_BOOTSTRAP] failed: $error');
      }
      return false;
    }
  }

  List<Map<String, dynamic>> _mapList(dynamic value) {
    if (value is! List) return <Map<String, dynamic>>[];
    return value
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList(growable: false);
  }

  dynamic _decodeJsonPayload(dynamic payload) {
    if (payload is! String) return payload;

    final normalized = payload.replaceFirst('\uFEFF', '').trim();
    if (normalized.isEmpty) return payload;

    try {
      return jsonDecode(normalized);
    } on FormatException {
      return payload;
    }
  }

  Future<List<HomeBannerSlideData>> getCachedHomeBannersData({
    bool guest = true,
  }) async {
    final key = 'home_banners_list_${guest ? 'guest' : 'user'}';
    final raw = _storageService.settingsBox.get(key);
    if (raw is! String || raw.isEmpty) return <HomeBannerSlideData>[];
    try {
      final list = jsonDecode(raw) as List;
      return list.whereType<Map>().map((map) {
        return HomeBannerSlideData.fromJson(Map<String, dynamic>.from(map));
      }).toList();
    } catch (_) {
      return <HomeBannerSlideData>[];
    }
  }

  HomeBannerSlideData _parseSlideData(
    Map<String, dynamic> map, {
    bool defaultEnabled = true,
  }) {
    if (!map.containsKey('enabled')) {
      map['enabled'] = defaultEnabled;
    }
    if (!map.containsKey('id')) {
      map['id'] = '${DateTime.now().microsecondsSinceEpoch}';
    }
    return HomeBannerSlideData.fromJson(map);
  }

  Future<List<HomeBannerSlideData>> getHomeBannersData({
    bool guest = true,
    bool forceRefresh = false,
  }) async {
    final banners = <HomeBannerSlideData>[];

    var primaryEndpointSucceeded = false;
    try {
      final response = await _dioClient.dio.get(
        '/dms/v1/home-banners', // First attempt the multi-banner endpoint
        queryParameters: <String, dynamic>{
          if (guest) 'guest': 1,
          if (forceRefresh) 'force_refresh': 1,
        },
        options: _requestOptions(
          skipAuth: guest,
          cachePolicy: forceRefresh
              ? CachePolicy.refreshForceCache
              : CachePolicy.request,
        ),
      );
      primaryEndpointSucceeded = true;
      final data = response.data;
      if (data is Map) {
        if (data.containsKey('items') && data['items'] is List) {
          banners.addAll(
            (data['items'] as List).whereType<Map>().map(
              (m) => _parseSlideData(Map<String, dynamic>.from(m)),
            ),
          );
        } else if (data.containsKey('banners') && data['banners'] is List) {
          banners.addAll(
            (data['banners'] as List).whereType<Map>().map(
              (m) => _parseSlideData(Map<String, dynamic>.from(m)),
            ),
          );
        } else if (data.containsKey('data') && data['data'] is List) {
          banners.addAll(
            (data['data'] as List).whereType<Map>().map(
              (m) => _parseSlideData(Map<String, dynamic>.from(m)),
            ),
          );
        }
      } else if (data is List) {
        banners.addAll(
          data.whereType<Map>().map(
            (m) => _parseSlideData(Map<String, dynamic>.from(m)),
          ),
        );
      }
    } catch (_) {}

    final enabledBanners = banners.where((b) => b.enabled).take(30).toList();

    if (!primaryEndpointSucceeded) {
      return getCachedHomeBannersData(guest: guest);
    }

    final key = 'home_banners_list_${guest ? 'guest' : 'user'}';
    if (enabledBanners.isNotEmpty) {
      final listJson = enabledBanners.map((b) => b.toJson()).toList();
      await _storageService.settingsBox.put(key, jsonEncode(listJson));
    } else if (primaryEndpointSucceeded) {
      await _storageService.settingsBox.delete(key);
    }

    return enabledBanners;
  }

  Future<HomeLayoutConfig> getHomeLayoutConfig({
    bool guest = true,
    bool forceRefresh = false,
  }) async {
    final reachability = _reachabilityService.current;
    if (reachability.status == ReachabilityStatus.offline) {
      return getCachedHomeLayoutConfig(guest: guest);
    }
    try {
      final response = await _dioClient.dio.get(
        '/dms/v1/app/home-layout',
        queryParameters: <String, dynamic>{
          if (guest) 'guest': 1,
          if (forceRefresh) 'force_refresh': 1,
          if (forceRefresh) '_t': DateTime.now().millisecondsSinceEpoch,
        },
        options: _requestOptions(
          skipAuth: guest,
          cachePolicy: CachePolicy.noCache,
        ),
      );
      if (response.data is! Map) {
        return const HomeLayoutConfig();
      }
      final payload = Map<String, dynamic>.from(response.data as Map);
      final scope = await _scopeFor(guest: guest);
      await _storageService.settingsBox.put(
        _homeLayoutCacheKey(scope),
        jsonEncode(payload),
      );
      return HomeLayoutConfig.fromJson(payload);
    } catch (error) {
      if (kDebugMode) {
        debugPrint('[HOME_LAYOUT] Failed to load layout config: $error');
      }
      return const HomeLayoutConfig();
    }
  }

  Future<HomeLayoutConfig> getCachedHomeLayoutConfig({
    bool guest = true,
  }) async {
    final scope = await _scopeFor(guest: guest);
    var cached = _storageService.settingsBox.get(_homeLayoutCacheKey(scope));
    if (cached == null) {
      final legacyKey = 'home_bootstrap_layout_${guest ? 'guest' : 'user'}';
      cached = _storageService.settingsBox.get(legacyKey);
      if (cached is String && cached.isNotEmpty) {
        await _storageService.settingsBox.put(
          _homeLayoutCacheKey(scope),
          cached,
        );
      }
    }
    if (cached is String && cached.isNotEmpty) {
      try {
        return HomeLayoutConfig.fromJson(
          Map<String, dynamic>.from(jsonDecode(cached) as Map),
        );
      } catch (_) {}
    }
    return const HomeLayoutConfig();
  }

  Future<void> syncCatalogSnapshot({bool guest = true}) async {
    final scope = await _scopeFor(guest: guest);
    final reachability = _reachabilityService.current;
    if (reachability.status == ReachabilityStatus.offline) {
      return;
    }

    try {
      final hasLocalProducts = _catalogLocalStore
          .getProducts(scope: scope, page: 1, perPage: 1)
          .isNotEmpty;
      final changesKey = 'catalog_changes::$scope';
      final fullKey = 'catalog_full_sync::$scope';
      final before = _storageService.readSyncMeta(changesKey)?['synced_at'];
      final revisionChanged = await syncCatalogRevision(guest: guest);
      final changes = _storageService.readSyncMeta(changesKey);
      final full = _storageService.readSyncMeta(fullKey);
      final lastFullSyncAt = full?['completed_at'];
      // A download that was postponed or failed stays owed: the revision is
      // already recorded, so it would not be noticed a second time.
      final owed =
          full?['pending'] == true ||
          shouldRunFullCatalogSync(
            revisionChanged: revisionChanged,
            hasLocalProducts: hasLocalProducts,
            coveredByChanges: changesCoverRevision(
              changes: changes,
              previousSyncedAt: before,
              lastFullSyncAt: lastFullSyncAt,
              now: DateTime.now().toUtc(),
            ),
          );
      if (owed) {
        await _storageService.saveSyncMeta(fullKey, <String, dynamic>{
          'completed_at': lastFullSyncAt,
          'pending': true,
        });
        final postpone = shouldPostponeFullSync(
          onMobileData: await _reachabilityService.isOnMobileData(),
          hasLocalProducts: hasLocalProducts,
          lastFullSyncAt: lastFullSyncAt,
          now: DateTime.now().toUtc(),
        );
        if (!postpone) {
          await _syncAllProductPages(scope: scope, guest: guest);
          await _storageService.saveSyncMeta(fullKey, <String, dynamic>{
            'completed_at': DateTime.now().toUtc().toIso8601String(),
          });
        }
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[SYNC_ERROR] Catalog snapshot failed: $e');
      }
    }

    try {
      await getCategories(guest: guest);
    } catch (_) {}

    try {
      await getBrands(guest: guest);
    } catch (_) {}
  }

  /// On mobile data a catalogue that was fully downloaded in the last three
  /// days waits for Wi-Fi. Screens still fetch what they show from the server.
  @visibleForTesting
  static bool shouldPostponeFullSync({
    required bool onMobileData,
    required bool hasLocalProducts,
    required Object? lastFullSyncAt,
    required DateTime now,
  }) {
    if (!onMobileData || !hasLocalProducts) return false;
    final last = DateTime.tryParse(lastFullSyncAt?.toString() ?? '');
    return last != null && now.difference(last) < const Duration(days: 3);
  }

  Future<void> _syncAllProductPages({
    required String scope,
    required bool guest,
  }) async {
    const perPage = 100;
    var page = 1;
    var synced = 0;
    int? totalPages;

    while (true) {
      final params = <String, dynamic>{
        'page': page,
        'per_page': perPage,
        'orderby': 'date',
        'order': 'desc',
        'envelope': 1,
        ...await _userScopeQuery(guest: guest),
        if (guest) 'guest': 1,
      };
      if (_pricingRev.isNotEmpty) {
        params['pricing_rev'] = _pricingRev;
      }

      final response = await _dioClient.dio.get(
        '/dms/v1/products-plus',
        queryParameters: params,
        options: _requestOptions(
          skipAuth: guest,
          cachePolicy: CachePolicy.request,
        ),
      );

      final parsedPage = _extractProductsPage(
        response.data,
        fallbackPage: page,
        fallbackPerPage: perPage,
      );
      final rawProducts = parsedPage.$1;
      final meta = parsedPage.$2;
      totalPages = meta.totalPages;

      if (rawProducts.isNotEmpty) {
        await _catalogLocalStore.cacheProducts(
          scope: scope,
          products: rawProducts,
        );
        synced += rawProducts.length;
      }

      if (kDebugMode) {
        debugPrint(
          '[SYNC] catalog page=$page count=${rawProducts.length} synced=$synced totalPages=${totalPages ?? 0} scope=$scope',
        );
      }

      final hasMore = totalPages != null
          ? page < totalPages
          : rawProducts.length >= perPage;
      if (!hasMore) {
        break;
      }
      page += 1;
      if (page > 200) {
        break;
      }
    }
  }

  Future<List<ProductModel>> getCachedProducts({
    int page = 1,
    int perPage = AppConfig.productsPerPage,
    int? categoryId,
    String? search,
    String? brandSlug,
    String stock = 'all',
    String? sortBy,
    bool guest = false,
  }) async {
    final scope = await _scopeFor(guest: guest);
    return _loadProductsFromLocal(
      scope: scope,
      page: page,
      perPage: perPage,
      categoryId: categoryId,
      search: search,
      brandSlug: brandSlug,
      stock: stock,
      sortBy: sortBy,
    );
  }

  Future<List<ProductModel>> getCachedProductsByIds(
    List<int> ids, {
    bool guest = false,
  }) async {
    if (ids.isEmpty) return <ProductModel>[];

    final scope = await _scopeFor(guest: guest);
    final byId = <int, ProductModel>{};
    for (final id in ids) {
      final raw = _catalogLocalStore.getProductById(
        scope: scope,
        productId: id,
      );
      if (raw == null || raw.isEmpty) continue;
      final product = _tryParseProduct(
        raw,
        context: 'getCachedProductsByIds:local',
      );
      if (product != null) byId[id] = product;
    }
    return ids
        .map((id) => byId[id])
        .whereType<ProductModel>()
        .toList(growable: false);
  }

  Future<List<CategoryModel>> getCachedCategories({bool guest = false}) async {
    final scope = await _scopeFor(guest: guest);
    final local = _catalogLocalStore.getCategories(scope: scope);
    final categories = local
        .where((entry) => !_isCategoryHidden(entry))
        .map(CategoryModel.fromJson)
        .where((category) => category.name.isNotEmpty)
        .toList(growable: false);
    _logCategoryCounts('local cached', categories);
    return categories;
  }

  Future<List<BrandModel>> getCachedBrands({bool guest = false}) async {
    final scope = await _scopeFor(guest: guest);
    final local = _catalogLocalStore.getBrands(scope: scope);
    final brands = local
        .where((entry) => !_isCategoryHidden(entry))
        .map(BrandModel.fromJson)
        .where((brand) => brand.name.isNotEmpty)
        .toList(growable: false);
    _logBrandCounts('local cached', brands);
    return brands;
  }

  Future<({List<BrandModel> brands, bool fromFallback})>
  getCachedBrandsWithSource({bool guest = false}) async {
    final scope = await _scopeFor(guest: guest);
    final local = _catalogLocalStore.getBrands(scope: scope);
    final brands = local
        .where((entry) => !_isCategoryHidden(entry))
        .map(BrandModel.fromJson)
        .where((brand) => brand.name.isNotEmpty)
        .toList(growable: false);
    _logBrandCounts('local cached', brands);
    return (brands: brands, fromFallback: true);
  }

  Future<String> _scopeFor({required bool guest}) async {
    if (guest) {
      _lastResolvedScope = 'guest';
      return 'guest';
    }

    final user = await _storageService.getUser();
    if (user == null || user.isGuest) {
      _lastResolvedScope = 'guest';
      return 'guest';
    }

    if (user.id != null) {
      final scope = 'user_${user.id}';
      _lastResolvedScope = scope;
      return scope;
    }

    final username = user.username.trim().isEmpty
        ? 'unknown'
        : user.username.trim();
    final scope = 'user_$username';
    _lastResolvedScope = scope;
    return scope;
  }

  String _homeLayoutCacheKey(String scope) => 'home_layout::$scope';

  @visibleForTesting
  static bool shouldRunFullCatalogSync({
    required bool revisionChanged,
    required bool hasLocalProducts,
    bool coveredByChanges = false,
  }) {
    return !hasLocalProducts || (revisionChanged && !coveredByChanges);
  }

  /// Whether the change feed just brought the local catalogue up to date, so
  /// downloading every page again is unnecessary. Some server edits are not in
  /// the feed, hence a full download is still made once a day.
  static bool changesCoverRevision({
    required Map<String, dynamic>? changes,
    required Object? previousSyncedAt,
    required Object? lastFullSyncAt,
    required DateTime now,
  }) {
    if (changes == null || changes['synced_at'] == previousSyncedAt) {
      return false;
    }
    final complete = (changes['catalog_revision'] ?? '').toString().isNotEmpty;
    final applied = int.tryParse('${changes['applied'] ?? 0}') ?? 0;
    final lastFull = DateTime.tryParse('${lastFullSyncAt ?? ''}');
    return complete &&
        applied > 0 &&
        lastFull != null &&
        now.difference(lastFull) < const Duration(hours: 24);
  }

  List<ProductModel> _loadProductsFromLocal({
    required String scope,
    required int page,
    required int perPage,
    required int? categoryId,
    required String? search,
    required String? brandSlug,
    required String stock,
    String? sortBy,
  }) {
    final local = _catalogLocalStore.getProducts(
      scope: scope,
      page: page,
      perPage: perPage,
      categoryId: categoryId,
      search: search,
      brandSlug: brandSlug,
      stock: stock,
      sortBy: sortBy,
    );
    return _toProductModels(local, context: 'getCachedProducts:local');
  }

  List<ProductModel> _searchProductsFromLocal({
    required String scope,
    required ProductSearchQuery query,
  }) {
    final rawBrandSlug = query.extraParams['brand_slug'];
    final brandSlug = rawBrandSlug?.toString().trim();
    final local = _catalogLocalStore.getProducts(
      scope: scope,
      page: query.page,
      perPage: query.perPage,
      categoryId: query.categoryIds.isEmpty ? null : query.categoryIds.first,
      search: query.search,
      brandSlug: brandSlug?.isEmpty ?? true ? null : brandSlug,
      stock: query.stockStatus == 'any' ? 'all' : query.stockStatus,
      sortBy: _mapSortOption(query.sortOption),
    );
    return _toProductModels(local, context: 'searchProductsFromLocal:local');
  }

  String _mapSortOption(ProductSortOption option) {
    switch (option) {
      case ProductSortOption.defaultOrder:
        return 'default';
      case ProductSortOption.priceLowToHigh:
        return 'price_asc';
      case ProductSortOption.priceHighToLow:
        return 'price_desc';
    }
  }

  bool _shouldRequestInStockFirst({required String stock}) {
    final normalized = stock.trim().toLowerCase();
    return normalized.isEmpty ||
        normalized == 'all' ||
        normalized == 'any' ||
        normalized == 'instock';
  }

  bool _isAllStock(String stock) {
    final normalized = stock.trim().toLowerCase();
    return normalized.isEmpty || normalized == 'all' || normalized == 'any';
  }

  String? _normalizeBrandSlug(String? value) {
    final normalized = value?.trim();
    if (normalized == null || normalized.isEmpty) {
      return null;
    }
    return normalized;
  }

  bool _hasBrandScopeParam(Map<String, dynamic> params) {
    return _brandScopeFromParams(params) != null;
  }

  String? _brandScopeFromParams(Map<String, dynamic> params) {
    final raw = params['brand_slug'];
    final normalized = raw?.toString().trim();
    if (normalized == null || normalized.isEmpty) {
      return null;
    }
    return normalized;
  }

  bool _isPlainDefaultBrandQuery(ProductSearchQuery query) {
    final extraKeys = query.extraParams.keys
        .map((key) => key.trim().toLowerCase())
        .where((key) => key.isNotEmpty)
        .toSet();
    return query.sortOption == ProductSortOption.defaultOrder &&
        query.search.trim().isEmpty &&
        query.categoryIds.isEmpty &&
        query.minPrice == null &&
        query.maxPrice == null &&
        query.attributeFilter == null &&
        _isAllStock(query.stockStatus) &&
        extraKeys.difference(const <String>{'brand_slug'}).isEmpty;
  }

  Iterable<int> _rawProductIds(List<Map<String, dynamic>> products) {
    return products.map((raw) => _intFrom(raw['id'])).whereType<int>();
  }

  String _idsForLog(Iterable<int> ids) {
    const maxIds = 30;
    final values = ids.take(maxIds).toList(growable: false);
    final suffix = ids.length > maxIds ? ', ...' : '';
    return '[${values.join(',')}$suffix]';
  }

  void _logCategoryCounts(String source, List<CategoryModel> categories) {
    if (!kDebugMode) return;
    debugPrint(
      '[CATALOG_COUNTS] $source categories=${_categoryCountsForLog(categories)}',
    );
  }

  void _logBrandCounts(String source, List<BrandModel> brands) {
    if (!kDebugMode) return;
    debugPrint('[CATALOG_COUNTS] $source brands=${_brandCountsForLog(brands)}');
  }

  String _categoryCountsForLog(List<CategoryModel> categories) {
    const maxItems = 30;
    final values = categories
        .take(maxItems)
        .map((category) => '${category.id}:${category.count}')
        .toList(growable: false);
    final suffix = categories.length > maxItems ? ', ...' : '';
    return '[${values.join(',')}$suffix]';
  }

  String _brandCountsForLog(List<BrandModel> brands) {
    const maxItems = 30;
    final values = brands
        .take(maxItems)
        .map((brand) => '${brand.slug}:${brand.count}')
        .toList(growable: false);
    final suffix = brands.length > maxItems ? ', ...' : '';
    return '[${values.join(',')}$suffix]';
  }

  Future<Map<String, dynamic>> _userScopeQuery({required bool guest}) async {
    if (guest) return const <String, dynamic>{};

    final user = await _storageService.getUser();
    if (user == null || user.isGuest) {
      return const <String, dynamic>{};
    }

    final group = user.group.trim();
    final currency = AppCurrencies.normalizeCode(user.currency);

    return <String, dynamic>{
      if (group.isNotEmpty) 'user_group': group,
      'currency': currency,
    };
  }

  Options _requestOptions({
    required bool skipAuth,
    CachePolicy? cachePolicy,
    Duration? maxStale,
  }) {
    return _dioClient.buildOptions(
      skipAuth: skipAuth,
      cachePolicy: cachePolicy,
      maxStale: maxStale,
    );
  }

  bool _isCategoryHidden(Map<String, dynamic> raw) {
    const hideKeys = <String>[
      'dms_hide_in_app',
      'lpco_hide_in_app',
      'hide_in_app',
      'is_hidden',
      'hidden',
      'dms_hidden',
      'lpco_hidden',
      'app_hidden',
      'dms_app_hidden',
    ];
    for (final key in hideKeys) {
      if (_isTruthyFlag(raw[key])) {
        return true;
      }
    }

    const visibilityKeys = <String>[
      'visibility',
      'app_visibility',
      'dms_visibility',
    ];
    for (final key in visibilityKeys) {
      final value = '${raw[key] ?? ''}'.trim().toLowerCase();
      if (value.isEmpty) {
        continue;
      }
      if (const <String>{
        'hidden',
        'private',
        'none',
        'disabled',
        'off',
        '0',
        'false',
        'no',
      }.contains(value)) {
        return true;
      }
    }

    const showKeys = <String>[
      'show_in_app',
      'lpco_show_in_app',
      'dms_show_in_app',
    ];
    for (final key in showKeys) {
      if (!raw.containsKey(key)) {
        continue;
      }
      if (!_isTruthyFlag(raw[key])) {
        return true;
      }
    }

    return false;
  }

  bool _isTruthyFlag(dynamic value) {
    if (value is bool) {
      return value;
    }
    if (value is num) {
      return value > 0;
    }

    final normalized = '$value'.trim().toLowerCase();
    if (normalized.isEmpty || normalized == 'null') {
      return false;
    }

    return const <String>{
      '1',
      'true',
      'yes',
      'on',
      'hide',
      'hidden',
      'private',
    }.contains(normalized);
  }

  ProductModel? _tryParseProduct(
    Map<String, dynamic> raw, {
    required String context,
  }) {
    try {
      return ProductModel.fromJson(raw);
    } catch (error, stackTrace) {
      final id = raw['id'];
      if (kDebugMode) {
        debugPrint(
          '[PRODUCT_PARSE_GUARD] failed in $context for product id=$id: $error',
        );
        debugPrintStack(
          label: '[PRODUCT_PARSE_GUARD_STACK]',
          stackTrace: stackTrace,
        );
      }
      return null;
    }
  }

  List<ProductModel> _toProductModels(
    List<Map<String, dynamic>> rawProducts, {
    required String context,
  }) {
    final parsed = <ProductModel>[];
    for (final raw in rawProducts) {
      final model = _tryParseProduct(raw, context: context);
      if (model != null) {
        parsed.add(model);
      }
    }
    return parsed;
  }
}

int? _intFrom(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value.trim());
  return null;
}

(List<Map<String, dynamic>>, CatalogResponseMeta) _extractProductsPage(
  dynamic responseData, {
  required int fallbackPage,
  required int fallbackPerPage,
}) {
  final products = _extractProductsData(responseData);
  Map<String, dynamic> metaMap = const <String, dynamic>{};
  if (responseData is Map) {
    final map = Map<String, dynamic>.from(responseData);
    final rawMeta = map['meta'];
    if (rawMeta is Map) {
      metaMap = Map<String, dynamic>.from(rawMeta);
    }
  }

  final meta = CatalogResponseMeta.fromJson(
    metaMap,
    fallbackPage: fallbackPage,
    fallbackPerPage: fallbackPerPage,
    fallbackCount: products.length,
  );
  return (products, meta);
}

List<Map<String, dynamic>> _extractProductsData(dynamic responseData) {
  final List<Map<String, dynamic>> parsed = <Map<String, dynamic>>[];
  if (responseData is List) {
    for (final item in responseData) {
      if (item is Map<String, dynamic>) {
        parsed.add(Map<String, dynamic>.from(item));
      } else if (item is Map) {
        parsed.add(Map<String, dynamic>.from(item));
      }
    }
    return parsed;
  }

  if (responseData is Map) {
    final map = Map<String, dynamic>.from(responseData);
    final dynamic data = map['items'] ?? map['data'] ?? map['products'];
    if (data is List) {
      for (final item in data) {
        if (item is Map<String, dynamic>) {
          parsed.add(Map<String, dynamic>.from(item));
        } else if (item is Map) {
          parsed.add(Map<String, dynamic>.from(item));
        }
      }
      return parsed;
    }

    if (map.values.every((e) => e is Map)) {
      if (kDebugMode) {
        debugPrint(
          '[API_CONTRACT_WARNING] /dms/v1/products-plus returned map-object payload; applying compatibility normalization.',
        );
      }
      for (final item in map.values) {
        parsed.add(Map<String, dynamic>.from(item as Map));
      }
      return parsed;
    }

    throw const ApiContractException(
      ApiFailure(
        code: 'invalid_products_payload',
        message: 'صيغة بيانات المنتجات غير مدعومة.',
        status: 500,
        endpoint: '/dms/v1/products-plus',
      ),
    );
  }
  throw const ApiContractException(
    ApiFailure(
      code: 'invalid_products_payload',
      message: 'صيغة بيانات المنتجات غير مدعومة.',
      status: 500,
      endpoint: '/dms/v1/products-plus',
    ),
  );
}
