import 'package:atta/src/widgets/atta_bottom_nav_icon.dart';
import 'dart:async';

import 'package:atta/src/features/home/main_shell.dart';
import 'package:atta/src/features/home/home_screen.dart';
import 'package:atta/src/services/admin_service.dart';
import 'package:atta/src/services/auth_service.dart';
import 'package:atta/src/services/chat_service.dart';
import 'package:atta/src/services/main_shell_controller.dart';
import 'package:atta/src/services/notifications_service.dart';
import 'package:atta/src/services/presence_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('startup does not eagerly build private tabs', (tester) async {
    final buildCounts = <int, int>{};

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<AuthService>.value(value: _FakeAuthService()),
          Provider<ChatService>.value(value: _FakeChatService()),
          Provider<AdminService>.value(value: _FakeAdminService()),
          Provider<NotificationsService>.value(
            value: _FakeNotificationsService(),
          ),
          Provider<PresenceService>.value(value: _FakePresenceService()),
          ChangeNotifierProvider<MainShellController>(
            create: (_) => MainShellController(),
          ),
        ],
        child: MaterialApp(
          home: MainShell(
            pageBuilder: (index, controller) {
              buildCounts[index] = (buildCounts[index] ?? 0) + 1;
              return Text('page:$index', textDirection: TextDirection.ltr);
            },
          ),
        ),
      ),
    );

    await tester.pump();

    expect(find.text('page:0'), findsOneWidget);
    expect(find.text('page:1'), findsNothing);
    expect(find.text('page:2'), findsNothing);
    expect(find.text('page:3'), findsNothing);
    expect(find.text('page:4'), findsNothing);
    expect(buildCounts, {0: 1});

    await tester.tap(find.text('Избранное'));
    await tester.pump();

    expect(find.text('page:1'), findsOneWidget);
    expect(buildCounts[1], 1);
    expect(buildCounts.containsKey(2), isFalse);
    expect(buildCounts.containsKey(3), isFalse);
    expect(buildCounts.containsKey(4), isFalse);
  });

  testWidgets('bottom navigation uses clipped clear glass in light theme',
      (tester) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<AuthService>.value(value: _FakeAuthService()),
          Provider<ChatService>.value(value: _FakeChatService()),
          Provider<AdminService>.value(value: _FakeAdminService()),
          Provider<NotificationsService>.value(
            value: _FakeNotificationsService(),
          ),
          Provider<PresenceService>.value(value: _FakePresenceService()),
          ChangeNotifierProvider<MainShellController>(
            create: (_) => MainShellController(),
          ),
        ],
        child: MaterialApp(
          home: MainShell(
            pageBuilder: (index, controller) =>
                Text('page:$index', textDirection: TextDirection.ltr),
          ),
        ),
      ),
    );
    await tester.pump();

    final navigationTheme = tester.widget<NavigationBarTheme>(
      find.byType(NavigationBarTheme),
    );
    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
    final navigationSurface = tester.widget<ClipRRect>(
      find.byKey(const Key('main_shell_bottom_navigation_surface')),
    );
    final navigationSafeArea = tester.widget<SafeArea>(
      find.byKey(const Key('main_shell_bottom_navigation_safe_area')),
    );
    final navigationGlass = tester.widget<DecoratedBox>(
      find.byKey(const Key('main_shell_bottom_navigation_glass')),
    );
    final glassDecoration = navigationGlass.decoration as BoxDecoration;

    expect(scaffold.extendBody, isTrue);
    expect(navigationSafeArea.top, isFalse);
    expect(
      navigationSafeArea.minimum,
      const EdgeInsets.fromLTRB(8, 0, 8, 8),
    );
    expect(
      find.ancestor(
        of: find.byKey(const Key('main_shell_bottom_navigation_surface')),
        matching: find.byKey(
          const Key('main_shell_bottom_navigation_safe_area'),
        ),
      ),
      findsOneWidget,
    );
    expect(
      navigationSurface.borderRadius,
      const BorderRadius.all(Radius.circular(28)),
    );
    expect(
      find.byKey(const Key('main_shell_bottom_navigation_static_glass')),
      findsOneWidget,
    );
    expect(
      glassDecoration.color,
      const Color(0xFF080D14).withValues(alpha: 0.50),
    );
    expect(
      glassDecoration.border,
      Border.all(
        color: Colors.white.withValues(alpha: 0.24),
        width: 0.8,
      ),
    );
    expect(navigationTheme.data.backgroundColor, Colors.transparent);
    expect(navigationTheme.data.height, 58);
    expect(navigationTheme.data.indicatorColor, Colors.transparent);
    expect(
      navigationTheme.data.labelTextStyle
          ?.resolve({WidgetState.selected})?.color,
      Colors.white,
    );
    expect(
      navigationTheme.data.labelTextStyle?.resolve(<WidgetState>{})?.color,
      Colors.white.withValues(alpha: 0.82),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('bottom navigation keeps clear glass in dark theme',
      (tester) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<AuthService>.value(value: _FakeAuthService()),
          Provider<ChatService>.value(value: _FakeChatService()),
          Provider<AdminService>.value(value: _FakeAdminService()),
          Provider<NotificationsService>.value(
            value: _FakeNotificationsService(),
          ),
          Provider<PresenceService>.value(value: _FakePresenceService()),
          ChangeNotifierProvider<MainShellController>(
            create: (_) => MainShellController(),
          ),
        ],
        child: MaterialApp(
          theme: ThemeData.light(),
          darkTheme: ThemeData.dark(),
          themeMode: ThemeMode.dark,
          home: MainShell(
            pageBuilder: (index, controller) =>
                Text('page:$index', textDirection: TextDirection.ltr),
          ),
        ),
      ),
    );
    await tester.pump();

    final navigationGlass = tester.widget<DecoratedBox>(
      find.byKey(const Key('main_shell_bottom_navigation_glass')),
    );
    final glassDecoration = navigationGlass.decoration as BoxDecoration;

    expect(
      glassDecoration.color,
      const Color(0xFF05080D).withValues(alpha: 0.30),
    );
    expect(
      find.byKey(const Key('main_shell_bottom_navigation_static_glass')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('selected bottom navigation icon scales without moving layout',
      (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<AuthService>.value(value: _FakeAuthService()),
          Provider<ChatService>.value(value: _FakeChatService()),
          Provider<AdminService>.value(value: _FakeAdminService()),
          Provider<NotificationsService>.value(
            value: _FakeNotificationsService(),
          ),
          Provider<PresenceService>.value(value: _FakePresenceService()),
          ChangeNotifierProvider<MainShellController>(
            create: (_) => MainShellController(),
          ),
        ],
        child: MaterialApp(
          home: MainShell(
            pageBuilder: (index, controller) =>
                Text('page:$index', textDirection: TextDirection.ltr),
          ),
        ),
      ),
    );
    await tester.pump();

    Finder iconsFor(AttaBottomNavGlyph glyph) => find.byWidgetPredicate(
          (widget) => widget is AttaBottomNavIcon && widget.glyph == glyph,
        );
    List<AnimatedScale> scalesFor(AttaBottomNavGlyph glyph) => tester
        .widgetList<AnimatedScale>(find.byType(AnimatedScale))
        .where((scale) =>
            scale.child is AttaBottomNavIcon &&
            (scale.child as AttaBottomNavIcon).glyph == glyph)
        .toList();

    const search = AttaBottomNavGlyph.search;
    const favorites = AttaBottomNavGlyph.favorites;
    expect(scalesFor(search), isNotEmpty);
    expect(
        scalesFor(search).every((scale) {
          final icon = scale.child as AttaBottomNavIcon;
          return icon.color == Colors.blue &&
          icon.size < 24 &&
              scale.scale == 1.15 &&
              scale.duration == const Duration(milliseconds: 220) &&
              scale.curve == Curves.easeOutCubic;
        }),
        isTrue);
    expect(scalesFor(favorites).every((scale) => scale.scale == 1), isTrue);
    final searchCenterBefore = tester.getCenter(iconsFor(search).first);
    final favoriteCenterBefore = tester.getCenter(iconsFor(favorites).first);

    await tester.tap(find.text('Избранное'));
    await tester.pump();

    expect(scalesFor(search).every((scale) => scale.scale == 1), isTrue);
    expect(
        scalesFor(search).every((scale) =>
            (scale.child as AttaBottomNavIcon).color == Colors.white),
        isTrue);
    expect(
        scalesFor(favorites).any((scale) =>
            scale.scale == 1.15 &&
            (scale.child as AttaBottomNavIcon).color == Colors.red),
        isTrue);
    expect(tester.getCenter(iconsFor(search).first), searchCenterBefore);
    expect(tester.getCenter(iconsFor(favorites).first), favoriteCenterBefore);

    await tester.pump(const Duration(milliseconds: 220));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'search tab preserves feed position when reselected from another tab',
      (tester) async {
    var scrollToTopCalls = 0;

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<AuthService>.value(value: _FakeAuthService()),
          Provider<ChatService>.value(value: _FakeChatService()),
          Provider<AdminService>.value(value: _FakeAdminService()),
          Provider<NotificationsService>.value(
            value: _FakeNotificationsService(),
          ),
          Provider<PresenceService>.value(value: _FakePresenceService()),
          ChangeNotifierProvider<MainShellController>(
            create: (_) => MainShellController(),
          ),
        ],
        child: MaterialApp(
          home: MainShell(
            pageBuilder: (index, controller) {
              if (index == 0) {
                return _HomeTabProbe(
                  controller: controller,
                  onScrollToTop: () => scrollToTopCalls++,
                );
              }
              return Text('page:$index', textDirection: TextDirection.ltr);
            },
          ),
        ),
      ),
    );

    await tester.pump();

    await tester.tap(find.text('Избранное'));
    await tester.pump();
    await tester.tap(find.text('Поиск'));
    await tester.pump();

    expect(scrollToTopCalls, 0);

    await tester.tap(find.text('Поиск'));
    await tester.pump();

    expect(scrollToTopCalls, 1);
  });
}

