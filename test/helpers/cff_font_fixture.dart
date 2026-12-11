import 'dart:convert';
import 'dart:typed_data';

/// One glyph of a test font: the letter it is mapped from, its advance in
/// thousandths of an em, and — in a CID-keyed font — its CID.
typedef ProbeGlyph = ({int letter, int advance, int cid});

/// The character collection a CID-keyed test font names.
typedef ProbeCollection = ({String registry, String ordering, int supplement});

/// THE BYTES OF AN OPENTYPE FONT WITH POSTSCRIPT OUTLINES (CFF) THAT SAYS
/// WHAT A TEST WANTS IT TO SAY — every table a PDF writer reads (`head`,
/// `hhea`, `maxp`, `hmtx`, `cmap`, `name`, `OS/2`, `post`, `CFF `), its
/// glyphs mapped and measured, and none of them drawn: each charstring is
/// an empty `endchar`. A file to be carried, not drawn with.
///
/// Glyph 0 is `.notdef`; [glyphs] follow it, in order. With a [collection]
/// the CFF is CID-keyed and its charset — in [charsetFormat] — gives each
/// glyph its `cid`; without, it is name-keyed and the cids are not written.
Uint8List cffFontFileSaying({
  required List<ProbeGlyph> glyphs,
  ProbeCollection? collection,
  int charsetFormat = 0,
  String family = 'Probe Mincho',
  String postScriptName = 'ProbeMincho-Regular',
  int fsType = 0,
  bool withCff = true,
}) {
  final count = glyphs.length + 1;
  final tables = <String, Uint8List>{
    if (withCff)
      'CFF ': _cff(
        postScriptName,
        count,
        collection == null
            ? null
            : (
                collection: collection,
                cids: [for (final glyph in glyphs) glyph.cid],
                format: charsetFormat,
              ),
      ),
    'OS/2': _os2(fsType),
    'cmap': _cmap(glyphs),
    'head': _head(),
    'hhea': _hhea(count),
    'hmtx': _hmtx([1000, for (final glyph in glyphs) glyph.advance]),
    'maxp': _maxp(count),
    'name': _name(family: family, postScriptName: postScriptName),
    'post': ByteData(32).buffer.asUint8List()
      ..setAll(0, const [0, 3, 0, 0]),
  };
  return sfntOf(0x4F54544F, tables);
}

/// [tables] as one font file of [kind], in the order given (a test gives
/// them sorted), each on a four-byte boundary.
Uint8List sfntOf(int kind, Map<String, Uint8List> tables) {
  final directory = ByteData(12 + tables.length * 16)
    ..setUint32(0, kind)
    ..setUint16(4, tables.length);
  final body = BytesBuilder();
  var offset = directory.lengthInBytes;
  var record = 12;
  for (final MapEntry(key: tag, value: table) in tables.entries) {
    final letters = latin1.encode(tag);
    for (var i = 0; i < 4; i += 1) {
      directory.setUint8(record + i, letters[i]);
    }
    directory
      ..setUint32(record + 8, offset)
      ..setUint32(record + 12, table.length);
    final padded = (table.length + 3) & ~3;
    body
      ..add(table)
      ..add(Uint8List(padded - table.length));
    offset += padded;
    record += 16;
  }
  return (BytesBuilder()
        ..add(directory.buffer.asUint8List())
        ..add(body.toBytes()))
      .toBytes();
}

Uint8List _head() => (ByteData(54)
      ..setUint32(0, 0x00010000)
      ..setUint32(12, 0x5F0F3CF5)
      ..setUint16(18, 1000)
      ..setInt16(36, -50)
      ..setInt16(38, -120)
      ..setInt16(40, 1050)
      ..setInt16(42, 880))
    .buffer
    .asUint8List();

Uint8List _hhea(int count) => (ByteData(36)
      ..setUint32(0, 0x00010000)
      ..setInt16(4, 880)
      ..setInt16(6, -120)
      ..setUint16(34, count))
    .buffer
    .asUint8List();

Uint8List _maxp(int count) =>
    (ByteData(6)
          ..setUint32(0, 0x00005000)
          ..setUint16(4, count))
        .buffer
        .asUint8List();

Uint8List _hmtx(List<int> advances) {
  final table = ByteData(advances.length * 4);
  for (var i = 0; i < advances.length; i += 1) {
    table.setUint16(i * 4, advances[i]);
  }
  return table.buffer.asUint8List();
}

/// One format-12 map, a group a glyph.
Uint8List _cmap(List<ProbeGlyph> glyphs) {
  final groups = glyphs.length;
  final table = ByteData(12 + 16 + groups * 12)
    ..setUint16(2, 1)
    ..setUint16(4, 3)
    ..setUint16(6, 10)
    ..setUint32(8, 12)
    ..setUint16(12, 12)
    ..setUint32(16, 16 + groups * 12)
    ..setUint32(24, groups);
  for (var i = 0; i < groups; i += 1) {
    final at = 28 + i * 12;
    table
      ..setUint32(at, glyphs[i].letter)
      ..setUint32(at + 4, glyphs[i].letter)
      ..setUint32(at + 8, i + 1);
  }
  return table.buffer.asUint8List();
}

