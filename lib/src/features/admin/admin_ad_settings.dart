import '../../advertising/ad_diagnostics.dart';
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../../services/api/api_exception.dart';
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
  bool draft = false;
  String endpoint = path;
  static const draftKey = 'atta.adSettings.draft.v1';

  Future<Map> readSettings() async {
    try {
      return await api.get(endpoint, authorized: true) as Map;
    } on ApiException catch (e) {
      if (!e.isNotFound || endpoint != path) rethrow;
      endpoint = '/admin/feed-ads/settings';
      return await api.get(endpoint, authorized: true) as Map;
    }
  }

  Map initialDraft() => {
        'external': false,
        'yandex': false,
        'test': true,
        'house': true,
        'video': false,
        'loop': false,
        'rotate': false,
        'top': 'house',
        'slides': ['house', 'house', 'house'],
        'home': false,
        'category': false,
        'search': false,
        'interval': 5,
        'perSession': 10,
        'perScreen': 1,
        'requests': 10,
        'rollout': 0,
        'minBuild': 1,
        'excluded': [],
        'carouselEnabled': false,
        'houseShare': 50,
        for (final os in ['ios', 'android'])
          os: {
            'enabled': false,
            'top': '',
            'carousel': '',
            'home': '',
            'category': ''
          }
      };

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
      if (save && draft) {
        final prefs = await SharedPreferences.getInstance();
        if (!await prefs.setString(draftKey, jsonEncode(config))) {
          throw StateError('draft');
        }
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Черновик сохранён на устройстве')));
        }
        return;
      }
      if (save || stop) {
        final current = stop ? await readSettings() : data!;
        final result = await api.post(endpoint, authorized: true, body: {
          'version': current['version'],
          'config': {...current['config'], if (stop) 'external': false},
          'confirmReview': !stop && review
        });
        data = {...current, ...result as Map};
        if (!stop) {
          await (await SharedPreferences.getInstance()).remove(draftKey);
        }
        review = false;
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text(
                  stop ? 'Внешняя реклама отключена' : 'Настройки сохранены')));
        }
      } else {
        endpoint = path;
        final saved = await readSettings();
        data = saved;
        draft = false;
        final prefs = await SharedPreferences.getInstance();
        final pending = prefs.getString(draftKey);
        if (pending != null &&
            mounted &&
            saved['config']['houseShare'] != null) {
          final restore = await showDialog<bool>(
              context: context,
              builder: (c) => AlertDialog(
                      title: const Text('Открыть местный черновик?'),
                      content: const Text(
                          'Проверьте настройки перед сохранением на сервере. Внешняя реклама в черновике выключена.'),
                      actions: [
                        TextButton(
                            onPressed: () => Navigator.pop(c, false),
                            child: const Text('Серверные настройки')),
                        TextButton(
                            onPressed: () => Navigator.pop(c, true),
                            child: const Text('Черновик'))
                      ]));
          if (restore == true) {
            saved['config'] = {
              ...saved['config'] as Map,
              ...jsonDecode(pending) as Map,
              'external': false,
              'test': true
            };
          }
        }
        review = false;
      }
    } on ApiException catch (e) {
      if (e.isNotFound && !save && !stop && data == null) {
        final prefs = await SharedPreferences.getInstance();
        final pending = prefs.getString(draftKey);
        draft = true;
        data = {
          'config': pending == null ? initialDraft() : jsonDecode(pending)
        };
      } else {
        error = switch (e.statusCode) {
          404 => 'Серверное управление рекламой пока недоступно.',
          409 => 'Настройки изменились. Обновите данные.',
          401 || 403 => 'Проверьте права администратора.',
          400 => 'Проверьте идентификаторы блоков и значения настроек.',
          _ => 'Не удалось связаться с сервером. Повторите позже.'
        };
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
              if (i != null || config['top'] == 'yandex')
                'yandex': i == null ? 'ATTA (старый режим)' : 'РСЯ',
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
                      child: Text(draft ? 'Сохранить черновик' : 'Сохранить'))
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
                                  title: Text(draft
                                      ? 'Сервер пока недоступен. Изменения действуют только в черновике на этом устройстве.'
                                      : 'Конфигурация №${data!['version']}'),
                                  subtitle: const Text(
                                      'РСЯ 8.7.0 · Верхний блок работает только с ATTA. Для внешней рекламы нужна разрешённая сборка и проверка ограничений.')),
                              if (!draft)
                                OutlinedButton.icon(
                                    onPressed: stop,
                                    icon: const Icon(Icons.power_settings_new),
                                    style: OutlinedButton.styleFrom(
                                        foregroundColor: Theme.of(context)
                                            .colorScheme
                                            .error),
                                    label: const Text(
                                        'Отключить внешнюю рекламу')),
                              section('Рекламные места', [
                                toggle('house', 'Собственные баннеры'),
                                if (config['houseShare'] is int) ...[
                                  toggle('carouselEnabled',
                                      'Яндекс под категориями'),
                                  ListTile(
                                      title: Text(
                                          "ATTA ${config['houseShare']}% · Яндекс ${100 - config['houseShare']}%"),
                                      subtitle: Slider(
                                          value: (config['houseShare'] as int)
                                              .toDouble(),
                                          max: 100,
                                          divisions: 100,
                                          onChanged: (v) => setState(() =>
                                              config['houseShare'] =
                                                  v.round()))),
                                ],
                                toggle('rotate', 'Автосмена баннеров'),
                                const Text(
                                    'Смена баннеров ATTA и переходы между ATTA и РСЯ работают, пока блок виден. Обновление внутри РСЯ зависит от Яндекса. Потяните ленту вниз для ручного обновления. Если предыдущий запрос завершён и лимит не исчерпан, ATTA запрашивает баннер при каждом обновлении. Яндекс может вернуть тот же материал.'),
                                toggle('video', 'Автозапуск видео'),
                                toggle('loop', 'Повтор видео'),
                                source('Верхний'),
                                for (int i = 0; i < 3; i++)
                                  source('Позиция ${i + 1}', i)
                              ]),
                              if (!draft &&
                                  config['external'] == true &&
                                  config['test'] == false)
                                const Text(
                                    'При изменении платформы или ID заново подтвердите ручную проверку. Иначе сервер приостановит показ.'),
                              section('Нативная реклама', [
                                toggle('home', 'Главная'),
                                toggle('category', 'Категории'),
                                toggle('search', 'Поиск'),
                                number('interval', 'Интервал', 5, 50),
                                const Text(
                                    'Интервал учитывает рекламную карточку. Лимиты экрана и сессии имеют приоритет. Бюджет запросов общий с баннером.'),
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
                              if (!draft)
                                section(
                                    'Аналитика ATTA · текущие записи за всё время',
                                    [
                                      stats('Верхние баннеры', data!['top']),
                                      stats('Под категориями', data!['feed'])
                                    ]),
                              if (!draft)
                                section('Статистика по дням', [AdReport(api)]),
                              section('Медиация Яндекса', [
                                const ListTile(
                                  title: Text('VK Реклама'),
                                  subtitle: Text(
                                      'Адаптер VK не установлен. Для баннера нужны блоки VK для iOS и Android и их привязка к баннерам в РСЯ. Нативные карточки в списке поддерживаемых форматов адаптера отсутствуют.'),
                                ),
                                TextButton(
                                    onPressed: () => launchUrl(Uri.parse(
                                        'https://partner.yandex.ru/v2/inapp/app/')),
                                    child:
                                        const Text('Открыть приложения в РСЯ')),
                              ]),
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
                              if (!draft)
                                ListTile(
                                  leading:
                                      const Icon(Icons.monitor_heart_outlined),
                                  title: const Text('Диагностика'),
                                  subtitle: const Text(
                                      'Сохранённые настройки и статус отчётов'),
                                  trailing: const Icon(Icons.chevron_right),
                                  onTap: () => Navigator.of(context)
                                      .push(MaterialPageRoute<void>(
                                    builder: (_) => _Diagnostics(api, endpoint),
                                  )),
                                ),
                            ])))
            ])));
  }
}

