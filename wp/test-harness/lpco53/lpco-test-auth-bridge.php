<?php
/**
 * Plugin Name: LPCO Local Test Auth Bridge
 * Description: Local integration-test JWT bridge. Never deploy to production.
 * Version: 1.0.0
 *
 * Local integration-test bridge only. It loads the production DMS JWT
 * validator without booting WooCommerce or changing either production plugin.
 */

if (!defined('ABSPATH')) {
    exit;
}

if (!function_exists('dms_get_auth_header')) {
    function dms_get_auth_header($request = null) {
        if ($request instanceof WP_REST_Request) {
            $header = trim((string) $request->get_header('Authorization'));
            if ($header !== '') {
                return $header;
            }
        }
        foreach (array('HTTP_AUTHORIZATION', 'REDIRECT_HTTP_AUTHORIZATION') as $key) {
            if (!empty($_SERVER[$key])) {
                return trim((string) $_SERVER[$key]);
            }
        }
        if (function_exists('apache_request_headers')) {
            $headers = apache_request_headers();
            foreach ((array) $headers as $key => $value) {
                if (strtolower((string) $key) === 'authorization') {
                    return trim((string) $value);
                }
            }
        }
        return '';
    }
}

if (!function_exists('dms_base64url_decode')) {
    function dms_base64url_decode($data) {
        $data .= str_repeat('=', (4 - strlen($data) % 4) % 4);
        $decoded = base64_decode(strtr($data, '-_', '+/'), true);
        return $decoded === false ? '' : $decoded;
    }
}

add_action('plugins_loaded', function () {
    $validator = WP_PLUGIN_DIR . '/dms-ecom/includes/api/user-logic.php';
    if (file_exists($validator) && !function_exists('dms_validate_jwt_request')) {
        require_once $validator;
    }
}, 1);

