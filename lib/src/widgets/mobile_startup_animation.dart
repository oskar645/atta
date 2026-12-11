import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class MobileStartupAnimation extends StatefulWidget {
  const MobileStartupAnimation({super.key, required this.onFirstCycle});

  final VoidCallback onFirstCycle;

  @override
  State<MobileStartupAnimation> createState() => _MobileStartupAnimationState();
}

class _MobileStartupAnimationState extends State<MobileStartupAnimation>
    with SingleTickerProviderStateMixin {
  static const _cycle = Duration(milliseconds: 1200);
  late final _animation = AnimationController(vsync: this, duration: _cycle);
  ui.Image? _frames;
  Timer? _firstCycle;

  @override
  void initState() {
    super.initState();
    unawaited(_loadFrames());
  }

  Future<void> _loadFrames() async {
    try {
      final data =
          await rootBundle.load('assets/branding/atta_startup_frames.png');
      final codec = await ui.instantiateImageCodec(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
      try {
        final frame = await codec.getNextFrame();
        if (!mounted) {
          frame.image.dispose();
          return;
        }
        setState(() => _frames = frame.image);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          _animation.repeat();
          _firstCycle = Timer(_cycle, widget.onFirstCycle);
        });
      } finally {
        codec.dispose();
      }
    } catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(exception: error, stack: stack),
      );
      if (mounted) widget.onFirstCycle();
    }
  }

  @override
  void dispose() {
    _firstCycle?.cancel();
    _animation.dispose();
    _frames?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final frames = _frames;
    return Scaffold(
      backgroundColor: Colors.white,
      body: Center(
        child: SizedBox(
          width: 136,
          height: 90,
          child: frames == null
              ? Image.asset('assets/branding/atta_logo.png',
                  fit: BoxFit.contain)
              : CustomPaint(painter: _StartupFramePainter(frames, _animation)),
        ),
      ),
    );
  }
}

class _StartupFramePainter extends CustomPainter {
  _StartupFramePainter(this.frames, this.animation) : super(repaint: animation);

  final ui.Image frames;
  final Animation<double> animation;

  // End times of the original frames after shortening the cycle to 1.2 s.
  static const _frameEnds = [
    56,
    75,
    94,
    112,
    131,
    150,
    169,
    188,
    206,
    225,
    244,
    262,
    281,
    300,
    319,
    338,
    356,
    375,
    394,
    412,
    431,
    450,
    469,
    488,
    506,
    806,
    825,
    844,
    862,
    881,
    900,
    919,
    938,
    956,
    975,
    994,
    1012,
    1031,
    1050,
    1069,
    1088,
    1106,
    1125,
    1200,
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final time = animation.value * _frameEnds.last;
    final index = _frameEnds.indexWhere((end) => end > time);
    final frame = index < 0 ? _frameEnds.length - 1 : index;
    canvas.drawImageRect(
      frames,
      Rect.fromLTWH((frame % 8) * 272.0, (frame ~/ 8) * 180.0, 272, 180),
      Offset.zero & size,
      Paint()..filterQuality = FilterQuality.low,
    );
  }

  @override
  bool shouldRepaint(_StartupFramePainter oldDelegate) =>
      frames != oldDelegate.frames || animation != oldDelegate.animation;
}
