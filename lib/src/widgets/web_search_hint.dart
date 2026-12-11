import 'dart:async';

import 'package:flutter/material.dart';

class WebSearchHint extends StatelessWidget {
  const WebSearchHint({super.key, required this.controller, this.focusNode});

  final TextEditingController controller;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final routeIsCurrent = ModalRoute.isCurrentOf(context) ?? true;
    return ListenableBuilder(
      listenable: Listenable.merge([controller, focusNode]),
      builder: (context, child) => _CyclingHint(
        active: routeIsCurrent &&
            controller.text.isEmpty &&
            !(focusNode?.hasFocus ?? false) &&
            !MediaQuery.disableAnimationsOf(context),
      ),
    );
  }
}

class _CyclingHint extends StatefulWidget {
  const _CyclingHint({required this.active});

  final bool active;

  @override
  State<_CyclingHint> createState() => _CyclingHintState();
}

class _CyclingHintState extends State<_CyclingHint> {
  static const _hints = [
    'Поиск',
    'Найти автомобиль',
    'Найти квартиру',
    'Найти телефон',
    'Найти запчасти',
    'Найти одежду',
    'Найти услуги',
  ];

  Timer? _timer;
  int _index = 0;

  @override
  void initState() {
    super.initState();
    _syncTimer();
  }

  @override
  void didUpdateWidget(covariant _CyclingHint oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) _syncTimer();
  }

  void _syncTimer() {
    _timer?.cancel();
    _timer = widget.active
        ? Timer.periodic(const Duration(milliseconds: 2500), (_) {
            setState(() => _index = (_index + 1) % _hints.length);
          })
        : null;
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = Text(
      _hints[_index],
      key: ValueKey(_index),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    if (!widget.active) return text;
    return ClipRect(
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 350),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        layoutBuilder: (current, previous) => Stack(
          alignment: Alignment.centerLeft,
          children: [...previous, if (current != null) current],
        ),
        transitionBuilder: (child, animation) => AnimatedBuilder(
          animation: animation,
          child: child,
          builder: (context, child) => FractionalTranslation(
            translation: Offset(
              0,
              (1 - animation.value) *
                  (animation.status == AnimationStatus.reverse ? -1 : 1),
            ),
            child: Opacity(opacity: animation.value, child: child),
          ),
        ),
        child: text,
      ),
    );
  }
}
