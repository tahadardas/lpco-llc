<?php
/** Atomic, revision-checked storage for the two LPCO layout options. */
if (!defined('ABSPATH')) { exit; }

function lpco_layout_storage_revision($raw) {
    return hash('sha256', $raw === null ? "absent\0" : "present\0" . $raw);
}

function lpco_layout_storage_snapshot($name) {
    global $wpdb;
    $raw = $wpdb->get_var($wpdb->prepare("SELECT option_value FROM {$wpdb->options} WHERE option_name = %s", $name));
    if ($wpdb->last_error) {
        return new WP_Error('layout_read_failed', 'تعذر قراءة إعدادات الترتيب.', array('status' => 503));
    }
    return array('value' => $raw === null ? array() : maybe_unserialize($raw),
        'revision' => lpco_layout_storage_revision($raw), 'raw' => $raw);
}

/**
 * All LPCO writers must use this function. The option and term metadata are
 * committed together. A stale revision is rejected while holding the lock.
 */
function lpco_layout_storage_save($name, $revision, $build, $sync = null, $invalidate_catalog = true) {
    global $wpdb;
    if (!is_string($revision) || !preg_match('/^[a-f0-9]{64}$/D', $revision)) {
        return new WP_Error('layout_revision_required', 'أعد تحميل الترتيب قبل الحفظ.', array('status' => 409));
    }
    $tables = array($wpdb->options);
    if ($sync !== null) { $tables[] = $wpdb->termmeta; }
    foreach ($tables as $table) {
        $engine = $wpdb->get_var($wpdb->prepare(
            'SELECT ENGINE FROM information_schema.TABLES WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = %s', $table
        ));
        if (strtoupper((string) $engine) !== 'INNODB') {
            return new WP_Error('layout_storage_unsupported', 'تعذر حفظ الترتيب بأمان. تواصل مع الإدارة.', array('status' => 503));
        }
    }
    $lock = 'lpco_layout_' . substr(hash('sha256', DB_NAME . ':' . $wpdb->options . ':' . $name), 0, 48);
    if ((string) $wpdb->get_var($wpdb->prepare('SELECT GET_LOCK(%s, 2)', $lock)) !== '1') {
        return new WP_Error('layout_busy', 'هناك عملية حفظ أخرى. أعد المحاولة بعد تحديث البيانات.', array('status' => 409));
    }
    $transaction = false;
    $touched = array();
    $result = null;
    try {
        if ($wpdb->query('START TRANSACTION') === false) {
            return new WP_Error('layout_write_failed', 'تعذر بدء الحفظ.', array('status' => 503));
        }
        $transaction = true;
        $raw = $wpdb->get_var($wpdb->prepare(
            "SELECT option_value FROM {$wpdb->options} WHERE option_name = %s FOR UPDATE", $name
        ));
        if ($wpdb->last_error) {
            return new WP_Error('layout_read_failed', 'تعذر قراءة الترتيب.', array('status' => 503));
        }
        if (!hash_equals(lpco_layout_storage_revision($raw), $revision)) {
            return new WP_Error('layout_conflict', 'تغير الترتيب على الخادم. أعد تحميله قبل الحفظ.', array('status' => 409));
        }
        $value = call_user_func($build, $raw === null ? array() : maybe_unserialize($raw));
        if (is_wp_error($value)) { return $value; }
        $serialized = maybe_serialize($value);
        if ($raw === null) {
            $written = $wpdb->insert($wpdb->options, array('option_name' => $name, 'option_value' => $serialized, 'autoload' => 'no'));
        } else {
            $written = $wpdb->update($wpdb->options, array('option_value' => $serialized), array('option_name' => $name));
        }
        if ($written === false) {
            return new WP_Error('layout_write_failed', 'تعذر حفظ الترتيب.', array('status' => 503));
        }
        if ($sync !== null) {
            $synced = call_user_func_array($sync, array($value, &$touched));
            if (is_wp_error($synced)) { return $synced; }
        }
        $check = $wpdb->get_var($wpdb->prepare("SELECT option_value FROM {$wpdb->options} WHERE option_name = %s", $name));
        $owns_lock = $wpdb->get_var($wpdb->prepare('SELECT IS_USED_LOCK(%s) = CONNECTION_ID()', $lock));
        if ($wpdb->last_error || $check !== $serialized || (string) $owns_lock !== '1') {
            return new WP_Error('layout_write_unconfirmed', 'تعذر تأكيد حفظ الترتيب.', array('status' => 503));
        }
        if ($wpdb->query('COMMIT') === false) {
            return new WP_Error('layout_write_unconfirmed', 'تعذر تأكيد حفظ الترتيب.', array('status' => 503));
        }
        $transaction = false;
        $confirmed = lpco_layout_storage_snapshot($name);
        if (is_wp_error($confirmed) || $confirmed['raw'] !== $serialized) {
            return new WP_Error('layout_write_unconfirmed', 'تعذر تأكيد حفظ الترتيب. أعد تحميل البيانات.', array('status' => 503));
        }
        $result = array('value' => $value, 'revision' => $confirmed['revision']);
    } catch (Throwable $e) {
        return new WP_Error('layout_write_failed', 'تعذر حفظ الترتيب.', array('status' => 503));
    } finally {
        if ($transaction) { $wpdb->query('ROLLBACK'); }
        wp_cache_delete($name, 'options');
        wp_cache_delete('alloptions', 'options');
        wp_cache_delete('notoptions', 'options');
        foreach (array_unique($touched) as $id) { wp_cache_delete($id, 'term_meta'); }
        $wpdb->get_var($wpdb->prepare('SELECT RELEASE_LOCK(%s)', $lock));
    }
    if ($invalidate_catalog && function_exists('lpco_dms_clear_catalog_cache')) { lpco_dms_clear_catalog_cache('layout_saved', 0); }
    return $result;
}
