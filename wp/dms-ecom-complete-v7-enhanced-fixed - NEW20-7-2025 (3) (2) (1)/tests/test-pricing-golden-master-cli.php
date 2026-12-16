<?php
/**
 * Golden-master coverage for the currently approved LPCO pricing behavior.
 *
 * Run with: php tests/test-pricing-golden-master-cli.php
 */

define( 'ABSPATH', __DIR__ . '/../' );

$mock_users = array(
	7 => (object) array( 'ID' => 7 ),
	8 => (object) array( 'ID' => 8 ),
	9 => (object) array( 'ID' => 9 ),
);
$mock_user_meta = array(
	7 => array( 'dms_user_group' => 'vip', 'dms_user_currency' => 'usd' ),
	8 => array( 'dms_user_group' => 'custom', 'dms_user_currency' => 'usd' ),
	9 => array( 'dms_user_group' => 'wholesale', 'dms_user_currency' => 'syp' ),
);
$mock_options = array(
	'dms_price_categories' => array( 'vip', 'custom', 'wholesale' ),
);
$mock_product_meta = array(
	103 => array(
		'_dms_prices' => array(
			'default'   => array(
				'box_unit_name'        => 'قطعة',
				'box_pieces_count'     => 1,
				'package_unit_name'    => 'طرد',
				'package_pieces_count' => 10,
			),
			'wholesale' => array(
				'syp_piece' => 90,
				'syp_pack'  => 850,
			),
		),
	),
	105 => array(
		'_dms_prices' => array(
			'default' => array(
				'box_unit_name'        => 'قطعة',
				'box_pieces_count'     => 1,
				'package_unit_name'    => 'علبة',
				'package_pieces_count' => 6,
			),
			'custom'  => array(
				'usd_piece' => 3.25,
			),
		),
	),
);

class WP_Error {
	private $code;
	private $message;
	private $data;
	public function __construct( $code, $message, $data = array() ) {
		$this->code = $code;
		$this->message = $message;
		$this->data = $data;
	}
	public function get_error_code() { return $this->code; }
	public function get_error_message() { return $this->message; }
	public function get_error_data() { return $this->data; }
}
function is_wp_error( $value ) { return $value instanceof WP_Error; }
function absint( $value ) { return abs( intval( $value ) ); }
function sanitize_text_field( $value ) { return trim( strip_tags( (string) $value ) ); }
function apply_filters( $hook, $value ) { return $value; }
function get_userdata( $user_id ) { global $mock_users; return $mock_users[ $user_id ] ?? false; }
function get_user_meta( $user_id, $key, $single = false ) { global $mock_user_meta; return $mock_user_meta[ $user_id ][ $key ] ?? ''; }
function get_option( $key, $fallback = null ) { global $mock_options; return $mock_options[ $key ] ?? $fallback; }
function get_post_meta( $post_id, $key, $single = false ) { global $mock_product_meta; return $mock_product_meta[ $post_id ][ $key ] ?? ''; }
function wc_get_price_decimals() { return 2; }
function dms_ecom_guest_defaults() { return array( 'default', 'syp' ); }

class Golden_Master_Product {
	private $parent_id;
	private $price;
	private $regular_price;
	public function __construct( $price, $regular_price, $parent_id = 0 ) {
		$this->price = $price;
		$this->regular_price = $regular_price;
		$this->parent_id = $parent_id;
	}
	public function get_parent_id() { return $this->parent_id; }
	public function get_price() { return (string) $this->price; }
	public function get_regular_price() { return (string) $this->regular_price; }
	public function is_purchasable() { return true; }
	public function is_in_stock() { return true; }
	public function has_enough_stock( $quantity ) { return $quantity <= 500; }
}

$mock_products = array(
	102 => new Golden_Master_Product( 75, 100 ),
	103 => new Golden_Master_Product( 100, 100 ),
	105 => new Golden_Master_Product( 4, 4 ),
	106 => new Golden_Master_Product( 4, 4, 105 ),
);
function wc_get_product( $product_id ) { global $mock_products; return $mock_products[ $product_id ] ?? false; }

require_once __DIR__ . '/../includes/modules/pricing/class-dms-pricing-service.php';

$failures = array();
function golden_expect_same( $expected, $actual, $scenario ) {
	global $failures;
	if ( $expected !== $actual ) {
		$failures[] = $scenario . ' expected=' . json_encode( $expected, JSON_UNESCAPED_UNICODE ) . ' actual=' . json_encode( $actual, JSON_UNESCAPED_UNICODE );
	}
}

function golden_quote( $context, $item ) {
	$result = DMS_Pricing_Service::preflight_order_items( array( $item ), $context );
	if ( is_wp_error( $result ) ) {
		return array( 'error' => $result->get_error_code() );
	}
	$line = $result[0];
	return array(
		'product_id'   => $line['product_id'],
		'variation_id' => $line['variation_id'],
		'quantity'     => $line['quantity'],
		'unit_type'    => $line['unit_type'],
		'unit_name'    => $line['unit_name'],
		'unit_pieces'  => $line['unit_pieces'],
		'unit_price'   => $line['unit_price'],
		'line_total'   => $line['line_total'],
	);
}

