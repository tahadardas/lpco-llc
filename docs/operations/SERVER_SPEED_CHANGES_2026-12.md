# Speed changes applied to the live site (December 2026)

Read this before deploying any plugin version: a deploy that does not contain the change in
`includes/api/security-helpers.php` removes it.

## In this branch

- **Shared product-list cache** (`includes/api/security-helpers.php`): accounts with the same requested price
  group and currency, account group, account currency, account status and roles share one cache entry for
  `products` and `products_plus`, for 1 hour (guest `products_plus` pages too). Every catalogue change still
  invalidates them at once; a change that bypasses the plugin's hooks (direct SQL) can take up to an hour to show. Shop managers keep their own. A full 18-page catalogue
  download takes about 4.5 s when the pages are already stored, against about 8 s when they are not.
- **`wp/mu-plugins/lpco-thumbnails.php`**: every 10 minutes creates the missing 768 px size of published
  product images. The product import tool switches image sizes off, so imported products arrived without it
  and the app downloaded originals. Install in `wp-content/mu-plugins/`.
  It also keeps existing sizes when an image record is rewritten: with sizes switched off, opening a product
  page made WooCommerce save the record without any, the job redid it and flushed the catalogue cache every
  10 minutes.
- **`wp/mu-plugins/lpco-catalog-warmer.php`**: every minute makes sure the app's full catalogue (the field
  app's request form, without `include_gallery`) is stored for guests and the four largest classes of
  confirmed customers. Install in `wp-content/mu-plugins/`; delete the file to disable.

- **`includes/api-endpoints.php`** (published 2026-12-29): the registration and job application limit
  now counts by the address nginx reports, not by headers the visitor sends.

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
