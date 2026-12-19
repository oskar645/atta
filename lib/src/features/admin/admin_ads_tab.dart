import '../../services/banner_image_preparation.dart';
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:http/http.dart' as http;
import '../../utils/media_url.dart';
import 'top_banner_preview.dart';
import 'dart:ui' as ui;

import 'package:atta/src/theme/action_button_colors.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:atta/src/models/feed_ad.dart';
import 'package:atta/src/services/feed_ads_service.dart';
import 'package:atta/src/utils/app_snackbar.dart';
import 'package:atta/src/widgets/feed_ad_banner.dart';

const String _feedAdRecommendedImageSizeLabel =
    'Рекомендуемый размер: 1600 × 552 px';

class AdminAdsTab extends StatefulWidget {
  const AdminAdsTab({super.key});

  @override
  State<AdminAdsTab> createState() => _AdminAdsTabState();
}

class _AdminAdsTabState extends State<AdminAdsTab> {
  late Future<List<FeedAd>> _adsFuture;

  @override
  void initState() {
    super.initState();
    _adsFuture = context.read<FeedAdsService>().loadAllAds();
  }

  void _refreshAds() {
    if (!mounted) return;
    setState(() {
      _adsFuture = context.read<FeedAdsService>().loadAllAds();
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<FeedAd>>(
      future: _adsFuture,
      builder: (context, snap) {
        if (snap.hasError) {
          return Center(child: Text('Ошибка загрузки рекламы: ${snap.error}'));
        }
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }

        final items = snap.data!;

        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Реклама в ленте',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
                  ),
                ),
                FilledButton.icon(
                  onPressed: () => _openCreateDialog(context),
                  icon: const Icon(Icons.add),
                  label: const Text('Добавить'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              'Одновременно можно включить до трёх баннеров. Позиции определяются порядком, затем временем активации. Для видеоролика выберите источник «Видео ATTA» в управлении.',
              style: TextStyle(color: Theme.of(context).colorScheme.outline),
            ),
            const SizedBox(height: 8),
            Text(
              'После сохранения новая реклама остается выключенной. Чтобы показать ее на главной, нажмите «Включить» в карточке.',
              style: TextStyle(
                color: Theme.of(context).colorScheme.primary,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 16),
            if (items.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child:
                      Text('Рекламы пока нет. Можно добавить баннер вручную.'),
                ),
              ),
            for (final ad in items) ...[
              _AdCard(ad: ad, onChanged: _refreshAds),
              const SizedBox(height: 12),
            ],
          ],
        );
      },
    );
  }

  Future<void> _openCreateDialog(BuildContext context) async {
    final changed = await showDialog<bool>(
      context: context,
      builder: (_) => const _AdEditorDialog(),
    );
    if (changed == true) _refreshAds();
  }
}

class _AdCard extends StatelessWidget {
  final FeedAd ad;
  final VoidCallback onChanged;

  const _AdCard({
    required this.ad,
    required this.onChanged,
  });

  String _metricValue(num value, {int fractionDigits = 0}) {
    if (fractionDigits == 0) return value.toStringAsFixed(0);
    return value.toStringAsFixed(fractionDigits);
  }

  String _statusLabel() {
    if (ad.campaign['archived'] == true) return 'Архив';
    if (ad.isActive && !ad.isExpired && !ad.isVisibleNow) {
      return 'Запланирована';
    }
    if (ad.isVisibleNow) return 'Активна';
    if (ad.isExpired) return 'Срок закончился';
    if (ad.isActive && ad.expiresAt == null) return 'Активна без срока';
    return 'Выключена';
  }

  Color _statusColor(BuildContext context) {
    if (ad.isVisibleNow) return Colors.green;
    if (ad.isExpired) return Colors.orange;
    return Theme.of(context).colorScheme.outline;
  }

