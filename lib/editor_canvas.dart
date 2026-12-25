import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'editor_controller.dart';
import 'ink.dart';
import 'model.dart';
import 'page_painter.dart';
import 'templates.dart';

enum _Action { none, ink, erase, lasso, shape, tap, move, resize, rotate, view }

/// The page itself: pen input, zoom and pan, page turning, selection.
class EditorCanvas extends StatefulWidget {
  const EditorCanvas(
      {super.key,
      required this.controller,
      required this.onText,
      required this.onWebLink,
      this.padding = EdgeInsets.zero});
  final EditorController controller;

  /// Text tool: tapped an existing text, or an empty spot.
  final void Function(TextItem? item, Offset at) onText;
  final void Function(String url) onWebLink;

  /// Space covered by floating bars.
  final EdgeInsets padding;

  @override
  State<EditorCanvas> createState() => EditorCanvasState();
}

class EditorCanvasState extends State<EditorCanvas> with SingleTickerProviderStateMixin {
  EditorController get c => widget.controller;

  Size _view = Size.zero;
  double _scale = 1, _fit = 1;
  Offset _offset = Offset.zero;
  String? _pageId;
  int _pageIndex = 0;

  final Map<int, Offset> _touches = {};
  int? _pointer; // the pointer that is drawing
  bool _penDown = false;
  _Action _action = _Action.none;
  DateTime _downAt = DateTime(0);
  Offset _downView = Offset.zero;
  double _travel = 0;
  Offset _drag = Offset.zero; // total view movement of this gesture
  double _pinch = 1;
  DateTime _lastTap = DateTime(0);
  VelocityTracker? _speed;

  final _live = ValueNotifier(0);
  final List<double> _points = [];
  bool _pressure = false;
  ShapeItem? _shape;
  Offset _start = Offset.zero, _last = Offset.zero;
  Timer? _hold;
  List<Item>? _beforeErase;
  Sim? _sim;
  Rect _selBox = Rect.zero;

