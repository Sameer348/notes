import 'package:flutter/material.dart';

import 'art.dart';
import 'model.dart';

String plural(int n, String word) => '$n $word${n == 1 ? '' : 's'}';

String ago(DateTime d) {
  final m = DateTime.now().difference(d).inMinutes;
  if (m < 1) return 'just now';
  if (m < 60) return '$m min ago';
  if (m < 60 * 24) return '${m ~/ 60} h ago';
  if (m < 60 * 24 * 7) return '${m ~/ (60 * 24)} d ago';
  return '${d.day}/${d.month}/${d.year}';
}

PopupMenuItem<String> menuItem(String value, IconData icon, String label) => PopupMenuItem(
    value: value, child: Row(children: [Icon(icon, size: 21), const SizedBox(width: 14), Flexible(child: Text(label))]));

class SheetTitle extends StatelessWidget {
  const SheetTitle(this.text, {super.key, this.inset = true});
  final String text;
  final bool inset;
  @override
  Widget build(BuildContext context) => Align(
        alignment: AlignmentDirectional.centerStart,
        child: Padding(
            padding: EdgeInsets.fromLTRB(inset ? 20 : 0, 0, inset ? 20 : 0, 14),
            child: Semantics(header: true, child: Text(text, style: Theme.of(context).textTheme.titleLarge))),
      );
}

String _colorName(int c) {
  final h = HSLColor.fromColor(Color(c));
  if (h.lightness < .16) return 'Black';
  if (h.lightness > .93) return 'White';
  if (h.saturation < .12) return 'Grey';
  const names = ['Red', 'Orange', 'Yellow', 'Green', 'Teal', 'Blue', 'Purple', 'Pink'];
  const edges = [15, 42, 68, 155, 190, 250, 290, 345];
  final i = edges.indexWhere((e) => h.hue < e);
  return i < 0 ? names[0] : names[i];
}

/// A 44 px colour swatch. A null colour shows a "mix your own" wheel.
class ColorDot extends StatelessWidget {
  const ColorDot({super.key, required this.color, required this.on, required this.onTap, this.label});
  final int? color;
  final bool on;
  final VoidCallback onTap;
  final String? label;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      selected: on,
      button: true,
      child: Tooltip(
        message: label ?? _colorName(color!),
        child: InkResponse(
          radius: 24,
          onTap: onTap,
          child: Container(
            width: 44,
            height: 44,
            alignment: Alignment.center,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              width: on ? 34 : 28,
              height: on ? 34 : 28,
              decoration: BoxDecoration(
                  shape: BoxShape.circle, border: Border.all(color: on ? scheme.primary : Colors.transparent, width: 2.5)),
              padding: const EdgeInsets.all(2),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: color == null ? null : Color(color!),
                  gradient: color != null
                      ? null
                      : const SweepGradient(colors: [
                          Color(0xFFE5484D), Color(0xFFF4B400), Color(0xFF3FA45B), Color(0xFF2C7DA0), Color(0xFF8250C4), Color(0xFFE5484D) //
                        ]),
                  border: Border.all(color: scheme.outline.withValues(alpha: .45)),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class ColorSheet extends StatefulWidget {
  const ColorSheet({super.key, required this.initial});
  final int initial;
  @override
  State<ColorSheet> createState() => _ColorSheetState();
}

class _ColorSheetState extends State<ColorSheet> {
  late HSVColor _c = HSVColor.fromColor(Color(widget.initial).withValues(alpha: 1));

  Widget _slider(String label, double v, double max, List<Color> track, HSVColor Function(double) set) => Padding(
        padding: const EdgeInsets.only(top: 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label),
          Stack(alignment: Alignment.center, children: [
            Container(
                height: 18,
                margin: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(9),
                    gradient: LinearGradient(colors: track),
                    border: Border.all(color: Theme.of(context).colorScheme.outlineVariant))),
            SliderTheme(
              data: const SliderThemeData(
                  activeTrackColor: Colors.transparent,
                  inactiveTrackColor: Colors.transparent,
                  thumbColor: Colors.white,
                  thumbShape: RoundSliderThumbShape(enabledThumbRadius: 13, elevation: 3)),
              child: Slider(
                  value: v,
                  max: max,
                  semanticFormatterCallback: (x) => '$label ${(x / max * 100).round()} percent',
                  onChanged: (x) => setState(() => _c = set(x))),
            ),
          ]),
        ]),
      );

  @override
  Widget build(BuildContext context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const SheetTitle('Mix a colour', inset: false),
            Container(height: 56, decoration: BoxDecoration(color: _c.toColor(), borderRadius: BorderRadius.circular(16))),
            _slider('Hue', _c.hue, 360,
                [for (var h = 0; h <= 360; h += 60) HSVColor.fromAHSV(1, h.toDouble() % 360, 1, 1).toColor()], (v) => _c.withHue(v)),
            _slider('Strength', _c.saturation, 1,
                [_c.withSaturation(0).toColor(), _c.withSaturation(1).toColor()], (v) => _c.withSaturation(v)),
            _slider('Brightness', _c.value, 1, [Colors.black, _c.withValue(1).toColor()], (v) => _c.withValue(v)),
            const SizedBox(height: 18),
            FilledButton(
                onPressed: () => Navigator.pop(context, _c.toColor().toARGB32()), child: const Text('Use this colour')),
          ]),
        ),
      );
}

