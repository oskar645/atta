import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../services/admin_service.dart';
import '../../utils/moscow_calendar.dart';
import 'raffle_date_picker.dart';

class AdminRaffleRegistrationsScreen extends StatefulWidget {
  const AdminRaffleRegistrationsScreen({super.key});

  @override
  State<AdminRaffleRegistrationsScreen> createState() =>
      _AdminRaffleRegistrationsScreenState();
}

class _AdminRaffleRegistrationsScreenState
    extends State<AdminRaffleRegistrationsScreen> {
  static const _pageSize = 50;
  final _number = TextEditingController();
  DateTimeRange? _range;
  String? _asOf;
  int _start = 1;
  int _total = 0;
  bool _busy = false;
  bool _copying = false;
  String? _error;
  List<Map<String, dynamic>> _items = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load(1);
    });
  }

  @override
  void dispose() {
    _number.dispose();
    super.dispose();
  }

  Future<Map<String, dynamic>> _request(
      AdminService admin, int start, int limit) {
    final range = _range;
    return admin.raffleRegistrations(
      from: range == null
          ? null
          : moscowDateStartUtc(range.start).toIso8601String(),
      to: range == null ? null : moscowDateEndUtc(range.end).toIso8601String(),
      asOf: _asOf,
      start: start,
      limit: limit,
    );
  }

  List<Map<String, dynamic>> _rows(Map<String, dynamic> response) =>
      (response['items'] as List)
          .map((item) => Map<String, dynamic>.from(item as Map))
          .toList();

  Future<void> _load(int start) async {
    if (_busy || _copying) return;
    final admin = context.read<AdminService>();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await _request(admin, start, _pageSize);
      if (!mounted) return;
      setState(() {
        _asOf = result['asOf'] as String;
        _total = (result['total'] as num).toInt();
        _items = _rows(result);
        _start = start;
      });
    } catch (_) {
      if (mounted) setState(() => _error = 'Не удалось загрузить список.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _setRange(DateTimeRange? range) {
    if (_busy || _copying) return;
    setState(() {
      _range = range;
      _asOf = null;
      _items = [];
      _total = 0;
      _start = 1;
    });
    _number.clear();
    _load(1);
  }

  Future<void> _chooseDates() async {
    final now = DateTime.now();
    final last = DateTime(now.year, now.month, now.day + 1);
    final start = await showRaffleDatePicker(
      context,
      initialDate: _range?.start ?? now,
      firstDate: DateTime(2000),
      lastDate: last,
      title: 'Период регистрации · начало',
    );
    if (!mounted || start == null) return;
    final end = await showRaffleDatePicker(
      context,
      initialDate: _range?.end ?? now,
      firstDate: start,
      lastDate: last,
      title: 'Период регистрации · окончание',
    );
    if (mounted && end != null) {
      _setRange(DateTimeRange(start: start, end: end));
    }
  }

  void _find() {
    final number = int.tryParse(_number.text.trim());
    if (number == null || number < 1 || number > _total) {
      _notice('Введите номер от 1 до $_total.');
      return;
    }
    _load(number);
  }

  void _notice(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  String _date(dynamic value) {
    final parsed = DateTime.tryParse('$value');
    return parsed == null
        ? ''
        : MaterialLocalizations.of(context).formatCompactDate(
            parsed.toUtc().add(const Duration(hours: 3)),
          );
  }

  Future<void> _copyAll() async {
    if (_busy || _copying || _total == 0) return;
    final admin = context.read<AdminService>();
    final text = StringBuffer('№\tИмя\tEmail\tТелефон\tРегистрация (МСК)\n');
    setState(() => _copying = true);
    try {
      final total = _total;
      for (var start = 1; start <= total; start += 1000) {
        final response = await _request(admin, start, 1000);
        if (!mounted) return;
        final rows = _rows(response);
        final expected = (total - start + 1).clamp(0, 1000);
        if (response['total'] != total || rows.length != expected) {
          throw StateError('The registration list changed during export');
        }
        for (final row in rows) {
          text.writeln([
            row['number'],
            row['name'],
            row['email'],
            row['phone'],
            _date(row['createdAt']),
          ].map(_clipboardCell).join('\t'));
        }
      }
      await Clipboard.setData(ClipboardData(text: text.toString()));
      if (mounted) _notice('Скопировано участников: $total.');
    } catch (_) {
      if (mounted) {
        _notice('Не удалось скопировать список. Обновите его и повторите.');
      }
    } finally {
      if (mounted) setState(() => _copying = false);
    }
  }

  static String _clipboardCell(Object? value) {
    final cell =
        (value ?? '').toString().replaceAll(RegExp(r'[\t\r\n]'), ' ').trim();
    return RegExp(r'^[=+\-@]').hasMatch(cell) ? "'$cell" : cell;
  }

  @override
  Widget build(BuildContext context) {
    final disabled = _busy || _copying;
    final range = _range;
    final last = _start + _items.length - 1;
    final style = Theme.of(context).textTheme.bodySmall;
    final dates = MaterialLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('По регистрации')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilterChip(
                      label: const Text('За всё время'),
                      selected: range == null,
                      onSelected: disabled ? null : (_) => _setRange(null),
                    ),
                    OutlinedButton.icon(
                      onPressed: disabled ? null : _chooseDates,
                      icon: const Icon(Icons.date_range_outlined),
                      label: Text(range == null
                          ? 'Выбрать даты'
                          : '${dates.formatCompactDate(range.start)} — ${dates.formatCompactDate(range.end)}'),
                    ),
                    TextButton(
                      onPressed: disabled ? null : () => _setRange(_range),
                      child: const Text('Обновить список'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: disabled || _total == 0 || _error != null
                          ? null
                          : _copyAll,
                      icon: const Icon(Icons.copy_outlined),
                      label: Text(_copying ? 'Копируем…' : 'Скопировать всех'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text('Всего участников: $_total · даты по Москве'),
                const SizedBox(height: 8),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 350),
                  child: TextField(
                    controller: _number,
                    enabled: !disabled && _total > 0,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    onSubmitted: (_) => _find(),
                    decoration: InputDecoration(
                      labelText: 'Номер участника',
                      isDense: true,
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(
                        tooltip: 'Найти участника',
                        onPressed: disabled || _total == 0 ? null : _find,
                        icon: const Icon(Icons.search),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (disabled) const LinearProgressIndicator(),
          if (_error case final error?)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(error,
                  style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
          Expanded(
            child: _items.isEmpty && !disabled
                ? const Center(child: Text('Нет участников за этот период'))
                : ListView.separated(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: _items.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (_, index) {
                      final row = _items[index];
                      final contacts = [row['email'], row['phone']]
                          .whereType<String>()
                          .where((value) => value.isNotEmpty)
                          .join(' · ');
                      final name = (row['name'] as String?)?.trim() ?? '';
                      return ListTile(
                        dense: true,
                        leading: Text('№ ${row['number']}', style: style),
                        title:
                            SelectableText(name.isEmpty ? 'Без имени' : name),
                        subtitle: SelectableText(
                          [
                            if (contacts.isNotEmpty) contacts,
                            _date(row['createdAt'])
                          ].join('\n'),
                          style: style,
                        ),
                      );
                    },
                  ),
          ),
          if (_items.isNotEmpty)
            SafeArea(
              top: false,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    tooltip: 'Предыдущая страница',
                    onPressed: disabled || _start <= 1
                        ? null
                        : () => _load((_start - _pageSize).clamp(1, _start)),
                    icon: const Icon(Icons.chevron_left),
                  ),
                  Text('$_start–$last из $_total'),
                  IconButton(
                    tooltip: 'Следующая страница',
                    onPressed: disabled || last >= _total
                        ? null
                        : () => _load(last + 1),
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
