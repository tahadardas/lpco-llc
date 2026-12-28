(() => {
  const template = document.getElementById('lpco-service-link');
  if (!template) return;
  for (const row of document.querySelectorAll('header.ct-header [data-device], #header [data-device]')) {
    if (row.querySelector('.lpco-service-link')) continue;
    const account = row.querySelector('.ct-header-account, [data-id="account"], a[href*="wp-login.php"], a[href*="/my-account"]');
    const anchor = account || row.querySelector('[data-id="trigger"], [data-id="search"], [data-id="cart"]');
    if (!anchor) continue;
    const link = template.content.firstElementChild.cloneNode(true);
    anchor.before(link);
  }
})();