/// A notebook as an object: patterned cover, spine, paper label, page edge.
class BookCover extends StatelessWidget {
  const BookCover({super.key, required this.title, required this.cover, required this.color, this.favorite = false});
  final String title;
  final int cover, color;
  final bool favorite;

  @override
  Widget build(BuildContext context) => AspectRatio(
        aspectRatio: .74,
        child: LayoutBuilder(builder: (context, box) {
          final w = box.maxWidth;
          const radius = BorderRadius.horizontal(left: Radius.circular(4), right: Radius.circular(10));
          return Stack(clipBehavior: Clip.none, children: [
            // The paper block peeking out behind the cover.
            Positioned(
              left: 4, top: 4, right: -3, bottom: -3, //
              child: DecoratedBox(
                  decoration: BoxDecoration(
                      color: const Color(0xFFF6F2E8),
                      borderRadius: radius,
                      boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .28), blurRadius: 10, offset: const Offset(2, 5))])),
            ),
            Positioned.fill(
                child: ClipRRect(
                    borderRadius: radius,
                    child: RepaintBoundary(child: CustomPaint(painter: CoverPainter(cover, color))))),
            Positioned(
              left: w * .17,
              right: w * .1,
              top: w * .16,
              child: Container(
                padding: EdgeInsets.symmetric(horizontal: w * .055, vertical: w * .045),
                decoration: BoxDecoration(color: const Color(0xFFFFFDF7), borderRadius: BorderRadius.circular(w * .025)),
                child: Text(title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textScaler: TextScaler.noScaling,
                    style: TextStyle(
                        fontFamily: 'Bricolage Grotesque',
                        fontWeight: FontWeight.w700,
                        fontSize: (w * .095).clamp(6, 30),
                        height: 1.15,
                        color: const Color(0xFF14221F))),
              ),
            ),
            if (favorite)
              Positioned(
                right: w * .1,
                top: -2,
                child: CustomPaint(size: Size(w * .11, w * .22), painter: const _RibbonPainter()),
              ),
          ]);
        }),
      );
}

class _RibbonPainter extends CustomPainter {
  const _RibbonPainter();
  @override
  void paint(Canvas canvas, Size s) => canvas.drawPath(
      Path()
        ..lineTo(s.width, 0)
        ..lineTo(s.width, s.height)
        ..lineTo(s.width / 2, s.height * .8)
        ..lineTo(0, s.height)
        ..close(),
      Paint()..color = const Color(0xFFF4B400));
  @override
  bool shouldRepaint(_RibbonPainter old) => false;
}

class CoverPicker extends StatelessWidget {
  const CoverPicker(
      {super.key, required this.title, required this.cover, required this.color, required this.onCover, required this.onColor});
  final String title;
  final int cover, color;
  final ValueChanged<int> onCover, onColor;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(
        height: 92,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: coverNames.length,
          separatorBuilder: (_, _) => const SizedBox(width: 10),
          itemBuilder: (_, i) => Semantics(
            button: true,
            selected: i == cover,
            label: '${coverNames[i]} cover',
            child: GestureDetector(
              onTap: () => onCover(i),
              child: Container(
                width: 66,
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: i == cover ? scheme.primary : Colors.transparent, width: 3)),
                child: ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: CustomPaint(size: Size.infinite, painter: CoverPainter(i, color))),
              ),
            ),
          ),
        ),
      ),
      const SizedBox(height: 6),
      Wrap(children: [for (final v in coverColors) ColorDot(color: v, on: v == color, onTap: () => onColor(v))]),
    ]);
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, required this.body, this.action});
  final IconData icon;
  final String title, body;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 52, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 16),
            Text(title, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 320),
                child: Text(body,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant))),
            if (action != null) Padding(padding: const EdgeInsets.only(top: 20), child: action),
          ]),
        ),
      );
}

/// Folder glyph used on the shelf and in the side panel.
class FolderIcon extends StatelessWidget {
  const FolderIcon(this.folder, {super.key, this.size = 24});
  final Folder folder;
  final double size;
  @override
  Widget build(BuildContext context) => Icon(Icons.folder_rounded, color: Color(folder.color), size: size);
}
