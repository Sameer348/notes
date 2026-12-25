import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'library_screen.dart';
import 'store.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  LicenseRegistry.addLicense(() async* {
    for (final f in ['Bricolage', 'Figtree', 'Caveat']) {
      yield LicenseEntryWithLineBreaks(['$f font'], await rootBundle.loadString('assets/fonts/OFL-$f.txt'));
    }
  });
  final dir = await getApplicationSupportDirectory();
  final store = Store(Directory(p.join(dir.path, 'inkavo')))..load();
  runApp(InkavoApp(store: store));
}

class InkavoApp extends StatelessWidget {
  const InkavoApp({super.key, required this.store});
  final Store store;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: store,
        builder: (_, _) => MaterialApp(
          title: 'Inkavo',
          debugShowCheckedModeBanner: false,
          theme: appTheme(Brightness.light),
          darkTheme: appTheme(Brightness.dark),
          themeMode: switch (store.settings['theme']) { 'light' => ThemeMode.light, 'dark' => ThemeMode.dark, _ => ThemeMode.system },
          home: LibraryScreen(store: store),
        ),
      );
}
