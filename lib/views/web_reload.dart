import 'dart:js_interop';

@JS('paladinReloadApp')
external void _paladinReloadApp();

@JS('paladinUpdateAndReloadApp')
external JSPromise<JSAny?>? _paladinUpdateAndReloadApp();

void reloadApp() {
  try {
    _paladinReloadApp();
  } catch (_) {}
}

void updateAndReloadApp() {
  try {
    final promise = _paladinUpdateAndReloadApp();
    if (promise == null) {
      reloadApp();
    }
  } catch (_) {
    reloadApp();
  }
}
