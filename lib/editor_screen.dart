import 'dart:ui' show ImageDescriptor, ImmutableBuffer;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import 'art.dart';
import 'editor_canvas.dart';
import 'editor_controller.dart';
import 'model.dart';
import 'overview_screen.dart';
import 'page_painter.dart';
import 'share.dart';
import 'store.dart';
import 'theme.dart';
import 'widgets.dart';

class EditorScreen extends StatefulWidget {
  const EditorScreen({super.key, required this.store, required this.book, this.page});
  final Store store;
  final Notebook book;
  final int? page;

  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends State<EditorScreen> with WidgetsBindingObserver {
  late final c = EditorController(widget.store, widget.book, page: widget.page);
  final _canvas = GlobalKey<EditorCanvasState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) c.flush();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.book.lastPage = c.index;
    c.dispose();
    super.dispose();
  }

  // Objects

  Future<void> _text(TextItem? item, Offset at) async {
    final r = await showModalBottomSheet<TextItem>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) => _TextSheet(
            item: item, at: at, pageWidth: c.page.size.width, color: c.page.dark ? inkColors.last : inkColors.first));
    if (r == null || !mounted) return;
    if (item == null) {
      if (r.text.isNotEmpty) c.add(r, select: true);
    } else if (r.text.isEmpty) {
      c.select({item});
      c.deleteSelection();
    } else {
      c.replaceItem(item, r);
    }
  }

  Offset get _center => _canvas.currentState?.visibleCenter ?? c.page.size.center(Offset.zero);

  Future<void> _picture() async {
    try {
      final f = await FilePicker.pickFile(type: FileType.image);
      if (f == null) return;
      final asset = await widget.store.addAsset(c.book.id, f.readAsByteStream(), f.extension ?? 'jpg');
      final bytes = await ImmutableBuffer.fromFilePath(widget.store.assetFile(c.book.id, asset).path);
      final d = await ImageDescriptor.encoded(bytes);
      final k = (c.page.size.width * .55) / d.width;
      final size = Size(d.width * k, d.height * k);
      d.dispose();
      bytes.dispose();
      if (mounted) c.add(ImageItem.at(_center, size, asset), select: true);
    } catch (e) {
      debugPrint('Picture failed: $e');
      if (mounted) toast(context, 'That picture could not be opened. Try a JPG or PNG.');
    }
  }

  Future<void> _sticker() async {
    final id = await showModalBottomSheet<String>(
        context: context, isScrollControlled: true, useSafeArea: true, builder: (_) => const _StickerSheet());
    if (id == null || !mounted) return;
    final (_, ratio, color) = stickers[id]!;
    final h = id == 'note' ? 300.0 : ratio > 2 ? 90.0 : 140.0;
    c.add(StickerItem.at(_center, Size(h * ratio, h), id, color: color), select: true);
  }

  Future<void> _link() async {
    final current = c.selection.length == 1 ? c.selection.first.link : null;
    final r = await showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) => _LinkSheet(controller: c, current: current));
    if (r == null || !mounted) return;
    c.mapSelection((i) => i.withLink(r.isEmpty ? null : r));
    toast(context, r.isEmpty ? 'Link removed' : 'Linked. Tap it with the hand tool to follow it.');
  }

  Future<void> _web(String url) async {
    final ok = await confirm(context,
        title: 'Open this link?', body: '$url\n\nIt opens in your browser, outside Inkavo.', action: 'Open link');
    if (!ok) return;
    var opened = false;
    try {
      opened = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (_) {}
    if (!opened && mounted) toast(context, 'No app on this device can open that link.');
  }

  Future<void> _pickColor(int current, ValueChanged<int> onPick) async {
    final v = await showModalBottomSheet<int>(
        context: context, isScrollControlled: true, useSafeArea: true, builder: (_) => ColorSheet(initial: current));
    if (v != null) onPick(v);
  }

  // Page and notebook actions

  Future<void> _overview() async {
    c.flush();
    await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => OverviewScreen(controller: c)));
  }

  Future<void> _export() async {
    c.flush();
    final used = c.book.pages.where((p) => p.used || p.pdf != null).toList();
    final kind = await showModalBottomSheet<String>(
        context: context,
        builder: (context) => SafeArea(
              child: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  SheetTitle('Share or export'),
                  ListTile(
                      leading: const Icon(Icons.image_outlined),
                      title: const Text('This page as a picture'),
                      onTap: () => Navigator.pop(context, 'png')),
                  ListTile(
                      leading: const Icon(Icons.description_outlined),
                      title: const Text('This page as PDF'),
                      onTap: () => Navigator.pop(context, 'page')),
                  if (used.isNotEmpty && used.length < c.book.pages.length)
                    ListTile(
                        leading: const Icon(Icons.draw_outlined),
                        title: const Text('Pages with writing as PDF'),
                        subtitle: Text(plural(used.length, 'page')),
                        onTap: () => Navigator.pop(context, 'used')),
                  ListTile(
                      leading: const Icon(Icons.auto_stories_outlined),
                      title: const Text('Whole notebook as PDF'),
                      subtitle: Text(plural(c.book.pages.length, 'page')),
                      onTap: () => Navigator.pop(context, 'all')),
                  const SizedBox(height: 12),
                ]),
              ),
            ));
    if (kind == null || !mounted) return;
    try {
      final file = await withProgress(context, 'Preparing pages', (progress) {
        if (kind == 'png') return exportPng(widget.store, c.book, c.page);
        return exportPdf(
            widget.store, c.book, switch (kind) { 'page' => [c.page], 'used' => used, _ => [...c.book.pages] },
            onProgress: (v) => progress.value = v);
      });
      if (mounted) await shareFile(context, file, kind == 'png' ? 'image/png' : 'application/pdf');
    } catch (e) {
      debugPrint('Export failed: $e');
      if (mounted) toast(context, 'Export did not finish. Free some storage and try again.');
    }
  }

  Future<void> _paper() async {
    final p = c.page;
    final r = await showModalBottomSheet<(Template, int)>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) => PaperSheet(template: p.template, paper: p.paper, accent: Color(c.book.color)));
    if (r != null) {
      c.updatePage(p, (p) {
        if (p.pdf == null && !p.template.isPlanner) p.template = r.$1;
        p.paper = r.$2;
      });
    }
  }

  void _menu(String v) {
    switch (v) {
      case 'paste':
        c.paste();
      case 'add':
        c.addPage();
      case 'copy':
        c.duplicatePage(c.index);
      case 'paper':
        _paper();
      case 'mark':
        c.updatePage(c.page, (p) => p.bookmarked = !p.bookmarked);
      case 'export':
        _export();
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        final page = c.page;
        return CallbackShortcuts(
          bindings: {
            for (final meta in [true, false]) ...{
              SingleActivator(LogicalKeyboardKey.keyZ, meta: meta, control: !meta): c.undo,
              SingleActivator(LogicalKeyboardKey.keyZ, meta: meta, control: !meta, shift: true): c.redo,
              SingleActivator(LogicalKeyboardKey.keyV, meta: meta, control: !meta): c.paste,
              SingleActivator(LogicalKeyboardKey.keyC, meta: meta, control: !meta): () {
                if (c.selection.isNotEmpty) c.copySelection();
              },
            },
            const SingleActivator(LogicalKeyboardKey.delete): () {
              if (c.selection.isNotEmpty) c.deleteSelection();
            },
            const SingleActivator(LogicalKeyboardKey.pageDown): c.next,
            const SingleActivator(LogicalKeyboardKey.pageUp): c.previous,
          },
          child: Focus(
            autofocus: true,
            child: Scaffold(
              backgroundColor: scheme.surfaceContainerHigh,
              appBar: AppBar(
                backgroundColor: scheme.surfaceContainerHigh,
                titleSpacing: 0,
                title: Semantics(
                  button: true,
                  label: 'All pages of ${c.book.title}',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: _overview,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(c.book.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 18)),
                        Row(mainAxisSize: MainAxisSize.min, children: [
                          if (page.bookmarked) Icon(Icons.bookmark_rounded, size: 14, color: scheme.secondary),
                          Flexible(
                            child: Text('Page ${c.index + 1} of ${c.book.pages.length}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.bodySmall!.copyWith(color: scheme.onSurfaceVariant)),
                          ),
                          Icon(Icons.expand_more_rounded, size: 16, color: scheme.onSurfaceVariant),
                        ]),
                      ]),
                    ),
                  ),
                ),
                actions: [
                  IconButton(tooltip: 'Undo', onPressed: c.canUndo ? c.undo : null, icon: const Icon(Icons.undo_rounded)),
                  IconButton(tooltip: 'Redo', onPressed: c.canRedo ? c.redo : null, icon: const Icon(Icons.redo_rounded)),
                  PopupMenuButton<String>(
                    tooltip: 'Page menu',
                    onSelected: _menu,
                    itemBuilder: (_) => [
                      if (c.canPaste) menuItem('paste', Icons.content_paste_rounded, 'Paste'),
                      menuItem('add', Icons.note_add_outlined, 'Add page after this'),
                      menuItem('copy', Icons.copy_all_rounded, 'Duplicate page'),
                      if (page.pdf == null) menuItem('paper', Icons.texture_rounded, 'Change paper'),
                      menuItem('mark', page.bookmarked ? Icons.bookmark_remove_outlined : Icons.bookmark_add_outlined,
                          page.bookmarked ? 'Remove bookmark' : 'Bookmark page'),
                      menuItem('export', Icons.ios_share_rounded, 'Share or export'),
                    ],
                  ),
                ],
              ),
              body: SafeArea(
                top: false,
                child: Column(children: [
                  if (c.saveFailed)
                    Material(
                      color: scheme.error,
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Row(children: [
                          Expanded(
                              child: Text('This page is not saved yet. Free some storage; Inkavo keeps trying.',
                                  style: TextStyle(color: scheme.onError))),
                        ]),
                      ),
                    ),
                  Expanded(
                    child: Stack(children: [
                      Positioned.fill(
                        child: EditorCanvas(key: _canvas, controller: c, onText: _text, onWebLink: _web),
                      ),
                    ]),
                  ),
                  _Dock(
                      controller: c,
                      onPicture: _picture,
                      onSticker: _sticker,
                      onLink: _link,
                      onEditText: () => _text(c.selection.first as TextItem, Offset.zero),
                      onColor: _pickColor),
                ]),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Tools at the bottom, with the settings of the current tool above them.
class _Dock extends StatelessWidget {
  const _Dock(
      {required this.controller,
      required this.onPicture,
      required this.onSticker,
      required this.onLink,
      required this.onEditText,
      required this.onColor});
  final EditorController controller;
  final VoidCallback onPicture, onSticker, onLink, onEditText;
  final Future<void> Function(int, ValueChanged<int>) onColor;

  static const _tools = {
    Tool.hand: (Icons.pan_tool_alt_outlined, 'Hand: move and follow links'),
    Tool.pen: (Icons.draw_outlined, 'Pen'),
    Tool.marker: (Icons.border_color_outlined, 'Highlighter'),
    Tool.eraser: (null, 'Eraser'),
    Tool.lasso: (Icons.gesture_rounded, 'Lasso'),
    Tool.shape: (Icons.category_outlined, 'Shapes'),
    Tool.text: (Icons.title_rounded, 'Text'),
  };

  @override
  Widget build(BuildContext context) {
    final c = controller, scheme = Theme.of(context).colorScheme;
    Widget tool(IconData? icon, String label, {bool on = false, required VoidCallback onTap}) => Semantics(
          selected: on,
          child: IconButton(
            tooltip: label,
            isSelected: on,
            onPressed: onTap,
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            style: IconButton.styleFrom(
                backgroundColor: on ? scheme.primary : null, foregroundColor: on ? scheme.onPrimary : scheme.onSurface),
            icon: icon == null ? const _EraserIcon() : Icon(icon),
          ),
        );
    final options = _options(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 740),
        child: Material(
          color: scheme.surfaceContainerLowest,
          elevation: 3,
          shadowColor: Colors.black38,
          borderRadius: BorderRadius.circular(28),
          clipBehavior: Clip.antiAlias,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (options.isNotEmpty)
              SizedBox(
                height: 54,
                child: Center(
                  child: ListView(
                      scrollDirection: Axis.horizontal,
                      shrinkWrap: true,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      children: [for (final o in options) Center(child: o)]),
                ),
              ),
            if (options.isNotEmpty) Divider(height: 1, color: scheme.outlineVariant.withValues(alpha: .6)),
            SizedBox(
              height: 60,
              child: Center(
                child: ListView(
                    scrollDirection: Axis.horizontal,
                    shrinkWrap: true,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    children: [
                      for (final MapEntry(key: t, value: (icon, label)) in _tools.entries)
                        Center(child: tool(icon, label, on: c.tool == t, onTap: () => c.setTool(t))),
                      Center(child: tool(Icons.add_photo_alternate_outlined, 'Add picture', onTap: onPicture)),
                      Center(child: tool(Icons.emoji_emotions_outlined, 'Add sticker', onTap: onSticker)),
                    ]),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  List<Widget> _options(BuildContext context) {
    final c = controller, scheme = Theme.of(context).colorScheme;
    Widget icon(IconData i, String label, VoidCallback? onTap, {bool on = false}) => Semantics(
          selected: on,
          child: IconButton(
              tooltip: label,
              onPressed: onTap,
              isSelected: on,
              style: IconButton.styleFrom(
                  backgroundColor: on ? scheme.primaryContainer : null,
                  foregroundColor: on ? scheme.onPrimaryContainer : scheme.onSurfaceVariant),
              icon: Icon(i, size: 22)),
        );
    final gap = Container(
        width: 1, height: 26, margin: const EdgeInsets.symmetric(horizontal: 6), color: scheme.outlineVariant);
    final (lo, hi, _) = EditorController.widths[c.tool] ?? (1.0, 2.0, 1.0);
    late final slider = SizedBox(
      width: 130,
      child: Slider(
          value: c.width,
          min: lo,
          max: hi,
          label: c.width.toStringAsFixed(1),
          semanticFormatterCallback: (v) => 'Size ${v.toStringAsFixed(1)}',
          onChanged: (v) => c.width = v),
    );
    List<Widget> colors(List<int> palette, int current, ValueChanged<int> set) => [
          for (final v in palette) ColorDot(color: v, on: v == current, onTap: () => set(v)),
          ColorDot(
              color: palette.contains(current) ? null : current,
              on: !palette.contains(current),
              label: 'Custom colour',
              onTap: () => onColor(current, set)),
        ];

    switch (c.tool) {
      case Tool.pen:
        return [
          icon(Icons.edit_outlined, 'Ballpoint', () => c.ink = InkTool.pen, on: c.ink == InkTool.pen),
          icon(Icons.brush_outlined, 'Brush pen', () => c.ink = InkTool.brush, on: c.ink == InkTool.brush),
          icon(Icons.create_rounded, 'Pencil', () => c.ink = InkTool.pencil, on: c.ink == InkTool.pencil),
          gap,
          ...colors(inkColors, c.color, (v) => c.color = v),
          gap,
          slider,
        ];
      case Tool.marker:
        return [...colors(markerColors, c.color, (v) => c.color = v), gap, slider];
      case Tool.eraser:
        return [
          ChoiceChip(
              label: const Text('Part'), selected: !c.wholeStroke, onSelected: (_) => c.wholeStroke = false),
          const SizedBox(width: 8),
          ChoiceChip(
              label: const Text('Whole stroke'), selected: c.wholeStroke, onSelected: (_) => c.wholeStroke = true),
          gap,
          slider,
        ];
      case Tool.shape:
        const shapes = {
          ShapeKind.line: (Icons.horizontal_rule_rounded, 'Line'),
          ShapeKind.arrow: (Icons.arrow_right_alt_rounded, 'Arrow'),
          ShapeKind.rect: (Icons.crop_square_rounded, 'Rectangle'),
          ShapeKind.ellipse: (Icons.circle_outlined, 'Ellipse'),
          ShapeKind.triangle: (Icons.change_history_rounded, 'Triangle'),
          ShapeKind.star: (Icons.star_outline_rounded, 'Star'),
        };
        return [
          for (final MapEntry(key: k, value: (i, label)) in shapes.entries)
            icon(i, label, () => c.shape = k, on: c.shape == k),
          icon(Icons.format_color_fill_rounded, 'Fill', () => c.filled = !c.filled, on: c.filled),
          gap,
          ...colors(inkColors, c.color, (v) => c.color = v),
          gap,
          slider,
        ];
      case Tool.lasso:
        if (c.selection.isEmpty) {
          return [
            const Text('Circle or tap something to select it'),
            if (c.canPaste) ...[
              const SizedBox(width: 6),
              TextButton.icon(onPressed: c.paste, icon: const Icon(Icons.content_paste_rounded), label: const Text('Paste')),
            ],
          ];
        }
        final one = c.selection.length == 1 ? c.selection.first : null;
        final tinted = c.selection.where((i) => i is! ImageItem).firstOrNull;
        return [
          if (one is TextItem) icon(Icons.edit_note_rounded, 'Edit text', onEditText),
          icon(Icons.copy_rounded, 'Copy', c.copySelection),
          if (c.canPaste) icon(Icons.content_paste_rounded, 'Paste', c.paste),
          if (tinted != null)
            icon(Icons.palette_outlined, 'Colour',
                () => onColor(switch (tinted) {
                      Stroke s => s.color,
                      ShapeItem s => s.color,
                      TextItem s => s.color,
                      StickerItem s => s.color,
                      ImageItem() => inkColors.first,
                    }, (v) => c.mapSelection((i) => i.recolor(v)))),
          icon(Icons.link_rounded, 'Link', onLink, on: one?.link != null),
          icon(Icons.flip_to_front_rounded, 'Bring to front', () => c.arrange(front: true)),
          icon(Icons.flip_to_back_rounded, 'Send to back', () => c.arrange(front: false)),
          icon(Icons.delete_outline_rounded, 'Delete', c.deleteSelection),
        ];
      case Tool.text:
        return [const Text('Tap the page to type')];
      case Tool.hand:
        return [];
    }
  }
}

/// Material has no eraser glyph, so this one is drawn.
class _EraserIcon extends StatelessWidget {
  const _EraserIcon();
  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: const Size.square(24), painter: _EraserPainter(IconTheme.of(context).color!));
}

class _EraserPainter extends CustomPainter {
  const _EraserPainter(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawLine(const Offset(9, 21), const Offset(21, 21), line);
    canvas.translate(11.5, 11);
    canvas.rotate(-.785);
    final body = RRect.fromRectAndRadius(const Rect.fromLTWH(-9, -5, 18, 10), const Radius.circular(2.5));
    canvas.drawRRect(body, line);
    canvas.save();
    canvas.clipRRect(body);
    canvas.drawRect(const Rect.fromLTRB(-9, -5, -2, 5), Paint()..color = color);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_EraserPainter old) => old.color != color;
}

class _TextSheet extends StatefulWidget {
  const _TextSheet({required this.item, required this.at, required this.pageWidth, required this.color});
  final TextItem? item;
  final Offset at;
  final double pageWidth;
  final int color;
  @override
  State<_TextSheet> createState() => _TextSheetState();
}

class _TextSheetState extends State<_TextSheet> {
  late final _text = TextEditingController(text: widget.item?.text);
  late String _font = widget.item?.font ?? fonts.first;
  late double _size = widget.item?.size ?? 32;
  late bool _bold = widget.item?.bold ?? false;
  late int _color = widget.item?.color ?? widget.color;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _done() {
    final old = widget.item;
    final at = old == null
        ? Offset(widget.at.dx.clamp(10, widget.pageWidth - 160), widget.at.dy)
        : old.center - Offset(old.w / 2, old.h / 2);
    var made = TextItem.at(at, (widget.pageWidth - at.dx - 20).clamp(old?.w ?? 140, 4000),
        text: _text.text.trim(), size: _size, color: _color, font: _font, bold: _bold, link: old?.link);
    if (old != null && old.angle != 0) made = made.transform(Sim(old.center, angle: old.angle));
    Navigator.pop(context, made);
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextField(
                controller: _text,
                autofocus: true,
                minLines: 2,
                maxLines: 6,
                maxLength: 5000,
                textCapitalization: TextCapitalization.sentences,
                style: TextStyle(
                    fontFamily: _font, fontSize: _font == 'Caveat' ? 26 : 19, fontWeight: _bold ? FontWeight.w700 : null),
                decoration: const InputDecoration(hintText: 'Type here', counterText: '')),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 4, children: [
              for (final (f, name) in const [('Figtree', 'Clean'), ('Bricolage Grotesque', 'Title'), ('Caveat', 'Hand')])
                ChoiceChip(
                    label: Text(name, style: TextStyle(fontFamily: f)),
                    selected: _font == f,
                    onSelected: (_) => setState(() => _font = f)),
              FilterChip(label: const Text('Bold'), selected: _bold, onSelected: (v) => setState(() => _bold = v)),
            ]),
            Row(children: [
              const Text('Size'),
              Expanded(
                  child: Slider(
                      value: _size.clamp(14, 140),
                      min: 14,
                      max: 140,
                      semanticFormatterCallback: (v) => 'Text size ${v.round()}',
                      onChanged: (v) => setState(() => _size = v))),
              FilledButton(onPressed: _done, child: Text(widget.item == null ? 'Place text' : 'Save')),
            ]),
            Wrap(children: [
              for (final v in inkColors) ColorDot(color: v, on: v == _color, onTap: () => setState(() => _color = v)),
            ]),
          ]),
        ),
      );
}

