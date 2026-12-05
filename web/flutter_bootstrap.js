{{flutter_js}}
{{flutter_build_config}}

// Garage TCG: sin service worker. El de Flutter (obsoleto) guardaba una copia
// de la web en el navegador y, tras publicar una versión nueva, algunos
// teléfonos (sobre todo iPhone con la web en la pantalla de inicio) seguían
// viendo la anterior. Se quitan los que hubiera y se carga siempre la última.
if ('serviceWorker' in navigator) {
  navigator.serviceWorker.getRegistrations()
    .then((regs) => regs.forEach((r) => r.unregister()))
    .catch(() => {});
}
_flutter.loader.load();
