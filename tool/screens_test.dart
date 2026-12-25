// Draws the store screenshots with real app screens and sample notes:
//   flutter test tool/screens_test.dart --update-goldens
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkavo/editor_canvas.dart';
import 'package:inkavo/editor_controller.dart';
import 'package:inkavo/main.dart';
import 'package:inkavo/model.dart';
import 'package:inkavo/store.dart';

import '../test/harness.dart';

const ink = 0xFF14221F, blue = 0xFF1D4E9E, green = 0xFF1E7B4F, red = 0xFFC0332B;

TextItem hand(double x, double y, String s, {double size = 40, int color = blue, bool bold = false}) =>
    TextItem.at(Offset(x, y), 900, text: s, size: size, color: color, font: 'Caveat', bold: bold);

Stroke curve(Offset Function(double t) f, {InkTool tool = InkTool.pen, int color = ink, double width = 4, int n = 60}) => Stroke(
    Float32List.fromList([for (var i = 0; i <= n; i++) ...[f(i / n).dx, f(i / n).dy, .35 + .4 * sin(i / n * pi)]]),
    tool: tool,
    color: color,
    width: width,
    pressure: true);

Stroke mark(double x1, double x2, double y, int color) =>
    curve((t) => Offset(x1 + (x2 - x1) * t, y + 2 * sin(t * 7)), tool: InkTool.highlighter, color: color, width: 34);

List<Item> leafNotes() {
  Offset leaf(double t, double side) => Offset(690 + side * 115 * sin(t * pi) * (1 - t * .25), 860 - t * 330);
  return [
    mark(130, 520, 118, 0xFFFFE14D),
    hand(130, 84, 'How a leaf makes food', size: 62, color: ink, bold: true),
    hand(130, 194, 'Light + water + carbon dioxide'),
    hand(130, 238, 'turns into sugar and oxygen'),
    mark(128, 370, 390, 0xFF9BE58B),
    hand(130, 370, 'Chlorophyll', color: green, bold: true),
    hand(300, 370, ' is the green part', color: ink),
    hand(130, 458, '1. Light hits the leaf', color: ink),
    hand(130, 502, '2. Roots send water up', color: ink),
    hand(130, 546, '3. Air enters small holes', color: ink),
    curve((t) => leaf(t, -1), tool: InkTool.brush, color: green, width: 11),
    curve((t) => leaf(t, 1), tool: InkTool.brush, color: green, width: 11),
    curve((t) => Offset(690 + 8 * sin(t * 4), 960 - t * 400), tool: InkTool.brush, color: green, width: 8),
    for (var i = 0; i < 5; i++)
      for (final s in [-1.0, 1.0])
        curve((t) => Offset(690 + s * t * (76 - i * 9), 800 - i * 48 - t * 40), color: 0xFF5BA878, width: 4),
    StickerItem.at(const Offset(870, 470), const Size(130, 130), 'sun', color: 0xFFF7B32B),
    ShapeItem.drag(const Offset(835, 540), const Offset(765, 610), kind: ShapeKind.arrow, color: 0xFFE07A1F, width: 6),
    hand(790, 860, 'water', color: blue),
    ShapeItem.drag(const Offset(780, 900), const Offset(712, 930), kind: ShapeKind.arrow, color: blue, width: 5),
    StickerItem.at(const Offset(285, 800), const Size(310, 310), 'note', color: 0xFFFFE27A),
    hand(150, 690, 'Ask in class:', color: red, bold: true),
    hand(150, 742, 'why do leaves\nturn red?', color: ink),
    curve((t) => Offset(300 + 188 * cos(t * 6.6 - 2), 1120 + 58 * sin(t * 6.6 - 2)), color: red, width: 5),
    hand(152, 1094, 'Test on Friday!', size: 50, color: red, bold: true),
  ];
}

List<Item> dayNotes() => [
      hand(144, 330, 'Gym', color: green),
      hand(144, 460, 'Design review'),
      mark(140, 400, 610, 0xFFFFE14D),
      hand(144, 584, 'Lunch with Sana', color: ink),
      hand(144, 832, 'Library', color: ink),
      hand(144, 1083, 'Call home', color: red),
      hand(542, 238, 'Finish the slides', color: ink),
      hand(542, 290, 'Book train tickets', color: ink),
      hand(542, 342, 'Water the plants', color: ink),
      for (final (i, s) in ['Send invoice', 'Buy printer paper', 'Return books', 'Plan the weekend'].indexed)
        hand(526, 474.0 + i * 50, s, color: ink),
      for (var i = 0; i < 2; i++)
        curve((t) => t < .35 ? Offset(484 + t * 26, 494.0 + i * 50 + t * 34) : Offset(493 + (t - .35) * 34, 506.0 + i * 50 - (t - .35) * 44),
            color: green, width: 5),
      StickerItem.at(const Offset(556, 1050), const Size(120, 104), 'cup', color: 0xFF8A5A3C),
      hand(640, 1010, 'New cafe near the\nstation is lovely', color: 0xFF7A3E9D),
      StickerItem.at(const Offset(690, 1240), const Size(360, 80), 'tape', color: 0xFFF2A7B5),
      hand(560, 1216, 'one good thing: rain!', color: ink),
    ];

