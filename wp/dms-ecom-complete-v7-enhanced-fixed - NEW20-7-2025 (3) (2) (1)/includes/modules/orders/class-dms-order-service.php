<?php
/**
 * Hardened order creation orchestration.
 */

if (!defined('ABSPATH')) {
    exit;
}

if (!class_exists('DMS_Order_Service')) {
class DMS_Order_Service {
    public static function create($request) {
        $claim = null;
        $order = null;
        $order_saved = false;

        try {
            $params = $request->get_json_params();
            if (!is_array($params)) {
                return new WP_Error('invalid_json', 'صيغة الطلب غير صحيحة. يرجى إعادة المحاولة.', array('status' => 400));
            }
            if (!function_exists('wc_get_orders') || !function_exists('wc_create_order') || !class_exists('WC_Order_Item_Product')) {
                return new WP_Error('woocommerce_missing', 'خدمة الطلبات غير متاحة حالياً.', array('status' => 500));
            }
            if (empty($params['line_items']) || !is_array($params['line_items'])) {
                return new WP_Error('invalid_params', 'بيانات الطلب غير مكتملة. يرجى مراجعة السلة وبيانات العميل.', array('status' => 400));
            }

            $customer_id = absint($params['customer_id'] ?? 0);
            $current_user_id = function_exists('get_current_user_id') ? absint(get_current_user_id()) : 0;
            if ($current_user_id <= 0) {
                return new WP_Error('authentication_required', 'يرجى تسجيل الدخول لإتمام الطلب.', array('status' => 401));
            }
            if ($customer_id <= 0 || $current_user_id !== $customer_id) {
                return new WP_Error('forbidden_order', 'لا يمكنك إنشاء طلب لهذا المستخدم.', array('status' => 403));
            }

            $customer = function_exists('get_userdata') ? get_userdata($customer_id) : null;
            if (!$customer) {
                return new WP_Error('customer_not_found', 'تعذر العثور على بيانات العميل.', array('status' => 404));
            }

            $order_meta = self::meta_lookup($params['meta_data'] ?? array());
            $body_uuid = self::clean_text($params['order_uuid'] ?? ($order_meta['order_uuid'] ?? ''));
            $header_uuid = is_object($request) && method_exists($request, 'get_header')
                ? self::clean_text($request->get_header('X-Idempotency-Key'))
                : '';
            if ($body_uuid !== '' && $header_uuid !== '' && !hash_equals($body_uuid, $header_uuid)) {
                return new WP_Error('idempotency_key_mismatch', 'معرّف الطلب في الترويسة لا يطابق محتوى الطلب.', array('status' => 409));
            }
            $order_uuid = $header_uuid !== '' ? $header_uuid : $body_uuid;
            if (!preg_match('/^[A-Za-z0-9._:-]{8,128}$/', $order_uuid)) {
                return new WP_Error('invalid_idempotency_key', 'معرّف الطلب مفقود أو غير صالح.', array('status' => 400));
            }

            $existing_order = self::find_existing_order($customer_id, $order_uuid);
            if ($existing_order) {
                return self::response($existing_order, $order_uuid, true);
            }

            $pricing_context = DMS_Pricing_Service::get_user_context($customer_id, false);
            if (is_wp_error($pricing_context)) {
                return $pricing_context;
            }

            $requested_currency = strtolower(self::clean_text($params['currency'] ?? ($order_meta['dms_currency'] ?? '')));
            $requested_group = self::clean_text($order_meta['dms_price_group'] ?? '');
            if ($requested_currency !== '' && $requested_currency !== $pricing_context['currency']) {
                return new WP_Error(
                    'pricing_context_changed',
                    'تغيّرت عملة الحساب. يرجى تحديث السلة قبل تأكيد الطلب.',
                    array('status' => 409, 'pricing_context' => $pricing_context)
                );
            }
            if ($requested_group !== '' && strtolower($requested_group) !== strtolower($pricing_context['group'])) {
                return new WP_Error(
                    'pricing_context_changed',
                    'تغيّرت مجموعة أسعار الحساب. يرجى تحديث السلة قبل تأكيد الطلب.',
                    array('status' => 409, 'pricing_context' => $pricing_context)
                );
            }

            $resolved_items = DMS_Pricing_Service::preflight_order_items($params['line_items'], $pricing_context);
            if (is_wp_error($resolved_items)) {
                return $resolved_items;
            }

            $fingerprint = DMS_Order_Idempotency_Store::fingerprint($customer_id, $params);
            $claim = DMS_Order_Idempotency_Store::claim($customer_id, $order_uuid, $fingerprint);
            if (is_wp_error($claim)) {
                return $claim;
            }
            if (($claim['state'] ?? '') === 'completed') {
                $completed_order = function_exists('wc_get_order') ? wc_get_order(absint($claim['order_id'] ?? 0)) : null;
                if ($completed_order && absint($completed_order->get_customer_id()) === $customer_id) {
                    return self::response($completed_order, $order_uuid, true);
                }
                return new WP_Error('idempotency_order_missing', 'تعذر استعادة الطلب المنشأ مسبقاً.', array('status' => 409));
            }

            $order = wc_create_order();
            if (!$order || is_wp_error($order)) {
                DMS_Order_Idempotency_Store::release($claim);
                return is_wp_error($order)
                    ? $order
                    : new WP_Error('order_creation_failed', 'تعذر إنشاء الطلب حالياً. يرجى المحاولة لاحقاً.', array('status' => 500));
            }

            $order->set_customer_id($customer_id);
            $order->set_currency(strtoupper($pricing_context['currency']));

            $warehouse_codes = array();
            foreach ($resolved_items as $resolved) {
                $order_item = new WC_Order_Item_Product();
                $order_item->set_product($resolved['product']);
                $order_item->set_quantity($resolved['quantity']);
                $order_item->set_subtotal($resolved['line_total']);
                $order_item->set_total($resolved['line_total']);
                if ($resolved['variation_id'] > 0) {
                    $order_item->set_variation_id($resolved['variation_id']);
                }
                foreach ($resolved['attributes'] as $attribute_key => $attribute_value) {
                    $clean_key = function_exists('wc_clean') ? wc_clean($attribute_key) : self::clean_text($attribute_key);
                    $order_item->add_meta_data('attribute_' . $clean_key, self::clean_text($attribute_value), true);
                }

                self::add_unit_meta($order_item, $resolved);

                $image_url = function_exists('dms_ecom_resolve_product_image_url')
                    ? dms_ecom_resolve_product_image_url($resolved['product'], $resolved['product_id'], $resolved['variation_id'], 'thumbnail')
                    : '';
                if ($image_url !== '') {
                    $order_item->add_meta_data('image_url', $image_url, true);
                    $order_item->add_meta_data('product_image', $image_url, true);
                }

                $warehouse = function_exists('dms_ecom_resolve_product_warehouse')
                    ? dms_ecom_resolve_product_warehouse($resolved['product'], $resolved['product_id'], $resolved['variation_id'])
                    : array('code' => '', 'label' => '');
                $warehouse_code = trim((string) ($warehouse['code'] ?? ''));
                $warehouse_label = trim((string) ($warehouse['label'] ?? ''));
                if ($warehouse_code !== '') {
                    $order_item->add_meta_data('warehouse_code', $warehouse_code, true);
                    $order_item->add_meta_data('warehouse_label', $warehouse_label, true);
                    $order_item->add_meta_data('dms_warehouse_code', $warehouse_code, true);
                    $order_item->add_meta_data('dms_warehouse_label', $warehouse_label, true);
                    $warehouse_codes[] = $warehouse_code;
                }
                $order->add_item($order_item);
            }

            self::add_warehouse_meta($order, $warehouse_codes);
            self::set_addresses($order, $params, $customer);

            $payment_method = self::clean_text($params['payment_method'] ?? 'cod');
            $order->set_payment_method($payment_method);
            $payment_title = function_exists('dms_ecom_get_default_payment_title')
                ? dms_ecom_get_default_payment_title($payment_method)
                : 'Payment';
            $order->set_payment_method_title(self::clean_text($payment_title));
            $order->add_meta_data('dms_order_source', 'app', true);
            $order->add_meta_data('dms_order_uuid', $order_uuid, true);
            $order->add_meta_data('dms_idempotency_fingerprint', $fingerprint, true);
            $order->add_meta_data('dms_price_group', $pricing_context['group'], true);
            $order->add_meta_data('dms_currency', $pricing_context['currency'], true);

            foreach (array('order_contact_name', 'order_phone', 'order_address', 'order_city', 'order_state', 'order_company') as $key) {
                if (!empty($order_meta[$key])) {
                    $order->add_meta_data($key, self::clean_text($order_meta[$key]), true);
                }
            }
            $notes = function_exists('sanitize_textarea_field')
                ? sanitize_textarea_field($params['customer_note'] ?? '')
                : trim((string) ($params['customer_note'] ?? ''));
            if ($notes !== '') {
                $order->add_order_note($notes);
            }

            $order->calculate_totals();
            $sham_cash_payload = null;
            if ($payment_method === 'instant_barcode' && function_exists('dms_ecom_setup_sham_cash')) {
                $sham_cash_payload = dms_ecom_setup_sham_cash($order);
            }
            $order->save();
            $order_saved = true;
            DMS_Order_Idempotency_Store::complete($claim, $order->get_id());

            if (function_exists('dms_ecom_log')) {
                dms_ecom_log('info', 'Order created via server-authoritative API', array(
                    'order_id' => $order->get_id(),
                    'customer_id' => $customer_id,
                    'currency' => $pricing_context['currency'],
                    'price_group' => $pricing_context['group'],
                ));
            }
            if (function_exists('dms_ecom_defer_admin_order_notification')) {
                dms_ecom_defer_admin_order_notification($order);
            }

            return self::response($order, $order_uuid, false, $sham_cash_payload);
        } catch (Throwable $exception) {
            if (!$order_saved && $order && method_exists($order, 'delete')) {
                try {
                    $order->delete(true);
                } catch (Throwable $cleanup_exception) {
                    // Best-effort cleanup of this request's incomplete order.
                }
            }
            if (is_array($claim) && ($claim['state'] ?? '') === 'claimed') {
                DMS_Order_Idempotency_Store::release($claim);
            }
            if (function_exists('dms_ecom_log')) {
                dms_ecom_log('error', 'Order creation exception', array(
                    'msg' => $exception->getMessage(),
                    'file' => $exception->getFile(),
                    'line' => $exception->getLine(),
                ));
            }
            return new WP_Error('order_creation_exception', 'تعذر إنشاء الطلب حالياً، يرجى المحاولة لاحقاً.', array('status' => 500));
        }
    }

    private static function find_existing_order($customer_id, $order_uuid) {
        $orders = wc_get_orders(array(
            'customer_id' => absint($customer_id),
            'limit' => 1,
            'meta_key' => 'dms_order_uuid',
            'meta_value' => $order_uuid,
            'return' => 'objects',
        ));
        return !empty($orders) ? $orders[0] : null;
    }

    private static function response($order, $order_uuid, $reused, $sham_cash = null) {
        if ($reused && function_exists('dms_ecom_defer_admin_order_notification')) {
            dms_ecom_defer_admin_order_notification($order);
        }
        if ($sham_cash === null && $order->get_payment_method() === 'instant_barcode' && function_exists('dms_ecom_build_sham_cash_payload')) {
            $sham_cash = dms_ecom_build_sham_cash_payload($order);
        }
        return array(
            'id' => $order->get_id(),
            'order_number' => $order->get_order_number(),
            'status' => $order->get_status(),
            'total' => $order->get_total(),
            'currency' => strtolower($order->get_currency()),
            'order_uuid' => $order_uuid,
            'idempotency_key' => $order_uuid,
            'duplicate_protected' => (bool) $reused,
            'reused_existing' => (bool) $reused,
            'existing_order_id' => $reused ? $order->get_id() : null,
            'message' => $reused ? 'تم إنشاء الطلب مسبقاً' : 'تم إنشاء الطلب بنجاح',
            'invoice_url' => function_exists('dms_ecom_safe_invoice_url') ? dms_ecom_safe_invoice_url($order->get_id(), 1800) : '',
            'sham_cash' => $sham_cash,
        );
    }

    private static function add_unit_meta($order_item, $resolved) {
        $pairs = array(
            'unit_type' => $resolved['unit_type'],
            'unit_name' => $resolved['unit_name'],
            'unit_pieces' => $resolved['unit_pieces'],
            'unit_price' => $resolved['unit_price'],
            'dms_unit_type' => $resolved['unit_type'],
            'dms_unit_name' => $resolved['unit_name'],
            'dms_unit_pieces_count' => $resolved['unit_pieces'],
            'dms_calculated_unit_price' => $resolved['unit_price'],
        );
        foreach ($pairs as $key => $value) {
            $order_item->add_meta_data($key, $value, true);
        }
    }

    private static function add_warehouse_meta($order, $warehouse_codes) {
        $payload = function_exists('dms_ecom_order_warehouse_payload_from_codes')
            ? dms_ecom_order_warehouse_payload_from_codes($warehouse_codes)
            : array('code' => '', 'label' => '', 'codes' => array());
        if (empty($payload['codes'])) {
            return;
        }
        $codes_json = function_exists('wp_json_encode') ? wp_json_encode($payload['codes']) : json_encode($payload['codes']);
        $order->add_meta_data('warehouse_code', $payload['code'], true);
        $order->add_meta_data('warehouse_label', $payload['label'], true);
        $order->add_meta_data('warehouse_codes', $codes_json, true);
        $order->add_meta_data('dms_warehouse_code', $payload['code'], true);
        $order->add_meta_data('dms_warehouse_label', $payload['label'], true);
        $order->add_meta_data('dms_warehouse_codes', $codes_json, true);
    }

    private static function set_addresses($order, $params, $customer) {
        $billing = is_array($params['billing'] ?? null) ? $params['billing'] : array();
        $shipping = is_array($params['shipping'] ?? null) ? $params['shipping'] : array();
        if (!empty($billing)) {
            $order->set_billing_first_name(self::clean_text($billing['first_name'] ?? ''));
            $order->set_billing_last_name(self::clean_text($billing['last_name'] ?? ''));
            $order->set_billing_phone(self::clean_text($billing['phone'] ?? ''));
            $email = !empty($billing['email']) ? $billing['email'] : ($customer->user_email ?? '');
            $email = function_exists('sanitize_email') ? sanitize_email($email) : trim((string) $email);
            if ($email !== '') $order->set_billing_email($email);
            $order->set_billing_address_1(self::clean_text($billing['address_1'] ?? ''));
            $order->set_billing_address_2(self::clean_text($billing['address_2'] ?? ''));
            $order->set_billing_city(self::clean_text($billing['city'] ?? ''));
            $order->set_billing_state(self::clean_text($billing['state'] ?? ''));
            $order->set_billing_postcode(self::clean_text($billing['postcode'] ?? ''));
            $order->set_billing_country(self::clean_text($billing['country'] ?? 'SY'));
            $order->set_billing_company(self::clean_text($billing['company'] ?? ''));
        }
        $shipping = !empty($shipping) ? $shipping : $billing;
        if (!empty($shipping)) {
            $order->set_shipping_first_name(self::clean_text($shipping['first_name'] ?? ''));
            $order->set_shipping_last_name(self::clean_text($shipping['last_name'] ?? ''));
            $order->set_shipping_company(self::clean_text($shipping['company'] ?? ''));
            $order->set_shipping_address_1(self::clean_text($shipping['address_1'] ?? ''));
            $order->set_shipping_address_2(self::clean_text($shipping['address_2'] ?? ''));
            $order->set_shipping_city(self::clean_text($shipping['city'] ?? ''));
            $order->set_shipping_state(self::clean_text($shipping['state'] ?? ''));
            $order->set_shipping_postcode(self::clean_text($shipping['postcode'] ?? ''));
            $order->set_shipping_country(self::clean_text($shipping['country'] ?? 'SY'));
            if (!empty($shipping['phone'])) {
                $order->add_meta_data('shipping_phone', self::clean_text($shipping['phone']), true);
            }
        }
    }

    private static function meta_lookup($entries) {
        $lookup = array();
        if (!is_array($entries)) return $lookup;
        foreach ($entries as $entry) {
            if (is_array($entry) && isset($entry['key']) && array_key_exists('value', $entry)) {
                $lookup[(string) $entry['key']] = $entry['value'];
            }
        }
        return $lookup;
    }

    private static function clean_text($value) {
        return function_exists('sanitize_text_field')
            ? sanitize_text_field((string) $value)
            : trim((string) $value);
    }
}
}

// Keep the public callback name stable. The legacy conditional definition in
// order-logic.php remains guarded and therefore is not loaded.
if (!function_exists('dms_create_order')) {
    function dms_create_order($request) {
        return DMS_Order_Service::create($request);
    }
}
