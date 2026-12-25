import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkavo/store.dart';

/// A store on a throw-away folder.
Store tempStore({bool welcome = false}) {
  final dir = Directory.systemTemp.createTempSync('inkavo');
  addTearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });
  final s = Store(dir);
  if (!welcome) s.settings['welcomed'] = true;
  s.booksDir.createSync(recursive: true);
  if (welcome) s.load();
  return s;
}

/// Real fonts, so layout is tested with the widths people see.
Future<void> loadFonts() async {
  final files = {
    'Bricolage Grotesque': 'assets/fonts/Bricolage.ttf',
    'Figtree': 'assets/fonts/Figtree.ttf',
    'Caveat': 'assets/fonts/Caveat.ttf',
    'MaterialIcons': '${_flutterRoot()}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  };
  for (final MapEntry(:key, :value) in files.entries) {
    final f = File(value);
    if (!f.existsSync()) continue;
    await (FontLoader(key)..addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())))).load();
  }
}

String _flutterRoot() {
  final env = Platform.environment['FLUTTER_ROOT'];
  if (env != null) return env;
  // .../bin/cache/artifacts/engine/<platform>/flutter_tester
  return File(Platform.resolvedExecutable).parent.parent.parent.parent.parent.parent.path;
}
