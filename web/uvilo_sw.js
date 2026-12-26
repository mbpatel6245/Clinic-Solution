'use strict';

// Lets the clinic web app open without a connection.
//
// Same-origin app files are fetched from the network first, so an online
// visit always gets the latest release, and the copy is kept for offline
// use. Nothing from other origins is cached: Firebase sign-in and data
// traffic never pass through this cache, and Firestore keeps its own
// offline data in IndexedDB.

const CACHE = 'uvilo-app-shell-v3';
// Only the page itself falls back to the offline copy after this long.
// App code (main.dart.js is several MB) is never cut off by a timer: a slow
// connection must still get the new release, not last week's cached one.
const PAGE_TIMEOUT_MS = 4000;

// Files the app needs before it can draw anything. Fetched at install so the
// very first visit is enough to work offline later. The rest (renderer, fonts,
// Firebase code) differs per browser: the page names what it used, see
// 'message' below.
const SHELL = [
  './',
  'index.html',
  'flutter_bootstrap.js',
  'main.dart.js',
  'manifest.json',
  'marketing.css',
  'marketing.js',
  'razorpay_checkout.js',
  'favicon.png',
  'sqlite3.wasm',
  'drift_worker.dart.js',
  'assets/AssetManifest.bin.json',
  'assets/AssetManifest.bin',
  'assets/FontManifest.json',
  'assets/fonts/MaterialIcons-Regular.otf',
  'icons/Icon-192.png',
];

// The Firebase JavaScript SDK that FlutterFire loads on the web. Its URLs
// carry the SDK version and never change, so a cached copy is always right.
const FIREBASE_SDK = 'https://www.gstatic.com/firebasejs/';

// Fallback fonts the web renderer downloads to draw scripts that are not
// bundled yet, such as the language names on the login page. Font file
// URLs are versioned, so cached copies stay valid.
const FALLBACK_FONTS = 'https://fonts.gstatic.com/s/';

const IMMUTABLE_REMOTE = [FIREBASE_SDK, FALLBACK_FONTS];

// Always fetched live: it tells the app which release is current.
const NEVER_CACHE = ['version.json'];

self.addEventListener('install', (event) => {
  event.waitUntil(
    (async () => {
      const cache = await caches.open(CACHE);
      // A missing optional file must not block installing the rest.
      await Promise.allSettled(
        // 'no-cache' asks the server if the browser's copy is still current, so
        // files the page has just downloaded are not downloaded again.
        SHELL.map((path) => cache.add(new Request(path, { cache: 'no-cache' }))),
      );
      await self.skipWaiting();
    })(),
  );
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    (async () => {
      for (const key of await caches.keys()) {
        if (key.startsWith('uvilo-app-shell-') && key !== CACHE) {
          await caches.delete(key);
        }
      }
      await self.clients.claim();
    })(),
  );
});

function cacheable(request, url) {
  return (
    request.method === 'GET' &&
    url.origin === self.location.origin &&
    !NEVER_CACHE.some((name) => url.pathname.endsWith('/' + name)) &&
    !url.pathname.includes('/__/') &&
    // App installers are large one-off downloads; never keep them offline.
    !url.pathname.includes('/downloads/') &&
    // Browsers ask for video in parts (206), which a cache cannot store.
    !url.pathname.includes('/videos/')
  );
}

// flutter_bootstrap.js registers this worker only after the first page has
// opened, so that visit's downloads did not pass through here. It sends their
// addresses; the browser still has the files, so this costs next to nothing.
self.addEventListener('message', (event) => {
  const urls = event.data?.keepOffline;
  if (!Array.isArray(urls)) return;
  event.waitUntil(
    (async () => {
      const cache = await caches.open(CACHE);
      await Promise.allSettled(
        urls.map(async (address) => {
          const url = new URL(address);
          const immutable = IMMUTABLE_REMOTE.some((prefix) => url.href.startsWith(prefix));
          if (!immutable && !cacheable({ method: 'GET' }, url)) return;
          if (!(await cache.match(url.href))) await cache.add(new Request(url.href));
        }),
      );
    })(),
  );
});

async function networkFirst(event, fallbackToShell) {
  const request = event.request;
  const cache = await caches.open(CACHE);
  // Always finish the download and keep it, even when the page gave up
  // waiting, so the next visit has the latest release.
  const live = fetch(request).then(async (response) => {
    if (response.ok && response.type === 'basic') {
      await cache.put(request, response.clone());
    }
    return response;
  });
  event.waitUntil(live.catch(() => undefined));
  try {
    if (!fallbackToShell) return await live;
    const cachedPage = await cache.match(request, { ignoreSearch: true });
    // A page with no offline copy yet waits for the network, however slow.
    if (!cachedPage) return await live;
    return await Promise.race([
      live,
      new Promise((_, reject) =>
        setTimeout(() => reject(new Error('timeout')), PAGE_TIMEOUT_MS),
      ),
    ]);
  } catch (error) {
    const cached =
      (await cache.match(request, { ignoreSearch: true })) ||
      (fallbackToShell
        ? (await cache.match('index.html')) || (await cache.match('./'))
        : undefined);
    if (cached) return cached;
    throw error;
  }
}

async function cacheFirst(request) {
  const cache = await caches.open(CACHE);
  const cached = await cache.match(request);
  if (cached) return cached;
  const response = await fetch(request);
  if (response.ok && (response.type === 'cors' || response.type === 'basic')) {
    await cache.put(request, response.clone());
  }
  return response;
}

self.addEventListener('fetch', (event) => {
  const url = new URL(event.request.url);
  if (
    event.request.method === 'GET' &&
    IMMUTABLE_REMOTE.some((prefix) => url.href.startsWith(prefix))
  ) {
    event.respondWith(cacheFirst(event.request));
    return;
  }
  if (!cacheable(event.request, url)) return;
  // Deep links such as /login load the same single-page app offline.
  const isPage = event.request.mode === 'navigate';
  event.respondWith(networkFirst(event, isPage));
});
