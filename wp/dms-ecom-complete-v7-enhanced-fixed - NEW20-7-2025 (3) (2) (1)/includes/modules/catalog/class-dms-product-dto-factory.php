<?php
/**
 * Lightweight V2 catalogue DTOs.
 */

if (!defined('ABSPATH')) {
    exit;
}

final class DMS_Product_DTO_Factory {
    public static function list_item($product_id, $context) {
        $product_id = absint($product_id);
        $product = $product_id > 0 && function_exists('wc_get_product') ? wc_get_product($product_id) : null;
        if (!$product || get_post_status($product_id) !== 'publish') {
            return null;
        }
        if (function_exists('dms_ecom_product_is_hidden_for_app') && dms_ecom_product_is_hidden_for_app($product_id, $product)) {
            return null;
        }

        $group = sanitize_key((string) ($context['group'] ?? 'default'));
        $currency = sanitize_key((string) ($context['currency'] ?? 'syp'));
        $is_guest = !empty($context['is_guest']);
        $prices = get_post_meta($product_id, '_dms_prices', true);
        $prices = is_array($prices) ? $prices : array();
        $units = function_exists('dms_ecom_build_unit_options_payload')
            ? dms_ecom_build_unit_options_payload($product_id, $product, $prices, $group, $currency, $is_guest)
            : array();

        $image_id = method_exists($product, 'get_image_id') ? absint($product->get_image_id()) : 0;
        $thumbnail = $image_id > 0 && function_exists('wp_get_attachment_image_url')
            ? wp_get_attachment_image_url($image_id, 'woocommerce_thumbnail')
            : '';
        if (!$thumbnail && $image_id > 0 && function_exists('dms_ecom_get_attachment_url_cached')) {
            $thumbnail = dms_ecom_get_attachment_url_cached($image_id);
        }

        $brand_taxonomy = taxonomy_exists('product_brand') ? 'product_brand' : 'product_tag';
        $brand_terms = get_the_terms($product_id, $brand_taxonomy);
        $brand = (!empty($brand_terms) && !is_wp_error($brand_terms)) ? reset($brand_terms) : null;
        $category_terms = get_the_terms($product_id, 'product_cat');
        $categories = array();
        if (!empty($category_terms) && !is_wp_error($category_terms)) {
            foreach ($category_terms as $term) {
                $categories[] = array(
                    'id' => (int) $term->term_id,
                    'name' => (string) $term->name,
                    'slug' => (string) $term->slug,
                );
            }
        }

        return array(
            'id' => $product_id,
            'name' => (string) $product->get_name(),
            'slug' => (string) $product->get_slug(),
            'sku' => (string) $product->get_sku(),
            'thumbnail_url' => $thumbnail ? (string) $thumbnail : '',
            'stock_status' => (string) $product->get_stock_status(),
            'in_stock' => (bool) $product->is_in_stock(),
            'featured' => (bool) $product->is_featured(),
            'brand' => $brand ? array(
                'id' => (int) $brand->term_id,
                'name' => (string) $brand->name,
                'slug' => (string) $brand->slug,
            ) : null,
            'categories' => $categories,
            'unit_options' => array_values($units),
            'currency' => $currency,
            'sort_order' => function_exists('dms_ecom_get_product_order_value')
                ? (int) dms_ecom_get_product_order_value($product_id)
                : (int) get_post_field('menu_order', $product_id),
            'modified_gmt' => (string) get_post_field('post_modified_gmt', $product_id),
        );
    }

    public static function details($product_id, $context) {
        $item = self::list_item($product_id, $context);
        if ($item === null) {
            return null;
        }
        $product = wc_get_product(absint($product_id));
        $images = array();
        foreach (array_unique(array_filter(array_merge(
            array($product->get_image_id()),
            (array) $product->get_gallery_image_ids()
        ))) as $image_id) {
            $url = wp_get_attachment_image_url($image_id, 'full');
            if ($url) {
                $images[] = array(
                    'id' => (int) $image_id,
                    'url' => (string) $url,
                    'alt' => (string) get_post_meta($image_id, '_wp_attachment_image_alt', true),
                );
            }
        }
        $item['description'] = (string) $product->get_description();
        $item['short_description'] = (string) $product->get_short_description();
        $item['images'] = $images;
        return $item;
    }

    /**
     * @param int[] $product_ids Product IDs.
     */
    public static function list_items($product_ids, $context) {
        $product_ids = array_values(array_unique(array_filter(array_map('absint', (array) $product_ids))));
        if (function_exists('_prime_post_caches') && !empty($product_ids)) {
            _prime_post_caches($product_ids, false, true);
        }
        if (function_exists('update_object_term_cache') && !empty($product_ids)) {
            $taxonomies = array('product_cat', 'product_tag');
            if (taxonomy_exists('product_brand')) {
                $taxonomies[] = 'product_brand';
            }
            update_object_term_cache($product_ids, $taxonomies);
        }
        $items = array();
        foreach ($product_ids as $product_id) {
            $item = self::list_item($product_id, $context);
            if ($item !== null) {
                $items[] = $item;
            }
        }
        return $items;
    }
}
