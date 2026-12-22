import 'dart:convert';
import 'dart:typed_data';

import '../models/user_sheet_form.dart';
import 'persistence/settings_file.dart';
import 'sheet_form_library_service.dart' show sheetFormSettingsFile;

/// The extension 1.0.0 wrote one colour palette under.
const String anicelPaletteExtension = 'anipalette';

/// The extension 1.0.0 wrote one shortcut preset under.
const String anicelShortcutExtension = 'anishortcut';

/// The extension 1.0.0 wrote one company paper under.
const String anicelSheetFormExtension = 'anisheet';

/// The extensions a preset file is known by: the one it is written under
/// ([anicelPresetExtension]), and the three 1.0.0 wrote a kind each under,
/// which are only read.
///
/// 🗣️one-file-type-for-every-preset (유저 2026-12-20, 📨-Q1 = `preset`):
/// one file type for every preset — a brush alone keeps its own
/// (`.anibrush`: 「브러시는 다른 프로툴처럼 지금대로 나누는게 좋을거같기도
/// 하고」).
const List<String> presetFileExtensions = [
  anicelPresetExtension,
  anicelPaletteExtension,
  anicelShortcutExtension,
  anicelSheetFormExtension,
];

/// What the preset file holding [bytes] holds, or null where it is none
/// this build reads.
SettingsFile? readPresetFile(Uint8List bytes) {
  final text = utf8.decode(bytes, allowMalformed: true);
  return readSettingsFile(text) ?? _readPaperOf100(text);
}

/// The paper file 1.0.0 wrote — the one kind with a head of its own — as
/// the paper library's documents it leaves as now.
SettingsFile? _readPaperOf100(String text) {
  try {
    if (jsonDecode(text) case {
      'anicelSheetForm': 1,
      'form': final Object form,
      'picture': final String picture,
    }) {
      final paper = UserSheetForm.fromJson(form);
      return paper == null
          ? null
          : readSettingsFile(
              sheetFormSettingsFile(paper, base64Decode(picture)),
            );
    }
  } on FormatException {
    // No paper file.
  }
  return null;
}
