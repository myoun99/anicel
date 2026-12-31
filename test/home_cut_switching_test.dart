// HomePage widget tests — switching cuts keeps every surface scoped.
// Split from widget_test.dart (2026-09-04) so the suite runs across
// isolates; the shared probes live in helpers/home_page_probes.dart.
import 'helpers/screens_left_of_the_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/frame.dart'
    show InbetweenMark, unnamedDrawingMark;
import 'package:anicel/main.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/ui/storyboard_panel.dart';
import 'package:anicel/src/ui/timeline/timeline_zoom_limits.dart';

import 'ui/storyboard_cut_block_probe.dart';
import 'ui/timeline/timeline_cell_probe.dart';
import 'ui/timeline/timeline_row_chrome_probe.dart';

import 'helpers/home_page_probes.dart';
import 'helpers/the_classic_rail.dart';
import 'helpers/named_finders.dart';

void main() {
  itsTestsLeaveScreensOfTheEngine({ScreensLeft.ofAShot});
  testWidgets('switches between existing sample cuts', (
    WidgetTester tester,
  ) async {
    // Two cuts have to be REACHABLE on the storyboard strip at once. The
    // floating region opens at 2/3 of the window now, so at the 800px test
    // default the second cut's block starts past the strip's right edge and
    // there is nothing on screen to tap.
    await tester.binding.setSurfaceSize(const Size(1600, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const AnicelApp());
    final (cut: second, row: secondRow) =
        await createSecondCutWithADrawingRow(tester);
    await switchToCut(tester, 'default-cut-1');

    await expectCutName(tester, 'default-cut-1', '1');
    await expectCutName(tester, second, '2');
    await expectCutsNamed(tester, 'Cut 2', 0);
    await expectActiveCutName(tester, '1');
    expectActiveLayerName('A');
    expect(await activeCutIdOf(tester), const CutId('default-cut-1'));

    await tapStoryboardCutBlock(tester, second);

    await expectActiveCutName(tester, '2');
    expectActiveLayerName('A');
    expect(find.text('B'), findsNothing);
    expect(find.text('A'), findsWidgets);
    expect(
      find.named('timeline-row-cells-$secondRow'),
      findsOneWidget,
    );
    // Cut 2's row, born with its first cel (I-138).
    expectCellMark(secondRow, 0, unnamedDrawingMark);
    expect(await activeCutIdOf(tester), CutId(second));

    await tapStoryboardCutBlock(tester, 'default-cut-1');

    await expectActiveCutName(tester, '1');
    await expectCutName(tester, second, '2');
    expectActiveLayerName('A');
    expect(await activeCutIdOf(tester), const CutId('default-cut-1'));
  });

  testWidgets('StoryboardPanel cut selection syncs active cut surfaces', (
    WidgetTester tester,
  ) async {
    // Same reason as 'switches between existing sample cuts': the second
    // cut's block has to be on screen to be tapped.
    await tester.binding.setSurfaceSize(const Size(1600, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const AnicelApp());
    final (cut: second, row: secondRow) =
        await createSecondCutWithADrawingRow(tester);
    await switchToCut(tester, 'default-cut-1');
    await showStoryboardPanel(tester);

    expect(
      find.byKey(const ValueKey<String>('storyboard-panel')),
      findsOneWidget,
    );
    await expectActiveCutName(tester, '1');
    expect(await activeCutIdOf(tester), const CutId('default-cut-1'));

    // The VISIBLE middle of the block — the rows scroll, so a block near
    // the right edge is drawn partly outside the panel's clip and its
    // geometric centre lands on whatever is beyond it.
    await tester.tapAt(
      cutBlockScreenRect(
        tester,
        second,
      ).intersect(tester.getRect(find.byType(StoryboardPanel))).center,
    );
    await tester.pumpAndSettle();

    await expectActiveCutName(tester, '2');
    expect(await activeCutIdOf(tester), CutId(second));

    await showTimelinePanel(tester);

    expect(
      find.named('timeline-row-cells-$secondRow'),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('storyboard-panel')),
      findsNothing,
    );
  });

  testWidgets('cut switching updates StoryboardPanel highlight', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const AnicelApp());
    final (cut: second, row: secondRow) =
        await createSecondCutWithADrawingRow(tester);
    await showStoryboardPanel(tester);
    // The cut the panel is handed to hear: the session's own answer, read
    // live — what the panel shows of it through a crossing is
    // a_crossing_builds_no_conte_host_test's (F-657).
    StoryboardPanel panel() =>
        tester.widget<StoryboardPanel>(find.byType(StoryboardPanel));

    expect(panel().stoodCut.value, CutId(second));

    await switchToCut(tester, 'default-cut-1');

    expect(panel().stoodCut.value, const CutId('default-cut-1'));
    expect(requireCutBlock(tester, 'default-cut-1').title, '1');
  });

  testWidgets('new frame after switching to Cut 2 stays scoped to Cut 2', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const AnicelApp());
    final (cut: second, row: secondRow) =
        await createSecondCutWithADrawingRow(tester);

    await switchToCut(tester, second);
    await expectActiveCutName(tester, '2');
    expectActiveLayerName('A');
    // Born with its first cel (I-138).
    expectCellMark(secondRow, 0, unnamedDrawingMark);

    await standOnSecondCutsFrameTwo(tester);
    await tapToolbarButton(tester, const ValueKey<String>('new-frame-button'));

    expectCellMark(secondRow, 0, unnamedDrawingMark);
    expectCellMark(secondRow, 1, unnamedDrawingMark);
    expect(selectedCellStateLabel(tester), 'drawing start');

    await switchToCut(tester, 'default-cut-1');

    await expectActiveCutName(tester, '1');
    expectActiveLayerName('A');
    // Cut 1 is as it opened (F-211): its first cel, and nothing on frame 2.
    expectCellMark('default-layer-1', 0, unnamedDrawingMark);
    expectNoCellMark('default-layer-1', 1, unnamedDrawingMark);

    await switchToCut(tester, second);

    await expectActiveCutName(tester, '2');
    expectCellMark(secondRow, 1, unnamedDrawingMark);
  });

  testWidgets(
    'blank and mark edits after switching to Cut 2 do not affect Cut 1',
    (WidgetTester tester) async {
      await tester.pumpWidget(const AnicelApp());
      final (cut: second, row: secondRow) =
        await createSecondCutWithADrawingRow(tester);

      await switchToCut(tester, second);
      await standOnSecondCutsFrameTwo(tester);
      await tapToolbarButton(
        tester,
        const ValueKey<String>('new-frame-button'),
      );
      expectCellMark(secondRow, 1, unnamedDrawingMark);

      // Grow the block to [1,4) so a held cell can take the dot, cut the
      // hold back at 3, then dot the held cell at 2 (dots are block-owned).
      // It is the row's second block: the first is the cel the row was
      // born with (I-138).
      await dragBlockEndGrip(tester, secondRow, 1, 2);
      await tapHomeTimelineCell(
        tester,
        ValueKey<String>('timeline-cell-$secondRow-3'),
      );
      await tapToolbarButton(
        tester,
        const ValueKey<String>('blank-exposure-button'),
      );
      expectCellText(secondRow, 3, 'X');

      await tapHomeTimelineCell(
        tester,
        ValueKey<String>('timeline-cell-$secondRow-2'),
      );
      await tapToolbarButton(
        tester,
        const ValueKey<String>('toggle-mark-button'),
      );
      expectCellMark(secondRow, 2, InbetweenMark.two);
      expect(selectedCellStateLabel(tester), 'inbetween mark 2');

      await switchToCut(tester, 'default-cut-1');

      await expectActiveCutName(tester, '1');
      // Cut 1's layer is untouched: the cel it opened with (F-211), one
      // comma long, and the empty run behind it — whose first cell reads X.
      expectCellMark('default-layer-1', 0, unnamedDrawingMark);
      expectCellText('default-layer-1', 1, 'X');
      expectNoCellMark('default-layer-1', 2, InbetweenMark.two);
      expect(
        anyCellSemanticsLabel('default-layer-1', 'inbetween mark 2'),
        isFalse,
      );
    },
  );

  testWidgets('exposure edit after switching to Cut 2 stays on Cut 2 entry', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const AnicelApp());
    final (cut: second, row: secondRow) =
        await createSecondCutWithADrawingRow(tester);

    await switchToCut(tester, second);
    await tapToolbarButton(tester, const ValueKey<String>('new-frame-button'));

    await dragBlockEndGrip(tester, secondRow, 0, 1);

    await tapHomeTimelineCell(
      tester,
      ValueKey<String>('timeline-cell-$secondRow-1'),
    );
    expect(selectedCellStateLabel(tester), 'held exposure');
    expectNoCellText(secondRow, 1, 'X');

    await switchToCut(tester, 'default-cut-1');

    expectActiveLayerName('A');
    // Cut 1 is as it opened (F-211): the cursor stands on its first cel.
    expect(selectedCellStateLabel(tester), 'drawing start');
    expectCellMark('default-layer-1', 0, unnamedDrawingMark);
    expectNoCellMark('default-layer-1', 1, unnamedDrawingMark);
  });

  testWidgets(
    'comma edge grips ripple blocks TVPaint-style with one undo per drag',
    (WidgetTester tester) async {
      await tester.pumpWidget(const AnicelApp());
      // The frames these drags are counted in, clear of the frame
      // window's edge.
      await standTheClassicRail(tester);

      // The drawing row sits at the bottom below the camera/CAM/SE fixture
      // rows; scroll it into view via its RAIL row (cell-level ensureVisible
      // would over-scroll the custom frame viewport and push frame 0 out of
      // the virtualized window).
      await tester.ensureVisible(
        find.named('timeline-layer-row-default-layer-1'),
      );
      await tester.pumpAndSettle();

      // Block A at index 0 — the cel the project opens with (F-211; ↩️the
      // test pressed ＋ for it) — and block B at index 3 with an X gap
      // between.
      await tapHomeTimelineCell(
        tester,
        const ValueKey<String>('timeline-cell-default-layer-1-3'),
      );
      await tapToolbarButton(
        tester,
        const ValueKey<String>('new-frame-button'),
      );

      // Grip ids are ORDINAL-based (block 0, block 1): a start-edge drag
      // moves the block's start index, and an index-derived identity would
      // change under the live drag.
      final gripIds = timelineRowChromeIds(tester, 'default-layer-1');
      expect(gripIds, contains('block-edge-grip-end-default-layer-1-0'));
      expect(gripIds, contains('block-edge-grip-start-default-layer-1-1'));

      // Lengthen A by 3: it consumes the X gap and pushes B from 3 to 4
      // with B's comma preserved. R10: the slop is TRAVEL, so the total is
      // what counts — 19 + the rest = three cells of the zoom a cut opens
      // at (F-403).
      const cell = TimelineZoomLimits.referencePixelsPerFrame;
      final gesture = await tester.startGesture(
        timelineRowChromeCenter(
          tester,
          'default-layer-1',
          'block-edge-grip-end-default-layer-1-0',
        ),
      );
      await gesture.moveBy(const Offset(19, 0));
      await tester.pump();
      await gesture.moveBy(const Offset(3 * cell - 19, 0));
      await tester.pumpAndSettle();
      await gesture.up();
      await tester.pumpAndSettle();

      expectNoCellText('default-layer-1', 1, 'X');
      expectNoCellText('default-layer-1', 2, 'X');
      expectCellMark('default-layer-1', 4, unnamedDrawingMark);

      // The whole drag is ONE undo step.
      await tapToolbarButton(tester, const ValueKey<String>('undo-button'));
      expectCellText('default-layer-1', 1, 'X');
      expectCellMark('default-layer-1', 3, unnamedDrawingMark);

      // START-edge drag across several cells in ONE gesture: the live
      // preview moves the block's start every step, and the drag must
      // survive it (regression: start grips died after one step). B grows
      // backward through the gap's two cells until it touches A. ↩️It was
      // pulled a third, and stood at A for want of anywhere to go: a front
      // edge takes the cel ahead now (I-237).
      final frontDrag = await tester.startGesture(
        timelineRowChromeCenter(
          tester,
          'default-layer-1',
          'block-edge-grip-start-default-layer-1-1',
        ),
      );
      await frontDrag.moveBy(const Offset(-19, 0));
      await tester.pump();
      await frontDrag.moveBy(const Offset(19 - cell, 0));
      await tester.pumpAndSettle();
      await frontDrag.moveBy(const Offset(-cell, 0));
      await tester.pumpAndSettle();
      await frontDrag.up();
      await tester.pumpAndSettle();

      expectCellMark('default-layer-1', 1, unnamedDrawingMark);
      expectNoCellText('default-layer-1', 2, 'X');
      expectNoCellMark('default-layer-1', 3, unnamedDrawingMark);
    },
  );

  testWidgets(
    'cut switching clears copied frame before cross-cut linked paste',
    (WidgetTester tester) async {
      await tester.pumpWidget(const AnicelApp());
      final (cut: second, row: secondRow) =
        await createSecondCutWithADrawingRow(tester);
      await switchToCut(tester, 'default-cut-1');

      await tapToolbarButton(
        tester,
        const ValueKey<String>('new-frame-button'),
      );
      await tapToolbarButton(
        tester,
        const ValueKey<String>('shared-copy-button'),
      );

      await switchToCut(tester, second);

      await expectActiveCutName(tester, '2');
      expect(
        await isActionButtonEnabled(
          tester,
          const ValueKey<String>('shared-paste-linked-button'),
        ),
        isFalse,
      );

      await standOnSecondCutsFrameTwo(tester);

      expect(
        await isActionButtonEnabled(
          tester,
          const ValueKey<String>('shared-paste-linked-button'),
        ),
        isFalse,
      );
      expectNoCellMark(secondRow, 1, unnamedDrawingMark);
    },
  );

  testWidgets('undo and redo smoke after cut switching keeps Cut 2 active', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const AnicelApp());
    final (cut: second, row: secondRow) =
        await createSecondCutWithADrawingRow(tester);

    await switchToCut(tester, second);
    await standOnSecondCutsFrameTwo(tester);
    await tapToolbarButton(tester, const ValueKey<String>('new-frame-button'));
    expectCellMark(secondRow, 1, unnamedDrawingMark);

    await tapUndoButton(tester);

    await expectActiveCutName(tester, '2');
    expectActiveLayerName('A');
    expectNoCellMark(secondRow, 1, unnamedDrawingMark);

    await tapRedoButton(tester);

    await expectActiveCutName(tester, '2');
    expectCellMark(secondRow, 1, unnamedDrawingMark);
  });
}

/// Stands on Cut 2's frame 2 — beside the cel its row was born with
/// (I-138), whose [+] and property tag stand on that cell's leading half
/// (UI-R11 #13), so the press lands on the half they leave the cell.
Future<void> standOnSecondCutsFrameTwo(WidgetTester tester) async {
  final cell = timelineCellGlobalRect(tester, activeRowId(tester), 1);
  await tester.tapAt(cell.centerRight - Offset(cell.width / 4, 0));
  await tester.pumpAndSettle();
}
