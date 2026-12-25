import 'dart:math';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter/painting.dart'
    show TextPainter, TextSpan, TextStyle, FontWeight;

import 'ink.dart';

typedef Json = Map<String, dynamic>;

final _rng = Random.secure();
String newId() =>
    DateTime.now().microsecondsSinceEpoch.toRadixString(36) +
    List.generate(6, (_) => _rng.nextInt(36).toRadixString(36)).join();

/// Ids and asset names become file paths, so anything read from disk or a
/// backup must match these before it is used.
final idPattern = RegExp(r'^[a-z0-9]{1,64}$');
final assetPattern = RegExp(r'^[a-z0-9]{1,64}\.[a-z0-9]{1,5}$');

String _id(Object? v) {
  if (v is String && idPattern.hasMatch(v)) return v;
  throw const FormatException('bad id');
}

String? _asset(Object? v) =>
    v is String && assetPattern.hasMatch(v) ? v : null;

double _num(Object? v, double fallback, [double min = -1e5, double max = 1e5]) {
  final d = v is num ? v.toDouble() : fallback;
  return d.isFinite ? d.clamp(min, max) : fallback;
}

int _int(Object? v, int fallback) => v is num && v.isFinite ? v.toInt() : fallback;

T _enum<T extends Enum>(List<T> values, Object? name, T fallback) =>
    values.where((e) => e.name == name).firstOrNull ?? fallback;

double _r(double v) => (v * 100).roundToDouble() / 100;

/// Rotation + uniform scale about [center], then a translation.
class Sim {
  const Sim(this.center, {this.move = Offset.zero, this.scale = 1, this.angle = 0});
  final Offset center, move;
  final double scale, angle;

  Offset apply(Offset p) {
    final d = (p - center) * scale;
    final c = cos(angle), s = sin(angle);
    return center + move + Offset(d.dx * c - d.dy * s, d.dx * s + d.dy * c);
  }
}

sealed class Item {
  Item(this.link);

  /// `page:<id>` or a web address. Null when the object is not a link.
  final String? link;

  Rect get bounds;
  Item transform(Sim t);
  Item withLink(String? link);
  Item recolor(int color);
  bool hit(Offset p, double radius);
  bool insideLasso(Path lasso);
  Json toJson();

  static Item? fromJson(Object? o) {
    if (o is! Map) return null;
    final link = o['l'] is String ? cleanLink(o['l'] as String) : null;
    switch (o['t']) {
      case 's':
        final raw = o['p'];
        if (raw is! List || raw.length < 3) return null;
        final pts = Float32List(raw.length ~/ 3 * 3);
        for (var i = 0; i < pts.length; i++) {
          pts[i] = _num(raw[i], 0, -1e6, 1e6) / (i % 3 == 2 ? 100 : 10);
        }
        return Stroke(
          pts,
          tool: _enum(InkTool.values, o['k'], InkTool.pen),
          color: _int(o['c'], 0xFF000000),
          width: _num(o['w'], 4, .2, 400),
          pressure: o['pr'] == true,
          link: link,
        );
      case 'h':
        return ShapeItem(
          Placement.read(o),
          kind: _enum(ShapeKind.values, o['k'], ShapeKind.rect),
          color: _int(o['c'], 0xFF000000),
          width: _num(o['sw'], 4, .2, 400),
          filled: o['f'] == true,
          link: link,
        );
      case 'x':
        if (o['s'] is! String) return null;
        return TextItem(
          Placement.read(o),
          text: o['s'] as String,
          size: _num(o['fs'], 28, 2, 800),
          color: _int(o['c'], 0xFF000000),
          font: fonts.contains(o['ff']) ? o['ff'] as String : fonts.first,
          bold: o['b'] == true,
          link: link,
        );
      case 'i':
        final asset = _asset(o['a']);
        return asset == null ? null : ImageItem(Placement.read(o), asset, link: link);
      case 'k':
        if (o['a'] is! String) return null;
        return StickerItem(Placement.read(o), o['a'] as String,
            color: _int(o['c'], 0xFFF4B400), link: link);
    }
    return null;
  }
}

