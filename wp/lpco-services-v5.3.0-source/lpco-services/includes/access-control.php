<?php
/**
 * Customer-scoped content access control and private assets.
 *
 * This file belongs to the existing LPCO Customer Services plugin. It does
 * not alter DMS data; WordPress user IDs are only read to evaluate access.
 */

if (!defined('ABSPATH')) {
    exit;
}

function lpco_acl_tables() {
    global $wpdb;
    return array(
        'rules'         => $wpdb->prefix . 'lpco_service_acl',
        'rule_users'    => $wpdb->prefix . 'lpco_service_acl_users',
        'items'         => $wpdb->prefix . 'lpco_service_items',
        'assets'        => $wpdb->prefix . 'lpco_service_assets',
    );
}

function lpco_acl_install() {
    global $wpdb;
    require_once ABSPATH . 'wp-admin/includes/upgrade.php';
    $tables  = lpco_acl_tables();
    $charset = $wpdb->get_charset_collate();

    dbDelta("CREATE TABLE {$tables['rules']} (
        subject_type varchar(32) NOT NULL,
        subject_key varchar(191) NOT NULL,
        access_mode varchar(24) NOT NULL DEFAULT 'all_authenticated',
        updated_at datetime NOT NULL,
        PRIMARY KEY  (subject_type, subject_key),
        KEY access_mode (access_mode)
    ) $charset;");
    dbDelta("CREATE TABLE {$tables['rule_users']} (
        subject_type varchar(32) NOT NULL,
        subject_key varchar(191) NOT NULL,
        user_id bigint(20) unsigned NOT NULL,
        PRIMARY KEY  (subject_type, subject_key, user_id),
        KEY user_id (user_id)
    ) $charset;");
    dbDelta("CREATE TABLE {$tables['assets']} (
        id bigint(20) unsigned NOT NULL AUTO_INCREMENT,
        asset_uuid char(36) NOT NULL,
        relative_path varchar(255) NOT NULL,
        original_name varchar(255) NOT NULL,
        mime_type varchar(120) NOT NULL,
        file_size bigint(20) unsigned NOT NULL DEFAULT 0,
        sha256 char(64) NOT NULL,
        created_by bigint(20) unsigned NOT NULL DEFAULT 0,
        created_at datetime NOT NULL,
        PRIMARY KEY  (id),
        UNIQUE KEY asset_uuid (asset_uuid),
        KEY sha256 (sha256)
    ) $charset;");
    dbDelta("CREATE TABLE {$tables['items']} (
        id bigint(20) unsigned NOT NULL AUTO_INCREMENT,
        item_uuid char(36) NOT NULL,
        page_key varchar(100) NOT NULL,
        item_type varchar(24) NOT NULL,
        title text NOT NULL,
        body longtext NOT NULL,
        external_url text NOT NULL,
        asset_id bigint(20) unsigned NOT NULL DEFAULT 0,
        sort_order int(11) NOT NULL DEFAULT 0,
        enabled tinyint(1) unsigned NOT NULL DEFAULT 1,
        created_at datetime NOT NULL,
        updated_at datetime NOT NULL,
        PRIMARY KEY  (id),
        UNIQUE KEY item_uuid (item_uuid),
        KEY page_order (page_key, enabled, sort_order),
        KEY asset_id (asset_id)
    ) $charset;");

    lpco_acl_prepare_private_storage();
    if (!get_option('lpco_acl_revision')) {
        add_option('lpco_acl_revision', 1, '', false);
    }
    update_option('lpco_acl_schema_version', '5.4.0', false);
}

add_action('plugins_loaded', function () {
    if (get_option('lpco_acl_schema_version') !== '5.4.0') {
        lpco_acl_install();
    }
}, 20);

function lpco_acl_private_root() {
    if (defined('LPCO_SERVICES_PRIVATE_DIR') && LPCO_SERVICES_PRIVATE_DIR) {
        return wp_normalize_path(untrailingslashit(LPCO_SERVICES_PRIVATE_DIR));
    }
    return wp_normalize_path(dirname(ABSPATH) . '/lpco-services-private');
}

function lpco_acl_path_is_within($path, $root, $allow_root = true) {
    $path = rtrim(wp_normalize_path((string) $path), '/');
    $root = rtrim(wp_normalize_path((string) $root), '/');
    if ($path === '' || $root === '') {
        return false;
    }
    if (DIRECTORY_SEPARATOR === '\\') {
        $path = strtolower($path);
        $root = strtolower($root);
    }
    if ($path === $root) {
        return (bool) $allow_root;
    }
    return strpos($path . '/', $root . '/') === 0;
}

function lpco_acl_prepare_private_storage() {
    $root = lpco_acl_private_root();
    if (!is_dir($root) && !wp_mkdir_p($root)) {
        return false;
    }
    $guards = array(
        '.htaccess' => "Require all denied\nDeny from all\n",
        'web.config' => "<?xml version=\"1.0\" encoding=\"UTF-8\"?><configuration><system.webServer><security><authorization><remove users=\"*\" roles=\"\" verbs=\"\"/><add accessType=\"Deny\" users=\"*\"/></authorization></security></system.webServer></configuration>",
        'index.php' => "<?php\nhttp_response_code(404);\nexit;\n",
    );
    foreach ($guards as $name => $contents) {
        $path = $root . '/' . $name;
        if (!file_exists($path)) {
            @file_put_contents($path, $contents, LOCK_EX);
        }
    }
    return is_writable($root);
}

function lpco_acl_private_storage_is_secure() {
    $root = realpath(lpco_acl_private_root());
    if ($root === false) {
        return false;
    }
    $web_root = realpath(untrailingslashit(ABSPATH));
    if ($web_root !== false && lpco_acl_path_is_within($root, $web_root)) {
        return false;
    }
    $document_root = isset($_SERVER['DOCUMENT_ROOT']) ? realpath((string) $_SERVER['DOCUMENT_ROOT']) : false;
    return $document_root === false || !lpco_acl_path_is_within($root, $document_root);
}

function lpco_acl_touch_revision() {
    $revision = max(1, (int) get_option('lpco_acl_revision', 1)) + 1;
    update_option('lpco_acl_revision', $revision, false);
    return $revision;
}

function lpco_acl_normalize_mode($mode) {
    $mode = sanitize_key((string) $mode);
    if ($mode === 'user') {
        $mode = 'users';
    }
    return in_array($mode, array('all_authenticated', 'users', 'hidden'), true)
        ? $mode
        : 'all_authenticated';
}

function lpco_acl_clean_ids($values) {
    if (!is_array($values)) {
        $values = preg_split('/[\s,]+/', (string) $values, -1, PREG_SPLIT_NO_EMPTY);
    }
    return array_values(array_unique(array_filter(array_map('absint', $values))));
}

/**
 * Prime several rules of one subject type with a bounded set of SQL queries.
 *
 * The directory and managed-item endpoints can evaluate many rules in one
 * request. Priming avoids an N+1 query for every page or content item while
 * preserving the same request-local cache used by lpco_acl_get_rule().
 */
function lpco_acl_prime_rules($subject_type, $subject_keys) {
    global $wpdb;
    $subject_type = sanitize_key($subject_type);
    $subject_keys = array_values(array_unique(array_filter(array_map('sanitize_text_field', (array) $subject_keys), 'strlen')));
    if ($subject_type === '' || !$subject_keys || get_option('lpco_acl_schema_version') !== '5.4.0') {
        return;
    }
    if (!isset($GLOBALS['lpco_acl_rule_cache']) || !is_array($GLOBALS['lpco_acl_rule_cache'])) {
        $GLOBALS['lpco_acl_rule_cache'] = array();
    }
    $missing = array_values(array_filter($subject_keys, function ($subject_key) use ($subject_type) {
        return !isset($GLOBALS['lpco_acl_rule_cache'][$subject_type . ':' . $subject_key]);
    }));
    if (!$missing) {
        return;
    }

    $default = array('mode' => 'all_authenticated', 'users' => array());
    foreach ($missing as $subject_key) {
        $GLOBALS['lpco_acl_rule_cache'][$subject_type . ':' . $subject_key] = $default;
    }

    $tables = lpco_acl_tables();
    $placeholders = implode(',', array_fill(0, count($missing), '%s'));
    $arguments = array_merge(array($subject_type), $missing);
    $rules = $wpdb->get_results($wpdb->prepare(
        "SELECT subject_key, access_mode FROM {$tables['rules']} WHERE subject_type = %s AND subject_key IN ({$placeholders})",
        $arguments
    ), ARRAY_A);
    if (!$rules) {
        return;
    }
    $saved_keys = array();
    foreach ($rules as $row) {
        $subject_key = (string) $row['subject_key'];
        $saved_keys[] = $subject_key;
        $GLOBALS['lpco_acl_rule_cache'][$subject_type . ':' . $subject_key] = array(
            'mode' => lpco_acl_normalize_mode($row['access_mode']),
            'users' => array(),
        );
    }

    $saved_placeholders = implode(',', array_fill(0, count($saved_keys), '%s'));
    $saved_arguments = array_merge(array($subject_type), $saved_keys);
    $user_rows = $wpdb->get_results($wpdb->prepare(
        "SELECT subject_key, user_id FROM {$tables['rule_users']} WHERE subject_type = %s AND subject_key IN ({$saved_placeholders})",
        $saved_arguments
    ), ARRAY_A);
    foreach ($user_rows as $row) {
        $GLOBALS['lpco_acl_rule_cache'][$subject_type . ':' . $row['subject_key']]['users'][] = absint($row['user_id']);
    }
}

