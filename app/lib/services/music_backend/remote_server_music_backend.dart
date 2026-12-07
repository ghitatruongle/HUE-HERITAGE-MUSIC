import 'package:dio/dio.dart';

import '../../api/endpoints/music_api.dart';
import '../../models/music_task.dart';
import 'music_generation_backend.dart';

class RemoteServerMusicBackend implements MusicGenerationBackend {
  final MusicApi _api;
  final bool _serverConfigured;

  RemoteServerMusicBackend(this._api, {bool serverConfigured = true})
      : _serverConfigured = serverConfigured;

  factory RemoteServerMusicBackend.fromDio(Dio dio, {bool serverConfigured = true}) {
    return RemoteServerMusicBackend(MusicApi(dio), serverConfigured: serverConfigured);
  }

  @override
  MusicBackendCapabilities capabilities() {
    return MusicBackendCapabilities(
      kind: MusicBackendKind.remoteServer,
      available: _serverConfigured,
      supportsCover: true,
      supportsLocalFiles: false,
      label: 'remote-server',
    );
  }

  @override
  Future<List<LoraAdapter>> listAdapters() => _api.models();

  @override
  Future<MusicTask> singOriginal({
    required String heritageId,
    String vocal = 'Nữ',
    String tempo = 'Vừa',
    String lora = '',
    double strength = 0.8,
    int duration = 60,
    int seed = 0,
  }) =>
      _api.singOriginal(
        heritageId: heritageId,
        vocal: vocal,
        tempo: tempo,
        lora: lora,
        strength: strength,
        duration: duration,
        seed: seed,
      );

  @override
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
  }) =>
      _api.singNewLyrics(
        heritageId: heritageId,
        newLyrics: newLyrics,
        vocal: vocal,
        tempo: tempo,
        mood: mood,
        lora: lora,
        strength: strength,
        duration: duration,
        seed: seed,
      );

  @override
  Future<MusicTask> getTask(String id) => _api.task(id);

  @override
  Future<MusicTask> cancelTask(String id) => _api.cancelTask(id);

  @override
  Stream<MusicTask> watchTask(String id) => _api.taskEvents(id);
}
