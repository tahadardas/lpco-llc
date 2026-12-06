import 'package:flutter/foundation.dart';
import 'package:lpco_llc/core/network/dio_client.dart';
import 'package:lpco_llc/features/products/data/repositories/product_repository.dart';

class AppRefreshCoordinator {
  final ProductRepository _repository;
  final DioClient _dioClient;

  AppRefreshCoordinator({ProductRepository? repository, DioClient? dioClient})
    : _repository = repository ?? ProductRepository(),
      _dioClient = dioClient ?? DioClient();

  Future<CatalogRefreshResult> refreshCatalog({
    bool forceRemote = false,
    bool guest = true,
  }) async {
    final sw = Stopwatch();
    if (forceRemote) sw.start();
    bool revisionChanged = false;
    String? errorMessage;

    if (forceRemote) {
      try {
        revisionChanged = await _repository.syncCatalogRevision(guest: guest);
        if (kDebugMode) {
          debugPrint(
            '[REFRESH_COORDINATOR] Catalog revision check: changed=$revisionChanged',
          );
        }
      } catch (e) {
        errorMessage = 'فحص نسخة الكتالوج: $e';
        if (kDebugMode) {
          debugPrint('[REFRESH_COORDINATOR] Catalog revision check failed: $e');
        }
      }
    }

    final categoriesRefresh = _captureRefreshError(
      'categories',
      _repository.getCategories(guest: guest, forceRefresh: forceRemote),
    );
    final brandsRefresh = _captureRefreshError(
      'brands',
      _repository.getBrands(guest: guest, forceRefresh: forceRemote),
    );
    final categoriesError = await categoriesRefresh;
    final brandsError = await brandsRefresh;
    errorMessage ??= categoriesError ?? brandsError;

    sw.stop();
    final durationMs = forceRemote ? sw.elapsedMilliseconds : null;
    if (kDebugMode && forceRemote) {
      debugPrint(
        '[REFRESH_COORDINATOR] refreshCatalog completed in ${durationMs}ms '
        'revisionChanged=$revisionChanged',
      );
    }

    return CatalogRefreshResult(
      success: errorMessage == null,
      revisionChanged: revisionChanged,
      errorMessage: errorMessage,
      durationMs: durationMs,
    );
  }

  Future<CatalogRefreshResult> refreshHome({
    bool forceRemote = false,
    bool guest = true,
  }) async {
    final sw = Stopwatch();
    if (forceRemote) sw.start();
    String? errorMessage;

    try {
      final bootstrapped = await _repository.refreshHomeBootstrap(
        guest: guest,
        forceRefresh: forceRemote,
      );
      if (!bootstrapped) {
        await _repository.getHomeBannersData(
          guest: guest,
          forceRefresh: forceRemote,
        );
      }
    } catch (e) {
      errorMessage = 'فشل تحديث الإعلانات: $e';
      if (kDebugMode) {
        debugPrint('[REFRESH_COORDINATOR] Home banners refresh failed: $e');
      }
    }

    sw.stop();
    final durationMs = forceRemote ? sw.elapsedMilliseconds : null;
    if (kDebugMode && forceRemote) {
      debugPrint(
        '[REFRESH_COORDINATOR] refreshHome completed in ${durationMs}ms',
      );
    }

    return CatalogRefreshResult(
      success: errorMessage == null,
      errorMessage: errorMessage,
      durationMs: durationMs,
    );
  }

  Future<CatalogRefreshResult> refreshCurrentScope({
    bool forceRemote = false,
    bool guest = true,
  }) async {
    final sw = Stopwatch();
    if (forceRemote) sw.start();
    bool revisionChanged = false;
    String? errorMessage;

    if (forceRemote) {
      try {
        revisionChanged = await _repository.syncCatalogRevision(guest: guest);
        if (kDebugMode) {
          debugPrint(
            '[REFRESH_COORDINATOR] Catalog revision check on scope refresh: changed=$revisionChanged',
          );
        }
      } catch (e) {
        if (kDebugMode) {
          debugPrint(
            '[REFRESH_COORDINATOR] Catalog revision check on scope refresh failed: $e',
          );
        }
      }
    }

    final bootstrapped = await _repository.refreshHomeBootstrap(
      guest: guest,
      forceRefresh: forceRemote,
    );
    if (!bootstrapped) {
      final categoriesRefresh = _captureRefreshError(
        'categories',
        _repository.getCategories(guest: guest, forceRefresh: forceRemote),
      );
      final brandsRefresh = _captureRefreshError(
        'brands',
        _repository.getBrands(guest: guest, forceRefresh: forceRemote),
      );
      final bannersRefresh = _captureRefreshError(
        'banners',
        _repository.getHomeBannersData(guest: guest, forceRefresh: forceRemote),
      );
      final categoriesError = await categoriesRefresh;
      final brandsError = await brandsRefresh;
      final bannersError = await bannersRefresh;
      errorMessage ??= categoriesError ?? brandsError ?? bannersError;
    }

    sw.stop();
    final durationMs = forceRemote ? sw.elapsedMilliseconds : null;
    if (kDebugMode && forceRemote) {
      debugPrint(
        '[REFRESH_COORDINATOR] refreshCurrentScope completed in ${durationMs}ms '
        'revisionChanged=$revisionChanged',
      );
    }

    return CatalogRefreshResult(
      success: errorMessage == null,
      revisionChanged: revisionChanged,
      errorMessage: errorMessage,
      durationMs: durationMs,
    );
  }

  Future<void> clearHttpCacheIfPossible() async {
    await _dioClient.clearHttpCache();
  }

  Future<bool> checkCatalogVersionChanged({bool guest = true}) async {
    try {
      final changed = await _repository.syncCatalogRevision(guest: guest);
      if (kDebugMode) {
        debugPrint(
          '[REFRESH_COORDINATOR] Background catalog version check: changed=$changed',
        );
      }
      return changed;
    } catch (e) {
      if (kDebugMode) {
        debugPrint(
          '[REFRESH_COORDINATOR] Background catalog version check failed: $e',
        );
      }
      return false;
    }
  }

  Future<String?> _captureRefreshError(
    String section,
    Future<Object?> operation,
  ) async {
    try {
      await operation;
      return null;
    } catch (error) {
      if (kDebugMode) {
        debugPrint('[REFRESH_COORDINATOR] $section refresh failed: $error');
      }
      return 'فشل تحديث $section: $error';
    }
  }
}

class CatalogRefreshResult {
  final bool success;
  final bool revisionChanged;
  final String? errorMessage;
  final int? durationMs;

  const CatalogRefreshResult({
    required this.success,
    this.revisionChanged = false,
    this.errorMessage,
    this.durationMs,
  });
}