function lpco_acl_get_rule($subject_type, $subject_key) {
    global $wpdb;
    $subject_type = sanitize_key($subject_type);
    $subject_key  = sanitize_text_field((string) $subject_key);
    $cache_key    = $subject_type . ':' . $subject_key;
    if (isset($GLOBALS['lpco_acl_rule_cache'][$cache_key])) {
        return $GLOBALS['lpco_acl_rule_cache'][$cache_key];
    }
    $default = array('mode' => 'all_authenticated', 'users' => array());
    if (get_option('lpco_acl_schema_version') !== '5.4.0') {
        return $default;
    }
    $tables = lpco_acl_tables();
    $mode = $wpdb->get_var($wpdb->prepare(
        "SELECT access_mode FROM {$tables['rules']} WHERE subject_type = %s AND subject_key = %s",
        $subject_type,
        $subject_key
    ));
    if ($mode === null) {
        $GLOBALS['lpco_acl_rule_cache'][$cache_key] = $default;
        return $default;
    }
    $rule = array(
        'mode'   => lpco_acl_normalize_mode($mode),
        'users' => array_map('absint', $wpdb->get_col($wpdb->prepare(
            "SELECT user_id FROM {$tables['rule_users']} WHERE subject_type = %s AND subject_key = %s",
            $subject_type,
            $subject_key
        ))),
    );
    $GLOBALS['lpco_acl_rule_cache'][$cache_key] = $rule;
    return $rule;
}

function lpco_acl_save_rule($subject_type, $subject_key, $input) {
    global $wpdb;
    $subject_type = sanitize_key($subject_type);
    $subject_key  = sanitize_text_field((string) $subject_key);
    if ($subject_type === '' || $subject_key === '') {
        return false;
    }
    $input  = is_array($input) ? $input : array();
    $mode   = lpco_acl_normalize_mode($input['mode'] ?? 'all_authenticated');
    $users = $mode === 'users'
        ? lpco_acl_clean_ids($input['users'] ?? array())
        : array();
    $tables = lpco_acl_tables();
    $wpdb->replace($tables['rules'], array(
        'subject_type' => $subject_type,
        'subject_key'  => $subject_key,
        'access_mode'  => $mode,
        'updated_at'   => current_time('mysql', true),
    ), array('%s', '%s', '%s', '%s'));
    $wpdb->delete($tables['rule_users'], array('subject_type' => $subject_type, 'subject_key' => $subject_key), array('%s', '%s'));
    foreach ($users as $user_id) {
        if (get_userdata($user_id)) {
            $wpdb->insert($tables['rule_users'], array('subject_type' => $subject_type, 'subject_key' => $subject_key, 'user_id' => $user_id), array('%s', '%s', '%d'));
        }
    }
    unset($GLOBALS['lpco_acl_rule_cache'][$subject_type . ':' . $subject_key]);
    lpco_acl_touch_revision();
    return true;
}

function lpco_acl_copy_rule($subject_type, $source_key, $target_key) {
    $source_key = sanitize_text_field((string) $source_key);
    $target_key = sanitize_text_field((string) $target_key);
    if ($source_key === '' || $target_key === '') {
        return false;
    }
    return lpco_acl_save_rule($subject_type, $target_key, lpco_acl_get_rule($subject_type, $source_key));
}

function lpco_acl_can_view_subject($subject_type, $subject_key, $user_id = 0) {
    $user_id = $user_id ? absint($user_id) : get_current_user_id();
    if ($user_id && user_can($user_id, 'manage_options')) {
        return true;
    }
    if (!$user_id) {
        return false;
    }
    $rule = lpco_acl_get_rule($subject_type, $subject_key);
    if ($rule['mode'] === 'all_authenticated') {
        return true;
    }
    if ($rule['mode'] === 'users') {
        return in_array($user_id, $rule['users'], true);
    }
    return false;
}

function lpco_acl_can_view_page($page_key, $user_id = 0) {
    return lpco_acl_can_view_subject('page', sanitize_key($page_key), $user_id);
}

function lpco_acl_legacy_card_key($page_key, $card, $index = 0) {
    if (is_array($card) && !empty($card['_acl_id'])) {
        return sanitize_text_field((string) $card['_acl_id']);
    }
    $seed = sanitize_key($page_key) . '|' . (string) ($card['title'] ?? '') . '|' . (string) ($card['url'] ?? '') . '|' . (int) $index;
    return 'legacy-' . substr(hash('sha256', $seed), 0, 32);
}

function lpco_acl_rest_authenticate($request) {
    if (get_current_user_id() > 0) {
        return true;
    }
    if (function_exists('dms_validate_jwt_request')) {
        $result = dms_validate_jwt_request($request);
        if (is_wp_error($result)) {
            return $result;
        }
        return get_current_user_id() > 0
            ? true
            : new WP_Error('lpco_auth_binding_failed', 'تعذر ربط الطلب بحساب الزبون.', array('status' => 401));
    }
    return new WP_Error('lpco_auth_required', 'يرجى تسجيل الدخول للاستفادة من خدماتنا الإلكترونية.', array('status' => 401));
}

function lpco_acl_user_label($user_id) {
    $user = get_userdata(absint($user_id));
    if (!$user) {
        return '';
    }
    $company = (string) get_user_meta($user->ID, 'account_company_name', true);
    if ($company === '') {
        $company = (string) get_user_meta($user->ID, 'billing_company', true);
    }
    return trim(($company !== '' ? $company . ' — ' : '') . $user->user_login . ' (#' . $user->ID . ')');
}

function lpco_acl_rule_summary($rule) {
    $rule = wp_parse_args((array) $rule, array('mode' => 'all_authenticated', 'users' => array()));
    $mode = lpco_acl_normalize_mode($rule['mode']);
    if ($mode === 'all_authenticated') {
        return 'جميع الأعضاء المسجلين';
    }
    if ($mode === 'hidden') {
        return 'مخفي عن جميع الأعضاء';
    }
    $labels = array_values(array_filter(array_map('lpco_acl_user_label', lpco_acl_clean_ids($rule['users']))));
    return $labels ? implode('، ', $labels) : 'لم يتم اختيار أعضاء';
}

function lpco_acl_render_rule_editor($name, $rule) {
    $rule = wp_parse_args((array) $rule, array('mode' => 'all_authenticated', 'users' => array()));
    $rule['mode'] = lpco_acl_normalize_mode($rule['mode']);
    $display_mode = $rule['mode'] === 'all_authenticated' ? 'all_authenticated' : 'users';
    $name = esc_attr($name);
    echo '<div class="lpco-acl-editor" data-mode="' . esc_attr($display_mode) . '">';
    echo '<select class="lpco-acl-mode" name="' . $name . '[mode]">';
    foreach (array('all_authenticated' => 'جميع الأعضاء المسجلين', 'users' => 'أعضاء محددون فقط') as $value => $label) {
        echo '<option value="' . esc_attr($value) . '" ' . selected($display_mode, $value, false) . '>' . esc_html($label) . '</option>';
    }
    echo '</select>';
    echo '<div class="lpco-acl-users">';
    lpco_acl_render_user_picker($name . '[users][]', $rule['users']);
    echo '</div>';
    echo '</div>';
}

function lpco_acl_render_user_picker($input_name, $user_ids) {
    $input_name = esc_attr((string) $input_name);
    echo '<div class="lpco-user-picker" data-input-name="' . $input_name . '"><input type="search" class="regular-text lpco-user-search" placeholder="ابحث بالاسم التجاري أو اسم المستخدم أو رقم الحساب (User ID)"><div class="lpco-user-results"></div><div class="lpco-user-selected">';
    foreach (lpco_acl_clean_ids($user_ids) as $user_id) {
        $label = lpco_acl_user_label($user_id);
        if ($label === '') {
            continue;
        }
        echo '<span class="lpco-user-chip" data-user-id="' . absint($user_id) . '"><input type="hidden" name="' . $input_name . '" value="' . absint($user_id) . '"><span>' . esc_html($label) . '</span><button type="button" aria-label="إزالة">×</button></span>';
    }
    echo '</div></div>';
}

