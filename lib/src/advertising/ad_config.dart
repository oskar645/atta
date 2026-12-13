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
  int _cohort = 100;
  static const verified =
      kReleaseMode && bool.fromEnvironment('ATTA_ADS_VERIFIED');
  static const demo = kDebugMode && bool.fromEnvironment('ATTA_ADS_DEMO');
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
      _start();
    } else {
      _timer?.cancel();
      events.flush();
    }
  }

  Future<void> _fetch() async {
    if (_loading) return;
    _loading = true;
    try {
      final next = await _api
          .get('/advertising/config')
          .timeout(const Duration(seconds: 6)) as Map;
      final c = next['config'] as Map;
      if (next['version'] is! int ||
          next['version'] < (_value['version'] ?? 0) ||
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
      if (!demo) return null;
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

  bool reserve() {
    if (_window.elapsed.inMinutes >= 1) {
      _window.reset();
      _requests = 0;
    }
    final max = config['requests'];
    return max is int && max > 0 && max <= 60 && _requests++ < max;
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
