<?php
/**
 * Incrementally maintained catalogue read model and search index.
 */

if ( ! defined( 'ABSPATH' ) ) {
	exit;
}

final class DMS_Catalog_Read_Model {
	const REBUILD_HOOK       = 'dms_catalog_index_rebuild_batch';
	const REBUILD_BATCH_SIZE = 100;

	/** @var array<string,bool> */
	private static $scheduled_products = array();

	/** @var bool */
	private static $shutdown_registered = false;

	public static function register_hooks() {
		add_action( self::REBUILD_HOOK, array( __CLASS__, 'rebuild_batch' ), 10, 1 );
		add_action( 'save_post_product', array( __CLASS__, 'queue_product_sync' ), 40, 1 );
		add_action( 'woocommerce_update_product', array( __CLASS__, 'queue_product_sync' ), 40, 1 );
		add_action( 'woocommerce_new_product', array( __CLASS__, 'queue_product_sync' ), 40, 1 );
		add_action( 'woocommerce_product_set_stock', array( __CLASS__, 'queue_product_sync' ), 40, 1 );
		add_action( 'woocommerce_product_set_stock_status', array( __CLASS__, 'queue_product_sync' ), 40, 1 );
		add_action( 'set_object_terms', array( __CLASS__, 'queue_term_sync' ), 40, 4 );
		add_action( 'before_delete_post', array( __CLASS__, 'maybe_delete_product' ), 5, 1 );
	}

	public static function is_ready() {
		return (bool) get_option( 'dms_catalog_index_ready', false );
	}

	/**
	 * Queue one product once per request and rebuild it at shutdown.
	 */
	public static function queue_product_sync( $product_or_id ) {
		$product_id = is_object( $product_or_id ) && method_exists( $product_or_id, 'get_id' )
			? absint( $product_or_id->get_id() )
			: absint( $product_or_id );
		if ( $product_id <= 0 || get_post_type( $product_id ) !== 'product' ) {
			return;
		}

		self::$scheduled_products[ (string) $product_id ] = true;
		if ( ! self::$shutdown_registered ) {
			self::$shutdown_registered = true;
			add_action( 'shutdown', array( __CLASS__, 'flush_product_queue' ), 20 );
		}
	}

	public static function queue_term_sync( $object_id, $terms = null, $tt_ids = null, $taxonomy = '' ) {
		if ( ! in_array( (string) $taxonomy, array( 'product_cat', 'product_brand', 'product_tag' ), true ) ) {
			return;
		}
		self::queue_product_sync( $object_id );
	}

	public static function flush_product_queue() {
		$product_ids               = array_map( 'absint', array_keys( self::$scheduled_products ) );
		self::$scheduled_products  = array();
		self::$shutdown_registered = false;
		foreach ( $product_ids as $product_id ) {
			self::sync_product( $product_id );
		}
	}

	public static function maybe_delete_product( $post_id ) {
		$post_id = absint( $post_id );
		if ( $post_id > 0 && get_post_type( $post_id ) === 'product' ) {
			self::delete_product( $post_id );
		}
	}

