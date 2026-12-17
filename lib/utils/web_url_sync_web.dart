import 'dart:js_interop';

@JS('window.history')
external _WebHistory? get _history;

@JS('window.location')
external _WebLocation? get _location;

extension type _WebHistory(JSObject _) implements JSObject {
  external void replaceState(JSAny? data, JSString title, JSString url);
}

extension type _WebLocation(JSObject _) implements JSObject {
  external JSString get pathname;
  external JSString get search;
  external JSString get hash;
  external JSString get origin;
}

void replaceBrowserUrl(String path) {
  try {
    final clean = path.startsWith('/') ? path : '/$path';
    _history?.replaceState(null, ''.toJS, clean.toJS);
  } catch (_) {}
}

String readBrowserPathAndQuery() {
  try {
    final loc = _location;
    if (loc == null) return '/';
    final pathname = loc.pathname.toDart;
    final search = loc.search.toDart;
    final hash = loc.hash.toDart;
    if (hash.startsWith('#/')) {
      return hash.substring(1);
    }
    return '$pathname$search';
  } catch (_) {
    return '/';
  }
}

String readBrowserOrigin() {
  try {
    final origin = _location?.origin.toDart ?? '';
    if (origin.isNotEmpty && origin != 'null') return origin;
  } catch (_) {}
  return 'https://arigato-anime.onrender.com';
}
