import 'dart:convert' show latin1;
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
// The package writes its object model — dictionaries, numbers, streams —
// from behind this one door, and a font of a kind it does not write is
// built from those (I-215-Q1, below). Pinned by the tests that read the
// PDF it writes (`a_whole_font_rides_the_pdf_test.dart`).
// ignore: implementation_imports
import 'package:pdf/src/priv.dart';

/// A FONT CARRIED WHOLE, as its file is: one with PostScript outlines (CFF)
/// as `FontFile3`/`OpenType` under a `CIDFontType0`, or a TrueType one as
/// `FontFile2` under a `CIDFontType2` — either addressed glyph by glyph
/// (`Identity-H`) from one Type0 font, with a `ToUnicode` map that gives the
/// words back to whoever copies or searches them.
///
/// 🗣️I-215-Q1 (유저 2026-12-10, of four answers): 「①은 글꼴 파일을 통째로
/// 넣고, ②만 앱 글꼴 + 경고」 — the package writes TrueType outlines only
/// ([PdfTtfFont], which cuts a font down to the glyphs a page uses), and a
/// font with PostScript outlines came out of it with no letters. A CFF font
/// is the common form of the Japanese and Korean faces people buy.
///
/// A TrueType face rides here only when its maker forbids subsetting
/// (`FontFaceFacts.ridesOnlyWhole`); every other one is cut down by the
/// package, as the app's own faces are.
///
/// It is written only where a page sets words in it: a face nobody used —
/// the bold of a sheet with no bold words — leaves the file as small as it
/// was.
class PdfWholeFont extends PdfFont {
  PdfWholeFont(PdfDocument document, ByteData bytes)
    : font = TtfParser(bytes),
      _bytes = bytes,
      _postScript = bytes.getUint32(0) == _postScriptOutlines,
      super.create(document, subtype: '/Type0') {
    _glyphs = _postScript ? CffGlyphs.of(bytes, font) : null;
    _advances = _advancesOf(bytes, font);
    _file = PdfObjectStream(document, isBinary: true);
    _descriptor = PdfObject<PdfDict>(
      document,
      params: PdfDict.values({'/Type': const PdfName('/FontDescriptor')}),
    );
    _toUnicode = PdfObjectStream(document);
    _setInUse(false);
  }

  static const int _postScriptOutlines = 0x4F54544F; // 'OTTO'

  final TtfParser font;
  final ByteData _bytes;
  final bool _postScript;
  late final CffGlyphs? _glyphs;
  late final List<int> _advances;
  late final PdfObjectStream _file;
  late final PdfObject<PdfDict> _descriptor;
  late final PdfObjectStream _toUnicode;

  /// Each CID a page has set, and the letter it was set for.
  final Map<int, int> _lettersByCid = {};

  /// Whether the file is one this can carry: a CFF one whose `CFF ` table
  /// it can read (a variable font's `CFF2` it cannot), or a TrueType one.
  static bool carries(ByteData bytes) {
    if (bytes.lengthInBytes < 12) {
      return false;
    }
    if (!outlinedInPostScript(bytes)) {
      return true;
    }
    try {
      return CffGlyphs.of(bytes, TtfParser(bytes)) != null;
    } on RangeError {
      // A table that says it lies outside its own file.
      return false;
    }
  }

  /// Whether [bytes] are a face with PostScript outlines — one the package
  /// cannot write, which rides whole or not at all.
  static bool outlinedInPostScript(ByteData bytes) =>
      bytes.lengthInBytes >= 4 && bytes.getUint32(0) == _postScriptOutlines;

  void _setInUse(bool used) {
    inUse = used;
    _file.inUse = used;
    _descriptor.inUse = used;
    _toUnicode.inUse = used;
  }

  /// The font's PostScript name, as a PDF name may spell it.
  @override
  String get fontName => font.fontName.replaceAll(_notInAName, '-');

  static final RegExp _notInAName = RegExp(r'[^!-~]|[/#()<>\[\]{}%]');

  @override
  double get ascent => font.ascent / font.unitsPerEm;

  @override
  double get descent => font.descent / font.unitsPerEm;

  @override
  int get unitsPerEm => font.unitsPerEm;

  int _glyphOf(int rune) => font.charToGlyphIndexMap[rune] ?? 0;

