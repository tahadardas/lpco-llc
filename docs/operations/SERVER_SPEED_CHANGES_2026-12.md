# Speed changes applied to the live site (December 2026)

Read this before deploying any plugin version: a deploy that does not contain the change in
`includes/api/security-helpers.php` removes it.

## In this branch

- **Shared product-list cache** (`includes/api/security-helpers.php`): accounts with the same requested price
  group and currency, account group, account currency, account status and roles share one cache entry for
  `products` and `products_plus`, for 10 minutes. Shop managers keep their own. A full 18-page catalogue
  download went from about 20 s to about 5 s for every account after the first one of its class.
- **`wp/mu-plugins/lpco-thumbnails.php`**: every 10 minutes creates the missing 768 px size of published
  product images. The product import tool switches image sizes off, so imported products arrived without it
  and the app downloaded originals. Install in `wp-content/mu-plugins/`.

## Only on the server (not files in this repository)

- Code snippet "صفحة كاملة": the web search results page shows 24 products per page instead of all of them.
  `$query->set('posts_per_page', $query->is_main_query() ? 24 : -1);`
- Code snippet "ترتيب تصنيفات": guard `$a->term_id` / `$b->term_id` with `is_wp_error()` to stop a warning
  that filled the PHP log.
- Redis object cache enabled (`redis-cache` plugin). Disable with `wp redis disable`.
- Nine large home page PNG images recompressed with `pngquant`.

## Not done

- Plugin 7.1.x is **not** ready for this site: `POST /dms/v1/orders` rejects every order with
  `product_not_purchasable`, because the products have no WooCommerce `_price` and the pricing service
  requires `is_purchasable()`.
- The shared cache is written for the current cache key. Main and the 7.1.x line build the key differently
  and need their own version of it.
