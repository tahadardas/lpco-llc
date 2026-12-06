<?php
/**
 * Request-aware plugin bootstrap.
 *
 * Keeps REST and storefront dependencies available while avoiding loading
 * admin-page renderers and CSV handlers on ordinary frontend/API requests.
 */

if (!defined('ABSPATH')) {
    exit;
}

final class DMS_Plugin_Bootstrap {
    /** @var bool */
    private static $booted = false;

    /**
     * Load the shared runtime and the admin-only runtime when appropriate.
     */
    public static function boot() {
        if (self::$booted) {
            return;
        }
        self::$booted = true;

        self::register_admin_menu();
        self::load_shared_runtime();

        if (self::is_admin_runtime()) {
            self::load_admin_runtime();
        }
    }

    /**
     * Files required by REST, WooCommerce, storefront, or shared hooks.
     */
    private static function load_shared_runtime() {
        $files = array(
            'includes/members.php',
            'includes/password-management.php',
            'includes/categories.php',
            'includes/products.php',
            'includes/product-barcodes.php',
            'includes/pricing-display.php',
            'includes/display-everywhere.php',
            'includes/product-ordering.php',
            'includes/member-sync.php',
            'includes/registration-fields.php',
            'includes/frontend-units.php',
            'includes/fcm-httpv1.php',
            'includes/notifications.php',
            'includes/app-layout-control.php',
            'includes/app-home-banner.php',
            'includes/app-popup-ad.php',
            'includes/api/middleware/class-dms-api-middleware.php',
            'includes/api/v2/class-dms-v2-controller.php',
            'includes/api-endpoints.php',
            'includes/api/catalog-routes.php',
            'includes/api/orders-routes.php',
            'includes/api/users-routes.php',
            'includes/api/catalog-logic.php',
            'includes/api/order-logic.php',
            'includes/api/user-logic.php',
            'includes/api/account-deletion.php',
            'includes/admin-endpoints.php',
            'includes/app-home-layout.php',
            'includes/invoices.php',
            'includes/payment-gateway-sham-cash.php',
        );

        self::require_files($files);
    }

    /**
     * Files that only register wp-admin pages or admin form handlers.
     */
    private static function load_admin_runtime() {
        self::require_files(array(
            'includes/import-export-products.php',
            'admin-notifications.php',
            'includes/admin-dashboard.php',
            'includes/app-content-admin.php',
            'includes/app-product-order-csv.php',
        ));

        if (class_exists('DMS_App_Notifications_Admin')) {
            new DMS_App_Notifications_Admin();
        }
    }

    /**
     * Admin screens, Ajax, and admin-post handlers need the admin runtime.
     */
    private static function is_admin_runtime() {
        return is_admin() || (function_exists('wp_doing_ajax') && wp_doing_ajax());
    }

    /**
     * Require plugin files in a stable, backward-compatible order.
     *
     * @param string[] $files Relative plugin paths.
     */
    private static function require_files($files) {
        foreach ($files as $relative_path) {
            require_once DMS_ECOM_PATH . $relative_path;
        }
    }

    /**
     * Register the existing top-level menus without executing UI code on load.
     */
    private static function register_admin_menu() {
        add_action('admin_menu', array(__CLASS__, 'add_admin_menu'), 5);
    }

    public static function add_admin_menu() {
        add_menu_page(
            'لوحة تحكم التطبيق',
            'لوحة تحكم التطبيق',
            'manage_woocommerce',
            'dms-app-main',
            '__return_null',
            'dashicons-smartphone',
            55
        );

        add_menu_page(
            'إدارة المتجر والبيانات',
            'إدارة المتجر والبيانات',
            'manage_woocommerce',
            'dms-store-main',
            '__return_null',
            'dashicons-database-add',
            56
        );
    }
}
