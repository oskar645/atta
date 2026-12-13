import 'package:flutter/material.dart';
import '../../services/api/api_client.dart';

class AdReport extends StatefulWidget {
  const AdReport(this.api, {super.key});
  final ApiClient api;
  @override
  State<AdReport> createState() => _Report();
}

class _Report extends State<AdReport> {
  static const path = '/admin/advertising';
  Map? data;
  bool busy = false;
  String? message;
  String platform = 'all', source = 'atta';
  DateTime get today => DateTime.now().toUtc().add(const Duration(hours: 3));
  String day(DateTime d) => d.toIso8601String().substring(0, 10);
  Future<void> read({DateTimeRange? range, bool sync = false}) async {
    if (busy) return;
    setState(() {
      busy = true;
      message = null;
    });
    try {
      if (sync) {
        final r =
            await widget.api.post('$path/sync', authorized: true, body: {});
        message = r['status'];
      }
      data = await widget.api.get('$path/report',
          authorized: true,
          queryParameters: range == null
              ? null
              : {'from': day(range.start), 'to': day(range.end)}) as Map;
    } catch (_) {
      message = 'Не удалось обновить отчёт';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rows = (data?['rows'] as List? ?? const [])
        .where((r) =>
            r['source'] == source &&
            (source == 'yandex' ||
                platform == 'all' ||
                platform == r['platform']))
        .toList();
    final peak = rows.fold<double>(1, (n, r) {
      final v = r['metrics']['shows'] ?? 0;
      return v > n ? v.toDouble() : n;
    });
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(spacing: 8, children: [
        TextButton(
            onPressed: busy ? null : () => read(), child: const Text('7 дней')),
        TextButton(
            onPressed: busy
                ? null
                : () async {
                    final date = await showDateRangePicker(
                        context: context,
                        firstDate: DateTime(2020),
                        lastDate: today);
                    if (date != null && mounted) await read(range: date);
                  },
            child: const Text('Период')),
        TextButton(
            onPressed: busy ? null : () => read(sync: true),
            child: const Text('Синхронизировать РСЯ')),
      ]),
      if (busy) const LinearProgressIndicator(),
      if (message != null) Text(message!),
      if (data != null) ...[
        Text("${data!['from']} — ${data!['to']} · МСК"),
        Text(
            "РСЯ · ${data!['status'] ?? 'Статус недоступен'} · последние данные ${data!['last'] ?? 'отсутствуют'}"),
        Wrap(spacing: 8, children: [
          ChoiceChip(
              label: const Text('ATTA'),
              selected: source == 'atta',
              onSelected: (_) => setState(() => source = 'atta')),
          ChoiceChip(
              label: const Text('РСЯ'),
              selected: source == 'yandex',
              onSelected: (_) => setState(() => source = 'yandex')),
          if (source == 'atta')
            DropdownButton<String>(
                value: platform,
                items: [
                  for (final os in ['all', 'ios', 'android'])
                    DropdownMenuItem(
                        value: os,
                        child: Text(os == 'all' ? 'Все платформы' : os))
                ],
                onChanged: (v) => setState(() => platform = v!))
        ]),
        Text(source == 'atta'
            ? 'Баннеры под категориями · новый мобильный клиент'
            : 'Вся площадка РСЯ · доход предварительный, ₽'),
        if (rows.isEmpty) const Text('Нет данных за период'),
        if ((data!['rows'] as List).length > 2000)
          const Text('Отчёт ограничен. Сократите период.'),
        SizedBox(
            height: rows.isEmpty ? 0 : 300,
            child: ListView.builder(
                primary: false,
                itemCount: rows.length,
                itemBuilder: (_, i) {
                  final r = rows[i], m = r['metrics'];
                  final views = m['shows'], clicks = m['clicks'];
                  final ctr = views != null && views > 0 && clicks != null
                      ? '${(100 * clicks / views).toStringAsFixed(2)}%'
                      : '—';
                  return ExpansionTile(
                      title: Text("${r['day']} · ${r['platform']}"),
                      subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                                "Показы ${views ?? '—'} · Клики ${clicks ?? '—'} · CTR $ctr"),
                            LinearProgressIndicator(value: (views ?? 0) / peak),
                          ]),
                      children: [
                        SelectableText("${r['unit']}"),
                        Text(source == 'atta'
                            ? "Запуски ${m['starts'] ?? '—'} · Досмотры ${m['completions'] ?? '—'}"
                            : "Запросы ${m['hits'] ?? '—'} · Отрисовки ${m['hits_render'] ?? '—'} · Fill Rate ${m['fillrate'] ?? '—'} · Доход ${m['partner_wo_nds'] ?? '—'}")
                      ]);
                }))
      ]
    ]);
  }
}
