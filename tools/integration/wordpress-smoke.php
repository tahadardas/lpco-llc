<?php
/**
 * Disposable WordPress/WooCommerce integration assertions executed by WP-CLI.
 */

if ( ! defined( 'ABSPATH' ) ) {
	exit( 1 );
}

function lpco_integration_fail( $message ) {
	fwrite( STDERR, 'FAIL: ' . $message . PHP_EOL );
	exit( 1 );
}

$health      = rest_do_request( new WP_REST_Request( 'GET', '/dms/v2/health' ) );
$health_data = $health->get_data();
if ( 200 !== $health->get_status() || ! is_array( $health_data ) || 'ok' !== ( $health_data['status'] ?? '' ) ) {
	lpco_integration_fail( 'V2 health contract.' );
}

$home_request = new WP_REST_Request( 'GET', '/dms/v2/home-bootstrap' );
$home_request->set_param( 'guest', 1 );
$home      = rest_do_request( $home_request );
$home_data = $home->get_data();
if ( 200 !== $home->get_status() || ! is_array( $home_data ) || ! array_key_exists( 'catalog_revision', $home_data ) ) {
	lpco_integration_fail( 'V2 home-bootstrap contract.' );
}

$routes = rest_get_server()->get_routes();
foreach ( array( '/dms/v1/products-plus', '/dms/v1/products-guest', '/dms/v1/categories', '/dms/v1/brands', '/dms/v1/home-by-category' ) as $legacy_route ) {
	if ( ! isset( $routes[ $legacy_route ] ) ) {
		lpco_integration_fail( 'Missing V1 route ' . $legacy_route . '.' );
	}
}

$guest_products_request = new WP_REST_Request( 'GET', '/dms/v1/products-guest' );
$guest_products_request->set_param( 'guest', 1 );
$guest_products_request->set_param( 'per_page', 1 );
$guest_products      = rest_do_request( $guest_products_request );
$guest_products_data = $guest_products->get_data();
if ( 200 !== $guest_products->get_status() || ! is_array( $guest_products_data ) ) {
	lpco_integration_fail( 'V1 products-guest callback contract.' );
}

$legacy_home_request = new WP_REST_Request( 'GET', '/dms/v1/home-by-category' );
$legacy_home_request->set_param( 'guest', 1 );
$legacy_home_request->set_param( 'per_category', 1 );
$legacy_home      = rest_do_request( $legacy_home_request );
$legacy_home_data = $legacy_home->get_data();
if ( 200 !== $legacy_home->get_status() || ! is_array( $legacy_home_data ) ) {
	lpco_integration_fail( 'V1 home-by-category callback contract.' );
}

global $wpdb;
$required_tables = array(
	$wpdb->prefix . 'dms_catalog_index',
	$wpdb->prefix . 'dms_catalog_terms',
	$wpdb->prefix . 'dms_catalog_search',
	$wpdb->prefix . 'dms_catalog_identifiers',
	$wpdb->prefix . 'dms_catalog_changes',
);
foreach ( $required_tables as $table ) {
	$found = $wpdb->get_var( $wpdb->prepare( 'SHOW TABLES LIKE %s', $table ) );
	if ( $found !== $table ) {
		lpco_integration_fail( 'Missing additive table ' . $table . '.' );
	}
}

foreach ( array( 'DMS_Pricing_Service', 'DMS_Order_Service', 'DMS_Cache_Manager', 'DMS_Email_Job_Service' ) as $class_name ) {
	if ( ! class_exists( $class_name ) ) {
		lpco_integration_fail( 'Missing runtime service ' . $class_name . '.' );
	}
}

fwrite( STDOUT, 'PASS: WordPress/WooCommerce activation, schema, V1 compatibility, and V2 smoke.' . PHP_EOL );
