<?php
/**
 * Server-authoritative pricing and order-line validation.
 *
 * Client prices are treated only as stale-cart snapshots. The authenticated
 * WordPress user profile and the product pricing matrix remain authoritative.
 */

if ( ! defined( 'ABSPATH' ) ) {
	exit;
}

if ( ! class_exists( 'DMS_Pricing_Service' ) ) {
	class DMS_Pricing_Service {
		const DEFAULT_GROUP    = 'default';
		const DEFAULT_CURRENCY = 'syp';

		public static function register_hooks() {
			if ( function_exists( 'add_filter' ) ) {
				add_filter( 'woocommerce_order_item_quantity', array( __CLASS__, 'stock_reduction_quantity' ), 10, 3 );
			}
		}

		public static function get_user_context( $user_id, $is_guest = false ) {
			$user_id = absint( $user_id );

			if ( $is_guest ) {
				$defaults = function_exists( 'dms_ecom_guest_defaults' )
				? dms_ecom_guest_defaults()
				: array( self::DEFAULT_GROUP, self::DEFAULT_CURRENCY );
				$group    = isset( $defaults[0] ) ? $defaults[0] : self::DEFAULT_GROUP;
				$currency = isset( $defaults[1] ) ? $defaults[1] : self::DEFAULT_CURRENCY;
			} else {
				if ( $user_id <= 0 || ! function_exists( 'get_userdata' ) || ! get_userdata( $user_id ) ) {
					return new WP_Error(
						'pricing_user_not_found',
						'تعذر التحقق من إعدادات أسعار العميل.',
						array( 'status' => 403 )
					);
				}
				$group    = get_user_meta( $user_id, 'dms_user_group', true );
				$currency = get_user_meta( $user_id, 'dms_user_currency', true );
			}

			$group    = self::normalize_group( $group );
			$currency = self::normalize_currency( $currency );

			if ( ! self::is_group_allowed( $group ) ) {
				return new WP_Error(
					'pricing_group_not_authorized',
					'مجموعة الأسعار المرتبطة بالحساب غير صالحة.',
					array( 'status' => 403 )
				);
			}

			if ( ! self::is_currency_allowed( $currency ) ) {
				return new WP_Error(
					'pricing_currency_not_authorized',
					'عملة الحساب المرتبطة بالعميل غير مدعومة.',
					array( 'status' => 403 )
				);
			}

			return array(
				'user_id'  => $user_id,
				'group'    => $group,
				'currency' => $currency,
			);
		}

		public static function preflight_order_items( $line_items, $context ) {
			if ( ! is_array( $line_items ) || empty( $line_items ) ) {
				return new WP_Error(
					'invalid_items',
					'تعذر إنشاء الطلب لأن عناصر السلة غير صالحة.',
					array( 'status' => 400 )
				);
			}
			if ( ! is_array( $context ) || empty( $context['group'] ) || empty( $context['currency'] ) ) {
				return new WP_Error(
					'invalid_pricing_context',
					'تعذر التحقق من إعدادات الأسعار لهذا الطلب.',
					array( 'status' => 403 )
				);
			}

			$resolved = array();
			$errors   = array();

			foreach ( array_values( $line_items ) as $index => $item ) {
				$line = self::resolve_order_line( $item, $context, $index );
				if ( is_wp_error( $line ) ) {
					$errors[] = array(
						'line_index' => $index,
						'product_id' => is_array( $item ) ? absint( $item['product_id'] ?? 0 ) : 0,
						'code'       => $line->get_error_code(),
						'message'    => $line->get_error_message(),
						'details'    => $line->get_error_data(),
					);
					continue;
				}
				$resolved[] = $line;
			}

			if ( ! empty( $errors ) ) {
				$has_stale_price = false;
				foreach ( $errors as $error ) {
					if ( ( $error['code'] ?? '' ) === 'price_changed' ) {
						$has_stale_price = true;
						break;
					}
				}
				return new WP_Error(
					$has_stale_price ? 'stale_price' : 'invalid_order_items',
					$has_stale_price
					? 'تغيّر سعر بعض المنتجات. يرجى تحديث السلة قبل تأكيد الطلب.'
					: 'تحتوي السلة على عناصر غير صالحة أو غير متاحة.',
					array(
						'status'          => $has_stale_price ? 409 : 400,
						'pricing_context' => array(
							'group'    => $context['group'],
							'currency' => $context['currency'],
						),
						'conflicts'       => $errors,
					)
				);
			}

			$stock_error = self::validate_aggregated_stock( $resolved, $context );
			if ( is_wp_error( $stock_error ) ) {
				return $stock_error;
			}

			return $resolved;
		}

		/**
		 * Validate the combined base quantity for every WooCommerce stock owner.
		 * Variations that delegate inventory to their parent are grouped together.
		 */
		private static function validate_aggregated_stock( $resolved, $context ) {
			$groups    = array();
			$conflicts = array();

			foreach ( $resolved as $line_index => $line ) {
				$product = $line['product'] ?? null;
				if ( ! is_object( $product ) ) {
					continue;
				}
				if ( method_exists( $product, 'is_in_stock' ) && ! $product->is_in_stock() ) {
					$conflicts[] = array(
						'line_index' => $line_index,
						'product_id' => absint( $line['product_id'] ?? 0 ),
						'code'       => 'out_of_stock',
						'message'    => 'أحد منتجات السلة غير متوفر حالياً.',
						'details'    => array( 'product_id' => absint( $line['product_id'] ?? 0 ) ),
					);
					continue;
				}

				$stock_product_id = absint( $line['stock_product_id'] ?? 0 );
				if ( $stock_product_id <= 0 ) {
					$stock_product_id = absint( $line['variation_id'] ?? 0 ) ?: absint( $line['product_id'] ?? 0 );
				}
				if ( ! isset( $groups[ $stock_product_id ] ) ) {
					$stock_product = $product;
					if ( function_exists( 'wc_get_product' ) ) {
						$candidate = wc_get_product( $stock_product_id );
						if ( $candidate ) {
							$stock_product = $candidate;
						}
					}
					$groups[ $stock_product_id ] = array(
						'product'    => $stock_product,
						'quantity'   => 0,
						'line_indexes' => array(),
						'product_ids'  => array(),
					);
				}

				$line_quantity = absint( $line['base_stock_quantity'] ?? 0 );
				if ( $groups[ $stock_product_id ]['quantity'] > PHP_INT_MAX - $line_quantity ) {
					$groups[ $stock_product_id ]['quantity'] = PHP_INT_MAX;
				} else {
					$groups[ $stock_product_id ]['quantity'] += $line_quantity;
				}
				$groups[ $stock_product_id ]['line_indexes'][] = $line_index;
				$groups[ $stock_product_id ]['product_ids'][]  = absint( $line['product_id'] ?? 0 );
			}

			foreach ( $groups as $stock_product_id => $group ) {
				$product  = $group['product'];
				$quantity = $group['quantity'];
				if ( method_exists( $product, 'has_enough_stock' ) && ! $product->has_enough_stock( $quantity ) ) {
					$conflicts[] = array(
						'line_index' => $group['line_indexes'][0] ?? 0,
						'product_id' => $group['product_ids'][0] ?? 0,
						'code'       => 'insufficient_stock',
						'message'    => 'الكمية المطلوبة غير متوفرة حالياً.',
						'details'    => array(
							'stock_product_id'   => $stock_product_id,
							'product_ids'        => array_values( array_unique( $group['product_ids'] ) ),
							'line_indexes'       => $group['line_indexes'],
							'base_stock_quantity' => $quantity,
						),
					);
				}
			}

			if ( empty( $conflicts ) ) {
				return true;
			}

			return new WP_Error(
				'invalid_order_items',
				'تحتوي السلة على عناصر غير صالحة أو غير متاحة.',
				array(
					'status'          => 400,
					'pricing_context' => array(
						'group'    => $context['group'],
						'currency' => $context['currency'],
					),
					'conflicts'       => $conflicts,
				)
			);
		}

		public static function normalize_group( $group ) {
			$group = function_exists( 'sanitize_text_field' )
			? sanitize_text_field( (string) $group )
			: trim( (string) $group );
			return $group === '' ? self::DEFAULT_GROUP : $group;
		}

		public static function normalize_currency( $currency ) {
			$currency = strtolower( trim( (string) $currency ) );
			return $currency === '' ? self::DEFAULT_CURRENCY : $currency;
		}

		public static function allowed_currencies() {
			$currencies = apply_filters( 'dms_ecom_allowed_currencies', array( 'syp', 'usd' ) );
			$currencies = is_array( $currencies ) ? $currencies : array( 'syp', 'usd' );
			return array_values( array_unique( array_filter( array_map( array( __CLASS__, 'normalize_currency' ), $currencies ) ) ) );
		}

		/**
		 * Build the legacy V1 pricing metadata without exposing other price groups.
		 *
		 * Older Flutter clients expect `_dms_prices` to remain a group-keyed map.
		 * Keep that shape, but include only the server-authorized group, currency,
		 * and non-financial unit presentation fields.
		 *
		 * @param mixed  $matrix   Product pricing matrix.
		 * @param string $group    Server-authorized pricing group.
		 * @param string $currency Server-authorized currency.
		 * @return array<string,array<string,mixed>>
		 */
		public static function legacy_pricing_meta( $matrix, $group, $currency ) {
			$matrix   = is_array( $matrix ) ? $matrix : array();
			$group    = self::normalize_group( $group );
			$currency = self::normalize_currency( $currency );
			$bucket   = self::price_bucket( $matrix, $group );

			if ( empty( $bucket ) ) {
				return array();
			}

			$presentation = self::unit_presentation( $matrix, $group );
			$scoped       = array(
				'box_unit_name'          => $presentation['piece_name'],
				'box_pieces_count'       => $presentation['piece_pieces'],
				'package_unit_name'      => $presentation['package_name'],
				'package_pieces_count'   => $presentation['package_pieces'],
			);

			$currency_keys = $currency === 'usd'
				? array( 'usd_piece', 'usd_pack', 'usd_package', 'show_usd_piece', 'show_usd_package' )
				: array( 'syp_piece', 'syp_pack', 'syp_package', 'show_syp_piece', 'show_syp_package' );

			foreach ( $currency_keys as $key ) {
				if ( array_key_exists( $key, $bucket ) ) {
					$scoped[ $key ] = $bucket[ $key ];
				}
			}

			// Some historical products use a generic price inside the authorized
			// bucket. It is safe to preserve because no other group is returned.
			if ( array_key_exists( 'price', $bucket ) ) {
				$scoped['price'] = $bucket['price'];
			}

			return array( $group => $scoped );
		}

		/**
		 * Build the canonical catalogue/cart unit quote for one product.
		 *
		 * @return array<int,array<string,mixed>>
		 */
		public static function product_unit_options( $product_id, $product, $matrix, $group, $currency, $is_guest = false ) {
			$product_id   = absint( $product_id );
			$matrix       = is_array( $matrix ) ? $matrix : array();
			$group        = self::normalize_group( $group );
			$currency     = self::normalize_currency( $currency );
			$presentation = self::unit_presentation( $matrix, $group );
			$piece_price  = self::resolve_piece_price( $product, $matrix, $group, $currency, $is_guest );
			$options      = array();

			if ( $piece_price > 0 ) {
				$options[] = array(
					'type'         => 'piece',
					'name'         => $presentation['piece_name'],
					'pieces_count' => $presentation['piece_pieces'],
					'price'        => $piece_price,
					'currency'     => $currency,
				);
			}

			$package_pieces = absint( $presentation['package_pieces'] );
			$package_price  = self::resolve_package_price( $piece_price, $matrix, $group, $currency, $package_pieces );
			if ( $piece_price > 0 && $package_pieces > 0 && $package_price > 0 && abs( floatval( $package_price ) - floatval( $piece_price ) ) > 0.00001 ) {
				$options[] = array(
					'type'         => 'package',
					'name'         => $presentation['package_name'],
					'pieces_count' => $package_pieces,
					'price'        => $package_price,
					'currency'     => $currency,
				);
			}

			if ( ! empty( $options ) && function_exists( 'dms_get_unit_label_display' ) ) {
				foreach ( $options as &$option ) {
					$labels = dms_get_unit_label_display( $product_id, $option['type'], 'api', $option['name'], $option['pieces_count'], '' );
					$option['label_display_ar'] = (string) ( $labels['ar'] ?? '' );
					$option['label_display_en'] = (string) ( $labels['en'] ?? '' );
				}
				unset( $option );
			}

			return $options;
		}

		public static function resolve_piece_price( $product, $matrix, $group, $currency, $is_guest = false ) {
			$fallback = method_exists( $product, 'get_price' ) ? floatval( $product->get_price() ) : 0;
			if ( $fallback <= 0 && method_exists( $product, 'get_regular_price' ) ) {
				$fallback = floatval( $product->get_regular_price() );
			}
			if ( $is_guest ) {
				return $fallback;
			}

			$bucket      = self::price_bucket( $matrix, $group );
			$currency    = self::normalize_currency( $currency );
			$piece_key   = $currency === 'usd' ? 'usd_piece' : 'syp_piece';
			$piece_price = floatval( $bucket[ $piece_key ] ?? 0 );
			if ( $piece_price <= 0 ) {
				$piece_price = floatval( $bucket['price'] ?? 0 );
			}
			return $piece_price > 0 ? $piece_price : $fallback;
		}

		public static function resolve_package_price( $piece_price, $matrix, $group, $currency, $package_pieces ) {
			$bucket       = self::price_bucket( $matrix, $group );
			$currency     = self::normalize_currency( $currency );
			$package_keys = $currency === 'usd'
				? array( 'usd_pack', 'usd_package' )
				: array( 'syp_pack', 'syp_package' );
			foreach ( $package_keys as $key ) {
				$candidate = floatval( $bucket[ $key ] ?? 0 );
				if ( $candidate > 0 ) {
					return $candidate;
				}
			}
			$pieces = absint( $package_pieces );
			return $piece_price > 0 && $pieces > 0 ? $piece_price * $pieces : 0;
		}

		/**
		 * Resolve how many WooCommerce base-stock units one displayed sale unit consumes.
		 *
		 * LPCO stores stock in the canonical piece unit. A product that intentionally
		 * stores stock in the selected sale unit can opt out with the compatibility
		 * metadata key `_dms_stock_unit=sale_unit` or the compatibility filter.
		 */
		public static function stock_conversion_factor( $product_id, $product, $unit_type, $presentation ) {
			$stock_unit = function_exists( 'get_post_meta' )
				? strtolower( trim( (string) get_post_meta( absint( $product_id ), '_dms_stock_unit', true ) ) )
				: '';
			if ( $stock_unit === '' ) {
				$stock_unit = 'piece';
			}
			$stock_unit = apply_filters( 'dms_ecom_base_stock_unit', $stock_unit, absint( $product_id ), $product );
			$stock_unit = strtolower( trim( (string) $stock_unit ) );

			if ( in_array( $stock_unit, array( 'sale', 'sale_unit', 'selected_unit' ), true ) ) {
				return 1;
			}

			$factor = $unit_type === 'package'
				? absint( $presentation['package_pieces'] ?? 0 )
				: absint( $presentation['piece_pieces'] ?? 0 );
			return max( 1, $factor );
		}

		/**
		 * Let WooCommerce reduce stock by the same base-unit quantity preflight checked.
		 * WooCommerce persists the filtered quantity in `_reduced_stock`, so its native
		 * cancellation/refund restoration continues to restore the identical amount.
		 */
		public static function stock_reduction_quantity( $quantity, $order, $item ) {
			if ( ! is_object( $item ) || ! method_exists( $item, 'get_meta' ) ) {
				return $quantity;
			}
			$factor = absint( $item->get_meta( '_dms_stock_factor', true ) );
			if ( $factor <= 1 ) {
				return $quantity;
			}
			return floatval( $quantity ) * $factor;
		}

		private static function is_group_allowed( $group ) {
			$configured = function_exists( 'get_option' ) ? get_option( 'dms_price_categories', array() ) : array();
			if ( ! is_array( $configured ) || empty( $configured ) ) {
				// Older installations may not have populated the registry yet.
				return $group !== '';
			}

			$allowed = array( self::DEFAULT_GROUP );
			foreach ( $configured as $candidate ) {
				$allowed[] = self::normalize_group( $candidate );
			}
			$needle = strtolower( $group );
			foreach ( array_unique( $allowed ) as $candidate ) {
				if ( strtolower( $candidate ) === $needle ) {
					return true;
				}
			}
			return false;
		}

		private static function is_currency_allowed( $currency ) {
			return in_array( self::normalize_currency( $currency ), self::allowed_currencies(), true );
		}

		private static function resolve_order_line( $item, $context, $line_index ) {
			if ( ! is_array( $item ) ) {
				return new WP_Error( 'invalid_line_item', 'بند الطلب غير صالح.', array( 'line_index' => $line_index ) );
			}

			$product_id   = absint( $item['product_id'] ?? 0 );
			$quantity     = intval( $item['quantity'] ?? 0 );
			$max_quantity = max( 1, intval( apply_filters( 'dms_ecom_max_order_line_quantity', 100000 ) ) );
			if ( $product_id <= 0 || $quantity <= 0 || $quantity > $max_quantity ) {
				return new WP_Error(
					'invalid_quantity',
					'معرّف المنتج أو الكمية غير صالح.',
					array(
						'product_id' => $product_id,
						'quantity'   => $quantity,
					)
				);
			}

			$base_product = function_exists( 'wc_get_product' ) ? wc_get_product( $product_id ) : null;
			if ( ! $base_product ) {
				return new WP_Error( 'product_not_found', 'أحد منتجات السلة لم يعد موجوداً.', array( 'product_id' => $product_id ) );
			}

			$variation_id = absint( $item['variation_id'] ?? ( $item['variationId'] ?? 0 ) );
			$product      = $base_product;
			if ( $variation_id > 0 ) {
				$variation = wc_get_product( $variation_id );
				if ( ! $variation || ! method_exists( $variation, 'get_parent_id' ) || absint( $variation->get_parent_id() ) !== $product_id ) {
					return new WP_Error(
						'invalid_variation',
						'خيار المنتج المحدد غير صالح.',
						array(
							'product_id'   => $product_id,
							'variation_id' => $variation_id,
						)
					);
				}
				$product = $variation;
			}

			if ( method_exists( $product, 'is_purchasable' ) && ! $product->is_purchasable() ) {
				return new WP_Error( 'product_not_purchasable', 'أحد منتجات السلة غير متاح للشراء.', array( 'product_id' => $product_id ) );
			}
			$meta_lookup   = self::meta_lookup( $item['meta_data'] ?? array() );
			$raw_unit_type = $item['unit_type'] ?? ( $item['dms_unit_type'] ?? ( $meta_lookup['unit_type'] ?? 'piece' ) );
			$unit_type     = self::canonical_unit_type( $raw_unit_type );
			if ( $unit_type === '' ) {
				return new WP_Error(
					'unit_unavailable',
					'وحدة البيع المحددة غير مدعومة.',
					array(
						'product_id' => $product_id,
						'unit_type'  => (string) $raw_unit_type,
					)
				);
			}

			$matrix       = get_post_meta( $product_id, '_dms_prices', true );
			$matrix       = is_array( $matrix ) ? $matrix : array();
			$presentation = self::unit_presentation( $matrix, $context['group'] );
			$stock_factor = self::stock_conversion_factor( $product_id, $product, $unit_type, $presentation );
			if ( $quantity > intdiv( PHP_INT_MAX, $stock_factor ) ) {
				return new WP_Error( 'invalid_quantity', 'الكمية المطلوبة أكبر من الحد المسموح.', array( 'product_id' => $product_id ) );
			}
			$base_stock_quantity = $quantity * $stock_factor;

			$piece_price  = self::resolve_piece_price( $product, $matrix, $context['group'], $context['currency'], false );
			$unit_price   = $unit_type === 'package'
				? self::resolve_package_price( $piece_price, $matrix, $context['group'], $context['currency'], $presentation['package_pieces'] )
				: $piece_price;

			if ( $unit_price <= 0 ) {
				return new WP_Error(
					'price_unavailable',
					'تعذر تحديد السعر الحالي لأحد المنتجات.',
					array(
						'product_id' => $product_id,
						'unit_type'  => $unit_type,
						'currency'   => $context['currency'],
					)
				);
			}

			$client_price = self::client_unit_price( $item, $meta_lookup );
			$decimals     = function_exists( 'wc_get_price_decimals' ) ? max( 0, intval( wc_get_price_decimals() ) ) : 2;
			$server_price = round( $unit_price, $decimals );
			if ( $client_price !== null && ! self::prices_equal( $client_price, $server_price, $decimals ) ) {
				return new WP_Error(
					'price_changed',
					'تغيّر سعر المنتج منذ إضافته إلى السلة.',
					array(
						'status'            => 409,
						'product_id'        => $product_id,
						'variation_id'      => $variation_id ?: null,
						'unit_type'         => $unit_type,
						'quantity'          => $quantity,
						'local_unit_price'  => $client_price,
						'server_unit_price' => $server_price,
						'currency'          => $context['currency'],
					)
				);
			}

			$attributes = is_array( $item['attributes'] ?? null ) ? $item['attributes'] : array();
			$stock_product_id = method_exists( $product, 'get_stock_managed_by_id' )
				? absint( $product->get_stock_managed_by_id() )
				: ( $variation_id ?: $product_id );
			return array(
				'product_id'          => $product_id,
				'variation_id'        => $variation_id,
				'product'             => $product,
				'quantity'            => $quantity,
				'sale_quantity'       => $quantity,
				'base_stock_quantity' => $base_stock_quantity,
				'stock_factor'        => $stock_factor,
				'stock_product_id'    => $stock_product_id ?: ( $variation_id ?: $product_id ),
				'attributes'          => $attributes,
				'unit_type'           => $unit_type,
				'unit_name'           => $unit_type === 'package' ? $presentation['package_name'] : $presentation['piece_name'],
				'unit_pieces'         => $unit_type === 'package' ? $presentation['package_pieces'] : $presentation['piece_pieces'],
				'unit_price'          => $server_price,
				'line_total'          => round( $server_price * $quantity, $decimals ),
			);
		}

		private static function canonical_unit_type( $unit_type ) {
			$unit_type = strtolower( trim( (string) $unit_type ) );
			if ( $unit_type === '' || in_array( $unit_type, array( 'piece', 'unit', 'single' ), true ) ) {
				return 'piece';
			}
			if ( in_array( $unit_type, array( 'pack', 'package', 'box', 'carton', 'case' ), true ) ) {
				return 'package';
			}
			return '';
		}

		public static function price_bucket( $matrix, $group ) {
			if ( ! is_array( $matrix ) || empty( $matrix ) ) {
				return array();
			}
			$needle = strtolower( trim( (string) $group ) );
			foreach ( $matrix as $key => $candidate ) {
				if ( is_array( $candidate ) && strtolower( trim( (string) $key ) ) === $needle ) {
					return $candidate;
				}
			}
			foreach ( $matrix as $key => $candidate ) {
				if ( is_array( $candidate ) && strtolower( trim( (string) $key ) ) === self::DEFAULT_GROUP ) {
					return $candidate;
				}
			}
			return array();
		}

		public static function unit_presentation( $matrix, $group ) {
			$active   = self::price_bucket( $matrix, $group );
			$defaults = self::price_bucket( $matrix, self::DEFAULT_GROUP );

			$piece_name     = self::first_text( array( $defaults['box_unit_name'] ?? '', $active['box_unit_name'] ?? '' ), 'قطعة' );
			$package_name   = self::first_text( array( $defaults['package_unit_name'] ?? '', $active['package_unit_name'] ?? '' ), 'طرد' );
			$piece_pieces   = self::first_positive_int( array( $defaults['box_pieces_count'] ?? 0, $active['box_pieces_count'] ?? 0 ), 1 );
			$package_pieces = self::first_positive_int( array( $defaults['package_pieces_count'] ?? 0, $active['package_pieces_count'] ?? 0 ), 0 );

			return array(
				'piece_name'     => $piece_name,
				'piece_pieces'   => $piece_pieces,
				'package_name'   => $package_name,
				'package_pieces' => $package_pieces,
			);
		}

		private static function client_unit_price( $item, $meta_lookup ) {
			$candidates = array(
				$item['unit_price'] ?? null,
				$item['dms_calculated_unit_price'] ?? null,
				$meta_lookup['unit_price'] ?? null,
				$meta_lookup['dms_calculated_unit_price'] ?? null,
			);
			foreach ( $candidates as $candidate ) {
				if ( $candidate !== null && $candidate !== '' && is_numeric( $candidate ) ) {
					return floatval( $candidate );
				}
			}
			return null;
		}

		private static function prices_equal( $first, $second, $decimals ) {
			$tolerance = 0.5 * pow( 10, -1 * max( 0, intval( $decimals ) ) );
			return abs( floatval( $first ) - floatval( $second ) ) < $tolerance;
		}

		private static function meta_lookup( $entries ) {
			$lookup = array();
			if ( ! is_array( $entries ) ) {
				return $lookup;
			}
			foreach ( $entries as $entry ) {
				if ( is_array( $entry ) && isset( $entry['key'] ) && array_key_exists( 'value', $entry ) ) {
					$lookup[ (string) $entry['key'] ] = $entry['value'];
				}
			}
			return $lookup;
		}

		private static function first_text( $values, $fallback ) {
			foreach ( $values as $value ) {
				$value = function_exists( 'sanitize_text_field' ) ? sanitize_text_field( (string) $value ) : trim( (string) $value );
				if ( $value !== '' ) {
					return $value;
				}
			}
			return $fallback;
		}

		private static function first_positive_int( $values, $fallback ) {
			foreach ( $values as $value ) {
				$value = absint( $value );
				if ( $value > 0 ) {
					return $value;
				}
			}
			return $fallback;
		}
	}
}
