<?php
/**
 * Backward-compatible DMS API V2 endpoints.
 */

if (!defined('ABSPATH')) {
    exit;
}

final class DMS_V2_Controller {
    public static function register_routes() {
        register_rest_route('dms/v2', '/health', array(
            'methods' => WP_REST_Server::READABLE,
            'callback' => array(__CLASS__, 'health'),
            'permission_callback' => array('DMS_API_Middleware', 'allow_health_request'),
        ));
        register_rest_route('dms/v2', '/home-bootstrap', array(
            'methods' => WP_REST_Server::READABLE,
            'callback' => array(__CLASS__, 'home_bootstrap'),
            'permission_callback' => array('DMS_API_Middleware', 'allow_catalog_request'),
            'args' => array(
                'include' => array('sanitize_callback' => 'sanitize_text_field'),
                'category_limit' => array('sanitize_callback' => 'absint'),
                'brand_limit' => array('sanitize_callback' => 'absint'),
                'product_limit' => array('sanitize_callback' => 'absint'),
            ),
        ));
        register_rest_route('dms/v2', '/catalog/changes', array(
            'methods' => WP_REST_Server::READABLE,
            'callback' => array(__CLASS__, 'catalog_changes'),
            'permission_callback' => array('DMS_API_Middleware', 'allow_catalog_request'),
            'args' => array(
                'cursor' => array('sanitize_callback' => 'absint'),
                'limit' => array('sanitize_callback' => 'absint'),
            ),
        ));
        register_rest_route('dms/v2', '/products/(?P<id>\d+)', array(
            'methods' => WP_REST_Server::READABLE,
            'callback' => array(__CLASS__, 'product_details'),
            'permission_callback' => array('DMS_API_Middleware', 'allow_catalog_request'),
            'args' => array('id' => array('sanitize_callback' => 'absint', 'required' => true)),
        ));
    }

    public static function health(WP_REST_Request $request) {
        return self::response($request, array(
            'status' => 'ok',
            'plugin_version' => '7.1.0',
            'schema_version' => class_exists('DMS_Database_Migrator') ? DMS_Database_Migrator::SCHEMA_VERSION : '',
            'catalog_index_ready' => class_exists('DMS_Catalog_Read_Model') && DMS_Catalog_Read_Model::is_ready(),
            'time_gmt' => gmdate('c'),
        ), 'health-' . gmdate('YmdHi'), false, 30);
    }

    public static function home_bootstrap(WP_REST_Request $request) {
        $context = self::pricing_context($request);
        $revision = function_exists('lpco_dms_catalog_revision') ? (string) lpco_dms_catalog_revision() : '0';
        $etag = self::etag($request, 'home-' . $revision . '-' . self::home_config_revision(), $context);
        $not_modified = self::not_modified($request, $etag, !$context['is_guest']);
        if ($not_modified !== null) {
            return $not_modified;
        }

        $include = self::include_set($request->get_param('include'));
        $category_limit = max(1, min(30, absint($request->get_param('category_limit') ?: 12)));
        $brand_limit = max(1, min(30, absint($request->get_param('brand_limit') ?: 12)));
        $product_limit = max(1, min(20, absint($request->get_param('product_limit') ?: 8)));
        $payload = array(
            'catalog_revision' => $revision,
            'layout' => function_exists('dms_app_home_layout_get') ? dms_app_home_layout_get() : array(),
            'layout_config' => function_exists('lpco_app_layout_config_get') ? lpco_app_layout_config_get() : array(),
            'banners' => function_exists('dms_app_home_banners_get') ? dms_app_home_banners_get() : array(),
        );

        if (isset($include['categories'])) {
            $categories = function_exists('dms_get_categories_base') ? dms_get_categories_base($request) : array();
            $payload['categories'] = is_wp_error($categories) ? array() : array_slice(array_values((array) $categories), 0, $category_limit);
        }
        if (isset($include['brands'])) {
            $brand_request = self::child_request($request);
            $brand_request->set_param('per_page', $brand_limit);
            $brands = function_exists('dms_get_brands_base') ? dms_get_brands_base($brand_request) : array();
            $payload['brands'] = is_wp_error($brands) ? array() : array_values((array) $brands);
        }

        $layout_config = (array) ($payload['layout_config'] ?? array());
        if (isset($include['slider'])) {
            $payload['slider_products'] = DMS_Product_DTO_Factory::list_items(
                array_slice((array) ($layout_config['slider_products'] ?? array()), 0, $product_limit),
                $context
            );
        }
        if (isset($include['featured'])) {
            $featured_ids = array_slice((array) ($layout_config['featured_products'] ?? array()), 0, $product_limit);
            if (empty($featured_ids)) {
                $featured_ids = self::query_product_ids($product_limit, array(
                    'meta_key' => '_featured',
                    'meta_value' => 'yes',
                ));
            }
            $payload['featured_products'] = DMS_Product_DTO_Factory::list_items($featured_ids, $context);
        }
        if (isset($include['latest'])) {
            $latest_ids = array_slice((array) ($layout_config['latest_products'] ?? array()), 0, $product_limit);
            if (empty($latest_ids)) {
                $latest_ids = self::query_product_ids($product_limit, array('orderby' => 'date', 'order' => 'DESC'));
            }
            $payload['latest_products'] = DMS_Product_DTO_Factory::list_items($latest_ids, $context);
        }

        return self::response_with_etag($request, $payload, $etag, !$context['is_guest'], 60);
    }

