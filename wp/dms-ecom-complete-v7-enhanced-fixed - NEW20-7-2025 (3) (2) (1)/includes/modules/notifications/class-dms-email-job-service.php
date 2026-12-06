<?php
/**
 * Durable asynchronous email delivery with Action Scheduler/WP-Cron fallback.
 */

if (!defined('ABSPATH')) {
    exit;
}

final class DMS_Email_Job_Service {
    const HOOK = 'dms_email_job_process';
    const CLEANUP_HOOK = 'dms_email_job_cleanup';
    const GROUP = 'dms-ecom';
    const MAX_ATTEMPTS = 5;

    public static function register_hooks() {
        add_action(self::HOOK, array(__CLASS__, 'process'), 10, 1);
        add_action(self::CLEANUP_HOOK, array(__CLASS__, 'cleanup'), 10, 1);
    }

    /**
     * Persist and enqueue an email. Returns a stable job ID or false.
     *
     * @param string|string[] $to
     * @param string          $subject
     * @param string          $message
     * @param string[]        $headers
     * @param string[]        $attachments
     * @param string          $dedupe_key
     * @return string|false
     */
    public static function enqueue($to, $subject, $message, $headers = array(), $attachments = array(), $dedupe_key = '') {
        $recipients = array_values(array_filter(array_map('sanitize_email', (array) $to), 'is_email'));
        if (empty($recipients) || trim((string) $subject) === '' || trim((string) $message) === '') {
            return false;
        }

        $dedupe_hash = $dedupe_key !== '' ? hash('sha256', (string) $dedupe_key) : '';
        if ($dedupe_hash !== '') {
            $existing = get_transient('dms_email_dedupe_' . $dedupe_hash);
            if (is_string($existing) && self::get_job($existing)) {
                return $existing;
            }
        }

        $job_id = function_exists('wp_generate_uuid4') ? wp_generate_uuid4() : uniqid('dms-email-', true);
        $normalized_headers = array();
        foreach ((array) $headers as $header) {
            if (is_scalar($header)) {
                $normalized_headers[] = trim((string) $header);
            }
        }
        $normalized_attachments = array();
        foreach ((array) $attachments as $attachment) {
            if (is_string($attachment) && file_exists($attachment)) {
                $normalized_attachments[] = $attachment;
            }
        }

        $job = array(
            'id' => $job_id,
            'status' => 'queued',
            'attempts' => 0,
            'to' => $recipients,
            'subject' => sanitize_text_field((string) $subject),
            'message' => (string) $message,
            'headers' => $normalized_headers,
            'attachments' => $normalized_attachments,
            'created_at' => gmdate('c'),
            'updated_at' => gmdate('c'),
            'completed_at' => null,
        );
        if (!update_option(self::option_name($job_id), $job, false)) {
            $stored = self::get_job($job_id);
            if (!$stored) {
                return false;
            }
        }

        if ($dedupe_hash !== '') {
            set_transient('dms_email_dedupe_' . $dedupe_hash, $job_id, 10 * MINUTE_IN_SECONDS);
        }
        self::schedule(self::HOOK, $job_id, 0);
        return $job_id;
    }

    public static function process($job_id) {
        $job = self::get_job($job_id);
        if (!$job || in_array($job['status'], array('completed', 'cancelled'), true)) {
            return;
        }

        $job['status'] = 'running';
        $job['attempts'] = (int) $job['attempts'] + 1;
        $job['updated_at'] = gmdate('c');
        update_option(self::option_name($job_id), $job, false);

        $sent = wp_mail($job['to'], $job['subject'], $job['message'], $job['headers'], $job['attachments']);
        if ($sent) {
            $job['status'] = 'completed';
            $job['completed_at'] = gmdate('c');
            $job['updated_at'] = $job['completed_at'];
            update_option(self::option_name($job_id), $job, false);
            self::schedule(self::CLEANUP_HOOK, $job_id, 7 * DAY_IN_SECONDS);
            return;
        }

        if ((int) $job['attempts'] >= self::MAX_ATTEMPTS) {
            $job['status'] = 'failed';
            $job['updated_at'] = gmdate('c');
            update_option(self::option_name($job_id), $job, false);
            self::log_failure($job_id, (int) $job['attempts'], true);
            return;
        }

        $job['status'] = 'retrying';
        $job['updated_at'] = gmdate('c');
        update_option(self::option_name($job_id), $job, false);
        $delay = min(3600, 30 * (2 ** max(0, (int) $job['attempts'] - 1)));
        self::schedule(self::HOOK, $job_id, $delay, false);
        self::log_failure($job_id, (int) $job['attempts'], false);
    }

    public static function cleanup($job_id) {
        $job = self::get_job($job_id);
        if ($job && $job['status'] === 'completed') {
            delete_option(self::option_name($job_id));
        }
    }

    public static function get_job($job_id) {
        $job = get_option(self::option_name($job_id), null);
        return is_array($job) ? $job : null;
    }

    private static function schedule($hook, $job_id, $delay, $deduplicate = true) {
        $args = array((string) $job_id);
        $timestamp = time() + max(0, (int) $delay);
        if ($deduplicate
            && function_exists('as_has_scheduled_action')
            && as_has_scheduled_action($hook, $args, self::GROUP)) {
            return;
        }
        if (function_exists('as_schedule_single_action')) {
            as_schedule_single_action($timestamp, $hook, $args, self::GROUP, (bool) $deduplicate);
            return;
        }
        if (!$deduplicate || !wp_next_scheduled($hook, $args)) {
            wp_schedule_single_event(max(time() + 5, $timestamp), $hook, $args);
        }
    }

    private static function option_name($job_id) {
        return 'dms_email_job_' . sanitize_key((string) $job_id);
    }

    private static function log_failure($job_id, $attempt, $terminal) {
        if (function_exists('dms_ecom_log')) {
            dms_ecom_log(
                'Email background job failed',
                'error',
                array('job_id' => sanitize_key((string) $job_id), 'attempt' => $attempt, 'terminal' => $terminal)
            );
        }
    }
}

DMS_Email_Job_Service::register_hooks();

if (!function_exists('dms_queue_email')) {
    function dms_queue_email($to, $subject, $message, $headers = array(), $attachments = array(), $dedupe_key = '') {
        return DMS_Email_Job_Service::enqueue($to, $subject, $message, $headers, $attachments, $dedupe_key);
    }
}
