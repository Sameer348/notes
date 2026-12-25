import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkavo/editor_canvas.dart';
import 'package:inkavo/editor_screen.dart';
import 'package:inkavo/main.dart';
import 'package:inkavo/model.dart';
import 'package:inkavo/settings_screen.dart';
import 'package:inkavo/store.dart';

import 'harness.dart';

Future<Store> start(WidgetTester t, {Size size = const Size(390, 844), bool welcome = true, double text = 1}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  t.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearAllTestValues);
  final store = tempStore(welcome: welcome);
  await t.pumpWidget(InkavoApp(store: store));
  await t.pumpAndSettle();
  return store;
}

/// Leaves the editor so that its pending save runs and no timer is left.
Future<void> leave(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 2));
}

void main() {
  setUpAll(loadFonts);

  testWidgets('quick note: draw, leave, find the ink again', (t) async {
    final store = await start(t);
    await t.tap(find.byTooltip('Quick note'));
    await t.pumpAndSettle();
    await t.drag(find.byType(EditorCanvas), const Offset(80, 40));
    await t.pump(); // leave before the timed save runs
    await t.pageBack();
    await t.pumpAndSettle();
    final b = store.books().first;
    expect(store.loadPage(b, b.pages.first).single, isA<Stroke>());
    await leave(t);
  });

  testWidgets('two fingers zoom without leaving ink', (t) async {
    final store = await start(t, welcome: false);
    await t.tap(find.byTooltip('Quick note'));
    await t.pumpAndSettle();
    final mid = t.getCenter(find.byType(EditorCanvas));
    final a = await t.startGesture(mid - const Offset(30, 0), pointer: 1);
    final b = await t.startGesture(mid + const Offset(30, 0), pointer: 2);
    for (var i = 0; i < 5; i++) {
      await a.moveBy(const Offset(-12, 0));
      await b.moveBy(const Offset(12, 0));
    }
    await a.up();
    await b.up();
    await t.pumpAndSettle();
    final c = t.widget<EditorCanvas>(find.byType(EditorCanvas)).controller;
    expect(c.items, isEmpty);
    expect(store.books(), hasLength(1));
    await leave(t);
  });

  testWidgets('a resting palm is ignored while the pen writes', (t) async {
    await start(t, welcome: false);
    await t.tap(find.byTooltip('Quick note'));
    await t.pumpAndSettle();
    final mid = t.getCenter(find.byType(EditorCanvas));
    final pen = await t.startGesture(mid, pointer: 1, kind: PointerDeviceKind.stylus);
    await pen.moveBy(const Offset(20, 0));
    final palm = await t.startGesture(mid + const Offset(90, 120), pointer: 2);
    await palm.moveBy(const Offset(5, 5));
    await pen.moveBy(const Offset(40, 0));
    await pen.up();
    await palm.up();
    await t.pumpAndSettle();
    expect(t.widget<EditorCanvas>(find.byType(EditorCanvas)).controller.items, hasLength(1));
    await leave(t);
  });

  testWidgets('make a planner and jump through a month tab', (t) async {
    final store = await start(t, welcome: false);
    await t.tap(find.text('New'));
    await t.pumpAndSettle();
    await t.tap(find.text('Planner'));
    await t.pumpAndSettle();
    await t.tap(find.text('Create planner'));
    await t.pumpAndSettle();
    final c = t.widget<EditorCanvas>(find.byType(EditorCanvas)).controller;
    expect(store.books().single.pages.length, greaterThan(400));
    expect(c.page.template, Template.plannerYear);
    // The March tab on the right edge of the fitted page.
    final box = t.getRect(find.byType(EditorCanvas));
    final scale = [(box.width - 24) / 1000, (box.height - 24) / 1414].reduce((a, b) => a < b ? a : b);
    final origin = box.center - Offset(500 * scale, 707 * scale);
    await t.tapAt(origin + Offset(975, 60 + 2.5 * (1414 - 120) / 12) * scale);
    await t.pumpAndSettle();
    expect(c.page.template, Template.plannerMonth);
    expect(c.page.date!.month, 3);
    await leave(t);
  });

  testWidgets('type text, then edit it from the selection', (t) async {
    await start(t, welcome: false);
    await t.tap(find.byTooltip('Quick note'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Text'));
    await t.pumpAndSettle();
    await t.tapAt(t.getCenter(find.byType(EditorCanvas)));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'Buy seeds');
    await t.tap(find.text('Place text'));
    await t.pumpAndSettle();
    final c = t.widget<EditorCanvas>(find.byType(EditorCanvas)).controller;
    expect((c.items.single as TextItem).text, 'Buy seeds');
    await t.tap(find.byTooltip('Edit text'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'Buy tulips');
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect((c.items.single as TextItem).text, 'Buy tulips');
    await leave(t);
  });

  testWidgets('trash and undo', (t) async {
    final store = await start(t);
    await t.tap(find.byTooltip('Options for Start here'));
    await t.pumpAndSettle();
    await t.tap(find.text('Move to trash'));
    await t.pumpAndSettle();
    expect(store.books(), isEmpty);
    await t.tap(find.text('Undo'));
    await t.pumpAndSettle();
    expect(store.books(), hasLength(1));
  });

  testWidgets('privacy policy and terms open inside the app', (t) async {
    await start(t);
    await t.tap(find.byTooltip('More'));
    await t.pumpAndSettle();
    await t.tap(find.text('Settings and backup'));
    await t.pumpAndSettle();
    for (final title in ['Privacy policy', 'Terms of use']) {
      await t.scrollUntilVisible(find.text(title), 200, scrollable: find.byType(Scrollable).first);
      await t.tap(find.text(title));
      await t.pumpAndSettle();
      expect(find.byType(LegalScreen), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
    }
  });

  // Small phone, big text, tablet, landscape: nothing may overflow.
  for (final (name, size, text) in [
    ('small phone, 200% text', const Size(320, 568), 2.0),
    ('landscape phone', const Size(844, 390), 1.0),
    ('tablet', const Size(1180, 820), 1.3),
  ]) {
    testWidgets('screens fit: $name', (t) async {
      final handle = t.ensureSemantics();
      final store = await start(t, size: size, text: text);
      store.saveFolder(Folder(name: 'University of a long name'));
      await t.pumpAndSettle();
      await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
      await t.tap(find.text('New'));
      await t.pumpAndSettle();
      await t.tap(find.text('Notebook'));
      await t.pumpAndSettle();
      await t.tap(find.text('Create notebook'));
      await t.pumpAndSettle();
      expect(find.byType(EditorScreen), findsOneWidget);
      for (final tool in ['Pen', 'Highlighter', 'Eraser', 'Lasso', 'Shapes']) {
        await t.ensureVisible(find.byTooltip(tool));
        await t.tap(find.byTooltip(tool));
        await t.pumpAndSettle();
      }
      await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
      await t.tap(find.textContaining('Page 1 of'));
      await t.pumpAndSettle();
      expect(find.text('Add page'), findsOneWidget);
      handle.dispose();
      await leave(t);
    });
  }
}