	/**
	 * Replace one product's denormalized rows without rebuilding other products.
	 */
	public static function sync_product( $product_id ) {
		global $wpdb;

		$product_id = absint( $product_id );
		$product    = $product_id > 0 && function_exists( 'wc_get_product' ) ? wc_get_product( $product_id ) : null;
		if ( ! $product || get_post_status( $product_id ) === false ) {
			self::delete_product( $product_id );
			return false;
		}

		$tables = self::tables();
		if ( ! self::tables_exist( $tables ) ) {
			return false;
		}

		$visible = get_post_status( $product_id ) === 'publish';
		if ( $visible && function_exists( 'dms_ecom_product_is_hidden_for_app' ) ) {
			$visible = ! dms_ecom_product_is_hidden_for_app( $product_id, $product );
		}

		$stock_status = method_exists( $product, 'get_stock_status' )
			? sanitize_key( (string) $product->get_stock_status() )
			: 'instock';
		$sort_order   = function_exists( 'dms_ecom_get_product_order_value' )
			? dms_ecom_get_product_order_value( $product_id )
			: (int) get_post_field( 'menu_order', $product_id );
		$revision     = function_exists( 'lpco_dms_catalog_revision' ) ? lpco_dms_catalog_revision() : time();
		$modified_gmt = (string) get_post_field( 'post_modified_gmt', $product_id );
		if ( $modified_gmt === '' || $modified_gmt === '0000-00-00 00:00:00' ) {
			$modified_gmt = gmdate( 'Y-m-d H:i:s' );
		}

		if ( false === $wpdb->replace(
			$tables['index'],
			array(
				'product_id'   => $product_id,
				'visible'      => $visible ? 1 : 0,
				'stock_status' => $stock_status,
				'sort_order'   => (int) $sort_order,
				'modified_gmt' => $modified_gmt,
				'revision'     => (int) $revision,
			),
			array( '%d', '%d', '%s', '%d', '%s', '%d' )
		) ) {
			return false;
		}

		if ( false === $wpdb->delete( $tables['terms'], array( 'product_id' => $product_id ), array( '%d' ) ) ) {
			return false;
		}
		foreach ( array( 'product_cat', 'product_brand', 'product_tag' ) as $taxonomy ) {
			if ( ! taxonomy_exists( $taxonomy ) ) {
				continue;
			}
			$term_ids = wp_get_object_terms( $product_id, $taxonomy, array( 'fields' => 'ids' ) );
			if ( is_wp_error( $term_ids ) ) {
				return false;
			}
			foreach ( array_unique( array_map( 'absint', (array) $term_ids ) ) as $term_id ) {
				if ( $term_id > 0 ) {
					if ( false === $wpdb->replace(
						$tables['terms'],
						array(
							'product_id' => $product_id,
							'taxonomy'   => $taxonomy,
							'term_id'    => $term_id,
						),
						array( '%d', '%s', '%d' )
					) ) {
						return false;
					}
				}
			}
		}

		if ( ! self::replace_search_row( $product_id, $product, $modified_gmt, $tables['search'], $tables['identifiers'] ) ) {
			return false;
		}
		if ( self::is_ready() ) {
			self::record_change( $product_id, 'upsert', $tables['changes'] );
		}
		return true;
	}

	public static function delete_product( $product_id ) {
		global $wpdb;
		$product_id = absint( $product_id );
		if ( $product_id <= 0 ) {
			return;
		}
		$tables = self::tables();
		if ( ! self::tables_exist( $tables ) ) {
			return;
		}
		$wpdb->delete( $tables['index'], array( 'product_id' => $product_id ), array( '%d' ) );
		$wpdb->delete( $tables['terms'], array( 'product_id' => $product_id ), array( '%d' ) );
		$wpdb->delete( $tables['search'], array( 'product_id' => $product_id ), array( '%d' ) );
		$wpdb->delete( $tables['identifiers'], array( 'product_id' => $product_id ), array( '%d' ) );
		if ( self::is_ready() ) {
			self::record_change( $product_id, 'delete', $tables['changes'] );
		}
	}

	/**
	 * Return visible counts for many terms in one query.
	 *
	 * @param string $taxonomy Taxonomy name.
	 * @param int[]  $term_ids Term IDs.
	 * @return array<int,int>|null Null when the read model is unavailable.
	 */
	public static function visible_term_counts( $taxonomy, $term_ids ) {
		global $wpdb;
		if ( ! self::is_ready() ) {
			return null;
		}
		$taxonomy = sanitize_key( (string) $taxonomy );
		$term_ids = array_values( array_unique( array_filter( array_map( 'absint', (array) $term_ids ) ) ) );
		if ( $taxonomy === '' || empty( $term_ids ) ) {
			return array();
		}
		$tables       = self::tables();
		$placeholders = implode( ',', array_fill( 0, count( $term_ids ), '%d' ) );
		$sql          = $wpdb->prepare(
			"SELECT rel.term_id, COUNT(DISTINCT rel.product_id) AS product_count
             FROM {$tables['terms']} rel
             INNER JOIN {$tables['index']} idx ON idx.product_id = rel.product_id AND idx.visible = 1
             WHERE rel.taxonomy = %s AND rel.term_id IN ({$placeholders})
             GROUP BY rel.term_id",
			array_merge( array( $taxonomy ), $term_ids )
		);
		$rows         = $wpdb->get_results( $sql, ARRAY_A );
		$counts       = array_fill_keys( $term_ids, 0 );
		foreach ( (array) $rows as $row ) {
			$counts[ (int) $row['term_id'] ] = (int) $row['product_count'];
		}
		return $counts;
	}

