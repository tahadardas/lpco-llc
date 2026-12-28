<?php
defined('ABSPATH') || exit;

function lpco_site_text($ar, $en) {
    return strpos(determine_locale(), 'en') === 0 ? $en : $ar;
}

add_action('admin_menu', function () {
    add_submenu_page('lpco2', 'أيقونة الموقع', 'أيقونة الموقع', 'manage_options', 'lpco-site-icon', function () {
        if (!current_user_can('manage_options')) return;
        echo '<div class="wrap"><h1>أيقونة خدمات الزبائن</h1><form action="options.php" method="post">';
        settings_fields('lpco_site');
        echo '<input type="hidden" name="lpco_header_icon" value="0">';
        echo '<label><input type="checkbox" name="lpco_header_icon" value="1" ' .
            checked(get_option('lpco_header_icon', '1'), '1', false) . '> إظهار الأيقونة في ترويسة الموقع بجانب الحساب</label>';
        submit_button();
        echo '</form></div>';
    });
}, 30);

add_action('admin_init', function () {
    register_setting('lpco_site', 'lpco_header_icon', [
        'type' => 'string', 'default' => '1',
        'sanitize_callback' => static function ($value) { return $value === '1' ? '1' : '0'; },
    ]);
});

add_action('wp_enqueue_scripts', function () {
    if (!get_option('lpco_header_icon', '1')) return;
    $id = absint(get_option('lpco2_pages', [])['services'] ?? 0);
    if (!$id || get_post_status($id) !== 'publish') return;
    $url = wp_validate_redirect(get_permalink($id), '');
    if (!$url || wp_parse_url($url, PHP_URL_HOST) !== wp_parse_url(home_url(), PHP_URL_HOST)) return;
    wp_enqueue_style('lpco-header', plugins_url('assets/header.css', LPCO_SERVICES_FILE), [], LPCO_SERVICES_VERSION);
    wp_enqueue_script('lpco-header', plugins_url('assets/header.js', LPCO_SERVICES_FILE), [], LPCO_SERVICES_VERSION, true);
    add_action('wp_footer', static function () use ($url) {
        $label = lpco_site_text('خدمات الزبائن', 'Customer Services');
        ?>
        <template id="lpco-service-link">
            <a class="lpco-service-link" href="<?php echo esc_url($url); ?>" aria-label="<?php echo esc_attr($label); ?>" title="<?php echo esc_attr($label); ?>">
                <svg viewBox="0 0 24 24" width="21" height="21" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
                    <path d="M3 13v-2a9 9 0 0 1 18 0v5c0 3-2 5-6 5h-3"/>
                    <rect x="3" y="11" width="4" height="7" rx="2"/><rect x="17" y="11" width="4" height="7" rx="2"/>
                </svg>
            </a>
        </template>
        <?php
    }, 5);
});

// Keep the app's JWT URLs unchanged. Browser requests also need the WP REST cookie nonce.
function lpco_site_asset_url($uuid, $download = false) {
    return add_query_arg('_wpnonce', wp_create_nonce('wp_rest'), lpco_acl_asset_url($uuid, $download));
}

// Keep core REST page listings and single-page reads under the same service rules.
function lpco_site_denied_pages() {
    $denied = [];
    foreach ((array) get_option('lpco2_pages', []) as $key => $id) {
        $id = absint($id);
        if (!$id || current_user_can('edit_post', $id)) continue;
        if (!is_user_logged_in() || ($key !== 'services' && (!lpco50_public_page($key) || !lpco_acl_can_view_page($key)))) {
            $denied[] = $id;
        }
    }
    return $denied;
}

add_filter('rest_page_query', function ($args) {
    $denied = lpco_site_denied_pages();
    if (!empty($args['post__in'])) {
        $args['post__in'] = array_values(array_diff($args['post__in'], $denied)) ?: [0];
    } else {
        $args['post__not_in'] = array_merge($args['post__not_in'] ?? [], $denied);
    }
    return $args;
});

add_filter('rest_request_before_callbacks', function ($response, $handler, $request) {
    if (preg_match('~^/wp/v2/pages/(\d+)/?$~', $request->get_route(), $match)
        && in_array((int) $match[1], lpco_site_denied_pages(), true)) {
        return new WP_Error('lpco_service_not_found', 'Not found', ['status' => 404]);
    }
    return $response;
}, 10, 3);
