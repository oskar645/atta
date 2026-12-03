import 'dart:async';
import 'dart:convert';

import 'package:atta/src/models/top_banner.dart';
import 'package:atta/src/services/api/api_client.dart';
import 'package:atta/src/services/api/top_banners_api.dart';
import 'package:atta/src/services/auth/token_storage.dart';
import 'package:atta/src/services/top_banners_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeApi extends TopBannersApi {
  _FakeApi() : super(ApiClient(tokenStorage: TokenStorage()));
  final afterIds = <String>[];
  final tracked = <String>[];

  @override
  Future<Map<String, dynamic>> active(String lastId) async {
    afterIds.add(lastId);
    final id = lastId == 'a' ? 'b' : 'a';
    return {
      'banner': {
        'id': id,
        'title': id,
        'image_url': 'https://cdn.example/$id.jpg',
        'image_alignment_y': 0.5,
        'target_url': '',
        'enabled': true,
        'start_at': '2026-09-01T00:00:00Z',
        'end_at': '2026-10-01T00:00:00Z',
        'sort_order': id == 'a' ? 1 : 2,
        'status': 'active',
        'impression_count': 0,
        'click_count': 0,
      }
    };
  }

  @override
  Future<void> track(String id, String event, String sessionId) async {
    tracked.add('$id:$event:$sessionId');
  }
}

class _PendingApi extends _FakeApi {
  final activeStarted = Completer<void>();
  final activeResult = Completer<Map<String, dynamic>>();

  @override
  Future<Map<String, dynamic>> active(String lastId) {
    afterIds.add(lastId);
    activeStarted.complete();
    return activeResult.future;
  }
}

class _SingleBannerApi extends _FakeApi {
  @override
  Future<Map<String, dynamic>> active(String lastId) async {
    afterIds.add(lastId);
    if (lastId.isNotEmpty) return {'banner': null};
    return super.active(lastId);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('selection is stable in one session and rotates at next cold start',
      () async {
    SharedPreferences.setMockInitialValues({});
    final api = _FakeApi();
    final firstSession = TopBannersService(api: api);
    final first = await firstSession.selectForColdStart();
    final rebuilt = await firstSession.selectForColdStart();
    expect(first?.id, 'a');
    expect(first?.imageAlignmentY, 0.5);
    expect(rebuilt?.id, 'a');
    expect(api.afterIds, ['']);

    final secondSession = TopBannersService(api: api);
    expect((await secondSession.selectForColdStart())?.id, 'b');
    expect(api.afterIds, ['', 'a']);
  });

  test('impression is sent once per selected banner in app session', () async {
    SharedPreferences.setMockInitialValues({});
    final api = _FakeApi();
    final service = TopBannersService(api: api);
    final banner = (await service.selectForColdStart())!;
    await service.impression(banner);
    await service.impression(banner);
    expect(api.tracked, hasLength(1));
    expect(api.tracked.single, contains(':impression:'));
  });

  test('selection starts independently and display waits for image preload',
      () async {
    SharedPreferences.setMockInitialValues({});
    final api = _PendingApi();
    final service = TopBannersService(api: api);

    final selection = service.selectForColdStart();
    await api.activeStarted.future;
    var preloadStarted = false;
    final display = service.prepareForDisplay((_) async {
      preloadStarted = true;
    });

    expect(api.afterIds, ['']);
    expect(preloadStarted, isFalse);
    api.activeResult.complete(await _FakeApi().active(''));
    expect((await selection)?.id, 'a');
    expect((await display)?.id, 'a');
    expect(preloadStarted, isTrue);
  });

  test('rebuild-style prepare calls reuse selection and image preload',
      () async {
    SharedPreferences.setMockInitialValues({});
    final api = _FakeApi();
    final service = TopBannersService(api: api);
    var preloads = 0;

    Future<void> preload(String _) async => preloads++;
    final first = service.prepareForDisplay(preload);
    final rebuilt = service.prepareForDisplay(preload);

    expect((await first)?.id, 'a');
    expect((await rebuilt)?.id, 'a');
    expect(api.afterIds, ['']);
    expect(preloads, 1);
  });

  test('image error keeps display fallback empty', () async {
    SharedPreferences.setMockInitialValues({});
    final api = _FakeApi();
    final service = TopBannersService(api: api);

    final banner = await service.prepareForDisplay(
      (_) => Future<void>.error(StateError('image failed')),
    );

    expect(banner, isNull);
    expect(api.tracked, isEmpty);
  });

  test('cached banner is displayed before background refresh completes',
      () async {
    final cached = TopBanner(
      id: 'cached',
      title: 'Cached',
      imageUrl: 'https://cdn.example/cached.jpg',
      targetUrl: '',
      enabled: true,
      startAt: DateTime.utc(2026, 9),
      endAt: DateTime.utc(2026, 10),
      sortOrder: 1,
      status: 'active',
      impressions: 0,
      clicks: 0,
    );
    SharedPreferences.setMockInitialValues({
      'top_banner_cached_payload_v1': jsonEncode(cached.toMap()),
      'top_banner_last_id': cached.id,
    });
    final api = _PendingApi();
    final service = TopBannersService(api: api);
    final preloaded = <String>[];

    final displayed = await service.prepareForDisplay((url) async {
      preloaded.add(url);
    });

    expect(displayed?.id, 'cached');
    expect(service.displayBanner.value?.id, 'cached');
    expect(preloaded, ['https://cdn.example/cached.jpg']);
    await api.activeStarted.future;

    api.activeResult.complete(await _FakeApi().active('cached'));
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(service.displayBanner.value?.id, 'a');
    expect(preloaded.last, 'https://cdn.example/a.jpg');
  });

  test('single active banner remains visible when rotation has no next item',
      () async {
    SharedPreferences.setMockInitialValues({'top_banner_last_id': 'a'});
    final api = _SingleBannerApi();
    final service = TopBannersService(api: api);

    final banner = await service.prepareForDisplay((_) async {});

    expect(banner?.id, 'a');
    expect(service.displayBanner.value?.id, 'a');
    expect(api.afterIds, ['a', '', '']);
  });
}
