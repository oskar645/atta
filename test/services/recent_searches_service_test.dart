import 'dart:convert';

import 'package:atta/src/services/recent_searches_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('keeps eight executed searches locally, scoped by account', () async {
    final alice = RecentSearchesService('alice');
    final bob = RecentSearchesService('bob');
    for (var i = 0; i < 9; i++) {
      await alice.record('query $i', 'Авто');
    }
    expect((await alice.load()).map((e) => e.query), [
      'query 8',
      'query 7',
      'query 6',
      'query 5',
      'query 4',
      'query 3',
      'query 2',
      'query 1'
    ]);
    expect(await bob.load(), isEmpty);
    await alice.record('QUERY 3', 'Авто');
    expect((await alice.load()).first.query, 'QUERY 3');
    expect((await alice.load()).length, 8);
    expect((await alice.load()).last.query, 'query 1');
  });

  test('drops searches older than 30 days', () async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        'recent_searches_v1_guest',
        jsonEncode([
          {
            'query': 'old',
            'category': 'Все',
            'usedAt': DateTime.now()
                .subtract(const Duration(days: 31))
                .toUtc()
                .toIso8601String(),
          }
        ]));
    expect(await RecentSearchesService(null).load(), isEmpty);
  });
}
