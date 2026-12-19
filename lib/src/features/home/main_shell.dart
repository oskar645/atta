import 'package:atta/src/performance/feed_performance.dart';
import 'package:atta/src/widgets/atta_bottom_nav_icon.dart';
import 'dart:async';
import 'dart:ui' as ui;

import 'package:atta/src/features/favorites/favorites_screen.dart';
import 'package:atta/src/features/admin/admin_screen.dart';
import 'package:atta/src/features/auth/guest_auth_prompt.dart';
import 'package:atta/src/features/home/home_screen.dart';
import 'package:atta/src/features/home/web_marketplace_layout.dart';
import 'package:atta/src/features/inbox/inbox_screen.dart';
import 'package:atta/src/features/listings/my_listings_screen.dart';
import 'package:atta/src/features/profile/profile_screen.dart';
import 'package:atta/src/services/admin_service.dart';
import 'package:atta/src/services/auth_service.dart';
import 'package:atta/src/services/chat_service.dart';
import 'package:atta/src/services/main_shell_controller.dart';
import 'package:atta/src/services/notifications_service.dart';
import 'package:atta/src/services/presence_service.dart';
import 'package:atta/src/services/web_app_promo_storage.dart';
import 'package:atta/src/services/web_mobile_platform.dart';
import 'package:atta/src/theme/action_button_colors.dart';
import 'package:atta/src/widgets/add_listing_icon_button.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

void _debugMyListingsMainShellLog(String message) {
  assert(() {
    debugPrint('[MYLIST] $message');
    return true;
  }());
}

bool _coldStartVpnBannerClaimed = false;

bool _claimColdStartVpnBanner() {
  if (_coldStartVpnBannerClaimed) return false;
  _coldStartVpnBannerClaimed = true;
  return true;
}

class _GlassBackdrop extends StatelessWidget {
  const _GlassBackdrop({required this.shader, required this.child});

  final ui.FragmentShader? shader;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final glassShader = shader;
    if (glassShader == null) return child;
    return BackdropFilter(
      filter: ui.ImageFilter.shader(glassShader),
      child: child,
    );
  }
}

class MainShell extends StatefulWidget {
  const MainShell({
    super.key,
    this.initialIndex = 0,
    this.pageBuilder,
    this.guestMode = false,
  });

  final int initialIndex;
  final Widget Function(int index, HomeTabController controller)? pageBuilder;
  final bool guestMode;

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  ui.FragmentShader? _glassShader;
  late int _i = widget.initialIndex;
  Timer? _presenceTimer;
  final _homeTabController = HomeTabController();
  AuthService? _auth;
  MainShellController? _shellController;
  PresenceService? _presence;
  String? _presenceUid;
  late final Set<int> _visitedTabs = <int>{0, widget.initialIndex};
  bool _didCheckWebPromo = false;
  late final bool _showColdStartVpnBanner = _claimColdStartVpnBanner();

  Future<void> _loadGlassShader() async {
    if (kIsWeb ||
        defaultTargetPlatform != TargetPlatform.iOS ||
        !ui.ImageFilter.isShaderFilterSupported ||
        !const bool.fromEnvironment('ATTA_ENABLE_GLASS_REFRACTION')) {
      return;
    }
    try {
      final program = await ui.FragmentProgram.fromAsset(
        'shaders/liquid_glass_refraction.frag',
      );
      if (!mounted) return;
      final shader = program.fragmentShader();
      setState(() => _glassShader = shader);
    } catch (error) {
      debugPrint('Glass refraction unavailable: $error');
    }
  }

  static const _search = Colors.blue;
  static const _fav = Colors.red;
  static const _listings = Colors.blue;
  static const _msgs = Colors.blue;
  static const _profile = Color(0xFF45A964);

