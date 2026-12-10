import 'dart:convert' show latin1;
import 'dart:io' show File;
import 'dart:typed_data';

import 'package:anicel/src/services/font_file_reader.dart';
import 'package:anicel/src/services/pdf/pdf_whole_font.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';

import '../../helpers/cff_font_fixture.dart';
import '../../helpers/font_file_fixture.dart' show fontCollectionOf;
import '../../helpers/pdf_content.dart';

/// 🗣️I-215-Q1 (유저 2026-12-10): 「①은 글꼴 파일을 통째로 넣고, ②만 앱 글꼴
/// + 경고」 — A FONT WITH POSTSCRIPT OUTLINES RIDES THE PDF WHOLE: the
/// package writes TrueType outlines only, and a CFF font — the common form
/// of the Japanese and Korean faces people buy — came out of it with no
/// letters. Read back out of the file it writes.
void main() {
  // 'A' and 'あ' as Adobe-Japan1 numbers them — CIDs that are not the
  // glyphs' places in the font.
  const glyphs = <ProbeGlyph>[
    (letter: 0x41, advance: 600, cid: 34),
    (letter: 0x3042, advance: 1000, cid: 843),
  ];
  const japan1 = (registry: 'Adobe', ordering: 'Japan1', supplement: 6);

  Future<String> pdfSetting(
    String text,
    Uint8List font, {
    bool sets = true,
  }) async {
    final document = PdfDocument();
    final page = PdfPage(document, pageFormat: PdfPageFormat.a4);
    final whole = PdfWholeFont(document, ByteData.sublistView(font));
    if (sets) {
      page.getGraphics().drawString(whole, 12, text, 10, 10);
    }
    final pdf = await document.save();
    return [latin1.decode(pdf), ...pdfStreams(pdf)].join('\n');
  }

  String squeezed(String text) => text.replaceAll(RegExp(r'\s+'), '');

  group('a CID-keyed CFF font', () {
    for (final format in [0, 1, 2]) {
      test('is addressed by its charset\'s CIDs (format $format), and its '
          'words come back as they were set', () async {
        final pdf = await pdfSetting(
          'Aあ',
          cffFontFileSaying(
            glyphs: glyphs,
            collection: japan1,
            charsetFormat: format,
          ),
        );
        expect(pdf, contains('[<0022034B>]TJ'));
        expect(pdf, contains('<0022> <0041>'));
        expect(pdf, contains('<034B> <3042>'));
        expect(squeezed(pdf), contains('/W[34[600]843[1000]]'));
      });
    }

    test('rides whole as OpenType under a CIDFontType0 that names its '
        'collection', () async {
      final font = cffFontFileSaying(glyphs: glyphs, collection: japan1);
      final pdf = await pdfSetting('A', font);
      expect(pdf, contains('/CIDFontType0'));
      expect(pdf, contains('/FontFile3'));
      expect(pdf, contains('/OpenType'));
      expect(squeezed(pdf), contains('/Ordering(Japan1)'));
      expect(squeezed(pdf), contains('/Supplement6'));
      expect(pdf, contains(latin1.decode(font)), reason: 'whole, as it is');
      expect(pdf, isNot(contains('/CIDToGIDMap')));
    });
  });

  test('a CFF font that is not CID-keyed is addressed by its glyphs\' '
      'places', () async {
    final pdf = await pdfSetting('Aあ', cffFontFileSaying(glyphs: glyphs));
    expect(pdf, contains('[<00010002>]TJ'));
    expect(squeezed(pdf), contains('/Ordering(Identity)'));
  });

  test('a TrueType face rides whole under a CIDFontType2, addressed by its '
      'glyphs\' places', () async {
    final font = File('assets/fonts/NanumGothic-Regular.ttf').readAsBytesSync();
    final pdf = await pdfSetting('A', font);
    expect(pdf, contains('/CIDFontType2'));
    expect(pdf, contains('/FontFile2'));
    expect(squeezed(pdf), contains('/CIDToGIDMap/Identity'));
    expect(squeezed(pdf), contains('/Length1${font.length}'));
  });

  test('a face nobody set words in is not written at all', () async {
    final font = cffFontFileSaying(glyphs: glyphs, collection: japan1);
    final pdf = await pdfSetting('A', font, sets: false);
    expect(pdf, isNot(contains('/FontFile3')));
    expect(pdf, isNot(contains('/CIDFontType0')));
  });

  test('what it measures is the font\'s own advance', () {
    final document = PdfDocument();
    final whole = PdfWholeFont(
      document,
      ByteData.sublistView(cffFontFileSaying(glyphs: glyphs)),
    );
    expect(whole.stringMetrics('Aあ').advanceWidth, closeTo(1.6, 1e-9));
    expect(whole.isRuneSupported(0x3042), isTrue);
    expect(whole.isRuneSupported(0x3044), isFalse);
  });

  test('a PostScript face with no CFF table it can read — a variable '
      'font\'s CFF2 — is not one it carries', () {
    ByteData of(Uint8List bytes) => ByteData.sublistView(bytes);
    expect(
      PdfWholeFont.carries(of(cffFontFileSaying(glyphs: glyphs))),
      isTrue,
    );
    expect(
      PdfWholeFont.carries(
        of(cffFontFileSaying(glyphs: glyphs, withCff: false)),
      ),
      isFalse,
    );
  });

  test('the first face of a collection is written out as a file of its own '
      'that reads as that face', () {
    final face = cffFontFileSaying(glyphs: glyphs, collection: japan1);
    final other = cffFontFileSaying(glyphs: glyphs, family: 'Probe Gothic');
    final alone = standaloneFontFace(fontCollectionOf([face, other]))!;
    expect(readFontFaceFacts(alone)!.family, 'Probe Mincho');
    final parser = TtfParser(ByteData.sublistView(alone));
    expect(parser.charToGlyphIndexMap[0x3042], 2);
    expect(standaloneFontFace(face), same(face));
  });
}
