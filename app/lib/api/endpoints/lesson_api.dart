import 'dart:typed_data';

import 'package:cross_file/cross_file.dart';
import 'package:dio/dio.dart';

import '../../api/api_client.dart';

import '../../models/lesson.dart';

class LessonApi {
  final Dio dio;

  LessonApi(this.dio);

  Future<List<Lesson>> list() async {
    final res = await dio.get(
      '/api/lessons',
      queryParameters: const {'include_practice_clips': true},
    );
    final raw = res.data;
    final lessons = <Lesson>[];
    if (raw is List) {
      for (final e in raw) {
        if (e is Map) {
          lessons.add(Lesson.fromJson(Map<String, dynamic>.from(e)));
        }
      }
    }
    return lessons;
  }

  Future<LessonDetail> detail(String id) async {
    final res = await dio.get('/api/lessons/$id');
    final data = res.data;
    if (data is Map) {
      return LessonDetail.fromJson(Map<String, dynamic>.from(data));
    }
    throw DioException(requestOptions: res.requestOptions, error: 'Invalid lesson response');
  }

  Future<Set<String>?> availableEngines() async {
    try {
      final res = await dio.get('/api/lessons/engines');
      final data = res.data;
      if (data is Map && data['engines'] is List) {
        final out = <String>{};
        for (final entry in data['engines'] as List) {
          if (entry is Map && entry['available'] == true) {
            final id = entry['id']?.toString() ?? '';
            if (id.isNotEmpty) out.add(id);
          }
        }
        return out;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<PracticeResult> practiceBytes(
    String lessonId,
    int section,
    Uint8List bytes, {
    double speed = 1.0,
    String mode = 'standard',
    String engine = 'classic',
    String takeId = '',
    void Function(int, int)? onProgress,
  }) async {
    final form = FormData.fromMap({
      'file': MultipartFile.fromBytes(bytes, filename: 'practice.wav'),
    });
    final params = <String, dynamic>{'section': section, if(takeId.isNotEmpty) 'take_id':takeId};
    if ((speed - 1.0).abs() > 0.01) {
      params['speed'] = speed;
    }
    if (engine != 'classic') {
      params['engine'] = engine;
    }
    if (mode != 'standard') {
      params['mode'] = mode;
    }
    final res = await dio.post(
      '/api/lessons/$lessonId/practice',
      queryParameters: params,
      data: form,
      options: ApiClient.dspOptions,
      onSendProgress: onProgress,
    );
    final data = res.data;
    if (data is Map) {
      return PracticeResult.fromJson(Map<String, dynamic>.from(data));
    }
    throw DioException(requestOptions: res.requestOptions, error: 'Invalid practice response');
  }

  Future<PracticeResult> practiceFile(
    String lessonId,
    int section,
    String path, {
    double speed = 1.0,
    String mode = 'standard',
    String engine = 'classic',
    void Function(int, int)? onProgress,
  }) async {
    return practiceBytes(
      lessonId,
      section,
      await XFile(path).readAsBytes(),
      speed: speed,
      mode: mode,
      engine: engine,
      onProgress: onProgress,
    );
  }

  Future<List<ScaleInfo>> scales() async {
    final res = await dio.get('/api/lessons/scales');
    final raw = res.data;
    final scales = <ScaleInfo>[];
    if (raw is List) {
      for (final e in raw) {
        if (e is Map) {
          scales.add(ScaleInfo.fromJson(Map<String, dynamic>.from(e)));
        }
      }
    }
    return scales;
  }

  String scaleReferenceUrl(String scaleId, {int transpose = 0}) {
    final base = '${dio.options.baseUrl}/api/lessons/scales/$scaleId/reference.wav';
    if (transpose == 0) return base;
    return '$base?transpose=$transpose';
  }

  Future<ScalePractice> scalePracticeBytes(
    String scaleId,
    Uint8List bytes, {
    int transpose = 0,
    bool octaveNormalize = true,
  }) async {
    final form = FormData.fromMap({
      'file': MultipartFile.fromBytes(bytes, filename: 'scale.wav'),
    });
    final res = await dio.post(
      '/api/lessons/scales/$scaleId/practice',
      queryParameters: {
        'transpose': transpose,
        if (!octaveNormalize) 'octave_normalize': false,
      },
      data: form,
      options: ApiClient.dspOptions,
    );
    final data = res.data;
    if (data is Map) {
      return ScalePractice.fromJson(Map<String, dynamic>.from(data));
    }
    throw DioException(requestOptions: res.requestOptions, error: 'Invalid scale practice response');
  }

  Future<LessonDetail> uploadSample(String lessonId, int section, Uint8List bytes, String filename) async {
    final form = FormData.fromMap({
      'file': MultipartFile.fromBytes(bytes, filename: filename),
    });
    await dio.post('/api/lessons/$lessonId/sections/$section/sample.wav', data: form, options: ApiClient.dspOptions);
    return detail(lessonId);
  }

  Future<LessonDetail> deleteSample(String lessonId, int section) async {
    await dio.delete('/api/lessons/$lessonId/sections/$section/sample.wav');
    return detail(lessonId);
  }

  String sampleUrl(String lessonId, int section) {
    return '${dio.options.baseUrl}/api/lessons/$lessonId/sections/$section/sample.wav';
  }

  Future<LessonDetail> updateSections(String lessonId, List<Map<String, dynamic>> sections) async {
    final res = await dio.put(
      '/api/lessons/$lessonId/sections',
      data: {'sections': sections},
      options: ApiClient.dspOptions,
    );
    final data = res.data;
    if (data is Map) {
      return LessonDetail.fromJson(Map<String, dynamic>.from(data));
    }
    return detail(lessonId);
  }

  Future<LessonDetail> rebuildLesson(String lessonId) async {
    final res = await dio.post(
      '/api/lessons/$lessonId/rebuild',
      options: ApiClient.dspOptions,
    );
    final data = res.data;
    if (data is Map) {
      return LessonDetail.fromJson(Map<String, dynamic>.from(data));
    }
    return detail(lessonId);
  }

  Future<Uint8List> fetchAdminSectionAudio(String lessonId, int section) async {
    final res = await dio.get<List<int>>(
      '/api/lessons/$lessonId/sections/$section/admin-audio.wav',
      options: Options(responseType: ResponseType.bytes),
    );
    final raw = res.data;
    if (raw == null || raw.isEmpty) {
      throw DioException(requestOptions: res.requestOptions, error: 'Empty section audio');
    }
    return Uint8List.fromList(raw);
  }

  Future<Set<String>> sendOfflineScores(List<ProgressEntry> items) async {
    final res = await dio.post('/api/lessons/offline-progress',data:[for(final e in items) e.toJson()]);
    final body = res.data;
    if(body is! Map || body['accepted'] is! List) return {};
    return (body['accepted'] as List).whereType<String>().toSet();
  }

  Future<ProgressPage> myProgress({String lessonId = '', int limit = 100}) async {
    final res = await dio.get(
      '/api/lessons/my-progress',
      queryParameters: {'lesson_id': lessonId, 'limit': limit},
    );
    final data = res.data;
    final items = <ProgressEntry>[];
    if (data is Map && data['items'] is List) {
      for (final e in data['items'] as List) {
        if (e is Map) {
          items.add(ProgressEntry.fromJson(Map<String, dynamic>.from(e)));
        }
      }
    }
    final serverToday = data is Map ? (data['server_today']?.toString() ?? '') : '';
    final serverUtcNow = data is Map ? (data['server_utc_now']?.toString() ?? '') : '';
    return ProgressPage(items: items, serverToday: serverToday, serverUtcNow: serverUtcNow);
  }
}
