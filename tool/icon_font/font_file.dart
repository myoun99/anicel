import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'glyph_shape.dart';

typedef Outlines = List<List<math.Point<double>>>;

/// A TrueType font of [glyphs], the first at [firstCode] and the rest after
/// it, each filling the em's square as its drawing fills its own — which is
/// how Material's icon font stands, and what an [Icon] counts on.
Uint8List fontFile({
  required String family,
  required String version,
  required int firstCode,
  required List<Outlines> glyphs,
}) {
  final shapes = _Bytes();
  final starts = <int>[];
  var mostPoints = 0;
  var mostLines = 0;
  // Glyph 0 is what a code the font has not is drawn with: nothing.
  for (final outlines in [const <List<math.Point<double>>>[], ...glyphs]) {
    starts.add(shapes.length);
    mostLines = math.max(mostLines, outlines.length);
    mostPoints = math.max(
      mostPoints,
      outlines.fold(0, (sum, line) => sum + line.length),
    );
    _glyph(shapes, outlines);
  }
  starts.add(shapes.length);

  final lastCode = firstCode + glyphs.length - 1;
  return _file({
    'OS/2': _Bytes()
      ..u16([4, _em, 400, 5, 0])
      ..u16([_em ~/ 2, _em ~/ 2, 0, 0, _em ~/ 2, _em ~/ 2, 0, _em ~/ 2])
      ..u16([_em ~/ 20, _em ~/ 4, 0])
      ..zeros(10 + 16)
      ..text('ANCL')
      ..u16([0x40, firstCode, lastCode, _em, 0, 0, _em, 0])
      ..zeros(8)
      ..u16([_em ~/ 2, _em, 0, 0x20, 0]),
    'cmap': _cmap(firstCode, glyphs.length),
    'glyf': shapes,
    'head': _Bytes()
      ..u32([0x00010000, 0x00010000, 0, 0x5F0F3CF5])
      ..u16([0x000B, _em])
      ..zeros(16)
      ..u16([0, 0, _em, _em, 0, 8, 2, 1, 0]),
    'hhea': _Bytes()
      ..u32([0x00010000])
      ..u16([_em, 0, 0, _em, 0, 0, _em, 1, 0, 0])
      ..zeros(10)
      ..u16([1]),
    // How far in from its square's left each begins. ⚠️One that says 0 is
    // drawn moved to there.
    'hmtx': _Bytes()..u16([_em, 0, ...glyphs.map(_leftOf)]),
    'loca': _Bytes()..u32(starts),
    'maxp': _Bytes()
      ..u32([0x00010000])
      ..u16([glyphs.length + 1, mostPoints, mostLines, 0, 0, 2])
      ..zeros(16),
    'name': _names(family, version),
    'post': _Bytes()
      ..u32([0x00030000, 0])
      ..zeros(24),
  });
}

/// The version [font] says it is of — what [fontFile] was given.
String? versionOf(Uint8List font) {
  final data = ByteData.sublistView(font);
  for (var i = 0; i < data.getUint16(4); i += 1) {
    final entry = 12 + 16 * i;
    if (latin1.decode(font.sublist(entry, entry + 4)) != 'name') {
      continue;
    }
    final names = data.getUint32(entry + 8);
    final words = names + data.getUint16(names + 4);
    for (var n = 0; n < data.getUint16(names + 2); n += 1) {
      final record = names + 6 + 12 * n;
      if (data.getUint16(record + 6) == 5) {
        final at = words + data.getUint16(record + 10);
        return String.fromCharCodes([
          for (var c = 0; c < data.getUint16(record + 8); c += 2)
            data.getUint16(at + c),
        ]);
      }
    }
  }
  return null;
}

/// The em: 128 of the font's units to one of the drawings'.
const int _em = 3072;
const double _scale = _em / drawnOn;

int _leftOf(Outlines outlines) => [
  for (final line in outlines)
    for (final at in line) (at.x * _scale).round(),
].fold(_em, math.min);

