import 'dart:convert' show latin1;
import 'dart:io' show File;
import 'dart:typed_data';

import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/conte/conte_sheet_layout.dart';
import 'package:anicel/src/models/conte/conte_sheet_source.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/font_face_facts.dart';
import 'package:anicel/src/ui/conte/conte_words_in.dart';
import 'package:anicel/src/ui/export/conte_pdf_writer.dart';
import 'package:anicel/src/ui/text/imported_fonts.dart' show LetterFaceFile;
import 'package:anicel/src/ui/theme/app_theme.dart' show AppTypography;
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart' show TtfParser;

import '../../helpers/app_faces.dart';
import '../../helpers/cff_font_fixture.dart';
import '../../helpers/pdf_content.dart';

/// 🗣️I-215 (유저 2026-12-10): 「폰트는 그냥 모든 텍스트에 적용되고」 — THE
/// CONTE'S PDF SETS ITS WORDS IN THE WORK'S OWN FAMILY where its files may
/// ride (I-215-Q1 「①은 글꼴 파일을 통째로 넣고, ②만 앱 글꼴 + 경고」): a
/// PostScript-outlined one whole, a TrueType one cut down — or whole where
/// its maker forbids the cutting — and one its maker keeps out of documents
/// in the app's faces. Read back out of the file it writes.
void main() {
  ConteSheetSource sourceNamed(String name, {String action = 'BA'}) =>
      ConteSheetSource(
    cuts: [
      ConteCutSource(
        cutId: const CutId('a'),
        name: name,
        durationFrames: 24,
        cumulativeEndFrames: 24,
        cells: [
          ConteCellSource(
            startFrame: 0,
            endFrameExclusive: 24,
            pictureFrame: 0,
            action: action,
          ),
        ],
      ),
    ],
  );
  final source = sourceNamed('AB');
  final nanum = File('assets/fonts/NanumGothic-Regular.ttf').readAsBytesSync();
  final mincho = cffFontFileSaying(
    glyphs: const [
      (letter: 0x41, advance: 600, cid: 0),
      (letter: 0x42, advance: 600, cid: 0),
    ],
  );

  LetterFaceFile fileOf(Uint8List bytes, {int? fsType = 0}) => (
    name: 'probe-${bytes.length}-$fsType',
    facts: FontFaceFacts(
      family: 'Probe',
      weight: 400,
      italic: false,
      fsType: fsType,
    ),
    read: () async => bytes,
  );

  Future<({ContePdfFonts fonts, Uint8List pdf})> written(
    WidgetTester tester, {
    String? family,
    List<LetterFaceFile> files = const [],
    ConteSheetSource? of,
  }) async => (await tester.runAsync(() async {
    final fonts = await ContePdfFonts.load(family: family, files: files);
    final sheet = of ?? source;
    return (
      fonts: fonts,
      pdf: await writeContePdf(
        source: sheet,
        pages: [layoutConteSheet(sheet).single],
        fonts: fonts,
        words: conteWordsIn(AppLanguage.ja),
      ),
    );
  }))!;

  String nameOf(Uint8List font) => TtfParser(ByteData.sublistView(font)).fontName;

  testWidgets('a PostScript-outlined family rides whole, and sets the '
      'words', (tester) async {
    final (:fonts, :pdf) = await written(
      tester,
      family: 'Probe Mincho',
      files: [fileOf(mincho)],
    );
    expect(fonts.family, 'Probe Mincho', reason: 'measured in it too');
    expect(fonts.faces.first.whole, isFalse, reason: 'its maker allows');
    expect(pdfFontsSetIn(pdf), contains('ProbeMincho-Regular'));
    expect(latin1.decode(pdf), contains('/FontFile3'));
  });

  testWidgets('a TrueType family stands before the app\'s faces — the '
      'Latin the app would set in its own face is set in it', (tester) async {
    final app = await written(tester);
    final own = await written(
      tester,
      family: 'Probe Gothic',
      files: [fileOf(nanum)],
    );
    expect(pdfFontsSetIn(app.pdf), isNot(contains(nameOf(nanum))),
        reason: '⛔전제: the app sets Latin in another face');
    expect(own.fonts.family, 'Probe Gothic');
    expect(pdfFontsSetIn(own.pdf), contains(nameOf(nanum)));
    expect(
      latin1.decode(own.pdf),
      isNot(contains('/Length1 ${nanum.length}')),
      reason: 'cut down',
    );
  });

  testWidgets('a family whose maker forbids the cutting rides whole',
      (tester) async {
    final (:fonts, :pdf) = await written(
      tester,
      family: 'Probe Gothic',
      files: [fileOf(nanum, fsType: 0x0100)],
    );
    expect(fonts.faces.first.whole, isTrue);
    expect(pdfFontsSetIn(pdf), contains(nameOf(nanum)));
    expect(
      latin1.decode(pdf).replaceAll(RegExp(r'\s+'), ''),
      contains('/Length1${nanum.length}'),
    );
  });

  for (final (why, fsType) in [
    ('keeps it out of documents', 0x0002),
    ('says nothing of it', null),
  ]) {
    testWidgets('a family whose maker $why is left out — the words set, '
        'measured and broken in the app\'s faces', (tester) async {
      final app = await written(tester);
      final (:fonts, :pdf) = await written(
        tester,
        family: 'Probe Gothic',
        files: [fileOf(nanum, fsType: fsType)],
      );
      expect(fonts.family, isNull);
      expect(fonts.faces, hasLength(app.fonts.faces.length));
      expect(pdfFontsSetIn(pdf), pdfFontsSetIn(app.pdf));
    });
  }

  testWidgets('a family with no file here is printed in the app\'s faces',
      (tester) async {
    final app = await written(tester);
    final (:fonts, :pdf) = await written(tester, family: 'Probe Gothic');
    expect(fonts.family, isNull);
    expect(pdfFontsSetIn(pdf), pdfFontsSetIn(app.pdf));
  });

  testWidgets('the words are measured in the face they print in — a centred '
      'name stands centred by its own width', (tester) async {
    await tester.runAsync(loadTheAppFaces);
    // Letters the two faces set 13.1 and 16.6 pt wide at 9 pt.
    const name = 'xyz';
    const other = 'Nanum Gothic';
    final sheet = sourceNamed(name);
    final page = layoutConteSheet(sheet).single;
    final slot = page.cutBands.single.cutRect;
    // A cut's name: 9 pt, bold ([conteSheetMarks]).
    double widthIn(String file) {
      final font = TtfParser(ByteData.sublistView(File(file).readAsBytesSync()));
      return 9 *
          name.runes.fold<double>(
            0,
            (sum, letter) =>
                sum +
                font.glyphInfoMap[font.charToGlyphIndexMap[letter]!]!.advanceWidth,
          );
    }

    final own = widthIn(AppTypography.bundledFallbackFiles.bold);
    final app = widthIn(AppTypography.bundledFiles.bold);
    expect((own - app).abs(), greaterThan(1), reason: '⛔전제: the faces differ');
    final (:fonts, :pdf) = await written(tester, family: other, of: sheet);
    expect(fonts.family, other, reason: "⛔전제: the app's face is the work's");
    final origin = pdfTextOrigins(pdf).singleWhere(
      (at) =>
          at.dx >= slot.left &&
          at.dx <= slot.right &&
          at.dy >= page.metrics.pageHeight - slot.bottom &&
          at.dy <= page.metrics.pageHeight - slot.top,
    );
    expect(origin.dx, closeTo(slot.center.dx - own / 2, 0.3));
  });

  testWidgets("a face read as a part of a larger file — a project's — rides "
      'all the same', (tester) async {
    final larger = Uint8List(nanum.length + 16)..setAll(16, nanum);
    final (:fonts, :pdf) = await written(
      tester,
      family: 'Probe Gothic',
      files: [fileOf(Uint8List.sublistView(larger, 16))],
    );
    expect(fonts.family, 'Probe Gothic');
    expect(pdfFontsSetIn(pdf), contains(nameOf(nanum)));
  });

  testWidgets('the words are broken into lines by the face they print in',
      (tester) async {
    await tester.runAsync(loadTheAppFaces);
    // Letters the work's face sets a fifth narrower than the app's first.
    final sheet = sourceNamed('1', action: List.filled(30, 'xyz').join(' '));
    final page = layoutConteSheet(sheet).single;
    final column = page.cells.single.actionRect;
    int linesIn(Uint8List pdf) => pdfTextOrigins(pdf)
        .where(
          (at) =>
              at.dx >= column.left &&
              at.dx <= column.right &&
              at.dy >= page.metrics.pageHeight - column.bottom &&
              at.dy <= page.metrics.pageHeight - column.top,
        )
        .length;
    final app = await written(tester, of: sheet);
    final own = await written(tester, family: 'Nanum Gothic', of: sheet);
    expect(linesIn(app.pdf), greaterThan(2), reason: '⛔전제: the words wrap');
    expect(linesIn(own.pdf), lessThan(linesIn(app.pdf)));
  });
}