class _Diagnostics extends StatefulWidget {
  const _Diagnostics(this.api, this.endpoint);
  final String endpoint;
  final ApiClient api;
  @override
  State<_Diagnostics> createState() => _DiagnosticsState();
}

class _DiagnosticsState extends State<_Diagnostics> {
  Future<List<Map>> read() async {
    final settings =
        await widget.api.get(widget.endpoint, authorized: true) as Map;
    try {
      final report = await widget.api
          .get('${_Settings.path}/report', authorized: true) as Map;
      return [settings, report];
    } catch (_) {
      return [
        settings,
        {'status': 'Отчёт ATTA недоступен'}
      ];
    }
  }

  late Future<List<Map>> result = read();
  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('Диагностика рекламы'), actions: [
        IconButton(
            tooltip: 'Обновить',
            icon: const Icon(Icons.refresh),
            onPressed: () => setState(() => result = read()))
      ]),
      body: FutureBuilder<List<Map>>(
          future: result,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return const Center(
                  child: Text('Не удалось получить конфигурацию'));
            }
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            final data = snapshot.requireData.first,
                report = snapshot.requireData.last;
            final c = data['config'] as Map;
            Widget row(String title, String value) =>
                ListTile(title: Text(title), subtitle: Text(value));
            final local = AdDiagnostics.instance;
            return ListView(children: [
              if (AdDiagnostics.enabled) ...[
                FutureBuilder<String>(
                    future: local.today(),
                    builder: (_, totals) => row(
                        'Яндекс · сегодня на этом iPhone',
                        totals.data ??
                            (totals.hasError ? 'Нет данных' : 'Загрузка…'))),
                row('На этом телефоне',
                    'С момента запуска приложения. Данные остаются на телефоне. Показы SDK не означают начисление дохода.'),
                row('Баннер под категориями',
                    '${local.banner}\nПолучено ${local.bannerLoads} · Ручных запросов ${local.manualRequests}\n${local.bannerStatus}'),
                row('Карточки · Главная', local.home.summary),
                row('Карточки · Категории', local.category.summary),
              ],
              row('Конфигурация №${data['version']}',
                  data['created'] ?? 'Исходные значения'),
              row(
                  'Внешняя реклама',
                  c['external'] != true || c['yandex'] != true
                      ? 'Выключена'
                      : c['test'] == true
                          ? 'Только для тестовых сборок'
                          : data['production'] != true ||
                                  c['reviewedAt'] == null ||
                                  c['rollout'] == 0
                              ? 'Показ заблокирован условиями допуска'
                              : 'Разрешена сервером с версии сборки ${c['minBuild']}'),
              row('Режим', c['test'] == true ? 'Тестовый' : 'Обычный'),
              row('Production на сервере',
                  data['production'] == true ? 'Разрешён' : 'Запрещён'),
              row('Yandex Mobile Ads · Flutter 8.7.0', 'Версии в этой сборке'),
              for (final os in ['ios', 'android'])
                row(
                    os == 'ios' ? 'iOS 8.7.1' : 'Android 8.7.0',
                    c[os]['enabled'] == true
                        ? 'Платформа разрешена'
                        : 'Платформа отключена'),
              row(
                  'OAuth',
                  data['tokenConfigured'] == true
                      ? 'Задан, требуется проверка'
                      : 'Не настроен'),
              row('Последний ответ синхронизации',
                  report['status'] ?? 'Нет данных'),
              row('Последнее обновление данных РСЯ',
                  report['last'] ?? 'Нет данных'),
            ]);
          }));
}
