import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart';

import 'ink.dart';
import 'model.dart';
import 'page_painter.dart';
import 'store.dart';
import 'templates.dart';

enum Tool { hand, pen, marker, eraser, lasso, shape, text }

const inkColors = [
  0xFF14221F, 0xFF1D4E9E, 0xFFC0332B, 0xFF1E7B4F, 0xFF7A3E9D, 0xFFE07A1F, 0xFFF2F5F4 //
];
const markerColors = [0xFFFFE14D, 0xFF9BE58B, 0xFFFF9EBB, 0xFF8FD3FF, 0xFFFFBE73, 0xFFC9B2FF];

class EditorController extends ChangeNotifier {
  EditorController(this.store, this.book, {int? page})
      : images = PageImages(store, book.id) {
    _openedAt;
    index = (page ?? book.lastPage).clamp(0, book.pages.length - 1);
    items = store.loadPage(book, this.page);
    if (this.page.template.isPlanner || this.page.pdf != null) tool = Tool.hand;
  }

  final Store store;
  final Notebook book;
  final PageImages images;

  late int index;
  late List<Item> items;
  final List<List<Item>> _undo = [], _redo = [];
  Timer? _saveTimer;
  bool _dirty = false, _prefsDirty = false;
  late final int _openedAt = book.lastPage;

  /// While a finger or pen is down, saving waits so ink never stutters.
  bool busy = false;

  Tool tool = Tool.pen;
  Set<Item> selection = {};

  /// Kept across pages and notebooks, for copy and paste.
  static List<Item> clipboard = [];
  static String? _clipboardBook;

  PageMeta get page => book.pages[index];
  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;
  bool get canPaste =>
      clipboard.isNotEmpty &&
      (_clipboardBook == book.id || clipboard.any((i) => i is! ImageItem));

  // Tool settings, remembered between sessions.

  T _pref<T>(String key, T fallback) {
    final v = store.settings[key];
    return v is T ? v : fallback;
  }

  void _setPref(String key, Object value) {
    // Written with the next flush: a slider changes this many times a second.
    store.settings[key] = value;
    _prefsDirty = true;
    notifyListeners();
  }

  InkTool get ink => tool == Tool.marker
      ? InkTool.highlighter
      : InkTool.values.firstWhere((t) => t.name == _pref('ink', 'pen') && t != InkTool.highlighter,
          orElse: () => InkTool.pen);
  set ink(InkTool t) => _setPref('ink', t.name);

  int get color => tool == Tool.marker
      ? _pref('markerColor', markerColors.first)
      : _pref('color', page.dark ? inkColors.last : inkColors.first);
  set color(int c) => _setPref(tool == Tool.marker ? 'markerColor' : 'color', c);

  static const widths = {
    Tool.pen: (1.5, 24.0, 4.5),
    Tool.marker: (10.0, 70.0, 30.0),
    Tool.eraser: (8.0, 90.0, 28.0),
    Tool.shape: (1.5, 24.0, 4.0),
  };
  double get width {
    final (lo, hi, def) = widths[tool] ?? widths[Tool.pen]!;
    final v = store.settings['width.${tool.name}'];
    return v is num ? v.toDouble().clamp(lo, hi) : def;
  }

  set width(double w) => _setPref('width.${tool.name}', w);

  bool get wholeStroke => _pref('eraseWhole', false);
  set wholeStroke(bool v) => _setPref('eraseWhole', v);

  ShapeKind get shape => ShapeKind.values
      .firstWhere((s) => s.name == _pref('shape', 'rect'), orElse: () => ShapeKind.rect);
  set shape(ShapeKind s) => _setPref('shape', s.name);
  bool get filled => _pref('shapeFill', false);
  set filled(bool v) => _setPref('shapeFill', v);

  bool get fingerDraws => store.flag('fingerDraw', or: true);

  void setTool(Tool t) {
    tool = t;
    if (t != Tool.lasso) selection = {};
    notifyListeners();
  }

  // Editing

  void commit(List<Item> next, {List<Item>? from}) {
    _undo.add(from ?? items);
    if (_undo.length > 100) _undo.removeAt(0);
    _redo.clear();
    items = List.unmodifiable(next);
    _changed();
  }

