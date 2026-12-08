import 'dart:math';

import 'package:flutter/material.dart';

/// Gox logosu: düz kare içinde G harfi. Tema siyah/beyaz; karanlıkta renkler ters çevrilir.
class GoxLogo extends StatelessWidget {
  const GoxLogo({super.key, this.size = 32});
  final double size;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return CustomPaint(
      size: Size.square(size),
      painter: _GPainter(
        square: dark ? Colors.white : Colors.black,
        glyph: dark ? Colors.black : Colors.white,
      ),
    );
  }
}

class _GPainter extends CustomPainter {
  _GPainter({required this.square, required this.glyph});
  final Color square, glyph;

  @override
  void paint(Canvas canvas, Size s) {
    final side = s.width;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
          Offset.zero & s, Radius.circular(side * 0.22)),
      Paint()..color = square,
    );

    final c = side / 2;
    final r = side * 0.30;
    final w = side * 0.12;

    // Yay: 0 radyandan 330°'ye kadar (sağ üstte açıklık)
    canvas.drawArc(
      Rect.fromCircle(center: Offset(c, c), radius: r),
      0,
      2 * pi - pi / 6,
      false,
      Paint()
        ..color = glyph
        ..style = PaintingStyle.stroke
        ..strokeWidth = w,
    );

    // İçe doğru yatay çubuk
    canvas.drawRect(
      Rect.fromLTRB(c, c - w / 2, c + r + w / 2, c + w / 2),
      Paint()..color = glyph,
    );
  }

  @override
  bool shouldRepaint(covariant _GPainter old) =>
      old.square != square || old.glyph != glyph;
}
