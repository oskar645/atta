import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ListingDrafts {
  static final changed = ValueNotifier<int>(0);
  static String prefix(String uid) => 'listingDraft.v1.$uid.';
  static Future<List<Map<String, dynamic>>> list(String uid) async {
    if (uid.isEmpty) return [];
    final prefs = await SharedPreferences.getInstance();
    final rows = <Map<String, dynamic>>[];
    for (final key in prefs.getKeys().where((k) => k.startsWith(prefix(uid)))) {
      final raw = prefs.getString(key);
      if (raw == null) continue;
      final row = jsonDecode(raw) as Map<String, dynamic>;
      if (row['expires'] <= DateTime.now().millisecondsSinceEpoch) {
        await prefs.remove(key);
      } else {
        rows.add(row);
      }
    }
    rows.sort((a, b) => (b['expires'] as int).compareTo(a['expires']));
    return rows;
  }

  static Future<void> put(String uid, Map<String, dynamic> row) async {
    if (uid.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(prefix(uid) + row['key'], jsonEncode(row));
    changed.value++;
  }

  static Future<void> remove(String uid, String key) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(prefix(uid) + key);
    changed.value++;
  }
}
