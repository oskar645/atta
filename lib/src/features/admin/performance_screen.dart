import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../performance/feed_performance.dart';

class PerformanceScreen extends StatefulWidget {
  const PerformanceScreen({super.key});
  @override
  State<PerformanceScreen> createState() => _PerformanceScreenState();
}

class _PerformanceScreenState extends State<PerformanceScreen> {
  late Map<String, String> sections;
  late String report;
  late Map<String, double> slow;
  void snapshot() {
    sections = performance.sections;
    report = performance.report;
    slow = performance.slowFractions;
  }

  @override
  void initState() {
    super.initState();
    snapshot();
  }

  void change({bool reset = false}) {
    setState(() {
      performance.control(pause: !reset && !performance.paused, reset: reset);
      snapshot();
    });
  }

  Future<void> copy(String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Отчёт скопирован')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
        appBar: AppBar(title: const Text('Производительность')),
        body: !performance.enabled
            ? const SizedBox.shrink()
            : ListView(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 48),
                children: [
                    Text(
                        performance.paused
                            ? 'Замер остановлен'
                            : 'Замер продолжится при возврате к ленте, поиску, категории или объявлению.',
                        style: theme.textTheme.bodyMedium),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                        onPressed: () => copy(report),
                        icon: const Icon(Icons.copy_rounded),
                        label: const Text('Скопировать отчёт')),
                    Wrap(alignment: WrapAlignment.spaceEvenly, children: [
                      TextButton(
                          onPressed: change,
                          child: Text(performance.paused
                              ? 'Продолжить'
                              : 'Остановить')),
                      TextButton(
                          onPressed: () => change(reset: true),
                          child: const Text('Новый замер')),
                    ]),
                    for (final entry in sections.entries)
                      Card(
                          child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(children: [
                                      if (slow[entry.key]
                                          case final ratio?) ...[
                                        Icon(Icons.circle,
                                            size: 10,
                                            color: ratio < .01
                                                ? Colors.green
                                                : ratio < .05
                                                    ? Colors.orange
                                                    : theme.colorScheme.error),
                                        const SizedBox(width: 8),
                                      ],
                                      Expanded(
                                          child: Text(entry.key,
                                              style: theme.textTheme.titleMedium
                                                  ?.copyWith(
                                                      color: theme.colorScheme
                                                          .primary))),
                                    ]),
                                    const SizedBox(height: 6),
                                    Text(
                                        entry.value.isEmpty
                                            ? 'Нет данных'
                                            : entry.value,
                                        style: const TextStyle(
                                            height: 1.55,
                                            fontFeatures: [
                                              FontFeature.tabularFigures()
                                            ])),
                                  ]))),
                    const Padding(
                        padding: EdgeInsets.all(12),
                        child: Text(
                            'Цвет по доле медленных кадров: зелёный до 1%, оранжевый от 1%, красный от 5%. FPS оценён по интервалам до 100 мс. Медленный кадр — UI или растеризация превысили бюджет экрана. P95 и P99 показывают время, в которое уложились 95% и 99% кадров, с округлением вверх до 500 мс. Совпадение с рекламой не доказывает причину задержки.')),
                    if (performance.previousReport.isNotEmpty)
                      ExpansionTile(
                          title: const Text('Предыдущий запуск'),
                          children: [
                            SelectableText(performance.previousReport),
                            TextButton(
                                onPressed: () =>
                                    copy(performance.previousReport),
                                child:
                                    const Text('Скопировать предыдущий отчёт'))
                          ]),
                  ]));
  }
}