	/**
	 * Count visible products for category roots including descendants in one query.
	 *
	 * @param int[] $root_ids Category IDs.
	 * @return array<int,int>|null
	 */
	public static function visible_category_counts( $root_ids ) {
		global $wpdb;
		if ( ! self::is_ready() ) {
			return null;
		}
		$root_ids = array_values( array_unique( array_filter( array_map( 'absint', (array) $root_ids ) ) ) );
		if ( empty( $root_ids ) ) {
			return array();
		}

		$term_to_roots = array();
		foreach ( $root_ids as $root_id ) {
			$descendants = get_term_children( $root_id, 'product_cat' );
			$family      = array_merge( array( $root_id ), is_wp_error( $descendants ) ? array() : (array) $descendants );
			foreach ( array_unique( array_map( 'absint', $family ) ) as $term_id ) {
				if ( $term_id > 0 ) {
					$term_to_roots[ $term_id ][] = $root_id;
				}
			}
		}

		$term_ids         = array_keys( $term_to_roots );
		$tables           = self::tables();
		$placeholders     = implode( ',', array_fill( 0, count( $term_ids ), '%d' ) );
		$sql              = $wpdb->prepare(
			"SELECT DISTINCT rel.term_id, rel.product_id
             FROM {$tables['terms']} rel
             INNER JOIN {$tables['index']} idx ON idx.product_id = rel.product_id AND idx.visible = 1
             WHERE rel.taxonomy = 'product_cat' AND rel.term_id IN ({$placeholders})",
			$term_ids
		);
		$counts           = array_fill_keys( $root_ids, 0 );
		$products_by_root = array();
		foreach ( (array) $wpdb->get_results( $sql, ARRAY_A ) as $row ) {
			$term_id    = (int) $row['term_id'];
			$product_id = (int) $row['product_id'];
			foreach ( (array) ( $term_to_roots[ $term_id ] ?? array() ) as $root_id ) {
				$products_by_root[ $root_id ][ $product_id ] = true;
			}
		}
		foreach ( $root_ids as $root_id ) {
			$counts[ $root_id ] = count( $products_by_root[ $root_id ] ?? array() );
		}
		return $counts;
	}

	/**
	 * Resolve all visible category links for one brand in one indexed query.
	 */
	public static function linked_category_counts( $brand_taxonomy, $brand_term_id ) {
		global $wpdb;
		if ( ! self::is_ready() ) {
			return null;
		}
		$brand_taxonomy = sanitize_key( (string) $brand_taxonomy );
		$brand_term_id  = absint( $brand_term_id );
		if ( $brand_taxonomy === '' || $brand_term_id <= 0 ) {
			return array();
		}
		$tables = self::tables();
		$sql    = $wpdb->prepare(
			"SELECT cats.term_id, COUNT(DISTINCT cats.product_id) AS product_count
             FROM {$tables['terms']} brands
             INNER JOIN {$tables['terms']} cats ON cats.product_id = brands.product_id AND cats.taxonomy = 'product_cat'
             INNER JOIN {$tables['index']} idx ON idx.product_id = brands.product_id AND idx.visible = 1
             WHERE brands.taxonomy = %s AND brands.term_id = %d
             GROUP BY cats.term_id",
			$brand_taxonomy,
			$brand_term_id
		);
		$rows   = $wpdb->get_results( $sql, ARRAY_A );
		$counts = array();
		foreach ( (array) $rows as $row ) {
			$counts[ (int) $row['term_id'] ] = (int) $row['product_count'];
		}
		return $counts;
	}

