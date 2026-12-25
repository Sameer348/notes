import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:archive/archive_io.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart' as pw show PdfPageFormat;
import 'package:pdf/widgets.dart' as pw;
import 'package:pdfrx/pdfrx.dart' show PdfDocument, pdfrxFlutterInitialize;
import 'package:share_plus/share_plus.dart';

import 'model.dart';
import 'page_painter.dart';
import 'store.dart';

/// A file name that every system accepts.
String fileName(String title, String ext) {
  final clean = title.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  final short = clean.length > 60 ? clean.substring(0, 60).trim() : clean;
  return '${short.isEmpty || short.startsWith('.') ? 'Inkavo' : short}.$ext';
}

Future<File> _outFile(String name) async {
  final dir = Directory(p.join((await getTemporaryDirectory()).path, 'share'));
  // Old exports are private notes too; do not let them pile up.
  if (dir.existsSync()) dir.deleteSync(recursive: true);
  dir.createSync(recursive: true);
  return File(p.join(dir.path, name));
}

Future<void> shareFile(BuildContext context, File f, String mime) async {
  // iPad needs to know where the share sheet should point.
  final box = context.findRenderObject() as RenderBox?;
  final origin = box != null && box.hasSize
      ? box.localToGlobal(box.size.center(Offset.zero)) & const Size(1, 1)
      : null;
  await SharePlus.instance.share(ShareParams(files: [XFile(f.path, mimeType: mime)], sharePositionOrigin: origin));
}

PagePainter _painter(Notebook b, PageMeta page, List<Item> items, PageImages images) => PagePainter(
    page: page, items: items, accent: Color(b.color), weekStart: b.weekStart, images: images);

Future<File> exportPng(Store store, Notebook b, PageMeta page) async {
  final images = PageImages(store, b.id);
  try {
    final items = store.loadPage(b, page);
    await images.prepare(page, items);
    final image = await renderPage(_painter(b, page, items, images), 2000);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    final f = await _outFile(fileName(b.title, 'png'));
    return f..writeAsBytesSync(data!.buffer.asUint8List());
  } finally {
    images.dispose();
  }
}

/// Bytes of a PDF with [pages] exactly as they look on screen.
Future<Uint8List> buildPdf(Store store, Notebook b, List<PageMeta> pages,
    {void Function(double)? onProgress}) async {
  final images = PageImages(store, b.id);
  final doc = pw.Document(title: b.title, creator: 'Inkavo');
  try {
    for (final (i, page) in pages.indexed) {
      final items = store.loadPage(b, page);
      await images.prepare(page, items);
      final image = await renderPage(_painter(b, page, items, images), 1600);
      final w = image.width, h = image.height;
      final raw = (await image.toByteData())!;
      image.dispose();
      final jpg = await _jpg(raw, w, h);
      doc.addPage(pw.Page(
          pageFormat: pw.PdfPageFormat(595.28, 595.28 * h / w),
          build: (_) => pw.FullPage(ignoreMargins: true, child: pw.Image(pw.MemoryImage(jpg), fit: pw.BoxFit.fill))));
      onProgress?.call((i + 1) / pages.length);
    }
    return await doc.save();
  } finally {
    images.dispose();
  }
}

Future<Uint8List> _jpg(ByteData raw, int w, int h) {
  final data = TransferableTypedData.fromList([raw]);
  return Isolate.run(() => img.encodeJpg(
      img.Image.fromBytes(width: w, height: h, bytes: data.materialize(), numChannels: 4),
      quality: 90));
}

Future<File> exportPdf(Store store, Notebook b, List<PageMeta> pages, {void Function(double)? onProgress}) async {
  final bytes = await buildPdf(store, b, pages, onProgress: onProgress);
  final f = await _outFile(fileName(b.title, 'pdf'));
  return f..writeAsBytesSync(bytes);
}

