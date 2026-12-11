import 'package:atta/src/features/admin/admin_raffle_registrations_screen.dart';
import 'package:atta/src/services/admin_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class _Admin extends AdminService {
  final requests = <(int, int, String?)>[];
  static const snapshot = '2026-12-10T12:00:00.000Z';

  @override
  Future<Map<String, dynamic>> raffleRegistrations({
    String? from,
    String? to,
    String? asOf,
    int start = 1,
    int limit = 50,
  }) async {
    requests.add((start, limit, asOf));
    return {
      'total': 1001,
      'asOf': snapshot,
      'items': [
        for (var n = start; n <= 1001 && n < start + limit; n++)
          {
            'number': n,
            'name': 'Пользователь $n',
            'email': 'user$n@example.test',
            'phone': '+70000000000',
            'createdAt': snapshot,
          },
      ],
    };
  }
}

void main() {
  testWidgets('finds a numbered registration and copies beyond the first batch',
      (tester) async {
    final admin = _Admin();
    String? clipboard;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          clipboard = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));

    await tester.pumpWidget(Provider<AdminService>.value(
      value: admin,
      child: const MaterialApp(home: AdminRaffleRegistrationsScreen()),
    ));
    await tester.pumpAndSettle();
    expect(find.text('№ 1'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '998');
    await tester.tap(find.byTooltip('Найти участника'));
    await tester.pumpAndSettle();
    expect(find.text('№ 998'), findsOneWidget);
    expect(admin.requests, contains((998, 50, _Admin.snapshot)));

    await tester.tap(find.text('Скопировать всех'));
    await tester.pumpAndSettle();
    expect(
        admin.requests,
        containsAllInOrder([
          (1, 1000, _Admin.snapshot),
          (1001, 1000, _Admin.snapshot),
        ]));
    expect(
        clipboard, contains('1001\tПользователь 1001\tuser1001@example.test'));
    expect(
        clipboard!.split('\n').where((line) => line.isNotEmpty).length, 1002);
  });
}