	/**
	 * Resolve category counts for many brands with one grouped query.
	 *
	 * @param string $brand_taxonomy Brand taxonomy.
	 * @param int[]  $brand_term_ids Brand IDs.
	 * @return array<int,array<int,int>>|null
	 */
	public static function linked_category_counts_for_brands( $brand_taxonomy, $brand_term_ids ) {
		global $wpdb;
		if ( ! self::is_ready() ) {
			return null;
		}
		$brand_taxonomy = sanitize_key( (string) $brand_taxonomy );
		$brand_term_ids = array_values( array_unique( array_filter( array_map( 'absint', (array) $brand_term_ids ) ) ) );
		if ( $brand_taxonomy === '' || empty( $brand_term_ids ) ) {
			return array();
		}
		$tables       = self::tables();
		$placeholders = implode( ',', array_fill( 0, count( $brand_term_ids ), '%d' ) );
		$sql          = $wpdb->prepare(
			"SELECT brands.term_id AS brand_id, cats.term_id AS category_id,
                    COUNT(DISTINCT cats.product_id) AS product_count
             FROM {$tables['terms']} brands
             INNER JOIN {$tables['terms']} cats ON cats.product_id = brands.product_id AND cats.taxonomy = 'product_cat'
             INNER JOIN {$tables['index']} idx ON idx.product_id = brands.product_id AND idx.visible = 1
             WHERE brands.taxonomy = %s AND brands.term_id IN ({$placeholders})
             GROUP BY brands.term_id, cats.term_id",
			array_merge( array( $brand_taxonomy ), $brand_term_ids )
		);
		$result       = array_fill_keys( $brand_term_ids, array() );
		foreach ( (array) $wpdb->get_results( $sql, ARRAY_A ) as $row ) {
			$result[ (int) $row['brand_id'] ][ (int) $row['category_id'] ] = (int) $row['product_count'];
		}
		return $result;
	}

	/**
	 * Exact identifier search first, then normalized partial text search.
	 */
	public static function search_product_ids( $query, $limit = 2000 ) {
		global $wpdb;
		if ( ! self::is_ready() ) {
			return null;
		}
		$query = trim( (string) $query );
		$limit = max( 1, min( 2000, absint( $limit ) ) );
		if ( $query === '' ) {
			return array();
		}
		$tables     = self::tables();
		$normalized = self::normalize_search_text( $query );
		$numeric_id = ctype_digit( $query ) ? absint( $query ) : 0;
		// A query of punctuation alone normalizes to nothing and must not match all.
		$like       = $normalized === '' ? '' : '%' . $wpdb->esc_like( $normalized ) . '%';
		$text_match = $like === '' ? '' : $wpdb->prepare( 'OR search.search_normalized LIKE %s', $like );
		$sql        = $wpdb->prepare(
			"SELECT search.product_id
             FROM {$tables['search']} search
             INNER JOIN {$tables['index']} idx ON idx.product_id = search.product_id AND idx.visible = 1
             INNER JOIN {$wpdb->posts} posts ON posts.ID = search.product_id
             WHERE (search.product_id = %d
                OR EXISTS (
                    SELECT 1 FROM {$tables['identifiers']} identifiers
                    WHERE identifiers.product_id = search.product_id AND identifiers.identifier_value = %s
                )
                {$text_match})
             ORDER BY (search.product_id = %d) DESC,
                      EXISTS (
                          SELECT 1 FROM {$tables['identifiers']} exact_identifiers
                          WHERE exact_identifiers.product_id = search.product_id AND exact_identifiers.identifier_value = %s
                      ) DESC,
                      posts.post_date_gmt DESC, search.product_id DESC
             LIMIT %d",
			$numeric_id,
			$query,
			$numeric_id,
			$query,
			$limit
		);
		return array_map( 'absint', (array) $wpdb->get_col( $sql ) );
	}

