import 'dart:convert';
import 'dart:typed_data';

import '../models/import/import_warning.dart';
import '../models/user_sheet_form.dart';

/// The extension of a company paper file Anicel writes itself (I-197).
const String anicelSheetFormExtension = 'anisheet';

/// ONE COMPANY PAPER AS A FILE — what a paper of the library leaves this
/// device as, and comes into another's as (🗣️I-197, 유저 2026-12-07: 「물론
/// 브러시 프리셋처럼 이거도 개별로 내보내기 가능」): the numbers it was fitted
/// with and the picture they were fitted on, in one file of our own, as a
/// brush leaves as an `.anibrush`.
///
/// ⚠️THE PICTURE TRAVELS INLINE: the library keeps it as a file of its
/// folder under a name the receiving library mints anew, so the name the
/// form says is the sender's and is not read.
typedef SheetFormFile = ({UserSheetForm form, Uint8List picture});

/// Thrown when a file cannot be read as an Anicel company paper.
class SheetFormFileException extends ImportRefusal {
  const SheetFormFileException(super.reason);
}

/// The format's version. A reader refuses a HIGHER one rather than guess,
/// as the brush file's does (`brushPackVersion`).
const int sheetFormFileVersion = 1;

String encodeSheetFormFile(SheetFormFile file) => jsonEncode({
  'anicelSheetForm': sheetFormFileVersion,
  'form': file.form.toJson(),
  'picture': base64Encode(file.picture),
});

SheetFormFile decodeSheetFormFile(String source) {
  final Object? decoded;
  try {
    decoded = jsonDecode(source);
  } on FormatException {
    throw const SheetFormFileException(_notOurs);
  }
  if (decoded is! Map<String, dynamic>) {
    throw const SheetFormFileException(_notOurs);
  }
  final version = decoded['anicelSheetForm'];
  if (version is! int) {
    throw const SheetFormFileException(_notOurs);
  }
  if (version > sheetFormFileVersion) {
    throw SheetFormFileException(
      ImportWarning(
        'sheetFormNewer',
        'This paper file was written by a newer version of Anicel '
            '(format {version}); this build reads up to {readable}.',
        {'version': '$version', 'readable': '$sheetFormFileVersion'},
      ),
    );
  }
  final form = UserSheetForm.fromJson(decoded['form']);
  final Uint8List picture;
  try {
    picture = base64Decode(decoded['picture'] as String);
  } on Object {
    throw const SheetFormFileException(_notOurs);
  }
  if (form == null || picture.isEmpty) {
    throw const SheetFormFileException(_notOurs);
  }
  return (form: form, picture: picture);
}

const ImportWarning _notOurs = ImportWarning(
  'sheetFormNotOurs',
  'This file is not an Anicel paper file.',
);
