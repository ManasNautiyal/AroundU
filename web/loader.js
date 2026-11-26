(function () {
  function removeLoader() {
    var loader = document.getElementById('loading');
    if (loader) {
      loader.style.transition = 'opacity 0.3s ease-out';
      loader.style.opacity = '0';
      setTimeout(function () {
        if (loader && loader.parentNode) loader.parentNode.removeChild(loader);
      }, 300);
    }
  }
  window.addEventListener('flutter-first-frame', removeLoader);
  var observer = new MutationObserver(function (mutations, obs) {
    if (document.querySelector('flutter-view, flt-glass-pane, flt-scene-host, canvas')) {
      removeLoader();
      obs.disconnect();
    }
  });
  observer.observe(document.body, { childList: true, subtree: true });
  setTimeout(removeLoader, 3000);
})();
