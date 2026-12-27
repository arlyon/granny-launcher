{{flutter_js}}
{{flutter_build_config}}

_flutter.loader.load({
  onEntrypointLoaded: async initializer => {
    const runner = await initializer.initializeEngine({
      hostElement: document.querySelector('#preview'),
      canvasKitBaseUrl: 'canvaskit/',
    });
    await runner.runApp();
  },
});
