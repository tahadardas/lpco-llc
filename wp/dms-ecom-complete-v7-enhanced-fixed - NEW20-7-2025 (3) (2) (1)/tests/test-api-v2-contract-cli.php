<?php
/**
 * Source-level V2 route/OpenAPI compatibility regression guard.
 */

$root = dirname(__DIR__);
$controller = file_get_contents($root . '/includes/api/v2/class-dms-v2-controller.php');
$v1_routes = file_get_contents($root . '/includes/api/catalog-routes.php');
$middleware = file_get_contents($root . '/includes/api/middleware/class-dms-api-middleware.php');
$openapi = file_get_contents(dirname($root, 2) . '/docs/api/openapi-dms-v2.yaml');

foreach (array('/health', '/home-bootstrap', '/catalog/changes', '/products/(?P<id>\d+)') as $route) {
    if (strpos((string) $controller, $route) === false) {
        fwrite(STDERR, "FAIL: missing V2 route {$route}\n");
        exit(1);
    }
}
foreach (array('/products-plus', '/categories', '/brands', '/home-by-category') as $legacy_route) {
    if (strpos((string) $v1_routes, $legacy_route) === false) {
        fwrite(STDERR, "FAIL: missing legacy V1 route {$legacy_route}\n");
        exit(1);
    }
}
foreach (array('/dms/v2/health:', '/dms/v2/home-bootstrap:', '/dms/v2/catalog/changes:', '/dms/v2/products/{id}:') as $documented_route) {
    if (strpos((string) $openapi, $documented_route) === false) {
        fwrite(STDERR, "FAIL: OpenAPI missing {$documented_route}\n");
        exit(1);
    }
}
if (strpos((string) $controller, "'posts_per_page' => -1") !== false) {
    fwrite(STDERR, "FAIL: V2 controller contains an unbounded product query\n");
    exit(1);
}
foreach (array('X-Request-ID', 'X-Payload-Bytes', 'Server-Timing', 'query_count', 'database_duration_ms', 'cache_hit_ratio', 'is_error', 'dms_api_request_metrics') as $metric_contract) {
    if (strpos((string) $middleware, $metric_contract) === false) {
        fwrite(STDERR, "FAIL: API middleware missing {$metric_contract}\n");
        exit(1);
    }
}

fwrite(STDOUT, "PASS: V1 compatibility and V2/OpenAPI route contracts\n");
