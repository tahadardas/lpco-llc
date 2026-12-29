<?php
defined('ABSPATH') || exit;

// Explicit administrator action only. Never run this during an upgrade.
function lpco_quality_controls($id) {
    if (!current_user_can('manage_options') || !current_user_can('edit_post', $id)) return;
    if (isset($_GET['quality_cleared'])) {
        echo '<div class="notice notice-success"><p>تم تفريغ ضمان الجودة. يمكنك الآن إضافة محتوى جديد.</p></div>';
    }
    echo '<form method="post" action="' . esc_url(admin_url('admin-post.php')) . '">';
    wp_nonce_field('lpco_quality_clear_' . $id);
    echo '<input type="hidden" name="action" value="lpco_quality_clear">';
    echo '<p>سيُفرغ نص الصفحة وبطاقاتها في الموقع والتطبيق، وتُعطّل عناصرها المخصّصة. لن تُحذف الصفحة أو الملفات أو الصلاحيات. خذ نسخة احتياطية قبل المتابعة.</p>';
    echo '<label><input required type="checkbox" name="confirm_quality" value="yes"> أؤكد تفريغ محتوى ضمان الجودة فقط</label> ';
    submit_button('تفريغ محتوى ضمان الجودة', 'secondary', 'submit', false);
    echo '</form>';
}

add_action('admin_post_lpco_quality_clear', function () {
    $ids = array_map('absint', (array) get_option('lpco2_pages', []));
    $id = $ids['quality'] ?? 0;
    if (!$id || get_post_type($id) !== 'page' || count(array_keys($ids, $id, true)) !== 1
        || !current_user_can('manage_options') || !current_user_can('edit_post', $id)
        || ($_POST['confirm_quality'] ?? '') !== 'yes') {
        wp_die('تعذر تأكيد تفريغ الصفحة.', '', ['response' => 403]);
    }
    check_admin_referer('lpco_quality_clear_' . $id);
    $result = lpco_quality_clear_content($id);
    if (is_wp_error($result)) wp_die(esc_html($result->get_error_message()));
    wp_safe_redirect(admin_url('admin.php?page=lpco4-content&section=quality&quality_cleared=1'));
    exit;
});

function lpco_quality_clear_content($id) {
    global $wpdb;
    $sections = (array) get_option('lpco45_sections', []);
    $options = (array) get_option('lpco2_options', []);
    $page = get_post($id);
    $items = lpco_acl_items('quality');
    $backup = [
        'id' => $id, 'content' => $page->post_content, 'excerpt' => $page->post_excerpt,
        'section' => $sections['quality'] ?? null, 'intro' => $options['quality'] ?? null,
        'items' => array_column($items, 'id'),
        'elementor' => get_post_meta($id, '_elementor_data', true),
        'mode' => get_post_meta($id, '_elementor_edit_mode', true),
    ];
    if (!add_option('lpco_quality_backup_' . wp_generate_uuid4(), $backup, '', false)) {
        return new WP_Error('backup', 'تعذر حفظ النسخة الاحتياطية. لم يتم التفريغ.');
    }
    $saved = wp_update_post(['ID' => $id, 'post_content' => '', 'post_excerpt' => ''], true);
    if (is_wp_error($saved)) return $saved;
    if ($backup['mode'] === 'builder') {
        update_post_meta($id, '_elementor_data', '[]');
        delete_post_meta($id, '_elementor_edit_mode');
        delete_post_meta($id, '_elementor_css');
    }
    $options['quality'] = '';
    $sections['quality'] = array_merge((array) ($sections['quality'] ?? []), ['intro' => '', 'cards' => []]);
    update_option('lpco2_options', $options);
    update_option('lpco45_sections', $sections);
    $tables = lpco_acl_tables();
    $updated = $wpdb->update($tables['items'], ['enabled' => 0], ['page_key' => 'quality', 'enabled' => 1]);
    lpco_acl_touch_revision();
    clean_post_cache($id);
    $section = lpco45_data('quality');
    if ($updated === false || $section['intro'] !== '' || !empty($section['cards']) || lpco_acl_items('quality')
        || get_post_field('post_content', $id, 'raw') !== '' || lpco2_options()['quality'] !== '') {
        return new WP_Error('partial', 'لم يكتمل التفريغ. راجع المحتوى والنسخة الاحتياطية قبل المتابعة.');
    }
    return true;
}