  @override
  Widget build(BuildContext context) {
    final ads = context.read<FeedAdsService>();
    final expiresAt = ad.expiresAt?.toLocal();
    final activatedAt = ad.activatedAt?.toLocal();

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FeedAdBanner(
              ad: ad,
              showBadge: true,
              onTap: ad.hasLink
                  ? () async {
                      final uri = Uri.tryParse(ad.targetUrl);
                      if (uri == null ||
                          !uri.hasScheme ||
                          !uri.hasAuthority ||
                          (uri.scheme != 'http' && uri.scheme != 'https')) {
                        return;
                      }
                      try {
                        await launchUrl(
                          uri,
                          mode: LaunchMode.externalApplication,
                        );
                      } catch (_) {}
                    }
                  : null,
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _MetaPill(
                  label: _statusLabel(),
                  color: _statusColor(context),
                ),
                _MetaPill(label: '${ad.durationDays} дн.'),
                if (activatedAt != null)
                  _MetaPill(
                    label:
                        'Старт ${activatedAt.day.toString().padLeft(2, '0')}.${activatedAt.month.toString().padLeft(2, '0')}.${activatedAt.year}',
                  ),
                if (expiresAt != null)
                  _MetaPill(
                    label:
                        'До ${expiresAt.day.toString().padLeft(2, '0')}.${expiresAt.month.toString().padLeft(2, '0')}.${expiresAt.year}',
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _MetaPill(label: 'Показы ${_metricValue(ad.impressionCount)}'),
                _MetaPill(label: 'Клики ${_metricValue(ad.clickCount)}'),
                _MetaPill(
                  label:
                      'CTR ${_metricValue(ad.ctrPercent, fractionDigits: 1)}%',
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Показы считаются примерно по появлению баннера в ленте, клики по нажатию на баннер.',
              style: TextStyle(color: Theme.of(context).colorScheme.outline),
            ),
            const SizedBox(height: 10),
            if (ad.targetUrl.trim().isNotEmpty)
              SelectableText(
                ad.targetUrl,
                style: TextStyle(color: Theme.of(context).colorScheme.primary),
              ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonalIcon(
                  style: AttaActionButtonColors.tonalStyle(context),
                  onPressed: ad.campaign['archived'] == true || ad.isVisibleNow
                      ? null
                      : () async {
                          try {
                            await ads.activateAd(ad.id);
                            onChanged();
                            if (!context.mounted) return;
                            showAppSnack(context, 'Реклама включена');
                          } catch (e) {
                            if (!context.mounted) return;
                            showAppSnack(context, 'Ошибка: $e', isError: true);
                          }
                        },
                  icon: const Icon(Icons.play_arrow),
                  label: Text(ad.isVisibleNow ? 'Включена' : 'Включить'),
                ),
                OutlinedButton.icon(
                  onPressed: ad.isActive
                      ? () async {
                          try {
                            await ads.deactivateAd(ad.id);
                            onChanged();
                            if (!context.mounted) return;
                            showAppSnack(context, 'Реклама выключена');
                          } catch (e) {
                            if (!context.mounted) return;
                            showAppSnack(context, 'Ошибка: $e', isError: true);
                          }
                        }
                      : null,
                  icon: const Icon(Icons.pause),
                  label: const Text('Выключить'),
                ),
                OutlinedButton.icon(
                  onPressed: () async {
                    final changed = await showDialog<bool>(
                      context: context,
                      builder: (_) => _AdEditorDialog(
                        existing: ad,
                        onUploadedImage: onChanged,
                      ),
                    );
                    if (changed == true) onChanged();
                  },
                  icon: const Icon(Icons.edit),
                  label: const Text('Изменить'),
                ),
                OutlinedButton.icon(
                    onPressed: () async {
                      final saved = await showDialog<bool>(
                          context: context,
                          builder: (_) => _AdEditorDialog(copy: ad));
                      if (saved == true) onChanged();
                    },
                    icon: const Icon(Icons.copy),
                    label: const Text('Дублировать')),
                OutlinedButton.icon(
                  onPressed: () async {
                    final shouldDelete = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: const Text('Удалить рекламу'),
                        content: const Text('Запись будет удалена полностью.'),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx, false),
                            child: const Text('Отмена'),
                          ),
                          FilledButton(
                            onPressed: () => Navigator.pop(ctx, true),
                            child: const Text('Удалить'),
                          ),
                        ],
                      ),
                    );
                    if (shouldDelete != true || !context.mounted) return;
                    try {
                      await ads.deleteAd(ad.id);
                      onChanged();
                      if (!context.mounted) return;
                      showAppSnack(context, 'Реклама удалена');
                    } catch (e) {
                      if (!context.mounted) return;
                      showAppSnack(context, 'Ошибка: $e', isError: true);
                    }
                  },
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('Удалить'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MetaPill extends StatelessWidget {
  final String label;
  final Color? color;

  const _MetaPill({
    required this.label,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final bg = (color ?? Theme.of(context).colorScheme.surfaceContainerHighest)
        .withValues(alpha: color == null ? 1 : 0.12);
    final fg = color ?? Theme.of(context).colorScheme.onSurfaceVariant;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: fg),
      ),
    );
  }
}

