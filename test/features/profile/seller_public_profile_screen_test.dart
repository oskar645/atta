import 'dart:async';

import 'package:atta/src/features/profile/seller_public_profile_screen.dart';
import 'package:atta/src/features/listings/listing_detail_screen.dart';
import 'package:atta/src/models/listing.dart';
import 'package:atta/src/services/admin_service.dart';
import 'package:atta/src/services/auth_service.dart';
import 'package:atta/src/services/chat_service.dart';
import 'package:atta/src/services/follow_service.dart';
import 'package:atta/src/services/listings_service.dart';
import 'package:atta/src/services/presence_service.dart';
import 'package:atta/src/services/profile_service.dart';
import 'package:atta/src/services/reviews_service.dart';
import 'package:atta/src/widgets/skeletons.dart';
import 'package:atta/src/widgets/standard_search_surface.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

void main() {
  testWidgets('profile active listings show skeleton on first load',
      (tester) async {
    final listings = _FakeSellerListingsService();
    listings.firstLoadCompleter = Completer<List<Listing>>();

    await tester.pumpWidget(_buildApp(listings: listings));
    await tester.pump();

    expect(find.byType(SkeletonListingCard), findsWidgets);
  });

  testWidgets('profile refresh keeps previous listings visible',
      (tester) async {
    final listings = _FakeSellerListingsService(
      initialItems: <Listing>[
        _listing('listing-1', 'Старое объявление'),
      ],
    );

    await tester.pumpWidget(_buildApp(listings: listings));
    await tester.pumpAndSettle();

    expect(find.text('Старое объявление'), findsOneWidget);

    listings.refreshCompleter = Completer<List<Listing>>();
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 400));
    await tester.pump();

    expect(find.text('Старое объявление'), findsOneWidget);
    expect(find.byType(SkeletonListingCard), findsNothing);

    listings.refreshCompleter!.complete(<Listing>[
      _listing('listing-1', 'Старое объявление'),
      _listing('listing-2', 'Новое объявление'),
    ]);
    await tester.pumpAndSettle();

    expect(find.text('Новое объявление'), findsOneWidget);
  });

  testWidgets('admin can copy seller userId from public profile',
      (tester) async {
    String? clipboardText;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          final data = Map<String, dynamic>.from(call.arguments as Map);
          clipboardText = data['text'] as String?;
          return null;
        }
        if (call.method == 'Clipboard.getData') {
          return <String, dynamic>{'text': clipboardText};
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );

    await tester.pumpWidget(
      _buildApp(
        listings: _FakeSellerListingsService(),
        auth: _FakeAuthService(isAdmin: true),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('admin_copy_user_id_button')),
        findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('admin_copy_user_id_button')));
    await tester.pump();

    final clipboard = await Clipboard.getData(Clipboard.kTextPlain);
    expect(clipboard?.text, 'seller-1');
    expect(find.text('ID скопирован'), findsOneWidget);
  });

  testWidgets('admin profile shows email and contact verification statuses',
      (tester) async {
    await tester.pumpWidget(
      _buildApp(
        listings: _FakeSellerListingsService(),
        showAdminFields: true,
        initialSellerPhone: '79991112233',
        initialSellerEmail: 'member@example.com',
        initialPhoneVerified: true,
        initialEmailVerified: false,
      ),
    );
    await tester.pumpAndSettle();

    expect(
        find.textContaining('+7 999 111 22 33 · Подтверждён'), findsOneWidget);
    expect(find.text('member@example.com · Не подтверждён'), findsOneWidget);
  });

  testWidgets('regular user does not see seller userId copy button',
      (tester) async {
    await tester.pumpWidget(
      _buildApp(
        listings: _FakeSellerListingsService(),
      ),
    );
    await tester.pumpAndSettle();

    expect(
        find.byKey(const ValueKey('admin_copy_user_id_button')), findsNothing);
  });

  testWidgets('empty seller userId does not show copy button', (tester) async {
    await tester.pumpWidget(
      _buildApp(
        listings: _FakeSellerListingsService(),
        auth: _FakeAuthService(isAdmin: true),
        sellerId: '',
      ),
    );
    await tester.pumpAndSettle();

    expect(
        find.byKey(const ValueKey('admin_copy_user_id_button')), findsNothing);
    expect(find.text('Продавец'), findsOneWidget);
  });

  testWidgets('active listings paginate without duplicates', (tester) async {
    final listings = _FakeSellerListingsService(
      initialItems: List<Listing>.generate(
        45,
        (index) => _listing(
          'listing-${index + 1}',
          'Активное ${index + 1}',
          createdAtMinute: 59 - index,
        ),
      ),
    );

    await tester.pumpWidget(_buildApp(listings: listings));
    await tester.pumpAndSettle();

    expect(find.text('Активное 1'), findsOneWidget);
    expect(find.text('Активное 21'), findsNothing);

    final activeState = tester.state(_activeListingsSectionFinder) as dynamic;
    await activeState.loadMore();
    await tester.pumpAndSettle();

    expect(find.text('Активное 21'), findsOneWidget);
    expect(find.text('Активное 1'), findsOneWidget);
    expect(
      listings.publicOwnerQueries
          .where((query) => query['status'] == 'approved')
          .map((query) => query['cursor']),
      contains('20'),
    );
  });

  testWidgets('completed tab shows sold and archived listings without opening',
      (tester) async {
    final listings = _FakeSellerListingsService(
      initialItems: <Listing>[
        _listing('archived-1', 'Снятое', status: 'archived'),
        _listing('sold-1', 'Проданное', status: 'sold'),
        _listing('deleted-1', 'Удалённое', status: 'deleted'),
        _listing('rejected-1', 'Отклонённое', status: 'rejected'),
        _listing('pending-1', 'На модерации', status: 'pending'),
      ],
    );

    await tester.pumpWidget(_buildApp(listings: listings));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Завершённые'));
    await tester.pumpAndSettle();

    expect(find.text('Снятое'), findsOneWidget);
    expect(find.text('Проданное'), findsOneWidget);
    expect(find.text('Продано'), findsOneWidget);
    expect(find.text('Снято с продажи'), findsOneWidget);
    expect(find.text('Удалённое'), findsNothing);
    expect(find.text('Отклонённое'), findsNothing);
    expect(find.text('На модерации'), findsNothing);
    await tester.ensureVisible(find.text('Снятое'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Снятое'));
    await tester.pumpAndSettle();
    expect(find.byType(ListingDetailScreen), findsNothing);
    expect(
      listings.publicOwnerQueries.any(
        (query) => query['publicMode'] == 'archive',
      ),
      isTrue,
    );
  });

  testWidgets('load more spinner is a single centered footer', (tester) async {
    final listings = _FakeSellerListingsService(
      initialItems: List<Listing>.generate(
        40,
        (index) => _listing(
          'listing-${index + 1}',
          'Активное ${index + 1}',
          createdAtMinute: 59 - index,
        ),
      ),
    );
    listings.loadMoreCompleter = Completer<List<Listing>>();

    await tester.pumpWidget(_buildApp(listings: listings));
    await tester.pumpAndSettle();
    final activeState = tester.state(_activeListingsSectionFinder) as dynamic;
    unawaited(activeState.loadMore() as Future<void>);
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    final spinnerCenter =
        tester.getCenter(find.byType(CircularProgressIndicator));
    final screenWidth =
        tester.view.physicalSize.width / tester.view.devicePixelRatio;
    expect((spinnerCenter.dx - screenWidth / 2).abs(), lessThan(24));

    listings.loadMoreCompleter!.complete(
      listings.itemsForTest.skip(20).toList(growable: false),
    );
    await tester.pumpAndSettle();
  });

  testWidgets('seller search is debounced and sent with owner scope',
      (tester) async {
    final listings = _FakeSellerListingsService(
      initialItems: <Listing>[
        _listing('toyota', 'Фара Toyota'),
        _listing('honda', 'Дверь Honda'),
      ],
    );

    await tester.pumpWidget(_buildApp(listings: listings));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Поиск в объявлениях продавца'),
      'Toyota',
    );
    await tester.pump(const Duration(milliseconds: 399));
    expect(listings.publicOwnerQueries.last['search'], '');
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pumpAndSettle();

    expect(listings.publicOwnerQueries.last['ownerId'], 'seller-1');
    expect(listings.publicOwnerQueries.last['search'], 'Toyota');
    expect(find.text('Фара Toyota'), findsOneWidget);
    expect(find.text('Дверь Honda'), findsNothing);
  });

  testWidgets('seller search is white and listings remain visible',
      (tester) async {
    final listings = _FakeSellerListingsService(
      initialItems: <Listing>[
        _listing('listing-1', 'Видимое объявление'),
      ],
    );

    await tester.pumpWidget(_buildApp(listings: listings));
    await tester.pumpAndSettle();

    final search = tester.widget<TextField>(
      find.widgetWithText(TextField, 'Поиск в объявлениях продавца'),
    );
    expect(search.textAlign, TextAlign.start);
    expect(search.textAlignVertical, TextAlignVertical.center);
    expect(search.decoration?.contentPadding, EdgeInsets.zero);
    expect(search.decoration?.fillColor, Colors.white);
    expect(find.byType(StandardSearchSurface), findsOneWidget);
    expect(find.text('Видимое объявление'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextField, 'Поиск в объявлениях продавца'),
      'Видимое',
    );
    await tester.pump();
    final activeSearch = tester.widget<TextField>(
      find.widgetWithText(TextField, 'Поиск в объявлениях продавца'),
    );
    expect(activeSearch.textAlign, TextAlign.start);
    expect(activeSearch.textAlignVertical, TextAlignVertical.center);
  });

  testWidgets('listing context keeps call action available', (tester) async {
    final listings = _FakeSellerListingsService();
    await tester.pumpWidget(
      _buildApp(
        listings: listings,
        profile: _NormalizedPhoneProfileService(),
        initialListingId: 'listing-1',
        initialHasCallContact: true,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Позвонить'), findsOneWidget);
    expect(find.text('Телефон скрыт'), findsNothing);

    await tester.tap(find.text('Позвонить'));
    await tester.pumpAndSettle();
    expect(listings.callContactRequests, <String>['listing-1']);
  });

  testWidgets('seller without a phone does not show a broken call action',
      (tester) async {
    await tester.pumpWidget(
      _buildApp(
        listings: _FakeSellerListingsService(),
        profile: _NoPhoneProfileService(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Позвонить'), findsNothing);
    expect(find.text('Написать'), findsOneWidget);
  });

  testWidgets('public account phone is not used without listing context',
      (tester) async {
    await tester.pumpWidget(
      _buildApp(
        listings: _FakeSellerListingsService(),
        profile: _NormalizedPhoneProfileService(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Позвонить'), findsNothing);
  });

  testWidgets('direct profile calls only a unique active listing contact',
      (tester) async {
    final listings = _FakeSellerListingsService();
    await tester.pumpWidget(
      _buildApp(
        listings: listings,
        profile: _UniqueListingPhoneProfileService(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Позвонить'), findsOneWidget);
    await tester.tap(find.text('Позвонить'));
    await tester.pumpAndSettle();
    expect(listings.ownerCallContactRequests, <String>['seller-1']);
  });

  testWidgets('chat listing context resolves call availability by listing id',
      (tester) async {
    final listings = _FakeSellerListingsService(
      initialItems: <Listing>[_listing('listing-1', 'Объявление')],
    );
    await tester.pumpWidget(
      _buildApp(
        listings: listings,
        initialListingId: 'listing-1',
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Позвонить'), findsOneWidget);
  });
}

Finder get _activeListingsSectionFinder {
  return find.byWidgetPredicate(
    (widget) =>
        widget.runtimeType.toString() == '_SellerListingsSection' &&
        (widget as dynamic).isArchive == false,
  );
}

Widget _buildApp({
  required _FakeSellerListingsService listings,
  _FakeAuthService? auth,
  ProfileService? profile,
  String sellerId = 'seller-1',
  String initialListingId = '',
  bool? initialHasCallContact,
  bool showAdminFields = false,
  String initialSellerPhone = '',
  String initialSellerEmail = '',
  bool initialPhoneVerified = false,
  bool initialEmailVerified = false,
}) {
  return MultiProvider(
    providers: [
      Provider<ProfileService>.value(value: profile ?? _FakeProfileService()),
      Provider<ReviewsService>.value(value: _FakeReviewsService()),
      Provider<ListingsService>.value(value: listings),
      Provider<ChatService>.value(value: _FakeChatService()),
      Provider<FollowService>.value(value: _FakeFollowService()),
      Provider<PresenceService>.value(value: _FakePresenceService()),
      Provider<AdminService>.value(value: _FakeAdminService()),
      Provider<AuthService>.value(value: auth ?? _FakeAuthService()),
    ],
    child: MaterialApp(
      home: SellerPublicProfileScreen(
        sellerId: sellerId,
        initialSellerName: 'Продавец',
        initialListingId: initialListingId,
        initialHasCallContact: initialHasCallContact,
        showAdminFields: showAdminFields,
        initialSellerPhone: initialSellerPhone,
        initialSellerEmail: initialSellerEmail,
        initialPhoneVerified: initialPhoneVerified,
        initialEmailVerified: initialEmailVerified,
      ),
    ),
  );
}

class _FakeSellerListingsService extends ListingsService {
  _FakeSellerListingsService({
    List<Listing> initialItems = const <Listing>[],
  }) : _items = List<Listing>.from(initialItems);

  List<Listing> _items;
  Completer<List<Listing>>? firstLoadCompleter;
  Completer<List<Listing>>? refreshCompleter;
  Completer<List<Listing>>? loadMoreCompleter;
  final List<Map<String, dynamic>> publicOwnerQueries =
      <Map<String, dynamic>>[];
  final List<String> callContactRequests = <String>[];
  final List<String> ownerCallContactRequests = <String>[];

  @override
  Future<String> getCallContact(String listingId) async {
    callContactRequests.add(listingId);
    return '79281234567';
  }

  @override
  Future<String> getOwnerCallContact(String ownerId) async {
    ownerCallContactRequests.add(ownerId);
    return '79281234567';
  }

  @override
  Future<Listing?> getListingById(String id) async {
    for (final item in _items) {
      if (item.id == id) return item;
    }
    return _listing(id, 'Объявление');
  }

  List<Listing> get itemsForTest => List<Listing>.from(_items);

  @override
  List<Listing> peekListingsByOwner(String ownerId) {
    return List<Listing>.from(_items);
  }

  @override
  Future<List<Listing>> getListingsByOwnerAll(String ownerId) async {
    if (firstLoadCompleter != null) {
      final items = await firstLoadCompleter!.future;
      _items = List<Listing>.from(items);
      return List<Listing>.from(_items);
    }
    return List<Listing>.from(_items);
  }

  @override
  Future<List<Listing>> refreshListingsByOwner(String ownerId) async {
    if (refreshCompleter != null) {
      final items = await refreshCompleter!.future;
      final deduped = <String, Listing>{
        for (final item in items) item.id: item
      };
      _items = deduped.values.toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      refreshCompleter = null;
      return List<Listing>.from(_items);
    }
    return List<Listing>.from(_items);
  }

  @override
  Future<ListingsFeedPage> getPublicOwnerListingsPage({
    required String ownerId,
    required String status,
    String search = '',
    int limit = 20,
    String? cursor,
    bool forceRefresh = false,
  }) async {
    publicOwnerQueries.add(<String, dynamic>{
      'ownerId': ownerId,
      'search': search,
      'limit': limit,
      if ((cursor ?? '').trim().isNotEmpty) 'cursor': cursor!.trim(),
      if (status == 'archive') 'publicMode': 'archive' else 'status': status,
    });
    if (forceRefresh && refreshCompleter != null) {
      final items = await refreshCompleter!.future;
      _items = List<Listing>.from(items);
      refreshCompleter = null;
    } else if ((cursor ?? '').trim().isEmpty &&
        status == 'approved' &&
        firstLoadCompleter != null) {
      final items = await firstLoadCompleter!.future;
      _items = List<Listing>.from(items);
      firstLoadCompleter = null;
    } else if ((cursor ?? '').trim().isNotEmpty && loadMoreCompleter != null) {
      await loadMoreCompleter!.future;
      loadMoreCompleter = null;
    }

    final allowed = status == 'archive'
        ? const <String>{'archived', 'sold'}
        : <String>{status};
    final normalizedSearch = search.trim().toLowerCase();
    final filtered = _items
        .where(
            (item) => item.ownerId == ownerId && allowed.contains(item.status))
        .where((item) =>
            normalizedSearch.isEmpty ||
            '${item.title} ${item.description}'
                .toLowerCase()
                .contains(normalizedSearch))
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final start = int.tryParse((cursor ?? '').trim()) ?? 0;
    final end = (start + limit).clamp(0, filtered.length);
    final slice = filtered.sublist(start, end);
    return ListingsFeedPage(
      items: slice,
      hasMore: end < filtered.length,
      nextCursor: end < filtered.length ? '$end' : null,
    );
  }
}

class _FakeProfileService extends ProfileService {
  @override
  Future<Map<String, dynamic>> getProfile(
    String uid, {
    bool forceRefresh = false,
  }) async {
    return <String, dynamic>{
      'id': uid,
      'display_name': 'Продавец',
      'avatar_url': '',
      'phone': '+79990000000',
      'created_at': '2026-08-12T10:00:00.000Z',
      'active_listings_count': 2,
      'archived_listings_count': 2,
    };
  }

  @override
  Stream<Map<String, dynamic>> streamProfile(
    String uid, {
    Map<String, dynamic>? seed,
  }) async* {
    yield <String, dynamic>{
      'id': uid,
      'display_name': 'Продавец',
      'avatar_url': '',
      'phone': '+79990000000',
      'created_at': '2026-08-12T10:00:00.000Z',
      'active_listings_count': 2,
      'archived_listings_count': 2,
    };
  }
}

class _NormalizedPhoneProfileService extends _FakeProfileService {
  @override
  Stream<Map<String, dynamic>> streamProfile(
    String uid, {
    Map<String, dynamic>? seed,
  }) async* {
    yield <String, dynamic>{
      'id': uid,
      'display_name': 'Продавец',
      'avatar_url': '',
      'normalized_phone': '79990000000',
      'created_at': '2026-08-12T10:00:00.000Z',
      'active_listings_count': 2,
      'archived_listings_count': 2,
    };
  }
}

class _NoPhoneProfileService extends _FakeProfileService {
  @override
  Stream<Map<String, dynamic>> streamProfile(
    String uid, {
    Map<String, dynamic>? seed,
  }) async* {
    yield <String, dynamic>{
      'id': uid,
      'display_name': 'Продавец без телефона',
      'avatar_url': '',
      'created_at': '2026-08-12T10:00:00.000Z',
      'active_listings_count': 2,
      'archived_listings_count': 2,
    };
  }
}

class _UniqueListingPhoneProfileService extends _FakeProfileService {
  @override
  Stream<Map<String, dynamic>> streamProfile(
    String uid, {
    Map<String, dynamic>? seed,
  }) async* {
    yield <String, dynamic>{
      'id': uid,
      'display_name': 'Продавец',
      'avatar_url': '',
      'created_at': '2026-08-12T10:00:00.000Z',
      'active_listings_count': 2,
      'archived_listings_count': 0,
      'has_unique_call_contact': true,
    };
  }
}

class _FakeReviewsService extends ReviewsService {
  @override
  Future<List<Map<String, dynamic>>> refreshSellerReviews(
      String sellerId) async {
    return const <Map<String, dynamic>>[];
  }

  @override
  Stream<Map<String, dynamic>> streamSellerRating(String sellerId) async* {
    yield const <String, dynamic>{'avg': 0.0, 'count': 0};
  }
}

class _FakeChatService extends ChatService {}

class _FakeFollowService extends FollowService {
  @override
  Stream<bool> streamIsFollowing({
    required String followerId,
    required String sellerId,
  }) async* {
    yield false;
  }
}

class _FakePresenceService extends PresenceService {
  @override
  Stream<bool> streamIsOnline(
    String uid, {
    Duration staleAfter = const Duration(minutes: 2),
  }) async* {
    yield false;
  }
}

class _FakeAdminService extends AdminService {
  @override
  Stream<bool> streamIsAdmin(String uid) {
    return Stream<bool>.value(false);
  }
}

class _FakeAuthService extends AuthService {
  _FakeAuthService({this.isAdmin = false});

  final bool isAdmin;

  @override
  AuthUser? get currentUser => AuthUser(uid: 'viewer-1', isAdmin: isAdmin);
}

Listing _listing(
  String id,
  String title, {
  String status = 'approved',
  int createdAtMinute = 0,
}) {
  final createdAt =
      '2026-07-01T10:${createdAtMinute.toString().padLeft(2, '0')}:00.000Z';
  return Listing.fromMap(<String, dynamic>{
    'id': id,
    'owner_id': 'seller-1',
    'owner_email': 'seller@example.com',
    'owner_name': 'Продавец',
    'title': title,
    'description': 'Описание',
    'category': 'Электроника',
    'subcategory': 'Телефоны',
    'price': 1000,
    'phone': '+79990000000',
    'phone_hidden': false,
    'city': 'Москва',
    'delivery': const <String, dynamic>{'pickup': true},
    'photo_urls': const <String>[],
    'view_count': 0,
    'status': status,
    'rejection_reason': '',
    'can_promote': false,
    'created_at': createdAt,
    'published_at': createdAt,
    if (status == 'archived' || status == 'sold') 'archived_at': createdAt,
  });
}
