<?php
/**
 * Plugin Name: LPCO Catalogue Warmer
 * Description: Prepares the app's catalogue pages before anyone asks for them, for guests and the largest account classes. Delete this file to disable.
 */

if (!defined('ABSPATH')) {
    exit;
}

const LPCO_WARM_HOOK = 'lpco_catalog_warm';
const LPCO_WARM_CLASSES = 4;

add_filter('cron_schedules', static function ($schedules) {
    $schedules['lpco_one_minute'] = array('interval' => 60, 'display' => 'Every minute');
    return $schedules;
});

add_action('init', static function () {
    if (!wp_next_scheduled(LPCO_WARM_HOOK)) {
        wp_schedule_event(time() + 60, 'lpco_one_minute', LPCO_WARM_HOOK);
    }
});

add_action(LPCO_WARM_HOOK, 'lpco_catalog_warm');

/** One account for each of the largest classes of confirmed customers: user id => query of that account. */
function lpco_catalog_warm_classes() {
    $classes = get_transient('lpco_warm_classes');
    if (is_array($classes)) {
        return $classes;
    }

    global $wpdb;
    $rows = $wpdb->get_results($wpdb->prepare(
        "SELECT MIN(s.user_id) AS user_id, g.meta_value AS price_group, c.meta_value AS currency, COUNT(*) AS members
         FROM {$wpdb->usermeta} s
         JOIN {$wpdb->usermeta} g ON g.user_id = s.user_id AND g.meta_key = 'dms_user_group'
         JOIN {$wpdb->usermeta} c ON c.user_id = s.user_id AND c.meta_key = 'dms_user_currency'
         JOIN {$wpdb->usermeta} r ON r.user_id = s.user_id AND r.meta_key = %s AND r.meta_value = %s
         WHERE s.meta_key = 'dms_account_status' AND s.meta_value = 'مؤكد'
         GROUP BY g.meta_value, c.meta_value
         ORDER BY members DESC
         LIMIT %d",
        $wpdb->prefix . 'capabilities',
        serialize(array('customer' => true)),
        LPCO_WARM_CLASSES
    ));

    $classes = array();
    foreach ($rows as $row) {
        $classes[(int) $row->user_id] = array('user_group' => $row->price_group, 'currency' => $row->currency);
    }
    set_transient('lpco_warm_classes', $classes, HOUR_IN_SECONDS);

    return $classes;
}

/**
 * Asks for every page exactly as the app does. A page already stored costs almost nothing, a missing one
 * is built and stored. Stops after $seconds; the next run carries on where the stored pages end.
 */
function lpco_catalog_warm($seconds = 20) {
    if (!function_exists('dms_get_products_plus') || !function_exists('lpco_dms_pin_price_group') || get_transient('lpco_warm_lock')) {
        return 0;
    }
    set_transient('lpco_warm_lock', 1, 3 * MINUTE_IN_SECONDS);

    $seconds = (int) $seconds > 0 ? (int) $seconds : 20;
    $deadline = microtime(true) + $seconds;
    $previous_user = get_current_user_id();
    $pages_done = 0;

    $targets = array(array(0, array('guest' => '1')));
    foreach (lpco_catalog_warm_classes() as $user_id => $query) {
        $targets[] = array($user_id, $query);
    }

    foreach ($targets as $target) {
        list($user_id, $extra) = $target;
        wp_set_current_user($user_id);
        $pages = 1;

        for ($page = 1; $page <= $pages && microtime(true) < $deadline; $page++) {
            $request = new WP_REST_Request('GET', '/dms/v1/products-plus');
            $request->set_query_params(array(
                'page' => (string) $page,
                'per_page' => '100',
                'orderby' => 'date',
                'order' => 'desc',
                'envelope' => '1',
            ) + $extra);
            if (is_wp_error(lpco_dms_pin_price_group(null, array(), $request))) {
                break;
            }
            $payload = dms_get_products_plus($request);
            $data = $payload instanceof WP_REST_Response ? $payload->get_data() : $payload;
            $pages = min(50, max(1, (int) ($data['meta']['total_pages'] ?? 1)));
            $pages_done++;
        }
    }

    wp_set_current_user($previous_user);
    delete_transient('lpco_warm_lock');

    return $pages_done;
}