class _AdEditorDialog extends StatefulWidget {
  final FeedAd? existing;
  final FeedAd? copy;
  final VoidCallback? onUploadedImage;

  const _AdEditorDialog({
    this.existing,
    this.copy,
    this.onUploadedImage,
  });

  @override
  State<_AdEditorDialog> createState() => _AdEditorDialogState();
}

class _AdEditorDialogState extends State<_AdEditorDialog> {
  static const List<int> _durations = [1, 2, 5, 10, 15, 20, 30];
  final ImagePicker _picker = ImagePicker();

  FeedAd? get seed => widget.existing ?? widget.copy;
  late final Map<String, dynamic> campaign = {
    ...?seed?.campaign,
    if (widget.copy != null) ...{
      'archived': false,
      'erid': '',
      'start': null,
      'end': null
    }
  };
  Future<void> dates() async {
    final now = DateTime.now();
    final period = await showDateRangePicker(
        context: context,
        firstDate: DateTime(now.year, now.month, now.day),
        lastDate: DateTime(now.year + 5));
    if (period == null || !mounted) return;
    setState(() {
      campaign['start'] = period.start.toUtc().toIso8601String();
      campaign['end'] =
          DateTime(period.end.year, period.end.month, period.end.day + 1)
              .toUtc()
              .toIso8601String();
    });
  }

  late final TextEditingController _titleCtrl =
      TextEditingController(text: seed?.title ?? '');
  late final TextEditingController _imageCtrl =
      TextEditingController(text: seed?.imageUrl ?? '');
  late final TextEditingController _linkCtrl =
      TextEditingController(text: seed?.targetUrl ?? '');
  late int _durationDays = seed?.durationDays ?? 10;
  bool _saving = false;
  bool _uploadingImage = false;
  _EditedAdImage? _pendingImage;

  @override
  void dispose() {
    _titleCtrl.dispose();
    _imageCtrl.dispose();
    _linkCtrl.dispose();
    super.dispose();
  }

  Future<void> _video() async {
    final ads = context.read<FeedAdsService>();
    setState(() => _uploadingImage = true);
    try {
      final file = await _picker.pickVideo(source: ImageSource.gallery);
      if (file == null) return;
      if (await file.length() > 20 * 1024 * 1024) throw StateError('Размер');
      final url = await ads.prepareVideo(await file.readAsBytes());
      if (mounted) {
        setState(() {
          _pendingImage = null;
          _imageCtrl.text = url;
        });
      }
    } catch (_) {
      if (mounted) {
        showAppSnack(context,
            'Не удалось подготовить MP4. Проверьте формат, размер и доступность сервера.',
            isError: true);
      }
    } finally {
      if (mounted) setState(() => _uploadingImage = false);
    }
  }

