import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class RecentSearch {
  const RecentSearch(this.query, this.category, this.usedAt);

  final String query;
  final String category;
  final DateTime usedAt;
}

/// Search shortcuts stored on this device only. Search analytics are separate.
class RecentSearchesService {
  RecentSearchesService(this.userId);

  static const maxItems = 8;
  static const retention = Duration(days: 30);
  final String? userId;

  String get _key =>
      'recent_searches_v1_${userId?.isNotEmpty == true ? userId : 'guest'}';

  Future<List<RecentSearch>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      final cutoff = DateTime.now().subtract(retention);
      final items = <RecentSearch>[];
      for (final entry in decoded) {
        if (entry is! Map) continue;
        final query = entry['query'];
        final category = entry['category'];
        final usedAt = DateTime.tryParse('${entry['usedAt']}');
        if (query is! String ||
            category is! String ||
            usedAt == null ||
            query.trim().isEmpty ||
            !usedAt.isAfter(cutoff)) {
          continue;
        }
        items.add(RecentSearch(query, category, usedAt));
      }
      items.sort((a, b) => b.usedAt.compareTo(a.usedAt));
      final result = items.take(maxItems).toList(growable: false);
      if (result.length != decoded.length) await _write(prefs, result);
      return result;
    } catch (_) {
      return const [];
    }
  }

  Future<void> record(String query, String category) async {
    final text = query.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (text.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    final existing = await load();
    final items = [
      RecentSearch(text, category.isEmpty ? 'Все' : category, DateTime.now()),
      ...existing.where((item) =>
          item.query.toLowerCase() != text.toLowerCase() ||
          item.category != category),
    ].take(maxItems).toList(growable: false);
    await _write(prefs, items);
  }

  Future<void> _write(SharedPreferences prefs, List<RecentSearch> items) =>
      prefs.setString(
          _key,
          jsonEncode([
            for (final item in items)
              {
                'query': item.query,
                'category': item.category,
                'usedAt': item.usedAt.toUtc().toIso8601String(),
              }
          ]));
}
