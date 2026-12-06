<?php
/**
 * Regression checks for legacy catalogue callbacks used by Flutter clients.
 */

$root          = dirname(__DIR__);
$catalog_logic = file_get_contents($root . '/includes/api/catalog-logic.php');
$utils         = file_get_contents($root . '/includes/api/utils.php');

if (false === $catalog_logic || false === $utils) {
    fwrite(STDERR, "FAIL: unable to read catalogue implementation\n");
    exit(1);
}

$checks = array(
    'guest callback exists'        => "function dms_get_products_guest(\$request)",
    'guest context is explicit'    => "set_param('guest', '1')",
    'guest callback delegates'     => 'return dms_get_products_with_prices($request);',
    'shared order meta key exists' => "function dms_app_order_meta_key(\$brand_term_id = 0)",
    'shared enable key exists'     => "function dms_app_order_enabled_key(\$brand_term_id = 0)",
);

foreach ($checks as $label => $needle) {
    $haystack = str_contains($label, 'guest') ? $catalog_logic : $utils;
    if (!str_contains($haystack, $needle)) {
        fwrite(STDERR, "FAIL: {$label}\n");
        exit(1);
    }
}

echo "PASS: legacy guest catalogue and shared ordering callbacks are available.\n";
