import '../home/web_marketplace_layout.dart';
import 'dart:async';

import 'package:atta/src/features/listings/listing_detail_screen.dart';
import 'package:atta/src/models/listing.dart';
import 'package:atta/src/services/api/api_config.dart';
import 'package:atta/src/services/api/api_exception.dart';
import 'package:atta/src/services/auth_service.dart';
import 'package:atta/src/services/favorites_service.dart';
import 'package:atta/src/services/follow_service.dart';
import 'package:atta/src/services/listing_history_service.dart';
import 'package:atta/src/services/listings_service.dart';
import 'package:atta/src/services/main_shell_controller.dart';
import 'package:atta/src/services/notifications_service.dart';
import 'package:atta/src/services/reviews_service.dart';
import 'package:atta/src/services/saved_search_service.dart';
import 'package:atta/src/utils/app_snackbar.dart';
import 'package:atta/src/utils/price_formatter.dart';
import 'package:atta/src/theme/soft_shadows.dart';
import 'package:atta/src/widgets/atta_cool_surface.dart';
import 'package:atta/src/widgets/listing_card.dart';
import 'package:atta/src/widgets/listing_promotion_badges.dart';
import 'package:atta/src/widgets/skeletons.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:atta/src/widgets/atta_refresh_indicator.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

const Duration _privateTabLoadTimeout = Duration(seconds: 12);
const Color _favoritesDarkSurface = Color(0xFF000000);
const Color _favoritesDarkBackground = Color(0xFF080C12);
const Color _favoritesLightBackground = Color(0xFFF5F8FC);

Widget _favoritesTheme(BuildContext context, Widget child) {
  final theme = Theme.of(context);
  final isDark = theme.brightness == Brightness.dark;
  final scheme = theme.colorScheme;
  return Theme(
    data: isDark
        ? theme.copyWith(
            scaffoldBackgroundColor: _favoritesDarkBackground,
            appBarTheme: theme.appBarTheme.copyWith(
              backgroundColor: _favoritesDarkSurface,
              surfaceTintColor: Colors.transparent,
            ),
            colorScheme: scheme.copyWith(
              surface: _favoritesDarkSurface,
              surfaceContainerLowest: _favoritesDarkSurface,
              surfaceContainerLow: _favoritesDarkSurface,
              surfaceContainer: _favoritesDarkSurface,
              surfaceContainerHigh: _favoritesDarkSurface,
              surfaceContainerHighest: _favoritesDarkSurface,
            ),
          )
        : theme.copyWith(
            scaffoldBackgroundColor: _favoritesLightBackground,
            appBarTheme: theme.appBarTheme.copyWith(
              backgroundColor: Colors.white,
              surfaceTintColor: Colors.transparent,
            ),
          ),
    child: child,
  );
}

void _debugFavoritesLog(String message) {
  assert(() {
    debugPrint(message);
    return true;
  }());
}

