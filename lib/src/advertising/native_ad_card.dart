import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';
import 'ad_config.dart';
import 'yandex_banner.dart';

class NativeTicket {
  static const channel = MethodChannel('atta/native');
  final id = const Uuid().v4();
  bool released = false;
  Future<bool> prepare(
      AdConfig policy, Size size, bool dark, String slot) async {
    final unit = policy.unit(slot);
    if (unit == null || !policy.reserve()) return false;
    try {
      await initializeYandex().timeout(const Duration(seconds: 5));
      if (released || policy.unit(slot) != unit) return false;
      return await channel.invokeMethod<bool>('prepare', {
            'key': id,
            'unit': unit,
            'width': size.width.floor(),
            'height': size.height.floor(),
            'dark': dark
          }).timeout(const Duration(seconds: 8)) ==
          true;
    } catch (_) {
      return false;
    }
  }

  void release() {
    if (released) return;
    released = true;
    unawaited(channel
        .invokeMethod<void>('release', {'key': id}).catchError((Object _) {}));
  }
}

class NativeAdCard extends StatefulWidget {
  const NativeAdCard({required this.ticket, super.key});
  final NativeTicket ticket;
  @override
  State<NativeAdCard> createState() => _NativeCardState();
}

class _NativeCardState extends State<NativeAdCard>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  @override
  Widget build(BuildContext context) {
    super.build(context);
    final colors = Theme.of(context).colorScheme;
    const codec = StandardMessageCodec();
    return DecoratedBox(
        decoration: BoxDecoration(
            color: colors.surface,
            border: Border.all(color: colors.outlineVariant),
            borderRadius: BorderRadius.circular(16)),
        child: Theme.of(context).platform == TargetPlatform.iOS
            ? UiKitView(
                viewType: 'atta/native',
                creationParams: widget.ticket.id,
                creationParamsCodec: codec)
            : AndroidView(
                viewType: 'atta/native',
                creationParams: widget.ticket.id,
                creationParamsCodec: codec));
  }
}
