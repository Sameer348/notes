import 'package:flutter/material.dart';

import 'editor_screen.dart';
import 'model.dart';
import 'store.dart';
import 'widgets.dart';

/// New notebook or planner. With [edit] it restyles an existing one.
class CreateScreen extends StatefulWidget {
  const CreateScreen({super.key, required this.store, this.folder, this.planner = false, this.edit});
  final Store store;
  final String? folder;
  final bool planner;
  final Notebook? edit;
  @override
  State<CreateScreen> createState() => _CreateScreenState();
}

class _CreateScreenState extends State<CreateScreen> {
  // Late in the year people are setting up the next one.
  late int _year = DateTime.now().month >= 10 ? DateTime.now().year + 1 : DateTime.now().year;
  late final _title = TextEditingController(text: widget.edit?.title ?? (widget.planner ? '$_year planner' : ''));
  late int _cover = widget.edit?.cover ?? (widget.planner ? 3 : 0);
  late int _color = widget.edit?.color ?? (widget.planner ? 0xFF1F3A6E : 0xFF0F5C4A);
  Template _template = Template.lined;
  int _paper = 0xFFFFFFFF;
  bool _landscape = false;
  late int _weekStart = widget.store.settings['weekStart'] == DateTime.sunday ? DateTime.sunday : DateTime.monday;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  String get _name => _title.text.trim().isEmpty ? (widget.planner ? '$_year planner' : 'Untitled') : _title.text.trim();

  void _setYear(int y) => setState(() {
        if (_title.text.trim() == '$_year planner') _title.text = '$y planner';
        _year = y;
      });

  void _done() {
    final store = widget.store, edit = widget.edit;
    if (edit != null) {
      edit
        ..title = _name
        ..cover = _cover
        ..color = _color;
      store.saveBook(edit, touch: false);
      Navigator.pop(context);
      return;
    }
    final Notebook b;
    if (widget.planner) {
      b = store.addPlanner(
          title: _name, year: _year, color: _color, cover: _cover, paper: _paper, weekStart: _weekStart, folder: widget.folder);
    } else {
      b = Notebook(title: _name, folder: widget.folder, cover: _cover, color: _color, pages: [
        PageMeta(template: _template, paper: _paper, size: _landscape ? const Size(1414, 1000) : const Size(pageW, pageH))
      ]);
      store.saveBook(b);
    }
    Navigator.pushReplacement(context, MaterialPageRoute<void>(builder: (_) => EditorScreen(store: store, book: b)));
  }

  @override
  Widget build(BuildContext context) {
    final edit = widget.edit != null;
    final theme = Theme.of(context);
    Widget head(String s) => Padding(
        padding: const EdgeInsets.only(top: 24, bottom: 10),
        child: Semantics(header: true, child: Text(s, style: theme.textTheme.titleMedium!.copyWith(fontWeight: FontWeight.w700))));
    final preview = SizedBox(width: 168, child: BookCover(title: _name, cover: _cover, color: _color));
    final form = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      TextField(
          controller: _title,
          maxLength: 80,
          textCapitalization: TextCapitalization.sentences,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(labelText: 'Name', hintText: 'Untitled', counterText: '')),
      if (widget.planner) ...[
        head('Year'),
        Row(children: [
          IconButton.filledTonal(
              tooltip: 'Previous year', onPressed: _year > 2000 ? () => _setYear(_year - 1) : null, icon: const Icon(Icons.remove_rounded)),
          Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Semantics(liveRegion: true, child: Text('$_year', style: theme.textTheme.headlineMedium))),
          IconButton.filledTonal(
              tooltip: 'Next year', onPressed: _year < 2100 ? () => _setYear(_year + 1) : null, icon: const Icon(Icons.add_rounded)),
        ]),
        head('Week starts on'),
        Wrap(spacing: 8, children: [
          for (final (d, label) in [(DateTime.monday, 'Monday'), (DateTime.sunday, 'Sunday')])
            ChoiceChip(
                label: Text(label),
                selected: _weekStart == d,
                onSelected: (_) {
                  setState(() => _weekStart = d);
                  widget.store.set('weekStart', d);
                }),
        ]),
        const SizedBox(height: 14),
        Text('One page for the year, each month, each week and every day. Tap any date to jump to it.',
            style: TextStyle(color: theme.colorScheme.onSurfaceVariant)),
      ],
      head('Cover'),
      CoverPicker(
          title: _name,
          cover: _cover,
          color: _color,
          onCover: (v) => setState(() => _cover = v),
          onColor: (v) => setState(() => _color = v)),
      if (!edit) ...[
        head('Paper'),
        if (!widget.planner)
          TemplatePicker(value: _template, paper: _paper, accent: Color(_color), onChanged: (t) => setState(() => _template = t)),
        PaperColors(value: _paper, onChanged: (v) => setState(() => _paper = v)),
        if (!widget.planner) ...[
          const SizedBox(height: 8),
          Wrap(spacing: 8, children: [
            ChoiceChip(label: const Text('Portrait'), selected: !_landscape, onSelected: (_) => setState(() => _landscape = false)),
            ChoiceChip(label: const Text('Landscape'), selected: _landscape, onSelected: (_) => setState(() => _landscape = true)),
          ]),
        ],
      ],
    ]);
    return Scaffold(
      appBar: AppBar(title: Text(edit ? 'Name and cover' : widget.planner ? 'New planner' : 'New notebook')),
      bottomNavigationBar: SafeArea(
          child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: Center(
                heightFactor: 1,
                child: SizedBox(
                  width: 480,
                  child: FilledButton(
                      onPressed: _done,
                      child: Text(edit ? 'Save changes' : widget.planner ? 'Create planner' : 'Create notebook')),
                ),
              ))),
      body: LayoutBuilder(
          builder: (context, box) => SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                child: box.maxWidth > 700
                    ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Padding(padding: const EdgeInsets.fromLTRB(20, 10, 48, 0), child: preview),
                        Expanded(child: form),
                      ])
                    : Column(children: [preview, const SizedBox(height: 28), form]),
              )),
    );
  }
}
