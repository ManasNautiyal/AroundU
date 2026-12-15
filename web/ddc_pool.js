// AroundU: cap the Dart Development Compiler (DDC) module-loader pool.
//
// `flutter run -d chrome` (debug mode) loads one .lib.js file per Dart
// library (2739 for this app) through ddc_module_loader.js, which
// hard-codes a request pool of 1000 parallel <script> loads. On
// Windows/Chrome that overflows the browser's socket/request pool and
// floods the console with "net::ERR_INSUFFICIENT_RESOURCES" errors
// during startup (the loader retries each script, so the app eventually
// starts, but the console is unusable).
//
// ddc_module_loader.js first assigns `window.$dartLoader` and then
// assigns `LoadConfiguration` on it. Intercepting both assignments lets
// us wrap the LoadConfiguration constructor and lower the pool size.
// This script is a classic script in <head>, so it runs before
// flutter_bootstrap.js can load the DDC loader. Release/profile builds
// don't use DDC (`$dartLoader` is never assigned), so this is a no-op
// there.
(function () {
  var MAX_REQUEST_POOL_SIZE = 64;

  function patchLoadConfiguration(loader) {
    if (!loader || loader.__arounduDdcPoolTrap) return;
    try {
      loader.__arounduDdcPoolTrap = true;
    } catch (e) {
      return;
    }
    var loadConfiguration;
    try {
      Object.defineProperty(loader, 'LoadConfiguration', {
        configurable: true,
        enumerable: true,
        get: function () {
          return loadConfiguration;
        },
        set: function (ctor) {
          var wrapped = class extends ctor {
            constructor() {
              super();
              this.maxRequestPoolSize = MAX_REQUEST_POOL_SIZE;
            }
          };
          loadConfiguration = wrapped;
          try {
            Object.defineProperty(loader, 'LoadConfiguration', {
              configurable: true,
              enumerable: true,
              writable: true,
              value: wrapped,
            });
          } catch (e) {}
        },
      });
    } catch (e) {}
  }

  var dartLoader;
  try {
    Object.defineProperty(window, '$dartLoader', {
      configurable: true,
      enumerable: true,
      get: function () {
        return dartLoader;
      },
      set: function (value) {
        dartLoader = value;
        patchLoadConfiguration(value);
      },
    });
  } catch (e) {}
})();