/// Accepts only in-app page links and http(s)/mailto addresses.
String? cleanLink(String raw) {
  final s = raw.trim();
  if (s.isEmpty || s.length > 2000) return null;
  if (s.startsWith('page:')) return idPattern.hasMatch(s.substring(5)) ? s : null;
  final hasScheme = RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*:').hasMatch(s);
  final uri = Uri.tryParse(hasScheme ? s : 'https://$s');
  if (uri == null) return null;
  if (uri.scheme == 'mailto') return uri.path.contains('@') ? '$uri' : null;
  if (uri.scheme != 'https' && uri.scheme != 'http') return null;
  return uri.host.contains('.') ? '$uri' : null;
}

enum InkTool { pen, brush, pencil, highlighter }

class Stroke extends Item {
  Stroke(this.points,
      {required this.tool,
      required this.color,
      required this.width,
      this.pressure = false,
      String? link})
      : super(link);

  /// Flat x, y, pressure triples.
  final Float32List points;
  final InkTool tool;
  final int color;
  final double width;
  final bool pressure;

  int get length => points.length ~/ 3;
  Offset at(int i) => Offset(points[i * 3], points[i * 3 + 1]);

  late final Path path = strokePath(this);

  @override
  late final Rect bounds = () {
    var l = double.infinity, t = l, r = -l, b = -l;
    for (var i = 0; i < points.length; i += 3) {
      l = min(l, points[i]);
      r = max(r, points[i]);
      t = min(t, points[i + 1]);
      b = max(b, points[i + 1]);
    }
    return Rect.fromLTRB(l, t, r, b).inflate(width / 2);
  }();

  Stroke copy({Float32List? points, int? color, double? width, String? link}) =>
      Stroke(points ?? this.points,
          tool: tool,
          color: color ?? this.color,
          width: width ?? this.width,
          pressure: pressure,
          link: link ?? this.link);

  @override
  Stroke transform(Sim t) {
    final out = Float32List.fromList(points);
    for (var i = 0; i < out.length; i += 3) {
      final p = t.apply(Offset(out[i], out[i + 1]));
      out[i] = p.dx;
      out[i + 1] = p.dy;
    }
    return copy(points: out, width: width * t.scale);
  }

  @override
  Stroke withLink(String? link) => Stroke(points,
      tool: tool, color: color, width: width, pressure: pressure, link: link);

  @override
  Stroke recolor(int color) => copy(color: color);

  @override
  bool hit(Offset p, double radius) {
    final r = radius + width / 2;
    if (!bounds.inflate(radius).contains(p)) return false;
    if (length == 1) return (at(0) - p).distance <= r;
    for (var i = 1; i < length; i++) {
      if (segmentDistance(p, at(i - 1), at(i)) <= r) return true;
    }
    return false;
  }

  @override
  bool insideLasso(Path lasso) {
    var n = 0;
    for (var i = 0; i < length; i++) {
      if (lasso.contains(at(i))) n++;
    }
    return n * 2 > length;
  }

  @override
  Json toJson() => {
        't': 's',
        'k': tool.name,
        'c': color,
        'w': _r(width),
        if (pressure) 'pr': true,
        if (link != null) 'l': link,
        'p': [
          for (var i = 0; i < points.length; i++)
            (points[i] * (i % 3 == 2 ? 100 : 10)).round()
        ],
      };
}

/// Centre, size and rotation of an object on the page.
class Placement {
  const Placement(this.center, this.w, this.h, [this.angle = 0]);
  factory Placement.read(Map<dynamic, dynamic> o) => Placement(
      Offset(_num(o['x'], 500), _num(o['y'], 500)),
      _num(o['w'], 100),
      _num(o['h'], 100),
      _num(o['r'], 0));
  final Offset center;
  final double w, h, angle;

  Placement transform(Sim t) => Placement(
      t.apply(center), w * t.scale, h * t.scale, (angle + t.angle) % (2 * pi));

  Offset toLocal(Offset p) {
    final d = p - center;
    final c = cos(-angle), s = sin(-angle);
    return Offset(d.dx * c - d.dy * s, d.dx * s + d.dy * c);
  }

  Rect get bounds {
    final c = cos(angle).abs(), s = sin(angle).abs();
    return Rect.fromCenter(
        center: center,
        width: w.abs() * c + h.abs() * s,
        height: w.abs() * s + h.abs() * c);
  }

