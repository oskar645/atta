import 'package:atta/src/performance/feed_performance.dart';
import '../../advertising/ad_diagnostics.dart';
import '../../advertising/banner_slot.dart';
import '../../advertising/ad_config.dart';
import '../../advertising/native_ad_card.dart';
import '../../advertising/feed_composer.dart';
import 'dart:async';
import 'package:flutter/rendering.dart' show RenderSliver;

import 'package:atta/src/constants/app_install_url.dart';
import 'package:atta/src/features/auth/guest_auth_prompt.dart';
import 'package:flutter/foundation.dart';
import 'package:atta/src/widgets/atta_refresh_indicator.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:provider/provider.dart';

import 'package:url_launcher/url_launcher.dart';

import 'package:atta/src/app.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import 'package:atta/src/constants/categories.dart';
import 'package:atta/src/data/auto_catalog.dart';
import 'package:atta/src/features/listings/listing_detail_screen.dart';
import 'package:atta/src/features/home/home_search_suggestions_screen.dart';
import 'package:atta/src/features/listings/real_estate_map_screen.dart';
import 'package:atta/src/features/listings/vip_showcase_screen.dart';
import 'package:atta/src/features/notifications/notifications_screen.dart';
import 'package:atta/src/models/feed_ad.dart';
import 'package:atta/src/models/top_banner.dart';
import 'package:atta/src/models/listing.dart';
import 'package:atta/src/models/showcase_item.dart';
import 'package:atta/src/services/auth_service.dart';
import 'package:atta/src/services/favorites_service.dart';
import 'package:atta/src/services/feed_ads_service.dart';
import 'package:atta/src/services/top_banners_service.dart';
import 'package:atta/src/services/home_filters_session.dart';
import 'package:atta/src/services/listing_history_service.dart';
import 'package:atta/src/services/listings_service.dart';
import 'package:atta/src/services/notifications_service.dart';
import 'package:atta/src/services/network_recovery_service.dart';
import 'web_marketplace_layout.dart';
import 'package:atta/src/services/reviews_service.dart';
import 'package:atta/src/services/recent_searches_service.dart';
import 'package:atta/src/services/saved_search_service.dart';
import 'package:atta/src/services/search_attempt_analytics.dart';
import 'package:atta/src/services/showcase_service.dart';
import 'package:atta/src/theme/soft_shadows.dart';
import 'package:atta/src/theme/ui_metrics.dart';
import 'package:atta/src/utils/app_snackbar.dart';
import 'package:atta/src/utils/map_button_scroll_gate.dart';
import 'package:atta/src/utils/price_formatter.dart';
import 'package:atta/src/widgets/feed_ad_banner.dart';
import 'package:atta/src/widgets/listing_card.dart';
import 'package:atta/src/widgets/listing_price_row.dart';
import 'package:atta/src/widgets/listing_promotion_badges.dart';
import 'package:atta/src/widgets/media_preview_box.dart';
import 'package:atta/src/widgets/banner_header_controls.dart';
import 'package:atta/src/widgets/atta_cool_surface.dart';
import 'package:atta/src/widgets/cold_start_vpn_banner.dart';
import 'package:atta/src/widgets/category_chip_label.dart';
import 'package:atta/src/widgets/skeletons.dart';
import 'package:atta/src/widgets/standard_search_surface.dart';
import 'package:atta/src/widgets/top_banner_header.dart';
import 'package:atta/src/features/showcase/showcase_all_screen.dart';

const Color _homeDarkBackground = Color(0xFF080C12);
const Color _homeDarkSurface = Color(0xFF000000);
const Color _homeDarkPrimaryText = Color(0xFFF4F6FA);
const Color _homeDarkSecondaryText = Color(0xFFB8C5D3);

bool _hasRestrictiveSearchFilters(ListingFeedFilters f) =>
    (f.category.trim().isNotEmpty && f.category != 'Все') ||
    (f.subcategory.trim().isNotEmpty && f.subcategory != 'Все') ||
    f.priceFrom != null ||
    f.priceTo != null ||
    f.location.trim().isNotEmpty ||
    f.radiusKm != null ||
    f.autoBrand.trim().isNotEmpty ||
    f.autoModel.trim().isNotEmpty ||
    f.autoCondition.trim().isNotEmpty ||
    f.autoYearFrom != null ||
    f.autoYearTo != null ||
    f.autoMileageFrom != null ||
    f.autoMileageTo != null ||
    f.autoTransmission.trim().isNotEmpty ||
    f.autoDrive.trim().isNotEmpty ||
    f.autoBodyType.trim().isNotEmpty ||
    f.autoFuel.trim().isNotEmpty ||
    f.autoColor.trim().isNotEmpty ||
    f.autoEngineVolumeFrom != null ||
    f.autoEngineVolumeTo != null ||
    f.autoOwners != null ||
    f.autoCleared != null ||
    f.onlyUncrashed ||
    f.onlyWithPhoto;

class HomeTabController {
  VoidCallback? _scrollToTop;

  void attach({required VoidCallback scrollToTop}) {
    _scrollToTop = scrollToTop;
  }

  void detach() {
    _scrollToTop = null;
  }

  void scrollToTop() {
    _scrollToTop?.call();
  }
}

class HomeScreen extends StatefulWidget {
  final HomeTabController? controller;
  final bool adTabActive;
  final bool showColdStartVpnBanner;
  final bool showWebInstallAction;

  const HomeScreen({
    super.key,
    this.controller,
    this.adTabActive = true,
    this.showColdStartVpnBanner = false,
    this.showWebInstallAction = false,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with RouteAware {
  static const int _feedPageSize = 15;
  static const int _vipPreviewPageSize = 10;
  static const Duration _showcaseStaleAfter = Duration(minutes: 5);
  String _category = 'Все';
  String _subcategory = 'Все';
  String _search = '';
  final GlobalKey<_HomeFeedViewState> _feedKey =
      GlobalKey<_HomeFeedViewState>();
  List<ShowcaseItem> _showcaseItems = const <ShowcaseItem>[];
  List<Listing> _vipItems = const <Listing>[];
  bool _vipHasMore = false;
  bool _vipIsLoadingMore = false;
  String? _vipNextCursor;
  bool _showcaseLoading = true;
  bool _showcaseLoadedOnce = false;
  DateTime? _showcaseRefreshedAt;
  Future<void>? _showcaseRefreshFuture;
  Future<void>? _vipRefreshFuture;
  Future<void>? _vipLoadMoreFuture;
  int _vipHomeRotationOffset = 0;
  int _vipHomeLoadCount = 0;
  ModalRoute<dynamic>? _route;
  StreamSubscription<void>? _networkRecoverySub;
  Timer? _feedRetryTimer;
  Timer? _searchDebounce;
  Timer? _webInstallActionTimer;
  bool _showWebInstallAction = true;
  Future<void>? _transportRecoveryInFlight;
  DateTime? _lastTransportRecoveryAt;
  int _feedRetryAttempt = 0;

  // Avito-like location filter.
  String _location = ''; // "Москва", "Чеченская Республика" и т.п.
  bool _preferLocationFirst = false; // "Сначала из ..."
  int? _radiusKm; // 1/2/3/5/10 км или null
  int? _priceFrom;
  int? _priceTo;
  String _autoBrand = '';
  String _autoModel = '';
  String _autoCondition = '';
  int? _autoYearFrom;
  int? _autoYearTo;
  int? _autoMileageFrom;
  int? _autoMileageTo;
  String _autoTransmission = '';
  String _autoDrive = '';
  String _autoBodyType = '';
  String _autoFuel = '';
  String _autoColor = '';
  double? _autoEngineVolumeFrom;
  double? _autoEngineVolumeTo;
  int? _autoOwners;
  bool? _autoCleared;
  bool _onlyUncrashed = false;
  bool _onlyWithPhoto = false;
  List<Listing> _feedItems = const <Listing>[];
  bool _isInitialLoading = true;
  bool _isLoadingMore = false;
  bool _hasMore = true;
  String? _nextCursor;
  Object? _feedError;
  int _feedRequestSerial = 0;
  int _mainFeedVipRotationOffset = 0;
  int _activeMainFeedVipRotationOffset = 0;
  int _adRefresh = 0;
  int _bumpRotation = -1;
  late final ListingsService _bumpListings;
  late final TopBannersService _topBanners;
  late final Future<TopBanner?> _topBanner;
  bool _hasTopBanner = false;
  late final SearchAttemptAnalytics _searchAnalytics;

  void _promptLogin() {
    unawaited(promptGuestAuth(context));
  }

  void _onBumpPurchased() {
    unawaited(_reloadFeed(reset: true, preserveVipRotation: true));
  }

  void _handleTopBannerChanged() {
    if (!mounted) return;
    final hasBanner = _topBanners.displayBanner.value != null;
    if (hasBanner == _hasTopBanner) return;
    setState(() => _hasTopBanner = hasBanner);
  }

  @override
  void initState() {
    super.initState();
    _bumpListings = context.read<ListingsService>();
    _searchAnalytics =
        SearchAttemptAnalytics(_bumpListings.recordSearchAttempt);
    _topBanners = context.read<TopBannersService>();
    _topBanners.displayBanner.addListener(_handleTopBannerChanged);
    _topBanner = _topBanners
        .prepareForDisplay(
      (imageUrl) => precacheImage(
        CachedNetworkImageProvider(imageUrl),
        context,
      ),
    )
        .then((banner) {
      if (mounted && banner != null) {
        setState(() => _hasTopBanner = true);
      }
      return banner;
    });
    _bumpListings.bumpPurchases.addListener(_onBumpPurchased);
    final networkRecovery =
        Provider.of<NetworkRecoveryService?>(context, listen: false);
    _networkRecoverySub = networkRecovery?.recoveries
        .listen((_) => unawaited(_recoverFeedAfterTransportChange()));
    unawaited(_refreshShowcase());
    unawaited(_refreshVipShowcase());
    widget.controller?.attach(scrollToTop: _handleScrollToTop);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _restoreFilters();
    });
  }

  @override
  void didUpdateWidget(covariant HomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller?.detach();
      widget.controller?.attach(scrollToTop: _handleScrollToTop);
    }
  }

  @override
  void dispose() {
    _networkRecoverySub?.cancel();
    _feedRetryTimer?.cancel();
    _searchDebounce?.cancel();
    _webInstallActionTimer?.cancel();
    _bumpListings.bumpPurchases.removeListener(_onBumpPurchased);
    _topBanners.displayBanner.removeListener(_handleTopBannerChanged);
    attaRouteObserver.unsubscribe(this);
    widget.controller?.detach();
    _searchAnalytics.dispose();
    super.dispose();
  }

  Uri _smartInstallUri() {
    final referralCode = (Uri.base.queryParameters['ref'] ?? '').trim();
    final inviteUri = Uri.parse(appInviteLandingUrl);
    if (referralCode.isEmpty) return inviteUri;
    return inviteUri.replace(
      queryParameters: <String, String>{
        ...inviteUri.queryParameters,
        'ref': referralCode,
      },
    );
  }

  Future<void> _openSmartInstallLink() async {
    await launchUrl(
      _smartInstallUri(),
      mode: LaunchMode.externalApplication,
    );
  }

  void _dismissWebInstallAction() {
    _webInstallActionTimer?.cancel();
    setState(() => _showWebInstallAction = false);
    _webInstallActionTimer = Timer(const Duration(minutes: 1), () {
      if (!mounted) return;
      setState(() => _showWebInstallAction = true);
    });
  }

  Future<void> _recoverFeedAfterTransportChange() async {
    final existing = _transportRecoveryInFlight;
    if (existing != null) return existing;
    final now = DateTime.now();
    final last = _lastTransportRecoveryAt;
    if (last != null && now.difference(last) < const Duration(seconds: 1)) {
      return;
    }
    _lastTransportRecoveryAt = now;
    final future = () async {
      _feedRetryTimer?.cancel();
      _bumpListings.prepareForNetworkRecovery();
      await Future<void>.delayed(const Duration(milliseconds: 250));
      if (!mounted) return;
      await Future.wait<void>([
        _reloadFeed(reset: true, clearExistingItems: false),
        _refreshShowcase(),
        _refreshVipShowcase(),
      ]);
    }();
    _transportRecoveryInFlight = future;
    try {
      await future;
    } finally {
      if (identical(_transportRecoveryInFlight, future)) {
        _transportRecoveryInFlight = null;
      }
    }
  }

