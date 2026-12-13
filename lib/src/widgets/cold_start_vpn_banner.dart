import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

class ColdStartVpnBanner extends StatefulWidget {
  const ColdStartVpnBanner({
    super.key,
    required this.show,
  });

  final bool show;

  @override
  State<ColdStartVpnBanner> createState() => _ColdStartVpnBannerState();
}

class _ColdStartVpnBannerState extends State<ColdStartVpnBanner>
    with SingleTickerProviderStateMixin {
  static const _animationDuration = Duration(milliseconds: 320);
  static const _visibleDuration = Duration(seconds: 4);

  late final AnimationController _controller;
  late final Animation<double> _curvedAnimation;
  Timer? _hideTimer;
  bool _hasStarted = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: _animationDuration,
      reverseDuration: _animationDuration,
    );
    _curvedAnimation = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    if (widget.show) {
      _scheduleShow();
    }
  }

  @override
  void didUpdateWidget(covariant ColdStartVpnBanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.show && !oldWidget.show) {
      _scheduleShow();
    }
  }

  void _scheduleShow() {
    if (_hasStarted) return;
    _hasStarted = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _controller.forward();
      _hideTimer = Timer(_visibleDuration, () {
        if (mounted) {
          _controller.reverse();
        }
      });
    });
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isLight = Theme.of(context).brightness == Brightness.light;

    return SlideTransition(
      position: Tween<Offset>(
        begin: const Offset(0, -1.25),
        end: Offset.zero,
      ).animate(_curvedAnimation),
      child: IgnorePointer(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 2),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: BackdropFilter(
              filter: ui.ImageFilter.blur(sigmaX: 10, sigmaY: 10),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: isLight
                      ? const Color(0xFF080D14).withValues(alpha: 0.50)
                      : const Color(0xFF05080D).withValues(alpha: 0.30),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color:
                        Colors.white.withValues(alpha: isLight ? 0.24 : 0.18),
                    width: 0.8,
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 3,
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.wifi_rounded,
                        size: 22,
                        color: Colors.white,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: AlignmentDirectional.centerStart,
                              child: Text(
                                'ATTA лучше работает без VPN',
                                maxLines: 1,
                                softWrap: false,
                                style: Theme.of(context)
                                    .textTheme
                                    .titleSmall
                                    ?.copyWith(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w700,
                                    ),
                              ),
                            ),
                            const SizedBox(height: 1),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: AlignmentDirectional.centerStart,
                              child: Text(
                                'Если есть проблемы с загрузкой, отключите VPN',
                                maxLines: 1,
                                softWrap: false,
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(
                                      color: Colors.white.withValues(alpha: 0.86),
                                    ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
