import 'package:anicel/src/models/conte/conte_page_marks.dart'
    show conteDialogueWords;
import 'package:anicel/src/models/conte/conte_sheet_layout.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/timeline_coverage.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/ui/conte/conte_fonts.dart' show conteTextStyleIn;
import 'package:anicel/src/ui/conte/conte_sheet_builder.dart'
    show buildConteSheetSource;
import 'package:anicel/src/ui/dialogs/se_instance_dialog.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/sheet_painting.dart' show sheetLineTops;
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/widgets/cursor_notice.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_conte_paper.dart';
import '../../helpers/a_conte_with_words.dart';

/// 🗣️유저 2026-12-29 (card the-conte-paper-is-edited-on-the-paper): 「대사도
/// 누르면 대사창열리는데 … 시작위치는 해당 패널의 시작위치로 문제없고」.
///
/// The film: a of two panels [0, 4) and [4, 8), c [8, 16), d [16, 24).
void main() {
  Layer row(
    Map<int, (String, int)> lines, {
    String id = 'se',
    bool printed = true,
  }) => Layer(
    id: LayerId(id),
    name: id,
    kind: LayerKind.se,
    onTimesheet: printed,
    frames: [
      for (final MapEntry(key: at, value: (words, _)) in lines.entries)
        Frame(id: FrameId('$id $at'), duration: 1, name: words),
    ],
    timeline: {
      for (final MapEntry(key: at, value: (_, length)) in lines.entries)
        at: TimelineExposure.drawing(FrameId('$id $at'), length: length),
    },
  );

  Project filmWith(List<Layer> rows) {
    final base = aConteWithWords();
    return base.copyWith(
      tracks: [base.tracks.single.copyWith(seLayers: rows)],
    );
  }

  /// A press [down] cells of the page into the DIALOGUE column, by the head
  /// of what is written there.
  Future<void> press(WidgetTester tester, ContePageLayout page, double down) {
    final m = page.metrics;
    return pressPaper(
      tester,
      Offset(m.dialogueLeft + 12, m.bodyTop + down * m.rowHeight),
    );
  }

  SeInstanceDialog opened(WidgetTester tester) =>
      tester.widget(find.byType(SeInstanceDialog));

  /// Every line of the first row: where it starts, how long it is and what
  /// it says.
  List<(int, int, String?)> linesOf(EditorSessionManager s) {
    final row = s.repository.requireProject().tracks.single.seLayers.first;
    return [
      for (final block in drawingBlocks(row.timeline))
        (block.startIndex, block.length, row.frameById(block.frameId)?.name),
    ];
  }

  testWidgets('🎯a line pressed on the paper opens its window, and goes to '
      'no cell (F-753-Q1 = a)', (tester) async {
    final (s, page) = await pumpContePaper(
      tester,
      film: filmWith([
        row({5: ('はい', 2), 9: ('いいえ', 4)}),
      ]),
    );

    final stoodIn = s.activeCutOrNull?.id;
    expect(stoodIn?.value, isNot('c'), reason: '⛔전제: in another cut');

    await press(tester, page, 2.5);

    expect(opened(tester).creating, isFalse);
    expect(opened(tester).initialDialogue, 'いいえ');
    expect(opened(tester).initialPlace, (start: 1, length: 4));
    expect(s.activeCutOrNull?.id, stoodIn);
  });

  testWidgets('of two lines in a cell, the one pressed', (tester) async {
    final (_, page) = await pumpContePaper(
      tester,
      film: filmWith([
        row({8: ('まえ', 3)}),
        row({12: ('あと', 3)}, id: 'se2'),
      ]),
    );

    await press(tester, page, 2.05);
    expect(opened(tester).initialDialogue, 'まえ');
    Navigator.of(tester.element(find.byType(SeInstanceDialog))).pop();
    await tester.pumpAndSettle();

    await press(tester, page, 2.8);
    expect(opened(tester).initialDialogue, 'あと');
  });

  testWidgets('the second row of a line is that line\'s, not the one\'s '
      'after it', (tester) async {
    const first = 'ひとつ\nふたつ\nみっつ';
    final film = filmWith([
      row({8: (first, 3)}),
      row({12: ('あと', 3)}, id: 'se2'),
    ]);
    final (_, page) = await pumpContePaper(tester, film: film);
    final source = buildConteSheetSource(film);
    final rows = sheetLineTops(
      conteDialogueWords(source, page.cells[2]),
      conteTextStyleIn(source.fontFamily),
    );
    expect(rows, hasLength(4), reason: '⛔premise');

    for (final (at, said) in [(2, first), (3, 'あと')]) {
      await pressPaper(
        tester,
        Offset(page.metrics.dialogueLeft + 12, rows[at] + 3),
      );
      expect(opened(tester).initialDialogue, said, reason: 'row $at');
      Navigator.of(tester.element(find.byType(SeInstanceDialog))).pop();
      await tester.pumpAndSettle();
    }
  });

  // 🗣️유저 2027-01-02: words that ran over the cells below open their own
  // line, and where a cell below writes over them, that one's.
  group('a line too long for its cell', () {
    /// Of a's first panel, one word a line of the paper: on over the cells
    /// below, to the page's foot.
    final long = [for (var at = 0; at < 60; at += 1) 'ながい$at'].join('\n');

    Future<void> close(WidgetTester tester) async {
      Navigator.of(tester.element(find.byType(SeInstanceDialog))).pop();
      await tester.pumpAndSettle();
    }

    testWidgets('🎯opens by its words wherever they run', (tester) async {
      final (_, page) = await pumpContePaper(
        tester,
        film: filmWith([
          row({0: (long, 3)}),
        ]),
      );

      for (final down in [0.5, 1.5, 2.5]) {
        await press(tester, page, down);
        expect(opened(tester).creating, isFalse, reason: '$down');
        expect(opened(tester).initialDialogue, long, reason: '$down');
        await close(tester);
      }
    });

    testWidgets('🎯— but for where a cell below writes its own', (
      tester,
    ) async {
      final (_, page) = await pumpContePaper(
        tester,
        film: filmWith([
          row({0: (long, 3), 5: ('はい', 2)}),
        ]),
      );
      final m = page.metrics;
      final own = (m.dialogueLeft, page.cells[1].dialogueRect.top + 8);

      await pressPaper(tester, Offset(own.$1 + 12, own.$2));
      expect(opened(tester).initialDialogue, 'はい');
      await close(tester);

      for (final down in [1.9, 2.5]) {
        await press(tester, page, down);
        expect(opened(tester).initialDialogue, long, reason: '$down');
        await close(tester);
      }
    });

    testWidgets('a line that keeps to its cell leaves the one below its '
        'own new line', (tester) async {
      final (_, page) = await pumpContePaper(
        tester,
        film: filmWith([
          row({0: ('みじかい', 3)}),
        ]),
      );

      await press(tester, page, 1.5);

      expect(opened(tester).creating, isTrue);
      expect(opened(tester).initialPlace, (start: 0, length: 4));
    });
  });

  testWidgets('🎯a cell that writes none opens a new line from its panel\'s '
      'head, as long as the panel: OK makes it in one undo, and closed it '
      'made nothing', (tester) async {
    final (s, page) = await pumpContePaper(tester, film: filmWith([row({})]));

    await press(tester, page, 1.5);
    expect(opened(tester).creating, isTrue);
    expect(opened(tester).initialPlace, (start: 0, length: 4));
    Navigator.of(tester.element(find.byType(SeInstanceDialog))).pop();
    await tester.pumpAndSettle();
    expect(linesOf(s), isEmpty);
    expect(s.historyManager.canUndo, isFalse);

    await press(tester, page, 1.5);
    await tester.enterText(
      keyed('se-dialogue-field'),
      'もしもし',
    );
    await tester.tap(keyed('instance-edit-ok-button'));
    await tester.pumpAndSettle();
    expect(linesOf(s), [(4, 4, 'もしもし')]);
    s.historyManager.undo();
    expect(linesOf(s), isEmpty);
    expect(s.historyManager.canUndo, isFalse);
  });

  testWidgets('a line with nothing to read in it is opened, not covered by a '
      'new one', (tester) async {
    final (_, page) = await pumpContePaper(
      tester,
      film: filmWith([
        row({10: ('', 2)}),
      ]),
    );

    await press(tester, page, 2.5);

    expect(opened(tester).creating, isFalse);
    expect(opened(tester).initialPlace, (start: 2, length: 2));
  });

  testWidgets('a track with no row that prints a line opens nothing', (
    tester,
  ) async {
    final (s, page) = await pumpContePaper(
      tester,
      film: filmWith([
        row({0: ('ひみつ', 3)}, printed: false),
      ]),
    );

    await press(tester, page, 0.5);

    expect(find.byType(SeInstanceDialog), findsNothing);
    expect(linesOf(s), [(0, 3, 'ひみつ')]);
    expect(cursorNotices.message, AppText.strings.noticeNoSeLayer);
    await tester.pump(CursorNoticeController.defaultDuration);
  });

  testWidgets('with the brush on, the column is drawn on', (tester) async {
    final (_, page) = await pumpContePaper(
      tester,
      brush: true,
      film: filmWith([
        row({9: ('いいえ', 4)}),
      ]),
    );

    await press(tester, page, 2.5);

    expect(find.byType(SeInstanceDialog), findsNothing);
  });
}