Tab _favoriteListingsTab(FavoritesService service, String uid) => Tab(
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          const Text('Объявления', maxLines: 1),
          PositionedDirectional(
            end: 0,
            top: -11,
            child: ValueListenableBuilder<int>(
              valueListenable: service.favoriteTotal(uid),
              builder: (_, total, __) => Text(
                '$total',
                key: const Key('favorites-total'),
                textScaler: TextScaler.noScaling,
                style: const TextStyle(
                  fontSize: 10,
                  height: 1,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );

class FavoritesScreen extends StatefulWidget {
  const FavoritesScreen({super.key});

  @override
  State<FavoritesScreen> createState() => _FavoritesScreenState();
}

class _FavoritesScreenState extends State<FavoritesScreen>
    with SingleTickerProviderStateMixin {
  final Set<String> _pendingDeletedSearchKeys = <String>{};
  late final TabController _tabController;
  bool _bulkRemoving = false;

  @override
  void initState() {
    super.initState();
    final user = context.read<AuthService>().currentUser;
    _debugFavoritesLog('Favorites open');
    _debugFavoritesLog(
      user == null
          ? 'Favorites load skipped reason=no_user'
          : 'auth ready user=${user.uid}',
    );
    _tabController = TabController(length: 4, vsync: this);
    _tabController.addListener(_handleTabChanged);
  }

  void _handleTabChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _showFavoriteActions(String userId) async {
    if (_bulkRemoving || _tabController.index != 0) return;
    final inactiveOnly = await showModalBottomSheet<bool>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.delete_sweep_outlined),
              title: const Text('Удалить всё'),
              onTap: () => Navigator.pop(sheetContext, false),
            ),
            ListTile(
              leading: const Icon(Icons.hide_source_outlined),
              title: const Text('Удалить неактивные'),
              onTap: () => Navigator.pop(sheetContext, true),
            ),
          ],
        ),
      ),
    );
    if (inactiveOnly == null || !mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(inactiveOnly
            ? 'Удалить неактивные?'
            : 'Удалить всё из избранного?'),
        content: Text(inactiveOnly
            ? 'Активные объявления останутся.'
            : 'Все объявления будут убраны из избранного.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Нет'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Да'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _bulkRemoving = true);
    try {
      final removed = await context.read<FavoritesService>().removeMany(
            uid: userId,
            inactiveOnly: inactiveOnly,
          );
      if (!mounted) return;
      showAppSnack(context, 'Удалено из избранного: $removed');
    } catch (error) {
      if (!mounted) return;
      showAppSnack(context, 'Не удалось обновить избранное: $error',
          isError: true);
    } finally {
      if (mounted) setState(() => _bulkRemoving = false);
    }
  }

  List<Widget>? _favoriteAppBarActions(String userId) =>
      _tabController.index == 0
          ? <Widget>[
              IconButton(
                key: const ValueKey('favorites_bulk_menu'),
                tooltip: 'Действия',
                onPressed:
                    _bulkRemoving ? null : () => _showFavoriteActions(userId),
                icon: const Icon(Icons.more_vert),
              ),
            ]
          : null;

  @override
  void dispose() {
    _tabController.removeListener(_handleTabChanged);
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final user = context.read<AuthService>().currentUser;
    if (user == null) {
      return const Scaffold(
        body: Center(child: Text('Нужно войти в аккаунт')),
      );
    }

    final favs = context.read<FavoritesService>();
    final follows = context.read<FollowService>();
    final listings = context.read<ListingsService>();
    final notifications = context.read<NotificationsService>();
    final savedSearches = context.read<SavedSearchService>();
    final history = context.watch<ListingHistoryService>();
    final reviews = context.read<ReviewsService>();

    if (ApiConfig.useTimewebBackend) {
      return _favoritesTheme(
        context,
        _TimewebFavoritesScreen(
          tabController: _tabController,
          userId: user.uid,
          favs: favs,
          follows: follows,
          listings: listings,
          notifications: notifications,
          savedSearches: savedSearches,
          history: history,
          reviews: reviews,
          pendingDeletedSearchKeys: _pendingDeletedSearchKeys,
          appBarActions: _favoriteAppBarActions(user.uid),
        ),
      );
    }

    return _favoritesTheme(
      context,
      StreamBuilder<List<Map<String, dynamic>>>(
        stream: notifications.streamPersonal(user.uid),
        initialData: notifications.peekPersonal(user.uid),
        builder: (context, unreadSnap) {
          final unreadRows = (unreadSnap.data ?? const <Map<String, dynamic>>[])
              .where((row) => row['is_read'] != true)
              .toList();
          final hasUnreadSavedSearchMatches =
              unreadRows.any(notifications.isSavedSearchNotification);
          final hasUnreadFollowedListings =
              unreadRows.any(notifications.isFollowedListingNotification);

          return Scaffold(
            appBar: AppBar(
              title: const Text('Избранное'),
              actions: _favoriteAppBarActions(user.uid),
              bottom: TabBar(
                controller: _tabController,
                isScrollable: true,
                tabs: [
                  _favoriteListingsTab(favs, user.uid),
                  Tab(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('Поиски'),
                        if (hasUnreadSavedSearchMatches) ...[
                          const SizedBox(width: 6),
                          const Icon(Icons.brightness_1,
                              size: 8, color: Colors.red),
                        ],
                      ],
                    ),
                  ),
                  const Tab(text: 'Просмотренные'),
                  Tab(
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Text('Подписки'),
                    if (hasUnreadFollowedListings) ...[
                      const SizedBox(width: 6),
                      const Icon(Icons.brightness_1,
                          size: 8, color: Colors.red),
                    ],
                  ])),
                ],
              ),
            ),
            body: TabBarView(
              controller: _tabController,
              children: [
                StreamBuilder<Set<String>>(
                  stream: favs.streamFavoriteIds(user.uid),
                  builder: (context, favSnap) {
                    final idsSet = favSnap.data ?? <String>{};
                    if (idsSet.isEmpty) {
                      return const Center(
                        child: Text('Пока нет избранных объявлений'),
                      );
                    }

                    return StreamBuilder<List<Listing>>(
                      stream:
                          listings.streamListings(category: 'Все', search: ''),
                      builder: (context, listSnap) {
                        if (!listSnap.hasData) {
                          return const Center(
                              child: CircularProgressIndicator());
                        }

                        final all = listSnap.data ?? <Listing>[];
                        final favListings = all
                            .where((listing) => idsSet.contains(listing.id))
                            .toList();

                        final foundIds =
                            favListings.map((listing) => listing.id).toSet();
                        final missingIds = idsSet.difference(foundIds);
                        if (missingIds.isNotEmpty) {
                          for (final id in missingIds) {
                            favs.toggleFavorite(
                              uid: user.uid,
                              listingId: id,
                              makeFavorite: false,
                            );
                          }
                        }

                        if (favListings.isEmpty) {
                          return const Center(
                            child: Text('Нет доступных объявлений в избранном'),
                          );
                        }

                        return ListView.separated(
                          padding: const EdgeInsets.all(12),
                          itemCount: favListings.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 10),
                          itemBuilder: (_, i) {
                            final listing = favListings[i];
                            final photo = listing.photoUrls.isNotEmpty
                                ? listing.photoUrls.first
                                : null;

                            return AttaCoolSurface(
                              boxShadows: attaHomeSoftCardShadows(context),
                              darkSurfaceColor: _favoritesDarkSurface,
                              child: ListTile(
                                onTap: () => Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => ListingDetailScreen(
                                        listingId: listing.id),
                                  ),
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                visualDensity:
                                    const VisualDensity(vertical: 1.5),
                                tileColor: Colors.transparent,
                                leading: ClipRRect(
                                  borderRadius: BorderRadius.circular(12),
                                  child: SizedBox(
                                    width: 62,
                                    height: 62,
                                    child: Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        Container(
                                          color: Theme.of(context)
                                              .colorScheme
                                              .surfaceContainerHighest,
                                          child: photo == null
                                              ? const Icon(Icons
                                                  .image_not_supported_outlined)
                                              : CachedNetworkImage(
                                                  imageUrl: photo,
                                                  fit: BoxFit.cover,
                                                ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                title: Text(
                                  listing.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                subtitle: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      '${formatPrice(listing.price)} ₽ • ${listing.category}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    if (listing.hasVipPromotion ||
                                        listing.hasBumpPromotion) ...[
                                      const SizedBox(height: 4),
                                      _FavoritePromotionBadges(
                                        showVip: listing.hasVipPromotion,
                                        showBump: listing.hasBumpPromotion,
                                      ),
                                    ],
                                  ],
                                ),
                                trailing: IconButton(
                                  tooltip: 'Убрать из избранного',
                                  icon: const Icon(Icons.favorite,
                                      color: Colors.red),
                                  onPressed: () => favs.toggleFavorite(
                                    uid: user.uid,
                                    listingId: listing.id,
                                    makeFavorite: false,
                                  ),
                                ),
                              ),
                            );
                          },
                        );
                      },
                    );
                  },
                ),
                StreamBuilder<List<SavedSearch>>(
                  stream: savedSearches.streamSavedSearches(user.uid),
                  builder: (context, snap) {
                    final items = (snap.data ?? const <SavedSearch>[])
                        .where(
                          (item) => !_pendingDeletedSearchKeys
                              .contains(item.queryKey),
                        )
                        .toList();
                    if (items.isEmpty) {
                      return const Center(
                        child: Text('Сохранённых поисков пока нет'),
                      );
                    }

                    return ListView.separated(
                      padding: const EdgeInsets.all(12),
                      itemCount: items.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (context, i) {
                        final item = items[i];
                        final summary = savedSearches.buildSummary(
                          search: item.search,
                          filters: item.toFilters(),
                        );

                        return AttaCoolSurface(
                          boxShadows: attaHomeSoftCardShadows(context),
                          darkSurfaceColor: _favoritesDarkSurface,
                          child: ListTile(
                            onTap: () => _openSavedSearchResults(context, item),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                            tileColor: Colors.transparent,
                            leading: Icon(
                              item.alertsEnabled
                                  ? Icons.favorite
                                  : Icons.favorite_border,
                              color: item.alertsEnabled ? Colors.red : null,
                            ),
                            title: _SavedSearchTitle(item: item),
                            subtitle: Text(summary),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  tooltip: item.alertsEnabled
                                      ? 'Выключить уведомления'
                                      : 'Включить уведомления',
                                  onPressed: () async {
                                    try {
                                      await savedSearches.setAlertsEnabled(
                                        savedSearchId: item.id,
                                        enabled: !item.alertsEnabled,
                                      );
                                    } catch (e) {
                                      if (!context.mounted) return;
                                      final message = savedSearches
                                              .isMissingTableError(e)
                                          ? SavedSearchService
                                              .missingTableMessage
                                          : 'Не удалось обновить уведомления: $e';
                                      showAppSnack(context, message,
                                          isError: true);
                                    }
                                  },
                                  icon: Icon(
                                    item.alertsEnabled
                                        ? Icons.notifications_active
                                        : Icons.notifications_off_outlined,
                                    color:
                                        item.alertsEnabled ? Colors.red : null,
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Удалить поиск',
                                  onPressed: () async {
                                    final confirmed = await showDialog<bool>(
                                      context: context,
                                      builder: (dialogContext) {
                                        return AlertDialog(
                                          title: const Text('Удалить поиск?'),
                                          content: Text(
                                            'Поиск "${item.title}" будет удалён из сохранённых.',
                                          ),
                                          actions: [
                                            TextButton(
                                              onPressed: () =>
                                                  Navigator.of(dialogContext)
                                                      .pop(false),
                                              child: const Text('Отмена'),
                                            ),
                                            FilledButton(
                                              onPressed: () =>
                                                  Navigator.of(dialogContext)
                                                      .pop(true),
                                              child: const Text('Удалить'),
                                            ),
                                          ],
                                        );
                                      },
                                    );

                                    if (confirmed != true) return;

                                    setState(() {
                                      _pendingDeletedSearchKeys
                                          .add(item.queryKey);
                                    });

                                    try {
                                      await savedSearches.deleteSavedSearch(
                                        userId: user.uid,
                                        queryKey: item.queryKey,
                                      );
                                      if (!context.mounted) return;
                                      showAppSnack(context, 'Поиск удалён');
                                    } catch (e) {
                                      if (!context.mounted) return;
                                      setState(() {
                                        _pendingDeletedSearchKeys
                                            .remove(item.queryKey);
                                      });
                                      showAppSnack(
                                        context,
                                        'Не удалось удалить поиск: $e',
                                        isError: true,
                                      );
                                    }
                                  },
                                  icon: const Icon(Icons.delete_outline),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
                _ViewedListingsTab(
                  userId: user.uid,
                  listings: listings,
                  favs: favs,
                  history: history,
                  reviews: reviews,
                ),
                StreamBuilder<List<FollowedSeller>>(
                  stream: follows.streamFollowedSellers(user.uid),
                  builder: (context, followSnap) {
                    final followedSellers =
                        followSnap.data ?? const <FollowedSeller>[];
                    if (followedSellers.isEmpty) {
                      return const Center(
                        child: Text(
                            'Подпишитесь на продавцов, чтобы видеть их новые объявления'),
                      );
                    }

                    final followedSinceBySeller = <String, DateTime>{
                      for (final item in followedSellers)
                        item.sellerId: item.followedAt,
                    };

                    return StreamBuilder<List<Listing>>(
                      stream: listings.streamListings(
                        category: 'Все',
                        search: '',
                      ),
                      builder: (context, listSnap) {
                        if (!listSnap.hasData) {
                          return const Center(
                              child: CircularProgressIndicator());
                        }

                        final all = listSnap.data ?? const <Listing>[];
                        final subscribedListings = all.where((listing) {
                          final followedAt =
                              followedSinceBySeller[listing.ownerId];
                          if (followedAt == null) return false;
                          return listing.createdAt.isAfter(followedAt);
                        }).toList()
                          ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

                        if (subscribedListings.isEmpty) {
                          return const Center(
                            child: Text(
                                'Пока нет новых объявлений по вашим подпискам'),
                          );
                        }

                        return GridView.builder(
                          padding: const EdgeInsets.all(10),
                          gridDelegate:
                              WebMarketplaceLayout.listingGrid(context),
                          itemCount: subscribedListings.length,
                          itemBuilder: (context, index) {
                            final item = subscribedListings[index];
                            return Stack(children: [
                              FavoriteListingCard(
                                listing: item,
                                favoritesService: favs,
                                userId: user.uid,
                                isSeen: history.hasViewed(item.id),
                                reviews: reviews,
                                whiteSurfaceInLightTheme: true,
                                ordinaryCardShadows: attaPlainShadows(context),
                                ordinaryCardColor: Colors.white,
                                ordinaryCardBorder: attaPlainOutline(context),
                                onError: (error) {
                                  if (!context.mounted) return;
                                  showAppSnack(
                                    context,
                                    'Не удалось изменить избранное: $error',
                                    isError: true,
                                  );
                                },
                                onOpen: () =>
                                    _openFollowedListing(context, item.id),
                              ),
                              Positioned(
                                  right: 10,
                                  top: 10,
                                  child: _FollowedListingUnreadDot(
                                      listingId: item.id)),
                            ]);
                          },
                        );
                      },
                    );
                  },
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _ViewedListingsTab extends StatelessWidget {
  final String userId;
  final ListingsService listings;
  final FavoritesService favs;
  final ListingHistoryService history;
  final ReviewsService reviews;

  const _ViewedListingsTab({
    required this.userId,
    required this.listings,
    required this.favs,
    required this.history,
    required this.reviews,
  });

  @override
  Widget build(BuildContext context) {
    if (!history.isLoaded) {
      return const Center(child: CircularProgressIndicator());
    }

    final viewedIds = history.viewedIdsNewestFirst;
    if (viewedIds.isEmpty) {
      return const Center(child: Text('Вы ещё не просматривали объявления'));
    }

    return StreamBuilder<List<Listing>>(
      stream: listings.streamListings(category: 'Все', search: ''),
      builder: (context, listSnap) {
        if (listSnap.hasError) {
          return Center(
            child: Text(
              'Не удалось загрузить просмотренные: ${listSnap.error}',
            ),
          );
        }

        if (!listSnap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }

        final byId = <String, Listing>{
          for (final item in listSnap.data ?? const <Listing>[]) item.id: item,
        };
        final items = viewedIds
            .map((id) => byId[id])
            .whereType<Listing>()
            .toList(growable: false);

        if (items.isEmpty) {
          return const Center(
            child: Text('Нет доступных просмотренных объявлений'),
          );
        }

        return GridView.builder(
          padding: const EdgeInsets.all(10),
          gridDelegate: WebMarketplaceLayout.listingGrid(context),
          itemCount: items.length,
          itemBuilder: (context, index) {
            final item = items[index];
            return FavoriteListingCard(
              listing: item,
              favoritesService: favs,
              userId: userId,
              isSeen: history.hasViewed(item.id),
              reviews: reviews,
              whiteSurfaceInLightTheme: true,
              ordinaryCardShadows: attaPlainShadows(context),
              ordinaryCardColor: Colors.white,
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
                  builder: (_) => ListingDetailScreen(listingId: item.id),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _TimewebFavoritesScreen extends StatelessWidget {
  const _TimewebFavoritesScreen({
    required this.tabController,
    required this.userId,
    required this.favs,
    required this.follows,
    required this.listings,
    required this.notifications,
    required this.savedSearches,
    required this.history,
    required this.reviews,
    required this.pendingDeletedSearchKeys,
    required this.appBarActions,
  });

  final TabController tabController;
  final String userId;
  final FavoritesService favs;
  final FollowService follows;
  final ListingsService listings;
  final NotificationsService notifications;
  final SavedSearchService savedSearches;
  final ListingHistoryService history;
  final ReviewsService reviews;
  final Set<String> pendingDeletedSearchKeys;
  final List<Widget>? appBarActions;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Map<String, dynamic>>>(
      stream: notifications.streamPersonal(userId),
      initialData: notifications.peekPersonal(userId),
      builder: (context, unreadSnap) {
        final unreadRows = (unreadSnap.data ?? const <Map<String, dynamic>>[])
            .where((row) => row['is_read'] != true)
            .toList();
        final hasUnreadSavedSearchMatches =
            unreadRows.any(notifications.isSavedSearchNotification);
        final hasUnreadFollowedListings =
            unreadRows.any(notifications.isFollowedListingNotification);

        return Scaffold(
          appBar: AppBar(
            title: const Text('Избранное'),
            actions: appBarActions,
            bottom: PreferredSize(
              preferredSize: const Size.fromHeight(kTextTabBarHeight + 1),
              child: LayoutBuilder(builder: (context, constraints) {
                // Keep the four equal slots whenever the longest label fits at
                // the user's text size. The counter never contributes to its width.
                final theme = Theme.of(context);
                final labelStyle =
                    theme.tabBarTheme.labelStyle ?? theme.textTheme.titleSmall;
                final longest = TextPainter(
                  text: TextSpan(text: 'Просмотренные', style: labelStyle),
                  textDirection: Directionality.of(context),
                  textScaler: MediaQuery.textScalerOf(context),
                  maxLines: 1,
                )..layout();
                final scrollTabs =
                    longest.width.ceil() * 4 > constraints.maxWidth;
                longest.dispose();
                return TabBar(
                  controller: tabController,
                  isScrollable: scrollTabs,
                  tabAlignment:
                      scrollTabs ? TabAlignment.center : TabAlignment.fill,
                  labelPadding:
                      EdgeInsets.symmetric(horizontal: scrollTabs ? 10 : 0),
                  tabs: [
                    _favoriteListingsTab(favs, userId),
                    Tab(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text('Поиски'),
                          if (hasUnreadSavedSearchMatches) ...[
                            const SizedBox(width: 6),
                            const Icon(Icons.brightness_1,
                                size: 8, color: Colors.red),
                          ],
                        ],
                      ),
                    ),
                    const Tab(text: 'Просмотренные'),
                    Tab(
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        const Text('Подписки'),
                        if (hasUnreadFollowedListings) ...[
                          const SizedBox(width: 6),
                          const Icon(Icons.brightness_1,
                              size: 8, color: Colors.red),
                        ],
                      ]),
                    ),
                  ],
                );
              }),
            ),
          ),
          body: TabBarView(
            controller: tabController,
            children: [
              _TimewebFavoriteListingsTab(
                userId: userId,
                favs: favs,
                listings: listings,
              ),
              _TimewebSavedSearchesTab(
                userId: userId,
                savedSearches: savedSearches,
                pendingDeletedSearchKeys: pendingDeletedSearchKeys,
              ),
              _TimewebViewedListingsTab(
                userId: userId,
                listings: listings,
                favs: favs,
                history: history,
                reviews: reviews,
              ),
              _TimewebFollowedListingsTab(
                userId: userId,
                follows: follows,
                listings: listings,
                favs: favs,
                history: history,
                reviews: reviews,
              ),
            ],
          ),
        );
      },
    );
  }
}

class _TimewebFavoriteListingsTab extends StatefulWidget {
  const _TimewebFavoriteListingsTab({
    required this.userId,
    required this.favs,
    required this.listings,
  });

  final String userId;
  final FavoritesService favs;
  final ListingsService listings;

  @override
  State<_TimewebFavoriteListingsTab> createState() =>
      _TimewebFavoriteListingsTabState();
}

class _TimewebFavoriteListingsTabState
    extends State<_TimewebFavoriteListingsTab>
    with AutomaticKeepAliveClientMixin, WidgetsBindingObserver {
  static const Duration _resumeRefreshCooldown = Duration(seconds: 5);
  late Future<List<Listing>> _listingsFuture;
  Future<List<Listing>>? _activeLoadFuture;
  StreamSubscription<Set<String>>? _favoritesSub;
  final Set<String> _missingListingIds = <String>{};
  Set<String> _favoriteIds = const <String>{};
  List<Listing>? _items;
  bool _loading = true;
  bool _isLoadingMore = false;
  bool _hasMore = true;
  String? _nextCursor;
  double? _lastLoadMoreTriggerPixels;
  bool _loadedOnce = false;
  String? _errorText;
  DateTime? _lastRefreshAt;
  MainShellController? _shellController;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _debugFavoritesLog('Favorites listings open');
    final cachedIds = widget.favs.peekFavoriteIds(widget.userId);
    _favoriteIds = Set<String>.from(cachedIds);
    final cachedListings =
        widget.listings.peekListings(category: 'Все', search: '');
    if (cachedIds.isNotEmpty && cachedListings.isNotEmpty) {
      final cachedById = <String, Listing>{
        for (final listing in cachedListings)
          if (cachedIds.contains(listing.id)) listing.id: listing,
      };
      _items = _orderedListingsFromIds(cachedIds, cachedById);
      _loading = false;
    }
    _listingsFuture = _startListingsLoad();
    _favoritesSub = widget.favs.streamCachedFavoriteIds(widget.userId).listen(
          _handleFavoriteIdsChanged,
        );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    MainShellController? nextShellController;
    try {
      nextShellController = context.read<MainShellController>();
    } on ProviderNotFoundException {
      nextShellController = null;
    }
    if (identical(_shellController, nextShellController)) {
      return;
    }
    _shellController?.removeListener(_handleShellVisibilityChanged);
    _shellController = nextShellController;
    _shellController?.addListener(_handleShellVisibilityChanged);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _shellController?.removeListener(_handleShellVisibilityChanged);
    _favoritesSub?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    if (!_isScreenVisible) return;
    final lastRefreshAt = _lastRefreshAt;
    if (lastRefreshAt != null &&
        DateTime.now().difference(lastRefreshAt) < _resumeRefreshCooldown) {
      return;
    }
    unawaited(_refresh());
  }

  bool get _isScreenVisible {
    final routeVisible = ModalRoute.of(context)?.isCurrent ?? true;
    final shellVisible =
        _shellController?.selectedIndex == 1 || _shellController == null;
    return routeVisible && shellVisible;
  }

  void _handleShellVisibilityChanged() {
    if (!mounted) return;
    setState(() {});
  }

  Future<List<Listing>> _startListingsLoad({
    bool forceFavorites = false,
    bool reset = true,
  }) {
    final inFlight = _activeLoadFuture;
    if (inFlight != null) {
      return inFlight;
    }
    final future = _loadListings(forceFavorites: forceFavorites, reset: reset);
    _activeLoadFuture = future;
    future.whenComplete(() {
      if (identical(_activeLoadFuture, future)) {
        _activeLoadFuture = null;
      }
    });
    return future;
  }

  Future<List<Listing>> _loadListings({
    bool forceFavorites = false,
    bool reset = true,
  }) async {
    final hadItems = (_items ?? const <Listing>[]).isNotEmpty;
    _debugFavoritesLog('Favorites load start user=${widget.userId}');
    try {
      final page = await widget.favs.getFavoriteIdsPage(
        uid: widget.userId,
        limit: 50,
        cursor: reset ? null : _nextCursor,
        resetCache: reset || forceFavorites,
      );
      widget.listings.cacheListings(page.embeddedListings.values);
      final favoriteIds =
          reset ? page.ids.toSet() : <String>{..._favoriteIds, ...page.ids};
      final resolvedPageItems = await _resolveFavoriteListings(
        page.ids.toSet(),
        embeddedListings: page.embeddedListings,
      );
      final items = reset
          ? resolvedPageItems
          : _appendListings(_items, resolvedPageItems);
      final loadError = widget.favs.lastRefreshErrorForUser(widget.userId);
      if (!mounted) return items;
      setState(() {
        _favoriteIds = Set<String>.from(favoriteIds);
        _items = items;
        _nextCursor = page.nextCursor;
        _hasMore = page.hasMore && (page.nextCursor ?? '').trim().isNotEmpty;
        _loading = false;
        _loadedOnce = true;
        _errorText = !hadItems && loadError != null
            ? 'Не удалось загрузить избранное.'
            : null;
      });
      _lastRefreshAt = DateTime.now();
      _debugFavoritesLog(
        items.isEmpty
            ? 'Favorites load empty'
            : 'Favorites load success count=${items.length}',
      );
      return items;
    } catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadedOnce = true;
          if (!hadItems) {
            _errorText = 'Не удалось загрузить избранное.';
          }
        });
      }
      _debugFavoritesLog('Favorites load error message=$error');
      return List<Listing>.from(_items ?? const <Listing>[]);
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
      _debugFavoritesLog('Favorites load finally loading=false');
    }
  }

  Future<List<Listing>> _resolveFavoriteListings(
    Set<String> favoriteIds, {
    Map<String, Listing> embeddedListings = const <String, Listing>{},
  }) async {
    if (favoriteIds.isEmpty) {
      _missingListingIds.clear();
      return const <Listing>[];
    }
    final byId = <String, Listing>{
      for (final entry in embeddedListings.entries)
        if (favoriteIds.contains(entry.key)) entry.key: entry.value,
    };
    final cachedFeed =
        widget.listings.peekListings(category: 'Все', search: '');
    for (final listing in cachedFeed) {
      if (favoriteIds.contains(listing.id)) {
        byId.putIfAbsent(listing.id, () => listing);
      }
    }
    final missingIds = favoriteIds
        .where(
            (id) => !byId.containsKey(id) && !_missingListingIds.contains(id))
        .toList();
    if (missingIds.isNotEmpty) {
      final fetched = await Future.wait(
        missingIds.map(
          (id) => widget.listings.getListingById(id).catchError((_) => null),
        ),
      );
      for (var i = 0; i < missingIds.length; i++) {
        final listing = fetched[i];
        if (listing is Listing) {
          byId[listing.id] = listing;
          _missingListingIds.remove(listing.id);
        } else {
          _missingListingIds.add(missingIds[i]);
        }
      }
    }
    return _orderedListingsFromIds(favoriteIds, byId);
  }

  void _handleFavoriteIdsChanged(Set<String> favoriteIds) {
    if (!mounted) return;
    _missingListingIds.removeWhere((id) => !favoriteIds.contains(id));
    final currentById = <String, Listing>{
      for (final listing in _items ?? const <Listing>[]) listing.id: listing,
    };
    final filteredItems = _orderedListingsFromIds(favoriteIds, currentById);
    final unresolvedIds = favoriteIds
        .where(
          (id) =>
              !currentById.containsKey(id) && !_missingListingIds.contains(id),
        )
        .toSet();
    setState(() {
      _favoriteIds = Set<String>.from(favoriteIds);
      _items = filteredItems;
      _loadedOnce = true;
    });
    if (unresolvedIds.isNotEmpty && _activeLoadFuture == null) {
      unawaited(
        _startResolveMissingListings(favoriteIds).catchError(
          (_) => const <Listing>[],
        ),
      );
    }
  }

  Future<List<Listing>> _startResolveMissingListings(Set<String> favoriteIds) {
    final inFlight = _activeLoadFuture;
    if (inFlight != null) {
      return inFlight;
    }
    final future = _resolveMissingListingsForCurrentIds(favoriteIds);
    _activeLoadFuture = future;
    future.whenComplete(() {
      if (identical(_activeLoadFuture, future)) {
        _activeLoadFuture = null;
      }
    });
    return future;
  }

  Future<List<Listing>> _resolveMissingListingsForCurrentIds(
    Set<String> favoriteIds,
  ) async {
    final items = await _resolveFavoriteListings(favoriteIds);
    if (!mounted) return items;
    setState(() {
      _favoriteIds = Set<String>.from(favoriteIds);
      _items = items;
      _loadedOnce = true;
    });
    return items;
  }

  Future<void> _refresh() async {
    _debugFavoritesLog('Favorites refresh start user=${widget.userId}');
    _missingListingIds.clear();
    if (mounted) {
      setState(() {
        _errorText = null;
        _loading = (_items ?? const <Listing>[]).isEmpty;
        _isLoadingMore = false;
        _hasMore = true;
        _nextCursor = null;
        _lastLoadMoreTriggerPixels = null;
      });
    }
    final next = _startListingsLoad(forceFavorites: true, reset: true);
    setState(() {
      _listingsFuture = next;
    });
    try {
      await next;
      _lastRefreshAt = DateTime.now();
    } catch (error) {
      _debugFavoritesLog('Favorites refresh error message=$error');
    }
  }

  Future<void> _removeFavorite(String listingId) async {
    await widget.favs.toggleFavorite(
      uid: widget.userId,
      listingId: listingId,
      makeFavorite: false,
    );
  }

  Future<void> _loadMore() async {
    if (_loading || _isLoadingMore || !_hasMore || _nextCursor == null) return;
    setState(() {
      _isLoadingMore = true;
    });
    try {
      await _startListingsLoad(reset: false);
    } finally {
      if (mounted) {
        setState(() {
          _isLoadingMore = false;
        });
      }
    }
  }

  bool _handleScroll(ScrollNotification notification) {
    if (notification is! ScrollEndNotification) return false;
    final pixels = notification.metrics.pixels;
    if (notification.metrics.extentAfter < 480 &&
        _lastLoadMoreTriggerPixels != pixels) {
      _lastLoadMoreTriggerPixels = pixels;
      unawaited(_loadMore());
    }
    return false;
  }

  List<Listing> _appendListings(List<Listing>? current, List<Listing> next) {
    final merged = <Listing>[];
    final seen = <String>{};
    for (final item in <Listing>[...(current ?? const <Listing>[]), ...next]) {
      if (seen.add(item.id)) merged.add(item);
    }
    return merged;
  }

  List<Listing> _orderedListingsFromIds(
    Set<String> favoriteIds,
    Map<String, Listing> byId,
  ) {
    return favoriteIds
        .map((id) => byId[id])
        .whereType<Listing>()
        .toList(growable: false);
  }

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return FutureBuilder<List<Listing>>(
      future: _listingsFuture,
      builder: (context, snap) {
        final items = _items ?? snap.data ?? const <Listing>[];
        if (snap.hasError) {
          _errorText ??= 'Не удалось загрузить избранное.';
        }
        final favoriteIds = _favoriteIds;
        if (_loading && items.isEmpty) {
          return const _FavoritesListingsSkeleton();
        }
        if (_errorText != null && items.isEmpty) {
          return _FavoritesAsyncStateView(
            message: _errorText!,
            onRetry: _refresh,
          );
        }

        if (_loadedOnce && favoriteIds.isEmpty) {
          return _RefreshableEmptyState(
            message: 'Пока нет избранных объявлений',
            onRefresh: _refresh,
          );
        }
        if (_loadedOnce && items.isEmpty) {
          return _RefreshableEmptyState(
            message: 'Нет доступных объявлений в избранном',
            onRefresh: _refresh,
          );
        }

        return AttaRefreshIndicator(
          onRefresh: _refresh,
          child: NotificationListener<ScrollNotification>(
            onNotification: _handleScroll,
            child: ListView.separated(
              padding: const EdgeInsets.all(12),
              itemCount: items.length + (_isLoadingMore ? 1 : 0),
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (_, i) {
                if (i >= items.length) {
                  return const _LoadMoreFooter();
                }
                final listing = items[i];
                final photo = listing.photoUrls.isNotEmpty
                    ? listing.photoUrls.first
                    : null;
                final isUnavailable = listing.isPermanentlyUnavailableForBuyer;

                return AttaCoolSurface(
                  boxShadows: attaHomeSoftCardShadows(context),
                  darkSurfaceColor: _favoritesDarkSurface,
                  child: ListTile(
                    onTap: isUnavailable
                        ? null
                        : () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) =>
                                    ListingDetailScreen(listingId: listing.id),
                              ),
                            ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    visualDensity: const VisualDensity(vertical: 1.5),
                    tileColor: Colors.transparent,
                    leading: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: SizedBox(
                        width: 62,
                        height: 62,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            Container(
                              color: Theme.of(context)
                                  .colorScheme
                                  .surfaceContainerHighest,
                              child: _FavoriteListingThumbnail(
                                photoUrl: photo,
                                grayscale: isUnavailable,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    title: Text(
                      listing.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${formatPrice(listing.price)} ₽ • ${listing.category}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (listing.hasVipPromotion ||
                            listing.hasBumpPromotion) ...[
                          const SizedBox(height: 4),
                          _FavoritePromotionBadges(
                            showVip: listing.hasVipPromotion,
                            showBump: listing.hasBumpPromotion,
                          ),
                        ],
                      ],
                    ),
                    trailing: IconButton(
                      tooltip: 'Убрать из избранного',
                      icon: const Icon(Icons.favorite, color: Colors.red),
                      onPressed: () => _removeFavorite(listing.id),
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }
}

class _FavoriteListingThumbnail extends StatelessWidget {
  const _FavoriteListingThumbnail({
    required this.photoUrl,
    required this.grayscale,
  });

  final String? photoUrl;
  final bool grayscale;

  @override
  Widget build(BuildContext context) {
    final child = photoUrl == null
        ? const Icon(Icons.image_not_supported_outlined)
        : CachedNetworkImage(
            imageUrl: photoUrl!,
            fit: BoxFit.cover,
          );
    if (!grayscale) return child;
    return ColorFiltered(
      colorFilter: const ColorFilter.matrix(<double>[
        0.2126,
        0.7152,
        0.0722,
        0,
        0,
        0.2126,
        0.7152,
        0.0722,
        0,
        0,
        0.2126,
        0.7152,
        0.0722,
        0,
        0,
        0,
        0,
        0,
        1,
        0,
      ]),
      child: child,
    );
  }
}

class _TimewebSavedSearchesTab extends StatefulWidget {
  const _TimewebSavedSearchesTab({
    required this.userId,
    required this.savedSearches,
    required this.pendingDeletedSearchKeys,
  });

  final String userId;
  final SavedSearchService savedSearches;
  final Set<String> pendingDeletedSearchKeys;

  @override
  State<_TimewebSavedSearchesTab> createState() =>
      _TimewebSavedSearchesTabState();
}

class _TimewebSavedSearchesTabState extends State<_TimewebSavedSearchesTab>
    with AutomaticKeepAliveClientMixin {
  late Future<List<SavedSearch>> _future;
  List<SavedSearch>? _items;
  bool _loading = true;
  bool _loadedOnce = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _debugFavoritesLog('Favorites saved searches open');
    final cached = widget.savedSearches.peekSavedSearches(widget.userId);
    if (cached.isNotEmpty) {
      _items = cached;
      _loading = false;
    }
    _future = _load();
  }

  Future<List<SavedSearch>> _load() async {
    final hadItems = (_items ?? const <SavedSearch>[]).isNotEmpty;
    _debugFavoritesLog(
        'Favorites saved searches load start user=${widget.userId}');
    try {
      final items = await widget.savedSearches
          .getSavedSearches(widget.userId)
          .timeout(_privateTabLoadTimeout);
      if (!mounted) return items;
      setState(() {
        _items = items;
        _loading = false;
        _loadedOnce = true;
        _errorText = null;
      });
      _debugFavoritesLog(
        items.isEmpty
            ? 'Favorites saved searches load empty'
            : 'Favorites saved searches load success count=${items.length}',
      );
      return items;
    } catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadedOnce = true;
          if (!hadItems) {
            _errorText = 'Не удалось загрузить сохранённые поиски.';
          }
        });
      }
      _debugFavoritesLog('Favorites saved searches load error message=$error');
      rethrow;
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
      _debugFavoritesLog('Favorites saved searches load finally loading=false');
    }
  }

  Future<void> _refresh() async {
    final next = _load();
    setState(() {
      _future = next;
    });
    try {
      await widget.savedSearches.refreshSavedSearches(widget.userId);
      await next;
    } catch (_) {}
  }

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return FutureBuilder<List<SavedSearch>>(
      future: _future,
      builder: (context, snap) {
        final items = (_items ?? snap.data ?? const <SavedSearch>[])
            .where((item) =>
                !widget.pendingDeletedSearchKeys.contains(item.queryKey))
            .toList();
        if (_loading && items.isEmpty) {
          return const _FavoritesListTileSkeleton();
        }
        if (snap.hasError) {
          _errorText ??= 'Не удалось загрузить сохранённые поиски.';
        }
        if (_errorText != null && items.isEmpty) {
          return _FavoritesAsyncStateView(
            message: _errorText!,
            onRetry: _refresh,
          );
        }
        if (_loadedOnce && items.isEmpty) {
          return _RefreshableEmptyState(
            message: 'Сохранённых поисков пока нет',
            onRefresh: _refresh,
          );
        }

        return AttaRefreshIndicator(
          onRefresh: _refresh,
          child: ListView.separated(
            padding: const EdgeInsets.all(12),
            itemCount: items.length,
            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (context, i) {
              final item = items[i];
              final summary = widget.savedSearches.buildSummary(
                search: item.search,
                filters: item.toFilters(),
              );

              return AttaCoolSurface(
                boxShadows: attaHomeSoftCardShadows(context),
                darkSurfaceColor: _favoritesDarkSurface,
                child: ListTile(
                  onTap: () => _openSavedSearchResults(context, item),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  tileColor: Colors.transparent,
                  leading: Icon(
                    item.alertsEnabled ? Icons.favorite : Icons.favorite_border,
                    color: item.alertsEnabled ? Colors.red : null,
                  ),
                  title: _SavedSearchTitle(item: item),
                  subtitle: Text(summary),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: item.alertsEnabled
                            ? 'Выключить уведомления'
                            : 'Включить уведомления',
                        onPressed: () async {
                          try {
                            await widget.savedSearches.setAlertsEnabled(
                              savedSearchId: item.id,
                              enabled: !item.alertsEnabled,
                            );
                            if (!context.mounted) return;
                            await _refresh();
                          } catch (e) {
                            if (!context.mounted) return;
                            final message =
                                widget.savedSearches.isMissingTableError(e)
                                    ? SavedSearchService.missingTableMessage
                                    : 'Не удалось обновить уведомления: $e';
                            showAppSnack(context, message, isError: true);
                          }
                        },
                        icon: Icon(
                          item.alertsEnabled
                              ? Icons.notifications_active
                              : Icons.notifications_off_outlined,
                          color: item.alertsEnabled ? Colors.red : null,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Удалить поиск',
                        onPressed: () async {
                          final confirmed = await showDialog<bool>(
                                context: context,
                                builder: (dialogContext) {
                                  return AlertDialog(
                                    title: const Text('Удалить поиск?'),
                                    content: Text(
                                      'Поиск "${item.title}" будет удалён из сохранённых.',
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () =>
                                            Navigator.of(dialogContext)
                                                .pop(false),
                                        child: const Text('Отмена'),
                                      ),
                                      FilledButton(
                                        onPressed: () =>
                                            Navigator.of(dialogContext)
                                                .pop(true),
                                        child: const Text('Удалить'),
                                      ),
                                    ],
                                  );
                                },
                              ) ??
                              false;
                          if (!confirmed) return;

                          setState(() {
                            widget.pendingDeletedSearchKeys.add(item.queryKey);
                          });
                          try {
                            await widget.savedSearches.deleteSavedSearch(
                              userId: widget.userId,
                              queryKey: item.queryKey,
                            );
                            if (!context.mounted) return;
                            showAppSnack(context, 'Поиск удалён');
                            await _refresh();
                          } catch (e) {
                            if (!context.mounted) return;
                            setState(() {
                              widget.pendingDeletedSearchKeys
                                  .remove(item.queryKey);
                            });
                            showAppSnack(
                              context,
                              'Не удалось удалить поиск: $e',
                              isError: true,
                            );
                          }
                        },
                        icon: const Icon(Icons.delete_outline),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }
}

class _TimewebViewedListingsTab extends StatefulWidget {
  const _TimewebViewedListingsTab({
    required this.userId,
    required this.listings,
    required this.favs,
    required this.history,
    required this.reviews,
  });

  final String userId;
  final ListingsService listings;
  final FavoritesService favs;
  final ListingHistoryService history;
  final ReviewsService reviews;

  @override
  State<_TimewebViewedListingsTab> createState() =>
      _TimewebViewedListingsTabState();
}

class _TimewebViewedListingsTabState extends State<_TimewebViewedListingsTab>
    with AutomaticKeepAliveClientMixin {
  late Future<List<Listing>> _future;
  List<Listing>? _items;
  bool _loading = true;
  bool _isLoadingMore = false;
  bool _hasMore = true;
  String? _nextCursor;
  double? _lastLoadMoreTriggerPixels;
  bool _loadedOnce = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _debugFavoritesLog('Favorites viewed open');
    final cachedListings =
        widget.listings.peekListings(category: 'Все', search: '');
    if (cachedListings.isNotEmpty &&
        widget.history.viewedIdsNewestFirst.isNotEmpty) {
      final byId = {
        for (final item in cachedListings) item.id: item,
      };
      _items = widget.history.viewedIdsNewestFirst
          .map((id) => byId[id])
          .whereType<Listing>()
          .toList(growable: false);
      _loading = false;
    }
    _future = _load();
  }

  Future<List<Listing>> _load({bool reset = true}) async {
    final hadItems = (_items ?? const <Listing>[]).isNotEmpty;
    _debugFavoritesLog('Favorites viewed load start user=${widget.userId}');
    try {
      final page = await widget.history.getViewedListingsPage(
        limit: 50,
        cursor: reset ? null : _nextCursor,
      );
      final pageItems = await _resolveListingsByIds(page.ids);
      final items = reset ? pageItems : _appendListings(_items, pageItems);
      if (!mounted) return items;
      setState(() {
        _items = items;
        _nextCursor = page.nextCursor;
        _hasMore = page.hasMore && (page.nextCursor ?? '').trim().isNotEmpty;
        _loading = false;
        _loadedOnce = true;
        _errorText = null;
      });
      _debugFavoritesLog(
        items.isEmpty
            ? 'Favorites viewed load empty'
            : 'Favorites viewed load success count=${items.length}',
      );
      return items;
    } catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadedOnce = true;
          if (!hadItems) {
            _errorText = 'Не удалось загрузить просмотренные.';
          }
        });
      }
      _debugFavoritesLog('Favorites viewed load error message=$error');
      rethrow;
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
      _debugFavoritesLog('Favorites viewed load finally loading=false');
    }
  }

  Future<void> _refresh() async {
    setState(() {
      _loading = true;
      _errorText = null;
    });
    final next = _load(reset: true);
    setState(() {
      _future = next;
      _isLoadingMore = false;
      _hasMore = true;
      _nextCursor = null;
      _lastLoadMoreTriggerPixels = null;
    });
    try {
      await next;
    } catch (_) {}
  }

  Future<void> _loadMore() async {
    if (_loading || _isLoadingMore || !_hasMore || _nextCursor == null) return;
    setState(() {
      _isLoadingMore = true;
    });
    try {
      await _load(reset: false);
    } finally {
      if (mounted) {
        setState(() {
          _isLoadingMore = false;
        });
      }
    }
  }

  bool _handleScroll(ScrollNotification notification) {
    if (notification is! ScrollEndNotification) return false;
    final pixels = notification.metrics.pixels;
    if (notification.metrics.extentAfter < 480 &&
        _lastLoadMoreTriggerPixels != pixels) {
      _lastLoadMoreTriggerPixels = pixels;
      unawaited(_loadMore());
    }
    return false;
  }

  Future<List<Listing>> _resolveListingsByIds(List<String> ids) async {
    final items = <Listing>[];
    final seen = <String>{};
    for (final id in ids) {
      if (!seen.add(id)) continue;
      try {
        final listing = await widget.listings.getListingById(id);
        if (listing != null) items.add(listing);
      } on ApiException catch (error) {
        if (!error.isNotFound) rethrow;
      }
    }
    return items;
  }

  List<Listing> _appendListings(List<Listing>? current, List<Listing> next) {
    final merged = <Listing>[];
    final seen = <String>{};
    for (final item in <Listing>[...(current ?? const <Listing>[]), ...next]) {
      if (seen.add(item.id)) merged.add(item);
    }
    return merged;
  }

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (!widget.history.isLoaded) {
      return const Center(child: CircularProgressIndicator());
    }

    return FutureBuilder<List<Listing>>(
      future: _future,
      builder: (context, snap) {
        final items = _items ?? snap.data ?? const <Listing>[];
        if (_loading && items.isEmpty) {
          return const _FavoritesGridSkeleton();
        }
        if (snap.hasError) {
          _errorText ??= 'Не удалось загрузить просмотренные.';
        }
        if (_errorText != null && items.isEmpty) {
          return _FavoritesAsyncStateView(
            message: _errorText!,
            onRetry: _refresh,
          );
        }
        if (_loadedOnce && widget.history.viewedIdsNewestFirst.isEmpty) {
          return _RefreshableEmptyState(
            message: 'Вы ещё не просматривали объявления',
            onRefresh: _refresh,
          );
        }
        if (_loadedOnce && items.isEmpty) {
          return _RefreshableEmptyState(
            message: 'Нет доступных просмотренных объявлений',
            onRefresh: _refresh,
          );
        }

        return AttaRefreshIndicator(
          onRefresh: _refresh,
          child: NotificationListener<ScrollNotification>(
            onNotification: _handleScroll,
            child: Column(
              children: [
                Expanded(
                  child: GridView.builder(
                    padding: const EdgeInsets.all(10),
                    gridDelegate: WebMarketplaceLayout.listingGrid(context),
                    itemCount: items.length,
                    itemBuilder: (context, index) {
                      final item = items[index];
                      return FavoriteListingCard(
                        listing: item,
                        favoritesService: widget.favs,
                        userId: widget.userId,
                        isSeen: widget.history.hasViewed(item.id),
                        reviews: widget.reviews,
                        whiteSurfaceInLightTheme: true,
                        ordinaryCardShadows: attaPlainShadows(context),
                        ordinaryCardColor: Colors.white,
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
                            builder: (_) =>
                                ListingDetailScreen(listingId: item.id),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                if (_isLoadingMore) const _LoadMoreFooter(),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _TimewebFollowedListingsTab extends StatefulWidget {
  const _TimewebFollowedListingsTab({
    required this.userId,
    required this.follows,
    required this.listings,
    required this.favs,
    required this.history,
    required this.reviews,
  });

  final String userId;
  final FollowService follows;
  final ListingsService listings;
  final FavoritesService favs;
  final ListingHistoryService history;
  final ReviewsService reviews;

  @override
  State<_TimewebFollowedListingsTab> createState() =>
      _TimewebFollowedListingsTabState();
}

class _TimewebFollowedListingsTabState
    extends State<_TimewebFollowedListingsTab>
    with AutomaticKeepAliveClientMixin {
  late Future<List<Listing>> _future;
  List<Listing>? _items;
  bool _loading = true;
  bool _isLoadingMore = false;
  bool _hasMore = true;
  String? _nextCursor;
  double? _lastLoadMoreTriggerPixels;
  bool _loadedOnce = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _debugFavoritesLog('Favorites followed open');
    final cachedFollowed = widget.follows.peekFollowedSellers(widget.userId);
    final cachedListings =
        widget.listings.peekListings(category: 'Все', search: '');
    if (cachedFollowed.isNotEmpty && cachedListings.isNotEmpty) {
      final followedSinceBySeller = <String, DateTime>{
        for (final item in cachedFollowed) item.sellerId: item.followedAt,
      };
      _items = cachedListings.where((listing) {
        final followedAt = followedSinceBySeller[listing.ownerId];
        if (followedAt == null) return false;
        return listing.createdAt.isAfter(followedAt);
      }).toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      _loading = false;
    }
    _future = _load();
  }

  Future<List<Listing>> _load({bool reset = true}) async {
    final hadItems = (_items ?? const <Listing>[]).isNotEmpty;
    _debugFavoritesLog('Favorites followed load start user=${widget.userId}');
    try {
      final page = await widget.follows
          .getFollowedSellersPage(
            followerId: widget.userId,
            limit: 50,
            cursor: reset ? null : _nextCursor,
            resetCache: reset,
          )
          .timeout(_privateTabLoadTimeout);
      final followed = page.items;
      final followedSinceBySeller = <String, DateTime>{
        for (final item in followed) item.sellerId: item.followedAt,
      };
      final pageItems = await _resolveListingsForFollowedSellers(
        followedSinceBySeller,
      );
      final items = reset ? pageItems : _appendListings(_items, pageItems);
      if (!mounted) return items;
      setState(() {
        _items = items;
        _nextCursor = page.nextCursor;
        _hasMore = page.hasMore && (page.nextCursor ?? '').trim().isNotEmpty;
        _loading = false;
        _loadedOnce = true;
        _errorText = null;
      });
      _debugFavoritesLog(
        items.isEmpty
            ? 'Favorites followed load empty'
            : 'Favorites followed load success count=${items.length}',
      );
      return items;
    } catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadedOnce = true;
          if (!hadItems) {
            _errorText = 'Не удалось загрузить подписки.';
          }
        });
      }
      _debugFavoritesLog('Favorites followed load error message=$error');
      rethrow;
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
      _debugFavoritesLog('Favorites followed load finally loading=false');
    }
  }

  Future<void> _refresh() async {
    final next = _load(reset: true);
    setState(() {
      _future = next;
      _isLoadingMore = false;
      _hasMore = true;
      _nextCursor = null;
      _lastLoadMoreTriggerPixels = null;
    });
    try {
      await next;
    } catch (_) {}
  }

  Future<void> _loadMore() async {
    if (_loading || _isLoadingMore || !_hasMore || _nextCursor == null) return;
    setState(() {
      _isLoadingMore = true;
    });
    try {
      await _load(reset: false);
    } finally {
      if (mounted) {
        setState(() {
          _isLoadingMore = false;
        });
      }
    }
  }

  bool _handleScroll(ScrollNotification notification) {
    if (notification is! ScrollEndNotification) return false;
    final pixels = notification.metrics.pixels;
    if (notification.metrics.extentAfter < 480 &&
        _lastLoadMoreTriggerPixels != pixels) {
      _lastLoadMoreTriggerPixels = pixels;
      unawaited(_loadMore());
    }
    return false;
  }

  Future<List<Listing>> _resolveListingsForFollowedSellers(
    Map<String, DateTime> followedSinceBySeller,
  ) async {
    final notifications = context.read<NotificationsService>();
    final items = <Listing>[];
    final seen = <String>{};
    final cached = widget.listings.peekListings(category: 'Все', search: '');
    var source = cached;
    if (source.isEmpty) {
      final page = await widget.listings
          .getListingsPage(
            category: 'Все',
            search: '',
            limit: 50,
          )
          .timeout(_privateTabLoadTimeout);
      source = page.items;
    }
    for (final listing in source) {
      final followedAt = followedSinceBySeller[listing.ownerId];
      if (followedAt == null || !listing.createdAt.isAfter(followedAt)) {
        continue;
      }
      if (seen.add(listing.id)) items.add(listing);
    }
    await notifications.preload(widget.userId);
    final alerts = notifications.peekPersonal(widget.userId);
    for (final alert in alerts.where((row) =>
        row['is_read'] != true &&
        notifications.isFollowedListingNotification(row))) {
      final id = notifications.notificationPayloadId(alert, 'listingId');
      if (id.isEmpty || seen.contains(id)) {
        continue;
      }
      try {
        final listing = await widget.listings.getListingById(id);
        if (listing == null ||
            !followedSinceBySeller.containsKey(listing.ownerId)) {
          continue;
        }
        if (seen.add(id)) items.add(listing);
      } on ApiException catch (error) {
        if (!error.isNotFound) rethrow;
      }
    }
    items.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return items;
  }

  List<Listing> _appendListings(List<Listing>? current, List<Listing> next) {
    final merged = <Listing>[];
    final seen = <String>{};
    for (final item in <Listing>[...(current ?? const <Listing>[]), ...next]) {
      if (seen.add(item.id)) merged.add(item);
    }
    return merged;
  }

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return FutureBuilder<List<Listing>>(
      future: _future,
      builder: (context, snap) {
        final items = _items ?? snap.data ?? const <Listing>[];
        if (_loading && items.isEmpty) {
          return const _FavoritesGridSkeleton();
        }
        if (snap.hasError) {
          _errorText ??= 'Не удалось загрузить подписки.';
        }
        if (_errorText != null && items.isEmpty) {
          return _FavoritesAsyncStateView(
            message: _errorText!,
            onRetry: _refresh,
          );
        }
        if (_loadedOnce && items.isEmpty) {
          return _RefreshableEmptyState(
            message:
                'Подпишитесь на продавцов, чтобы видеть их новые объявления',
            onRefresh: _refresh,
          );
        }

        return AttaRefreshIndicator(
          onRefresh: _refresh,
          child: NotificationListener<ScrollNotification>(
            onNotification: _handleScroll,
            child: Column(
              children: [
                Expanded(
                  child: GridView.builder(
                    padding: const EdgeInsets.all(10),
                    gridDelegate: WebMarketplaceLayout.listingGrid(context),
                    itemCount: items.length,
                    itemBuilder: (context, index) {
                      final item = items[index];
                      return Stack(children: [
                        FavoriteListingCard(
                          listing: item,
                          favoritesService: widget.favs,
                          userId: widget.userId,
                          isSeen: widget.history.hasViewed(item.id),
                          reviews: widget.reviews,
                          whiteSurfaceInLightTheme: true,
                          ordinaryCardShadows: attaPlainShadows(context),
                          ordinaryCardColor: Colors.white,
                          ordinaryCardBorder: attaPlainOutline(context),
                          onError: (error) {
                            if (!context.mounted) return;
                            showAppSnack(
                              context,
                              'Не удалось изменить избранное: $error',
                              isError: true,
                            );
                          },
                          onOpen: () => _openFollowedListing(context, item.id),
                        ),
                        Positioned(
                            right: 10,
                            top: 10,
                            child:
                                _FollowedListingUnreadDot(listingId: item.id)),
                      ]);
                    },
                  ),
                ),
                if (_isLoadingMore) const _LoadMoreFooter(),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _FavoritesAsyncStateView extends StatelessWidget {
  const _FavoritesAsyncStateView({
    required this.message,
    required this.onRetry,
  });

  final String message;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: onRetry,
              child: const Text('Повторить'),
            ),
          ],
        ),
      ),
    );
  }
}

class _LoadMoreFooter extends StatelessWidget {
  const _LoadMoreFooter();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 16),
      child: Center(
        child: SizedBox(
          width: 22,
          height: 22,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      ),
    );
  }
}

class _RefreshableEmptyState extends StatelessWidget {
  const _RefreshableEmptyState({
    required this.message,
    required this.onRefresh,
  });

  final String message;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    return AttaRefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          const SizedBox(height: 180),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text(
              message,
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }
}

class _FavoritesListingsSkeleton extends StatelessWidget {
  const _FavoritesListingsSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(12),
      children: const [
        SkeletonAdminModerationCard(),
        SizedBox(height: 10),
        SkeletonAdminModerationCard(),
        SizedBox(height: 10),
        SkeletonAdminModerationCard(),
      ],
    );
  }
}

class _FavoritesListTileSkeleton extends StatelessWidget {
  const _FavoritesListTileSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(12),
      children: const [
        SkeletonNotificationRow(),
        SizedBox(height: 10),
        SkeletonNotificationRow(),
        SizedBox(height: 10),
        SkeletonNotificationRow(),
      ],
    );
  }
}

class _FavoritesGridSkeleton extends StatelessWidget {
  const _FavoritesGridSkeleton();

  @override
  Widget build(BuildContext context) {
    return const SkeletonListingGrid(
      itemCount: 4,
      shrinkWrap: false,
      physics: AlwaysScrollableScrollPhysics(),
    );
  }
}

class _FavoritePromotionBadges extends StatelessWidget {
  const _FavoritePromotionBadges({
    required this.showVip,
    required this.showBump,
  });

  final bool showVip;
  final bool showBump;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      children: [
        if (showVip)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              color: vipAccentColor(context),
            ),
            child: const Text(
              'VIP',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
          ),
        if (showBump) const BumpBadge(withLabel: true),
      ],
    );
  }
}

void _openSavedSearchResults(BuildContext context, SavedSearch item) {
  final userId = context.read<AuthService>().currentUser?.uid;
  if (userId != null) {
    unawaited(context
        .read<NotificationsService>()
        .markMatchingFavoriteNotificationsRead(userId,
            actionType: 'saved_search', key: 'savedSearchId', value: item.id)
        .catchError((_) {}));
  }
  Navigator.of(context).push(MaterialPageRoute(
    builder: (_) => _SavedSearchResultsScreen(savedSearch: item),
  ));
}

void _openFollowedListing(BuildContext context, String listingId) {
  final userId = context.read<AuthService>().currentUser?.uid;
  if (userId != null) {
    unawaited(context
        .read<NotificationsService>()
        .markMatchingFavoriteNotificationsRead(userId,
            actionType: 'follow_listing', key: 'listingId', value: listingId)
        .catchError((_) {}));
  }
  Navigator.of(context).push(MaterialPageRoute(
    builder: (_) => ListingDetailScreen(listingId: listingId),
  ));
}

class _FollowedListingUnreadDot extends StatelessWidget {
  const _FollowedListingUnreadDot({required this.listingId});

  final String listingId;

  @override
  Widget build(BuildContext context) {
    final notifications = context.read<NotificationsService>();
    final userId = context.read<AuthService>().currentUser?.uid ?? '';
    return StreamBuilder<List<Map<String, dynamic>>>(
      stream: notifications.streamPersonal(userId),
      initialData: notifications.peekPersonal(userId),
      builder: (context, snap) {
        final hasNew = (snap.data ?? const <Map<String, dynamic>>[]).any(
            (row) =>
                row['is_read'] != true &&
                notifications.isFollowedListingNotification(row) &&
                notifications.notificationPayloadId(row, 'listingId') ==
                    listingId);
        return hasNew
            ? const Icon(Icons.brightness_1, size: 10, color: Colors.red)
            : const SizedBox.shrink();
      },
    );
  }
}

class _SavedSearchTitle extends StatelessWidget {
  const _SavedSearchTitle({required this.item});

  final SavedSearch item;

  @override
  Widget build(BuildContext context) {
    final notifications = context.read<NotificationsService>();
    final userId = context.read<AuthService>().currentUser?.uid ?? '';
    return StreamBuilder<List<Map<String, dynamic>>>(
      stream: notifications.streamPersonal(userId),
      initialData: notifications.peekPersonal(userId),
      builder: (context, snap) {
        final hasNew = (snap.data ?? const <Map<String, dynamic>>[]).any(
            (row) =>
                row['is_read'] != true &&
                notifications.isSavedSearchNotification(row) &&
                notifications.notificationPayloadId(row, 'savedSearchId') ==
                    item.id);
        return Row(children: [
          Expanded(
              child: Text(item.title,
                  maxLines: 1, overflow: TextOverflow.ellipsis)),
          if (hasNew) ...[
            const SizedBox(width: 6),
            const Icon(Icons.brightness_1, size: 8, color: Colors.red),
          ],
        ]);
      },
    );
  }
}

class _SavedSearchResultsScreen extends StatelessWidget {
  final SavedSearch savedSearch;

  const _SavedSearchResultsScreen({required this.savedSearch});

  @override
  Widget build(BuildContext context) {
    final auth = context.read<AuthService>();
    final user = auth.currentUser!;
    final listings = context.read<ListingsService>();
    final favs = context.read<FavoritesService>();
    final history = context.watch<ListingHistoryService>();
    final reviews = context.read<ReviewsService>();

    return Scaffold(
      appBar: AppBar(
        title: Text(
          savedSearch.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                context.read<SavedSearchService>().buildSummary(
                      search: savedSearch.search,
                      filters: savedSearch.toFilters(),
                    ),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context)
                          .textTheme
                          .bodySmall
                          ?.color
                          ?.withValues(alpha: 0.75),
                    ),
              ),
            ),
          ),
          Expanded(
            child: StreamBuilder<List<Listing>>(
              stream: listings.streamListings(
                category: savedSearch.category,
                search: savedSearch.search,
                filters: savedSearch.toFilters(),
              ),
              builder: (context, snap) {
                if (!snap.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }

                final items = snap.data!;
                if (items.isEmpty) {
                  return const Center(child: Text('Ничего не найдено'));
                }

                return GridView.builder(
                  padding: const EdgeInsets.all(10),
                  gridDelegate: WebMarketplaceLayout.listingGrid(context),
                  itemCount: items.length,
                  itemBuilder: (context, index) {
                    final item = items[index];
                    return FavoriteListingCard(
                      listing: item,
                      favoritesService: favs,
                      userId: user.uid,
                      isSeen: history.hasViewed(item.id),
                      reviews: reviews,
                      whiteSurfaceInLightTheme: true,
                      ordinaryCardShadows: attaPlainShadows(context),
                      ordinaryCardColor: Colors.white,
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
                          builder: (_) =>
                              ListingDetailScreen(listingId: item.id),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
