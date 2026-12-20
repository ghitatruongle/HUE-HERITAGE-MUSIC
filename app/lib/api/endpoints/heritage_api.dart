import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../models/heritage_item.dart';

class HeritagePage {
  final List<HeritageItem> items;
  final int total;

  HeritagePage({required this.items, required this.total});
}

class HeritageApi {
  final Dio dio;

  HeritageApi(this.dio);

  Future<HeritagePage> list({
    String q = '',
    String category = '',
    String sort = 'newest',
    int limit = 50,
    int offset = 0,
    CancelToken? cancelToken,
  }) async {
    final params = <String, dynamic>{
      'q': q,
      'limit': limit,
      'offset': offset,
      if (category.isNotEmpty && category != 'all' && category != 'ai_local' && category != 'favorites')
        'category': category,
      if (sort.isNotEmpty && sort != 'newest') 'sort': sort,
    };
    final res = await dio.get('/api/heritage', queryParameters: params, cancelToken: cancelToken);
    final data = res.data;
    if (data is! Map) return HeritagePage(items: [], total: 0);
    final rawItems = data['items'];
    final items = <HeritageItem>[];
    if (rawItems is List) {
      for (final e in rawItems) {
        if (e is Map) {
          items.add(HeritageItem.fromJson(Map<String, dynamic>.from(e)));
        }
      }
    }
    final total = data['total'];
    return HeritagePage(items: items, total: total is num ? total.toInt() : items.length);
  }

  String audioUrl(String id) {
    return '${dio.options.baseUrl}/api/heritage/$id/audio';
  }

  Future<Uint8List> audioBytes(String id) async {
    final res = await dio.get<List<int>>(
      audioUrl(id),
      options: Options(responseType: ResponseType.bytes),
    );
    return Uint8List.fromList(res.data ?? <int>[]);
  }

  Future<HeritageItem> createYoutube({
    required String title,
    required String youtubeUrl,
    String type = 'Ca Huế',
    String artist = '',
    String genre = '',
    String instruments = '',
    String tonal = '',
    String description = '',
    String lyrics = '',
    String lyricsWithOrnaments = '',
    bool isInstrumental = false,
    bool featuredInCreation = true,
    String visibility = 'public',
  }) async {
    final res = await dio.post(
      '/api/heritage/youtube',
      data: {
        'title': title,
        'youtube_url': youtubeUrl,
        'type': type,
        'artist': artist,
        'genre': genre,
        'instruments': instruments,
        'tonal': tonal,
        'description': description,
        'lyrics': lyrics,
        'lyrics_with_ornaments': lyricsWithOrnaments,
        'is_instrumental': isInstrumental,
        'featured_in_creation': featuredInCreation,
        'visibility': visibility,
      },
    );
    return HeritageItem.fromJson(Map<String, dynamic>.from(res.data as Map));
  }

  Future<HeritageItem> update(String id, Map<String, dynamic> fields) async {
    final res = await dio.patch('/api/heritage/$id', data: fields);
    return HeritageItem.fromJson(Map<String, dynamic>.from(res.data as Map));
  }

  Future<void> delete(String id) async {
    await dio.delete('/api/heritage/$id');
  }
}
