<?php
/**
 * Shared REST request identity, timing, payload metrics, and V2 rate limits.
 */

if (!defined('ABSPATH')) {
    exit;
}

final class DMS_API_Middleware {
    /** @var array<string,array<string,mixed>> */
    private static $requests = array();

    public static function register_hooks() {
        add_filter('rest_pre_dispatch', array(__CLASS__, 'begin_request'), 5, 3);
        add_filter('rest_post_dispatch', array(__CLASS__, 'finish_request'), 100, 3);
    }

    public static function begin_request($result, $server, $request) {
        global $wpdb;
        if (!($request instanceof WP_REST_Request) || strpos((string) $request->get_route(), '/dms/') !== 0) {
            return $result;
        }
        $request_id = function_exists('wp_generate_uuid4') ? wp_generate_uuid4() : uniqid('dms-', true);
        $correlation_id = sanitize_text_field((string) $request->get_header('X-Correlation-ID'));
        if ($correlation_id === '' || strlen($correlation_id) > 80 || !preg_match('/^[A-Za-z0-9._:-]+$/', $correlation_id)) {
            $correlation_id = $request_id;
        }
        self::$requests[self::key($request)] = array(
            'start' => microtime(true),
            'request_id' => $request_id,
            'correlation_id' => $correlation_id,
            'query_count' => isset($wpdb->num_queries) ? (int) $wpdb->num_queries : 0,
            'query_log_count' => isset($wpdb->queries) && is_array($wpdb->queries) ? count($wpdb->queries) : null,
            'cache_metrics' => class_exists('DMS_Cache_Manager') ? DMS_Cache_Manager::metrics() : array(),
        );
        return $result;
    }

    public static function finish_request($response, $server, $request) {
        global $wpdb;
        if (!($request instanceof WP_REST_Request) || strpos((string) $request->get_route(), '/dms/') !== 0) {
            return $response;
        }
        $meta = self::metadata($request);
        $duration_ms = max(0, (microtime(true) - (float) $meta['start']) * 1000);
        $query_count = max(0, (isset($wpdb->num_queries) ? (int) $wpdb->num_queries : 0) - (int) ($meta['query_count'] ?? 0));
        $database_duration_ms = self::database_duration_ms($wpdb, $meta);
        $cache_metrics = self::cache_metrics_since((array) ($meta['cache_metrics'] ?? array()));
        $payload_bytes = 0;
        $status = 500;
        if ($response instanceof WP_HTTP_Response) {
            $status = (int) $response->get_status();
            $response->header('X-Request-ID', (string) $meta['request_id']);
            $response->header('X-Correlation-ID', (string) $meta['correlation_id']);
            $payload = wp_json_encode($response->get_data());
            $payload_bytes = strlen((string) $payload);
            $response->header('X-Payload-Bytes', (string) $payload_bytes);
            if ((defined('WP_DEBUG') && WP_DEBUG) || apply_filters('dms_api_expose_server_timing', false, $request)) {
                $timings = array(
                    'app;dur=' . number_format($duration_ms, 2, '.', ''),
                    'sql;desc="' . $query_count . ' queries"',
                );
                if ($database_duration_ms !== null) {
                    $timings[] = 'db;dur=' . number_format($database_duration_ms, 2, '.', '');
                }
                $response->header(
                    'Server-Timing',
                    implode(', ', $timings)
                );
            }
            if (strpos((string) $request->get_route(), '/dms/v2') === 0 && $response->get_status() >= 400) {
                $data = $response->get_data();
                if (is_array($data)) {
                    $data['request_id'] = (string) $meta['request_id'];
                    $response->set_data($data);
                }
            }
        }
        do_action('dms_api_request_metrics', array(
            'route' => (string) $request->get_route(),
            'method' => (string) $request->get_method(),
            'status' => $status,
            'duration_ms' => round($duration_ms, 2),
            'database_duration_ms' => $database_duration_ms === null ? null : round($database_duration_ms, 2),
            'query_count' => $query_count,
            'payload_bytes' => $payload_bytes,
            'cache_hits' => $cache_metrics['hits'],
            'cache_misses' => $cache_metrics['misses'],
            'cache_hit_ratio' => $cache_metrics['hit_ratio'],
            'is_error' => $status >= 400 ? 1 : 0,
            'request_id' => (string) $meta['request_id'],
            'correlation_id' => (string) $meta['correlation_id'],
        ), $request, $response);
        unset(self::$requests[self::key($request)]);
        return $response;
    }

    /**
     * Apply authentication and a bounded per-client V2 request budget.
     */
    public static function allow_catalog_request(WP_REST_Request $request) {
        $allowed = function_exists('dms_permission_guest_or_auth')
            ? dms_permission_guest_or_auth($request)
            : false;
        if ($allowed !== true) {
            return $allowed;
        }
        return self::rate_limit($request, 180, 60);
    }

    public static function allow_health_request(WP_REST_Request $request) {
        return self::rate_limit($request, 60, 60);
    }

    private static function rate_limit(WP_REST_Request $request, $limit, $window) {
        $user_id = get_current_user_id();
        $remote = isset($_SERVER['REMOTE_ADDR']) ? (string) $_SERVER['REMOTE_ADDR'] : 'unknown';
        $identity = $user_id > 0 ? 'user:' . $user_id : 'ip:' . $remote;
        $bucket = (int) floor(time() / $window);
        $key = 'dms_rl_' . md5($identity . '|' . $request->get_route() . '|' . $bucket);
        $count = (int) get_transient($key);
        if ($count >= $limit) {
            return new WP_Error(
                'rate_limit_exceeded',
                'Too many requests. Please retry shortly.',
                array('status' => 429, 'retry_after' => max(1, $window - (time() % $window)))
            );
        }
        set_transient($key, $count + 1, $window + 5);
        return true;
    }

    private static function metadata($request) {
        $key = self::key($request);
        if (isset(self::$requests[$key])) {
            return self::$requests[$key];
        }
        $fallback_id = function_exists('wp_generate_uuid4') ? wp_generate_uuid4() : uniqid('dms-', true);
        return array(
            'start' => microtime(true),
            'request_id' => $fallback_id,
            'correlation_id' => $fallback_id,
            'query_count' => 0,
            'query_log_count' => null,
            'cache_metrics' => array(),
        );
    }

    private static function database_duration_ms($wpdb, $meta) {
        if (!isset($wpdb->queries) || !is_array($wpdb->queries) || !isset($meta['query_log_count'])) {
            return null;
        }
        $duration = 0.0;
        foreach (array_slice($wpdb->queries, (int) $meta['query_log_count']) as $query) {
            if (is_array($query) && isset($query[1]) && is_numeric($query[1])) {
                $duration += (float) $query[1];
            }
        }
        return max(0.0, $duration * 1000);
    }

    private static function cache_metrics_since($before) {
        $after = class_exists('DMS_Cache_Manager') ? DMS_Cache_Manager::metrics() : array();
        $hits = max(0, (int) ($after['hits'] ?? 0) - (int) ($before['hits'] ?? 0));
        $misses = max(0, (int) ($after['misses'] ?? 0) - (int) ($before['misses'] ?? 0));
        $lookups = $hits + $misses;
        return array(
            'hits' => $hits,
            'misses' => $misses,
            'hit_ratio' => $lookups > 0 ? round($hits / $lookups, 4) : 0.0,
        );
    }

    private static function key($request) {
        return function_exists('spl_object_id') ? (string) spl_object_id($request) : spl_object_hash($request);
    }
}

DMS_API_Middleware::register_hooks();