  void _scheduleFeedRetry() {
    if (_feedRetryTimer != null || _feedRetryAttempt >= 4) return;
    const delays = <Duration>[
      Duration(seconds: 1),
      Duration(seconds: 2),
      Duration(seconds: 4),
      Duration(seconds: 8),
    ];
    final delay = delays[_feedRetryAttempt];
    _feedRetryAttempt += 1;
    _feedRetryTimer = Timer(delay, () {
      _feedRetryTimer = null;
      if (!mounted) return;
      _bumpListings.prepareForNetworkRecovery();
      unawaited(_reloadFeed(reset: true, clearExistingItems: false));
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route != null && !identical(route, _route)) {
      if (_route != null) {
        attaRouteObserver.unsubscribe(this);
      }
      _route = route;
      if (route is PageRoute<dynamic>) {
        attaRouteObserver.subscribe(this, route);
      }
    }
  }

  @override
  void didPopNext() {
    if (_showcaseNeedsRefresh) {
      unawaited(_refreshShowcase());
    }
    if (_showcaseNeedsRefresh) {
      unawaited(_refreshVipShowcase());
    }
  }

  ListingFeedFilters get _currentFeedFilters => ListingFeedFilters(
        category: _category,
        search: _search,
        subcategory: _subcategory,
        priceFrom: _priceFrom,
        priceTo: _priceTo,
        location: _location,
        preferLocationFirst: _preferLocationFirst,
        radiusKm: _radiusKm,
        autoBrand: _autoBrand,
        autoModel: _autoModel,
        autoCondition: _autoCondition,
        autoYearFrom: _autoYearFrom,
        autoYearTo: _autoYearTo,
        autoMileageFrom: _autoMileageFrom,
        autoMileageTo: _autoMileageTo,
        autoTransmission: _autoTransmission,
        autoDrive: _autoDrive,
        autoBodyType: _autoBodyType,
        autoFuel: _autoFuel,
        autoColor: _autoColor,
        autoEngineVolumeFrom: _autoEngineVolumeFrom,
        autoEngineVolumeTo: _autoEngineVolumeTo,
        autoOwners: _autoOwners,
        autoCleared: _autoCleared,
        onlyUncrashed: _onlyUncrashed,
        onlyWithPhoto: _onlyWithPhoto,
      );

  Future<void> _restoreFilters() async {
    final uid = context.read<AuthService>().currentUser?.uid ?? '';
    final saved = await homeFiltersSession.read(uid);
    if (saved == null) {
      await _reloadFeed(reset: true);
      return;
    }

    setState(() {
      _category = 'Все';
      _subcategory = 'Все';
      _priceFrom = saved.priceFrom;
      _priceTo = saved.priceTo;
      _location = saved.location;
      _preferLocationFirst = saved.preferLocationFirst;
      _radiusKm = saved.radiusKm;
      _autoBrand = saved.autoBrand;
      _autoModel = saved.autoModel;
      _autoCondition = saved.autoCondition;
      _autoYearFrom = saved.autoYearFrom;
      _autoYearTo = saved.autoYearTo;
      _autoMileageFrom = saved.autoMileageFrom;
      _autoMileageTo = saved.autoMileageTo;
      _autoTransmission = saved.autoTransmission;
      _autoDrive = saved.autoDrive;
      _autoBodyType = saved.autoBodyType;
      _autoFuel = saved.autoFuel;
      _autoColor = saved.autoColor;
      _autoEngineVolumeFrom = saved.autoEngineVolumeFrom;
      _autoEngineVolumeTo = saved.autoEngineVolumeTo;
      _autoOwners = saved.autoOwners;
      _autoCleared = saved.autoCleared;
      _onlyUncrashed = saved.onlyUncrashed;
      _onlyWithPhoto = saved.onlyWithPhoto;
      // The main feed is independent from the dedicated search results route.
      _search = '';
    });
    await _persistFilters();
    await _reloadFeed(reset: true);
  }

  Future<void> _persistFilters() async {
    final uid = context.read<AuthService>().currentUser?.uid ?? '';

    await homeFiltersSession.write(
      uid: uid,
      category: _category,
      subcategory: _subcategory,
      priceFrom: _priceFrom,
      priceTo: _priceTo,
      location: _location,
      preferLocationFirst: _preferLocationFirst,
      radiusKm: _radiusKm,
      autoBrand: _autoBrand,
      autoModel: _autoModel,
      autoCondition: _autoCondition,
      autoYearFrom: _autoYearFrom,
      autoYearTo: _autoYearTo,
      autoMileageFrom: _autoMileageFrom,
      autoMileageTo: _autoMileageTo,
      autoTransmission: _autoTransmission,
      autoDrive: _autoDrive,
      autoBodyType: _autoBodyType,
      autoFuel: _autoFuel,
      autoColor: _autoColor,
      autoEngineVolumeFrom: _autoEngineVolumeFrom,
      autoEngineVolumeTo: _autoEngineVolumeTo,
      autoOwners: _autoOwners,
      autoCleared: _autoCleared,
      onlyUncrashed: _onlyUncrashed,
      onlyWithPhoto: _onlyWithPhoto,
      search: _search,
    );
  }

  void _handleScrollToTop() {
    _feedKey.currentState?.scrollToTop();
  }

  Future<void> _handleRefresh() async {
    performance.event('Главная · обновления');
    final finish = performance.start('Обновление ленты');
    setState(() => _adRefresh++);
    final showcaseFuture = _refreshShowcase();
    final vipFuture = _refreshVipShowcase();
    final feedAdFuture =
        context.read<FeedAdsService>().refreshActiveAd(rotate: true);

    await Future.wait([
      _reloadFeed(reset: true, clearExistingItems: false),
      showcaseFuture,
      vipFuture,
      feedAdFuture,
      Future<void>.delayed(const Duration(milliseconds: 350)),
    ]).whenComplete(() => finish?.call());
  }

  Future<void> _refreshShowcase() async {
    final inFlight = _showcaseRefreshFuture;
    if (inFlight != null) return inFlight;

    if (mounted) {
      setState(() {
        _showcaseLoading = true;
      });
    }
    final future = _loadShowcase();
    _showcaseRefreshFuture = future;
    await future;
  }

  bool get _showcaseNeedsRefresh {
    final refreshedAt = _showcaseRefreshedAt;
    if (refreshedAt == null) return true;
    return DateTime.now().difference(refreshedAt) >= _showcaseStaleAfter;
  }

  Future<void> _loadShowcase() async {
    try {
      final items = await context.read<ShowcaseService>().getHomeShowcase();
      if (!mounted) return;
      setState(() {
        _showcaseItems = items;
        _showcaseLoading = false;
        _showcaseLoadedOnce = true;
        _showcaseRefreshedAt = DateTime.now();
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _showcaseLoading = false;
      });
    } finally {
      _showcaseRefreshFuture = null;
    }
  }

  Future<void> _refreshVipShowcase() async {
    final inFlight = _vipRefreshFuture;
    if (inFlight != null) return inFlight;

    final future = _loadVipShowcase();
    _vipRefreshFuture = future;
    await future;
  }

  Future<void> _loadVipShowcase() async {
    try {
      final page = await context.read<ListingsService>().getVipListingsPage(
            limit: _vipPreviewPageSize,
          );
      final items = _deduplicateVipItems(page.items);
      final nextRotationOffset = _nextHomeVipRotationOffset(
        itemCount: items.length,
        homeLoadCount: _vipHomeLoadCount,
        rotationOffset: _vipHomeRotationOffset,
      );
      if (!mounted) return;
      setState(() {
        _vipItems = items;
        _vipHasMore = page.hasMore;
        _vipNextCursor = page.nextCursor;
        _vipHomeRotationOffset = nextRotationOffset;
        _vipHomeLoadCount += 1;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _vipItems = const <Listing>[];
        _vipHasMore = false;
        _vipNextCursor = null;
      });
    } finally {
      _vipRefreshFuture = null;
    }
  }

  Future<void> _loadMoreVipShowcase() async {
    if (!_vipHasMore || _vipIsLoadingMore) return;

    final inFlight = _vipLoadMoreFuture;
    if (inFlight != null) return inFlight;

    final cursor = _vipNextCursor;
    if ((cursor ?? '').trim().isEmpty) {
      if (!mounted) return;
      setState(() {
        _vipHasMore = false;
      });
      return;
    }

    final future = () async {
      setState(() {
        _vipIsLoadingMore = true;
      });
      try {
        final page = await context.read<ListingsService>().getVipListingsPage(
              limit: _vipPreviewPageSize,
              cursor: cursor,
            );
        if (!mounted) return;
        setState(() {
          _vipItems = _mergeUniqueVipItems(_vipItems, page.items);
          _vipHasMore = page.hasMore;
          _vipNextCursor = page.nextCursor;
        });
      } catch (_) {
      } finally {
        if (mounted) {
          setState(() {
            _vipIsLoadingMore = false;
          });
        }
        _vipLoadMoreFuture = null;
      }
    }();

    _vipLoadMoreFuture = future;
    return future;
  }

  static int _nextHomeVipRotationOffset({
    required int itemCount,
    required int homeLoadCount,
    required int rotationOffset,
  }) {
    if (itemCount <= 1) return rotationOffset;
    final nextRotationOffset = homeLoadCount > 0
        ? (rotationOffset + 1) % itemCount
        : rotationOffset % itemCount;
    return nextRotationOffset;
  }

  static List<Listing> _deduplicateVipItems(List<Listing> items) {
    final seenIds = <String>{};
    final result = <Listing>[];
    for (final item in items) {
      if (item.activeVip?.isActive != true) continue;
      final id = item.id.trim();
      if (id.isEmpty || !seenIds.add(id)) continue;
      result.add(item);
    }
    return result;
  }

  static List<Listing> _mergeUniqueVipItems(
    List<Listing> current,
    List<Listing> incoming,
  ) {
    final seenIds = <String>{};
    final result = <Listing>[];
    for (final item in current) {
      if (item.activeVip?.isActive != true) continue;
      final id = item.id.trim();
      if (id.isEmpty || !seenIds.add(id)) continue;
      result.add(item);
    }
    for (final item in incoming) {
      if (item.activeVip?.isActive != true) continue;
      final id = item.id.trim();
      if (id.isEmpty || !seenIds.add(id)) continue;
      result.add(item);
    }
    return result;
  }

  void _selectCategory(String c, {String subcategory = 'Все'}) {
    if (c == 'Все') {
      if (_category == 'Все' && _subcategory == 'Все') return;
      setState(() {
        _category = 'Все';
        _subcategory = 'Все';
      });
      _persistFilters();
      unawaited(_reloadFeed(reset: true));
      return;
    }

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => CategoryFeedScreen(
          category: c,
          initialSubcategory: subcategory,
          initialPriceFrom: _priceFrom,
          initialPriceTo: _priceTo,
          initialLocation: _location,
          initialPreferFirst: _preferLocationFirst,
          initialRadiusKm: _radiusKm,
          initialAutoBrand: _autoBrand,
          initialAutoModel: _autoModel,
          initialAutoCondition: _autoCondition,
          initialAutoYearFrom: _autoYearFrom,
          initialAutoYearTo: _autoYearTo,
          initialAutoMileageFrom: _autoMileageFrom,
          initialAutoMileageTo: _autoMileageTo,
          initialAutoTransmission: _autoTransmission,
          initialAutoDrive: _autoDrive,
          initialAutoBodyType: _autoBodyType,
          initialAutoFuel: _autoFuel,
          initialAutoColor: _autoColor,
          initialAutoEngineVolumeFrom: _autoEngineVolumeFrom,
          initialAutoEngineVolumeTo: _autoEngineVolumeTo,
          initialAutoOwners: _autoOwners,
          initialAutoCleared: _autoCleared,
          initialOnlyUncrashed: _onlyUncrashed,
          initialOnlyWithPhoto: _onlyWithPhoto,
        ),
      ),
    );
  }

  List<Listing> _mergeUniqueListings(
    List<Listing> current,
    List<Listing> incoming,
  ) {
    final seenIds = current.map((item) => item.id).toSet();
    final merged = List<Listing>.from(current);
    for (final item in incoming) {
      if (seenIds.add(item.id)) {
        merged.add(item);
      }
    }
    return merged;
  }

  Future<void> _reloadFeed({
    required bool reset,
    bool clearExistingItems = true,
    bool preserveVipRotation = false,
  }) async {
    final listings = context.read<ListingsService>();
    final requestId = ++_feedRequestSerial;
    final vipRotationOffset = reset && !preserveVipRotation
        ? _mainFeedVipRotationOffset
        : _activeMainFeedVipRotationOffset;
    if (reset) _bumpRotation++;

    setState(() {
      if (reset) {
        _isInitialLoading = true;
        _isLoadingMore = false;
        _hasMore = true;
        _nextCursor = null;
        _feedError = null;
        if (clearExistingItems) {
          _feedItems = const <Listing>[];
        }
      } else {
        _isLoadingMore = true;
        _feedError = null;
      }
    });

    try {
      final page = await listings.getListingsPage(
        category: _category,
        search: _search,
        filters: _currentFeedFilters,
        limit: _feedPageSize,
        cursor: reset ? null : _nextCursor,
        useVipInterleave: true,
        vipRotation: vipRotationOffset,
        bumpRotation: _bumpRotation,
      );
      if (!mounted || requestId != _feedRequestSerial) return;
      if (reset) {
        _searchAnalytics.resultReceived(
          query: _search,
          resultCount: page.items.length,
          hasRestrictiveFilters:
              _hasRestrictiveSearchFilters(_currentFeedFilters),
        );
      }
      setState(() {
        _feedItems = reset
            ? List<Listing>.from(page.items)
            : _mergeUniqueListings(_feedItems, page.items);
        _nextCursor = page.nextCursor;
        _hasMore = page.hasMore && (page.nextCursor ?? '').trim().isNotEmpty;
        _isInitialLoading = false;
        _isLoadingMore = false;
        _feedError = null;
        if (reset && !preserveVipRotation) {
          _activeMainFeedVipRotationOffset = vipRotationOffset;
          _mainFeedVipRotationOffset = vipRotationOffset + 1;
        }
      });
      _feedRetryAttempt = 0;
      _feedRetryTimer?.cancel();
      _feedRetryTimer = null;
    } catch (error) {
      if (!mounted || requestId != _feedRequestSerial) return;
      setState(() {
        _isInitialLoading = false;
        _isLoadingMore = false;
        _feedError = error;
      });
      _scheduleFeedRetry();
    }
  }

  Future<void> _loadMoreFeed() async {
    if (_isInitialLoading || _isLoadingMore || !_hasMore) {
      return;
    }
    await _reloadFeed(reset: false);
  }

  Future<void> _openFilters({String? query}) async {
    final res = await Navigator.of(context).push<_HomeFilters>(
      MaterialPageRoute(
        builder: (_) => _FiltersScreen(
          initialCategory: _category,
          initialSubcategory: _subcategory,
          initialPriceFrom: _priceFrom,
          initialPriceTo: _priceTo,
          initialLocation: _location,
          initialPreferFirst: _preferLocationFirst,
          initialRadiusKm: _radiusKm,
          initialAutoBrand: _autoBrand,
          initialAutoModel: _autoModel,
          initialAutoCondition: _autoCondition,
          initialAutoYearFrom: _autoYearFrom,
          initialAutoYearTo: _autoYearTo,
          initialAutoMileageFrom: _autoMileageFrom,
          initialAutoMileageTo: _autoMileageTo,
          initialAutoTransmission: _autoTransmission,
          initialAutoDrive: _autoDrive,
          initialAutoBodyType: _autoBodyType,
          initialAutoFuel: _autoFuel,
          initialAutoColor: _autoColor,
          initialAutoEngineVolumeFrom: _autoEngineVolumeFrom,
          initialAutoEngineVolumeTo: _autoEngineVolumeTo,
          initialAutoOwners: _autoOwners,
          initialAutoCleared: _autoCleared,
          initialOnlyUncrashed: _onlyUncrashed,
          initialOnlyWithPhoto: _onlyWithPhoto,
        ),
      ),
    );

    if (!mounted || res == null) return;

    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => _FilteredListingsScreen(
          search: query ?? _search,
          filters: res,
        ),
      ),
    );
  }

  Future<void> _openSearchSuggestions() async {
    final recentSearches =
        RecentSearchesService(context.read<AuthService>().currentUser?.uid);
    final choice = await Navigator.of(context).push<HomeSearchChoice>(
      MaterialPageRoute(
        builder: (_) => HomeSearchSuggestionsScreen(
          listings: context.read<ListingsService>(),
          recentSearches: recentSearches,
          onFilters: (query) => _openFilters(query: query),
        ),
      ),
    );
    if (!mounted || choice == null) return;
    await _runHomeSearch(choice);
  }

  Future<void> _runHomeSearch(HomeSearchChoice choice) async {
    final recentSearches =
        RecentSearchesService(context.read<AuthService>().currentUser?.uid);
    await recentSearches.record(choice.query, choice.category);
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => _FilteredListingsScreen(
          search: choice.query,
          filters: _HomeFilters.forSearch(choice.category),
        ),
      ),
    );
  }

  Future<void> _openDesktopCategories() async {
    final choice = await showDialog<(String, String)>(
      context: context,
      builder: (_) => const _DesktopCategoryBrowser(),
    );
    if (mounted && choice != null) {
      _selectCategory(choice.$1, subcategory: choice.$2);
    }
  }

  @override
  Widget build(BuildContext context) {
    performance.screen(
        context,
        !widget.adTabActive
            ? null
            : _search.isEmpty
                ? FeedPage.home
                : FeedPage.search);
    final favs = context.read<FavoritesService>();
    final feedAds = context.read<FeedAdsService>();
    final history = context.watch<ListingHistoryService>();
    final reviews = context.read<ReviewsService>();
    final notifications = context.read<NotificationsService>();
    final user = context.read<AuthService>().currentUser;
    final isLight = Theme.of(context).brightness == Brightness.light;
    final homeSurface = isLight ? const Color(0xFFF5F8FC) : _homeDarkBackground;
    final appBarSurface =
        isLight ? Colors.white : Theme.of(context).colorScheme.surface;
    final topAllowed =
        context.select<AdConfig?, bool>((ads) => ads?.top ?? true);
    final showTop = topAllowed && _hasTopBanner;
    final headerSurface = showTop ? Colors.white : appBarSurface;
    final wideWeb = WebMarketplaceLayout.isWide(context);

    return Scaffold(
      backgroundColor: homeSurface,
      appBar: AppBar(
        toolbarHeight: kIsWeb && showTop ? bannerToolbarHeight(context) : null,
        centerTitle: false,
        backgroundColor: appBarSurface,
        surfaceTintColor: Colors.transparent,
        systemOverlayStyle:
            (isLight ? SystemUiOverlayStyle.dark : SystemUiOverlayStyle.light)
                .copyWith(statusBarColor: Colors.transparent),
        flexibleSpace: FutureBuilder<TopBanner?>(
          future: _topBanner,
          builder: (context, snapshot) => ValueListenableBuilder<TopBanner?>(
            valueListenable: _topBanners.displayBanner,
            builder: (context, banner, _) => TopBannerHeaderBackground(
              active:
                  context.read<AdConfig?>() == null ? null : widget.adTabActive,
              banner: topAllowed ? banner : null,
              service: _topBanners,
            ),
          ),
        ),
        titleSpacing: 12,
        title: Row(
          children: [
            if (!showTop && !WebMarketplaceLayout.isWide(context))
              const AbsorbPointer(child: _HomeBrandTitle()),
            if (kIsWeb &&
                widget.showWebInstallAction &&
                _showWebInstallAction) ...[
              const SizedBox(width: 4),
              Expanded(
                child: _WebInstallAction(
                  onInstall: _openSmartInstallLink,
                  onClose: _dismissWebInstallAction,
                ),
              ),
            ],
          ],
        ),
        actions: [
          StreamBuilder<int>(
            stream: user == null
                ? const Stream<int>.empty()
                : notifications.streamUnreadBadgeCount(user.uid),
            builder: (context, snap) {
              final unread = snap.data ?? 0;
              final icon = IconButton(
                tooltip: 'Уведомления',
                onPressed: () async {
                  if (user == null) {
                    _promptLogin();
                    return;
                  }
                  await Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const NotificationsScreen(),
                    ),
                  );
                },
                padding: const EdgeInsets.symmetric(horizontal: 8),
                constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                icon: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Icon(
                      unread > 0
                          ? Icons.notifications_active
                          : Icons.notifications_outlined,
                      color: unread > 0 ? Colors.red : null,
                    ),
                    if (unread > 0)
                      Positioned(
                        right: -8,
                        top: -6,
                        child: Container(
                          constraints:
                              const BoxConstraints(minWidth: 14, minHeight: 14),
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          decoration: BoxDecoration(
                            color: Colors.red,
                            borderRadius: BorderRadius.circular(9),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            unread > 99 ? '99+' : '$unread',
                            style: const TextStyle(
                              fontSize: 8,
                              height: 1.0,
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              );
              return bannerBellSurface(headerSurface, icon);
            },
          ),
          if (!wideWeb) bannerSearchButton(_openSearchSuggestions),
        ],
      ),
      body: Stack(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                key: const ValueKey('home_main_column'),
                child: Column(
                  children: [
                    Container(
                      color: homeSurface,
                      child: Column(
                        children: [
                          if (!wideWeb)
                            _CategoryRow(
                                selected: _category, onSelect: _selectCategory),
                          if (wideWeb)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                              child: Row(
                                children: [
                                  OutlinedButton.icon(
                                    onPressed: _openDesktopCategories,
                                    icon: const Icon(Icons.grid_view_rounded),
                                    label: const Text('Все категории'),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: HomeSearchSuggestionsScreen(
                                      listings: context.read<ListingsService>(),
                                      recentSearches:
                                          RecentSearchesService(user?.uid),
                                      onDesktopChoice: _runHomeSearch,
                                      onDesktopFilters: _openFilters,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: AttaRefreshIndicator(
                        onRefresh: _handleRefresh,
                        edgeOffset: 8,
                        child: Builder(
                          builder: (context) {
                            if (_isInitialLoading && _feedItems.isEmpty) {
                              return SkeletonListingGrid(
                                crossAxisCount: wideWeb
                                    ? WebMarketplaceLayout.homeColumns(context)
                                    : 2,
                                childAspectRatio: wideWeb ? 0.94 : 0.72,
                                physics: const AlwaysScrollableScrollPhysics(),
                              );
                            }

                            if (_feedError != null && _feedItems.isEmpty) {
                              return ListView(
                                physics: const AlwaysScrollableScrollPhysics(),
                                children: const [
                                  Padding(
                                    padding: EdgeInsets.only(top: 120),
                                    child: Center(
                                      child: Text(
                                        'Не удалось загрузить объявления. Потяните вниз, чтобы повторить.',
                                        textAlign: TextAlign.center,
                                      ),
                                    ),
                                  ),
                                ],
                              );
                            }

                            return StreamBuilder<FeedAd?>(
                              stream: feedAds.streamActiveAd(),
                              builder: (context, adSnap) {
                                return _HomeFeedView(
                                  key: _feedKey,
                                  desktopCategories: wideWeb
                                      ? _DesktopCategoryTiles(
                                          onSelect: _selectCategory)
                                      : null,
                                  desktopHeading: _category == kCategories.first
                                      ? 'Объявления'
                                      : _category,
                                  adTabActive: widget.adTabActive,
                                  adContext: (
                                    _category,
                                    _subcategory,
                                    _search.isNotEmpty,
                                    _adRefresh
                                  ),
                                  items: _feedItems,
                                  ad: adSnap.data,
                                  showcaseItems: _showcaseItems,
                                  vipItems: _vipItems,
                                  vipHasMore: _vipHasMore,
                                  vipInitialIndex: _vipHomeRotationOffset,
                                  showcaseLoading:
                                      _showcaseLoading && !_showcaseLoadedOnce,
                                  history: history,
                                  reviews: reviews,
                                  favs: favs,
                                  userId: user?.uid ?? '',
                                  isLoadingMore: _isLoadingMore,
                                  hasMore: _hasMore,
                                  onLoadMore: _loadMoreFeed,
                                  onLoadMoreVip: _loadMoreVipShowcase,
                                );
                              },
                            );
                          },
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              bottom: false,
              child: ColdStartVpnBanner(
                show: widget.showColdStartVpnBanner,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DesktopCategoryTiles extends StatelessWidget {
  const _DesktopCategoryTiles({required this.onSelect});

  final ValueChanged<String> onSelect;
  static const double tileHeight = 72;
  static const double rowGap = 8;
  static const double blockHeight = tileHeight * 2 + rowGap;

  static const _rows = [
    ['Авто', 'Недвижимость', 'Запчасти', 'Электроника', 'Для дома и дачи'],
    ['Услуги', 'Работа', 'Одежда', 'Животные', 'Для бизнеса'],
  ];

  static const _tileWidths = [
    [6, 6, 4, 5, 4],
    [4, 4, 5, 5, 7],
  ];
  static const _accents = [
    Color(0xFF347ABA),
    Color(0xFF526C9F),
    Color(0xFF397E7C),
    Color(0xFF675C9E),
    Color(0xFF92704E),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: [
        for (final (rowIndex, row) in _rows.indexed)
          Padding(
            padding: EdgeInsets.only(top: rowIndex == 0 ? 0 : rowGap),
            child: Row(
              children: [
                for (final (index, category) in row.indexed) ...[
                  if (index > 0) const SizedBox(width: 8),
                  Expanded(
                    flex: _tileWidths[rowIndex][index],
                    child: Material(
                      color: Color.alphaBlend(
                        _accents[index].withValues(
                          alpha:
                              theme.brightness == Brightness.dark ? 0.20 : 0.09,
                        ),
                        theme.colorScheme.surface,
                      ),
                      borderRadius: BorderRadius.circular(12),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => onSelect(category),
                        child: SizedBox(
                          height: tileHeight,
                          child: Stack(
                            children: [
                              Positioned(
                                right: 8,
                                bottom: -5,
                                child: Transform.rotate(
                                  angle: -0.10,
                                  child: Icon(
                                    categoryIcon(category) ??
                                        Icons.category_outlined,
                                    size: 55,
                                    color: theme.brightness == Brightness.dark
                                        ? theme.colorScheme.primary
                                        : _accents[index],
                                  ),
                                ),
                              ),
                              Positioned(
                                left: 10,
                                top: 8,
                                right: 10,
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    category,
                                    maxLines: 1,
                                    softWrap: false,
                                    style: theme.textTheme.labelLarge,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

class _DesktopCategoryBrowser extends StatefulWidget {
  const _DesktopCategoryBrowser();

  @override
  State<_DesktopCategoryBrowser> createState() =>
      _DesktopCategoryBrowserState();
}

class _DesktopCategoryBrowserState extends State<_DesktopCategoryBrowser> {
  late String _category =
      kCategories.firstWhere((category) => category != 'Все');

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Dialog(
      child: SizedBox(
        width: 850,
        height: 560,
        child: Column(
          children: [
            ListTile(
              title: Text('Каталог ATTA',
                  style: Theme.of(context).textTheme.titleLarge),
              trailing: IconButton(
                tooltip: 'Закрыть',
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close),
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: Row(
                children: [
                  SizedBox(
                    width: 200,
                    child: ListView(
                      primary: false,
                      children: [
                        for (final category
                            in kCategories.where((name) => name != 'Все'))
                          ListTile(
                            dense: true,
                            selected: _category == category,
                            selectedTileColor: colors.secondaryContainer,
                            title: Text(category),
                            onTap: () => setState(() => _category = category),
                          ),
                      ],
                    ),
                  ),
                  const VerticalDivider(width: 1),
                  Expanded(
                    child: ListView(
                      primary: false,
                      padding: const EdgeInsets.all(20),
                      children: [
                        Text(_category,
                            style: Theme.of(context).textTheme.headlineSmall),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: [
                            FilledButton.tonal(
                              onPressed: () =>
                                  Navigator.pop(context, (_category, 'Все')),
                              child: const Text('Все объявления раздела'),
                            ),
                            for (final subcategory
                                in kSubcategories[_category] ??
                                    const <String>[])
                              if (subcategory != 'Все')
                                ActionChip(
                                  label: Text(subcategory),
                                  onPressed: () => Navigator.pop(
                                      context, (_category, subcategory)),
                                ),
                          ],
                        ),
                      ],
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

class CategoryFeedScreen extends StatefulWidget {
  final String category;
  final String initialSubcategory;
  final int? initialPriceFrom;
  final int? initialPriceTo;
  final String initialLocation;
  final bool initialPreferFirst;
  final int? initialRadiusKm;
  final String initialAutoBrand;
  final String initialAutoModel;
  final String initialAutoCondition;
  final int? initialAutoYearFrom;
  final int? initialAutoYearTo;
  final int? initialAutoMileageFrom;
  final int? initialAutoMileageTo;
  final String initialAutoTransmission;
  final String initialAutoDrive;
  final String initialAutoBodyType;
  final String initialAutoFuel;
  final String initialAutoColor;
  final double? initialAutoEngineVolumeFrom;
  final double? initialAutoEngineVolumeTo;
  final int? initialAutoOwners;
  final bool? initialAutoCleared;
  final bool initialOnlyUncrashed;
  final bool initialOnlyWithPhoto;

  const CategoryFeedScreen({
    super.key,
    required this.category,
    this.initialSubcategory = 'Все',
    this.initialPriceFrom,
    this.initialPriceTo,
    this.initialLocation = '',
    this.initialPreferFirst = false,
    this.initialRadiusKm,
    this.initialAutoBrand = '',
    this.initialAutoModel = '',
    this.initialAutoCondition = '',
    this.initialAutoYearFrom,
    this.initialAutoYearTo,
    this.initialAutoMileageFrom,
    this.initialAutoMileageTo,
    this.initialAutoTransmission = '',
    this.initialAutoDrive = '',
    this.initialAutoBodyType = '',
    this.initialAutoFuel = '',
    this.initialAutoColor = '',
    this.initialAutoEngineVolumeFrom,
    this.initialAutoEngineVolumeTo,
    this.initialAutoOwners,
    this.initialAutoCleared,
    this.initialOnlyUncrashed = false,
    this.initialOnlyWithPhoto = false,
  });

  @override
  State<CategoryFeedScreen> createState() => _CategoryFeedScreenState();
}

class _CategoryFeedScreenState extends State<CategoryFeedScreen> {
  static const int _pageSize = 15;
  final _searchCtrl = TextEditingController();
  final GlobalKey<_HomeFeedViewState> _feedKey =
      GlobalKey<_HomeFeedViewState>();
  late String _subcategory = widget.initialSubcategory;
  String _search = '';
  late int? _priceFrom = widget.initialPriceFrom;
  late int? _priceTo = widget.initialPriceTo;
  late String _location = widget.initialLocation;
  late bool _preferLocationFirst = widget.initialPreferFirst;
  late int? _radiusKm = widget.initialRadiusKm;
  late String _autoBrand = widget.initialAutoBrand;
  late String _autoModel = widget.initialAutoModel;
  late String _autoCondition = widget.initialAutoCondition;
  late int? _autoYearFrom = widget.initialAutoYearFrom;
  late int? _autoYearTo = widget.initialAutoYearTo;
  late int? _autoMileageFrom = widget.initialAutoMileageFrom;
  late int? _autoMileageTo = widget.initialAutoMileageTo;
  late String _autoTransmission = widget.initialAutoTransmission;
  late String _autoDrive = widget.initialAutoDrive;
  late String _autoBodyType = widget.initialAutoBodyType;
  late String _autoFuel = widget.initialAutoFuel;
  late String _autoColor = widget.initialAutoColor;
  late double? _autoEngineVolumeFrom = widget.initialAutoEngineVolumeFrom;
  late double? _autoEngineVolumeTo = widget.initialAutoEngineVolumeTo;
  late int? _autoOwners = widget.initialAutoOwners;
  late bool? _autoCleared = widget.initialAutoCleared;
  late bool _onlyUncrashed = widget.initialOnlyUncrashed;
  late bool _onlyWithPhoto = widget.initialOnlyWithPhoto;
  List<Listing> _items = const <Listing>[];
  bool _isInitialLoading = true;
  bool _isLoadingMore = false;
  bool _hasMore = true;
  String? _nextCursor;
  Object? _error;
  int _requestSerial = 0;
  int _adRefresh = 0;
  int _bumpRotation = -1;
  late final ListingsService _bumpListings;
  late final SearchAttemptAnalytics _searchAnalytics;
  Timer? _searchDebounce;
  bool _showMapButton = true;
  final MapButtonScrollGate _mapButtonScrollGate = MapButtonScrollGate();

  bool _onScroll(ScrollNotification notification) {
    if (widget.category != 'Недвижимость') return false;
    if (notification is! ScrollUpdateNotification) return false;
    final show = _mapButtonScrollGate.update(
      notification.scrollDelta ?? 0,
      pixels: notification.metrics.pixels,
    );
    if (show != null && show != _showMapButton) {
      setState(() => _showMapButton = show);
    }
    return false;
  }

  void _openRealEstateMap() {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => RealEstateMapScreen(
        filters: _feedFilters,
        subcategories: _subcategories,
      ),
    ));
  }

  void _onBumpPurchased() {
    unawaited(_reload(reset: true));
  }

  List<String> get _subcategories =>
      kSubcategories[widget.category] ?? const <String>[];

  ListingFeedFilters get _feedFilters => ListingFeedFilters(
        category: widget.category,
        search: _search,
        subcategory: _subcategory,
        priceFrom: _priceFrom,
        priceTo: _priceTo,
        location: _location,
        preferLocationFirst: _preferLocationFirst,
        radiusKm: _radiusKm,
        autoBrand: _autoBrand,
        autoModel: _autoModel,
        autoCondition: _autoCondition,
        autoYearFrom: _autoYearFrom,
        autoYearTo: _autoYearTo,
        autoMileageFrom: _autoMileageFrom,
        autoMileageTo: _autoMileageTo,
        autoTransmission: _autoTransmission,
        autoDrive: _autoDrive,
        autoBodyType: _autoBodyType,
        autoFuel: _autoFuel,
        autoColor: _autoColor,
        autoEngineVolumeFrom: _autoEngineVolumeFrom,
        autoEngineVolumeTo: _autoEngineVolumeTo,
        autoOwners: _autoOwners,
        autoCleared: _autoCleared,
        onlyUncrashed: _onlyUncrashed,
        onlyWithPhoto: _onlyWithPhoto,
      );

  @override
  void initState() {
    super.initState();
    _bumpListings = context.read<ListingsService>();
    _searchAnalytics =
        SearchAttemptAnalytics(_bumpListings.recordSearchAttempt);
    _bumpListings.bumpPurchases.addListener(_onBumpPurchased);
    unawaited(_reload(reset: true));
  }

  @override
  void dispose() {
    _bumpListings.bumpPurchases.removeListener(_onBumpPurchased);
    _searchDebounce?.cancel();
    _searchCtrl.dispose();
    _searchAnalytics.dispose();
    super.dispose();
  }

  List<Listing> _mergeUniqueListings(
    List<Listing> current,
    List<Listing> incoming,
  ) {
    final seenIds = current.map((item) => item.id).toSet();
    final merged = List<Listing>.from(current);
    for (final item in incoming) {
      if (seenIds.add(item.id)) {
        merged.add(item);
      }
    }
    return merged;
  }

  Future<void> _reload({required bool reset, bool keepFeed = false}) async {
    final listings = context.read<ListingsService>();
    final requestId = ++_requestSerial;
    if (reset) _bumpRotation++;
    setState(() {
      if (reset) {
        _isInitialLoading = true;
        _isLoadingMore = false;
        _hasMore = true;
        _nextCursor = null;
        _error = null;
        if (!keepFeed) _items = const <Listing>[];
      } else {
        _isLoadingMore = true;
      }
    });

    try {
      final page = await listings.getListingsPage(
        category: widget.category,
        search: _search,
        filters: _feedFilters,
        limit: _pageSize,
        cursor: reset ? null : _nextCursor,
        useVipInterleave: true,
        bumpRotation: _bumpRotation,
      );
      if (!mounted || requestId != _requestSerial) return;
      if (reset) {
        _searchAnalytics.resultReceived(
          query: _search,
          resultCount: page.items.length,
          hasRestrictiveFilters: _hasRestrictiveSearchFilters(_feedFilters),
        );
      }
      setState(() {
        _items = reset
            ? List<Listing>.from(page.items)
            : _mergeUniqueListings(_items, page.items);
        _nextCursor = page.nextCursor;
        _hasMore = page.hasMore && (page.nextCursor ?? '').trim().isNotEmpty;
        _isInitialLoading = false;
        _isLoadingMore = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted || requestId != _requestSerial) return;
      setState(() {
        _isInitialLoading = false;
        _isLoadingMore = false;
        _error = error;
      });
    }
  }

  Future<void> _loadMore() async {
    if (_isInitialLoading || _isLoadingMore || !_hasMore) return;
    await _reload(reset: false);
  }

  Future<void> _openFilters() async {
    final res = await Navigator.of(context).push<_HomeFilters>(
      MaterialPageRoute(
        builder: (_) => _FiltersScreen(
          initialCategory: widget.category,
          initialSubcategory: _subcategory,
          initialPriceFrom: _priceFrom,
          initialPriceTo: _priceTo,
          initialLocation: _location,
          initialPreferFirst: _preferLocationFirst,
          initialRadiusKm: _radiusKm,
          initialAutoBrand: _autoBrand,
          initialAutoModel: _autoModel,
          initialAutoCondition: _autoCondition,
          initialAutoYearFrom: _autoYearFrom,
          initialAutoYearTo: _autoYearTo,
          initialAutoMileageFrom: _autoMileageFrom,
          initialAutoMileageTo: _autoMileageTo,
          initialAutoTransmission: _autoTransmission,
          initialAutoDrive: _autoDrive,
          initialAutoBodyType: _autoBodyType,
          initialAutoFuel: _autoFuel,
          initialAutoColor: _autoColor,
          initialAutoEngineVolumeFrom: _autoEngineVolumeFrom,
          initialAutoEngineVolumeTo: _autoEngineVolumeTo,
          initialAutoOwners: _autoOwners,
          initialAutoCleared: _autoCleared,
          initialOnlyUncrashed: _onlyUncrashed,
          initialOnlyWithPhoto: _onlyWithPhoto,
          lockCategory: true,
        ),
      ),
    );

    if (!mounted || res == null) return;
    setState(() {
      _subcategory = res.subcategory;
      _priceFrom = res.priceFrom;
      _priceTo = res.priceTo;
      _location = res.location;
      _preferLocationFirst = res.preferFirst;
      _radiusKm = res.radiusKm;
      _autoBrand = res.autoBrand;
      _autoModel = res.autoModel;
      _autoCondition = res.autoCondition;
      _autoYearFrom = res.autoYearFrom;
      _autoYearTo = res.autoYearTo;
      _autoMileageFrom = res.autoMileageFrom;
      _autoMileageTo = res.autoMileageTo;
      _autoTransmission = res.autoTransmission;
      _autoDrive = res.autoDrive;
      _autoBodyType = res.autoBodyType;
      _autoFuel = res.autoFuel;
      _autoColor = res.autoColor;
      _autoEngineVolumeFrom = res.autoEngineVolumeFrom;
      _autoEngineVolumeTo = res.autoEngineVolumeTo;
      _autoOwners = res.autoOwners;
      _autoCleared = res.autoCleared;
      _onlyUncrashed = res.onlyUncrashed;
      _onlyWithPhoto = res.onlyWithPhoto;
    });
    unawaited(_reload(reset: true));
  }

  void _selectSubcategory(String value) {
    if (value == _subcategory) return;
    setState(() => _subcategory = value);
    unawaited(_reload(reset: true));
  }

  @override
  Widget build(BuildContext context) {
    performance.screen(context, FeedPage.category);
    final favs = context.read<FavoritesService>();
    final feedAds = context.read<FeedAdsService>();
    final history = context.watch<ListingHistoryService>();
    final reviews = context.read<ReviewsService>();
    final user = context.read<AuthService>().currentUser;
    final hint =
        _location.trim().isEmpty ? 'Поиск по названию' : 'Поиск в $_location';

    return Scaffold(
      backgroundColor: Theme.of(context).brightness == Brightness.light
          ? const Color(0xFFF5F8FC)
          : attaPlainPageBackground(context),
      appBar: AppBar(
        title: Text(widget.category),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: widget.category == 'Недвижимость'
          ? AnimatedSlide(
              duration: Duration(milliseconds: _showMapButton ? 450 : 600),
              curve: Curves.easeInOutCubic,
              offset: _showMapButton ? Offset.zero : const Offset(0, 2),
              child: AnimatedOpacity(
                duration: Duration(milliseconds: _showMapButton ? 450 : 600),
                curve: Curves.easeInOutCubic,
                opacity: _showMapButton ? 1 : 0,
                child: Transform.scale(
                  scale: 0.9,
                  child: FloatingActionButton.extended(
                    heroTag: 'real-estate-map-category',
                    onPressed: _showMapButton ? _openRealEstateMap : null,
                    backgroundColor: const Color(0xFF2E7D32),
                    foregroundColor: Colors.white,
                    extendedPadding: const EdgeInsets.symmetric(horizontal: 16),
                    extendedIconLabelSpacing: 6,
                    extendedTextStyle:
                        Theme.of(context).textTheme.labelMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                    icon: const Icon(Icons.map_outlined, size: 20),
                    label: const Text(
                      'Показать на карте',
                      style:
                          TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              ),
            )
          : null,
      body: NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: Column(
          children: [
            Container(
              color: Theme.of(context).brightness == Brightness.light
                  ? const Color(0xFFF5F8FC)
                  : attaPlainPageBackground(context),
              child: Column(
                children: [
                  if (_subcategories.isNotEmpty)
                    _SubcategoryRow(
                      selected: _subcategory,
                      items: _subcategories,
                      onSelect: _selectSubcategory,
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
                    child: StandardSearchSurface(
                      borderRadius: 16,
                      boxShadows: attaCoolSoftCardShadows(context),
                      surfaceColor:
                          Theme.of(context).brightness == Brightness.light
                              ? Colors.white
                              : attaPlainElementSurface(context),
                      borderSide: attaPlainOutline(context),
                      child: TextField(
                        controller: _searchCtrl,
                        textCapitalization: TextCapitalization.sentences,
                        textAlignVertical: TextAlignVertical.center,
                        onTapOutside: (_) => FocusScope.of(context).unfocus(),
                        decoration: InputDecoration(
                          prefixIcon: const Icon(Icons.search),
                          prefixIconConstraints: const BoxConstraints.tightFor(
                            width: 44,
                            height: 44,
                          ),
                          suffixIcon: IconButton(
                            tooltip: 'Фильтры',
                            onPressed: _openFilters,
                            icon: const Icon(Icons.tune),
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints.tightFor(
                              width: 44,
                              height: 44,
                            ),
                          ),
                          suffixIconConstraints: const BoxConstraints.tightFor(
                            width: 44,
                            height: 44,
                          ),
                          hintText: hint,
                          isDense: true,
                          contentPadding: EdgeInsets.zero,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                        ),
                        onChanged: (v) {
                          _searchAnalytics.queryChanged(v);
                          _searchDebounce?.cancel();
                          _searchDebounce =
                              Timer(const Duration(milliseconds: 400), () {
                            if (!mounted) return;
                            setState(() => _search = v.trim());
                            unawaited(_reload(reset: true));
                          });
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: AttaRefreshIndicator(
                onRefresh: () {
                  performance.event('Категории · обновления');
                  _adRefresh++;
                  return _reload(
                      reset: true,
                      keepFeed: context.read<AdConfig?>()?.compactAds == true);
                },
                edgeOffset: 8,
                child: Builder(
                  builder: (context) {
                    if (_isInitialLoading && _items.isEmpty) {
                      return const SkeletonListingGrid(
                        physics: AlwaysScrollableScrollPhysics(),
                      );
                    }

                    if (_error != null && _items.isEmpty) {
                      return ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        children: const [
                          Padding(
                            padding: EdgeInsets.only(top: 120),
                            child: Center(
                              child: Text(
                                'Не удалось загрузить объявления. Потяните вниз, чтобы повторить.',
                                textAlign: TextAlign.center,
                              ),
                            ),
                          ),
                        ],
                      );
                    }

                    return StreamBuilder<FeedAd?>(
                      stream: feedAds.streamActiveAd(),
                      builder: (context, adSnap) {
                        return _HomeFeedView(
                          key: _feedKey,
                          adContext: (
                            widget.category,
                            _subcategory,
                            _search.isNotEmpty,
                            _adRefresh
                          ),
                          items: _items,
                          ad: adSnap.data,
                          showcaseItems: const <ShowcaseItem>[],
                          vipItems: const <Listing>[],
                          vipHasMore: false,
                          vipInitialIndex: 0,
                          showcaseLoading: false,
                          history: history,
                          reviews: reviews,
                          favs: favs,
                          userId: user?.uid ?? '',
                          isLoadingMore: _isLoadingMore,
                          hasMore: _hasMore,
                          onLoadMore: _loadMore,
                          onLoadMoreVip: () async {},
                        );
                      },
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HomeFeedView extends StatefulWidget {
  final bool adTabActive;
  final (String, String, bool, int)? adContext;
  final List<Listing> items;
  final Widget? desktopCategories;
  final String? desktopHeading;
  final FeedAd? ad;
  final List<ShowcaseItem> showcaseItems;
  final List<Listing> vipItems;
  final bool vipHasMore;
  final int vipInitialIndex;
  final bool showcaseLoading;
  final ListingHistoryService history;
  final ReviewsService reviews;
  final FavoritesService favs;
  final String userId;
  final bool isLoadingMore;
  final bool hasMore;
  final Future<void> Function() onLoadMore;
  final Future<void> Function() onLoadMoreVip;

  const _HomeFeedView({
    super.key,
    required this.items,
    this.desktopCategories,
    this.desktopHeading,
    this.adContext,
    this.adTabActive = true,
    required this.ad,
    required this.showcaseItems,
    required this.vipItems,
    required this.vipHasMore,
    required this.vipInitialIndex,
    required this.showcaseLoading,
    required this.history,
    required this.reviews,
    required this.favs,
    required this.userId,
    required this.isLoadingMore,
    required this.hasMore,
    required this.onLoadMore,
    required this.onLoadMoreVip,
  });

  @override
  State<_HomeFeedView> createState() => _HomeFeedViewState();
}

class _HomeFeedViewState extends State<_HomeFeedView>
    with WidgetsBindingObserver {
  bool get _foreground =>
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;
    if (!_foreground) {
      _localNativeWake?.cancel();
      _localNativeWake = null;
    } else {
      _scheduleNative(contextPolicy);
    }
  }

  final ScrollController _scrollController = ScrollController();
  final GlobalKey _adKey = GlobalKey();
  FeedAd? _displayedAd;
  AdConfig? contextPolicy;
  bool _adVisible = false;
  bool _trackingImpression = false;
  bool _visibilityCheckScheduled = false;
  bool _openingShowcaseItem = false;

  static const _gridDelegate = SliverGridDelegateWithFixedCrossAxisCount(
    crossAxisCount: 2,
    mainAxisSpacing: 8,
    crossAxisSpacing: 8,
    childAspectRatio: 0.72,
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _displayedAd = widget.ad;
    _scrollController.addListener(_scheduleVisibilityCheck);
    _scheduleAdVisibilityCheck();
  }

  @override
  void didUpdateWidget(covariant _HomeFeedView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.ad == null) {
      _displayedAd = null;
      _adVisible = false;
    } else if (oldWidget.ad == null && _displayedAd == null) {
      _displayedAd = widget.ad;
    }
    _scheduleAdVisibilityCheck();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _resetNative();
    _scrollController.removeListener(_scheduleVisibilityCheck);
    _scrollController.dispose();
    super.dispose();
  }

  void _scheduleVisibilityCheck() {
    final threshold = _nextRequestAt;
    if (_scrollController.hasClients &&
        _useCompactAdGrid &&
        _pending == null &&
        _localNativeWake?.isActive != true &&
        ((threshold != null && _scrollController.offset >= threshold) ||
            (threshold == null &&
                (_scrollController.offset - _checkedAt).abs() >= 180))) {
      _nextRequestAt = null;
      _scheduleNative(contextPolicy);
    }
    if (_scrollController.hasClients &&
        _scrollController.position.extentAfter < 900) {
      unawaited(widget.onLoadMore());
    }
    _scheduleAdVisibilityCheck();
  }

  void _scheduleAdVisibilityCheck() {
    if (contextPolicy != null || _visibilityCheckScheduled) return;
    _visibilityCheckScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _visibilityCheckScheduled = false;
      if (mounted) {
        unawaited(_checkAdVisibility());
      }
    });
  }

  void scrollToTop() {
    if (!_scrollController.hasClients) return;
    _scrollController.animateTo(
      0,
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
    );
  }

  Future<void> _checkAdVisibility() async {
    if (!mounted) return;
    if (contextPolicy != null) return;
    final ad = _displayedAd;
    if (ad == null || !ad.isVisibleNow) {
      _adVisible = false;
      return;
    }

    final context = _adKey.currentContext;
    if (context == null) return;
    final renderObject = context.findRenderObject();
    if (renderObject is! RenderBox || !renderObject.hasSize) return;

    final offset = renderObject.localToGlobal(Offset.zero);
    final rect = offset & renderObject.size;
    final screenHeight = MediaQuery.sizeOf(this.context).height;
    final visible = rect.bottom > 0 && rect.top < screenHeight;

    if (visible && !_adVisible) {
      _adVisible = true;
      if (_trackingImpression) return;
      _trackingImpression = true;
      try {
        await this.context.read<FeedAdsService>().recordImpression(ad.id);
      } catch (_) {
      } finally {
        _trackingImpression = false;
      }
      return;
    }

    if (!visible) {
      _adVisible = false;
    }
  }

  Future<void> _openAd(FeedAd ad) async {
    if (!ad.hasLink) return;
    final uri = Uri.tryParse(ad.targetUrl);
    if (uri == null ||
        !uri.hasScheme ||
        !uri.hasAuthority ||
        (uri.scheme != 'http' && uri.scheme != 'https')) {
      return;
    }
    try {
      if (contextPolicy != null &&
          !kIsWeb &&
          [TargetPlatform.android, TargetPlatform.iOS]
              .contains(defaultTargetPlatform)) {
        contextPolicy!.events.add(ad.id, 'clicks');
      } else {
        await context.read<FeedAdsService>().recordClick(ad.id);
      }
    } catch (_) {}
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  void _handleDisplayedAdChanged(FeedAd ad) {
    if (_displayedAd?.id == ad.id && _displayedAd?.imageUrl == ad.imageUrl) {
      return;
    }
    _displayedAd = ad;
    _adVisible = false;
    _scheduleAdVisibilityCheck();
  }

  Future<void> _openShowcaseItem(ShowcaseItem item) async {
    if (_openingShowcaseItem) return;
    final listingId = item.listingId.trim();
    if (listingId.isEmpty) {
      showAppSnack(context, 'Объявление недоступно', isError: true);
      return;
    }
    _openingShowcaseItem = true;
    unawaited(_recordShowcaseClick(
      context.read<ShowcaseService>(),
      item.promotionId,
    ));
    try {
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ListingDetailScreen(listingId: listingId),
        ),
      );
    } finally {
      _openingShowcaseItem = false;
    }
  }

  Future<void> _recordShowcaseClick(
    ShowcaseService showcaseService,
    String promotionId,
  ) async {
    try {
      await showcaseService.recordClick(promotionId);
    } catch (_) {}
  }

  Widget _buildCard(BuildContext context, Listing item) {
    final card = FavoriteListingCard(
      key: ValueKey('home_listing:${item.id}'),
      listing: item,
      favoritesService: widget.favs,
      userId: widget.userId,
      isSeen: widget.history.hasViewed(item.id),
      reviews: widget.reviews,
      whiteSurfaceInLightTheme: true,
      ordinaryCardShadows: attaPlainShadows(context),
      ordinaryCardColor: Colors.white,
      ordinaryCardBorder: attaPlainOutline(context),
      mediaPlaceholderColor: Theme.of(context).brightness == Brightness.light
          ? Colors.white
          : _homeDarkSurface,
      onError: (error) {
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Не удалось изменить избранное: $error')),
        );
      },
      onOpen: () => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ListingDetailScreen(listingId: item.id),
        ),
      ),
    );
    if (Theme.of(context).brightness == Brightness.light ||
        item.hasVipPromotion) {
      return card;
    }
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
        colorScheme: theme.colorScheme.copyWith(
          surface: _homeDarkSurface,
          onSurface: _homeDarkPrimaryText,
          onSurfaceVariant: _homeDarkSecondaryText,
          outline: _homeDarkSecondaryText,
        ),
      ),
      child: card,
    );
  }

  Future<void> _openVipItem(Listing item) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ListingDetailScreen(listingId: item.id),
      ),
    );
  }

  List<Widget> _buildPromoSlivers({
    required bool visibleAd,
    required List<ShowcaseItem> showcaseItems,
  }) {
    final slivers = <Widget>[];

    final categories = widget.desktopCategories;
    if (categories != null) {
      slivers.add(
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final categoryWidth = (constraints.maxWidth * 0.5)
                    .clamp(640.0,
                        constraints.maxWidth.clamp(640.0, double.infinity))
                    .clamp(0, constraints.maxWidth)
                    .toDouble();
                const categoryGap = 12.0;
                final remainingWidth =
                    constraints.maxWidth - categoryWidth - categoryGap;
                final sideBySide = visibleAd && remainingWidth >= 228;
                final categoryBlock = SizedBox(
                  width: categoryWidth,
                  child: categories,
                );
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (sideBySide)
                      Row(
                        children: [
                          categoryBlock,
                          const SizedBox(width: categoryGap),
                          Expanded(
                            child: _buildFeedAd(
                              inset: EdgeInsets.zero,
                              compact: true,
                            ),
                          ),
                        ],
                      )
                    else ...[
                      categoryBlock,
                      if (visibleAd)
                        _buildFeedAd(
                          inset: const EdgeInsets.only(top: 8),
                          compact: true,
                        ),
                    ],
                    if (widget.desktopHeading case final heading?)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          heading,
                          style: Theme.of(context).textTheme.headlineSmall,
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      );
    } else if (visibleAd) {
      slivers.add(
          SliverToBoxAdapter(child: RepaintBoundary(child: _buildFeedAd())));
    }

    if (widget.showcaseLoading) {
      slivers.add(
        const SliverToBoxAdapter(
          child: _ShowcaseSectionSkeleton(),
        ),
      );
    } else if (showcaseItems.isNotEmpty) {
      slivers.add(
        SliverToBoxAdapter(
          child: _ShowcaseSection(
            items: showcaseItems,
            onOpenAll: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => const ShowcaseAllScreen(),
                ),
              );
            },
            onOpenItem: _openShowcaseItem,
          ),
        ),
      );
    }

    return slivers;
  }

  @override
  Widget build(BuildContext context) {
    final policy = context.watch<AdConfig?>();
    contextPolicy = kIsWeb ||
            ![TargetPlatform.android, TargetPlatform.iOS]
                .contains(defaultTargetPlatform)
        ? null
        : policy;
    _scheduleNative(policy);
    final visibleAd = contextPolicy?.carouselUnit != null ||
        widget.ad != null &&
            widget.ad!.isVisibleNow &&
            (policy == null ||
                policy.source(widget.ad!.id) != 'off' ||
                policy.slides.isNotEmpty);
    final sideAd = widget.desktopCategories == null &&
        visibleAd &&
        WebMarketplaceLayout.isWide(context) &&
        MediaQuery.sizeOf(context).width >= 1280;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: _buildFeed(visibleAd: visibleAd && !sideAd)),
        if (sideAd)
          SizedBox(
            width: 224,
            child: ListView(
              primary: false,
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(10, 12, 10, 4),
                  child: Text('Реклама'),
                ),
                _buildFeedAd(),
              ],
            ),
          ),
      ],
    );
  }

  FeedAd? get _houseAd {
    final ad = widget.ad;
    if (ad != null &&
        ad.isVisibleNow &&
        contextPolicy?.source(ad.id) != 'off') {
      return ad;
    }
    return contextPolicy?.slides.firstOrNull;
  }

  Widget _buildFeedAd({
    EdgeInsets inset = const EdgeInsets.fromLTRB(10, 4, 10, 0),
    bool compact = false,
  }) =>
      Padding(
        key: _adKey,
        padding: contextPolicy?.carouselUnit != null &&
                _houseAd == null &&
                contextPolicy?.compactAds != true
            ? EdgeInsets.zero
            : inset,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight:
                compact ? _DesktopCategoryTiles.blockHeight : double.infinity,
          ),
          child: contextPolicy != null
              ? BannerSlot(
                  policy: contextPolicy!,
                  active: widget.adTabActive,
                  refresh: widget.adContext?.$4 ?? 0,
                  key: ValueKey((
                    widget.adContext?.$1,
                    widget.adContext?.$2,
                    widget.adContext?.$3,
                    contextPolicy!.carouselUnit
                  )),
                  ad: _houseAd,
                  open: _openAd,
                  fit: compact ? BoxFit.fill : BoxFit.cover)
              : FeedAdBanner(
                  ad: widget.ad!,
                  imageFit: compact ? BoxFit.fill : BoxFit.cover,
                  onTapAd: (ad) {
                    if (ad.hasLink) unawaited(_openAd(ad));
                  },
                  onDisplayedAdChanged: _handleDisplayedAdChanged,
                ),
        ),
      );

  Widget _buildFeed({required bool visibleAd}) {
    if (widget.items.isEmpty) {
      final showcaseItems = widget.showcaseItems;
      return CustomScrollView(
        controller: _scrollController,
        clipBehavior: Clip.hardEdge,
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        slivers: [
          ..._buildPromoSlivers(
            visibleAd: visibleAd,
            showcaseItems: showcaseItems,
          ),
          const SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Text('Пока нет объявлений'),
            ),
          ),
        ],
      );
    }

    final showcaseItems = widget.showcaseItems;
    final vipItems = widget.vipItems;

    return CustomScrollView(
      controller: _scrollController,
      // Build the platform view about one row before it enters the viewport.
      cacheExtent: _useCompactAdGrid
          ? (MediaQuery.sizeOf(context).width / 1.44 + 80).clamp(300.0, 420.0)
          : null,
      clipBehavior: Clip.hardEdge,
      physics: const AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      ),
      slivers: [
        ..._buildPromoSlivers(
          visibleAd: visibleAd,
          showcaseItems: showcaseItems,
        ),
        ..._buildListingSlivers(vipItems),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 18),
            child: Center(
              child: widget.isLoadingMore
                  ? const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          ),
        ),
      ],
    );
  }

  final _native = <int, NativeTicket>{};
  int _insertions = 0;
  int _lastNativeAttempt = -1;
  DateTime? _localLastNativeRequest;
  Timer? _localNativeWake;
  NativeTicket? _pending;
  Object? _identity;
  int? _refreshSeen;
  int? _replaceAnchor;
  final _gridStart = GlobalKey();
  final _gridMiddle = GlobalKey();
  final _gridTail = GlobalKey();
  AdGridOffset? _adCorrection;
  int _gridRowBoundary(int index, int count) =>
      (index + (index.isOdd ? 1 : 0)).clamp(0, count);
  double _checkedAt = 0;
  double? _nextRequestAt;
  bool _checkingNative = false;
  bool _useCompactAdGrid = false;
  void _resetNative() {
    _pending?.release();
    _pending = null;
    for (final ticket in _native.values) {
      if (ticket.awaitingMount) contextPolicy?.used--;
      ticket.release();
    }
    _native.clear();
    _insertions = 0;
    _lastNativeAttempt = -1;
    _adCorrection = null;
    _localLastNativeRequest = null;
    _localNativeWake?.cancel();
    _localNativeWake = null;
    _nextRequestAt = null;
  }

  void _scheduleNative(AdConfig? policy) {
    final scope = widget.adContext;
    final settings = policy?.config;
    final tuned = policy?.compactAds == true;
    final viewportWidth = MediaQuery.sizeOf(context).width;
    // Match the actual mobile delegate (two cells, 20pt outer + 8pt gap).
    final width = (viewportWidth - 28) / 2;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final slot = scope?.$1 == 'Все' ? 'home' : 'category';
    final unit = contextPolicy?.unit(slot);
    final enabled = scope != null &&
        policy != null &&
        unit != null &&
        !WebMarketplaceLayout.isWide(context) &&
        settings?[scope.$3
                ? 'search'
                : scope.$1 == 'Все'
                    ? 'home'
                    : 'category'] ==
            true &&
        settings?['excluded'] is List &&
        !settings?['excluded'].contains(scope.$1) &&
        !settings?['excluded'].contains(scope.$2) &&
        width >= 150 &&
        width < 300 &&
        MediaQuery.textScalerOf(context).scale(14) <= 14;
    // Keep the grid delegate stable across empty, loading and ready slots.
    _useCompactAdGrid = tuned && enabled;
    final preserve = tuned;
    final identity = (
      preserve ? (scope?.$1, scope?.$2, scope?.$3) : scope,
      unit,
      dark,
      width,
      enabled,
      tuned,
      settings?['interval'],
      settings?['perSession'],
      settings?['perScreen'],
    );
    if (_identity != identity) {
      _resetNative();
      _identity = identity;
      _refreshSeen = scope?.$4;
      _replaceAnchor = null;
    } else if (preserve && enabled) {
      // Never retain a stale anchor after pagination shrinks or a VIP moves.
      for (final i in _native.keys.toList()) {
        if (i < widget.items.length &&
            widget.items[i].primaryActivePromotion == null) {
          continue;
        }
        final stale = _native.remove(i)!;
        if (stale.awaitingMount) policy.used--;
        stale.release();
        _insertions--;
        if (_replaceAnchor == i) _replaceAnchor = null;
        _lastNativeAttempt = _native.keys.lastOrNull ?? -1;
      }
      if (_refreshSeen != scope.$4) {
        _refreshSeen = scope.$4;
        _lastNativeAttempt = _native.keys.lastOrNull ?? -1;
        _replaceAnchor =
            _native.keys.where((i) => !_native[i]!.awaitingMount).firstOrNull;
      }
    }
    if (!enabled ||
        !_foreground ||
        !widget.adTabActive ||
        _checkingNative ||
        _pending != null ||
        settings?['interval'] is! int ||
        settings?['requests'] is! int ||
        settings?['perSession'] is! int ||
        widget.items.length < settings?['interval']) {
      return;
    }
    _checkingNative = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      _checkingNative = false;
      if (!mounted ||
          !_foreground ||
          identity != _identity ||
          !_scrollController.hasClients ||
          ModalRoute.of(context)?.isCurrent == false ||
          !widget.adTabActive) {
        return;
      }
      final size = Size(width, width / 0.72);
      final scroll = _scrollController.position;
      _checkedAt = scroll.pixels;
      final stats =
          AdDiagnostics.enabled ? AdDiagnostics.instance.slot(slot) : null;
      final rowHeight = size.height + 8;
      final grid = _gridStart.currentContext?.findRenderObject();
      if (grid is! RenderSliver || grid.geometry == null) return;
      final cached = _native.keys.toList();
      double? cellTop(int index) {
        final translated =
            index + cached.where((inserted) => inserted < index).length;
        if (!tuned || widget.vipItems.isEmpty) {
          return grid.constraints.precedingScrollExtent +
              6 +
              (translated ~/ 2) * rowHeight;
        }
        final count = widget.items.length + cached.length;
        int boundary(int i) => _gridRowBoundary(
            i + cached.where((slot) => slot < i).length, count);
        final head = boundary(12), tail = boundary(52);
        final start = translated < head
            ? 0
            : translated < tail
                ? head
                : tail;
        final segment = start == 0
            ? grid
            : (start == head ? _gridMiddle : _gridTail)
                .currentContext
                ?.findRenderObject();
        if (segment is! RenderSliver || segment.geometry == null) return null;
        return segment.constraints.precedingScrollExtent +
            (start == 0 ? 6 : 0) +
            ((translated - start) ~/ 2) * rowHeight;
      }

      _nextRequestAt = null;
      void watchAt(double pixels) {
        final next = _nextRequestAt;
        if (pixels > scroll.pixels && (next == null || pixels < next)) {
          _nextRequestAt = pixels;
        }
      }

      // Release a pair well above the viewport, even if neither card was
      // mounted during a fast scroll. Otherwise both SDK staging entries can
      // stay occupied while Flutter (with only two tickets) never trims.
      // Keep mounted cards at their original indices for this feed.
      final pinCards = tuned;
      if (tuned &&
          cached.length >= 2 &&
          (!pinCards ||
              cached.take(2).every((i) => _native[i]!.awaitingMount))) {
        final second = cellTop(cached[1]);
        if (second != null) {
          final evictionAt = second + scroll.viewportDimension + rowHeight;
          if (scroll.pixels >= evictionAt) {
            setState(() {
              for (final index in cached.take(2)) {
                final stale = _native.remove(index);
                if (stale?.awaitingMount == true) policy.used--;
                stale?.release();
              }
              _adCorrection = AdGridOffset(-rowHeight);
            });
            if (NativeTicket.diagnostics) {
              debugPrint('ATTA native $slot: released two offscreen cards');
            }
            return;
          }
          watchAt(evictionAt);
        }
      }
      if (policy.used >= settings!['perSession']) {
        stats?.status =
            'Лимит сессии · ${policy.used} из ${settings['perSession']}';
        return;
      }
      if (nativeCacheAtCapacity(
        retained: cached.length,
        maxRetained: pinCards ? 10 : 4,
        awaitingMount:
            _native.values.where((ticket) => ticket.awaitingMount).length,
      )) {
        stats?.status = 'Буфер занят · ${cached.length} карточки';
        return;
      }

      final lookAhead = scroll.viewportDimension + 5 * rowHeight;
      double visibleBottom() => scroll.pixels + scroll.viewportDimension;
      final spacing = policy.screenLimit;
      final prior = cached.length < spacing
          ? null
          : cellTop(cached[cached.length - spacing]);
      final lastAttemptBeforeRequest = _lastNativeAttempt;
      int? nextPosition() {
        // Iterate only forward through the fixed schedule; skipped positions
        // never cause an immediate retry or reset the pagination counter.
        var after = lastAttemptBeforeRequest;
        while (true) {
          final candidate = adPositions(
            count: widget.items.length,
            protected: (i) {
              if (widget.items[i].primaryActivePromotion != null) return true;
              final top = cellTop(i);
              return prior != null &&
                  top != null &&
                  top - prior < scroll.viewportDimension + size.height;
            },
            inserted: _insertions,
            previous: after,
            interval: settings['interval'],
          ).firstOrNull;
          if (candidate == null) return null;
          final top = cellTop(candidate);
          if (top == null) return null;
          if (canInsertNative(
              top: top,
              bottom: visibleBottom(),
              atStart: scroll.pixels <= scroll.minScrollExtent &&
                  !scroll.isScrollingNotifier.value,
              first: _insertions == 0)) {
            return candidate;
          }
          after = candidate;
        }
      }

      final swap = _replaceAnchor;
      if (swap != null &&
          (cellTop(swap) ?? double.infinity) >= visibleBottom()) {
        _replaceAnchor = null;
        _scheduleNative(policy);
        return;
      }
      final previous = _native[swap];
      final index = swap ?? nextPosition();
      if (index == null) {
        stats?.status = 'Ожидание доступного места или следующей страницы';
        return;
      }
      final position = index + cached.where((i) => i < index).length + 1;
      stats?.status = 'Следующая позиция · $position';
      final top = cellTop(index)!;
      final threshold = top - lookAhead;
      if (threshold > scroll.pixels) {
        watchAt(threshold);
        return;
      }
      final last = _localLastNativeRequest;
      final now = DateTime.now();
      final afterSuccess = _lastNativeAttempt == cached.lastOrNull;
      final pacing = tuned && afterSuccess
          ? const Duration(seconds: 2)
          : Duration(
              milliseconds:
                  (60000 / (settings['requests'] as int).clamp(1, 60)).ceil());
      final wait = last == null ? Duration.zero : pacing - now.difference(last);
      final delay = policy.nativeInFlight ? const Duration(seconds: 2) : wait;
      if (delay > Duration.zero) {
        if (_localNativeWake?.isActive != true) {
          _localNativeWake = Timer(delay, () {
            if (mounted && _identity == identity) _scheduleNative(policy);
          });
        }
        return;
      }
      final budgetWait = policy.nativeWait;
      if (budgetWait > Duration.zero) {
        stats?.status =
            'Общий минутный лимит · пауза до ${budgetWait.inSeconds + 1} с';
        if (_localNativeWake?.isActive != true) {
          _localNativeWake = Timer(budgetWait, () {
            if (mounted && _identity == identity) _scheduleNative(policy);
          });
        }
        return;
      }
      stats?.status = 'Запрос для позиции $position';
      if (swap == null) {
        _lastNativeAttempt = index;
      } else {
        _replaceAnchor = null;
      }
      _localLastNativeRequest = now;
      policy.nativeInFlight = true;
      final ticket = NativeTicket();
      _pending = ticket;
      bool loaded;
      try {
        loaded = await ticket.prepare(policy, size, dark, slot);
      } finally {
        policy.nativeInFlight = false;
      }
      if (!mounted || ticket.released) return;
      _pending = null;
      if (!loaded && swap != null && identical(_native[swap], previous)) {
        stats?.retained++;
        if (stats != null) AdDiagnostics.instance.snapshot();
      }
      if (!loaded ||
          !_foreground ||
          identity != _identity ||
          policy.unit(slot) != unit ||
          !widget.adTabActive ||
          !_scrollController.hasClients ||
          _scrollController.position != scroll ||
          ModalRoute.of(context)?.isCurrent == false ||
          policy.used >= settings['perSession']) {
        ticket.release();
        if (identity == _identity) _scheduleNative(policy);
        return;
      }
      if (swap != null) {
        if (previous == null ||
            !identical(_native[swap], previous) ||
            scroll.isScrollingNotifier.value ||
            scroll.pixels > scroll.minScrollExtent + 1 ||
            swap >= widget.items.length ||
            widget.items[swap].primaryActivePromotion != null) {
          ticket.release();
          _scheduleNative(policy);
          return;
        }
        // A fully prepared replacement takes the same cell in one rebuild.
        stats?.replaced++;
        previous.release();
      }
      // A late response can still use the next nearby safe, offscreen slot.
      final target = swap ?? nextPosition();
      if (target == null ||
          (swap == null &&
              cellTop(target)! - lookAhead > scroll.pixels + 3 * rowHeight)) {
        performance.event('Карточки · опоздали');
        stats?.late++;
        ticket.release();
        if (NativeTicket.diagnostics) {
          debugPrint('ATTA native $slot: loaded; no safe near insertion');
        }
        if (identity == _identity) _scheduleNative(policy);
        return;
      }
      if (NativeTicket.diagnostics) {
        debugPrint(
            'ATTA native $slot: inserted at ${target + cached.length + 1}');
      }
      stats?.inserted++;
      if (swap == null) {
        _lastNativeAttempt = target;
        _insertions++;
      }
      policy.used++;
      ticket.onUnavailable(() {
        if (!mounted || !identical(_native[target], ticket)) return;
        if (ticket.awaitingMount) policy.used--;
        ticket.release();
        setState(() => _native.remove(target));
      });
      performance.event(
          swap == null ? 'Карточки · вставки' : 'Карточки · замены',
          mark: 'карточка');
      setState(() => _native[target] = ticket);
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  List<Widget> _buildLocalAdGrid(List<Listing> vipItems) {
    final slots = _native.keys
        .where((i) => i >= 0 && i < widget.items.length)
        .toList()
      ..sort();
    final displaySlots = <int, NativeTicket>{
      for (var i = 0; i < slots.length; i++) slots[i] + i: _native[slots[i]]!,
    };
    final count = widget.items.length + slots.length;
    int boundary(int original) {
      final inserted = slots.where((i) => i < original).length;
      final translated = original + inserted;
      return _gridRowBoundary(translated, count);
    }

    Widget grid(int start, int end, GlobalKey segment, {bool first = false}) {
      return SliverPadding(
        key: segment,
        padding: EdgeInsets.fromLTRB(10, first ? 6 : 0, 10, 10),
        sliver: SliverGrid(
          gridDelegate: _gridDelegate,
          delegate: SliverChildBuilderDelegate(
            (context, local) {
              final displayIndex = start + local;
              final ticket = displaySlots[displayIndex];
              if (ticket != null) {
                return NativeAdCard(
                  key: ValueKey(ticket.id),
                  ticket: ticket,
                  localTuning: true,
                  onMount: () => _scheduleNative(contextPolicy),
                );
              }
              final ordinary = displayIndex -
                  displaySlots.keys.where((i) => i < displayIndex).length;
              return _buildCard(context, widget.items[ordinary]);
            },
            childCount: end - start,
            findChildIndexCallback: (key) {
              if (key is! ValueKey<String>) return null;
              for (final entry in displaySlots.entries) {
                if (entry.value.id == key.value &&
                    entry.key >= start &&
                    entry.key < end) {
                  return entry.key - start;
                }
              }
              const prefix = 'home_listing:';
              if (!key.value.startsWith(prefix)) return null;
              final id = key.value.substring(prefix.length);
              final i = widget.items.indexWhere((item) => item.id == id);
              if (i < 0) return null;
              final displayIndex = i + slots.where((slot) => slot <= i).length;
              return displayIndex >= start && displayIndex < end
                  ? displayIndex - start
                  : null;
            },
          ),
        ),
      );
    }

    final correction = AdGridScrollCorrection(
      offset: _adCorrection,
    );
    if (vipItems.isEmpty) {
      return [correction, grid(0, count, _gridStart, first: true)];
    }
    final head = boundary(12);
    final second = boundary(52);
    return [
      correction,
      grid(0, head, _gridStart, first: true),
      _buildVipShowcaseSliver(vipItems),
      if (head < second) grid(head, second, _gridMiddle),
      if (widget.items.length >= 52)
        _buildVipShowcaseSliver(vipItems,
            keyPrefix: 'home_vip_showcase_secondary'),
      if (second < count) grid(second, count, _gridTail),
    ];
  }

  List<Widget> _buildListingSlivers(List<Listing> vipItems) {
    if (_useCompactAdGrid) {
      return _buildLocalAdGrid(vipItems);
    }
    final gridDelegate = WebMarketplaceLayout.isWide(context)
        ? SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: WebMarketplaceLayout.homeColumns(context),
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: 0.94,
          )
        : _gridDelegate;
    SliverChildBuilderDelegate cells(int start, int count) {
      final slots =
          _native.keys.where((i) => i >= start && i < start + count).toList();
      return SliverChildBuilderDelegate((context, local) {
        var index = start + local;
        for (final slot in slots) {
          if (index < slot) break;
          if (index == slot) {
            final ticket = _native[slot]!;
            return NativeAdCard(key: ValueKey(ticket.id), ticket: ticket);
          }
          index--;
        }
        return _buildCard(context, widget.items[index]);
      }, childCount: count + slots.length);
    }

    const firstInsertionIndex = 12;
    const ordinaryItemsBeforeSecondShowcase = 40;
    final headCount = widget.items.length < firstInsertionIndex
        ? widget.items.length
        : firstInsertionIndex;
    final remainingAfterHead = widget.items.length - headCount;
    final middleCount = remainingAfterHead < ordinaryItemsBeforeSecondShowcase
        ? remainingAfterHead
        : ordinaryItemsBeforeSecondShowcase;
    final tailCount = remainingAfterHead - middleCount;
    final slivers = <Widget>[
      SliverPadding(
        key: _gridStart,
        padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
        sliver: SliverGrid(
          gridDelegate: gridDelegate,
          delegate: cells(0, headCount),
        ),
      ),
    ];

    if (vipItems.isNotEmpty) {
      slivers.add(_buildVipShowcaseSliver(vipItems));
    }

    if (middleCount > 0) {
      slivers.add(
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
          sliver: SliverGrid(
            gridDelegate: gridDelegate,
            delegate: cells(headCount, middleCount),
          ),
        ),
      );
    }

    if (vipItems.isNotEmpty &&
        middleCount == ordinaryItemsBeforeSecondShowcase) {
      slivers.add(
        _buildVipShowcaseSliver(
          vipItems,
          keyPrefix: 'home_vip_showcase_secondary',
        ),
      );
    }

    if (tailCount > 0) {
      slivers.add(
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
          sliver: SliverGrid(
            gridDelegate: gridDelegate,
            delegate: cells(headCount + middleCount, tailCount),
          ),
        ),
      );
    }

    return slivers;
  }

  Widget _buildVipShowcaseSliver(
    List<Listing> vipItems, {
    String keyPrefix = 'home_vip_showcase',
  }) {
    return SliverToBoxAdapter(
      child: _VipShowcaseSection(
        keyPrefix: keyPrefix,
        items: vipItems,
        hasMore: widget.vipHasMore,
        initialIndex: widget.vipInitialIndex,
        favoritesService: widget.favs,
        userId: widget.userId,
        onOpenAll: () {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => const VipShowcaseScreen(),
            ),
          );
        },
        onOpenItem: _openVipItem,
        onLoadMore: widget.onLoadMoreVip,
        onError: (error) {
          if (!context.mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Не удалось изменить избранное: $error')),
          );
        },
      ),
    );
  }
}

class _ShowcaseSection extends StatefulWidget {
  const _ShowcaseSection({
    required this.items,
    required this.onOpenAll,
    required this.onOpenItem,
  });

  final List<ShowcaseItem> items;
  final VoidCallback onOpenAll;
  final Future<void> Function(ShowcaseItem item) onOpenItem;

  @override
  State<_ShowcaseSection> createState() => _ShowcaseSectionState();
}

class _ShowcaseSectionSkeleton extends StatelessWidget {
  const _ShowcaseSectionSkeleton();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final cardWidth = _homeShowcaseCardWidth(constraints.maxWidth - 24);
        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SkeletonBox(height: 28, width: 160, radius: 8),
              const SizedBox(height: 12),
              SizedBox(
                height: _homeShowcaseCardHeight(cardWidth),
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  physics: const NeverScrollableScrollPhysics(),
                  padding: EdgeInsets.zero,
                  itemCount: 3,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (context, __) => SizedBox(
                    width: cardWidth,
                    child: const SkeletonBox(radius: 16),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ShowcaseSectionState extends State<_ShowcaseSection> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _recordVisibleCards());
  }

  @override
  void didUpdateWidget(covariant _ShowcaseSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.items != widget.items) {
      WidgetsBinding.instance
          .addPostFrameCallback((_) => _recordVisibleCards());
    }
  }

  Future<void> _recordVisibleCards() async {
    final showcaseService = context.read<ShowcaseService>();
    for (final item in widget.items.take(6)) {
      try {
        await showcaseService.recordImpression(item.promotionId);
      } catch (_) {}
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final cardWidth = _homeShowcaseCardWidth(constraints.maxWidth - 24);
        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Витрина ATTA',
                      style:
                          TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                    ),
                  ),
                  TextButton(
                    onPressed: widget.onOpenAll,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(0, 32),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text('Смотреть все'),
                  ),
                ],
              ),
              const SizedBox(height: 1),
              SizedBox(
                height: _homeShowcaseCardHeight(cardWidth),
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: EdgeInsets.zero,
                  itemCount: widget.items.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (context, index) {
                    final item = widget.items[index];
                    return _ShowcaseCard(
                      key: ValueKey('home_showcase_card:$index'),
                      width: cardWidth,
                      item: item,
                      onTap: () => widget.onOpenItem(item),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ShowcaseCard extends StatelessWidget {
  const _ShowcaseCard({
    super.key,
    required this.width,
    required this.item,
    required this.onTap,
  });

  final double width;
  final ShowcaseItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final photo = item.firstPhotoUrl?.trim() ?? '';
    return SizedBox(
      width: width,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          boxShadow: attaPlainShadows(context),
        ),
        child: Material(
          color: attaPlainElementSurface(context),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: attaPlainOutline(context),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: Ink(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: MediaPreviewBox(
                      imageUrl: photo,
                      categoryHint: 'listings',
                      borderRadius: 0,
                      listingLoadingPlaceholder: true,
                    ),
                  ),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.black.withValues(alpha: 0.06),
                          Colors.black.withValues(alpha: 0.00),
                          Colors.black.withValues(alpha: 0.62),
                        ],
                      ),
                    ),
                  ),
                  Positioned(
                    left: 10,
                    right: 10,
                    bottom: 8,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          item.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            height: 1.1,
                            shadows: [
                              Shadow(
                                blurRadius: 10,
                                color: Color(0x66000000),
                                offset: Offset(0, 2),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${formatPrice(item.price)} ₽',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w900,
                            shadows: [
                              Shadow(
                                blurRadius: 10,
                                color: Color(0x66000000),
                                offset: Offset(0, 2),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _VipShowcaseSection extends StatefulWidget {
  const _VipShowcaseSection({
    required this.keyPrefix,
    required this.items,
    required this.hasMore,
    required this.initialIndex,
    required this.favoritesService,
    required this.userId,
    required this.onOpenAll,
    required this.onOpenItem,
    required this.onLoadMore,
    this.onError,
  });

  final String keyPrefix;
  final List<Listing> items;
  final bool hasMore;
  final int initialIndex;
  final FavoritesService favoritesService;
  final String userId;
  final VoidCallback onOpenAll;
  final ValueChanged<Listing> onOpenItem;
  final Future<void> Function() onLoadMore;
  final ValueChanged<Object>? onError;

  @override
  State<_VipShowcaseSection> createState() => _VipShowcaseSectionState();
}

class _VipShowcaseSectionState extends State<_VipShowcaseSection> {
  final ScrollController _scrollController = ScrollController();

  static const double _loadMoreExtentAfter = 900;

  bool get _isPrimary => widget.keyPrefix == 'home_vip_showcase';

  String _key(String primary, String secondarySuffix) =>
      _isPrimary ? primary : '${widget.keyPrefix}_$secondarySuffix';

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_handleScroll);
  }

  @override
  void didUpdateWidget(covariant _VipShowcaseSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldFirstId =
        oldWidget.items.isEmpty ? null : oldWidget.items.first.id;
    final nextFirstId = widget.items.isEmpty ? null : widget.items.first.id;
    if (oldWidget.initialIndex != widget.initialIndex ||
        oldFirstId != nextFirstId) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_scrollController.hasClients) return;
        _scrollController.jumpTo(0);
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _handleScroll());
  }

  @override
  void dispose() {
    _scrollController.removeListener(_handleScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _handleScroll() {
    if (!widget.hasMore || !_scrollController.hasClients) return;
    if (_scrollController.position.extentAfter < _loadMoreExtentAfter) {
      unawaited(widget.onLoadMore());
    }
  }

  int get _startIndex {
    final length = widget.items.length;
    if (length <= 1) return 0;
    return widget.initialIndex.clamp(0, length - 1);
  }

  List<Listing> get _visibleItems {
    final items = widget.items;
    if (items.length <= 1) return items;
    final startIndex = _startIndex;
    return <Listing>[
      ...items.skip(startIndex),
      ...items.take(startIndex),
    ];
  }

  @override
  Widget build(BuildContext context) {
    const vipBlue = Color(0xFF2563D9);
    const vipBlueDark = Color(0xFF163A8A);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final showcaseGradient = isDark
        ? const <Color>[Color(0xFF2B2F36), Color(0xFF1F2228)]
        : const <Color>[Color(0xFFF8FBFF), Color(0xFFEFF6FF)];
    final showcaseBorder =
        isDark ? const Color(0xFF536B97) : const Color(0xFF8BB8FF);
    final headerColor = isDark ? const Color(0xFFE8EDF7) : vipBlueDark;
    final controlSurface = isDark ? const Color(0xFF353A43) : Colors.white;
    return Padding(
      key: ValueKey(_key('home_vip_showcase_section', 'section')),
      padding: const EdgeInsets.fromLTRB(10, 2, 10, 10),
      child: DecoratedBox(
        key: ValueKey(_key('home_vip_showcase_surface', 'surface')),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: showcaseGradient,
          ),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: showcaseBorder,
            width: 1.2,
          ),
          boxShadow: isDark
              ? const [
                  BoxShadow(
                    color: Color(0x38000000),
                    blurRadius: 18,
                    offset: Offset(0, 6),
                  ),
                ]
              : const [
                  BoxShadow(
                    color: Color(0x1F2563D9),
                    blurRadius: 16,
                    offset: Offset(0, 6),
                  ),
                ],
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 11, 12, 12),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final cardWidth =
                  _homeVipCardWidth(constraints.maxWidth).toDouble();
              final visibleItems = _visibleItems;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Row(
                          children: [
                            VipCrownTile(
                              key: ValueKey(_key(
                                'home_vip_showcase_icon_surface',
                                'icon_surface',
                              )),
                              size: 30,
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                'Витрина VIP',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: headerColor,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w900,
                                  height: 1,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: vipAccentColor(context),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: const Text(
                                'VIP',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 9,
                                  fontWeight: FontWeight.w900,
                                  height: 1,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      TextButton(
                        key: ValueKey(_key(
                          'home_vip_showcase_all_button',
                          'all_button',
                        )),
                        onPressed: widget.onOpenAll,
                        style: TextButton.styleFrom(
                          foregroundColor: headerColor,
                          backgroundColor: isDark
                              ? controlSurface
                              : Colors.white.withValues(alpha: 0.82),
                          padding: const EdgeInsets.symmetric(horizontal: 11),
                          minimumSize: const Size(0, 34),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          textStyle: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(999),
                            side: BorderSide(
                              color: vipBlue.withValues(alpha: 0.26),
                            ),
                          ),
                        ),
                        child: const Text('Смотреть все'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: _homeVipCardHeight(cardWidth),
                    child: ListView.builder(
                      controller: _scrollController,
                      scrollDirection: Axis.horizontal,
                      padding: EdgeInsets.zero,
                      itemCount: visibleItems.length,
                      itemBuilder: (context, index) {
                        final item = visibleItems[index];
                        return Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: _VipPreviewCard(
                            key: ValueKey(
                              _isPrimary
                                  ? 'home_vip_card:$index'
                                  : '${widget.keyPrefix}_card:$index',
                            ),
                            width: cardWidth,
                            listing: item,
                            favoritesService: widget.favoritesService,
                            userId: widget.userId,
                            onTap: () => widget.onOpenItem(item),
                            onError: widget.onError,
                          ),
                        );
                      },
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _VipPreviewCard extends StatelessWidget {
  const _VipPreviewCard({
    super.key,
    required this.width,
    required this.listing,
    required this.favoritesService,
    required this.userId,
    required this.onTap,
    this.onError,
  });

  final double width;
  final Listing listing;
  final FavoritesService favoritesService;
  final String userId;
  final VoidCallback onTap;
  final ValueChanged<Object>? onError;

  @override
  Widget build(BuildContext context) {
    final photo = listing.firstPhotoUrl ?? '';
    final cityShort = listing.cityShort.trim();
    final scheme = Theme.of(context).colorScheme;
    const vipBlue = Color(0xFF2563D9);
    final compactTextScaler =
        MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.05);

    return SizedBox(
      width: width,
      child: Material(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(14),
        elevation: 2,
        shadowColor: vipBlue.withValues(alpha: 0.16),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Ink(
            decoration: BoxDecoration(
              color: scheme.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: vipBlue.withValues(alpha: 0.18),
              ),
            ),
            child: MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: compactTextScaler,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Stack(
                      children: [
                        ClipRRect(
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(14),
                          ),
                          child: SizedBox.expand(
                            child: MediaPreviewBox(
                              imageUrl: photo,
                              categoryHint: 'listings',
                              borderRadius: 0,
                              listingLoadingPlaceholder: true,
                            ),
                          ),
                        ),
                        Positioned(
                          left: 6,
                          top: 6,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: vipAccentColor(context),
                              borderRadius: BorderRadius.circular(999),
                              boxShadow: [
                                BoxShadow(
                                  color: vipAccentColor(context)
                                      .withValues(alpha: 0.22),
                                  blurRadius: 8,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                            child: const Text(
                              'VIP',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 9,
                                fontWeight: FontWeight.w900,
                                height: 1,
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          right: 0,
                          top: 0,
                          child: FavoriteToggleButton(
                            favoritesService: favoritesService,
                            userId: userId,
                            listingId: listing.id,
                            activeColor: Colors.red,
                            onError: onError,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(7, 5, 7, 7),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          listing.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            height: 1.05,
                          ),
                        ),
                        const SizedBox(height: 3),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: ListingPriceRow(
                            listing: listing,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w900,
                              color: vipBlue,
                              height: 1.05,
                            ),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          cityShort.isEmpty ? 'Город не указан' : cityShort,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            color: scheme.outline,
                            height: 1.05,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

double _homeShowcaseCardWidth(double availableWidth) {
  final visibleCards = availableWidth < 340 ? 3.08 : 2.89;
  final width = (availableWidth - 16) / visibleCards;
  return width.clamp(98.0, 128.0).toDouble();
}

double _homeShowcaseCardHeight(double width) {
  return (width * 0.92).clamp(100.0, 116.0).toDouble();
}

double _homeVipCardWidth(double availableWidth) {
  final visibleCards = availableWidth < 340 ? 2.58 : 2.92;
  final width = (availableWidth - 16) / visibleCards;
  return width.clamp(106.0, 132.0).toDouble();
}

double _homeVipCardHeight(double width) {
  return (width * 1.28).clamp(138.0, 160.0).toDouble();
}

class _CategoryRow extends StatelessWidget {
  final String selected;
  final ValueChanged<String> onSelect;

  const _CategoryRow({required this.selected, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: kCategoryStripHeight,
      child: ListView.separated(
        clipBehavior: Clip.hardEdge,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        scrollDirection: Axis.horizontal,
        itemCount: kCategories.length,
        separatorBuilder: (_, __) => const SizedBox(width: 6),
        itemBuilder: (_, i) {
          final c = kCategories[i];
          final isSel = c == selected;
          return CategoryChipSurface(
            selected: isSel,
            boxShadows: attaCoolSoftCardShadows(context),
            borderSide: attaPlainOutline(context),
            child: ChoiceChip(
              label: CategoryChipLabel(
                category: c,
                selected: isSel,
                selectedForegroundColor: Colors.white,
                unselectedForegroundColor:
                    Theme.of(context).brightness == Brightness.dark
                        ? _homeDarkPrimaryText
                        : null,
              ),
              selected: isSel,
              selectedColor: Colors.blue,
              backgroundColor: Theme.of(context).brightness == Brightness.dark
                  ? _homeDarkSurface
                  : Colors.white,
              checkmarkColor: Colors.white,
              labelStyle: TextStyle(
                color: isSel ? Colors.white : null,
                fontWeight: isSel ? FontWeight.w600 : FontWeight.w400,
              ),
              onSelected: (_) => onSelect(c),
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              visualDensity: VisualDensity.compact,
              side: BorderSide.none,
              elevation: 0,
              pressElevation: 1,
            ),
          );
        },
      ),
    );
  }
}

class _SubcategoryRow extends StatelessWidget {
  final String selected;
  final List<String> items;
  final ValueChanged<String> onSelect;

  const _SubcategoryRow({
    required this.selected,
    required this.items,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final options = <String>['Все', ...items];
    return SizedBox(
      height: kCategoryStripHeight,
      child: ListView.separated(
        clipBehavior: Clip.none,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        scrollDirection: Axis.horizontal,
        itemCount: options.length,
        separatorBuilder: (_, __) => const SizedBox(width: 6),
        itemBuilder: (_, i) {
          final value = options[i];
          final isSel = value == selected;
          return CategoryChipSurface(
            selected: isSel,
            boxShadows: attaCoolSoftCardShadows(context),
            borderSide: attaPlainOutline(context),
            child: ChoiceChip(
              label: Text(value),
              selected: isSel,
              selectedColor: Colors.blue,
              backgroundColor: Theme.of(context).brightness == Brightness.dark
                  ? _homeDarkSurface
                  : Colors.white,
              checkmarkColor: Colors.white,
              labelStyle: TextStyle(
                color: isSel
                    ? Colors.white
                    : Theme.of(context).brightness == Brightness.dark
                        ? _homeDarkPrimaryText
                        : null,
                fontWeight: isSel ? FontWeight.w600 : FontWeight.w400,
              ),
              onSelected: (_) => onSelect(value),
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              visualDensity: VisualDensity.compact,
              side: BorderSide.none,
              elevation: 0,
              pressElevation: 1,
            ),
          );
        },
      ),
    );
  }
}

class _HomeBrandTitle extends StatelessWidget {
  const _HomeBrandTitle();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 82,
      height: 34,
      child: Image.asset(
        'assets/branding/atta_logo.png',
        fit: BoxFit.contain,
        alignment: Alignment.centerLeft,
        semanticLabel: 'ATTA',
        errorBuilder: (context, error, stackTrace) {
          final color =
              Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.92);

          return Text(
            'Atta',
            maxLines: 1,
            overflow: TextOverflow.visible,
            style: TextStyle(
              color: color,
              fontSize: 30,
              height: 1,
              fontStyle: FontStyle.italic,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.6,
              fontFamily: 'serif',
            ),
          );
        },
      ),
    );
  }
}

class _WebInstallAction extends StatelessWidget {
  const _WebInstallAction({
    required this.onInstall,
    required this.onClose,
  });

  final VoidCallback onInstall;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 34,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          Flexible(
            child: FilledButton(
              onPressed: onInstall,
              style: FilledButton.styleFrom(
                backgroundColor: Colors.blue,
                foregroundColor: Colors.white,
                minimumSize: const Size(0, 32),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: VisualDensity.compact,
              ),
              child: const FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  'Скачать приложение',
                  maxLines: 1,
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ),
          SizedBox(
            width: 28,
            height: 32,
            child: IconButton(
              tooltip: 'Закрыть',
              onPressed: onClose,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(),
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.close, size: 18),
            ),
          ),
        ],
      ),
    );
  }
}

// =====================
// Filters (Avito-like)
// =====================

class _HomeFilters {
  final String category;
  final String subcategory;
  final int? priceFrom;
  final int? priceTo;
  final String location; // Город/регион для поиска
  final bool preferFirst; // Сначала показывать выбранную локацию
  final int? radiusKm;
  final String autoBrand;
  final String autoModel;
  final String autoCondition;
  final int? autoYearFrom;
  final int? autoYearTo;
  final int? autoMileageFrom;
  final int? autoMileageTo;
  final String autoTransmission;
  final String autoDrive;
  final String autoBodyType;
  final String autoFuel;
  final String autoColor;
  final double? autoEngineVolumeFrom;
  final double? autoEngineVolumeTo;
  final int? autoOwners;
  final bool? autoCleared;
  final bool onlyUncrashed;
  final bool onlyWithPhoto;

  const _HomeFilters({
    required this.category,
    required this.subcategory,
    required this.priceFrom,
    required this.priceTo,
    required this.location,
    required this.preferFirst,
    required this.radiusKm,
    required this.autoBrand,
    required this.autoModel,
    required this.autoCondition,
    required this.autoYearFrom,
    required this.autoYearTo,
    required this.autoMileageFrom,
    required this.autoMileageTo,
    required this.autoTransmission,
    required this.autoDrive,
    required this.autoBodyType,
    required this.autoFuel,
    required this.autoColor,
    required this.autoEngineVolumeFrom,
    required this.autoEngineVolumeTo,
    required this.autoOwners,
    required this.autoCleared,
    required this.onlyUncrashed,
    required this.onlyWithPhoto,
  });

  factory _HomeFilters.forSearch(String category) => _HomeFilters(
        category: category,
        subcategory: 'Все',
        priceFrom: null,
        priceTo: null,
        location: '',
        preferFirst: false,
        radiusKm: null,
        autoBrand: '',
        autoModel: '',
        autoCondition: '',
        autoYearFrom: null,
        autoYearTo: null,
        autoMileageFrom: null,
        autoMileageTo: null,
        autoTransmission: '',
        autoDrive: '',
        autoBodyType: '',
        autoFuel: '',
        autoColor: '',
        autoEngineVolumeFrom: null,
        autoEngineVolumeTo: null,
        autoOwners: null,
        autoCleared: null,
        onlyUncrashed: false,
        onlyWithPhoto: false,
      );
}

class _FilteredListingsScreen extends StatefulWidget {
  final String search;
  final _HomeFilters filters;

  const _FilteredListingsScreen({
    required this.search,
    required this.filters,
  });

  @override
  State<_FilteredListingsScreen> createState() =>
      _FilteredListingsScreenState();
}

class _FilteredListingsScreenState extends State<_FilteredListingsScreen> {
  static const int _pageSize = 15;
  late final SearchAttemptAnalytics _searchAnalytics = SearchAttemptAnalytics(
      context.read<ListingsService>().recordSearchAttempt);
  final GlobalKey<_HomeFeedViewState> _feedKey =
      GlobalKey<_HomeFeedViewState>();
  List<Listing> _items = const <Listing>[];
  bool _isInitialLoading = true;
  bool _isLoadingMore = false;
  bool _hasMore = true;
  String? _nextCursor;
  Object? _error;
  int _requestSerial = 0;
  bool _showMapButton = true;
  final MapButtonScrollGate _mapButtonScrollGate = MapButtonScrollGate();

  bool _onScroll(ScrollNotification notification) {
    if (filters.category != 'Недвижимость') return false;
    if (notification is! ScrollUpdateNotification) return false;
    final show = _mapButtonScrollGate.update(
      notification.scrollDelta ?? 0,
      pixels: notification.metrics.pixels,
    );
    if (show != null && show != _showMapButton) {
      setState(() => _showMapButton = show);
    }
    return false;
  }

  void _openRealEstateMap() {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => RealEstateMapScreen(
        filters: _feedFilters,
        subcategories: kSubcategories['Недвижимость'] ?? const [],
      ),
    ));
  }

  String get search => widget.search;
  _HomeFilters get filters => widget.filters;

  ListingFeedFilters get _feedFilters => ListingFeedFilters(
        category: filters.category,
        search: search,
        subcategory: filters.subcategory,
        priceFrom: filters.priceFrom,
        priceTo: filters.priceTo,
        location: filters.location,
        preferLocationFirst: filters.preferFirst,
        radiusKm: filters.radiusKm,
        autoBrand: filters.autoBrand,
        autoModel: filters.autoModel,
        autoCondition: filters.autoCondition,
        autoYearFrom: filters.autoYearFrom,
        autoYearTo: filters.autoYearTo,
        autoMileageFrom: filters.autoMileageFrom,
        autoMileageTo: filters.autoMileageTo,
        autoTransmission: filters.autoTransmission,
        autoDrive: filters.autoDrive,
        autoBodyType: filters.autoBodyType,
        autoFuel: filters.autoFuel,
        autoColor: filters.autoColor,
        autoEngineVolumeFrom: filters.autoEngineVolumeFrom,
        autoEngineVolumeTo: filters.autoEngineVolumeTo,
        autoOwners: filters.autoOwners,
        autoCleared: filters.autoCleared,
        onlyUncrashed: filters.onlyUncrashed,
        onlyWithPhoto: filters.onlyWithPhoto,
      );

  String get _summaryText {
    final parts = <String>[];

    if (filters.category.trim().isNotEmpty && filters.category != 'Все') {
      parts.add(filters.category);
    }
    if (filters.subcategory.trim().isNotEmpty && filters.subcategory != 'Все') {
      parts.add(filters.subcategory);
    }
    if (filters.autoBrand.trim().isNotEmpty) {
      parts.add(filters.autoBrand);
    }
    if (filters.autoModel.trim().isNotEmpty) {
      parts.add(filters.autoModel);
    }
    if (filters.autoCondition.trim().isNotEmpty) {
      parts.add(filters.autoCondition);
    }
    if (filters.priceFrom != null || filters.priceTo != null) {
      parts.add(
        '${filters.priceFrom == null ? '' : 'от ${filters.priceFrom} ₽'}'
                ' ${filters.priceTo == null ? '' : 'до ${filters.priceTo} ₽'}'
            .trim(),
      );
    }
    if (filters.autoYearFrom != null || filters.autoYearTo != null) {
      parts.add(
        '${filters.autoYearFrom == null ? '' : 'от ${filters.autoYearFrom} г.'}'
                ' ${filters.autoYearTo == null ? '' : 'до ${filters.autoYearTo} г.'}'
            .trim(),
      );
    }
    if (filters.autoMileageFrom != null) {
      parts.add('от ${filters.autoMileageFrom} км');
    }
    if (filters.autoMileageTo != null) {
      parts.add('до ${filters.autoMileageTo} км');
    }
    if (filters.autoTransmission.trim().isNotEmpty) {
      parts.add(filters.autoTransmission);
    }
    if (filters.autoDrive.trim().isNotEmpty) {
      parts.add(filters.autoDrive);
    }
    if (filters.onlyWithPhoto) {
      parts.add('с фото');
    }
    if (filters.onlyUncrashed) {
      parts.add('не битые');
    }
    if (filters.location.trim().isNotEmpty) {
      parts.add(filters.location);
    }
    if (search.trim().isNotEmpty) {
      parts.add('поиск: $search');
    }

    if (parts.isEmpty) {
      return 'Все объявления';
    }

    return parts.join(' • ');
  }

  @override
  void initState() {
    super.initState();
    _searchAnalytics.queryChanged(widget.search);
    unawaited(_reload(reset: true));
  }

  @override
  void dispose() {
    _searchAnalytics.dispose();
    super.dispose();
  }

  List<Listing> _mergeUniqueListings(
    List<Listing> current,
    List<Listing> incoming,
  ) {
    final seenIds = current.map((item) => item.id).toSet();
    final merged = List<Listing>.from(current);
    for (final item in incoming) {
      if (seenIds.add(item.id)) {
        merged.add(item);
      }
    }
    return merged;
  }

  Future<void> _reload({required bool reset}) async {
    final listings = context.read<ListingsService>();
    final requestId = ++_requestSerial;
    setState(() {
      if (reset) {
        _isInitialLoading = true;
        _isLoadingMore = false;
        _hasMore = true;
        _nextCursor = null;
        _error = null;
        _items = const <Listing>[];
      } else {
        _isLoadingMore = true;
      }
    });

    try {
      final page = await listings.getListingsPage(
        category: filters.category,
        search: search,
        filters: _feedFilters,
        limit: _pageSize,
        cursor: reset ? null : _nextCursor,
      );
      if (!mounted || requestId != _requestSerial) return;
      if (reset) {
        _searchAnalytics.resultReceived(
          query: search,
          resultCount: page.items.length,
          hasRestrictiveFilters: _hasRestrictiveSearchFilters(_feedFilters),
        );
      }
      setState(() {
        _items = reset
            ? List<Listing>.from(page.items)
            : _mergeUniqueListings(_items, page.items);
        _nextCursor = page.nextCursor;
        _hasMore = page.hasMore && (page.nextCursor ?? '').trim().isNotEmpty;
        _isInitialLoading = false;
        _isLoadingMore = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted || requestId != _requestSerial) return;
      setState(() {
        _isInitialLoading = false;
        _isLoadingMore = false;
        _error = error;
      });
    }
  }

  Future<void> _loadMore() async {
    if (_isInitialLoading || _isLoadingMore || !_hasMore) return;
    await _reload(reset: false);
  }

  @override
  Widget build(BuildContext context) {
    performance.screen(context, FeedPage.search);
    final favs = context.read<FavoritesService>();
    final feedAds = context.read<FeedAdsService>();
    final history = context.watch<ListingHistoryService>();
    final reviews = context.read<ReviewsService>();
    final savedSearches = context.read<SavedSearchService>();
    final user = context.read<AuthService>().currentUser;
    final queryKey = savedSearches.buildQueryKey(
      search: search,
      filters: _feedFilters,
    );
    final canSaveSearch = savedSearches.canSaveSearch(
      search: search,
      filters: _feedFilters,
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Результаты поиска'),
        actions: [
          StreamBuilder<List<SavedSearch>>(
            stream: user == null
                ? const Stream<List<SavedSearch>>.empty()
                : savedSearches.streamSavedSearches(user.uid),
            builder: (context, snap) {
              final items = snap.data ?? const <SavedSearch>[];
              final isSaved = items.any((item) => item.queryKey == queryKey);

              return IconButton(
                tooltip:
                    isSaved ? 'Убрать из избранных поисков' : 'Сохранить поиск',
                onPressed: !canSaveSearch
                    ? null
                    : () async {
                        if (user == null) {
                          await promptGuestAuth(context);
                          return;
                        }
                        if (isSaved) {
                          await savedSearches.deleteSavedSearch(
                            userId: user.uid,
                            queryKey: queryKey,
                          );
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Поиск убран из избранного'),
                            ),
                          );
                          return;
                        }

                        try {
                          await savedSearches.saveSearch(
                            userId: user.uid,
                            search: search,
                            filters: _feedFilters,
                          );
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Поиск сохранен, уведомления включены',
                              ),
                            ),
                          );
                        } catch (e) {
                          if (!context.mounted) return;
                          final message = savedSearches.isMissingTableError(e)
                              ? SavedSearchService.missingTableMessage
                              : 'Не удалось сохранить поиск: $e';
                          showAppSnack(context, message, isError: true);
                        }
                      },
                icon: Icon(
                  isSaved ? Icons.favorite : Icons.favorite_border,
                  color: isSaved ? Colors.red : null,
                ),
              );
            },
          ),
        ],
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: filters.category == 'Недвижимость'
          ? AnimatedSlide(
              duration: Duration(milliseconds: _showMapButton ? 450 : 600),
              curve: Curves.easeInOutCubic,
              offset: _showMapButton ? Offset.zero : const Offset(0, 2),
              child: AnimatedOpacity(
                duration: Duration(milliseconds: _showMapButton ? 450 : 600),
                curve: Curves.easeInOutCubic,
                opacity: _showMapButton ? 1 : 0,
                child: Transform.scale(
                  scale: 0.9,
                  child: FloatingActionButton.extended(
                    heroTag: 'real-estate-map-search',
                    onPressed: _showMapButton ? _openRealEstateMap : null,
                    backgroundColor: const Color(0xFF2E7D32),
                    foregroundColor: Colors.white,
                    extendedPadding: const EdgeInsets.symmetric(horizontal: 16),
                    extendedIconLabelSpacing: 6,
                    extendedTextStyle:
                        Theme.of(context).textTheme.labelMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                    icon: const Icon(Icons.map_outlined, size: 20),
                    label: const Text(
                      'Показать на карте',
                      style:
                          TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              ),
            )
          : null,
      body: NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  _summaryText,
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
              child: AttaRefreshIndicator(
                onRefresh: () {
                  performance.event('Поиск · обновления');
                  return _reload(reset: true);
                },
                child: Builder(
                  builder: (context) {
                    if (_isInitialLoading && _items.isEmpty) {
                      return const SkeletonListingGrid(
                        physics: AlwaysScrollableScrollPhysics(),
                      );
                    }

                    if (_error != null && _items.isEmpty) {
                      return ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        children: const [
                          Padding(
                            padding: EdgeInsets.only(top: 120),
                            child: Center(
                              child: Text(
                                'Не удалось загрузить объявления. Потяните вниз, чтобы повторить.',
                                textAlign: TextAlign.center,
                              ),
                            ),
                          ),
                        ],
                      );
                    }

                    if (_items.isEmpty) {
                      return ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        children: const [
                          Padding(
                            padding: EdgeInsets.only(top: 120),
                            child: Center(child: Text('Ничего не найдено')),
                          ),
                        ],
                      );
                    }

                    return StreamBuilder<FeedAd?>(
                      stream: feedAds.streamActiveAd(),
                      builder: (context, adSnap) {
                        return _HomeFeedView(
                          key: _feedKey,
                          items: _items,
                          ad: adSnap.data,
                          showcaseItems: const <ShowcaseItem>[],
                          vipItems: const <Listing>[],
                          vipHasMore: false,
                          vipInitialIndex: 0,
                          showcaseLoading: false,
                          history: history,
                          reviews: reviews,
                          favs: favs,
                          userId: user?.uid ?? '',
                          isLoadingMore: _isLoadingMore,
                          hasMore: _hasMore,
                          onLoadMore: _loadMore,
                          onLoadMoreVip: () async {},
                        );
                      },
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FiltersScreen extends StatefulWidget {
  final String initialCategory;
  final String initialSubcategory;
  final int? initialPriceFrom;
  final int? initialPriceTo;
  final String initialLocation;
  final bool initialPreferFirst;
  final int? initialRadiusKm;
  final String initialAutoBrand;
  final String initialAutoModel;
  final String initialAutoCondition;
  final int? initialAutoYearFrom;
  final int? initialAutoYearTo;
  final int? initialAutoMileageFrom;
  final int? initialAutoMileageTo;
  final String initialAutoTransmission;
  final String initialAutoDrive;
  final String initialAutoBodyType;
  final String initialAutoFuel;
  final String initialAutoColor;
  final double? initialAutoEngineVolumeFrom;
  final double? initialAutoEngineVolumeTo;
  final int? initialAutoOwners;
  final bool? initialAutoCleared;
  final bool initialOnlyUncrashed;
  final bool initialOnlyWithPhoto;
  final bool lockCategory;

  const _FiltersScreen({
    required this.initialCategory,
    required this.initialSubcategory,
    required this.initialPriceFrom,
    required this.initialPriceTo,
    required this.initialLocation,
    required this.initialPreferFirst,
    required this.initialRadiusKm,
    required this.initialAutoBrand,
    required this.initialAutoModel,
    required this.initialAutoCondition,
    required this.initialAutoYearFrom,
    required this.initialAutoYearTo,
    required this.initialAutoMileageFrom,
    required this.initialAutoMileageTo,
    required this.initialAutoTransmission,
    required this.initialAutoDrive,
    required this.initialAutoBodyType,
    required this.initialAutoFuel,
    required this.initialAutoColor,
    required this.initialAutoEngineVolumeFrom,
    required this.initialAutoEngineVolumeTo,
    required this.initialAutoOwners,
    required this.initialAutoCleared,
    required this.initialOnlyUncrashed,
    required this.initialOnlyWithPhoto,
    this.lockCategory = false,
  });

  @override
  State<_FiltersScreen> createState() => _FiltersScreenState();
}

const double _filterCardRadius = 16;

class _HomeFilterSurface extends StatelessWidget {
  const _HomeFilterSurface({
    required this.child,
  });

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(_filterCardRadius),
        boxShadow: attaCoolSoftCardShadows(context),
      ),
      child: Material(
        color: theme.brightness == Brightness.light
            ? Colors.white
            : theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(_filterCardRadius),
        clipBehavior: Clip.antiAlias,
        child: child,
      ),
    );
  }
}

class _FiltersScreenState extends State<_FiltersScreen> {
  late String _category = widget.initialCategory;
  late String _subcategory = widget.initialSubcategory;
  late int? _priceFrom = widget.initialPriceFrom;
  late int? _priceTo = widget.initialPriceTo;
  late String _location = widget.initialLocation;
  late bool _preferFirst = widget.initialPreferFirst;
  late int? _radiusKm = widget.initialRadiusKm;
  late String _autoBrand = widget.initialAutoBrand;
  late String _autoModel = widget.initialAutoModel;
  late String _autoCondition = widget.initialAutoCondition;
  late int? _autoYearFrom = widget.initialAutoYearFrom;
  late int? _autoYearTo = widget.initialAutoYearTo;
  late int? _autoMileageFrom = widget.initialAutoMileageFrom;
  late int? _autoMileageTo = widget.initialAutoMileageTo;
  late String _autoTransmission = widget.initialAutoTransmission;
  late String _autoDrive = widget.initialAutoDrive;
  late String _autoBodyType = widget.initialAutoBodyType;
  late String _autoFuel = widget.initialAutoFuel;
  late String _autoColor = widget.initialAutoColor;
  late double? _autoEngineVolumeFrom = widget.initialAutoEngineVolumeFrom;
  late double? _autoEngineVolumeTo = widget.initialAutoEngineVolumeTo;
  late int? _autoOwners = widget.initialAutoOwners;
  late bool? _autoCleared = widget.initialAutoCleared;
  late bool _onlyUncrashed = widget.initialOnlyUncrashed;
  late bool _onlyWithPhoto = widget.initialOnlyWithPhoto;
  bool _advancedExpanded = false;

  final TextEditingController _priceFromCtrl = TextEditingController();
  final TextEditingController _priceToCtrl = TextEditingController();
  final TextEditingController _yearFromCtrl = TextEditingController();
  final TextEditingController _yearToCtrl = TextEditingController();
  final TextEditingController _mileageFromCtrl = TextEditingController();
  final TextEditingController _mileageCtrl = TextEditingController();
  final TextEditingController _engineFromCtrl = TextEditingController();
  final TextEditingController _engineToCtrl = TextEditingController();

  bool get _isAutoCategory {
    final c = _category.trim().toLowerCase();
    return c == 'авто' || c.contains('авто') || c.contains('транспорт');
  }

  static const List<String> _carConditions = <String>[
    'Все',
    'Не битая',
    'Битая',
    'Требует ремонта',
  ];

  static const List<String> _transmissions = <String>[
    'Все',
    'Механика',
    'Автомат',
    'Робот',
    'Вариатор',
  ];

  static const List<String> _drives = <String>[
    'Все',
    'Передний',
    'Задний',
    'Полный',
  ];

  static const List<String> _bodyTypes = <String>[
    'Все',
    'Седан',
    'Хэтчбек',
    'Лифтбек',
    'Универсал',
    'Внедорожник',
    'Кроссовер',
    'Купе',
    'Минивэн',
    'Пикап',
  ];

  static const List<String> _fuels = <String>[
    'Все',
    'Бензин',
    'Дизель',
    'Гибрид',
    'Электро',
    'Газ',
  ];

  static const List<String> _colors = <String>[
    'Все',
    'Белый',
    'Черный',
    'Серый',
    'Серебристый',
    'Синий',
    'Красный',
    'Зеленый',
    'Коричневый',
    'Бежевый',
  ];

  static const List<String> _owners = <String>[
    'Все',
    '1',
    '2',
    '3',
    '4',
  ];

  static const List<String> _clearedOptions = <String>[
    'Все',
    'Растаможен',
    'Не растаможен',
  ];

  @override
  void initState() {
    super.initState();
    _priceFromCtrl.text = _priceFrom?.toString() ?? '';
    _priceToCtrl.text = _priceTo?.toString() ?? '';
    _yearFromCtrl.text = _autoYearFrom?.toString() ?? '';
    _yearToCtrl.text = _autoYearTo?.toString() ?? '';
    _mileageFromCtrl.text = _autoMileageFrom?.toString() ?? '';
    _mileageCtrl.text = _autoMileageTo?.toString() ?? '';
    _engineFromCtrl.text = _autoEngineVolumeFrom?.toString() ?? '';
    _engineToCtrl.text = _autoEngineVolumeTo?.toString() ?? '';
  }

  @override
  void dispose() {
    _priceFromCtrl.dispose();
    _priceToCtrl.dispose();
    _yearFromCtrl.dispose();
    _yearToCtrl.dispose();
    _mileageFromCtrl.dispose();
    _mileageCtrl.dispose();
    _engineFromCtrl.dispose();
    _engineToCtrl.dispose();
    super.dispose();
  }

  void _applyFilters() {
    Navigator.pop(
      context,
      _HomeFilters(
        category: _category,
        subcategory: _subcategory,
        priceFrom: _priceFrom,
        priceTo: _priceTo,
        location: _location.trim(),
        preferFirst: _preferFirst,
        radiusKm: _radiusKm,
        autoBrand: _autoBrand,
        autoModel: _autoModel,
        autoCondition: _autoCondition,
        autoYearFrom: _autoYearFrom,
        autoYearTo: _autoYearTo,
        autoMileageFrom: _autoMileageFrom,
        autoMileageTo: _autoMileageTo,
        autoTransmission: _autoTransmission,
        autoDrive: _autoDrive,
        autoBodyType: _autoBodyType,
        autoFuel: _autoFuel,
        autoColor: _autoColor,
        autoEngineVolumeFrom: _autoEngineVolumeFrom,
        autoEngineVolumeTo: _autoEngineVolumeTo,
        autoOwners: _autoOwners,
        autoCleared: _autoCleared,
        onlyUncrashed: _onlyUncrashed,
        onlyWithPhoto: _onlyWithPhoto,
      ),
    );
  }

  void _resetFilters() {
    setState(() {
      _category = widget.lockCategory ? widget.initialCategory : 'Все';
      _subcategory = widget.lockCategory ? widget.initialSubcategory : 'Все';
      _priceFrom = null;
      _priceTo = null;
      _location = '';
      _preferFirst = false;
      _radiusKm = null;
      _autoBrand = '';
      _autoModel = '';
      _autoCondition = '';
      _autoYearFrom = null;
      _autoYearTo = null;
      _autoMileageFrom = null;
      _autoMileageTo = null;
      _autoTransmission = '';
      _autoDrive = '';
      _autoBodyType = '';
      _autoFuel = '';
      _autoColor = '';
      _autoEngineVolumeFrom = null;
      _autoEngineVolumeTo = null;
      _autoOwners = null;
      _autoCleared = null;
      _onlyUncrashed = false;
      _onlyWithPhoto = false;
      _advancedExpanded = false;
      _priceFromCtrl.clear();
      _priceToCtrl.clear();
      _yearFromCtrl.clear();
      _yearToCtrl.clear();
      _mileageFromCtrl.clear();
      _mileageCtrl.clear();
      _engineFromCtrl.clear();
      _engineToCtrl.clear();
    });
  }

  String _valueOrAll(String value) => value.trim().isEmpty ? 'Все' : value;

  Future<void> _pickOption({
    required String title,
    required List<String> options,
    required String current,
    required ValueChanged<String> onSelected,
    bool showCategoryIcons = false,
  }) async {
    final selected = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView.separated(
          shrinkWrap: true,
          padding: showCategoryIcons
              ? const EdgeInsets.fromLTRB(12, 0, 12, 8)
              : null,
          itemCount: options.length,
          separatorBuilder: (_, __) => const SizedBox(height: 2),
          itemBuilder: (context, index) {
            final option = options[index];
            final selected = option == current;
            if (showCategoryIcons) {
              final theme = Theme.of(context);
              final colors = theme.colorScheme;
              final foreground =
                  selected ? colors.onSecondaryContainer : colors.onSurface;
              return ListTile(
                dense: true,
                selected: selected,
                selectedColor: foreground,
                selectedTileColor: colors.secondaryContainer,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                minLeadingWidth: 32,
                horizontalTitleGap: 12,
                leading: CategoryPickerIcon(
                  category: option,
                  selected: selected,
                ),
                title: Text(
                  option,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: foreground,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
                trailing: selected
                    ? Icon(Icons.check_rounded, size: 19, color: foreground)
                    : null,
                onTap: () => Navigator.pop(context, option),
              );
            }
            return ListTile(
              title: Text(option),
              trailing: selected ? const Icon(Icons.check) : null,
              onTap: () => Navigator.pop(context, option),
            );
          },
        ),
      ),
    );
    if (selected == null || !mounted) return;
    onSelected(selected);
  }

  Widget _fieldLabel(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(text, style: const TextStyle(fontWeight: FontWeight.w700)),
    );
  }

  Widget _selector({
    required String label,
    required String value,
    required VoidCallback? onTap,
  }) {
    final enabled = onTap != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _fieldLabel(label),
        _HomeFilterSurface(
          child: InkWell(
            borderRadius: BorderRadius.circular(_filterCardRadius),
            onTap: onTap,
            child: InputDecorator(
              decoration: InputDecoration(
                enabled: enabled,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                disabledBorder: InputBorder.none,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: enabled ? null : Theme.of(context).disabledColor,
                      ),
                    ),
                  ),
                  Icon(
                    Icons.keyboard_arrow_down,
                    color: enabled ? null : Theme.of(context).disabledColor,
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _numberField({
    required TextEditingController controller,
    required String hint,
    required ValueChanged<String> onChanged,
    String? suffixText,
  }) {
    return _HomeFilterSurface(
      child: TextField(
        controller: controller,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        textInputAction: TextInputAction.next,
        decoration: InputDecoration(
          hintText: hint,
          suffixText: suffixText,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
        ),
        onChanged: onChanged,
      ),
    );
  }

  Widget _rangeFields({
    required String label,
    required TextEditingController fromController,
    required TextEditingController toController,
    required ValueChanged<String> onFromChanged,
    required ValueChanged<String> onToChanged,
    String? suffixText,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _fieldLabel(label),
        Row(
          children: [
            Expanded(
              child: _numberField(
                controller: fromController,
                hint: 'От',
                suffixText: suffixText,
                onChanged: onFromChanged,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _numberField(
                controller: toController,
                hint: 'До',
                suffixText: suffixText,
                onChanged: onToChanged,
              ),
            ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    const cats = kCategories;
    final subs = kSubcategories[_category] ?? const <String>[];
    final subItems = ['Все', ...subs];
    if (!subItems.contains(_subcategory)) {
      _subcategory = 'Все';
    }
    final modelItems = _autoBrand.isEmpty
        ? const <String>[]
        : autoModelsForBrand(_autoBrand)
            .where((model) => model != kAutoCustomModelLabel)
            .toList();
    if (_autoModel.isNotEmpty && !modelItems.contains(_autoModel)) {
      _autoModel = '';
    }
    final selectedCleared = _autoCleared == null
        ? 'Все'
        : _autoCleared == true
            ? 'Растаможен'
            : 'Не растаможен';

    return Scaffold(
      appBar: AppBar(
        title: const Text('Фильтры'),
        actions: [
          TextButton(
            onPressed: _resetFilters,
            child: const Text('Сбросить'),
          ),
        ],
      ),
      body: ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          if (!widget.lockCategory) ...[
            _selector(
              label: 'Категория',
              value: _category == 'Все' ? 'Все категории' : _category,
              onTap: () => _pickOption(
                title: 'Категория',
                options: cats,
                current: _category,
                showCategoryIcons: true,
                onSelected: (value) {
                  setState(() {
                    _category = value;
                    _subcategory = 'Все';
                    if (!_isAutoCategory) {
                      _autoBrand = '';
                      _autoModel = '';
                      _autoCondition = '';
                      _autoYearFrom = null;
                      _autoYearTo = null;
                      _autoMileageFrom = null;
                      _autoMileageTo = null;
                      _autoTransmission = '';
                      _autoDrive = '';
                      _autoBodyType = '';
                      _autoFuel = '';
                      _autoColor = '';
                      _autoEngineVolumeFrom = null;
                      _autoEngineVolumeTo = null;
                      _autoOwners = null;
                      _autoCleared = null;
                      _onlyUncrashed = false;
                      _onlyWithPhoto = false;
                      _yearFromCtrl.clear();
                      _yearToCtrl.clear();
                      _mileageFromCtrl.clear();
                      _mileageCtrl.clear();
                      _engineFromCtrl.clear();
                      _engineToCtrl.clear();
                    }
                  });
                },
              ),
            ),
          ],
          if (!widget.lockCategory && _category != 'Все') ...[
            const SizedBox(height: 16),
            _selector(
              label: 'Подкатегория',
              value: _subcategory,
              onTap: () => _pickOption(
                title: 'Подкатегория',
                options: subItems,
                current: _subcategory,
                onSelected: (value) => setState(() => _subcategory = value),
              ),
            ),
          ],
          const SizedBox(height: 16),
          _rangeFields(
            label: 'Цена',
            fromController: _priceFromCtrl,
            toController: _priceToCtrl,
            suffixText: '₽',
            onFromChanged: (value) =>
                setState(() => _priceFrom = int.tryParse(value.trim())),
            onToChanged: (value) =>
                setState(() => _priceTo = int.tryParse(value.trim())),
          ),
          if (_isAutoCategory) ...[
            const SizedBox(height: 16),
            _selector(
              label: 'Марка',
              value: _valueOrAll(_autoBrand),
              onTap: () => _pickOption(
                title: 'Марка',
                options: ['Все', ...kAutoBrandsPopular],
                current: _valueOrAll(_autoBrand),
                onSelected: (value) {
                  setState(() {
                    _autoBrand = value == 'Все' ? '' : value;
                    _autoModel = '';
                  });
                },
              ),
            ),
            const SizedBox(height: 16),
            _selector(
              label: 'Модель',
              value: _valueOrAll(_autoModel),
              onTap: _autoBrand.isEmpty
                  ? null
                  : () => _pickOption(
                        title: 'Модель',
                        options: ['Все', ...modelItems],
                        current: _valueOrAll(_autoModel),
                        onSelected: (value) => setState(
                          () => _autoModel = value == 'Все' ? '' : value,
                        ),
                      ),
            ),
            const SizedBox(height: 16),
            _rangeFields(
              label: 'Год выпуска',
              fromController: _yearFromCtrl,
              toController: _yearToCtrl,
              onFromChanged: (value) =>
                  setState(() => _autoYearFrom = int.tryParse(value.trim())),
              onToChanged: (value) =>
                  setState(() => _autoYearTo = int.tryParse(value.trim())),
            ),
            const SizedBox(height: 16),
            _rangeFields(
              label: 'Пробег (км)',
              fromController: _mileageFromCtrl,
              toController: _mileageCtrl,
              onFromChanged: (value) =>
                  setState(() => _autoMileageFrom = int.tryParse(value.trim())),
              onToChanged: (value) =>
                  setState(() => _autoMileageTo = int.tryParse(value.trim())),
            ),
            const SizedBox(height: 16),
            _selector(
              label: 'Коробка передач',
              value: _valueOrAll(_autoTransmission),
              onTap: () => _pickOption(
                title: 'Коробка передач',
                options: _transmissions,
                current: _valueOrAll(_autoTransmission),
                onSelected: (value) => setState(
                  () => _autoTransmission = value == 'Все' ? '' : value,
                ),
              ),
            ),
            const SizedBox(height: 16),
            _selector(
              label: 'Привод',
              value: _valueOrAll(_autoDrive),
              onTap: () => _pickOption(
                title: 'Привод',
                options: _drives,
                current: _valueOrAll(_autoDrive),
                onSelected: (value) =>
                    setState(() => _autoDrive = value == 'Все' ? '' : value),
              ),
            ),
            const SizedBox(height: 8),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(top: 8, bottom: 8),
              shape: const RoundedRectangleBorder(side: BorderSide.none),
              collapsedShape:
                  const RoundedRectangleBorder(side: BorderSide.none),
              title: Text(
                'Дополнительно',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              initiallyExpanded: _advancedExpanded,
              onExpansionChanged: (value) =>
                  setState(() => _advancedExpanded = value),
              children: [
                _selector(
                  label: 'Состояние',
                  value: _valueOrAll(_autoCondition),
                  onTap: () => _pickOption(
                    title: 'Состояние',
                    options: _carConditions,
                    current: _valueOrAll(_autoCondition),
                    onSelected: (value) {
                      setState(() {
                        _autoCondition = value == 'Все' ? '' : value;
                        _onlyUncrashed = value == 'Не битая';
                      });
                    },
                  ),
                ),
                const SizedBox(height: 16),
                _selector(
                  label: 'Тип кузова',
                  value: _valueOrAll(_autoBodyType),
                  onTap: () => _pickOption(
                    title: 'Тип кузова',
                    options: _bodyTypes,
                    current: _valueOrAll(_autoBodyType),
                    onSelected: (value) => setState(
                      () => _autoBodyType = value == 'Все' ? '' : value,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                _selector(
                  label: 'Тип топлива',
                  value: _valueOrAll(_autoFuel),
                  onTap: () => _pickOption(
                    title: 'Тип топлива',
                    options: _fuels,
                    current: _valueOrAll(_autoFuel),
                    onSelected: (value) =>
                        setState(() => _autoFuel = value == 'Все' ? '' : value),
                  ),
                ),
                const SizedBox(height: 16),
                _selector(
                  label: 'Цвет',
                  value: _valueOrAll(_autoColor),
                  onTap: () => _pickOption(
                    title: 'Цвет',
                    options: _colors,
                    current: _valueOrAll(_autoColor),
                    onSelected: (value) => setState(
                      () => _autoColor = value == 'Все' ? '' : value,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                _rangeFields(
                  label: 'Объем двигателя',
                  fromController: _engineFromCtrl,
                  toController: _engineToCtrl,
                  onFromChanged: (value) => setState(
                    () => _autoEngineVolumeFrom =
                        double.tryParse(value.trim().replaceAll(',', '.')),
                  ),
                  onToChanged: (value) => setState(
                    () => _autoEngineVolumeTo =
                        double.tryParse(value.trim().replaceAll(',', '.')),
                  ),
                ),
                const SizedBox(height: 16),
                _selector(
                  label: 'Количество владельцев',
                  value: _autoOwners?.toString() ?? 'Все',
                  onTap: () => _pickOption(
                    title: 'Количество владельцев',
                    options: _owners,
                    current: _autoOwners?.toString() ?? 'Все',
                    onSelected: (value) => setState(
                      () => _autoOwners =
                          value == 'Все' ? null : int.tryParse(value),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                _selector(
                  label: 'Растаможка',
                  value: selectedCleared,
                  onTap: () => _pickOption(
                    title: 'Растаможка',
                    options: _clearedOptions,
                    current: selectedCleared,
                    onSelected: (value) {
                      setState(() {
                        _autoCleared =
                            value == 'Все' ? null : value == 'Растаможен';
                      });
                    },
                  ),
                ),
                const SizedBox(height: 12),
                AttaIosSwitchTheme(
                  child: SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _onlyWithPhoto,
                    title: const Text('Только с фото'),
                    onChanged: (value) =>
                        setState(() => _onlyWithPhoto = value),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 16),
          _HomeFilterSurface(
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 14),
              leading: const Icon(Icons.place_outlined),
              title: const Text('Где искать'),
              subtitle:
                  Text(_location.trim().isEmpty ? 'Не выбрано' : _location),
              trailing: const Icon(Icons.chevron_right),
              onTap: () async {
                final res = await Navigator.of(context).push<_WhereResult>(
                  MaterialPageRoute(
                    builder: (_) => _WhereToSearchScreen(
                      initialLocation: _location,
                      initialPreferFirst: _preferFirst,
                      initialRadiusKm: _radiusKm,
                    ),
                  ),
                );

                if (!mounted || res == null) return;

                setState(() {
                  _location = res.location;
                  _preferFirst = res.preferFirst;
                  _radiusKm = res.radiusKm;
                });
              },
            ),
          ),
          const SizedBox(height: 20),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: FilledButton(
          onPressed: _applyFilters,
          child: const Text('Показать результаты'),
        ),
      ),
    );
  }
}
// =====================
// Where to search (Avito-like)
// =====================

class _WhereResult {
  final String location;
  final bool preferFirst;
  final int? radiusKm;

  const _WhereResult({
    required this.location,
    required this.preferFirst,
    required this.radiusKm,
  });
}

class _WhereToSearchScreen extends StatefulWidget {
  final String initialLocation;
  final bool initialPreferFirst;
  final int? initialRadiusKm;

  const _WhereToSearchScreen({
    required this.initialLocation,
    required this.initialPreferFirst,
    required this.initialRadiusKm,
  });

  @override
  State<_WhereToSearchScreen> createState() => _WhereToSearchScreenState();
}

class _WhereToSearchScreenState extends State<_WhereToSearchScreen> {
  late final TextEditingController _locCtrl =
      TextEditingController(text: widget.initialLocation);

  late bool _preferFirst = widget.initialPreferFirst;
  late int? _radiusKm = widget.initialRadiusKm;

  @override
  void dispose() {
    _locCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final locationText = _locCtrl.text.trim();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Где искать'),
        actions: [
          TextButton(
            onPressed: () {
              _locCtrl.clear();
              setState(() {
                _preferFirst = false;
                _radiusKm = null;
              });
            },
            child: const Text('Сбросить'),
          )
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          const Text('Город или регион',
              style: TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          _HomeFilterSurface(
            child: TextField(
              controller: _locCtrl,
              textAlign: TextAlign.start,
              textAlignVertical: TextAlignVertical.center,
              textCapitalization: TextCapitalization.sentences,
              onTapOutside: (_) => FocusScope.of(context).unfocus(),
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                prefixIconConstraints: BoxConstraints(
                  minWidth: 44,
                  minHeight: 44,
                ),
                hintText: 'Например: Москва',
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                isDense: true,
                contentPadding: EdgeInsets.zero,
              ),
              onChanged: (_) => setState(() {}),
            ),
          ),
          const SizedBox(height: 14),
          AttaIosSwitchTheme(
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _preferFirst,
              onChanged: (v) => setState(() => _preferFirst = v),
              title: Text(
                locationText.isEmpty
                    ? 'Сначала из выбранного региона'
                    : 'Сначала из $locationText',
              ),
            ),
          ),
          const SizedBox(height: 12),
          _HomeFilterSurface(
            child: ListTile(
              title: const Text('Радиус'),
              subtitle:
                  Text(_radiusKm == null ? 'Не ограничивать' : '$_radiusKm км'),
              trailing: const Icon(Icons.chevron_right),
              enabled: locationText.isNotEmpty,
              onTap: locationText.isEmpty
                  ? null
                  : () async {
                      final r = await Navigator.of(context).push<int?>(
                        MaterialPageRoute(
                          builder: (_) => _RadiusPickerScreen(
                            title: locationText,
                            initialRadiusKm: _radiusKm,
                          ),
                        ),
                      );

                      if (!mounted) return;
                      setState(() => _radiusKm = r);
                    },
            ),
          ),
          const SizedBox(height: 18),
          SafeArea(
            top: false,
            child: FilledButton(
              onPressed: () {
                Navigator.pop(
                  context,
                  _WhereResult(
                    location: _locCtrl.text.trim(),
                    preferFirst: _preferFirst,
                    radiusKm: _radiusKm,
                  ),
                );
              },
              child: const Text('Применить'),
            ),
          ),
        ],
      ),
    );
  }
}

// =====================
// Radius (Avito-like)
// =====================

class _RadiusPickerScreen extends StatefulWidget {
  final String title;
  final int? initialRadiusKm;

  const _RadiusPickerScreen({
    required this.title,
    required this.initialRadiusKm,
  });

  @override
  State<_RadiusPickerScreen> createState() => _RadiusPickerScreenState();
}

class _RadiusPickerScreenState extends State<_RadiusPickerScreen> {
  static const _options = <int>[1, 2, 3, 5, 10];

  final MapController _map = MapController();
  int? _radiusKm;
  bool _loadingGeo = true;
  LatLng _center = const LatLng(55.751244, 37.618423); // Москва по умолчанию

  @override
  void initState() {
    super.initState();
    _radiusKm = widget.initialRadiusKm;
    _initGeo();
  }

  Future<void> _initGeo() async {
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }

      if (perm == LocationPermission.always ||
          perm == LocationPermission.whileInUse) {
        final pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.medium,
          ),
        );
        final point = LatLng(pos.latitude, pos.longitude);
        if (!mounted) return;
        setState(() => _center = point);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          _map.move(point, 12);
        });
      }
    } catch (_) {
      // Keep the fallback point if geolocation is unavailable.
    } finally {
      if (mounted) setState(() => _loadingGeo = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final selected = _radiusKm;

    return Scaffold(
      appBar: AppBar(title: const Text('Радиус поиска')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            child: _HomeFilterSurface(
              child: TextField(
                readOnly: true,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: widget.title,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  isDense: true,
                ),
              ),
            ),
          ),

          Expanded(
            child: _loadingGeo
                ? const Center(child: CircularProgressIndicator())
                : FlutterMap(
                    mapController: _map,
                    options: MapOptions(
                      initialCenter: _center,
                      initialZoom: 12,
                      onTap: (tapPos, p) => setState(() => _center = p),
                    ),
                    children: [
                      TileLayer(
                        urlTemplate:
                            'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                        userAgentPackageName: 'com.example.atta',
                      ),
                      MarkerLayer(
                        markers: [
                          Marker(
                            point: _center,
                            width: 44,
                            height: 44,
                            child: const Icon(Icons.location_pin, size: 44),
                          ),
                        ],
                      ),
                    ],
                  ),
          ),

          // Radius chips under the map.
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
              child: Column(
                children: [
                  SizedBox(
                    height: 44,
                    child: ListView.separated(
                      clipBehavior: Clip.none,
                      scrollDirection: Axis.horizontal,
                      itemCount: _options.length + 1,
                      separatorBuilder: (_, __) => const SizedBox(width: 8),
                      itemBuilder: (_, i) {
                        if (i == 0) {
                          final isSel = selected == null;
                          return CategoryChipSurface(
                            selected: isSel,
                            boxShadows: attaCoolSoftCardShadows(context),
                            child: ChoiceChip(
                              label: const Text('Не ограничивать'),
                              selected: isSel,
                              backgroundColor:
                                  categoryChipBackgroundColor(context),
                              side: BorderSide.none,
                              shape: RoundedRectangleBorder(
                                borderRadius:
                                    BorderRadius.circular(_filterCardRadius),
                              ),
                              onSelected: (_) =>
                                  setState(() => _radiusKm = null),
                            ),
                          );
                        }

                        final km = _options[i - 1];
                        final isSel = selected == km;
                        return CategoryChipSurface(
                          selected: isSel,
                          boxShadows: attaCoolSoftCardShadows(context),
                          child: ChoiceChip(
                            label: Text('$km км'),
                            selected: isSel,
                            backgroundColor:
                                categoryChipBackgroundColor(context),
                            side: BorderSide.none,
                            shape: RoundedRectangleBorder(
                              borderRadius:
                                  BorderRadius.circular(_filterCardRadius),
                            ),
                            onSelected: (_) => setState(() => _radiusKm = km),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 10),
                  FilledButton(
                    onPressed: () => Navigator.pop(context, _radiusKm),
                    child: const Text('Применить'),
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
