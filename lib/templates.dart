import 'dart:math';
import 'dart:ui' show PathMetric;

import 'package:flutter/painting.dart';

import 'model.dart';

/// Where a planner tap leads: one page kind on one date.
String plannerKey(Template t, DateTime d) => '${t.name}:${d.year}-${d.month}-${d.day}';

typedef LinkZone = ({Rect rect, String key});

DateTime _day(DateTime d, int add) => DateTime.utc(d.year, d.month, d.day + add);
DateTime weekStartOf(DateTime d, int weekStart) =>
    _day(d, -((d.weekday - weekStart + 7) % 7));

int weekNumber(DateTime d) {
  // ISO week: the week belongs to the year of its Thursday.
  final thursday = _day(d, 4 - d.weekday);
  return 1 + thursday.difference(DateTime.utc(thursday.year)).inDays ~/ 7;
}

const months = [
  'January', 'February', 'March', 'April', 'May', 'June', 'July', //
  'August', 'September', 'October', 'November', 'December'
];
const _days = [
  'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday' //
];

/// Year, months, weeks, days: every page of a linked planner, in order.
List<PageMeta> plannerPages(int year, int weekStart, int paper) {
  PageMeta page(Template t, DateTime d) =>
      PageMeta(template: t, date: d, paper: paper);
  final end = DateTime.utc(year + 1);
  return [
    page(Template.plannerYear, DateTime.utc(year)),
    for (var m = 1; m <= 12; m++) page(Template.plannerMonth, DateTime.utc(year, m)),
    for (var d = weekStartOf(DateTime.utc(year), weekStart); d.isBefore(end); d = _day(d, 7))
      page(Template.plannerWeek, d),
    for (var d = DateTime.utc(year); d.isBefore(end); d = _day(d, 1))
      page(Template.plannerDay, d),
  ];
}

/// Draws the printed part of a page. With a null canvas it only collects the
/// link zones, so the picture and the tap targets can never drift apart.
List<LinkZone> paintTemplate(Canvas? canvas, PageMeta page,
    {required Color accent, int weekStart = DateTime.monday}) {
  final s = _Sheet(canvas, page, accent, weekStart);
  switch (page.template) {
    case Template.blank:
      break;
    case Template.lined:
      s.margin();
      s.rules(150, s.h - 60, 44);
    case Template.grid:
      s.grid(40);
    case Template.dotted:
      s.dots(Rect.fromLTWH(0, 0, s.w, s.h), 40);
    case Template.cornell:
      s.cornell();
    case Template.checklist:
      s.checklist();
    case Template.journal:
      s.journal();
    case Template.weekly:
      s.weekly();
    case Template.habits:
      s.habits();
    case Template.meals:
      s.meals();
    case Template.budget:
      s.budget();
    case Template.music:
      s.music();
    case Template.storyboard:
      s.storyboard();
    case Template.plannerYear:
      s.year();
    case Template.plannerMonth:
      s.month();
    case Template.plannerWeek:
      s.week();
    case Template.plannerDay:
      s.day();
  }
  return s.zones;
}

class _Sheet {
  _Sheet(this.canvas, this.page, Color accent, this.weekStart)
      : w = page.size.width,
        h = page.size.height,
        accent = page.dark
            ? HSLColor.fromColor(accent).withLightness(.68).toColor()
            : _readable(accent),
        ink = page.dark ? const Color(0xFFE8EEEB) : const Color(0xFF1C2B28);

  static Color _readable(Color c) {
    final hsl = HSLColor.fromColor(c);
    return hsl.lightness > .42 ? hsl.withLightness(.36).toColor() : c;
  }

  final Canvas? canvas;
  final PageMeta page;
  final double w, h;
  final Color accent, ink;
  final int weekStart;
  final List<LinkZone> zones = [];

  late final Color faint = ink.withValues(alpha: page.dark ? .22 : .17);
  late final Color tint = accent.withValues(alpha: page.dark ? .2 : .09);
  late final Paint hair = Paint()
    ..color = faint
    ..strokeWidth = 1.4
    ..style = PaintingStyle.stroke;

  void line(double x1, double y1, double x2, double y2, [Paint? p]) =>
      canvas?.drawLine(Offset(x1, y1), Offset(x2, y2), p ?? hair);

  void box(Rect r, {double radius = 14, Color? fill, bool border = true}) {
    final rr = RRect.fromRectAndRadius(r, Radius.circular(radius));
    if (fill != null) canvas?.drawRRect(rr, Paint()..color = fill);
    if (border) canvas?.drawRRect(rr, hair);
  }

