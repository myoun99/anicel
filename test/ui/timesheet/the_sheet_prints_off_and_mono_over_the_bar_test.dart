import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/se_line_type.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timesheet_document.dart';
import 'package:anicel/src/ui/theme/app_theme.dart' show AppColors;
import 'package:anicel/src/ui/timesheet/timesheet_document_painter.dart';
import 'package:anicel/src/ui/timesheet/timesheet_words_in.dart';
import '../../helpers/canvas_on_its_pixels.dart';

/// 🗣️I-20 (유저 2026-09-30): 「이 텍스트는 타임시트에도 이름 위에 빨간 가로선
/// 위에 배경색없이 텍스트만 띄우도록」 · 「ON일때는 타임시트 이름위 … 표시하지
/// 않음 … OFF거나 MONO일때만」.
///
/// ⚠️The oracle is the DIFFERENCE between two paintings of one sheet that
/// differ only in the block's delivery: OFF adds exactly one paragraph, and
/// it sits above the block's first row — never a count taken alone.
///
/// 🗣️F-358 (유저 2026-10-19): 「se의 시작 빨간라인 위에 이름두도록 … 기존의
/// off같은 타입글자를 위로 이동하고 거기에 이름넣는거지」 — so it stands on
/// the name where there is one.
void main() {
  const startRow = 3;

  TimesheetDocument sheet(SeLineType type, {String? seName = 'A子'}) =>
      TimesheetDocument.fromCut(
    cut: Cut(
      id: const CutId('cut-1'),
      name: '1',
      duration: 12,
      canvasSize: const CanvasSize(width: 1920, height: 1080),
      layers: [
        Layer(
          id: const LayerId('s'),
          name: 'S1',
          kind: LayerKind.se,
          frames: [
            Frame(
              id: const FrameId('s-f1'),
              duration: 4,
              name: 'やめて',
              seName: seName,
              seTypes: SeLineTypes(own: type),
            ),
          ],
          timeline: {
            startRow: const TimelineExposure.drawing(
              FrameId('s-f1'),
              length: 4,
            ),
          },
        ),
      ],
    ),
    projectName: 'P',
    fps: 24,
    instructionDefById: CameraInstructionSet.standard.defById,
  );

  _Paragraphs paint(TimesheetDocument document) {
    final painted = _Paragraphs();
    final layout = TimesheetDocumentLayout(document: document);
    TimesheetDocumentPainter(
      words: timesheetWordsIn(AppLanguage.en),
      face: const TextStyle(),
      document: document,
      layout: layout,
    ).paint(painted, layout.documentSize);
    return painted;
  }

  /// Where OFF or MONO writes, next to what ON writes on the same sheet.
  Offset deliveryOf(SeLineType type, {String? seName = 'A子'}) {
    final on = paint(sheet(SeLineType.on, seName: seName)).offsets;
    final painted = paint(sheet(type, seName: seName)).offsets;
    expect(painted.length, on.length + 1, reason: type.name);
    return painted.where((offset) => !on.contains(offset)).single;
  }

  testWidgets('ON prints nothing over the name; OFF and MONO print one line '
      'right over it — and the name stands over the red bar', (tester) async {
    final layout = TimesheetDocumentLayout(document: sheet(SeLineType.on));
    final rowTop = layout.frameRowTop(startRow);
    final nameBox = paint(sheet(SeLineType.on)).rects.single;
    expect(nameBox.bottom, lessThan(rowTop), reason: 'over the bar');
    expect(nameBox.top, greaterThan(rowTop - 18), reason: 'in the row above');
    for (final type in [SeLineType.off, SeLineType.mono]) {
      final delivery = deliveryOf(type);
      expect(
        delivery.dy,
        lessThan(nameBox.top),
        reason: '${type.name}: over the name, not across it',
      );
      expect(delivery.dy, greaterThan(nameBox.top - 12), reason: 'right over');
    }
  });

  // 🗣️F-386 (유저 2026-10-17): 「어떤 컷에선 ON이지만 다음컷에선 OFF … 그게
  // 타임시트든 화면이든 다 반영됨」 — a line that runs from cut 1 into cut 2
  // prints, on cut 2's sheet, the delivery it has IN CUT 2.
  const cut2 = CutId('cut-2');
  TimesheetDocument spillSheet(SeLineTypes types) => TimesheetDocument.fromCut(
    cut: Cut(
      id: cut2,
      name: '2',
      duration: 12,
      canvasSize: const CanvasSize(width: 1920, height: 1080),
      layers: const [],
    ),
    projectName: 'P',
    fps: 24,
    instructionDefById: CameraInstructionSet.standard.defById,
    // On the track: cut 1 is 0..12, cut 2 is 12..24, and the line 8..18.
    cutStartFrame: 12,
    trackSeLayers: [
      Layer(
        id: const LayerId('s'),
        name: 'S1',
        kind: LayerKind.se,
        frames: [
          Frame(
            id: const FrameId('s-f1'),
            duration: 10,
            name: 'やめて',
            seName: 'A子',
            seTypes: types,
          ),
        ],
        timeline: {
          8: const TimelineExposure.drawing(FrameId('s-f1'), length: 10),
        },
      ),
    ],
  );

  // 🗣️F-496 (유저 2026-10-28): 「넘어간 다음 컷도 이름도 보이게 … S3라는
  // 글자가 가려질수도있는데 그래도 문제없음」 — and its name over that row,
  // as a line opening there wears it.
  testWidgets('F-386 · F-496: a line spilling in prints its name over the '
      'sheet\'s first row, and its delivery in THIS cut over the name',
      (tester) async {
    final rowTop = TimesheetDocumentLayout(
      document: spillSheet(SeLineTypes.allOn),
    ).frameRowTop(0);
    final on = paint(spillSheet(SeLineTypes.allOn));
    final nameBox = on.rects.single;
    expect(nameBox.bottom, lessThan(rowTop), reason: 'over the first row');
    expect(nameBox.top, greaterThan(rowTop - 18), reason: 'in the row above');
    for (final type in [SeLineType.off, SeLineType.mono]) {
      final painted = paint(spillSheet(SeLineTypes(byCut: {cut2: type})));
      expect(painted.offsets.length, on.offsets.length + 1, reason: type.name);
      final delivery = painted.offsets
          .where((offset) => !on.offsets.contains(offset))
          .single;
      expect(
        delivery.dy,
        lessThan(nameBox.top),
        reason: '${type.name}: over the name',
      );
      expect(delivery.dy, greaterThan(nameBox.top - 12), reason: 'right over');
    }
    expect(
      paint(
        spillSheet(
          SeLineTypes(own: SeLineType.off, byCut: {cut2: SeLineType.on}),
        ),
      ).offsets,
      on.offsets,
      reason: 'OFF where its head is, ON here: this sheet prints nothing',
    );
  });

  testWidgets('with no name, OFF and MONO print one line right over the red '
      'bar', (tester) async {
    final layout = TimesheetDocumentLayout(document: sheet(SeLineType.on));
    final rowTop = layout.frameRowTop(startRow);
    expect(paint(sheet(SeLineType.on, seName: null)).rects, isEmpty);
    for (final type in [SeLineType.off, SeLineType.mono]) {
      final delivery = deliveryOf(type, seName: null);
      expect(delivery.dy, lessThan(rowTop), reason: '${type.name}: over it');
      expect(delivery.dy, greaterThan(rowTop - 12), reason: 'right over it');
    }
  });

  // 🗣️F-698 (유저 2026-12-12): 「se행 블록의 이름, 타임시트패널에서
  // 3글자이상이면 안보이는데 최대한 보이게. 글자 작게한다거나. 버티다가 ...
  // 되도록」 — the law F-500 gave the column titles in the same words
  // (`sheetNameSetOnto`).
  testWidgets('F-698: a name past its box at its size is laid whole and '
      'narrowed into the box, in its middle — none of it cut away', (
    tester,
  ) async {
    const room = TimesheetDocumentLayout.seColumnWidth - 4;
    final painted = paint(sheet(SeLineType.on, seName: '効果音'));
    final named = painted.names.single;
    expect(
      named.paragraph.longestLine,
      greaterThan(room),
      reason: '「3글자이상이면 안보이는데」 — laid whole, wider than its box; '
          '↩️cut at its size to the letters that fit',
    );
    expect(named.paragraph.didExceedMaxLines, isFalse);
    final width = named.paragraph.longestLine * named.narrowed;
    expect(
      width,
      lessThanOrEqualTo(room),
      reason: '「글자 작게한다거나」 — narrowed into its box',
    );
    expect(
      named.left + width / 2,
      moreOrLessEquals(painted.rects.single.center.dx, epsilon: 0.5),
      reason: 'in the middle of its box',
    );
  });

  testWidgets('F-698: a name too long to narrow to half ends in 「…」 in its '
      'box', (tester) async {
    const room = TimesheetDocumentLayout.seColumnWidth - 4;
    final style = TimesheetDocumentPainter.wordsStyle(
      const TextStyle(),
      fontSize: 7,
      bold: true,
    );
    final (:glyph, :fit) = sheetNameSetOnto('効果音です長い', style, room);
    expect(glyph.plainText, endsWith('…'), reason: '「버티다가 ... 되도록」');
    expect(fit.x, greaterThanOrEqualTo(sheetNameNarrowest));
    expect(glyph.width * fit.x, lessThanOrEqualTo(room));
    final named = paint(sheet(SeLineType.on, seName: '効果音です長い')).names;
    expect(
      named.single.paragraph.longestLine,
      moreOrLessEquals(glyph.width, epsilon: 0.01),
      reason: 'the sheet lays that very word',
    );
  });
}

