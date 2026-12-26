// API only: register an empty hidden page, so the dashboard shows no tab and no load error.
(function () {
  var plugins = window.__HERMES_PLUGINS__
  if (plugins && typeof plugins.register === 'function') {
    plugins.register('huddle', function HuddlePlaceholder() {
      return null
    })
  }
})()
