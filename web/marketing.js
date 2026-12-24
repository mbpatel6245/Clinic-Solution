/* The public homepage is independent of Firebase; Flutter starts for app routes. */
(() => {
  const rootPath = new URL(document.baseURI).pathname;
  const isPublicPath = () => location.pathname === rootPath || location.pathname === `${rootPath}index.html`;
  // Links in account emails (verify, reset password) carry ?mode=...&oobCode=...
  const isEmailLink = () => {
    const query = new URLSearchParams(location.search);
    return query.has('mode') && query.has('oobCode');
  };
  const isAppRoute = () => location.hash.startsWith('#/') || isEmailLink() || !isPublicPath();
  let appStarted = false;
  function openExperience() {
    if (!isAppRoute()) {
      if (appStarted) location.reload();
      return;
    }
    if (appStarted) return;
    appStarted = true;
    document.documentElement.dataset.experience = 'app';
    // App-only pages (app.html, privacy.html, ...) ship without the homepage.
    const marketing = document.getElementById('marketing');
    if (marketing) marketing.inert = true;
    document.getElementById('loading').hidden = false;
    const bootstrap = document.createElement('script');
    bootstrap.src = new URL('flutter_bootstrap.js', document.baseURI).href;
    bootstrap.addEventListener('error', () => { document.getElementById('load-error').hidden = false; });
    document.body.append(bootstrap);
  }
  window.addEventListener('hashchange', () => {
    // Give Flutter a fresh document when entering the app so its initial URL
    // is the selected route, rather than the earlier public homepage URL.
    if (!appStarted && isAppRoute()) location.reload();
    else openExperience();
  });
  openExperience();
})();

/* App download cards. The publish-apps workflow uploads the installers and
   downloads/manifest.json next to the website; until a platform is listed
   there its card says "Coming soon". */
(() => {
  const grid = document.querySelector('.app-grid');
  if (!grid || document.documentElement.dataset.experience === 'app') return;
  const cards = new Map([...grid.querySelectorAll('[data-platform]')].map((card) => [card.dataset.platform, card]));

  // Mark the card for the visitor's own device.
  const ua = navigator.userAgent;
  const touchMac = /Macintosh/.test(ua) && navigator.maxTouchPoints > 1;
  const platform = /Windows/.test(ua) ? 'windows'
    : /Android/i.test(ua) ? 'android'
    : /iPhone|iPad|iPod/.test(ua) || touchMac ? 'ios'
    : /Macintosh|Mac OS X/.test(ua) ? 'macos'
    : /Linux|X11|CrOS/.test(ua) ? 'linux' : '';
  const current = cards.get(platform);
  if (current) {
    current.classList.add('current');
    current.querySelector('h3').insertAdjacentHTML('beforeend', ' <span class="status">Your device</span>');
  }

  const safeUrl = (value) => {
    try {
      const url = new URL(value, new URL('downloads/', document.baseURI));
      return url.protocol === 'https:' || url.origin === location.origin ? url.href : '';
    } catch { return ''; }
  };
  const sizeText = (bytes) => (bytes > 0 ? `${(bytes / 1048576).toFixed(bytes < 10485760 ? 1 : 0)} MB` : '');

  fetch(new URL('downloads/manifest.json', document.baseURI), { cache: 'no-cache' })
    .then((response) => (response.ok ? response.json() : null))
    .then((manifest) => {
      const platforms = manifest && typeof manifest.platforms === 'object' ? manifest.platforms : {};
      for (const [id, card] of cards) {
        const entry = platforms[id];
        const href = entry && typeof entry.url === 'string' ? safeUrl(entry.url) : '';
        if (!href) continue;
        const link = card.querySelector('[data-app-link]');
        link.href = href;
        link.removeAttribute('aria-disabled');
        link.classList.toggle('secondary', id !== platform);
        if (entry.file) link.setAttribute('download', '');
        link.querySelector('span').textContent = entry.label || 'Download';
        const version = entry.version || manifest.version;
        card.querySelector('[data-app-status]').textContent = version ? `Version ${version}` : 'Available';
        const meta = [entry.note, sizeText(entry.size)].filter(Boolean).join(' · ');
        if (meta) card.querySelector('[data-app-meta]').textContent = meta;
      }
    })
    .catch(() => { /* No manifest yet: every card stays "Coming soon". */ });
})();

/* Page metadata for app screens. The Flutter app calls this as each page is
   shown (lib/core/platform/page_meta_web.dart), so search engines and the
   browser tab see that page's own title, description and canonical address. */
window.uviloSetPageMeta = (meta) => {
  if (!meta || typeof meta.title !== 'string') return;
  const head = document.head;
  const setMeta = (attr, key, value) => {
    let tag = head.querySelector(`meta[${attr}="${key}"]`);
    if (value == null) return;
    if (!tag) {
      tag = document.createElement('meta');
      tag.setAttribute(attr, key);
      head.append(tag);
    }
    tag.setAttribute('content', value);
  };
  const setLink = (selector, attrs, href) => {
    const tag = head.querySelector(selector);
    if (!href) { tag?.remove(); return; }
    const link = tag || Object.assign(document.createElement('link'), attrs);
    link.href = href;
    if (!tag) head.append(link);
  };

  document.title = meta.title;
  setMeta('property', 'og:title', meta.title);
  setMeta('name', 'twitter:title', meta.title);
  if (typeof meta.description === 'string' && meta.description) {
    setMeta('name', 'description', meta.description);
    setMeta('property', 'og:description', meta.description);
    setMeta('name', 'twitter:description', meta.description);
  }
  setMeta('name', 'robots', meta.indexable
    ? 'index, follow, max-image-preview:large, max-snippet:-1'
    : 'noindex, follow');

  const url = meta.indexable && typeof meta.canonicalPath === 'string' && meta.canonicalPath.startsWith('/')
    ? new URL(meta.canonicalPath, location.origin).href
    : '';
  setLink('link[rel="canonical"]', { rel: 'canonical' }, url);
  setLink('link[rel="alternate"][hreflang="en-IN"]', { rel: 'alternate', hreflang: 'en-IN' }, url);
  setLink('link[rel="alternate"][hreflang="x-default"]', { rel: 'alternate', hreflang: 'x-default' }, url);
  const ogUrl = head.querySelector('meta[property="og:url"]');
  if (url) setMeta('property', 'og:url', url); else ogUrl?.remove();

  let data = document.getElementById('uvilo-page-data');
  if (typeof meta.structuredData === 'string' && meta.structuredData) {
    if (!data) {
      data = Object.assign(document.createElement('script'), { type: 'application/ld+json', id: 'uvilo-page-data' });
      head.append(data);
    }
    data.textContent = meta.structuredData;
  } else {
    data?.remove();
  }
};