add_action('wp_ajax_lpco_acl_search_users', function () {
    if (!current_user_can('manage_options')) {
        wp_send_json_error(array('message' => 'غير مصرح'), 403);
    }
    check_ajax_referer('lpco_acl_user_search', 'nonce');
    $term = sanitize_text_field(wp_unslash($_GET['q'] ?? ''));
    if (strlen($term) < 2 && !ctype_digit($term)) {
        wp_send_json_success(array());
    }
    $ids = array();
    if (ctype_digit($term) && get_userdata((int) $term)) {
        $ids[] = (int) $term;
    }
    $users = get_users(array(
        'number'         => 20,
        'search'         => '*' . $term . '*',
        'search_columns' => array('user_login', 'user_nicename', 'display_name', 'user_email'),
        'fields'         => 'ID',
    ));
    $ids = array_merge($ids, array_map('absint', $users));
    $company_users = get_users(array(
        'number'     => 20,
        'fields'     => 'ID',
        'meta_query' => array('relation' => 'OR',
            array('key' => 'account_company_name', 'value' => $term, 'compare' => 'LIKE'),
            array('key' => 'billing_company', 'value' => $term, 'compare' => 'LIKE'),
        ),
    ));
    $ids = array_slice(array_values(array_unique(array_merge($ids, array_map('absint', $company_users)))), 0, 20);
    $results = array();
    foreach ($ids as $user_id) {
        $user = get_userdata($user_id);
        if (!$user || user_can($user_id, 'manage_options')) {
            continue;
        }
        $results[] = array('id' => $user_id, 'label' => lpco_acl_user_label($user_id));
    }
    wp_send_json_success($results);
});

add_action('admin_enqueue_scripts', function () {
    $page = sanitize_key($_GET['page'] ?? '');
    if (!current_user_can('manage_options') || $page !== 'lpco4-content') {
        return;
    }
    wp_enqueue_script('jquery');
    wp_enqueue_style('common');
    $nonce = wp_create_nonce('lpco_acl_user_search');
    $css = '.lpco-acl-manager{max-width:1180px;margin-top:18px}.lpco-acl-manager-head{background:#fff;border:1px solid #dcdcde;border-right:4px solid #d31225;border-radius:10px;padding:16px 18px;margin-bottom:16px}.lpco-acl-manager-head p{margin:5px 0}.lpco-acl-page-rule{background:#fff;border:1px solid #dcdcde;border-right:5px solid #d31225;border-radius:12px;padding:18px;margin:16px 0;box-shadow:0 2px 8px rgba(0,0,0,.04)}.lpco-acl-page-rule h3{margin:0 0 6px}.lpco-acl-box{background:#fff;border:1px solid #dcdcde;border-radius:12px;padding:0;margin:16px 0;box-shadow:0 2px 8px rgba(0,0,0,.04);overflow:visible}.lpco-acl-box.is-new{border-style:dashed}.lpco-acl-box-header{display:flex;align-items:center;justify-content:space-between;gap:12px;padding:14px 18px;border-bottom:1px solid #ececef;background:#f8f8f9;border-radius:12px 12px 0 0}.lpco-acl-box-header h3{margin:0;font-size:16px}.lpco-acl-box-meta{display:flex;align-items:center;justify-content:flex-end;gap:8px;flex-wrap:wrap}.lpco-acl-summary{display:inline-flex;max-width:620px;border-radius:999px;padding:4px 10px;background:#fff;border:1px solid #dcdcde;color:#3c434a;font-size:12px;font-weight:600}.lpco-acl-status{display:inline-flex;align-items:center;border-radius:999px;padding:4px 10px;background:#edf7ed;color:#146c2e;font-size:12px;font-weight:700}.lpco-acl-status.is-hidden{background:#f3f4f5;color:#646970}.lpco-acl-status.is-new{background:#fff1f2;color:#b60e20}.lpco-acl-box form{padding:18px}.lpco-acl-item-grid{display:grid;grid-template-columns:minmax(190px,1fr) minmax(260px,2fr) minmax(110px,.5fr) minmax(150px,.7fr);gap:14px;align-items:end}.lpco-acl-content-grid{display:grid;grid-template-columns:2fr 1fr;gap:14px;margin-top:16px}.lpco-acl-field{display:flex;flex-direction:column;gap:6px;font-weight:600}.lpco-acl-field>span{color:#1d2327}.lpco-acl-field input:not([type=checkbox]),.lpco-acl-field select,.lpco-acl-field textarea{width:100%;max-width:none}.lpco-acl-visible-toggle{display:flex;align-items:center;gap:8px;min-height:32px;font-weight:600}.lpco-acl-file-row{margin-top:16px;padding:12px 14px;background:#f6f7f7;border:1px solid #e2e4e7;border-radius:8px}.lpco-acl-file-row label{display:flex;align-items:center;flex-wrap:wrap;gap:10px;font-weight:600}.lpco-acl-current-file{display:inline-flex;margin-top:9px;color:#2271b1;font-weight:600}.lpco-acl-beneficiaries{margin-top:18px;padding:16px;background:#fff8f8;border:1px solid #f1d5d8;border-right:4px solid #d31225;border-radius:10px}.lpco-acl-beneficiaries h4{margin:0 0 5px;font-size:15px}.lpco-acl-beneficiaries .description{margin:0 0 12px;color:#50575e}.lpco-acl-copy{margin-top:14px}.lpco-acl-copy select{width:100%;max-width:560px}.lpco-acl-editor{display:grid;grid-template-columns:minmax(220px,320px) minmax(280px,1fr);gap:14px;align-items:start}.lpco-acl-mode{width:100%}.lpco-acl-users{margin:0}.lpco-user-picker{position:relative}.lpco-user-search{width:100%;max-width:560px}.lpco-user-results{background:#fff;border:1px solid #8c8f94;border-radius:6px;box-shadow:0 5px 16px rgba(0,0,0,.12);width:100%;max-width:560px;position:absolute;top:100%;right:0;z-index:30;max-height:230px;overflow:auto}.lpco-user-result{display:block;width:100%;text-align:right;padding:9px 11px;border:0;border-bottom:1px solid #eee;background:#fff;cursor:pointer}.lpco-user-result:hover,.lpco-user-result:focus{background:#f0f6fc;color:#135e96}.lpco-user-selected{display:flex;flex-wrap:wrap;gap:7px;margin-top:8px}.lpco-user-chip{display:inline-flex;gap:7px;align-items:center;background:#f0f0f1;border:1px solid #dcdcde;border-radius:16px;padding:5px 10px;margin:0}.lpco-user-chip button{border:0;background:transparent;cursor:pointer;color:#b32d2e;font-size:16px;line-height:1}.lpco-acl-actions{margin-top:14px}.lpco-private-ok{color:#087a2f;font-weight:600}.lpco-private-warning{color:#b32d2e;font-weight:700}@media(max-width:900px){.lpco-acl-item-grid,.lpco-acl-content-grid,.lpco-acl-editor{grid-template-columns:1fr}.lpco-acl-box-header{align-items:flex-start;flex-direction:column}.lpco-acl-box form{padding:14px}}';
    $css .= '.lpco-acl-manager{max-width:none!important;width:100%;margin-top:14px}.lpco-acl-manager-head{display:flex;align-items:center;justify-content:space-between;gap:18px;padding:14px 18px;margin-bottom:10px}.lpco-acl-manager-head h2{margin:0 0 3px}.lpco-acl-manager-head p{color:#646970}.lpco-acl-add{min-height:38px!important;display:inline-flex!important;align-items:center!important;padding:0 18px!important;background:#d31225!important;border-color:#b80f20!important}.lpco-acl-page-rule{padding:0!important;margin:12px 0!important}.lpco-acl-page-rule>summary{display:flex;align-items:center;justify-content:space-between;gap:16px;cursor:pointer;padding:14px 18px;list-style:none}.lpco-acl-page-rule>summary::-webkit-details-marker{display:none}.lpco-acl-page-rule>summary span{color:#646970;font-size:13px}.lpco-acl-page-rule-body{padding:0 18px 16px;border-top:1px solid #ececef}.lpco-acl-list{background:#fff;border:1px solid #dcdcde;border-radius:10px;overflow:auto}.lpco-acl-list table{border:0;box-shadow:none}.lpco-acl-list th{font-weight:700;color:#1d2327;background:#f6f7f7}.lpco-acl-list th,.lpco-acl-list td{padding:13px 15px;vertical-align:middle}.lpco-acl-list td:first-child strong{display:block;font-size:14px}.lpco-acl-list td:first-child small{display:block;color:#646970;margin-top:3px;word-break:break-all}.lpco-acl-actions-col{width:230px}.lpco-acl-row-actions{white-space:nowrap}.lpco-acl-row-actions form{display:inline}.lpco-acl-delete{color:#b32d2e!important;border-color:#dba7ab!important}.lpco-acl-type{display:inline-flex;background:#f0f0f1;border-radius:999px;padding:5px 9px}.lpco-acl-beneficiary-text{display:block;max-width:480px;line-height:1.55}.lpco-acl-empty{text-align:center!important;padding:35px!important;color:#646970}.lpco-acl-modal{position:fixed;inset:0;z-index:100100;background:rgba(29,35,39,.62);display:flex;align-items:flex-start;justify-content:center;padding:42px 24px;overflow:auto}.lpco-acl-modal-panel{width:min(920px,100%);background:#fff;border-radius:14px;box-shadow:0 20px 70px rgba(0,0,0,.28);overflow:hidden}.lpco-acl-modal-head{display:flex;align-items:center;justify-content:space-between;padding:15px 20px;border-bottom:1px solid #e2e4e7;background:#f6f7f7}.lpco-acl-modal-head h2{margin:0;font-size:20px}.lpco-acl-modal-close{display:inline-flex;align-items:center;justify-content:center;width:34px;height:34px;border-radius:50%;text-decoration:none;font-size:27px;color:#50575e;background:#fff;border:1px solid #dcdcde}.lpco-acl-item-form{padding:20px}.lpco-acl-form-grid{display:grid;grid-template-columns:2fr 1fr;gap:16px}.lpco-acl-conditional{margin-top:16px}.lpco-acl-beneficiaries{margin-top:18px;padding:15px}.lpco-acl-beneficiaries h3{margin:0 0 5px;font-size:16px}.lpco-acl-advanced{margin-top:16px;border:1px solid #dcdcde;border-radius:8px;background:#f6f7f7}.lpco-acl-advanced>summary{cursor:pointer;padding:11px 14px;font-weight:600}.lpco-acl-advanced-body{padding:0 14px 14px;border-top:1px solid #dcdcde}.lpco-acl-modal-actions{display:flex;align-items:center;gap:9px;margin-top:18px;padding-top:16px;border-top:1px solid #ececef}.lpco-acl-preview-body{padding:20px;min-height:180px}.lpco-acl-preview-body img{display:block;max-width:100%;height:auto;margin:auto}.lpco-acl-preview-body iframe{display:block;width:100%;height:68vh;border:1px solid #dcdcde;border-radius:8px}.lpco-private-ok,.lpco-private-warning{margin:8px 2px 12px}@media(max-width:782px){.lpco-acl-manager-head{align-items:stretch;flex-direction:column}.lpco-acl-add{justify-content:center}.lpco-acl-form-grid,.lpco-acl-editor{grid-template-columns:1fr!important}.lpco-acl-modal{padding:12px}.lpco-acl-list{overflow-x:auto}.lpco-acl-list table{min-width:760px}}';
    $css .= '.lpco-general-editor{margin-top:16px;background:#fff;border:1px solid #dcdcde;border-radius:10px}.lpco-general-editor>summary{display:flex;align-items:center;justify-content:space-between;gap:14px;cursor:pointer;padding:14px 18px}.lpco-general-editor>summary span{color:#646970;font-size:13px}.lpco-general-editor-body{padding:0 18px 18px;border-top:1px solid #ececef}';
    wp_add_inline_style('common', $css);
    $script = <<<'JS'
jQuery(function($){
  const nonce=__LPCO_NONCE__;
  function sync(root){
    const mode=root.querySelector('.lpco-acl-mode').value;
    const users=root.querySelector('.lpco-acl-users');
    users.style.display=mode==='users'?'block':'none';
  }
  document.querySelectorAll('.lpco-acl-editor').forEach(root=>{
    sync(root);
    root.querySelector('.lpco-acl-mode').addEventListener('change',()=>sync(root));
  });
  function syncContentForm(form){
    const select=form.querySelector('.lpco-acl-item-type');
    if(!select)return;
    const type=select.value;
    form.querySelectorAll('.lpco-acl-conditional').forEach(field=>{
      const types=(field.dataset.lpcoTypes||'').split(',');
      field.hidden=!types.includes(type);
    });
  }
  document.querySelectorAll('.lpco-acl-item-form').forEach(form=>{
    syncContentForm(form);
    const select=form.querySelector('.lpco-acl-item-type');
    if(select)select.addEventListener('change',()=>syncContentForm(form));
  });
  let timer;
  $(document).on('input','.lpco-user-search',function(){
    const input=this,picker=input.closest('.lpco-user-picker'),box=picker.querySelector('.lpco-user-results'),q=input.value.trim();
    clearTimeout(timer);box.innerHTML='';
    if(q.length<2&&!/^\d+$/.test(q))return;
    timer=setTimeout(()=>{$.get(ajaxurl,{action:'lpco_acl_search_users',nonce:nonce,q:q}).done(r=>{
      box.innerHTML='';if(!r.success)return;
      const results=r.data||[];
      if(!results.length){const empty=document.createElement('span');empty.className='lpco-user-result';empty.textContent='لا توجد حسابات مطابقة';box.appendChild(empty);return;}
      results.forEach(u=>{
        const b=document.createElement('button');b.type='button';b.className='lpco-user-result';b.textContent=u.label;
        b.addEventListener('click',()=>{
          if(picker.querySelector('[data-user-id="'+u.id+'"]'))return;
          const chip=document.createElement('span');chip.className='lpco-user-chip';chip.dataset.userId=u.id;
          const hidden=document.createElement('input');hidden.type='hidden';hidden.name=picker.dataset.inputName;hidden.value=u.id;
          const label=document.createElement('span');label.textContent=u.label;
          const remove=document.createElement('button');remove.type='button';remove.textContent='×';remove.setAttribute('aria-label','إزالة');remove.addEventListener('click',()=>chip.remove());
          chip.append(hidden,label,remove);picker.querySelector('.lpco-user-selected').appendChild(chip);input.value='';box.innerHTML='';
        });
        box.appendChild(b);
      });
    });},250);
  });
  $(document).on('click','.lpco-user-chip button',function(){this.closest('.lpco-user-chip').remove();});
});
JS;
    $script = str_replace('__LPCO_NONCE__', wp_json_encode($nonce), $script);
    wp_add_inline_script('jquery', $script);
});

