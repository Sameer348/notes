import 'dart:async';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';

import 'art.dart';
import 'model.dart';
import 'store.dart';
import 'templates.dart';

/// Decoded pictures and rendered PDF pages for one notebook.
class PageImages extends ChangeNotifier {
  PageImages(this.store, this.book);
  final Store store;
  final String book;

  static const _budget = 180 << 20;
  final Map<String, ui.Image> _ready = {};
  final Map<String, Future<ui.Image?>> _busy = {};
  final Set<String> _failed = {}, _pinned = {};
  final Map<String, Future<PdfDocument>> _docs = {};
  bool _disposed = false;

  /// The open page changed: older pictures may now be dropped.
  void unpin() => _pinned.clear();

  ui.Image? photo(String asset, {bool pin = false}) =>
      _get('i:$asset', pin, () => _decode(asset));

  ui.Image? pdf(String asset, int page, {required bool thumb, bool pin = false}) =>
      _get('${thumb ? 't' : 'p'}:$asset:$page', pin,
          () => _renderPdf(asset, page, thumb ? 320 : 1800));

  bool failed(String asset, [int? page]) =>
      _failed.contains(page == null ? 'i:$asset' : 'p:$asset:$page');

  ui.Image? _get(String key, bool pin, Future<ui.Image?> Function() load) {
    if (pin) _pinned.add(key);
    final hit = _ready.remove(key);
    if (hit != null) return _ready[key] = hit; // keeps the map in recency order
    _start(key, load);
    return null;
  }

  Future<ui.Image?> _start(String key, Future<ui.Image?> Function() load) {
    if (_failed.contains(key)) return Future.value();
    return _busy[key] ??= () async {
      ui.Image? image;
      try {
        image = await load();
      } catch (e) {
        debugPrint('Could not load $key: $e');
      }
      _busy.remove(key);
      if (_disposed) {
        image?.dispose();
        return null;
      }
      image == null ? _failed.add(key) : _ready[key] = image;
      _trim();
      notifyListeners();
      return image;
    }();
  }

  void _trim() {
    int size(ui.Image i) => i.width * i.height * 4;
    var total = _ready.values.fold(0, (n, i) => n + size(i));
    for (final k in _ready.keys.toList()) {
      if (total <= _budget || k == _ready.keys.last) break;
      if (_pinned.contains(k)) continue;
      final image = _ready.remove(k)!;
      total -= size(image);
      image.dispose();
    }
  }

  /// Waits until everything [page] shows is ready to paint (for export).
  Future<void> prepare(PageMeta page, List<Item> items) async {
    unpin();
    Future<void> need(String key, Future<ui.Image?> Function() load) async {
      _pinned.add(key);
      if (!_ready.containsKey(key)) await _start(key, load);
    }

    if (page.pdf != null) {
      await need('p:${page.pdf}:${page.pdfPage}', () => _renderPdf(page.pdf!, page.pdfPage, 1800));
    }
    for (final i in items.whereType<ImageItem>()) {
      await need('i:${i.asset}', () => _decode(i.asset));
    }
  }

  Future<ui.Image?> _decode(String asset) async {
    final buffer = await ui.ImmutableBuffer.fromFilePath(store.assetFile(book, asset).path);
    final codec = await ui.instantiateImageCodecWithSize(buffer, getTargetSize: (w, h) {
      final k = min(1.0, 1800 / max(w, h));
      return ui.TargetImageSize(width: max(1, (w * k).round()), height: max(1, (h * k).round()));
    });
    final frame = await codec.getNextFrame();
    codec.dispose();
    return frame.image;
  }

  Future<PdfDocument> doc(String asset) => _docs[asset] ??= () async {
        await pdfrxFlutterInitialize();
        return PdfDocument.openFile(store.assetFile(book, asset).path);
      }();

  Future<ui.Image?> _renderPdf(String asset, int number, double width) async {
    final d = await doc(asset);
    if (number > d.pages.length) return null;
    final page = d.pages[number - 1];
    // Very tall pages must still fit into one texture.
    final k = min(width / page.width, 3600 / page.height);
    final raw = await page.render(
        fullWidth: page.width * k, fullHeight: page.height * k, backgroundColor: 0xFFFFFFFF);
    if (raw == null) return null;
    try {
      return await raw.createImage();
    } finally {
      raw.dispose();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    for (final i in _ready.values) {
      i.dispose();
    }
    for (final d in _docs.values) {
      unawaited(d.then((d) => d.dispose(), onError: (_) {}));
    }
    super.dispose();
  }
}

/// Paints one page: paper, printed template or PDF, then what was written.
class PagePainter extends CustomPainter {
  PagePainter(
      {required this.page,
      required this.items,
      required this.accent,
      required this.weekStart,
      this.images,
      this.hidden = const {},
      this.thumb = false})
      : _look = (page.template, page.paper),
        super(repaint: images);

  final PageMeta page;
  final List<Item> items;
  final Set<Item> hidden;
  final Color accent;
  final int weekStart;
  final PageImages? images;
  final bool thumb;

