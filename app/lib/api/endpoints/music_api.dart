import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../api/api_client.dart';

import '../../models/heritage_item.dart';
import '../../models/music_task.dart';

class MusicApi {
  final Dio dio;

  MusicApi(this.dio);

  Future<List<LoraAdapter>> models() async {
    final res = await dio.get('/api/music/models');
    final data = res.data;
    if (data is! Map) return [];
    final raw = data['adapters'];
    final list = <LoraAdapter>[];
    if (raw is List) {
      for (final e in raw) {
        if (e is Map) {
          list.add(LoraAdapter.fromJson(Map<String, dynamic>.from(e)));
        }
      }
    }
    return list;
  }

  Future<List<HeritageItem>> getHeritageTunes() async {
    final res = await dio.get('/api/music/heritage-tunes');
    final raw = res.data;
    final list = <HeritageItem>[];
    if (raw is List) {
      for (final e in raw) {
        if (e is Map) {
          list.add(HeritageItem.fromJson(Map<String, dynamic>.from(e)));
        }
      }
    }
    return list;
  }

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
  }) async {
    final res = await dio.post('/api/music/sing-original', queryParameters: {
      'heritage_id': heritageId,
      'vocal': vocal,
      'tempo': tempo,
      'lora': lora,
      'strength': strength,
      'duration': duration,
      'seed': seed,
      'style_mode': styleMode,
      'vocal_language': vocalLanguage,
      if (bpm != null && bpm > 0) 'bpm': bpm,
      if (keyscale.trim().isNotEmpty) 'keyscale': keyscale.trim(),
      if (timesignature.trim().isNotEmpty) 'timesignature': timesignature.trim(),
    }, options: ApiClient.dspOptions);
    final data = res.data;
    if (data is Map) {
      return MusicTask.fromJson(Map<String, dynamic>.from(data));
    }
    return MusicTask(id: '', kind: 'sing_original', status: 'error', reason: 'invalid response');
  }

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
  }) async {
    final res = await dio.post(
      '/api/music/sing-new-lyrics',
      queryParameters: {
        'heritage_id': heritageId,
        'vocal': vocal,
        'tempo': tempo,
        'mood': mood,
        'lora': lora,
        'strength': strength,
        'duration': duration,
        'seed': seed,
        'style_mode': styleMode,
        'vocal_language': vocalLanguage,
        if (bpm != null && bpm > 0) 'bpm': bpm,
        if (keyscale.trim().isNotEmpty) 'keyscale': keyscale.trim(),
        if (timesignature.trim().isNotEmpty) 'timesignature': timesignature.trim(),
      },
      data: {'new_lyrics': newLyrics},
      options: ApiClient.dspOptions,
    );
    final data = res.data;
    if (data is Map) {
      return MusicTask.fromJson(Map<String, dynamic>.from(data));
    }
    return MusicTask(id: '', kind: 'sing_new_lyrics', status: 'error', reason: 'invalid response');
  }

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
  }) async {
    final res = await dio.post(
      '/api/music/cover',
      queryParameters: {
        'heritage_id': heritageId,
        'style': style,
        if (lyrics.trim().isNotEmpty) 'lyrics': lyrics.trim(),
        'vocal': vocal,
        'tempo': tempo,
        'mood': mood,
        'lora': lora,
        'strength': strength,
        'duration': duration,
        'seed': seed,
        'style_mode': styleMode,
        'vocal_language': vocalLanguage,
        if (bpm != null && bpm > 0) 'bpm': bpm,
        if (keyscale.trim().isNotEmpty) 'keyscale': keyscale.trim(),
        if (timesignature.trim().isNotEmpty) 'timesignature': timesignature.trim(),
      },
      options: ApiClient.dspOptions,
    );
    final data = res.data;
    if (data is Map) {
      return MusicTask.fromJson(Map<String, dynamic>.from(data));
    }
    return MusicTask(id: '', kind: 'cover', status: 'error', reason: 'invalid response');
  }

  Future<MusicTask> coverUpload({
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
  }) async {
    MultipartFile multipart;
    if (bytes != null) {
      multipart = MultipartFile.fromBytes(bytes, filename: fileName);
    } else if (filePath != null && filePath.isNotEmpty) {
      final name = fileName.isNotEmpty ? fileName : filePath.split(RegExp(r'[/\\]')).last;
      multipart = await MultipartFile.fromFile(filePath, filename: name);
    } else {
      throw ArgumentError('filePath or bytes required');
    }
    final form = FormData.fromMap({
      'file': multipart,
      'style': style,
      'lyrics': lyrics,
      'heritage_id': heritageId,
      'vocal': vocal,
      'tempo': tempo,
      'mood': mood,
      'lora': lora,
      'strength': strength,
      'duration': duration,
      'seed': seed,
      'style_mode': styleMode,
      'vocal_language': vocalLanguage,
      if (bpm != null && bpm > 0) 'bpm': bpm,
      if (keyscale.trim().isNotEmpty) 'keyscale': keyscale.trim(),
      if (timesignature.trim().isNotEmpty) 'timesignature': timesignature.trim(),
    });
    final res = await dio.post(
      '/api/music/cover-upload',
      data: form,
      options: ApiClient.dspOptions,
    );
    final data = res.data;
    if (data is Map) {
      return MusicTask.fromJson(Map<String, dynamic>.from(data));
    }
    return MusicTask(id: '', kind: 'cover', status: 'error', reason: 'invalid response');
  }

  Future<MusicTask> task(String id) async {
    final res = await dio.get('/api/music/task/$id');
    final data = res.data;
    if (data is Map) {
      return MusicTask.fromJson(Map<String, dynamic>.from(data));
    }
    return MusicTask(id: id, kind: '', status: 'unknown', reason: '');
  }

  Future<MusicTask> cancelTask(String id) async {
    final res = await dio.post('/api/music/task/$id/cancel');
    final data = res.data;
    if (data is Map) {
      return MusicTask.fromJson(Map<String, dynamic>.from(data));
    }
    return MusicTask(id: id, kind: '', status: 'unknown', reason: '');
  }

  Stream<MusicTask> taskEvents(String id) async* {
    final res = await dio.get<ResponseBody>(
      '/api/music/task/$id/events',
      options: Options(
        responseType: ResponseType.stream,
        headers: {'Accept': 'text/event-stream'},
        receiveTimeout: const Duration(minutes: 20),
      ),
    );
    final stream = res.data?.stream;
    if (stream == null) return;
    var buffer = '';
    await for (final piece in utf8.decoder.bind(stream)) {
      buffer += piece;
      while (true) {
        final idx = buffer.indexOf('\n\n');
        if (idx < 0) break;
        final block = buffer.substring(0, idx);
        buffer = buffer.substring(idx + 2);
        final task = MusicApi.parseSseBlock(block);
        if (task != null) {
          yield task;
        }
      }
    }
  }

  static MusicTask? parseSseBlock(String block) {
    var eventName = '';
    MusicTask? parsed;
    for (final line in const LineSplitter().convert(block)) {
      if (line.startsWith('event: ')) {
        eventName = line.substring(7).trim();
      } else if (line.startsWith('data: ')) {
        try {
          final decoded = jsonDecode(line.substring(6));
          if (decoded is Map) {
            final task = MusicTask.fromJson(Map<String, dynamic>.from(decoded));
            if (eventName == 'gone' || task.id.isEmpty) {
              return null;
            }
            parsed = task;
          }
        } catch (_) {}
      }
    }
    return parsed;
  }
}