class _StickerSheet extends StatelessWidget {
  const _StickerSheet();
  @override
  Widget build(BuildContext context) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: .6,
        maxChildSize: .92,
        builder: (context, scroll) => CustomScrollView(controller: scroll, slivers: [
          const SliverToBoxAdapter(child: SheetTitle('Stickers')),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            sliver: SliverGrid.extent(maxCrossAxisExtent: 104, mainAxisSpacing: 8, crossAxisSpacing: 8, children: [
              for (final MapEntry(key: id, value: (name, ratio, color)) in stickers.entries)
                Semantics(
                  button: true,
                  label: name,
                  child: Material(
                    color: Theme.of(context).colorScheme.surfaceContainerLowest,
                    borderRadius: BorderRadius.circular(18),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => Navigator.pop(context, id),
                      child: Padding(
                          padding: const EdgeInsets.all(18),
                          child: Center(
                              child: AspectRatio(
                                  aspectRatio: ratio, child: CustomPaint(painter: _StickerPainter(id, Color(color)))))),
                    ),
                  ),
                ),
            ]),
          ),
        ]),
      );
}

class _StickerPainter extends CustomPainter {
  const _StickerPainter(this.id, this.color);
  final String id;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) => paintSticker(canvas, id, Offset.zero & size, color);
  @override
  bool shouldRepaint(_StickerPainter old) => old.id != id;
}

