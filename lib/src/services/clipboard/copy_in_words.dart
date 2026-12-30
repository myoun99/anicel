import 'dart:convert';
import 'dart:io' show zlib;
import 'dart:typed_data';

import '../../core/inflate_into.dart';
import '../persistence/settings_file.dart';

/// A COPY OF THE APP'S IN WORDS — what a copy of values alone goes on the
/// OS's clipboard as, so that it goes wherever text does: into a message, a
/// mail, a note, and from there back into the app by its paste.
///
/// 🗣️the-fx-system-grows-with-its-users-Q5 (유저 2026-12-29): 「추천대로.
/// 글로도 담기는 방식을 확장하는것도 좋다고 생각하긴함. 확장안되도 좋긴한데
/// 아무튼 통일적이면됨」 — one form for whatever a copy holds, not the
/// effects' own: ⛔NO FORMAT IS DEFINED HERE. What it holds is a settings
/// file ([encodeSettingsFile]), each kind of thing by the document its store
/// keeps it in, so what reads a preset's file reads this.
///
/// It is one line: what it is, for who gets it, and between brackets how
/// many bytes that file is and all of it, deflated, by base64 — of letters
/// that no messenger turns into others, as one does a quote or an asterisk.
/// Where lines are broken in it, or words stand round it, it is read still
/// ([readCopyInWords]).
String copyInWords(
  String title,
  Map<String, Map<String, dynamic>> documents,
) {
  final file = utf8.encode(encodeSettingsFile(documents));
  final packed = base64Encode(zlib.encode(file));
  return '$title [$_mark ${file.length}:$packed]';
}

/// What the first copy in words in [text] holds — null where it holds none,
/// or one that is not whole. A settings file's own text is one too.
SettingsFile? readCopyInWords(String text) {
  final found = _copy.firstMatch(text);
  if (found == null) {
    return readSettingsFile(text);
  }
  final length = int.parse(found.group(1)!);
  if (length > _most) {
    return null;
  }
  try {
    final packed = base64Decode(found.group(2)!.replaceAll(_blanks, ''));
    final file = Uint8List(length);
    // Of another length than it says, it is no settings file either: one is
    // whole or does not read.
    inflateInto(packed, file);
    return readSettingsFile(utf8.decode(file));
  } on FormatException {
    return null;
  }
}

const String _mark = 'anicel';

final RegExp _copy = RegExp(
  '\\[$_mark\\s+(\\d{1,9}):([A-Za-z0-9+/=\\s]+)\\]',
);
final RegExp _blanks = RegExp(r'\s+');

/// No copy of values comes near it: a text that says it holds more is not
/// one.
const int _most = 1 << 24;
