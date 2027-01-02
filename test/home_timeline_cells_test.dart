// HomePage widget tests — the timeline toolbar and its cells.
// Split from widget_test.dart (2026-09-04) so the suite runs across
// isolates; the shared probes live in helpers/home_page_probes.dart.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/frame.dart'
    show InbetweenMark, unnamedDrawingMark;
import 'package:anicel/main.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/ui/home_page.dart';

import 'helpers/app_icon_button_probe.dart';
import 'helpers/home_page_probes.dart';
import 'helpers/room_for_the_pills.dart';
import 'helpers/named_finders.dart';

void main() {
  testWidgets('timeline action toolbar hosts cell action controls', (
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(appWindowWithRoomForItsPills);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const AnicelApp());

    final toolbar = find.byKey(
      const ValueKey<String>('timeline-action-toolbar'),
    );

    expect(toolbar, findsOneWidget);
    expect(
      find.descendant(
        of: toolbar,
        matching: find.byKey(const ValueKey<String>('new-frame-button')),
      ),
      findsOneWidget,
    );
    expectTimelineActionTooltips();
    await expectTimelineActionKeys(tester);
    // Two groups now (R-toolbar round): layer commands (split add + Layer ▾)
    // and the frame trio + Frame ▾; the copy/edit/exposure groups folded
    // into the flyouts or retired.
    expect(
      find.byKey(const ValueKey<String>('timeline-toolbar-layer-group')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('timeline-toolbar-frame-group')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('timeline-toolbar-exposure-group')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('timeline-layer-menu-button')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('timeline-frame-menu-button')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('cut-menu-button')),
      findsOneWidget,
    );
  });

  // F-211 (유저 2026-09-28): 「프로젝트 실행 초기값은 … A라는 레이어 있는상태로
  // ok. 다만 여기서 1번인덱스에 프레임도 만들어서 키자마자 그리는게
  // 가능하도록」. ↩️「initial layer starts with a blank exposure at frame 1」:
  // the app opened on an empty row, whose first cell read X.
  testWidgets('the app opens with layer A\'s first cel on frame 1', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const AnicelApp());

    expectCellMark('default-layer-1', 0, unnamedDrawingMark);
    expect(
      rowPainter('default-layer-1').cellModelAt(0).semanticsLabel,
      'drawing start',
    );
    expect(
      find.namedWhere((name) => name.startsWith('timeline-row-cells-row-')),
      findsNothing,
    );
    // One comma: the empty run starts on frame 2. Paper-sheet style, only
    // its FIRST cell reads X.
    expectCellText('default-layer-1', 1, 'X');
    expectNoCellText('default-layer-1', 2, 'X');
  });

  testWidgets(
    'selected cell state updates for blank, drawing, name, and mark',
    (WidgetTester tester) async {
      // From an EMPTY row: the bare project (the app opens on a cel, F-211).
      await tester.pumpWidget(
        MaterialApp(home: HomePage(initialProject: createDefaultProject())),
      );

      expectActiveLayerName('A');
      expectCurrentFrame(tester, 1);
      // Empty (X) cells carry no semantics label.
      expect(selectedCellStateLabel(tester), isNull);

      final newFrameButton = find.byKey(
        const ValueKey<String>('new-frame-button'),
      );
      await tester.ensureVisible(newFrameButton);
      await tester.pumpAndSettle();
      await tester.tap(newFrameButton);
      await tester.pumpAndSettle();

      expect(selectedCellStateLabel(tester), 'drawing start');

      await tapToolbarButton(
        tester,
        const ValueKey<String>('shared-edit-button'),
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('rename-frame-text-field')),
        'A1',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('rename-frame-ok-button')),
      );
      await tester.pumpAndSettle();

      expect(selectedCellStateLabel(tester), 'drawing start A1');

      // Marks live on held/empty cells (never on a drawing start): hold the
      // block one frame longer, then mark the held cell.
      await dragBlockEndGrip(tester, 'default-layer-1', 0, 1);
      await tapHomeTimelineCell(
        tester,
        const ValueKey<String>('timeline-cell-default-layer-1-1'),
      );
      await tapToolbarButton(
        tester,
        const ValueKey<String>('toggle-mark-button'),
      );

      expect(selectedCellStateLabel(tester), 'inbetween mark 2');
    },
  );

  testWidgets('selection status and toolbar state distinguish held cells', (
    WidgetTester tester,
  ) async {
    // From an EMPTY row: the bare project (the app opens on a cel, F-211).
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: createDefaultProject())),
    );

    // delete/rename live in the Frame ▾ flyout now; enablement reads open
    // the menu themselves.
    expect(
      await isActionButtonEnabled(
        tester,
        const ValueKey<String>('shared-delete-button'),
      ),
      isFalse,
    );

    await tapHomeTimelineCell(
      tester,
      const ValueKey<String>('timeline-cell-default-layer-1-1'),
    );
    expectCurrentFrame(tester, 2);
    expect(selectedCellStateLabel(tester), isNull);
    expect(
      await isActionButtonEnabled(
        tester,
        const ValueKey<String>('shared-delete-button'),
      ),
      isFalse,
    );

    await tapHomeTimelineCell(
      tester,
      const ValueKey<String>('timeline-cell-default-layer-1-0'),
    );
    final newFrameButton = find.byKey(
      const ValueKey<String>('new-frame-button'),
    );
    await tester.ensureVisible(newFrameButton);
    await tester.pumpAndSettle();
    await tester.tap(newFrameButton);
    await tester.pumpAndSettle();
    expect(
      await isActionButtonEnabled(
        tester,
        const ValueKey<String>('shared-delete-button'),
      ),
      isTrue,
    );

    // Hold the block across frames 1-3, then cut the hold at frame 3.
    await dragBlockEndGrip(tester, 'default-layer-1', 0, 2);
    await tapHomeTimelineCell(
      tester,
      const ValueKey<String>('timeline-cell-default-layer-1-2'),
    );
    final blankButton = find.byKey(
      const ValueKey<String>('blank-exposure-button'),
    );
    await tester.ensureVisible(blankButton);
    await tester.pumpAndSettle();
    await tester.tap(blankButton);
    await tester.pumpAndSettle();
    expectCellText('default-layer-1', 2, 'X');

    await tapHomeTimelineCell(
      tester,
      const ValueKey<String>('timeline-cell-default-layer-1-1'),
    );
    expect(selectedCellStateLabel(tester), 'held exposure');
    // UI-R17 #1: held cells delete their COVERING block — the head-only
    // rule is gone.
    expect(
      await isActionButtonEnabled(
        tester,
        const ValueKey<String>('shared-delete-button'),
      ),
      isTrue,
    );
    expect(
      await isActionButtonEnabled(
        tester,
        const ValueKey<String>('shared-edit-button'),
      ),
      isTrue,
    );
  });

  testWidgets(
    'mark button toggles a held-cell dot without changing the drawing start',
    (WidgetTester tester) async {
      await tester.pumpWidget(const AnicelApp());

      final markButton = find.byKey(
        const ValueKey<String>('toggle-mark-button'),
      );
      expect(markButton, findsOneWidget);
      expect(find.tooltipSaying('In-between Mark 2'), findsOneWidget);

      // 🗣️I-185: a block's head takes its drawing's mark — and the app
      // opens standing on the head of the first row's cel (I-138).
      // ↩️No toggle was offered here while a head refused the mark.
      expect(
        await isActionButtonEnabled(
          tester,
          const ValueKey<String>('toggle-mark-button'),
        ),
        isTrue,
      );

      // Author a 2-frame block and stand on its held cell.
      await tapToolbarButton(
        tester,
        const ValueKey<String>('new-frame-button'),
      );
      await dragBlockEndGrip(tester, 'default-layer-1', 0, 1);
      await tapHomeTimelineCell(
        tester,
        const ValueKey<String>('timeline-cell-default-layer-1-1'),
      );

      await tester.ensureVisible(markButton);
      await tester.pumpAndSettle();
      await tester.tap(markButton);
      await tester.pumpAndSettle();

      expectCellMark('default-layer-1', 1, InbetweenMark.two);
      expect(
        anyCellSemanticsLabel('default-layer-1', 'inbetween mark 2'),
        isTrue,
      );
      // The drawing start is untouched.
      expectCellMark('default-layer-1', 0, unnamedDrawingMark);

      await tester.ensureVisible(markButton);
      await tester.pumpAndSettle();
      await tester.tap(markButton);
      await tester.pumpAndSettle();

      expectNoCellMark('default-layer-1', 1, InbetweenMark.two);
      expect(
        anyCellSemanticsLabel('default-layer-1', 'inbetween mark 2'),
        isFalse,
      );

      // 🗣️I-130: the ○ left of it lays mark 1, and the ● puts mark 2 on in
      // its place (I-130-Q1's recommended reading).
      final markOneButton = find.byKey(
        const ValueKey<String>('toggle-mark-one-button'),
      );
      expect(find.tooltipSaying('In-between Mark 1'), findsOneWidget);
      for (final (button, mark, label) in [
        (markOneButton, InbetweenMark.one, 'inbetween mark 1'),
        (markButton, InbetweenMark.two, 'inbetween mark 2'),
      ]) {
        await tester.ensureVisible(button);
        await tester.pumpAndSettle();
        await tester.tap(button);
        await tester.pumpAndSettle();
        expectCellMark('default-layer-1', 1, mark);
        expect(anyCellSemanticsLabel('default-layer-1', label), isTrue);
      }
    },
  );

  testWidgets(
    'new frame replaces selected layer blank exposure with drawing start',
    (WidgetTester tester) async {
      await tester.pumpWidget(const AnicelApp());
      await addLayer(tester);
      final added = activeRowId(tester);
      await tapHomeTimelineCell(
        tester,
        const ValueKey<String>('timeline-cell-default-layer-1-0'),
      );

      final newFrameButton = find.byKey(
        const ValueKey<String>('new-frame-button'),
      );
      await tester.ensureVisible(newFrameButton);
      await tester.pumpAndSettle();

      await tester.tap(newFrameButton);
      await tester.pumpAndSettle();

      expectCellMark('default-layer-1', 0, unnamedDrawingMark);
      // B keeps the one cel it was born with (I-138) — the press wrote A.
      expectCellMark(added, 0, unnamedDrawingMark);
      expectCellText(added, 1, 'X');
      expect(anyCellSemanticsLabel('default-layer-1', 'drawing start'), isTrue);
      expect(
        anyCellSemanticsLabel('default-layer-1', 'inbetween mark 2'),
        isFalse,
      );
    },
  );

  testWidgets(
    'frame editing toolbar buttons, rename dialog, and delete cell work',
    (WidgetTester tester) async {
      // From an EMPTY row: the bare project (the app opens on a cel, F-211).
      await tester.pumpWidget(
        MaterialApp(home: HomePage(initialProject: createDefaultProject())),
      );

      final newFrameButton = find.byKey(
        const ValueKey<String>('new-frame-button'),
      );
      final markButton = find.byKey(
        const ValueKey<String>('toggle-mark-button'),
      );

      expect(
        await isActionButtonEnabled(
          tester,
          const ValueKey<String>('shared-edit-button'),
        ),
        isFalse,
      );
      expect(
        await isActionButtonEnabled(
          tester,
          const ValueKey<String>('shared-delete-button'),
        ),
        isFalse,
      );

      await tester.ensureVisible(newFrameButton);
      await tester.pumpAndSettle();
      await tester.tap(newFrameButton);
      await tester.pumpAndSettle();

      expect(
        await isActionButtonEnabled(
          tester,
          const ValueKey<String>('shared-edit-button'),
        ),
        isTrue,
      );
      await tapToolbarButton(
        tester,
        const ValueKey<String>('shared-edit-button'),
      );

      expect(
        find.byKey(const ValueKey<String>('rename-frame-dialog')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('rename-frame-text-field')),
        findsOneWidget,
      );

      await tester.enterText(
        find.byKey(const ValueKey<String>('rename-frame-text-field')),
        'A1',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('rename-frame-ok-button')),
      );
      await tester.pumpAndSettle();
      expectCellText('default-layer-1', 0, 'A1');

      // 🗣️I-185: on a drawing start the mark button marks the drawing.
      // ↩️It was disabled there while a head refused the mark.
      expect(
        await isActionButtonEnabled(
          tester,
          const ValueKey<String>('toggle-mark-button'),
        ),
        isTrue,
      );
      expect(markButton, findsOneWidget);

      expect(
        await isActionButtonEnabled(
          tester,
          const ValueKey<String>('shared-delete-button'),
        ),
        isTrue,
      );
      await tapToolbarButton(
        tester,
        const ValueKey<String>('shared-delete-button'),
      );
      expectNoCellText('default-layer-1', 0, 'A1');
      expectNoCellMark('default-layer-1', 0, unnamedDrawingMark);
      expect(
        await isActionButtonEnabled(
          tester,
          const ValueKey<String>('shared-edit-button'),
        ),
        isFalse,
      );
      expect(
        await isActionButtonEnabled(
          tester,
          const ValueKey<String>('shared-delete-button'),
        ),
        isFalse,
      );
    },
  );
}
