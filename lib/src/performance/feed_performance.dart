import 'dart:async';
import 'dart:ui' show FrameTiming, FramePhase;
import 'dart:developer';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'memory.dart' if (dart.library.io) 'memory_io.dart';

final performance = FeedPerformance();

enum FeedPage {
  home('Главная'),
  search('Поиск'),
  category('Категории'),
  detail('Объявление');

  const FeedPage(this.title);
  final String title;
}

class FrameStats {
  int count = 0,
      slow = 0,
      worst = 0,
      total = 0,
      ui = 0,
      raster = 0,
      intervals = 0,
      elapsed = 0;
  final histogram = List.filled(501, 0);
  bool add(int build, int paint, double hz, int gap) {
    final cost = max(build, paint);
    count++;
    total += cost;
    ui = max(ui, build);
    raster = max(raster, paint);
    worst = max(worst, cost);
    histogram[min(500, (cost / 1000).ceil())]++;
    if (gap > 0 && gap <= 100000) {
      intervals++;
      elapsed += gap;
    }
    final over = cost > 1000000 / hz;
    if (over) slow++;
    return over;
  }

  int percentile(double p) {
    var left = (count * p).ceil();
    for (var i = 0; i < histogram.length; i++) {
      left -= histogram[i];
      if (left <= 0) return i;
    }
    return 500;
  }

  String get summary {
    if (count == 0) return 'Нет кадров';
    final fps = intervals == 0
        ? '—'
        : (intervals * 1000000 / elapsed).toStringAsFixed(1);
    return '≈ $fps FPS · кадров $count · медленных $slow (${(100 * slow / count).toStringAsFixed(1)}%)\n'
        'Среднее ${ms(total / count)} · P95 ${percentile(.95)} · P99 ${percentile(.99)} мс\n'
        'Макс. UI ${ms(ui)} · растр ${ms(raster)} мс';
  }
}

String ms(num us) => (us / 1000).toStringAsFixed(1);

class _Window {
  _Window(this.page, this.start, this.hz);
  final FeedPage page;
  final int start;
  final double hz;
  int? end, previous;
}

class FeedPerformance extends NavigatorObserver with WidgetsBindingObserver {
  final _pages = Expando<FeedPage>();
  Route<dynamic>? _top;
  String? _uid;
  String device = '', previousReport = '';
  bool paused = false;
  bool get enabled => _uid != null;
  bool get active => _current != null;
  FeedPage? get page => _current?.page;
  double hz = 60;
  int _generation = 0;
  Timer? _timer;
  final _windows = <_Window>[];
  _Window? _current;
  final _frames = <FeedPage, FrameStats>{};
  final _counts = <String, int>{};
  final _times = <String, (int, int, int)>{};
  final _marks = <(int, String)>[];
  int _duration = 0, _peak = 0, _rss = 0;
  DateTime? _started;
  String get _key => 'atta.performance.v1.$_uid';

  void screen(BuildContext context, FeedPage? page) {
    if (kIsWeb) return;
    final route = ModalRoute.of(context);
    if (route == null) return;
    _pages[route] = page;
    final rate = View.of(context).display.refreshRate;
    if (rate > 0) hz = rate;
    if (route == _top) _sync();
  }

  @override
  void didChangeTop(Route<dynamic> topRoute, Route<dynamic>? previousTopRoute) {
    _top = topRoute;
    _sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _sync();
    if (state == AppLifecycleState.paused) unawaited(save());
  }

  void admin(String? id) {
    if (kIsWeb || _uid == id) return;
    final binding = WidgetsBinding.instance;
    if (enabled) {
      _stop();
      binding.removeObserver(this);
      binding.removeTimingsCallback(_timings);
    }
    _uid = id;
    paused = false;
    previousReport = device = '';
    _clear();
    if (id == null) return;
    binding.addObserver(this);
    binding.addTimingsCallback(_timings);
    _sync();
    unawaited(_metadata(id));
  }