Store demo() {
  final s = tempStore();
  final study = Folder(name: 'Study', color: 0xFF2C7DA0), home = Folder(name: 'Home', color: 0xFFD9668B);
  s
    ..saveFolder(study)
    ..saveFolder(home);
  Notebook book(String title, int cover, int color, int pages, int minutes, {String? folder, bool fav = false}) {
    final b = Notebook(
        title: title, cover: cover, color: color, folder: folder, favorite: fav,
        pages: [for (var i = 0; i < pages; i++) PageMeta(template: Template.dotted, paper: 0xFFFFFFFF)]);
    s.saveBook(b);
    b.updated = DateTime.now().subtract(Duration(minutes: minutes));
    s.saveBook(b, touch: false);
    return b;
  }

  final leaf = book('Biology', 1, 0xFF0F5C4A, 24, 0, fav: true);
  s.savePage(leaf, leaf.pages.first, leafNotes());
  book('Travel journal', 4, 0xFF2C7DA0, 38, 190);
  book('Recipes', 5, 0xFFB3392F, 17, 1500);
  book('Sketches', 2, 0xFFE39A1B, 52, 3000);
  book('Dream log', 6, 0xFF6B3F7C, 9, 5000);
  book('Physics', 0, 0xFF1F3A6E, 12, 90, folder: study.id);
  book('Garden plan', 0, 0xFF5B7B3A, 6, 9000, folder: home.id);
  final plan = s.addPlanner(title: '2027 planner', year: 2027, color: 0xFF1F3A6E, cover: 3);
  s.savePage(plan, plan.pages.firstWhere((p) => p.template == Template.plannerDay && p.date == DateTime.utc(2027, 3, 18)), dayNotes());
  return s;
}

void main() {
  setUpAll(loadFonts);

  Future<Store> app(WidgetTester t, Size size, {double dpr = 2.75, bool dark = false}) async {
    t.view.physicalSize = size * dpr;
    t.view.devicePixelRatio = dpr;
    addTearDown(t.view.reset);
    final s = demo();
    if (dark) s.settings['theme'] = 'dark';
    await t.pumpWidget(InkavoApp(store: s));
    await t.pumpAndSettle();
    return s;
  }

  Future<void> shot(WidgetTester t, String name) =>
      expectLater(find.byType(MaterialApp), matchesGoldenFile('../store/screenshots/$name.png'));

  Future<EditorController> open(WidgetTester t, String title) async {
    await t.tap(find.bySemanticsLabel('Open $title'));
    await t.pumpAndSettle();
    return t.widget<EditorCanvas>(find.byType(EditorCanvas)).controller;
  }

  Future<void> close(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 2));
  }

  void both(String name, Future<void> Function(WidgetTester t) go) {
    for (final (kind, size, dpr) in [('phone', const Size(1080 / 2.75, 1920 / 2.75), 2.75), ('tablet', const Size(1200, 750), 1.6),
      ('iphone', const Size(430, 932), 3.0), ('ipad', const Size(1032, 1376), 2.0)]) {
      testWidgets('$kind $name', (t) async {
        debugDisableShadows = false;
        await app(t, size, dpr: dpr, dark: name.contains('dark'));
        await go(t);
        await shot(t, '${kind}_$name');
        await close(t);
        debugDisableShadows = true;
      });
    }
  }

  both('1_shelf', (t) async {});
  both('2_notes', (t) async {
    (await open(t, 'Biology')).setTool(Tool.pen);
    await t.pumpAndSettle();
  });
  both('3_day', (t) async {
    final c = await open(t, '2027 planner');
    c.goTo(c.book.pages.indexWhere((p) => p.template == Template.plannerDay && p.date == DateTime.utc(2027, 3, 18)));
    await t.pumpAndSettle();
  });
  both('4_month', (t) async {
    final c = await open(t, '2027 planner');
    c.goTo(c.book.pages.indexWhere((p) => p.template == Template.plannerMonth && p.date!.month == 3));
    await t.pumpAndSettle();
  });
  both('5_create', (t) async {
    await t.tap(find.text('New'));
    await t.pumpAndSettle();
    await t.tap(find.text('Notebook'));
    await t.pumpAndSettle();
  });
  both('6_shelf_dark', (t) async {});
  both('7_year', (t) async {
    await open(t, '2027 planner');
  });
  both('8_stickers', (t) async {
    await open(t, 'Biology');
    await t.dragUntilVisible(find.byTooltip('Add sticker'), find.byTooltip('Eraser'), const Offset(-80, 0));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Add sticker'));
    await t.pumpAndSettle();
  });
}
