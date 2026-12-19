import 'package:atta/src/widgets/listing_promotion_badges.dart';
import 'dart:typed_data';

import 'package:atta/src/models/listing.dart';
import 'package:atta/src/services/reviews_service.dart';
import 'package:atta/src/widgets/media_preview_box.dart';
import 'package:atta/src/widgets/listing_card.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  testWidgets('card uses seller rating already included with listing',
      (tester) async {
    final listing = Listing.fromMap(<String, dynamic>{
      ..._listing().toMap(),
      'owner': <String, dynamic>{'rating_avg': 4.8, 'rating_count': 12},
    });
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 220,
          height: 320,
          child: ListingCard(
            listing: listing,
            isFav: false,
            isSeen: false,
            reviews: _NeverLoadRatingService(),
            onToggleFav: (_) {},
            onOpen: () {},
          ),
        ),
      ),
    ));
    expect(find.text('4.8'), findsOneWidget);
    expect(find.text('(12)'), findsOneWidget);
  });

  testWidgets('seller rating does not follow a reused card position',
      (tester) async {
    final reviews = _OwnerRatingsService();
    Future<void> show(String ownerId) async {
      final listing = Listing.fromMap(<String, dynamic>{
        ..._listing().toMap(),
        'owner_id': ownerId,
      });
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 220,
            height: 320,
            child: ListingCard(
              listing: listing,
              isFav: false,
              isSeen: false,
              reviews: reviews,
              onToggleFav: (_) {},
              onOpen: () {},
            ),
          ),
        ),
      ));
      await tester.pump();
    }

    await show('user-1');
    expect(find.text('4.8'), findsOneWidget);
    expect(find.text('(12)'), findsOneWidget);

    await show('user-2');
    expect(find.text('4.8'), findsNothing);
    expect(find.text('(12)'), findsNothing);
    expect(find.text('0.0'), findsOneWidget);
    expect(find.text('(0)'), findsOneWidget);
  });
  testWidgets('media preview decodes network image near its rendered size',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(devicePixelRatio: 3),
          child: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 200,
                height: 100,
                child: MediaPreviewBox(
                  imageUrl: 'https://example.com/listing.jpg',
                ),
              ),
            ),
          ),
        ),
      ),
    );

    final image = tester.widget<CachedNetworkImage>(
      find.byType(CachedNetworkImage),
    );
    expect(image.memCacheWidth, 600);
    expect(image.memCacheHeight, 300);
  });

  testWidgets(
      'listing photo loading uses a clean placeholder only when opted in',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 200,
            height: 150,
            child: MediaPreviewBox(
              imageUrl: 'https://example.com/listing.jpg',
              listingLoadingPlaceholder: true,
            ),
          ),
        ),
      ),
    );

    final image = tester.widget<CachedNetworkImage>(
      find.byType(CachedNetworkImage),
    );
    final placeholder = image.placeholder!(
      tester.element(find.byType(CachedNetworkImage)),
      image.imageUrl,
    );
    expect(
        placeholder.key, const ValueKey('listing_photo_loading_placeholder'));
    expect(find.text('Загрузка фото...'), findsNothing);
  });

  testWidgets('listing card uses one cool three-layer outer shadow',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 220,
            height: 320,
            child: ListingCard(
              listing: _listing(),
              isFav: false,
              isSeen: false,
              reviews: _FakeReviewsService(),
              onToggleFav: (_) {},
              onOpen: () {},
            ),
          ),
        ),
      ),
    );

    final shadowDecorations = tester
        .widgetList<DecoratedBox>(
          find.descendant(
            of: find.byType(ListingCard),
            matching: find.byType(DecoratedBox),
          ),
        )
        .map((widget) => widget.decoration)
        .whereType<BoxDecoration>()
        .where(
      (decoration) {
        final shadows = decoration.boxShadow;
        return shadows?.length == 3 &&
            shadows![0].color == const Color(0x38547CA5) &&
            shadows[0].blurRadius == 3 &&
            shadows[0].offset == Offset.zero &&
            shadows[1].color == const Color(0x20547CA5) &&
            shadows[1].blurRadius == 10 &&
            shadows[1].offset == const Offset(0, 1) &&
            shadows[2].color == const Color(0x10547CA5) &&
            shadows[2].blurRadius == 22 &&
            shadows[2].offset == const Offset(0, 4);
      },
    );

    expect(shadowDecorations, hasLength(1));
    final material = tester.widget<Material>(
      find
          .descendant(
            of: find.byType(ListingCard),
            matching: find.byType(Material),
          )
          .first,
    );
    expect(material.color, Colors.white);
    final shape = material.shape! as RoundedRectangleBorder;
    expect(shape.side, BorderSide.none);
    expect(
      tester
          .widgetList<ClipRRect>(
            find.descendant(
              of: find.byType(ListingCard),
              matching: find.byType(ClipRRect),
            ),
          )
          .any(
            (clip) =>
                clip.borderRadius ==
                const BorderRadius.only(
                  topLeft: Radius.circular(12),
                  topRight: Radius.circular(12),
                  bottomLeft: Radius.circular(6),
                  bottomRight: Radius.circular(6),
                ),
          ),
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('listing card keeps dark surface in dark theme', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: SizedBox(
            width: 220,
            height: 320,
            child: ListingCard(
              listing: _listing(),
              isFav: false,
              isSeen: false,
              reviews: _FakeReviewsService(),
              onToggleFav: (_) {},
              onOpen: () {},
            ),
          ),
        ),
      ),
    );

    final material = tester.widget<Material>(
      find
          .descendant(
            of: find.byType(ListingCard),
            matching: find.byType(Material),
          )
          .first,
    );
    expect(material.color, ThemeData.dark().colorScheme.surface);
  });

  testWidgets('viewed badge is visible and readable', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 220,
            height: 320,
            child: ListingCard(
              listing: _listing(),
              isFav: false,
              isSeen: true,
              reviews: _FakeReviewsService(),
              onToggleFav: (_) {},
              onOpen: () {},
            ),
          ),
        ),
      ),
    );

    expect(find.byKey(const ValueKey('listing_seen_badge')), findsOneWidget);
    expect(find.text('Просмотрено'), findsOneWidget);

    final badgePositioned = tester.widget<Positioned>(
      find.ancestor(
        of: find.byKey(const ValueKey('listing_seen_badge')),
        matching: find.byType(Positioned),
      ),
    );
    expect(badgePositioned.right, 8);
    expect(badgePositioned.left, isNull);

    final badgeContainer = tester.widget<Container>(
      find.byKey(const ValueKey('listing_seen_badge_container')),
    );
    expect(
      badgeContainer.padding,
      const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
    );

    final badgeText = tester.widget<Text>(
      find.byKey(const ValueKey('listing_seen_badge')),
    );
    expect(badgeText.style?.fontSize, 9);
    expect(
        tester
            .getSize(find.byKey(const ValueKey('listing_seen_badge_container')))
            .height,
        lessThan(24));
  });

  testWidgets('seller rating stays visible when seller has no reviews',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 220,
            height: 320,
            child: ListingCard(
              listing: _listing(),
              isFav: false,
              isSeen: false,
              reviews: _FakeReviewsService(),
              onToggleFav: (_) {},
              onOpen: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Рейтинг продавца'), findsNothing);
    expect(find.byIcon(Icons.star), findsOneWidget);
    expect(find.text('0.0'), findsOneWidget);
    expect(find.text('(0)'), findsOneWidget);
  });

  testWidgets('seller rating shows star value and review count without label',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 220,
            height: 320,
            child: ListingCard(
              listing: _listing(),
              isFav: false,
              isSeen: false,
              reviews: _RatedFakeReviewsService(),
              onToggleFav: (_) {},
              onOpen: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Рейтинг продавца'), findsNothing);
    expect(find.byIcon(Icons.star), findsOneWidget);
    expect(find.text('4.7'), findsOneWidget);
    expect(find.text('(3)'), findsOneWidget);
  });

  testWidgets('VIP card fits long content with enlarged system text',
      (tester) async {
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(2)),
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 160,
              height: 222,
              child: ListingCard(
                listing: _listing(
                  title:
                      'Очень длинное название объявления для маленького экрана',
                  city: 'Санкт-Петербург, Петроградский район',
                  price: 999999999,
                  vip: true,
                ),
                isFav: false,
                isSeen: false,
                reviews: _RatedFakeReviewsService(),
                onToggleFav: (_) {},
                onOpen: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('VIP'), findsOneWidget);
    expect(find.byType(VipCrown), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('city and VIP bottom row stays inside compact and wide cards',
      (tester) async {
    for (final width in [160.0, 180.0, 195.0, 215.0]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: width,
              height: width * 1.3875,
              child: ListingCard(
                listing: _listing(city: 'Гудермес', vip: true),
                isFav: false,
                isSeen: false,
                reviews: _FakeReviewsService(),
                onToggleFav: (_) {},
                onOpen: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final cardRect = tester.getRect(find.byType(ListingCard));
      expect(tester.getRect(find.text('Гудермес')).bottom,
          lessThan(cardRect.bottom));
      expect(
          tester.getRect(find.text('VIP')).bottom, lessThan(cardRect.bottom));
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('ordinary card fits the compact grid proportion', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 160,
            height: 222,
            child: ListingCard(
              listing: _listing(
                title: 'Длинное название обычного объявления для проверки',
                city: 'Нижний Новгород, Автозаводский район',
                price: 999999999,
              ),
              isFav: false,
              isSeen: false,
              reviews: _RatedFakeReviewsService(),
              onToggleFav: (_) {},
              onOpen: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
  });

  testWidgets('price reduction is secondary and fits compact cards',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 160,
            height: 222,
            child: ListingCard(
              listing: _listing(
                price: 1190000,
                previousPrice: 1250000,
                priceReducedAt: DateTime.now(),
              ),
              isFav: false,
              isSeen: false,
              reviews: _FakeReviewsService(),
              onToggleFav: (_) {},
              onOpen: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final currentPrice = tester.widget<Text>(
      find.byKey(const ValueKey('listing_current_price')),
    );
    final previousPrice = tester.widget<Text>(
      find.byKey(const ValueKey('listing_previous_price')),
    );
    final arrow = tester.widget<Icon>(
      find.byKey(const ValueKey('listing_price_down_arrow')),
    );

    expect(currentPrice.style?.fontSize, 15);
    expect(currentPrice.style?.fontWeight, FontWeight.w800);
    expect(previousPrice.data?.replaceAll('\u00a0', ' '), '1 250 000');
    expect(
        previousPrice.style?.fontSize, lessThan(currentPrice.style!.fontSize!));
    expect(previousPrice.style?.decoration, TextDecoration.lineThrough);
    expect(previousPrice.style?.fontSize, lessThan(8));
    expect(arrow.icon, Icons.arrow_downward);
    expect(arrow.size, 15);
    expect(arrow.weight, 800);
    expect(arrow.color, Colors.blue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('long reduced prices stay inside ordinary and VIP cards',
      (tester) async {
    for (final isVip in <bool>[false, true]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 160,
              height: 222,
              child: ListingCard(
                listing: _listing(
                  price: 999999999999,
                  previousPrice: 1000000000000,
                  priceReducedAt: DateTime.now(),
                  vip: isVip,
                ),
                isFav: false,
                isSeen: false,
                reviews: _FakeReviewsService(),
                onToggleFav: (_) {},
                onOpen: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final cardRect = tester.getRect(find.byType(ListingCard));
      final previousPriceRect =
          tester.getRect(find.byKey(const ValueKey('listing_previous_price')));
      final arrowRect = tester
          .getRect(find.byKey(const ValueKey('listing_price_down_arrow')));

      expect(previousPriceRect.right, lessThanOrEqualTo(cardRect.right));
      expect(arrowRect.right, lessThanOrEqualTo(cardRect.right));
      expect(arrowRect.bottom, lessThan(cardRect.bottom));
      expect(tester.takeException(), isNull);
    }
  });

  for (final scenario in <({String name, int width, int height})>[
    (name: 'horizontal photo', width: 1200, height: 800),
    (name: 'vertical photo', width: 800, height: 1200),
    (name: 'square photo', width: 1000, height: 1000),
    (name: 'very wide photo', width: 2400, height: 600),
  ]) {
    testWidgets('listing photo frame is stable for ${scenario.name}',
        (tester) async {
      const frameSize = Size(220, 165);
      const previewKey = ValueKey('listing_photo_preview');

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 220,
              height: 165,
              child: MediaPreviewBox(
                key: previewKey,
                imageUrl: '',
                categoryHint: 'listings',
                borderRadius: 0,
              ),
            ),
          ),
        ),
      );

      final placeholderRect = tester.getRect(find.byKey(previewKey));
      expect(placeholderRect.size, frameSize);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: frameSize.width,
              height: frameSize.height,
              child: MediaPreviewBox(
                key: previewKey,
                imageUrl: 'https://example.com/${scenario.name}.png',
                categoryHint: 'listings',
                borderRadius: 0,
                debugImageProvider: MemoryImage(
                  _solidImageBytes(scenario.width, scenario.height),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final loadedRect = tester.getRect(find.byKey(previewKey));
      final image = tester.widget<Image>(find.byType(Image));

      expect(loadedRect.size, frameSize);
      expect(loadedRect, placeholderRect);
      expect(tester.getRect(find.byType(Image)).size, frameSize);
      expect(image.fit, BoxFit.cover);
      expect(tester.takeException(), isNull);
    });
  }
}

Uint8List _solidImageBytes(int width, int height) {
  final source = img.Image(width: width, height: height);
  for (var y = 0; y < source.height; y++) {
    for (var x = 0; x < source.width; x++) {
      source.setPixelRgb(x, y, 40, 120, 200);
    }
  }
  return Uint8List.fromList(img.encodePng(source));
}

class _FakeReviewsService extends ReviewsService {
  @override
  Stream<Map<String, dynamic>> streamSellerRating(String sellerId) {
    return Stream<Map<String, dynamic>>.value(
      const <String, dynamic>{'avg': 0.0, 'count': 0},
    );
  }
}

class _NeverLoadRatingService extends ReviewsService {
  @override
  Stream<Map<String, dynamic>> streamSellerRating(String sellerId) {
    throw StateError('Card must use the supplied rating');
  }
}

class _OwnerRatingsService extends ReviewsService {
  @override
  Stream<Map<String, dynamic>> streamSellerRating(String sellerId) {
    return Stream<Map<String, dynamic>>.value(sellerId == 'user-1'
        ? const <String, dynamic>{'avg': 4.8, 'count': 12}
        : const <String, dynamic>{'avg': 0.0, 'count': 0});
  }
}

class _RatedFakeReviewsService extends ReviewsService {
  @override
  Stream<Map<String, dynamic>> streamSellerRating(String sellerId) {
    return Stream<Map<String, dynamic>>.value(
      const <String, dynamic>{'avg': 4.7, 'count': 3},
    );
  }
}

Listing _listing({
  String title = 'Велосипед',
  String city = 'Москва',
  int price = 10000,
  int? previousPrice,
  DateTime? priceReducedAt,
  bool vip = false,
}) {
  return Listing.fromMap(<String, dynamic>{
    'id': 'listing-1',
    'owner_id': 'user-1',
    'owner_email': 'user@example.com',
    'owner_name': 'User',
    'title': title,
    'description': 'Описание',
    'category': 'Транспорт',
    'subcategory': 'Велосипеды',
    'price': price,
    if (previousPrice != null) 'previous_price': previousPrice,
    if (priceReducedAt != null)
      'price_reduced_at': priceReducedAt.toIso8601String(),
    'phone': '',
    'phone_hidden': false,
    'city': city,
    'delivery': <String, dynamic>{},
    'photo_urls': const <String>[],
    'view_count': 0,
    'status': 'approved',
    'rejection_reason': '',
    'can_promote': false,
    'promotions': <String, dynamic>{
      if (vip)
        'activeVip': <String, dynamic>{
          'id': 'promo-vip',
          'type': 'vip',
          'title': 'VIP',
          'status': 'active',
        },
      'activeBump': <String, dynamic>{
        'id': 'promo-1',
        'type': 'bump',
        'title': 'Поднятие',
        'status': 'active',
      },
    },
    'created_at': '2026-06-20T10:00:00.000Z',
  });
}
