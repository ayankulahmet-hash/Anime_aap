abstract final class WebFullscreen {
  static bool get isFullscreen => false;

  static void enter() {}

  static void exit() {}

  static void Function() addChangeListener(
    void Function(bool isFullscreen) onChanged,
  ) =>
      () {};

  static void ensureVideoOverlayClickable() {}
}
