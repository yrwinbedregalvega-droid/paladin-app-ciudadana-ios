import 'dart:js_interop';

@JS('paladinReloadApp')
external void _paladinReloadApp();

void reloadApp() {
  try {
    _paladinReloadApp();
  } catch (_) {}
}