  Future<void> _save() async {
    final title = _titleCtrl.text.trim();
    final imageUrl = _imageCtrl.text.trim();
    final targetUrl = _linkCtrl.text.trim();
    final pendingImage = _pendingImage;
    final existingTargetUrl = widget.existing?.targetUrl.trim();
    final targetUrlChanged =
        widget.existing == null || targetUrl != (existingTargetUrl ?? '');

    if (imageUrl.isEmpty && pendingImage == null) {
      showAppSnack(context, 'Укажи ссылку на картинку', isError: true);
      return;
    }

    if (imageUrl.isNotEmpty) {
      final imageUri = Uri.tryParse(imageUrl);
      if (imageUri == null || !(imageUri.hasScheme && imageUri.hasAuthority)) {
        showAppSnack(context, 'Ссылка на картинку некорректна', isError: true);
        return;
      }
    }

    if (targetUrlChanged && targetUrl.isNotEmpty) {
      final targetUri = Uri.tryParse(targetUrl);
      if (targetUri == null ||
          !targetUri.hasScheme ||
          !targetUri.hasAuthority ||
          (targetUri.scheme != 'http' && targetUri.scheme != 'https')) {
        showAppSnack(context, 'Ссылка перехода некорректна', isError: true);
        return;
      }
    }

    final ads = context.read<FeedAdsService>();
    setState(() => _saving = true);
    try {
      final upload = pendingImage == null
          ? null
          : await prepareBannerUpload(pendingImage.bytes);
      if (widget.existing == null) {
        final draft = FeedAd.createDraft(
          title: title,
          imageUrl: imageUrl,
          targetUrl: targetUrl,
          durationDays: _durationDays,
        );
        final saved = await ads.createAdWithImage(
          ad: draft.copyWith(campaign: campaign),
          imageBytes: upload?.bytes,
          imageContentType: upload?.type ?? 'image/jpeg',
        );
        _imageCtrl.text = saved.imageUrl;
      } else {
        await ads.updateAdWithImage(
          adId: widget.existing!.id,
          campaign: campaign,
          title: title,
          imageUrl: imageUrl,
          targetUrl: targetUrlChanged ? targetUrl : null,
          durationDays: _durationDays,
          imageBytes: upload?.bytes,
          imageContentType: upload?.type ?? 'image/jpeg',
        );
      }
      if (!mounted) return;
      Navigator.pop(context, true);
      showAppSnack(context,
          widget.existing == null ? 'Реклама добавлена' : 'Реклама обновлена');
    } catch (e) {
      if (!mounted) return;
      showAppSnack(context, 'Ошибка: $e', isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _adjustImage() async {
    setState(() => _uploadingImage = true);
    try {
      final source = _pendingImage?.bytes ??
          await loadBannerPhoto(_imageCtrl.text.trim(), 'feed-ads');
      if (!mounted) return;
      final bytes =
          await cropBannerPhoto(context, source, feedAdBannerAspectRatio);
      if (bytes == null || !mounted) return;
      setState(() {
        _pendingImage = _EditedAdImage(bytes: bytes, contentType: 'image/png');
        _imageCtrl.clear();
      });
    } catch (_) {
      if (mounted) {
        showAppSnack(context, 'Не удалось открыть изображение', isError: true);
      }
    } finally {
      if (mounted) setState(() => _uploadingImage = false);
    }
  }

  Future<void> _pickAndUploadImage(ImageSource source) async {
    final picked = await _picker.pickImage(source: source);
    if (picked == null || !mounted) return;

    try {
      final bytes = await picked.readAsBytes();
      if (!mounted) return;
      final edited = await Navigator.of(context).push<_EditedAdImage>(
        MaterialPageRoute(
          builder: (_) => _AdImageEditorScreen(initialBytes: bytes),
          fullscreenDialog: true,
        ),
      );
      if (edited == null || !mounted) return;

      if (widget.existing == null) {
        _pendingImage = edited;
        _imageCtrl.clear();
        setState(() {});
        showAppSnack(context, 'Картинка будет загружена при сохранении');
        return;
      }

      _pendingImage = edited;
      _imageCtrl.clear();
      setState(() {});
      showAppSnack(context, 'Картинка будет заменена при сохранении');
    } catch (e) {
      if (!mounted) return;
      showAppSnack(context, 'Не удалось загрузить картинку: $e', isError: true);
    } finally {
      if (mounted) setState(() => _uploadingImage = false);
    }
  }

  Future<void> _showImageSourcePicker() async {
    await showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.photo_library_outlined),
                title: const Text('Выбрать из галереи'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _pickAndUploadImage(ImageSource.gallery);
                },
              ),
              ListTile(
                leading: const Icon(Icons.photo_camera_outlined),
                title: const Text('Снять на камеру'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _pickAndUploadImage(ImageSource.camera);
                },
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final preview = FeedAd.createDraft(
      title: _titleCtrl.text.trim(),
      imageUrl: _imageCtrl.text.trim(),
      targetUrl: _linkCtrl.text.trim(),
      durationDays: _durationDays,
    );

    return AlertDialog(
      title:
          Text(widget.existing == null ? 'Новая реклама' : 'Изменить рекламу'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _titleCtrl,
                decoration: const InputDecoration(
                  labelText: 'Заголовок',
                  border: OutlineInputBorder(),
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 12),
              ExpansionTile(
                  title: const Text('Кампания и маркировка'),
                  maintainState: true,
                  children: [
                    for (final field in {
                      'advertiser': 'Рекламодатель',
                      'erid': 'ERID',
                      'description': 'Описание'
                    }.entries)
                      TextFormField(
                          initialValue: campaign[field.key] ?? '',
                          decoration: InputDecoration(labelText: field.value),
                          onChanged: (v) => campaign[field.key] = v.trim()),
                    TextFormField(
                        initialValue: "${campaign['order'] ?? 0}",
                        keyboardType: TextInputType.number,
                        decoration:
                            const InputDecoration(labelText: 'Порядок (0–999)'),
                        onChanged: (v) => campaign['order'] = int.tryParse(v)),
                    TextButton(
                        onPressed: dates,
                        child: const Text('Задать даты следующей активации')),
                    if (campaign['start'] != null)
                      ListTile(
                          title: Text(
                              "${DateTime.parse(campaign['start']).toLocal().toString().substring(0, 10)} — ${DateTime.parse(campaign['end']).toLocal().subtract(const Duration(seconds: 1)).toString().substring(0, 10)}"),
                          trailing: IconButton(
                              icon: const Icon(Icons.clear),
                              onPressed: () => setState(() {
                                    campaign['start'] = null;
                                    campaign['end'] = null;
                                  }))),
                    if (widget.existing != null)
                      SwitchListTile(
                          title: const Text('Архив · остановить показы'),
                          value: campaign['archived'] == true,
                          onChanged: (v) =>
                              setState(() => campaign['archived'] = v)),
                  ]),
              TextField(
                controller: _imageCtrl,
                decoration: const InputDecoration(
                  labelText: 'Ссылка на картинку',
                  border: OutlineInputBorder(),
                ),
                onChanged: (_) => setState(() => _pendingImage = null),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: (_saving || _uploadingImage)
                        ? null
                        : _showImageSourcePicker,
                    icon: _uploadingImage
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.add_photo_alternate_outlined),
                    label: Text(
                      _uploadingImage
                          ? 'Загружаем...'
                          : 'Выбрать фото с телефона',
                    ),
                  ),
                  OutlinedButton.icon(
                      onPressed: _saving || _uploadingImage ? null : _video,
                      icon: const Icon(Icons.movie_outlined),
                      label: const Text('Видео MP4 · H.264 · до 15 с и 20 МБ')),
                  if (_pendingImage != null ||
                      _imageCtrl.text.trim().isNotEmpty)
                    TextButton.icon(
                        onPressed:
                            _saving || _uploadingImage ? null : _adjustImage,
                        icon: const Icon(Icons.crop),
                        label: const Text('Масштаб и положение')),
                  if (_imageCtrl.text.trim().isNotEmpty)
                    TextButton(
                      onPressed: (_saving || _uploadingImage)
                          ? null
                          : () {
                              _pendingImage = null;
                              _imageCtrl.clear();
                              setState(() {});
                            },
                      child: const Text('Очистить'),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                _pendingImage == null
                    ? 'Можно оставить ссылку вручную или загрузить свою картинку из галереи/камеры.'
                    : 'Выбранная картинка будет загружена после создания записи.',
                style: TextStyle(color: Theme.of(context).colorScheme.outline),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _linkCtrl,
                decoration: const InputDecoration(
                  labelText: 'Ссылка при нажатии',
                  hintText: 'Можно оставить пустой',
                  border: OutlineInputBorder(),
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<int>(
                initialValue: _durationDays,
                items: _durations
                    .map((d) =>
                        DropdownMenuItem<int>(value: d, child: Text('$d дней')))
                    .toList(),
                onChanged: (value) {
                  if (value == null) return;
                  setState(() => _durationDays = value);
                },
                decoration: const InputDecoration(
                  labelText: 'Срок показа',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  const Expanded(
                    child: Text(
                      'Предпросмотр рекламы',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                  Flexible(
                    child: Text(
                      _feedAdRecommendedImageSizeLabel,
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.outline,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (_pendingImage == null)
                FeedAdBanner(ad: preview, showBadge: true)
              else
                _PendingAdPreview(
                  image: _pendingImage!,
                  title: preview.title.trim(),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: (_saving || _uploadingImage)
              ? null
              : () => Navigator.pop(context),
          child: const Text('Отмена'),
        ),
        FilledButton(
          onPressed: (_saving || _uploadingImage) ? null : _save,
          child: Text(_saving ? 'Сохраняем...' : 'Сохранить'),
        ),
      ],
    );
  }
}

class _EditedAdImage {
  final Uint8List bytes;
  final String contentType;

  const _EditedAdImage({
    required this.bytes,
    required this.contentType,
  });
}

class _PendingAdPreview extends StatelessWidget {
  const _PendingAdPreview({
    required this.image,
    required this.title,
  });

  final _EditedAdImage image;
  final String title;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: AspectRatio(
        aspectRatio: feedAdBannerAspectRatio,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image.memory(image.bytes, fit: BoxFit.contain),
            if (title.isNotEmpty)
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.54),
                      Colors.black.withValues(alpha: 0.12),
                    ],
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.start,
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.9),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: const Text(
                      'Реклама',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: Colors.black87,
                      ),
                    ),
                  ),
                  if (title.isNotEmpty) const Spacer(),
                  if (title.isNotEmpty)
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        height: 1.08,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<Uint8List> loadBannerPhoto(String url, String category) async {
  final uri = Uri.parse(resolvePublicMediaUrl(url, categoryHint: category));
  return http.readBytes(uri);
}

Future<Uint8List?> cropBannerPhoto(
    BuildContext context, Uint8List bytes, double aspectRatio) async {
  final result = await Navigator.of(context).push<_EditedAdImage>(
    MaterialPageRoute(
        builder: (_) => _AdImageEditorScreen(
            initialBytes: bytes, aspectRatio: aspectRatio)),
  );
  return result?.bytes;
}

Future<Uint8List?> cropTopBannerPhoto(
    BuildContext context, Uint8List? bytes, String? url) async {
  final result = await Navigator.of(context).push<_EditedAdImage>(
    MaterialPageRoute(
        builder: (_) => _AdImageEditorScreen(
            initialBytes: bytes,
            isTopBanner: true,
            loadBytes: () async {
              final resolved =
                  resolvePublicMediaUrl(url!, categoryHint: 'top-banners');
              if (kIsWeb) return http.readBytes(Uri.parse(resolved));
              final file = await CachedNetworkImageProvider.defaultCacheManager
                  .getSingleFile(resolved);
              return file.readAsBytes();
            })),
  );
  return result?.bytes;
}

class _AdImageEditorScreen extends StatefulWidget {
  final Uint8List? initialBytes;
  final Future<Uint8List> Function()? loadBytes;

  final double aspectRatio;
  final bool isTopBanner;

  const _AdImageEditorScreen({
    this.aspectRatio = feedAdBannerAspectRatio,
    required this.initialBytes,
    this.loadBytes,
    this.isTopBanner = false,
  });

  @override
  State<_AdImageEditorScreen> createState() => _AdImageEditorScreenState();
}

class _AdImageEditorScreenState extends State<_AdImageEditorScreen> {
  static const double _maxScale = 4.0;

  final TransformationController _controller = TransformationController();
  ui.Image? _image;
  Size? _viewportSize;
  Size? _baseImageSize;
  bool _busy = true;
  bool _exporting = false;
  bool _initialMatrixApplied = false;

  @override
  void initState() {
    super.initState();
    _loadImage();
  }

  @override
  void dispose() {
    _controller.dispose();
    _image?.dispose();
    super.dispose();
  }

  Future<void> _loadImage() async {
    try {
      final bytes = widget.initialBytes ?? await widget.loadBytes!();
      if (!mounted) return;
      final codec = await ui.instantiateImageCodec(bytes);
      try {
        final frame = await codec.getNextFrame();
        if (!mounted) {
          frame.image.dispose();
          return;
        }
        setState(() {
          _image = frame.image;
          _busy = false;
        });
      } finally {
        codec.dispose();
      }
    } catch (_) {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _maybeInitMatrix(Size viewport) {
    final image = _image;
    if (image == null) return;

    final coverScale = _coverScale(
      imageSize: Size(image.width.toDouble(), image.height.toDouble()),
      viewport: viewport,
    );
    final fittedSize = Size(
      image.width * coverScale,
      image.height * coverScale,
    );

    final viewportChanged =
        _viewportSize != viewport || _baseImageSize != fittedSize;
    _viewportSize = viewport;
    _baseImageSize = fittedSize;

    if (_initialMatrixApplied && !viewportChanged) return;

    final dx = (viewport.width - fittedSize.width) / 2;
    final dy = (viewport.height - fittedSize.height) / 2;
    _controller.value = Matrix4.identity()..translateByDouble(dx, dy, 0, 1);
    _initialMatrixApplied = true;
  }

  double _coverScale({
    required Size imageSize,
    required Size viewport,
  }) {
    final scaleX = viewport.width / imageSize.width;
    final scaleY = viewport.height / imageSize.height;
    return scaleX > scaleY ? scaleX : scaleY;
  }

  void _resetImagePosition() {
    final viewport = _viewportSize;
    if (viewport == null) return;
    _initialMatrixApplied = false;
    setState(() {
      _maybeInitMatrix(viewport);
    });
  }

  Matrix4 _clampMatrix(Matrix4 next) {
    final viewport = _viewportSize;
    final child = _baseImageSize;
    if (viewport == null || child == null) return next;

    final scale = next.storage[0].clamp(1.0, _maxScale);
    final scaledWidth = child.width * scale;
    final scaledHeight = child.height * scale;

    double minX;
    double maxX;
    if (scaledWidth <= viewport.width) {
      minX = maxX = (viewport.width - scaledWidth) / 2;
    } else {
      minX = viewport.width - scaledWidth;
      maxX = 0;
    }

    double minY;
    double maxY;
    if (scaledHeight <= viewport.height) {
      minY = maxY = (viewport.height - scaledHeight) / 2;
    } else {
      minY = viewport.height - scaledHeight;
      maxY = 0;
    }

    final tx = next.storage[12].clamp(minX, maxX);
    final ty = next.storage[13].clamp(minY, maxY);

    return Matrix4.identity()
      ..translateByDouble(tx, ty, 0, 1)
      ..scaleByDouble(scale, scale, 1, 1);
  }

  Future<void> _applyCrop() async {
    final image = _image;
    final viewport = _viewportSize;
    final child = _baseImageSize;
    if (image == null || viewport == null || child == null) return;

    setState(() => _exporting = true);
    try {
      final matrix = _clampMatrix(_controller.value.clone());
      final scale = matrix.storage[0];
      final tx = matrix.storage[12];
      final ty = matrix.storage[13];

      final visibleScene = Rect.fromLTWH(
        (-tx / scale).clamp(0.0, child.width),
        (-ty / scale).clamp(0.0, child.height),
        (viewport.width / scale).clamp(0.0, child.width),
        (viewport.height / scale).clamp(0.0, child.height),
      );

      final srcRect = Rect.fromLTWH(
        visibleScene.left * image.width / child.width,
        visibleScene.top * image.height / child.height,
        visibleScene.width * image.width / child.width,
        visibleScene.height * image.height / child.height,
      );

      final outputWidth = srcRect.width.clamp(1.0, 1920.0);
      final outputHeight = outputWidth * viewport.height / viewport.width;
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);

      canvas.drawImageRect(
        image,
        srcRect,
        Rect.fromLTWH(0, 0, outputWidth, outputHeight),
        Paint()..filterQuality = FilterQuality.high,
      );

      final picture = recorder.endRecording();
      final rendered = await picture.toImage(
        outputWidth.round(),
        outputHeight.round().clamp(1, 0x7fffffff),
      );
      picture.dispose();
      final png = await rendered.toByteData(format: ui.ImageByteFormat.png);
      rendered.dispose();
      if (!mounted || png == null) return;

      Navigator.pop(
        context,
        _EditedAdImage(
          bytes: png.buffer.asUint8List(),
          contentType: 'image/png',
        ),
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final image = _image;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Подогнать фото для рекламы'),
        actions: [
          TextButton(
            onPressed: (_busy || _exporting) ? null : _resetImagePosition,
            child: const Text('Сбросить'),
          ),
        ],
      ),
      body: !_busy && image == null
          ? const Center(child: Text('Не удалось открыть изображение'))
          : _busy || image == null
              ? const Center(child: CircularProgressIndicator())
              : SafeArea(
                  child: Column(
                    children: [
                      Expanded(
                        child: Center(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Builder(builder: (context) {
                              final editor = LayoutBuilder(
                                builder: (context, constraints) {
                                  final viewport = Size(
                                    constraints.maxWidth,
                                    constraints.maxHeight,
                                  );
                                  _maybeInitMatrix(viewport);
                                  final child = _baseImageSize!;

                                  return ClipRRect(
                                    borderRadius: BorderRadius.circular(18),
                                    child: Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        Container(color: Colors.black),
                                        InteractiveViewer(
                                          transformationController: _controller,
                                          minScale: 1,
                                          maxScale: _maxScale,
                                          boundaryMargin:
                                              const EdgeInsets.all(100000),
                                          constrained: false,
                                          onInteractionUpdate: (_) {
                                            _controller.value = _clampMatrix(
                                              _controller.value.clone(),
                                            );
                                          },
                                          child: SizedBox(
                                            width: child.width,
                                            height: child.height,
                                            child: RawImage(
                                              image: image,
                                              fit: BoxFit.fill,
                                            ),
                                          ),
                                        ),
                                        if (widget.isTopBanner)
                                          const TopBannerSafeZoneOverlay(),
                                        IgnorePointer(
                                          child: DecoratedBox(
                                            decoration: BoxDecoration(
                                              border: Border.all(
                                                color: Colors.white
                                                    .withValues(alpha: 0.85),
                                                width: 2,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              );
                              return widget.isTopBanner
                                  ? HomeBannerPreview(child: editor)
                                  : AspectRatio(
                                      aspectRatio: widget.aspectRatio,
                                      child: editor);
                            }),
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                        child: Text(
                          'Раздвинь пальцами, чтобы увеличить фото, и подвигай его так, как оно должно выглядеть в рекламной карточке.',
                          style: TextStyle(
                              color: Theme.of(context).colorScheme.outline),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ],
                  ),
                ),
      bottomNavigationBar: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: FilledButton.icon(
          onPressed: (_busy || _exporting || image == null) ? null : _applyCrop,
          icon: _exporting
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.check),
          label: Text(
              _exporting ? 'Готовим картинку...' : 'Использовать для рекламы'),
        ),
      ),
    );
  }
}
