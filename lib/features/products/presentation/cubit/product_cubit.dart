import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lpco_llc/core/config/app_config.dart';
import 'package:lpco_llc/core/network/api_contract.dart';
import 'package:lpco_llc/core/storage/storage_service.dart';
import 'package:lpco_llc/features/products/data/models/brand_model.dart';
import 'package:lpco_llc/features/products/data/models/category_model.dart';
import 'package:lpco_llc/features/products/data/models/product_model.dart';
import 'package:lpco_llc/features/products/data/models/home_banner_model.dart';
import 'package:lpco_llc/features/products/data/repositories/product_repository.dart';

enum ProductStatus { initial, loading, loaded, loadingMore, error }

enum ProductViewMode { grid, list }

class ProductState {
  final ProductStatus status;
  final List<ProductModel> products;
  final List<CategoryModel> categories;
  final List<BrandModel> brands;
  final List<ProductModel> bannerProducts;
  final List<ProductModel> featuredProducts;
  final List<ProductModel> latestProducts;
  final bool featuredLoading;
  final bool latestLoading;
  final String featuredError;
  final String latestError;
  final int page;
  final bool hasMore;
  final String errorMessage;
  final int? selectedCategoryId;
  final String? selectedBrandSlug;
  final String searchQuery;
  final String stockFilter;
  final String sortBy;
  final ProductViewMode viewMode;
  final Set<int> savedProductIds;
  final bool isGuest;
  final String userScope;
  final String homeBannerImageUrl;
  final String homeBannerTitle;
  final String homeBannerSubtitle;
  final String homeBannerButtonLabel;
  final String homeBannerButtonLink;
  final bool homeBannerEnabled;
  final List<int> bannerProductIds;
  final bool initialSyncDone;
  final bool useActiveProductIndex;
  final List<HomeBannerSlideData> homeBanners;

  const ProductState({
    this.status = ProductStatus.initial,
    this.products = const <ProductModel>[],
    this.categories = const <CategoryModel>[],
    this.brands = const <BrandModel>[],
    this.bannerProducts = const <ProductModel>[],
    this.featuredProducts = const <ProductModel>[],
    this.latestProducts = const <ProductModel>[],
    this.featuredLoading = true,
    this.latestLoading = true,
    this.featuredError = '',
    this.latestError = '',
    this.page = 1,
    this.hasMore = true,
    this.errorMessage = '',
    this.selectedCategoryId,
    this.selectedBrandSlug,
    this.searchQuery = '',
    this.stockFilter = 'all',
    this.sortBy = 'default',
    this.viewMode = ProductViewMode.grid,
    this.savedProductIds = const <int>{},
    this.isGuest = true,
    this.userScope = 'guest',
    this.homeBannerImageUrl = '',
    this.homeBannerTitle = '',
    this.homeBannerSubtitle = '',
    this.homeBannerButtonLabel = '',
    this.homeBannerButtonLink = '',
    this.homeBannerEnabled = true,
    this.bannerProductIds = const [],
    this.initialSyncDone = false,
    this.useActiveProductIndex = false,
    this.homeBanners = const <HomeBannerSlideData>[],
  });

