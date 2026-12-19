import 'package:atta/src/performance/feed_performance.dart';
import '../home/web_marketplace_layout.dart';
import 'dart:async';
import 'package:atta/src/theme/action_button_colors.dart';
import 'package:uuid/uuid.dart';
import 'package:atta/src/services/usage_analytics_service.dart';

import 'package:atta/src/features/auth/guest_auth_prompt.dart';
import 'package:atta/src/features/inbox/chat_screen.dart';
import 'package:atta/src/features/listings/edit_listing_screen.dart';
import 'package:atta/src/features/listings/desktop_web_photo_navigation.dart';
import 'package:atta/src/features/listings/listing_archive_flow.dart';
import 'package:atta/src/features/listings/listing_location_map_screen.dart';
import 'package:atta/src/features/listings/photo_viewer_screen.dart';
import 'package:atta/src/features/promotions/listing_stats_screen.dart';
import 'package:atta/src/features/promotions/sell_faster_screen.dart';
import 'package:atta/src/features/profile/seller_public_profile_screen.dart';
import 'package:atta/src/features/reviews/seller_reviews_screen.dart';
import 'package:atta/src/features/wallet/wallet_screen.dart';
import 'package:atta/src/models/listing.dart';
import 'package:atta/src/services/api/api_exception.dart';
import 'package:atta/src/services/admin_service.dart';
import 'package:atta/src/services/auth_service.dart';
import 'package:atta/src/services/chat_service.dart';
import 'package:atta/src/services/deep_link_service.dart';
import 'package:atta/src/services/favorites_service.dart';
import 'package:atta/src/services/listing_history_service.dart';
import 'package:atta/src/services/listings_service.dart';
import 'package:atta/src/services/presence_service.dart';
import 'package:atta/src/services/phone_call_service.dart';
import 'package:atta/src/services/profile_service.dart';
import 'package:atta/src/services/reports_service.dart';
import 'package:atta/src/services/reviews_service.dart';
import 'package:atta/src/services/wallet_service.dart';
import 'package:atta/src/theme/soft_shadows.dart';
import 'package:atta/src/utils/app_snackbar.dart';
import 'package:atta/src/utils/listing_share_files.dart';
import 'package:atta/src/utils/ru_phone.dart';
import 'package:atta/src/utils/share_texts.dart';
import 'package:atta/src/utils/vehicle_specs.dart';
import 'package:atta/src/widgets/app_error_view.dart';
import 'package:atta/src/widgets/admin_copy_user_id_button.dart';
import 'package:atta/src/widgets/listing_promotion_badges.dart';
import 'package:atta/src/widgets/media_preview_box.dart';
import 'package:atta/src/widgets/skeletons.dart';
import 'package:atta/src/widgets/listing_card.dart';
import 'package:atta/src/widgets/listing_price_row.dart';
import 'package:atta/src/widgets/presence_badge.dart';
import 'package:atta/src/widgets/remote_avatar.dart';
import 'package:atta/src/widgets/seller_level_badge.dart';
import 'package:atta/src/widgets/atta_cool_surface.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:timeago/timeago.dart' as timeago;
import 'package:url_launcher/url_launcher.dart';
import 'package:atta/src/services/network_resilience.dart';

class ListingDetailScreen extends StatefulWidget {
  final String listingId;
  final bool openReviewsOnStart;
  final bool trackUsageAnalytics;
  final String initialReviewId;

  const ListingDetailScreen({
    super.key,
    required this.listingId,
    this.openReviewsOnStart = false,
    this.trackUsageAnalytics = true,
    this.initialReviewId = '',
  });

  @override
  State<ListingDetailScreen> createState() => _ListingDetailScreenState();
}

class _ListingDetailScreenState extends State<ListingDetailScreen> {
  final ScrollController _scrollController = ScrollController();

  bool _viewCounted = false;
  int? _latestViewCount;
  final String _analyticsOpenId = const Uuid().v4();
  bool _analyticsRecorded = false;
  bool _loginRedirectScheduled = false;
  bool _openedInitialReviews = false;
  bool _shareInFlight = false;

  bool _showFullDescription = false;
  bool _showAllSpecs = false;
  Future<Listing?>? _listingFuture;
  Future<dynamic>? _walletFuture;

  @override
  void initState() {
    super.initState();
    timeago.setLocaleMessages('ru', timeago.RuMessages());
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _listingFuture ??= _loadListingFuture(context.read<ListingsService>());
    _walletFuture ??=
        context.read<WalletService>().maybeCheckAccrualOncePerSession();
    if (widget.openReviewsOnStart && !_openedInitialReviews) {
      _openedInitialReviews = true;
      unawaited(_openInitialReviewsIfNeeded());
    }
  }

