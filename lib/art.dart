import 'dart:math';

import 'package:flutter/material.dart';

/// Original cover patterns, drawn from two shades of one colour.
const coverNames = [
  'Hills', 'Leaves', 'Terrazzo', 'Sunrise', 'Waves', 'Gingham', 'Orbit', 'Plain' //
];

const coverColors = [
  0xFF0F5C4A, 0xFF1F3A6E, 0xFFB3392F, 0xFFE39A1B, 0xFF6B3F7C, //
  0xFF2C7DA0, 0xFFD9668B, 0xFF5B7B3A, 0xFF2B2F36, 0xFFC9B79C,
];

class CoverPainter extends CustomPainter {
  const CoverPainter(this.style, this.color);
  final int style, color;

  @override
  void paint(Canvas canvas, Size size) {
    final base = Color(color), hsl = HSLColor.fromColor(base);
    Color shade(double d) =>
        hsl.withLightness((hsl.lightness + d).clamp(0.0, 1.0)).toColor();
    final w = size.width, h = size.height;
    final light = Paint()..color = shade(.13), dark = Paint()..color = shade(-.08);
    // Marigold on every cover, except the warm ones where it would vanish.
    final warm = hsl.hue > 25 && hsl.hue < 65;
    final pop = Paint()..color = warm ? const Color(0xFFB3392F) : const Color(0xFFF7C948);
    canvas.drawRect(Offset.zero & size, Paint()..color = base);
    final rng = Random(style * 97 + 5);

    switch (style % coverNames.length) {
      case 0:
        canvas.drawCircle(Offset(w * .72, h * .3), w * .13, pop);
        for (var i = 0; i < 4; i++) {
          final y = h * (.52 + i * .13);
          canvas.drawPath(
              Path()
                ..moveTo(0, y + h * .05 * (i.isEven ? 1 : -.4))
                ..cubicTo(w * .3, y - h * .13, w * .55, y + h * .1, w, y - h * .04 * (i.isEven ? 1 : -1))
                ..lineTo(w, h)
                ..lineTo(0, h)
                ..close(),
              Paint()..color = shade(.15 - i * .075));
        }
      case 1:
        for (var i = 0; i < 9; i++) {
          final x = w * (.2 + (i % 3) * .33) + (i ~/ 3).isOdd.toDouble * w * .12;
          final y = h * (.14 + (i ~/ 3) * .36);
          canvas.save();
          canvas.translate(x, y);
          canvas.rotate(-.7 + rng.nextDouble() * 1.4);
          final l = w * .2;
          canvas.drawPath(
              Path()
                ..moveTo(0, -l)
                ..quadraticBezierTo(l * .75, -l * .1, 0, l)
                ..quadraticBezierTo(-l * .75, -l * .1, 0, -l),
              i % 4 == 1 ? pop : (i.isEven ? light : dark));
          canvas.drawLine(Offset(0, -l * .7), Offset(0, l * 1.25),
              Paint()..color = base..strokeWidth = w * .009);
          canvas.restore();
        }
      case 2:
        for (var i = 0; i < 46; i++) {
          final c = Offset(rng.nextDouble() * w, rng.nextDouble() * h);
          final r = w * (.025 + rng.nextDouble() * .05), a0 = rng.nextDouble() * 6;
          final path = Path();
          for (var k = 0; k < 5; k++) {
            final p = c + Offset.fromDirection(a0 + k * 1.257, r * (.6 + rng.nextDouble() * .6));
            k == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
          }
          canvas.drawPath(path..close(), [light, dark, pop][i % 5 == 0 ? 2 : i % 2]);
        }
      case 3:
        final c = Offset(w * .5, h * .74);
        for (var i = 5; i > 0; i--) {
          canvas.drawCircle(c, w * .15 * i, i == 1 ? pop : Paint()..color = shade(i.isEven ? .12 : -.02));
        }
        canvas.drawRect(Rect.fromLTRB(0, c.dy, w, h), dark);
        for (var i = 0; i < 4; i++) {
          final half = w * (.3 - i * .06), y = c.dy + h * (.045 + i * .05);
          canvas.drawLine(Offset(c.dx - half, y), Offset(c.dx + half, y),
              Paint()..color = light.color..strokeWidth = h * .012..strokeCap = StrokeCap.round);
        }
      case 4:
        for (var row = 0; row < 14; row++) {
          final y = h * (row + .5) / 13, path = Path()..moveTo(-w * .1, y);
          for (var x = -w * .1; x < w * 1.1; x += w * .25) {
            path.relativeQuadraticBezierTo(w * .0625, -h * .035, w * .125, 0);
            path.relativeQuadraticBezierTo(w * .0625, h * .035, w * .125, 0);
          }
          canvas.drawPath(
              path,
              Paint()
                ..color = row % 5 == 2 ? pop.color : (row.isEven ? light.color : dark.color)
                ..style = PaintingStyle.stroke
                ..strokeWidth = h * .016);
        }
      case 5:
        final band = Paint()..color = light.color.withValues(alpha: .55);
        final s = w / 9;
        for (var x = s / 2; x < w; x += s * 2) {
          canvas.drawRect(Rect.fromLTWH(x, 0, s, h), band);
        }
        for (var y = s / 2; y < h; y += s * 2) {
          canvas.drawRect(Rect.fromLTWH(0, y, w, s), band);
        }
      case 6:
        final c = Offset(w * .54, h * .6);
        for (var i = 1; i <= 6; i++) {
          final r = w * .125 * i;
          canvas.drawCircle(c, r,
              Paint()..color = light.color..style = PaintingStyle.stroke..strokeWidth = w * .008);
          canvas.drawCircle(c + Offset.fromDirection(i * 2.1, r), w * (.018 + (i % 3) * .012),
              i.isOdd ? pop : light);
        }
        canvas.drawCircle(c, w * .06, pop);
      default:
        break;
    }
    // Spine and the soft crease beside it.
    canvas.drawRect(Rect.fromLTWH(0, 0, w * .075, h), Paint()..color = Colors.black.withValues(alpha: .2));
    canvas.drawRect(Rect.fromLTWH(w * .075, 0, w * .012, h), Paint()..color = Colors.white.withValues(alpha: .16));
  }

