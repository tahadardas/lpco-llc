<?php
/**
 * Versioned, domain-scoped cache facade for the DMS runtime.
 *
 * Persistent object cache is preferred when available. Sites without one use
 * transients while still benefiting from WordPress' request-local object cache.
 */

if (!defined('ABSPATH')) {
    exit;
}

final class DMS_Cache_Manager {
    const GROUP = 'dms_runtime';

    /** @var string[] */
    private static $domains = array(
        'catalog',
        'categories',
        'brands',
        'pricing',
        'inventory',
        'home_layout',
    );

    /** @var array<string,int> */
    private static $default_ttls = array(
        'catalog' => 300,
        'categories' => 600,
        'brands' => 600,
        'pricing' => 120,
        'inventory' => 60,
        'home_layout' => 300,
    );

    /** @var array<string,int> */
    private static $versions = array();

    /** @var array<string,int> */
    private static $metrics = array(
        'hits' => 0,
        'misses' => 0,
        'sets' => 0,
        'deletes' => 0,
        'negative_hits' => 0,
        'lock_contention' => 0,
    );

    /**
     * Read a cache entry. Stored envelopes distinguish a cached false/null value
     * from a backend miss.
     *
     * @param string $domain Cache domain.
     * @param string $key    Logical key. It may include a user/pricing scope.
     * @return mixed|false
     */
    public static function get($domain, $key) {
        $storage_key = self::storage_key($domain, $key);
        $cached = wp_cache_get($storage_key, self::GROUP);
        if ($cached === false && !self::has_persistent_object_cache()) {
            $cached = get_transient($storage_key);
            if ($cached !== false) {
                wp_cache_set($storage_key, $cached, self::GROUP, self::ttl($domain));
            }
        }

        if (!self::is_envelope($cached)) {
            self::$metrics['misses']++;
            return false;
        }

        self::$metrics['hits']++;
        if (!empty($cached['negative'])) {
            self::$metrics['negative_hits']++;
        }
        return $cached['value'];
    }

    /**
     * @param string $domain Cache domain.
     * @param string $key    Logical key.
     * @param mixed  $value  Cached value.
     * @param int    $ttl    TTL in seconds, or zero for the domain default.
     */
    public static function set($domain, $key, $value, $ttl = 0) {
        $domain = self::domain($domain);
        $ttl = $ttl > 0 ? (int) $ttl : self::ttl($domain);
        $storage_key = self::storage_key($domain, $key);
        $envelope = array(
            'dms_cache' => 1,
            'negative' => $value === null,
            'value' => $value,
        );

        $object_result = wp_cache_set($storage_key, $envelope, self::GROUP, $ttl);
        $transient_result = true;
        if (!self::has_persistent_object_cache()) {
            $transient_result = set_transient($storage_key, $envelope, $ttl);
        }
        self::$metrics['sets']++;
        return (bool) ($object_result && $transient_result);
    }

    public static function delete($domain, $key) {
        $storage_key = self::storage_key($domain, $key);
        wp_cache_delete($storage_key, self::GROUP);
        delete_transient($storage_key);
        self::$metrics['deletes']++;
        return true;
    }

    /**
     * Cache a computed value with a short per-key lock to reduce stampedes.
     * A contending request fails open and computes rather than blocking PHP.
     */
    public static function remember($domain, $key, $producer, $ttl = 0, $negative_ttl = 30) {
        $cached = self::get($domain, $key);
        if ($cached !== false) {
            return $cached;
        }

        $lock_key = 'lock_' . self::storage_key($domain, $key);
        $has_lock = self::acquire_lock($lock_key, 15);
        if (!$has_lock) {
            self::$metrics['lock_contention']++;
            $cached = self::get($domain, $key);
            if ($cached !== false) {
                return $cached;
            }
        }

        try {
            $value = call_user_func($producer);
            $effective_ttl = $value === null ? max(1, (int) $negative_ttl) : $ttl;
            self::set($domain, $key, $value, $effective_ttl);
            return $value;
        } finally {
            if ($has_lock) {
                self::release_lock($lock_key);
            }
        }
    }

    /**
     * Invalidate one domain atomically without scanning the options table or
     * flushing cache entries owned by WordPress and other plugins.
     */
    public static function invalidate($domain) {
        global $wpdb;
        $domain = self::domain($domain);
        $option_name = self::version_option($domain);
        $current = self::version($domain);
        add_option($option_name, $current, '', false);

        if (isset($wpdb) && is_object($wpdb) && isset($wpdb->options) && method_exists($wpdb, 'prepare')) {
            $wpdb->query($wpdb->prepare(
                "UPDATE {$wpdb->options}
                 SET option_value = CAST(option_value AS UNSIGNED) + 1
                 WHERE option_name = %s",
                $option_name
            ));
            wp_cache_delete($option_name, 'options');
            $next = max($current + 1, (int) get_option($option_name, $current + 1));
        } else {
            $next = $current + 1;
            update_option($option_name, $next, false);
        }

        self::$versions[$domain] = $next;
        return $next;
    }

    public static function invalidate_all() {
        $versions = array();
        foreach (self::$domains as $domain) {
            $versions[$domain] = self::invalidate($domain);
        }
        return $versions;
    }

    /** @return array<string,int|float> */
    public static function metrics() {
        $lookups = self::$metrics['hits'] + self::$metrics['misses'];
        return array_merge(self::$metrics, array(
            'lookups' => $lookups,
            'hit_ratio' => $lookups > 0 ? round(self::$metrics['hits'] / $lookups, 4) : 0.0,
        ));
    }

    public static function reset_metrics() {
        foreach (self::$metrics as $name => $unused) {
            self::$metrics[$name] = 0;
        }
    }

    public static function version($domain) {
        $domain = self::domain($domain);
        if (!isset(self::$versions[$domain])) {
            self::$versions[$domain] = max(1, (int) get_option(self::version_option($domain), 1));
        }
        return self::$versions[$domain];
    }

    private static function storage_key($domain, $key) {
        $domain = self::domain($domain);
        return sprintf(
            'dms_%s_v%d_%s',
            $domain,
            self::version($domain),
            hash('sha256', (string) $key)
        );
    }

    private static function domain($domain) {
        $domain = sanitize_key((string) $domain);
        return in_array($domain, self::$domains, true) ? $domain : 'catalog';
    }

    private static function ttl($domain) {
        $domain = self::domain($domain);
        return self::$default_ttls[$domain];
    }

    private static function version_option($domain) {
        return 'dms_cache_version_' . self::domain($domain);
    }

    private static function is_envelope($value) {
        return is_array($value)
            && isset($value['dms_cache'])
            && (int) $value['dms_cache'] === 1
            && array_key_exists('value', $value);
    }

    private static function has_persistent_object_cache() {
        return function_exists('wp_using_ext_object_cache') && wp_using_ext_object_cache();
    }

    private static function acquire_lock($lock_key, $ttl) {
        if (function_exists('wp_cache_add')) {
            return (bool) wp_cache_add($lock_key, 1, self::GROUP, $ttl);
        }
        return (bool) add_option('_' . $lock_key, time() + $ttl, '', false);
    }

    private static function release_lock($lock_key) {
        wp_cache_delete($lock_key, self::GROUP);
        delete_option('_' . $lock_key);
    }
}
