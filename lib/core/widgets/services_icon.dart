import 'package:flutter/material.dart';

class ServicesIcon extends StatelessWidget {
  const ServicesIcon({super.key, required this.color, this.size = 24});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _DocumentCalculatorPainter(color),
  );
}

class _DocumentCalculatorPainter extends CustomPainter {
  const _DocumentCalculatorPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24, size.height / 24);
    final pen = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final sheet = Path()
      ..moveTo(11, 21)
      ..lineTo(4, 21)
      ..quadraticBezierTo(2, 21, 2, 19)
      ..lineTo(2, 4)
      ..quadraticBezierTo(2, 2, 4, 2)
      ..lineTo(13, 2)
      ..lineTo(18, 7)
      ..lineTo(18, 10)
      ..moveTo(13, 2)
      ..lineTo(13, 7)
      ..lineTo(18, 7)
      ..moveTo(5.5, 7)
      ..lineTo(9, 7)
      ..moveTo(5.5, 11)
      ..lineTo(8, 11)
      ..moveTo(5.5, 15)
      ..lineTo(8, 15);
    canvas.drawPath(sheet, pen);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTRB(11, 10, 22, 23),
        const Radius.circular(2),
      ),
      pen,
    );
    canvas.drawLine(const Offset(14, 13.5), const Offset(19, 13.5), pen);
    for (final y in [17.0, 20.0]) {
      for (final x in [13.5, 16.5, 19.5]) {
        canvas.drawCircle(Offset(x, y), .9, pen..style = PaintingStyle.fill);
      }
    }
  }

  @override
  bool shouldRepaint(_DocumentCalculatorPainter oldDelegate) =>
      color != oldDelegate.color;
}