  /// The CID [glyph] is addressed by: its own index for TrueType and for a
  /// CFF font that is not CID-keyed, its charset's CID for one that is.
  int _cidOf(int glyph) => _glyphs?.cidOf(glyph) ?? glyph;

  double _advanceOf(int glyph) {
    if (_advances.isEmpty) {
      return 0;
    }
    return _advances[glyph < _advances.length ? glyph : _advances.length - 1] /
        font.unitsPerEm;
  }

  @override
  PdfFontMetrics glyphMetrics(int charCode) {
    final advance = _advanceOf(_glyphOf(charCode));
    return PdfFontMetrics(
      left: 0,
      top: descent,
      right: advance,
      bottom: ascent,
      advanceWidth: advance,
    );
  }

  @override
  PdfFontMetrics stringMetrics(String s, {double letterSpacing = 0}) {
    if (s.isEmpty) {
      return PdfFontMetrics.zero;
    }
    return PdfFontMetrics.append(
      s.runes.map(glyphMetrics),
      letterSpacing: letterSpacing,
    );
  }

  @override
  bool isRuneSupported(int charCode) =>
      font.charToGlyphIndexMap.containsKey(charCode);

  @override
  void putText(PdfStream stream, String text) {
    _setInUse(true);
    stream.putByte(0x3c);
    for (final rune in text.runes) {
      final cid = _cidOf(_glyphOf(rune));
      _lettersByCid.putIfAbsent(cid, () => rune);
      stream.putBytes(latin1.encode(_hex4(cid)));
    }
    stream.putByte(0x3e);
  }

  @override
  void prepare() {
    super.prepare();
    _file.buf.putBytes(_bytes.buffer.asUint8List(
      _bytes.offsetInBytes,
      _bytes.lengthInBytes,
    ));
    if (_postScript) {
      _file.params['/Subtype'] = const PdfName('/OpenType');
    } else {
      _file.params['/Length1'] = PdfNum(_bytes.lengthInBytes);
    }
    _describe();
    final system = _glyphs?.system;
    params['/BaseFont'] = PdfName('/$fontName');
    params['/Encoding'] = const PdfName('/Identity-H');
    params['/ToUnicode'] = _toUnicode.ref();
    params['/DescendantFonts'] = PdfArray([
      PdfDict.values({
        '/Type': const PdfName('/Font'),
        '/Subtype': PdfName(_postScript ? '/CIDFontType0' : '/CIDFontType2'),
        '/BaseFont': PdfName('/$fontName'),
        '/CIDSystemInfo': PdfDict.values({
          '/Registry': PdfString.fromString(system?.registry ?? 'Adobe'),
          '/Ordering': PdfString.fromString(system?.ordering ?? 'Identity'),
          '/Supplement': PdfNum(system?.supplement ?? 0),
        }),
        '/FontDescriptor': _descriptor.ref(),
        '/DW': const PdfNum(1000),
        '/W': PdfArray(_widths()),
        if (!_postScript) '/CIDToGIDMap': const PdfName('/Identity'),
      }),
    ]);
    _toUnicode.buf.putString(_toUnicodeMap());
  }

  void _describe() {
    int em(num units) => (units * 1000 / font.unitsPerEm).round();
    _descriptor.params
      ..['/FontName'] = PdfName('/$fontName')
      ..[_postScript ? '/FontFile3' : '/FontFile2'] = _file.ref()
      ..['/Flags'] = const PdfNum(4)
      ..['/FontBBox'] = PdfArray.fromNum([
        em(font.xMin),
        em(font.yMin),
        em(font.xMax),
        em(font.yMax),
      ])
      ..['/Ascent'] = PdfNum(em(font.ascent))
      ..['/Descent'] = PdfNum(em(font.descent))
      ..['/ItalicAngle'] = const PdfNum(0)
      ..['/CapHeight'] = PdfNum(em(font.ascent))
      ..['/StemV'] = const PdfNum(80);
  }

  /// The width of every CID a page set, in thousandths of an em.
  List<PdfDataType> _widths() {
    final glyphsByCid = <int, int>{
      for (final MapEntry(key: cid, value: rune) in _lettersByCid.entries)
        cid: _glyphOf(rune),
    };
    return [
      for (final cid in glyphsByCid.keys.toList()..sort()) ...[
        PdfNum(cid),
        PdfArray([PdfNum((_advanceOf(glyphsByCid[cid]!) * 1000).round())]),
      ],
    ];
  }