  // Meta is mutable, so remember what was drawn.
  final (Template, int) _look;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / page.size.width);
    final full = Offset.zero & page.size;
    canvas.clipRect(full);
    canvas.drawRect(full, Paint()..color = Color(page.paper));
    if (page.pdf != null) {
      final image = images?.pdf(page.pdf!, page.pdfPage, thumb: thumb, pin: !thumb);
      if (image != null) {
        paintImage(canvas: canvas, rect: full, image: image, fit: BoxFit.fill, filterQuality: FilterQuality.medium);
      } else if (images?.failed(page.pdf!, page.pdfPage) ?? false) {
        _message(canvas, full, 'This PDF page could not be shown');
      }
    } else {
      paintTemplate(canvas, page, accent: accent, weekStart: weekStart);
    }
    // Markers go under the ink so that they never wash out the writing.
    for (final i in items) {
      if (i is Stroke && i.tool == InkTool.highlighter && !hidden.contains(i)) {
        paintItem(canvas, i, dark: page.dark);
      }
    }
    for (final i in items) {
      if (!(i is Stroke && i.tool == InkTool.highlighter) && !hidden.contains(i)) {
        paintItem(canvas, i, dark: page.dark, images: images, pin: !thumb);
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(PagePainter old) =>
      old.page != page ||
      old._look != (page.template, page.paper) ||
      !identical(old.items, items) ||
      old.hidden != hidden ||
      old.accent != accent ||
      old.images != images;
}

void _message(Canvas canvas, Rect r, String s) {
  final tp = TextPainter(
      text: TextSpan(text: s, style: const TextStyle(fontFamily: 'Figtree', fontSize: 30, color: Color(0xFF6B7672))),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr)
    ..layout(maxWidth: max(10, r.width - 20));
  tp.paint(canvas, r.center - Offset(tp.width / 2, tp.height / 2));
  tp.dispose();
}

void paintItem(Canvas canvas, Item item,
    {bool dark = false, PageImages? images, bool pin = false}) {
  switch (item) {
    case Stroke():
      final p = Paint()..isAntiAlias = true;
      if (item.tool == InkTool.highlighter) {
        p.color = Color(item.color).withValues(alpha: dark ? .38 : .45);
        if (!dark) p.blendMode = BlendMode.multiply;
      } else {
        p.color = Color(item.color).withValues(alpha: item.tool == InkTool.pencil ? .72 : 1);
      }
      canvas.drawPath(item.path, p);
    case BoxItem():
      canvas.save();
      canvas.translate(item.center.dx, item.center.dy);
      canvas.rotate(item.angle);
      final r = Rect.fromCenter(center: Offset.zero, width: item.w.abs(), height: item.h.abs());
      switch (item) {
        case ShapeItem():
          _paintShape(canvas, item, r);
        case TextItem():
          item.painter.paint(canvas, r.topLeft);
        case StickerItem():
          paintSticker(canvas, item.sticker, r, Color(item.color));
        case ImageItem():
          final image = images?.photo(item.asset, pin: pin);
          if (image != null) {
            paintImage(canvas: canvas, rect: r, image: image, fit: BoxFit.fill, filterQuality: FilterQuality.medium);
          } else {
            canvas.drawRect(r, Paint()..color = const Color(0x1A6B7672));
            if (images?.failed(item.asset) ?? false) _message(canvas, r, 'Picture missing');
          }
      }
      canvas.restore();
  }
}

void _paintShape(Canvas canvas, ShapeItem s, Rect r) {
  final stroke = Paint()
    ..color = Color(s.color)
    ..style = PaintingStyle.stroke
    ..strokeWidth = s.width
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
  void both(Path path) {
    if (s.filled) canvas.drawPath(path, Paint()..color = Color(s.color).withValues(alpha: .25));
    canvas.drawPath(path, stroke);
  }

  final a = Offset(-s.w / 2, -s.h / 2), b = -a;
  switch (s.kind) {
    case ShapeKind.line:
      canvas.drawLine(a, b, stroke);
    case ShapeKind.arrow:
      canvas.drawLine(a, b, stroke);
      final d = (b - a).direction, l = min(s.width * 3 + 14, (b - a).distance * .6);
      canvas.drawPath(
          Path()
            ..moveTo(b.dx - l * cos(d - .5), b.dy - l * sin(d - .5))
            ..lineTo(b.dx, b.dy)
            ..lineTo(b.dx - l * cos(d + .5), b.dy - l * sin(d + .5)),
          stroke);
    case ShapeKind.rect:
      both(Path()..addRRect(RRect.fromRectAndRadius(r, Radius.circular(min(6, r.shortestSide / 4)))));
    case ShapeKind.ellipse:
      both(Path()..addOval(r));
    case ShapeKind.triangle:
      both(Path()
        ..moveTo(0, r.top)
        ..lineTo(r.right, r.bottom)
        ..lineTo(r.left, r.bottom)
        ..close());
    case ShapeKind.star:
      canvas.save();
      final fit = starPath(Offset.zero, 50, 22), box = fit.getBounds();
      both(fit.shift(-box.center).transform(
          Float64List.fromList([r.width / box.width, 0, 0, 0, 0, r.height / box.height, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1])));
      canvas.restore();
  }
}

/// A finished look of a page as an image, [width] pixels wide.
Future<ui.Image> renderPage(PagePainter painter, int width) async {
  final size = painter.page.size;
  final k = min(width / size.width, 5000 / size.height);
  final out = Size((size.width * k).roundToDouble(), (size.height * k).roundToDouble());
  final rec = ui.PictureRecorder();
  painter.paint(Canvas(rec), out);
  final pic = rec.endRecording();
  try {
    return await pic.toImage(out.width.toInt(), out.height.toInt());
  } finally {
    pic.dispose();
  }
}