  Json toJson() => {
        'x': _r(center.dx),
        'y': _r(center.dy),
        'w': _r(w),
        'h': _r(h),
        if (angle != 0) 'r': (angle * 1e4).round() / 1e4,
      };
}

/// Objects that live in a rotatable box: shapes, text, pictures, stickers.
sealed class BoxItem extends Item {
  BoxItem(this._box, super.link);
  final Placement _box;

  Offset get center => _box.center;
  double get w => _box.w;
  double get h => _box.h;
  double get angle => _box.angle;

  @override
  Rect get bounds => _box.bounds;

  @override
  bool hit(Offset p, double radius) {
    final d = _box.toLocal(p);
    return d.dx.abs() <= w.abs() / 2 + radius && d.dy.abs() <= h.abs() / 2 + radius;
  }

  @override
  bool insideLasso(Path lasso) => lasso.contains(center);
}

enum ShapeKind { line, arrow, rect, ellipse, triangle, star }

class ShapeItem extends BoxItem {
  ShapeItem(Placement box,
      {required this.kind,
      required this.color,
      required this.width,
      this.filled = false,
      String? link})
      : super(box, link);

  ShapeItem.drag(Offset a, Offset b,
      {required this.kind,
      required this.color,
      required this.width,
      this.filled = false})
      : super(Placement((a + b) / 2, b.dx - a.dx, b.dy - a.dy), null);

  final ShapeKind kind;
  final int color;
  final double width;
  final bool filled;

  bool get isLine => kind == ShapeKind.line || kind == ShapeKind.arrow;

  ShapeItem _with({Placement? box, int? color, double? width, String? link}) =>
      ShapeItem(box ?? _box,
          kind: kind,
          color: color ?? this.color,
          width: width ?? this.width,
          filled: filled,
          link: link);

  @override
  Rect get bounds => _box.bounds.inflate(width / 2);

  @override
  bool hit(Offset p, double radius) {
    final d = _box.toLocal(p);
    if (isLine) {
      return segmentDistance(d, Offset(-w / 2, -h / 2), Offset(w / 2, h / 2)) <=
          radius + width / 2;
    }
    return super.hit(p, radius);
  }

  @override
  ShapeItem transform(Sim t) =>
      _with(box: _box.transform(t), width: width * t.scale, link: link);
  @override
  ShapeItem withLink(String? link) => _with(link: link);
  @override
  ShapeItem recolor(int color) => _with(color: color, link: link);

  @override
  Json toJson() => {
        't': 'h',
        'k': kind.name,
        'c': color,
        'sw': _r(width),
        if (filled) 'f': true,
        if (link != null) 'l': link,
        ..._box.toJson(),
      };
}

const fonts = ['Figtree', 'Bricolage Grotesque', 'Caveat'];

class TextItem extends BoxItem {
  TextItem(Placement box,
      {required this.text,
      required this.size,
      required this.color,
      required this.font,
      this.bold = false,
      String? link})
      : super(box, link);

  /// Lays the text out so that its top-left corner stays at [topLeft].
  factory TextItem.at(Offset topLeft, double maxWidth,
      {required String text,
      required double size,
      required int color,
      required String font,
      bool bold = false,
      String? link}) {
    final p = _layout(text, size, color, font, bold, maxWidth);
    final w = p.width + 4, h = p.height;
    p.dispose();
    return TextItem(Placement(topLeft + Offset(w / 2, h / 2), w, h),
        text: text, size: size, color: color, font: font, bold: bold, link: link);
  }

  final String text, font;
  final double size;
  final int color;
  final bool bold;

  static TextPainter _layout(String text, double size, int color, String font,
          bool bold, double width) =>
      TextPainter(
        text: TextSpan(
            text: text,
            style: TextStyle(
                fontFamily: font,
                fontSize: size,
                height: 1.3,
                color: Color(color),
                fontWeight: bold ? FontWeight.w700 : FontWeight.w400)),
        textDirection: _direction(text),
      )..layout(maxWidth: max(width, 1));

  static TextDirection _direction(String s) {
    final m = RegExp(r'[A-Za-z\u0590-\u08FF]').firstMatch(s);
    return m != null && m[0]!.codeUnitAt(0) >= 0x590
        ? TextDirection.rtl
        : TextDirection.ltr;
  }