  void text(String s, double x, double y, double size,
      {Color? color,
      bool bold = false,
      String font = 'Figtree',
      double? width,
      TextAlign align = TextAlign.left}) {
    if (canvas == null) return;
    final tp = TextPainter(
        text: TextSpan(
            text: s,
            style: TextStyle(
                fontFamily: font,
                fontSize: size,
                height: 1.15,
                color: color ?? ink,
                fontWeight: bold ? FontWeight.w700 : FontWeight.w500)),
        textAlign: align,
        textDirection: TextDirection.ltr,
        maxLines: 1)
      ..layout(minWidth: width ?? 0, maxWidth: width ?? double.infinity);
    tp.paint(canvas!, Offset(x, y));
    tp.dispose();
  }

  void title(String s, double x, double y, [double size = 62]) =>
      text(s, x, y, size, color: accent, bold: true, font: 'Bricolage Grotesque');

  void label(String s, double x, double y, {double? width}) =>
      text(s, x, y, 24, color: accent, bold: true, width: width);

  void link(Rect r, Template t, DateTime d) =>
      zones.add((rect: r, key: plannerKey(t, d)));

  void rules(double y1, double y2, double gap, {double x1 = 0, double? x2}) {
    for (var y = y1; y <= y2; y += gap) {
      line(x1, y, x2 ?? w, y);
    }
  }

  void margin() => line(110, 0, 110, h, Paint()
    ..color = accent.withValues(alpha: .4)
    ..strokeWidth = 1.6);

  void grid(double gap) {
    for (var x = gap / 2; x < w; x += gap) {
      line(x, 0, x, h);
    }
    rules(gap / 2, h, gap);
  }

  void dots(Rect r, double gap) {
    final p = Paint()..color = ink.withValues(alpha: .28);
    for (var y = r.top + gap / 2; y < r.bottom; y += gap) {
      for (var x = r.left + gap / 2; x < r.right; x += gap) {
        canvas?.drawCircle(Offset(x, y), 1.9, p);
      }
    }
  }

  void checks(double x, double y, double x2, int n, double gap) {
    for (var i = 0; i < n; i++) {
      final yy = y + i * gap;
      box(Rect.fromLTWH(x, yy, 26, 26), radius: 7);
      line(x + 42, yy + 30, x2, yy + 30);
    }
  }

  void cornell() {
    box(Rect.fromLTWH(0, 0, w, 130), radius: 0, fill: tint, border: false);
    label('Topic', 50, 28);
    label('Date', w - 260, 28);
    label('Cues', 50, 152);
    label('Notes', 330, 152);
    line(300, 130, 300, h - 260);
    rules(230, h - 290, 44, x1: 330, x2: w - 40);
    line(0, h - 260, w, h - 260);
    label('Summary', 50, h - 238);
    rules(h - 150, h - 40, 44, x1: 50, x2: w - 50);
  }

  void checklist() {
    title('To do', 60, 60);
    label('Date', w - 300, 92);
    line(w - 230, 118, w - 60, 118);
    checks(60, 190, w - 60, ((h - 250) / 58).floor(), 58);
  }

  void journal() {
    title('Today', 60, 60);
    label('Date', w - 300, 92);
    line(w - 230, 118, w - 60, 118);
    label('How it felt', 60, 180);
    for (var i = 0; i < 5; i++) {
      final c = Offset(270.0 + i * 70, 194);
      canvas?.drawCircle(c, 24, hair);
      canvas?.drawCircle(c + const Offset(-8, -5), 2.4, Paint()..color = ink.withValues(alpha: .5));
      canvas?.drawCircle(c + const Offset(8, -5), 2.4, Paint()..color = ink.withValues(alpha: .5));
      final bend = (i - 2) * 5.0;
      canvas?.drawPath(
          Path()
            ..moveTo(c.dx - 9, c.dy + 8 - bend / 2)
            ..quadraticBezierTo(c.dx, c.dy + 8 + bend, c.dx + 9, c.dy + 8 - bend / 2),
          hair);
    }
    box(Rect.fromLTWH(60, 250, w - 120, 210), fill: tint, border: false);
    label('Three good things', 84, 268);
    rules(340, 440, 48, x1: 84, x2: w - 84);
    label('What happened', 60, 490);
    rules(566, h - 60, 44, x1: 60, x2: w - 60);
  }

