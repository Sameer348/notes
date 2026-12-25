# Inkavo

Handwritten notes, linked planners and PDF markup for Android and iOS. Offline, no accounts, no ads, no tracking.

Package name / Bundle ID: `com.inkavo.handwriting.notes.digital.planner`

```bash
flutter analyze && flutter test
```

Store screenshots: `flutter test tool/screens_test.dart --update-goldens`

## Code

| File | What it does |
| --- | --- |
| `model.dart` | Notebooks, pages and the objects on them, with checked JSON |
| `store.dart` | Files on disk: one folder per notebook, one file per page |
| `ink.dart` | Stroke outlines, erasing, shape recognition |
| `templates.dart` | Printed papers and the planner, drawing and links in one place |
| `page_painter.dart` | Draws a page; loads pictures and PDF pages |
| `editor_*.dart` | Drawing surface, tools, undo |
| `share.dart` | PDF in and out, pictures, backup |

## Release (on the Mac only)

`android/key.properties` and the keystore are ignored by git and never belong here. Create `android/key.properties` with `storeFile`, `storePassword`, `keyAlias` and `keyPassword`, then:

```bash
flutter build appbundle --release
```

Without that file the release bundle stays unsigned.
