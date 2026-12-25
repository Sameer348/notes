import 'package:flutter/material.dart';

const display = 'Bricolage Grotesque';
const marigold = Color(0xFFF4B400);

const _light = ColorScheme(
  brightness: Brightness.light,
  primary: Color(0xFF0F5C4A),
  onPrimary: Colors.white,
  primaryContainer: Color(0xFFD3E8E0),
  onPrimaryContainer: Color(0xFF08392E),
  secondary: Color(0xFF7A5600),
  onSecondary: Colors.white,
  secondaryContainer: Color(0xFFFFE3A1),
  onSecondaryContainer: Color(0xFF3B2900),
  error: Color(0xFFB3261E),
  onError: Colors.white,
  surface: Color(0xFFEFF3F2),
  onSurface: Color(0xFF14221F),
  onSurfaceVariant: Color(0xFF50605B),
  surfaceContainerLowest: Colors.white,
  surfaceContainerLow: Color(0xFFF8FAF9),
  surfaceContainer: Color(0xFFE6ECEA),
  surfaceContainerHigh: Color(0xFFDCE4E1),
  surfaceContainerHighest: Color(0xFFD1DBD7),
  outline: Color(0xFF768680),
  outlineVariant: Color(0xFFC3CFCA),
  inverseSurface: Color(0xFF14221F),
  onInverseSurface: Color(0xFFEFF3F2),
  inversePrimary: Color(0xFF86D3BC),
);

const _dark = ColorScheme(
  brightness: Brightness.dark,
  primary: Color(0xFF86D3BC),
  onPrimary: Color(0xFF05382C),
  primaryContainer: Color(0xFF14493C),
  onPrimaryContainer: Color(0xFFC6EDE0),
  secondary: Color(0xFFF7C948),
  onSecondary: Color(0xFF3B2900),
  secondaryContainer: Color(0xFF594100),
  onSecondaryContainer: Color(0xFFFFE3A1),
  error: Color(0xFFFFB4AB),
  onError: Color(0xFF690005),
  surface: Color(0xFF0F1715),
  onSurface: Color(0xFFE3EAE7),
  onSurfaceVariant: Color(0xFFA9B8B2),
  surfaceContainerLowest: Color(0xFF1A2421),
  surfaceContainerLow: Color(0xFF151E1B),
  surfaceContainer: Color(0xFF1F2A27),
  surfaceContainerHigh: Color(0xFF293531),
  surfaceContainerHighest: Color(0xFF33413C),
  outline: Color(0xFF81908A),
  outlineVariant: Color(0xFF3A4843),
  inverseSurface: Color(0xFFE3EAE7),
  onInverseSurface: Color(0xFF14221F),
  inversePrimary: Color(0xFF0F5C4A),
);

ThemeData appTheme(Brightness b) {
  final c = b == Brightness.light ? _light : _dark;
  final base = ThemeData(colorScheme: c, fontFamily: 'Figtree', scaffoldBackgroundColor: c.surface);
  final t = base.textTheme;
  TextStyle big(TextStyle? s, double size) => s!.copyWith(
      fontFamily: display, fontWeight: FontWeight.w700, fontSize: size, height: 1.1, letterSpacing: -.4, color: c.onSurface);
  const pill = StadiumBorder();
  final button = ButtonStyle(
      shape: const WidgetStatePropertyAll(pill),
      minimumSize: const WidgetStatePropertyAll(Size(48, 48)),
      textStyle: WidgetStatePropertyAll(t.titleSmall!.copyWith(fontWeight: FontWeight.w600, fontSize: 15)));
  return base.copyWith(
    textTheme: t.copyWith(
      headlineLarge: big(t.headlineLarge, 34),
      headlineMedium: big(t.headlineMedium, 26),
      titleLarge: big(t.titleLarge, 21),
    ),
    appBarTheme: AppBarTheme(
        backgroundColor: c.surface,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        titleTextStyle: big(t.titleLarge, 21)),
    filledButtonTheme: FilledButtonThemeData(style: button),
    outlinedButtonTheme: OutlinedButtonThemeData(style: button),
    textButtonTheme: TextButtonThemeData(style: button),
    bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: c.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28)))),
    dialogTheme: DialogThemeData(
        backgroundColor: c.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: big(t.titleLarge, 22),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24))),
    popupMenuTheme: PopupMenuThemeData(
        color: c.surfaceContainerLowest,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
    snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
    inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.surfaceContainerLowest,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: c.outlineVariant)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: c.outlineVariant))),
  );
}

void toast(BuildContext context, String message) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(message)));

Future<bool> confirm(BuildContext context,
        {required String title, required String body, required String action}) async =>
    await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
              title: Text(title),
              content: Text(body),
              actions: [
                TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
                FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(action)),
              ],
            )) ??
    false;

Future<String?> askText(BuildContext context,
    {required String title, String value = '', required String action, String? hint}) {
  final c = TextEditingController(text: value)
    ..selection = TextSelection(baseOffset: 0, extentOffset: value.length);
  return showDialog<String>(
      context: context,
      builder: (context) {
        void done() {
          if (c.text.trim().isNotEmpty) Navigator.pop(context, c.text.trim());
        }

        return AlertDialog(
          title: Text(title),
          content: TextField(
              controller: c,
              autofocus: true,
              maxLength: 80,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(hintText: hint, counterText: ''),
              onSubmitted: (_) => done()),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
            FilledButton(onPressed: done, child: Text(action)),
          ],
        );
      });
}

/// Runs [task] behind a blocking progress dialog; [progress] is 0..1.
Future<T> withProgress<T>(BuildContext context, String label,
    Future<T> Function(ValueNotifier<double?> progress) task) async {
  final progress = ValueNotifier<double?>(null);
  final nav = Navigator.of(context, rootNavigator: true);
  final route = DialogRoute<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
            canPop: false,
            child: AlertDialog(
              title: Text(label),
              content: ValueListenableBuilder(
                  valueListenable: progress,
                  builder: (_, v, _) => LinearProgressIndicator(value: v, borderRadius: BorderRadius.circular(4))),
            ),
          ));
  nav.push(route);
  try {
    return await task(progress);
  } finally {
    if (route.isActive) nav.removeRoute(route);
  }
}
