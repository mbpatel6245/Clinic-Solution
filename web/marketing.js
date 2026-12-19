/* The public homepage is independent of Firebase; Flutter starts for app routes. */
(() => {
  const rootPath = new URL(document.baseURI).pathname;
  const isPublicPath = () => location.pathname === rootPath || location.pathname === `${rootPath}index.html`;
  const isAppRoute = () => location.hash.startsWith('#/') || !isPublicPath();
  let appStarted = false;
  function openExperience() {
    if (!isAppRoute()) {
      if (appStarted) location.reload();
      return;
    }
    if (appStarted) return;
    appStarted = true;
    document.documentElement.dataset.experience = 'app';
    document.getElementById('marketing').inert = true;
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
  const platform = /Android/i.test(ua) ? 'android'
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