class _Paragraphs with CanvasOnItsPixels implements Canvas {
  final offsets = <Offset>[];

  /// The name boxes laid: rects in the name's accent tint.
  final rects = <Rect>[];

  /// The names laid in them — the paragraph drawn next after a box — how
  /// far each was narrowed along the line, and where its left stands.
  final names = <({ui.Paragraph paragraph, double narrowed, double left})>[];

  bool _nameNext = false;

  /// Each saved layer's x translation and x scale, the current last.
  final List<({double x, double scale})> _layers = [(x: 0, scale: 1)];

  @override
  void save() => _layers.add(_layers.last);

  @override
  void restore() => _layers.removeLast();

  @override
  void translate(double dx, double dy) {
    final (:x, :scale) = _layers.last;
    _layers.last = (x: x + dx * scale, scale: scale);
  }

  @override
  void scale(double sx, [double? sy]) {
    final (:x, :scale) = _layers.last;
    _layers.last = (x: x, scale: scale * sx);
  }

  @override
  void drawParagraph(ui.Paragraph paragraph, Offset offset) {
    if (_nameNext) {
      final (:x, :scale) = _layers.last;
      names.add((
        paragraph: paragraph,
        narrowed: scale,
        left: x + offset.dx * scale,
      ));
      _nameNext = false;
    }
    offsets.add(offset);
  }

  @override
  void drawRect(Rect rect, Paint paint) {
    // As 32-bit ARGB: a paint holds its colour in single precision.
    final tint = AppColors.accent.withValues(alpha: 0.3).toARGB32();
    if (paint.color.toARGB32() == tint) {
      rects.add(rect);
      _nameNext = true;
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
