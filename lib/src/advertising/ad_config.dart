import 'dart:math';
import 'package:shared_preferences/shared_preferences.dart';
import 'ad_events.dart';
import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:package_info_plus/package_info_plus.dart';
import '../services/api/api_client.dart';
import '../models/feed_ad.dart';
import '../utils/media_url.dart';
import '../services/auth/token_storage.dart';

class AdConfig extends ChangeNotifier with WidgetsBindingObserver {
  final _api = ApiClient(tokenStorage: TokenStorage());
  late final events = AdEvents(_api);
  Timer? _timer;
  bool _closed = false, _loading = false;
  DateTime? _received;
  Map _value = const {};
  int _build = 0;
  int _highestVersion = -1;
  int? get revision => _value['version'] as int?;
  int _cohort = 100;
  static const verified =
      kReleaseMode && bool.fromEnvironment('ATTA_ADS_VERIFIED');
  static const demo = kDebugMode && bool.fromEnvironment('ATTA_ADS_DEMO');
  bool get localTuning =>
      demo &&
      const bool.fromEnvironment('ATTA_ADS_LOCAL_TUNING') &&
      config['test'] == true &&
      config['localTuning'] == true;

  // The verified release uses the same presentation and scheduling as the
  // isolated preview. Unit selection still requires the server's real gates.
  bool get compactAds => verified || localTuning;

  // Opt-in only for a locally signed iPhone preview. No server writes.
  bool get iosSpacingPreview =>
      verified &&
      defaultTargetPlatform == TargetPlatform.iOS &&
      const bool.fromEnvironment('ATTA_IPHONE_PREVIEW_TWO');
  int get screenLimit => iosSpacingPreview || config['perScreen'] == 2 ? 2 : 1;

  bool nativeInFlight = false;

  @visibleForTesting
  AdConfig.preview(Map data, {int build = 1}) {
    _value = data;
    _build = build;
  }

  int _requests = 0;
  final _window = Stopwatch()..start();
  AdConfig() {
    if (!kIsWeb &&
        [TargetPlatform.android, TargetPlatform.iOS]
            .contains(defaultTargetPlatform)) {
      WidgetsBinding.instance.addObserver(this);
      _start();
    }
  }
  void _start() {
    _timer?.cancel();
    _expire();
    _fetch();
    _timer = Timer.periodic(const Duration(seconds: 60), (_) {
      _expire();
      _fetch();
    });
  }

  void _expire() {
    if (_received != null &&
        DateTime.now().difference(_received!).inSeconds >= 180) {
      _value = const {};
      _received = null;
      notifyListeners();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (_timer == null || _received == null) _start();
    } else if (state != AppLifecycleState.inactive) {
      _timer?.cancel();
      _timer = null;
      events.flush();
    }
  }

