import 'dart:convert';
import 'dart:typed_data';

import 'clip_container.dart' show ClipFormatException;
import 'clip_track_clip.dart' show clipUuidKey;

/// The layers put up on one light table (ライトテーブル), as [clipUuidKey]
/// spells them — of a `LightTableInfo`, which a cel's row holds for the
/// table of its own and the root folder's for the canvas's.
///
/// ⚠️A CEL THAT HAS A TABLE STANDS ON IT ITSELF, as a copy the user put
/// nowhere (`isselfmirror`): switching the light table on writes that one,
/// and it is none of these. Measured on sixteen files saved for it
/// (2026-12-22, memory `csp-clip-format-notes`).
///
/// ## Format, as those files and three of the user's hold it
///
/// Big-endian:
///
///   record := count of head fields · (text · value)… · count · items
///   count  := u8 how many bytes · those bytes (none for 0)
///   text   := count of bytes · UTF-8
///   value  := u8 kind · its body: 0x06 a text, 0x49 a u32 length and a
///             record, any other a u8 length and a number
///
/// The table's items are records with no name before them; an entry's are
/// a name and a value each.
Set<String> clipLayersOnLightTable(Uint8List info) {
  final table = _RecordReader(info);
  return {
    for (var left = table.itemCount(); left > 0; left -= 1)
      if (_putUp(table.value()) case final String layer) clipUuidKey(layer),
  };
}

/// The layer one [entry] of a table names — null for the table's own cel.
Object? _putUp(Object entry) {
  if (entry is! Uint8List) {
    throw const ClipFormatException('a light table holds what is no record');
  }
  final reader = _RecordReader(entry);
  final said = {
    for (var left = reader.itemCount(); left > 0; left -= 1)
      reader.text(): reader.value(),
  };
  final itself = switch (said['isselfmirror']) {
    final Uint8List number => number.any((byte) => byte != 0),
    _ => false,
  };
  return itself ? null : said['referlayerid'];
}

final class _RecordReader {
  _RecordReader(this._bytes);

  final Uint8List _bytes;
  var _at = 0;

  /// How many items follow, past the head's own fields.
  int itemCount() {
    for (var left = _count(); left > 0; left -= 1) {
      text();
      value();
    }
    return _count();
  }

  String text() => utf8.decode(_take(_count()), allowMalformed: true);

  /// A text, or the bytes of a number or of a record.
  Object value() => switch (_number(1)) {
    0x06 => text(),
    0x49 => _take(_number(4)),
    _ => _take(_number(1)),
  };

  int _count() => _number(_number(1));

  int _number(int size) =>
      _take(size).fold(0, (value, byte) => value << 8 | byte);

  Uint8List _take(int size) {
    if (size < 0 || size > _bytes.length - _at) {
      throw ClipFormatException('a light table record ends inside it at $_at');
    }
    _at += size;
    return Uint8List.sublistView(_bytes, _at - size, _at);
  }
}
