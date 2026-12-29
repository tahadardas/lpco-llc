<?php
/**
 * Server side prices for app orders.
 *
 * The device's price is only compared, never charged. Group and currency come
 * from the customer's account. Another currency is accepted only when the
 * account's group really has the sent price in it.
 */
if (!defined('ABSPATH')) exit;

/**
 * The unit price the catalogue shows this group, computed by the catalogue's own
 * resolvers so the two cannot drift apart.
 *
 * @return array{price:float,pieces:int}
 */
function lpco_dms_catalog_unit($product, $matrix, $group, $currency, $unit_type) {
    $presentation = dms_ecom_resolve_unit_presentation($matrix, $group);
    $piece = (float) dms_ecom_resolve_piece_price($product, $matrix, $group, $currency, false);
    if ('package' !== $unit_type) return array('price' => $piece, 'pieces' => max(1, (int) $presentation['piece_pieces']));

    $pieces = (int) $presentation['package_pieces'];
    $price  = $piece > 0 && $pieces > 0 ? (float) dms_ecom_resolve_package_price($piece, $matrix, $group, $currency, $pieces) : 0.0;
    return array('price' => $price, 'pieces' => $pieces);
}

/**
 * The same unit as the app derives it from the group's own price row (its
 * resolver prefers that row over the catalogue options). It differs from the
 * catalogue only when a package's piece count differs between price rows.
 *
 * @return array{price:float,pieces:int}|null
 */
function lpco_dms_app_unit($matrix, $group, $currency, $unit_type) {
    $own = dms_ecom_unit_price_bucket($matrix, $group);
    $piece = (float) ($own[$currency . '_piece'] ?? 0);
    if ($piece <= 0 || 'package' !== $unit_type) return null;

    $pieces = absint($matrix['default']['package_pieces_count'] ?? 0);
    if ($pieces <= 0) $pieces = absint($own['package_pieces_count'] ?? 0);
    $price = (float) ($own[$currency . '_pack'] ?? 0);
    if ($price <= 0) $price = (float) ($own[$currency . '_package'] ?? 0);
    if ($price <= 0 && $pieces > 1) $price = $piece * $pieces;
    return $price > 0 && $pieces > 0 ? array('price' => $price, 'pieces' => $pieces) : null;
}

/**
 * Lines the store no longer sells: a product that was deleted, trashed or
 * unpublished, or a variation that is gone or not this product's. Without this
 * check the order builder drops a deleted line silently, accepts a trashed one,
 * and replaces a missing variation with its parent.
 *
 * @return array<int,array{line_index:int,product_id:int,variation_id:int,code:string}>
 */
function lpco_dms_unavailable_lines($line_items) {
    $unavailable = array();
    foreach ($line_items as $index => $item) {
        if (!is_array($item)) continue;
        $product_id = (int) ($item['product_id'] ?? 0);
        $variation_id = (int) ($item['variation_id'] ?? ($item['variationId'] ?? 0));
        $product = $product_id > 0 ? wc_get_product($product_id) : null;
        $ok = $product && 'publish' === $product->get_status();
        // Some clients repeat the product id as the variation of a simple product.
        if ($ok && $variation_id > 0 && $variation_id !== $product_id) {
            $variation = wc_get_product($variation_id);
            $ok = $variation && 'publish' === $variation->get_status()
                && (int) $variation->get_parent_id() === $product_id;
        }
        if (!$ok) {
            $unavailable[] = array('line_index' => $index, 'product_id' => $product_id, 'variation_id' => $variation_id, 'code' => 'product_unavailable');
        }
    }
    return $unavailable;
}

/**
 * @return array{items:array,group:string,currency:string}|WP_Error
 *         items are the request lines with unit_price and unit_pieces replaced.
 */
