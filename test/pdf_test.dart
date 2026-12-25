import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkavo/editor_controller.dart';
import 'package:inkavo/model.dart';
import 'package:inkavo/page_painter.dart';
import 'package:inkavo/share.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'harness.dart';

/// Page 1: a red block and a link to page 2. Page 2 is empty.
Future<List<int>> samplePdf() {
  final doc = pw.Document();
  const format = PdfPageFormat(200, 300);
  doc.addPage(pw.Page(
      pageFormat: format,
      build: (_) => pw.FullPage(
          ignoreMargins: true,
          child: pw.Align(
              alignment: pw.Alignment.topLeft,
              child: pw.Link(destination: 'two', child: pw.Container(width: 100, height: 100, color: PdfColors.red))))));
  doc.addPage(pw.Page(pageFormat: format, build: (_) => pw.Anchor(name: 'two', child: pw.SizedBox(width: 10, height: 10))));
  return doc.save();
}

Future<int> pixel(ui.Image i, int x, int y) async =>
    (await i.toByteData())!.getUint32((y * i.width + x) * 4); // RGBA

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'), (_) async => Directory.systemTemp.path);

  testWidgets('a PDF is imported, shown, linked and exported with ink', (t) async {
    await t.runAsync(() async {
      final store = tempStore();
      final bytes = await samplePdf();
      final b = await importPdf(store, Stream.value(bytes), 'Doc');
      expect(b.pages, hasLength(2));
      expect(b.pages.first.size.height, closeTo(1500, 1));

      final images = PageImages(store, b.id);
      await images.prepare(b.pages.first, const []);
      final shown = images.pdf(b.pages.first.pdf!, 1, thumb: false)!;
      expect(await pixel(shown, 100, 100), 0xF44336FF, reason: 'red block');
      images.dispose();

      final c = EditorController(store, b);
      expect(c.tool, Tool.hand);
      expect(await c.follow(const ui.Offset(900, 1400)), isNull);
      expect(c.index, 0);
      await c.follow(const ui.Offset(200, 200));
      expect(c.index, 1, reason: 'the link leads to page 2');
      c.add(StickerItem.at(const ui.Offset(500, 750), const ui.Size(400, 400), 'note', color: 0xFF00FF00));
      c.dispose();

      final out = await buildPdf(store, b, b.pages);
      final again = await importPdf(store, Stream.value(out), 'Again');
      expect(again.pages, hasLength(2));
      final check = PageImages(store, again.id);
      await check.prepare(again.pages[1], const []);
      final px = await pixel(check.pdf(again.pages[1].pdf!, 2, thumb: false)!, 900, 1350);
      expect(px >> 16 & 0xFF, greaterThan(200), reason: 'green note is in the export');
      expect(px >> 24 & 0xFF, lessThan(80));
      check.dispose();
    });
  });

  testWidgets('a broken PDF leaves nothing behind', (t) async {
    await t.runAsync(() async {
      final store = tempStore();
      await expectLater(importPdf(store, Stream.value([1, 2, 3]), 'Bad'), throwsA(anything));
      expect(store.books(), isEmpty);
      expect(Directory(store.booksDir.path).listSync(), isEmpty);
    });
  });
}
