import 'package:atta/src/performance/feed_performance.dart';
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';
import 'ad_config.dart';
import 'ad_diagnostics.dart';
import 'yandex_banner.dart';

class NativeTicket {
  static const channel = MethodChannel('atta/native');
  static const diagnostics = AdDiagnostics.enabled;
  NativeStats? stats;
  static final _unavailable = <String, VoidCallback>{};
  static bool _listening = false;
  final id = const Uuid().v4();

  // A single native SDK object may only be mounted once. If Flutter needs
  // to remount its view, remove the unusable insertion rather than leaving
  // a blank tile or binding that object to a second view.
  void onUnavailable(VoidCallback callback) {
    if (released) return;
    _listen();
    _unavailable[id] = callback;
  }

  static void _listen() {
    if (_listening) return;
    channel.setMethodCallHandler((call) async {
      final key = call.arguments;
      if (call.method == 'nativeCost' && key is int) {
        performance.recordTime('Сборка карточки в iOS / Android', key);
      } else if (call.method == 'nativeUnavailable' && key is String) {
        _unavailable.remove(key)?.call();
      } else if ((diagnostics || performance.enabled) &&
          call.method == 'nativeEvent' &&
          key is Map &&
          key['slot'] is String &&
          key['event'] is String) {
        final event = key['event'] as String;
        if (event == 'SDK impression') {
          performance.event('Карточки · показы SDK', mark: 'показ');
        }
        if (event == 'SDK no fill') performance.event('Карточки · нет рекламы');
        if (event == 'SDK creative loaded') {
          performance.event('Карточки · получены SDK', mark: 'ответ SDK');
        }
        if (event.startsWith('SDK load failed')) {
          performance.event('Карточки · ошибки SDK');
        }
        final reason = switch (event) {
          'filtered: video' => 'видео',
          'filtered: required marker or CTA missing' =>
            'нет маркировки или кнопки',
          'layout: media too short' => 'мало места для медиа',
          'layout: CTA too wide' => 'слишком широкая кнопка',
          'buffer full' || 'native buffer full' => 'буфер заполнен',
          _ when event.startsWith('SDK bind failed') => 'ошибка привязки',
          _ when event.startsWith('card rejected:') => 'ошибка компоновки',
          _ => null,
        };
        if (reason != null) performance.event('Причина отказа · $reason');
        if (!diagnostics) return;
        AdDiagnostics.instance.slot(key['slot']).event(event);
        AdDiagnostics.instance.snapshot();
      }
    });
    _listening = true;
  }

  bool released = false;
  bool _mounted = false;
  bool get awaitingMount => !released && !_mounted;

  bool markMounted() {
    if (!awaitingMount) return false;
    _mounted = true;
    return true;
  }

  Future<bool> prepare(
      AdConfig policy, Size size, bool dark, String slot) async {
    final unit = policy.unit(slot);
    void trace(String message) {
      if (diagnostics || (kDebugMode && AdConfig.demo)) {
        debugPrint('ATTA native $slot: $message');
      }
    }

    if (unit == null || policy.nativeWait > Duration.zero) {
      trace('no unit or request budget denied for $slot');
      return false;
    }
    try {
      trace('waiting for SDK initialization');
      await initializeYandex().timeout(const Duration(seconds: 5));
      trace('SDK initialization completed');
      if (released ||
          policy.unit(slot) != unit ||
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
          !policy.reserveNative()) {
        return false;
      }
      if (diagnostics) {
        _listen();
        stats = AdDiagnostics.instance.slot(slot);
        stats!.requests++;
      }
      if (performance.enabled) _listen();
      performance.event('Карточки · запросы');
      final finish = performance.start('Успешная подготовка карточки');
      final failed = performance.start('Отказ в подготовке карточки');
      trace('SDK request started');
      final result = await channel.invokeMethod<bool>('prepare', {
        'key': id,
        'unit': unit,
        'width': size.width.floor(),
        'height': size.height.floor(),
        'dark': dark,
        if (diagnostics || performance.enabled) ...{
          'diagnostics': diagnostics,
          'measure': performance.enabled,
          'slot': slot
        },
        if (policy.compactAds) 'compactLayout': true,
      }).timeout(const Duration(seconds: 8));
      if (result == true) {
        finish?.call();
      } else {
        failed?.call();
        performance.event('Карточки · не подготовлены');
      }
      trace('platform returned $result');
      return result == true;
    } catch (error) {
      performance.event(error is TimeoutException
          ? 'Карточки · тайм-аут'
          : 'Карточки · ошибка');
      stats?.lastError = error is TimeoutException
          ? "Истекло время ожидания"
          : "Ошибка обращения к SDK";
      trace(error is PlatformException
          ? 'platform exception code=${error.code}'
          : 'exception ${error.runtimeType}');
      return false;
    }
  }

  void release() {
    if (released) return;
    released = true;
    _unavailable.remove(id);
    unawaited(channel
        .invokeMethod<void>('release', {'key': id}).catchError((Object _) {}));
  }
}

class NativeAdCard extends StatefulWidget {
  const NativeAdCard(
      {required this.ticket,
      this.localTuning = false,
      this.onMount,
      super.key});
  final NativeTicket ticket;
  final bool localTuning;
  final VoidCallback? onMount;
  @override
  State<NativeAdCard> createState() => _NativeCardState();
}

class _NativeCardState extends State<NativeAdCard>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  late final VoidCallback? finish =
      performance.start('Создание представления карточки');
  @override
  Widget build(BuildContext context) {
    super.build(context);
    final colors = Theme.of(context).colorScheme;
    const codec = StandardMessageCodec();
    final ticket = widget.ticket;
    final created = finish;
    void mounted(int _) {
      if (!this.mounted || !ticket.markMounted()) return;
      created?.call();
      performance.event('Карточки · созданы', mark: 'карточка');
      ticket.stats?.mounted++;
      widget.onMount?.call();
    }

    return DecoratedBox(
        decoration: BoxDecoration(
            color: widget.localTuning &&
                    Theme.of(context).brightness == Brightness.light
                ? Colors.white
                : colors.surface,
            border: widget.localTuning
                ? null
                : Border.all(color: colors.outlineVariant),
            borderRadius: BorderRadius.circular(widget.localTuning ? 12 : 16)),
        child: Theme.of(context).platform == TargetPlatform.iOS
            ? UiKitView(
                viewType: 'atta/native',
                creationParams: widget.ticket.id,
                creationParamsCodec: codec,
                onPlatformViewCreated: mounted)
            : AndroidView(
                viewType: 'atta/native',
                creationParams: widget.ticket.id,
                creationParamsCodec: codec,
                onPlatformViewCreated: mounted));
  }
}
