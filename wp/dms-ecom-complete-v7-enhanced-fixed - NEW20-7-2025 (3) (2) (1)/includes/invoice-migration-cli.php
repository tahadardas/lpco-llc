<?php
/** Explicit, local-file migration for invoices previously stored in uploads. */
if (!defined('ABSPATH') || !defined('WP_CLI') || !WP_CLI) { return; }

WP_CLI::add_command('lpco invoices protect', static function($args, $assoc) {
    $private = dms_invoice_private_dir();
    if (is_wp_error($private)) { WP_CLI::error($private->get_error_message()); }
    $uploads = wp_upload_dir();
    $legacy_path = trailingslashit($uploads['basedir']) . 'dms-invoices';
    if (is_link($legacy_path)) { WP_CLI::error('Legacy invoice directory must not be a symlink.'); }
    $legacy = realpath($legacy_path);
    if (!$legacy) { WP_CLI::success('No legacy invoice directory.'); return; }
    if (realpath($private) === $legacy) { WP_CLI::error('Private and legacy directories must differ.'); }
    $files = glob($legacy . DIRECTORY_SEPARATOR . 'invoice-*.pdf') ?: array();
    $confirm = isset($assoc['confirm']) && $assoc['confirm'] !== false && $assoc['confirm'] !== 'false';
    $count = 0;
    foreach ($files as $source) {
        if (!preg_match('/^invoice-[0-9]+\.pdf$/D', basename($source)) || is_link($source) ||
            realpath(dirname($source)) !== $legacy || !is_file($source) || !is_readable($source)) {
            WP_CLI::error('Unexpected legacy invoice entry; migration stopped.');
        }
        $dest = $private . DIRECTORY_SEPARATOR . basename($source);
        if (is_link($dest)) { WP_CLI::error('Unsafe destination; migration stopped.'); }
        $hash = hash_file('sha256', $source);
        if (!$hash || (file_exists($dest) && hash_file('sha256', $dest) !== $hash)) {
            WP_CLI::error('Invoice checksum conflict; migration stopped.');
        }
        if (!$confirm) { $count++; continue; }
        if (!file_exists($dest)) {
            $tmp = tempnam($private, '.lpco-migrate-');
            if ($tmp === false) { WP_CLI::error('Cannot create private temporary file.'); }
            try {
                if (!copy($source, $tmp) || !chmod($tmp, 0600) || hash_file('sha256', $tmp) !== $hash || !rename($tmp, $dest)) {
                    WP_CLI::error('Private copy failed; legacy file retained.');
                }
            } finally { if (is_file($tmp)) { unlink($tmp); } }
        }
        if (is_link($source) || is_link($dest) || !chmod($dest, 0600) ||
            hash_file('sha256', $source) !== $hash || hash_file('sha256', $dest) !== $hash || !unlink($source)) {
            WP_CLI::error('Could not safely remove the verified public copy.');
        }
        $count++;
    }
    WP_CLI::success(($confirm ? 'Protected' : 'Dry run, eligible') . ' invoices: ' . $count);
}, array('shortdesc' => 'Copy legacy PDFs to private storage. Use --confirm to remove verified public copies.'));
