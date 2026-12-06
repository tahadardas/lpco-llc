<?php
/**
 * Plugin Name: LPCO Disposable Benchmark Metrics
 * Description: Test-only REST timing/query headers for isolated benchmarks.
 */

if ( ! defined( 'ABSPATH' ) ) {
	exit;
}

$GLOBALS['lpco_benchmark_requests'] = array();

add_filter(
	'rest_pre_dispatch',
	function ( $result, $server, $request ) {
		global $wpdb;
		if ( ! $request instanceof WP_REST_Request || 0 !== strpos( (string) $request->get_route(), '/dms/' ) ) {
			return $result;
		}
		$key = spl_object_id( $request );
		$GLOBALS['lpco_benchmark_requests'][ $key ] = array(
			'start'           => microtime( true ),
			'query_count'     => (int) $wpdb->num_queries,
			'query_log_count' => is_array( $wpdb->queries ?? null ) ? count( $wpdb->queries ) : null,
		);
		return $result;
	},
	1,
	3
);

add_filter(
	'rest_post_dispatch',
	function ( $response, $server, $request ) {
		global $wpdb;
		if ( ! $request instanceof WP_REST_Request || ! $response instanceof WP_HTTP_Response ) {
			return $response;
		}
		$key  = spl_object_id( $request );
		$meta = $GLOBALS['lpco_benchmark_requests'][ $key ] ?? null;
		unset( $GLOBALS['lpco_benchmark_requests'][ $key ] );
		if ( ! is_array( $meta ) ) {
			return $response;
		}
		$query_count = max( 0, (int) $wpdb->num_queries - (int) $meta['query_count'] );
		$db_seconds  = 0.0;
		if ( is_array( $wpdb->queries ?? null ) && null !== $meta['query_log_count'] ) {
			foreach ( array_slice( $wpdb->queries, (int) $meta['query_log_count'] ) as $query ) {
				$db_seconds += is_array( $query ) && isset( $query[1] ) && is_numeric( $query[1] ) ? (float) $query[1] : 0.0;
			}
		}
		$response->header( 'X-DMS-Benchmark-Queries', (string) $query_count );
		$response->header( 'X-DMS-Benchmark-DB-MS', number_format( $db_seconds * 1000, 3, '.', '' ) );
		$response->header( 'X-DMS-Benchmark-App-MS', number_format( ( microtime( true ) - (float) $meta['start'] ) * 1000, 3, '.', '' ) );
		return $response;
	},
	PHP_INT_MAX,
	3
);
