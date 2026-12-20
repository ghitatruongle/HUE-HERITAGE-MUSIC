import 'package:dio/dio.dart';

import '../../api/api_client.dart';
import '../../models/restore_result.dart';

class RestorationApi {
  final Dio dio;

  RestorationApi(this.dio);

  Future<RestoreResult> restoreItem(String itemId, {String preset = 'balanced'}) async {
    final params = preset == 'balanced' ? null : <String, dynamic>{'preset': preset};
    final res = await dio.post(
      '/api/music/restore-item/$itemId',
      queryParameters: params,
      options: ApiClient.dspOptions,
    );
    final data = res.data;
    if (data is Map) {
      return RestoreResult.fromJson(Map<String, dynamic>.from(data));
    }
    throw DioException(requestOptions: res.requestOptions, error: 'Invalid response from server');
  }

  Future<RestoreResult> restoreUpload({
    required List<int> bytes,
    required String filename,
    String preset = 'balanced',
  }) async {
    final formData = FormData.fromMap({
      'preset': preset,
      'file': MultipartFile.fromBytes(bytes, filename: filename),
    });
    final res = await dio.post('/api/music/restore', data: formData, options: ApiClient.dspOptions);
    final data = res.data;
    if (data is Map) {
      return RestoreResult.fromJson(Map<String, dynamic>.from(data));
    }
    throw DioException(requestOptions: res.requestOptions, error: 'Invalid response from server');
  }

  String restoredUrl(String sha, {String preset = 'balanced'}) {
    if (preset == 'balanced') {
      return '${dio.options.baseUrl}/api/music/restored/$sha';
    }
    return '${dio.options.baseUrl}/api/music/restored/$sha?preset=$preset';
  }
}
