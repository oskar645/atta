import 'package:atta/src/advertising/ad_config.dart';
import 'package:atta/src/advertising/native_ad_card.dart';
import 'package:atta/src/advertising/banner_slot.dart';
import 'package:flutter/material.dart';

/// Manual entry point. No ATTA session, listings or production endpoints.
void main() {
  if (!AdConfig.demo) {
    throw UnsupportedError('Debug with ATTA_ADS_DEMO required');
  }
  runApp(const MaterialApp(home: Smoke()));
}

class Smoke extends StatefulWidget {
  const Smoke({super.key});
  @override
  State<Smoke> createState() => _SmokeState();
}

class _SmokeState extends State<Smoke> {
  final config = AdConfig.preview({
    'config': {
      'ios': {'enabled': true},
      'android': {'enabled': true},
      'external': true,
      'yandex': true,
      'test': true,
      'carouselEnabled': true,
      'localTuning': true,
      'requests': 2,
      'minBuild': 1
    }
  });
  final ticket = NativeTicket();
  bool? loaded;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final width = (MediaQuery.sizeOf(context).width - 28) / 2;
      final result =
          await ticket.prepare(config, Size(width, width / .72), false, 'home');
      if (mounted) setState(() => loaded = result);
      debugPrint('ATTA native demo ready=$result');
      if (!result ||
          !mounted ||
          !const bool.fromEnvironment('ATTA_TEST_RETURNS')) {
        return;
      }
      await Future<void>.delayed(const Duration(seconds: 3));
      for (var i = 0; i < 20 && mounted; i++) {
        final navigator = Navigator.of(context);
        final route = MaterialPageRoute<void>(
            builder: (_) =>
                const Scaffold(body: Center(child: Text('Тест возврата'))));
        final done = navigator.push(route);
        await Future<void>.delayed(const Duration(milliseconds: 450));
        if (!mounted || !route.isCurrent) return;
        navigator.pop();
        await done;
        await route.completed;
      }
      debugPrint(
          'ATTA demo 20 returns mounted=${!ticket.awaitingMount && !ticket.released} banner impressions=${config.networkViews}');
    });
  }

  @override
  void dispose() {
    ticket.release();
    config.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width - 28;
    return Scaffold(
        appBar: AppBar(title: const Text('ATTA · тест SDK')),
        body: SafeArea(
            child: Center(
                child: Column(children: [
          SizedBox(
              width: w,
              child: BannerSlot(
                  policy: config,
                  ad: null,
                  active: true,
                  open: (_) {},
                  fit: BoxFit.cover)),
          const SizedBox(height: 24),
          SizedBox(
              width: w / 2,
              height: w / 2 / .72,
              child: loaded == true
                  ? NativeAdCard(ticket: ticket)
                  : Text(loaded == null
                      ? 'Загрузка'
                      : 'Нет подходящего креатива')),
        ]))));
  }
}
