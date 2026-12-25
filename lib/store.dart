import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Offset;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:path/path.dart' as p;

import 'model.dart';
import 'templates.dart';

/// Everything the app keeps. Plain JSON files under [root]; one folder per
/// notebook, one file per page, so a damaged file can never take the rest down.
class Store extends ChangeNotifier {
  Store(this.root);
  final Directory root;

  final Map<String, Notebook> _books = {};
  final Map<String, Folder> folders = {};
  Json settings = {};

  Directory get booksDir => Directory(p.join(root.path, 'notebooks'));
  Directory bookDir(String id) => Directory(p.join(booksDir.path, id));
  File _bookFile(String id) => File(p.join(bookDir(id).path, 'notebook.json'));
  File _pageFile(String book, String page) =>
      File(p.join(bookDir(book).path, 'pages', '$page.json'));
  File assetFile(String book, String asset) =>
      File(p.join(bookDir(book).path, 'assets', asset));
  File get _foldersFile => File(p.join(root.path, 'folders.json'));
  File get _settingsFile => File(p.join(root.path, 'settings.json'));

  void load() {
    booksDir.createSync(recursive: true);
    final saved = _read(_settingsFile);
    settings = saved is Json ? saved : {};
    _finishRestore();
    reload();
    _purgeTrash();
    if (settings['welcomed'] != true) {
      set('welcomed', true);
      if (_books.isEmpty) addWelcome();
    }
  }

  /// A restore that was cut off leaves the previous copy as `<id>.old`.
  void _finishRestore() {
    for (final d in booksDir.listSync().whereType<Directory>()) {
      if (!d.path.endsWith('.old')) continue;
      final target = Directory(d.path.substring(0, d.path.length - 4));
      target.existsSync() ? d.deleteSync(recursive: true) : d.renameSync(target.path);
    }
  }

  void reload() {
    _books.clear();
    folders.clear();
    final f = _read(_foldersFile);
    if (f is List) {
      for (final j in f) {
        try {
          final folder = Folder.fromJson((j as Map).cast());
          folders[folder.id] = folder;
        } catch (_) {}
      }
    }
    for (final folder in folders.values) {
      if (_isCyclic(folder)) folder.parent = null;
    }
    for (final d in booksDir.listSync().whereType<Directory>()) {
      final id = p.basename(d.path);
      final j = _read(_bookFile(id));
      if (j is! Json) continue;
      try {
        final b = Notebook.fromJson(j);
        if (b.id == id) _books[id] = b;
      } catch (e) {
        debugPrint('Skipped notebook $id: $e');
      }
    }
    _notify();
  }

  bool _isCyclic(Folder f) {
    final seen = {f.id};
    for (var c = folders[f.parent]; c != null; c = folders[c.parent]) {
      if (!seen.add(c.id)) return true;
    }
    return false;
  }

  /// Screens save while they are being removed; listeners must wait a frame then.
  void _notify() {
    final scheduler = SchedulerBinding.instance;
    if (scheduler.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      scheduler.addPostFrameCallback((_) => notifyListeners());
    } else {
      notifyListeners();
    }
  }

  Object? _read(File f) {
    if (!f.existsSync()) return null;
    try {
      return jsonDecode(f.readAsStringSync());
    } catch (e) {
      // Never overwrite something unreadable: keep it beside the new file.
      try {
        f.renameSync('${f.path}.damaged');
      } catch (_) {}
      debugPrint('Unreadable ${f.path}: $e');
      return null;
    }
  }

  void _write(File f, Object? json) {
    f.parent.createSync(recursive: true);
    final tmp = File('${f.path}.tmp')
      ..writeAsStringSync(jsonEncode(json), flush: true);
    tmp.renameSync(f.path);
  }

  // Settings

  void set(String key, Object? value) {
    settings[key] = value;
    saveSettings();
    _notify();
  }

  void saveSettings() => _write(_settingsFile, settings);

  bool flag(String key, {bool or = false}) =>
      settings[key] is bool ? settings[key] as bool : or;

  // Notebooks

  Notebook? book(String id) => _books[id];

  /// [folder] null lists the top level unless [everywhere] is set.
  List<Notebook> books(
      {String? folder,
      bool everywhere = false,
      bool favorites = false,
      bool trash = false,
      String query = ''}) {
    final q = query.trim().toLowerCase();
    final list = _books.values.where((b) {
      if ((b.trashed != null) != trash) return false;
      if (favorites && !b.favorite) return false;
      if (q.isNotEmpty) {
        return b.title.toLowerCase().contains(q) || hits(b, q).isNotEmpty;
      }
      if (trash || favorites || everywhere) return true;
      final at = folders.containsKey(b.folder) ? b.folder : null;
      return at == folder;
    }).toList();
    final byName = settings['sort'] == 'name';
    return list
      ..sort((a, b) => byName
          ? a.title.toLowerCase().compareTo(b.title.toLowerCase())
          : b.updated.compareTo(a.updated));
  }

  /// Page indexes whose typed text contains [q] (already lower-case).
  List<int> hits(Notebook b, String q) => [
        for (var i = 0; i < b.pages.length; i++)
          if (b.pages[i].text.toLowerCase().contains(q)) i
      ];

  void saveBook(Notebook b, {bool touch = true}) {
    if (touch) b.updated = DateTime.now();
    _books[b.id] = b;
    _write(_bookFile(b.id), b.toJson());
    _notify();
  }

  void trash(Notebook b) {
    b.trashed = DateTime.now();
    saveBook(b, touch: false);
  }

  void restore(Notebook b) {
    b.trashed = null;
    if (!folders.containsKey(b.folder)) b.folder = null;
    saveBook(b, touch: false);
  }

