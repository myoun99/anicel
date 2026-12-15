import 'dart:convert';

import '../models/fx_preset.dart';
import '../models/import/import_warning.dart';

/// The extension of an fx preset file Anicel writes itself (I-224).
const String anicelFxPresetExtension = 'anifxpreset';

/// Thrown when a file cannot be read as an Anicel fx preset.
class FxPresetFileException extends ImportRefusal {
  const FxPresetFileException(super.reason);
}

/// The format's version. A reader refuses a HIGHER one rather than guess,
/// as the paper file's does (`sheetFormFileVersion`).
const int fxPresetFileVersion = 1;

/// ONE FX PRESET AS A FILE — what a preset of the library leaves this
/// device as, and comes into another's as, as a company paper leaves as an
/// `.anisheet` (🗣️I-224-Q1 시안 3: 「파일로 내보내기 · 읽어 오기」).
String encodeFxPresetFile(FxPreset preset) => jsonEncode({
  'anicelFxPreset': fxPresetFileVersion,
  'preset': preset.toJson(),
});

FxPreset decodeFxPresetFile(String source) {
  final Object? decoded;
  try {
    decoded = jsonDecode(source);
  } on FormatException {
    throw const FxPresetFileException(_notOurs);
  }
  if (decoded is! Map<String, dynamic>) {
    throw const FxPresetFileException(_notOurs);
  }
  final version = decoded['anicelFxPreset'];
  if (version is! int) {
    throw const FxPresetFileException(_notOurs);
  }
  if (version > fxPresetFileVersion) {
    throw FxPresetFileException(
      ImportWarning(
        'fxPresetNewer',
        'This fx preset file was written by a newer version of Anicel '
            '(format {version}); this build reads up to {readable}.',
        {'version': '$version', 'readable': '$fxPresetFileVersion'},
      ),
    );
  }
  return FxPreset.fromJson(decoded['preset']) ??
      (throw const FxPresetFileException(_notOurs));
}

const ImportWarning _notOurs = ImportWarning(
  'fxPresetNotOurs',
  'This file is not an Anicel fx preset file.',
);
