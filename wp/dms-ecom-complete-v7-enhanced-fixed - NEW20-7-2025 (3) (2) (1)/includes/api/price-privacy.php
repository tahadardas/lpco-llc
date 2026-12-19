<?php
/**
 * A visitor or customer sees only their own group's prices in the app API.
 * Unit names and piece counts of the other rows stay: the app merges them.
 */
if (!defined('ABSPATH')) exit;

/** Account group, or '' for a visitor. */
function lpco_dms_viewer_group() {
    $id = (int) get_current_user_id();
    return $id ? trim((string) get_user_meta($id, 'dms_user_group', true)) : '';
}

/** The row the app prices from (wholesale_product_units_resolver.dart, _resolveScopedPrices). */
function lpco_dms_viewer_price_row($matrix, $group) {
    $keys = array();
    foreach ($matrix as $key => $row) {
        if (is_array($row)) $keys[strtolower(trim((string) $key))] = $keys[strtolower(trim((string) $key))] ?? $key;
    }
    foreach (array(strtolower($group), 'default', 'a+_$', 'a', 'b', 'c') as $wanted) {
        if ('' !== $wanted && isset($keys[$wanted])) return $keys[$wanted];
    }
    return $keys ? reset($keys) : null;
}

function lpco_dms_filter_price_matrix($matrix, $own) {
    $presentation = array('box_unit_name', 'box_pieces_count', 'package_unit_name', 'package_pieces_count',
        'show_syp_piece', 'show_usd_piece', 'show_syp_package', 'show_usd_package');
    foreach ($matrix as $key => $row) {
        if ($key !== $own && is_array($row)) $matrix[$key] = array_intersect_key($row, array_flip($presentation));
    }
    return $matrix;
}

function lpco_dms_walk_price_data($data, $group, $is_visitor) {
    if (!is_array($data)) return $data;
    if (isset($data['key']) && '_dms_prices' === $data['key'] && is_array($data['value'] ?? null)) {
        $own = $is_visitor ? null : lpco_dms_viewer_price_row($data['value'], $group);
        $data['value'] = lpco_dms_filter_price_matrix($data['value'], $own);
        return $data;
    }
    foreach ($data as $key => $value) {
        if (is_array($value)) $data[$key] = lpco_dms_walk_price_data($value, $group, $is_visitor);
    }
    return $data;
}

/** The app sends user_group; only a shop manager may look at another group. */
function lpco_dms_pin_price_group($response, $handler, $request) {
    if (0 !== strpos($request->get_route(), '/dms/v1/') || current_user_can('manage_woocommerce')) return $response;
    if (null !== $request->get_param('user_group')) {
        $group = lpco_dms_viewer_group();
        $request->set_param('user_group', '' === $group ? null : $group);
    }
    return $response;
}

/** Runs after the response cache, so cached payloads are filtered per viewer. */
function lpco_dms_hide_other_group_prices($response, $server, $request) {
    if (0 !== strpos($request->get_route(), '/dms/v1/') || current_user_can('manage_woocommerce')) return $response;
    $is_visitor = !get_current_user_id();
    $response->set_data(lpco_dms_walk_price_data($response->get_data(), lpco_dms_viewer_group(), $is_visitor));
    return $response;
}

add_filter('rest_request_before_callbacks', 'lpco_dms_pin_price_group', 10, 3);
add_filter('rest_post_dispatch', 'lpco_dms_hide_other_group_prices', 10, 3);
