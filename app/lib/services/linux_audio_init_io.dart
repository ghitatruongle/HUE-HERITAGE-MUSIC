import 'dart:io';

import 'package:just_audio_media_kit/just_audio_media_kit.dart';

void initLinuxAudioIfNeeded() {
  if (Platform.isLinux) {
    JustAudioMediaKit.ensureInitialized(
      linux: true,
      windows: false,
      macOS: false,
      iOS: false,
      android: false,
    );
  }
}