  /// The words back from the CIDs: each set CID and the letter it was set
  /// for, a hundred to a block as the format allows.
  String _toUnicodeMap() {
    final cids = _lettersByCid.keys.toList()..sort();
    final out = StringBuffer()
      ..writeln('/CIDInit /ProcSet findresource begin')
      ..writeln('12 dict begin')
      ..writeln('begincmap')
      ..writeln(
        '/CIDSystemInfo << /Registry (Adobe) /Ordering (UCS) '
        '/Supplement 0 >> def',
      )
      ..writeln('/CMapName /Adobe-Identity-UCS def')
      ..writeln('/CMapType 2 def')
      ..writeln('1 begincodespacerange')
      ..writeln('<0000> <FFFF>')
      ..writeln('endcodespacerange');
    for (var start = 0; start < cids.length; start += 100) {
      final block = cids.skip(start).take(100).toList();
      out.writeln('${block.length} beginbfchar');
      for (final cid in block) {
        out.writeln('<${_hex4(cid)}> <${_utf16Of(_lettersByCid[cid]!)}>');
      }
      out.writeln('endbfchar');
    }
    out
      ..writeln('endcmap')
      ..writeln('CMapName currentdict /CMap defineresource pop')
      ..writeln('end')
      ..writeln('end');
    return out.toString();
  }

  static String _hex4(int value) =>
      value.toRadixString(16).padLeft(4, '0').toUpperCase();

  static String _utf16Of(int rune) {
    if (rune < 0x10000) {
      return _hex4(rune);
    }
    final above = rune - 0x10000;
    return _hex4(0xD800 + (above >> 10)) + _hex4(0xDC00 + (above & 0x3FF));
  }

  /// Every glyph's advance, in the font's units, as `hmtx` keeps them: the
  /// glyphs past the last long metric share its advance.
  static List<int> _advancesOf(ByteData bytes, TtfParser font) {
    final at = font.tableOffsets['hmtx'];
    if (at == null) {
      return const [];
    }
    final count = font.numOfLongHorMetrics;
    return [for (var i = 0; i < count; i += 1) bytes.getUint16(at + i * 4)];
  }
}

/// What a font's `CFF ` table says that a PDF must know of its glyphs:
/// whether it is CID-keyed and, where it is, the character collection it
/// names ([system]) and each glyph's CID ([cidOf]).
///
/// A PDF addresses the glyphs of a CID-keyed CFF font BY CID, read through
/// the font's charset, and those of any other CFF font by glyph index — and
/// a Japanese font's CIDs are not its glyph indices.
class CffGlyphs {
  CffGlyphs._(this.system, this._cids);

  /// The `ROS` of a CID-keyed font; null for one that is not.
  final ({String registry, String ordering, int supplement})? system;

  /// Each glyph's CID, by glyph index; null where the glyph is its own.
  final List<int>? _cids;

  int cidOf(int glyph) {
    final cids = _cids;
    if (cids == null || glyph >= cids.length) {
      return glyph;
    }
    return cids[glyph];
  }

  /// Reads the `CFF ` table of [bytes] — null where there is none or it is
  /// not one this reads.
  static CffGlyphs? of(ByteData bytes, TtfParser font) {
    final start = font.tableOffsets['CFF '];
    if (start == null) {
      return null;
    }
    try {
      return _CffTable(bytes, start).glyphs(font.numGlyphs);
    } on RangeError {
      return null;
    }
  }
}

/// One `CFF ` table, read as far as [CffGlyphs] needs: its header, its name
/// INDEX, its top DICT, its strings and its charset.
class _CffTable {
  _CffTable(this._data, this._start);

  final ByteData _data;
  final int _start;

  /// The standard strings a SID under this names — none of which is a
  /// registry or an ordering this reads.
  static const int _standardStrings = 391;

