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
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart' show TtfParser;

import '../../helpers/cff_font_fixture.dart';
import '../../helpers/pdf_content.dart';

/// 🗣️I-215 (유저 2026-12-10): 「폰트는 그냥 모든 텍스트에 적용되고」 — THE
/// CONTE'S PDF SETS ITS WORDS IN THE WORK'S OWN FAMILY where its files may
/// ride (I-215-Q1 「①은 글꼴 파일을 통째로 넣고, ②만 앱 글꼴 + 경고」): a
/// PostScript-outlined one whole, a TrueType one cut down — or whole where
/// its maker forbids the cutting — and one its maker keeps out of documents
/// in the app's faces. Read back out of the file it writes.
void main() {
  final source = ConteSheetSource(
    cuts: [
      ConteCutSource(
        cutId: const CutId('a'),
        name: 'AB',
        durationFrames: 24,
        cumulativeEndFrames: 24,
        cells: [
          const ConteCellSource(
            startFrame: 0,
            endFrameExclusive: 24,
            pictureFrame: 0,
            action: 'BA',
          ),
        ],
      ),
    ],
  );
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
  }) async => (await tester.runAsync(() async {
    final fonts = await ContePdfFonts.load(family: family, files: files);
    return (
      fonts: fonts,
      pdf: await writeContePdf(
        source: source,
        pages: [layoutConteSheet(source).single],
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
}