  void weekly() {
    title('Week', 60, 60);
    line(230, 118, w - 60, 118);
    final bh = (h - 220) / 4;
    for (var i = 0; i < 8; i++) {
      final r = Rect.fromLTWH(60 + (i % 2) * ((w - 100) / 2 + 0), 160 + (i ~/ 2) * bh,
          (w - 140) / 2, bh - 20);
      box(r, fill: i == 7 ? tint : null);
      label(i == 7 ? 'Notes' : _days[(weekStart - 1 + i) % 7], r.left + 20, r.top + 16);
    }
  }

  void habits() {
    title('Habits', 60, 60);
    label('Month', w - 320, 92);
    line(w - 230, 118, w - 60, 118);
    const x0 = 270.0;
    final cw = (w - 60 - x0) / 31, rows = ((h - 280) / 62).floor();
    for (var d = 0; d < 31; d++) {
      text('${d + 1}', x0 + d * cw, 176, 14, width: cw, align: TextAlign.center);
    }
    for (var r = 0; r < rows; r++) {
      final y = 206.0 + r * 62;
      if (r.isEven) box(Rect.fromLTWH(50, y, w - 100, 62), radius: 8, fill: tint, border: false);
      line(66, y + 46, x0 - 20, y + 46);
      for (var d = 0; d < 31; d++) {
        canvas?.drawCircle(Offset(x0 + (d + .5) * cw, y + 31), 8.5, hair);
      }
    }
  }

  void meals() {
    title('Meals', 60, 60);
    const heads = ['Breakfast', 'Lunch', 'Dinner'];
    final cw = (w - 260) / 3, rh = (h - 520) / 7;
    for (var c = 0; c < 3; c++) {
      label(heads[c], 200 + c * cw + 14, 166);
    }
    for (var i = 0; i < 7; i++) {
      final y = 210 + i * rh;
      label(_days[(weekStart - 1 + i) % 7].substring(0, 3), 70, y + rh / 2 - 14);
      for (var c = 0; c < 3; c++) {
        box(Rect.fromLTWH(200 + c * cw, y, cw - 12, rh - 12), radius: 10);
      }
    }
    label('Shopping list', 60, h - 290);
    checks(60, h - 240, w / 2 - 20, 4, 50);
    checks(w / 2 + 10, h - 240, w - 60, 4, 50);
  }

  void budget() {
    title('Budget', 60, 60);
    const boxes = ['Income', 'Spent', 'Saved'];
    final bw = (w - 160) / 3;
    for (var i = 0; i < 3; i++) {
      final r = Rect.fromLTWH(60 + i * (bw + 20), 160, bw, 130);
      box(r, fill: tint, border: false);
      label(boxes[i], r.left + 18, r.top + 14);
    }
    const heads = ['Date', 'What for', 'Amount'];
    final xs = [60.0, 210.0, w - 270];
    for (var i = 0; i < 3; i++) {
      label(heads[i], xs[i] + 12, 322);
    }
    rules(364, h - 50, 50, x1: 60, x2: w - 60);
    final bottom = 364 + ((h - 50 - 364) / 50).floor() * 50.0;
    line(xs[1], 364, xs[1], bottom);
    line(xs[2], 364, xs[2], bottom);
  }

  void music() {
    for (var y = 90.0; y + 72 < h - 30; y += 148) {
      rules(y, y + 72.5, 18, x1: 50, x2: w - 50);
      line(50, y, 50, y + 72);
      line(w - 50, y, w - 50, y + 72);
    }
  }

  void storyboard() {
    final bw = (w - 160) / 2, bh = bw * 9 / 16, step = bh + 150;
    for (var y = 60.0; y + step <= h; y += step) {
      for (var c = 0; c < 2; c++) {
        final x = 60 + c * (bw + 40);
        box(Rect.fromLTWH(x, y, bw, bh), radius: 8);
        rules(y + bh + 40, y + bh + 125, 38, x1: x, x2: x + bw);
      }
    }
  }

  // The linked planner. Months sit on the right edge like cut paper tabs.

  static const _edge = 60.0;
  double get _right => w - _edge - 30;

  void _tabs(DateTime d, {bool year = false}) {
    final top = 60.0, th = (h - 120) / 12;
    for (var m = 1; m <= 12; m++) {
      final on = !year && m == d.month;
      final r = Rect.fromLTWH(w - (on ? _edge : _edge - 10), top + (m - 1) * th, _edge, th - 6);
      final rr = RRect.fromRectAndCorners(r,
          topLeft: const Radius.circular(14), bottomLeft: const Radius.circular(14));
      canvas?.drawRRect(rr, Paint()..color = on ? accent : tint);
      canvas?.save();
      canvas?.translate(r.left + 27, r.center.dy);
      canvas?.rotate(pi / 2);
      text(months[m - 1].substring(0, 3), -50, -12, 21,
          width: 100,
          align: TextAlign.center,
          bold: true,
          color: on ? (page.dark ? const Color(0xFF101614) : const Color(0xFFFFFFFF)) : accent);
      canvas?.restore();
      link(r, Template.plannerMonth, DateTime.utc(d.year, m));
    }
  }

