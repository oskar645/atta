import 'package:flutter/material.dart';

import 'package:atta/src/services/admin_service.dart';

class AdminAppDownloadsSummary extends StatefulWidget {
  const AdminAppDownloadsSummary({
    super.key,
    required this.adminService,
    this.refreshToken = 0,
  });

  final AdminService adminService;
  final int refreshToken;

  @override
  State<AdminAppDownloadsSummary> createState() =>
      _AdminAppDownloadsSummaryState();
}

class _AdminAppDownloadsSummaryState extends State<AdminAppDownloadsSummary> {
  late Future<Map<String, dynamic>> _future;

  @override
  void initState() {
    super.initState();
    _future = widget.adminService.appDownloads();
  }

  @override
  void didUpdateWidget(covariant AdminAppDownloadsSummary oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshToken != widget.refreshToken ||
        oldWidget.adminService != widget.adminService) {
      _future = widget.adminService.appDownloads(forceRefresh: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      key: const ValueKey('admin-app-downloads-block'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.download_outlined),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'Загрузки приложений',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                  ),
                ),
                Tooltip(
                  message:
                      'Итоги официальных отчётов магазинов. Правила подсчёта отличаются.',
                  child: Icon(
                    Icons.info_outline,
                    size: 20,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            FutureBuilder<Map<String, dynamic>>(
              future: _future,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const SizedBox(
                    height: 84,
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                if (!snapshot.hasData) {
                  return const Text(
                    'Статистика магазинов временно недоступна.',
                  );
                }
                return Column(
                  children: [
                    _StoreDownloadTotal(
                      store: 'App Store Connect',
                      metric: 'Первые загрузки',
                      data: Map<String, dynamic>.from(
                          snapshot.data!['ios'] as Map? ?? const {}),
                    ),
                    const Divider(height: 24),
                    _StoreDownloadTotal(
                      store: 'Google Play',
                      metric: 'Установки пользователями',
                      data: Map<String, dynamic>.from(
                          snapshot.data!['android'] as Map? ?? const {}),
                    ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _StoreDownloadTotal extends StatelessWidget {
  const _StoreDownloadTotal({
    required this.store,
    required this.metric,
    required this.data,
  });

  final String store;
  final String metric;
  final Map<String, dynamic> data;

  @override
  Widget build(BuildContext context) {
    final total = data['allTime'] as num?;
    final first = data['earliestReportDate'];
    final last = data['latestReportDate'];
    return SizedBox(
      width: double.infinity,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(store, style: Theme.of(context).textTheme.titleSmall),
          Text(total == null ? '—' : _formatNumber(total),
              style: Theme.of(context).textTheme.headlineSmall),
          Text(total != null
              ? '$metric по доступным отчётам'
              : data['status'] == 'notConfigured'
                  ? 'Подключение к отчётам не настроено'
                  : 'Отчёты пока недоступны'),
          if (total != null && first != null && last != null)
            Text('Данные с $first по $last'),
        ],
      ),
    );
  }
}

String _formatNumber(num value) {
  final digits = value.round().toString();
  final buffer = StringBuffer();
  for (var index = 0; index < digits.length; index++) {
    if (index > 0 && (digits.length - index) % 3 == 0) buffer.write(' ');
    buffer.write(digits[index]);
  }
  return buffer.toString();
}
