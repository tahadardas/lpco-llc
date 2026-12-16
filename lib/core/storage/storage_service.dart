import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';

import 'package:lpco_llc/core/session/network_session_context.dart';
import 'package:lpco_llc/features/auth/data/models/user_model.dart';

class StorageService {
  static final StorageService _instance = StorageService._internal();

  factory StorageService() => _instance;

  StorageService._internal();

  static const int currentSchemaVersion = 3;

  late final FlutterSecureStorage secureStorage;
  late final SharedPreferences sharedPreferences;
  bool _initialized = false;

  // Box Names
  static const String dbMetaBoxName = 'local_db_meta';
  static const String cartBoxName = 'cart_box';
  static const String behaviorBoxName = 'behavior_box';
  static const String settingsBoxName = 'settings_box';
  static const String recentSearchesBoxName = 'recent_searches';
  static const String sessionBoxName = 'session_box';
  static const String catalogBoxName = 'catalog_box';
  static const String ordersBoxName = 'orders_box';
  static const String syncQueueBoxName = 'sync_queue_box';
  static const String syncMetaBoxName = 'sync_meta_box';
  static const String searchIndexBoxName = 'search_index_box';

  static const String _tokenKey = 'auth_token';
  static const String _userIdKey = 'user_id';
  static const String _userKey = 'current_user';
  static const String _deviceTokenKey = 'device_token';
  static const String _savedProductsPrefix = 'saved_products_';
  static const String _lastRouteKey = 'last_route_state';
  static const String _recentSearchesKey = 'terms';
  static const String _sessionMetaKey = 'session_metadata';
  static const String _schemaVersionKey = 'schema_version';
  static const String _httpCacheSanitizationPendingKey =
      'http_cache_sanitization_pending';
  static const Set<String> _legacySessionSecretKeys = <String>{
    'access_token',
    'authorization',
    'jwt',
    'refresh_token',
    'token',
  };
  static const Set<String> _userScopedKeyPrefixes = <String>{
    'app_lock',
    'b',
    'c',
    'cart',
    'catalog',
    'catalog_changes',
    'home_layout',
    'idx_b_all',
    'idx_c_all',
    'idx_p_all',
    'idx_p_brand',
    'idx_p_brand_order',
    'idx_p_cat',
    'idx_p_feat',
    'idx_s',
    'idx_s_all',
    'o_keys',
    'o_rec',
    'orders',
    'p',
    'p_ids',
    'terms',
  };

  Future<void> init() async {
    if (_initialized) {
      return;
    }

    // 1. Initialize Hive
    await Hive.initFlutter();

    // Open necessary boxes
    await Hive.openBox(dbMetaBoxName);
    await Hive.openBox(cartBoxName);
    await Hive.openBox(behaviorBoxName);
    await Hive.openBox(settingsBoxName);
    await Hive.openBox(recentSearchesBoxName);
    await Hive.openBox(sessionBoxName);
    await Hive.openBox(catalogBoxName);
    await Hive.openBox(ordersBoxName);
    await Hive.openBox(syncQueueBoxName);
    await Hive.openBox(syncMetaBoxName);
    await Hive.openBox(searchIndexBoxName);
    await _runMigrations();

    // 2. Initialize Secure Storage
    secureStorage = const FlutterSecureStorage(
      iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock),
    );