	/**
	 * B-tree backed exact lookup for SKU, barcode, and product codes.
	 *
	 * @param string[] $values Identifier candidates.
	 * @param int      $limit Maximum rows.
	 * @return int[]|null
	 */
	public static function exact_identifier_product_ids( $values, $limit = 25 ) {
		global $wpdb;
		if ( ! self::is_ready() ) {
			return null;
		}
		$values = array_values( array_unique( array_filter( array_map( 'trim', (array) $values ) ) ) );
		$limit  = max( 1, min( 500, absint( $limit ) ) );
		if ( empty( $values ) ) {
			return array();
		}
		$tables       = self::tables();
		$placeholders = implode( ',', array_fill( 0, count( $values ), '%s' ) );
		$sql          = $wpdb->prepare(
			"SELECT DISTINCT identifiers.product_id
             FROM {$tables['identifiers']} identifiers
             INNER JOIN {$tables['index']} idx ON idx.product_id = identifiers.product_id AND idx.visible = 1
             WHERE identifiers.identifier_value IN ({$placeholders})
             ORDER BY CASE WHEN identifiers.identifier_type = 'sku' THEN 0 ELSE 1 END,
                      idx.sort_order ASC, identifiers.product_id DESC
             LIMIT %d",
			array_merge( $values, array( $limit ) )
		);
		return array_map( 'absint', (array) $wpdb->get_col( $sql ) );
	}

	/**
	 * Cursor-based incremental change stream.
	 */
	public static function changes_since( $cursor = 0, $limit = 100 ) {
		global $wpdb;
		if ( ! self::is_ready() ) {
			return null;
		}
		$cursor      = max( 0, (int) $cursor );
		$limit       = max( 1, min( 200, absint( $limit ) ) );
		$tables      = self::tables();
		$rows        = $wpdb->get_results(
			$wpdb->prepare(
				"SELECT revision, product_id, operation, changed_gmt
             FROM {$tables['changes']}
             WHERE revision > %d
             ORDER BY revision ASC
             LIMIT %d",
				$cursor,
				$limit
			),
			ARRAY_A
		);
		$next_cursor = $cursor;
		foreach ( (array) $rows as &$row ) {
			$row['revision']   = (int) $row['revision'];
			$row['product_id'] = (int) $row['product_id'];
			$next_cursor       = max( $next_cursor, $row['revision'] );
		}
		unset( $row );
		return array(
			'items'       => array_values( (array) $rows ),
			'next_cursor' => $next_cursor,
			'has_more'    => count( (array) $rows ) === $limit,
		);
	}

	public static function schedule_rebuild( $cursor = 0 ) {
		$cursor = absint( $cursor );
		if ( function_exists( 'as_enqueue_async_action' ) && function_exists( 'as_get_scheduled_actions' ) ) {
			// Only a pending batch counts. The running batch schedules its successor,
			// so "has scheduled" or a unique enqueue would end the chain after it.
			$pending = as_get_scheduled_actions(
				array(
					'hook'     => self::REBUILD_HOOK,
					'group'    => 'dms-ecom',
					'status'   => 'pending',
					'per_page' => 1,
				),
				'ids'
			);
			if ( ! empty( $pending ) || as_enqueue_async_action( self::REBUILD_HOOK, array( $cursor ), 'dms-ecom' ) ) {
				return;
			}
		}
		if ( ! wp_next_scheduled( self::REBUILD_HOOK, array( $cursor ) ) ) {
			wp_schedule_single_event( time() + 5, self::REBUILD_HOOK, array( $cursor ) );
		}
	}