Uint8List _name({required String family, required String postScriptName}) {
  final records = [(1, family), (6, postScriptName)];
  final strings = BytesBuilder();
  final header = ByteData(6 + records.length * 12)
    ..setUint16(2, records.length)
    ..setUint16(4, 6 + records.length * 12);
  for (var index = 0; index < records.length; index += 1) {
    final (id, text) = records[index];
    final wide = ByteData(text.length * 2);
    for (var i = 0; i < text.length; i += 1) {
      wide.setUint16(i * 2, text.codeUnitAt(i));
    }
    final at = 6 + index * 12;
    header
      ..setUint16(at, 3)
      ..setUint16(at + 2, 1)
      ..setUint16(at + 4, 0x0409)
      ..setUint16(at + 6, id)
      ..setUint16(at + 8, wide.lengthInBytes)
      ..setUint16(at + 10, strings.length);
    strings.add(wide.buffer.asUint8List());
  }
  return (BytesBuilder()
        ..add(header.buffer.asUint8List())
        ..add(strings.toBytes()))
      .toBytes();
}

Uint8List _os2(int fsType) =>
    (ByteData(64)
          ..setUint16(4, 400)
          ..setUint16(8, fsType)
          ..setUint16(62, 0x0040))
        .buffer
        .asUint8List();

/// A `CFF ` table: its header, name, top DICT, strings (the collection's
/// registry and ordering, SIDs 391 and 392), no global subroutines, a
/// charset where the font is CID-keyed, and an `endchar` a glyph.
Uint8List _cff(
  String name,
  int count,
  ({ProbeCollection collection, List<int> cids, int format})? keyed,
) {
  final names = _index([latin1.encode(name)]);
  final strings = _index([
    if (keyed != null) ...[
      latin1.encode(keyed.collection.registry),
      latin1.encode(keyed.collection.ordering),
    ],
  ]);
  final charset = keyed == null ? Uint8List(0) : _charset(keyed);
  final charStrings = _index([for (var i = 0; i < count; i += 1) [14]]);
  // Every operand a five-byte integer, so the DICT's length does not hang
  // on the offsets it holds.
  List<int> number(int value) =>
      (ByteData(5)
            ..setUint8(0, 29)
            ..setInt32(1, value))
          .buffer
          .asUint8List();
  List<int> top(int charsetAt, int charStringsAt) => [
    if (keyed != null) ...[
      ...number(391),
      ...number(392),
      ...number(keyed.collection.supplement),
      12,
      30,
      ...number(charsetAt),
      15,
    ],
    ...number(charStringsAt),
    17,
  ];
  final topLength = _index([top(0, 0)]).length;
  final charsetAt = 4 + names.length + topLength + strings.length + 2;
  final charStringsAt = charsetAt + charset.length;
  return (BytesBuilder()
        ..add(const [1, 0, 4, 4])
        ..add(names)
        ..add(_index([top(charsetAt, charStringsAt)]))
        ..add(strings)
        ..add(const [0, 0])
        ..add(charset)
        ..add(charStrings))
      .toBytes();
}

/// The charset of glyphs 1… — one CID each (format 0), or runs of them
/// with a byte (1) or two (2) to say how many more follow.
Uint8List _charset(({ProbeCollection collection, List<int> cids, int format}) keyed) {
  final out = BytesBuilder()..addByte(keyed.format);
  void u16(int value) => out.add([value >> 8, value & 0xFF]);
  if (keyed.format == 0) {
    keyed.cids.forEach(u16);
    return out.toBytes();
  }
  var at = 0;
  while (at < keyed.cids.length) {
    var left = 0;
    while (at + left + 1 < keyed.cids.length &&
        keyed.cids[at + left + 1] == keyed.cids[at] + left + 1) {
      left += 1;
    }
    u16(keyed.cids[at]);
    if (keyed.format == 1) {
      out.addByte(left);
    } else {
      u16(left);
    }
    at += left + 1;
  }
  return out.toBytes();
}

/// [items] as a CFF INDEX, its offsets a byte each — enough for a test.
Uint8List _index(List<List<int>> items) {
  if (items.isEmpty) {
    return Uint8List(2);
  }
  final out = BytesBuilder()
    ..add([items.length >> 8, items.length & 0xFF, 1]);
  var offset = 1;
  out.addByte(offset);
  for (final item in items) {
    offset += item.length;
    out.addByte(offset);
  }
  items.forEach(out.add);
  return out.toBytes();
}