  void _pill(String s, double x, double y, double width, Template t, DateTime d) {
    final r = Rect.fromLTWH(x, y, width, 46);
    box(r, radius: 23, fill: tint, border: false);
    text(s, x, y + 10, 22, width: width, align: TextAlign.center, bold: true, color: accent);
    link(r.inflate(5), t, d);
  }

  void _arrow(double x, double y, bool next, Template t, DateTime d) {
    final r = Rect.fromLTWH(x, y, 46, 46);
    canvas?.drawCircle(r.center, 23, Paint()..color = tint);
    final s = next ? 1.0 : -1.0;
    canvas?.drawPath(
        Path()
          ..moveTo(r.center.dx - 4 * s, r.center.dy - 9)
          ..lineTo(r.center.dx + 5 * s, r.center.dy)
          ..lineTo(r.center.dx - 4 * s, r.center.dy + 9),
        Paint()
          ..color = accent
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = 4);
    link(r.inflate(5), t, d);
  }

  List<DateTime> _monthCells(int y, int m) {
    final first = DateTime.utc(y, m);
    final start = weekStartOf(first, weekStart);
    final days = DateTime.utc(y, m + 1, 0).day;
    final weeks = ((first.difference(start).inDays + days) / 7).ceil();
    return [for (var i = 0; i < weeks * 7; i++) _day(start, i)];
  }

  void year() {
    final d = page.date!;
    title('${d.year}', 60, 44, 96);
    final cw = (_right - 60) / 3, ch = (h - 220) / 4;
    for (var m = 1; m <= 12; m++) {
      final x = 60 + ((m - 1) % 3) * cw, y = 190 + ((m - 1) ~/ 3) * ch;
      label(months[m - 1], x, y);
      link(Rect.fromLTWH(x, y - 8, cw - 30, 44), Template.plannerMonth, DateTime.utc(d.year, m));
      final c = (cw - 30) / 7;
      for (var i = 0; i < 7; i++) {
        text(_days[(weekStart - 1 + i) % 7][0], x + i * c, y + 42, 16,
            width: c, align: TextAlign.center, color: accent);
      }
      for (final (i, day) in _monthCells(d.year, m).indexed) {
        if (day.month != m) continue;
        final r = Rect.fromLTWH(x + (i % 7) * c, y + 70 + (i ~/ 7) * 32, c, 32);
        text('${day.day}', r.left, r.top + 5, 18, width: c, align: TextAlign.center);
        link(r, Template.plannerDay, day);
      }
    }
    _tabs(d, year: true);
  }

  void month() {
    final d = page.date!;
    title(months[d.month - 1], 60, 48, 78);
    _pill('${d.year}', _right - 110, 72, 110, Template.plannerYear, DateTime.utc(d.year));
    const x0 = 104.0;
    final cells = _monthCells(d.year, d.month), rows = cells.length ~/ 7;
    final c = (_right - x0) / 7, rh = 900 / rows;
    for (var i = 0; i < 7; i++) {
      text(_days[(weekStart - 1 + i) % 7].substring(0, 3), x0 + i * c, 168, 22,
          width: c, align: TextAlign.center, bold: true, color: accent);
    }
    for (var r = 0; r < rows; r++) {
      final ws = cells[r * 7];
      final zone = Rect.fromLTWH(50, 206 + r * rh, 46, rh - 8);
      box(zone, radius: 10, fill: tint, border: false);
      text('${weekNumber(ws)}', zone.left, zone.center.dy - 12, 20,
          width: 46, align: TextAlign.center, bold: true, color: accent);
      link(zone, Template.plannerWeek, ws);
    }
    for (final (i, day) in cells.indexed) {
      if (day.month != d.month) continue;
      final r = Rect.fromLTWH(x0 + (i % 7) * c + 3, 206 + (i ~/ 7) * rh, c - 6, rh - 8);
      box(r, radius: 10, fill: day.weekday > 5 ? tint : null);
      text('${day.day}', r.left + 12, r.top + 10, 26, bold: true);
      link(Rect.fromLTWH(r.left, r.top, r.width, 60), Template.plannerDay, day);
    }
    label('Goals', 60, 1136);
    checks(60, 1184, 440, 4, 50);
    label('Notes', 490, 1136);
    dots(Rect.fromLTRB(480, 1176, _right, h - 40), 34);
    _tabs(d);
  }

