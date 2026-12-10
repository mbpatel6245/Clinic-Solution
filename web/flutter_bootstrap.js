{{flutter_js}}
{{flutter_build_config}}

const loading = document.getElementById('loading');

// Keep the app's own copy of the renderer so it loads offline and without a
// third-party CDN, and register the offline shell.
if ('serviceWorker' in navigator && window.isSecureContext) {
  navigator.serviceWorker.register('uvilo_sw.js').catch((error) => {
    console.warn('Offline support unavailable:', error);
  });
}

_flutter.loader.load({
  config: { canvasKitBaseUrl: 'canvaskit/' },
  onEntrypointLoaded: async function (engineInitializer) {
    const message = loading?.querySelector('span');
    if (message) message.textContent = 'Starting orByteza Clinic Solution…';

    const appRunner = await engineInitializer.initializeEngine();
    await appRunner.runApp();
    loading?.remove();
  },
});
