<?php
/** Test migration only in a disposable local review database and empty uploads directory. */
if (!defined('WP_CLI') || !WP_CLI || getenv('LPCO_RUN_ISOLATED_TESTS') !== '1' ||
    wp_get_environment_type() !== 'local' || !preg_match('/^lpco_review_[a-z0-9_]+$/D', DB_NAME)) {
    throw new RuntimeException('This test requires a disposable local review database.');
}
$uploads = wp_upload_dir();
$legacy = trailingslashit($uploads['basedir']) . 'dms-invoices';
$private = dms_invoice_private_dir();
if (is_wp_error($private) || is_link($legacy) || (is_dir($legacy) && count(array_diff(scandir($legacy), array('.', '..'))) > 0)) {
    throw new RuntimeException('Invoice directories are not safe for this test.');
}
$created = !is_dir($legacy);
if ($created && !wp_mkdir_p($legacy)) { throw new RuntimeException('Cannot create fixture directory.'); }
$source = $legacy . '/invoice-900000001.pdf';
$dest = $private . DIRECTORY_SEPARATOR . 'invoice-900000001.pdf';
if (file_exists($dest)) { throw new RuntimeException('Private fixture already exists.'); }
try {
    $bytes = "%PDF-1.4\nlocal migration fixture";
    if (file_put_contents($source, $bytes) !== strlen($bytes)) { throw new RuntimeException('Fixture creation failed.'); }
    WP_CLI::runcommand('lpco invoices protect', array('launch' => false, 'return' => true, 'exit_error' => false));
    if (!is_file($source) || file_exists($dest)) { throw new RuntimeException('Dry run changed files.'); }
    WP_CLI::runcommand('lpco invoices protect --confirm', array('launch' => false, 'return' => true, 'exit_error' => false));
    if (file_exists($source) || !is_file($dest) || file_get_contents($dest) !== $bytes) {
        throw new RuntimeException('Migration verification failed.');
    }
    echo "PASS migration dry run and verified private copy\n";
} finally {
    if (is_file($source)) { unlink($source); }
    if (is_file($dest)) { unlink($dest); }
    if ($created && is_dir($legacy)) { rmdir($legacy); }
}