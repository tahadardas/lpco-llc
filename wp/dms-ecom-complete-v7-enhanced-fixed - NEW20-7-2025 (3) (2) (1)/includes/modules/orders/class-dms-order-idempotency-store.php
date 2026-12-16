<?php
/**
 * Atomic, customer-scoped order idempotency reservations.
 */

if ( ! defined( 'ABSPATH' ) ) {
	exit;
}

if ( ! class_exists( 'DMS_Order_Idempotency_Store' ) ) {
	class DMS_Order_Idempotency_Store {
		const OPTION_PREFIX  = 'dms_order_idem_';
		const PROCESSING_TTL = 300;
		const STATUS_PROCESSING       = 'PROCESSING';
		const STATUS_ORDER_PERSISTED  = 'ORDER_PERSISTED';
		const STATUS_COMPLETED        = 'COMPLETED';
		const STATUS_FAILED_RETRYABLE = 'FAILED_RETRYABLE';
		const STATUS_FAILED_TERMINAL  = 'FAILED_TERMINAL';

		public static function fingerprint( $customer_id, $params ) {
			$order_meta = self::meta_lookup( $params['meta_data'] ?? array() );
			$payload = array(
				'customer_id'    => absint( $customer_id ),
				'currency'       => strtolower( trim( (string) ( $params['currency'] ?? '' ) ) ),
				'payment_method' => trim( (string) ( $params['payment_method'] ?? '' ) ),
				'line_items'     => self::canonical_line_items( $params['line_items'] ?? array() ),
				'billing'        => self::canonical_address( $params['billing'] ?? array() ),
				'shipping'       => self::canonical_address( $params['shipping'] ?? array() ),
				'customer_note'  => trim( (string) ( $params['customer_note'] ?? '' ) ),
				'order_meta'     => self::canonical_order_meta( $order_meta ),
			);
			$json    = function_exists( 'wp_json_encode' ) ? wp_json_encode( $payload ) : json_encode( $payload );
			return hash( 'sha256', (string) $json );
		}

		/**
		 * Fingerprint used before the business-complete V2 payload was introduced.
		 * It is retained only to recover matching in-flight/legacy requests safely.
		 */
		public static function legacy_fingerprint( $customer_id, $params ) {
			$payload = array(
				'customer_id'    => absint( $customer_id ),
				'currency'       => strtolower( trim( (string) ( $params['currency'] ?? '' ) ) ),
				'payment_method' => trim( (string) ( $params['payment_method'] ?? '' ) ),
				'line_items'     => self::legacy_canonical_line_items( $params['line_items'] ?? array() ),
			);
			$json = function_exists( 'wp_json_encode' ) ? wp_json_encode( $payload ) : json_encode( $payload );
			return hash( 'sha256', (string) $json );
		}

		public static function claim( $customer_id, $order_uuid, $fingerprint, $compatible_fingerprints = array() ) {
			$option_name = self::option_name( $customer_id, $order_uuid );
			$token       = function_exists( 'wp_generate_uuid4' ) ? wp_generate_uuid4() : uniqid( 'dms_', true );
			$now         = time();
			$record      = array(
				'status'           => self::STATUS_PROCESSING,
				'customer_id'      => absint( $customer_id ),
				'order_uuid'       => (string) $order_uuid,
				'fingerprint'      => (string) $fingerprint,
				'token'            => $token,
				'lease_owner'      => $token,
				'fencing_token'    => 1,
				'lease_expires_at' => $now + self::PROCESSING_TTL,
				'created_at'       => $now,
				'updated_at'       => $now,
			);

			if ( add_option( $option_name, $record, '', false ) ) {
				return self::claim_payload( $option_name, $record );
			}

			$existing = get_option( $option_name, array() );
			if ( ! is_array( $existing ) ) {
				return new WP_Error( 'idempotency_unavailable', 'تعذر حجز الطلب بشكل آمن.', array( 'status' => 503 ) );
			}
			$accepted_fingerprints = array_merge( array( (string) $fingerprint ), is_array( $compatible_fingerprints ) ? $compatible_fingerprints : array() );
			if ( ! self::matches_any_fingerprint( (string) ( $existing['fingerprint'] ?? '' ), $accepted_fingerprints ) ) {
				return new WP_Error(
					'idempotency_key_reused',
					'تم استخدام معرّف الطلب نفسه مع محتوى مختلف.',
					array( 'status' => 409 )
				);
			}
			$status = strtoupper( (string) ( $existing['status'] ?? '' ) );
			if ( $status === self::STATUS_COMPLETED && absint( $existing['order_id'] ?? 0 ) > 0 ) {
				return array(
					'state'    => 'completed',
					'order_id' => absint( $existing['order_id'] ),
					'record'   => $existing,
				);
			}
			if ( $status === self::STATUS_ORDER_PERSISTED && absint( $existing['order_id'] ?? 0 ) > 0 ) {
				$payload          = self::claim_payload( $option_name, $existing );
				$payload['state'] = 'order_persisted';
				$payload['order_id'] = absint( $existing['order_id'] );
				return $payload;
			}
			if ( $status === self::STATUS_FAILED_TERMINAL ) {
				return new WP_Error( 'idempotency_failed_terminal', 'تعذر إعادة محاولة هذا الطلب.', array( 'status' => 409 ) );
			}

			$lease_expires_at = absint( $existing['lease_expires_at'] ?? 0 );
			$updated_at       = absint( $existing['updated_at'] ?? $existing['created_at'] ?? 0 );
			$is_stale         = $lease_expires_at > 0
				? $lease_expires_at < $now
				: ( $updated_at > 0 && ( $now - $updated_at ) > self::PROCESSING_TTL );
			if ( $status === self::STATUS_FAILED_RETRYABLE || $is_stale ) {
				$replacement                     = $existing;
				$replacement['status']           = self::STATUS_PROCESSING;
				$replacement['fingerprint']      = (string) $fingerprint;
				$replacement['token']            = $token;
				$replacement['lease_owner']      = $token;
				$replacement['fencing_token']    = max( 0, absint( $existing['fencing_token'] ?? 0 ) ) + 1;
				$replacement['lease_expires_at'] = $now + self::PROCESSING_TTL;
				$replacement['updated_at']       = $now;
				unset( $replacement['order_id'], $replacement['failure_code'] );
				if ( self::compare_and_swap( $option_name, $existing, $replacement ) ) {
					return self::claim_payload( $option_name, $replacement );
				}
			}

			return new WP_Error(
				'order_request_in_progress',
				'طلب إنشاء الطلب قيد المعالجة حالياً. يرجى الانتظار ثم المحاولة مجدداً.',
				array(
					'status'      => 409,
					'retry_after' => 2,
				)
			);
		}

		public static function heartbeat( $claim ) {
			$result = self::transition_owned(
				$claim,
				function ( $record ) {
					$now                        = max( time(), absint( $record['updated_at'] ?? 0 ) + 1 );
					$record['lease_expires_at'] = $now + self::PROCESSING_TTL;
					$record['updated_at']       = $now;
					return $record;
				}
			);
			return $result;
		}

		public static function order_persisted( $claim, $order_id ) {
			$order_id = absint( $order_id );
			if ( $order_id <= 0 ) {
				return false;
			}
			$result = self::transition_owned(
				$claim,
				function ( $record ) use ( $order_id ) {
					$record['status']           = self::STATUS_ORDER_PERSISTED;
					$record['order_id']         = $order_id;
					$record['lease_expires_at'] = time() + self::PROCESSING_TTL;
					$record['updated_at']       = time();
					return $record;
				}
			);
			return $result;
		}

		public static function complete( $claim, $order_id ) {
			$order_id = absint( $order_id );
			if ( $order_id <= 0 ) {
				return false;
			}
			$result = self::transition_owned(
				$claim,
				function ( $record ) use ( $order_id ) {
					$record['status']           = self::STATUS_COMPLETED;
					$record['order_id']         = $order_id;
					$record['updated_at']       = time();
					$record['lease_expires_at'] = 0;
					unset( $record['token'], $record['lease_owner'] );
					return $record;
				}
			);
			return is_array( $result );
		}

		public static function release( $claim ) {
			$result = self::transition_owned(
				$claim,
				function ( $record ) {
					$record['status']           = self::STATUS_FAILED_RETRYABLE;
					$record['updated_at']       = time();
					$record['lease_expires_at'] = 0;
					return $record;
				}
			);
			return is_array( $result );
		}

		public static function fail_terminal( $claim, $failure_code = '' ) {
			$result = self::transition_owned(
				$claim,
				function ( $record ) use ( $failure_code ) {
					$record['status']           = self::STATUS_FAILED_TERMINAL;
					$record['failure_code']     = trim( (string) $failure_code );
					$record['updated_at']       = time();
					$record['lease_expires_at'] = 0;
					return $record;
				}
			);
			return is_array( $result );
		}

		private static function option_name( $customer_id, $order_uuid ) {
			return self::OPTION_PREFIX . hash( 'sha256', absint( $customer_id ) . '|' . (string) $order_uuid );
		}

		private static function claim_payload( $option_name, $record ) {
			return array(
				'state'         => 'claimed',
				'option_name'   => $option_name,
				'token'         => (string) ( $record['token'] ?? $record['lease_owner'] ?? '' ),
				'fencing_token' => absint( $record['fencing_token'] ?? 0 ),
				'record'        => $record,
			);
		}

		private static function transition_owned( $claim, $mutator ) {
			if ( ! is_array( $claim ) || empty( $claim['option_name'] ) || empty( $claim['token'] ) || ! is_callable( $mutator ) ) {
				return false;
			}
			$stored = get_option( $claim['option_name'], array() );
			if ( ! is_array( $stored ) ) {
				return false;
			}
			$status = strtoupper( (string) ( $stored['status'] ?? '' ) );
			if ( ! in_array( $status, array( self::STATUS_PROCESSING, self::STATUS_ORDER_PERSISTED ), true ) ) {
				return false;
			}
			$stored_token = (string) ( $stored['token'] ?? $stored['lease_owner'] ?? '' );
			if ( $stored_token === '' || ! hash_equals( $stored_token, (string) $claim['token'] ) ) {
				return false;
			}
			if ( absint( $stored['fencing_token'] ?? 0 ) !== absint( $claim['fencing_token'] ?? 0 ) ) {
				return false;
			}
			$lease_expires_at = absint( $stored['lease_expires_at'] ?? 0 );
			if ( $status === self::STATUS_PROCESSING && $lease_expires_at > 0 && $lease_expires_at < time() ) {
				return false;
			}
			$replacement = call_user_func( $mutator, $stored );
			if ( ! is_array( $replacement ) || ! self::compare_and_swap( $claim['option_name'], $stored, $replacement ) ) {
				return false;
			}
			return self::claim_payload( $claim['option_name'], $replacement );
		}

		private static function compare_and_swap( $option_name, $expected, $replacement ) {
			global $wpdb;
			if ( ! isset( $wpdb ) || ! isset( $wpdb->options ) ) {
				return false;
			}
			$expected_value    = function_exists( 'maybe_serialize' ) ? maybe_serialize( $expected ) : serialize( $expected );
			$replacement_value = function_exists( 'maybe_serialize' ) ? maybe_serialize( $replacement ) : serialize( $replacement );
			$updated           = $wpdb->query(
				$wpdb->prepare(
					"UPDATE {$wpdb->options} SET option_value = %s WHERE option_name = %s AND option_value = %s",
					$replacement_value,
					$option_name,
					$expected_value
				)
			);
			if ( $updated === 1 ) {
				wp_cache_delete( $option_name, 'options' );
				return true;
			}
			return false;
		}

		private static function canonical_line_items( $line_items ) {
			$canonical = array();
			if ( ! is_array( $line_items ) ) {
				return $canonical;
			}
			foreach ( $line_items as $item ) {
				if ( ! is_array( $item ) ) {
					$canonical[] = null;
					continue;
				}
				$meta       = self::meta_lookup( $item['meta_data'] ?? array() );
				$attributes = is_array( $item['attributes'] ?? null ) ? $item['attributes'] : array();
				ksort( $attributes );
				$canonical[] = array(
					'product_id'   => absint( $item['product_id'] ?? 0 ),
					'variation_id' => absint( $item['variation_id'] ?? ( $item['variationId'] ?? 0 ) ),
					'quantity'     => intval( $item['quantity'] ?? 0 ),
					'unit_type'    => strtolower( trim( (string) ( $item['unit_type'] ?? ( $item['dms_unit_type'] ?? ( $meta['unit_type'] ?? 'piece' ) ) ) ) ),
					'unit_price'   => self::canonical_number( $item['unit_price'] ?? ( $item['price'] ?? ( $item['calculated_unit_price'] ?? ( $item['dms_calculated_unit_price'] ?? ( $meta['unit_price'] ?? ( $meta['calculated_unit_price'] ?? null ) ) ) ) ) ),
					'attributes'   => array_map( 'strval', $attributes ),
				);
			}
			return $canonical;
		}

		private static function legacy_canonical_line_items( $line_items ) {
			$canonical = array();
			if ( ! is_array( $line_items ) ) {
				return $canonical;
			}
			foreach ( $line_items as $item ) {
				if ( ! is_array( $item ) ) {
					$canonical[] = null;
					continue;
				}
				$canonical[] = array(
					'product_id'   => absint( $item['product_id'] ?? 0 ),
					'variation_id' => absint( $item['variation_id'] ?? ( $item['variationId'] ?? 0 ) ),
					'quantity'     => intval( $item['quantity'] ?? 0 ),
					'unit_type'    => strtolower( trim( (string) ( $item['unit_type'] ?? ( $item['dms_unit_type'] ?? 'piece' ) ) ) ),
				);
			}
			return $canonical;
		}

		private static function canonical_address( $address ) {
			$address = is_array( $address ) ? $address : array();
			$result  = array();
			foreach ( array( 'first_name', 'last_name', 'company', 'phone', 'email', 'address_1', 'address_2', 'city', 'state', 'postcode', 'country' ) as $key ) {
				$result[ $key ] = trim( (string) ( $address[ $key ] ?? '' ) );
			}
			return $result;
		}

		private static function canonical_order_meta( $meta ) {
			$result = array();
			foreach ( array( 'dms_price_group', 'order_contact_name', 'order_phone', 'order_address', 'order_city', 'order_state', 'order_company' ) as $key ) {
				$result[ $key ] = trim( (string) ( $meta[ $key ] ?? '' ) );
			}
			return $result;
		}

		private static function meta_lookup( $meta_data ) {
			$lookup = array();
			if ( ! is_array( $meta_data ) ) {
				return $lookup;
			}
			foreach ( $meta_data as $key => $value ) {
				if ( is_array( $value ) && array_key_exists( 'key', $value ) ) {
					$lookup[ (string) $value['key'] ] = $value['value'] ?? '';
				} elseif ( is_string( $key ) ) {
					$lookup[ $key ] = $value;
				}
			}
			return $lookup;
		}

		private static function canonical_number( $value ) {
			if ( $value === null || $value === '' ) {
				return '';
			}
			if ( ! is_numeric( $value ) ) {
				return trim( (string) $value );
			}
			$normalized = rtrim( rtrim( number_format( (float) $value, 8, '.', '' ), '0' ), '.' );
			return $normalized === '-0' ? '0' : $normalized;
		}

		private static function matches_any_fingerprint( $stored, $candidates ) {
			if ( $stored === '' ) {
				return false;
			}
			foreach ( array_unique( array_map( 'strval', $candidates ) ) as $candidate ) {
				if ( $candidate !== '' && hash_equals( $stored, $candidate ) ) {
					return true;
				}
			}
			return false;
		}
	}
}