  @override
  void initState() {
    super.initState();
    _loadGlassShader();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _startPresenceHeartbeatIfNeeded();
      _maybeShowWebAppPromo();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _auth ??= context.read<AuthService>();
    _presence ??= context.read<PresenceService>();
    final nextController = context.read<MainShellController>();
    if (!identical(_shellController, nextController)) {
      _shellController?.removeListener(_handleExternalTabSelection);
      _shellController = nextController;
      _i = nextController.selectedIndex;
      _visitedTabs.add(_i);
      _shellController?.addListener(_handleExternalTabSelection);
    }
  }

  @override
  void dispose() {
    performance.admin(null);
    _stopPresenceHeartbeat();
    _shellController?.removeListener(_handleExternalTabSelection);
    final presence = _presence;
    final uid = _presenceUid;
    if (uid != null && uid.isNotEmpty && presence != null) {
      presence.setOnline(uid: uid, isOnline: false);
    }
    super.dispose();
  }

  Future<void> _startPresenceHeartbeatIfNeeded() async {
    final auth = _auth;
    final presence = _presence;
    if (auth == null || presence == null) return;
    final uid = auth.currentUser?.uid.trim() ?? '';
    if (uid.isEmpty) return;
    if (_presenceTimer != null && _presenceUid == uid) {
      return;
    }
    _stopPresenceHeartbeat();
    _presenceUid = uid;
    await presence.setOnline(uid: uid, isOnline: true);
    if (!mounted || auth.currentUser?.uid != uid || _presenceUid != uid) return;
    _presenceTimer = Timer.periodic(const Duration(seconds: 45), (_) {
      presence.heartbeat(uid);
    });
  }

  void _stopPresenceHeartbeat() {
    _presenceTimer?.cancel();
    _presenceTimer = null;
  }

