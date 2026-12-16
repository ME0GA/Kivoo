{{flutter_js}}
{{flutter_build_config}}

(function () {
  var painted = false;
  window.addEventListener('flutter-first-frame', function () {
    painted = true;
    console.log('[kivoo] first frame painted');
  });

  // SPLASH FIX (2026-12-04): the old 12s watchdog removed #kivoo-intro when
  // no first frame had painted yet. On a 14-20s engine load that killed the
  // intro video mid-load and left a dead black screen — it directly
  // contradicted the overlay's own 20s timeout in web/index.html. Removed:
  // the overlay already guarantees its own removal (first frame, tap, or
  // 20s timeout), so nothing here needs to tear it down.

  var buildVersion = {{flutter_service_worker_version}};
  if (buildVersion && _flutter.buildConfig && _flutter.buildConfig.builds) {
    _flutter.buildConfig.builds.forEach(function (build) {
      build.mainJsPath = 'main.dart.js?v=' + buildVersion;
    });
  }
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
    var version = {{flutter_service_worker_version}};
    var url = version ? ('flutter_service_worker.js?v=' + version) : 'flutter_service_worker.js';
    navigator.serviceWorker.register(url).then(function () {
      console.log('[kivoo] service worker registered');
    }).catch(function (e) {
      console.warn('[kivoo] service worker registration failed (non-fatal)', e);
    });
  }
})();
