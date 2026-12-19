import 'automation_screen.dart';
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:atta/src/features/listings/photo_viewer_screen.dart';
import 'package:provider/provider.dart';
import 'package:atta/src/features/profile/seller_public_profile_screen.dart';
import 'package:atta/src/services/profile_service.dart';
import 'package:atta/src/services/auth_service.dart';
import 'package:atta/src/services/support_service.dart';
import 'package:atta/src/utils/app_snackbar.dart';
import 'package:atta/src/utils/ru_phone.dart';
import 'package:atta/src/widgets/media_preview_box.dart';

String _ticketUserId(Map<String, dynamic> ticket) {
  const candidates = <String>[
    'uid',
    'user_id',
    'userId',
    'requesterId',
    'requester_id',
    'customerId',
    'customer_id',
    'createdById',
    'created_by_id',
    'authorId',
    'author_id',
  ];
  for (final key in candidates) {
    final value = (ticket[key] ?? '').toString().trim();
    if (value.isNotEmpty) {
      return value;
    }
  }
  return '';
}

String _ticketDisplayName(Map<String, dynamic> ticket) {
  final direct = _firstNonEmpty(ticket, const <String>[
    'name',
    'display_name',
    'displayName',
    'username',
    'user_name',
  ]);
  if (direct.isNotEmpty && direct.toLowerCase() != 'null') {
    return direct;
  }

  final user = ticket['user'];
  if (user is Map) {
    final nested = _firstNonEmpty(
      user.cast<dynamic, dynamic>().map(
            (key, value) => MapEntry(key.toString(), value),
          ),
      const <String>[
        'name',
        'display_name',
        'displayName',
        'username',
        'user_name',
      ],
    );
    if (nested.isNotEmpty && nested.toLowerCase() != 'null') {
      return nested;
    }
  }

  final phone = _firstNonEmpty(ticket, const <String>[
    'phone',
    'normalized_phone',
    'normalizedPhone',
    'user_phone',
    'userPhone',
  ]);
  final phoneDisplay = _maskedPhone(phone);
  if (phoneDisplay.isNotEmpty) {
    return phoneDisplay;
  }

  if (user is Map) {
    final userMap = user.cast<dynamic, dynamic>().map(
          (key, value) => MapEntry(key.toString(), value),
        );
    final nestedPhone = _firstNonEmpty(userMap, const <String>[
      'phone',
      'normalized_phone',
      'normalizedPhone',
    ]);
    final nestedPhoneDisplay = _maskedPhone(nestedPhone);
    if (nestedPhoneDisplay.isNotEmpty) {
      return nestedPhoneDisplay;
    }
  }

  return 'Пользователь';
}

String _firstNonEmpty(Map<String, dynamic> source, List<String> keys) {
  for (final key in keys) {
    final value = (source[key] ?? '').toString().trim();
    if (value.isNotEmpty && value.toLowerCase() != 'null') {
      return value;
    }
  }
  return '';
}

String _maskedPhone(String raw) {
  final formatted = formatRussianPhone(raw).trim();
  final digits = formatted.replaceAll(RegExp(r'\D'), '');
  if (digits.length < 6) {
    return '';
  }
  if (digits.length == 11 && digits.startsWith('7')) {
    return '+7 ${digits.substring(1, 4)} *** ** ${digits.substring(9)}';
  }
  return '${digits.substring(0, 3)}***${digits.substring(digits.length - 2)}';
}

class AdminSupportTab extends StatefulWidget {
  const AdminSupportTab({super.key});

  @override
  State<AdminSupportTab> createState() => _AdminSupportTabState();
}

