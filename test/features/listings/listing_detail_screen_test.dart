import 'dart:async';
import 'package:atta/src/services/usage_analytics_service.dart';

import 'package:atta/src/features/listings/listing_detail_screen.dart';
import 'package:atta/src/features/wallet/wallet_screen.dart';
import 'package:atta/src/models/listing.dart';
import 'package:atta/src/models/wallet.dart';
import 'package:atta/src/services/admin_service.dart';
import 'package:atta/src/services/auth_service.dart';
import 'package:atta/src/services/chat_service.dart';
import 'package:atta/src/services/deep_link_service.dart';
import 'package:atta/src/services/favorites_service.dart';
import 'package:atta/src/services/listing_history_service.dart';
import 'package:atta/src/services/listings_service.dart';
import 'package:atta/src/services/presence_service.dart';
import 'package:atta/src/services/profile_service.dart';
import 'package:atta/src/services/reports_service.dart';
import 'package:atta/src/services/reviews_service.dart';
import 'package:atta/src/services/wallet_service.dart';
import 'package:atta/src/widgets/skeletons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
      'one real opening survives rebuild; reopen gets fresh event; admin navigation excluded',
      (tester) async {
    final analytics = _FakeUsageAnalytics();
    await tester.pumpWidget(_buildTestApp(analytics: analytics));
    await tester.pumpAndSettle();
    expect(analytics.events.length, 1);
    await tester.pumpWidget(
        _buildTestApp(analytics: analytics, platform: TargetPlatform.iOS));
    await tester.pumpAndSettle();
    expect(analytics.events.length, 1);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(_buildTestApp(analytics: analytics));
    await tester.pumpAndSettle();
    expect(analytics.events.toSet().length, 2);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
        _buildTestApp(analytics: analytics, trackUsageAnalytics: false));
    await tester.pumpAndSettle();
    expect(analytics.events.length, 2);
  });

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets('photo content starts three pixels below the app bar',
      (tester) async {
    await tester.pumpWidget(_buildTestApp());
    await tester.pumpAndSettle();

    final body = tester.widget<ListView>(
      find.byKey(const ValueKey('listing_detail_body')),
    );
    expect(body.padding, const EdgeInsets.fromLTRB(12, 3, 12, 20));
    expect(
      tester
          .getSize(
            find.byKey(
              const ValueKey('listing_detail_photo_bottom_gap'),
            ),
          )
          .height,
      10,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('similar listings error shows local retry only', (tester) async {
    await tester.pumpWidget(
      _buildTestApp(
        listingsService: _FakeListingsService(
          listing: _listingFixture(
            description:
                'Очень длинное описание для экрана объявления, чтобы гарантированно появились нижние секции и rebuild сценарий тоже был реалистичным.',
          ),
          similarError: Exception('similar failed'),
        ),
      ),
    );

    await tester.pumpAndSettle();
    expect(find.text('Test listing'), findsOneWidget);

    await tester.drag(find.byType(ListView).first, const Offset(0, -2500));
    await tester.pumpAndSettle();

    expect(
        find.text('Не удалось загрузить похожие объявления'), findsOneWidget);
    expect(find.text('Что-то пошло не так'), findsNothing);
  });

  testWidgets('reviews error shows local retry only', (tester) async {
    await tester.pumpWidget(
      _buildTestApp(
        reviewsService: _FakeReviewsService(
          refreshError: Exception('reviews failed'),
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('Test listing'), findsOneWidget);
    expect(find.text('Не удалось загрузить отзывы'), findsOneWidget);
    expect(find.text('Что-то пошло не так'), findsNothing);
  });

  testWidgets('duplicate requests are not fired on rebuild', (tester) async {
    final listingsService = _FakeListingsService(
      listing: _listingFixture(
        description: List<String>.filled(40, 'Длинное описание').join(' '),
      ),
    );

    await tester.pumpWidget(
      _buildTestApp(
        listingsService: listingsService,
      ),
    );

    await tester.pumpAndSettle();

    expect(listingsService.getListingRequests, 1);
    await tester.scrollUntilVisible(
      find.text('Показать полностью'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('Показать полностью'), findsOneWidget);

    await tester.tap(find.text('Показать полностью'));
    await tester.pump();

    expect(listingsService.getListingRequests, 1);
  });

  testWidgets('cached listing is shown immediately while detail refreshes',
      (tester) async {
    final listingsService = _CachedDetailListingsService();

    await tester.pumpWidget(
      _buildTestApp(
        listingsService: listingsService,
      ),
    );

    await tester.pump();

    expect(find.text('Test listing'), findsOneWidget);
    expect(find.byType(SkeletonBox), findsNothing);
    expect(listingsService.refreshRequests, 1);
  });

  testWidgets('listing title is shown below photos and not in app bar',
      (tester) async {
    const longTitle =
        'Очень длинное название объявления, которое должно переноситься на несколько строк и быть видно полностью';

    await tester.pumpWidget(
      _buildTestApp(
        listingsService: _FakeListingsService(
          listing: _listingFixture(title: longTitle),
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.text(longTitle),
      ),
      findsNothing,
    );
    expect(find.text(longTitle), findsOneWidget);

    final titleText = tester.widget<Text>(find.text(longTitle));
    expect(titleText.maxLines, isNull);
    expect(titleText.overflow, isNull);

    final priceFinder = find.textContaining('₽');
    expect(priceFinder, findsOneWidget);

    final titleTop = tester.getTopLeft(find.text(longTitle)).dy;
    final priceTop = tester.getTopLeft(priceFinder).dy;
    expect(titleTop, lessThan(priceTop));
  });

  testWidgets('video is the second gallery item and photos keep their order',
      (tester) async {
    await tester.pumpWidget(
      _buildTestApp(
        listingsService: _FakeListingsService(
          listing: _listingFixture(
            photoUrls: const [
              'https://example.com/1.jpg',
              'https://example.com/2.jpg'
            ],
            video: const ListingVideo(
              provider: 'vk',
              originalUrl: 'https://vk.com/video-1_2',
              videoId: '-1_2',
              playbackUrl: 'https://vk.com/video_ext.php?oid=-1&id=2',
              thumbnailUrl: 'https://example.com/video.jpg',
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('1/3'), findsOneWidget);
    expect(find.byIcon(Icons.play_arrow_rounded), findsNothing);

    await tester.drag(find.byType(PageView), const Offset(-500, 0));
    await tester.pumpAndSettle();
    expect(find.text('2/3'), findsOneWidget);
    expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
  });

  testWidgets('owner can open sell faster even when listing cannot be promoted',
      (tester) async {
    await tester.pumpWidget(
      _buildTestApp(
        listingsService: _FakeListingsService(
          listing: _listingFixture(
            ownerId: 'user-1',
            canPromote: false,
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('Продать быстрее'), findsOneWidget);
  });

  testWidgets('compact bonuses button keeps wallet navigation', (tester) async {
    await tester.pumpWidget(
      _buildTestApp(
        listingsService: _FakeListingsService(
          listing: _listingFixture(
            ownerId: 'user-1',
            canPromote: false,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final buttonFinder = find.widgetWithText(FilledButton, 'Получить бонусы');
    await tester.scrollUntilVisible(
      buttonFinder,
      240,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    expect(buttonFinder, findsOneWidget);
    expect(tester.getSize(buttonFinder).height, lessThanOrEqualTo(40));

    await tester.tap(buttonFinder);
    await tester.pumpAndSettle();
    expect(find.byType(WalletScreen), findsOneWidget);
  });

  testWidgets(
    'self-archived owner can edit and publish again from detail',
    (tester) async {
      final listingsService = _FakeListingsService(
        listing: _listingFixture(ownerId: 'user-1', status: 'archived'),
      );

      await tester.pumpWidget(_buildTestApp(listingsService: listingsService));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Управление объявлением'),
        240,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      expect(find.text('Редактировать'), findsOneWidget);
      expect(find.text('Опубликовать снова'), findsOneWidget);

      await tester.tap(find.text('Опубликовать снова'));
      await tester.pumpAndSettle();

      expect(listingsService.resubmitRequests, 1);
      expect(find.textContaining('На модерации'), findsWidgets);

      await _openDetailMenu(tester);
      expect(find.text('Опубликовать снова'), findsNothing);
      expect(find.text('Отправить на модерацию'), findsNothing);
    },
  );

  testWidgets(
    'rejected owner can edit and send to moderation from detail',
    (tester) async {
      await tester.pumpWidget(
        _buildTestApp(
          listingsService: _FakeListingsService(
            listing: _listingFixture(ownerId: 'user-1', status: 'rejected'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await _openDetailMenu(tester);

      expect(find.text('Редактировать'), findsOneWidget);
      expect(find.text('Отправить на модерацию'), findsOneWidget);
      expect(find.text('Опубликовать снова'), findsNothing);
    },
  );

  testWidgets('sold owner has no publish again action in detail',
      (tester) async {
    await tester.pumpWidget(
      _buildTestApp(
        listingsService: _FakeListingsService(
          listing: _listingFixture(ownerId: 'user-1', status: 'sold'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await _openDetailMenu(tester);

    expect(find.text('Опубликовать снова'), findsNothing);
    expect(find.text('Отправить на модерацию'), findsNothing);
  });

  testWidgets('deleted owner has no publish again action in detail',
      (tester) async {
    await tester.pumpWidget(
      _buildTestApp(
        listingsService: _FakeListingsService(
          listing: _listingFixture(ownerId: 'user-1', status: 'deleted'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await _openDetailMenu(tester);

    expect(find.text('Опубликовать снова'), findsNothing);
    expect(find.text('Отправить на модерацию'), findsNothing);
  });

  testWidgets('admin-archived owner has no publish again action in detail',
      (tester) async {
    await tester.pumpWidget(
      _buildTestApp(
        listingsService: _FakeListingsService(
          listing: _listingFixture(
            ownerId: 'user-1',
            status: 'archived',
            moderatedBy: 'admin-1',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await _openDetailMenu(tester);

    expect(find.text('Опубликовать снова'), findsNothing);
    expect(find.text('Отправить на модерацию'), findsNothing);
  });

  testWidgets('non-owner sees no owner actions in detail', (tester) async {
    await tester.pumpWidget(
      _buildTestApp(
        listingsService: _FakeListingsService(
          listing: _listingFixture(status: 'approved'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await _openDetailMenu(tester);

    expect(find.text('Редактировать'), findsNothing);
    expect(find.text('Опубликовать снова'), findsNothing);
    expect(find.text('Отправить на модерацию'), findsNothing);
  });

  testWidgets('listing detail shows formatted russian phone', (tester) async {
    await tester.pumpWidget(_buildTestApp());

    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.textContaining('Телефон:'),
      300,
      scrollable: find.byType(Scrollable).first,
    );

    expect(find.textContaining('+7 999 000 00 00'), findsWidgets);
  });

  testWidgets('listing detail shows clothes size when present', (tester) async {
    await tester.pumpWidget(
      _buildTestApp(
        listingsService: _FakeListingsService(
          listing: _listingFixture(
            category: 'Одежда',
            subcategory: 'Женская одежда',
            clothesSize: 'XL',
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('Размер: XL'), findsOneWidget);
  });

  testWidgets('old listing without clothes size does not show size row',
      (tester) async {
    await tester.pumpWidget(
      _buildTestApp(
        listingsService: _FakeListingsService(
          listing: _listingFixture(
            category: 'Одежда',
            subcategory: 'Женская одежда',
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.textContaining('Размер:'), findsNothing);
  });

  testWidgets('listing detail shows OEM part number when present',
      (tester) async {
    await tester.pumpWidget(
      _buildTestApp(
        listingsService: _FakeListingsService(
          listing: _listingFixture(
            category: 'Запчасти',
            subcategory: 'Оптика',
            oemPartNumber: '81150-06C70',
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Номер детали (OEM)'),
      300,
      scrollable: find.byType(Scrollable).first,
    );

    expect(find.text('Номер детали (OEM)'), findsOneWidget);
    expect(find.text('81150-06C70'), findsOneWidget);
  });

  testWidgets('old listing without OEM does not show OEM row', (tester) async {
    await tester.pumpWidget(
      _buildTestApp(
        listingsService: _FakeListingsService(
          listing: _listingFixture(
            category: 'Запчасти',
            subcategory: 'Оптика',
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('Номер детали (OEM)'), findsNothing);
  });

  testWidgets('listing detail hides empty optional transport fields',
      (tester) async {
    await tester.pumpWidget(
      _buildTestApp(
        listingsService: _FakeListingsService(
          listing: Listing.fromMap(<String, dynamic>{
            ..._listingFixture().toMap(),
            'car': <String, dynamic>{
              'brand': 'Changan',
              'model': 'UNI-Z',
              'generation': 'I',
            },
          }),
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('Пробег'), findsNothing);
    expect(find.text('Кузов'), findsNothing);
    expect(find.text('Топливо'), findsNothing);
    expect(find.text('Коробка'), findsNothing);
    expect(find.text('Привод'), findsNothing);
    expect(find.text('Состояние'), findsNothing);
    expect(find.text('Цвет'), findsNothing);
    expect(find.text('ПТС'), findsNothing);
  });

  testWidgets('favorite toggle in detail does not reload listing', (
    tester,
  ) async {
    final listingsService = _FakeListingsService();
    final favoritesService = _FakeFavoritesService();

    await tester.pumpWidget(
      _buildTestApp(
        listingsService: listingsService,
        favoritesService: favoritesService,
      ),
    );

    await tester.pumpAndSettle();

    expect(listingsService.getListingRequests, 1);
    expect(find.byIcon(Icons.favorite_border), findsOneWidget);

    await tester.tap(find.byIcon(Icons.favorite_border).first);
    await tester.pump();
    await tester.pumpAndSettle();

    expect(favoritesService.toggleCalls, 1);
    expect(listingsService.getListingRequests, 1);
    expect(find.text('Test listing'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('detail screen labels seller reviews explicitly', (tester) async {
    await tester.pumpWidget(
      _buildTestApp(
        reviewsService: _FakeReviewsService(
          rows: <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 'review-1',
              'rating': 5,
              'seller_id': 'seller-1',
            },
          ],
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('Отзывы продавца'), findsOneWidget);
  });

  testWidgets('detail shows supplied rating without loading review list',
      (tester) async {
    final reviews = _FakeReviewsService(
      refreshError: Exception('reviews should not load'),
    );
    final listing = Listing.fromMap(<String, dynamic>{
      ..._listingFixture().toMap(),
      'rating_avg': 4.5,
      'rating_count': 2,
    });
    await tester.pumpWidget(_buildTestApp(
      listingsService: _FakeListingsService(listing: listing),
      reviewsService: reviews,
    ));

    await tester.pumpAndSettle();

    expect(find.text('4.5'), findsOneWidget);
    expect(find.text('(2)'), findsOneWidget);
    expect(reviews.refreshCalls, 0);
  });

  testWidgets('iOS listing detail bottom scroll uses clamping physics',
      (tester) async {
    await tester.pumpWidget(
      _buildTestApp(platform: TargetPlatform.iOS),
    );
    await tester.pumpAndSettle();

    final bodyList = tester.widget<ListView>(_detailBodyListView());

    expect(bodyList.physics, isA<ClampingScrollPhysics>());
  });

  testWidgets('Android listing detail scroll physics remains unchanged',
      (tester) async {
    await tester.pumpWidget(
      _buildTestApp(platform: TargetPlatform.android),
    );
    await tester.pumpAndSettle();

    final bodyList = tester.widget<ListView>(_detailBodyListView());

    expect(bodyList.physics, isNull);
  });

  testWidgets('iOS similar listings empty rebuild keeps bottom position stable',
      (tester) async {
    final listingsService = _DelayedSimilarListingsService(
      listing: _listingFixture(
        description: List<String>.filled(80, 'Длинное описание').join(' '),
      ),
    );

    await tester.pumpWidget(
      _buildTestApp(
        listingsService: listingsService,
        platform: TargetPlatform.iOS,
      ),
    );
    await tester.pump();
    await tester.pump();

    final scrollable = tester.state<ScrollableState>(
      find.descendant(
        of: _detailBodyListView(),
        matching: find.byType(Scrollable),
      ),
    );
    scrollable.position.jumpTo(scrollable.position.maxScrollExtent);
    await tester.pump();
    final before = scrollable.position.pixels;

    listingsService.completeSimilar(const <Listing>[]);
    await tester.pump();
    await tester.pump();

    expect(scrollable.position.pixels, before);
  });

  testWidgets('bottom safe-area inset remains stable on listing detail',
      (tester) async {
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(
          padding: EdgeInsets.only(bottom: 34),
          viewPadding: EdgeInsets.only(bottom: 34),
        ),
        child: _buildTestApp(platform: TargetPlatform.iOS),
      ),
    );
    await tester.pumpAndSettle();

    final bottomSafeArea = tester.widget<SafeArea>(
      find
          .ancestor(
            of: find.text('Позвонить'),
            matching: find.byType(SafeArea),
          )
          .first,
    );

    expect(bottomSafeArea.top, isFalse);
    expect(bottomSafeArea.bottom, isTrue);
  });

  testWidgets('listing without contact hides call and keeps chat action',
      (tester) async {
    await tester.pumpWidget(
      _buildTestApp(
        listingsService: _FakeListingsService(
          listing: _listingFixture(phone: ''),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Позвонить').hitTestable(), findsNothing);
    expect(find.text('Написать'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Телефон: не указан'),
      300,
      scrollable: find.descendant(
        of: _detailBodyListView(),
        matching: find.byType(Scrollable),
      ),
    );
    expect(find.text('Телефон: не указан'), findsOneWidget);
  });

  testWidgets('hidden listing phone keeps call and chat actions',
      (tester) async {
    await tester.pumpWidget(
      _buildTestApp(
        listingsService: _FakeListingsService(
          listing: _listingFixture(
            phone: '',
            phoneHidden: true,
            hasCallContact: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Позвонить'), findsOneWidget);
    expect(find.text('Написать'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Телефон: скрыт'),
      300,
      scrollable: find.descendant(
        of: _detailBodyListView(),
        matching: find.byType(Scrollable),
      ),
    );
    expect(find.text('Телефон: скрыт'), findsOneWidget);
  });

  testWidgets('call action resolves contact for the current listing',
      (tester) async {
    final listings = _FakeListingsService();
    await tester.pumpWidget(_buildTestApp(listingsService: listings));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Позвонить'));
    await tester.pumpAndSettle();

    expect(listings.callContactRequests, <String>['listing-1']);
  });
}

Finder _detailBodyListView() {
  return find.byKey(const ValueKey('listing_detail_body'));
}

Future<void> _openDetailMenu(WidgetTester tester) async {
  await tester.tap(find.byType(PopupMenuButton<String>));
  await tester.pumpAndSettle();
}

Widget _buildTestApp({
  ListingsService? listingsService,
  ReviewsService? reviewsService,
  ProfileService? profileService,
  FavoritesService? favoritesService,
  TargetPlatform? platform,
  UsageAnalyticsService? analytics,
  bool trackUsageAnalytics = true,
}) {
  return MultiProvider(
    providers: [
      Provider<UsageAnalyticsService>.value(
          value: analytics ?? _FakeUsageAnalytics()),
      Provider<AuthService>.value(value: _FakeAuthService()),
      Provider<AdminService>.value(value: _FakeAdminService()),
      Provider<ListingsService>.value(
        value: listingsService ?? _FakeListingsService(),
      ),
      Provider<FavoritesService>.value(
        value: favoritesService ?? _FakeFavoritesService(),
      ),
      Provider<ChatService>.value(value: ChatService()),
      ChangeNotifierProvider<ListingHistoryService>.value(
        value: ListingHistoryService(),
      ),
      Provider<PresenceService>.value(value: _FakePresenceService()),
      Provider<ProfileService>.value(
        value: profileService ?? _FakeProfileService(),
      ),
      Provider<DeepLinkService>.value(value: DeepLinkService()),
      Provider<ReportsService>.value(value: ReportsService()),
      Provider<ReviewsService>.value(
        value: reviewsService ?? _FakeReviewsService(),
      ),
      Provider<WalletService>.value(value: _FakeWalletService()),
    ],
    child: MaterialApp(
      theme: platform == null ? null : ThemeData(platform: platform),
      home: ListingDetailScreen(
          listingId: 'listing-1', trackUsageAnalytics: trackUsageAnalytics),
    ),
  );
}

Listing _listingFixture({
  String title = 'Test listing',
  String? description,
  bool canPromote = true,
  String ownerId = 'seller-1',
  String status = 'approved',
  String? moderatedBy,
  String category = 'Авто',
  String subcategory = 'Седан',
  String? clothesSize,
  String? oemPartNumber,
  String phone = '+79990000000',
  bool phoneHidden = false,
  bool? hasCallContact,
  List<String> photoUrls = const <String>[],
  ListingVideo? video,
}) {
  return Listing.fromMap(<String, dynamic>{
    'id': 'listing-1',
    'owner_id': ownerId,
    'owner_email': 'seller@example.com',
    'owner_name': 'Seller',
    'title': title,
    'description': description ?? 'Описание объявления',
    'category': category,
    'subcategory': subcategory,
    'clothes_size': clothesSize,
    'oem_part_number': oemPartNumber,
    'price': 1200000,
    'phone': phone,
    'phone_hidden': phoneHidden,
    if (hasCallContact != null) 'has_call_contact': hasCallContact,
    'city': 'Москва',
    'delivery': <String, dynamic>{'pickup': true},
    'photo_urls': photoUrls,
    'video': video?.toMap(),
    'view_count': 3,
    'status': status,
    'rejection_reason': '',
    'moderated_by': moderatedBy,
    'can_promote': canPromote,
    'created_at': '2026-06-20T10:00:00.000Z',
    'published_at': '2026-06-20T10:00:00.000Z',
    if (category == 'Авто')
      'car': <String, dynamic>{
        'brand': 'Toyota',
        'model': 'Camry',
        'year': 2020,
        'mileage_km': 12000,
        'body_type': 'Седан',
        'fuel': 'Бензин',
        'engine_volume': 2.5,
        'power_hp': 181,
        'transmission': 'Автомат',
        'drive': 'Передний',
        'condition': 'Хорошее',
        'color': 'Белый',
      },
  });
}

class _FakeAuthService extends AuthService {
  @override
  AuthUser? get currentUser => const AuthUser(uid: 'user-1');

  @override
  bool get isAuthenticated => true;
}

class _FakeAdminService extends AdminService {
  @override
  Stream<bool> streamIsAdmin(String uid) => Stream<bool>.value(false);
}

class _FakeListingsService extends ListingsService {
  _FakeListingsService({
    Listing? listing,
    this.similarError,
  }) : _listing = listing ?? _listingFixture();

  Listing _listing;
  final Object? similarError;
  int getListingRequests = 0;
  int similarRequests = 0;
  int resubmitRequests = 0;
  final List<String> callContactRequests = <String>[];

  @override
  Future<String> getCallContact(String listingId) async {
    callContactRequests.add(listingId);
    return '79990000000';
  }

  @override
  Future<Listing?> getListingById(String id) async {
    getListingRequests += 1;
    return _listing;
  }

  @override
  Future<Listing?> resubmitListing({required String listingId}) async {
    resubmitRequests += 1;
    _listing = Listing.fromMap(<String, dynamic>{
      ..._listing.toMap(),
      'status': 'pending',
      'rejection_reason': '',
      'moderated_by': null,
    });
    return _listing;
  }

  @override
  Future<List<Listing>> getSimilarListings(
    Listing base, {
    int limit = 10,
  }) async {
    similarRequests += 1;
    if (similarError != null) {
      throw similarError!;
    }
    return <Listing>[
      Listing.fromMap(<String, dynamic>{
        ..._listingFixture().toMap(),
        'id': 'listing-2',
        'title': 'Similar listing',
      }),
    ];
  }

  @override
  Future<void> incrementView(String listingId) async {}
}

class _CachedDetailListingsService extends ListingsService {
  _CachedDetailListingsService() : _listing = _listingFixture();

  final Listing _listing;
  final Completer<Listing?> _refreshCompleter = Completer<Listing?>();
  int refreshRequests = 0;

  @override
  Listing? peekListingById(String id) => _listing;

  @override
  Future<Listing?> refreshListingById(String listingId) async {
    refreshRequests += 1;
    return _refreshCompleter.future;
  }

  @override
  Future<Listing?> getListingById(String id) async {
    return _listing;
  }

  @override
  Future<List<Listing>> getSimilarListings(
    Listing base, {
    int limit = 10,
  }) async {
    return const <Listing>[];
  }

  @override
  Future<void> incrementView(String listingId) async {}
}

class _DelayedSimilarListingsService extends _FakeListingsService {
  _DelayedSimilarListingsService({
    required super.listing,
  });

  final Completer<List<Listing>> _similarCompleter = Completer<List<Listing>>();

  void completeSimilar(List<Listing> items) {
    _similarCompleter.complete(items);
  }

  @override
  Future<List<Listing>> getSimilarListings(
    Listing base, {
    int limit = 10,
  }) {
    similarRequests += 1;
    return _similarCompleter.future;
  }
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

class _FakePresenceService extends PresenceService {
  @override
  Stream<bool> streamIsOnline(
    String uid, {
    Duration staleAfter = const Duration(minutes: 2),
  }) {
    return Stream<bool>.value(false);
  }
}

class _FakeProfileService extends ProfileService {
  @override
  Future<Map<String, dynamic>> getProfile(
    String uid, {
    bool forceRefresh = false,
  }) async {
    return <String, dynamic>{
      'display_name': 'Seller',
      'avatar_url': '',
    };
  }
}

class _FakeReviewsService extends ReviewsService {
  _FakeReviewsService({
    this.refreshError,
    this.rows = const <Map<String, dynamic>>[],
  });

  final Object? refreshError;
  final List<Map<String, dynamic>> rows;
  int refreshCalls = 0;

  @override
  List<Map<String, dynamic>> peekSellerReviews(String sellerId) {
    return List<Map<String, dynamic>>.from(rows);
  }

  @override
  Future<List<Map<String, dynamic>>> refreshSellerReviews(
    String sellerId,
  ) async {
    refreshCalls += 1;
    if (refreshError != null) {
      throw refreshError!;
    }
    return List<Map<String, dynamic>>.from(rows);
  }
}

class _FakeWalletService extends WalletService {
  @override
  Future<Wallet?> maybeCheckAccrualOncePerSession() async {
    return const Wallet(
      balance: 100,
      maxBalance: 1000,
      welcomeBonus: 100,
      dailyBonusAmount: 15,
      lastDailyBonusAt: null,
      canClaimDailyBonus: false,
      nextDailyBonusAt: null,
      lastBonusAccrualAt: null,
      nextAccrualAt: null,
      daysUntilNextAccrual: 0,
      secondsUntilNextAccrual: 0,
    );
  }

  @override
  Future<Wallet> getWallet({bool forceRefresh = false}) async {
    return const Wallet(
      balance: 100,
      maxBalance: 1000,
      welcomeBonus: 100,
      dailyBonusAmount: 15,
      lastDailyBonusAt: null,
      canClaimDailyBonus: false,
      nextDailyBonusAt: null,
      lastBonusAccrualAt: null,
      nextAccrualAt: null,
      daysUntilNextAccrual: 0,
      secondsUntilNextAccrual: 0,
    );
  }
}

class _FakeUsageAnalytics extends UsageAnalyticsService {
  final events = <String>[];
  @override
  Future<void> listingOpen(String listingId, String eventId) async {
    events.add(eventId);
  }
}