  ProductState copyWith({
    ProductStatus? status,
    List<ProductModel>? products,
    List<CategoryModel>? categories,
    List<BrandModel>? brands,
    List<ProductModel>? bannerProducts,
    List<ProductModel>? featuredProducts,
    List<ProductModel>? latestProducts,
    bool? featuredLoading,
    bool? latestLoading,
    String? featuredError,
    String? latestError,
    int? page,
    bool? hasMore,
    String? errorMessage,
    int? selectedCategoryId,
    bool clearSelectedCategoryId = false,
    String? selectedBrandSlug,
    bool clearSelectedBrandSlug = false,
    String? searchQuery,
    String? stockFilter,
    String? sortBy,
    ProductViewMode? viewMode,
    Set<int>? savedProductIds,
    bool? isGuest,
    String? userScope,
    String? homeBannerImageUrl,
    String? homeBannerTitle,
    String? homeBannerSubtitle,
    String? homeBannerButtonLabel,
    String? homeBannerButtonLink,
    bool? homeBannerEnabled,
    List<int>? bannerProductIds,
    bool? initialSyncDone,
    bool? useActiveProductIndex,
    List<HomeBannerSlideData>? homeBanners,
  }) {
    return ProductState(
      status: status ?? this.status,
      products: products ?? this.products,
      categories: categories ?? this.categories,
      brands: brands ?? this.brands,
      bannerProducts: bannerProducts ?? this.bannerProducts,
      featuredProducts: featuredProducts ?? this.featuredProducts,
      latestProducts: latestProducts ?? this.latestProducts,
      featuredLoading: featuredLoading ?? this.featuredLoading,
      latestLoading: latestLoading ?? this.latestLoading,
      featuredError: featuredError ?? this.featuredError,
      latestError: latestError ?? this.latestError,
      page: page ?? this.page,
      hasMore: hasMore ?? this.hasMore,
      errorMessage: errorMessage ?? this.errorMessage,
      selectedCategoryId: clearSelectedCategoryId
          ? null
          : (selectedCategoryId ?? this.selectedCategoryId),
      selectedBrandSlug: clearSelectedBrandSlug
          ? null
          : (selectedBrandSlug ?? this.selectedBrandSlug),
      searchQuery: searchQuery ?? this.searchQuery,
      stockFilter: stockFilter ?? this.stockFilter,
      sortBy: sortBy ?? this.sortBy,
      viewMode: viewMode ?? this.viewMode,
      savedProductIds: savedProductIds ?? this.savedProductIds,
      isGuest: isGuest ?? this.isGuest,
      userScope: userScope ?? this.userScope,
      homeBannerImageUrl: homeBannerImageUrl ?? this.homeBannerImageUrl,
      homeBannerTitle: homeBannerTitle ?? this.homeBannerTitle,
      homeBannerSubtitle: homeBannerSubtitle ?? this.homeBannerSubtitle,
      homeBannerButtonLabel:
          homeBannerButtonLabel ?? this.homeBannerButtonLabel,
      homeBannerButtonLink: homeBannerButtonLink ?? this.homeBannerButtonLink,
      homeBannerEnabled: homeBannerEnabled ?? this.homeBannerEnabled,
      bannerProductIds: bannerProductIds ?? this.bannerProductIds,
      initialSyncDone: initialSyncDone ?? this.initialSyncDone,
      useActiveProductIndex:
          useActiveProductIndex ?? this.useActiveProductIndex,
      homeBanners: homeBanners ?? this.homeBanners,
    );
  }
}

class ProductCubit extends Cubit<ProductState> {
  final ProductRepository _repository;
  final StorageService _storageService;
  Timer? _debounce;
  bool _isSyncing = false;
  int _requestId = 0;

  ProductCubit({ProductRepository? repository, StorageService? storageService})
    : _repository = repository ?? ProductRepository(),
      _storageService = storageService ?? StorageService(),
      super(const ProductState());

  void setScope({required String userScope, required bool isGuest}) {
    if (state.userScope == userScope && state.isGuest == isGuest) {
      return;
    }

    _requestId++;

    final savedIds = _storageService.getSavedProductIds(userScope).toSet();
    emit(
      state.copyWith(
        userScope: userScope,
        isGuest: isGuest,
        savedProductIds: savedIds,
        status: ProductStatus.initial,
        products: const <ProductModel>[],
        categories: const <CategoryModel>[],
        brands: const <BrandModel>[],
        bannerProducts: const <ProductModel>[],
        featuredProducts: const <ProductModel>[],
        latestProducts: const <ProductModel>[],
        featuredLoading: true,
        latestLoading: true,
        featuredError: '',
        latestError: '',
        initialSyncDone: false,
      ),
    );
  }

