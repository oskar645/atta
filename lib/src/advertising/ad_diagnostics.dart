import 'dart:async';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Fixed-size counters for one local preview. No user IDs or ad content.
class AdDiagnostics {
  static const enabled = bool.fromEnvironment('ATTA_IPHONE_PREVIEW_TWO') ||
      bool.fromEnvironment('ATTA_ADS_DIAGNOSTICS');
  static final instance = AdDiagnostics();
  String banner = 'Нет ответа SDK';
  String bannerStatus = 'Нет запросов';
  int bannerLoads = 0, manualRequests = 0;
  final home = NativeStats();
  final category = NativeStats();
  NativeStats slot(String name) => name == 'home' ? home : category;

  String _day() => DateTime.now()
      .toUtc()
      .add(const Duration(hours: 3))
      .toIso8601String()
      .substring(0, 10);
  Future<void> count(String kind) async {
    final day = _day();
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = 'atta.preview.ads.$kind';
      final old = prefs.getStringList(key);
      final total = old != null && old.length == 2 && old.first == day
          ? int.tryParse(old.last) ?? 0
          : 0;
      await prefs.setStringList(key, [day, '${total + 1}']);
    } catch (_) {
      // Local diagnostics must never interrupt ad delivery.
    }
  }

  Future<String> today() async {
    final prefs = await SharedPreferences.getInstance();
    final day = _day();
    String value(String kind) {
      final data = prefs.getStringList('atta.preview.ads.$kind');
      return data != null && data.length == 2 && data.first == day
          ? data.last
          : '0';
    }

    return "Баннеры · показы ${value('banner')} · клики ${value('bannerClick')}\n"
        "Карточки · показы ${value('native')} · клики ${value('nativeClick')}";
  }

  Timer? _snapshot;
  // An opt-in, local preview only. Replace one small summary in the iOS
  // cache. Never send creatives, identifiers or browsing history.
  void snapshot() {
    if (!const bool.fromEnvironment('ATTA_IPHONE_PREVIEW_TWO') ||
        defaultTargetPlatform != TargetPlatform.iOS ||
        _snapshot?.isActive == true) {
      return;
    }
    _snapshot = Timer(const Duration(seconds: 2), () async {
      try {
        await const MethodChannel('atta/native')
            .invokeMethod<void>('previewSummary', {
          'key': 'preview',
          'summary': '$banner · $bannerStatus · $bannerLoads / $manualRequests\n'
              'Сегодня на iPhone · ${await today()}\nГлавная · ${home.summary}\nКатегории · ${category.summary}'
        });
      } on PlatformException {
        // Diagnostics must not affect serving.
      } on MissingPluginException {
        // Older host.
      }
    });
  }

  void received(
      num width, num height, int maxWidth, int maxHeight, double scale) {
    bannerLoads++;
    banner = 'Максимум $maxWidth × $maxHeight тч. · Ответ $width × $height тч. '
        '(${(width * scale).round()} × ${(height * scale).round()} пикс.)';
    bannerStatus = 'Получен баннер';
    if (enabled) debugPrint('ATTA · $banner');
    snapshot();
  }
}

class NativeStats {
  int retained = 0, replaced = 0;
  int requests = 0,
      received = 0,
      rejected = 0,
      errors = 0,
      noFill = 0,
      inserted = 0,
      mounted = 0,
      impressions = 0,
      late = 0;
  String status = 'Ожидание ленты';
  String lastError = '', rejection = '';
  void event(String value) {
    if (value == 'SDK creative loaded') {
      received++;
    } else if (value == 'SDK impression') {
      impressions++;
      if (AdDiagnostics.enabled) {
        unawaited(AdDiagnostics.instance.count('native'));
      }
    } else if (value == 'SDK click') {
      if (AdDiagnostics.enabled) {
        unawaited(AdDiagnostics.instance.count('nativeClick'));
      }
    } else if (value == 'SDK no fill') {
      noFill++;
      lastError = 'Яндекс не нашёл подходящей рекламы';
    } else if (value.startsWith('SDK load failed')) {
      errors++;
      lastError = 'Ошибка Яндекса ${value.split("(").last.replaceAll(")", "")}';
    } else if (value.startsWith('layout:') ||
        value.startsWith('filtered:') ||
        value.startsWith('SDK bind failed')) {
      rejected++;
      rejection = value;
      lastError = switch (value) {
        'layout: media too short' => 'Мало места для изображения',
        'layout: CTA too wide' => 'Кнопка шире карточки',
        'filtered: video' => 'Видео отключено',
        'filtered: required marker or CTA missing' =>
          'Нет маркировки или кнопки',
        _ => 'Не удалось привязать карточку SDK',
      };
    } else if (value == 'buffer full') {
      lastError = 'Заняты оба места подготовки';
    }
  }

  String get summary =>
      'Запросы $requests · Получено $received · Нет рекламы $noFill · Ошибки SDK $errors\n'
      'Сохранено при отказе $retained · Заменено $replaced\n'
      'Отклонено ATTA $rejected $rejection · Опоздали $late\n'
      'Вставлено $inserted · Создано представлений $mounted · Показы SDK $impressions\n'
      '$status${lastError.isEmpty ? "" : "\nПоследняя проблема — $lastError"}';
}
