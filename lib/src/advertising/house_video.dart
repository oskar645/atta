import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:video_player/video_player.dart';
import 'package:visibility_detector/visibility_detector.dart';

class HouseVideo extends StatefulWidget {
  const HouseVideo(this.url,
      {required this.loop, required this.event, super.key});
  final String url;
  final bool loop;
  final ValueChanged<String> event;
  @override
  State<HouseVideo> createState() => _VideoState();
}

class _VideoState extends State<HouseVideo> with WidgetsBindingObserver {
  static final cache = CacheManager(Config('atta_banner_video',
      stalePeriod: const Duration(days: 7), maxNrOfCacheObjects: 8));
  static _VideoState? owner;
  final detector = UniqueKey();
  VideoPlayerController? player;
  Timer? delay;
  bool visible = false, current = false;
  int generation = 0;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    current = ModalRoute.isCurrentOf(context) != false &&
        TickerMode.valuesOf(context).enabled &&
        !MediaQuery.disableAnimationsOf(context);
    reconcile();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => reconcile();
  void reconcile() {
    final active = visible &&
        current &&
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    if (!active) {
      stop();
      return;
    }
    if (delay != null || player != null) return;
    delay = Timer(const Duration(milliseconds: 450), () {
      delay = null;
      owner?.stop();
      owner = this;
      start(++generation);
    });
  }

  Future<void> start(int token) async {
    try {
      final file = await cache
          .getSingleFile(widget.url)
          .timeout(const Duration(seconds: 5));
      if (!mounted || generation != token) return;
      final controller = VideoPlayerController.file(file,
          videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true));
      player = controller;
      await controller.initialize().timeout(const Duration(seconds: 4));
      if (token != generation) return;
      await controller.setVolume(0);
      if (token != generation) return;
      await controller.setLooping(widget.loop);
      if (token != generation) return;
      var completed = false;
      controller.addListener(() {
        if (!mounted || token != generation || completed) return;
        final v = controller.value;
        if (v.hasError) {
          stop();
          return;
        }
        if (v.isCompleted ||
            (v.duration > Duration.zero && v.position >= v.duration * 0.98)) {
          completed = true;
          widget.event('completions');
        }
      });
      await controller.play();
      if (token == generation) widget.event('starts');
      if (mounted && token == generation) setState(() {});
    } catch (_) {
      if (token == generation) stop();
    }
  }

  void stop({bool rebuild = true}) {
    generation++;
    delay?.cancel();
    delay = null;
    if (owner == this) owner = null;
    final old = player;
    player = null;
    if (old != null) {
      unawaited(old.dispose().catchError((Object _) {}));
      if (mounted && rebuild) setState(() {});
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    stop(rebuild: false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => VisibilityDetector(
      key: detector,
      onVisibilityChanged: (info) {
        if (!mounted) return;
        final next = info.visibleFraction >= .5;
        if (visible != next) {
          visible = next;
          reconcile();
        }
      },
      child: player?.value.isInitialized == true
          ? ColoredBox(
              color: Colors.black,
              child: Center(
                  child: AspectRatio(
                      aspectRatio: player!.value.aspectRatio,
                      child: VideoPlayer(player!))))
          : const SizedBox.expand());
}
