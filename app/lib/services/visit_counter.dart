import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';

class VisitCounter {
  static final _pending = <String>{};

  static Future<void> record(Dio dio) async {
    final uri = Uri.tryParse(dio.options.baseUrl);
    if (uri == null ||
        !uri.hasAuthority ||
        !{'http', 'https'}.contains(uri.scheme)) {
      return;
    }
    final origin = uri.origin;
    if (!_pending.add(origin)) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = 'visit_at_$origin';
      final now = DateTime.now().millisecondsSinceEpoch;
      final last = prefs.getInt(key);
      if (last != null &&
          now >= last &&
          now - last < const Duration(minutes: 30).inMilliseconds) {
        return;
      }
      final response = await dio.post('/api/system/visit');
      if (response.statusCode == 204) await prefs.setInt(key, now);
    } catch (_) {
    } finally {
      _pending.remove(origin);
    }
  }
}
