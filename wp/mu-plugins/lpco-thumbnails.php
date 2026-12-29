<?php
/**
 * Plugin Name: LPCO Product Thumbnails
 * Description: Creates the missing 768px thumbnail of published product images. The product import tool turns image sizes off, so imported products arrive without one and the app downloads the original. Delete this file to disable.
 */

if (!defined('ABSPATH')) {
    exit;
}

const LPCO_THUMBS_HOOK = 'lpco_thumbs_run';
const LPCO_THUMBS_SEEN = '_lpco_thumb_seen';

add_filter('cron_schedules', static function ($schedules) {
    $schedules['lpco_ten_minutes'] = array('interval' => 600, 'display' => 'Every 10 minutes');
    return $schedules;
});

add_action('init', static function () {
    if (!wp_next_scheduled(LPCO_THUMBS_HOOK)) {
        wp_schedule_event(time() + 60, 'lpco_ten_minutes', LPCO_THUMBS_HOOK);
    }
});

add_action(LPCO_THUMBS_HOOK, 'lpco_thumbs_run');

/**
 * Showing an image can make WooCommerce rebuild its shop thumbnail, and with image sizes switched off that
 * rewrite drops the other sizes from the record. Keep every size of the same picture whose file still exists.
 */
add_filter('wp_update_attachment_metadata', static function ($data, $id) {
    $old = wp_get_attachment_metadata($id, true);
    if (!is_array($data) || empty($old['sizes'])) {
        return $data;
    }
    foreach (array('file', 'width', 'height') as $key) {
        if (($data[$key] ?? null) !== ($old[$key] ?? null)) {
            return $data;
        }
    }

    $file = get_attached_file($id);
    foreach ($old['sizes'] as $name => $size) {
        if (!isset($data['sizes'][$name]) && $file && !empty($size['file']) && is_file(dirname($file) . '/' . $size['file'])) {
            $data['sizes'][$name] = $size;
        }
    }

    return $data;
}, 999, 2);

/** Image ids of published products that have no 768px size and were not handled yet. */
function lpco_thumbs_pending() {
    global $wpdb;

    $values = $wpdb->get_col(
        "SELECT m.meta_value FROM {$wpdb->postmeta} m
         JOIN {$wpdb->posts} p ON p.ID = m.post_id
         WHERE p.post_type = 'product' AND p.post_status = 'publish'
           AND m.meta_key IN ('_thumbnail_id', '_product_image_gallery')"
    );

    $ids = array_values(array_unique(array_filter(array_map('absint', explode(',', implode(',', $values))))));
    if (!$ids) {
        return array();
    }

    $in = implode(',', $ids);

    return array_map('absint', $wpdb->get_col(
        "SELECT a.post_id FROM {$wpdb->postmeta} a
         LEFT JOIN {$wpdb->postmeta} s ON s.post_id = a.post_id AND s.meta_key = '" . LPCO_THUMBS_SEEN . "'
         WHERE a.meta_key = '_wp_attachment_metadata' AND a.post_id IN ($in)
           AND a.meta_value NOT LIKE '%medium\_large%' AND s.meta_id IS NULL
         ORDER BY a.post_id DESC"
    ));
}

/** Returns the number of thumbnails created. Stops after $seconds so a web cron request never times out. */
function lpco_thumbs_run($seconds = 30) {
    if (get_transient('lpco_thumbs_lock')) {
        return 0;
    }
    set_transient('lpco_thumbs_lock', 1, 5 * MINUTE_IN_SECONDS);

    $seconds = (int) $seconds > 0 ? (int) $seconds : 30;
    $deadline = time() + $seconds;
    $made = 0;

    // Match the thumbnails already on disk, which were recompressed at this quality.
    $quality = static function () { return 80; };
    add_filter('wp_editor_set_quality', $quality);

    foreach (lpco_thumbs_pending() as $id) {
        if (time() >= $deadline) {
            break;
        }
        $meta = wp_get_attachment_metadata($id, true);
        $file = get_attached_file($id);
        // An import may still be writing this one: leave it for the next run.
        if (empty($meta['width']) || !$file || !is_readable($file)) {
            continue;
        }

        // Marked before the work: an image that crashes the editor must not block the queue forever.
        // The mark is removed on success, so a replaced file is picked up again.
        update_post_meta($id, LPCO_THUMBS_SEEN, 1);
        if ($meta['width'] <= 768) {
            continue;
        }

        $editor = wp_get_image_editor($file);
        if (is_wp_error($editor)) {
            continue;
        }
        $size = $editor->make_subsize(array('width' => 768, 'height' => 0, 'crop' => false));
        if (is_wp_error($size)) {
            continue;
        }

        $meta['sizes']['medium_large'] = $size;
        // Written directly so image optimisers do not reprocess the attachment.
        update_post_meta($id, '_wp_attachment_metadata', wp_slash($meta));
        delete_post_meta($id, LPCO_THUMBS_SEEN);
        $made++;
    }

    remove_filter('wp_editor_set_quality', $quality);

    // New image URLs reach the app only when the catalogue revision changes.
    if ($made > 0 && function_exists('lpco_dms_clear_catalog_cache')) {
        lpco_dms_clear_catalog_cache('thumbnails_created');
    }

    delete_transient('lpco_thumbs_lock');

    return $made;
}
