<?php
/*
Plugin Name: LPCO LLC Commerce API
Description: نظام تسجيل وتصنيف زبائن وأسعار حسب التصنيف مع استيراد وتصدير، متوافقة مع ووكومرس.
Version: 7.1.3
Author: dms
*/
if (!defined('ABSPATH')) exit;

require_once __DIR__ . '/includes/activation-safety.php';
$lpco_712_self = plugin_basename(__FILE__);
lpco_712_register_activation_preflight($lpco_712_self);

// Reject a second copy before loading any global LPCO symbols.
if (lpco_712_other_active_copy($lpco_712_self) || defined('DMS_ECOM_PATH') || function_exists('dms_api_success') ||
    class_exists('DMS_Cache_Manager', false) || class_exists('DMS_Plugin_Bootstrap', false)) {
    register_activation_hook(__FILE__, static function () {
        wp_die('LPCO is already loaded. Use one plugin directory.', 'LPCO activation blocked', array('response' => 409, 'back_link' => true));
    });
    add_action('admin_notices', static function () {
        if (current_user_can('activate_plugins')) {
            echo '<div class="notice notice-error"><p>LPCO could not load because its symbols are already in use.</p></div>';
        }
    });
    return;
}

// Load API Foundations Early (to prevent TypeError during early REST requests)
require_once plugin_dir_path(__FILE__) . 'includes/api/contracts.php';
require_once plugin_dir_path(__FILE__) . 'includes/api/utils.php';
require_once plugin_dir_path(__FILE__) . 'includes/core/cache/class-dms-cache-manager.php';
require_once plugin_dir_path(__FILE__) . 'includes/api/security-helpers.php';

/**
 * Check if WooCommerce is active
 */
if (!in_array('woocommerce/woocommerce.php', apply_filters('active_plugins', get_option('active_plugins')))) {
    add_action('admin_notices', function() {
        echo '<div class="notice notice-error"><p><strong>LPCO LLC Commerce:</strong> WooCommerce must be active for this plugin to function.</p></div>';
    });
    return;
}

define('DMS_ECOM_PATH', plugin_dir_path(__FILE__));

// Domain services used by both REST catalogue and order endpoints.
require_once DMS_ECOM_PATH . 'includes/modules/pricing/class-dms-pricing-service.php';
require_once DMS_ECOM_PATH . 'includes/modules/orders/class-dms-order-idempotency-store.php';
require_once DMS_ECOM_PATH . 'includes/modules/orders/class-dms-order-service.php';
require_once DMS_ECOM_PATH . 'includes/core/database/class-dms-database-migrator.php';
require_once DMS_ECOM_PATH . 'includes/modules/catalog/class-dms-catalog-read-model.php';
require_once DMS_ECOM_PATH . 'includes/modules/catalog/class-dms-product-dto-factory.php';
require_once DMS_ECOM_PATH . 'includes/modules/notifications/class-dms-notification-job-service.php';
require_once DMS_ECOM_PATH . 'includes/modules/notifications/class-dms-email-job-service.php';

DMS_Database_Migrator::register(__FILE__);
DMS_Catalog_Read_Model::register_hooks();

// JWT secret must be configured in wp-config.php (fail closed, no local fallback secret).
if (!defined('JWT_AUTH_SECRET_KEY') || trim((string) JWT_AUTH_SECRET_KEY) === '') {
    add_action('admin_notices', function () {
        if (!current_user_can('manage_options')) {
            return;
        }
        echo '<div class="notice notice-error"><p><strong>LPCO LLC Commerce:</strong> JWT_AUTH_SECRET_KEY is missing in wp-config.php. Auth-protected API endpoints will fail closed until it is configured.</p></div>';
    });
}

if (!defined('JWT_AUTH_CORS_ENABLE')) {
    define('JWT_AUTH_CORS_ENABLE', true);
}

// Preserve member sessions for the long-lived mobile app. The client still
// clears its local session immediately when the member explicitly logs out.
add_filter('jwt_auth_expire', function ($expire, $issued_at) {
    $ten_years = defined('YEAR_IN_SECONDS') ? YEAR_IN_SECONDS * 10 : 315360000;
    return intval($issued_at) + $ten_years;
}, 10, 2);

// Toggle plugin debug logging (kept false in production to avoid noisy logs)
if (!defined('DMS_ECOM_DEBUG')) {
    $dms_settings = get_option('dms_app_settings', array());
    $debug_enabled = isset($dms_settings['enable_debug_logs']) && (bool) $dms_settings['enable_debug_logs'];
    define('DMS_ECOM_DEBUG', $debug_enabled);
}

