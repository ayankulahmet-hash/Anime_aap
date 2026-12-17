bool isWebFullscreenActive() => false;

Future<bool> enterWebFullscreen() async => false;

Future<void> exitWebFullscreen() async {}

void Function() listenWebFullscreenChange(
  void Function(bool isFullscreen) onChanged,
) {
  return () {};
}

Future<bool> triggerWebRemotePlaybackPrompt() async => false;

void unmuteActiveWebVideo() {}

bool isActiveWebVideoMuted() => false;
