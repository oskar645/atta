import 'ad_events.dart';
import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:package_info_plus/package_info_plus.dart';
import '../services/api/api_client.dart';
import '../models/feed_ad.dart';
import '../services/auth/token_storage.dart';

class AdConfig extends ChangeNotifier with WidgetsBindingObserver {
  final _api = ApiClient(tokenStorage: TokenStorage());
  late final events = AdEvents(_api);
  Timer? _timer;
  bool _closed = false, _loading = false;
  DateTime? _received;
  Map _value = const {};
  int _build = 0;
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
          c['house'] is! bool ||
          c['minBuild'] is! int ||
          c['slides'] is! List ||
          c['slides'].length != 3 ||
          next['slides'] is! List ||
          !(next['slides'] as List).every((e) => e is Map && e['id'] is String))
        return;
      if (_build == 0)
        _build =
            int.tryParse((await PackageInfo.fromPlatform()).buildNumber) ?? 0;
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
  bool get top => config['house'] != false && config['top'] != 'off';
  int _index(String id) =>
      (_value['slides'] as List? ?? const []).indexWhere((s) => s['id'] == id);
  String source(String id) {
    if (config['house'] == false) return 'off';
    final i = _index(id);
    if (i < 0 || i > 2) return 'house';
    final value = config['slides'][i];
    return value is String ? value : 'house';
  }

  String? video(String id) {
    if (source(id) != 'video' || config['video'] != true) return null;
    final url = _value['slides'][_index(id)]['url'];
    return url is String && Uri.tryParse(url)?.scheme == 'https' ? url : null;
  }

  bool get loop => config['loop'] == true;
  int used = 0;
  bool demo(String id) => source(id) == 'yandex' && testAllowed;
  bool get testAllowed {
    if (!kDebugMode || !const bool.fromEnvironment('ATTA_ADS_DEMO'))
      return false;
    final os =
        config[defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android'];
    return config['external'] == true &&
        config['yandex'] == true &&
        config['test'] == true &&
        os is Map &&
        os['enabled'] == true &&
        _build >= config['minBuild'];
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
