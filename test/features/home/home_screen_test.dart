import 'package:atta/src/widgets/listing_promotion_badges.dart';
import 'dart:async';
import 'dart:convert';

import 'package:atta/src/app.dart';
import 'package:atta/src/features/home/home_screen.dart';
import 'package:atta/src/features/listings/vip_showcase_screen.dart';
import 'package:atta/src/features/showcase/showcase_all_screen.dart';
import 'package:atta/src/features/listings/listing_detail_screen.dart';
import 'package:atta/src/models/wallet.dart';
import 'package:atta/src/services/admin_service.dart';
import 'package:atta/src/services/chat_service.dart';
import 'package:atta/src/services/presence_service.dart';
import 'package:atta/src/services/wallet_service.dart';
import 'package:atta/src/constants/categories.dart';
import 'package:atta/src/models/showcase_item.dart';
import 'package:atta/src/models/feed_ad.dart';
import 'package:atta/src/models/listing.dart';
import 'package:atta/src/models/top_banner.dart';
import 'package:atta/src/services/auth_service.dart';
import 'package:atta/src/services/favorites_service.dart';
import 'package:atta/src/services/feed_ads_service.dart';
import 'package:atta/src/services/listing_history_service.dart';
import 'package:atta/src/services/listings_service.dart';
import 'package:atta/src/services/notifications_service.dart';
import 'package:atta/src/services/reviews_service.dart';
import 'package:atta/src/services/saved_search_service.dart';
import 'package:atta/src/services/showcase_service.dart';
import 'package:atta/src/services/top_banners_service.dart';
import 'package:atta/src/theme/soft_shadows.dart';
import 'package:atta/src/widgets/atta_bottom_nav_icon.dart';
import 'package:atta/src/widgets/atta_cool_surface.dart';
import 'package:atta/src/widgets/feed_ad_banner.dart';
import 'package:atta/src/widgets/listing_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets('home header uses the search icon in both themes',
      (tester) async {
    final listings = _FakeListingsService(
      onGetListingsPage: (_) async => const ListingsFeedPage(
        items: <Listing>[],
        hasMore: false,
      ),
    );

    await tester.pumpWidget(
      _buildHomeTestApp(
        listings: listings,
        showcase: _FakeShowcaseService(items: const <ShowcaseItem>[]),
      ),
    );
    await tester.pumpAndSettle();

    final searchButton = find.byTooltip('Поиск');
    final searchIcon = find.descendant(
      of: searchButton,
      matching: find.byType(AttaBottomNavIcon),
    );
    final lightSearchIcon = tester.widget<AttaBottomNavIcon>(searchIcon);
    expect(lightSearchIcon.glyph, AttaBottomNavGlyph.search);
    expect(lightSearchIcon.strokeWidth, 2.7);
    expect(lightSearchIcon.color, Colors.white);
    expect(lightSearchIcon.size, 27);
    expect(tester.getSize(searchButton).width,
        greaterThan(tester.getSize(find.byTooltip('Уведомления')).width));
    expect(find.byType(TextField), findsNothing);
    expect(find.byTooltip('Фильтры'), findsNothing);
    expect(find.byTooltip('Добавить'), findsNothing);
    expect(find.byTooltip('Уведомления'), findsOneWidget);
    expect(find.byIcon(Icons.apps_rounded), findsNothing);
    expect(find.byIcon(Icons.directions_car_rounded), findsOneWidget);
    final allCategoryText = tester.widget<Text>(
      find.descendant(
        of: find.widgetWithText(ChoiceChip, 'Все'),
        matching: find.text('Все'),
      ),
    );
    final carCategoryText = tester.widget<Text>(
      find.descendant(
        of: find.widgetWithText(ChoiceChip, 'Авто'),
        matching: find.text('Авто'),
      ),
    );
    final carCategoryChip = tester.widget<ChoiceChip>(
      find.widgetWithText(ChoiceChip, 'Авто'),
    );
    expect(allCategoryText.style?.fontWeight, FontWeight.w600);
    expect(carCategoryText.style?.fontWeight, FontWeight.w400);
    expect(carCategoryChip.backgroundColor, Colors.white);
    expect(
      tester
          .widgetList<DecoratedBox>(
            find.ancestor(
              of: find.widgetWithText(ChoiceChip, 'Все'),
              matching: find.byType(DecoratedBox),
            ),
          )
          .map((widget) => widget.decoration)
          .whereType<BoxDecoration>()
          .any(
            (decoration) =>
                decoration.boxShadow?.any(
                  (shadow) => shadow.color == const Color(0x38547CA5),
                ) ==
                true,
          ),
      isFalse,
    );
    expect(
      tester
          .widgetList<DecoratedBox>(
            find.ancestor(
              of: find.widgetWithText(ChoiceChip, 'Авто'),
              matching: find.byType(DecoratedBox),
            ),
          )
          .map((widget) => widget.decoration)
          .whereType<BoxDecoration>()
          .any(
        (decoration) {
          final shadows = decoration.boxShadow;
          return shadows?.length == 1 &&
              shadows!.single.color == const Color(0x24547CA5) &&
              shadows.single.blurRadius == 6 &&
              shadows.single.spreadRadius == -0.5 &&
              shadows.single.offset == const Offset(0, 2);
        },
      ),
      isFalse,
    );
    expect(
      find.ancestor(
        of: find.widgetWithText(ChoiceChip, 'Авто'),
        matching: find.byType(AttaRoundedCornerShadowSupport),
      ),
      findsNothing,
    );
    expect(
      find.ancestor(
        of: find.widgetWithText(ChoiceChip, 'Все'),
        matching: find.byType(AttaRoundedCornerShadowSupport),
      ),
      findsNothing,
    );

    await tester.pumpWidget(
      _buildHomeTestApp(
        listings: listings,
        showcase: _FakeShowcaseService(items: const <ShowcaseItem>[]),
        themeMode: ThemeMode.dark,
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.widget<AttaBottomNavIcon>(searchIcon).color, Colors.white);
    expect(find.byType(TextField), findsNothing);
    final darkCarCategoryChip = tester.widget<ChoiceChip>(
      find.widgetWithText(ChoiceChip, 'Авто'),
    );
    expect(darkCarCategoryChip.backgroundColor, const Color(0xFF000000));
    final darkHomeScaffold =
        tester.widget<Scaffold>(find.byType(Scaffold).first);
    expect(darkHomeScaffold.backgroundColor, const Color(0xFF080C12));

    await tester.tap(searchButton);
    await tester.pumpAndSettle();
    final searchField = find.byKey(const ValueKey('home_suggestions_field'));
    final field = tester.widget<TextField>(searchField);
    final colors = Theme.of(tester.element(searchField)).colorScheme;
    expect(
      field.decoration?.fillColor,
      Color.alphaBlend(colors.onSurface.withValues(alpha: 0.12), colors.surface),
    );
    await tester.enterText(searchField, 'MacBook');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(find.text('Подсказок нет. Попробуйте уточнить запрос.'), findsOneWidget);
    await tester.tap(find.text('Искать по запросу'));
    await tester.pumpAndSettle();
    expect(find.text('Ничего не найдено'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('suggestions rank matches, tolerate a typo and fix keyboard layout',
      (tester) async {
    final listings = _FakeListingsService(
      onGetListingsPage: (request) async => ListingsFeedPage(
        items: ['Macbok', 'макбук'].contains(request.search)
            ? [
                _listing(id: 'stroller', title: 'Коляска'),
                _listing(id: 'mac-1', title: 'Ноутбук MacBook Air'),
                _listing(id: 'mac-2', title: 'MacBook'),
                for (var index = 0; index < 6; index++)
                  _listing(id: 'mac-pro-$index', title: 'MacBook Pro $index'),
              ]
            : [],
        hasMore: false,
      ),
    );
    await tester.pumpWidget(_buildHomeTestApp(listings: listings));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Поиск'));
    await tester.pumpAndSettle();
    final field = find.byKey(const ValueKey('home_suggestions_field'));

    await tester.enterText(field, 'Macbok');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(find.text('MacBook'), findsOneWidget);
    expect(find.text('Коляска'), findsNothing);
    expect(find.text('MacBook Pro 5'), findsNothing);

    await tester.enterText(field, 'vfr,er');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(listings.requests.last.search, 'макбук');
    expect(find.text('MacBook'), findsOneWidget);
    expect(find.text('Коляска'), findsNothing);
  });

  testWidgets('home suggestion opens matching category results on one tap',
      (tester) async {
    final listings = _FakeListingsService(
      onGetListingsPage: (request) async {
        if (request.search == 'той' || request.search == 'Toyota Camry') {
          return ListingsFeedPage(
            items: <Listing>[
              _listing(
                id: 'toyota-camry',
                title: 'Toyota Camry',
                category: 'Авто',
              ),
            ],
            hasMore: false,
          );
        }
        return const ListingsFeedPage(items: <Listing>[], hasMore: false);
      },
    );
    await tester.pumpWidget(_buildHomeTestApp(listings: listings));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Поиск'));
    await tester.pumpAndSettle();
    expect(
        find.byKey(const ValueKey('home_suggestions_field')), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('home_suggestions_field')),
      'той',
    );
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Toyota Camry').last);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('home_suggestions_field')), findsNothing);
    expect(find.text('Результаты поиска'), findsOneWidget);
    expect(listings.requests.last.search, 'Toyota Camry');
    expect(listings.requests.last.category, 'Авто');

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Результаты поиска'), findsNothing);
    await tester.tap(find.byTooltip('Поиск'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(
        find.byKey(const ValueKey('home_suggestions_field')),
      ).controller?.text,
      isEmpty,
    );
    expect(find.text('Недавние поиски'), findsOneWidget);
    expect(find.text('Toyota Camry'), findsOneWidget);
    await tester.tap(find.text('Toyota Camry'));
    await tester.pumpAndSettle();
    expect(find.text('Результаты поиска'), findsOneWidget);
    expect(listings.requests.last.search, 'Toyota Camry');
    expect(listings.requests.last.category, 'Авто');
    await tester.pump(const Duration(milliseconds: 1100));
    expect(listings.recordedSearches, ['Toyota Camry', 'Toyota Camry']);
  });

  testWidgets('home filters use soft surfaces without decorative outlines',
      (tester) async {
    final listings = _FakeListingsService(
      onGetListingsPage: (_) async => const ListingsFeedPage(
        items: <Listing>[],
        hasMore: false,
      ),
    );

    await tester.pumpWidget(
      _buildHomeTestApp(
        listings: listings,
        showcase: _FakeShowcaseService(items: const <ShowcaseItem>[]),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Поиск'));
    await tester.pumpAndSettle();
    final field = find.byKey(const ValueKey('home_suggestions_field'));
    final filtersButton = find.byTooltip('Фильтры');
    expect(tester.getRect(filtersButton).left,
        greaterThanOrEqualTo(tester.getRect(field).right));
    await tester.enterText(field, 'Toyota');
    await tester.tap(find.byTooltip('Фильтры'));
    await tester.pumpAndSettle();

    expect(find.text('Фильтры'), findsOneWidget);
    final categoryDecorator = tester.widget<InputDecorator>(
      find.ancestor(
        of: find.text('Все категории'),
        matching: find.byType(InputDecorator),
      ),
    );
    expect(categoryDecorator.decoration.border, InputBorder.none);
    expect(categoryDecorator.decoration.enabledBorder, InputBorder.none);
    expect(
      tester
          .widgetList<DecoratedBox>(
            find.ancestor(
              of: find.text('Все категории'),
              matching: find.byType(DecoratedBox),
            ),
          )
          .map((widget) => widget.decoration)
          .whereType<BoxDecoration>()
          .any(
            (decoration) =>
                decoration.boxShadow?.length == 3 &&
                decoration.boxShadow?.first.color == const Color(0x38547CA5),
          ),
      isTrue,
    );

    for (final field in tester.widgetList<TextField>(find.byType(TextField))) {
      expect(field.decoration?.border, InputBorder.none);
      expect(field.decoration?.enabledBorder, InputBorder.none);
    }
    await tester.tap(find.text('Все категории'));
    await tester.pumpAndSettle();
    final autoOption = find.widgetWithText(ListTile, 'Авто');
    expect(
      find.descendant(
        of: autoOption,
        matching: find.byIcon(Icons.directions_car_rounded),
      ),
      findsOneWidget,
    );
    await tester.tap(autoOption);
    await tester.pumpAndSettle();
    expect(find.text('Авто'), findsOneWidget);
    await tester.tap(find.text('Показать результаты'));
    await tester.pumpAndSettle();

    expect(find.text('Результаты поиска'), findsOneWidget);
    expect(listings.requests.last.search, 'Toyota');
    expect(listings.requests.last.category, 'Авто');

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).controller?.text, 'Toyota');

    expect(tester.takeException(), isNull);
  });

  testWidgets('where search aligns like Home and uses iOS switch',
      (tester) async {
    await tester.pumpWidget(
      _buildHomeTestApp(
        listings: _FakeListingsService(
          onGetListingsPage: (_) async => const ListingsFeedPage(
            items: <Listing>[],
            hasMore: false,
          ),
        ),
        showcase: _FakeShowcaseService(items: const <ShowcaseItem>[]),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Поиск'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Фильтры'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Где искать'));
    await tester.tap(find.text('Где искать'));
    await tester.pumpAndSettle();

    var field = tester.widget<TextField>(
      find.widgetWithText(TextField, 'Например: Москва'),
    );
    expect(field.textAlign, TextAlign.start);
    expect(field.textAlignVertical, TextAlignVertical.center);
    expect(field.decoration?.contentPadding, EdgeInsets.zero);
    expect(find.byType(AttaIosSwitchTheme), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextField, 'Например: Москва'),
      'Грозный',
    );
    await tester.pump();
    field = tester.widget<TextField>(
      find.widgetWithText(TextField, 'Например: Москва'),
    );
    expect(field.textAlign, TextAlign.start);
    expect(field.textAlignVertical, TextAlignVertical.center);
  });

  testWidgets('home uses cool light surface and optimized listing card shadow',
      (tester) async {
    final listings = _FakeListingsService(
      onGetListingsPage: (_) async => ListingsFeedPage(
        items: <Listing>[
          _listing(id: 'white-card', title: 'Белая карточка'),
        ],
        hasMore: false,
      ),
    );

    await tester.pumpWidget(
      _buildHomeTestApp(
        listings: listings,
        showcase: _FakeShowcaseService(items: const <ShowcaseItem>[]),
      ),
    );
    await tester.pumpAndSettle();

    final homeScaffold = tester.widget<Scaffold>(find.byType(Scaffold).first);
    expect(homeScaffold.backgroundColor, const Color(0xFFF5F8FC));

    final cardFinder = find.byType(ListingCard);
    expect(cardFinder, findsOneWidget);
    final cardMaterial = tester.widget<Material>(
      find.descendant(of: cardFinder, matching: find.byType(Material)).first,
    );
    expect(cardMaterial.color, Colors.white);
    expect(
      find.descendant(
        of: cardFinder,
        matching: find.byType(AttaRoundedCornerShadowSupport),
      ),
      findsNothing,
    );
    expect(
      tester
          .widgetList<DecoratedBox>(
            find.descendant(
              of: cardFinder,
              matching: find.byType(DecoratedBox),
            ),
          )
          .map((widget) => widget.decoration)
          .whereType<BoxDecoration>()
          .any(
            (decoration) =>
                decoration.boxShadow?.any(
                  (shadow) => shadow.color == const Color(0x24547CA5),
                ) ==
                true,
          ),
      isFalse,
    );

    await tester.pumpWidget(
      _buildHomeTestApp(
        listings: listings,
        showcase: _FakeShowcaseService(items: const <ShowcaseItem>[]),
        themeMode: ThemeMode.dark,
      ),
    );
    await tester.pumpAndSettle();

    final darkCardFinder = find.byType(ListingCard);
    final darkCardMaterial = tester.widget<Material>(
      find
          .descendant(
            of: darkCardFinder,
            matching: find.byType(Material),
          )
          .first,
    );
    expect(darkCardMaterial.color, const Color(0xFF000000));
    expect(
      tester
          .widgetList<DecoratedBox>(
            find.descendant(
              of: darkCardFinder,
              matching: find.byType(DecoratedBox),
            ),
          )
          .map((widget) => widget.decoration)
          .whereType<BoxDecoration>()
          .any(
            (decoration) =>
                decoration.boxShadow?.length == 1 &&
                decoration.boxShadow?.first.color == const Color(0x40547CA5),
          ),
      isFalse,
    );
  });

  testWidgets('home feed keeps exact scroll position after app resume',
      (tester) async {
    final listings = _FakeListingsService(
      onGetListingsPage: (_) async => ListingsFeedPage(
        items: List<Listing>.generate(
          80,
          (index) => _listing(
            id: 'resume-listing-$index',
            title: 'Объявление $index',
          ),
        ),
        hasMore: false,
      ),
    );

    await tester.pumpWidget(
      _buildHomeTestApp(
        listings: listings,
        showcase: _FakeShowcaseService(items: const <ShowcaseItem>[]),
      ),
    );
    await tester.pumpAndSettle();

    await tester.drag(
      find.byType(CustomScrollView),
      const Offset(0, -2400),
    );
    await tester.pumpAndSettle();

    final feed = tester.widget<CustomScrollView>(find.byType(CustomScrollView));
    final beforeResume = feed.controller!.offset;
    expect(beforeResume, greaterThan(0));
    expect(listings.requests, hasLength(1));

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(seconds: 1));

    expect(listings.requests, hasLength(1));
    expect(feed.controller!.offset, closeTo(beforeResume, 0.01));
  });

  testWidgets(
    'home feed loads next page near bottom and does not duplicate showcase or listings',
    (tester) async {
      final showcase = _FakeShowcaseService();
      final listings = _FakeListingsService(
        onGetListingsPage: (request) async {
          if (request.cursor == null) {
            return ListingsFeedPage(
              items: List<Listing>.generate(
                20,
                (index) => _listing(
                  id: 'listing-$index',
                  title: index == 19 ? 'Дубль' : 'Товар $index',
                ),
              ),
              hasMore: true,
              nextCursor: 'cursor-1',
            );
          }
          return ListingsFeedPage(
            items: <Listing>[
              _listing(id: 'listing-19', title: 'Дубль'),
              for (var index = 20; index <= 28; index++)
                _listing(id: 'listing-$index', title: 'Товар $index'),
            ],
            hasMore: false,
            nextCursor: null,
          );
        },
      );

      await tester.pumpWidget(
        _buildHomeTestApp(
          listings: listings,
          showcase: showcase,
        ),
      );
      await tester.pump();
      await tester.pumpAndSettle();

      expect(listings.requests.length, 1);

      await tester.fling(
        find.byType(CustomScrollView),
        const Offset(0, -8000),
        20000,
      );
      await tester.pump();
      await tester.pumpAndSettle();

      expect(listings.requests.length, 2);
      expect(listings.requests.last.cursor, 'cursor-1');
      expect(listings.requests.last.bumpRotation,
          listings.requests.first.bumpRotation);
      expect(showcase.homeShowcaseCalls, 1);
      expect(find.text('Дубль'), findsNothing);
      expect(find.text('Больше объявлений нет'), findsNothing);
    },
  );

  testWidgets(
    'home hides VIP showcase when there are no active VIP listings',
    (tester) async {
      final listings = _FakeListingsService(
        onGetListingsPage: (request) async => ListingsFeedPage(
          items: List<Listing>.generate(
            20,
            (index) => _listing(id: 'listing-$index', title: 'Товар $index'),
          ),
          hasMore: false,
          nextCursor: null,
        ),
      );

      await tester.pumpWidget(
        _buildHomeTestApp(
          listings: listings,
          showcase: _FakeShowcaseService(items: const <ShowcaseItem>[]),
        ),
      );
      await tester.pump();
      await tester.pumpAndSettle();

      expect(listings.vipRequests.single.limit, 10);
      expect(find.byKey(const ValueKey('home_vip_showcase_section')),
          findsNothing);
    },
  );

  testWidgets(
    'home inserts VIP showcase after the first 12 listing cards',
    (tester) async {
      final listings = _FakeListingsService(
        onGetListingsPage: (request) async => ListingsFeedPage(
          items: List<Listing>.generate(
            24,
            (index) => _listing(id: 'listing-$index', title: 'Товар $index'),
          ),
          hasMore: false,
          nextCursor: null,
        ),
        onGetVipListingsPage: (request) async => ListingsFeedPage(
          items: <Listing>[
            _listing(id: 'vip-1', title: 'VIP товар', hasVip: true),
          ],
          hasMore: false,
          nextCursor: null,
        ),
      );

      await tester.pumpWidget(
        _buildHomeTestApp(
          listings: listings,
          showcase: _FakeShowcaseService(items: const <ShowcaseItem>[]),
        ),
      );
      await tester.pump();
      await tester.pumpAndSettle();

      await _dragHomeUntilVisible(
        tester,
        find.byKey(const ValueKey('home_vip_showcase_section')),
      );
      await tester.pumpAndSettle();

      expect(find.text('VIP товар'), findsOneWidget);
      expect(find.byType(VipCrownTile), findsOneWidget);

      await _dragHomeUntilVisible(tester, find.text('Товар 12'));
      expect(find.text('Товар 12'), findsOneWidget);
    },
  );

  testWidgets(
    'home reuses VIP showcase after 40 more ordinary listings',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 20000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final listings = _FakeListingsService(
        onGetListingsPage: (_) async => ListingsFeedPage(
          items: List<Listing>.generate(
            60,
            (index) => _listing(id: 'listing-$index', title: 'Товар $index'),
          ),
          hasMore: false,
          nextCursor: null,
        ),
        onGetVipListingsPage: (_) async => ListingsFeedPage(
          items: <Listing>[
            _listing(id: 'vip-1', title: 'VIP товар', hasVip: true),
          ],
          hasMore: false,
          nextCursor: null,
        ),
      );

      await tester.pumpWidget(
        _buildHomeTestApp(
          listings: listings,
          showcase: _FakeShowcaseService(items: const <ShowcaseItem>[]),
        ),
      );
      await tester.pumpAndSettle();

      expect(listings.vipRequests, hasLength(1));

      expect(
        find.byKey(const ValueKey('home_vip_showcase_secondary_section')),
        findsOneWidget,
      );
      expect(listings.vipRequests, hasLength(1));
      final mountedGridCounts = tester
          .widgetList<SliverGrid>(find.byType(SliverGrid))
          .map((grid) => grid.delegate.estimatedChildCount)
          .toList();
      expect(mountedGridCounts, containsAllInOrder(<int?>[12, 40]));
    },
  );

  testWidgets(
    'second VIP showcase appears after pagination reaches 52 ordinary listings',
    (tester) async {
      final listings = _FakeListingsService(
        onGetListingsPage: (request) async {
          if (request.cursor == null) {
            return ListingsFeedPage(
              items: List<Listing>.generate(
                40,
                (index) =>
                    _listing(id: 'listing-$index', title: 'Товар $index'),
              ),
              hasMore: true,
              nextCursor: 'page-2',
            );
          }
          return ListingsFeedPage(
            items: List<Listing>.generate(
              20,
              (index) => _listing(
                id: 'listing-${index + 40}',
                title: 'Товар ${index + 40}',
              ),
            ),
            hasMore: false,
            nextCursor: null,
          );
        },
        onGetVipListingsPage: (_) async => ListingsFeedPage(
          items: <Listing>[
            _listing(id: 'vip-1', title: 'VIP товар', hasVip: true),
          ],
          hasMore: false,
          nextCursor: null,
        ),
      );

      await tester.pumpWidget(
        _buildHomeTestApp(
          listings: listings,
          showcase: _FakeShowcaseService(items: const <ShowcaseItem>[]),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('home_vip_showcase_secondary_section')),
        findsNothing,
      );

      final feedView =
          tester.widget<CustomScrollView>(find.byType(CustomScrollView));
      feedView.controller!
          .jumpTo(feedView.controller!.position.maxScrollExtent);
      await tester.pumpAndSettle();

      await tester.binding.setSurfaceSize(const Size(390, 20000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpAndSettle();

      expect(listings.requests, hasLength(2));
      expect(listings.vipRequests, hasLength(1));
      expect(
        find.byKey(const ValueKey('home_vip_showcase_secondary_section')),
        findsOneWidget,
      );
      final gridCounts = tester
          .widgetList<SliverGrid>(find.byType(SliverGrid))
          .map((grid) => grid.delegate.estimatedChildCount)
          .toList();
      expect(gridCounts, <int?>[12, 40, 8]);
    },
  );

  testWidgets('home VIP showcase uses graphite surface in dark mode',
      (tester) async {
    final listings = _FakeListingsService(
      onGetListingsPage: (_) async => ListingsFeedPage(
        items: List<Listing>.generate(
          20,
          (index) => _listing(id: 'listing-$index', title: 'Товар $index'),
        ),
        hasMore: false,
      ),
      onGetVipListingsPage: (_) async => ListingsFeedPage(
        items: <Listing>[
          _listing(id: 'vip-1', title: 'VIP товар', hasVip: true),
        ],
        hasMore: false,
      ),
    );

    await tester.pumpWidget(
      _buildHomeTestApp(
        listings: listings,
        themeMode: ThemeMode.dark,
      ),
    );
    await tester.pumpAndSettle();
    await _dragHomeUntilVisible(
      tester,
      find.byKey(const ValueKey('home_vip_showcase_surface')),
    );

    final surface = tester.widget<DecoratedBox>(
      find.byKey(const ValueKey('home_vip_showcase_surface')),
    );
    final decoration = surface.decoration as BoxDecoration;
    final gradient = decoration.gradient! as LinearGradient;

    expect(gradient.colors, const <Color>[
      Color(0xFF2B2F36),
      Color(0xFF1F2228),
    ]);
    expect(
      (decoration.border! as Border).top.color,
      const Color(0xFF536B97),
    );
  });

  testWidgets(
    'home VIP preview exposes eleventh item and all button opens VIP screen',
    (tester) async {
      final listings = _FakeListingsService(
        onGetListingsPage: (request) async => ListingsFeedPage(
          items: List<Listing>.generate(
            20,
            (index) => _listing(id: 'listing-$index', title: 'Товар $index'),
          ),
          hasMore: false,
          nextCursor: null,
        ),
        onGetVipListingsPage: (request) async => ListingsFeedPage(
          items: List<Listing>.generate(
            11,
            (index) => _listing(
              id: 'vip-$index',
              title: 'VIP $index',
              hasVip: true,
            ),
          ),
          hasMore: false,
          nextCursor: null,
        ),
      );

      await tester.pumpWidget(
        _buildHomeTestApp(
          listings: listings,
          showcase: _FakeShowcaseService(items: const <ShowcaseItem>[]),
        ),
      );
      await tester.pump();
      await tester.pumpAndSettle();

      expect(listings.vipRequests.single.limit, 10);

      await _dragHomeUntilVisible(
        tester,
        find.byKey(const ValueKey('home_vip_showcase_section')),
      );
      await tester.pumpAndSettle();

      await _scrollHomeVipUntilVisible(tester, find.text('VIP 10'));
      expect(find.text('VIP 10'), findsOneWidget);

      await tester.ensureVisible(find.text('Смотреть все').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Смотреть все').last);
      await tester.pumpAndSettle();

      expect(find.byType(VipShowcaseScreen), findsOneWidget);
    },
  );

  testWidgets(
    'home VIP preview loads next page while swiping horizontally',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1200, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final allVip = List<Listing>.generate(
        30,
        (index) => _listing(
          id: 'vip-$index',
          title: 'VIP $index',
          hasVip: true,
        ),
      );
      final listings = _FakeListingsService(
        onGetListingsPage: (request) async => ListingsFeedPage(
          items: List<Listing>.generate(
            12,
            (index) => _listing(id: 'listing-$index', title: 'Товар $index'),
          ),
          hasMore: false,
          nextCursor: null,
        ),
        onGetVipListingsPage: (request) async {
          if (request.cursor == 'vip-page-2') {
            return ListingsFeedPage(
              items: <Listing>[
                allVip[19],
                ...allVip.skip(20),
              ],
              hasMore: false,
              nextCursor: null,
            );
          }
          return ListingsFeedPage(
            items: allVip.take(20).toList(growable: false),
            hasMore: true,
            nextCursor: 'vip-page-2',
          );
        },
      );

      await tester.pumpWidget(
        _buildHomeTestApp(
          listings: listings,
          showcase: _FakeShowcaseService(items: const <ShowcaseItem>[]),
        ),
      );
      await tester.pump();
      await tester.pumpAndSettle();

      await _dragHomeUntilVisible(
        tester,
        find.byKey(const ValueKey('home_vip_showcase_section')),
      );
      await tester.pumpAndSettle();

      await _scrollHomeVipUntilVisible(tester, find.text('VIP 29'));

      expect(listings.vipRequests, hasLength(2));
      expect(listings.vipRequests.first.cursor, isNull);
      expect(listings.vipRequests.last.cursor, 'vip-page-2');
      expect(find.text('VIP 29'), findsOneWidget);
      expect(find.text('VIP duplicate'), findsNothing);
    },
  );

  testWidgets(
    'home VIP preview stops after last loaded VIP without looping',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1200, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final listings = _FakeListingsService(
        onGetListingsPage: (request) async => ListingsFeedPage(
          items: List<Listing>.generate(
            12,
            (index) => _listing(id: 'listing-$index', title: 'Товар $index'),
          ),
          hasMore: false,
          nextCursor: null,
        ),
        onGetVipListingsPage: (request) async => ListingsFeedPage(
          items: List<Listing>.generate(
            3,
            (index) => _listing(
              id: 'vip-$index',
              title: 'VIP $index',
              hasVip: true,
            ),
          ),
          hasMore: false,
          nextCursor: null,
        ),
      );

      await tester.pumpWidget(
        _buildHomeTestApp(
          listings: listings,
          showcase: _FakeShowcaseService(items: const <ShowcaseItem>[]),
        ),
      );
      await tester.pump();
      await tester.pumpAndSettle();

      await _dragHomeUntilVisible(
        tester,
        find.byKey(const ValueKey('home_vip_showcase_section')),
      );
      await tester.pumpAndSettle();

      await _dragHomeVip(tester, const Offset(-1400, 0));
      await tester.pumpAndSettle();

      expect(_homeVipListView(tester).semanticChildCount, 3);
      expect(find.byKey(const ValueKey('home_vip_card:3')), findsNothing);
    },
  );

  testWidgets(
    'home VIP preview keeps one VIP stable on pull to refresh',
    (tester) async {
      final listings = _FakeListingsService(
        onGetListingsPage: (request) async => ListingsFeedPage(
          items: List<Listing>.generate(
            12,
            (index) => _listing(id: 'listing-$index', title: 'Товар $index'),
          ),
          hasMore: false,
          nextCursor: null,
        ),
        onGetVipListingsPage: (request) async => ListingsFeedPage(
          items: <Listing>[
            _listing(id: 'vip-1', title: 'Единственный VIP', hasVip: true),
          ],
          hasMore: false,
          nextCursor: null,
        ),
      );

      await tester.pumpWidget(
        _buildHomeTestApp(
          listings: listings,
          showcase: _FakeShowcaseService(items: const <ShowcaseItem>[]),
        ),
      );
      await tester.pump();
      await tester.pumpAndSettle();

      await _dragHomeUntilVisible(
        tester,
        find.byKey(const ValueKey('home_vip_showcase_section')),
      );
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byKey(const ValueKey('home_vip_card:0')),
          matching: find.text('Единственный VIP'),
        ),
        findsOneWidget,
      );

      await _pullHomeToRefresh(tester);
      await _dragHomeUntilVisible(
        tester,
        find.byKey(const ValueKey('home_vip_showcase_section')),
      );
      await tester.pumpAndSettle();

      expect(listings.vipRequests.length, 2);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('home_vip_card:0')),
          matching: find.text('Единственный VIP'),
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'home VIP preview rotates active deduplicated pool on repeated refresh',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1200, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final listings = _FakeListingsService(
        onGetListingsPage: (request) async => ListingsFeedPage(
          items: List<Listing>.generate(
            12,
            (index) => _listing(id: 'listing-$index', title: 'Товар $index'),
          ),
          hasMore: false,
          nextCursor: null,
        ),
        onGetVipListingsPage: (request) async => ListingsFeedPage(
          items: <Listing>[
            for (var index = 0; index < 11; index += 1)
              _listing(id: 'vip-$index', title: 'VIP $index', hasVip: true),
            _listing(id: 'vip-0', title: 'VIP duplicate', hasVip: true),
            _listing(
              id: 'vip-inactive',
              title: 'VIP inactive',
              hasVip: true,
              vipStatus: 'expired',
            ),
          ],
          hasMore: false,
          nextCursor: null,
        ),
      );

      await tester.pumpWidget(
        _buildHomeTestApp(
          listings: listings,
          showcase: _FakeShowcaseService(items: const <ShowcaseItem>[]),
        ),
      );
      await tester.pump();
      await tester.pumpAndSettle();

      await _dragHomeUntilVisible(
        tester,
        find.byKey(const ValueKey('home_vip_showcase_section')),
      );
      await tester.pumpAndSettle();

      expect(_homeVipListView(tester).semanticChildCount, 11);
      expect(_homeVipCardHasTitle(0, 'VIP 0'), findsOneWidget);
      expect(find.text('VIP duplicate'), findsNothing);
      expect(find.text('VIP inactive'), findsNothing);

      await _pullHomeToRefresh(tester);
      await _dragHomeUntilVisible(
        tester,
        find.byKey(const ValueKey('home_vip_showcase_section')),
      );
      await tester.pumpAndSettle();

      expect(_homeVipListView(tester).semanticChildCount, 11);
      expect(_homeVipCardHasTitle(0, 'VIP 1'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const ValueKey('home_vip_card:0')));
      await tester.pumpAndSettle();
      await tester.drag(
        find
            .descendant(
              of: find.byKey(const ValueKey('home_vip_showcase_section')),
              matching: find.byType(ListView),
            )
            .last,
        const Offset(-1000, 0),
      );
      await tester.pumpAndSettle();
      expect(find.text('VIP 10'), findsOneWidget);
      expect(find.text('VIP duplicate'), findsNothing);
      expect(find.text('VIP inactive'), findsNothing);

      await tester.drag(
        find
            .descendant(
              of: find.byKey(const ValueKey('home_vip_showcase_section')),
              matching: find.byType(ListView),
            )
            .last,
        const Offset(1000, 0),
      );
      await tester.pumpAndSettle();

      await _pullHomeToRefresh(tester);
      await _dragHomeUntilVisible(
        tester,
        find.byKey(const ValueKey('home_vip_showcase_section')),
      );
      await tester.pumpAndSettle();

      expect(_homeVipCardHasTitle(0, 'VIP 2'), findsOneWidget);
      expect(listings.requests.where((request) => request.cursor == null),
          hasLength(3));
      expect(listings.vipRequests, hasLength(3));
      expect(
        listings.requests.where((request) => request.cursor != null),
        isEmpty,
      );
    },
  );

  testWidgets(
    'home keeps ordinary feed when VIP request fails',
    (tester) async {
      final listings = _FakeListingsService(
        onGetListingsPage: (request) async => ListingsFeedPage(
          items: <Listing>[_listing(id: 'listing-1', title: 'Обычный товар')],
          hasMore: false,
          nextCursor: null,
        ),
        onGetVipListingsPage: (request) async {
          throw StateError('vip unavailable');
        },
      );

      await tester.pumpWidget(
        _buildHomeTestApp(
          listings: listings,
          showcase: _FakeShowcaseService(items: const <ShowcaseItem>[]),
        ),
      );
      await tester.pump();
      await tester.pumpAndSettle();

      expect(find.text('Обычный товар'), findsOneWidget);
      expect(find.byType(ListingCard), findsOneWidget);
      expect(find.byKey(const ValueKey('home_vip_showcase_section')),
          findsNothing);
    },
  );

  testWidgets(
    'VIP showcase screen paginates and deduplicates listings',
    (tester) async {
      final listings = _FakeListingsService(
        onGetListingsPage: (request) async => const ListingsFeedPage(
          items: <Listing>[],
          hasMore: false,
          nextCursor: null,
        ),
        onGetVipListingsPage: (request) async {
          if (request.cursor == null) {
            return ListingsFeedPage(
              items: List<Listing>.generate(
                20,
                (index) => _listing(
                  id: 'vip-$index',
                  title: 'VIP $index',
                  hasVip: true,
                ),
              ),
              hasMore: true,
              nextCursor: 'vip-next',
            );
          }
          return ListingsFeedPage(
            items: <Listing>[
              _listing(id: 'vip-19', title: 'VIP duplicate', hasVip: true),
              _listing(id: 'vip-20', title: 'VIP 20', hasVip: true),
            ],
            hasMore: false,
            nextCursor: null,
          );
        },
      );

      await tester.pumpWidget(
        _buildVipScreenTestApp(listings: listings),
      );
      await tester.pump();
      await tester.pumpAndSettle();

      expect(listings.vipRequests.length, 1);
      expect(find.text('VIP 0'), findsOneWidget);

      await tester.fling(find.byType(GridView), const Offset(0, -8000), 20000);
      await tester.pump();
      await tester.pumpAndSettle();

      expect(listings.vipRequests.length, 2);
      expect(listings.vipRequests.last.cursor, 'vip-next');
      expect(find.text('VIP duplicate'), findsNothing);
      expect(find.text('VIP 20'), findsOneWidget);
    },
  );

  testWidgets(
    'VIP showcase screen reloads first page when category changes',
    (tester) async {
      final listings = _FakeListingsService(
        onGetListingsPage: (request) async => const ListingsFeedPage(
          items: <Listing>[],
          hasMore: false,
          nextCursor: null,
        ),
        onGetVipListingsPage: (request) async {
          if (request.category == 'Авто') {
            return ListingsFeedPage(
              items: <Listing>[
                _listing(
                  id: 'vip-auto',
                  title: 'VIP авто',
                  category: 'Авто',
                  hasVip: true,
                ),
              ],
              hasMore: true,
              nextCursor: 'auto-next',
            );
          }
          return ListingsFeedPage(
            items: <Listing>[
              _listing(id: 'vip-all', title: 'VIP все', hasVip: true),
            ],
            hasMore: true,
            nextCursor: 'all-next',
          );
        },
      );

      await tester.pumpWidget(
        _buildVipScreenTestApp(listings: listings),
      );
      await tester.pump();
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ChoiceChip, 'Авто'));
      await tester.pump();
      await tester.pumpAndSettle();

      expect(listings.vipRequests.length, 2);
      expect(listings.vipRequests.first.category, 'Все');
      expect(listings.vipRequests.last.category, 'Авто');
      expect(listings.vipRequests.last.cursor, isNull);
      expect(find.text('VIP все'), findsNothing);
      expect(find.text('VIP авто'), findsOneWidget);
    },
  );

  testWidgets(
    'home feed does not start repeated loadMore while page request is in flight',
    (tester) async {
      final secondPageCompleter = Completer<ListingsFeedPage>();
      final listings = _FakeListingsService(
        onGetListingsPage: (request) async {
          if (request.cursor == null) {
            return ListingsFeedPage(
              items: List<Listing>.generate(
                20,
                (index) => _listing(
                  id: 'listing-$index',
                  title: 'Товар $index',
                ),
              ),
              hasMore: true,
              nextCursor: 'cursor-1',
            );
          }
          return secondPageCompleter.future;
        },
      );

      await tester.pumpWidget(_buildHomeTestApp(listings: listings));
      await tester.pump();
      await tester.pumpAndSettle();

      await tester.fling(
        find.byType(CustomScrollView),
        const Offset(0, -8000),
        20000,
      );
      await tester.pump();
      await tester.fling(
        find.byType(CustomScrollView),
        const Offset(0, -1200),
        12000,
      );
      await tester.pump();

      expect(listings.requests.length, 2);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      secondPageCompleter.complete(
        ListingsFeedPage(
          items: <Listing>[
            _listing(id: 'listing-20', title: 'Товар 20'),
          ],
          hasMore: false,
          nextCursor: null,
        ),
      );

      await tester.pumpAndSettle();

      expect(listings.requests.length, 2);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    },
  );

  testWidgets(
    'home showcase cards are slightly smaller with partial third card on iPhone',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        _buildHomeTestApp(
          listings: _FakeListingsService(
            onGetListingsPage: (request) async => ListingsFeedPage(
              items: List<Listing>.generate(
                4,
                (index) => _listing(
                  id: 'listing-$index',
                  title: 'Товар $index',
                ),
              ),
              hasMore: false,
              nextCursor: null,
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pumpAndSettle();

      final first =
          tester.getRect(find.byKey(const ValueKey('home_showcase_card:0')));
      final second =
          tester.getRect(find.byKey(const ValueKey('home_showcase_card:1')));
      final third =
          tester.getRect(find.byKey(const ValueKey('home_showcase_card:2')));

      expect(first.width, greaterThanOrEqualTo(120));
      expect(first.width, lessThanOrEqualTo(122));
      expect(second.left, greaterThan(first.left));
      expect(third.left, lessThan(390));
      expect(third.right, greaterThan(390));
    },
  );

  testWidgets(
    'home showcase horizontal list scrolls to more cards',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        _buildHomeTestApp(
          listings: _FakeListingsService(
            onGetListingsPage: (request) async => ListingsFeedPage(
              items: <Listing>[
                _listing(id: 'listing-1', title: 'Товар 1'),
              ],
              hasMore: false,
              nextCursor: null,
            ),
          ),
          showcase: _FakeShowcaseService(
            items: List<ShowcaseItem>.generate(
              5,
              (index) => _showcaseItem(
                promotionId: 'promo-${index + 1}',
                listingId: 'listing-${index + 1}',
                title: 'Витрина $index',
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pumpAndSettle();

      expect(find.text('Витрина 3'), findsNothing);

      await tester.drag(
        find.byKey(const ValueKey('home_showcase_card:1')),
        const Offset(-180, 0),
      );
      await tester.pumpAndSettle();

      expect(find.text('Витрина 3'), findsOneWidget);
    },
  );

  testWidgets(
    'showcase all opens listing directly instead of preview',
    (tester) async {
      ShowcaseItem? openedItem;

      await tester.pumpWidget(
        MaterialApp(
          home: Provider<ShowcaseService>.value(
            value: _FakeShowcaseService(),
            child: ShowcaseAllScreen(
              onOpenListing: (context, item) async {
                openedItem = item;
              },
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pumpAndSettle();

      await tester.tap(find.text('Витрина').first);
      await tester.pumpAndSettle();

      expect(openedItem?.listingId, 'listing-showcase');
      expect(find.text('Открыть объявление'), findsNothing);
    },
  );

  testWidgets(
    'showcase all uses full shared categories list with horizontal filters',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Provider<ShowcaseService>.value(
            value: _FakeShowcaseService(
              items: <ShowcaseItem>[
                _showcaseItem(
                  promotionId: 'promo-auto',
                  listingId: 'listing-auto',
                  title: 'Авто витрина',
                  category: 'Авто',
                ),
                _showcaseItem(
                  promotionId: 'promo-job',
                  listingId: 'listing-job',
                  title: 'Работа витрина',
                  category: 'Работа',
                ),
              ],
            ),
            child: const ShowcaseAllScreen(),
          ),
        ),
      );
      await tester.pump();
      await tester.pumpAndSettle();

      expect(find.text('Все'), findsOneWidget);
      expect(find.text(kCategories[1]), findsOneWidget);
      final filtersListView =
          tester.widget<ListView>(find.byType(ListView).first);
      expect(filtersListView.scrollDirection, Axis.horizontal);
      expect(filtersListView.semanticChildCount, kCategories.length);

      await tester.drag(find.byType(ListView).first, const Offset(-600, 0));
      await tester.pumpAndSettle();

      final categoryScrollable = find.descendant(
        of: find.byKey(const ValueKey('showcase_category_filters')),
        matching: find.byType(Scrollable),
      );

      await tester.scrollUntilVisible(
        find.text('Работа'),
        120,
        scrollable: categoryScrollable,
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Работа'));
      await tester.pumpAndSettle();

      expect(find.text('Работа витрина'), findsOneWidget);
      expect(find.text('Авто витрина'), findsNothing);

      await tester.scrollUntilVisible(
        find.text('Все'),
        -120,
        scrollable: categoryScrollable,
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Все'));
      await tester.pumpAndSettle();

      expect(find.text('Работа витрина'), findsOneWidget);
      expect(find.text('Авто витрина'), findsOneWidget);
    },
  );

  testWidgets(
    'home showcase pull to refresh triggers showcase refresh',
    (tester) async {
      final showcase = _FakeShowcaseService(
        onGetHomeShowcase: (callCount) async => <ShowcaseItem>[
          _showcaseItem(
            promotionId: 'promo-$callCount',
            listingId: 'listing-$callCount',
            title: callCount == 1 ? 'Первая витрина' : 'Обновленная витрина',
          ),
        ],
      );

      await tester.pumpWidget(
        _buildHomeTestApp(
          listings: _FakeListingsService(
            onGetListingsPage: (request) async => ListingsFeedPage(
              items: <Listing>[
                _listing(id: 'listing-1', title: 'Товар 1'),
              ],
              hasMore: false,
              nextCursor: null,
            ),
          ),
          showcase: showcase,
        ),
      );
      await tester.pump();
      await tester.pumpAndSettle();

      expect(showcase.homeShowcaseCalls, 1);
      expect(find.text('Первая витрина'), findsOneWidget);

      await tester.fling(
        find.byType(CustomScrollView),
        const Offset(0, 800),
        1200,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      expect(showcase.homeShowcaseCalls, 2);
      expect(find.text('Обновленная витрина'), findsOneWidget);
      expect(find.text('Товар 1'), findsOneWidget);
      expect(find.byType(ListingCard), findsOneWidget);
    },
  );

  testWidgets(
    'home showcase refresh keeps previous cards visible while loading new data',
    (tester) async {
      final refreshCompleter = Completer<List<ShowcaseItem>>();
      final showcase = _FakeShowcaseService(
        onGetHomeShowcase: (callCount) {
          if (callCount == 1) {
            return Future<List<ShowcaseItem>>.value(
              <ShowcaseItem>[
                _showcaseItem(
                  promotionId: 'promo-1',
                  listingId: 'listing-1',
                  title: 'Старая витрина',
                ),
              ],
            );
          }
          return refreshCompleter.future;
        },
      );

      await tester.pumpWidget(
        _buildHomeTestApp(
          listings: _FakeListingsService(
            onGetListingsPage: (request) async => ListingsFeedPage(
              items: <Listing>[
                _listing(id: 'listing-1', title: 'Товар 1'),
              ],
              hasMore: false,
              nextCursor: null,
            ),
          ),
          showcase: showcase,
        ),
      );
      await tester.pump();
      await tester.pumpAndSettle();

      await tester.fling(
        find.byType(CustomScrollView),
        const Offset(0, 800),
        1200,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Старая витрина'), findsOneWidget);
      expect(
          find.byKey(const ValueKey('home_showcase_card:0')), findsOneWidget);

      refreshCompleter.complete(
        <ShowcaseItem>[
          _showcaseItem(
            promotionId: 'promo-2',
            listingId: 'listing-2',
            title: 'Новая витрина',
          ),
        ],
      );
      await tester.pumpAndSettle();

      expect(find.text('Новая витрина'), findsOneWidget);
    },
  );

  testWidgets(
    'showcase all button still opens showcase screen',
    (tester) async {
      await tester.pumpWidget(
        _buildHomeTestApp(
          listings: _FakeListingsService(
            onGetListingsPage: (request) async => ListingsFeedPage(
              items: <Listing>[
                _listing(id: 'listing-1', title: 'Товар 1'),
              ],
              hasMore: false,
              nextCursor: null,
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pumpAndSettle();

      await tester.tap(find.text('Смотреть все'));
      await tester.pumpAndSettle();

      expect(find.byType(ShowcaseAllScreen), findsOneWidget);
    },
  );

  testWidgets(
    'home showcase opens the listing and returns to the same card',
    (tester) async {
      await tester.pumpWidget(
        _buildHomeTestApp(
          listings: _FakeListingsService(
            onGetListingsPage: (request) async => ListingsFeedPage(
              items: <Listing>[
                _listing(id: 'listing-1', title: 'Товар 1'),
              ],
              hasMore: false,
              nextCursor: null,
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pumpAndSettle();

      final card = find.byKey(const ValueKey('home_showcase_card:0'));
      final cardPosition = tester.getTopLeft(card);
      await tester.tap(card);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      final detail =
          tester.widget<ListingDetailScreen>(find.byType(ListingDetailScreen));
      expect(detail.listingId, 'listing-showcase');
      expect(find.byType(ShowcaseAllScreen), findsNothing);
      expect(find.text('Открыть объявление'), findsNothing);

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(card), cardPosition);

      await tester.tap(find.text('Смотреть все'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Витрина').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(ListingDetailScreen), findsOneWidget);

      await tester.tap(find.descendant(
        of: find.byType(ListingDetailScreen),
        matching: find.byType(BackButton),
      ));
      await tester.pumpAndSettle();
      expect(find.byType(ShowcaseAllScreen), findsOneWidget);
    },
  );

  testWidgets(
    'showcase opens before click tracking completes and ignores repeated taps',
    (tester) async {
      final clickCompleter = Completer<void>();
      final showcase = _FakeShowcaseService(
        onRecordClick: (_) => clickCompleter.future,
      );
      await tester.pumpWidget(
        _buildHomeTestApp(
          listings: _FakeListingsService(
            onGetListingsPage: (request) async => ListingsFeedPage(
              items: <Listing>[_listing(id: 'listing-1', title: 'Товар 1')],
              hasMore: false,
              nextCursor: null,
            ),
          ),
          showcase: showcase,
        ),
      );
      await tester.pumpAndSettle();

      final card = find.byKey(const ValueKey('home_showcase_card:0'));
      final onTap = tester
          .widget<InkWell>(
            find.descendant(of: card, matching: find.byType(InkWell)),
          )
          .onTap!;
      onTap();
      onTap();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.byType(ListingDetailScreen), findsOneWidget);
      expect(showcase.recordClickCalls, 1);
      expect(clickCompleter.isCompleted, isFalse);

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(ListingDetailScreen), findsNothing);

      await tester.tap(card);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(ListingDetailScreen), findsOneWidget);
      expect(showcase.recordClickCalls, 2);

      clickCompleter.complete();
    },
  );

  testWidgets(
    'home feed keeps category and search on loadMore',
    (tester) async {
      final listings = _FakeListingsService(
        onGetListingsPage: (request) async {
          if (request.category == 'Электроника' &&
              request.search == 'ноут' &&
              request.cursor == null) {
            return ListingsFeedPage(
              items: List<Listing>.generate(
                20,
                (index) => _listing(
                  id: 'electronics-$index',
                  title: 'Ноутбук $index',
                  category: 'Электроника',
                ),
              ),
              hasMore: true,
              nextCursor: 'filtered-1',
            );
          }

          if (request.category == 'Электроника' &&
              request.search == 'ноут' &&
              request.cursor == 'filtered-1') {
            return ListingsFeedPage(
              items: List<Listing>.generate(
                5,
                (index) => _listing(
                  id: 'tail-$index',
                  title: 'Хвост $index',
                  category: 'Электроника',
                ),
              ),
              hasMore: false,
              nextCursor: null,
            );
          }

          return ListingsFeedPage(
            items: List<Listing>.generate(
              20,
              (index) => _listing(
                id: 'default-$index',
                title: 'Лента $index',
              ),
            ),
            hasMore: false,
            nextCursor: null,
          );
        },
      );

      await tester.pumpWidget(_buildHomeTestApp(listings: listings));
      await tester.pump();
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ChoiceChip, 'Электроника'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'ноут');
      await tester.pump();
      await tester.pumpAndSettle();

      await tester.fling(
        find.byType(CustomScrollView),
        const Offset(0, -8000),
        20000,
      );
      await tester.pump();
      await tester.pumpAndSettle();

      final loadMoreRequest = listings.requests.last;
      expect(loadMoreRequest.category, 'Электроника');
      expect(loadMoreRequest.search, 'ноут');
      expect(loadMoreRequest.cursor, 'filtered-1');
    },
  );

  testWidgets(
      'BUMP purchase refetches Home and CategoryFeed with preserved VIP rotation',
      (tester) async {
    final listings = _FakeListingsService(
      onGetListingsPage: (request) async => ListingsFeedPage(
        items: <Listing>[_listing(id: 'bump-item', title: 'Товар')],
        hasMore: false,
        nextCursor: null,
      ),
    );
    await tester.pumpWidget(_buildHomeTestApp(listings: listings));
    await tester.pumpAndSettle();
    final homeBefore = listings.requests.last;
    final count = listings.requests.length;
    listings.notifyBumpPurchased();
    await tester.pumpAndSettle();
    expect(listings.requests.length, count + 1);
    expect(listings.requests.last.cursor, isNull);
    expect(listings.requests.last.bumpRotation, homeBefore.bumpRotation + 1);
    expect(listings.requests.last.vipRotation, homeBefore.vipRotation);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Запчасти'));
    await tester.pumpAndSettle();
    final categoryBefore = listings.requests.last;
    final categoryCount = listings.requests.length;
    listings.notifyBumpPurchased();
    await tester.pumpAndSettle();
    expect(listings.requests.length, categoryCount + 2);
    final categoryAfter =
        listings.requests.lastWhere((r) => r.category == 'Запчасти');
    expect(categoryAfter.cursor, isNull);
    expect(categoryAfter.bumpRotation, categoryBefore.bumpRotation + 1);
    expect(categoryAfter.vipRotation, categoryBefore.vipRotation);
  });

  testWidgets(
    'home category chip opens category feed route with subcategory chips',
    (tester) async {
      final listings = _FakeListingsService(
        onGetListingsPage: (request) async => ListingsFeedPage(
          items: List<Listing>.generate(
            20,
            (index) => _listing(
              id: '${request.category}-${request.filters?.subcategory}-$index',
              title: 'Товар $index',
              category: request.category,
              subcategory: request.filters?.subcategory ?? 'Все',
            ),
          ),
          hasMore: false,
          nextCursor: null,
        ),
      );

      await tester.pumpWidget(_buildHomeTestApp(listings: listings));
      await tester.pump();
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ChoiceChip, 'Запчасти'));
      await tester.pumpAndSettle();

      expect(find.byType(CategoryFeedScreen), findsOneWidget);
      expect(
          find.descendant(
            of: find.byType(AppBar),
            matching: find.text('Запчасти'),
          ),
          findsOneWidget);
      expect(listings.requests.last.category, 'Запчасти');
      expect(listings.requests.last.filters?.category, 'Запчасти');
      expect(listings.requests.last.filters?.subcategory, 'Все');

      final subcategoryChip = find.widgetWithText(ChoiceChip, 'Запчасти авто');
      final subcategoryWidget = tester.widget<ChoiceChip>(subcategoryChip);
      expect(subcategoryWidget.backgroundColor, Colors.white);
      expect(subcategoryWidget.elevation, 0);
      expect(
        find.ancestor(
          of: subcategoryChip,
          matching: find.byType(AttaRoundedCornerShadowSupport),
        ),
        findsNothing,
      );
      expect(
        tester
            .widgetList<DecoratedBox>(
              find.ancestor(
                of: subcategoryChip,
                matching: find.byType(DecoratedBox),
              ),
            )
            .map((widget) => widget.decoration)
            .whereType<BoxDecoration>()
            .any(
              (decoration) =>
                  decoration.boxShadow?.length == 1 &&
                  decoration.boxShadow?.first.color == const Color(0x24547CA5),
            ),
        isFalse,
      );

      await tester.tap(subcategoryChip);
      await tester.pumpAndSettle();

      expect(listings.requests.last.category, 'Запчасти');
      expect(listings.requests.last.filters?.category, 'Запчасти');
      expect(listings.requests.last.filters?.subcategory, 'Запчасти авто');
    },
  );

  testWidgets(
    'home restore ignores saved category and subcategory',
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'home_filters_user-1': json.encode(<String, Object?>{
          'category': 'Электроника',
          'subcategory': 'Телефоны',
          'search': 'самсунг',
          'location': 'Москва',
          'preferLocationFirst': true,
          'onlyUncrashed': false,
          'onlyWithPhoto': true,
        }),
      });

      final listings = _FakeListingsService(
        onGetListingsPage: (request) async => ListingsFeedPage(
          items: <Listing>[
            _listing(id: 'listing-1', title: 'Самсунг'),
          ],
          hasMore: false,
          nextCursor: null,
        ),
      );

      await tester.pumpWidget(_buildHomeTestApp(listings: listings));
      await tester.pump();
      await tester.pumpAndSettle();

      expect(listings.requests.last.category, 'Все');
      expect(listings.requests.last.search, isEmpty);
      expect(listings.requests.last.filters?.category, 'Все');
      expect(listings.requests.last.filters?.subcategory, 'Все');
      expect(listings.requests.last.filters?.location, 'Москва');
      expect(listings.requests.last.filters?.onlyWithPhoto, isTrue);
      expect(find.widgetWithText(ChoiceChip, 'Все'), findsOneWidget);
      expect(find.byType(CategoryFeedScreen), findsNothing);
    },
  );

  testWidgets(
    'favorite toggle updates card without listings reload',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final listings = _FakeListingsService(
        onGetListingsPage: (request) async => ListingsFeedPage(
          items: <Listing>[
            _listing(id: 'listing-1', title: 'Товар 1'),
          ],
          hasMore: false,
          nextCursor: null,
        ),
      );
      final favorites = _FakeFavoritesService();

      await tester.pumpWidget(
        _buildHomeTestApp(
          listings: listings,
          favorites: favorites,
        ),
      );
      await tester.pump();
      await tester.pumpAndSettle();

      expect(listings.requests.length, 1);
      expect(find.byIcon(Icons.favorite_border), findsOneWidget);

      final favoriteButton = find.descendant(
        of: find.byType(ListingCard),
        matching: find.byType(IconButton),
      );
      await tester.ensureVisible(favoriteButton.first);
      await tester.tap(favoriteButton.first);
      await tester.pump();
      await tester.pumpAndSettle();

      expect(favorites.toggleCalls, 1);
      expect(listings.requests.length, 1);
      expect(find.byIcon(Icons.favorite), findsOneWidget);
    },
  );

  testWidgets(
    'home feed does not call loadMore when hasMore is false',
    (tester) async {
      final listings = _FakeListingsService(
        onGetListingsPage: (request) async => ListingsFeedPage(
          items: List<Listing>.generate(
            20,
            (index) => _listing(
              id: 'listing-$index',
              title: 'Товар $index',
            ),
          ),
          hasMore: false,
          nextCursor: null,
        ),
      );

      await tester.pumpWidget(_buildHomeTestApp(listings: listings));
      await tester.pump();
      await tester.pumpAndSettle();

      await tester.fling(
        find.byType(CustomScrollView),
        const Offset(0, -8000),
        20000,
      );
      await tester.pump();
      await tester.pumpAndSettle();

      expect(listings.requests.length, 1);
      expect(find.text('Больше объявлений нет'), findsNothing);
    },
  );

  testWidgets(
    'home feed pull to refresh resets pagination and refreshes first page',
    (tester) async {
      var firstPageCallCount = 0;
      final listings = _FakeListingsService(
        onGetListingsPage: (request) async {
          if (request.cursor == null) {
            firstPageCallCount += 1;
            return ListingsFeedPage(
              items: <Listing>[
                _listing(
                  id: firstPageCallCount == 1 ? 'listing-1' : 'listing-1b',
                  title:
                      firstPageCallCount == 1 ? 'Первая версия' : 'Обновлено',
                ),
              ],
              hasMore: true,
              nextCursor: 'cursor-1',
            );
          }
          return ListingsFeedPage(
            items: <Listing>[
              _listing(id: 'listing-2', title: 'Хвост'),
            ],
            hasMore: false,
            nextCursor: null,
          );
        },
      );

      await tester.pumpWidget(_buildHomeTestApp(listings: listings));
      await tester.pump();
      await tester.pumpAndSettle();

      await tester.fling(
        find.byType(CustomScrollView),
        const Offset(0, -8000),
        20000,
      );
      await tester.pump();
      await tester.pumpAndSettle();

      expect(listings.requests.length, 2);
      expect(listings.requests.last.cursor, 'cursor-1');

      await tester.fling(
        find.byType(CustomScrollView),
        const Offset(0, 8000),
        20000,
      );
      await tester.pumpAndSettle();

      await tester.drag(
        find.byType(CustomScrollView),
        const Offset(0, 600),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      expect(
        listings.requests.where((request) => request.cursor == null).length,
        greaterThanOrEqualTo(2),
      );
      expect(find.text('Обновлено'), findsOneWidget);
      expect(find.text('Первая версия'), findsNothing);
    },
  );

  testWidgets('home top promo banner is hidden when there is no active ad',
      (tester) async {
    final listings = _FakeListingsService(
      onGetListingsPage: (_) async => ListingsFeedPage(
        items: <Listing>[
          _listing(id: 'listing-1', title: 'Первая карточка'),
        ],
        hasMore: false,
      ),
    );

    await tester.pumpWidget(
      _buildHomeTestApp(
        listings: listings,
        feedAds: _FakeFeedAdsService(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(FeedAdBanner), findsNothing);
  });

  testWidgets('home header without top banner follows dark theme',
      (tester) async {
    final listings = _FakeListingsService(
      onGetListingsPage: (_) async => const ListingsFeedPage(
        items: <Listing>[],
        hasMore: false,
      ),
    );

    await tester.pumpWidget(
      _buildHomeTestApp(
        listings: listings,
        themeMode: ThemeMode.dark,
      ),
    );
    await tester.pumpAndSettle();

    final context = tester.element(find.byType(HomeScreen));
    final surface = Theme.of(context).colorScheme.surface;
    expect(tester.widget<AppBar>(find.byType(AppBar)).backgroundColor, surface);
    expect(find.bySemanticsLabel('ATTA'), findsOneWidget);

    final circularActionSurfaces = tester
        .widgetList<DecoratedBox>(
          find.descendant(
            of: find.byType(AppBar),
            matching: find.byType(DecoratedBox),
          ),
        )
        .map((widget) => widget.decoration)
        .whereType<BoxDecoration>()
        .where((decoration) => decoration.shape == BoxShape.circle)
        .toList();
    expect(
      circularActionSurfaces.map((decoration) => decoration.color),
      unorderedEquals([surface, null]),
    );
  });

  testWidgets('active feed ad renders above active showcase', (tester) async {
    final listings = _FakeListingsService(
      onGetListingsPage: (_) async => ListingsFeedPage(
        items: <Listing>[
          _listing(id: 'listing-1', title: 'Первая карточка'),
          _listing(id: 'listing-2', title: 'Вторая карточка'),
        ],
        hasMore: false,
      ),
    );
    final feedAds = _FakeFeedAdsService(
      ad: FeedAd.fromMap(
        const <String, dynamic>{
          'id': 'ad-1',
          'title': 'Промо баннер',
          'image_url': 'https://example.com/ad.jpg',
          'target_url': 'https://example.com',
          'is_active': true,
          'placement': 'home',
          'created_at': '2026-07-03T10:00:00.000Z',
        },
      ),
    );

    await tester.pumpWidget(
      _buildHomeTestApp(
        listings: listings,
        feedAds: feedAds,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(FeedAdBanner), findsOneWidget);
    final bannerTopLeft = tester.getTopLeft(find.byType(FeedAdBanner));
    final showcaseTopLeft = tester.getTopLeft(find.text('Витрина'));
    expect(bannerTopLeft.dy, lessThan(showcaseTopLeft.dy));
  });

  testWidgets(
      'successful feed ad deactivate hides banner immediately and stops impressions',
      (tester) async {
    final listings = _FakeListingsService(
      onGetListingsPage: (_) async => ListingsFeedPage(
        items: <Listing>[
          _listing(id: 'listing-1', title: 'Первая карточка'),
          _listing(id: 'listing-2', title: 'Вторая карточка'),
        ],
        hasMore: false,
      ),
    );
    final feedAds = _MutableFeedAdsService(ad: _feedAd(id: 'ad-1'));

    await tester.pumpWidget(
      _buildHomeTestApp(
        listings: listings,
        feedAds: feedAds,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(FeedAdBanner), findsOneWidget);
    expect(feedAds.impressionIds, <String>['ad-1']);

    await feedAds.deactivateAd('ad-1');
    await tester.pump();

    expect(find.byType(FeedAdBanner), findsNothing);
    expect(feedAds.impressionIds, <String>['ad-1']);

    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(FeedAdBanner), findsNothing);
    expect(feedAds.impressionIds, <String>['ad-1']);
    expect(find.text('Витрина'), findsOneWidget);
    expect(find.text('Первая карточка'), findsOneWidget);
  });

  testWidgets('feed ad deactivate error keeps banner visible', (tester) async {
    final listings = _FakeListingsService(
      onGetListingsPage: (_) async => ListingsFeedPage(
        items: <Listing>[
          _listing(id: 'listing-1', title: 'Первая карточка'),
          _listing(id: 'listing-2', title: 'Вторая карточка'),
        ],
        hasMore: false,
      ),
    );
    final feedAds = _MutableFeedAdsService(
      ad: _feedAd(id: 'ad-1'),
      failDeactivate: true,
    );

    await tester.pumpWidget(
      _buildHomeTestApp(
        listings: listings,
        feedAds: feedAds,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await expectLater(feedAds.deactivateAd('ad-1'), throwsException);
    await tester.pump();

    expect(find.byType(FeedAdBanner), findsOneWidget);
    expect(find.text('Витрина'), findsOneWidget);
  });

  testWidgets('feed ad becomes first promo block when showcase is absent',
      (tester) async {
    final listings = _FakeListingsService(
      onGetListingsPage: (_) async => ListingsFeedPage(
        items: <Listing>[
          _listing(id: 'listing-1', title: 'Первая карточка'),
          _listing(id: 'listing-2', title: 'Вторая карточка'),
        ],
        hasMore: false,
      ),
    );
    final feedAds = _FakeFeedAdsService(ad: _feedAd(id: 'ad-1'));

    await tester.pumpWidget(
      _buildHomeTestApp(
        listings: listings,
        showcase: _FakeShowcaseService(items: const <ShowcaseItem>[]),
        feedAds: feedAds,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Витрина'), findsNothing);
    expect(find.byType(FeedAdBanner), findsOneWidget);
    final bannerTopLeft = tester.getTopLeft(find.byType(FeedAdBanner));
    final listingTopLeft = tester.getTopLeft(find.text('Первая карточка'));
    expect(bannerTopLeft.dy, lessThan(listingTopLeft.dy));
  });

  testWidgets('feed ad stays before showcase when showcase appears',
      (tester) async {
    final showcaseCompleter = Completer<List<ShowcaseItem>>();
    final listings = _FakeListingsService(
      onGetListingsPage: (_) async => ListingsFeedPage(
        items: <Listing>[
          _listing(id: 'listing-1', title: 'Первая карточка'),
          _listing(id: 'listing-2', title: 'Вторая карточка'),
        ],
        hasMore: false,
      ),
    );

    await tester.pumpWidget(
      _buildHomeTestApp(
        listings: listings,
        showcase: _FakeShowcaseService(
          items: const <ShowcaseItem>[],
          onGetHomeShowcase: (_) => showcaseCompleter.future,
        ),
        feedAds: _FakeFeedAdsService(ad: _feedAd(id: 'ad-1')),
      ),
    );
    await tester.pump();

    showcaseCompleter.complete(<ShowcaseItem>[
      _showcaseItem(
        promotionId: 'promo-appeared',
        listingId: 'listing-showcase',
        title: 'Витрина',
      ),
    ]);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final showcaseTopLeft = tester.getTopLeft(find.text('Витрина'));
    final bannerTopLeft = tester.getTopLeft(find.byType(FeedAdBanner));
    expect(bannerTopLeft.dy, lessThan(showcaseTopLeft.dy));
  });

  testWidgets('home feed never renders more than one feed ad banner',
      (tester) async {
    final listings = _FakeListingsService(
      onGetListingsPage: (request) async {
        if (request.cursor == null) {
          return ListingsFeedPage(
            items: List<Listing>.generate(
              20,
              (index) => _listing(
                id: 'listing-$index',
                title: 'Товар $index',
              ),
            ),
            hasMore: true,
            nextCursor: 'cursor-1',
          );
        }
        return ListingsFeedPage(
          items: List<Listing>.generate(
            20,
            (index) => _listing(
              id: 'listing-${index + 20}',
              title: 'Еще товар $index',
            ),
          ),
          hasMore: false,
        );
      },
    );

    await tester.pumpWidget(
      _buildHomeTestApp(
        listings: listings,
        feedAds: _FakeFeedAdsService(ad: _feedAd(id: 'ad-1')),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(FeedAdBanner), findsOneWidget);

    await tester.fling(
      find.byType(CustomScrollView),
      const Offset(0, -8000),
      20000,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(listings.requests.length, 2);
    expect(
      find.byType(FeedAdBanner).evaluate().length,
      lessThanOrEqualTo(1),
    );
  });

  testWidgets('regular listing grid works without showcase and feed ad',
      (tester) async {
    final listings = _FakeListingsService(
      onGetListingsPage: (_) async => ListingsFeedPage(
        items: <Listing>[
          _listing(id: 'listing-1', title: 'Первая карточка'),
          _listing(id: 'listing-2', title: 'Вторая карточка'),
        ],
        hasMore: false,
      ),
    );

    await tester.pumpWidget(
      _buildHomeTestApp(
        listings: listings,
        showcase: _FakeShowcaseService(items: const <ShowcaseItem>[]),
        feedAds: _FakeFeedAdsService(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(FeedAdBanner), findsNothing);
    expect(find.text('Витрина'), findsNothing);
    expect(find.text('Первая карточка'), findsOneWidget);
    expect(find.text('Вторая карточка'), findsOneWidget);
  });

  testWidgets(
    'home screen does not render feed ad skeleton when no active ad exists',
    (tester) async {
      final listings = _FakeListingsService(
        onGetListingsPage: (_) async => ListingsFeedPage(
          items: <Listing>[
            _listing(id: 'listing-1', title: 'Первая карточка'),
          ],
          hasMore: false,
        ),
      );

      await tester.pumpWidget(
        _buildHomeTestApp(
          listings: listings,
          feedAds: _DelayedFeedAdsService(),
        ),
      );
      await tester.pump();

      expect(find.byType(FeedAdBanner), findsNothing);
      expect(find.text('Витрина'), findsOneWidget);
    },
  );

  testWidgets(
    'showcase position is stable when feed ads loading finishes empty',
    (tester) async {
      final listings = _FakeListingsService(
        onGetListingsPage: (_) async => ListingsFeedPage(
          items: <Listing>[
            _listing(id: 'listing-1', title: 'Первая карточка'),
          ],
          hasMore: false,
        ),
      );
      final feedAds = _DelayedFeedAdsService();

      await tester.pumpWidget(
        _buildHomeTestApp(
          listings: listings,
          feedAds: feedAds,
        ),
      );
      await tester.pump();

      final showcaseBefore = tester.getTopLeft(find.text('Витрина'));

      feedAds.emit(null);
      await tester.pumpAndSettle();

      final showcaseAfter = tester.getTopLeft(find.text('Витрина'));
      expect(showcaseAfter.dy, showcaseBefore.dy);
      expect(find.byType(FeedAdBanner), findsNothing);
    },
  );

  testWidgets(
    'pull to refresh does not show empty banner placeholder',
    (tester) async {
      final listings = _FakeListingsService(
        onGetListingsPage: (_) async => ListingsFeedPage(
          items: <Listing>[
            _listing(id: 'listing-1', title: 'Первая карточка'),
          ],
          hasMore: false,
        ),
      );

      await tester.pumpWidget(
        _buildHomeTestApp(
          listings: listings,
          feedAds: _DelayedFeedAdsService(),
        ),
      );
      await tester.pumpAndSettle();

      final showcaseBefore = tester.getTopLeft(find.text('Витрина'));

      await tester.drag(find.byType(CustomScrollView), const Offset(0, 300));
      await tester.pump();
      await tester.pumpAndSettle();

      expect(find.byType(FeedAdBanner), findsNothing);
      final showcaseAfterRefresh = tester.getTopLeft(find.text('Витрина'));
      expect(showcaseAfterRefresh.dy, showcaseBefore.dy);
    },
  );

  testWidgets(
    'weak network error in feed ads does not add empty block above showcase',
    (tester) async {
      final listings = _FakeListingsService(
        onGetListingsPage: (_) async => ListingsFeedPage(
          items: <Listing>[
            _listing(id: 'listing-1', title: 'Первая карточка'),
          ],
          hasMore: false,
        ),
      );

      await tester.pumpWidget(
        _buildHomeTestApp(
          listings: listings,
          feedAds: _ErrorFeedAdsService(),
        ),
      );
      await tester.pump();
      await tester.pumpAndSettle();

      expect(find.byType(FeedAdBanner), findsNothing);
      expect(find.text('Витрина'), findsOneWidget);
    },
  );

  testWidgets(
    'home rebuild after loading state creates a fresh feed ad stream',
    (tester) async {
      var pageLoadCount = 0;
      final listings = _FakeListingsService(
        onGetListingsPage: (request) {
          pageLoadCount += 1;
          if (pageLoadCount > 1) {
            return Future<ListingsFeedPage>.delayed(
              const Duration(milliseconds: 30),
              () => ListingsFeedPage(
                items: <Listing>[
                  _listing(
                    id: 'updated-1',
                    title: 'Обновленная карточка',
                  ),
                ],
                hasMore: false,
              ),
            );
          }

          return Future<ListingsFeedPage>.value(
            ListingsFeedPage(
              items: <Listing>[
                _listing(id: 'listing-1', title: 'Первая карточка'),
              ],
              hasMore: false,
            ),
          );
        },
      );
      final feedAds = _SingleSubscriptionFeedAdsService(_feedAd(id: 'ad-1'));

      await tester.pumpWidget(
        _buildHomeTestApp(
          listings: listings,
          feedAds: feedAds,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(FeedAdBanner), findsOneWidget);
      expect(feedAds.maxActiveSubscriptions, 1);

      final refreshTarget = pageLoadCount + 1;
      for (var index = 0; index < 3; index += 1) {
        await tester.drag(find.byType(CustomScrollView), const Offset(0, 800));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 700));
      }

      expect(pageLoadCount, greaterThanOrEqualTo(refreshTarget));
      expect(find.byType(FeedAdBanner), findsOneWidget);
      expect(feedAds.streamCreateCalls, greaterThanOrEqualTo(2));
      expect(feedAds.maxActiveSubscriptions, 1);
    },
  );

  testWidgets(
    'feed ad refresh cross-fades after image is ready without empty state',
    (tester) async {
      final imageCompleters = <String, Completer<void>>{
        'ad-b.jpg': Completer<void>(),
        'ad-c.jpg': Completer<void>(),
        'ad-a.jpg': Completer<void>(),
      };
      FeedAdBanner.debugImageReadyResolver = (_, imageUrl) {
        for (final entry in imageCompleters.entries) {
          if (imageUrl.contains(entry.key) && !entry.value.isCompleted) {
            return entry.value.future;
          }
        }
        return Future<void>.value();
      };
      FeedAdBanner.debugImageBuilder = (_, __) {
        return const ColoredBox(color: Colors.black);
      };
      addTearDown(() {
        FeedAdBanner.debugImageReadyResolver = null;
        FeedAdBanner.debugImageBuilder = null;
      });

      final listings = _FakeListingsService(
        onGetListingsPage: (_) async => ListingsFeedPage(
          items: <Listing>[
            _listing(id: 'listing-1', title: 'Первая карточка'),
          ],
          hasMore: false,
        ),
      );
      final feedAds = _RotatingFeedAdsService(
        ads: <FeedAd>[
          _feedAd(
            id: 'ad-a',
            title: 'Реклама A',
            imageUrl: 'https://example.com/ad-a.jpg',
            targetUrl: 'https://example.com/a',
          ),
          _feedAd(
            id: 'ad-b',
            title: 'Реклама B',
            imageUrl: 'https://example.com/ad-b.jpg',
            targetUrl: '',
          ),
          _feedAd(
            id: 'ad-c',
            title: 'Реклама C',
            imageUrl: 'https://example.com/ad-c.jpg',
            targetUrl: 'https://example.com/c',
          ),
          _feedAd(
            id: 'ad-a',
            title: 'Реклама A',
            imageUrl: 'https://example.com/ad-a.jpg',
            targetUrl: 'https://example.com/a',
          ),
        ],
      );

      await tester.pumpWidget(
        _buildHomeTestApp(
          listings: listings,
          feedAds: feedAds,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(FeedAdBanner), findsOneWidget);
      expect(find.text('Реклама A'), findsOneWidget);
      expect(feedAds.impressionIds, <String>['ad-a']);
      final bannerSize = tester.getSize(find.byType(FeedAdBanner));
      final bannerTopLeft = tester.getTopLeft(find.byType(FeedAdBanner));

      await tester.drag(find.byType(CustomScrollView), const Offset(0, 300));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      expect(find.byType(FeedAdBanner), findsOneWidget);
      expect(tester.getSize(find.byType(FeedAdBanner)), bannerSize);
      expect(tester.getTopLeft(find.byType(FeedAdBanner)), bannerTopLeft);
      expect(find.text('Реклама A'), findsOneWidget);
      expect(find.text('Реклама B'), findsNothing);
      expect(
        find.descendant(
          of: find.byType(FeedAdBanner),
          matching: find.byType(CircularProgressIndicator),
        ),
        findsNothing,
      );
      expect(feedAds.impressionIds, <String>['ad-a']);

      imageCompleters['ad-b.jpg']!.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(FeedAdBanner), findsOneWidget);
      expect(tester.getSize(find.byType(FeedAdBanner)), bannerSize);
      await tester.pumpAndSettle();

      expect(find.byType(FeedAdBanner), findsOneWidget);
      expect(tester.getSize(find.byType(FeedAdBanner)), bannerSize);
      expect(find.text('Реклама B'), findsOneWidget);
      expect(feedAds.impressionIds, <String>['ad-a', 'ad-b']);
      expect(feedAds.refreshRotateCalls, 1);

      await tester.tap(find.byType(FeedAdBanner));
      await tester.pump();
      expect(feedAds.clickIds, isEmpty);
      expect(feedAds.clickedTargetUrls, isEmpty);

      await tester.drag(find.byType(CustomScrollView), const Offset(0, 300));
      await tester.pump();
      expect(find.text('Реклама B'), findsOneWidget);
      expect(find.text('Реклама C'), findsNothing);
      expect(tester.getSize(find.byType(FeedAdBanner)), bannerSize);

      imageCompleters['ad-c.jpg']!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Реклама C'), findsOneWidget);
      expect(feedAds.impressionIds, <String>['ad-a', 'ad-b', 'ad-c']);

      await tester.tap(find.byType(FeedAdBanner));
      await tester.pump();
      expect(feedAds.clickIds, <String>['ad-c']);
      expect(feedAds.clickedTargetUrls, <String>['https://example.com/c']);

      await tester.drag(find.byType(CustomScrollView), const Offset(0, 300));
      await tester.pump();
      expect(find.text('Реклама C'), findsOneWidget);
      expect(find.text('Реклама A'), findsNothing);

      imageCompleters['ad-a.jpg']!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Реклама A'), findsOneWidget);
      expect(tester.getSize(find.byType(FeedAdBanner)), bannerSize);
      expect(
        feedAds.impressionIds,
        <String>['ad-a', 'ad-b', 'ad-c', 'ad-a'],
      );
      expect(feedAds.refreshRotateCalls, 3);
    },
  );
}

Widget _buildHomeTestApp({
  required _FakeListingsService listings,
  _FakeShowcaseService? showcase,
  FeedAdsService? feedAds,
  _FakeFavoritesService? favorites,
  ThemeMode themeMode = ThemeMode.light,
}) {
  return MultiProvider(
    providers: [
      Provider<AuthService>.value(value: _FakeAuthService()),
      Provider<AdminService>.value(value: _FakeShowcaseAdminService()),
      Provider<ChatService>(create: (_) => ChatService()),
      Provider<PresenceService>(create: (_) => PresenceService()),
      Provider<WalletService>.value(value: _FakeShowcaseWalletService()),
      Provider<ListingsService>.value(value: listings),
      Provider<FavoritesService>.value(
        value: favorites ?? _FakeFavoritesService(),
      ),
      Provider<FeedAdsService>.value(value: feedAds ?? _FakeFeedAdsService()),
      Provider<TopBannersService>.value(value: _NoTopBannersService()),
      Provider<ShowcaseService>.value(
          value: showcase ?? _FakeShowcaseService()),
      Provider<ReviewsService>.value(value: _FakeReviewsService()),
      Provider<SavedSearchService>.value(value: SavedSearchService()),
      Provider<NotificationsService>.value(value: _FakeNotificationsService()),
      ChangeNotifierProvider<ListingHistoryService>.value(
        value: ListingHistoryService(),
      ),
    ],
    child: MaterialApp(
      navigatorObservers: <NavigatorObserver>[attaRouteObserver],
      theme: ThemeData.light(),
      darkTheme: ThemeData.dark(),
      themeMode: themeMode,
      home: const HomeScreen(),
    ),
  );
}

class _NoTopBannersService extends TopBannersService {
  @override
  Future<TopBanner?> selectForColdStart() async => null;

  @override
  Future<TopBanner?> prepareForDisplay(
    Future<void> Function(String imageUrl) preload,
  ) async =>
      null;
}

Widget _buildVipScreenTestApp({
  required _FakeListingsService listings,
}) {
  return MultiProvider(
    providers: [
      Provider<AuthService>.value(value: _FakeAuthService()),
      Provider<ListingsService>.value(value: listings),
      Provider<FavoritesService>.value(value: _FakeFavoritesService()),
      Provider<ReviewsService>.value(value: _FakeReviewsService()),
      ChangeNotifierProvider<ListingHistoryService>.value(
        value: ListingHistoryService(),
      ),
    ],
    child: const MaterialApp(
      home: VipShowcaseScreen(),
    ),
  );
}

Future<void> _dragHomeUntilVisible(
  WidgetTester tester,
  Finder finder,
) async {
  for (var attempt = 0; attempt < 20; attempt++) {
    if (finder.evaluate().isNotEmpty) {
      return;
    }
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -700));
    await tester.pumpAndSettle();
  }
}

Future<void> _pullHomeToRefresh(WidgetTester tester) async {
  await tester.fling(
    find.byType(CustomScrollView),
    const Offset(0, 8000),
    20000,
  );
  await tester.pumpAndSettle();
  await tester.drag(find.byType(CustomScrollView), const Offset(0, 600));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pumpAndSettle();
}

Future<void> _dragHomeVip(WidgetTester tester, Offset offset) async {
  await tester.ensureVisible(
    find.byKey(const ValueKey('home_vip_showcase_section')),
  );
  await tester.pumpAndSettle();
  await tester.drag(
    find
        .descendant(
          of: find.byKey(const ValueKey('home_vip_showcase_section')),
          matching: find.byType(ListView),
        )
        .last,
    offset,
  );
  await tester.pumpAndSettle();
}

Future<void> _scrollHomeVipUntilVisible(
  WidgetTester tester,
  Finder target,
) async {
  await tester.ensureVisible(
    find.byKey(const ValueKey('home_vip_showcase_section')),
  );
  await tester.pumpAndSettle();
  await tester.scrollUntilVisible(
    target,
    450,
    scrollable: find
        .descendant(
          of: find.byKey(const ValueKey('home_vip_showcase_section')),
          matching: find.byType(Scrollable),
        )
        .last,
    maxScrolls: 60,
  );
  await tester.pumpAndSettle();
}

ListView _homeVipListView(WidgetTester tester) {
  return tester.widget<ListView>(
    find
        .descendant(
          of: find.byKey(const ValueKey('home_vip_showcase_section')),
          matching: find.byType(ListView),
        )
        .last,
  );
}

Finder _homeVipCardHasTitle(int index, String title) {
  return find.descendant(
    of: find.byKey(ValueKey('home_vip_card:$index')),
    matching: find.text(title),
  );
}

class _PageRequest {
  const _PageRequest({
    required this.category,
    required this.search,
    required this.filters,
    required this.limit,
    required this.cursor,
    this.bumpRotation = 0,
    this.vipRotation = 0,
  });

  final int bumpRotation;
  final int vipRotation;
  final String category;
  final String search;
  final ListingFeedFilters? filters;
  final int limit;
  final String? cursor;
}

class _FakeListingsService extends ListingsService {
  _FakeListingsService({
    required this.onGetListingsPage,
    this.onGetVipListingsPage,
  });

  final Future<ListingsFeedPage> Function(_PageRequest request)
      onGetListingsPage;
  final Future<ListingsFeedPage> Function(_VipPageRequest request)?
      onGetVipListingsPage;
  final List<_PageRequest> requests = <_PageRequest>[];
  final List<_VipPageRequest> vipRequests = <_VipPageRequest>[];
  final List<String> recordedSearches = <String>[];

  @override
  Future<Listing?> getListingById(String id) async => null;

  @override
  Future<void> recordSearchAttempt({
    required String attemptId,
    required String query,
    required int resultCount,
    required bool hasRestrictiveFilters,
  }) async {
    recordedSearches.add(query);
  }

  @override
  Future<ListingsFeedPage> getListingsPage({
    required String category,
    required String search,
    ListingFeedFilters? filters,
    int limit = 20,
    String? cursor,
    bool useVipInterleave = false,
    int vipRotation = 0,
    int bumpRotation = 0,
  }) {
    final request = _PageRequest(
      category: category,
      search: search,
      filters: filters,
      limit: limit,
      cursor: cursor,
      bumpRotation: bumpRotation,
      vipRotation: vipRotation,
    );
    requests.add(request);
    return onGetListingsPage(request);
  }

  @override
  Future<ListingsFeedPage> getVipListingsPage({
    int limit = 20,
    String? cursor,
    String category = 'Все',
    String search = '',
  }) {
    final request = _VipPageRequest(
      limit: limit,
      cursor: cursor,
      category: category,
      search: search,
    );
    vipRequests.add(request);
    final handler = onGetVipListingsPage;
    if (handler != null) {
      return handler(request);
    }
    return Future<ListingsFeedPage>.value(
      const ListingsFeedPage(
        items: <Listing>[],
        hasMore: false,
        nextCursor: null,
      ),
    );
  }
}

class _VipPageRequest {
  const _VipPageRequest({
    required this.limit,
    required this.cursor,
    required this.category,
    required this.search,
  });

  final int limit;
  final String? cursor;
  final String category;
  final String search;
}

class _FakeShowcaseAdminService extends AdminService {
  @override
  Stream<bool> streamIsAdmin(String uid) => Stream.value(false);
}

class _FakeShowcaseWalletService extends WalletService {
  @override
  Future<Wallet?> maybeCheckAccrualOncePerSession() async => null;
}

class _FakeAuthService extends AuthService {
  @override
  AuthUser? get currentUser => const AuthUser(uid: 'user-1');
}

class _FakeFavoritesService extends FavoritesService {
  final StreamController<Set<String>> _controller =
      StreamController<Set<String>>.broadcast();
  final Set<String> _favoriteIds = <String>{};
  int toggleCalls = 0;

  @override
  Stream<Set<String>> streamFavoriteIds(String uid) async* {
    yield Set<String>.from(_favoriteIds);
    yield* _controller.stream;
  }

  @override
  bool isFavorite(String uid, String listingId) {
    return _favoriteIds.contains(listingId);
  }

  @override
  Stream<bool> streamIsFavorite(String uid, String listingId) async* {
    yield isFavorite(uid, listingId);
    yield* _controller.stream.map((ids) => ids.contains(listingId));
  }

  @override
  Future<void> toggleFavorite({
    required String uid,
    required String listingId,
    required bool makeFavorite,
  }) async {
    toggleCalls += 1;
    if (makeFavorite) {
      _favoriteIds.add(listingId);
    } else {
      _favoriteIds.remove(listingId);
    }
    _controller.add(Set<String>.from(_favoriteIds));
  }
}

class _FakeFeedAdsService extends FeedAdsService {
  _FakeFeedAdsService({this.ad});

  final FeedAd? ad;

  @override
  Stream<FeedAd?> streamActiveAd({String placement = 'home'}) {
    return Stream<FeedAd?>.value(ad);
  }

  @override
  Future<FeedAd?> refreshActiveAd({
    String placement = 'home',
    bool rotate = false,
  }) async {
    return ad;
  }

  @override
  Future<void> recordImpression(String adId) async {}

  @override
  Future<void> recordClick(String adId) async {}
}

class _DelayedFeedAdsService extends FeedAdsService {
  _DelayedFeedAdsService();
  final StreamController<FeedAd?> _controller =
      StreamController<FeedAd?>.broadcast();

  @override
  Stream<FeedAd?> streamActiveAd({String placement = 'home'}) {
    return _controller.stream;
  }

  @override
  Future<FeedAd?> refreshActiveAd({
    String placement = 'home',
    bool rotate = false,
  }) async {
    return null;
  }

  void emit(FeedAd? ad) {
    _controller.add(ad);
  }

  @override
  Future<void> recordImpression(String adId) async {}

  @override
  Future<void> recordClick(String adId) async {}
}

class _SingleSubscriptionFeedAdsService extends FeedAdsService {
  _SingleSubscriptionFeedAdsService(this.ad);

  final FeedAd ad;
  int activeSubscriptions = 0;
  int maxActiveSubscriptions = 0;
  int streamCreateCalls = 0;

  @override
  Stream<FeedAd?> streamActiveAd({String placement = 'home'}) {
    streamCreateCalls += 1;
    late StreamController<FeedAd?> controller;
    controller = StreamController<FeedAd?>(
      onListen: () {
        activeSubscriptions += 1;
        if (activeSubscriptions > maxActiveSubscriptions) {
          maxActiveSubscriptions = activeSubscriptions;
        }
        controller.add(ad);
      },
      onCancel: () {
        activeSubscriptions -= 1;
      },
    );
    return controller.stream;
  }

  @override
  Future<FeedAd?> refreshActiveAd({
    String placement = 'home',
    bool rotate = false,
  }) async {
    return ad;
  }

  @override
  Future<void> recordImpression(String adId) async {}

  @override
  Future<void> recordClick(String adId) async {}
}

class _MutableFeedAdsService extends FeedAdsService {
  _MutableFeedAdsService({
    FeedAd? ad,
    this.failDeactivate = false,
  }) : _ad = ad;

  FeedAd? _ad;
  final bool failDeactivate;
  final StreamController<FeedAd?> _controller =
      StreamController<FeedAd?>.broadcast();
  final List<String> impressionIds = <String>[];

  @override
  Stream<FeedAd?> streamActiveAd({String placement = 'home'}) async* {
    yield _ad;
    yield* _controller.stream;
  }

  @override
  Future<FeedAd?> refreshActiveAd({
    String placement = 'home',
    bool rotate = false,
  }) async {
    return _ad;
  }

  @override
  Future<void> deactivateAd(String adId, {String placement = 'home'}) async {
    if (failDeactivate) {
      throw Exception('deactivate failed');
    }
    if (_ad?.id == adId) {
      _ad = null;
      _controller.add(null);
    }
  }

  @override
  Future<void> recordImpression(String adId) async {
    impressionIds.add(adId);
  }

  @override
  Future<void> recordClick(String adId) async {}
}

class _RotatingFeedAdsService extends FeedAdsService {
  _RotatingFeedAdsService({
    required List<FeedAd> ads,
  })  : assert(ads.isNotEmpty),
        _ads = ads,
        _ad = ads.first;

  FeedAd _ad;
  final List<FeedAd> _ads;
  int _index = 0;
  final StreamController<FeedAd?> _controller =
      StreamController<FeedAd?>.broadcast();
  final List<String> impressionIds = <String>[];
  final List<String> clickIds = <String>[];
  final List<String> clickedTargetUrls = <String>[];
  int refreshRotateCalls = 0;

  @override
  Stream<FeedAd?> streamActiveAd({String placement = 'home'}) async* {
    yield _ad;
    yield* _controller.stream;
  }

  @override
  Future<FeedAd?> refreshActiveAd({
    String placement = 'home',
    bool rotate = false,
  }) async {
    if (rotate) {
      refreshRotateCalls += 1;
      _index = (_index + 1) % _ads.length;
      _ad = _ads[_index];
      _controller.add(_ad);
    }
    return _ad;
  }

  @override
  Future<void> recordImpression(String adId) async {
    impressionIds.add(adId);
  }

  @override
  Future<void> recordClick(String adId) async {
    clickIds.add(adId);
    clickedTargetUrls.add(_ads.firstWhere((ad) => ad.id == adId).targetUrl);
  }
}

class _ErrorFeedAdsService extends FeedAdsService {
  @override
  Stream<FeedAd?> streamActiveAd({String placement = 'home'}) async* {
    throw Exception('feed ads failed');
  }

  @override
  Future<FeedAd?> refreshActiveAd({
    String placement = 'home',
    bool rotate = false,
  }) async {
    return null;
  }

  @override
  Future<void> recordImpression(String adId) async {}

  @override
  Future<void> recordClick(String adId) async {}
}

FeedAd _feedAd({
  required String id,
  String title = 'Промо баннер',
  String imageUrl = 'https://example.com/ad.jpg',
  String targetUrl = 'https://example.com',
}) {
  return FeedAd.fromMap(<String, dynamic>{
    'id': id,
    'title': title,
    'image_url': imageUrl,
    'target_url': targetUrl,
    'is_active': true,
    'placement': 'home',
    'created_at': '2026-07-03T10:00:00.000Z',
  });
}

class _FakeShowcaseService extends ShowcaseService {
  _FakeShowcaseService({
    List<ShowcaseItem>? items,
    this.onGetHomeShowcase,
    this.onRecordClick,
  }) : _items = items ??
            <ShowcaseItem>[
              for (var index = 0; index < 3; index++)
                _showcaseItem(
                  promotionId: 'promo-${index + 1}',
                  listingId: index == 0 ? 'listing-showcase' : 'listing-$index',
                  title: index == 0 ? 'Витрина' : 'Витрина $index',
                ),
            ];

  int homeShowcaseCalls = 0;
  int recordClickCalls = 0;
  final Future<List<ShowcaseItem>> Function(int callCount)? onGetHomeShowcase;
  final Future<void> Function(String promotionId)? onRecordClick;
  final List<ShowcaseItem> _items;

  @override
  Future<List<ShowcaseItem>> getShowcase() async {
    return List<ShowcaseItem>.from(_items);
  }

  @override
  Future<ShowcasePage> getShowcasePage({
    int limit = 20,
    String? cursor,
    String category = 'Все',
    String search = '',
  }) async {
    final start =
        (cursor ?? '').trim().isEmpty ? 0 : int.tryParse(cursor!) ?? 0;
    final filtered = _items.where((item) {
      final matchesCategory =
          category == 'Все' || item.category.trim() == category.trim();
      final query = search.trim().toLowerCase();
      final matchesSearch = query.isEmpty ||
          item.title.toLowerCase().contains(query) ||
          item.city.toLowerCase().contains(query);
      return matchesCategory && matchesSearch;
    }).toList(growable: false);
    final end = (start + limit).clamp(0, filtered.length);
    return ShowcasePage(
      items: filtered.sublist(start, end),
      hasMore: end < filtered.length,
      nextCursor: end < filtered.length ? '$end' : null,
    );
  }

  @override
  Future<List<ShowcaseItem>> getHomeShowcase() async {
    homeShowcaseCalls += 1;
    if (onGetHomeShowcase != null) {
      return onGetHomeShowcase!(homeShowcaseCalls);
    }
    return List<ShowcaseItem>.from(_items);
  }

  @override
  Future<void> recordImpression(String promotionId) async {}

  @override
  Future<void> recordClick(String promotionId) async {
    recordClickCalls += 1;
    await onRecordClick?.call(promotionId);
  }
}

class _FakeReviewsService extends ReviewsService {
  @override
  Stream<Map<String, dynamic>> streamSellerRating(String sellerId) {
    return Stream<Map<String, dynamic>>.value(
      const <String, dynamic>{'avg': 0.0, 'count': 0},
    );
  }
}

class _FakeNotificationsService extends NotificationsService {
  @override
  Stream<int> streamUnreadBadgeCount(String userId) {
    return Stream<int>.value(0);
  }
}

Listing _listing({
  required String id,
  required String title,
  String category = 'Все',
  String subcategory = 'Телефоны',
  bool hasVip = false,
  String vipStatus = 'active',
}) {
  final promotions = <String, dynamic>{
    'activeVip': <String, dynamic>{
      'type': 'vip',
      'title': 'VIP',
      'status': vipStatus,
      'endsAt': '2099-07-01T10:00:00.000Z',
      'costBonus': 150,
    },
  };
  return Listing.fromMap(<String, dynamic>{
    'id': id,
    'owner_id': 'user-1',
    'owner_email': 'user@example.com',
    'owner_name': 'User',
    'title': title,
    'description': 'Описание',
    'category': category,
    'subcategory': subcategory,
    'price': 1000,
    'phone': '+79990000000',
    'phone_hidden': false,
    'city': 'Москва',
    'delivery': const <String, dynamic>{'pickup': true},
    'photo_urls': const <String>[],
    'view_count': 0,
    'status': 'approved',
    if (hasVip) 'promotions': promotions,
    'rejection_reason': '',
    'can_promote': false,
    'created_at': '2026-07-01T10:00:00.000Z',
    'published_at': '2026-07-01T10:00:00.000Z',
  });
}

ShowcaseItem _showcaseItem({
  required String promotionId,
  required String listingId,
  required String title,
  String category = 'Электроника',
  DateTime? startsAt,
}) {
  return ShowcaseItem.fromMap(<String, dynamic>{
    'promotion_id': promotionId,
    'listing_id': listingId,
    'title': title,
    'price': 1500,
    'city': 'Москва',
    'seller_id': 'seller-1',
    'seller_name': 'Seller',
    'category': category,
    'starts_at': startsAt?.toIso8601String(),
    'impressions_count': 0,
    'clicks_count': 0,
  });
}
