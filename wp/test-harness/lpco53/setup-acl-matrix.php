<?php
/**
 * Creates two isolated test customers and a private-file ACL matrix.
 * Run only inside the disposable Docker WordPress environment.
 */

define('WP_USE_THEMES', false);
require '/var/www/html/wp-load.php';

if (!function_exists('lpco_acl_tables')) {
    fwrite(STDERR, "LPCO Services is not active.\n");
    exit(1);
}

function lpco_test_user($login, $company) {
    $user = get_user_by('login', $login);
    if (!$user) {
        $user_id = wp_insert_user(array(
            'user_login' => $login,
            'user_pass' => 'Local-Test-Only-53!',
            'user_email' => strtolower($login) . '@example.test',
            'display_name' => $company,
            'role' => 'subscriber',
        ));
        if (is_wp_error($user_id)) {
            throw new RuntimeException($user_id->get_error_message());
        }
        $user = get_userdata($user_id);
    }
    update_user_meta($user->ID, 'account_company_name', $company);
    return $user;
}

function lpco_test_insert_item($page_key, $type, $title, $asset_id, $mode, $users) {
    global $wpdb;
    $tables = lpco_acl_tables();
    $now = current_time('mysql', true);
    $wpdb->insert($tables['items'], array(
        'item_uuid' => wp_generate_uuid4(),
        'page_key' => $page_key,
        'item_type' => $type,
        'title' => $title,
        'body' => $type === 'text' ? '<p>' . esc_html($title) . '</p>' : '',
        'external_url' => '',
        'asset_id' => $asset_id,
        'sort_order' => 10,
        'enabled' => 1,
        'created_at' => $now,
        'updated_at' => $now,
    ));
    $item_id = (int) $wpdb->insert_id;
    if (!$item_id) {
        throw new RuntimeException('Unable to insert test item.');
    }
    lpco_acl_save_rule('item', (string) $item_id, array('mode' => $mode, 'users' => $users));
    return $item_id;
}

function lpco_test_insert_pdf($title, $contents) {
    global $wpdb;
    $tables = lpco_acl_tables();
    $uuid = wp_generate_uuid4();
    $relative = 'tests/' . $uuid . '.pdf';
    $path = lpco_acl_private_root() . '/' . $relative;
    if (!is_dir(dirname($path))) {
        wp_mkdir_p(dirname($path));
    }
    file_put_contents($path, $contents);
    $wpdb->insert($tables['assets'], array(
        'asset_uuid' => $uuid,
        'relative_path' => $relative,
        'original_name' => sanitize_file_name($title . '.pdf'),
        'mime_type' => 'application/pdf',
        'file_size' => strlen($contents),
        'sha256' => hash('sha256', $contents),
        'created_by' => 1,
        'created_at' => current_time('mysql', true),
    ));
    return array('id' => (int) $wpdb->insert_id, 'uuid' => $uuid);
}

function lpco_test_b64url($value) {
    return rtrim(strtr(base64_encode($value), '+/', '-_'), '=');
}

function lpco_test_jwt($user_id) {
    $now = time();
    $header = lpco_test_b64url(wp_json_encode(array('typ' => 'JWT', 'alg' => 'HS256')));
    $payload = lpco_test_b64url(wp_json_encode(array(
        'iss' => untrailingslashit((string) get_bloginfo('url')),
        'iat' => $now,
        'nbf' => $now - 1,
        'exp' => $now + 3600,
        'data' => array('user' => array('id' => (int) $user_id)),
    )));
    $signature = hash_hmac('sha256', $header . '.' . $payload, JWT_AUTH_SECRET_KEY, true);
    return $header . '.' . $payload . '.' . lpco_test_b64url($signature);
}

global $wpdb;
$tables = lpco_acl_tables();
foreach (array('rule_users', 'rules', 'items', 'assets') as $table_key) {
    $wpdb->query("DELETE FROM {$tables[$table_key]}");
}

$user_a = lpco_test_user('TUKAASLAN', 'مكتبة توكا أصلان');
$user_b = lpco_test_user('SECOND_LIBRARY', 'المكتبة الثانية');
$pdf_a = lpco_test_insert_pdf('tuka-statement', "%PDF-1.4\n% LPCO TUKAASLAN PRIVATE\n%%EOF\n");
$pdf_b = lpco_test_insert_pdf('second-statement', "%PDF-1.4\n% LPCO SECOND LIBRARY PRIVATE\n%%EOF\n");
$item_all = lpco_test_insert_item('accounts-matching', 'text', 'محتوى مشترك', 0, 'all_authenticated', array());
$item_a = lpco_test_insert_item('accounts-matching', 'pdf', 'كشف توكا أصلان', $pdf_a['id'], 'user', array($user_a->ID));
$item_b = lpco_test_insert_item('accounts-matching', 'pdf', 'كشف المكتبة الثانية', $pdf_b['id'], 'user', array($user_b->ID));

$matrix = array(
    'anonymous' => array(
        'all' => lpco_acl_can_view_subject('item', (string) $item_all, 0),
        'a' => lpco_acl_can_view_subject('item', (string) $item_a, 0),
        'b' => lpco_acl_can_view_subject('item', (string) $item_b, 0),
    ),
    'tuka' => array(
        'all' => lpco_acl_can_view_subject('item', (string) $item_all, $user_a->ID),
        'a' => lpco_acl_can_view_subject('item', (string) $item_a, $user_a->ID),
        'b' => lpco_acl_can_view_subject('item', (string) $item_b, $user_a->ID),
    ),
    'second' => array(
        'all' => lpco_acl_can_view_subject('item', (string) $item_all, $user_b->ID),
        'a' => lpco_acl_can_view_subject('item', (string) $item_a, $user_b->ID),
        'b' => lpco_acl_can_view_subject('item', (string) $item_b, $user_b->ID),
    ),
);

$expected = array(
    'anonymous' => array('all' => false, 'a' => false, 'b' => false),
    'tuka' => array('all' => true, 'a' => true, 'b' => false),
    'second' => array('all' => true, 'a' => false, 'b' => true),
);
if ($matrix !== $expected) {
    fwrite(STDERR, wp_json_encode(array('matrix' => $matrix, 'expected' => $expected)) . "\n");
    exit(2);
}

echo wp_json_encode(array(
    'matrix' => $matrix,
    'user_a' => (int) $user_a->ID,
    'user_b' => (int) $user_b->ID,
    'token_a' => lpco_test_jwt($user_a->ID),
    'token_b' => lpco_test_jwt($user_b->ID),
    'asset_a_uuid' => $pdf_a['uuid'],
    'asset_b_uuid' => $pdf_b['uuid'],
), JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES) . "\n";