function lpco_acl_items($page_key, $include_disabled = false) {
    global $wpdb;
    $tables = lpco_acl_tables();
    $page_key = sanitize_key($page_key);
    $sql = "SELECT i.*, a.asset_uuid, a.original_name, a.mime_type, a.file_size FROM {$tables['items']} i LEFT JOIN {$tables['assets']} a ON a.id = i.asset_id WHERE i.page_key = %s";
    if (!$include_disabled) {
        $sql .= ' AND i.enabled = 1';
    }
    $sql .= ' ORDER BY i.sort_order ASC, i.id ASC';
    return $wpdb->get_results($wpdb->prepare($sql, $page_key), ARRAY_A);
}

function lpco_acl_visible_items($page_key, $user_id = 0) {
    $user_id = $user_id ? absint($user_id) : get_current_user_id();
    if (!lpco_acl_can_view_page($page_key, $user_id)) {
        return array();
    }
    $items = lpco_acl_items($page_key, false);
    lpco_acl_prime_rules('item', wp_list_pluck($items, 'id'));
    return array_values(array_filter($items, function ($item) use ($user_id) {
        return lpco_acl_can_view_subject('item', (string) $item['id'], $user_id);
    }));
}

function lpco_acl_asset_url($uuid, $download = false) {
    $url = rest_url('lpco-services/v1/protected-assets/' . rawurlencode((string) $uuid));
    return $download ? add_query_arg('download', '1', $url) : $url;
}