  CffGlyphs? glyphs(int glyphCount) {
    final names = _index(_start + _data.getUint8(_start + 2));
    final tops = _index(names.end);
    if (tops.items.isEmpty) {
      return null;
    }
    final strings = _index(tops.end);
    final top = _dict(tops.items.first);
    final ros = top[_rosOperator];
    if (ros == null || ros.length < 3) {
      return CffGlyphs._(null, null);
    }
    String? stringOf(int sid) {
      final at = sid - _standardStrings;
      if (at < 0 || at >= strings.items.length) {
        return null;
      }
      final (from, to) = strings.items[at];
      return latin1.decode(_data.buffer.asUint8List(
        _data.offsetInBytes + from,
        to - from,
      ));
    }

    final charset = top[_charsetOperator];
    return CffGlyphs._(
      (
        registry: stringOf(ros[0]) ?? 'Adobe',
        ordering: stringOf(ros[1]) ?? 'Identity',
        supplement: ros[2],
      ),
      charset == null || charset.isEmpty
          ? null
          : _charset(_start + charset.first, glyphCount),
    );
  }

  static const int _charsetOperator = 15;
  static const int _rosOperator = 1230;

  /// Each glyph's CID, as the charset at [at] gives them: glyph 0 is CID 0,
  /// and the rest are listed one by one (format 0) or as runs (1 and 2).
  List<int> _charset(int at, int glyphCount) {
    final cids = List<int>.filled(glyphCount, 0);
    final format = _data.getUint8(at);
    var glyph = 1;
    var cursor = at + 1;
    while (glyph < glyphCount) {
      if (format == 0) {
        cids[glyph] = _data.getUint16(cursor);
        cursor += 2;
        glyph += 1;
        continue;
      }
      final first = _data.getUint16(cursor);
      final left = format == 1
          ? _data.getUint8(cursor + 2)
          : _data.getUint16(cursor + 2);
      cursor += format == 1 ? 3 : 4;
      for (var step = 0; step <= left && glyph < glyphCount; step += 1) {
        cids[glyph] = first + step;
        glyph += 1;
      }
    }
    return cids;
  }

  /// An INDEX at [at]: where each item lies, and where the INDEX ends.
  ({List<(int, int)> items, int end}) _index(int at) {
    final count = _data.getUint16(at);
    if (count == 0) {
      return (items: const [], end: at + 2);
    }
    final size = _data.getUint8(at + 2);
    int offset(int index) {
      var value = 0;
      for (var byte = 0; byte < size; byte += 1) {
        value = value << 8 | _data.getUint8(at + 3 + index * size + byte);
      }
      return value;
    }

    final base = at + 2 + (count + 1) * size;
    return (
      items: [
        for (var index = 0; index < count; index += 1)
          (base + offset(index), base + offset(index + 1)),
      ],
      end: base + offset(count),
    );
  }

  /// A DICT lying in [span]: each operator and the whole-number operands
  /// before it (a real is skipped, and read as zero).
  Map<int, List<int>> _dict((int, int) span) {
    final (from, to) = span;
    final entries = <int, List<int>>{};
    var operands = <int>[];
    var at = from;
    while (at < to) {
      final b0 = _data.getUint8(at);
      if (b0 <= 21) {
        final operator = b0 == 12 ? 1200 + _data.getUint8(at + 1) : b0;
        at += b0 == 12 ? 2 : 1;
        entries[operator] = operands;
        operands = <int>[];
        continue;
      }
      final (value, next) = _operand(b0, at);
      operands.add(value);
      at = next;
    }
    return entries;
  }

  /// The operand that begins with [b0] at [at], and where the next begins.
  (int, int) _operand(int b0, int at) {
    if (b0 == 28) {
      return (_data.getInt16(at + 1), at + 3);
    }
    if (b0 == 29) {
      return (_data.getInt32(at + 1), at + 5);
    }
    if (b0 == 30) {
      var cursor = at + 1;
      while (_data.getUint8(cursor) & 0x0F != 0x0F &&
          _data.getUint8(cursor) >> 4 != 0x0F) {
        cursor += 1;
      }
      return (0, cursor + 1);
    }
    if (b0 >= 32 && b0 <= 246) {
      return (b0 - 139, at + 1);
    }
    if (b0 >= 247 && b0 <= 250) {
      return ((b0 - 247) * 256 + _data.getUint8(at + 1) + 108, at + 2);
    }
    if (b0 >= 251 && b0 <= 254) {
      return (-(b0 - 251) * 256 - _data.getUint8(at + 1) - 108, at + 2);
    }
    // A reserved byte: nothing this reads lies past it.
    throw RangeError('a reserved CFF DICT byte');
  }
}