  Future<void> _fetch() async {
    if (_loading ||
        _closed ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    _loading = true;
    try {
      final next = await _api
          .get('/advertising/config')
          .timeout(const Duration(seconds: 6)) as Map;
      final c = next['config'] as Map;
      if (next['version'] is! int ||
          next['version'] < _highestVersion ||
          c['external'] is! bool ||
          c['test'] is! bool ||
          c['interval'] is! int ||
          c['interval'] < 5 ||
          c['interval'] > 50 ||
          c['perSession'] is! int ||
          c['perSession'] < 1 ||
          c['perSession'] > 100 ||
          ![1, 2].contains(c['perScreen']) ||
          c['house'] is! bool ||
          c['minBuild'] is! int ||
          c['slides'] is! List ||
          c['slides'].length != 3 ||
          next['slides'] is! List ||
          !(next['slides'] as List)
              .every((e) => e is Map && e['id'] is String)) {
        return;
      }
      if (_build == 0 && c['external'] == true) {
        _build =
            int.tryParse((await PackageInfo.fromPlatform()).buildNumber) ?? 0;
      }
      if (verified && c['external'] == true && _cohort == 100) {
        final prefs = await SharedPreferences.getInstance();
        const key = 'atta.ads.cohort';
        _cohort = prefs.getInt(key) ?? Random.secure().nextInt(100);
        await prefs.setInt(key, _cohort);
      }
      if (_closed) return;
      _highestVersion = next['version'] as int;
      _received = DateTime.now();
      if (jsonEncode(_value) != jsonEncode(next)) {
        _value = next;
        notifyListeners();
      }
    } catch (_) {
      if (!_closed) _expire();
    } finally {
      _loading = false;
    }
  }

  Map get config => _value['config'] ?? const {};
  List<FeedAd> get slides => (_value['slides'] as List? ?? const [])
      .whereType<Map>()
      .map((e) => FeedAd.fromMap(Map<String, dynamic>.from(e)))
      .where((e) =>
          e.isVisibleNow && e.imageUrl.isNotEmpty && source(e.id) != 'off')
      .toList();
  int houseViews = 0, networkViews = 0;
  bool get wantsNetwork {
    final share = config['houseShare'];
    if (share is! int || share < 0 || share >= 100) return false;
    return (houseViews + networkViews + 1) * (100 - share) >=
        networkViews * 100 + 50;
  }

  String? get carouselUnit =>
      config['carouselEnabled'] == true ? unit('carousel') : null;

  bool get top => config['house'] != false && config['top'] != 'off';
  int _index(String id) =>
      (_value['slides'] as List? ?? const []).indexWhere((s) => s['id'] == id);
  String source(String id) {
    if (config['house'] == false) return 'off';
    final i = _index(id);
    if (i < 0) return 'house';
    if (i > 2) {
      return _value['slides'][i]['url'] is String ? 'video' : 'house';
    }
    final value = config['slides'][i];
    return value is String ? value : 'house';
  }

  String? video(String id) {
    if (source(id) != 'video' || config['video'] != true) return null;
    final url = _value['slides'][_index(id)]['url'];
    if (url is! String || Uri.tryParse(url)?.scheme != 'https') return null;
    final resolved = resolvePublicMediaUrl(url, categoryHint: 'videos');
    return Uri.tryParse(resolved)?.scheme == 'https' ? resolved : null;
  }

  bool get loop => config['loop'] == true;
  int used = 0;
  String? unit(String slot) => selectUnit(config,
      slot: slot,
      os: defaultTargetPlatform,
      build: _build,
      cohort: _cohort,
      demo: demo,
      verified: verified);

  static String? selectUnit(Map config,
      {required String slot,
      required TargetPlatform os,
      required int build,
      required int cohort,
      required bool demo,
      required bool verified}) {
    if (!['home', 'category', 'carousel'].contains(slot) ||
        config['external'] != true ||
        config['yandex'] != true ||
        config['minBuild'] is! int ||
        config['minBuild'] < 1 ||
        build < config['minBuild']) {
      return null;
    }
    final platform = switch (os) {
      TargetPlatform.iOS => 'ios',
      TargetPlatform.android => 'android',
      _ => null
    };
    if (platform == null) return null;
    final units = config[platform];
    if (units is! Map || units['enabled'] != true) return null;
    if (config['test'] == true) {
      if (!demo || verified) return null;
      return slot == 'carousel'
          ? 'demo-banner-yandex'
          : 'demo-native-content-yandex';
    }
    final rollout = config['rollout'];
    if (config['test'] != false ||
        !verified ||
        rollout is! int ||
        rollout > 100 ||
        cohort < 0 ||
        cohort >= rollout) {
      return null;
    }
    final id = units[slot];
    return id is String && RegExp(r'^R-M-\d{1,15}-\d{1,12}$').hasMatch(id)
        ? id
        : null;
  }

  Duration get budgetWait {
    final max = config['requests'];
    if (max is! int || _requests < max) return Duration.zero;
    return const Duration(minutes: 1) - _window.elapsed;
  }

  bool _bannerRequested = false;

  // Keep the last request for a pull-to-refresh only in a window in which
  // a network banner actually loaded or was requested. Release it after 45s.
  Duration get nativeWait {
    final max = config['requests'];
    final elapsed = _window.elapsed;
    if (_bannerRequested &&
        max is int &&
        max >= 3 &&
        _requests == max - 1 &&
        elapsed.inSeconds < 45) {
      return const Duration(seconds: 45) - elapsed;
    }
    return budgetWait;
  }

  bool reserveNative() => nativeWait <= Duration.zero && reserve();
  bool reserveBanner() {
    if (!reserve()) return false;
    _bannerRequested = true;
    return true;
  }

  bool reserve() {
    if (_window.elapsed.inMinutes >= 1) {
      _window.reset();
      _requests = 0;
      _bannerRequested = false;
    }
    final max = config['requests'];
    if (max is! int || max <= 0 || max > 60 || _requests >= max) return false;
    _requests++;
    return true;
  }

  @override
  void dispose() {
    _closed = true;
    events.dispose();
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