  @override
  bool shouldRepaint(CoverPainter old) => old.style != style || old.color != color;
}

extension on bool {
  double get toDouble => this ? 1 : 0;
}

/// Original stickers: id → (spoken name, width / height, default colour).
const stickers = <String, (String, double, int)>{
  'note': ('Sticky note', 1, 0xFFFFE27A),
  'tape': ('Washi tape', 4.5, 0xFFF2A7B5),
  'tapedots': ('Dotted tape', 4.5, 0xFF9CCFC0),
  'ribbon': ('Ribbon label', 3, 0xFFB3392F),
  'tag': ('Tag', 2, 0xFFC9B79C),
  'bubble': ('Speech bubble', 1.3, 0xFFBFDDEE),
  'check': ('Tick', 1, 0xFF2E9E6B),
  'cross': ('Cross', 1, 0xFFD0453A),
  'star': ('Star', 1, 0xFFF4B400),
  'heart': ('Heart', 1.1, 0xFFE0526E),
  'flag': ('Flag', .85, 0xFFD0453A),
  'bang': ('Important', 1, 0xFFE97A1F),
  'question': ('Question', 1, 0xFF3D73C9),
  'idea': ('Idea', .8, 0xFFF9C531),
  'clock': ('Clock', 1, 0xFF3D73C9),
  'sun': ('Sun', 1, 0xFFF7B32B),
  'cloud': ('Cloud', 1.5, 0xFF9CC4DD),
  'moon': ('Moon', 1, 0xFF6A63B8),
  'bolt': ('Bolt', .75, 0xFFF4B400),
  'drop': ('Water', .75, 0xFF45A3D9),
  'leaf': ('Leaf', .9, 0xFF5B9A48),
  'flower': ('Flower', 1, 0xFFE98BB0),
  'cup': ('Coffee', 1.15, 0xFF8A5A3C),
  'book': ('Book', 1.25, 0xFF1F6F78),
  'plane': ('Travel', 1.1, 0xFF3D73C9),
  'home': ('Home', 1, 0xFFB3392F),
  'cake': ('Birthday', 1, 0xFFEE8FA8),
  'dumbbell': ('Workout', 1.7, 0xFF4B5563),
  'coin': ('Money', 1, 0xFFE3A72F),
  'smile': ('Smile', 1, 0xFFFFD257),
};

