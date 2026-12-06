<?php
/**
 * Atomic, customer-scoped order idempotency reservations.
 */

if (!defined('ABSPATH')) {
    exit;
}

if (!class_exists('DMS_Order_Idempotency_Store')) {
class DMS_Order_Idempotency_Store {
    const OPTION_PREFIX = 'dms_order_idem_';
    const PROCESSING_TTL = 300;

    public static function fingerprint($customer_id, $params) {
        $payload = array(
            'customer_id' => absint($customer_id),
            'currency' => strtolower(trim((string) ($params['currency'] ?? ''))),
            'payment_method' => trim((string) ($params['payment_method'] ?? '')),
            'line_items' => self::canonical_line_items($params['line_items'] ?? array()),
        );
        $json = function_exists('wp_json_encode') ? wp_json_encode($payload) : json_encode($payload);
        return hash('sha256', (string) $json);
    }

    public static function claim($customer_id, $order_uuid, $fingerprint) {
        $option_name = self::option_name($customer_id, $order_uuid);
        $token = function_exists('wp_generate_uuid4') ? wp_generate_uuid4() : uniqid('dms_', true);
        $record = array(
            'status' => 'processing',
            'customer_id' => absint($customer_id),
            'order_uuid' => (string) $order_uuid,
            'fingerprint' => (string) $fingerprint,
            'token' => $token,
            'created_at' => time(),
            'updated_at' => time(),
        );

        if (add_option($option_name, $record, '', false)) {
            return array('state' => 'claimed', 'option_name' => $option_name, 'token' => $token, 'record' => $record);
        }

        $existing = get_option($option_name, array());
        if (!is_array($existing)) {
            return new WP_Error('idempotency_unavailable', 'تعذر حجز الطلب بشكل آمن.', array('status' => 503));
        }
        if (!hash_equals((string) ($existing['fingerprint'] ?? ''), (string) $fingerprint)) {
            return new WP_Error(
                'idempotency_key_reused',
                'تم استخدام معرّف الطلب نفسه مع محتوى مختلف.',
                array('status' => 409)
            );
        }
        if (($existing['status'] ?? '') === 'completed' && absint($existing['order_id'] ?? 0) > 0) {
            return array('state' => 'completed', 'order_id' => absint($existing['order_id']), 'record' => $existing);
        }

        $updated_at = absint($existing['updated_at'] ?? $existing['created_at'] ?? 0);
        if ($updated_at > 0 && (time() - $updated_at) > self::PROCESSING_TTL) {
            // Compare-and-delete: only remove the exact stale reservation read above.
            if (self::delete_if_unchanged($option_name, $existing)) {
                return self::claim($customer_id, $order_uuid, $fingerprint);
            }
        }

        return new WP_Error(
            'order_request_in_progress',
            'طلب إنشاء الطلب قيد المعالجة حالياً. يرجى الانتظار ثم المحاولة مجدداً.',
            array('status' => 409, 'retry_after' => 2)
        );
    }

    public static function complete($claim, $order_id) {
        if (!self::is_owned_claim($claim)) {
            return false;
        }
        $record = $claim['record'];
        $record['status'] = 'completed';
        $record['order_id'] = absint($order_id);
        $record['updated_at'] = time();
        unset($record['token']);
        return update_option($claim['option_name'], $record, false);
    }

    public static function release($claim) {
        if (!self::is_owned_claim($claim)) {
            return false;
        }
        return self::delete_if_unchanged($claim['option_name'], $claim['record']);
    }

    private static function option_name($customer_id, $order_uuid) {
        return self::OPTION_PREFIX . hash('sha256', absint($customer_id) . '|' . (string) $order_uuid);
    }

    private static function is_owned_claim($claim) {
        if (!is_array($claim) || ($claim['state'] ?? '') !== 'claimed' || empty($claim['option_name']) || empty($claim['token'])) {
            return false;
        }
        $stored = get_option($claim['option_name'], array());
        return is_array($stored)
            && ($stored['status'] ?? '') === 'processing'
            && hash_equals((string) ($stored['token'] ?? ''), (string) $claim['token']);
    }

    private static function delete_if_unchanged($option_name, $expected) {
        global $wpdb;
        if (!isset($wpdb) || !isset($wpdb->options)) {
            return false;
        }
        $serialized = function_exists('maybe_serialize') ? maybe_serialize($expected) : serialize($expected);
        $deleted = $wpdb->query(
            $wpdb->prepare(
                "DELETE FROM {$wpdb->options} WHERE option_name = %s AND option_value = %s",
                $option_name,
                $serialized
            )
        );
        if ($deleted) {
            wp_cache_delete($option_name, 'options');
            return true;
        }
        return false;
    }

    private static function canonical_line_items($line_items) {
        $canonical = array();
        if (!is_array($line_items)) {
            return $canonical;
        }
        foreach ($line_items as $item) {
            if (!is_array($item)) {
                $canonical[] = null;
                continue;
            }
            $canonical[] = array(
                'product_id' => absint($item['product_id'] ?? 0),
                'variation_id' => absint($item['variation_id'] ?? ($item['variationId'] ?? 0)),
                'quantity' => intval($item['quantity'] ?? 0),
                'unit_type' => strtolower(trim((string) ($item['unit_type'] ?? ($item['dms_unit_type'] ?? 'piece')))),
            );
        }
        return $canonical;
    }
}
}