  late final TextPainter painter = _layout(text, size, color, font, bold, w + 1);

  TextItem _with({Placement? box, double? size, int? color, String? link}) =>
      TextItem(box ?? _box,
          text: text,
          size: size ?? this.size,
          color: color ?? this.color,
          font: font,
          bold: bold,
          link: link);

  @override
  TextItem transform(Sim t) =>
      _with(box: _box.transform(t), size: size * t.scale, link: link);
  @override
  TextItem withLink(String? link) => _with(link: link);
  @override
  TextItem recolor(int color) => _with(color: color, link: link);

  @override
  Json toJson() => {
        't': 'x',
        's': text,
        'fs': _r(size),
        'c': color,
        'ff': font,
        if (bold) 'b': true,
        if (link != null) 'l': link,
        ..._box.toJson(),
      };
}

class ImageItem extends BoxItem {
  ImageItem(Placement box, this.asset, {String? link}) : super(box, link);
  ImageItem.at(Offset center, Size size, this.asset)
      : super(Placement(center, size.width, size.height), null);
  final String asset;

  @override
  ImageItem transform(Sim t) => ImageItem(_box.transform(t), asset, link: link);
  @override
  ImageItem withLink(String? link) => ImageItem(_box, asset, link: link);
  @override
  ImageItem recolor(int color) => this;
  @override
  Json toJson() =>
      {'t': 'i', 'a': asset, if (link != null) 'l': link, ..._box.toJson()};
}

class StickerItem extends BoxItem {
  StickerItem(Placement box, this.sticker, {required this.color, String? link})
      : super(box, link);
  StickerItem.at(Offset center, Size size, this.sticker, {required this.color})
      : super(Placement(center, size.width, size.height), null);
  final String sticker;
  final int color;

  @override
  StickerItem transform(Sim t) =>
      StickerItem(_box.transform(t), sticker, color: color, link: link);
  @override
  StickerItem withLink(String? link) =>
      StickerItem(_box, sticker, color: color, link: link);
  @override
  StickerItem recolor(int color) =>
      StickerItem(_box, sticker, color: color, link: link);
  @override
  Json toJson() => {
        't': 'k',
        'a': sticker,
        'c': color,
        if (link != null) 'l': link,
        ..._box.toJson()
      };
}

enum Template {
  blank('Blank'),
  lined('Lined'),
  grid('Grid'),
  dotted('Dotted'),
  cornell('Cornell'),
  checklist('To-do'),
  journal('Journal'),
  weekly('Week plan'),
  habits('Habits'),
  meals('Meals'),
  budget('Budget'),
  music('Music'),
  storyboard('Storyboard'),
  plannerYear('Year'),
  plannerMonth('Month'),
  plannerWeek('Week'),
  plannerDay('Day');

  const Template(this.label);
  final String label;
  bool get isPlanner => index >= Template.plannerYear.index;
  static final choices = values.where((t) => !t.isPlanner).toList();
}

const pageW = 1000.0;
const pageH = 1414.0;

class PageMeta {
  PageMeta({
    String? id,
    this.template = Template.blank,
    this.paper = 0xFFFFFFFF,
    this.size = const Size(pageW, pageH),
    this.date,
    this.pdf,
    this.pdfPage = 1,
    this.bookmarked = false,
    this.used = false,
    this.text = '',
  }) : id = id ?? newId();

  final String id;
  Template template;
  int paper;
  final Size size;

  /// Planner pages only, always UTC midnight.
  final DateTime? date;
  final String? pdf;
  final int pdfPage;
  bool bookmarked;

  /// True once something was written on the page.
  bool used;

  /// Typed text on the page, kept here so search does not open every page.
  String text;

  bool get dark => Color(paper).computeLuminance() < .2;

  /// A fresh page with the same paper, for "add page".
  PageMeta blankCopy() => PageMeta(
      template: template.isPlanner || pdf != null ? Template.lined : template,
      paper: paper,
      size: size);

  PageMeta duplicate() => PageMeta(
      template: template,
      paper: paper,
      size: size,
      date: date,
      pdf: pdf,
      pdfPage: pdfPage,
      used: used,
      text: text);

