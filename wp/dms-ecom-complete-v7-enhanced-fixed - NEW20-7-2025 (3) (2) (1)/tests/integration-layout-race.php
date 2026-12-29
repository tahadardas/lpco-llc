<?php
/** Disposable local DB only. Run two workers with the same revision. */
if (!defined('WP_CLI') || !WP_CLI || getenv('LPCO_RUN_ISOLATED_TESTS') !== '1' ||
    wp_get_environment_type() !== 'local' || !preg_match('/^lpco_review_[a-z0-9_]+$/D', DB_NAME)) {
    throw new RuntimeException('This test requires a disposable local review database.');
}
$key = getenv('LPCO_RACE_KEY');
if (!is_string($key) || !preg_match('/^[a-z0-9]{12}$/D', $key)) {
    throw new RuntimeException('Invalid test key.');
}
$name = 'lpco_test_race_' . $key;
$mode = getenv('LPCO_RACE_MODE');
if ($mode === 'setup') {
    $snapshot = lpco_layout_storage_snapshot($name);
    if (is_wp_error($snapshot) || $snapshot['raw'] !== null) { throw new RuntimeException('Test key already exists.'); }
    echo 'REV ' . $snapshot['revision'] . "\n";
} elseif ($mode === 'write') {
    $result = lpco_layout_storage_save($name, getenv('LPCO_RACE_REVISION'), static function() {
        usleep(700000);
        return array('worker' => getmypid());
    });
    if (is_wp_error($result)) { echo 'RESULT ' . $result->get_error_code() . "\n"; }
    else { echo "RESULT saved\n"; }
} elseif ($mode === 'verify') {
    $snapshot = lpco_layout_storage_snapshot($name);
    if (is_wp_error($snapshot) || empty($snapshot['value']['worker'])) { throw new RuntimeException('No committed winner.'); }
    echo "PASS committed winner persisted\n";
    delete_option($name);
} else { throw new RuntimeException('Invalid test mode.'); }
