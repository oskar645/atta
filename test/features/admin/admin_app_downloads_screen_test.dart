import 'package:atta/src/features/admin/admin_app_downloads_screen.dart';
import 'package:atta/src/services/admin_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('shows separate store lifetime totals', (tester) async {
    await tester
        .pumpWidget(_app(_FakeDownloadsAdminService(androidTotal: 580)));
    await tester.pumpAndSettle();

    expect(find.text('Загрузки приложений'), findsOneWidget);
    expect(find.text('1 420'), findsOneWidget);
    expect(find.text('580'), findsOneWidget);
    expect(find.text('App Store Connect'), findsOneWidget);
    expect(find.text('Google Play'), findsOneWidget);
  });

  testWidgets('shows unavailable when Apple has no data', (tester) async {
    await tester.pumpWidget(
        _app(_FakeDownloadsAdminService(iosTotal: null, androidTotal: 580)));
    await tester.pumpAndSettle();

    expect(find.text('—'), findsOneWidget);
    expect(find.text('580'), findsOneWidget);
    expect(find.text('Отчёты пока недоступны'), findsOneWidget);
  });

  testWidgets('has no overflow on a narrow screen', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_app(_FakeDownloadsAdminService()));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });
}

Widget _app(AdminService service) => MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(8),
          child: AdminAppDownloadsSummary(adminService: service),
        ),
      ),
    );

class _FakeDownloadsAdminService extends AdminService {
  _FakeDownloadsAdminService({this.iosTotal = 1420, this.androidTotal});

  final int? iosTotal;
  final int? androidTotal;

  @override
  Future<Map<String, dynamic>> appDownloads(
          {bool forceRefresh = false}) async =>
      <String, dynamic>{
        'ios': <String, dynamic>{
          'status': 'ready',
          'metricLabel': 'Первые загрузки',
          'timeZone': 'UTC',
          'today': null,
          'yesterday': 12,
          'last7Days': 84,
          'last30Days': 310,
          'allTime': iosTotal,
          'latestReportDate': '2026-11-04',
          'lastUpdatedAt': '2026-11-05T08:10:00.000Z',
        },
        'android': <String, dynamic>{
          'status': androidTotal == null ? 'notConfigured' : 'ready',
          'metricLabel': 'Установки пользователями',
          'timeZone': 'America/Los_Angeles',
          'today': null,
          'yesterday': null,
          'last7Days': null,
          'last30Days': null,
          'allTime': androidTotal,
          'latestReportDate': null,
          'lastUpdatedAt': null,
        },
      };
}