  Future<void> initialize({bool forceRefresh = false}) async {
    final runId = ++_requestId;
    _isSyncing = true;

    if (state.status == ProductStatus.loading) {
      emit(state.copyWith(initialSyncDone: false));
    }

    try {
      await _emitCachedSections(runId);
      if (!_isCurrent(runId)) return;

      _logBrandOrder(
        'ui ids before remote=${_idsForLog(state.products)}',
        brandSlug: state.selectedBrandSlug,
      );
      _logBrandOrder(
        'request brand=${state.selectedBrandSlug?.trim()} page=1 sortBy=${state.sortBy}',
        brandSlug: state.selectedBrandSlug,
      );
      final productsPageFuture = _optional(
        _repository.getProductsPage(
          page: 1,
          categoryId: state.selectedCategoryId,
          search: state.searchQuery.isEmpty ? null : state.searchQuery,
          brandSlug: state.selectedBrandSlug,
          stock: state.stockFilter,
          orderBy: _mapOrderBy(state.sortBy),
          order: _mapOrder(state.sortBy),
          guest: state.isGuest,
          forceRefresh: forceRefresh,
        ),
      );
      final categoriesFuture = _optional(
        _repository.getCategories(
          guest: state.isGuest,
          forceRefresh: forceRefresh,
        ),
      );
      final brandsFuture = _optional(
        _repository.getBrands(guest: state.isGuest, forceRefresh: forceRefresh),
      );
      final bannersFuture = _optional(
        _repository.getHomeBannersData(
          guest: state.isGuest,
          forceRefresh: forceRefresh,
        ),
      );
      final layoutFuture = _optional(
        _repository.getHomeLayoutConfig(
          guest: state.isGuest,
          forceRefresh: forceRefresh,
        ),
      );

      final productsApply = () async {
        final productsPage = await productsPageFuture;
        if (!_isCurrent(runId) || productsPage == null) return;
        final remoteProducts = productsPage.products;
        _logBrandOrder(
          'remote ids=${_idsForLog(remoteProducts)}',
          brandSlug: state.selectedBrandSlug,
        );
        emit(
          state.copyWith(
            status: ProductStatus.loaded,
            products: remoteProducts,
            page: 1,
            hasMore: productsPage.meta.hasMore,
            errorMessage: '',
            initialSyncDone: true,
            useActiveProductIndex: true,
          ),
        );
      }();
      final categoriesApply = () async {
        final categories = await categoriesFuture;
        if (!_isCurrent(runId) || categories == null) return;
        emit(state.copyWith(categories: categories));
      }();
      final brandsApply = () async {
        final brands = await brandsFuture;
        if (!_isCurrent(runId) || brands == null) return;
        emit(state.copyWith(brands: brands));
      }();
      final bannersApply = () async {
        final remoteBannersList = await bannersFuture;
        if (!_isCurrent(runId) || remoteBannersList == null) return;
        final bannerData = _bannerDataFromSlides(remoteBannersList);
        emit(
          state.copyWith(
            homeBannerImageUrl: bannerData.imageUrl,
            homeBannerTitle: bannerData.title,
            homeBannerSubtitle: bannerData.subtitle,
            homeBannerButtonLabel: bannerData.buttonLabel,
            homeBannerButtonLink: bannerData.buttonLink,
            homeBannerEnabled: bannerData.enabled,
            bannerProductIds: bannerData.productIds,
            homeBanners: remoteBannersList,
          ),
        );
      }();
      final homeSectionsApply = () async {
        final homeLayout = await layoutFuture;
        if (!_isCurrent(runId)) return;
        if (homeLayout == null) {
          _finishHomeSectionsWithError(
            runId,
            'تعذر تحميل منتجات الواجهة الرئيسية.',
          );
          return;
        }
        await _refreshHomeProductSections(
          runId: runId,
          layout: homeLayout,
          fallbackSliderIds: state.bannerProductIds,
          forceRefresh: forceRefresh,
        );
      }();

      await Future.wait<void>(<Future<void>>[
        productsApply,
        categoriesApply,
        brandsApply,
        bannersApply,
        homeSectionsApply,
      ]);

      // These compatibility/snapshot probes are maintenance work. Running
      // them after the visible home sections prevents missing or slow v2
      // endpoints from blocking the products the user is waiting to see.
      await _optional(_repository.syncCatalogRevision(guest: state.isGuest));
      if (!_isCurrent(runId)) return;
      await _optional(
        _repository.refreshHomeBootstrap(
          guest: state.isGuest,
          forceRefresh: forceRefresh,
        ),
      );
    } catch (e) {
      if (_isCurrent(runId) && state.products.isEmpty) {
        emit(
          state.copyWith(
            status: ProductStatus.error,
            errorMessage: ApiContract.safeMessageFromException(e),
          ),
        );
      }
    } finally {
      if (_isCurrent(runId)) _isSyncing = false;
    }
  }