	// Keep V1 available when a batch fails. Never publish a partial index.
	private static function retry_batch( $cursor ) {
		$attempt = (int) get_option( 'dms_catalog_index_retries', 0 ) + 1;
		update_option( 'dms_catalog_index_ready', 0, false );
		update_option( 'dms_catalog_index_rebuild_cursor', $cursor, false );
		update_option( 'dms_catalog_index_retries', $attempt, false );
		update_option( 'dms_catalog_index_rebuild_status', $attempt > 3 ? 'failed' : 'retry', false );
		if ( $attempt <= 3 && ! wp_next_scheduled( self::REBUILD_HOOK, array( $cursor ) ) ) {
			wp_schedule_single_event( time() + 60 * $attempt, self::REBUILD_HOOK, array( $cursor ) );
		}
	}

	public static function rebuild_batch( $cursor = 0 ) {
		global $wpdb;
		$cursor = absint( $cursor );
		update_option( 'dms_catalog_index_rebuild_status', 'running', false );
		$ids = $wpdb->get_col(
			$wpdb->prepare(
				"SELECT ID FROM {$wpdb->posts}
             WHERE post_type = 'product' AND ID > %d
             ORDER BY ID ASC LIMIT %d",
				$cursor,
				self::REBUILD_BATCH_SIZE
			)
		);
		if ( ! is_array( $ids ) || $wpdb->last_error || ! self::tables_exist( self::tables() ) ) {
			self::retry_batch( $cursor );
			return;
		}
		foreach ( $ids as $product_id ) {
			if ( ! self::sync_product( $product_id ) ) {
				self::retry_batch( $cursor );
				return;
			}
			$cursor = max( $cursor, absint( $product_id ) );
		}
		update_option( 'dms_catalog_index_rebuild_cursor', $cursor, false );
		delete_option( 'dms_catalog_index_retries' );
		if ( count( $ids ) === self::REBUILD_BATCH_SIZE ) {
			self::schedule_rebuild( $cursor );
			return;
		}
		update_option( 'dms_catalog_index_ready', 1, false );
		update_option( 'dms_catalog_index_rebuild_status', 'ready', false );
		update_option( 'dms_catalog_index_built_gmt', gmdate( 'Y-m-d H:i:s' ), false );
		if ( function_exists( 'lpco_dms_clear_catalog_cache' ) ) {
			lpco_dms_clear_catalog_cache( 'catalog_index_rebuilt', 0 );
		}
	}

	/** Keep the text inside a TEXT column without splitting a character. */
	public static function limit_search_text( $value ) {
		$value = (string) $value;
		return function_exists( 'mb_strcut' ) ? mb_strcut( $value, 0, 60000, 'UTF-8' ) : substr( $value, 0, 60000 );
	}

	private static function plain_text( $html ) {
		// Tags become spaces so neighbouring words stay separate.
		return trim( (string) preg_replace( '/\s+/u', ' ', (string) preg_replace( '/<[^>]*>/', ' ', (string) $html ) ) );
	}

	public static function normalize_search_text( $value ) {
		$value = function_exists( 'remove_accents' ) ? remove_accents( (string) $value ) : (string) $value;
		$value = strtr(
			$value,
			array(
				'أ' => 'ا',
				'إ' => 'ا',
				'آ' => 'ا',
				'ٱ' => 'ا',
				'ى' => 'ي',
				'ئ' => 'ي',
				'ؤ' => 'و',
				'ة' => 'ه',
			)
		);
		$value = preg_replace( '/[\x{064B}-\x{065F}\x{0670}]/u', '', $value );
		$value = preg_replace( '/[^\p{L}\p{N}]+/u', ' ', (string) $value );
		return trim( function_exists( 'mb_strtolower' ) ? mb_strtolower( $value, 'UTF-8' ) : strtolower( $value ) );
	}

