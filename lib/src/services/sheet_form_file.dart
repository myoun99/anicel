import 'dart:convert';
import 'dart:typed_data';

import '../models/import/import_warning.dart';
import '../models/user_sheet_form.dart';
import 'anicel_file_head.dart';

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
/// as every library file's does ([readAnicelFileHead]).
const int sheetFormFileVersion = 1;

String encodeSheetFormFile(SheetFormFile file) => jsonEncode({
  'anicelSheetForm': sheetFormFileVersion,
  'form': file.form.toJson(),
  'picture': base64Encode(file.picture),
});

SheetFormFile decodeSheetFormFile(String source) {
  final head = readAnicelFileHead(source, _sheetFormFile, refuse: _refuse);
  final form = UserSheetForm.fromJson(head['form']);
  final Uint8List picture;
  try {
    picture = base64Decode(head['picture'] as String);
  } on Object {
    _refuse(_notOurs);
  }
  if (form == null || picture.isEmpty) {
    _refuse(_notOurs);
  }
  return (form: form, picture: picture);
}

Never _refuse(ImportWarning reason) => throw SheetFormFileException(reason);

const AnicelFileKind _sheetFormFile = (
  key: 'anicelSheetForm',
  readable: sheetFormFileVersion,
  unreadable: _notOurs,
  notOurs: _notOurs,
  newer: (
    key: 'sheetFormNewer',
    template:
        'This paper file was written by a newer version of Anicel '
        '(format {version}); this build reads up to {readable}.',
  ),
);

const ImportWarning _notOurs = ImportWarning(
  'sheetFormNotOurs',
  'This file is not an Anicel paper file.',
);