/// Pops the new link, or an empty string to remove it.
class _LinkSheet extends StatefulWidget {
  const _LinkSheet({required this.controller, this.current});
  final EditorController controller;
  final String? current;
  @override
  State<_LinkSheet> createState() => _LinkSheetState();
}

class _LinkSheetState extends State<_LinkSheet> {
  late final _url = TextEditingController(text: widget.current?.startsWith('page:') ?? true ? '' : widget.current);
  final _page = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _url.dispose();
    _page.dispose();
    super.dispose();
  }

  void _save() {
    final pages = widget.controller.book.pages;
    if (_page.text.trim().isNotEmpty) {
      final n = int.tryParse(_page.text.trim());
      if (n == null || n < 1 || n > pages.length) {
        setState(() => _error = 'Enter a page from 1 to ${pages.length}.');
        return;
      }
      Navigator.pop(context, 'page:${pages[n - 1].id}');
      return;
    }
    final link = _url.text.trim().startsWith('page:') ? null : cleanLink(_url.text);
    if (link == null) {
      setState(() => _error = 'Enter a page number or a full web address, like example.com.');
      return;
    }
    Navigator.pop(context, link);
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const SheetTitle('Link the selection', inset: false),
            TextField(
                controller: _page,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                    labelText: 'Page in this notebook', hintText: '1 to ${widget.controller.book.pages.length}')),
            const SizedBox(height: 12),
            TextField(
                controller: _url,
                keyboardType: TextInputType.url,
                autocorrect: false,
                decoration: const InputDecoration(labelText: 'Or a web address', hintText: 'example.com')),
            if (_error != null)
              Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Semantics(
                      liveRegion: true,
                      child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)))),
            const SizedBox(height: 16),
            FilledButton(onPressed: _save, child: const Text('Save link')),
            if (widget.current != null)
              TextButton(onPressed: () => Navigator.pop(context, ''), child: const Text('Remove link')),
          ]),
        ),
      );
}

