import 'dart:convert';

import '../models/fx_preset.dart';
import '../models/import/import_warning.dart';
import 'anicel_file_head.dart';

/// The extension of an fx preset file Anicel writes itself (I-224).
const String anicelFxPresetExtension = 'anifxpreset';

/// Thrown when a file cannot be read as an Anicel fx preset.
class FxPresetFileException extends ImportRefusal {
  const FxPresetFileException(super.reason);
}

/// The format's version. A reader refuses a HIGHER one rather than guess,
/// as every library file's does ([readAnicelFileHead]).
const int fxPresetFileVersion = 1;

/// ONE FX PRESET AS A FILE — what a preset of the library leaves this
/// device as, and comes into another's as, as a company paper leaves as an
/// `.anisheet` (🗣️I-224-Q1 시안 3: 「파일로 내보내기 · 읽어 오기」).
String encodeFxPresetFile(FxPreset preset) => jsonEncode({
  'anicelFxPreset': fxPresetFileVersion,
  'preset': preset.toJson(),
});

FxPreset decodeFxPresetFile(String source) {
  final head = readAnicelFileHead(source, _fxPresetFile, refuse: _refuse);
  return FxPreset.fromJson(head['preset']) ?? _refuse(_notOurs);
}

Never _refuse(ImportWarning reason) => throw FxPresetFileException(reason);

const AnicelFileKind _fxPresetFile = (
  key: 'anicelFxPreset',
  readable: fxPresetFileVersion,
  unreadable: _notOurs,
  notOurs: _notOurs,
  newer: (
    key: 'fxPresetNewer',
    template:
        'This fx preset file was written by a newer version of Anicel '
        '(format {version}); this build reads up to {readable}.',
  ),
);

const ImportWarning _notOurs = ImportWarning(
  'fxPresetNotOurs',
  'This file is not an Anicel fx preset file.',
);