/// Copies a PDF into a new notebook, one page per PDF page.
Future<Notebook> importPdf(Store store, Stream<List<int>> data, String title,
    {String? folder, int color = 0xFF1F3A6E, int cover = 7}) async {
  final id = newId();
  try {
    final asset = await store.addAsset(id, data, 'pdf');
    await pdfrxFlutterInitialize();
    final doc = await PdfDocument.openFile(store.assetFile(id, asset).path);
    try {
      if (doc.pages.isEmpty) throw const FormatException('empty PDF');
      final b = Notebook(id: id, title: title, folder: folder, color: color, cover: cover, pages: [
        for (final page in doc.pages)
          PageMeta(
              pdf: asset,
              pdfPage: page.pageNumber,
              size: Size(pageW, (pageW * page.height / page.width).clamp(50, 10000)))
      ]);
      store.saveBook(b);
      return b;
    } finally {
      await doc.dispose();
    }
  } catch (_) {
    final dir = store.bookDir(id);
    if (dir.existsSync()) dir.deleteSync(recursive: true);
    rethrow;
  }
}

// Backup: one zip with every notebook. The user decides where it goes.

final _backupEntry = RegExp(
    r'^(folders\.json|notebooks/[a-z0-9]{1,64}/(notebook\.json|pages/[a-z0-9]{1,64}\.json|assets/[a-z0-9]{1,64}\.[a-z0-9]{1,5}))$');

Future<File> exportBackup(Store store) async {
  final day = DateTime.now().toIso8601String().substring(0, 10);
  final out = await _outFile('Inkavo backup $day.zip');
  await writeBackup(store.root.path, out.path);
  return out;
}

Future<void> writeBackup(String root, String out) => Isolate.run(() {
      final zip = ZipFileEncoder()..create(out);
      for (final f in Directory(root).listSync(recursive: true, followLinks: false).whereType<File>()) {
        final name = p.split(p.relative(f.path, from: root)).join('/');
        if (_backupEntry.hasMatch(name)) zip.addFileSync(f, name);
      }
      zip.closeSync();
    });

/// Adds the notebooks of a backup. A notebook that already exists is replaced
/// only when the backup holds a newer version. Returns how many were added.
Future<int> restoreBackup(Store store, String zipPath) async {
  final root = store.root.path;
  final tmp = Directory(p.join(root, 'restoring'));
  if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  tmp.createSync(recursive: true);
  try {
    await _unpack(zipPath, tmp.path);
    final incoming = Store(tmp)..booksDir.createSync(recursive: true);
    incoming.reload();
    final found = [...incoming.books(everywhere: true), ...incoming.books(trash: true)];
    if (found.isEmpty) throw const FormatException('no notebooks in this file');
    for (final f in incoming.folders.values) {
      if (!store.folders.containsKey(f.id)) store.saveFolder(f);
    }
    var added = 0;
    for (final b in found) {
      final mine = store.book(b.id);
      if (mine != null && !b.updated.isAfter(mine.updated)) continue;
      final target = store.bookDir(b.id), aside = Directory('${target.path}.old');
      if (target.existsSync()) target.renameSync(aside.path);
      try {
        incoming.bookDir(b.id).renameSync(target.path);
      } catch (_) {
        if (aside.existsSync()) aside.renameSync(target.path);
        rethrow;
      }
      if (aside.existsSync()) aside.deleteSync(recursive: true);
      added++;
    }
    store.reload();
    return added;
  } finally {
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  }
}

Future<void> _unpack(String zipPath, String target) => Isolate.run(() {
      const limit = 8 << 30; // refuses zip bombs
      final input = InputFileStream(zipPath);
      try {
        final zip = ZipDecoder().decodeStream(input);
        var total = 0;
        for (final e in zip) {
          // The strict pattern also rules out "../" and absolute paths.
          if (!e.isFile || !_backupEntry.hasMatch(e.name)) continue;
          total += e.size;
          if (total > limit) throw const FormatException('backup is too large');
          final out = OutputFileStream(p.joinAll([target, ...e.name.split('/')]));
          e.writeContent(out);
          out.closeSync();
        }
      } finally {
        input.closeSync();
      }
    });