/// Paper choice: printed template and paper colour.
class PaperSheet extends StatefulWidget {
  const PaperSheet({super.key, required this.template, required this.paper, required this.accent});
  final Template template;
  final int paper;
  final Color accent;
  @override
  State<PaperSheet> createState() => _PaperSheetState();
}

class _PaperSheetState extends State<PaperSheet> {
  late Template _t = widget.template;
  late int _paper = widget.paper;
  @override
  Widget build(BuildContext context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            const SheetTitle('Paper', inset: false),
            if (!_t.isPlanner)
              TemplatePicker(value: _t, paper: _paper, accent: widget.accent, onChanged: (t) => setState(() => _t = t)),
            const SizedBox(height: 12),
            PaperColors(value: _paper, onChanged: (v) => setState(() => _paper = v)),
            const SizedBox(height: 16),
            FilledButton(onPressed: () => Navigator.pop(context, (_t, _paper)), child: const Text('Use this paper')),
          ]),
        ),
      );
}

/// Small static picture of a page.
class PageThumb extends StatelessWidget {
  const PageThumb(
      {super.key, required this.page, this.items = const [], required this.accent, this.weekStart = 1, this.images});
  final PageMeta page;
  final List<Item> items;
  final Color accent;
  final int weekStart;
  final PageImages? images;
  @override
  Widget build(BuildContext context) => AspectRatio(
        aspectRatio: page.size.aspectRatio,
        child: RepaintBoundary(
          child: CustomPaint(
              painter: PagePainter(
                  page: page, items: items, accent: accent, weekStart: weekStart, images: images, thumb: true)),
        ),
      );
}