  Future<void> _maybeShowWebAppPromo() async {
    if (!kIsWeb || _didCheckWebPromo || !mounted) return;
    _didCheckWebPromo = true;
    if (!shouldShowWebAppPromo()) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (_) => const _WebAppPromoDialog(),
    );
  }

  Widget _dotIcon(Widget icon, bool show) {
    if (!show) return icon;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        icon,
        const Positioned(
          right: -1,
          top: -1,
          child: Icon(Icons.brightness_1, size: 9, color: Colors.red),
        ),
      ],
    );
  }

  Widget _animatedNavIcon({
    required int index,
    required Widget icon,
  }) {
    return AnimatedScale(
      scale: _i == index ? 1.15 : 1,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      child: icon,
    );
  }

  Widget _navIcon(AttaBottomNavGlyph glyph, {Color color = Colors.white}) {
    final width = MediaQuery.sizeOf(context).width;
    return AttaBottomNavIcon(
      glyph: glyph,
      color: color,
      size: (width / 15).clamp(20.0, 24.0).toDouble(),
    );
  }

  void _handleExternalTabSelection() {
    final controller = _shellController;
    if (controller == null || !mounted || controller.selectedIndex == _i) {
      return;
    }
    setState(() {
      _i = controller.selectedIndex;
      _visitedTabs.add(_i);
    });
  }

  Future<void> _onDestinationSelected(int v) async {
    if (v == 2) {
      _debugMyListingsMainShellLog('MAIN_TAB_OPEN');
    }
    if (v == 0) {
      if (_i != 0) {
        setState(() => _i = 0);
        _shellController?.selectTab(0);
        return;
      }

      _homeTabController.scrollToTop();
      return;
    }

    final openProfileDialog = v == 4 && WebMarketplaceLayout.isWide(context);
    if (v == _i && !openProfileDialog) return;
    if (widget.guestMode && v != 0) {
      final authenticated = await promptGuestAuth(context);
      if (!authenticated || !mounted) return;
    }
    if (openProfileDialog) {
      final profileNavigator = GlobalKey<NavigatorState>();
      await showDialog<void>(
        context: context,
        builder: (context) => Dialog(
          clipBehavior: Clip.antiAlias,
          child: SizedBox(
            width: 460,
            height: (MediaQuery.sizeOf(context).height * 0.82)
                .clamp(0, 660)
                .toDouble(),
            child: NavigatorPopHandler<void>(
              onPopWithResult: (_) => profileNavigator.currentState?.pop(),
              child: Navigator(
                key: profileNavigator,
                onGenerateRoute: (_) => MaterialPageRoute<void>(
                  builder: (_) => const ProfileScreen(inDialog: true),
                ),
              ),
            ),
          ),
        ),
      );
      return;
    }
    setState(() {
      _i = v;
      _visitedTabs.add(v);
    });
    _shellController?.selectTab(v);
  }

  Widget _buildPage(int index) {
    final customPageBuilder = widget.pageBuilder;
    if (customPageBuilder != null) {
      return customPageBuilder(index, _homeTabController);
    }
    switch (index) {
      case 0:
        return HomeScreen(
          controller: _homeTabController,
          adTabActive: _i == 0,
          showColdStartVpnBanner: _showColdStartVpnBanner && _i == 0,
          showWebInstallAction: kIsWeb && widget.guestMode,
        );
      case 1:
        return const FavoritesScreen();
      case 2:
        return const MyListingsScreen();
      case 3:
        return const InboxScreen();
      case 4:
        return const ProfileScreen();
      default:
        return const SizedBox.shrink();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final auth = context.read<AuthService>();
    final chat = context.read<ChatService>();
    final admin = context.read<AdminService>();
    final notifications = context.read<NotificationsService>();
    final uid = auth.currentUser?.uid ?? '';

    const navigationBorderRadius = BorderRadius.all(Radius.circular(28));
    final navigationGlassColor = theme.brightness == Brightness.light
        ? const Color(0xFF62656B).withValues(alpha: 0.93)
        : const Color(0xFF5A5D63).withValues(alpha: 0.93);
    final navigationFill = _glassShader == null
        ? navigationGlassColor
        : Color.alphaBlend(const Color(0x187F8286), navigationGlassColor);
    final navigationGlassEdgeColor = Colors.white.withValues(
      alpha: theme.brightness == Brightness.light ? 0.24 : 0.18,
    );
    final navTheme = NavigationBarThemeData(
      overlayColor: WidgetStateProperty.resolveWith<Color?>((states) =>
          states.contains(WidgetState.pressed) ? Colors.transparent : null),
      backgroundColor: Colors.transparent,
      labelTextStyle: WidgetStateProperty.resolveWith<TextStyle?>((states) {
        final selected = states.contains(WidgetState.selected);
        final size = ((MediaQuery.sizeOf(context).width - 16) / 33)
            .clamp(8.0, 10.5)
            .toDouble();
        final scale = selected ? 1.03 : 1.0;
        return TextStyle(
          fontSize: size * scale,
          fontWeight: FontWeight.w400,
          height: 1.2 / scale,
          color: selected ? Colors.white : Colors.white.withValues(alpha: 0.90),
        );
      }),
      height: 58,
      labelPadding: EdgeInsets.zero,
      indicatorColor: Colors.transparent,
    );

    final wideWeb = WebMarketplaceLayout.isWide(context);
    final compactWeb = wideWeb && MediaQuery.sizeOf(context).width < 1000;
    final navigation = StreamBuilder<int>(
      stream: widget.guestMode
          ? const Stream<int>.empty()
          : chat.streamUnreadTotal(uid),
      initialData: widget.guestMode ? null : chat.peekUnreadTotal(uid),
      builder: (context, chatSnap) {
        final unreadChats = chatSnap.data;

        Widget msgIcon(Widget icon) {
          if (unreadChats == null || unreadChats <= 0) return icon;
          return Badge(
            label: Text(unreadChats > 99 ? '99+' : '$unreadChats'),
            child: icon,
          );
        }

        return StreamBuilder<int>(
          stream: widget.guestMode
              ? const Stream<int>.empty()
              : notifications.streamUnreadFavoritesCount(uid),
          initialData: widget.guestMode
              ? 0
              : notifications.peekUnreadFavoritesCount(uid),
          builder: (context, savedSnap) {
            final hasSavedSearchAlerts = (savedSnap.data ?? 0) > 0;

            return StreamBuilder<bool>(
              stream: admin.streamIsAdmin(uid),
              builder: (context, adminSnap) {
                final isAdmin = adminSnap.data == true;
                performance.admin(isAdmin &&
                        !widget.guestMode &&
                        auth.currentUser?.isAdmin == true &&
                        uid.isNotEmpty
                    ? uid
                    : null);

                return StreamBuilder<bool>(
                  stream: isAdmin
                      ? admin.streamNeedsAttention()
                      : const Stream<bool>.empty(),
                  initialData: false,
                  builder: (context, attentionSnap) {
                    final hasAdminAlert =
                        isAdmin && (attentionSnap.data == true);

                    if (wideWeb) {
                      final labels = [
                        'Главная',
                        'Избранное',
                        'Мои объявления',
                        'Сообщения',
                        'Профиль',
                      ];
                      final icons = [
                        const Icon(Icons.home_outlined),
                        _dotIcon(const Icon(Icons.favorite_border),
                            hasSavedSearchAlerts),
                        const Icon(Icons.list_alt),
                        msgIcon(const Icon(Icons.chat_bubble_outline)),
                        _dotIcon(
                            const Icon(Icons.person_outline), hasAdminAlert),
                      ];
                      return Material(
                        color:
                            theme.colorScheme.surface.withValues(alpha: 0.90),
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(
                              maxWidth: WebMarketplaceLayout.maxContentWidth,
                            ),
                            child: Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: compactWeb ? 8 : 20,
                              ),
                              child: Row(
                                children: [
                                  InkWell(
                                    onTap: () => _onDestinationSelected(0),
                                    child: Image.asset(
                                      'assets/branding/atta_logo.png',
                                      width: compactWeb ? 56 : 82,
                                      height: 34,
                                      semanticLabel: 'ATTA',
                                    ),
                                  ),
                                  const Spacer(),
                                  for (var index = 0;
                                      index < labels.length;
                                      index++)
                                    if (compactWeb)
                                      IconButton(
                                        tooltip: labels[index],
                                        isSelected: _i == index,
                                        onPressed: () =>
                                            _onDestinationSelected(index),
                                        icon: icons[index],
                                      )
                                    else
                                      TextButton.icon(
                                        onPressed: () =>
                                            _onDestinationSelected(index),
                                        icon: icons[index],
                                        label: Text(labels[index]),
                                        style: TextButton.styleFrom(
                                          foregroundColor: _i == index
                                              ? theme.colorScheme.primary
                                              : theme.colorScheme.onSurface,
                                        ),
                                      ),
                                  const SizedBox(width: 12),
                                  if (isAdmin &&
                                      auth.currentUser?.isAdmin == true)
                                    IconButton(
                                      tooltip: 'Админ-панель',
                                      icon: _dotIcon(
                                        const Icon(Icons
                                            .admin_panel_settings_outlined),
                                        hasAdminAlert,
                                      ),
                                      onPressed: () =>
                                          Navigator.of(context).push(
                                        MaterialPageRoute<void>(
                                          builder: (_) => const AdminScreen(),
                                        ),
                                      ),
                                    ),
                                  if (compactWeb)
                                    IconButton.filled(
                                      tooltip: 'Подать объявление',
                                      onPressed: () => AddListingIconButton
                                          .openCreateListingFlow(context),
                                      icon: const Icon(Icons.add),
                                    )
                                  else
                                    FilledButton.icon(
                                      style: FilledButton.styleFrom(
                                        backgroundColor:
                                            AttaActionButtonColors.background(
                                                context),
                                        foregroundColor:
                                            AttaActionButtonColors.foreground(
                                                context),
                                        shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(10),
                                        ),
                                      ),
                                      onPressed: () => AddListingIconButton
                                          .openCreateListingFlow(context),
                                      icon: const Icon(Icons.add),
                                      label: const Text('Подать объявление'),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    }

                    return SafeArea(
                      key: const Key(
                        'main_shell_bottom_navigation_safe_area',
                      ),
                      top: false,
                      minimum: EdgeInsets.fromLTRB(
                          8,
                          0,
                          8,
                          !kIsWeb &&
                                  defaultTargetPlatform ==
                                      TargetPlatform.android
                              ? MediaQuery.paddingOf(context).bottom + 8
                              : 8),
                      child: ClipRRect(
                        key: const Key(
                          'main_shell_bottom_navigation_surface',
                        ),
                        borderRadius: navigationBorderRadius,
                        child: RepaintBoundary(
                          key: const Key(
                            'main_shell_bottom_navigation_static_glass',
                          ),
                          child: _GlassBackdrop(
                            shader: _glassShader,
                            child: DecoratedBox(
                              key: const Key(
                                'main_shell_bottom_navigation_glass',
                              ),
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  stops: const [0, 0.18, 0.51, 0.69, 1],
                                  colors: [
                                    Color.alphaBlend(
                                      const Color(0x32FFFFFF),
                                      navigationFill,
                                    ),
                                    navigationFill,
                                    Color.alphaBlend(
                                      const Color(0x0CFFFFFF),
                                      navigationFill,
                                    ),
                                    navigationFill,
                                    Color.alphaBlend(
                                      const Color(0x14000000),
                                      navigationFill,
                                    ),
                                  ],
                                ),
                                borderRadius: navigationBorderRadius,
                                border: Border.all(
                                  color: navigationGlassEdgeColor,
                                  width: 0.8,
                                ),
                              ),
                              child: NavigationBarTheme(
                                data: navTheme,
                                child: _SlidingGlassNavigation(
                                  bar: NavigationBar(
                                    selectedIndex: _i,
                                    onDestinationSelected:
                                        _onDestinationSelected,
                                    destinations: [
                                      NavigationDestination(
                                        icon: _animatedNavIcon(
                                          index: 0,
                                          icon:
                                              _navIcon(AttaBottomNavGlyph.home),
                                        ),
                                        selectedIcon: _animatedNavIcon(
                                          index: 0,
                                          icon: _navIcon(
                                            AttaBottomNavGlyph.home,
                                            color: _search,
                                          ),
                                        ),
                                        label: 'Главная',
                                      ),
                                      NavigationDestination(
                                        icon: _dotIcon(
                                          _animatedNavIcon(
                                            index: 1,
                                            icon: _navIcon(
                                              AttaBottomNavGlyph.favorites,
                                            ),
                                          ),
                                          hasSavedSearchAlerts,
                                        ),
                                        selectedIcon: _dotIcon(
                                          _animatedNavIcon(
                                            index: 1,
                                            icon: _navIcon(
                                              AttaBottomNavGlyph.favorites,
                                              color: _fav,
                                            ),
                                          ),
                                          hasSavedSearchAlerts,
                                        ),
                                        label: 'Избранное',
                                      ),
                                      NavigationDestination(
                                        icon: _animatedNavIcon(
                                          index: 2,
                                          icon: _navIcon(
                                              AttaBottomNavGlyph.listings),
                                        ),
                                        selectedIcon: _animatedNavIcon(
                                          index: 2,
                                          icon: _navIcon(
                                            AttaBottomNavGlyph.listings,
                                            color: _listings,
                                          ),
                                        ),
                                        label: 'Объявления',
                                      ),
                                      NavigationDestination(
                                        icon: msgIcon(
                                          _animatedNavIcon(
                                            index: 3,
                                            icon: _navIcon(
                                              AttaBottomNavGlyph.messages,
                                            ),
                                          ),
                                        ),
                                        selectedIcon: msgIcon(
                                          _animatedNavIcon(
                                            index: 3,
                                            icon: _navIcon(
                                              AttaBottomNavGlyph.messages,
                                              color: _msgs,
                                            ),
                                          ),
                                        ),
                                        label: 'Сообщения',
                                      ),
                                      NavigationDestination(
                                        icon: _dotIcon(
                                          _animatedNavIcon(
                                            index: 4,
                                            icon: _navIcon(
                                              AttaBottomNavGlyph.profile,
                                            ),
                                          ),
                                          hasAdminAlert,
                                        ),
                                        selectedIcon: _dotIcon(
                                          _animatedNavIcon(
                                            index: 4,
                                            icon: _navIcon(
                                              AttaBottomNavGlyph.profile,
                                              color: _profile,
                                            ),
                                          ),
                                          hasAdminAlert,
                                        ),
                                        label: 'Профиль',
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                );
              },
            );
          },
        );
      },
    );
    return Scaffold(
      extendBody: !wideWeb,
      appBar: wideWeb
          ? PreferredSize(
              preferredSize: Size.fromHeight(compactWeb ? 48 : 60),
              child: SafeArea(
                bottom: false,
                child: SizedBox(
                  height: compactWeb ? 48 : 60,
                  child: navigation,
                ),
              ),
            )
          : null,
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: wideWeb
                ? WebMarketplaceLayout.maxContentWidth
                : double.infinity,
          ),
          child: IndexedStack(
            index: _i,
            children: List<Widget>.generate(5, (index) {
              if (!_visitedTabs.contains(index)) {
                return const SizedBox.shrink();
              }
              return _buildPage(index);
            }),
          ),
        ),
      ),
      bottomNavigationBar: wideWeb ? null : navigation,
    );
  }
}

class _SlidingGlassNavigation extends StatelessWidget {
  const _SlidingGlassNavigation({required this.bar});

  final NavigationBar bar;

  @override
  Widget build(BuildContext context) {
    final direction = Directionality.of(context) == TextDirection.rtl ? -1 : 1;
    return Stack(
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: FractionallySizedBox(
                widthFactor: 1 / bar.destinations.length,
                heightFactor: 1,
                child: AnimatedSlide(
                  offset: Offset((direction * bar.selectedIndex).toDouble(), 0),
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 400),
                  curve: Curves.easeInOutSine,
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
                    child: RepaintBoundary(
                      child: DecoratedBox(
                        key: const ValueKey('bottom_navigation_capsule'),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(24),
                          color: Colors.black,
                          border: Border.all(
                              color: const Color(0x55FFFFFF), width: 0.8),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        bar,
      ],
    );
  }
}

class _WebAppPromoDialog extends StatelessWidget {
  const _WebAppPromoDialog();

  Future<void> _openStore(String url) async {
    markWebAppPromoDismissed();
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }

  void _close(BuildContext context) {
    markWebAppPromoDismissed();
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final platform = currentWebMobilePlatform();
    final showAppStore = platform != WebMobilePlatform.android;
    final showGooglePlay = platform != WebMobilePlatform.ios;
    return PopScope(
      onPopInvokedWithResult: (_, __) => markWebAppPromoDismissed(),
      child: AlertDialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        titlePadding: const EdgeInsets.fromLTRB(24, 18, 8, 0),
        contentPadding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
        actionsPadding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        title: Row(
          children: [
            Expanded(
              child: Text(
                'Атта удобнее в приложении',
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Закрыть',
              onPressed: () => _close(context),
              icon: const Icon(Icons.close),
            ),
          ],
        ),
        content: const Text(
          'Скачайте приложение или продолжайте пользоваться Атта в браузере.',
        ),
        actions: [
          if (showAppStore)
            TextButton.icon(
              onPressed: () => _openStore(webAppPromoAppStoreUrl),
              icon: const Icon(Icons.apple),
              label: const Text('Загрузить в App Store'),
            ),
          if (showGooglePlay)
            TextButton.icon(
              onPressed: () => _openStore(webAppPromoGooglePlayUrl),
              icon: const Icon(Icons.shop),
              label: const Text('Загрузить в Google Play'),
            ),
          FilledButton(
            onPressed: () => _close(context),
            child: const Text('Продолжить в браузере'),
          ),
        ],
      ),
    );
  }
}