function lpco_dms_apply_server_prices($line_items, $customer_id, $requested_currency = '') {
    $unavailable = lpco_dms_unavailable_lines($line_items);
    if ($unavailable) {
        return new WP_Error('invalid_order_items', 'تحتوي السلة على عناصر غير متاحة للطلب.', array('status' => 400, 'conflicts' => $unavailable));
    }

    $group   = trim((string) get_user_meta($customer_id, 'dms_user_group', true));
    $account = strtolower(trim((string) get_user_meta($customer_id, 'dms_user_currency', true)));
    if ('' === $group) $group = 'default';
    if ('usd' !== $account) $account = 'syp';
    $requested = strtolower(trim((string) $requested_currency));

    $currencies = in_array($requested, array('syp', 'usd'), true) && $requested !== $account
        ? array($account, $requested)
        : array($account);
    $decimals  = function_exists('wc_get_price_decimals') ? (int) wc_get_price_decimals() : 2;
    $tolerance = 0.5 * pow(10, -$decimals);

    $best = null;
    foreach ($currencies as $currency) {
        $items = $line_items;
        $errors = array();
        $stale = false;
        foreach ($items as $index => $item) {
            if (!is_array($item)) continue;
            $product_id = (int) ($item['product_id'] ?? 0);
            $product = $product_id > 0 ? wc_get_product($product_id) : null;
            if (!$product) continue; // non-array or already refused above

            $variation_id = (int) ($item['variation_id'] ?? ($item['variationId'] ?? 0));
            if ($variation_id > 0) {
                $variation = wc_get_product($variation_id);
                if ($variation && (int) $variation->get_parent_id() === $product_id) $product = $variation;
            }

            $meta = array();
            foreach ((array) ($item['meta_data'] ?? array()) as $entry) {
                if (is_array($entry) && isset($entry['key']) && array_key_exists('value', $entry)) $meta[$entry['key']] = $entry['value'];
            }
            $raw_type = strtolower(trim((string) ($item['unit_type'] ?? ($item['dms_unit_type'] ?? ($meta['unit_type'] ?? 'piece')))));
            $unit_type = in_array($raw_type, array('pack', 'package', 'box', 'carton', 'case'), true) ? 'package' : 'piece';

            $matrix = get_post_meta($product_id, '_dms_prices', true);
            $unit = lpco_dms_catalog_unit($product, is_array($matrix) ? $matrix : array(), $group, $currency, $unit_type);
            $price = round($unit['price'], $decimals);
            if ($price <= 0) {
                $errors[] = array('line_index' => $index, 'product_id' => $product_id, 'code' => 'price_unavailable');
                continue;
            }

            $sent = null;
            foreach (array($item['unit_price'] ?? null, $item['dms_calculated_unit_price'] ?? null, $meta['unit_price'] ?? null, $meta['dms_calculated_unit_price'] ?? null) as $candidate) {
                if (is_numeric($candidate)) { $sent = (float) $candidate; break; }
            }
            if (null !== $sent && abs($sent - $price) >= $tolerance) {
                $app = lpco_dms_app_unit(is_array($matrix) ? $matrix : array(), $group, $currency, $unit_type);
                if ($app && abs($sent - round($app['price'], $decimals)) < $tolerance) {
                    $price = round($app['price'], $decimals);
                    $unit = $app;
                }
            }
            if (null !== $sent && abs($sent - $price) >= $tolerance) {
                $stale = true;
                $errors[] = array('line_index' => $index, 'product_id' => $product_id, 'code' => 'price_changed', 'local_unit_price' => $sent, 'server_unit_price' => $price, 'currency' => $currency);
                continue;
            }

            $item['unit_price'] = $price;
            $item['unit_pieces'] = max(1, $unit['pieces']);
            $items[$index] = $item;
        }

        if (!$errors) return array('items' => $items, 'group' => $group, 'currency' => $currency);
        // Report the account currency's problems, not those of the fallback.
        if (null === $best) $best = array($errors, $stale);
    }

    list($errors, $stale) = $best;
    return new WP_Error(
        $stale ? 'stale_price' : 'invalid_order_items',
        $stale ? 'تغيّر سعر بعض المنتجات. يرجى تحديث السلة قبل تأكيد الطلب.' : 'تحتوي السلة على عناصر غير متاحة للطلب.',
        array('status' => $stale ? 409 : 400, 'conflicts' => $errors)
    );
}
