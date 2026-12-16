<?php
/**
 * Isolated regression checks for durable asynchronous email delivery.
 */

define('ABSPATH', __DIR__ . '/');
define('MINUTE_IN_SECONDS', 60);
define('DAY_IN_SECONDS', 86400);

$GLOBALS['email_options'] = array();
$GLOBALS['email_transients'] = array();
$GLOBALS['email_schedules'] = array();
$GLOBALS['email_should_send'] = false;
$GLOBALS['email_uuid'] = 0;

function add_action($hook, $callback, $priority = 10, $accepted_args = 1) { return true; }
function sanitize_email($value) { return strtolower(trim((string) $value)); }
function is_email($value) { return filter_var($value, FILTER_VALIDATE_EMAIL) !== false; }
function sanitize_text_field($value) { return trim(strip_tags((string) $value)); }
function sanitize_key($value) { return preg_replace('/[^a-z0-9_\-]/', '', strtolower((string) $value)); }
function wp_generate_uuid4() { $GLOBALS['email_uuid']++; return 'job-' . $GLOBALS['email_uuid']; }
function get_option($key, $default = false) { return $GLOBALS['email_options'][$key] ?? $default; }
function update_option($key, $value, $autoload = null) { $GLOBALS['email_options'][$key] = $value; return true; }
function delete_option($key) { unset($GLOBALS['email_options'][$key]); return true; }
function get_transient($key) { return $GLOBALS['email_transients'][$key] ?? false; }
function set_transient($key, $value, $ttl = 0) { $GLOBALS['email_transients'][$key] = $value; return true; }
function as_has_scheduled_action($hook, $args = null, $group = '') { return false; }
function as_schedule_single_action($timestamp, $hook, $args = array(), $group = '', $unique = false) {
    $GLOBALS['email_schedules'][] = compact('timestamp', 'hook', 'args', 'group', 'unique');
    return count($GLOBALS['email_schedules']);
}
function wp_next_scheduled($hook, $args = array()) { return false; }
function wp_schedule_single_event($timestamp, $hook, $args = array()) { return true; }
function wp_mail($to, $subject, $message, $headers = array(), $attachments = array()) {
    return (bool) $GLOBALS['email_should_send'];
}
function dms_ecom_log($message, $level = 'info', $context = array()) { return true; }

require_once dirname(__DIR__) . '/includes/modules/notifications/class-dms-email-job-service.php';

function expect_email_job($condition, $message) {
    if (!$condition) {
        fwrite(STDERR, "FAIL: {$message}\n");
        exit(1);
    }
}

$job_id = DMS_Email_Job_Service::enqueue(
    'admin@example.com',
    'Queued message',
    'Safe body',
    array('Content-Type: text/plain'),
    array(),
    'same-operation'
);
expect_email_job($job_id === 'job-1', 'enqueue must return a stable job ID');
expect_email_job(DMS_Email_Job_Service::get_job($job_id)['status'] === 'queued', 'job must persist before scheduling');
expect_email_job(count($GLOBALS['email_schedules']) === 1, 'enqueue must schedule one background action');

$duplicate = DMS_Email_Job_Service::enqueue('admin@example.com', 'Queued message', 'Safe body', array(), array(), 'same-operation');
expect_email_job($duplicate === $job_id, 'dedupe key must return the original persisted job');
expect_email_job(count($GLOBALS['email_schedules']) === 1, 'duplicate enqueue must not schedule another action');

$GLOBALS['email_should_send'] = false;
DMS_Email_Job_Service::process($job_id);
$retrying = DMS_Email_Job_Service::get_job($job_id);
expect_email_job($retrying['status'] === 'retrying', 'failed delivery must enter retrying state');
expect_email_job($retrying['attempts'] === 1, 'failed delivery must increment attempts');
expect_email_job(count($GLOBALS['email_schedules']) === 2, 'failed delivery must schedule a retry');
expect_email_job($GLOBALS['email_schedules'][1]['unique'] === false, 'retry must not be hidden by the running action');

$GLOBALS['email_should_send'] = true;
DMS_Email_Job_Service::process($job_id);
$completed = DMS_Email_Job_Service::get_job($job_id);
expect_email_job($completed['status'] === 'completed', 'successful retry must complete the job');
expect_email_job($completed['attempts'] === 2, 'successful retry must retain attempt count');
expect_email_job(count($GLOBALS['email_schedules']) === 3, 'completed job must schedule retention cleanup');

DMS_Email_Job_Service::cleanup($job_id);
expect_email_job(DMS_Email_Job_Service::get_job($job_id) === null, 'cleanup must remove a completed job');

$source_root = dirname(__DIR__) . '/includes';
$direct_mail_sources = array(
    file_get_contents($source_root . '/api-endpoints.php'),
    file_get_contents($source_root . '/api/user-logic.php'),
    file_get_contents($source_root . '/payment-gateway-sham-cash.php'),
);
foreach ($direct_mail_sources as $source) {
    expect_email_job(strpos((string) $source, 'wp_mail(') === false, 'non-critical request paths must not call wp_mail directly');
}

fwrite(STDOUT, "PASS: durable email queue, dedupe, retry, cleanup, and async call sites\n");
