import 'package:flutter/material.dart';

enum AttaBottomNavGlyph { home, search, favorites, listings, messages, profile }

class AttaBottomNavIcon extends StatelessWidget {
  const AttaBottomNavIcon({
    super.key,
    required this.glyph,
    required this.color,
    required this.size,
    this.strokeWidth = 2.15,
  });

  final AttaBottomNavGlyph glyph;
  final Color color;
  final double size;
  final double strokeWidth;

  @override
  Widget build(BuildContext context) => CustomPaint(
        size: Size.square(size),
        painter: _GlyphPainter(glyph, color, strokeWidth),
      );
}

class _GlyphPainter extends CustomPainter {
  const _GlyphPainter(this.glyph, this.color, this.strokeWidth);

  final AttaBottomNavGlyph glyph;
  final Color color;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);
    final path = Path();
    Path? accent;
    switch (glyph) {
      case AttaBottomNavGlyph.home:
        path.moveTo(2.5, 10.5);
        path.lineTo(12, 2.75);
        path.lineTo(21.5, 10.5);
        path.moveTo(4.5, 9);
        path.lineTo(4.5, 19.5);
        path.quadraticBezierTo(4.5, 21, 6, 21);
        path.lineTo(18, 21);
        path.quadraticBezierTo(19.5, 21, 19.5, 19.5);
        path.lineTo(19.5, 9);
        path.moveTo(9.25, 21);
        path.lineTo(9.25, 14.5);
        path.quadraticBezierTo(9.25, 13.5, 10.25, 13.5);
        path.lineTo(13.75, 13.5);
        path.quadraticBezierTo(14.75, 13.5, 14.75, 14.5);
        path.lineTo(14.75, 21);
      case AttaBottomNavGlyph.search:
        path.addOval(const Rect.fromLTRB(2.5, 2.5, 18, 18));
        path.moveTo(15.73, 15.73);
        path.lineTo(22, 22);
      case AttaBottomNavGlyph.favorites:
        path.moveTo(12, 21);
        path.cubicTo(9, 19, 2, 14.5, 2, 8.8);
        path.cubicTo(2, 3.3, 8.3, 2.1, 12, 6);
        path.cubicTo(15.7, 2.1, 22, 3.3, 22, 8.8);
        path.cubicTo(22, 14.5, 15, 19, 12, 21);
        path.close();
      case AttaBottomNavGlyph.listings:
        path.moveTo(6, 2);
        path.lineTo(14.5, 2);
        path.lineTo(20, 7.5);
        path.lineTo(20, 20);
        path.quadraticBezierTo(20, 22, 18, 22);
        path.lineTo(6, 22);
        path.quadraticBezierTo(4, 22, 4, 20);
        path.lineTo(4, 4);
        path.quadraticBezierTo(4, 2, 6, 2);
        path.close();
        path.moveTo(14.5, 2);
        path.lineTo(14.5, 7.5);
        path.lineTo(20, 7.5);
        path.moveTo(8, 12);
        path.lineTo(16, 12);
        path.moveTo(8, 16.5);
        path.lineTo(16, 16.5);
        accent = Path()
          ..addPolygon(
              const [Offset(14.5, 2), Offset(20, 7.5), Offset(14.5, 7.5)],
              true);
      case AttaBottomNavGlyph.messages:
        path.moveTo(21.5, 12);
        path.quadraticBezierTo(21.5, 17.5, 16.5, 17.5);
        path.lineTo(8, 17.5);
        path.lineTo(3, 21);
        path.lineTo(3, 8);
        path.quadraticBezierTo(3, 3.5, 8, 3.5);
        path.lineTo(16.5, 3.5);
        path.quadraticBezierTo(21.5, 3.5, 21.5, 8);
        path.close();
        final dots = Path();
        for (final x in [8.0, 12.25, 16.5]) {
          dots.addOval(Rect.fromCircle(center: Offset(x, 10.7), radius: 1.1));
        }
        accent = dots;
      case AttaBottomNavGlyph.profile:
        path.addOval(
            Rect.fromCircle(center: const Offset(12, 6.6), radius: 4.2));
        path.moveTo(2.5, 21);
        path.cubicTo(3.9, 15, 9.3, 13.8, 12, 13.8);
        path.cubicTo(17, 13.8, 21.4, 16.2, 21.4, 21);
    }
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(
      path.shift(const Offset(0, 1)),
      stroke
        ..color = const Color(0x66000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.5),
    );
    canvas.drawPath(
        path,
        stroke
          ..maskFilter = null
          ..color = color);
    if (accent != null) canvas.drawPath(accent, Paint()..color = color);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_GlyphPainter oldDelegate) =>
      glyph != oldDelegate.glyph ||
      color != oldDelegate.color ||
      strokeWidth != oldDelegate.strokeWidth;
}