class _HomeTabProbe extends StatefulWidget {
  const _HomeTabProbe({
    required this.controller,
    required this.onScrollToTop,
  });

  final HomeTabController controller;
  final VoidCallback onScrollToTop;

  @override
  State<_HomeTabProbe> createState() => _HomeTabProbeState();
}

class _HomeTabProbeState extends State<_HomeTabProbe> {
  @override
  void initState() {
    super.initState();
    widget.controller.attach(scrollToTop: widget.onScrollToTop);
  }

  @override
  void didUpdateWidget(covariant _HomeTabProbe oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller ||
        oldWidget.onScrollToTop != widget.onScrollToTop) {
      oldWidget.controller.detach();
      widget.controller.attach(scrollToTop: widget.onScrollToTop);
    }
  }

  @override
  void dispose() {
    widget.controller.detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return const Text('page:0', textDirection: TextDirection.ltr);
  }
}

class _FakeAuthService extends AuthService {
  @override
  AuthUser? get currentUser => const AuthUser(uid: 'user-1');

  @override
  bool get isAuthenticated => true;
}

class _FakeChatService extends ChatService {
  @override
  Stream<int> streamUnreadTotal(String uid) => Stream<int>.value(0);
}

class _FakeAdminService extends AdminService {
  @override
  Stream<bool> streamIsAdmin(String uid) => Stream<bool>.value(false);

  @override
  Stream<bool> streamNeedsAttention({bool refreshOnListen = false}) =>
      Stream<bool>.value(false);
}

class _FakeNotificationsService extends NotificationsService {
  @override
  Stream<int> streamUnreadSavedSearchCount(String userId) =>
      Stream<int>.value(0);
}

class _FakePresenceService extends PresenceService {
  @override
  Future<void> setOnline({
    required String uid,
    required bool isOnline,
  }) async {}

  @override
  Future<void> heartbeat(String uid) async {}
}