  Future<void> _emitCachedSections(int runId) async {
    final cachedProducts = await _optional(
      _repository.getCachedProducts(
        page: 1,
        perPage: AppConfig.productsPerPage,
        categoryId: state.selectedCategoryId,
        search: state.searchQuery.isEmpty ? null : state.searchQuery,
        brandSlug: state.selectedBrandSlug,
        stock: state.stockFilter,
        sortBy: state.sortBy,
        guest: state.isGuest,
      ),
    );
    if (!_isCurrent(runId)) return;
    if (cachedProducts != null && cachedProducts.isNotEmpty) {
      _logBrandOrder(
        'local cached ids=${_idsForLog(cachedProducts)}',
        brandSlug: state.selectedBrandSlug,
      );
      emit(
        state.copyWith(
          status: ProductStatus.loaded,
          products: cachedProducts,
          page: 1,
          hasMore: cachedProducts.length >= AppConfig.productsPerPage,
          useActiveProductIndex: true,
        ),
      );
    } else if (state.products.isEmpty) {
      emit(state.copyWith(status: ProductStatus.loading));
    }

    final cachedCategories = await _optional(
      _repository.getCachedCategories(guest: state.isGuest),
    );
    if (!_isCurrent(runId)) return;
    if (cachedCategories != null && cachedCategories.isNotEmpty) {
      emit(state.copyWith(categories: cachedCategories));
    }

    final cachedBrands = await _optional(
      _repository.getCachedBrands(guest: state.isGuest),
    );
    if (!_isCurrent(runId)) return;
    if (cachedBrands != null && cachedBrands.isNotEmpty) {
      emit(state.copyWith(brands: cachedBrands));
    }

    final cachedBanners = await _optional(
      _repository.getCachedHomeBannersData(guest: state.isGuest),
    );
    if (!_isCurrent(runId)) return;
    if (cachedBanners != null) {
      final bannerData = _bannerDataFromSlides(cachedBanners);
      emit(
        state.copyWith(
          homeBannerImageUrl: bannerData.imageUrl,
          homeBannerTitle: bannerData.title,
          homeBannerSubtitle: bannerData.subtitle,
          homeBannerButtonLabel: bannerData.buttonLabel,
          homeBannerButtonLink: bannerData.buttonLink,
          homeBannerEnabled: bannerData.enabled,
          bannerProductIds: bannerData.productIds,
          homeBanners: cachedBanners,
        ),
      );
    }

    final cachedLayout = await _optional(
      _repository.getCachedHomeLayoutConfig(guest: state.isGuest),
    );
    if (!_isCurrent(runId) || cachedLayout == null) return;

    final cachedIds = <int>{
      ...cachedLayout.sliderProductIds,
      ...cachedLayout.featuredProductIds,
      ...cachedLayout.latestProductIds,
    }.toList(growable: false);
    final cachedById = await _optional(
      _repository.getCachedProductsByIds(cachedIds, guest: state.isGuest),
    );
    if (!_isCurrent(runId)) return;
    final byId = <int, ProductModel>{
      for (final product in cachedById ?? const <ProductModel>[])
        product.id: product,
    };

    var cachedFeatured = cachedLayout.featuredProductIds
        .map((id) => byId[id])
        .whereType<ProductModel>()
        .toList(growable: false);
    if (cachedLayout.featuredProductIds.isEmpty) {
      cachedFeatured = (cachedProducts ?? const <ProductModel>[])
          .where((product) => product.isFeatured)
          .toList(growable: false);
    }

    var cachedLatest = cachedLayout.latestProductIds
        .map((id) => byId[id])
        .whereType<ProductModel>()
        .toList(growable: false);
    if (cachedLayout.latestProductIds.isEmpty &&
        cachedLayout.latestMode == 'auto') {
      cachedLatest =
          await _optional(
            _repository.getCachedProducts(
              page: 1,
              perPage: 12,
              sortBy: 'newest',
              guest: state.isGuest,
            ),
          ) ??
          const <ProductModel>[];
    }
    if (!_isCurrent(runId)) return;

    final sliderIds = cachedLayout.sliderProductIds.isNotEmpty
        ? cachedLayout.sliderProductIds
        : state.bannerProductIds;
    final cachedSlider = sliderIds
        .map((id) => byId[id])
        .whereType<ProductModel>()
        .toList(growable: false);
    final hasCachedHomeSections =
        cachedFeatured.isNotEmpty || cachedLatest.isNotEmpty;
    emit(
      state.copyWith(
        bannerProducts: cachedSlider,
        featuredProducts: cachedFeatured,
        latestProducts: cachedLatest,
        featuredLoading:
            cachedFeatured.isEmpty &&
            cachedLayout.featuredProductIds.isNotEmpty,
        latestLoading:
            cachedLatest.isEmpty &&
            (cachedLayout.latestMode == 'auto' ||
                cachedLayout.latestProductIds.isNotEmpty),
        featuredError: '',
        latestError: '',
        initialSyncDone: state.initialSyncDone || hasCachedHomeSections,
      ),
    );
  }

