import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../api/api_client.dart';
import '../../models/instrument_result.dart';

class InstrumentApi {
  final Dio dio;

  InstrumentApi(this.dio);

  Future<InstrumentResult> detectBytes(Uint8List bytes, String filename) async {
    final form = FormData.fromMap({
      'file': MultipartFile.fromBytes(bytes, filename: filename),
    });
    final res = await dio.post('/api/music/instruments', data: form, options: ApiClient.dspOptions);
    final data = res.data;
    if (data is Map) {
      return InstrumentResult.fromJson(Map<String, dynamic>.from(data));
    }
    throw DioException(requestOptions: res.requestOptions, error: 'Invalid response from server');
  }

  Future<InstrumentResult> detectItem(String itemId) async {
    final res = await dio.post('/api/music/instruments-item/$itemId', options: ApiClient.dspOptions);
    final data = res.data;
    if (data is Map) {
      return InstrumentResult.fromJson(Map<String, dynamic>.from(data));
    }
    throw DioException(requestOptions: res.requestOptions, error: 'Invalid response from server');
  }
}
