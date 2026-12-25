import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkavo/editor_controller.dart';
import 'package:inkavo/ink.dart';
import 'package:inkavo/model.dart';
import 'package:inkavo/share.dart';
import 'package:inkavo/store.dart';
import 'package:inkavo/templates.dart';

import 'harness.dart';

Stroke stroke(List<Offset> pts, {double width = 4}) => Stroke(
    Float32List.fromList([for (final p in pts) ...[p.dx, p.dy, .5]]),
    tool: InkTool.pen,
    color: 0xFF112233,
    width: width);

List<Offset> along(Offset a, Offset b, int n) => [for (var i = 0; i <= n; i++) Offset.lerp(a, b, i / n)!];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ink', () {
    test('erasing the middle leaves two pieces', () {
      final s = stroke([const Offset(0, 0), const Offset(100, 0)]);
      final parts = erasePart(s, const Offset(50, -20), const Offset(50, 20), 10)!;
      expect(parts, hasLength(2));
      expect(parts.first.bounds.right, lessThan(45));
      expect(parts.last.bounds.left, greaterThan(55));
      expect(erasePart(s, const Offset(50, 200), const Offset(60, 200), 10), isNull);
    });

    test('rough shapes become clean ones, scribbles stay', () {
      final circle = stroke([
        for (var i = 0; i <= 40; i++) Offset(200 + 80 * cos(i * pi / 20), 200 + 82 * sin(i * pi / 20) + (i % 3)),
      ]);
      expect(recognizeShape(circle)!.kind, ShapeKind.ellipse);
      const a = Offset(10, 10), b = Offset(210, 14), c = Offset(208, 150), d = Offset(12, 148);
      expect(recognizeShape(stroke([...along(a, b, 9), ...along(b, c, 9), ...along(c, d, 9), ...along(d, a, 9)]))!.kind,
          ShapeKind.rect);
      final line = recognizeShape(stroke(along(const Offset(0, 0), const Offset(200, 5), 20)))!;
      expect(line.kind, ShapeKind.line);
      expect(line.h.abs(), lessThan(.01), reason: 'nearly level lines snap level');
      expect(recognizeShape(stroke([for (var i = 0; i < 40; i++) Offset(i * 5.0, i.isEven ? 0 : 90)])), isNull);
    });

    test('move, scale and rotate keep geometry', () {
      final s = stroke([const Offset(0, 0), const Offset(10, 0)]);
      final t = s.transform(const Sim(Offset.zero, angle: pi / 2, scale: 2));
      expect((t.at(1) - const Offset(0, 20)).distance, lessThan(.001));
      expect(t.width, 8);
    });
  });

  group('files', () {
    test('every kind of object survives saving', () {
      final store = tempStore();
      final page = PageMeta(template: Template.grid);
      final b = Notebook(title: 'T', pages: [page]);
      final target = newId();
      store.savePage(b, page, [
        stroke([const Offset(1.5, 2), const Offset(30, 40)]).withLink('page:$target'),
        ShapeItem.drag(const Offset(0, 0), const Offset(-50, 30), kind: ShapeKind.arrow, color: 1, width: 3),
        TextItem.at(const Offset(20, 20), 300, text: 'سلام hello', size: 30, color: 2, font: 'Caveat', bold: true),
        ImageItem.at(const Offset(5, 5), const Size(10, 20), 'abc.png'),
        StickerItem.at(const Offset(5, 5), const Size(10, 20), 'star', color: 9).withLink('https://example.com'),
      ]);
      final again = Store(store.root)..reload();
      final read = again.loadPage(again.book(b.id)!, page);
      expect(read.map((i) => i.runtimeType), [Stroke, ShapeItem, TextItem, ImageItem, StickerItem]);
      expect(read.first.link, 'page:$target');
      expect((read[1] as ShapeItem).w, -50);
      expect(read.last.link, 'https://example.com');
      expect(again.books(query: 'HELLO'), hasLength(1));
    });

    test('damaged files are kept aside and do not hide other notebooks', () {
      final store = tempStore();
      final a = Notebook(title: 'A', pages: [PageMeta()]), b = Notebook(title: 'B', pages: [PageMeta()]);
      store
        ..saveBook(a)
        ..saveBook(b);
      final f = File('${store.bookDir(a.id).path}/notebook.json')..writeAsStringSync('{oops');
      store.reload();
      expect(store.books().map((b) => b.title), ['B']);
      expect(File('${f.path}.damaged').existsSync(), isTrue);
    });

    test('hostile values are refused', () {
      expect(() => Notebook.fromJson({'id': '../../x', 'pages': [PageMeta().toJson()]}), throwsFormatException);
      expect(Item.fromJson({'t': 'i', 'a': '../../secret.png'}), isNull);
      expect(Item.fromJson({'t': 's', 'p': 'nope'}), isNull);
      expect(cleanLink('javascript:alert(1)'), isNull);
      expect(cleanLink('file:///etc/passwd'), isNull);
      expect(cleanLink('intent://x#Intent;end'), isNull);
      expect(cleanLink('example.com/a'), 'https://example.com/a');
    });

    test('trash empties after 30 days, folders give their books back', () {
      final store = tempStore();
      final old = Notebook(title: 'old', pages: [PageMeta()], trashed: DateTime.now().subtract(const Duration(days: 31)));
      final f = Folder(name: 'F');
      final kept = Notebook(title: 'kept', folder: f.id, pages: [PageMeta()]);
      store
        ..saveFolder(f)
        ..saveBook(old)
        ..saveBook(kept)
        ..set('welcomed', true)
        ..load();
      expect(store.books(trash: true), isEmpty);
      expect(store.books(), isEmpty);
      store.deleteFolder(store.folders[f.id]!);
      expect(store.books().single.title, 'kept');
    });

    test('backup restores, keeps newer work and ignores foreign paths', () async {
      final store = tempStore();
      final page = PageMeta(), b = Notebook(title: 'Mine', pages: [page]);
      store.savePage(b, page, [stroke([Offset.zero, const Offset(9, 9)])]);
      final zip = '${store.root.path}/out.zip';
      await writeBackup(store.root.path, zip);

      final other = tempStore();
      expect(await restoreBackup(other, zip), 1);
      expect(other.loadPage(other.book(b.id)!, page), hasLength(1));
      expect(await restoreBackup(other, zip), 0);

      final evil = Archive()
        ..addFile(ArchiveFile.string('../escaped.json', '{}'))
        ..addFile(ArchiveFile.string('notebooks/a/../../../escaped.json', '{}'));
      final bad = File('${store.root.path}/bad.zip')..writeAsBytesSync(ZipEncoder().encode(evil));
      await expectLater(restoreBackup(other, bad.path), throwsFormatException);
      expect(File('${other.root.parent.path}/escaped.json').existsSync(), isFalse);
      expect(other.books(), hasLength(1));
    });

    test('export names are safe', () {
      expect(fileName('a/b:c?', 'pdf'), 'a b c.pdf');
      expect(fileName('..', 'pdf'), 'Inkavo.pdf');
    });
  });

  group('planner', () {
    for (final year in [2024, 2026, 2027]) {
      for (final start in [DateTime.monday, DateTime.sunday]) {
        test('$year starting on $start: every day exists and every in-year link lands', () {
          final pages = plannerPages(year, start, 0xFFFFFFFF);
          final keys = {for (final p in pages) plannerKey(p.template, p.date!)};
          expect(keys, hasLength(pages.length));
          expect(pages.where((p) => p.template == Template.plannerDay), hasLength(year == 2024 ? 366 : 365));
          for (final p in pages) {
            final zones = paintTemplate(null, p, accent: const Color(0xFF0F5C4A), weekStart: start);
            expect(zones, isNotEmpty);
            for (final z in zones) {
              if (z.key.contains(':$year-')) expect(keys, contains(z.key), reason: '${p.template} ${p.date}');
            }
          }
        });
      }
    }

    test('ISO week numbers', () {
      expect(weekNumber(DateTime.utc(2027, 1, 1)), 53);
      expect(weekNumber(DateTime.utc(2027, 1, 4)), 1);
      expect(weekNumber(DateTime.utc(2024, 12, 30)), 1);
    });
  });

  group('editor', () {
    EditorController make(Store store, {int pages = 1}) {
      final b = Notebook(title: 'N', pages: [for (var i = 0; i < pages; i++) PageMeta(template: Template.lined)]);
      store.saveBook(b);
      return EditorController(store, b);
    }

    test('undo and redo', () {
      final c = make(tempStore());
      c.add(stroke([Offset.zero, const Offset(5, 5)]));
      c.undo();
      expect(c.items, isEmpty);
      c.redo();
      expect(c.items, hasLength(1));
      c.dispose();
    });

    test('changing page saves; the next page after a used last page is new', () {
      final store = tempStore(), c = make(store);
      c.next();
      expect(c.book.pages, hasLength(1), reason: 'an empty last page is not followed by another');
      c.add(stroke([Offset.zero, const Offset(5, 5)]));
      c.next();
      expect(c.index, 1);
      expect(c.items, isEmpty);
      expect(store.loadPage(c.book, c.book.pages.first), hasLength(1));
      c.previous();
      expect(c.items, hasLength(1));
      c.dispose();
    });

    test('page links follow the page, not its number', () async {
      final c = make(tempStore(), pages: 3);
      final target = c.book.pages[1];
      c.add(StickerItem.at(const Offset(100, 100), const Size(80, 80), 'star', color: 1).withLink('page:${target.id}'));
      c.movePage(1, 2);
      expect(await c.follow(const Offset(100, 100)), isNull);
      expect(c.page, target);
      c.dispose();
    });

    test('deleting the open page shows a neighbour', () {
      final c = make(tempStore(), pages: 2);
      c.goTo(1);
      c.deletePage(1);
      expect(c.index, 0);
      c.deletePage(0);
      expect(c.book.pages, hasLength(1));
      c.dispose();
    });

    test('copy, paste and delete a selection', () {
      final c = make(tempStore());
      final s = stroke([Offset.zero, const Offset(5, 5)]);
      c.add(s);
      c.select({s});
      c.copySelection();
      c.paste();
      expect(c.items, hasLength(2));
      expect(c.selection.single, isNot(same(s)));
      c.deleteSelection();
      expect(c.items, [s]);
      c.dispose();
    });
  });

  test('the last page and tool settings are remembered', () {
    final store = tempStore();
    final b = Notebook(title: 'N', pages: [PageMeta(), PageMeta()]);
    store.saveBook(b);
    EditorController(store, b)
      ..setTool(Tool.pen)
      ..width = 9
      ..goTo(1)
      ..dispose();
    final again = Store(store.root)..load();
    expect(again.book(b.id)!.lastPage, 1);
    expect(again.settings['width.pen'], 9);
  });

  test('an interrupted restore gets its old copy back', () {
    final store = tempStore();
    final b = Notebook(title: 'Safe', pages: [PageMeta()]);
    store
      ..saveBook(b)
      ..set('welcomed', true);
    store.bookDir(b.id).renameSync('${store.bookDir(b.id).path}.old');
    store.load();
    expect(store.books().single.title, 'Safe');
  });

  test('settings of the wrong type fall back', () {
    final store = tempStore();
    File('${store.root.path}/settings.json').writeAsStringSync(jsonEncode({'fingerDraw': 'x', 'width.pen': 'y', 'color': 'z', 'welcomed': true}));
    store.load();
    expect(store.flag('fingerDraw', or: true), isTrue);
    final b = Notebook(title: 'N', pages: [PageMeta()]);
    final c = EditorController(store, b)..setTool(Tool.pen);
    expect(c.width, 4.5);
    expect(c.color, inkColors.first);
    c.dispose();
  });
}
