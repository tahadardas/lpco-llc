<?php
/**
 * Source-level regression guard for asynchronous notification delivery.
 */

$root = dirname(__DIR__);
$notifications = file_get_contents($root . '/includes/notifications.php');
$jobs = file_get_contents($root . '/includes/modules/notifications/class-dms-notification-job-service.php');

$send_start = strpos((string) $notifications, 'function dms_notifications_send(');
$send_end = strpos((string) $notifications, "if (!function_exists('dms_notifications_order_status_label'))", $send_start);
$send_source = substr((string) $notifications, $send_start, $send_end - $send_start);
if (strpos($send_source, 'dms_fcm_send_message(') !== false) {
    fwrite(STDERR, "FAIL: request path still sends FCM synchronously\n");
    exit(1);
}
foreach (array(
    'as_schedule_single_action',
    'wp_schedule_single_event',
    'BATCH_SIZE = 100',
    'ensure_receipt',
    "'retrying'",
    '/admin/notifications/(?P<id>\\d+)/job',
) as $required) {
    if (strpos((string) $jobs, $required) === false) {
        fwrite(STDERR, "FAIL: missing notification job control {$required}\n");
        exit(1);
    }
}

fwrite(STDOUT, "PASS: asynchronous notification queue, batching, retry, and status controls\n");