  Future<void> _refreshHomeProductSections({
    required int runId,
    required HomeLayoutConfig layout,
    required List<int> fallbackSliderIds,
    required bool forceRefresh,
  }) async {
    final sliderIds = layout.sliderProductIds.isNotEmpty
        ? layout.sliderProductIds
        : fallbackSliderIds;
    final hasFeaturedRequest = layout.featuredProductIds.isNotEmpty;
    final hasLatestRequest =
        layout.latestProductIds.isNotEmpty || layout.latestMode == 'auto';
    emit(
      state.copyWith(
        featuredLoading: hasFeaturedRequest && state.featuredProducts.isEmpty,
        latestLoading: hasLatestRequest && state.latestProducts.isEmpty,
        featuredError: '',
        latestError: '',
      ),
    );

    final sliderRefresh = () async {
      if (sliderIds.isEmpty) {
        if (_isCurrent(runId)) {
          emit(state.copyWith(bannerProducts: const <ProductModel>[]));
        }
        return;
      }
      try {
        final products = await _repository.getProductsByIds(
          sliderIds,
          guest: state.isGuest,
          includeGallery: false,
          forceRefresh: forceRefresh,
        );
        if (_isCurrent(runId)) {
          emit(state.copyWith(bannerProducts: products));
        }
      } catch (_) {
        // The visual banner remains usable without its optional product link.
      }
    }();

    final featuredRefresh = () async {
      if (!hasFeaturedRequest) {
        if (_isCurrent(runId)) {
          emit(
            state.copyWith(
              featuredProducts: const <ProductModel>[],
              featuredLoading: false,
              featuredError: '',
            ),
          );
        }
        return;
      }
      try {
        final products = await _repository.getProductsByIds(
          layout.featuredProductIds,
          guest: state.isGuest,
          includeGallery: false,
          forceRefresh: forceRefresh,
          bypassHttpCache: true,
        );
        if (_isCurrent(runId)) {
          emit(
            state.copyWith(
              featuredProducts: products,
              featuredLoading: false,
              featuredError: '',
            ),
          );
        }
      } catch (error) {
        if (_isCurrent(runId)) {
          emit(
            state.copyWith(
              featuredLoading: false,
              featuredError: ApiContract.safeMessageFromException(error),
            ),
          );
        }
      }
    }();

    final latestRefresh = () async {
      if (!hasLatestRequest) {
        if (_isCurrent(runId)) {
          emit(
            state.copyWith(
              latestProducts: const <ProductModel>[],
              latestLoading: false,
              latestError: '',
            ),
          );
        }
        return;
      }
      try {
        late final List<ProductModel> products;
        if (layout.latestProductIds.isNotEmpty) {
          products = await _repository.getProductsByIds(
            layout.latestProductIds,
            guest: state.isGuest,
            includeGallery: false,
            forceRefresh: forceRefresh,
            bypassHttpCache: true,
          );
        } else {
          final latestPage = await _repository.getProductsPage(
            page: 1,
            perPage: 12,
            orderBy: 'date',
            order: 'desc',
            guest: state.isGuest,
            forceRefresh: forceRefresh,
            bypassHttpCache: true,
          );
          products = latestPage.products;
        }
        if (_isCurrent(runId)) {
          emit(
            state.copyWith(
              latestProducts: products,
              latestLoading: false,
              latestError: '',
            ),
          );
        }
      } catch (error) {
        if (_isCurrent(runId)) {
          emit(
            state.copyWith(
              latestLoading: false,
              latestError: ApiContract.safeMessageFromException(error),
            ),
          );
        }
      }
    }();

    await Future.wait<void>(<Future<void>>[
      sliderRefresh,
      featuredRefresh,
      latestRefresh,
    ]);
    if (_isCurrent(runId)) {
      emit(state.copyWith(initialSyncDone: true));
    }
  }

