{{flutter_js}}
{{flutter_build_config}}

// No service worker (no serviceWorkerSettings): the site is always the
// newest build, never a stale cached one (docs/WEB.md). The loading
// screen in index.html goes once the app has drawn.
_flutter.loader.load({
  onEntrypointLoaded: async function (engineInitializer) {
    const appRunner = await engineInitializer.initializeEngine();
    await appRunner.runApp();
    const loading = document.getElementById('loading');
    if (loading) loading.remove();
  },
});