  void week() {
    final d = page.date!, end = _day(d, 6);
    // The month and year of a week are those of its Thursday-ish middle.
    final mid = _day(d, 3);
    title('Week ${weekNumber(d)}', 60, 48, 70);
    text(
        '${d.day} ${months[d.month - 1].substring(0, 3)} to '
        '${end.day} ${months[end.month - 1].substring(0, 3)}',
        60, 134, 26);
    _arrow(_right - 360, 72, false, Template.plannerWeek, _day(d, -7));
    _arrow(_right - 304, 72, true, Template.plannerWeek, _day(d, 7));
    _pill(months[mid.month - 1].substring(0, 3), _right - 240, 72, 110,
        Template.plannerMonth, DateTime.utc(mid.year, mid.month));
    _pill('${mid.year}', _right - 120, 72, 120, Template.plannerYear, DateTime.utc(mid.year));
    final bw = (_right - 80) / 2, bh = (h - 240) / 4;
    for (var i = 0; i < 8; i++) {
      final r = Rect.fromLTWH(60 + (i % 2) * (bw + 20), 196 + (i ~/ 2) * bh, bw, bh - 18);
      box(r, fill: i == 7 ? tint : null);
      if (i == 7) {
        label('This week', r.left + 20, r.top + 18);
        continue;
      }
      final day = _day(d, i);
      text('${day.day}', r.left + 20, r.top + 14, 40, bold: true, color: accent, font: 'Bricolage Grotesque');
      text(_days[day.weekday - 1], r.left + 78, r.top + 26, 24);
      rules(r.top + 104, r.bottom - 14, 38, x1: r.left + 20, x2: r.right - 20);
      link(Rect.fromLTWH(r.left, r.top, r.width, 70), Template.plannerDay, day);
    }
    _tabs(mid);
  }

  void day() {
    final d = page.date!;
    title('${d.day}', 60, 36, 110);
    text(_days[d.weekday - 1], 200, 62, 36, bold: true);
    text('${months[d.month - 1]} ${d.year}', 200, 108, 26);
    _arrow(_right - 376, 72, false, Template.plannerDay, _day(d, -1));
    _arrow(_right - 320, 72, true, Template.plannerDay, _day(d, 1));
    final ws = weekStartOf(d, weekStart);
    _pill('Week ${weekNumber(ws)}', _right - 256, 72, 136, Template.plannerWeek, ws);
    _pill(months[d.month - 1].substring(0, 3), _right - 110, 72, 110,
        Template.plannerMonth, DateTime.utc(d.year, d.month));
    label('Schedule', 60, 190);
    final gap = (h - 290) / 17;
    for (var i = 0; i < 17; i++) {
      final y = 240 + i * gap;
      text('${(i + 6).toString().padLeft(2, '0')}:00', 60, y, 20);
      line(130, y + 12, 440, y + 12);
    }
    const x = 480.0;
    box(Rect.fromLTRB(x, 180, _right, 410), fill: tint, border: false);
    label('Top three', x + 22, 196);
    for (var i = 0; i < 3; i++) {
      text('${i + 1}', x + 22, 246.0 + i * 52, 28, bold: true, color: accent);
      line(x + 54, 278.0 + i * 52, _right - 22, 278.0 + i * 52);
    }
    label('To do', x, 436);
    checks(x, 484, _right, 7, 50);
    label('Water', x, 850);
    for (var i = 0; i < 8; i++) {
      final cx = x + 108 + i * 38;
      canvas?.drawPath(
          Path()
            ..moveTo(cx, 846)
            ..cubicTo(cx + 5, 858, cx + 13, 864, cx + 13, 873)
            ..arcToPoint(Offset(cx - 13, 873), radius: const Radius.circular(13))
            ..cubicTo(cx - 13, 864, cx - 5, 858, cx, 846),
          hair);
    }
    label('Notes', x, 920);
    dots(Rect.fromLTRB(x - 14, 958, _right, h - 40), 34);
    _tabs(d);
  }
}

/// Dashes along [path]; used by the lasso and selection outlines.
Path dashed(Path path, {double dash = 8, double gap = 6}) {
  final out = Path();
  for (final PathMetric m in path.computeMetrics()) {
    for (var d = 0.0; d < m.length; d += dash + gap) {
      out.addPath(m.extractPath(d, d + dash), Offset.zero);
    }
  }
  return out;
}
