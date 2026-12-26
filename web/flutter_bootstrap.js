{{flutter_js}}
{{flutter_build_config}}

// Usage counts are for the phone apps only: do not load Google Analytics here.
window.flutterfire_ignore_scripts = ['analytics'];

const loading = document.getElementById('loading');

// Keeps an offline copy of the app. It downloads several MB, so it waits until
// the first page is on screen: started earlier, it takes the connection away
// from the page the person is waiting for.
async function keepOfflineCopy() {
  if (!('serviceWorker' in navigator) || !window.isSecureContext) return;
  try {
    await navigator.serviceWorker.register('uvilo_sw.js');
    const { active } = await navigator.serviceWorker.ready;
    const sendFiles = () => active.postMessage({
      keepOffline: performance.getEntriesByType('resource').map((entry) => entry.name),
    });
    sendFiles();
    // Again for the fonts, which load after the first page.
    setTimeout(sendFiles, 15000);
  } catch (error) {
    console.warn('Offline support unavailable:', error);
  }
}

// One loading picture from the tap on a link until the first page is ready.
// The app reports each page through uviloSetPageMeta (marketing.js). If none
// comes, the app's own screen shows after a while, with its Retry button.
const FIRST_PAGE_WAIT_MS = 6000;
let opened = false;
function showApp() {
  if (opened) return;
  opened = true;
  // Two frames: the page has been drawn by then.
  requestAnimationFrame(() => requestAnimationFrame(() => {
    loading?.remove();
    document.getElementById('legal-text')?.remove();
  }));
  setTimeout(keepOfflineCopy, 1000);
}

const setPageMeta = window.uviloSetPageMeta;
window.uviloSetPageMeta = (meta) => {
  showApp();
  return setPageMeta?.(meta);
};

_flutter.loader.load({
  // The app's own copy of the renderer: no third-party CDN, works offline.
  config: { canvasKitBaseUrl: 'canvaskit/' },
  onEntrypointLoaded: async function (engineInitializer) {
    const appRunner = await engineInitializer.initializeEngine();
    await appRunner.runApp();
    setTimeout(showApp, FIRST_PAGE_WAIT_MS);
  },
});
