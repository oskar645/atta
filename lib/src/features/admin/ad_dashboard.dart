import 'package:flutter/material.dart';
import '../../advertising/ad_diagnostics.dart';
import '../../services/api/api_client.dart';
import '../../services/auth/token_storage.dart';

String networkTotals(Map report, String date) {
  final rows = (report['rows'] as List? ?? const []).whereType<Map>().where(
      (row) =>
          row['source'] == 'yandex' &&
          row['day'] == date &&
          row['placement'] == 'page' &&
          row['platform'] == 'all');
  if (rows.isEmpty) return 'Нет отчёта за сегодня';
  if (rows.length != 1) return 'Несколько площадок · см. отчёт РСЯ';
  final m = rows.single['metrics'] as Map;
  return "Показы ${m['shows'] ?? '—'} · Клики ${m['clicks'] ?? '—'}";
}

class AdDashboard extends StatefulWidget {
  const AdDashboard({super.key});
  @override
  State<AdDashboard> createState() => _AdDashboardState();
}

class _AdDashboardState extends State<AdDashboard> {
  late Future<String> totals = _read();
  late Future<String> local = AdDiagnostics.instance.today();

  Future<String> _read() async {
    final date = DateTime.now()
        .toUtc()
        .add(const Duration(hours: 3))
        .toIso8601String()
        .substring(0, 10);
    final report = await ApiClient(tokenStorage: TokenStorage()).get(
        '/admin/advertising/report',
        authorized: true,
        queryParameters: {'from': date, 'to': date}) as Map;
    return networkTotals(report, date);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    Widget figures(String title, Future<String> data) =>
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: theme.labelLarge),
          FutureBuilder<String>(
              future: data,
              builder: (_, result) => Text(result.hasError
                  ? 'Данные недоступны'
                  : result.data ?? 'Загрузка…')),
        ]);
    return Card(
        child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 10, 16),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(
                    child: Text('Реклама · сегодня, МСК',
                        style: theme.titleMedium)),
                IconButton(
                    tooltip: 'Обновить статистику рекламы',
                    icon: const Icon(Icons.refresh),
                    onPressed: () => setState(() {
                          totals = _read();
                          if (AdDiagnostics.enabled) {
                            local = AdDiagnostics.instance.today();
                          }
                        })),
              ]),
              figures('РСЯ · вся площадка по данным отчёта', totals),
              if (AdDiagnostics.enabled) ...[
                const Divider(height: 22),
                figures('Яндекс · только этот телефон', local),
              ],
            ])));
  }
}