$guest_context = DMS_Pricing_Service::get_user_context( 0, true );
golden_expect_same(
	array(
		'product_id' => 102, 'variation_id' => 0, 'quantity' => 2,
		'unit_type' => 'piece', 'unit_name' => 'قطعة', 'unit_pieces' => 1,
		'unit_price' => 75.0, 'line_total' => 150.0,
	),
	golden_quote( $guest_context, array( 'product_id' => 102, 'quantity' => 2, 'unit_type' => 'piece', 'unit_price' => 75 ) ),
	'guest SYP discounted piece'
);

$wholesale_context = DMS_Pricing_Service::get_user_context( 9, false );
golden_expect_same(
	array(
		'product_id' => 103, 'variation_id' => 0, 'quantity' => 3,
		'unit_type' => 'piece', 'unit_name' => 'قطعة', 'unit_pieces' => 1,
		'unit_price' => 90.0, 'line_total' => 270.0,
	),
	golden_quote( $wholesale_context, array( 'product_id' => 103, 'quantity' => 3, 'unit_type' => 'piece', 'unit_price' => 90 ) ),
	'wholesale SYP piece'
);
golden_expect_same(
	array(
		'product_id' => 103, 'variation_id' => 0, 'quantity' => 2,
		'unit_type' => 'package', 'unit_name' => 'طرد', 'unit_pieces' => 10,
		'unit_price' => 850.0, 'line_total' => 1700.0,
	),
	golden_quote( $wholesale_context, array( 'product_id' => 103, 'quantity' => 2, 'unit_type' => 'package', 'unit_price' => 850 ) ),
	'wholesale SYP package'
);

$custom_context = DMS_Pricing_Service::get_user_context( 8, false );
golden_expect_same(
	array(
		'product_id' => 105, 'variation_id' => 106, 'quantity' => 2,
		'unit_type' => 'piece', 'unit_name' => 'قطعة', 'unit_pieces' => 1,
		'unit_price' => 3.25, 'line_total' => 6.5,
	),
	golden_quote( $custom_context, array( 'product_id' => 105, 'variation_id' => 106, 'quantity' => 2, 'unit_type' => 'piece', 'unit_price' => 3.25 ) ),
	'custom USD variation piece'
);
golden_expect_same(
	array(
		'product_id' => 105, 'variation_id' => 0, 'quantity' => 2,
		'unit_type' => 'package', 'unit_name' => 'علبة', 'unit_pieces' => 6,
		'unit_price' => 19.5, 'line_total' => 39.0,
	),
	golden_quote( $custom_context, array( 'product_id' => 105, 'quantity' => 2, 'unit_type' => 'box', 'unit_price' => 19.5 ) ),
	'custom USD derived package'
);

golden_expect_same(
	array(
		array(
			'type' => 'piece', 'name' => 'قطعة', 'pieces_count' => 1,
			'price' => 75.0, 'currency' => 'syp',
		),
	),
	DMS_Pricing_Service::product_unit_options( 102, $mock_products[102], array(), 'default', 'syp', true ),
	'guest catalogue discount quote'
);
golden_expect_same(
	array(
		array(
			'type' => 'piece', 'name' => 'قطعة', 'pieces_count' => 1,
			'price' => 90.0, 'currency' => 'syp',
		),
		array(
			'type' => 'package', 'name' => 'طرد', 'pieces_count' => 10,
			'price' => 850.0, 'currency' => 'syp',
		),
	),
	DMS_Pricing_Service::product_unit_options( 103, $mock_products[103], $mock_product_meta[103]['_dms_prices'], 'wholesale', 'syp', false ),
	'wholesale catalogue quote'
);
golden_expect_same(
	array(
		array(
			'type' => 'piece', 'name' => 'قطعة', 'pieces_count' => 1,
			'price' => 3.25, 'currency' => 'usd',
		),
		array(
			'type' => 'package', 'name' => 'علبة', 'pieces_count' => 6,
			'price' => 19.5, 'currency' => 'usd',
		),
	),
	DMS_Pricing_Service::product_unit_options( 105, $mock_products[105], $mock_product_meta[105]['_dms_prices'], 'custom', 'usd', false ),
	'custom catalogue quote'
);

$catalog_source = file_get_contents( __DIR__ . '/../includes/api/catalog-logic.php' );
golden_expect_same(
	1,
	substr_count( (string) $catalog_source, 'DMS_Pricing_Service::product_unit_options' ),
	'catalogue delegates unit options to canonical pricing service'
);

if ( ! empty( $failures ) ) {
	foreach ( $failures as $failure ) {
		fwrite( STDERR, "FAIL: {$failure}\n" );
	}
	exit( 1 );
}

echo "PASS: LPCO pricing golden master\n";
exit( 0 );
