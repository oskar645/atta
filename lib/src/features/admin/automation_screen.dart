import 'package:flutter/material.dart';
import '../../services/api/api_client.dart';
import '../../services/api/api_exception.dart';
import '../../services/auth/token_storage.dart';
import '../listings/listing_detail_screen.dart';

class AutomationScreen extends StatefulWidget {
  const AutomationScreen({super.key, this.greeting = false});
  final bool greeting;
  @override
  State<AutomationScreen> createState() => _AutomationScreenState();
}

class _AutomationScreenState extends State<AutomationScreen> {
  static final api = ApiClient(tokenStorage: TokenStorage());
  final text = TextEditingController();
  String get path =>
      '/admin/automation/${widget.greeting ? 'greeting' : 'moderation'}';
  bool needsUpdate = false;
  String mode = 'off';
  bool busy = false, online = false, enabled = false;
  List rows = [];
  String filter = 'all';
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  Future<void> load([Map<String, dynamic>? value]) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final data = (value == null
          ? await api.get(path, authorized: true)
          : await api.post(path, authorized: true, body: value)) as Map;
      if (!mounted) return;
      if (widget.greeting) {
        enabled = data['enabled'] as bool;
        text.text = data['text'] as String;
      } else {
        mode = data['mode'] as String;
        rows = data['items'] as List;
      }
      online = true;
      if (value != null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Настройки сохранены')));
      }
    } catch (error) {
      needsUpdate = error is ApiException && error.isNotFound;
      online = false;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> select(String next) async {
    if (next == mode) return;
    if (next == 'auto') {
      final yes = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
                  title: const Text('Включить автопубликацию?'),
                  content: const Text(
                      'Новые объявления, прошедшие текстовые правила, будут опубликованы без просмотра фотографий человеком. Система может ошибаться.'),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('Отмена')),
                    FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('Включить'))
                  ]));
      if (yes != true || !mounted) return;
    }
    await load({'mode': next});
  }

  @override
  Widget build(BuildContext context) {
    final editable = online && !busy;
    final filtered = rows.where((r) =>
        filter == 'all' ||
        (filter == 'approved'
            ? r['decision']['approved'] == true
            : (r['decision']['reason'] ?? '') != ''));
    return Scaffold(
        appBar: AppBar(
            title: Text(widget.greeting ? 'Автоответ' : 'Автомодерация'),
            actions: [
              IconButton(
                  onPressed: busy ? null : () => load(),
                  icon: const Icon(Icons.refresh),
                  tooltip: 'Обновить')
            ]),
        body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
            children: [
              if (busy) const LinearProgressIndicator(),
              if (!online && !busy)
                Card(
                    child: ListTile(
                        leading: const Icon(Icons.cloud_off_outlined),
                        title: Text(needsUpdate
                            ? 'Требуется обновление сервера'
                            : 'Настройки сервера недоступны'),
                        subtitle: Text(needsUpdate
                            ? 'Сейчас доступен только просмотр. Рабочие настройки не изменены.'
                            : 'Проверьте соединение и повторите попытку.'))),
              if (widget.greeting) ...[
                SwitchListTile.adaptive(
                    title: const Text('Приветствие поддержки'),
                    subtitle: const Text(
                        'Один раз после первого сообщения в новом обращении'),
                    value: enabled,
                    onChanged:
                        editable ? (v) => setState(() => enabled = v) : null),
                TextField(
                    controller: text,
                    enabled: editable,
                    maxLength: 1000,
                    minLines: 4,
                    maxLines: 10,
                    decoration: const InputDecoration(
                        labelText: 'Текст автоответа',
                        border: OutlineInputBorder())),
                FilledButton(
                    onPressed: editable
                        ? () {
                            if (text.text.trim().isNotEmpty) {
                              load({
                                'enabled': enabled,
                                'text': text.text.trim()
                              });
                            }
                          }
                        : null,
                    child: const Text('Сохранить')),
              ] else ...[
                const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                        'Только новые объявления. Проверяются текст, категория, данные автора и наличие фото. Содержимое фото не анализируется. Сомнительные объявления остаются в обычной очереди.')),
                for (final entry in const {
                  'off': ('Выключено', 'Все решения принимает модератор'),
                  'observe': (
                    'Наблюдение',
                    'Показывать рекомендации без публикации'
                  ),
                  'auto': (
                    'Автоматически',
                    'Публиковать только прошедшие проверку'
                  )
                }.entries)
                  Card(
                      child: ListTile(
                          enabled: editable,
                          onTap: () => select(entry.key),
                          leading: Icon(
                              online && mode == entry.key
                                  ? Icons.radio_button_checked
                                  : Icons.radio_button_off,
                              color: online && mode == entry.key
                                  ? Theme.of(context).colorScheme.primary
                                  : null),
                          title: Text(entry.value.$1),
                          subtitle: Text(entry.value.$2))),
                const SizedBox(height: 18),
                Text('История проверок',
                    style: Theme.of(context).textTheme.titleLarge),
                Wrap(spacing: 6, children: [
                  for (final f in const {
                    'all': 'Последние 100',
                    'approved': 'Одобрены',
                    'manual': 'Вручную'
                  }.entries)
                    ChoiceChip(
                        label: Text(f.value),
                        selected: filter == f.key,
                        onSelected: (_) => setState(() => filter = f.key))
                ]),
                if (filtered.isEmpty && online)
                  const ListTile(title: Text('Нет проверок')),
                for (final row in filtered)
                  ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(row['title'].toString()),
                      subtitle: Text(
                          '${row["decision"]["approved"] == true ? "Одобрено автоматически" : row["decision"]["reason"] == "" ? "Рекомендовано одобрить" : row["decision"]["reason"]}\n${DateTime.tryParse(row["at"].toString())?.toLocal().toString().split(".").first ?? ""}'),
                      onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (_) => ListingDetailScreen(
                                  listingId: row['id'],
                                  trackUsageAnalytics: false)))),
              ]
            ]));
  }
}