// Request-aware bootstrap keeps admin renderers off ordinary REST/frontend requests.
require_once DMS_ECOM_PATH . 'includes/core/bootstrap/class-dms-plugin-bootstrap.php';
DMS_Plugin_Bootstrap::boot();

if (!function_exists('dms_ecom_product_deeplink_bridge')) {
    function dms_ecom_product_deeplink_bridge() {
        if (is_admin() || wp_doing_ajax() || (defined('REST_REQUEST') && REST_REQUEST)) {
            return;
        }

        $request_uri = isset($_SERVER['REQUEST_URI']) ? (string) $_SERVER['REQUEST_URI'] : '';
        $request_path = parse_url($request_uri, PHP_URL_PATH);
        if (!is_string($request_path) || !preg_match('#^/product/(\d+)/?$#', $request_path, $matches)) {
            return;
        }

        $product_id = absint($matches[1]);
        if ($product_id <= 0) {
            return;
        }

        $product = function_exists('wc_get_product') ? wc_get_product($product_id) : null;
        if (!$product) {
            return;
        }

        $fallback_url = get_permalink($product_id);
        if (!is_string($fallback_url) || $fallback_url === '') {
            $fallback_url = home_url('/?p=' . $product_id);
        }
        if ($fallback_url === '' || strpos($fallback_url, '/product/' . $product_id) !== false) {
            $fallback_url = home_url('/?p=' . $product_id);
        }

        if (!empty($_GET) && function_exists('add_query_arg')) {
            $fallback_url = add_query_arg(wp_unslash($_GET), $fallback_url);
        }

        $deep_link = 'lpco:///product/' . $product_id;
        $title = function_exists('wp_strip_all_tags') ? wp_strip_all_tags($product->get_name()) : ('Product #' . $product_id);

        status_header(200);
        nocache_headers();
        header('Content-Type: text/html; charset=utf-8');
        ?>
        <!doctype html>
        <html lang="ar" dir="rtl">
        <head>
            <meta charset="utf-8">
            <meta name="viewport" content="width=device-width,initial-scale=1">
            <meta http-equiv="refresh" content="5;url=<?php echo esc_url($fallback_url); ?>">
            <title><?php echo esc_html($title); ?></title>
            <style>
                body { font-family: Arial, sans-serif; background: #f7f7f7; color: #111; display: flex; align-items: center; justify-content: center; min-height: 100vh; margin: 0; padding: 24px; }
                .card { max-width: 420px; width: 100%; background: #fff; border-radius: 16px; padding: 24px; box-shadow: 0 12px 34px rgba(0,0,0,0.08); text-align: center; }
                .actions { margin-top: 18px; display: flex; flex-direction: column; gap: 10px; }
                .button { display: inline-block; padding: 12px 16px; border-radius: 10px; text-decoration: none; font-weight: 700; }
                .button-primary { background: #d31225; color: #fff; }
                .button-secondary { background: #f1f3f5; color: #111; }
                .muted { color: #666; font-size: 14px; }
            </style>
        </head>
        <body>
            <div class="card">
                <h1><?php echo esc_html($title); ?></h1>
                <p class="muted">جاري فتح المنتج داخل التطبيق، وسيتم التحويل إلى الموقع إذا لم يكن التطبيق مثبتاً.</p>
                <div class="actions">
                    <a class="button button-primary" href="<?php echo esc_attr($deep_link); ?>">فتح في التطبيق</a>
                    <a class="button button-secondary" href="<?php echo esc_url($fallback_url); ?>">المتابعة في الموقع</a>
                </div>
            </div>
            <script>
                (function () {
                    var deepLink = <?php echo wp_json_encode($deep_link); ?>;
                    var fallback = <?php echo wp_json_encode($fallback_url); ?>;
                    var navigated = false;
                    var timer = setTimeout(function () {
                        if (!navigated) {
                            window.location.replace(fallback);
                        }
                    }, 1400);

                    window.addEventListener('pagehide', function () {
                        navigated = true;
                        clearTimeout(timer);
                    });

                    window.location.href = deepLink;
                })();
            </script>
        </body>
        </html>
        <?php
        exit;
    }
}

add_action('template_redirect', 'dms_ecom_product_deeplink_bridge', 1);

// Create required tables on activation
if (function_exists('dms_notifications_activate')) {
    register_activation_hook(__FILE__, 'dms_notifications_activate');
}