class _AdminSupportTabState extends State<AdminSupportTab> {
  final ScrollController _scrollController = ScrollController();
  bool _loadingMore = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_maybeLoadMore);
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_maybeLoadMore)
      ..dispose();
    super.dispose();
  }

  void _maybeLoadMore() {
    if (!_scrollController.hasClients || _loadingMore) return;
    if (_scrollController.position.extentAfter > 500) return;
    final support = context.read<SupportService>();
    if (!support.canLoadMoreAdminTickets) return;
    unawaited(_loadMore());
  }

  Future<void> _loadMore() async {
    if (_loadingMore) return;
    setState(() => _loadingMore = true);
    try {
      await context.read<SupportService>().loadMoreAdminTickets();
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  void _openUserProfile(BuildContext context, String uid) {
    if (uid.trim().isEmpty) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SellerPublicProfileScreen(sellerId: uid),
      ),
    );
  }

  Future<void> _hideTicket(
    BuildContext context, {
    required Map<String, dynamic> ticket,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Удалить переписку из списка поддержки?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );

    if (confirmed != true || !context.mounted) {
      return;
    }

    final ticketId = (ticket['id'] ?? '').toString().trim();
    final updatedAt = (ticket['updated_at'] ?? '').toString().trim();
    if (ticketId.isEmpty || updatedAt.isEmpty) {
      showAppSnack(
        context,
        'Не удалось скрыть переписку. Попробуйте ещё раз.',
        isError: true,
      );
      return;
    }

    try {
      await context.read<SupportService>().hideAdminTicket(
            ticketId: ticketId,
            updatedAt: updatedAt,
          );
      if (!context.mounted) return;
      showAppSnack(context, 'Переписка скрыта');
    } catch (_) {
      if (!context.mounted) return;
      showAppSnack(
        context,
        'Не удалось скрыть переписку. Попробуйте ещё раз.',
        isError: true,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final support = context.read<SupportService>();

    return StreamBuilder<List<Map<String, dynamic>>>(
      stream: support.streamTicketsForAdmin(),
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          return Center(child: Text('Ошибка: ${snap.error}'));
        }

        final docs = snap.data ?? [];
        if (docs.isEmpty) {
          return const Center(child: Text('Пока нет обращений'));
        }

        return ListView.separated(
          controller: _scrollController,
          padding: const EdgeInsets.all(12),
          itemCount: docs.length + (_loadingMore ? 1 : 0),
          separatorBuilder: (_, __) => const SizedBox(height: 10),
          itemBuilder: (_, i) {
            if (_loadingMore && i == docs.length) {
              return const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Center(
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              );
            }
            final data = docs[i];

            final uid = _ticketUserId(data);
            final name = _ticketDisplayName(data);
            final last = (data['last_message'] ?? '').toString();
            final unreadForAdmin = data['unread_for_admin'] == true;
            final accessRecovery = data['category'] == 'access_recovery';

            return ListTile(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              tileColor: Theme.of(context).colorScheme.surfaceContainerHighest,
              leading: Icon(
                Icons.support_agent,
                color: unreadForAdmin
                    ? Colors.red
                    : Theme.of(context).colorScheme.primary,
              ),
              title: Text(
                accessRecovery ? 'Восстановление доступа · $name' : name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                last.isEmpty ? 'Нет сообщений' : last,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (uid.isNotEmpty)
                    IconButton(
                      tooltip: 'Профиль пользователя',
                      icon: const Icon(Icons.person_outline),
                      onPressed: () => _openUserProfile(context, uid),
                    ),
                  const Icon(Icons.chevron_right),
                ],
              ),
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => AdminTicketScreen(
                      ticketId: data['id'].toString(),
                      titleName: name,
                      userUid: uid,
                    ),
                  ),
                );
              },
              onLongPress: () => _hideTicket(context, ticket: data),
            );
          },
        );
      },
    );
  }
}

class AdminTicketScreen extends StatefulWidget {
  final String ticketId;
  final String titleName;
  final String userUid;

  const AdminTicketScreen({
    super.key,
    required this.ticketId,
    required this.titleName,
    required this.userUid,
  });

  @override
  State<AdminTicketScreen> createState() => _AdminTicketScreenState();
}

class _AdminTicketScreenState extends State<AdminTicketScreen> {
  final TextEditingController _text = TextEditingController();
  Stream<List<Map<String, dynamic>>>? _messagesStream;
  bool _sending = false;
  bool _openingProfile = false;
  static const List<String> _ruMonthsGenitive = <String>[
    'января',
    'февраля',
    'марта',
    'апреля',
    'мая',
    'июня',
    'июля',
    'августа',
    'сентября',
    'октября',
    'ноября',
    'декабря',
  ];

