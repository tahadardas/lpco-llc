<?php
defined('ABSPATH') || exit;

function lpco_site_text($ar, $en) {
    return strpos(determine_locale(), 'en') === 0 ? $en : $ar;
}

function lpco_site_directory_id() {
    $id = absint(get_option('lpco2_pages', [])['services'] ?? 0);
    return $id && get_post_type($id) === 'page' && get_post_status($id) === 'publish' ? $id : 0;
}

function lpco_site_menu_label() {
    return lpco_site_text('خدمات الزبائن', 'Customer Services');
}

// Use the theme's walker and the original page. Never insert menu rows in the database.
add_filter('wp_nav_menu_objects', function ($items, $args) {
    $location = $args->theme_location ?? '';
    if (!in_array($location, ['menu_1', 'menu_mobile', 'primary', 'mobile'], true)
        && !(!$location && ($args->fallback_cb ?? '') === 'blocksy_main_menu_fallback')) return $items;
    $id = lpco_site_directory_id();
    if (!$id) return $items;
    $url = get_permalink($id);
    $found = false;
    foreach ($items as $index => $item) {
        if (!(($item->object === 'page' && (int) $item->object_id === $id)
            || untrailingslashit($item->url) === untrailingslashit($url))) continue;
        if ($found) {
            unset($items[$index]);
            continue;
        }
        $items[$index] = clone $item;
        $items[$index]->title = lpco_site_menu_label();
        $items[$index]->url = $url;
        $items[$index]->menu_item_parent = 0;
        $found = true;
    }
    if (!$found) {
        $item = wp_setup_nav_menu_item(get_post($id));
        $item->ID = -$id;
        $item->db_id = 0;
        $item->menu_item_parent = 0;
        $item->title = lpco_site_menu_label();
        $item->url = $url;
        $item->classes = ['menu-item', 'menu-item-type-post_type', 'menu-item-object-page'];
        $item->current = is_page($id);
        if ($item->current) $item->classes[] = 'current-menu-item';
        $items[] = $item;
    }
    return $items;
}, 20, 2);

// Blocksy falls back to a page list when no menu is assigned.
add_filter('wp_list_pages', function ($html, $args) {
    if (empty($args['blocksy_advanced_item'])) return $html;
    $id = lpco_site_directory_id();
    if (!$id) return $html;
    $label = esc_html(lpco_site_menu_label());
    $url = esc_url(get_permalink($id));
    $pattern = '~(<a\b[^>]*\bhref=["\x27]' . preg_quote($url, '~') . '["\x27][^>]*>).*?(</a>)~is';
    if (preg_match($pattern, $html)) return preg_replace($pattern, '$1' . $label . '$2', $html, 1);
    return $html . '<li class="page_item"><a class="ct-menu-link" href="' . $url . '">' . $label . '</a></li>';
}, 10, 2);

function lpco_site_current_key() {
    if (!is_page()) return false;
    return array_search(get_queried_object_id(), array_map('absint', (array) get_option('lpco2_pages', [])), true);
}

add_filter('body_class', function ($classes) {
    if (lpco_site_current_key() !== false) $classes[] = 'lpco-service-screen';
    return $classes;
});

function lpco_site_welcome() {
    $name = trim((string) get_user_meta(get_current_user_id(), 'billing_company', true));
    $hello = lpco_site_text('مرحباً بكم', 'Welcome');
    if ($name !== '') $hello .= lpco_site_text('، ', ', ') . $name;
    return '<div class="lpco-welcome"><strong>' . esc_html($hello) . '</strong><span>' .
        esc_html(lpco_site_text('يسعدنا تقديم الخدمات التي تلبي احتياجاتكم', 'We are happy to offer services that meet your needs')) .
        '</span></div>';
}

function lpco_site_toolbar($key) {
    $root = $key === 'services';
    $title = $root ? lpco_site_text('مركز الخدمات', 'Service Center') : (lpco4_config()[$key]['title'] ?? '');
    if ($title === 'الشكاوى والمقترحات') $title = 'الشكاوي والمقترحات';
    $back = $root ? home_url('/') : lpco2_url('services');
    return '<div class="lpco-toolbar"><a href="' . esc_url($back) . '" aria-label="' .
        esc_attr(lpco_site_text('رجوع', 'Back')) . '"><svg width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M5 12h14M12 5l7 7-7 7"/></svg></a><h1>' .
        esc_html($title) . '</h1></div>';
}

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

// Match Flutter's _balancedServiceTitle: split at the closest word boundary to the middle.
function lpco_site_card_title($title) {
    $words = preg_split('/\s+/u', trim($title), -1, PREG_SPLIT_NO_EMPTY);
    if (!$words || count($words) < 2) return esc_html(trim($title));
    $lengths = array_map(static function ($word) {
        return preg_match_all('/./us', $word);
    }, $words);
    $total = array_sum($lengths) + count($words) - 1;
    $best = $total;
    $left = 0;
    $at = 1;
    for ($i = 1; $i < count($words); $i++) {
        $left += $lengths[$i - 1] + ($i > 1 ? 1 : 0);
        $delta = abs(2 * $left + 1 - $total);
        if ($delta < $best) {
            $best = $delta;
            $at = $i;
        }
    }
    return esc_html(implode(' ', array_slice($words, 0, $at))) . "\n" .
        esc_html(implode(' ', array_slice($words, $at)));
}
