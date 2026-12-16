<?php
/**
 * Deterministic catalogue fixture for disposable performance environments.
 */

if ( ! defined( 'ABSPATH' ) || ! function_exists( 'wc_get_product' ) ) {
	fwrite( STDERR, "WooCommerce is not available.\n" );
	exit( 1 );
}

$product_count = 240;
$category_ids  = array();
$brand_ids     = array();

if ( ! taxonomy_exists( 'product_brand' ) ) {
	register_taxonomy( 'product_brand', 'product', array( 'public' => false ) );
}

for ( $index = 1; $index <= 12; $index++ ) {
	$term = term_exists( 'Benchmark Category ' . $index, 'product_cat' );
	if ( ! $term ) {
		$term = wp_insert_term( 'Benchmark Category ' . $index, 'product_cat', array( 'slug' => 'benchmark-category-' . $index ) );
	}
	if ( ! is_wp_error( $term ) ) {
		$category_ids[] = (int) ( is_array( $term ) ? $term['term_id'] : $term );
	}
}

for ( $index = 1; $index <= 8; $index++ ) {
	$term = term_exists( 'Benchmark Brand ' . $index, 'product_brand' );
	if ( ! $term ) {
		$term = wp_insert_term( 'Benchmark Brand ' . $index, 'product_brand', array( 'slug' => 'benchmark-brand-' . $index ) );
	}
	if ( ! is_wp_error( $term ) ) {
		$brand_ids[] = (int) ( is_array( $term ) ? $term['term_id'] : $term );
	}
}

for ( $index = 1; $index <= $product_count; $index++ ) {
	$sku        = sprintf( 'BENCH-%04d', $index );
	$product_id = wc_get_product_id_by_sku( $sku );
	$product    = $product_id ? wc_get_product( $product_id ) : new WC_Product_Simple();
	if ( ! $product ) {
		fwrite( STDERR, 'Unable to create fixture product ' . $sku . ".\n" );
		exit( 1 );
	}
	$product->set_name( 'قلم اختبار Benchmark Product ' . $index );
	$product->set_slug( 'benchmark-product-' . $index );
	$product->set_sku( $sku );
	$product->set_status( 'publish' );
	$product->set_catalog_visibility( 'visible' );
	$product->set_regular_price( (string) ( 100 + $index ) );
	$product->set_price( (string) ( 100 + $index ) );
	$product->set_manage_stock( true );
	$product->set_stock_quantity( 25 + ( $index % 20 ) );
	$product->set_stock_status( 'instock' );
	$product->set_menu_order( $index );
	$product_id = $product->save();
	wp_set_object_terms( $product_id, array( $category_ids[ ( $index - 1 ) % count( $category_ids ) ] ), 'product_cat' );
	wp_set_object_terms( $product_id, array( $brand_ids[ ( $index - 1 ) % count( $brand_ids ) ] ), 'product_brand' );
	update_post_meta( $product_id, '_barcode', sprintf( '963%010d', $index ) );
	update_post_meta( $product_id, '_product_code', sprintf( 'CODE-%04d', $index ) );
	if ( class_exists( 'DMS_Catalog_Read_Model' ) ) {
		DMS_Catalog_Read_Model::sync_product( $product_id );
	}
}

if ( class_exists( 'DMS_Catalog_Read_Model' ) ) {
	update_option( 'dms_catalog_index_rebuild_status', 'ready', false );
}

fwrite(
	STDOUT,
	sprintf(
		"PASS: seeded %d products, %d categories, and %d brands.\n",
		$product_count,
		count( $category_ids ),
		count( $brand_ids )
	)
);
