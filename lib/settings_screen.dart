import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import 'legal.dart';
import 'share.dart';
import 'store.dart';
import 'theme.dart';
import 'widgets.dart';

const appVersion = '1.0.0';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.store});
  final Store store;

  Future<void> _backup(BuildContext context) async {
    try {
      final f = await withProgress(context, 'Making a backup', (_) => exportBackup(store));
      if (!context.mounted) return;
      await shareFile(context, f, 'application/zip');
    } catch (e) {
      debugPrint('Backup failed: $e');
      if (context.mounted) toast(context, 'The backup did not finish. Free some storage and try again.');
    }
  }

  Future<void> _restore(BuildContext context) async {
    final tmp = File(p.join(store.root.path, 'incoming.zip'));
    try {
      final f = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: ['zip']);
      if (f == null || !context.mounted) return;
      final n = await withProgress(context, 'Restoring', (_) async {
        final sink = tmp.openWrite();
        await sink.addStream(f.readAsByteStream());
        await sink.close();
        return restoreBackup(store, tmp.path);
      });
      if (context.mounted) {
        toast(context, n == 0 ? 'Everything in that backup is already here.' : '${plural(n, 'notebook')} restored');
      }
    } catch (e) {
      debugPrint('Restore failed: $e');
      if (context.mounted) toast(context, 'That file could not be restored. Pick a backup made by Inkavo.');
    } finally {
      if (tmp.existsSync()) tmp.deleteSync();
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          final scheme = Theme.of(context).colorScheme;
          Widget group(String title, List<Widget> rows) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Padding(
                    padding: const EdgeInsets.fromLTRB(6, 22, 6, 8),
                    child: Semantics(
                        header: true, child: Text(title, style: TextStyle(fontWeight: FontWeight.w700, color: scheme.primary)))),
                Material(
                    color: scheme.surfaceContainerLowest,
                    borderRadius: BorderRadius.circular(20),
                    clipBehavior: Clip.antiAlias,
                    child: Column(children: rows)),
              ]);
          Widget legal(IconData icon, String title, String body) => ListTile(
              leading: Icon(icon),
              title: Text(title),
              onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => LegalScreen(title: title, body: body))));
          return Scaffold(
            appBar: AppBar(title: const Text('Settings')),
            body: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 32), children: [
                  group('Backup', [
                    ListTile(
                        leading: const Icon(Icons.inventory_2_outlined),
                        title: const Text('Make a backup'),
                        subtitle: const Text('Save every notebook as one file, wherever you like. The file is not encrypted.'),
                        onTap: () => _backup(context)),
                    ListTile(
                        leading: const Icon(Icons.settings_backup_restore_rounded),
                        title: const Text('Restore a backup'),
                        subtitle: const Text('Adds notebooks from a backup. Newer versions here are kept.'),
                        onTap: () => _restore(context)),
                  ]),
                  group('Writing', [
                    SwitchListTile(
                        secondary: const Icon(Icons.touch_app_outlined),
                        title: const Text('Draw with a finger'),
                        subtitle: const Text('Turn off when you use a pen: one finger then moves the page.'),
                        value: store.flag('fingerDraw', or: true),
                        onChanged: (v) => store.set('fingerDraw', v)),
                    SwitchListTile(
                        secondary: const Icon(Icons.category_outlined),
                        title: const Text('Hold to tidy shapes'),
                        subtitle: const Text('Draw a line, box or circle and keep still at the end.'),
                        value: store.flag('holdShape', or: true),
                        onChanged: (v) => store.set('holdShape', v)),
                  ]),
                  group('Look', [
                    Padding(
                      padding: const EdgeInsets.all(14),
                      child: Wrap(spacing: 8, children: [
                        for (final (v, label) in const [('system', 'Match device'), ('light', 'Light'), ('dark', 'Dark')])
                          ChoiceChip(
                              label: Text(label),
                              selected: (store.settings['theme'] ?? 'system') == v,
                              onSelected: (_) => store.set('theme', v)),
                      ]),
                    ),
                  ]),
                  group('About', [
                    legal(Icons.shield_outlined, 'Privacy policy', privacyPolicy),
                    legal(Icons.gavel_rounded, 'Terms of use', terms),
                    ListTile(
                        leading: const Icon(Icons.favorite_outline_rounded),
                        title: const Text('Open-source licences'),
                        onTap: () => showLicensePage(context: context, applicationName: 'Inkavo', applicationVersion: appVersion)),
                    const ListTile(leading: Icon(Icons.info_outline_rounded), title: Text('Inkavo $appVersion')),
                  ]),
                ]),
              ),
            ),
          );
        },
      );
}

class LegalScreen extends StatelessWidget {
  const LegalScreen({super.key, required this.title, required this.body});
  final String title, body;
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(title)),
        body: SelectionArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 40),
            children: [
              for (final block in body.trim().split('\n'))
                if (block.trim().isNotEmpty)
                  Align(
                    alignment: Alignment.topLeft,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 640),
                      child: block.startsWith('# ')
                          ? Padding(
                              padding: const EdgeInsets.only(top: 22, bottom: 6),
                              child: Semantics(
                                  header: true, child: Text(block.substring(2), style: Theme.of(context).textTheme.titleLarge)))
                          : Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Text(block, style: const TextStyle(fontSize: 16, height: 1.55))),
                    ),
                  ),
            ],
          ),
        ),
      );
}
