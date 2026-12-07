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
  });

  Future<MusicTask> getTask(String id);

  Future<MusicTask> cancelTask(String id);

  Stream<MusicTask> watchTask(String id);
}
