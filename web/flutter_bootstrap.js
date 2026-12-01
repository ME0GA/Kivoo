{{flutter_js}}
{{flutter_build_config}}

(function () {
  var painted = false;
  window.addEventListener('flutter-first-frame', function () {
    painted = true;
    console.log('[kivoo] first frame painted');
  });

  setTimeout(function () {
    if (painted) return;
    console.warn('[kivoo] watchdog: no first frame after 12s, releasing intro cover');
    var cover = document.getElementById('kivoo-intro');
    if (cover) cover.remove();
  }, 12000);

  _flutter.loader.load({
    onEntrypointLoaded: function (engineInitializer) {
      engineInitializer.initializeEngine().then(function (appRunner) {
        return appRunner.runApp();
      }).then(function () {
        registerServiceWorker();
      }).catch(function (e) {
        console.error('[kivoo] engine init failed', e);
      });
    }
  });

  function registerServiceWorker() {
    if (!('serviceWorker' in navigator)) return;
    var version = '{{flutter_service_worker_version}}';
    var url = version ? ('flutter_service_worker.js?v=' + version) : 'flutter_service_worker.js';
    navigator.serviceWorker.register(url).then(function () {
      console.log('[kivoo] service worker registered');
    }).catch(function (e) {
      console.warn('[kivoo] service worker registration failed (non-fatal)', e);
    });
  }
})();
