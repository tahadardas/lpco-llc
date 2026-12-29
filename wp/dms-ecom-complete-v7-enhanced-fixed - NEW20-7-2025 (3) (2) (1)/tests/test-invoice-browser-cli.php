<?php
// Run with php tests/test-invoice-browser-cli.php, no site or user data needed.
define('ABSPATH', __DIR__);
function add_filter() {}
function add_action() {}
function home_url($path) { return 'https://store.example' . $path; }
function add_query_arg($key, $value, $url) { return $url . '?' . $key . '=' . $value; }
class WP_REST_Response {
    public $status;
    public $headers;
    public function __construct($body, $status, $headers = array()) {
        $this->status = $status;
        $this->headers = $headers;
    }
    public function get_status() { return $this->status; }
}
class InvoiceBrowserFixture {
    public $headers = array('accept' => 'text/html', 'sec-fetch-mode' => 'navigate');
    public $id = '42';
    public function get_route() { return '/dms/v1/orders/invoice'; }
    public function get_method() { return 'GET'; }
    public function get_header($name) { return $this->headers[$name] ?? ''; }
    public function get_param($name) { return $name === 'order_id' ? $this->id : 'obsolete'; }
}
require dirname(__DIR__) . '/includes/invoice-browser-storage.php';
function invoice_browser_check($ok) {
    if (!$ok) { throw new RuntimeException('Unexpected invoice browser handoff'); }
}
$r = new InvoiceBrowserFixture();
$unauthorized = new WP_REST_Response(null, 401);
$redirect = dms_invoice_browser_handoff($unauthorized, null, $r);
invoice_browser_check($redirect->status === 303 && $redirect->headers['Location'] === 'https://store.example/?lpco_view_invoice=42');
invoice_browser_check(strpos($redirect->headers['Cache-Control'], 'no-store') !== false);
foreach (array(200, 403, 404, 503) as $status) {
    $response = new WP_REST_Response(null, $status);
    invoice_browser_check(dms_invoice_browser_handoff($response, null, $r) === $response);
}
foreach (array('authorization' => 'Bearer invalid', 'accept' => 'application/json', 'sec-fetch-mode' => 'cors') as $k => $v) {
    $r = new InvoiceBrowserFixture();
    $r->headers[$k] = $v;
    invoice_browser_check(dms_invoice_browser_handoff($unauthorized, null, $r) === $unauthorized);
}
foreach (array('42&target=https://elsewhere.invalid', '0', array(42)) as $id) {
    $r = new InvoiceBrowserFixture();
    $r->id = $id;
    invoice_browser_check(dms_invoice_browser_handoff($unauthorized, null, $r) === $unauthorized);
}
echo "Invoice browser handoff OK\n";
