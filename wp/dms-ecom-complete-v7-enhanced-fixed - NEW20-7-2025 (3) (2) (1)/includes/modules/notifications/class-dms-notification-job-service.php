<?php
/**
 * Durable batched push delivery using Action Scheduler with WP-Cron fallback.
 */

if (!defined('ABSPATH')) {
    exit;
}

final class DMS_Notification_Job_Service {
    const HOOK = 'dms_notifications_deliver_batch';
    const GROUP = 'dms-ecom-notifications';
    const BATCH_SIZE = 100;

    public static function register_hooks() {
        add_action(self::HOOK, array(__CLASS__, 'run_batch'), 10, 2);
        add_action('rest_api_init', array(__CLASS__, 'register_routes'));
    }

    public static function register_routes() {
        register_rest_route('dms/v2', '/admin/notifications/(?P<id>\d+)/job', array(
            array(
                'methods' => WP_REST_Server::READABLE,
                'callback' => array(__CLASS__, 'rest_status'),
                'permission_callback' => array(__CLASS__, 'permission_admin'),
            ),
            array(
                'methods' => WP_REST_Server::CREATABLE,
                'callback' => array(__CLASS__, 'rest_retry'),
                'permission_callback' => array(__CLASS__, 'permission_admin'),
            ),
        ));
    }

    public static function permission_admin(WP_REST_Request $request) {
        $authenticated = function_exists('dms_validate_jwt_request') ? dms_validate_jwt_request($request) : false;
        if ($authenticated !== true) {
            return $authenticated;
        }
        return current_user_can('manage_woocommerce')
            ? true
            : new WP_Error('rest_forbidden', 'Insufficient permission.', array('status' => 403));
    }

    public static function rest_status(WP_REST_Request $request) {
        $notification_id = absint($request['id']);
        $status = self::status($notification_id);
        if (empty($status)) {
            return new WP_Error('notification_job_not_found', 'Notification job was not found.', array('status' => 404));
        }
        unset($status['payload']);
        return array('notification_id' => $notification_id, 'job' => $status);
    }

    public static function rest_retry(WP_REST_Request $request) {
        $notification_id = absint($request['id']);
        $status = self::status($notification_id);
        if (empty($status)) {
            return new WP_Error('notification_job_not_found', 'Notification job was not found.', array('status' => 404));
        }
        $cursor = absint($status['cursor'] ?? 0);
        self::update_status($notification_id, array('status' => 'queued'));
        self::enqueue($notification_id, $cursor, 0);
        return array('notification_id' => $notification_id, 'status' => 'queued', 'cursor' => $cursor);
    }

    public static function enqueue($notification_id, $cursor = 0, $delay = 0) {
        $notification_id = absint($notification_id);
        $cursor = absint($cursor);
        if ($notification_id <= 0) {
            return false;
        }
        $args = array($notification_id, $cursor);
        if (function_exists('as_has_scheduled_action')
            && as_has_scheduled_action(self::HOOK, $args, self::GROUP)) {
            return true;
        }
        if (function_exists('as_schedule_single_action')) {
            as_schedule_single_action(time() + max(0, absint($delay)), self::HOOK, $args, self::GROUP, true);
            return true;
        }
        if (!wp_next_scheduled(self::HOOK, $args)) {
            wp_schedule_single_event(time() + max(5, absint($delay)), self::HOOK, $args);
        }
        return true;
    }

    public static function initialize($notification_id, $payload, $total) {
        update_option(self::status_option($notification_id), array(
            'status' => 'queued',
            'cursor' => 0,
            'total' => max(0, (int) $total),
            'sent' => 0,
            'failed' => 0,
            'attempts' => 0,
            'payload' => array(
                'action_type' => sanitize_key((string) ($payload['action_type'] ?? 'none')),
                'action_value' => sanitize_text_field((string) ($payload['action_value'] ?? '')),
                'target' => sanitize_text_field((string) ($payload['target'] ?? '')),
            ),
            'updated_gmt' => gmdate('Y-m-d H:i:s'),
        ), false);
        return self::enqueue($notification_id, 0, 0);
    }

    public static function status($notification_id) {
        $status = get_option(self::status_option($notification_id), array());
        return is_array($status) ? $status : array();
    }

