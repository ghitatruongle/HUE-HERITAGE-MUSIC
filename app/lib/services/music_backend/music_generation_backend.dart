import 'dart:typed_data';

import '../../models/music_task.dart';

enum MusicBackendKind { remoteServer, localOnDevice }

class MusicBackendCapabilities {
  final MusicBackendKind kind;
  final bool available;
  final bool supportsCover;
  final bool supportsLocalFiles;
  final String label;

  const MusicBackendCapabilities({
    required this.kind,
    required this.available,
    required this.supportsCover,
    required this.supportsLocalFiles,
    required this.label,
  });
}

abstract class MusicGenerationBackend {
  MusicBackendCapabilities capabilities();

  Future<List<LoraAdapter>> listAdapters();

  Future<MusicTask> singOriginal({
    required String heritageId,
    String vocal = 'Nữ',
    String tempo = 'Vừa',
    String lora = '',
    double strength = 0.8,
    int duration = 60,
    int seed = 0,
    String styleMode = 'hue',
    String vocalLanguage = 'vi',
    int? bpm,
    String keyscale = '',
    String timesignature = '',
  });

  Future<MusicTask> singNewLyrics({
    required String heritageId,
    required String newLyrics,
    String vocal = 'Nữ',
    String tempo = 'Vừa',
    String mood = 'Trữ tình',
    String lora = '',
    double strength = 0.8,
    int duration = 60,
    int seed = 0,
    String styleMode = 'hue',
    String vocalLanguage = 'vi',
    int? bpm,
    String keyscale = '',
    String timesignature = '',
  });

  Future<MusicTask> coverHeritage({
    required String heritageId,
    required String style,
    String lyrics = '',
    String vocal = 'Nữ',
    String tempo = 'Vừa',
    String mood = 'Trữ tình',
    String lora = '',
    double strength = 0.8,
    int duration = 60,
    int seed = 0,
    String styleMode = 'hue',
    String vocalLanguage = 'vi',
    int? bpm,
    String keyscale = '',
    String timesignature = '',
  });

  Future<MusicTask> coverAudio({
    String? filePath,
    Uint8List? bytes,
    String fileName = 'cover_source.wav',
    String heritageId = '',
    required String style,
    String lyrics = '',
    String vocal = 'Nữ',
    String tempo = 'Vừa',
    String mood = 'Trữ tình',
    String lora = '',
    double strength = 0.8,
    int duration = 60,
    int seed = 0,
    String styleMode = 'hue',
    String vocalLanguage = 'vi',
    int? bpm,
    String keyscale = '',
    String timesignature = '',
  });

  Future<MusicTask> getTask(String id);

  Future<MusicTask> cancelTask(String id);

  Stream<MusicTask> watchTask(String id);
}
