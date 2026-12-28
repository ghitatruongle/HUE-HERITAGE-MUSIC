import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../api/api_client.dart';
import '../../services/auth_service.dart';
import '../../services/server_config.dart';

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

  Future<List<Map<String, dynamic>>> creations({
    int limit = 30,
    int offset = 0,
    List<String>? ids,
    bool compact = false,
    CancelToken? cancelToken,
  }) async {
    final query = <String, dynamic>{
      'limit': limit,
      if (offset > 0) 'offset': offset,
      if (ids != null && ids.isNotEmpty) 'ids': ids.join(','),
      if (compact) 'compact': true,
    };
    final response = await dio.get('/api/music/creations', queryParameters: query, cancelToken: cancelToken);
    final data = response.data;
    if (data is! List) {
      throw DioException(requestOptions: response.requestOptions, error: 'Invalid creations list');
    }
    return data.map((item) {
      final row = ApiClient.requireMap(item, response.requestOptions);
      final id = row['id'];
      if (id is! String || id.isEmpty || (ids != null && ids.isNotEmpty && !ids.contains(id)) ||
          row['status'] is! String || (row['status'] as String).isEmpty) {
        throw DioException(requestOptions: response.requestOptions, error: 'Invalid creation');
      }
      return row;
    }).toList();
  }

  Future<Response<dynamic>> submitBatch(FormData data) => _submit('/api/music/colab', data: data);

  Future<Response<dynamic>> _submit(String path, {Map<String, dynamic>? queryParameters, Object? data}) async {
    final random = Random.secure();
    final key = List.generate(16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
    final session = AuthService.currentToken;
    final rev = AuthService.sessionRevision;
    final tokenOrigin = AuthService.currentTokenOrigin;
    final origin = ServerConfig.originOf(dio.options.baseUrl);
    bool sameScope() {
      if (session != AuthService.currentToken || rev != AuthService.sessionRevision) {
        return false;
      }
      final currentOrigin = ServerConfig.originOf(dio.options.baseUrl);
      if (origin != currentOrigin) {
        return false;
      }
      if (tokenOrigin != null && tokenOrigin.isNotEmpty && tokenOrigin != currentOrigin) {
        return false;
      }
      return true;
    }
    Future<Response<dynamic>> send() => dio.post(path,
      queryParameters: queryParameters,
      data: data is FormData ? data.clone() : data,
      options: ApiClient.dspOptions.copyWith(headers: {'Idempotency-Key': key}),
    );
    try {
      return await send();
    } on DioException catch (e) {
      if (session == null || session.isEmpty || e.type == DioExceptionType.cancel ||
          (e.response != null && (e.response!.statusCode ?? 0) < 500)) {
        rethrow;
      }
      for (final seconds in [1, 3, 8]) {
        await Future<void>.delayed(Duration(seconds: seconds));
        if (!sameScope()) rethrow;
        try {
          final health = await dio.get('/health');
          if (health.data is! Map || health.data['music_idempotency'] != true) break;
        } on DioException {
          continue;
        }
        if (!sameScope()) rethrow;
        return await send();
      }
      rethrow;
    }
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
    final res = await _submit('/api/music/sing-original', queryParameters: {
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
    });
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
    final res = await _submit(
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
    final res = await _submit(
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
    final res = await _submit(
      '/api/music/cover-upload',
      data: form,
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