  Future<void> _metadata(String id) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (id != _uid) return;
      previousReport = prefs.getString(_key) ?? '';
      final info = await PackageInfo.fromPlatform();
      final model = await const MethodChannel('atta/native')
          .invokeMethod<String>('device', {'key': 'device'});
      if (id == _uid) {
        device =
            '${model ?? defaultTargetPlatform.name} · ${info.version} (${info.buildNumber})';
      }
    } catch (_) {}
  }

  void _clear() {
    _generation++;
    _windows.clear();
    _frames.clear();
    _counts.clear();
    _times.clear();
    _marks.clear();
    _started = null;
    _duration = _peak = _rss = 0;
  }

  void control({required bool pause, bool reset = false}) {
    _stop();
    if (reset) _clear();
    paused = pause;
    _sync();
  }

  void _sync() {
    if (!enabled) return;
    final target = paused ||
            WidgetsBinding.instance.lifecycleState !=
                AppLifecycleState.resumed ||
            _top == null
        ? null
        : _pages[_top!];
    if (page == target) return;
    _stop();
    if (target == null) return;
    _started ??= DateTime.now();
    _current = _Window(target, Timeline.now, hz);
    _windows.add(_current!);
    if (_windows.length > 32) _windows.removeAt(0);
    _sample();
    _timer = Timer.periodic(const Duration(seconds: 3), (_) => _sample());
  }

  void _sample() {
    try {
      _rss = (residentBytes() ?? 0) ~/ 1048576;
      _peak = max(_rss, _peak);
    } catch (_) {}
  }

  void _stop() {
    final w = _current;
    if (w == null) return;
    _timer?.cancel();
    w.end = Timeline.now;
    _duration += w.end! - w.start;
    _current = null;
    final epoch = _generation;
    Future.delayed(const Duration(milliseconds: 1200), () {
      if (epoch == _generation && !active) save();
    });
  }

  Future<void> save() async {
    if (!enabled || _frames.isEmpty) return;
    final key = _key, value = report;
    try {
      await (await SharedPreferences.getInstance()).setString(key, value);
    } catch (_) {}
  }

  void _timings(List<FrameTiming> batch) {
    for (final f in batch) {
      final t = f.timestampInMicroseconds(FramePhase.buildStart);
      for (final w in _windows.reversed) {
        if (t < w.start) continue;
        if (w.end != null && t >= w.end!) break;
        final vsync = f.timestampInMicroseconds(FramePhase.vsyncStart);
        final slow = (_frames[w.page] ??= FrameStats()).add(
            f.buildDuration.inMicroseconds,
            f.rasterDuration.inMicroseconds,
            w.hz,
            vsync - (w.previous ?? vsync));
        w.previous = vsync;
        if (slow) {
          for (final kind in _marks
              .where((m) =>
                  m.$1 >= w.start &&
                  (w.end == null || m.$1 < w.end!) &&
                  (m.$1 - t).abs() <= 100000)
              .map((m) => m.$2)
              .toSet()) {
            _increment('Медленные кадры ±100 мс · $kind');
          }
        }
        break;
      }
    }
  }

  void _increment(String name) => _counts[name] = (_counts[name] ?? 0) + 1;
  void event(String name, {String? mark}) {
    if (!active) return;
    _increment(name);
    if (mark != null) {
      _marks.add((Timeline.now, mark));
      if (_marks.length > 64) _marks.removeAt(0);
    }
  }

  VoidCallback? start(String name) {
    final window = _current;
    if (window == null) return null;
    final watch = Stopwatch()..start();
    return () {
      if (window != _current || !watch.isRunning) return;
      watch.stop();
      recordTime(name, watch.elapsedMicroseconds);
    };
  }

  void recordTime(String name, int us) {
    if (!active || us < 0) return;
    final old = _times[name] ?? (0, 0, 0);
    _times[name] = (old.$1 + 1, old.$2 + us, max(old.$3, us));
  }

  Map<String, double> get slowFractions => {
        for (final entry in _frames.entries)
          if (entry.value.count > 0)
            entry.key.title: entry.value.slow / entry.value.count,
      };

  int get durationSeconds {
    final current = _current;
    return (_duration + (current == null ? 0 : Timeline.now - current.start)) ~/
        1000000;
  }

  Map<String, String> get sections => {
        'Устройство':
            '$device\n${hz.toStringAsFixed(0)} Гц · бюджет ${(1000 / hz).toStringAsFixed(2)} мс\n${_started?.toString().split(".").first ?? "Замер ещё не начат"} · $durationSeconds с\nПамять RSS $_rss МБ · пик выборки $_peak МБ',
        for (final p in FeedPage.values)
          p.title: _frames[p]?.summary ?? 'Нет кадров',
        'События':
            _counts.entries.map((e) => '${e.key} · ${e.value}').join('\n'),
        'Время · среднее / максимум': _times.entries
            .map((e) =>
                '${e.key} (×${e.value.$1})\n${ms(e.value.$2 / e.value.$1)} / ${ms(e.value.$3)} мс')
            .join('\n'),
      };
  String get report =>
      sections.entries.map((e) => '${e.key}\n${e.value}').join('\n\n');
}
