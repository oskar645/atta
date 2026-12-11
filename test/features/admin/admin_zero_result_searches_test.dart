import 'dart:async';

import 'package:atta/src/features/admin/admin_marketplace_analytics_screens.dart';
import 'package:atta/src/services/admin_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

void main() {
  testWidgets('zero-result analytics appends cursor pages without duplicates',
      (tester) async {
    final admin = _Admin();
    await _pump(tester, admin);
    expect(find.text('Запрос 0'), findsOneWidget);

    await tester.fling(find.byType(ListView), const Offset(0, -4000), 10000);
    await tester.pumpAndSettle();

    expect(admin.cursors, contains('page-2'));
    expect(find.text('Запрос 34'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('stale period response cannot overwrite the latest response',
      (tester) async {
    final admin = _Admin(delayMonth: true);
    await _pump(tester, admin, settle: false);
    await tester.tap(find.text('7 дней'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));
    expect(find.text('Свежий период'), findsOneWidget);

    admin.month.complete(_page(['Устаревший период'], hasMore: false));
    await tester.pumpAndSettle();
    expect(find.text('Свежий период'), findsOneWidget);
    expect(find.text('Устаревший период'), findsNothing);
  });

  testWidgets('single search shows a copyable account id', (tester) async {
    final admin = _IdentityAdmin(count: 1);
    await _pump(tester, admin);
    expect(find.text('ID: 11111111…'), findsOneWidget);
  });

  testWidgets('repeated searches open individual account ids', (tester) async {
    final admin = _IdentityAdmin(count: 2);
    await _pump(tester, admin);
    await tester.tap(find.text('Номер телефона'));
    await tester.pumpAndSettle();
    expect(find.text('ID: 11111111…'), findsOneWidget);
    expect(find.text('Без входа'), findsOneWidget);
  });
}

Future<void> _pump(WidgetTester tester, _Admin admin,
    {bool settle = true}) async {
  await tester.pumpWidget(Provider<AdminService>.value(
    value: admin,
    child: const MaterialApp(home: AdminZeroResultSearchesScreen()),
  ));
  await tester.pump();
  if (settle) await tester.pumpAndSettle();
}

Map<String, dynamic> _page(List<String> queries, {required bool hasMore}) => {
      'items': [
        for (final query in queries)
          {
            'query': query,
            'normalized_query': query.toLowerCase(),
            'count': 1,
            'last_searched_at': '2026-09-26T10:00:00.000Z'
          }
      ],
      'has_more': hasMore,
      'next_cursor': hasMore ? 'page-2' : null,
    };

class _Admin extends AdminService {
  _Admin({this.delayMonth = false});
  final bool delayMonth;
  final month = Completer<Map<String, dynamic>>();
  final cursors = <String?>[];

  @override
  Future<Map<String, dynamic>> zeroResultSearches(
      {String period = 'month',
      String search = '',
      int limit = 30,
      String? cursor}) {
    cursors.add(cursor);
    if (delayMonth && period == 'month') return month.future;
    if (period == '7d') {
      return Future.value(_page(['Свежий период'], hasMore: false));
    }
    if (cursor == 'page-2') {
      return Future.value(_page(
          ['Запрос 29', ...List.generate(5, (i) => 'Запрос ${30 + i}')],
          hasMore: false));
    }
    return Future.value(
        _page(List.generate(30, (i) => 'Запрос $i'), hasMore: true));
  }
}

class _IdentityAdmin extends _Admin {
  _IdentityAdmin({required this.count});

  final int count;

  @override
  Future<Map<String, dynamic>> zeroResultSearches({
    String period = 'month',
    String search = '',
    int limit = 30,
    String? cursor,
  }) async =>
      {
        'items': [
          {
            'query': 'Номер телефона',
            'normalized_query': 'номер телефона',
            'count': count,
            'user_id':
                count == 1 ? '11111111-1111-4111-8111-111111111111' : null,
            'identity_recorded': count == 1,
            'last_searched_at': '2026-12-06T09:00:00.000Z',
          },
        ],
        'has_more': false,
        'next_cursor': null,
      };

  @override
  Future<Map<String, dynamic>> searchOccurrences({
    required String normalizedQuery,
    required bool allSearches,
    required String period,
    String? cursor,
  }) async =>
      {
        'items': [
          {
            'id': 'search-1',
            'user_id': '11111111-1111-4111-8111-111111111111',
            'identity_recorded': true,
            'searched_at': '2026-12-06T09:00:00.000Z',
            'result_count': 0,
          },
          {
            'id': 'search-2',
            'user_id': null,
            'identity_recorded': true,
            'searched_at': '2026-12-06T08:00:00.000Z',
            'result_count': 0,
          },
        ],
        'has_more': false,
        'next_cursor': null,
      };
}
