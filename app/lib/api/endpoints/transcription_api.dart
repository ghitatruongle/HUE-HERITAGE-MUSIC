import 'dart:typed_data';

import 'package:cross_file/cross_file.dart';
import 'package:dio/dio.dart';

import '../../api/api_client.dart';
import '../../models/transcribe_result.dart';

class TranscriptionApi {
  final Dio dio;

  TranscriptionApi(this.dio);

  Future<TranscribeResult> transcribe(
    String filePath, {
    double bpm = 60,
    String engine = 'basic_pitch',
    bool autoBpm = false,
    void Function(int, int)? onProgress,
  }) async {
    final bytes = await XFile(filePath).readAsBytes();
    final name = filePath.split(RegExp(r'[/\\]')).last;
    return transcribeBytes(
      bytes,
      filename: name.isNotEmpty ? name : 'transcribe.wav',
      bpm: bpm,
      engine: engine,
      autoBpm: autoBpm,
      onProgress: onProgress,
    );
  }

  Future<TranscribeResult> transcribeBytes(
    Uint8List bytes, {
    String filename = 'transcribe.wav',
    double bpm = 60,
    String engine = 'basic_pitch',
    bool autoBpm = false,
    void Function(int, int)? onProgress,
  }) async {
    final form = FormData.fromMap({
      'bpm': bpm.toString(),
      'engine': engine,
      'auto_bpm': autoBpm ? 'true' : 'false',
      'file': MultipartFile.fromBytes(bytes, filename: filename.isNotEmpty ? filename : 'transcribe.wav'),
    });
    final res = await dio.post(
      '/api/music/transcribe',
      data: form,
      options: ApiClient.dspOptions,
      onSendProgress: onProgress,
    );
    final data = res.data;
    if (data is Map) {
      return TranscribeResult.fromJson(Map<String, dynamic>.from(data));
    }
    throw DioException(requestOptions: res.requestOptions, error: 'Invalid response from server');
  }

  Future<TranscribeResult> transcribeItem(
    String itemId, {
    double bpm = 60,
    String engine = 'basic_pitch',
    bool autoBpm = false,
  }) async {
    final res = await dio.post(
      '/api/music/transcribe-item/$itemId',
      queryParameters: {
        'bpm': bpm,
        'engine': engine,
        'auto_bpm': autoBpm,
      },
      options: ApiClient.dspOptions,
    );
    final data = res.data;
    if (data is Map) {
      return TranscribeResult.fromJson(Map<String, dynamic>.from(data));
    }
    throw DioException(requestOptions: res.requestOptions, error: 'Invalid response from server');
  }

  String midiUrl(String sha, {double bpm = 60}) {
    return '${dio.options.baseUrl}/api/music/midi/$sha?bpm=${bpm.truncate()}';
  }

  String xmlUrl(String sha, {double bpm = 60}) {
    return '${dio.options.baseUrl}/api/music/musicxml/$sha?bpm=${bpm.truncate()}';
  }

  Future<String> download(String url, String savePath) async {
    await dio.download(url, savePath);
    return savePath;
  }
}
