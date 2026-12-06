<?php
/**
 * Source-level regression guard for request-aware plugin bootstrapping.
 */

$plugin_root = dirname(__DIR__);
$bootstrap_file = $plugin_root . '/includes/core/bootstrap/class-dms-plugin-bootstrap.php';
$catalog_file = $plugin_root . '/includes/api/catalog-logic.php';
$utils_file = $plugin_root . '/includes/api/utils.php';
$security_file = $plugin_root . '/includes/api/security-helpers.php';

foreach (array($bootstrap_file, $catalog_file, $utils_file, $security_file) as $file) {
    if (!is_file($file)) {
        fwrite(STDERR, "FAIL: missing expected file {$file}\n");
        exit(1);
    }
}

$bootstrap = file_get_contents($bootstrap_file);
if (!is_string($bootstrap)) {
    fwrite(STDERR, "FAIL: unable to read bootstrap\n");
    exit(1);
}

$admin_only = array(
    'includes/import-export-products.php',
    'admin-notifications.php',
    'includes/admin-dashboard.php',
    'includes/app-content-admin.php',
    'includes/app-product-order-csv.php',
);

$shared_start = strpos($bootstrap, 'private static function load_shared_runtime');
$admin_start = strpos($bootstrap, 'private static function load_admin_runtime');
if ($shared_start === false || $admin_start === false || $admin_start <= $shared_start) {
    fwrite(STDERR, "FAIL: bootstrap runtime sections are missing\n");
    exit(1);
}

$shared_section = substr($bootstrap, $shared_start, $admin_start - $shared_start);
$admin_section = substr($bootstrap, $admin_start);
foreach ($admin_only as $file) {
    if (strpos($shared_section, $file) !== false || strpos($admin_section, $file) === false) {
        fwrite(STDERR, "FAIL: admin-only file is not isolated: {$file}\n");
        exit(1);
    }
}

$function_sources = array(
    file_get_contents($utils_file),
    file_get_contents($security_file),
    file_get_contents($catalog_file),
);
$function_counts = array();
foreach ($function_sources as $source) {
    preg_match_all('/function\s+([A-Za-z_][A-Za-z0-9_]*)\s*\(/', (string) $source, $matches);
    foreach ($matches[1] as $function_name) {
        $function_counts[$function_name] = isset($function_counts[$function_name])
            ? $function_counts[$function_name] + 1
            : 1;
    }
}

$duplicates = array_keys(array_filter($function_counts, static function ($count) {
    return $count > 1;
}));
if (!empty($duplicates)) {
    fwrite(STDERR, 'FAIL: duplicate API functions: ' . implode(', ', $duplicates) . "\n");
    exit(1);
}

fwrite(STDOUT, "PASS: request-aware bootstrap and API helper ownership\n");
