import 'package:dio/dio.dart';

import '../../core/localization/about_content.dart';
import '../api_client.dart';

class AboutCatalog {
  final List<AboutCardData> traditions;
  final List<AboutCardData> instruments;
  final List<AboutCardData> artisans;
  final int maxImageBytes;
  final String updatedAt;

  const AboutCatalog({
    required this.traditions,
    required this.instruments,
    required this.artisans,
    this.maxImageBytes = 1024 * 1024,
    this.updatedAt = '',
  });

  static const AboutCatalog builtIn = AboutCatalog(
    traditions: kAboutCards,
    instruments: kAboutInstruments,
    artisans: kAboutArtisans,
  );

  List<AboutCardData> cardsForIndex(int index) {
    return switch (index) {
      0 => traditions,
      1 => instruments,
      _ => artisans,
    };
  }

  List<AboutCardData> cardsForTopic(String topic) {
    return switch (topic) {
      'traditions' => traditions,
      'instruments' => instruments,
      'artisans' => artisans,
      _ => const [],
    };
  }

  static List<AboutCardData> _parseList(dynamic raw) {
    if (raw is! List) return const [];
    final out = <AboutCardData>[];
    for (var i = 0; i < raw.length; i++) {
      final item = raw[i];
      if (item is Map) {
        out.add(AboutCardData.fromJson(Map<String, dynamic>.from(item), position: i + 1));
      }
    }
    return out;
  }

  factory AboutCatalog.fromJson(Map<String, dynamic> json) {
    final maxRaw = json['max_image_bytes'];
    return AboutCatalog(
      traditions: _parseList(json['traditions']),
      instruments: _parseList(json['instruments']),
      artisans: _parseList(json['artisans']),
      maxImageBytes: maxRaw is num && maxRaw.toInt() > 0 ? maxRaw.toInt() : 1024 * 1024,
      updatedAt: (json['updated_at'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'traditions': traditions.map((e) => e.toJson()).toList(),
      'instruments': instruments.map((e) => e.toJson()).toList(),
      'artisans': artisans.map((e) => e.toJson()).toList(),
      'max_image_bytes': maxImageBytes,
      'updated_at': updatedAt,
    };
  }
}

class AboutApi {
  final Dio dio;

  AboutApi(this.dio);

  Future<AboutCatalog> fetchCatalog() async {
    final res = await dio.get('/api/about');
    return AboutCatalog.fromJson(ApiClient.requireMap(res.data, res.requestOptions));
  }

  Future<AboutCardData> createEntry(Map<String, dynamic> payload) async {
    final res = await dio.post('/api/about', data: payload);
    return AboutCardData.fromJson(ApiClient.requireMap(res.data, res.requestOptions));
  }

  Future<AboutCardData> updateEntry(String id, Map<String, dynamic> payload) async {
    final res = await dio.patch('/api/about/$id', data: payload);
    return AboutCardData.fromJson(ApiClient.requireMap(res.data, res.requestOptions));
  }

  Future<AboutCatalog> reorder(String topic, List<String> ids) async {
    final res = await dio.post('/api/about/reorder', data: {'topic': topic, 'ids': ids});
    return AboutCatalog.fromJson(ApiClient.requireMap(res.data, res.requestOptions));
  }

  Future<void> deleteEntry(String id) async {
    await dio.delete('/api/about/$id');
  }

  Future<AboutCardData> uploadImage({
    required String id,
    required List<int> bytes,
    required String filename,
    required String contentType,
  }) async {
    final form = FormData.fromMap({
      'file': MultipartFile.fromBytes(
        bytes,
        filename: filename,
        contentType: DioMediaType.parse(contentType),
      ),
    });
    final res = await dio.post('/api/about/$id/image', data: form);
    return AboutCardData.fromJson(ApiClient.requireMap(res.data, res.requestOptions));
  }

  Future<AboutCardData> deleteImage(String id) async {
    final res = await dio.delete('/api/about/$id/image');
    return AboutCardData.fromJson(ApiClient.requireMap(res.data, res.requestOptions));
  }

  Future<List<Map<String, dynamic>>> history() async {
    final res = await dio.get<List>('/api/about/history');
    return (res.data ?? []).whereType<Map>().map(Map<String, dynamic>.from).toList();
  }
}
