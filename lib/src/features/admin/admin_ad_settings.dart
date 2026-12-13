import 'ad_report.dart';
import 'package:atta/src/services/api/api_client.dart';
import 'package:atta/src/services/auth/token_storage.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

class AdminAdSettings extends StatefulWidget {
  const AdminAdSettings({super.key});
  @override
  State<AdminAdSettings> createState() => _Settings();
}

class _Settings extends State<AdminAdSettings>
    with AutomaticKeepAliveClientMixin {
  final api = ApiClient(tokenStorage: TokenStorage());
  static const path = '/admin/advertising';
  Map? data;
  Map get config => data!['config'];
  bool busy = false, review = false;
  String? error;
  @override
  bool get wantKeepAlive => true;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load({bool save = false, bool stop = false}) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (save || stop) {
        final current =
            stop ? await api.get(path, authorized: true) as Map : data!;
        final result = await api.post(path, authorized: true, body: {
          'version': current['version'],
          'config': {...current['config'], if (stop) 'external': false},
          'confirmReview': !stop && review
        });
        data = {...current, ...result as Map};
        review = false;
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text(
                  stop ? 'Внешняя реклама отключена' : 'Настройки сохранены')));
        }
      } else {
        data = await api.get(path, authorized: true) as Map;
        review = false;
      }
    } catch (_) {
      error =
          'Не удалось выполнить запрос. Проверьте поля и обновите данные перед повтором.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> stop() async {
    if (await showDialog<bool>(
                context: context,
                builder: (c) => AlertDialog(
                        title: const Text('Отключить всю внешнюю рекламу?'),
                        content: const Text(
                            'Несохранённые изменения будут сброшены.'),
                        actions: [
                          TextButton(
                              onPressed: () => Navigator.pop(c, false),
                              child: const Text('Отмена')),
                          FilledButton(
                              onPressed: () => Navigator.pop(c, true),
                              child: const Text('Отключить'))
                        ])) ==
            true &&
        mounted) {
      await load(stop: true);
    }
  }

  Widget toggle(String key, String label, [Map? target]) {
    final map = target ?? config;
    return SwitchListTile.adaptive(
        title: Text(label),
        value: map[key],
        onChanged: (v) => setState(() => map[key] = v));
  }

  Widget number(String key, String title, int min, int max) => ListTile(
      title: Text(title),
      trailing: DropdownButton<int>(
          value: config[key],
          items: [
            for (int i = min; i <= max; i++)
              DropdownMenuItem(value: i, child: Text('$i'))
          ],
          onChanged: (v) => setState(() => config[key] = v)));
  Widget source(String title, [int? i]) => ListTile(
      title: Text(title),
      trailing: DropdownButton<String>(
          value: i == null ? config['top'] : config['slides'][i],
          items: [
            for (final e in {
              'house': 'Баннер ATTA',
              if (i != null) 'video': 'Видео ATTA',
              'yandex': 'РСЯ',
              'off': 'Выкл.'
            }.entries)
              DropdownMenuItem(value: e.key, child: Text(e.value))
          ],
          onChanged: (v) => setState(() {
                if (i == null) {
                  config['top'] = v;
                } else {
                  config['slides'][i] = v;
                }
              })));
  Widget section(String title, List<Widget> children) => Card(
      elevation: 0,
      child: ExpansionTile(
          title: Text(title),
          maintainState: true,
          childrenPadding: const EdgeInsets.all(12),
          children: children));
  Widget stats(String label, Map m) {
    final n = m['views'] as int;
    final ctr = n == 0 ? '—' : '${(100 * m['clicks'] / n).toStringAsFixed(2)}%';
    return ListTile(
        title: Text(label),
        subtitle: Text('Показы $n · Клики ${m['clicks']} · CTR $ctr'));
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Center(
        child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 820),
            child: Column(children: [
              if (busy) const LinearProgressIndicator(),
              if (error != null)
                Text(error!,
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error)),
              Row(children: [
                IconButton(
                    tooltip: 'Загрузить сохранённые настройки',
                    onPressed: busy ? null : () => load(),
                    icon: const Icon(Icons.refresh)),
                const Spacer(),
                if (data != null)
                  FilledButton(
                      onPressed: busy ? null : () => load(save: true),
                      child: const Text('Сохранить'))
              ]),
              if (data != null)
                Expanded(
                    child: AbsorbPointer(
                        absorbing: busy,
                        child: ListView(
                            key: ObjectKey(data),
                            padding: const EdgeInsets.all(8),
                            children: [
                              ListTile(
                                  title:
                                      Text('Конфигурация №${data!['version']}'),
                                  subtitle: const Text(
                                      'РСЯ 8.7.0 · Верхний блок работает только с ATTA. Для внешней рекламы нужна разрешённая сборка и проверка ограничений.')),
                              OutlinedButton.icon(
                                  onPressed: stop,
                                  icon: const Icon(Icons.power_settings_new),
                                  style: OutlinedButton.styleFrom(
                                      foregroundColor:
                                          Theme.of(context).colorScheme.error),
                                  label:
                                      const Text('Отключить внешнюю рекламу')),
                              section('Рекламные места', [
                                toggle('house', 'Собственные баннеры'),
                                toggle('rotate', 'Автосмена баннеров'),
                                toggle('video', 'Автозапуск видео'),
                                toggle('loop', 'Повтор видео'),
                                source('Верхний'),
                                for (int i = 0; i < 3; i++)
                                  source('Позиция ${i + 1}', i)
                              ]),
                              section('Нативная реклама', [
                                toggle('home', 'Главная'),
                                toggle('category', 'Категории'),
                                toggle('search', 'Поиск'),
                                number('interval', 'Интервал', 5, 50),
                                number('perSession', 'За сессию', 1, 100),
                                number('perScreen', 'На экране', 1, 2),
                                number('requests', 'Запросов в минуту', 1, 60),
                                TextFormField(
                                    initialValue: config['excluded'].join(', '),
                                    decoration: const InputDecoration(
                                        labelText:
                                            'Исключённые категории (ID через запятую)'),
                                    onChanged: (v) => config['excluded'] = v
                                        .split(',')
                                        .map((s) => s.trim())
                                        .where((s) => s.isNotEmpty)
                                        .toSet()
                                        .toList())
                              ]),
                              section('Рекламные сети · Яндекс РСЯ', [
                                toggle('external', 'Внешняя реклама'),
                                toggle('yandex', 'Яндекс'),
                                toggle('test', 'Тестовый режим'),
                                number('rollout', 'Охват, %', 0, 100),
                                TextFormField(
                                    initialValue: '${config['minBuild']}',
                                    keyboardType: TextInputType.number,
                                    decoration: const InputDecoration(
                                        labelText: 'Минимальный номер сборки'),
                                    onChanged: (v) =>
                                        config['minBuild'] = int.tryParse(v)),
                                for (final os in ['ios', 'android']) ...[
                                  toggle(
                                      'enabled',
                                      os == 'ios' ? 'iOS' : 'Android',
                                      config[os]),
                                  for (final slot in {
                                    'top': 'Верхний',
                                    'carousel': 'Под категориями',
                                    'home': 'Главная',
                                    'category': 'Категории'
                                  }.entries)
                                    TextFormField(
                                        initialValue: config[os][slot.key],
                                        autocorrect: false,
                                        decoration: InputDecoration(
                                            labelText:
                                                '${slot.value} · Ad Unit ID',
                                            hintText: 'R-M-…'),
                                        onChanged: (v) =>
                                            config[os][slot.key] = v.trim())
                                ]
                              ]),
                              section(
                                  'Аналитика ATTA · текущие записи за всё время',
                                  [
                                    stats('Верхние баннеры', data!['top']),
                                    stats('Под категориями', data!['feed'])
                                  ]),
                              section('Статистика по дням', [AdReport(api)]),
                              section('Безопасность рекламы', [
                                const Text(
                                    'В кабинете РСЯ проверьте запреты на видео, казино, азартные игры, букмекеров, ставки, контент 18+, алкоголь, табак, электронные сигареты, сомнительные финансы, мошенничество и другие запрещённые темы. Для отдельного объявления добавьте домен или приложение в блокировки.'),
                                TextButton(
                                    onPressed: () => launchUrl(Uri.parse(
                                        'https://partner.yandex.ru/')),
                                    child: const Text('Кабинет РСЯ')),
                                CheckboxListTile(
                                    value: review,
                                    onChanged: (v) =>
                                        setState(() => review = v == true),
                                    title: const Text(
                                        'Подтверждаю ручную проверку'),
                                    subtitle: Text(config['reviewedAt'] ??
                                        'Нет подтверждения'))
                              ]),
                              section('Диагностика', [
                                Text(
                                    'OAuth: ${data!['tokenConfigured'] ? 'задан, требуется проверка' : 'не настроен'}\nProduction на сервере: ${data!['production'] ? 'разрешён' : 'запрещён'}\nИзменено: ${data!['created'] ?? 'нет изменений'}')
                              ]),
                            ])))
            ])));
  }
}