  Future<void> _openUserProfile() async {
    if (_openingProfile) return;

    final userUid = widget.userUid.trim();
    if (userUid.isEmpty) {
      showAppSnack(
        context,
        'Не удалось открыть профиль пользователя',
        isError: true,
      );
      return;
    }

    _openingProfile = true;
    if (mounted) {
      setState(() {});
    }
    try {
      final row = await context.read<ProfileService>().getProfile(userUid);
      if (!mounted) return;
      if (row.isEmpty) {
        showAppSnack(
          context,
          'Профиль пользователя недоступен',
          isError: true,
        );
        return;
      }

      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => SellerPublicProfileScreen(
            sellerId: userUid,
            showAdminFields: true,
            titleText: 'Профиль пользователя',
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      showAppSnack(
        context,
        'Не удалось открыть профиль пользователя',
        isError: true,
      );
    } finally {
      _openingProfile = false;
      if (mounted) {
        setState(() {});
      }
    }
  }

  /// Короткие названия + длинный текст (вставляем в поле без автоотправки).
  bool _instant = false;
  String _prefsKey = 'atta.replies';
  final List<Map<String, String>> _quickReplies = [
    {
      'label': 'Приветствие',
      'text': 'Здравствуйте! 👋 Спасибо за обращение в поддержку. Мы получили ваше сообщение и уже начали разбираться. '
          'Пожалуйста, подождите немного — мы ответим вам здесь, как только появится информация.',
    },
    {
      'label': 'На проверке',
      'text': 'Мы передали ваш вопрос на проверку и уточнение. ✅ '
          'Обычно это занимает немного времени. Если понадобятся детали — мы обязательно напишем вам в этом чате.',
    },
    {
      'label': 'Нужны детали',
      'text': 'Чтобы быстрее помочь, уточните, пожалуйста:\n'
          '1) что именно не работает/что произошло,\n'
          '2) на каком устройстве (Android/iPhone),\n'
          '3) можно ли скриншот.\n'
          'После этого мы сразу продолжим проверку.',
    },
    {
      'label': 'Решено',
      'text':
          'Готово ✅ Мы исправили/проверили ситуацию. Пожалуйста, попробуйте ещё раз. '
              'Если проблема повторится — напишите нам сюда, мы сразу продолжим.',
    },
    {
      'label': 'На модерации',
      'text':
          'Здравствуйте! 👋 Ваше объявление находится на модерации. После проверки и одобрения оно автоматически появится в приложении ATTA. Благодарим за ожидание!',
    },
    {
      'label': 'Добавить авто',
      'text':
          'Здравствуйте! Чтобы разместить автомобиль в ATTA, выполните следующие шаги.\n\n1. Откройте «Мои объявления» и нажмите «+».\n2. Выберите «Транспорт» → «Легковые автомобили».\n3. Укажите марку, модель, год и характеристики.\n4. Добавьте фотографии, описание, город, цену и контактные данные.\n5. Нажмите «Опубликовать».\n\nПосле одобрения объявление появится в ленте. Если возникнут сложности, напишите, на каком шаге остановились.'
    },
    {
      'label': 'Разместить',
      'text':
          'Откройте «Мои объявления» → «+». Выберите категорию и подкатегорию, заполните обязательные поля, добавьте фотографии и нажмите «Опубликовать».'
    },
    {
      'label': 'Изменить объявление',
      'text':
          'В разделе «Мои объявления» откройте нужное объявление, выберите редактирование и сохраните изменения. Объявление может вернуться на проверку.'
    },
    {
      'label': 'Отклонено',
      'text':
          'Откройте объявление в разделе «Мои объявления» и проверьте причину отклонения. Исправьте указанные данные и отправьте объявление повторно. Если причина непонятна, пришлите скриншот.'
    },
    {
      'label': 'Фото',
      'text':
          'Проверьте доступ ATTA к фотографиям в настройках телефона и подключение к интернету. Попробуйте загрузить одно фото. Если ошибка повторится, пришлите скриншот.'
    },
    {
      'label': 'Код входа',
      'text':
          'Проверьте номер телефона и доступность сети. Дождитесь окончания таймера и запросите код ещё раз. Никому не сообщайте код, даже поддержке.'
    },
  ];

  @override
  void initState() {
    super.initState();
    _prefsKey =
        'atta.replies.${context.read<AuthService?>()?.currentUser?.uid ?? "admin"}';
    unawaited(_restoreReplies());
    _messagesStream = context.read<SupportService>().streamAdminMessages(
          widget.ticketId,
        );

    // Помечаем как прочитанный админом при открытии
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final support = context.read<SupportService>();
      try {
        await support.markReadByAdmin(widget.ticketId);
      } catch (_) {}
    });
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send(String text) async {
    final t = text.trim();
    if (t.isEmpty) return;

    final support = context.read<SupportService>();

    setState(() => _sending = true);
    try {
      await support.adminReply(
        ticketId: widget.ticketId,
        text: t,
      );
      if (mounted && _text.text.trim() == t) _text.clear();
    } catch (e) {
      if (!mounted) return;
      showAppSnack(context, 'Ошибка отправки: $e', isError: true);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _restoreReplies() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    final saved = prefs.getStringList(_prefsKey);
    setState(() {
      _instant = prefs.getBool('$_prefsKey.instant') ?? false;
      if (saved != null) {
        _quickReplies
          ..clear()
          ..addAll(
              saved.map((v) => Map<String, String>.from(jsonDecode(v) as Map)));
      }
    });
  }

  Future<void> _saveReplies() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
        _prefsKey, _quickReplies.map(jsonEncode).toList());
    await prefs.setBool('$_prefsKey.instant', _instant);
  }

  Future<void> _editReply([Map<String, String>? item]) async {
    var label = item?['label'] ?? '', body = item?['text'] ?? '';
    final action = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
                title: Text(item == null ? 'Новый шаблон' : 'Изменить шаблон'),
                content: SingleChildScrollView(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                  TextFormField(
                      initialValue: label,
                      onChanged: (v) => label = v,
                      maxLength: 32,
                      decoration: const InputDecoration(labelText: 'Кнопка')),
                  TextFormField(
                      initialValue: body,
                      onChanged: (v) => body = v,
                      minLines: 3,
                      maxLines: 8,
                      maxLength: 1500,
                      decoration: const InputDecoration(labelText: 'Ответ')),
                ])),
                actions: [
                  if (item != null)
                    TextButton(
                        onPressed: () => Navigator.pop(ctx, 'delete'),
                        child: const Text('Удалить')),
                  TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Отмена')),
                  FilledButton(
                      onPressed: () {
                        if (label.trim().isNotEmpty && body.trim().isNotEmpty) {
                          Navigator.pop(ctx, 'save');
                        }
                      },
                      child: const Text('Сохранить'))
                ]));
    if (action == null || !mounted) return;
    setState(() {
      if (action == 'delete') {
        _quickReplies.remove(item);
        return;
      }
      final value = {'label': label.trim(), 'text': body.trim()};
      if (item == null) {
        _quickReplies.add(value);
      } else {
        item.addAll(value);
      }
    });
    await _saveReplies();
  }

  void _applyQuickReply(String value) {
    if (_instant && _text.text.isEmpty) {
      unawaited(_send(value));
      return;
    }
    if (_text.text.isNotEmpty) {
      value = '${_text.text}\n$value';
    }
    _text.text = value;
    _text.selection = TextSelection.fromPosition(
      TextPosition(offset: _text.text.length),
    );
    setState(() {});
  }

  bool _canManageMessage(Map<String, dynamic> message) {
    final currentUid =
        context.read<AuthService?>()?.currentUser?.uid.trim() ?? '';
    return currentUid.isNotEmpty &&
        (message['sender'] ?? '').toString() == 'admin' &&
        (message['sender_user_id'] ?? '').toString() == currentUid &&
        (message['deleted_at'] ?? '').toString().trim().isEmpty &&
        (message['local_status'] ?? '').toString().trim().isEmpty;
  }

  Future<void> _editMessage(Map<String, dynamic> message) async {
    var draft = (message['text'] ?? '').toString();
    final value = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Изменить сообщение'),
        content: TextFormField(
          initialValue: draft,
          autofocus: true,
          minLines: 2,
          maxLines: 6,
          onChanged: (value) => draft = value,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(draft),
            child: const Text('Сохранить'),
          ),
        ],
      ),
    );
    if (!mounted || value == null || value.trim().isEmpty) {
      return;
    }
    try {
      await context.read<SupportService>().editAdminMessage(
            ticketId: widget.ticketId,
            messageId: (message['id'] ?? '').toString(),
            text: value,
          );
    } catch (error) {
      if (mounted) {
        showAppSnack(context, 'Не удалось изменить сообщение: $error',
            isError: true);
      }
    }
  }

  Future<void> _deleteMessage(Map<String, dynamic> message) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Удалить сообщение?'),
        content: const Text(
            'У пользователя вместо текста появится «Сообщение удалено». '),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      return;
    }
    try {
      await context.read<SupportService>().deleteAdminMessage(
            ticketId: widget.ticketId,
            messageId: (message['id'] ?? '').toString(),
          );
    } catch (error) {
      if (mounted) {
        showAppSnack(context, 'Не удалось удалить сообщение: $error',
            isError: true);
      }
    }
  }

  Future<void> _showMessageActions(Map<String, dynamic> message) async {
    if (!_canManageMessage(message)) return;
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Изменить'),
              onTap: () => Navigator.of(sheetContext).pop('edit'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: const Text('Удалить'),
              onTap: () => Navigator.of(sheetContext).pop('delete'),
            ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    if (action == 'edit') await _editMessage(message);
    if (action == 'delete') await _deleteMessage(message);
  }

  DateTime _parseCreatedAt(dynamic raw) {
    if (raw is DateTime) return raw.toLocal();
    final parsed = DateTime.tryParse((raw ?? '').toString());
    return (parsed ?? DateTime.now()).toLocal();
  }

  String _formatTime(DateTime dt) {
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  String _formatCenterDate(DateTime dt) {
    final month = _ruMonthsGenitive[dt.month - 1];
    return '${dt.day} $month ${dt.year}';
  }

  bool _isSameDay(DateTime a, DateTime b) {
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }

  void _openImage(String imageUrl) {
    final url = imageUrl.trim();
    if (url.isEmpty) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PhotoViewerScreen(photoUrls: [url]),
      ),
    );
  }

  Widget _messageImage(String imageUrl) {
    return GestureDetector(
      onTap: () => _openImage(imageUrl),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: AspectRatio(
          aspectRatio: 1,
          child: MediaPreviewBox(
            imageUrl: imageUrl,
            categoryHint: 'support',
            borderRadius: 0,
            errorLabel: 'Фото недоступно',
            listingLoadingPlaceholder: true,
          ),
        ),
      ),
    );
  }

  Widget _buildQuickReplies() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: _quickReplies.map((q) {
          final label = q['label'] ?? 'Ответ';
          final text = q['text'] ?? '';

          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: OutlinedButton(
              onLongPress: _sending ? null : () => _editReply(q),
              onPressed: _sending ? null : () => _applyQuickReply(text),
              child: Text(label),
            ),
          );
        }).toList(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        actions: [
          PopupMenuButton<String>(
              tooltip: 'Настройки ответов',
              onSelected: (value) {
                if (value == 'new') _editReply();
                if (value == 'auto') {
                  Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) =>
                              const AutomationScreen(greeting: true)));
                }
                if (value == 'instant') {
                  setState(() => _instant = !_instant);
                  unawaited(_saveReplies());
                }
              },
              itemBuilder: (_) => [
                    const PopupMenuItem(
                        value: 'auto', child: Text('Автоответ поддержки')),
                    const PopupMenuItem(
                        value: 'new', child: Text('Добавить шаблон')),
                    CheckedPopupMenuItem(
                        value: 'instant',
                        checked: _instant,
                        child: const Text('Отправлять одним нажатием')),
                    const PopupMenuItem(
                        enabled: false,
                        child: Text(
                            'Удерживайте шаблон для правки. Шаблоны сохраняются на этом телефоне.')),
                  ])
        ],
        title: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: _openUserProfile,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  widget.titleName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 6),
              Icon(
                Icons.open_in_new,
                size: 18,
                color: _openingProfile
                    ? Theme.of(context).colorScheme.outline
                    : null,
              ),
            ],
          ),
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: StreamBuilder<List<Map<String, dynamic>>>(
              stream: _messagesStream,
              builder: (context, snap) {
                if (snap.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snap.hasError) {
                  return Center(child: Text('Ошибка: ${snap.error}'));
                }

                final items = snap.data ?? [];
                if (items.isEmpty) {
                  return const Center(child: Text('Нет сообщений'));
                }

                return ListView.builder(
                  reverse: true,
                  padding: const EdgeInsets.all(12),
                  itemCount: items.length,
                  itemBuilder: (_, i) {
                    final m = items[i];
                    final sender = (m['sender'] ?? '').toString();
                    final text = (m['text'] ?? '').toString();
                    final imageUrl = (m['image_url'] ?? '').toString().trim();
                    final isAdmin = sender == 'admin';
                    final deleted =
                        (m['deleted_at'] ?? '').toString().trim().isNotEmpty;
                    final edited =
                        (m['edited_at'] ?? '').toString().trim().isNotEmpty;
                    final read =
                        (m['read_at'] ?? '').toString().trim().isNotEmpty;
                    final failed =
                        (m['local_status'] ?? '').toString() == 'failed';
                    final createdAt = _parseCreatedAt(m['created_at']);
                    final nextCreatedAt = i + 1 < items.length
                        ? _parseCreatedAt(items[i + 1]['created_at'])
                        : null;
                    final showDateDivider = nextCreatedAt == null ||
                        !_isSameDay(createdAt, nextCreatedAt);

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (showDateDivider)
                          Padding(
                            padding: const EdgeInsets.only(top: 8, bottom: 8),
                            child: Center(
                              child: Text(
                                _formatCenterDate(createdAt),
                                style: Theme.of(context)
                                    .textTheme
                                    .labelMedium
                                    ?.copyWith(
                                      color:
                                          Theme.of(context).colorScheme.outline,
                                    ),
                              ),
                            ),
                          ),
                        Align(
                          alignment: isAdmin
                              ? Alignment.centerRight
                              : Alignment.centerLeft,
                          child: GestureDetector(
                            onLongPress: _canManageMessage(m)
                                ? () => _showMessageActions(m)
                                : null,
                            child: Container(
                              margin: const EdgeInsets.symmetric(vertical: 4),
                              padding:
                                  EdgeInsets.all(imageUrl.isEmpty ? 10 : 6),
                              constraints: const BoxConstraints(maxWidth: 320),
                              decoration: BoxDecoration(
                                color: isAdmin
                                    ? Theme.of(context)
                                        .colorScheme
                                        .primaryContainer
                                    : Theme.of(context)
                                        .colorScheme
                                        .surfaceContainerHighest,
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  if (m['auto_reply'] == true)
                                    const Text('Автоответ',
                                        style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600)),
                                  if (imageUrl.isNotEmpty)
                                    _messageImage(imageUrl),
                                  if (deleted)
                                    const Align(
                                      alignment: Alignment.centerLeft,
                                      child: Text(
                                        'Сообщение удалено',
                                        style: TextStyle(
                                            fontStyle: FontStyle.italic),
                                      ),
                                    )
                                  else if (text.trim().isNotEmpty) ...[
                                    if (imageUrl.isNotEmpty)
                                      const SizedBox(height: 8),
                                    Align(
                                      alignment: Alignment.centerLeft,
                                      child: Padding(
                                        padding: EdgeInsets.symmetric(
                                          horizontal: imageUrl.isEmpty ? 0 : 6,
                                        ),
                                        child: Text(text),
                                      ),
                                    ),
                                  ],
                                  const SizedBox(height: 4),
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (failed)
                                        Text(
                                          'Не отправлено · ',
                                          style: Theme.of(context)
                                              .textTheme
                                              .labelSmall
                                              ?.copyWith(
                                                  color: Theme.of(context)
                                                      .colorScheme
                                                      .error),
                                        ),
                                      if (edited && !deleted)
                                        Text(
                                          'Изменено · ',
                                          style: Theme.of(context)
                                              .textTheme
                                              .labelSmall,
                                        ),
                                      Text(
                                        _formatTime(createdAt),
                                        style: Theme.of(context)
                                            .textTheme
                                            .labelSmall
                                            ?.copyWith(
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .outline,
                                            ),
                                      ),
                                      if (isAdmin && !failed) ...[
                                        const SizedBox(width: 4),
                                        Tooltip(
                                            message: read
                                                ? 'Просмотрено ${DateTime.tryParse(m["read_at"].toString())?.toLocal().toString().split(".").first ?? ""}'
                                                : 'Отправлено',
                                            child: Icon(
                                              m['local_status'] == 'pending'
                                                  ? Icons.schedule
                                                  : read
                                                      ? Icons.done_all
                                                      : Icons.done,
                                              size: 16,
                                              color: read
                                                  ? Theme.of(context)
                                                      .colorScheme
                                                      .primary
                                                  : Theme.of(context)
                                                      .colorScheme
                                                      .outline,
                                            )),
                                      ],
                                    ],
                                  ),
                                  if (failed)
                                    TextButton(
                                      onPressed: () => context
                                          .read<SupportService>()
                                          .retryMessage(
                                            ticketId: widget.ticketId,
                                            messageId:
                                                (m['id'] ?? '').toString(),
                                          ),
                                      child: const Text('Повторить'),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                );
              },
            ),
          ),

          if (_instant)
            const Text('Быстрые ответы отправляются сразу',
                style: TextStyle(fontSize: 12)),
          // ===== БЫСТРЫЕ ОТВЕТЫ =====
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
              child: _buildQuickReplies(),
            ),
          ),

          // ===== ПОЛЕ ВВОДА + ОТПРАВКА =====
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _text,
                      decoration: const InputDecoration(
                        hintText: 'Ответ...',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      minLines: 1,
                      maxLines: 4,
                      onSubmitted: (_) => _sending ? null : _send(_text.text),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    icon: const Icon(Icons.send),
                    onPressed: _sending ? null : () => _send(_text.text),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
