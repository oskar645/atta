import 'package:flutter/material.dart';

Color vipAccentColor(BuildContext context) {
  final scheme = Theme.of(context).colorScheme;
  return Color.alphaBlend(
    const Color(0xFFE2B24D).withValues(alpha: 0.88),
    scheme.surface,
  );
}

Color vipBorderColor(BuildContext context) {
  return vipAccentColor(context).withValues(alpha: 0.85);
}

class ListingPromotionBadges extends StatelessWidget {
  const ListingPromotionBadges({
    super.key,
    required this.showVip,
    required this.showBump,
  });

  final bool showVip;
  final bool showBump;

  @override
  Widget build(BuildContext context) {
    if (!showVip && !showBump) {
      return const SizedBox.shrink();
    }

    return Positioned(
      left: 8,
      top: 8,
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          if (showVip)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: vipAccentColor(context),
                borderRadius: BorderRadius.circular(999),
                boxShadow: [
                  BoxShadow(
                    color: vipAccentColor(context).withValues(alpha: 0.18),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: const Text(
                'VIP',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
            ),
          if (showBump) const BumpBadge(),
        ],
      ),
    );
  }
}

class BumpBadge extends StatelessWidget {
  const BumpBadge({super.key, this.withLabel = false});
  final bool withLabel;

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'Поднятие',
        excludeSemantics: true,
        child: Container(
          height: withLabel ? 20 : 25,
          width: withLabel ? null : 25,
          padding: withLabel ? const EdgeInsets.symmetric(horizontal: 6) : null,
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF2588FF), Color(0xFF1347CB)],
            ),
            borderRadius: BorderRadius.circular(99),
            border: Border.all(color: const Color(0xCCFFFFFF), width: 1),
            boxShadow: const [
              BoxShadow(
                  color: Color(0x33072B60), blurRadius: 4, offset: Offset(0, 1))
            ],
          ),
          child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.keyboard_double_arrow_up_rounded,
                    color: Colors.white, size: withLabel ? 14 : 20),
                if (withLabel)
                  const Text('Поднятие',
                      style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: Colors.white)),
              ]),
        ),
      );
}

const _crownGold = Color(0xFFAC6706);

class VipCrownTile extends StatelessWidget {
  const VipCrownTile({super.key, this.size = 36});
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: Color.alphaBlend(
              _crownGold.withValues(alpha: 0.11), Colors.white),
          borderRadius: BorderRadius.circular(12),
        ),
        alignment: Alignment.center,
        child: VipCrown(size: size * 22 / 36),
      );
}

class VipCrown extends StatelessWidget {
  const VipCrown({super.key, required this.size, this.color = _crownGold});
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => CustomPaint(
        size: Size.square(size),
        painter: _VipCrownPainter(color),
      );
}

class _VipCrownPainter extends CustomPainter {
  const _VipCrownPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 22, size.height / 22);
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final crown = Path()
      ..moveTo(3.8, 15.5)
      ..lineTo(1.8, 6.6)
      ..lineTo(7.2, 10)
      ..lineTo(11, 3.4)
      ..lineTo(14.8, 10)
      ..lineTo(20.2, 6.6)
      ..lineTo(18.2, 15.5)
      ..close();
    canvas.drawPath(crown, paint);
    canvas.drawLine(const Offset(5, 18.5), const Offset(17, 18.5), paint);
    for (final tip in const [
      Offset(1.8, 6.6),
      Offset(11, 3.4),
      Offset(20.2, 6.6)
    ]) {
      canvas.drawCircle(tip, 1.35, paint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_VipCrownPainter oldDelegate) =>
      color != oldDelegate.color;
}
