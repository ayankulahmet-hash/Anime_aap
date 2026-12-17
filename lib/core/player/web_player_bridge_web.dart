import 'dart:js_interop';

@JS('document')
external _DomDocument? get _document;

extension type _DomDocument(JSObject _) implements JSObject {
  external JSObject? get fullscreenElement;
  external _DomElement? get documentElement;
  external _DomVideoElement? querySelector(JSString selectors);
  external JSPromise<JSAny?>? exitFullscreen();
  external void addEventListener(JSString type, JSFunction listener);
  external void removeEventListener(JSString type, JSFunction listener);
}

extension type _DomElement(JSObject _) implements JSObject {
  external JSPromise<JSAny?>? requestFullscreen();
}

extension type _DomRemotePlayback(JSObject _) implements JSObject {
  external JSPromise<JSAny?>? prompt();
}

extension type _DomVideoElement(JSObject _) implements JSObject {
  external _DomRemotePlayback? get remote;
  external JSAny? get webkitShowPlaybackTargetPicker;
  external set muted(JSBoolean value);
  external JSBoolean get muted;
  external set volume(JSNumber value);
  external JSNumber get volume;
  @JS('webkitShowPlaybackTargetPicker')
  external void showWebkitPlaybackTargetPicker();
}

bool isWebFullscreenActive() {
  try {
    return _document?.fullscreenElement != null;
  } catch (_) {
    return false;
  }
}

Future<bool> enterWebFullscreen() async {
  try {
    final docElem = _document?.documentElement;
    if (docElem == null) return false;
    final promise = docElem.requestFullscreen();
    if (promise != null) {
      await promise.toDart;
    }
    return true;
  } catch (_) {
    return false;
  }
}

Future<void> exitWebFullscreen() async {
  try {
    final doc = _document;
    if (doc == null || doc.fullscreenElement == null) return;
    final promise = doc.exitFullscreen();
    if (promise != null) {
      await promise.toDart;
    }
  } catch (_) {}
}

void Function() listenWebFullscreenChange(
  void Function(bool isFullscreen) onChanged,
) {
  final doc = _document;
  if (doc == null) return () {};
  final JSFunction listener = ((JSAny? _) {
    onChanged(isWebFullscreenActive());
  }).toJS;
  try {
    doc.addEventListener('fullscreenchange'.toJS, listener);
  } catch (_) {
    return () {};
  }
  return () {
    try {
      doc.removeEventListener('fullscreenchange'.toJS, listener);
    } catch (_) {}
  };
}

Future<bool> triggerWebRemotePlaybackPrompt() async {
  try {
    final video = _document?.querySelector('video'.toJS);
    if (video == null) return false;

    final remote = video.remote;
    if (remote != null) {
      final promise = remote.prompt();
      if (promise != null) {
        await promise.toDart;
      }
      return true;
    }

    if (video.webkitShowPlaybackTargetPicker != null) {
      video.showWebkitPlaybackTargetPicker();
      return true;
    }
  } catch (_) {
    return false;
  }
  return false;
}

void unmuteActiveWebVideo() {
  try {
    final video = _document?.querySelector('video'.toJS);
    if (video == null) return;
    video.muted = false.toJS;
    video.volume = 1.0.toJS;
  } catch (_) {}
}

bool isActiveWebVideoMuted() {
  try {
    final video = _document?.querySelector('video'.toJS);
    if (video == null) return false;
    return video.muted.toDart || video.volume.toDartDouble <= 0.01;
  } catch (_) {
    return false;
  }
}
