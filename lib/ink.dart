import 'dart:math';
import 'dart:typed_data';
import 'dart:ui';

import 'package:perfect_freehand/perfect_freehand.dart' hide Point;

import 'model.dart';

double segmentDistance(Offset p, Offset a, Offset b) {
  final ab = b - a;
  final len2 = ab.distanceSquared;
  if (len2 == 0) return (p - a).distance;
  final t = (((p - a).dx * ab.dx + (p - a).dy * ab.dy) / len2).clamp(0.0, 1.0);
  return (p - a - ab * t).distance;
}

/// Outline of a stroke as a closed, fillable path.
Path strokePath(Stroke s, {bool complete = true}) {
  final path = Path();
  if (s.length == 0) return path;
  final marker = s.tool == InkTool.highlighter;
  if (s.length < 3 && !marker) {
    // A tap: a clean dot.
    if (s.length == 1 || (s.at(0) - s.at(1)).distance < 1) {
      return path..addOval(Rect.fromCircle(center: s.at(0), radius: s.width * .6));
    }
  }
  final outline = getStroke(
    [
      for (var i = 0; i < s.length; i++)
        PointVector(s.points[i * 3], s.points[i * 3 + 1],
            s.pressure ? s.points[i * 3 + 2] : .5)
    ],
    options: StrokeOptions(
      size: s.width * (marker ? 1 : 1.25),
      thinning: switch (s.tool) {
        InkTool.pen => s.pressure ? .35 : .12,
        InkTool.brush => .75,
        InkTool.pencil => .25,
        InkTool.highlighter => 0,
      },
      smoothing: .55,
      streamline: s.tool == InkTool.pencil ? .25 : .42,
      simulatePressure: !s.pressure && !marker,
      isComplete: complete,
    ),
  );
  if (outline.length < 3) {
    return path..addOval(Rect.fromCircle(center: s.at(0), radius: s.width / 2));
  }
  path.moveTo(outline.first.dx, outline.first.dy);
  for (var i = 0; i < outline.length; i++) {
    final a = outline[i], b = outline[(i + 1) % outline.length];
    path.quadraticBezierTo(a.dx, a.dy, (a.dx + b.dx) / 2, (a.dy + b.dy) / 2);
  }
  return path..close();
}

/// Rubs out the part of [s] within [radius] of the segment a→b.
/// Returns null when nothing was touched, otherwise the surviving pieces.
List<Stroke>? erasePart(Stroke s, Offset a, Offset b, double radius) {
  final area = Rect.fromPoints(a, b).inflate(radius + s.width / 2);
  if (!s.bounds.overlaps(area)) return null;
  final r = radius + s.width / 2;
  final pieces = <List<double>>[[]];
  var touched = false;
  void put(double x, double y, double p) {
    if (segmentDistance(Offset(x, y), a, b) <= r) {
      touched = true;
      if (pieces.last.isNotEmpty) pieces.add([]);
    } else {
      pieces.last.addAll([x, y, p]);
    }
  }

  final pts = s.points;
  put(pts[0], pts[1], pts[2]);
  final step = max(1.0, radius / 3);
  for (var i = 3; i < pts.length; i += 3) {
    // Fill in long gaps so that a small eraser cannot slip between samples.
    final from = Offset(pts[i - 3], pts[i - 2]), to = Offset(pts[i], pts[i + 1]);
    final near = segmentDistance(a, from, to) <= r ||
        segmentDistance(b, from, to) <= r ||
        area.overlaps(Rect.fromPoints(from, to).inflate(.1));
    final n = near ? ((to - from).distance / step).ceil().clamp(1, 400) : 1;
    for (var k = 1; k <= n; k++) {
      final t = k / n;
      put(from.dx + (to.dx - from.dx) * t, from.dy + (to.dy - from.dy) * t,
          pts[i - 1] + (pts[i + 2] - pts[i - 1]) * t);
    }
  }
  if (!touched) return null;
  return [
    for (final p in pieces)
      if (p.length >= 6) s.copy(points: Float32List.fromList(p))
  ];
}

/// Turns a rough hand-drawn stroke into a clean line, rectangle or ellipse.
ShapeItem? recognizeShape(Stroke s) {
  if (s.length < 6) return null;
  final first = s.at(0), last = s.at(s.length - 1);
  var len = 0.0, area = 0.0, l = first.dx, r = l, t = first.dy, b = t;
  for (var i = 0; i < s.length; i++) {
    final p = s.at(i), q = s.at((i + 1) % s.length);
    if (i + 1 < s.length) len += (q - p).distance;
    area += p.dx * q.dy - q.dx * p.dy;
    l = min(l, p.dx);
    r = max(r, p.dx);
    t = min(t, p.dy);
    b = max(b, p.dy);
  }
  if (len < 40) return null;
  ShapeItem make(Offset a, Offset b, ShapeKind k) =>
      ShapeItem.drag(a, b, kind: k, color: s.color, width: s.width);

  final gap = (last - first).distance;
  if (gap > len * .93) return make(first, snapAngle(first, last), ShapeKind.line);
  if (gap > len * .22) return null;
  final box = (r - l) * (b - t);
  if (box < 400) return null;
  final fill = area.abs() / 2 / box;
  if (fill > .87) return make(Offset(l, t), Offset(r, b), ShapeKind.rect);
  if (fill > .66) return make(Offset(l, t), Offset(r, b), ShapeKind.ellipse);
  return null;
}

/// Snaps a line to 0/45/90 degrees when it is already close.
Offset snapAngle(Offset a, Offset b) {
  final d = b - a;
  final nearest = (d.direction / (pi / 4)).round() * pi / 4;
  return (d.direction - nearest).abs() < .07
      ? a + Offset.fromDirection(nearest, d.distance)
      : b;
}
