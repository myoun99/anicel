import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/cut_metadata.dart';
import 'package:anicel/src/models/sheet_memo_side.dart';
import 'package:anicel/src/models/timesheet_document.dart';
import 'package:anicel/src/ui/timesheet/timesheet_document_painter.dart';
import 'package:anicel/src/ui/timesheet/timesheet_words_in.dart';

import '../../helpers/canvas_on_its_pixels.dart';

/// 🗣️F-740 (유저 2026-12-21): 「업계에서 사실상 두번째 이후 페이지의
/// 메모란에 뭐 쓰는거 본적없음 … 우리앱도 첫번째 페이지에만 메모란
/// 작성가능하게. 두번째부턴 삭제」 — the first page's band prints the memos,
/// and a later page's prints none. ↩️F-301 (유저 2026-10-05) printed each
/// page's own.
void main() {
  TimesheetDocumentLayout layoutWith({String memo = '', String right = ''}) =>
      TimesheetDocumentLayout(
        document: TimesheetDocument.fromCut(
          cut: Cut(
            id: const CutId('c'),
            name: '1',
            layers: const [],
            duration: 200,
            canvasSize: const CanvasSize(width: 1920, height: 1080),
            metadata: CutMetadata(memo: memo, rightMemo: right),
          ),
          projectName: 'P',
          fps: 24,
        ),
      );

  testWidgets('🎯the memos print on the first page alone: a later page\'s '
      'band is as blank as with none', (tester) async {
    final empty = layoutWith();
    expect(empty.pageIndexes, [0, 1], reason: '⛔전제: two pages');
    final size = empty.documentSize;
    final width = size.width.ceil();

    /// The bytes [layout]'s sheet paints inside page [page]'s memo band.
    Future<Uint8List> band(TimesheetDocumentLayout layout, int page) async {
      final recorder = ui.PictureRecorder();
      TimesheetDocumentPainter(
        words: timesheetWordsIn(AppLanguage.en),
        document: layout.document,
        layout: layout,
        face: const TextStyle(),
      ).paint(ui.Canvas(recorder), size);
      final picture = recorder.endRecording();
      final pixels = (await tester.runAsync(() async {
        final image = await picture.toImage(width, size.height.ceil());
        final data = await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        );
        image.dispose();
        return data!;
      }))!;
      picture.dispose();
      final rect = layout.memoBandRect(page);
      return Uint8List.fromList([
        for (var y = rect.top.ceil(); y < rect.bottom.floor(); y += 1)
          ...pixels.buffer.asUint8List(
            (y * width + rect.left.ceil()) * 4,
            (rect.right.floor() - rect.left.ceil()) * 4,
          ),
      ]);
    }

    final blank = [await band(empty, 0), await band(empty, 1)];
    for (final written in [
      layoutWith(memo: 'One'),
      layoutWith(right: 'One'),
    ]) {
      expect(await band(written, 0), isNot(blank[0]), reason: '⛔CONTROL');
      expect(
        await band(written, 1),
        blank[1],
        reason: 'the second page holds no memo',
      );
    }
  });

  test('a memo longer than its band holds stops at the band, its end '
      'cut', () {
    const face = TextStyle(fontFamily: 'BIZ UDPGothic');
    final layout = layoutWith(
      memo: List.filled(80, 'a memo written past its band').join(' '),
    );
    final canvas = _Paragraphs();
    TimesheetDocumentPainter(
      words: timesheetWordsIn(AppLanguage.en),
      document: layout.document,
      layout: layout,
      face: face,
    ).paint(canvas, layout.documentSize);
    final room = layout.memoWordsRect(0, SheetMemoSide.left, face: face);
    final memo = canvas.drawn[room.topLeft];
    expect(memo, isNotNull, reason: '⛔premise: the memo printed');
    expect(memo!.didExceedMaxLines, isTrue, reason: 'cut at its band');
    expect(memo.height, lessThanOrEqualTo(room.height));
  });
}

/// Every paragraph painted, by where it was put.
class _Paragraphs with CanvasOnItsPixels implements Canvas {
  final drawn = <Offset, ui.Paragraph>{};

  @override
  void drawParagraph(ui.Paragraph paragraph, Offset offset) =>
      drawn[offset] = paragraph;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
