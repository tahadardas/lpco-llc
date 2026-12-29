<?php
/** Prevent standard WordPress and WP-CLI activation of a second LPCO copy. */
if (!defined('ABSPATH')) { exit; }

if (!function_exists('lpco_712_is_other_copy')) {
function lpco_712_is_other_copy($plugin, $self) {
    if (!is_string($plugin) || $plugin === $self || !preg_match('#^[^/]+/dms-ecom\\.php$#D', $plugin)) {
        return false;
    }
    $file = WP_PLUGIN_DIR . '/' . $plugin;
    if (!is_file($file)) { return false; }
    $header = get_file_data($file, array('name' => 'Plugin Name'), 'plugin');
    return isset($header['name']) && trim($header['name']) === 'LPCO LLC Commerce API';
}

function lpco_712_other_active_copy($self) {
    $active = (array) get_option('active_plugins', array());
    if (is_multisite()) { $active = array_merge($active, array_keys((array) get_site_option('active_sitewide_plugins', array()))); }
    foreach ($active as $plugin) {
        if (lpco_712_is_other_copy($plugin, $self)) { return $plugin; }
    }
    return false;
}

function lpco_712_register_activation_preflight($self) {
    // Core includes the target plugin before its activation action fires.
    // Check the target before the core sandbox can include an unmodified legacy copy.
    add_action('load-plugins.php', static function() use ($self) {
        if (!current_user_can('activate_plugins')) { return; }
        $action = isset($_REQUEST['action']) ? sanitize_key(wp_unslash($_REQUEST['action'])) : '';
        if ($action === 'activate' || $action === 'activate-selected') {
            $plugins = isset($_REQUEST['plugin']) ? array(wp_unslash($_REQUEST['plugin'])) : array();
            if (isset($_REQUEST['checked']) && is_array($_REQUEST['checked'])) {
                $plugins = array_merge($plugins, wp_unslash($_REQUEST['checked']));
            }
            foreach ($plugins as $plugin) {
                if (lpco_712_is_other_copy($plugin, $self)) {
                    wp_die('LPCO is already active. Activate only one copy.', 'LPCO activation blocked', array('response' => 409, 'back_link' => true));
                }
            }
        }
    });
    add_action('wp_ajax_activate-plugin', static function() use ($self) {
        if (!current_user_can('activate_plugins')) { return; }
        $plugin = isset($_POST['plugin']) ? wp_unslash($_POST['plugin']) : '';
        if (lpco_712_is_other_copy($plugin, $self)) {
            wp_send_json_error(array('errorMessage' => 'LPCO is already active. Activate only one copy.'), 409);
        }
    }, 0);
    if (defined('WP_CLI') && WP_CLI && class_exists('WP_CLI')) {
        WP_CLI::add_hook('before_invoke:plugin activate', static function() use ($self) {
            $runner = WP_CLI::get_runner();
            $args = array_slice($runner->arguments, 2);
            $all = !empty($runner->assoc_args['all']);
            if ($all) {
                if (!function_exists('get_plugins')) { require_once ABSPATH . 'wp-admin/includes/plugin.php'; }
                $args = array_merge($args, array_keys(get_plugins()));
            }
            foreach ($args as $arg) {
                if (!is_string($arg)) { continue; }
                $candidate = strpos($arg, '/') === false ? $arg . '/dms-ecom.php' : $arg;
                if (lpco_712_is_other_copy($candidate, $self)) {
                    WP_CLI::error('LPCO is already active. Activate only one copy.');
                }
            }
        });
    }
}
}
