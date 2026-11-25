import 'dart:js_interop';

@JS('document')
external _JsDocument get _document;

@JS()
extension type _JsDocument(JSObject _) implements JSObject {
  external JSObject? get fullscreenElement;
  external _JsElement? get documentElement;
  external _JsElement? get head;
  external JSPromise<JSAny?> exitFullscreen();
  external void addEventListener(String type, JSFunction listener);
  external void removeEventListener(String type, JSFunction listener);
  external _JsElement? getElementById(String id);
  external _JsElement createElement(String tagName);
}

@JS()
extension type _JsElement(JSObject _) implements JSObject {
  external set id(String value);
  external set textContent(String value);
  external JSPromise<JSAny?> requestFullscreen();
  external void appendChild(_JsElement child);
}

abstract final class WebFullscreen {
  static bool get isFullscreen {
    try {
      return _document.fullscreenElement != null;
    } catch (_) {
      return false;
    }
  }

  static void enter() {
    try {
      _document.documentElement
          ?.requestFullscreen()
          .toDart
          .then((_) {}, onError: (_) {});
    } catch (_) {}
  }

  static void exit() {
    try {
      if (_document.fullscreenElement != null) {
        _document.exitFullscreen().toDart.then((_) {}, onError: (_) {});
      }
    } catch (_) {}
  }

  static void Function() addChangeListener(
    void Function(bool isFullscreen) onChanged,
  ) {
    try {
      final JSFunction jsListener = ((JSAny? _) {
        onChanged(isFullscreen);
      }).toJS;
      _document.addEventListener('fullscreenchange', jsListener);
      return () {
        try {
          _document.removeEventListener('fullscreenchange', jsListener);
        } catch (_) {}
      };
    } catch (_) {
      return () {};
    }
  }

  /// Ensures HTML5 `<video>` elements never intercept pointer clicks/hovers meant for Flutter controls.
  static void ensureVideoOverlayClickable() {
    try {
      const String styleId = 'arigato-video-pointer-fix';
      if (_document.getElementById(styleId) != null) return;
      final head = _document.head;
      if (head == null) return;
      final style = _document.createElement('style');
      style.id = styleId;
      style.textContent = 'video { pointer-events: none !important; }';
      head.appendChild(style);
    } catch (_) {}
  }
}