void _glyph(_Bytes into, Outlines outlines) {
  if (outlines.isEmpty) {
    return;
  }
  // The font's y goes up.
  final lines = [
    for (final line in outlines)
      [
        for (final at in line)
          ((at.x * _scale).round(), ((drawnOn - at.y) * _scale).round()),
      ],
  ];
  final all = [for (final line in lines) ...line];
  final xs = [for (final (x, _) in all) x];
  final ys = [for (final (_, y) in all) y];
  into.u16([
    lines.length,
    xs.reduce(math.min),
    ys.reduce(math.min),
    xs.reduce(math.max),
    ys.reduce(math.max),
  ]);
  var last = -1;
  for (final line in lines) {
    into.u16([last += line.length]);
  }
  into.u16([0]);
  // Every point is on its outline, and every step in two bytes.
  for (final _ in all) {
    into.u8([1]);
  }
  for (final way in [xs, ys]) {
    var at = 0;
    for (final to in way) {
      into.u16([to - at]);
      at = to;
    }
  }
  into.pad();
}

_Bytes _cmap(int firstCode, int count) {
  final lastCode = firstCode + count - 1;
  final table = _Bytes()
    // One run of codes, and the one every such table ends with.
    ..u16([4, 32, 0, 4, 4, 1, 0])
    ..u16([lastCode, 0xFFFF, 0, firstCode, 0xFFFF])
    ..u16([1 - firstCode, 1, 0, 0]);
  return _Bytes()
    ..u16([0, 2, 0, 3])
    ..u32([20])
    ..u16([3, 1])
    ..u32([20])
    ..add(table);
}

_Bytes _names(String family, String version) {
  final names = {
    1: family,
    2: 'Regular',
    3: '$family $version',
    4: family,
    5: version,
    6: family.replaceAll(' ', ''),
  };
  final words = _Bytes();
  final table = _Bytes()..u16([0, names.length, 6 + 12 * names.length]);
  names.forEach((id, said) {
    table.u16([3, 1, 0x409, id, 2 * said.length, words.length]);
    words.u16(said.codeUnits);
  });
  return table..add(words);
}

Uint8List _file(Map<String, _Bytes> tables) {
  final count = tables.length;
  final power = count.bitLength - 1;
  final head = _Bytes()
    ..u32([0x00010000])
    ..u16([count, 16 << power, power, 16 * count - (16 << power)]);
  final body = _Bytes();
  int? headAt;
  tables.forEach((tag, table) {
    final at = 12 + 16 * count + body.length;
    if (tag == 'head') {
      headAt = at;
    }
    final long = table.length;
    table.pad();
    head
      ..text(tag)
      ..u32([_sum(table.done()), at, long]);
    body.add(table);
  });
  final file = (head..add(body)).done();
  ByteData.sublistView(
    file,
  ).setUint32(headAt! + 8, (0xB1B0AFBA - _sum(file)) & 0xFFFFFFFF);
  return file;
}

int _sum(Uint8List bytes) {
  final data = ByteData.sublistView(bytes);
  var sum = 0;
  for (var at = 0; at < bytes.length; at += 4) {
    sum = (sum + data.getUint32(at)) & 0xFFFFFFFF;
  }
  return sum;
}

class _Bytes {
  final BytesBuilder _all = BytesBuilder();

  int get length => _all.length;

  void u8(List<int> values) => _all.add([for (final it in values) it & 0xFF]);

  void u16(List<int> values) {
    for (final value in values) {
      u8([value >> 8, value]);
    }
  }

  void u32(List<int> values) {
    for (final value in values) {
      u16([value >> 16, value]);
    }
  }

  void text(String said) => _all.add(latin1.encode(said));
  void zeros(int count) => _all.add(Uint8List(count));
  void add(_Bytes other) => _all.add(other.done());
  void pad() => zeros(-length % 4);
  Uint8List done() => _all.toBytes();
}