function lpco_acl_store_upload($file) {
    global $wpdb;
    if (!is_array($file) || (int) ($file['error'] ?? UPLOAD_ERR_NO_FILE) === UPLOAD_ERR_NO_FILE) {
        return 0;
    }
    if ((int) $file['error'] !== UPLOAD_ERR_OK || empty($file['tmp_name']) || !is_uploaded_file($file['tmp_name'])) {
        return new WP_Error('lpco_private_upload', 'تعذر رفع الملف الخاص.');
    }
    $size = (int) ($file['size'] ?? 0);
    if ($size <= 0 || $size > 25 * 1024 * 1024) {
        return new WP_Error('lpco_private_size', 'حجم الملف يجب ألا يتجاوز 25 ميغابايت.');
    }
    $name = sanitize_file_name((string) ($file['name'] ?? ''));
    $mimes = array(
        'pdf' => 'application/pdf', 'doc' => 'application/msword',
        'docx' => 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
        'jpg|jpeg' => 'image/jpeg', 'png' => 'image/png', 'webp' => 'image/webp', 'gif' => 'image/gif',
    );
    $checked = wp_check_filetype_and_ext($file['tmp_name'], $name, $mimes);
    $mime = sanitize_mime_type((string) ($checked['type'] ?? ''));
    $ext  = sanitize_key((string) ($checked['ext'] ?? ''));
    if ($mime === '' || $ext === '') {
        return new WP_Error('lpco_private_type', 'نوع الملف غير مدعوم.');
    }
    if (!lpco_acl_prepare_private_storage() || !lpco_acl_private_storage_is_secure()) {
        return new WP_Error('lpco_private_storage', 'يجب إعداد LPCO_SERVICES_PRIVATE_DIR في مسار قابل للكتابة خارج مجلد الموقع قبل رفع ملفات خاصة.');
    }
    $relative_dir = gmdate('Y/m');
    $directory = lpco_acl_private_root() . '/' . $relative_dir;
    if (!is_dir($directory) && !wp_mkdir_p($directory)) {
        return new WP_Error('lpco_private_directory', 'تعذر إنشاء مجلد الملف الخاص.');
    }
    $uuid = wp_generate_uuid4();
    $filename = $uuid . '.' . $ext;
    $target = $directory . '/' . $filename;
    if (!move_uploaded_file($file['tmp_name'], $target)) {
        return new WP_Error('lpco_private_move', 'تعذر حفظ الملف في المخزن الخاص.');
    }
    @chmod($target, 0640);
    $hash = hash_file('sha256', $target);
    $tables = lpco_acl_tables();
    $inserted = $wpdb->insert($tables['assets'], array(
        'asset_uuid'   => $uuid,
        'relative_path'=> $relative_dir . '/' . $filename,
        'original_name'=> $name,
        'mime_type'    => $mime,
        'file_size'    => $size,
        'sha256'       => $hash ?: '',
        'created_by'   => get_current_user_id(),
        'created_at'   => current_time('mysql', true),
    ), array('%s', '%s', '%s', '%s', '%d', '%s', '%d', '%s'));
    if (!$inserted) {
        @unlink($target);
        return new WP_Error('lpco_private_database', 'تعذر تسجيل الملف الخاص.');
    }
    return (int) $wpdb->insert_id;
}

function lpco_acl_admin_content_url($page_key, $arguments = array()) {
    return add_query_arg(array_merge(array(
        'page' => 'lpco4-content',
        'section' => sanitize_key($page_key),
    ), (array) $arguments), admin_url('admin.php'));
}

function lpco_acl_item_type_label($type) {
    $labels = array(
        'text' => 'نص أو جدول',
        'image' => 'صورة خاصة',
        'pdf' => 'ملف PDF خاص',
        'word' => 'ملف Word خاص',
        'file' => 'ملف خاص',
        'link' => 'رابط',
        'card' => 'بطاقة',
    );
    $type = sanitize_key($type);
    return $labels[$type] ?? 'محتوى';
}

function lpco_acl_render_items_admin($page_key) {
    if (!current_user_can('manage_options')) {
        return;
    }
    $page_key = sanitize_key($page_key);
    $items = lpco_acl_items($page_key, true);
    $storage_ready = lpco_acl_prepare_private_storage() && lpco_acl_private_storage_is_secure();
    $edit_id = absint($_GET['edit_item'] ?? 0);
    $preview_id = absint($_GET['preview_item'] ?? 0);
    $is_new = !empty($_GET['new_item']);
    $selected_item = null;
    $preview_item = null;
    foreach ($items as $item) {
        if ((int) $item['id'] === $edit_id) {
            $selected_item = $item;
        }
        if ((int) $item['id'] === $preview_id) {
            $preview_item = $item;
        }
    }

    echo '<div class="lpco-acl-manager" dir="rtl">';
    echo '<div class="lpco-acl-manager-head"><div><h2>محتويات الصفحة</h2><p>إدارة النصوص والملفات والروابط المخصصة للزبائن من مكان واحد.</p></div><a class="button button-primary lpco-acl-add" href="' . esc_url(lpco_acl_admin_content_url($page_key, array('new_item' => 1))) . '">+ إضافة محتوى جديد</a></div>';
    echo $storage_ready ? '<p class="lpco-private-ok">✓ مخزن الملفات الخاصة جاهز ومحمي.</p>' : '<p class="lpco-private-warning">مخزن الملفات الخاصة غير آمن أو غير قابل للكتابة. عرّف LPCO_SERVICES_PRIVATE_DIR خارج جذر الويب قبل رفع ملفات خاصة.</p>';

    $page_rule = lpco_acl_get_rule('page', $page_key);
    echo '<details class="lpco-acl-page-rule"><summary><strong>صلاحيات مشاهدة الصفحة</strong><span>' . esc_html(lpco_acl_rule_summary($page_rule)) . '</span></summary><div class="lpco-acl-page-rule-body"><p class="description">صلاحية الصفحة تُطبّق قبل صلاحية كل محتوى داخلها.</p><form method="post" action="' . esc_url(admin_url('admin-post.php')) . '"><input type="hidden" name="action" value="lpco_acl_save_page_access"><input type="hidden" name="page_key" value="' . esc_attr($page_key) . '">';
    wp_nonce_field('lpco_acl_save_page_access_' . $page_key);
    lpco_acl_render_rule_editor('access', $page_rule);
    echo '<div class="lpco-acl-actions">';
    submit_button('حفظ صلاحيات الصفحة', 'secondary', 'submit', false);
    echo '</div></form></div></details>';

    echo '<div class="lpco-acl-list"><table class="widefat striped"><thead><tr><th>عنوان المحتوى</th><th>النوع</th><th>المستفيدون</th><th>الحالة</th><th class="lpco-acl-actions-col">الإجراءات</th></tr></thead><tbody>';
    if (!$items) {
        echo '<tr><td colspan="5" class="lpco-acl-empty">لا يوجد محتوى مخصص في هذه الصفحة بعد.</td></tr>';
    }
    lpco_acl_prime_rules('item', wp_list_pluck($items, 'id'));
    foreach ($items as $item) {
        $id = absint($item['id']);
        $rule = lpco_acl_get_rule('item', (string) $id);
        $enabled = (int) $item['enabled'] === 1;
        echo '<tr><td><strong>' . esc_html($item['title'] ?: 'عنصر #' . $id) . '</strong>';
        if (!empty($item['original_name'])) {
            echo '<small>' . esc_html($item['original_name']) . '</small>';
        }
        echo '</td><td><span class="lpco-acl-type">' . esc_html(lpco_acl_item_type_label($item['item_type'])) . '</span></td><td><span class="lpco-acl-beneficiary-text">' . esc_html(lpco_acl_rule_summary($rule)) . '</span></td><td><span class="lpco-acl-status' . ($enabled ? '' : ' is-hidden') . '">' . ($enabled ? 'منشور' : 'غير منشور') . '</span></td><td class="lpco-acl-row-actions">';
        echo '<a class="button button-small" href="' . esc_url(lpco_acl_admin_content_url($page_key, array('edit_item' => $id))) . '">تعديل</a> ';
        echo '<a class="button button-small" href="' . esc_url(lpco_acl_admin_content_url($page_key, array('preview_item' => $id))) . '">معاينة</a> ';
        echo '<form method="post" action="' . esc_url(admin_url('admin-post.php')) . '" onsubmit="return confirm(\'هل تريد حذف هذا المحتوى من الصفحة؟\');"><input type="hidden" name="action" value="lpco_acl_delete_item"><input type="hidden" name="page_key" value="' . esc_attr($page_key) . '"><input type="hidden" name="item_id" value="' . $id . '">';
        wp_nonce_field('lpco_acl_delete_item_' . $page_key . '_' . $id);
        echo '<button type="submit" class="button button-small lpco-acl-delete">حذف</button></form></td></tr>';
    }
    echo '</tbody></table></div>';

    if ($is_new) {
        lpco_acl_render_item_form($page_key, array(), $items);
    } elseif ($selected_item) {
        lpco_acl_render_item_form($page_key, $selected_item, $items);
    }
    if ($preview_item) {
        lpco_acl_render_item_preview($page_key, $preview_item);
    }
    echo '</div>';
}