  void _finishHomeSectionsWithError(int runId, String message) {
    if (!_isCurrent(runId)) return;
    emit(
      state.copyWith(
        featuredLoading: false,
        latestLoading: false,
        featuredError: message,
        latestError: message,
        initialSyncDone: true,
      ),
    );
  }

  Future<T?> _optional<T>(Future<T> operation) async {
    try {
      return await operation;
    } catch (_) {
      return null;
    }
  }

  bool _isCurrent(int runId) => !isClosed && runId == _requestId;

  HomeBannerData _bannerDataFromSlides(List<HomeBannerSlideData> slides) {
    if (slides.isEmpty) return const HomeBannerData.empty();
    final first = slides.first;
    return HomeBannerData(
      enabled: first.enabled,
      imageUrl: first.imageUrl,
      title: first.title,
      subtitle: first.subtitle,
      buttonLabel: first.buttonLabel,
      buttonLink: first.buttonLink,
      productIds: first.productIds,
    );
  }

  Future<void> loadMore() async {
    if (state.status == ProductStatus.loadingMore ||
        !state.hasMore ||
        _isSyncing) {
      return;
    }

    emit(state.copyWith(status: ProductStatus.loadingMore));

    try {
      final nextPage = state.page + 1;
      _logBrandOrder(
        'request brand=${state.selectedBrandSlug?.trim()} page=$nextPage sortBy=${state.sortBy}',
        brandSlug: state.selectedBrandSlug,
      );
      final nextPageResult = await _repository.getProductsPage(
        page: nextPage,
        categoryId: state.selectedCategoryId,
        search: state.searchQuery.isEmpty ? null : state.searchQuery,
        brandSlug: state.selectedBrandSlug,
        stock: state.stockFilter,
        orderBy: _mapOrderBy(state.sortBy),
        order: _mapOrder(state.sortBy),
        guest: state.isGuest,
      );
      final nextItems = nextPageResult.products;
      _logBrandOrder(
        'remote ids=${_idsForLog(nextItems)}',
        brandSlug: state.selectedBrandSlug,
      );

      // Deduplicate by ID
      final existingIds = state.products.map((p) => p.id).toSet();
      final deduped = nextItems
          .where((p) => !existingIds.contains(p.id))
          .toList();
      final merged = [...state.products, ...deduped];

      emit(
        state.copyWith(
          status: ProductStatus.loaded,
          products: merged,
          page: nextPage,
          hasMore: nextPageResult.meta.hasMore,
        ),
      );
      _logBrandOrder(
        'ui ids after remote=${_idsForLog(merged)}',
        brandSlug: state.selectedBrandSlug,
      );
    } catch (e) {
      emit(
        state.copyWith(status: ProductStatus.loaded),
      ); // Silently fail load more if we have data
    }
  }

  Future<void> setCategory(int? categoryId) async {
    if (state.selectedCategoryId == categoryId) return;
    emit(
      state.copyWith(
        selectedCategoryId: categoryId,
        clearSelectedCategoryId: categoryId == null,
        products: [],
        status: ProductStatus.loading,
      ),
    );
    await initialize();
  }