  void deleteForever(Notebook b) {
    _books.remove(b.id);
    final d = bookDir(b.id);
    if (d.existsSync()) d.deleteSync(recursive: true);
    _notify();
  }

  void _purgeTrash() {
    final limit = DateTime.now().subtract(const Duration(days: 30));
    _books.values
        .where((b) => b.trashed != null && b.trashed!.isBefore(limit))
        .toList()
        .forEach(deleteForever);
  }

  Notebook duplicate(Notebook b) {
    final copy = Notebook.fromJson({
      ...b.toJson(),
      'id': newId(),
      'title': '${b.title} copy',
    });
    for (final sub in ['pages', 'assets']) {
      final from = Directory(p.join(bookDir(b.id).path, sub));
      if (!from.existsSync()) continue;
      final to = Directory(p.join(bookDir(copy.id).path, sub))
        ..createSync(recursive: true);
      for (final f in from.listSync().whereType<File>()) {
        f.copySync(p.join(to.path, p.basename(f.path)));
      }
    }
    saveBook(copy);
    return copy;
  }

  // Folders

  List<Folder> subfolders(String? parent) => folders.values
      .where((f) => (folders.containsKey(f.parent) ? f.parent : null) == parent)
      .toList()
    ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  void saveFolder(Folder f) {
    folders[f.id] = f;
    _saveFolders();
  }

  /// Removes the folder; what was inside moves up one level.
  void deleteFolder(Folder f) {
    for (final s in subfolders(f.id)) {
      s.parent = f.parent;
    }
    for (final b in _books.values.where((b) => b.folder == f.id).toList()) {
      b.folder = f.parent;
      saveBook(b, touch: false);
    }
    folders.remove(f.id);
    _saveFolders();
  }

  void _saveFolders() {
    _write(_foldersFile, [for (final f in folders.values) f.toJson()]);
    _notify();
  }

  // Pages

  List<Item> loadPage(Notebook b, PageMeta page) {
    final j = _read(_pageFile(b.id, page.id));
    if (j is! List) return [];
    return [for (final o in j) ?Item.fromJson(o)];
  }

  void savePage(Notebook b, PageMeta page, List<Item> items) {
    _write(_pageFile(b.id, page.id), [for (final i in items) i.toJson()]);
    page.used = items.isNotEmpty;
    page.text = items.whereType<TextItem>().map((t) => t.text).join('\n');
    saveBook(b);
  }

  PageMeta duplicatePage(Notebook b, PageMeta page) {
    final copy = page.duplicate();
    final f = _pageFile(b.id, page.id);
    if (f.existsSync()) f.copySync(_pageFile(b.id, copy.id).path);
    b.pages.insert(b.pages.indexOf(page) + 1, copy);
    saveBook(b);
    return copy;
  }

  void deletePage(Notebook b, PageMeta page) {
    if (b.pages.length == 1) return;
    b.pages.remove(page);
    b.lastPage = b.lastPage.clamp(0, b.pages.length - 1);
    final f = _pageFile(b.id, page.id);
    if (f.existsSync()) f.deleteSync();
    saveBook(b);
  }

  /// Streams a picked file into the notebook and returns its asset name.
  Future<String> addAsset(String book, Stream<List<int>> data, String ext) async {
    final name = '${newId()}.${ext.toLowerCase()}';
    if (!assetPattern.hasMatch(name)) throw const FormatException('bad file type');
    final f = assetFile(book, name)..parent.createSync(recursive: true);
    try {
      final sink = f.openWrite();
      await sink.addStream(data);
      await sink.close();
    } catch (_) {
      if (f.existsSync()) f.deleteSync();
      rethrow;
    }
    return name;
  }

  Notebook addPlanner(
      {required String title,
      required int year,
      required int color,
      required int cover,
      int paper = 0xFFFFFFFF,
      int weekStart = DateTime.monday,
      String? folder}) {
    final b = Notebook(
        title: title,
        folder: folder,
        color: color,
        cover: cover,
        weekStart: weekStart,
        pages: plannerPages(year, weekStart, paper));
    saveBook(b);
    return b;
  }

  void addWelcome() {
    final page = PageMeta(template: Template.dotted);
    final b = Notebook(title: 'Start here', cover: 3, color: 0xFF0F5C4A, pages: [
      page,
      PageMeta(template: Template.lined),
      PageMeta(template: Template.checklist),
    ]);
    const ink = 0xFF14221F, green = 0xFF0F5C4A;
    TextItem text(double y, String s,
            {double size = 34, String font = 'Figtree', bool bold = false, int color = ink, double x = 130}) =>
        TextItem.at(Offset(x, y), 760,
            text: s, size: size, color: color, font: font, bold: bold);
    savePage(b, page, [
      text(110, 'Write on this page.', size: 74, font: 'Bricolage Grotesque', bold: true, color: green, x: 90),
      text(215, 'It is yours. Erase it when you are done.', size: 46, font: 'Caveat', x: 92),
      for (final (i, s) in const [
        'Two fingers zoom and move the page.',
        'Swipe with two fingers to turn it. Swiping past the last page adds a new one.',
        'Draw a circle, a box or a line and hold still. It snaps into shape.',
        'Circle anything with the lasso to move, resize, recolour or link it.',
        'Tap links with the hand tool, like the dates in a planner.',
        'Nothing leaves this device unless you share it. Make a backup from Settings.',
      ].indexed) ...[
        ShapeItem.drag(Offset(92, 366.0 + i * 130), Offset(108, 382.0 + i * 130),
            kind: ShapeKind.ellipse, color: 0xFFF4B400, width: 8, filled: true),
        text(350.0 + i * 130, s),
      ],
    ]);
  }
}