  late final AnimationController _anim =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 260))..addListener(_tick);
  Offset _fromOffset = Offset.zero, _toOffset = Offset.zero;
  double _fromScale = 1, _toScale = 1;

  void _tick() {
    final t = Curves.easeOutCubic.transform(_anim.value);
    setState(() {
      _offset = Offset.lerp(_fromOffset, _toOffset, t)!;
      _scale = _fromScale + (_toScale - _fromScale) * t;
    });
  }

  void _glide(Offset to, double scale) {
    _toScale = scale;
    _toOffset = _clamp(to, scale);
    if (MediaQuery.disableAnimationsOf(context)) {
      setState(() {
        _offset = _toOffset;
        _scale = scale;
      });
      return;
    }
    _fromOffset = _offset;
    _fromScale = _scale;
    _anim.forward(from: 0);
  }

  @override
  void initState() {
    super.initState();
    c.addListener(_changed);
  }

  @override
  void dispose() {
    c.removeListener(_changed);
    _hold?.cancel();
    _anim.dispose();
    _live.dispose();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    if (_pageId != c.page.id && !_view.isEmpty) {
      final forward = c.index >= _pageIndex;
      _resetView();
      final rest = _offset;
      _offset += Offset(forward ? _view.width * .6 : -_view.width * .6, 0);
      _glide(rest, _scale);
    }
    setState(() {});
  }

  // View

  Size get _page => c.page.size;
  Rect get _room => widget.padding.deflateRect(Offset.zero & _view);

  void _resetView() {
    _anim.stop();
    _cancel();
    _pageId = c.page.id;
    _pageIndex = c.index;
    final room = _room;
    final whole = min((room.width - 24) / _page.width, (room.height - 24) / _page.height);
    // On a short landscape phone a whole page would be unreadable.
    final wide = (room.width - 24) / _page.width;
    _fit = max(.02, whole);
    _scale = _view.height < 500 ? min(wide, whole * 2.5) : _fit;
    _offset = _clamp(Offset.zero, _scale);
  }

  Offset _clamp(Offset o, double scale) {
    final room = _room.deflate(12);
    double axis(double v, double lo, double hi, double size) =>
        size <= hi - lo ? lo + (hi - lo - size) / 2 : v.clamp(hi - size, lo);
    return Offset(axis(o.dx, room.left, room.right, _page.width * scale),
        axis(o.dy, room.top, room.bottom, _page.height * scale));
  }

  Offset _toPage(Offset v) => (v - _offset) / _scale;

  void _zoomAt(Offset focus, double scale, {bool animate = true}) {
    final s = scale.clamp(_fit * .8, _fit * 12);
    final o = focus - (focus - _offset) / _scale * s;
    if (animate) {
      _glide(o, s);
    } else {
      setState(() {
        _offset = o;
        _scale = s;
      });
    }
  }

  // Pointers

  void _down(PointerDownEvent e) {
    _anim.stop();
    if (e.kind == PointerDeviceKind.touch) {
      // A palm resting on the glass while the pen is writing.
      if (_penDown) return;
      _touches[e.pointer] = e.localPosition;
      if (_touches.length == 2) {
        // A second finger means zoom, unless a real stroke is under way.
        if (_pointer != null) {
          final young = DateTime.now().difference(_downAt).inMilliseconds < 250;
          if (!young && _travel > 40) return;
          _cancel();
        }
        _beginView(e.localPosition);
        return;
      }
      if (_touches.length > 2) return;
      final selecting = c.tool == Tool.lasso || c.tool == Tool.text;
      if (c.tool == Tool.hand || (!c.fingerDraws && !selecting)) {
        _beginView(e.localPosition);
        return;
      }
    } else {
      _penDown = true;
      _cancel();
      _touches.clear();
      if (c.tool == Tool.hand) {
        _touches[e.pointer] = e.localPosition;
        _beginView(e.localPosition);
        return;
      }
    }
    _pointer = e.pointer;
    c.busy = true;
    _downAt = DateTime.now();
    _downView = e.localPosition;
    _travel = 0;
    _beginTool(e);
  }

  void _beginView(Offset at) {
    _action = _Action.view;
    _downAt = DateTime.now();
    _downView = at;
    _travel = 0;
    _drag = Offset.zero;
    _pinch = 1;
    _speed = VelocityTracker.withKind(PointerDeviceKind.touch);
  }

  double _force(PointerEvent e) {
    final range = e.pressureMax - e.pressureMin;
    return range <= 0 ? .5 : ((e.pressure - e.pressureMin) / range).clamp(.02, 1.0);
  }

  void _beginTool(PointerDownEvent e) {
    final p = _toPage(e.localPosition);
    _start = _last = p;
    final eraserEnd = e.kind == PointerDeviceKind.invertedStylus || e.buttons & kPrimaryStylusButton != 0;
    final tool = eraserEnd ? Tool.eraser : c.tool;
    switch (tool) {
      case Tool.pen || Tool.marker:
        _action = _Action.ink;
        _pressure = e.kind == PointerDeviceKind.stylus && e.pressureMax > e.pressureMin;
        _points
          ..clear()
          ..addAll([p.dx, p.dy, _force(e)]);
        _armHold();
      case Tool.eraser:
        _action = _Action.erase;
        _beforeErase = c.items;
        _erase(p);
      case Tool.shape:
        _action = _Action.shape;
      case Tool.text:
        _action = _Action.tap;
      case Tool.lasso:
        _action = _Action.lasso;
        if (c.selection.isNotEmpty) {
          _selBox = selectionBox(c.selection);
          final reach = 26 / _scale;
          if ((p - _selBox.bottomRight).distance < reach) {
            _action = _Action.resize;
          } else if ((p - rotateHandle(_selBox, _scale)).distance < reach) {
            _action = _Action.rotate;
          } else if (_selBox.contains(p)) {
            _action = _Action.move;
          }
        }
        if (_action == _Action.lasso) {
          _points
            ..clear()
            ..addAll([p.dx, p.dy]);
        }
      case Tool.hand:
        _action = _Action.none;
    }
    _live.value++;
  }

  void _armHold() {
    _hold?.cancel();
    if (!c.store.flag('holdShape', or: true)) return;
    _hold = Timer(const Duration(milliseconds: 550), () {
      if (_action != _Action.ink || _travel < 30) return;
      final s = recognizeShape(_stroke());
      if (s == null) return;
      HapticFeedback.selectionClick();
      _shape = s;
      _live.value++;
    });
  }

  Stroke _stroke() => Stroke(Float32List.fromList(_points),
      tool: c.ink, color: c.color, width: c.width, pressure: _pressure);

  void _move(PointerMoveEvent e) {
    if (e.pointer == _pointer) {
      _travel = max(_travel, (e.localPosition - _downView).distance);
      // Keeps a pinch smooth when a second finger joins this one.
      if (_touches.containsKey(e.pointer)) _touches[e.pointer] = e.localPosition;
      final p = _toPage(e.localPosition);
      final lifted = _sim == null;
      switch (_action) {
        case _Action.ink:
          if (_shape != null) break;
          if ((p - _last).distance * _scale < .7) break;
          _points.addAll([p.dx, p.dy, _force(e)]);
          _last = p;
          _armHold();
        case _Action.erase:
          _erase(p);
        case _Action.lasso:
          _points.addAll([p.dx, p.dy]);
        case _Action.shape:
          _shape = _travel < 6 ? null : _drawnShape(p);
        case _Action.move:
          _sim = Sim(_selBox.center, move: p - _start);
        case _Action.resize:
          final base = (_selBox.bottomRight - _selBox.topLeft).distance;
          // Grow from the far corner, so the grabbed corner follows the pen.
          _sim = Sim(_selBox.topLeft,
              scale: ((p - _selBox.topLeft).distance / max(base, 1)).clamp(.05, 20));
        case _Action.rotate:
          var a = (p - _selBox.center).direction + pi / 2;
          final snap = (a / (pi / 4)).round() * pi / 4;
          if ((a - snap).abs() < .06) a = snap;
          _sim = Sim(_selBox.center, angle: a);
        case _Action.tap || _Action.none || _Action.view:
          break;
      }
      // Rebuild once so the page stops drawing what is now being dragged.
      if (lifted && _sim != null) setState(() {});
      _live.value++;
      return;
    }
    final old = _touches[e.pointer];
    if (old == null || _action != _Action.view) return;
    _speed?.addPosition(e.timeStamp, e.localPosition);
    final ids = _touches.keys.take(2).toList();
    if (!ids.contains(e.pointer)) return;
    if (ids.length == 1) {
      _touches[e.pointer] = e.localPosition;
      _pan(e.localPosition - old);
      return;
    }
    final other = _touches[ids.firstWhere((i) => i != e.pointer)]!;
    final f0 = (old + other) / 2, f1 = (e.localPosition + other) / 2;
    final d0 = max(10.0, (old - other).distance), d1 = max(10.0, (e.localPosition - other).distance);
    _touches[e.pointer] = e.localPosition;
    _pinch *= d1 / d0;
    _pan(f1 - f0);
    // A little slack keeps a two-finger swipe from wobbling the zoom.
    if ((_pinch - 1).abs() > .08 || _scale != _fit) _zoomAt(f1, _scale * d1 / d0, animate: false);
  }

  void _pan(Offset d) {
    _drag += d;
    _travel = max(_travel, _drag.distance);
    setState(() => _offset += d);
  }

  ShapeItem _drawnShape(Offset p) {
    final line = c.shape == ShapeKind.line || c.shape == ShapeKind.arrow;
    var end = line ? snapAngle(_start, p) : p;
    if (!line) {
      // Close to a square or circle: make it exact.
      final d = p - _start, m = max(d.dx.abs(), d.dy.abs());
      if ((d.dx.abs() - d.dy.abs()).abs() < 14 / _scale) end = _start + Offset(m * d.dx.sign, m * d.dy.sign);
    }
    return ShapeItem.drag(_start, end, kind: c.shape, color: c.color, width: c.width, filled: c.filled);
  }

  void _erase(Offset p) {
    final next = c.erased(_last, p);
    _last = p;
    if (next != null) c.preview(next);
  }

  void _up(PointerUpEvent e) {
    if (e.kind != PointerDeviceKind.touch) _penDown = false;
    if (e.pointer == _pointer) {
      _touches.remove(e.pointer);
      _finishTool(e);
      return;
    }
    if (_touches.remove(e.pointer) == null || _action != _Action.view) return;
    if (_touches.isEmpty) {
      _endView(e.localPosition);
    }
  }

  void _endView(Offset at) {
    _action = _Action.none;
    final quick = DateTime.now().difference(_downAt).inMilliseconds < 350;
    if (_travel < 12 && quick && (_pinch - 1).abs() < .05) {
      _tap(at);
      return;
    }
    final width = _page.width * _scale;
    final fits = width <= _view.width + 1;
    final overshoot = fits ? _drag.dx : _offset.dx - _clamp(_offset, _scale).dx;
    if ((_pinch - 1).abs() < .15 && overshoot.abs() > 70 && _drag.dx.abs() > _drag.dy.abs() * 1.3) {
      final before = c.page.id;
      overshoot < 0 ? c.next() : c.previous();
      if (c.page.id != before) return;
    }
    final v = _speed?.getVelocity().pixelsPerSecond ?? Offset.zero;
    _glide(_offset + (_pinch == 1 ? v * .14 : Offset.zero), max(_scale, _fit));
  }

  Future<void> _tap(Offset at) async {
    _glide(_offset, max(_scale, _fit));
    final now = DateTime.now();
    if (now.difference(_lastTap).inMilliseconds < 300) {
      _lastTap = DateTime(0);
      _zoomAt(at, _scale > _fit * 1.2 ? _fit : _fit * 2.2);
      return;
    }
    _lastTap = now;
    if (c.tool != Tool.hand) return;
    try {
      final url = await c.follow(_toPage(at));
      if (url != null && mounted) widget.onWebLink(url);
    } catch (e) {
      debugPrint('Link failed: $e');
    }
  }

  void _finishTool(PointerEvent e) {
    _hold?.cancel();
    final p = _toPage(e.localPosition);
    final action = _action, shape = _shape, sim = _sim;
    final before = _beforeErase;
    _pointer = null;
    _action = _Action.none;
    _shape = null;
    _sim = null;
    _beforeErase = null;
    c.busy = false;
    switch (action) {
      case _Action.ink:
        c.add(shape ?? _stroke());
      case _Action.erase:
        if (before != null && !identical(before, c.items)) c.commit(c.items, from: before);
      case _Action.shape:
        if (shape != null) c.add(shape);
      case _Action.tap:
        if (_travel < 14) {
          final hit = c.items.reversed.whereType<TextItem>().where((t) => t.hit(p, 6)).firstOrNull;
          widget.onText(hit, p);
        }
      case _Action.lasso:
        if (_travel < 10) {
          final hit = c.items.reversed.where((i) => i.hit(p, 14 / _scale)).firstOrNull;
          c.select({?hit});
        } else {
          final path = _lassoPath();
          c.select({for (final i in c.items) if (i.insideLasso(path)) i});
        }
      case _Action.move || _Action.resize || _Action.rotate:
        if (_travel >= 6 && sim != null) {
          c.mapSelection((i) => i.transform(sim));
        } else if (action == _Action.move && c.selection.length == 1 && c.selection.first is TextItem) {
          widget.onText(c.selection.first as TextItem, p);
        }
      case _Action.none || _Action.view:
        break;
    }
    _points.clear();
    _live.value++;
    if (sim != null) setState(() {});
  }

  /// Drops whatever is in progress and puts the page back.
  void _cancel() {
    _hold?.cancel();
    final undoErase = _beforeErase;
    _pointer = null;
    _action = _Action.none;
    _shape = null;
    _sim = null;
    _beforeErase = null;
    _points.clear();
    c.busy = false;
    _live.value++;
    if (undoErase != null) c.preview(undoErase);
  }

  void _cancelled(PointerCancelEvent e) {
    if (e.kind != PointerDeviceKind.touch) _penDown = false;
    _touches.remove(e.pointer);
    if (e.pointer == _pointer || _touches.isEmpty) {
      _cancel();
      setState(() {});
      _glide(_offset, max(_scale, _fit));
    }
  }

  Path _lassoPath() => Path()
    ..addPolygon([for (var i = 0; i < _points.length; i += 2) Offset(_points[i], _points[i + 1])], true);

  void _signal(PointerSignalEvent e) {
    if (e is PointerScrollEvent) {
      if (HardwareKeyboard.instance.isControlPressed || HardwareKeyboard.instance.isMetaPressed) {
        _zoomAt(e.localPosition, _scale * exp(-e.scrollDelta.dy / 300), animate: false);
      } else {
        setState(() => _offset = _clamp(_offset - e.scrollDelta, _scale));
      }
    }
  }

  /// Centre of what is visible, for placing new objects.
  Offset get visibleCenter {
    final p = _toPage(_room.center);
    return Offset(p.dx.clamp(0, _page.width), p.dy.clamp(0, _page.height));
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      if (box.biggest != _view || _pageId == null) {
        _view = box.biggest;
        _resetView();
      }
      final page = c.page;
      final m = Matrix4.identity()
        ..translateByDouble(_offset.dx, _offset.dy, 0, 1)
        ..scaleByDouble(_scale, _scale, 1, 1);
      Widget layer(Widget child) => Positioned(
          left: 0,
          top: 0,
          width: page.size.width,
          height: page.size.height,
          child: Transform(transform: m, child: RepaintBoundary(child: child)));
      return Semantics(
        label: 'Page ${c.index + 1} of ${c.book.pages.length}. '
            '${page.text.isEmpty ? 'Drawing area' : page.text}',
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: _down,
          onPointerMove: _move,
          onPointerUp: _up,
          onPointerCancel: _cancelled,
          onPointerSignal: _signal,
          child: ClipRect(
            child: Stack(clipBehavior: Clip.none, children: [
              layer(DecoratedBox(
                decoration: BoxDecoration(boxShadow: [
                  BoxShadow(color: Colors.black.withValues(alpha: .16), blurRadius: 18 / _fit, offset: Offset(0, 5 / _fit))
                ]),
                child: CustomPaint(
                  isComplex: true,
                  size: page.size,
                  painter: PagePainter(
                      page: page,
                      items: c.items,
                      accent: Color(c.book.color),
                      weekStart: c.book.weekStart,
                      images: c.images,
                      hidden: _sim == null ? const {} : c.selection),
                ),
              )),
              layer(CustomPaint(size: page.size, painter: _LivePainter(this))),
            ]),
          ),
        ),
      );
    });
  }
}