function lpco_acl_render_item_form($page_key, $item, $all_items = array()) {
    $item = wp_parse_args($item, array('id' => 0, 'item_type' => 'text', 'title' => '', 'body' => '', 'external_url' => '', 'sort_order' => 0, 'enabled' => 1, 'original_name' => ''));
    $id = absint($item['id']);
    $rule = $id ? lpco_acl_get_rule('item', (string) $id) : array('mode' => 'all_authenticated', 'users' => array());
    $close_url = lpco_acl_admin_content_url($page_key);
    echo '<div class="lpco-acl-modal" role="dialog" aria-modal="true" aria-labelledby="lpco-acl-editor-title"><div class="lpco-acl-modal-panel"><div class="lpco-acl-modal-head"><h2 id="lpco-acl-editor-title">' . ($id ? 'تعديل المحتوى' : 'إضافة محتوى جديد') . '</h2><a class="lpco-acl-modal-close" href="' . esc_url($close_url) . '" aria-label="إغلاق">×</a></div><form class="lpco-acl-item-form" method="post" enctype="multipart/form-data" action="' . esc_url(admin_url('admin-post.php')) . '"><input type="hidden" name="action" value="lpco_acl_save_item"><input type="hidden" name="page_key" value="' . esc_attr($page_key) . '"><input type="hidden" name="item_id" value="' . $id . '">';
    wp_nonce_field('lpco_acl_save_item_' . $page_key . '_' . $id);
    echo '<div class="lpco-acl-form-grid"><label class="lpco-acl-field"><span>عنوان المحتوى</span><input class="regular-text" name="title" value="' . esc_attr($item['title']) . '" required></label><label class="lpco-acl-field"><span>نوع المحتوى</span><select class="lpco-acl-item-type" name="item_type">';
    foreach (array('text', 'image', 'pdf', 'word', 'file', 'link', 'card') as $value) {
        echo '<option value="' . esc_attr($value) . '" ' . selected($item['item_type'], $value, false) . '>' . esc_html(lpco_acl_item_type_label($value)) . '</option>';
    }
    echo '</select></label></div>';
    echo '<div class="lpco-acl-conditional" data-lpco-types="text,card"><label class="lpco-acl-field"><span>النص أو الوصف</span><textarea class="large-text" rows="7" name="body">' . esc_textarea($item['body']) . '</textarea></label></div>';
    echo '<div class="lpco-acl-conditional" data-lpco-types="link,card"><label class="lpco-acl-field"><span>الرابط</span><input class="large-text" type="url" name="external_url" value="' . esc_attr($item['external_url']) . '" placeholder="https://..."></label></div>';
    echo '<div class="lpco-acl-conditional lpco-acl-file-row" data-lpco-types="image,pdf,word,file"><label class="lpco-acl-field"><span>الملف</span><input type="file" name="private_file" accept=".pdf,.doc,.docx,.jpg,.jpeg,.png,.webp,.gif"><span class="description">PDF أو Word أو صورة، بحد أقصى 25MB</span></label>';
    if (!empty($item['original_name'])) {
        echo '<span class="lpco-acl-current-file">الملف الحالي: ' . esc_html($item['original_name']) . '</span>';
    }
    echo '</div>';
    echo '<div class="lpco-acl-beneficiaries"><h3>تحديد الأعضاء المستفيدين</h3><p class="description">اختر جميع الأعضاء، أو ابحث عن عضو واحد أو عدة أعضاء محددين.</p>';
    lpco_acl_render_rule_editor('access', $rule);
    echo '</div><details class="lpco-acl-advanced"><summary>إعدادات متقدمة</summary><div class="lpco-acl-advanced-body"><div class="lpco-acl-form-grid"><label class="lpco-acl-field"><span>الترتيب</span><input type="number" name="sort_order" value="' . (int) $item['sort_order'] . '"></label><label class="lpco-acl-visible-toggle"><input type="checkbox" name="enabled" value="1" ' . checked((int) $item['enabled'], 1, false) . '> نشر المحتوى</label></div><label class="lpco-acl-field lpco-acl-copy"><span>نسخ الصلاحيات من محتوى آخر</span><select name="copy_access_from"><option value="0">عدم النسخ</option>';
    foreach ((array) $all_items as $source_item) {
        $source_id = absint($source_item['id'] ?? 0);
        if (!$source_id || $source_id === $id) {
            continue;
        }
        echo '<option value="' . $source_id . '">' . esc_html($source_item['title'] ?: 'عنصر #' . $source_id) . '</option>';
    }
    echo '</select></label></div></details><div class="lpco-acl-modal-actions">';
    submit_button($id ? 'حفظ التعديلات' : 'حفظ المحتوى', 'primary', 'submit', false);
    echo '<a class="button" href="' . esc_url($close_url) . '">إلغاء</a></div></form></div></div>';
}

function lpco_acl_render_item_preview($page_key, $item) {
    $type = sanitize_key($item['item_type']);
    $close_url = lpco_acl_admin_content_url($page_key);
    echo '<div class="lpco-acl-modal" role="dialog" aria-modal="true" aria-labelledby="lpco-acl-preview-title"><div class="lpco-acl-modal-panel lpco-acl-preview"><div class="lpco-acl-modal-head"><h2 id="lpco-acl-preview-title">' . esc_html($item['title']) . '</h2><a class="lpco-acl-modal-close" href="' . esc_url($close_url) . '" aria-label="إغلاق">×</a></div><div class="lpco-acl-preview-body">';
    if ($type === 'text') {
        echo wp_kses_post($item['body']);
    } elseif ($type === 'image' && !empty($item['asset_uuid'])) {
        echo '<img src="' . esc_url(lpco_acl_asset_url($item['asset_uuid'])) . '" alt="' . esc_attr($item['title']) . '">';
    } elseif ($type === 'pdf' && !empty($item['asset_uuid'])) {
        echo '<iframe src="' . esc_url(lpco_acl_asset_url($item['asset_uuid'])) . '" title="' . esc_attr($item['title']) . '"></iframe>';
    } elseif (in_array($type, array('word', 'file'), true) && !empty($item['asset_uuid'])) {
        echo '<p>يمكن معاينة هذا النوع بعد تنزيله.</p><a class="button button-primary" href="' . esc_url(lpco_acl_asset_url($item['asset_uuid'], true)) . '">تحميل الملف</a>';
    } elseif ($type === 'link' || $type === 'card') {
        echo wpautop(wp_kses_post($item['body']));
        if (!empty($item['external_url'])) {
            echo '<p><a class="button button-primary" href="' . esc_url($item['external_url']) . '" target="_blank" rel="noopener noreferrer">فتح الرابط</a></p>';
        }
    } else {
        echo '<p>لا تتوفر معاينة لهذا المحتوى.</p>';
    }
    echo '</div></div></div>';
}

add_action('admin_post_lpco_acl_save_page_access', function () {
    if (!current_user_can('manage_options')) {
        wp_die('غير مصرح');
    }
    $page_key = sanitize_key($_POST['page_key'] ?? '');
    $config = lpco4_config();
    if (!isset($config[$page_key]) || $page_key === 'services') {
        wp_die('صفحة غير صالحة.');
    }
    check_admin_referer('lpco_acl_save_page_access_' . $page_key);
    $access = isset($_POST['access']) && is_array($_POST['access']) ? wp_unslash($_POST['access']) : array();
    lpco_acl_save_rule('page', $page_key, $access);
    wp_safe_redirect(admin_url('admin.php?page=lpco4-content&section=' . rawurlencode($page_key) . '&access_saved=1'));
    exit;
});

add_action('admin_post_lpco_acl_delete_item', function () {
    global $wpdb;
    if (!current_user_can('manage_options')) {
        wp_die('غير مصرح');
    }
    $page_key = sanitize_key($_POST['page_key'] ?? '');
    $item_id = absint($_POST['item_id'] ?? 0);
    $config = lpco4_config();
    if (!isset($config[$page_key]) || $page_key === 'services' || !$item_id) {
        wp_die('محتوى غير صالح.');
    }
    check_admin_referer('lpco_acl_delete_item_' . $page_key . '_' . $item_id);
    $tables = lpco_acl_tables();
    $exists = $wpdb->get_var($wpdb->prepare(
        "SELECT id FROM {$tables['items']} WHERE id = %d AND page_key = %s",
        $item_id,
        $page_key
    ));
    if (!$exists) {
        wp_die('المحتوى غير موجود.');
    }
    $wpdb->delete($tables['rule_users'], array('subject_type' => 'item', 'subject_key' => (string) $item_id), array('%s', '%s'));
    $wpdb->delete($tables['rules'], array('subject_type' => 'item', 'subject_key' => (string) $item_id), array('%s', '%s'));
    $wpdb->delete($tables['items'], array('id' => $item_id, 'page_key' => $page_key), array('%d', '%s'));
    unset($GLOBALS['lpco_acl_rule_cache']['item:' . $item_id]);
    lpco_acl_touch_revision();
    wp_safe_redirect(lpco_acl_admin_content_url($page_key, array('deleted' => 1)));
    exit;
});