    public static function run_batch($notification_id, $cursor = 0) {
        global $wpdb;
        $notification_id = absint($notification_id);
        $cursor = absint($cursor);
        if ($notification_id <= 0 || !function_exists('dms_notifications_tables')) {
            return;
        }
        $tables = dms_notifications_tables();
        $notification = $wpdb->get_row($wpdb->prepare(
            "SELECT * FROM {$tables['notifications']} WHERE id = %d AND is_deleted = 0",
            $notification_id
        ), ARRAY_A);
        if (!$notification) {
            self::update_status($notification_id, array('status' => 'cancelled'));
            return;
        }

        $status = self::status($notification_id);
        self::update_status($notification_id, array(
            'status' => 'running',
            'attempts' => (int) ($status['attempts'] ?? 0) + 1,
        ));
        $where = self::audience_where($notification);
        $tokens = $wpdb->get_results($wpdb->prepare(
            "SELECT id, token, user_id, is_guest
             FROM {$tables['tokens']}
             WHERE id > %d AND ({$where})
             ORDER BY id ASC LIMIT %d",
            $cursor,
            self::BATCH_SIZE
        ), ARRAY_A);

        $payload = (array) ($status['payload'] ?? array());
        $sent = (int) ($status['sent'] ?? 0);
        $failed = (int) ($status['failed'] ?? 0);
        $last_cursor = $cursor;
        $retry_cursor = null;
        $fcm_configured = function_exists('dms_fcm_is_configured') && dms_fcm_is_configured();

        foreach ((array) $tokens as $token) {
            $token_id = absint($token['id']);
            $receipt_id = self::ensure_receipt($notification_id, $token, $tables['receipts']);
            $delivered = $receipt_id > 0 ? $wpdb->get_var($wpdb->prepare(
                "SELECT delivered_at FROM {$tables['receipts']} WHERE id = %d",
                $receipt_id
            )) : null;
            if ($delivered) {
                $last_cursor = $token_id;
                continue;
            }
            if (!$fcm_configured) {
                self::mark_delivered($receipt_id, $tables['receipts']);
                $last_cursor = $token_id;
                continue;
            }

            $data = array(
                'notification_id' => $notification_id,
                'action_type' => (string) ($payload['action_type'] ?? 'none'),
                'action_value' => (string) ($payload['action_value'] ?? ''),
                'target' => (string) ($payload['target'] ?? ''),
                'deep_link' => (string) ($notification['deep_link'] ?? ''),
                'title' => (string) ($notification['title'] ?? ''),
                'body' => wp_strip_all_tags((string) ($notification['body'] ?? '')),
                'image_url' => (string) ($notification['image_url'] ?? ''),
            );
            $result = dms_fcm_send_message(
                (string) $token['token'],
                (string) $notification['title'],
                (string) $notification['body'],
                $data,
                (string) $notification['image_url']
            );
            if (is_wp_error($result)) {
                $error_data = (array) $result->get_error_data();
                $fcm_status = strtoupper((string) ($error_data['fcm_status'] ?? ''));
                $http_code = (int) ($error_data['http_code'] ?? 0);
                if (in_array($fcm_status, array('NOT_FOUND', 'NOT_FOUND_ERROR', 'UNREGISTERED'), true) || $http_code === 404) {
                    $wpdb->delete($tables['tokens'], array('id' => $token_id), array('%d'));
                    $failed++;
                    $last_cursor = $token_id;
                    continue;
                }
                $failed++;
                $retry_cursor = $last_cursor;
                break;
            }
            self::mark_delivered($receipt_id, $tables['receipts']);
            $sent++;
            $last_cursor = $token_id;
        }

        self::update_status($notification_id, array(
            'cursor' => $last_cursor,
            'sent' => $sent,
            'failed' => $failed,
        ));

        if ($retry_cursor !== null) {
            self::update_status($notification_id, array('status' => 'retrying'));
            self::enqueue($notification_id, $retry_cursor, min(900, 30 * max(1, (int) ($status['attempts'] ?? 1))));
            return;
        }
        if (count((array) $tokens) === self::BATCH_SIZE) {
            self::update_status($notification_id, array('status' => 'queued'));
            self::enqueue($notification_id, $last_cursor, 0);
            return;
        }
        self::update_status($notification_id, array('status' => 'completed', 'cursor' => $last_cursor));
    }

    private static function audience_where($notification) {
        global $wpdb;
        $audience = (string) ($notification['audience'] ?? 'all');
        if ($audience === 'guests') return 'is_guest = 1';
        if ($audience === 'logged_in') return 'is_guest = 0 AND user_id IS NOT NULL';
        if ($audience === 'single_user') {
            return $wpdb->prepare('user_id = %d', absint($notification['target_user_id'] ?? 0));
        }
        return '1=1';
    }

    private static function ensure_receipt($notification_id, $token, $table) {
        global $wpdb;
        $existing = $wpdb->get_var($wpdb->prepare(
            "SELECT id FROM {$table} WHERE notification_id = %d AND token_id = %d ORDER BY id ASC LIMIT 1",
            $notification_id,
            absint($token['id'])
        ));
        if ($existing) return absint($existing);
        $wpdb->insert($table, array(
            'notification_id' => $notification_id,
            'token_id' => absint($token['id']),
            'user_id' => !empty($token['user_id']) ? absint($token['user_id']) : null,
            'is_read' => 0,
            'delivered_at' => null,
        ), array('%d', '%d', '%d', '%d', '%s'));
        return absint($wpdb->insert_id);
    }

    private static function mark_delivered($receipt_id, $table) {
        global $wpdb;
        if ($receipt_id > 0) {
            $wpdb->update($table, array('delivered_at' => current_time('mysql')), array('id' => $receipt_id), array('%s'), array('%d'));
        }
    }

    private static function update_status($notification_id, $changes) {
        $status = self::status($notification_id);
        $status = array_merge($status, $changes, array('updated_gmt' => gmdate('Y-m-d H:i:s')));
        update_option(self::status_option($notification_id), $status, false);
    }

    private static function status_option($notification_id) {
        return 'dms_notification_job_' . absint($notification_id);
    }
}

DMS_Notification_Job_Service::register_hooks();