const paperColors = {
  0xFFFFFFFF: 'White',
  0xFFFBF6E9: 'Ivory',
  0xFFEAF3EC: 'Mint',
  0xFFEDEFF6: 'Mist',
  0xFFD9B98C: 'Kraft',
  0xFF1D2523: 'Night',
};

class PaperColors extends StatelessWidget {
  const PaperColors({super.key, required this.value, required this.onChanged});
  final int value;
  final ValueChanged<int> onChanged;
  @override
  Widget build(BuildContext context) => Wrap(children: [
        for (final MapEntry(key: v, value: name) in paperColors.entries)
          ColorDot(color: v, label: '$name paper', on: v == value, onTap: () => onChanged(v)),
      ]);
}

class TemplatePicker extends StatelessWidget {
  const TemplatePicker(
      {super.key, required this.value, required this.paper, required this.accent, required this.onChanged});
  final Template value;
  final int paper;
  final Color accent;
  final ValueChanged<Template> onChanged;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: 146 + MediaQuery.textScalerOf(context).scale(16),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: Template.choices.length,
        separatorBuilder: (_, _) => const SizedBox(width: 10),
        itemBuilder: (_, i) {
          final t = Template.choices[i], on = t == value;
          return Semantics(
            button: true,
            selected: on,
            label: '${t.label} paper',
            excludeSemantics: true,
            onTap: () => onChanged(t),
            child: GestureDetector(
              onTap: () => onChanged(t),
              child: Column(children: [
                Container(
                  width: 92,
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: on ? scheme.primary : scheme.outlineVariant, width: on ? 3 : 1)),
                  child: ClipRRect(
                      borderRadius: BorderRadius.circular(5),
                      child: PageThumb(page: PageMeta(template: t, paper: paper), accent: accent)),
                ),
                const SizedBox(height: 4),
                Text(t.label, style: TextStyle(fontSize: 13, fontWeight: on ? FontWeight.w700 : FontWeight.w500)),
              ]),
            ),
          );
        },
      ),
    );
  }
}