    // 3. Initialize Shared Preferences
    sharedPreferences = await SharedPreferences.getInstance();
    _initialized = true;
  }

  Future<void> _runMigrations() async {
    final meta = dbMetaBox;
    final version = meta.get(_schemaVersionKey);
    final previousVersion = version is int ? version : 0;

    if (previousVersion < 1) {
      // Initial baseline migration slot.
    }

    if (previousVersion < 2) {
      // Move legacy cart payload to scoped guest key.
      final rawLegacy = cartBox.get('local_cart');
      if (rawLegacy != null && cartBox.get(cartScopeKey('guest')) == null) {
        await cartBox.put(cartScopeKey('guest'), rawLegacy);
      }
    }

    if (previousVersion < 3) {
      final rawMetadata = sessionBox.get(_sessionMetaKey);
      if (rawMetadata is String && rawMetadata.isNotEmpty) {
        try {
          final decoded = jsonDecode(rawMetadata);
          if (decoded is Map) {
            final sanitized = sanitizeSessionMetadata(
              Map<String, dynamic>.from(decoded),
            );
            if (sanitized.length != decoded.length) {
              await sessionBox.put(_sessionMetaKey, jsonEncode(sanitized));
            }
          }
        } catch (_) {
          // Keep malformed metadata for a later explicit recovery path.
        }
      }
      await meta.put(_httpCacheSanitizationPendingKey, true);
    }

    await meta.put(_schemaVersionKey, currentSchemaVersion);
  }

  static Map<String, dynamic> sanitizeSessionMetadata(
    Map<String, dynamic> metadata,
  ) {
    return Map<String, dynamic>.from(metadata)..removeWhere(
      (key, _) => _legacySessionSecretKeys.contains(key.toLowerCase()),
    );
  }

  bool get isHttpCacheSanitizationPending =>
      dbMetaBox.get(_httpCacheSanitizationPendingKey) == true;

  Future<void> markHttpCacheSanitized() async {
    await dbMetaBox.put(_httpCacheSanitizationPendingKey, false);
  }

  String cartScopeKey(String userScope) {
    final normalized = userScope.trim().isEmpty ? 'guest' : userScope.trim();
    return 'cart::$normalized';
  }

  String recentSearchesScopeKey(String userScope) {
    final normalized = userScope.trim().isEmpty ? 'guest' : userScope.trim();
    return '$_recentSearchesKey::$normalized';
  }

  Future<void> writeSecure(String key, String value) async {
    await secureStorage.write(key: key, value: value);
  }

  Future<String?> readSecure(String key) async {
    return secureStorage.read(key: key);
  }

  Future<void> deleteSecure(String key) async {
    await secureStorage.delete(key: key);
  }

  Future<void> saveToken(String token) async {
    await secureStorage.write(key: _tokenKey, value: token);
  }

  Future<String?> getToken() async {
    return await secureStorage.read(key: _tokenKey);
  }

  Future<void> deleteToken() async {
    await secureStorage.delete(key: _tokenKey);
  }

  Future<void> saveUserId(String userId) async {
    await secureStorage.write(key: _userIdKey, value: userId);
  }

  Future<String?> getUserId() async {
    return secureStorage.read(key: _userIdKey);
  }

  Future<void> deleteUserId() async {
    await secureStorage.delete(key: _userIdKey);
  }

  Future<void> saveUser(UserModel user) async {
    await secureStorage.write(key: _userKey, value: jsonEncode(user.toJson()));
  }

  Future<UserModel?> getUser() async {
    final raw = await secureStorage.read(key: _userKey);
    if (raw == null || raw.isEmpty) {
      return null;
    }

    try {
      return UserModel.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  Future<void> deleteUser() async {
    await secureStorage.delete(key: _userKey);
  }

  Future<void> clearAuth() async {
    await Future.wait([deleteToken(), deleteUserId(), deleteUser()]);
  }

  Future<void> saveSessionMetadata(Map<String, dynamic> payload) async {
    await sessionBox.put(_sessionMetaKey, jsonEncode(payload));
  }

  Map<String, dynamic>? getSessionMetadata() {
    final raw = sessionBox.get(_sessionMetaKey);
    if (raw is! String || raw.isEmpty) {
      return null;
    }
    try {
      return jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  Future<void> clearSessionMetadata() async {
    await sessionBox.delete(_sessionMetaKey);
  }

  Future<void> saveDeviceToken(String token) async {
    await secureStorage.write(key: _deviceTokenKey, value: token);
    NetworkSessionContext.instance.updateDeviceToken(token);
  }

  Future<String?> getDeviceToken() async {
    return secureStorage.read(key: _deviceTokenKey);
  }

  Future<void> deleteDeviceToken() async {
    await secureStorage.delete(key: _deviceTokenKey);
    NetworkSessionContext.instance.updateDeviceToken(null);
  }

  Future<void> clearUserScopedData(String userScope) async {
    final scope = userScope.trim();
    if (scope.isEmpty || scope == 'guest') {
      throw ArgumentError.value(
        userScope,
        'userScope',
        'A user scope is required',
      );
    }

    await Future.wait<dynamic>(<Future<dynamic>>[
      _deleteBoxKeysForScope(cartBox, scope),
      _deleteBoxKeysForScope(behaviorBox, scope),
      _deleteBoxKeysForScope(settingsBox, scope),
      _deleteBoxKeysForScope(recentSearchesBox, scope),
      _deleteBoxKeysForScope(catalogBox, scope),
      _deleteBoxKeysForScope(ordersBox, scope),
      _deleteBoxKeysForScope(syncMetaBox, scope),
      _deleteBoxKeysForScope(searchIndexBox, scope),
      sharedPreferences.remove('$_savedProductsPrefix$scope'),
      clearLastRouteState(),
    ]);
    await _clearSyncQueueForScope(scope);
  }

  Future<void> _deleteBoxKeysForScope(Box box, String scope) async {
    final matchingKeys = box.keys
        .where((key) => userScopedKeyBelongsToScope(key, scope))
        .toList(growable: false);
    if (matchingKeys.isNotEmpty) {
      await box.deleteAll(matchingKeys);
    }
  }

  Future<void> _clearSyncQueueForScope(String scope) async {
    const indexKey = 'sq_idx_all';
    final rawIds = syncQueueBox.get(indexKey);
    if (rawIds is! List) {
      return;
    }

    final remaining = <String>[];
    for (final rawId in rawIds) {
      final id = rawId.toString();
      final key = 'sq_item::$id';
      final raw = syncQueueBox.get(key);
      final belongsToDeletedUser = syncQueuePayloadBelongsToScope(raw, scope);

      if (belongsToDeletedUser) {
        await syncQueueBox.delete(key);
      } else {
        remaining.add(id);
      }
    }
    await syncQueueBox.put(indexKey, remaining);
  }

  /// Matches only the documented `<prefix>::<user scope>[::<suffix>]` shape.
  ///
  /// A substring comparison is unsafe because `user_12` is also contained in
  /// `user_123` and `user_1234`.
  static bool userScopedKeyBelongsToScope(Object? key, String userScope) {
    if (key is! String) return false;

    final scope = userScope.trim();
    if (scope.isEmpty || scope == 'guest') return false;

    final separatorIndex = key.indexOf('::');
    if (separatorIndex <= 0) return false;

    final prefix = key.substring(0, separatorIndex);
    if (!_userScopedKeyPrefixes.contains(prefix)) return false;

    final scopeStart = separatorIndex + 2;
    final scopeEnd = key.indexOf('::', scopeStart);
    final storedScope = scopeEnd == -1
        ? key.substring(scopeStart)
        : key.substring(scopeStart, scopeEnd);
    return storedScope == scope;
  }

  /// Invalid queue records are retained for recovery instead of being deleted
  /// using an ambiguous substring match.
  static bool syncQueuePayloadBelongsToScope(
    Object? rawPayload,
    String userScope,
  ) {
    final scope = userScope.trim();
    if (scope.isEmpty || scope == 'guest') return false;
    if (rawPayload is! String || rawPayload.isEmpty) return false;

    try {
      final decoded = jsonDecode(rawPayload);
      return decoded is Map && decoded['user_scope']?.toString() == scope;
    } catch (_) {
      return false;
    }
  }

  List<int> getSavedProductIds(String userScope) {
    final values = sharedPreferences.getStringList(
      '$_savedProductsPrefix$userScope',
    );
    if (values == null) return <int>[];
    return values.map((e) => int.tryParse(e)).whereType<int>().toSet().toList();
  }

  Future<void> saveSavedProductIds(String userScope, List<int> ids) async {
    final normalized = ids.toSet().toList()..sort();
    await sharedPreferences.setStringList(
      '$_savedProductsPrefix$userScope',
      normalized.map((e) => e.toString()).toList(),
    );
  }

  Future<void> saveLastRouteState(Map<String, dynamic> payload) async {
    await sharedPreferences.setString(_lastRouteKey, jsonEncode(payload));
  }

  Map<String, dynamic>? getLastRouteState() {
    final raw = sharedPreferences.getString(_lastRouteKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      return jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  Future<void> clearLastRouteState() async {
    await sharedPreferences.remove(_lastRouteKey);
  }

  List<String> getRecentSearches({int limit = 5, String userScope = 'guest'}) {
    final scopeKey = recentSearchesScopeKey(userScope);
    final List<dynamic> raw =
        (recentSearchesBox.get(scopeKey) as List?) ?? <dynamic>[];
    final normalized = raw
        .map((e) => e.toString().trim())
        .where((e) => e.isNotEmpty)
        .toList();

    if (limit <= 0 || normalized.length <= limit) {
      return normalized;
    }

    return normalized.take(limit).toList();
  }

  Future<void> saveRecentSearch(
    String term, {
    int maxItems = 5,
    String userScope = 'guest',
  }) async {
    final normalized = term.trim();
    if (normalized.isEmpty) {
      return;
    }

    final next = getRecentSearches(limit: maxItems * 2, userScope: userScope)
      ..removeWhere((e) => e.toLowerCase() == normalized.toLowerCase())
      ..insert(0, normalized);

    if (next.length > maxItems) {
      next.removeRange(maxItems, next.length);
    }

    await recentSearchesBox.put(recentSearchesScopeKey(userScope), next);
  }

  Future<void> removeRecentSearch(
    String term, {
    String userScope = 'guest',
  }) async {
    final normalized = term.trim();
    if (normalized.isEmpty) {
      return;
    }

    final next = getRecentSearches(limit: 20, userScope: userScope)
      ..removeWhere((e) => e.toLowerCase() == normalized.toLowerCase());
    await recentSearchesBox.put(recentSearchesScopeKey(userScope), next);
  }

  Future<void> clearRecentSearches({String userScope = 'guest'}) async {
    await recentSearchesBox.delete(recentSearchesScopeKey(userScope));
  }

  Map<String, dynamic> getAppLockSettings(String userScope) {
    final key = 'app_lock::$userScope';
    final raw = settingsBox.get(key);
    if (raw is! String || raw.isEmpty) {
      return <String, dynamic>{};
    }
    try {
      return jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  Future<void> saveAppLockSettings(
    String userScope,
    Map<String, dynamic> payload,
  ) async {
    await settingsBox.put('app_lock::$userScope', jsonEncode(payload));
  }

  Future<void> saveSyncMeta(String key, Map<String, dynamic> payload) async {
    await syncMetaBox.put(key, jsonEncode(payload));
  }

  Map<String, dynamic>? readSyncMeta(String key) {
    final raw = syncMetaBox.get(key);
    if (raw is! String || raw.isEmpty) {
      return null;
    }
    try {
      return jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  // --- Hive Accessors ---

  Box get dbMetaBox => Hive.box(dbMetaBoxName);
  Box get cartBox => Hive.box(cartBoxName);
  Box get behaviorBox => Hive.box(behaviorBoxName);
  Box get settingsBox => Hive.box(settingsBoxName);
  Box get recentSearchesBox => Hive.box(recentSearchesBoxName);
  Box get sessionBox => Hive.box(sessionBoxName);
  Box get catalogBox => Hive.box(catalogBoxName);
  Box get ordersBox => Hive.box(ordersBoxName);
  Box get syncQueueBox => Hive.box(syncQueueBoxName);
  Box get syncMetaBox => Hive.box(syncMetaBoxName);
  Box get searchIndexBox => Hive.box(searchIndexBoxName);
}
