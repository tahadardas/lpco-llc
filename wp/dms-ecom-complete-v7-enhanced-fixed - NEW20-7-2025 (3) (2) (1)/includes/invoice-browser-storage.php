<?php
/** Invoice storage and browser handoff for clients that open invoice_url externally. */
if (!defined('ABSPATH')) { exit; }

function dms_invoice_auto_dir() {
    $fail = new WP_Error('invoice_storage_unconfigured', 'تعذر تجهيز تخزين خاص للفواتير. اضبط LPCO_PRIVATE_INVOICE_DIR خارج مجلد الويب.', array('status' => 503));
    $site = realpath(ABSPATH);
    if (!$site || is_multisite()) { return $fail; }
    $cli = in_array(PHP_SAPI, array('cli', 'phpdbg'), true);
    $root = $cli ? get_option('dms_invoice_verified_web_root', '') : ($_SERVER['DOCUMENT_ROOT'] ?? '');
    if (!is_string($root) || $root === '' || is_link($root)) { return $fail; }
    $root = realpath($root);
    // Never guess a hosting boundary from a subdirectory WordPress install.
    if (!$root || $root !== $site || !in_array(basename($root), array('public_html', 'httpdocs', 'htdocs', 'public', 'www', 'web'), true)) {
        return $fail;
    }
    $parent = dirname($root);
    if (dirname($parent) === $parent || !is_readable($parent)) { return $fail; }
    $dir = $parent . DIRECTORY_SEPARATOR . '.lpco-invoices-' . substr(hash('sha256', $site), 0, 16);
    if (is_link($dir)) { return $fail; }
    if (!is_dir($dir) && !@mkdir($dir, 0700) && !is_dir($dir)) { return $fail; }
    clearstatcache(true, $dir);
    if (is_link($dir) || realpath($dir) !== $dir || !is_writable($dir)) { return $fail; }
    if (DIRECTORY_SEPARATOR === '/') {
        $mode = fileperms($dir);
        if ($mode === false || ($mode & 0077) !== 0 || fileowner($dir) !== fileowner($site)) { return $fail; }
    }
    if (!$cli && get_option('dms_invoice_verified_web_root', '') !== $root) {
        update_option('dms_invoice_verified_web_root', $root, false);
    }
    return $dir;
}

add_action('admin_notices', static function() {
    if (!current_user_can('manage_options')) { return; }
    $dir = dms_invoice_private_dir();
    if (is_wp_error($dir)) {
        echo '<div class="notice notice-error"><p>LPCO — ' . esc_html($dir->get_error_message()) . '</p></div>';
    }
});

// REST cookie authentication requires a nonce. An external browser navigation has
// none. Send it through WordPress login, without forwarding the old URL token.
add_filter('rest_post_dispatch', 'dms_invoice_browser_handoff', 10, 3);
function dms_invoice_browser_handoff($response, $server, $request) {
    if ($request->get_route() !== '/dms/v1/orders/invoice' ||
        $request->get_method() !== 'GET' || $response->get_status() !== 401 ||
        $request->get_header('authorization') ||
        stripos((string) $request->get_header('accept'), 'text/html') === false ||
        !in_array((string) $request->get_header('sec-fetch-mode'), array('', 'navigate'), true)) {
        return $response;
    }
    $id = $request->get_param('order_id');
    if (!is_scalar($id) || !ctype_digit((string) $id) || (int) $id < 1) { return $response; }
    $target = add_query_arg('lpco_view_invoice', (int) $id, home_url('/'));
    return new WP_REST_Response(null, 303, array(
        'Location' => $target,
        'Cache-Control' => 'private, no-store, max-age=0',
        'Referrer-Policy' => 'no-referrer',
    ));
}

add_action('template_redirect', 'dms_invoice_browser_download', 0);
function dms_invoice_browser_download() {
    if (!isset($_GET['lpco_view_invoice'])) { return; }
    nocache_headers();
    header('Referrer-Policy: no-referrer');
    header('X-Content-Type-Options: nosniff');
    header('X-Frame-Options: DENY');
    $raw = $_GET['lpco_view_invoice'];
    if (($_SERVER['REQUEST_METHOD'] ?? '') !== 'GET' || !is_string($raw) || !ctype_digit($raw) || (int) $raw < 1) {
        wp_die('Invalid invoice request.', '', array('response' => 400));
    }
    $id = (int) $raw;
    if (!is_user_logged_in()) {
        $return = add_query_arg('lpco_view_invoice', $id, home_url('/'));
        wp_safe_redirect(wp_login_url($return));
        exit;
    }
    $request = new WP_REST_Request('GET', '/dms/v1/orders/invoice');
    $request->set_param('order_id', $id);
    $result = dms_invoice_rest_download($request);
    if (is_wp_error($result)) {
        $status = (int) ($result->get_error_data()['status'] ?? 403);
        wp_die('تعذر فتح الفاتورة لهذا الحساب.', '', array('response' => $status));
    }
    foreach ($result->get_headers() as $name => $value) {
        header($name . ': ' . $value);
    }
    echo $result->get_data();
    exit;
}
