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

			return $resolved;
		}

		/**
		 * Preflight in the account currency. Installed apps may label a dollar cart
		 * SYP, so the requested currency is used when only its prices match.
		 *
		 * @return array{items:array,currency:string}|WP_Error
		 */
		public static function preflight_for_currencies( $line_items, $context, $requested_currency = '' ) {
			$items = self::preflight_order_items( $line_items, $context );
			if ( ! is_wp_error( $items ) ) {
				return array( 'items' => $items, 'currency' => $context['currency'] );
			}

			$requested = strtolower( trim( (string) $requested_currency ) );
			if ( $requested !== '' && $requested !== $context['currency'] && self::is_currency_allowed( $requested ) ) {
				$other = self::preflight_order_items( $line_items, array_merge( $context, array( 'currency' => $requested ) ) );
				if ( ! is_wp_error( $other ) ) {
					return array( 'items' => $other, 'currency' => $requested );
				}
			}

			return $items;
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
				return new WP_Error( 'product_unavailable', 'أحد منتجات السلة لم يعد موجوداً.', array( 'product_id' => $product_id ) );
			}

			$variation_id = absint( $item['variation_id'] ?? ( $item['variationId'] ?? 0 ) );
			// Some clients repeat the product id as the variation of a simple product.
			$variation_id = $variation_id === $product_id ? 0 : $variation_id;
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

			// Not is_purchasable(): it needs a WooCommerce price, and this store keeps prices in _dms_prices,
			// so it refused every order. The price itself is checked below.
			if ( method_exists( $product, 'get_status' ) && 'publish' !== $product->get_status() ) {
				return new WP_Error( 'product_unavailable', 'أحد منتجات السلة غير متاح للشراء.', array( 'product_id' => $product_id ) );
			}
			// The store takes orders for products marked out of stock, so stock is enforced only on request.
			$enforce_stock = (bool) apply_filters( 'dms_ecom_enforce_stock', false );
			if ( $enforce_stock && method_exists( $product, 'is_in_stock' ) && ! $product->is_in_stock() ) {
				return new WP_Error( 'out_of_stock', 'أحد منتجات السلة غير متوفر حالياً.', array( 'product_id' => $product_id ) );
			}
			if ( $enforce_stock && method_exists( $product, 'has_enough_stock' ) && ! $product->has_enough_stock( $quantity ) ) {
				return new WP_Error(
					'insufficient_stock',
					'الكمية المطلوبة غير متوفرة حالياً.',
					array(
						'product_id' => $product_id,
						'quantity'   => $quantity,
					)
				);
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
			$bucket       = self::price_bucket( $matrix, $context['group'] );
			$presentation = self::unit_presentation( $matrix, $context['group'] );
			$unit_price   = self::resolve_unit_price( $product, $bucket, $context['currency'], $unit_type, $presentation );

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
				$app = self::app_unit( $matrix, $context['group'], $context['currency'], $unit_type );
				if ( $app && self::prices_equal( $client_price, round( $app['price'], $decimals ), $decimals ) ) {
					$server_price                   = round( $app['price'], $decimals );
					$presentation['package_pieces'] = $app['pieces'];
				}
			}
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
			return array(
				'product_id'   => $product_id,
				'variation_id' => $variation_id,
				'product'      => $product,
				'quantity'     => $quantity,
				'attributes'   => $attributes,
				'unit_type'    => $unit_type,
				'unit_name'    => $unit_type === 'package' ? $presentation['package_name'] : $presentation['piece_name'],
				'unit_pieces'  => $unit_type === 'package' ? $presentation['package_pieces'] : $presentation['piece_pieces'],
				'unit_price'   => $server_price,
				'line_total'   => round( $server_price * $quantity, $decimals ),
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

		private static function price_bucket( $matrix, $group ) {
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
			// The catalogue shows the first row to a group that has none.
			foreach ( $matrix as $candidate ) {
				if ( is_array( $candidate ) ) {
					return $candidate;
				}
			}
			return array();
		}

		/**
		 * A package as the app derives it from the group's own price row. It differs
		 * from the catalogue only when the piece count differs between price rows.
		 */
		private static function app_unit( $matrix, $group, $currency, $unit_type ) {
			$own   = self::price_bucket( $matrix, $group );
			$piece = floatval( $own[ $currency . '_piece' ] ?? 0 );
			if ( $piece <= 0 || $unit_type !== 'package' ) {
				return null;
			}

			$pieces = absint( $matrix['default']['package_pieces_count'] ?? 0 );
			$pieces = $pieces > 0 ? $pieces : absint( $own['package_pieces_count'] ?? 0 );
			$price  = floatval( $own[ $currency . '_pack' ] ?? 0 );
			$price  = $price > 0 ? $price : floatval( $own[ $currency . '_package' ] ?? 0 );
			$price  = $price > 0 || $pieces <= 1 ? $price : $piece * $pieces;

			return $price > 0 && $pieces > 0 ? array( 'price' => $price, 'pieces' => $pieces ) : null;
		}

		private static function unit_presentation( $matrix, $group ) {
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

		private static function resolve_unit_price( $product, $bucket, $currency, $unit_type, $presentation ) {
			$currency    = self::normalize_currency( $currency );
			$piece_key   = $currency === 'usd' ? 'usd_piece' : 'syp_piece';
			$piece_price = floatval( $bucket[ $piece_key ] ?? 0 );
			if ( $piece_price <= 0 ) {
				$piece_price = floatval( $bucket['price'] ?? 0 );
			}
			if ( $piece_price <= 0 && method_exists( $product, 'get_price' ) ) {
				$piece_price = floatval( $product->get_price() );
			}
			if ( $piece_price <= 0 && method_exists( $product, 'get_regular_price' ) ) {
				$piece_price = floatval( $product->get_regular_price() );
			}
			if ( $unit_type === 'piece' ) {
				return $piece_price;
			}

			$package_keys = $currency === 'usd'
			? array( 'usd_pack', 'usd_package' )
			: array( 'syp_pack', 'syp_package' );
			foreach ( $package_keys as $key ) {
				$candidate = floatval( $bucket[ $key ] ?? 0 );
				if ( $candidate > 0 ) {
					return $candidate;
				}
			}
			$pieces = absint( $presentation['package_pieces'] ?? 0 );
			return $piece_price > 0 && $pieces > 0 ? $piece_price * $pieces : 0;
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