Rect selectionBox(Set<Item> s) =>
    s.map((i) => i.bounds).reduce((a, b) => a.expandToInclude(b)).inflate(8);

Offset rotateHandle(Rect box, double scale) => box.topCenter - Offset(0, 34 / scale);

class _LivePainter extends CustomPainter {
  _LivePainter(this.s) : super(repaint: s._live);
  final EditorCanvasState s;

  @override
  void paint(Canvas canvas, Size size) {
    final c = s.c, k = 1 / s._scale;
    final guide = Paint()
      ..color = const Color(0xFF1D6FD8)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6 * k;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    if (s._shape != null) {
      paintItem(canvas, s._shape!);
    } else if (s._action == _Action.ink && s._points.isNotEmpty) {
      final st = s._stroke();
      final p = Paint()
        ..color = Color(st.color).withValues(
            alpha: switch (st.tool) { InkTool.highlighter => c.page.dark ? .38 : .45, InkTool.pencil => .72, _ => 1 });
      canvas.drawPath(strokePath(st, complete: false), p);
    }
    canvas.restore();
    if (s._action == _Action.lasso && s._points.length > 4) {
      final path = s._lassoPath();
      canvas.drawPath(path, Paint()..color = guide.color.withValues(alpha: .08));
      canvas.drawPath(dashed(path, dash: 8 * k, gap: 6 * k), guide);
    }
    if (s._action == _Action.erase) {
      canvas.drawCircle(s._last, c.width / 2, Paint()..color = const Color(0x33788580));
      canvas.drawCircle(s._last, c.width / 2, guide..color = const Color(0xFF788580));
    }
    if (c.tool == Tool.hand) {
      for (final i in c.items) {
        if (i.link != null) {
          canvas.drawPath(dashed(Path()..addRect(i.bounds.inflate(4)), dash: 6 * k, gap: 5 * k), guide);
        }
      }
    }
    if (c.selection.isEmpty) return;
    final box = selectionBox(c.selection);
    final sim = s._sim;
    canvas.save();
    if (sim != null) {
      for (final i in c.selection) {
        paintItem(canvas, i.transform(sim), dark: c.page.dark, images: c.images);
      }
      final o = sim.center + sim.move;
      canvas.translate(o.dx, o.dy);
      canvas.rotate(sim.angle);
      canvas.scale(sim.scale);
      canvas.translate(-sim.center.dx, -sim.center.dy);
    }
    canvas.drawPath(dashed(Path()..addRect(box), dash: 7 * k, gap: 5 * k), guide);
    final knob = rotateHandle(box, s._scale);
    canvas.drawLine(box.topCenter, knob, guide);
    for (final p in [knob, box.bottomRight]) {
      canvas.drawCircle(p, 9 * k, Paint()..color = Colors.white);
      canvas.drawCircle(p, 6.5 * k, Paint()..color = guide.color);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_LivePainter old) => true;
}