	private static function replace_search_row( $product_id, $product, $modified_gmt, $table, $identifiers_table ) {
		global $wpdb;
		$sku       = method_exists( $product, 'get_sku' ) ? trim( (string) $product->get_sku() ) : '';
		$barcodes  = array();
		$meta_keys = function_exists( 'dms_ecom_catalog_search_meta_keys' )
			? array_diff( dms_ecom_catalog_search_meta_keys(), array( '_sku' ) )
			: array( '_barcode_1', '_barcode_2', '_barcode_3', '_barcode_4', 'barcode', '_barcode' );
		foreach ( $meta_keys as $meta_key ) {
			$barcode = trim( (string) get_post_meta( $product_id, $meta_key, true ) );
			if ( $barcode !== '' ) {
				$barcodes[] = $barcode;
			}
		}
		$barcodes    = array_values( array_unique( $barcodes ) );
		$text_parts  = array(
			method_exists( $product, 'get_name' ) ? $product->get_name() : get_the_title( $product_id ),
			(string) get_post_field( 'post_name', $product_id ),
			$sku,
			implode( ' ', $barcodes ),
			(string) get_post_meta( $product_id, '_name_en', true ),
			(string) get_post_meta( $product_id, 'product_name_en', true ),
			(string) get_post_meta( $product_id, '_product_code', true ),
			// Descriptions last, so a very long one is what gets cut.
			self::plain_text( get_post_field( 'post_excerpt', $product_id ) ),
			self::plain_text( get_post_field( 'post_content', $product_id ) ),
		);
		$search_text = self::limit_search_text( trim( implode( ' ', array_filter( array_map( 'strval', $text_parts ) ) ) ) );
		if ( false === $wpdb->replace(
			$table,
			array(
				'product_id'        => $product_id,
				'sku'               => substr( $sku, 0, 191 ),
				'barcode'           => substr( (string) ( $barcodes[0] ?? '' ), 0, 191 ),
				'search_text'       => $search_text,
				'search_normalized' => self::normalize_search_text( $search_text ),
				'modified_gmt'      => $modified_gmt,
			),
			array( '%d', '%s', '%s', '%s', '%s', '%s' )
		) ) {
			return false;
		}

		if ( false === $wpdb->delete( $identifiers_table, array( 'product_id' => $product_id ), array( '%d' ) ) ) {
			return false;
		}
		$identifiers  = array(
			'sku'     => array( $sku ),
			'barcode' => $barcodes,
		);
		$product_code = trim( (string) get_post_meta( $product_id, '_product_code', true ) );
		if ( $product_code !== '' ) {
			$identifiers['code'] = array( $product_code );
		}
		foreach ( $identifiers as $type => $values ) {
			foreach ( array_unique( array_filter( array_map( 'trim', $values ) ) ) as $value ) {
				if ( false === $wpdb->insert(
					$identifiers_table,
					array(
						'product_id'       => $product_id,
						'identifier_type'  => $type,
						'identifier_value' => substr( $value, 0, 191 ),
					),
					array( '%d', '%s', '%s' )
				) ) {
					return false;
				}
			}
		}
		return true;
	}

	private static function record_change( $product_id, $operation, $table ) {
		global $wpdb;
		$wpdb->insert(
			$table,
			array(
				'product_id'  => absint( $product_id ),
				'operation'   => $operation === 'delete' ? 'delete' : 'upsert',
				'changed_gmt' => gmdate( 'Y-m-d H:i:s' ),
			),
			array( '%d', '%s', '%s' )
		);
	}

	private static function tables() {
		global $wpdb;
		return array(
			'index'       => $wpdb->prefix . 'dms_catalog_index',
			'terms'       => $wpdb->prefix . 'dms_catalog_terms',
			'search'      => $wpdb->prefix . 'dms_catalog_search',
			'identifiers' => $wpdb->prefix . 'dms_catalog_identifiers',
			'changes'     => $wpdb->prefix . 'dms_catalog_changes',
		);
	}

	private static function tables_exist( $tables ) {
		global $wpdb;
		static $exists = null;
		if ( $exists !== null ) {
			return $exists;
		}
		$pattern = $wpdb->esc_like( $wpdb->prefix . 'dms_catalog_' ) . '%';
		$found   = $wpdb->get_col( $wpdb->prepare( 'SHOW TABLES LIKE %s', $pattern ) );
		$exists  = is_array( $found ) && ! array_diff( $tables, $found );
		return $exists;
	}
}
