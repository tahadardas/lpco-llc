<?php
/**
 * Isolated regression coverage for versioned domain cache behavior.
 */

define('ABSPATH', __DIR__ . '/');

$GLOBALS['cache_objects'] = array();
$GLOBALS['cache_transients'] = array();
$GLOBALS['cache_options'] = array();

function sanitize_key($value) {
    return preg_replace('/[^a-z0-9_\-]/', '', strtolower((string) $value));
}
function wp_using_ext_object_cache() { return false; }
function wp_cache_get($key, $group = '') {
    return $GLOBALS['cache_objects'][$group][$key] ?? false;
}
function wp_cache_set($key, $value, $group = '', $ttl = 0) {
    $GLOBALS['cache_objects'][$group][$key] = $value;
    return true;
}
function wp_cache_add($key, $value, $group = '', $ttl = 0) {
    if (isset($GLOBALS['cache_objects'][$group][$key])) {
        return false;
    }
    $GLOBALS['cache_objects'][$group][$key] = $value;
    return true;
}
function wp_cache_delete($key, $group = '') {
    unset($GLOBALS['cache_objects'][$group][$key]);
    return true;
}
function get_transient($key) { return $GLOBALS['cache_transients'][$key] ?? false; }
function set_transient($key, $value, $ttl = 0) {
    $GLOBALS['cache_transients'][$key] = $value;
    return true;
}
function delete_transient($key) {
    unset($GLOBALS['cache_transients'][$key]);
    return true;
}
function get_option($key, $default = false) { return $GLOBALS['cache_options'][$key] ?? $default; }
function add_option($key, $value, $deprecated = '', $autoload = false) {
    if (array_key_exists($key, $GLOBALS['cache_options'])) {
        return false;
    }
    $GLOBALS['cache_options'][$key] = $value;
    return true;
}
function update_option($key, $value, $autoload = null) {
    $GLOBALS['cache_options'][$key] = $value;
    return true;
}
function delete_option($key) {
    unset($GLOBALS['cache_options'][$key]);
    return true;
}

require_once dirname(__DIR__) . '/includes/core/cache/class-dms-cache-manager.php';

function expect_cache($condition, $message) {
    if (!$condition) {
        fwrite(STDERR, "FAIL: {$message}\n");
        exit(1);
    }
}

DMS_Cache_Manager::reset_metrics();
expect_cache(DMS_Cache_Manager::get('catalog', 'guest:products') === false, 'first lookup must miss');
expect_cache(DMS_Cache_Manager::set('catalog', 'guest:products', array('id' => 7), 120), 'set must succeed');
expect_cache(DMS_Cache_Manager::get('catalog', 'guest:products') === array('id' => 7), 'cached value must round-trip');

$before = DMS_Cache_Manager::version('catalog');
$after = DMS_Cache_Manager::invalidate('catalog');
expect_cache($after === $before + 1, 'domain invalidation must increment its version');
expect_cache(DMS_Cache_Manager::get('catalog', 'guest:products') === false, 'old generation must be unreachable after invalidation');

$producer_calls = 0;
$first = DMS_Cache_Manager::remember('brands', 'empty', function () use (&$producer_calls) {
    $producer_calls++;
    return null;
}, 600, 15);
$second = DMS_Cache_Manager::remember('brands', 'empty', function () use (&$producer_calls) {
    $producer_calls++;
    return array('unexpected');
}, 600, 15);
expect_cache($first === null && $second === null, 'negative cache must preserve a null result');
expect_cache($producer_calls === 1, 'negative cache must suppress duplicate producers');

$metrics = DMS_Cache_Manager::metrics();
expect_cache($metrics['hits'] >= 2, 'cache hit metric must be recorded');
expect_cache($metrics['misses'] >= 3, 'cache miss metric must be recorded');
expect_cache($metrics['negative_hits'] === 1, 'negative hit metric must be recorded');
expect_cache($metrics['hit_ratio'] > 0 && $metrics['hit_ratio'] < 1, 'hit ratio must be bounded');

$legacy_cache = file_get_contents(dirname(__DIR__) . '/includes/cache.php');
expect_cache(strpos((string) $legacy_cache, 'wp_cache_flush(') === false, 'legacy adapter must not flush the global object cache');
expect_cache(strpos((string) $legacy_cache, 'DELETE FROM') === false, 'legacy adapter must not scan-delete transients');

fwrite(STDOUT, "PASS: versioned cache domains, fallback, negative caching, and metrics\n");