/// Draws sticker [id] inside [r].
void paintSticker(Canvas canvas, String id, Rect r, Color color) {
  final hsl = HSLColor.fromColor(color);
  Color shade(double d) => hsl.withLightness((hsl.lightness + d).clamp(0.0, 1.0)).toColor();
  final fill = Paint()..color = color, dark = Paint()..color = shade(-.17), light = Paint()..color = shade(.17);
  final white = Paint()..color = Colors.white, ink = Paint()..color = const Color(0xFF26302E);
  canvas.save();
  canvas.translate(r.left, r.top);
  // Work in units where the height is 100.
  final u = r.height / 100, w = r.width / u;
  canvas.scale(u);
  Paint stroke(Color c, double width) => Paint()
    ..color = c
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
  Path poly(List<double> v, {bool close = true}) {
    final path = Path()..moveTo(v[0], v[1]);
    for (var i = 2; i < v.length; i += 2) {
      path.lineTo(v[i], v[i + 1]);
    }
    return close ? (path..close()) : path;
  }

  RRect rr(double l, double t, double rw, double rh, double rad) =>
      RRect.fromRectAndRadius(Rect.fromLTWH(l, t, rw, rh), Radius.circular(rad));
  void badge() {
    canvas.drawCircle(const Offset(50, 50), 47, fill);
    canvas.drawCircle(const Offset(50, 50), 40, stroke(Colors.white.withValues(alpha: .35), 2.5));
  }

  switch (id) {
    case 'note':
      canvas.drawRRect(rr(3, 5, w - 4, 95, 2), Paint()..color = Colors.black.withValues(alpha: .13)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5));
      canvas.drawPath(poly([0, 0, w, 0, w, 80, w - 20, 98, 0, 98]), fill);
      canvas.drawPath(poly([w, 80, w - 20, 98, w - 17, 83]), dark);
      canvas.drawRect(Rect.fromLTWH(0, 0, w, 12), Paint()..color = Colors.black.withValues(alpha: .05));
    case 'tape' || 'tapedots':
      final edge = Path()..moveTo(0, 0)..lineTo(w, 0);
      for (var i = 0; i < 5; i++) {
        edge.lineTo(i.isEven ? w - 7 : w, 10.0 + i * 20);
      }
      edge..lineTo(w, 100)..lineTo(0, 100);
      for (var i = 4; i >= 0; i--) {
        edge.lineTo(i.isEven ? 7 : 0, 10.0 + i * 20);
      }
      edge.close();
      canvas.drawPath(edge, Paint()..color = color.withValues(alpha: .88));
      canvas.clipPath(edge);
      if (id == 'tape') {
        for (var x = -100.0; x < w; x += 44) {
          canvas.drawPath(poly([x, 100, x + 60, 0, x + 80, 0, x + 20, 100]), Paint()..color = light.color.withValues(alpha: .7));
        }
      } else {
        for (var x = 20.0; x < w; x += 36) {
          canvas.drawCircle(Offset(x, 30), 7, Paint()..color = Colors.white.withValues(alpha: .7));
          canvas.drawCircle(Offset(x + 18, 70), 7, Paint()..color = Colors.white.withValues(alpha: .7));
        }
      }
    case 'ribbon':
      canvas.drawPath(poly([0, 22, 46, 22, 46, 100, 0, 100, 18, 61]), dark);
      canvas.drawPath(poly([w, 22, w - 46, 22, w - 46, 100, w, 100, w - 18, 61]), dark);
      canvas.drawRect(Rect.fromLTWH(28, 0, w - 56, 78), fill);
    case 'tag':
      canvas.drawPath(poly([34, 0, w, 0, w, 100, 34, 100, 0, 66, 0, 34]), fill);
      canvas.drawCircle(const Offset(30, 50), 9, white);
      canvas.drawCircle(const Offset(30, 50), 9, stroke(dark.color, 4));
    case 'bubble':
      canvas.drawPath(poly([28, 66, 24, 100, 62, 70]), fill);
      canvas.drawRRect(rr(0, 0, w, 78, 24), fill);
    case 'check':
      badge();
      canvas.drawPath(poly([28, 52, 44, 68, 73, 35], close: false), stroke(Colors.white, 11));
    case 'cross':
      badge();
      canvas.drawPath(Path()..moveTo(33, 33)..lineTo(67, 67)..moveTo(67, 33)..lineTo(33, 67), stroke(Colors.white, 11));
    case 'star':
      canvas.drawPath(starPath(const Offset(50, 54), 50, 23), fill);
      canvas.drawPath(starPath(const Offset(50, 54), 32, 15), Paint()..color = light.color.withValues(alpha: .6));
    case 'heart':
      final c = w / 2;
      canvas.drawPath(
          Path()
            ..moveTo(c, 97)
            ..cubicTo(c - 82, 42, c - 44, -14, c, 22)
            ..cubicTo(c + 44, -14, c + 82, 42, c, 97),
          fill);
      canvas.drawArc(const Rect.fromLTWH(18, 16, 34, 34), 3.3, 1.2, false, stroke(Colors.white.withValues(alpha: .65), 7));
    case 'flag':
      canvas.drawRRect(rr(6, 0, 8, 100, 4), ink);
      canvas.drawPath(Path()..moveTo(14, 5)..quadraticBezierTo(35, -6, 50, 8)..quadraticBezierTo(66, 20, w, 9)..lineTo(w - 10, 33)..lineTo(w, 58)..quadraticBezierTo(66, 68, 50, 56)..quadraticBezierTo(35, 44, 14, 55)..close(), fill);
    case 'bang':
      canvas.drawPath(poly([50, 10, 92, 88, 8, 88]), stroke(color, 16));
      canvas.drawPath(poly([50, 10, 92, 88, 8, 88]), fill);
      canvas.drawLine(const Offset(50, 38), const Offset(50, 62), stroke(Colors.white, 10));
      canvas.drawCircle(const Offset(50, 78), 5.5, white);
    case 'question':
      badge();
      canvas.drawPath(Path()..moveTo(36, 38)..cubicTo(36, 18, 66, 20, 64, 40)..cubicTo(63, 50, 50, 50, 50, 62), stroke(Colors.white, 10));
      canvas.drawCircle(const Offset(50, 77), 6, white);
    case 'idea':
      canvas.drawPath(Path()..moveTo(26, 68)..cubicTo(26, 54, 4, 50, 5, 32)..cubicTo(8, -10, 72, -10, 75, 32)..cubicTo(76, 50, 54, 54, 54, 68)..close(), fill);
      canvas.drawPath(poly([32, 66, 28, 40, 40, 48, 52, 40, 48, 66], close: false), stroke(dark.color, 4));
      canvas.drawRRect(rr(25, 73, 30, 9, 4), ink);
      canvas.drawRRect(rr(29, 86, 22, 9, 4), ink);
    case 'clock':
      canvas.drawCircle(const Offset(50, 50), 48, fill);
      canvas.drawCircle(const Offset(50, 50), 37, white);
      canvas.drawPath(poly([50, 28, 50, 52, 65, 60], close: false), stroke(ink.color, 7));
    case 'sun':
      for (var i = 0; i < 10; i++) {
        final d = i * pi / 5;
        canvas.drawLine(const Offset(50, 50) + Offset.fromDirection(d, 36), const Offset(50, 50) + Offset.fromDirection(d, 45), stroke(color, 8));
      }
      canvas.drawCircle(const Offset(50, 50), 26, fill);
    case 'cloud':
      canvas.drawCircle(const Offset(36, 62), 32, fill);
      canvas.drawCircle(const Offset(74, 42), 40, fill);
      canvas.drawCircle(const Offset(118, 64), 30, fill);
      canvas.drawRect(const Rect.fromLTWH(36, 60, 82, 34), fill);
    case 'moon':
      canvas.drawPath(Path.combine(PathOperation.difference, Path()..addOval(const Rect.fromLTWH(4, 4, 92, 92)), Path()..addOval(const Rect.fromLTWH(34, -8, 82, 82))), fill);
      canvas.drawPath(starPath(const Offset(74, 30), 13, 5), Paint()..color = const Color(0xFFF7C948));
    case 'bolt':
      canvas.drawPath(poly([48, 0, 4, 58, 34, 58, 24, 100, 72, 38, 42, 38]), fill);
    case 'drop':
      canvas.drawPath(Path()..moveTo(37.5, 0)..cubicTo(50, 28, 75, 42, 75, 64)..arcToPoint(const Offset(0, 64), radius: const Radius.circular(37.5))..cubicTo(0, 42, 25, 28, 37.5, 0), fill);
      canvas.drawArc(const Rect.fromLTWH(14, 40, 46, 46), 1.8, 1.2, false, stroke(Colors.white.withValues(alpha: .7), 6));
    case 'leaf':
      canvas.drawPath(Path()..moveTo(86, 4)..cubicTo(94, 60, 60, 98, 12, 84)..cubicTo(0, 36, 36, 6, 86, 4), fill);
      canvas.drawPath(Path()..moveTo(4, 98)..quadraticBezierTo(30, 60, 66, 28), stroke(dark.color, 5));
    case 'flower':
      for (var i = 0; i < 6; i++) {
        canvas.drawCircle(const Offset(50, 50) + Offset.fromDirection(i * pi / 3, 29), 20, i.isEven ? fill : Paint()..color = shade(.07));
      }
      canvas.drawCircle(const Offset(50, 50), 16, Paint()..color = const Color(0xFFF7C948));
    case 'cup':
      canvas.drawCircle(const Offset(88, 58), 17, stroke(color, 9));
      canvas.drawRRect(RRect.fromRectAndCorners(const Rect.fromLTWH(6, 34, 80, 62), bottomLeft: const Radius.circular(28), bottomRight: const Radius.circular(28), topLeft: const Radius.circular(5), topRight: const Radius.circular(5)), fill);
      for (final x in [32.0, 58.0]) {
        canvas.drawPath(Path()..moveTo(x, 24)..cubicTo(x - 10, 16, x + 10, 10, x, 3), stroke(light.color, 5));
      }
    case 'book':
      canvas.drawRRect(rr(0, 10, w, 84, 8), fill);
      final c = w / 2;
      canvas.drawPath(Path()..moveTo(c, 18)..quadraticBezierTo(c - 26, 4, 9, 14)..lineTo(9, 80)..quadraticBezierTo(c - 26, 70, c, 84)..quadraticBezierTo(c + 26, 70, w - 9, 80)..lineTo(w - 9, 14)..quadraticBezierTo(c + 26, 4, c, 18), white);
      canvas.drawLine(Offset(c, 18), Offset(c, 84), stroke(dark.color, 3));
      for (var i = 0; i < 3; i++) {
        canvas.drawLine(Offset(20, 32.0 + i * 13), Offset(c - 12, 33.0 + i * 13), stroke(light.color, 3.5));
        canvas.drawLine(Offset(c + 12, 33.0 + i * 13), Offset(w - 20, 32.0 + i * 13), stroke(light.color, 3.5));
      }
    case 'plane':
      canvas.drawPath(poly([0, 48, w, 0, 74, 98, 44, 66]), fill);
      canvas.drawPath(poly([w, 0, 44, 66, 40, 94, 56, 78]), dark);
    case 'home':
      canvas.drawRRect(rr(16, 42, 68, 54, 5), light);
      canvas.drawPath(poly([50, 8, 94, 48, 6, 48]), stroke(color, 9));
      canvas.drawPath(poly([50, 8, 94, 48, 6, 48]), fill);
      canvas.drawRRect(rr(40, 62, 20, 34, 3), dark);
    case 'cake':
      canvas.drawRRect(rr(46, 18, 8, 22, 3), Paint()..color = const Color(0xFF3D73C9));
      canvas.drawOval(const Rect.fromLTWH(45, 1, 10, 16), Paint()..color = const Color(0xFFF7B32B));
      canvas.drawRRect(rr(10, 40, 80, 54, 10), light);
      canvas.drawPath(Path()..moveTo(10, 60)..lineTo(10, 50)..quadraticBezierTo(10, 38, 22, 38)..lineTo(78, 38)..quadraticBezierTo(90, 38, 90, 50)..lineTo(90, 60)..quadraticBezierTo(80, 74, 70, 60)..quadraticBezierTo(60, 74, 50, 60)..quadraticBezierTo(40, 74, 30, 60)..quadraticBezierTo(20, 74, 10, 60), fill);
      canvas.drawRRect(rr(2, 90, 96, 8, 4), dark);
    case 'dumbbell':
      canvas.drawRRect(rr(30, 42, w - 60, 16, 4), dark);
      for (final x in [16.0, w - 38]) {
        canvas.drawRRect(rr(x, 8, 22, 84, 8), fill);
      }
      for (final x in [0.0, w - 14]) {
        canvas.drawRRect(rr(x, 26, 14, 48, 6), dark);
      }
    case 'coin':
      canvas.drawCircle(const Offset(50, 50), 48, dark);
      canvas.drawCircle(const Offset(50, 50), 41, fill);
      canvas.drawPath(starPath(const Offset(50, 52), 25, 11), light);
    case 'smile':
      canvas.drawCircle(const Offset(50, 50), 48, fill);
      canvas.drawOval(const Rect.fromLTWH(30, 30, 10, 15), ink);
      canvas.drawOval(const Rect.fromLTWH(60, 30, 10, 15), ink);
      canvas.drawArc(const Rect.fromLTWH(25, 26, 50, 50), .45, 2.25, false, stroke(ink.color, 6));
    default:
      canvas.drawRRect(rr(0, 0, w, 100, 12), fill);
  }
  canvas.restore();
}

Path starPath(Offset c, double outer, double inner) {
  final path = Path();
  for (var i = 0; i < 10; i++) {
    final p = c + Offset.fromDirection(-pi / 2 + i * pi / 5, i.isEven ? outer : inner);
    i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
  }
  return path..close();
}
