import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

abstract final class LegacyImport {
  static const _ownerKey = 'hhm_008_source_owner';

  static String scope(String host, String? user) {
    final clean = host.trim().replaceFirst(RegExp(r'/+$'), '');
    return sha256.convert(utf8.encode(jsonEncode([clean, user]))).toString();
  }

  static Future<void> captureUpgradeSession(String host, String? oldUser) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.containsKey(_ownerKey)) return;
      final known = host.trim().isNotEmpty && oldUser != null && oldUser.trim().isNotEmpty;
      await prefs.setString(_ownerKey, known ? scope(host, oldUser) : '');
    } catch (_) {
      return;
    }
  }

  static bool ownsSource(SharedPreferences prefs, String? account) =>
      account != null && account.isNotEmpty && prefs.getString(_ownerKey) == account;
}
