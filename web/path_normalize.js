(function () {
  function normalizePath() {
    try {
      var path = window.location.pathname;
      if (path && path.indexOf('//') === 0) {
        var normalizedPath = path.replace(/^\/+/, '/');
        var normalizedUrl =
            normalizedPath + (window.location.search || '') + (window.location.hash || '');
        window.history.replaceState(window.history.state, '', normalizedUrl);
      }
    } catch (_) {}
  }

  // Defer until after user interaction to avoid "Session history item marked skippable"
  // and to avoid modifying history before the page is fully interactive.
  var hasInteracted = false;
  function onFirstInteraction() {
    if (!hasInteracted) {
      hasInteracted = true;
      normalizePath();
      // Clean up listeners
      document.removeEventListener('click', onFirstInteraction);
      document.removeEventListener('keydown', onFirstInteraction);
      document.removeEventListener('touchstart', onFirstInteraction);
    }
  }
  document.addEventListener('click', onFirstInteraction);
  document.addEventListener('keydown', onFirstInteraction);
  document.addEventListener('touchstart', onFirstInteraction);

  // Also run after a short delay as fallback (in case user doesn't interact quickly)
  // This ensures the path is normalized even for non-interactive sessions
  setTimeout(normalizePath, 5000);
})();
