import 'dart:js_interop';

@JS('window.localStorage')
external _WebStorage? get _localStorage;

extension type _WebStorage(JSObject _) implements JSObject {
  external JSString? getItem(JSString key);
  external void setItem(JSString key, JSString value);
  external void removeItem(JSString key);
}

String? readWebLocalStorage(String key) {
  try {
    return _localStorage?.getItem(key.toJS)?.toDart;
  } catch (_) {
    return null;
  }
}

bool writeWebLocalStorage(String key, String value) {
  try {
    final storage = _localStorage;
    if (storage == null) return false;
    storage.setItem(key.toJS, value.toJS);
    return true;
  } catch (_) {
    return false;
  }
}

void removeWebLocalStorage(String key) {
  try {
    _localStorage?.removeItem(key.toJS);
  } catch (_) {}
}