  Json toJson() => {
        'id': id,
        't': template.name,
        if (paper != 0xFFFFFFFF) 'c': paper,
        if (size.width != pageW) 'w': _r(size.width),
        if (size.height != pageH) 'h': _r(size.height),
        if (date != null) 'd': date!.toIso8601String().substring(0, 10),
        if (pdf != null) 'pdf': pdf,
        if (pdf != null) 'pp': pdfPage,
        if (bookmarked) 'b': true,
        if (used) 'u': true,
        if (text.isNotEmpty) 'x': text,
      };

  factory PageMeta.fromJson(Json j) {
    final d = j['d'] is String ? DateTime.tryParse('${j['d']}T00:00:00Z') : null;
    var t = _enum(Template.values, j['t'], Template.blank);
    if (t.isPlanner && d == null) t = Template.blank;
    return PageMeta(
      id: _id(j['id']),
      template: t,
      paper: _int(j['c'], 0xFFFFFFFF),
      size: Size(_num(j['w'], pageW, 50, 10000), _num(j['h'], pageH, 50, 10000)),
      date: d,
      pdf: _asset(j['pdf']),
      pdfPage: max(1, _int(j['pp'], 1)),
      bookmarked: j['b'] == true,
      used: j['u'] == true,
      text: j['x'] is String ? j['x'] as String : '',
    );
  }
}

class Notebook {
  Notebook({
    String? id,
    required this.title,
    this.folder,
    this.cover = 0,
    this.color = 0xFF0F5C4A,
    DateTime? created,
    DateTime? updated,
    this.favorite = false,
    this.trashed,
    this.lastPage = 0,
    this.weekStart = DateTime.monday,
    required this.pages,
  })  : id = id ?? newId(),
        created = created ?? DateTime.now(),
        updated = updated ?? DateTime.now();

  final String id;
  String title;
  String? folder;
  int cover, color;
  final DateTime created;
  DateTime updated;
  bool favorite;
  DateTime? trashed;
  int lastPage;
  final int weekStart;
  final List<PageMeta> pages;

  Json toJson() => {
        'v': 1,
        'id': id,
        'title': title,
        if (folder != null) 'folder': folder,
        'cover': cover,
        'color': color,
        'created': created.millisecondsSinceEpoch,
        'updated': updated.millisecondsSinceEpoch,
        if (favorite) 'fav': true,
        if (trashed != null) 'trashed': trashed!.millisecondsSinceEpoch,
        'last': lastPage,
        'ws': weekStart,
        'pages': [for (final p in pages) p.toJson()],
      };

  factory Notebook.fromJson(Json j) {
    DateTime? ms(Object? v) => v is int && v.abs() < 8640000000000000
        ? DateTime.fromMillisecondsSinceEpoch(v)
        : null;
    final pages = [
      for (final p in j['pages'] as List) PageMeta.fromJson((p as Map).cast())
    ];
    if (pages.isEmpty) throw const FormatException('no pages');
    return Notebook(
      id: _id(j['id']),
      title: j['title'] is String ? j['title'] as String : 'Untitled',
      folder: j['folder'] is String ? _id(j['folder']) : null,
      cover: _int(j['cover'], 0),
      color: _int(j['color'], 0xFF0F5C4A),
      created: ms(j['created']),
      updated: ms(j['updated']),
      favorite: j['fav'] == true,
      trashed: ms(j['trashed']),
      lastPage: _int(j['last'], 0).clamp(0, pages.length - 1),
      weekStart: j['ws'] == DateTime.sunday ? DateTime.sunday : DateTime.monday,
      pages: pages,
    );
  }
}

class Folder {
  Folder({String? id, required this.name, this.parent, this.color = 0xFFF4B400})
      : id = id ?? newId();
  final String id;
  String name;
  String? parent;
  int color;

  Json toJson() => {
        'id': id,
        'name': name,
        if (parent != null) 'parent': parent,
        'color': color
      };
  factory Folder.fromJson(Json j) => Folder(
      id: _id(j['id']),
      name: j['name'] is String ? j['name'] as String : 'Folder',
      parent: j['parent'] is String ? _id(j['parent']) : null,
      color: _int(j['color'], 0xFFF4B400));
}
