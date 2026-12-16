<?php
/**
 * Verifies page-level ACL composition and permission copying.
 * Run only inside the disposable Docker WordPress environment.
 */

define('WP_USE_THEMES', false);
require '/var/www/html/wp-load.php';

if (!function_exists('lpco_acl_tables')) {
    fwrite(STDERR, "LPCO Services is not active.\n");
    exit(1);
}

$user_a = get_user_by('login', 'TUKAASLAN');
$user_b = get_user_by('login', 'SECOND_LIBRARY');
if (!$user_a || !$user_b) {
    fwrite(STDERR, "Run setup-acl-matrix.php first.\n");
    exit(2);
}

global $wpdb;
$tables = lpco_acl_tables();
$items = $wpdb->get_results($wpdb->prepare(
    "SELECT id, title FROM {$tables['items']} WHERE page_key = %s ORDER BY id ASC",
    'accounts-matching'
), ARRAY_A);
$by_title = array();
foreach ($items as $item) {
    $by_title[$item['title']] = (int) $item['id'];
}

$source = $by_title['كشف توكا أصلان'] ?? 0;
$target = $by_title['كشف المكتبة الثانية'] ?? 0;
$shared = $by_title['محتوى مشترك'] ?? 0;
if (!$source || !$target || !$shared) {
    fwrite(STDERR, "Test items are missing.\n");
    exit(3);
}

$target_original = lpco_acl_get_rule('item', (string) $target);
$copied = lpco_acl_copy_rule('item', (string) $source, (string) $target);
$copy_rule = lpco_acl_get_rule('item', (string) $target);
$copy_ok = $copied && $copy_rule['mode'] === 'users' && $copy_rule['users'] === array((int) $user_a->ID);
lpco_acl_save_rule('item', (string) $target, $target_original);

$shared_original = lpco_acl_get_rule('item', (string) $shared);
lpco_acl_save_rule('item', (string) $shared, array('mode' => 'hidden'));
$hidden_ok = !lpco_acl_can_view_subject('item', (string) $shared, $user_a->ID)
    && !lpco_acl_can_view_subject('item', (string) $shared, $user_b->ID);
lpco_acl_save_rule('item', (string) $shared, $shared_original);

lpco_acl_save_rule('page', 'accounts-matching', array(
    'mode' => 'users',
    'users' => array($user_a->ID),
));

$matrix = array(
    'tuka_page' => lpco_acl_can_view_page('accounts-matching', $user_a->ID),
    'second_page' => lpco_acl_can_view_page('accounts-matching', $user_b->ID),
    'tuka_items' => count(lpco_acl_visible_items('accounts-matching', $user_a->ID)),
    'second_items' => count(lpco_acl_visible_items('accounts-matching', $user_b->ID)),
    'copy_rule' => $copy_ok,
    'hidden_rule' => $hidden_ok,
);

$expected = array(
    'tuka_page' => true,
    'second_page' => false,
    'tuka_items' => 2,
    'second_items' => 0,
    'copy_rule' => true,
    'hidden_rule' => true,
);

if ($matrix !== $expected) {
    fwrite(STDERR, wp_json_encode(array('matrix' => $matrix, 'expected' => $expected)) . "\n");
    exit(4);
}

echo wp_json_encode($matrix, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES) . "\n";