  Future<void> setSortBy(String sortBy) async {
    if (state.sortBy == sortBy) return;
    emit(
      state.copyWith(
        sortBy: sortBy,
        products: [],
        status: ProductStatus.loading,
      ),
    );
    await initialize();
  }

  void setSearch(String value) {
    _debounce?.cancel();
    emit(state.copyWith(searchQuery: value));
    _debounce = Timer(const Duration(milliseconds: 500), () => initialize());
  }

  Future<void> refreshBrands() async {
    final scope = state.userScope;
    final guest = state.isGuest;
    final brands = await _repository.getBrands(guest: guest, forceRefresh: true);
    if (isClosed || scope != state.userScope || guest != state.isGuest) return;
    emit(state.copyWith(brands: brands));
  }

  Future<void> refresh({bool forceRemote = true}) async {
    if (kDebugMode) {
      debugPrint('[PRODUCT_CUBIT] refresh forceRemote=$forceRemote');
    }
    emit(
      state.copyWith(
        page: 1,
        status: ProductStatus.loading,
        initialSyncDone: false,
        featuredLoading: state.featuredProducts.isEmpty,
        latestLoading: state.latestProducts.isEmpty,
        featuredError: '',
        latestError: '',
      ),
    );
    await initialize(forceRefresh: forceRemote);
  }

  bool isSaved(int productId) => state.savedProductIds.contains(productId);

  Future<Set<int>> getCategoryIdsForBrand(String brandSlug) {
    return _repository.getCategoryIdsForBrand(brandSlug);
  }

  /// Returns category IDs for a brand from the local cache synchronously.
  /// Used for UI filtering when the index is already loaded.
  Set<int> getActiveCategoryIdsForBrand(String brandSlug) {
    // Only return if we have reasonable confidence the index is ready
    if (!state.useActiveProductIndex) return {};
    return _repository.getActiveCategoryIdsForBrand(
      brandSlug,
      scope: state.userScope,
    );
  }

  Future<List<ProductModel>> loadSavedProducts() async {
    final persistedSavedIds = _storageService
        .getSavedProductIds(state.userScope)
        .toSet();
    final savedIds = <int>{...state.savedProductIds, ...persistedSavedIds};
    emit(state.copyWith(savedProductIds: savedIds));

    if (savedIds.isEmpty) return [];

    try {
      final products = await _repository.getProductsByIds(
        savedIds.toList(),
        guest: state.isGuest,
        includeGallery: true,
      );
      return products;
    } catch (e) {
      if (kDebugMode) {
        print('[SAVES_ERROR] Error loading saved products: $e');
      }
      return [];
    }
  }

  String? _mapOrderBy(String sortBy) {
    if (sortBy == 'price_asc' || sortBy == 'price_desc') return 'price';
    if (sortBy == 'newest') return 'date';
    return null;
  }

  String? _mapOrder(String sortBy) {
    if (sortBy == 'price_asc') return 'asc';
    if (sortBy == 'price_desc' || sortBy == 'newest') return 'desc';
    return null;
  }

  void _logBrandOrder(String message, {required String? brandSlug}) {
    if (!kDebugMode) {
      return;
    }
    final normalized = brandSlug?.trim();
    if (normalized == null || normalized.isEmpty || state.sortBy != 'default') {
      return;
    }
    debugPrint('[BRAND_ORDER] $message');
  }

  String _idsForLog(List<ProductModel> products) {
    const maxIds = 30;
    final ids = products.take(maxIds).map((product) => product.id).toList();
    final suffix = products.length > maxIds ? ', ...' : '';
    return '[${ids.join(',')}$suffix]';
  }

  // ... toggleSaved and other UI-only methods remain same ...
  Future<void> toggleSaved(int productId) async {
    final next = Set<int>.from(state.savedProductIds);
    if (next.contains(productId)) {
      next.remove(productId);
    } else {
      next.add(productId);
    }
    emit(state.copyWith(savedProductIds: next));
    await _storageService.saveSavedProductIds(state.userScope, next.toList());
  }

  @override
  Future<void> close() {
    _debounce?.cancel();
    _requestId++;
    return super.close();
  }
}