  /// Live change that is not yet an undo step (erasing in progress).
  void preview(List<Item> next) {
    items = next;
    notifyListeners();
  }

  void _changed() {
    _dirty = true;
    _scheduleSave();
    notifyListeners();
  }

  void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 900), () => busy ? _scheduleSave() : flush());
  }

  /// Set when the last save failed (storage full, for example).
  bool saveFailed = false;
  bool _leaving = false;

  void flush() {
    _saveTimer?.cancel();
    if (!_dirty && !_prefsDirty) return;
    final before = saveFailed;
    try {
      if (_prefsDirty) store.saveSettings();
      _prefsDirty = false;
      if (_dirty) store.savePage(book, page, items);
      _dirty = false;
      saveFailed = false;
    } catch (e) {
      debugPrint('Save failed: $e');
      saveFailed = true;
      _saveTimer = Timer(const Duration(seconds: 5), flush);
    }
    if (before != saveFailed && !_leaving) notifyListeners();
  }

  void undo() => _step(_undo, _redo);
  void redo() => _step(_redo, _undo);
  void _step(List<List<Item>> from, List<List<Item>> to) {
    if (from.isEmpty) return;
    to.add(items);
    items = from.removeLast();
    selection = {};
    _changed();
  }

  void add(Item item, {bool select = false}) {
    commit([...items, item]);
    if (select) {
      tool = Tool.lasso;
      selection = {item};
      notifyListeners();
    }
  }

  void replaceItem(Item old, Item next) {
    commit([for (final i in items) identical(i, old) ? next : i]);
    if (selection.contains(old)) selection = {next};
    notifyListeners();
  }

  /// Applies [f] to every selected object as one undo step.
  void mapSelection(Item Function(Item) f) {
    final next = <Item>{};
    final list = [
      for (final i in items)
        if (selection.contains(i)) (() {
          final n = f(i);
          next.add(n);
          return n;
        })() else i
    ];
    selection = next;
    commit(list);
  }

  void select(Set<Item> s) {
    selection = s;
    notifyListeners();
  }

  void deleteSelection() {
    final gone = selection;
    selection = {};
    commit([for (final i in items) if (!gone.contains(i)) i]);
  }

  void copySelection() {
    clipboard = [for (final i in items) if (selection.contains(i)) i];
    _clipboardBook = book.id;
    notifyListeners();
  }

  void paste() {
    final sim = Sim(Offset.zero, move: const Offset(36, 36));
    final fresh = [
      for (final i in clipboard)
        if (_clipboardBook == book.id || i is! ImageItem)
          () {
            // A page link means nothing inside another notebook.
            final foreign = _clipboardBook != book.id && (i.link?.startsWith('page:') ?? false);
            final moved = i.transform(sim);
            return foreign ? moved.withLink(null) : moved;
          }()
    ];
    if (fresh.isEmpty) return;
    clipboard = fresh;
    _clipboardBook = book.id;
    tool = Tool.lasso;
    selection = fresh.toSet();
    commit([...items, ...fresh]);
  }

  void arrange({required bool front}) {
    final picked = [for (final i in items) if (selection.contains(i)) i];
    final rest = [for (final i in items) if (!selection.contains(i)) i];
    commit(front ? [...rest, ...picked] : [...picked, ...rest]);
  }

  /// Returns the page after rubbing along a→b, or null when nothing changed.
  List<Item>? erased(Offset a, Offset b) {
    final r = width / 2;
    var touched = false;
    final out = <Item>[];
    for (final i in items) {
      if (i is Stroke) {
        if (wholeStroke) {
          if (i.hit(a, r) || i.hit(b, r) || i.hit((a + b) / 2, r)) {
            touched = true;
            continue;
          }
        } else {
          final pieces = erasePart(i, a, b, r);
          if (pieces != null) {
            touched = true;
            out.addAll(pieces);
            continue;
          }
        }
      } else if (i is ShapeItem && wholeStroke && i.hit(b, r)) {
        touched = true;
        continue;
      }
      out.add(i);
    }
    return touched ? out : null;
  }

  // Pages

  void goTo(int i) {
    if (i < 0 || i >= book.pages.length || i == index) return;
    flush();
    index = i;
    _open();
  }

  void _open() {
    selection = {};
    _undo.clear();
    _redo.clear();
    _dirty = false;
    images.unpin();
    items = store.loadPage(book, page);
    book.lastPage = index;
    notifyListeners();
  }

  /// Past the last page a new sheet is added, except in planners and PDFs.
  void next() {
    if (index < book.pages.length - 1) return goTo(index + 1);
    if (!page.template.isPlanner && page.pdf == null && (page.used || items.isNotEmpty)) {
      addPage();
    }
  }

  void previous() => goTo(index - 1);

  void addPage({int? after, PageMeta? like}) {
    flush();
    final at = (after ?? index) + 1;
    book.pages.insert(at, (like ?? page).blankCopy());
    store.saveBook(book);
    index = at;
    _open();
  }

  void duplicatePage(int i) {
    flush();
    store.duplicatePage(book, book.pages[i]);
    index = i + 1;
    _open();
  }

  void deletePage(int i) {
    if (book.pages.length == 1) return;
    flush();
    final current = page;
    store.deletePage(book, book.pages[i]);
    final kept = book.pages.indexOf(current);
    index = kept >= 0 ? kept : i.clamp(0, book.pages.length - 1);
    if (kept < 0) _open();
    notifyListeners();
  }

  void movePage(int i, int to) {
    if (to < 0 || to >= book.pages.length) return;
    final current = page;
    book.pages.insert(to, book.pages.removeAt(i));
    index = book.pages.indexOf(current);
    store.saveBook(book);
    notifyListeners();
  }

  void updatePage(PageMeta p, void Function(PageMeta) change) {
    change(p);
    store.saveBook(book);
    notifyListeners();
  }

  // Links

  late List<LinkZone> _zones;
  PageMeta? _zonesFor;
  Template? _zonesTemplate;
  List<LinkZone> get plannerZones {
    if (_zonesFor != page || _zonesTemplate != page.template) {
      _zonesFor = page;
      _zonesTemplate = page.template;
      _zones = page.template.isPlanner
          ? paintTemplate(null, page, accent: Color(book.color), weekStart: book.weekStart)
          : const [];
    }
    return _zones;
  }

  /// Follows whatever link is under [p]. Returns a web address for the caller
  /// to confirm and open; page links are followed here.
  Future<String?> follow(Offset p) async {
    for (final i in items.reversed) {
      final link = i.link;
      if (link == null || !i.hit(p, 10)) continue;
      if (!link.startsWith('page:')) return link;
      final to = book.pages.indexWhere((x) => x.id == link.substring(5));
      if (to >= 0) goTo(to);
      return null;
    }
    for (final z in plannerZones) {
      if (!z.rect.contains(p)) continue;
      final to = book.pages.indexWhere((x) => x.date != null && plannerKey(x.template, x.date!) == z.key);
      if (to >= 0) goTo(to);
      return null;
    }
    final here = page, pdf = here.pdf;
    if (pdf == null) return null;
    final doc = await images.doc(pdf);
    if (here.pdfPage > doc.pages.length) return null;
    final pdfPage = doc.pages[here.pdfPage - 1];
    final k = here.size.width / pdfPage.width;
    final x = p.dx / k, y = pdfPage.height - p.dy / k;
    for (final l in await pdfPage.loadLinks(compact: true, enableAutoLinkDetection: false)) {
      if (!l.rects.any((r) => r.containsXy(x, y, margin: 3))) continue;
      if (l.url != null) return cleanLink('${l.url}');
      final target = l.dest?.pageNumber;
      final to = book.pages.indexWhere((x) => x.pdf == pdf && x.pdfPage == target);
      if (to >= 0 && page == here) goTo(to);
      return null;
    }
    return null;
  }

  @override
  void dispose() {
    _leaving = true;
    flush();
    _saveTimer?.cancel();
    if (index != _openedAt) {
      book.lastPage = index;
      try {
        store.saveBook(book, touch: false);
      } catch (e) {
        debugPrint('Last page not saved: $e');
      }
    }
    images.dispose();
    super.dispose();
  }
}