add_action('admin_post_lpco_acl_save_item', function () {
    global $wpdb;
    if (!current_user_can('manage_options')) {
        wp_die('غير مصرح');
    }
    $page_key = sanitize_key($_POST['page_key'] ?? '');
    $item_id  = absint($_POST['item_id'] ?? 0);
    if (!isset(lpco4_config()[$page_key]) || $page_key === 'services') {
        wp_die('صفحة غير صالحة.');
    }
    check_admin_referer('lpco_acl_save_item_' . $page_key . '_' . $item_id);
    $types = array('text', 'image', 'pdf', 'word', 'file', 'link', 'card');
    $type = sanitize_key($_POST['item_type'] ?? 'text');
    if (!in_array($type, $types, true)) {
        $type = 'text';
    }
    $title = sanitize_text_field(wp_unslash($_POST['title'] ?? ''));
    if ($title === '') {
        wp_die('عنوان العنصر مطلوب.');
    }
    $tables = lpco_acl_tables();
    $existing = $item_id ? $wpdb->get_row($wpdb->prepare("SELECT * FROM {$tables['items']} WHERE id = %d AND page_key = %s", $item_id, $page_key), ARRAY_A) : null;
    if ($item_id && !$existing) {
        wp_die('العنصر غير موجود.');
    }
    $asset_id = $existing ? absint($existing['asset_id']) : 0;
    if (isset($_FILES['private_file']) && (int) ($_FILES['private_file']['error'] ?? UPLOAD_ERR_NO_FILE) !== UPLOAD_ERR_NO_FILE) {
        $stored = lpco_acl_store_upload($_FILES['private_file']);
        if (is_wp_error($stored)) {
            wp_die(esc_html($stored->get_error_message()));
        }
        $asset_id = (int) $stored;
    }
    if (in_array($type, array('image', 'pdf', 'word', 'file'), true) && !$asset_id) {
        wp_die('يجب رفع ملف خاص لهذا النوع من العناصر.');
    }
    $now = current_time('mysql', true);
    $data = array(
        'page_key'    => $page_key,
        'item_type'   => $type,
        'title'       => $title,
        'body'        => wp_kses_post(wp_unslash($_POST['body'] ?? '')),
        'external_url'=> esc_url_raw(wp_unslash($_POST['external_url'] ?? ''), array('http', 'https')),
        'asset_id'    => $asset_id,
        'sort_order'  => (int) ($_POST['sort_order'] ?? 0),
        'enabled'     => !empty($_POST['enabled']) ? 1 : 0,
        'updated_at'  => $now,
    );
    if ($existing) {
        $wpdb->update($tables['items'], $data, array('id' => $item_id), array('%s', '%s', '%s', '%s', '%s', '%d', '%d', '%d', '%s'), array('%d'));
    } else {
        $data['item_uuid'] = wp_generate_uuid4();
        $data['created_at'] = $now;
        $wpdb->insert($tables['items'], $data, array('%s', '%s', '%s', '%s', '%s', '%d', '%d', '%d', '%s', '%s', '%s'));
        $item_id = (int) $wpdb->insert_id;
    }
    if (!$item_id) {
        wp_die('تعذر حفظ العنصر.');
    }
    $copy_from = absint($_POST['copy_access_from'] ?? 0);
    $copy_source = $copy_from ? $wpdb->get_var($wpdb->prepare(
        "SELECT id FROM {$tables['items']} WHERE id = %d AND page_key = %s",
        $copy_from,
        $page_key
    )) : 0;
    if ($copy_source && (int) $copy_source !== $item_id) {
        lpco_acl_copy_rule('item', (string) $copy_source, (string) $item_id);
    } else {
        $access = isset($_POST['access']) && is_array($_POST['access']) ? wp_unslash($_POST['access']) : array();
        lpco_acl_save_rule('item', (string) $item_id, $access);
    }
    wp_safe_redirect(admin_url('admin.php?page=lpco4-content&section=' . rawurlencode($page_key) . '&saved=1'));
    exit;
});

function lpco_acl_item_asset_payload($item) {
    if (empty($item['asset_uuid'])) {
        return null;
    }
    $type = sanitize_key($item['item_type']);
    return array(
        'id'         => (int) $item['id'],
        'type'       => $type,
        'url'        => lpco_acl_asset_url($item['asset_uuid']),
        'proxy_url'  => lpco_acl_asset_url($item['asset_uuid']),
        'download_url'=> lpco_acl_asset_url($item['asset_uuid'], true),
        'title'      => sanitize_text_field($item['title']),
        'mime'       => sanitize_mime_type($item['mime_type']),
        'size'       => (int) $item['file_size'],
        'delivery'   => 'binary',
        'protected'  => true,
    );
}

function lpco_acl_merge_page_payload($payload, $page_key) {
    $items = lpco_acl_visible_items($page_key);
    if (!isset($payload['content']) || !is_array($payload['content'])) {
        return $payload;
    }
    $managed = array();
    foreach ($items as $item) {
        $type = sanitize_key($item['item_type']);
        $managed[] = array('id' => (int) $item['id'], 'type' => $type, 'title' => sanitize_text_field($item['title']), 'order' => (int) $item['sort_order']);
        if ($type === 'text') {
            $payload['content']['html'] .= '<section class="lpco-managed-text"><h3>' . esc_html($item['title']) . '</h3>' . wp_kses_post($item['body']) . '</section>';
        } elseif ($type === 'card' || $type === 'link') {
            $payload['content']['cards'][] = array(
                'title' => sanitize_text_field($item['title']), 'emoji' => '🔗', 'icon_type' => 'emoji', 'icon_url' => '',
                'description_html' => lpco50_intro_html($item['body']), 'url' => esc_url_raw($item['external_url'], array('http', 'https')), 'image_url' => '',
            );
        } else {
            $asset = lpco_acl_item_asset_payload($item);
            if ($asset) {
                $payload['content']['assets'][] = $asset;
            }
        }
    }
    $payload['content']['managed_items'] = $managed;
    $payload['access_revision'] = (int) get_option('lpco_acl_revision', 1);
    $payload['content_version'] = hash('sha256', $payload['content_version'] . '|' . wp_json_encode($managed) . '|' . $payload['access_revision']);
    return $payload;
}

function lpco_acl_render_items_html($page_key) {
    $html = '';
    foreach (lpco_acl_visible_items($page_key) as $item) {
        $type = sanitize_key($item['item_type']);
        if ($type === 'text') {
            $html .= '<section class="lpco45-section lpco-managed-item"><h3>' . esc_html($item['title']) . '</h3>' . wp_kses_post($item['body']) . '</section>';
        } elseif ($type === 'image' && !empty($item['asset_uuid'])) {
            $html .= '<section class="lpco45-section lpco-managed-item"><h3>' . esc_html($item['title']) . '</h3><img loading="lazy" src="' . esc_url(lpco_acl_asset_url($item['asset_uuid'])) . '" alt="' . esc_attr($item['title']) . '"></section>';
        } elseif (in_array($type, array('pdf', 'word', 'file'), true) && !empty($item['asset_uuid'])) {
            $html .= '<section class="lpco45-section lpco-managed-item"><a class="lpco46-link" href="' . esc_url(lpco_acl_asset_url($item['asset_uuid'], true)) . '">' . esc_html($item['title']) . ' ↓</a></section>';
        } elseif ($type === 'card' || $type === 'link') {
            $html .= '<section class="lpco45-section lpco-managed-item"><div class="lpco45-card"><div><strong>' . esc_html($item['title']) . '</strong>' . wpautop(wp_kses_post($item['body'])) . ($item['external_url'] ? '<a class="lpco46-link" href="' . esc_url($item['external_url']) . '" target="_blank" rel="noopener noreferrer">فتح الرابط ↗</a>' : '') . '</div></div></section>';
        }
    }
    return $html;
}

function lpco_acl_asset_record($uuid) {
    global $wpdb;
    $tables = lpco_acl_tables();
    return $wpdb->get_row($wpdb->prepare("SELECT * FROM {$tables['assets']} WHERE asset_uuid = %s", sanitize_text_field($uuid)), ARRAY_A);
}

function lpco_acl_can_view_asset($asset_id, $user_id = 0) {
    global $wpdb;
    $tables = lpco_acl_tables();
    $items = $wpdb->get_results($wpdb->prepare("SELECT id, page_key FROM {$tables['items']} WHERE asset_id = %d AND enabled = 1", absint($asset_id)), ARRAY_A);
    foreach ($items as $item) {
        if (lpco_acl_can_view_page($item['page_key'], $user_id) && lpco_acl_can_view_subject('item', (string) $item['id'], $user_id)) {
            return true;
        }
    }
    return false;
}

