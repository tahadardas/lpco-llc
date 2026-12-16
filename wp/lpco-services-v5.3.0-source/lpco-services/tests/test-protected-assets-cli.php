<?php
/**
 * Regression checks for customer-service page and protected-asset isolation.
 */

define('ABSPATH', 'C:/srv/www/public/');
define('ARRAY_A', 'ARRAY_A');
$failures = array();
$GLOBALS['lpco_test_user_id'] = 12;
$GLOBALS['lpco_test_rules'] = array(
    'page:accounts-matching' => array('mode' => 'users', 'users' => array(12)),
    'item:55' => array('mode' => 'users', 'users' => array(12)),
);

class LPCO_Test_WPDB {
    public $prefix = 'wp_';
    public function prepare($query, ...$args) { return array('query' => $query, 'args' => $args); }
    public function get_results($prepared) {
        if (strpos($prepared['query'], 'lpco_service_items') !== false) {
            return (int) ($prepared['args'][0] ?? 0) === 9
                ? array(array('id' => 55, 'page_key' => 'accounts-matching'))
                : array();
        }
        return array();
    }
    public function get_var($prepared) {
        $key = (string) ($prepared['args'][0] ?? '') . ':' . (string) ($prepared['args'][1] ?? '');
        return $GLOBALS['lpco_test_rules'][$key]['mode'] ?? null;
    }
    public function get_col($prepared) {
        $key = (string) ($prepared['args'][0] ?? '') . ':' . (string) ($prepared['args'][1] ?? '');
        return $GLOBALS['lpco_test_rules'][$key]['users'] ?? array();
    }
}
$GLOBALS['wpdb'] = new LPCO_Test_WPDB();

function add_action() {}
function add_filter() {}
function wp_normalize_path($path) { return str_replace('\\', '/', (string) $path); }
function untrailingslashit($value) { return rtrim((string) $value, '/\\'); }
function sanitize_key($value) { return preg_replace('/[^a-z0-9_\-]/', '', strtolower((string) $value)); }
function sanitize_text_field($value) { return trim((string) $value); }
function absint($value) { return abs((int) $value); }
function get_current_user_id() { return $GLOBALS['lpco_test_user_id']; }
function user_can() { return false; }
function get_option($key, $default = false) { return $key === 'lpco_acl_schema_version' ? '5.4.0' : $default; }

function lpco_asset_assert($condition, $message) {
    global $failures;
    if (!$condition) {
        $failures[] = $message;
    }
}

$plugin_root = dirname(__DIR__);
require_once $plugin_root . '/includes/access-control.php';

lpco_asset_assert(lpco_acl_path_is_within('C:/vault/lpco/2026/file.pdf', 'C:/vault/lpco') === true, 'A real child path must be accepted.');
lpco_asset_assert(lpco_acl_path_is_within('C:/vault/lpco-copy/file.pdf', 'C:/vault/lpco') === false, 'A sibling with a shared prefix must be rejected.');
lpco_asset_assert(lpco_acl_path_is_within('C:/vault/lpco', 'C:/vault/lpco', false) === false, 'The storage directory itself is not a deliverable asset.');
lpco_asset_assert(lpco_acl_path_is_within('C:\\VAULT\\LPCO\\file.pdf', 'c:/vault/lpco') === true, 'Windows path comparison must be normalized and case-insensitive.');
lpco_asset_assert(lpco_acl_can_view_asset(9, 12) === true, 'A member allowed by both page and item ACLs must retain asset access.');
lpco_asset_assert(lpco_acl_can_view_asset(9, 123) === false, 'A different member must not inherit another member\'s asset access.');
lpco_asset_assert(lpco_acl_can_view_asset(10, 12) === false, 'An unlinked asset must never be downloadable.');

$access_source = file_get_contents($plugin_root . '/includes/access-control.php');
$plugin_source = file_get_contents($plugin_root . '/lpco-services.php');

lpco_asset_assert(strpos($plugin_source, 'function lpco50_legacy_asset_reference') !== false, 'The legacy asset compatibility adapter is missing.');
lpco_asset_assert(strpos($plugin_source, 'lpco50_legacy_asset_reference($url)') !== false, 'The legacy asset endpoint must authorize the requested reference.');
lpco_asset_assert(strpos($plugin_source, 'lpco_acl_can_view_page($key,$user_id)') !== false, 'Legacy assets must inherit their page ACL.');
lpco_asset_assert(strpos($access_source, "lpco_acl_can_view_subject('item', (string) \$item['id'], \$user_id)") !== false, 'Protected assets must enforce their item ACL.');
lpco_asset_assert(strpos($access_source, '!lpco_acl_private_storage_is_secure()') !== false, 'Asset delivery must fail closed if private storage moves under a web root.');
lpco_asset_assert(strpos($access_source, 'lpco_acl_path_is_within($path, $root, false)') !== false, 'Asset delivery must verify the resolved physical path.');
lpco_asset_assert(strpos($access_source, "'Cache-Control', 'private, no-store, no-cache, must-revalidate, max-age=0'") !== false, 'Private asset REST responses must forbid shared caching.');
lpco_asset_assert(strpos($access_source, "add_filter('rest_prepare_page'") !== false, 'Native WordPress page REST responses must enforce service ACL.');
lpco_asset_assert(strpos($access_source, "add_filter('rest_page_query'") !== false, 'Native WordPress page collections must exclude denied services.');
lpco_asset_assert(strpos($access_source, "add_action('pre_get_posts'") !== false, 'Search and feed queries must exclude denied services.');
lpco_asset_assert(strpos($access_source, "add_filter('oembed_response_data'") !== false, 'oEmbed responses must not disclose a denied service page.');

if (!empty($failures)) {
    fwrite(STDERR, "Protected asset regression failures:\n- " . implode("\n- ", $failures) . "\n");
    exit(1);
}

fwrite(STDOUT, "Protected asset and service-page isolation checks passed.\n");
