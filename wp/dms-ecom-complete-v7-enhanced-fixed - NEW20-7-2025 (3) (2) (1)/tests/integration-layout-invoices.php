<?php
/** Run with wp eval-file in a disposable local lpco_review_* database only. */
if (!defined('WP_CLI') || !WP_CLI || getenv('LPCO_RUN_ISOLATED_TESTS') !== '1' ||
    wp_get_environment_type() !== 'local' || !preg_match('/^lpco_review_[a-z0-9_]+$/D', DB_NAME)) {
    throw new RuntimeException('This test requires a disposable local review database.');
}
function lpco_it_assert($condition, $label) {
    if (!$condition) { throw new RuntimeException($label); }
    echo "PASS $label\n";
}
function lpco_it_token($id) {
    $encode = static function($s) { return rtrim(strtr(base64_encode($s), '+/', '-_'), '='); };
    $head = $encode(json_encode(array('alg' => 'HS256', 'typ' => 'JWT')));
    $body = $encode(json_encode(array('iat' => time(), 'exp' => time() + 300, 'data' => array('user' => array('id' => $id)))));
    return $head . '.' . $body . '.' . $encode(hash_hmac('sha256', $head . '.' . $body, JWT_AUTH_SECRET_KEY, true));
}
function lpco_it_request($method, $route, $token = '', $params = array()) {
    wp_set_current_user(0);
    $request = new WP_REST_Request($method, $route);
    if ($token !== '') { $request->set_header('Authorization', 'Bearer ' . $token); }
    if ($method === 'GET') { $request->set_query_params($params); }
    else { $request->set_header('Content-Type', 'application/json'); $request->set_body(wp_json_encode($params)); }
    return rest_do_request($request);
}
$users = $orders = $terms = $meta_backup = $private_files = array();
$option_backup = array();
foreach (array(LPCO_APP_LAYOUT_CONFIG_OPTION, 'lpco_brand_category_layout') as $name) {
    $option_backup[$name] = lpco_layout_storage_snapshot($name);
}
try {
    lpco_it_assert(defined('JWT_AUTH_SECRET_KEY') && !is_wp_error(dms_invoice_private_dir()), 'local auth and private storage configured');
    $suffix = strtolower(wp_generate_password(12, false, false));
    foreach (array('a', 'b') as $label) {
        $id = wp_insert_user(array('user_login' => 'lpco_it_' . $label . '_' . $suffix,
            'user_email' => $label . '_' . $suffix . '@example.test', 'user_pass' => wp_generate_password(32), 'role' => 'customer'));
        if (is_wp_error($id)) { throw new RuntimeException('User fixture failed'); }
        $users[] = $id;
        $order = wc_create_order(array('customer_id' => $id, 'status' => 'pending'));
        if (is_wp_error($order)) { throw new RuntimeException('Order fixture failed'); }
        $orders[] = $order->get_id();
        $file = dms_invoice_private_path($order->get_id());
        if (is_wp_error($file)) { throw new RuntimeException('Private path unavailable'); }
        file_put_contents($file, "%PDF-1.4\nlocal fixture " . $label);
        $private_files[] = $file;
    }
    $a = lpco_it_token($users[0]); $b = lpco_it_token($users[1]);
    foreach (array(array($a, $orders[0]), array($b, $orders[1])) as $pair) {
        $response = lpco_it_request('GET', '/dms/v1/orders/invoice', $pair[0], array('order_id' => $pair[1]));
        lpco_it_assert($response->get_status() === 200 && strpos($response->get_data(), '%PDF-') === 0, 'owner invoice');
        lpco_it_assert(strpos($response->get_headers()['Cache-Control'], 'no-store') !== false, 'invoice no-store');
        ob_start();
        $served = apply_filters('rest_pre_serve_request', false, $response, new WP_REST_Request('GET', '/dms/v1/orders/invoice'), rest_get_server());
        $body = ob_get_clean();
        lpco_it_assert($served && $body === $response->get_data(), 'PDF served as raw bytes');
    }
    foreach (array(array($a, $orders[1]), array($b, $orders[0])) as $pair) {
        $response = lpco_it_request('GET', '/dms/v1/orders/invoice', $pair[0], array('order_id' => $pair[1]));
        lpco_it_assert($response->get_status() === 403, 'cross-user invoice denied');
    }
    $response = lpco_it_request('GET', '/dms/v1/orders/invoice', '', array('order_id' => $orders[0], 'token' => 'legacy-token'));
    lpco_it_assert($response->get_status() === 401, 'legacy token alone denied');
    $response = lpco_it_request('GET', '/dms/v1/orders/invoice', 'invalid', array('order_id' => $orders[0]));
    lpco_it_assert($response->get_status() >= 400, 'invalid bearer denied');
    foreach (array(array($a, $users[1]), array($b, $users[0])) as $pair) {
        $response = lpco_it_request('GET', '/dms/v1/user/' . $pair[1], $pair[0]);
        lpco_it_assert($response->get_status() === 403, 'cross-user profile denied');
        $response = lpco_it_request('POST', '/dms/v1/user/' . $pair[1], $pair[0], array('company' => 'blocked'));
        lpco_it_assert($response->get_status() === 403, 'cross-user profile update denied');
    }
    $response = lpco_it_request('GET', '/dms/v1/user/' . $users[0], $a);
    lpco_it_assert($response->get_status() === 200, 'own profile allowed');
    $response = lpco_it_request('GET', '/dms/v1/user/' . $users[1] . '/orders', $a);
    lpco_it_assert($response->get_status() === 403, 'cross-user orders denied');
    $admin = lpco_it_token(1);
    $response = lpco_it_request('GET', '/dms/v1/orders/invoice', $admin, array('order_id' => $orders[0]));
    lpco_it_assert($response->get_status() === 200, 'authorized manager invoice');
    $order = wc_get_order($orders[0]);
    $order->update_meta_data('warehouse_codes', array('A', 'B'));
    $order->save();
    $restrict = static function() { return array('A'); };
    add_filter('dms_admin_allowed_warehouses_for_user', $restrict);
    try { $response = lpco_it_request('GET', '/dms/v1/orders/invoice', $admin, array('order_id' => $orders[0])); }
    finally { remove_filter('dms_admin_allowed_warehouses_for_user', $restrict); }
    lpco_it_assert($response->get_status() === 403, 'mixed warehouse invoice denied to partial manager');

    wp_set_current_user(1);
    $taxonomy = dms_admin_product_brand_taxonomy_v2();
    foreach (array('product_cat', $taxonomy) as $tax) {
        $existing = get_terms(array('taxonomy' => $tax, 'hide_empty' => false, 'fields' => 'ids'));
        foreach ($existing as $id) { $meta_backup[$id] = get_term_meta($id, 'menu_order', false); }
        foreach (array('one', 'two', 'three') as $label) {
            $term = wp_insert_term('lpco-it-' . $label . '-' . $suffix, $tax);
            if (is_wp_error($term)) { throw new RuntimeException('Term fixture failed'); }
            $terms[] = array($term['term_id'], $tax);
        }
    }
    $cats = array_reverse(array_column(array_slice($terms, 0, 3), 0));
    $brands = array_reverse(array_column(array_slice($terms, 3, 3), 0));
    wp_set_current_user(1);
    $snapshot = lpco_app_layout_storage_get();
    $saved = lpco_app_layout_config_save(array('categories' => $cats), 'categories', $snapshot['storage_revision']);
    lpco_it_assert(!is_wp_error($saved), 'category save');
    $stale = lpco_app_layout_config_save(array('brands' => $brands), 'brands', $snapshot['storage_revision']);
    lpco_it_assert(is_wp_error($stale) && $stale->get_error_code() === 'layout_conflict', 'stale save rejected');
    $saved = lpco_app_layout_config_save(array('brands' => $brands), 'brands', $saved['storage_revision']);
    lpco_it_assert(!is_wp_error($saved), 'brand save');
    $read = lpco_app_layout_storage_get();
    lpco_it_assert($read['categories'] === $cats && $read['brands'] === $brands, 'independent orders persist on reread');
    foreach (array($cats, $brands) as $ids) {
        foreach ($ids as $position => $id) {
            lpco_it_assert((int) get_term_meta($id, 'menu_order', true) === $position, 'term order persisted');
        }
    }
    $before = $read['storage_revision'];
    $fail = static function($check, $id, $key) { return $key === 'menu_order' ? false : $check; };
    add_filter('update_term_metadata', $fail, 10, 3);
    try { $failed = lpco_app_layout_config_save(array('categories' => array_reverse($cats)), 'categories', $before); }
    finally { remove_filter('update_term_metadata', $fail, 10); }
    lpco_it_assert(is_wp_error($failed) && lpco_app_layout_storage_get()['storage_revision'] === $before, 'failed term write rolls back');
    $brand_layout = lpco_layout_storage_snapshot('lpco_brand_category_layout');
    $layout = array('test-brand' => array('category_ids' => $cats, 'hidden_category_ids' => array()));
    $result = lpco_brand_category_layout_save($layout, $brand_layout['revision']);
    $stale = lpco_brand_category_layout_save($layout, $brand_layout['revision']);
    lpco_it_assert(!is_wp_error($result) && is_wp_error($stale) && $stale->get_error_code() === 'layout_conflict', 'brand-category revision enforced');
    $empty = lpco_brand_category_layout_save(array(), $result['revision']);
    $stale = lpco_brand_category_layout_save($layout, $brand_layout['revision']);
    lpco_it_assert(!is_wp_error($empty) && is_wp_error($stale) && $stale->get_error_code() === 'layout_conflict', 'empty layout retains a new generation');
} finally {
    wp_set_current_user(1);
    foreach ($option_backup as $name => $snapshot) {
        if (is_wp_error($snapshot)) { continue; }
        if ($snapshot['raw'] === null) { delete_option($name); }
        else { update_option($name, $snapshot['value']); }
    }
    foreach ($terms as $term) { wp_delete_term($term[0], $term[1]); }
    foreach ($meta_backup as $id => $values) {
        delete_term_meta($id, 'menu_order');
        foreach ($values as $value) { add_term_meta($id, 'menu_order', maybe_unserialize($value)); }
    }
    foreach ($private_files as $file) { if (is_file($file)) { unlink($file); } }
    foreach ($orders as $id) { $order = wc_get_order($id); if ($order) { $order->delete(true); } }
    if (!function_exists('wp_delete_user')) { require_once ABSPATH . 'wp-admin/includes/user.php'; }
    foreach ($users as $id) { wp_delete_user($id); }
}
echo "Isolated LPCO integration checks completed.\n";