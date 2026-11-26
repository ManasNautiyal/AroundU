(function () {
  try {
    var path = window.location.pathname;
    if (path && path.indexOf('//') === 0) {
      var normalizedPath = path.replace(/^\/+/, '/');
      var normalizedUrl =
          normalizedPath + (window.location.search || '') + (window.location.hash || '');
      window.history.replaceState(window.history.state, '', normalizedUrl);
    }
  } catch (_) {}
})();