function lpco_acl_private_asset_response(WP_REST_Request $request) {
    $asset = lpco_acl_asset_record((string) $request['uuid']);
    if (!$asset || !lpco_acl_can_view_asset($asset['id'])) {
        return new WP_Error('lpco_asset_not_found', 'الملف غير متاح.', array('status' => 404));
    }
    $response = new WP_REST_Response(array('_lpco_private_asset' => $asset['asset_uuid'], 'download' => $request->get_param('download') ? 1 : 0), 200);
    $response->header('Cache-Control', 'private, no-store, no-cache, must-revalidate, max-age=0');
    $response->header('Pragma', 'no-cache');
    $response->header('Vary', 'Authorization, Cookie');
    return $response;
}

add_action('rest_api_init', function () {
    register_rest_route('lpco-services/v1', '/protected-assets/(?P<uuid>[a-f0-9-]{36})', array(
        'methods' => WP_REST_Server::READABLE,
        'permission_callback' => 'lpco_acl_rest_authenticate',
        'callback' => 'lpco_acl_private_asset_response',
    ));
});

add_filter('rest_pre_serve_request', function ($served, $result) {
    if ($served || !($result instanceof WP_REST_Response)) {
        return $served;
    }
    $data = $result->get_data();
    if (!is_array($data) || empty($data['_lpco_private_asset'])) {
        return $served;
    }
    $asset = lpco_acl_asset_record($data['_lpco_private_asset']);
    if (!$asset || !lpco_acl_can_view_asset($asset['id'])) {
        status_header(404);
        return true;
    }
    if (!lpco_acl_private_storage_is_secure()) {
        status_header(404);
        return true;
    }
    $root = realpath(lpco_acl_private_root());
    $path = realpath(lpco_acl_private_root() . '/' . ltrim($asset['relative_path'], '/'));
    if (!$root || !$path || !lpco_acl_path_is_within($path, $root, false) || !is_file($path)) {
        status_header(404);
        return true;
    }
    $filesize = filesize($path);
    if ($filesize === false || $filesize < 1) {
        status_header(404);
        return true;
    }
    $size  = (int) $filesize;
    $start = 0;
    $end   = max(0, $size - 1);
    $status = 200;
    header('Cache-Control: private, no-store, no-cache, must-revalidate, max-age=0');
    header('Pragma: no-cache');
    header('Expires: 0');
    header('Vary: Authorization, Cookie');
    header('X-Content-Type-Options: nosniff');
    $range = isset($_SERVER['HTTP_RANGE']) ? sanitize_text_field(wp_unslash($_SERVER['HTTP_RANGE'])) : '';
    if ($range && preg_match('/^bytes=(\d*)-(\d*)$/', $range, $matches)) {
        if ($matches[1] === '' && $matches[2] === '') {
            status_header(416);
            header('Content-Range: bytes */' . $size);
            return true;
        }
        if ($matches[1] === '') {
            $suffix = min($size, max(1, (int) $matches[2]));
            $start = $size - $suffix;
            $end = $size - 1;
        } else {
            $start = (int) $matches[1];
            if ($start >= $size) {
                status_header(416);
                header('Content-Range: bytes */' . $size);
                return true;
            }
            $end = $matches[2] === '' ? $size - 1 : min($size - 1, (int) $matches[2]);
            if ($end < $start) {
                status_header(416);
                header('Content-Range: bytes */' . $size);
                return true;
            }
        }
        $status = 206;
    }
    status_header($status);
    header('Content-Type: ' . $asset['mime_type']);
    header('Content-Length: ' . (($end - $start) + 1));
    header('Accept-Ranges: bytes');
    if ($status === 206) {
        header('Content-Range: bytes ' . $start . '-' . $end . '/' . $size);
    }
    $disposition = !empty($data['download']) ? 'attachment' : 'inline';
    $fallback_name = sanitize_file_name($asset['original_name']);
    header('Content-Disposition: ' . $disposition . '; filename="' . $fallback_name . '"; filename*=UTF-8\'\'' . rawurlencode($asset['original_name']));
    $handle = fopen($path, 'rb');
    if ($handle) {
        fseek($handle, $start);
        $remaining = ($end - $start) + 1;
        while ($remaining > 0 && !feof($handle)) {
            $chunk = fread($handle, min(8192, $remaining));
            if ($chunk === false) {
                break;
            }
            echo $chunk; // phpcs:ignore WordPress.Security.EscapeOutput.OutputNotEscaped -- authorized binary stream.
            $remaining -= strlen($chunk);
        }
        fclose($handle);
    }
    return true;
}, 10, 2);

function lpco_acl_service_page_key_from_id($post_id) {
    $post_id = absint($post_id);
    foreach ((array) get_option('lpco2_pages', array()) as $key => $page_id) {
        if ($post_id && absint($page_id) === $post_id) {
            return sanitize_key($key);
        }
    }
    return '';
}

function lpco_acl_can_view_service_page_id($post_id, $user_id = 0) {
    $page_key = lpco_acl_service_page_key_from_id($post_id);
    if ($page_key === '') {
        return true;
    }
    $user_id = $user_id ? absint($user_id) : get_current_user_id();
    if (!$user_id) {
        return false;
    }
    return $page_key === 'services' || lpco_acl_can_view_page($page_key, $user_id);
}

function lpco_acl_denied_service_page_ids($user_id = 0) {
    $user_id = $user_id ? absint($user_id) : get_current_user_id();
    $denied = array();
    foreach ((array) get_option('lpco2_pages', array()) as $key => $page_id) {
        $page_id = absint($page_id);
        if ($page_id && !lpco_acl_can_view_service_page_id($page_id, $user_id)) {
            $denied[] = $page_id;
        }
    }
    return array_values(array_unique($denied));
}

function lpco_acl_mark_private_response() {
    if (!defined('DONOTCACHEPAGE')) {
        define('DONOTCACHEPAGE', true);
    }
    nocache_headers();
    header('Cache-Control: private, no-store, no-cache, must-revalidate, max-age=0');
    header('Vary: Authorization, Cookie', false);
}

add_filter('rest_page_query', function ($args) {
    $denied = lpco_acl_denied_service_page_ids();
    if ($denied) {
        $args['post__not_in'] = array_values(array_unique(array_merge((array) ($args['post__not_in'] ?? array()), $denied)));
    }
    return $args;
});

add_filter('rest_prepare_page', function ($response, $post) {
    if (!isset($post->ID) || lpco_acl_can_view_service_page_id($post->ID)) {
        if ($response instanceof WP_REST_Response && isset($post->ID) && lpco_acl_service_page_key_from_id($post->ID) !== '') {
            $response->header('Cache-Control', 'private, no-store, no-cache, must-revalidate, max-age=0');
            $response->header('Vary', 'Authorization, Cookie');
        }
        return $response;
    }
    return new WP_Error('lpco_service_not_found', 'صفحة الخدمة غير متاحة.', array('status' => 404));
}, 10, 2);

add_action('pre_get_posts', function ($query) {
    if (!is_object($query) || is_admin() || (!method_exists($query, 'is_search') && !method_exists($query, 'is_feed'))) {
        return;
    }
    $is_search = method_exists($query, 'is_search') && $query->is_search();
    $is_feed = method_exists($query, 'is_feed') && $query->is_feed();
    if (!$is_search && !$is_feed) {
        return;
    }
    $denied = lpco_acl_denied_service_page_ids();
    if ($denied) {
        $query->set('post__not_in', array_values(array_unique(array_merge((array) $query->get('post__not_in'), $denied))));
    }
});

add_filter('wp_sitemaps_posts_query_args', function ($args, $post_type) {
    if ($post_type !== 'page') {
        return $args;
    }
    $service_page_ids = array_values(array_filter(array_map('absint', (array) get_option('lpco2_pages', array()))));
    if ($service_page_ids) {
        $args['post__not_in'] = array_values(array_unique(array_merge((array) ($args['post__not_in'] ?? array()), $service_page_ids)));
    }
    return $args;
}, 10, 2);

add_filter('oembed_response_data', function ($data, $post) {
    if (isset($post->ID) && !lpco_acl_can_view_service_page_id($post->ID)) {
        return array();
    }
    return $data;
}, 10, 2);

add_action('template_redirect', function () {
    if (is_admin() || !is_page()) {
        return;
    }
    $post_id = get_queried_object_id();
    $key = lpco_acl_service_page_key_from_id($post_id);
    if ($key === '') {
        return;
    }
    lpco_acl_mark_private_response();
    if (!get_current_user_id()) {
        auth_redirect();
        exit;
    }
    if (!lpco_acl_can_view_service_page_id($post_id)) {
        global $wp_query;
        $wp_query->set_404();
        status_header(404);
    }
}, 1);

