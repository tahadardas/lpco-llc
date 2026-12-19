<?php
// Run: php tests/test-catalog-rebuild-chain-cli.php
define('ABSPATH', __DIR__);
function absint($v) { return abs((int) $v); }
function add_action() {}
function add_filter() {}
function update_option($k, $v) { $GLOBALS['options'][$k] = $v; }
// Action Scheduler stand-in: "has scheduled" and "unique" both see the running action.
$actions = array();
function as_has_scheduled_action() { global $actions; foreach ($actions as $a) if (in_array($a['status'], array('pending', 'in-progress'), true)) return true; return false; }
function as_get_scheduled_actions($q) { global $actions; return array_values(array_filter($actions, fn($a) => $a['status'] === $q['status'])); }
function as_enqueue_async_action($hook, $args, $group, $unique = false) {
    global $actions;
    if ($unique && as_has_scheduled_action()) return 0;
    $actions[] = array('status' => 'pending', 'cursor' => $args[0]);
    return count($actions);
}
require __DIR__ . '/../includes/modules/catalog/class-dms-catalog-read-model.php';

$n = 0;
function check($ok, $label) { global $n; $n++; if (!$ok) { echo "FAIL: $label\n"; exit(1); } }

$actions = array(array('status' => 'in-progress', 'cursor' => 0));
DMS_Catalog_Read_Model::schedule_rebuild(100);
check(2 === count($actions) && 100 === $actions[1]['cursor'], 'next batch is queued while the current one runs');
DMS_Catalog_Read_Model::schedule_rebuild(100);
check(2 === count($actions), 'no duplicate while a batch is already pending');
echo "catalog rebuild chain: OK ($n checks)\n";