  Future<void> _openInitialReviewsIfNeeded() async {
    Listing? listing;
    try {
      listing = await _listingFuture;
    } catch (_) {
      return;
    }
    if (!mounted || listing == null) {
      return;
    }
    final resolvedListing = listing;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => SellerReviewsScreen(
            sellerId: resolvedListing.ownerId,
            sellerName: resolvedListing.ownerName,
            listingId: resolvedListing.id,
            initialReviewId: widget.initialReviewId,
          ),
        ),
      );
    });
  }

  String _formatExactTime(DateTime? value) {
    if (value == null) return '';
    try {
      final dt = value.toLocal();
      final hh = dt.hour.toString().padLeft(2, '0');
      final mm = dt.minute.toString().padLeft(2, '0');
      return '$hh:$mm';
    } catch (_) {
      return '';
    }
  }

  String _publishedTimeText(DateTime? value) {
    if (value == null) return '';
    final relative = timeago.format(value, locale: 'ru');
    final exactTime = _formatExactTime(value);
    if (exactTime.isEmpty) return relative;
    return '$relative · $exactTime';
  }

  String _sellerInitial(String name) {
    final t = name.trim();
    if (t.isEmpty) return 'U';
    return t.characters.first.toUpperCase();
  }

  String _deliveryLabel(String key) {
    switch (key) {
      case 'cdek':
        return 'СДЭК';
      case 'ozon':
        return 'Ozon';
      case 'pek':
        return 'ПЭК';
      case 'pickup':
        return 'Самовывоз';
      default:
        return key;
    }
  }

  String _statusTitle(String status) {
    switch (status) {
      case 'pending':
        return 'На модерации';
      case 'approved':
        return 'Одобрено';
      case 'rejected':
        return 'Отклонённые';
      case 'sold':
        return 'Проданные';
      case 'archived':
        return 'В архиве';
      case 'deleted':
        return 'Удалённые';
      default:
        return status.isEmpty ? 'Одобрено' : status;
    }
  }

  Color _statusColor(BuildContext context, String status) {
    switch (status) {
      case 'pending':
        return Colors.orange;
      case 'approved':
        return Colors.green;
      case 'rejected':
        return Colors.red;
      case 'sold':
        return Colors.green;
      case 'deleted':
        return Colors.red;
      case 'archived':
        return Colors.blueGrey;
      default:
        return Theme.of(context).colorScheme.outline;
    }
  }

  IconData _statusIcon(String status) {
    switch (status) {
      case 'pending':
        return Icons.hourglass_top;
      case 'approved':
        return Icons.verified;
      case 'rejected':
        return Icons.block;
      case 'sold':
        return Icons.check_circle_outline;
      case 'deleted':
        return Icons.admin_panel_settings_outlined;
      case 'archived':
        return Icons.archive_outlined;
      default:
        return Icons.info_outline;
    }
  }

  String _promotionTitle(Listing listing) {
    final promotion = listing.primaryActivePromotion;
    if (promotion == null) return '';
    return promotion.title;
  }

  String _cannotPromoteText(String? reason) {
    switch (reason) {
      case 'pending':
        return 'Доступно после модерации';
      case 'archived':
        return 'Снятые с публикации объявления нельзя продвигать';
      case 'deleted':
        return 'Удалённые объявления нельзя продвигать';
      case 'rejected':
        return 'Отклонённые объявления нельзя продвигать';
      case 'sold':
      case 'unpublished':
        return 'Объявление снято с публикации';
      case 'not_owner':
        return 'Продвижение доступно только владельцу';
      default:
        return 'Проверьте статус объявления';
    }
  }

  Stream<bool> _streamIsAdmin(String uid) {
    return context.read<AdminService>().streamIsAdmin(uid);
  }

  Future<Listing?> _loadListingFuture(ListingsService listings) {
    final cached = listings.peekListingById(widget.listingId);
    if (cached != null) {
      if (listings.isListingFresh(widget.listingId)) {
        return Future<Listing?>.value(cached);
      }
      return listings
          .refreshListingById(widget.listingId)
          .then<Listing?>((fresh) => fresh ?? cached);
    }
    return listings.getListingById(widget.listingId);
  }

  void _reloadListing() {
    setState(() {
      _listingFuture = _loadListingFuture(context.read<ListingsService>());
    });
  }

  String _ownerResubmitLabel(Listing listing) {
    return listing.normalizedStatus == 'rejected'
        ? 'Отправить на модерацию'
        : 'Опубликовать снова';
  }

  Future<void> _resubmitListing(Listing listing) async {
    try {
      final updated = await context
          .read<ListingsService>()
          .resubmitListing(listingId: listing.id);
      if (!mounted) return;
      if (updated != null) {
        setState(() {
          _listingFuture = Future<Listing?>.value(updated);
        });
      } else {
        _reloadListing();
      }
      if (_scrollController.hasClients) {
        unawaited(
          _scrollController.animateTo(
            0,
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOut,
          ),
        );
      }
      showAppSnack(context, 'Объявление отправлено на модерацию');
    } catch (error) {
      if (!mounted) return;
      showAppSnack(
        context,
        'Не удалось отправить объявление на модерацию: $error',
        isError: true,
      );
    }
  }

  Future<void> _openLoginScreen() {
    return promptGuestAuth(context).then((_) {});
  }

  Future<void> _toggleFavoriteAfterAuth({
    required FavoritesService favoritesService,
    required Listing listing,
  }) async {
    if (!context.read<AuthService>().isAuthenticated) {
      final authenticated = await promptGuestAuth(context);
      if (!authenticated || !mounted) return;
    }
    final userId = context.read<AuthService>().currentUser?.uid.trim() ?? '';
    if (userId.isEmpty) return;
    try {
      await favoritesService.toggleFavorite(
        uid: userId,
        listingId: listing.id,
        makeFavorite: true,
      );
    } catch (error) {
      if (!mounted) return;
      showAppSnack(
        context,
        'Не удалось изменить избранное: $error',
        isError: true,
      );
    }
  }

  Future<void> _callSellerAfterAuthIfAllowed(Listing listing) async {
    if (!context.read<AuthService>().isAuthenticated) {
      final authenticated = await promptGuestAuth(context);
      if (!authenticated || !mounted) return;
    }
    try {
      final result = await const PhoneCallService().callListing(
        listings: context.read<ListingsService>(),
        listingId: listing.id,
      );
      if (!mounted || result.opened) return;
      showAppSnack(
        context,
        result.failure == PhoneCallFailure.network
            ? 'Не удалось получить номер. Проверьте интернет и попробуйте снова'
            : 'Номер телефона для этого объявления недоступен',
      );
    } catch (_) {
      if (!mounted) return;
      showAppSnack(context, 'Номер телефона для этого объявления недоступен');
    }
  }

  Future<void> _messageSellerAfterAuthIfAllowed({
    required Listing listing,
    required ChatService chats,
    required String sellerName,
    required String sellerAvatar,
  }) async {
    if (!context.read<AuthService>().isAuthenticated) {
      final authenticated = await promptGuestAuth(context);
      if (!authenticated || !mounted) return;
    }
    final myUid = context.read<AuthService>().currentUser?.uid.trim() ?? '';
    if (myUid.isEmpty || listing.ownerId == myUid) return;

    final chatId = await chats.getOrCreateChat(
      listingId: listing.id,
      listingTitle: listing.title,
      buyerId: myUid,
      sellerId: listing.ownerId,
    );

    if (!mounted) return;

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ChatScreen(
          chatId: chatId,
          initialOtherUserName: sellerName,
          initialOtherUserAvatar: sellerAvatar,
        ),
      ),
    );
  }

  Future<void> _openReportDialog({
    required String listingId,
    required String listingOwnerId,
  }) async {
    var me = context.read<AuthService>().currentUser;
    if (me == null) {
      final authenticated = await promptGuestAuth(context);
      if (!authenticated || !mounted) return;
      me = context.read<AuthService>().currentUser;
      if (me == null) return;
    }
    final reports = context.read<ReportsService>();

    final reasons = <String>[
      'Запрещённый товар',
      'Мошенничество',
      'Спам / реклама',
      'Оскорбления',
      'Фейк / обман',
      'Другое',
    ];

    String reason = reasons.first;
    final c = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AttaCoolConfirmationDialog(
        title: const Text('Пожаловаться'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<String>(
              initialValue: reason,
              items: reasons
                  .map((x) => DropdownMenuItem(value: x, child: Text(x)))
                  .toList(),
              onChanged: (v) => reason = v ?? reason,
              decoration: const InputDecoration(labelText: 'Причина'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: c,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(
                labelText: 'Комментарий (не обязательно)',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Отмена')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Отправить')),
        ],
      ),
    );

    if (ok != true) return;

    try {
      await reports.reportListing(
        listingId: listingId,
        listingOwnerId: listingOwnerId,
        reporterId: me.uid,
        reason: reason,
        comment: c.text.trim(),
      );

      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Жалоба отправлена')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Ошибка: $e')));
    }
  }

  Future<void> _shareAnnouncement(
    String title, {
    required int price,
    required String city,
    required List<String> photoUrls,
  }) async {
    if (_shareInFlight) return;
    _shareInFlight = true;
    final shareText = buildListingShareText(
      listingId: widget.listingId,
      title: title,
      price: price,
      city: city,
    );
    final message = shareText.text;
    if (message == null) {
      if (mounted) {
        showAppSnack(
          context,
          shareText.errorMessage ?? appInstallUrlNotConfiguredMessage,
          isError: true,
        );
      }
      _shareInFlight = false;
      return;
    }

    try {
      List<XFile> files = const <XFile>[];
      try {
        files = await buildListingShareFiles(
          photoUrls: photoUrls,
          downloadPhoto: _downloadSharePhoto,
        );
      } catch (_) {
        files = const <XFile>[];
      }

      await SharePlus.instance.share(
        ShareParams(
          files: files.isEmpty ? null : files,
          text: message,
          subject: 'Объявление в ATTA',
        ),
      );
    } catch (e) {
      if (mounted) {
        showAppSnack(
          context,
          'Не удалось открыть меню отправки. Попробуйте ещё раз.',
          isError: true,
        );
      }
    } finally {
      _shareInFlight = false;
    }
  }

  Future<Uint8List?> _downloadSharePhoto(String url) async {
    final res = await http.get(Uri.parse(url));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      return null;
    }
    return res.bodyBytes;
  }

  Future<void> _deleteListingAsAdmin({
    required Listing listing,
    required AdminService adminService,
    required ListingsService listingsSvc,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Удалить объявление?'),
        content: const Text(
          'Это действие скроет объявление из приложения.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    try {
      final response = await adminService.deleteListing(
        listing.id,
        reason: 'Удалено администратором.',
        moderationNote: 'Это действие выполнено администратором.',
      );
      final rawListing = response['listing'];
      if (rawListing is Map) {
        final updated = Listing.fromMap(
          rawListing.map((key, value) => MapEntry(key.toString(), value)),
        );
        listingsSvc.applyExternalListingUpdate(updated);
      }

      if (!mounted) return;
      showAppSnack(
        context,
        'Объявление удалено',
      );
      Navigator.of(context).maybePop();
    } catch (e) {
      if (kDebugMode) {
        debugPrint(
            'Admin delete listing failed listing=${listing.id} error=$e');
      }
      if (!mounted) return;
      showAppSnack(
        context,
        _adminDeleteErrorText(e),
        isError: true,
      );
    }
  }

  List<MapEntry<String, String>> _carSpecsEntries(Listing listing) {
    final items = <MapEntry<String, String>>[
      if ((listing.oemPartNumber ?? '').trim().isNotEmpty)
        MapEntry('Номер детали (OEM)', listing.oemPartNumber!.trim()),
    ];
    final car = listing.car;
    if (car == null) return items;

    items.addAll([
      MapEntry('Марка', car.brand),
      MapEntry('Модель', car.model),
      if (car.generation.trim().isNotEmpty)
        MapEntry('Поколение', car.generation),
      if (car.year != null) MapEntry('Год', '${car.year}'),
      if (car.mileageKm != null) MapEntry('Пробег', '${car.mileageKm} км'),
      if ((car.bodyType ?? '').trim().isNotEmpty)
        MapEntry('Кузов', car.bodyType!.trim()),
      if ((car.fuel ?? '').trim().isNotEmpty)
        MapEntry('Топливо', car.fuel!.trim()),
      if (car.engineVolume != null)
        MapEntry('Двигатель', formatEngineVolume(car.engineVolume)),
      if (car.powerHp != null) MapEntry('Мощность', '${car.powerHp} л.с.'),
      if ((car.transmission ?? '').trim().isNotEmpty)
        MapEntry('Коробка', car.transmission!.trim()),
      if ((car.drive ?? '').trim().isNotEmpty)
        MapEntry('Привод', car.drive!.trim()),
      if ((car.condition ?? '').trim().isNotEmpty)
        MapEntry('Состояние', car.condition!.trim()),
      if ((car.color ?? '').trim().isNotEmpty)
        MapEntry('Цвет', car.color!.trim()),
      if ((car.pts ?? '').trim().isNotEmpty) MapEntry('ПТС', car.pts!.trim()),
      if (car.owners != null) MapEntry('Владельцев', '${car.owners}'),
      if (car.isCleared != null)
        MapEntry('Растаможен', car.isCleared! ? 'Да' : 'Нет'),
      if ((car.vin ?? '').trim().isNotEmpty) MapEntry('VIN', car.vin!.trim()),
      if ((car.note ?? '').trim().isNotEmpty)
        MapEntry('Примечание', car.note!.trim()),
    ]);

    return items;
  }

  Widget _buildDescriptionSection(BuildContext context, String description) {
    final text = description.trim();
    if (text.isEmpty) return const SizedBox.shrink();

    final isLong = text.length > 180;

    return AttaCoolSurface(
      boxShadows: attaCoolSoftCardShadows(context),
      lightSurfaceColor: attaOptimizedSurface(context),
      borderSide: attaPlainOutline(context),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Описание',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            const SizedBox(height: 10),
            Text(
              text,
              maxLines: (!_showFullDescription && isLong) ? 4 : null,
              overflow: (!_showFullDescription && isLong)
                  ? TextOverflow.ellipsis
                  : null,
            ),
            if (isLong) ...[
              const SizedBox(height: 8),
              InkWell(
                onTap: () => setState(
                    () => _showFullDescription = !_showFullDescription),
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Text(
                    _showFullDescription ? 'Скрыть' : 'Показать полностью',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildCarSpecsSection(
      BuildContext context, List<MapEntry<String, String>> specs) {
    if (specs.isEmpty) return const SizedBox.shrink();

    final visible = _showAllSpecs ? specs : specs.take(3).toList();
    final hasMore = specs.length > 3;

    return AttaCoolSurface(
      boxShadows: attaCoolSoftCardShadows(context),
      lightSurfaceColor: attaOptimizedSurface(context),
      borderSide: attaPlainOutline(context),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Характеристики',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            const SizedBox(height: 10),
            ...visible.map((e) => _kv(e.key, e.value)),
            if (hasMore) ...[
              const SizedBox(height: 6),
              InkWell(
                onTap: () => setState(() => _showAllSpecs = !_showAllSpecs),
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Text(
                    _showAllSpecs
                        ? 'Скрыть характеристики'
                        : 'Показать все (${specs.length})',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildBottomActions({
    required BuildContext context,
    required bool canContact,
    required String status,
    required Listing listing,
    required String myUid,
    required ChatService chats,
    required String sellerName,
    required String sellerAvatar,
  }) {
    final isGuest = myUid.isEmpty;
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
        decoration: BoxDecoration(
          color: Theme.of(context).scaffoldBackgroundColor,
          border: Border(
              top: BorderSide(
                  color:
                      Theme.of(context).dividerColor.withValues(alpha: 0.2))),
        ),
        child: Row(
          children: [
            Expanded(
              child: Visibility(
                visible: listing.hasCallContact,
                maintainSize: true,
                maintainAnimation: true,
                maintainState: true,
                child: FilledButton.icon(
                  onPressed: (!canContact || listing.ownerId == myUid)
                      ? isGuest
                          ? () => _openLoginScreen()
                          : null
                      : () => _callSellerAfterAuthIfAllowed(listing),
                  icon: const Icon(Icons.call),
                  label:
                      Text(status == 'approved' ? 'Позвонить' : 'Недоступно'),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton.tonalIcon(
                style: AttaActionButtonColors.tonalStyle(context),
                onPressed: (!canContact || listing.ownerId == myUid)
                    ? isGuest
                        ? () => _openLoginScreen()
                        : null
                    : () => _messageSellerAfterAuthIfAllowed(
                          listing: listing,
                          chats: chats,
                          sellerName: sellerName,
                          sellerAvatar: sellerAvatar,
                        ),
                icon: const Icon(Icons.chat_bubble_outline),
                label: Text(
                  listing.ownerId == myUid
                      ? 'Это ваше объявление'
                      : status == 'approved'
                          ? 'Написать'
                          : 'Недоступно',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    performance.screen(context, FeedPage.detail);
    final me = context.read<AuthService>().currentUser;
    final favs = context.read<FavoritesService>();
    final chats = context.read<ChatService>();
    final history = context.read<ListingHistoryService>();
    final listingsSvc = context.read<ListingsService>();
    final presence = context.read<PresenceService>();

    return StreamBuilder<bool>(
      stream: me == null ? const Stream<bool>.empty() : _streamIsAdmin(me.uid),
      builder: (context, adminSnap) {
        final isAdmin = adminSnap.data == true;

        return FutureBuilder<Listing?>(
          future: _listingFuture,
          builder: (context, snap) {
            final cachedListing = listingsSvc.peekListingById(widget.listingId);
            final listing = snap.data ?? cachedListing;
            if (snap.hasError && listing == null) {
              final error = snap.error!;
              final auth = context.read<AuthService>();
              if (error is ApiException &&
                  error.isUnauthorized &&
                  !auth.isAuthenticated &&
                  !_loginRedirectScheduled) {
                _loginRedirectScheduled = true;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (!mounted) return;
                  unawaited(promptGuestAuth(context));
                });
              }
              return Scaffold(
                appBar: AppBar(),
                body: AppErrorView(
                  message: _listingOpenErrorText(error),
                  onRetry: () async {
                    _loginRedirectScheduled = false;
                    _reloadListing();
                  },
                ),
              );
            }
            if (listing == null) {
              return Scaffold(
                appBar: AppBar(),
                body: ListView(
                  padding: const EdgeInsets.all(16),
                  children: const [
                    SkeletonBox(height: 260, radius: 20),
                    SizedBox(height: 16),
                    SkeletonLine(width: 220, height: 24),
                    SizedBox(height: 12),
                    SkeletonLine(width: 120, height: 28),
                    SizedBox(height: 16),
                    SkeletonLine(height: 14),
                    SizedBox(height: 8),
                    SkeletonLine(height: 14),
                    SizedBox(height: 8),
                    SkeletonLine(width: 180, height: 14),
                    SizedBox(height: 24),
                    SkeletonProfileHeader(),
                    SizedBox(height: 24),
                    SkeletonListingGrid(
                      itemCount: 2,
                      shrinkWrap: true,
                      physics: NeverScrollableScrollPhysics(),
                    ),
                  ],
                ),
              );
            }
            final status = listing.normalizedStatus;
            final rejectionReason = listing.rejectionReason.trim();

            final myUid = me?.uid ?? '';
            final isOwner = myUid.isNotEmpty && listing.ownerId == myUid;
            final canSee = (status == 'approved') || isOwner || isAdmin;
            final canEdit = isOwner && listing.canOwnerEdit;
            final canResubmit = isOwner && listing.canOwnerResubmit;
            assert(() {
              debugPrint(
                'ListingDetail listing=${listing.id} status=${listing.status} '
                'normalizedStatus=$status '
                'moderatedBy=${listing.moderatedBy} isOwner=$isOwner '
                'canOwnerEdit=${listing.canOwnerEdit} '
                'canOwnerResubmit=${listing.canOwnerResubmit}',
              );
              return true;
            }());
            if (!canSee) {
              return Scaffold(
                appBar: AppBar(),
                body: const Center(
                  child: Text('Объявление не найдено или больше недоступно'),
                ),
              );
            }

            WidgetsBinding.instance.addPostFrameCallback((_) {
              unawaited(
                context
                    .read<DeepLinkService>()
                    .clearPendingListingIdIfMatches(widget.listingId),
              );
            });

            final canContact = (status == 'approved') || isOwner || isAdmin;

            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted &&
                  widget.trackUsageAnalytics &&
                  !_analyticsRecorded) {
                _analyticsRecorded = true;
                final analytics = Provider.of<UsageAnalyticsService?>(context,
                        listen: false) ??
                    UsageAnalyticsService.instance;
                unawaited(
                    analytics.listingOpen(widget.listingId, _analyticsOpenId));
              }
              if (_viewCounted) return;
              if (status != 'approved') return;
              _viewCounted = true;
              history.markViewed(listing.id);
              if (me == null || listing.ownerId != me.uid) {
                unawaited(() async {
                  try {
                    await listingsSvc.incrementView(listing.id);
                    if (!mounted) return;
                    final updated = listingsSvc.peekListingById(listing.id);
                    if (updated != null &&
                        updated.viewCount != _latestViewCount) {
                      setState(() => _latestViewCount = updated.viewCount);
                    }
                  } catch (_) {
                    // Keep the last confirmed count if the request fails.
                  }
                }());
              }
            });

            final deliveryNames = listing.delivery.entries
                .where((e) => e.value == true)
                .map((e) => _deliveryLabel(e.key))
                .toList();

            final specs = _carSpecsEntries(listing);

            final sellerName = listing.ownerName.trim().isEmpty
                ? 'Пользователь'
                : listing.ownerName.trim();
            const sellerAvatar = '';

            final wideDetail = WebMarketplaceLayout.isWide(context);
            final contactActions = _buildBottomActions(
              context: context,
              canContact: canContact,
              status: status,
              listing: listing,
              myUid: myUid,
              chats: chats,
              sellerName: sellerName,
              sellerAvatar: sellerAvatar,
            );
            return Scaffold(
              backgroundColor: attaOptimizedPageBackground(context),
              appBar: AppBar(
                centerTitle: false,
                actions: [
                  IconButton(
                    tooltip: 'Поделиться',
                    onPressed: () => _shareAnnouncement(
                      listing.title,
                      price: listing.price,
                      city: listing.cityShort,
                      photoUrls: listing.photoUrls,
                    ),
                    icon: const Icon(Icons.share_outlined),
                  ),
                  if (me == null)
                    IconButton(
                      tooltip: 'Добавить в избранное',
                      onPressed: () => _toggleFavoriteAfterAuth(
                        favoritesService: favs,
                        listing: listing,
                      ),
                      icon: const Icon(Icons.favorite_border),
                    )
                  else
                    FavoriteToggleButton(
                      favoritesService: favs,
                      userId: me.uid,
                      listingId: listing.id,
                      onError: (error) {
                        if (!context.mounted) return;
                        showAppSnack(
                          context,
                          'Не удалось изменить избранное: $error',
                          isError: true,
                        );
                      },
                    ),
                  PopupMenuButton<String>(
                    color: Theme.of(context).brightness == Brightness.light
                        ? Colors.white
                        : Theme.of(context).colorScheme.surfaceContainerHigh,
                    surfaceTintColor: Colors.transparent,
                    elevation: 8,
                    shadowColor:
                        Theme.of(context).brightness == Brightness.light
                            ? const Color(0x40547CA5)
                            : Colors.black54,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    onSelected: (v) async {
                      if (v == 'edit') {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                              builder: (_) =>
                                  EditListingScreen(listingId: listing.id)),
                        );
                      } else if (v == 'resubmit') {
                        await _resubmitListing(listing);
                      } else if (v == 'report') {
                        await _openReportDialog(
                          listingId: listing.id,
                          listingOwnerId: listing.ownerId,
                        );
                      } else if (v == 'delete_admin') {
                        await _deleteListingAsAdmin(
                          listing: listing,
                          adminService: context.read<AdminService>(),
                          listingsSvc: listingsSvc,
                        );
                      }
                    },
                    itemBuilder: (ctx) => [
                      if (canEdit)
                        const PopupMenuItem(
                          value: 'edit',
                          child: Row(
                            children: [
                              Icon(Icons.edit_outlined, size: 18),
                              SizedBox(width: 8),
                              Text('Редактировать'),
                            ],
                          ),
                        ),
                      if (canResubmit)
                        PopupMenuItem(
                          value: 'resubmit',
                          child: Row(
                            children: [
                              const Icon(Icons.publish_outlined, size: 18),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  _ownerResubmitLabel(listing),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (!isOwner)
                        const PopupMenuItem(
                          value: 'report',
                          child: Row(
                            children: [
                              Icon(Icons.flag_outlined, size: 18),
                              SizedBox(width: 8),
                              Text('Пожаловаться'),
                            ],
                          ),
                        ),
                      if (isAdmin)
                        const PopupMenuItem(
                          value: 'delete_admin',
                          child: Row(
                            children: [
                              Icon(Icons.delete_outline, size: 18),
                              SizedBox(width: 8),
                              Text('Удалить объявление'),
                            ],
                          ),
                        ),
                    ],
                  ),
                ],
              ),
              bottomNavigationBar: wideDetail ? null : contactActions,
              body: Stack(
                children: [
                  ListView(
                    key: const ValueKey('listing_detail_body'),
                    controller: _scrollController,
                    physics:
                        _listingDetailScrollPhysics(Theme.of(context).platform),
                    padding: const EdgeInsets.fromLTRB(12, 3, 12, 20),
                    children: [
                      if (status != 'approved')
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(14),
                            color: _statusColor(context, status)
                                .withValues(alpha: 0.12),
                            border: Border.all(
                                color: _statusColor(context, status)
                                    .withValues(alpha: 0.35)),
                          ),
                          child: Row(
                            children: [
                              Icon(_statusIcon(status),
                                  color: _statusColor(context, status)),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  '${_statusTitle(status)}${status == 'pending' ? ' — проверяем объявление' : ''}',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w800),
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (status != 'approved' &&
                          status != 'pending' &&
                          listing.archiveNote.trim().isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(14),
                            color: Theme.of(context)
                                .colorScheme
                                .surfaceContainerHighest,
                            border: Border.all(
                              color:
                                  Theme.of(context).colorScheme.outlineVariant,
                            ),
                          ),
                          child: Text(
                            listing.archiveNote,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                      if (status == 'rejected' &&
                          rejectionReason.isNotEmpty &&
                          (isOwner || isAdmin)) ...[
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(14),
                            color: Colors.red.withValues(alpha: 0.08),
                            border: Border.all(
                                color: Colors.red.withValues(alpha: 0.25)),
                          ),
                          child: Text(
                            'Причина отклонения: $rejectionReason',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                      if (status != 'approved') const SizedBox(height: 12),
                      WebMarketplaceColumns(
                        secondaryWidth: 360,
                        primary: [
                          _Photos(
                              photoUrls: listing.photoUrls,
                              video: listing.video),
                          const SizedBox(
                            key: ValueKey('listing_detail_photo_bottom_gap'),
                            height: 10,
                          ),
                        ],
                        secondary: [
                          Text(
                            listing.title,
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 8),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: ListingPriceRow(
                              listing: listing,
                              style: const TextStyle(
                                  fontSize: 26, fontWeight: FontWeight.w800),
                            ),
                          ),
                          if (wideDetail) ...[
                            const SizedBox(height: 16),
                            contactActions,
                          ],
                        ],
                      ),
                      if (listing.hasVipPromotion) ...[
                        const SizedBox(height: 8),
                        Text(
                          'VIP-объявление',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: vipBorderColor(context),
                          ),
                        ),
                      ],
                      if (listing.primaryActivePromotion != null) ...[
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(14),
                            color: Colors.blue.withValues(alpha: 0.08),
                            border: Border.all(
                              color: Colors.blue.withValues(alpha: 0.24),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Активно: ${_promotionTitle(listing)}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              if (listing.primaryActivePromotion?.endsAt !=
                                  null) ...[
                                const SizedBox(height: 4),
                                Text(
                                  'Действует до: ${_formatExactTime(listing.primaryActivePromotion!.endsAt)} ${listing.primaryActivePromotion!.endsAt!.day.toString().padLeft(2, '0')}.${listing.primaryActivePromotion!.endsAt!.month.toString().padLeft(2, '0')}',
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                      if (listing.car?.mileageKm != null) ...[
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Icon(Icons.speed_outlined,
                                size: 18,
                                color: Theme.of(context).colorScheme.outline),
                            const SizedBox(width: 6),
                            Text(
                              'Пробег: ${listing.car!.mileageKm} км',
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                color: Theme.of(context).colorScheme.onSurface,
                              ),
                            ),
                          ],
                        ),
                      ],
                      if ((listing.clothesSize ?? '').trim().isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Icon(Icons.straighten_outlined,
                                size: 18,
                                color: Theme.of(context).colorScheme.outline),
                            const SizedBox(width: 6),
                            Text(
                              'Размер: ${listing.clothesSize!.trim()}',
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                color: Theme.of(context).colorScheme.onSurface,
                              ),
                            ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 10),
                      if (isOwner) ...[
                        FutureBuilder<dynamic>(
                          future: _walletFuture,
                          builder: (context, walletSnap) {
                            final walletService = context.read<WalletService>();
                            final cachedWallet = walletService.cachedWallet;
                            final wallet = walletSnap.data ?? cachedWallet;
                            final balance = wallet?.balance;
                            final canShowSellFaster =
                                listing.normalizedStatus == 'approved';
                            final canArchive =
                                listing.normalizedStatus == 'approved';
                            const ownerSecondaryLabel = 'Снять с публикации';
                            final showOwnerSecondaryAction = canArchive;
                            final walletError =
                                walletSnap.hasError && cachedWallet == null;
                            return Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(16),
                                color: Theme.of(context).colorScheme.surface,
                                border: Border.all(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .outlineVariant,
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      const Expanded(
                                        child: Text(
                                          'Управление объявлением',
                                          style: TextStyle(
                                            fontSize: 16,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ),
                                      if (listing.hasShowcasePromotion)
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 4,
                                          ),
                                          decoration: BoxDecoration(
                                            color: Colors.blue
                                                .withValues(alpha: 0.10),
                                            borderRadius:
                                                BorderRadius.circular(999),
                                          ),
                                          child: const Text(
                                            'Витрина',
                                            style: TextStyle(
                                              color: Colors.blue,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 12),
                                  SizedBox(
                                    width: double.infinity,
                                    child: canShowSellFaster
                                        ? FilledButton.icon(
                                            onPressed: () async {
                                              final updated =
                                                  await Navigator.of(context)
                                                      .push<bool>(
                                                MaterialPageRoute(
                                                  builder: (_) =>
                                                      SellFasterScreen(
                                                    listing: listing,
                                                  ),
                                                ),
                                              );
                                              if (updated == true && mounted) {
                                                setState(() {
                                                  _walletFuture = context
                                                      .read<WalletService>()
                                                      .getWallet();
                                                  _listingFuture = context
                                                      .read<ListingsService>()
                                                      .getListingById(
                                                        widget.listingId,
                                                      );
                                                });
                                              }
                                            },
                                            icon:
                                                const Icon(Icons.bolt_outlined),
                                            label:
                                                const Text('Продать быстрее'),
                                          )
                                        : const SizedBox.shrink(),
                                  ),
                                  if (canShowSellFaster)
                                    const SizedBox(height: 10),
                                  if (canEdit || canResubmit) ...[
                                    Row(
                                      children: [
                                        if (canEdit)
                                          Expanded(
                                            child: OutlinedButton.icon(
                                              onPressed: () {
                                                Navigator.of(context).push(
                                                  MaterialPageRoute(
                                                    builder: (_) =>
                                                        EditListingScreen(
                                                      listingId: listing.id,
                                                    ),
                                                  ),
                                                );
                                              },
                                              icon: const Icon(
                                                  Icons.edit_outlined),
                                              label: const Text(
                                                'Редактировать',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                          ),
                                        if (canEdit && canResubmit)
                                          const SizedBox(width: 10),
                                        if (canResubmit)
                                          Expanded(
                                            child: OutlinedButton.icon(
                                              onPressed: () =>
                                                  _resubmitListing(listing),
                                              icon: const Icon(
                                                Icons.publish_outlined,
                                              ),
                                              label: Text(
                                                _ownerResubmitLabel(listing),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 10),
                                  ],
                                  Row(
                                    children: [
                                      Expanded(
                                        child: OutlinedButton(
                                          onPressed: () {
                                            Navigator.of(context).push(
                                              MaterialPageRoute(
                                                builder: (_) =>
                                                    ListingStatsScreen(
                                                  listingId: listing.id,
                                                  initialFavoriteCount:
                                                      listing.favoriteCount,
                                                ),
                                              ),
                                            );
                                          },
                                          child: const Text('Статистика'),
                                        ),
                                      ),
                                      if (showOwnerSecondaryAction) ...[
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: OutlinedButton(
                                            onPressed: () async {
                                              final updated =
                                                  await runListingArchiveFlow(
                                                context,
                                                listingId: listing.id,
                                                listingsService: listingsSvc,
                                              );
                                              if (updated && mounted) {
                                                setState(() {});
                                              }
                                            },
                                            child: const Text(
                                              ownerSecondaryLabel,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    balance != null
                                        ? 'Доступно: $balance бонусов'
                                        : walletError
                                            ? 'Не удалось загрузить кошелёк'
                                            : 'Загрузка бонусов...',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  if (walletError) ...[
                                    const SizedBox(height: 6),
                                    OutlinedButton(
                                      onPressed: () {
                                        setState(() {
                                          _walletFuture = context
                                              .read<WalletService>()
                                              .getWallet();
                                        });
                                      },
                                      child: const Text('Повторить'),
                                    ),
                                  ],
                                  if (!listing.canPromote &&
                                      canShowSellFaster) ...[
                                    const SizedBox(height: 6),
                                    Text(
                                      _cannotPromoteText(
                                        listing.cannotPromoteReason,
                                      ),
                                      style: TextStyle(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .outline,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Align(
                                      alignment: Alignment.centerLeft,
                                      child: FilledButton(
                                        onPressed: () {
                                          Navigator.of(context).push(
                                            MaterialPageRoute(
                                              builder: (_) =>
                                                  const WalletScreen(),
                                            ),
                                          );
                                        },
                                        style: FilledButton.styleFrom(
                                          backgroundColor:
                                              AttaActionButtonColors.background(
                                                  context),
                                          foregroundColor:
                                              AttaActionButtonColors.foreground(
                                                  context),
                                          minimumSize: const Size(0, 34),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 14,
                                            vertical: 8,
                                          ),
                                          tapTargetSize:
                                              MaterialTapTargetSize.shrinkWrap,
                                          shape: RoundedRectangleBorder(
                                            borderRadius:
                                                BorderRadius.circular(12),
                                          ),
                                          textStyle: const TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        child: const Text('Получить бонусы'),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: 12),
                      ],
                      _SellerReviewsOverviewSection(
                        sellerId: listing.ownerId,
                        sellerName: sellerName,
                        listingId: listing.id,
                        ratingAverage: listing.sellerRatingAverage,
                        ratingCount: listing.sellerRatingCount,
                        reviewsService: context.read<ReviewsService>(),
                      ),
                      const SizedBox(height: 12),
                      Builder(
                        builder: (ctx) {
                          final cityShort = listing.cityShort.trim();
                          final address = listing.cityFull.trim();
                          final hasAddress = address.isNotEmpty;
                          final color = Theme.of(ctx).colorScheme.primary;
                          final mapLabel =
                              cityShort.isNotEmpty ? cityShort : address;
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              InkWell(
                                onTap: hasAddress
                                    ? () => Navigator.of(ctx).push(
                                          MaterialPageRoute(
                                            builder: (_) =>
                                                ListingLocationMapScreen(
                                              listing: listing,
                                            ),
                                          ),
                                        )
                                    : null,
                                borderRadius: BorderRadius.circular(8),
                                child: Text(
                                  hasAddress
                                      ? mapLabel
                                      : '\u0413\u043e\u0440\u043e\u0434 \u043d\u0435 \u0443\u043a\u0430\u0437\u0430\u043d',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: hasAddress ? color : null,
                                    decoration: hasAddress
                                        ? TextDecoration.underline
                                        : null,
                                  ),
                                ),
                              ),
                              if (address.isNotEmpty &&
                                  address != mapLabel) ...[
                                const SizedBox(height: 4),
                                Text(
                                  address,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Theme.of(ctx).colorScheme.outline,
                                  ),
                                ),
                              ],
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 8),
                      AttaCoolSurface(
                        boxShadows: attaCoolSoftCardShadows(context),
                        lightSurfaceColor: attaOptimizedSurface(context),
                        borderSide: attaPlainOutline(context),
                        borderRadius: 14,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 10),
                          child: Row(
                            children: [
                              Icon(Icons.schedule,
                                  size: 18,
                                  color: Theme.of(context).colorScheme.outline),
                              const SizedBox(width: 6),
                              Text(_publishedTimeText(listing.createdAt),
                                  style: TextStyle(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .outline)),
                              const Spacer(),
                              Icon(Icons.remove_red_eye_outlined,
                                  size: 18,
                                  color: Theme.of(context).colorScheme.outline),
                              const SizedBox(width: 6),
                              Text('${_latestViewCount ?? listing.viewCount}',
                                  style: TextStyle(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .outline)),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      if (deliveryNames.isNotEmpty)
                        AttaCoolSurface(
                          boxShadows: attaCoolSoftCardShadows(context),
                          lightSurfaceColor: attaOptimizedSurface(context),
                          borderSide: attaPlainOutline(context),
                          borderRadius: 14,
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child:
                                Text('Доставка: ${deliveryNames.join(', ')}'),
                          ),
                        )
                      else
                        AttaCoolSurface(
                          boxShadows: attaCoolSoftCardShadows(context),
                          lightSurfaceColor: attaOptimizedSurface(context),
                          borderSide: attaPlainOutline(context),
                          borderRadius: 14,
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Text('Доставка: не указано',
                                style: TextStyle(
                                    color:
                                        Theme.of(context).colorScheme.outline)),
                          ),
                        ),
                      const SizedBox(height: 12),
                      if (specs.isNotEmpty)
                        _buildCarSpecsSection(context, specs),
                      if (specs.isNotEmpty) const SizedBox(height: 12),
                      _buildDescriptionSection(context, listing.description),
                      const SizedBox(height: 12),
                      _SellerInfoSection(
                        listingId: listing.id,
                        hasCallContact: listing.hasCallContact,
                        sellerId: listing.ownerId,
                        initialSellerName: sellerName,
                        initialSellerAvatar: sellerAvatar,
                        initialSellerLevel: listing.sellerLevel,
                        phone: listing.phone,
                        phoneHidden: listing.phoneHidden,
                        presence: presence,
                        profileService: context.read<ProfileService>(),
                        sellerInitialBuilder: _sellerInitial,
                      ),
                      const SizedBox(height: 12),
                      _SimilarListingsSection(
                        trackUsageAnalytics: widget.trackUsageAnalytics,
                        baseListing: listing,
                        currentUserId: myUid,
                        listingsSvc: listingsSvc,
                        favs: favs,
                        history: history,
                        reviews: context.read<ReviewsService>(),
                        scrollController: _scrollController,
                        platform: Theme.of(context).platform,
                      ),
                      const SizedBox(height: 12),
                      if (isOwner)
                        Text(
                          status == 'approved'
                              ? 'Это ваше объявление. Сообщения доступны покупателям.'
                              : 'Это ваше объявление. Сейчас оно: ${_statusTitle(status)}.',
                          style: TextStyle(
                              color: Theme.of(context).colorScheme.outline),
                        ),
                    ],
                  ),
                  if (wideDetail)
                    AnimatedBuilder(
                      animation: _scrollController,
                      builder: (context, _) {
                        if (!_scrollController.hasClients ||
                            _scrollController.offset < 240) {
                          return const SizedBox.shrink();
                        }
                        return Positioned(
                          top: 0,
                          left: 0,
                          right: 0,
                          child: Material(
                            elevation: 3,
                            color: Theme.of(context).colorScheme.surface,
                            child: Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 20),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(listing.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis),
                                  ),
                                  const SizedBox(width: 16),
                                  ListingPriceRow(listing: listing),
                                  SizedBox(width: 330, child: contactActions),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

ScrollPhysics? _listingDetailScrollPhysics(TargetPlatform platform) {
  if (platform == TargetPlatform.iOS) {
    return const ClampingScrollPhysics();
  }
  return null;
}

String _adminDeleteErrorText(Object error) {
  if (error is ApiException && error.message.trim().isNotEmpty) {
    return error.message.trim();
  }
  return 'Не удалось удалить объявление. Попробуйте ещё раз.';
}

String _listingOpenErrorText(Object error) {
  if (shouldShowNetworkVpnHint(error)) {
    return kNetworkVpnHintMessage;
  }
  if (error is ApiException) {
    if (error.isUnauthorized) {
      return 'Войдите снова, чтобы открыть это объявление';
    }
    if (error.isNotFound || error.statusCode == 403) {
      return 'Объявление не найдено или больше недоступно';
    }
    if (error.message.trim().isNotEmpty) {
      return error.message.trim();
    }
  }
  return 'Не удалось открыть объявление.';
}

class _SellerReviewsOverviewSection extends StatefulWidget {
  const _SellerReviewsOverviewSection({
    required this.sellerId,
    required this.sellerName,
    required this.listingId,
    required this.ratingAverage,
    required this.ratingCount,
    required this.reviewsService,
  });

  final String sellerId;
  final String sellerName;
  final String listingId;
  final double? ratingAverage;
  final int? ratingCount;
  final ReviewsService reviewsService;

  @override
  State<_SellerReviewsOverviewSection> createState() =>
      _SellerReviewsOverviewSectionState();
}

class _SellerReviewsOverviewSectionState
    extends State<_SellerReviewsOverviewSection> {
  List<Map<String, dynamic>> _rows = const <Map<String, dynamic>>[];
  Object? _error;
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    _rows = widget.reviewsService.peekSellerReviews(widget.sellerId);
    if (widget.ratingCount == null) {
      _loadReviews(useCache: true);
    }
  }

  Future<void> _loadReviews({bool useCache = false}) async {
    if (_isLoading) return;
    if (useCache &&
        widget.reviewsService.hasFreshSellerReviews(widget.sellerId)) {
      return;
    }
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final rows = useCache
          ? await widget.reviewsService.getSellerReviews(widget.sellerId)
          : await widget.reviewsService.refreshSellerReviews(widget.sellerId);
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _isLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading && _rows.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          color: Theme.of(context).colorScheme.surface,
          border: Border.all(
            color: Theme.of(context).dividerColor.withValues(alpha: 0.18),
          ),
        ),
        child: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SkeletonLine(width: 90, height: 18),
            SizedBox(height: 14),
            SkeletonLine(width: 140, height: 16),
            SizedBox(height: 14),
            SkeletonLine(height: 48),
          ],
        ),
      );
    }

    if (_error != null && _rows.isEmpty) {
      return _InlineSectionError(
        title: 'Не удалось загрузить отзывы',
        onRetry: _loadReviews,
      );
    }

    var average = widget.ratingAverage ?? 0.0;
    var count = widget.ratingCount ?? 0;
    if (widget.ratingCount == null) {
      double sum = 0;
      for (final row in _rows) {
        final rating = row['rating'];
        if (rating is num) {
          sum += rating.toDouble();
          count += 1;
        }
      }
      average = count == 0 ? 0.0 : (sum / count);
    }

    return AttaCoolSurface(
      boxShadows: attaCoolSoftCardShadows(context),
      lightSurfaceColor: attaOptimizedSurface(context),
      borderSide: attaPlainOutline(context),
      borderRadius: 14,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            child: Row(
              children: [
                const Icon(Icons.star, size: 18, color: Colors.amber),
                const SizedBox(width: 6),
                Text(
                  average.toStringAsFixed(1),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(width: 6),
                Text(
                  '($count)',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.outline,
                  ),
                ),
                if (_isLoading) ...[
                  const SizedBox(width: 8),
                  const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ],
              ],
            ),
          ),
          if (_error != null) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Не удалось обновить отзывы',
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: _loadReviews,
                    child: const Text('Повторить'),
                  ),
                ],
              ),
            ),
          ],
          const Divider(height: 1),
          ListTile(
            dense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12),
            leading: Icon(
              Icons.rate_review_outlined,
              color: Theme.of(context).colorScheme.primary,
            ),
            title: const Text('Отзывы продавца'),
            subtitle:
                count == 0 ? const Text('У продавца пока нет отзывов') : null,
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => SellerReviewsScreen(
                    sellerId: widget.sellerId,
                    sellerName: widget.sellerName,
                    listingId: widget.listingId,
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _SellerInfoSection extends StatefulWidget {
  const _SellerInfoSection({
    required this.listingId,
    required this.hasCallContact,
    required this.sellerId,
    required this.initialSellerName,
    required this.initialSellerAvatar,
    required this.initialSellerLevel,
    required this.phone,
    required this.phoneHidden,
    required this.presence,
    required this.profileService,
    required this.sellerInitialBuilder,
  });

  final String listingId;
  final bool hasCallContact;
  final String sellerId;
  final String initialSellerName;
  final String initialSellerAvatar;
  final String? initialSellerLevel;
  final String phone;
  final bool phoneHidden;
  final PresenceService presence;
  final ProfileService profileService;
  final String Function(String name) sellerInitialBuilder;

  @override
  State<_SellerInfoSection> createState() => _SellerInfoSectionState();
}

class _SellerInfoSectionState extends State<_SellerInfoSection> {
  Map<String, dynamic> _profile = const <String, dynamic>{};
  Object? _error;
  bool _isLoading = false;
  bool _profileLoaded = false;

  @override
  void initState() {
    super.initState();
    _profile = widget.profileService.getCachedProfile(widget.sellerId);
    _loadProfile();
  }

  Future<void> _loadProfile() async {
    if (_isLoading) return;
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final profile = await widget.profileService.getProfile(widget.sellerId);
      if (!mounted) return;
      setState(() {
        _profile = profile;
        _profileLoaded = true;
        _isLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _isLoading = false;
      });
    }
  }

  String get _sellerName {
    final row = _profile;
    final displayName =
        (row['display_name'] ?? row['name'] ?? '').toString().trim();
    if (displayName.isNotEmpty) return displayName;
    final fallback = widget.initialSellerName.trim();
    return fallback.isEmpty ? 'Пользователь' : fallback;
  }

  String get _sellerAvatar {
    final row = _profile;
    final avatar =
        (row['avatar_url'] ?? row['photo_url'] ?? '').toString().trim();
    if (avatar.isNotEmpty) return avatar;
    return widget.initialSellerAvatar.trim();
  }

  String? get _sellerLevel {
    if (_profileLoaded) return SellerLevelBadge.levelFromRow(_profile);
    return SellerLevelBadge.levelFromRow(_profile) ??
        SellerLevelBadge.levelFromRow({
          'sellerLevel': widget.initialSellerLevel,
        });
  }

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => SellerPublicProfileScreen(
              sellerId: widget.sellerId,
              initialSellerName: _sellerName,
              initialSellerAvatar: _sellerAvatar,
              initialSellerPhone: widget.phone,
              initialListingId: widget.listingId,
              initialHasCallContact: widget.hasCallContact,
            ),
          ),
        );
      },
      child: AttaCoolSurface(
        boxShadows: attaCoolSoftCardShadows(context),
        lightSurfaceColor: attaOptimizedSurface(context),
        borderSide: attaPlainOutline(context),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Text(
                    'Продавец',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                  ),
                  if (_isLoading) ...[
                    const SizedBox(width: 8),
                    const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ],
                ],
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Не удалось обновить данные продавца',
                        style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: _loadProfile,
                      child: const Text('Повторить'),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 10),
              Row(
                children: [
                  StreamBuilder<bool>(
                    stream: widget.presence.streamIsOnline(widget.sellerId),
                    builder: (context, onlineSnap) {
                      final isOnline = onlineSnap.data == true;
                      return PresenceBadge(
                        isOnline: isOnline,
                        child: RemoteAvatar(
                          imageUrl: _sellerAvatar,
                          fallbackText:
                              widget.sellerInitialBuilder(_sellerName),
                          radius: 22,
                          textStyle: const TextStyle(
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      );
                    },
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                _sellerName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w800),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          widget.phoneHidden
                              ? 'Телефон: скрыт'
                              : widget.phone.trim().isEmpty
                                  ? 'Телефон: не указан'
                                  : 'Телефон: ${formatRussianPhone(widget.phone)}',
                          style: TextStyle(
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AdminCopyUserIdButton(userId: widget.sellerId),
                      if (_sellerLevel != null) ...[
                        const SizedBox(height: 4),
                        SellerLevelBadge(
                          level: _sellerLevel,
                          size: SellerLevelBadgeSize.compact,
                        ),
                      ],
                    ],
                  ),
                  Icon(
                    Icons.chevron_right,
                    color: Theme.of(context).colorScheme.outline,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                'Открыть профиль продавца',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.outline,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SimilarListingsSection extends StatefulWidget {
  final bool trackUsageAnalytics;
  final Listing baseListing;
  final String currentUserId;
  final ListingsService listingsSvc;
  final FavoritesService favs;
  final ListingHistoryService history;
  final ReviewsService reviews;
  final ScrollController scrollController;
  final TargetPlatform platform;

  const _SimilarListingsSection({
    required this.trackUsageAnalytics,
    required this.baseListing,
    required this.currentUserId,
    required this.listingsSvc,
    required this.favs,
    required this.history,
    required this.reviews,
    required this.scrollController,
    required this.platform,
  });

  @override
  State<_SimilarListingsSection> createState() =>
      _SimilarListingsSectionState();
}

class _SimilarListingsSectionState extends State<_SimilarListingsSection> {
  final GlobalKey _sectionKey = GlobalKey();

  List<Listing> _items = const <Listing>[];
  Object? _error;
  bool _isLoading = false;
  bool _preserveEmptyExtentAtBottom = false;
  bool _wasAtBottomWhenLoadingStarted = false;
  double _preservedEmptyExtent = 0;

  @override
  void initState() {
    super.initState();
    widget.scrollController.addListener(_releasePreservedExtentAfterScrollUp);
    _loadSimilar();
  }

  @override
  void dispose() {
    widget.scrollController
        .removeListener(_releasePreservedExtentAfterScrollUp);
    super.dispose();
  }

  Future<void> _loadSimilar() async {
    if (_isLoading) return;
    _wasAtBottomWhenLoadingStarted = _isIosDetailBottomEdge();
    _debugLogBottomState('setState loading');
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final items = await widget.listingsSvc.getSimilarListings(
        widget.baseListing,
      );
      if (!mounted) return;
      final preserveEmptyExtent =
          items.isEmpty && _wasAtBottomWhenLoadingStarted;
      final currentHeight = _sectionKey.currentContext?.size?.height ?? 300;
      _debugLogBottomState('setState success count=${items.length}');
      setState(() {
        _items = items;
        _isLoading = false;
        _preserveEmptyExtentAtBottom = preserveEmptyExtent;
        _preservedEmptyExtent =
            preserveEmptyExtent ? currentHeight : _preservedEmptyExtent;
      });
      _debugLogAfterLayout('after success');
    } catch (error) {
      if (!mounted) return;
      _debugLogBottomState('setState error');
      setState(() {
        _error = error;
        _isLoading = false;
        _preserveEmptyExtentAtBottom = false;
      });
      _debugLogAfterLayout('after error');
    }
  }

  bool _isIosDetailBottomEdge() {
    if (widget.platform != TargetPlatform.iOS) {
      return false;
    }
    final position = _scrollPositionOrNull();
    if (position == null) return false;
    return position.pixels >= position.maxScrollExtent - 0.5 ||
        position.extentAfter <= 0.5;
  }

  void _releasePreservedExtentAfterScrollUp() {
    if (!_preserveEmptyExtentAtBottom) {
      return;
    }
    final position = _scrollPositionOrNull();
    if (position == null || position.extentAfter <= 24) {
      return;
    }
    setState(() {
      _preserveEmptyExtentAtBottom = false;
    });
    _debugLogAfterLayout('released preserved empty extent');
  }

  ScrollPosition? _scrollPositionOrNull() {
    if (!mounted || !widget.scrollController.hasClients) {
      return null;
    }
    return widget.scrollController.position;
  }

  void _debugLogBottomState(String reason) {
    assert(() {
      final mediaQueryElement =
          context.getElementForInheritedWidgetOfExactType<MediaQuery>();
      final mediaQuery = mediaQueryElement?.widget is MediaQuery
          ? mediaQueryElement!.widget as MediaQuery
          : null;
      final position = _scrollPositionOrNull();
      final hasDimensions = position?.hasContentDimensions ?? false;
      final height = _sectionKey.currentContext?.size?.height;
      debugPrint(
        'ATTA listing detail bottom: $reason '
        'pixels=${hasDimensions ? position?.pixels.toStringAsFixed(1) : null} '
        'max=${hasDimensions ? position?.maxScrollExtent.toStringAsFixed(1) : null} '
        'after=${hasDimensions ? position?.extentAfter.toStringAsFixed(1) : null} '
        'safeBottom=${mediaQuery?.data.padding.bottom.toStringAsFixed(1)} '
        'viewBottom=${mediaQuery?.data.viewPadding.bottom.toStringAsFixed(1)} '
        'similarHeight=${height?.toStringAsFixed(1)} '
        'similarCount=${_items.length} '
        'loading=$_isLoading '
        'preserveEmpty=$_preserveEmptyExtentAtBottom',
      );
      return true;
    }());
  }

  void _debugLogAfterLayout(String reason) {
    assert(() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _debugLogBottomState(reason);
      });
      return true;
    }());
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading && _items.isEmpty) {
      return Column(
        key: _sectionKey,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Похожие объявления',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 270,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: 2,
              separatorBuilder: (_, __) => const SizedBox(width: 10),
              itemBuilder: (_, __) => Container(
                width: 190,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  color: Theme.of(context).colorScheme.surface,
                  border: Border.all(
                    color: Theme.of(context).colorScheme.outlineVariant,
                  ),
                ),
                child: const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SkeletonBox(height: 120, radius: 12),
                    SizedBox(height: 12),
                    SkeletonLine(width: 120, height: 14),
                    SizedBox(height: 8),
                    SkeletonLine(width: 90, height: 18),
                    SizedBox(height: 8),
                    SkeletonLine(width: 60, height: 12),
                    SizedBox(height: 8),
                    SkeletonLine(width: 80, height: 12),
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    }

    if (_error != null && _items.isEmpty) {
      return KeyedSubtree(
        key: _sectionKey,
        child: _InlineSectionError(
          title: 'Не удалось загрузить похожие объявления',
          onRetry: _loadSimilar,
        ),
      );
    }

    if (_items.isEmpty) {
      if (_preserveEmptyExtentAtBottom && _preservedEmptyExtent > 0) {
        return SizedBox(
          key: _sectionKey,
          height: _preservedEmptyExtent,
        );
      }
      return KeyedSubtree(
        key: _sectionKey,
        child: const SizedBox.shrink(),
      );
    }

    return Column(
      key: _sectionKey,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Похожие объявления',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
        ),
        if (_error != null) ...[
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Не удалось обновить похожие объявления',
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ),
              TextButton(
                onPressed: _loadSimilar,
                child: const Text('Повторить'),
              ),
            ],
          ),
        ] else
          const SizedBox(height: 10),
        SizedBox(
          height: 270,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: _items.length,
            separatorBuilder: (_, __) => const SizedBox(width: 10),
            itemBuilder: (context, index) {
              final item = _items[index];
              return SizedBox(
                width: 190,
                child: FavoriteListingCard(
                  listing: item,
                  favoritesService: widget.favs,
                  userId: widget.currentUserId,
                  isSeen: widget.history.hasViewed(item.id),
                  reviews: widget.reviews,
                  whiteSurfaceInLightTheme: true,
                  ordinaryCardShadows: attaCoolSoftCardShadows(context),
                  ordinaryCardColor: attaOptimizedSurface(context),
                  ordinaryCardBorder: attaPlainOutline(context),
                  onError: (error) {
                    if (!context.mounted) return;
                    showAppSnack(
                      context,
                      'Не удалось изменить избранное: $error',
                      isError: true,
                    );
                  },
                  onOpen: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => ListingDetailScreen(
                          listingId: item.id,
                          trackUsageAnalytics: widget.trackUsageAnalytics),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _InlineSectionError extends StatelessWidget {
  const _InlineSectionError({
    required this.title,
    required this.onRetry,
  });

  final String title;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        color: Theme.of(context).colorScheme.surface,
        border: Border.all(
          color: Theme.of(context).colorScheme.outlineVariant,
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          OutlinedButton(
            onPressed: onRetry,
            child: const Text('Повторить'),
          ),
        ],
      ),
    );
  }
}

Widget _kv(String k, String v) {
  return Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
            width: 120,
            child:
                Text(k, style: const TextStyle(fontWeight: FontWeight.w600))),
        const SizedBox(width: 10),
        Expanded(child: Text(v)),
      ],
    ),
  );
}

class _Photos extends StatefulWidget {
  final List<String> photoUrls;
  final ListingVideo? video;
  const _Photos({required this.photoUrls, this.video});

  @override
  State<_Photos> createState() => _PhotosState();
}

class _PhotosState extends State<_Photos> {
  final PageController _controller = PageController();
  int _page = 0;

  @override
  Widget build(BuildContext context) {
    final photoUrls = widget.photoUrls;
    final items = <_GalleryItem>[
      if (photoUrls.isNotEmpty) _GalleryItem.photo(photoUrls.first),
      if (widget.video != null) _GalleryItem.video(widget.video!),
      ...photoUrls.skip(1).map(_GalleryItem.photo),
    ];

    if (items.isEmpty) {
      return Container(
        height: 260,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          color: Theme.of(context).brightness == Brightness.light
              ? Colors.white
              : Theme.of(context).colorScheme.surfaceContainerHighest,
          border: Border.fromBorderSide(attaPlainOutline(context)),
          boxShadow: attaCoolSoftCardShadows(context),
        ),
        child: const Center(
            child: Icon(Icons.image_not_supported_outlined, size: 48)),
      );
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.fromBorderSide(attaPlainOutline(context)),
        boxShadow: attaCoolSoftCardShadows(context),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: AspectRatio(
          aspectRatio: 4 / 3,
          child: Stack(
            children: [
              DesktopWebPhotoNavigation(
                currentIndex: _page,
                photoCount: items.length,
                onPrevious: () => _controller.previousPage(
                  duration: const Duration(milliseconds: 300),
                  curve: Curves.easeInOut,
                ),
                onNext: () => _controller.nextPage(
                  duration: const Duration(milliseconds: 300),
                  curve: Curves.easeInOut,
                ),
                child: PageView.builder(
                  controller: _controller,
                  itemCount: items.length,
                  onPageChanged: (i) => setState(() => _page = i),
                  itemBuilder: (_, i) {
                    final item = items[i];
                    return Padding(
                      padding: items.length > 1
                          ? const EdgeInsets.symmetric(horizontal: 4)
                          : EdgeInsets.zero,
                      child: GestureDetector(
                        onTap: () async {
                          if (item.video != null) {
                            final uri = Uri.tryParse(item.video!.playbackUrl);
                            if (uri != null) {
                              final opened = await launchUrl(
                                uri,
                                mode: LaunchMode.inAppBrowserView,
                              );
                              if (!opened) {
                                await launchUrl(uri,
                                    mode: LaunchMode.externalApplication);
                              }
                            }
                            return;
                          }
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => PhotoViewerScreen(
                                photoUrls: photoUrls,
                                initialIndex:
                                    i > 1 && widget.video != null ? i - 1 : i,
                              ),
                            ),
                          );
                        },
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            MediaPreviewBox(
                              imageUrl: item.imageUrl,
                              categoryHint: 'listings',
                              borderRadius: 0,
                              listingLoadingPlaceholder: true,
                            ),
                            if (item.video != null)
                              const Center(
                                child: CircleAvatar(
                                  radius: 30,
                                  backgroundColor: Colors.black54,
                                  child: Icon(Icons.play_arrow_rounded,
                                      color: Colors.white, size: 42),
                                ),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              Positioned(
                right: 10,
                bottom: 10,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    '${_page + 1}/${items.length}',
                    style: const TextStyle(
                        color: Colors.white, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GalleryItem {
  const _GalleryItem.photo(this.imageUrl) : video = null;
  _GalleryItem.video(ListingVideo value)
      : imageUrl = value.thumbnailUrl,
        video = value;

  final String imageUrl;
  final ListingVideo? video;
}
