import 'package:atta/src/widgets/atta_bottom_nav_icon.dart';
import 'dart:convert';
import 'dart:typed_data';

import 'package:atta/src/features/admin/admin_top_banners_tab.dart';
import 'package:atta/src/models/top_banner.dart';
import 'package:atta/src/services/top_banners_service.dart';
import 'package:atta/src/utils/media_url.dart';
import 'package:atta/src/widgets/media_preview_box.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

void main() {
  testWidgets('create and edit reload outside setState without an exception',
      (tester) async {
    final service = _FakeTopBannersService();
    await tester.pumpWidget(_host(service));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Создать'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();

    expect(service.listCalls, 2);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Изменить'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();

    expect(service.listCalls, 3);
    expect(tester.takeException(), isNull);
  });

  testWidgets('saved relative image uses resolved remote media preview',
      (tester) async {
    final service = _FakeTopBannersService();
    await tester.pumpWidget(_host(service));
    await tester.pumpAndSettle();

    final preview =
        tester.widget<MediaPreviewBox>(find.byType(MediaPreviewBox));
    expect(preview.imageUrl, _relativeImageUrl);
    expect(
      resolvePublicMediaUrl(preview.imageUrl,
          categoryHint: preview.categoryHint),
      'https://attamarket.online$_relativeImageUrl',
    );
    expect(
      find.byWidgetPredicate(
        (widget) => widget is Image && widget.image is FileImage,
      ),
      findsNothing,
    );

    await tester.tap(find.text('Изменить'));
    await tester.pumpAndSettle();
    expect(find.byType(MediaPreviewBox), findsNWidgets(2));
    expect(
      find.byWidgetPredicate(
        (widget) => widget is Image && widget.image is FileImage,
      ),
      findsNothing,
    );
  });

  testWidgets('picked image uses an in-memory preview before upload',
      (tester) async {
    final service = _FakeTopBannersService();
    final bytes = Uint8List.fromList(base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
    ));
    await tester.pumpWidget(_host(
      service,
      pickImage: () async => XFile.fromData(
        bytes,
        name: 'banner.png',
        mimeType: 'image/png',
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Создать'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Выбрать изображение'));
    await tester.pump();

    expect(
      find.byWidgetPredicate(
        (widget) => widget is Image && widget.image is MemoryImage,
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('editor preview mirrors the Home safe-area overlays',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(430, 932);
    tester.view.padding = const FakeViewPadding(top: 59);
    addTearDown(tester.view.reset);
    final service = _FakeTopBannersService();
    await tester.pumpWidget(_host(service));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Изменить'));
    await tester.pumpAndSettle();

    expect(find.text('ATTA'), findsNothing);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Image &&
            widget.image is AssetImage &&
            (widget.image as AssetImage).assetName ==
                'assets/branding/atta_logo.png',
      ),
      findsNothing,
    );
    final toolbar = tester.widget<AppBar>(find
        .ancestor(
          of: find.byType(AttaBottomNavIcon),
          matching: find.byType(AppBar),
        )
        .first);
    final photo = find.descendant(
        of: find.byType(AlertDialog), matching: find.byType(MediaPreviewBox));
    for (final width in [430.0, 320.0, 390.0]) {
      tester.view.physicalSize = Size(width, 932);
      await tester.pumpAndSettle();
      expect(tester.getSize(photo), Size(width, 59 + kToolbarHeight));
    }
    expect(find.byIcon(Icons.notifications_outlined), findsOneWidget);
    expect(find.byType(AttaBottomNavIcon), findsOneWidget);
    expect(
      find.text(
        '1170 × 240 px · Важный текст и логотипы размещайте в свободной центральной зоне. Учитывайте камеру, строку состояния, колокольчик и кнопку поиска.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('expired banner adds extension days from now', (tester) async {
    final service = _FakeTopBannersService();
    await tester.pumpWidget(_host(service));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Изменить'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('+30 дн.'));
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();

    final savedEnd = service.savedEnd;
    expect(savedEnd, isNotNull);
    expect(savedEnd!.isAfter(DateTime.now().add(const Duration(days: 29))),
        isTrue);
  });

  testWidgets('vertical drag saves selected image alignment', (tester) async {
    final service = _FakeTopBannersService();
    final bytes = Uint8List.fromList(base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
    ));
    await tester.pumpWidget(_host(
      service,
      pickImage: () async => XFile.fromData(
        bytes,
        name: 'banner.png',
        mimeType: 'image/png',
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Создать'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Выбрать изображение'));
    await tester.pump();
    final memoryImage = find.byWidgetPredicate(
      (widget) => widget is Image && widget.image is MemoryImage,
    );
    await tester.ensureVisible(memoryImage);
    await tester.pumpAndSettle();
    await tester.drag(
      memoryImage,
      const Offset(0, -60),
    );
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();

    expect(service.savedImageAlignmentY, isNotNull);
    expect(service.savedImageAlignmentY!, greaterThan(0));
  });
}

const _relativeImageUrl = '/media/object?category=feed-ads&key=banner.jpg';

Widget _host(
  TopBannersService service, {
  Future<XFile?> Function()? pickImage,
}) {
  return Provider<TopBannersService>.value(
    value: service,
    child: MaterialApp(
      home: Scaffold(
        body: AdminTopBannersTab(pickImage: pickImage),
      ),
    ),
  );
}

class _FakeTopBannersService extends TopBannersService {
  int listCalls = 0;
  DateTime? savedEnd;
  double? savedImageAlignmentY;
  var items = <TopBanner>[_banner()];

  @override
  Future<List<TopBanner>> list() async {
    listCalls += 1;
    return items;
  }

  @override
  Future<TopBanner> save({
    TopBanner? existing,
    required String title,
    required String url,
    required DateTime start,
    required DateTime end,
    required int order,
    double imageAlignmentY = 0,
  }) async {
    savedEnd = end;
    savedImageAlignmentY = imageAlignmentY;
    final saved = _banner(id: existing?.id ?? 'created');
    items = <TopBanner>[saved];
    return saved;
  }
}

TopBanner _banner({String id = 'banner-1'}) => TopBanner(
      id: id,
      title: 'Top banner',
      imageUrl: _relativeImageUrl,
      targetUrl: '',
      enabled: false,
      startAt: DateTime.utc(2026, 9, 26),
      endAt: DateTime.utc(2026, 10, 3),
      sortOrder: 0,
      status: 'paused',
      impressions: 0,
      clicks: 0,
    );
