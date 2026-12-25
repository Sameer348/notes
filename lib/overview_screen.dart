import 'package:flutter/material.dart';

import 'editor_controller.dart';
import 'editor_screen.dart';
import 'model.dart';
import 'theme.dart';
import 'templates.dart';
import 'widgets.dart';

/// All pages of the open notebook.
class OverviewScreen extends StatefulWidget {
  const OverviewScreen({super.key, required this.controller});
  final EditorController controller;
  @override
  State<OverviewScreen> createState() => _OverviewScreenState();
}

enum _Show { all, bookmarks, written }

class _OverviewScreenState extends State<OverviewScreen> {
  EditorController get c => widget.controller;
  _Show _show = _Show.all;
  final Map<String, List<Item>> _items = {};

  List<Item> _load(PageMeta p) {
    if (!p.used) return const [];
    return _items[p.id] ??= p == c.page ? c.items : c.store.loadPage(c.book, p);
  }

  String _name(PageMeta p, int i) {
    final d = p.date;
    if (d == null) return '${i + 1}';
    final m = months[d.month - 1].substring(0, 3);
    return switch (p.template) {
      Template.plannerYear => '${d.year}',
      Template.plannerMonth => '$m ${d.year}',
      Template.plannerWeek => 'Week ${weekNumber(d)}',
      _ => '${d.day} $m',
    };
  }

  Future<void> _act(String v, int i) async {
    switch (v) {
      case 'copy':
        c.duplicatePage(i);
      case 'after':
        c.addPage(after: i, like: c.book.pages[i]);
      case 'mark':
        c.updatePage(c.book.pages[i], (p) => p.bookmarked = !p.bookmarked);
      case 'left':
        c.movePage(i, i - 1);
      case 'right':
        c.movePage(i, i + 1);
      case 'delete':
        final page = c.book.pages[i];
        if (page.used &&
            !await confirm(context,
                title: 'Delete page ${i + 1}?', body: 'What you wrote on it cannot be brought back.', action: 'Delete page')) {
          return;
        }
        final at = c.book.pages.indexOf(page);
        if (at >= 0) c.deletePage(at);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        final pages = c.book.pages;
        final list = [
          for (var i = 0; i < pages.length; i++)
            if (switch (_show) { _Show.all => true, _Show.bookmarks => pages[i].bookmarked, _Show.written => pages[i].used }) i
        ];
        return Scaffold(
          appBar: AppBar(title: Text(c.book.title)),
          floatingActionButton: FloatingActionButton.extended(
              onPressed: () {
                c.addPage(after: pages.length - 1);
                Navigator.pop(context);
              },
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add page')),
          body: Column(children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Wrap(spacing: 8, children: [
                  for (final (s, label) in [
                    (_Show.all, 'All ${pages.length}'),
                    (_Show.bookmarks, 'Bookmarks'),
                    (_Show.written, 'Written on')
                  ])
                    ChoiceChip(label: Text(label), selected: _show == s, onSelected: (_) => setState(() => _show = s)),
                ]),
              ),
            ),
            Expanded(
              child: list.isEmpty
                  ? EmptyState(
                      icon: _show == _Show.bookmarks ? Icons.bookmark_outline_rounded : Icons.draw_outlined,
                      title: _show == _Show.bookmarks ? 'No bookmarks yet' : 'Nothing written yet',
                      body: _show == _Show.bookmarks
                          ? 'Bookmark a page from its menu to find it here.'
                          : 'Pages you write on show up here.')
                  : GridView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
                      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 170,
                          mainAxisSpacing: 14,
                          crossAxisSpacing: 14,
                          mainAxisExtent: 200 + MediaQuery.textScalerOf(context).scale(30)),
                      itemCount: list.length,
                      itemBuilder: (_, n) {
                        final i = list[n], p = pages[i], here = i == c.index;
                        return Column(children: [
                          Expanded(
                            child: Semantics(
                              button: true,
                              label: 'Open page ${_name(p, i)}',
                              child: GestureDetector(
                                onTap: () {
                                  c.goTo(i);
                                  Navigator.pop(context);
                                },
                                child: Center(
                                  child: Container(
                                    decoration: BoxDecoration(
                                        border: Border.all(color: here ? scheme.primary : scheme.outlineVariant, width: here ? 3 : 1)),
                                    child: Stack(children: [
                                      PageThumb(
                                          page: p,
                                          items: _load(p),
                                          accent: Color(c.book.color),
                                          weekStart: c.book.weekStart,
                                          images: c.images),
                                      if (p.bookmarked)
                                        const Positioned(
                                            right: 4, top: -3, child: Icon(Icons.bookmark_rounded, color: marigold, size: 26)),
                                    ]),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          SizedBox(
                            height: 48,
                            child: Row(children: [
                              const SizedBox(width: 8),
                              Expanded(
                                  child: Text(_name(p, i),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(fontWeight: here ? FontWeight.w700 : FontWeight.w500))),
                              PopupMenuButton<String>(
                                tooltip: 'Options for page ${i + 1}',
                                icon: const Icon(Icons.more_horiz_rounded),
                                onSelected: (v) => _act(v, i),
                                itemBuilder: (_) => [
                                  menuItem('mark', Icons.bookmark_outline_rounded, p.bookmarked ? 'Remove bookmark' : 'Bookmark'),
                                  menuItem('after', Icons.note_add_outlined, 'Add page after'),
                                  menuItem('copy', Icons.copy_all_rounded, 'Duplicate'),
                                  if (i > 0) menuItem('left', Icons.arrow_back_rounded, 'Move earlier'),
                                  if (i < pages.length - 1) menuItem('right', Icons.arrow_forward_rounded, 'Move later'),
                                  if (pages.length > 1) menuItem('delete', Icons.delete_outline_rounded, 'Delete'),
                                ],
                              ),
                            ]),
                          ),
                        ]);
                      },
                    ),
            ),
          ]),
        );
      },
    );
  }
}