    public static function catalog_changes(WP_REST_Request $request) {
        if (!class_exists('DMS_Catalog_Read_Model') || !DMS_Catalog_Read_Model::is_ready()) {
            return new WP_Error('catalog_index_rebuilding', 'Catalog index is being prepared.', array('status' => 503, 'retry_after' => 15));
        }
        $cursor = max(0, (int) $request->get_param('cursor'));
        $limit = max(1, min(200, absint($request->get_param('limit') ?: 100)));
        $changes = DMS_Catalog_Read_Model::changes_since($cursor, $limit);
        $context = self::pricing_context($request);
        $upsert_ids = array();
        foreach ((array) ($changes['items'] ?? array()) as $change) {
            if (($change['operation'] ?? '') === 'upsert') {
                $upsert_ids[] = (int) $change['product_id'];
            }
        }
        $products = DMS_Product_DTO_Factory::list_items($upsert_ids, $context);
        $products_by_id = array();
        foreach ($products as $product) {
            $products_by_id[(int) $product['id']] = $product;
        }
        $items = array();
        foreach ((array) ($changes['items'] ?? array()) as $change) {
            $product_id = (int) $change['product_id'];
            $items[] = array(
                'revision' => (int) $change['revision'],
                'product_id' => $product_id,
                'operation' => (string) $change['operation'],
                'changed_gmt' => (string) $change['changed_gmt'],
                'product' => ($change['operation'] ?? '') === 'upsert' ? ($products_by_id[$product_id] ?? null) : null,
            );
        }
        return self::response($request, array(
            'items' => $items,
            'next_cursor' => (int) ($changes['next_cursor'] ?? $cursor),
            'has_more' => !empty($changes['has_more']),
            'catalog_revision' => (string) lpco_dms_catalog_revision(),
        ), 'changes-' . $cursor . '-' . lpco_dms_catalog_revision(), !$context['is_guest'], 0);
    }

    public static function product_details(WP_REST_Request $request) {
        $context = self::pricing_context($request);
        $product = DMS_Product_DTO_Factory::details(absint($request['id']), $context);
        if ($product === null) {
            return new WP_Error('product_not_found', 'Product was not found.', array('status' => 404));
        }
        return self::response($request, $product, 'product-' . $product['id'] . '-' . $product['modified_gmt'], !$context['is_guest'], 60);
    }

    private static function pricing_context(WP_REST_Request $request) {
        $is_guest = function_exists('lpco_dms_is_guest_request') ? lpco_dms_is_guest_request($request) : get_current_user_id() <= 0;
        $context = class_exists('DMS_Pricing_Service')
            ? DMS_Pricing_Service::get_user_context($is_guest ? 0 : get_current_user_id(), $is_guest)
            : array('group' => 'default', 'currency' => 'syp');
        $context['is_guest'] = $is_guest;
        return $context;
    }

    private static function include_set($raw) {
        $allowed = array('categories', 'brands', 'featured', 'latest', 'slider');
        $requested = trim((string) $raw) === '' ? $allowed : explode(',', (string) $raw);
        $set = array();
        foreach ($requested as $value) {
            $value = sanitize_key(trim((string) $value));
            if (in_array($value, $allowed, true)) $set[$value] = true;
        }
        return $set;
    }

    private static function child_request(WP_REST_Request $source) {
        $request = new WP_REST_Request('GET', '/dms/v2/home-bootstrap');
        if (lpco_dms_is_guest_request($source)) $request->set_param('guest', 1);
        return $request;
    }

    private static function query_product_ids($limit, $extra_args = array()) {
        $query = new WP_Query(array_merge(array(
            'post_type' => 'product',
            'post_status' => 'publish',
            'fields' => 'ids',
            'posts_per_page' => max(1, min(20, absint($limit))),
            'no_found_rows' => true,
            'orderby' => 'date',
            'order' => 'DESC',
        ), $extra_args));
        return array_map('absint', (array) $query->posts);
    }

    private static function home_config_revision() {
        return md5(wp_json_encode(array(
            get_option('dms_app_home_layout_version', ''),
            get_option('dms_app_home_banners', array()),
            get_option('lpco_app_layout_config', array()),
        )));
    }

    private static function response($request, $data, $etag_seed, $private, $max_age) {
        $context = array('is_guest' => !$private, 'group' => '', 'currency' => '');
        $etag = self::etag($request, $etag_seed, $context);
        $not_modified = self::not_modified($request, $etag, $private);
        return $not_modified !== null ? $not_modified : self::response_with_etag($request, $data, $etag, $private, $max_age);
    }

    private static function response_with_etag($request, $data, $etag, $private, $max_age) {
        $response = new WP_REST_Response($data, 200);
        $response->header('ETag', $etag);
        $response->header('Vary', 'Authorization, X-Device-Token');
        $response->header('Cache-Control', $private ? 'private, no-store' : 'public, max-age=' . absint($max_age));
        return $response;
    }

    private static function not_modified(WP_REST_Request $request, $etag, $private) {
        $provided = trim((string) $request->get_header('If-None-Match'));
        if ($provided === '' || !hash_equals($etag, $provided)) return null;
        $response = new WP_REST_Response(null, 304);
        $response->header('ETag', $etag);
        $response->header('Vary', 'Authorization, X-Device-Token');
        $response->header('Cache-Control', $private ? 'private, no-store' : 'public, max-age=60');
        return $response;
    }

    private static function etag(WP_REST_Request $request, $seed, $context) {
        $params = $request->get_query_params();
        ksort($params);
        $scope = !empty($context['is_guest'])
            ? 'guest'
            : 'user:' . get_current_user_id() . ':' . ($context['group'] ?? '') . ':' . ($context['currency'] ?? '');
        return '"' . hash('sha256', (string) $seed . '|' . $scope . '|' . wp_json_encode($params)) . '"';
    }
}

add_action('rest_api_init', array('DMS_V2_Controller', 'register_routes'));
