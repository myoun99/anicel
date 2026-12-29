import '../../helpers/screens_left_of_the_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderCustomPaint;
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/camera_instruction.dart'
    show InstructionEvent;
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/ui/conte/conte_words_in.dart';
import 'package:anicel/src/ui/dialogs/link_window.dart' show LinkKind;
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/session/panel_view_memory.dart';
import 'package:anicel/src/ui/storyboard_cut_blocks_painter.dart';
import 'package:anicel/src/ui/storyboard_panel.dart';
import 'package:anicel/src/ui/timeline/collapsed_row_overlay.dart';
import 'package:anicel/src/ui/timeline/timeline_cell_style.dart'
    show timelineStandingWashColor;
import 'package:anicel/src/ui/timeline/frame_ruler_view.dart';
import 'package:anicel/src/ui/timeline/timeline_layer_controls_row.dart';
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart';

import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/poll_until.dart';
import '../../helpers/settle_async.dart';

/// D15 (유저 2026-08-21): 「①트랙이 보여야 하는데 프레임이 보임 ②심지어
/// 수정 전 구버전 간편오버레이가 보임 — 설마 사본 멋대로 만든 건가?」
///
/// 🎯**There was no copy.** One widget, one call site: the fold let either
/// tab through and then built the TIMELINE's row unconditionally, so a
/// folded storyboard showed the timeline's row — which is exactly what
/// "an old version of the overlay" looks like from the outside. ① and ②
/// were one cause with two faces, and the fix is a branch, never a second
/// overlay.
///
/// The two halves both mount the panel's OWN widgets — the track label row
/// and the cut-blocks painter's shared builder — so 「썸네일 띄움 ·
/// 텍스트같은것도 같은 규칙따라서 위치 맞춤」 (③) is not implemented here at
/// all: it arrives with the picture.
Future<void> _pumpFolded(
  WidgetTester tester, {
  required bool storyboard,
  FrameRulerView? rulerView,
  Project? project,
}) async {
  await tester.binding.setSurfaceSize(const Size(1500, 1000));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      home: HomePage(initialProject: project ?? createDefaultProject()),
    ),
  );
  await tester.pumpAndSettle();
  // Picked on the timeline's corner: the rulers share one count, and the
  // storyboard has no corner of its own.
  if (rulerView != null) {
    await tester.tap(
      find.byKey(
        const ValueKey<String>('timeline-time-display-toggle-button'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(ValueKey<String>('frame-ruler-view-${rulerView.name}')),
    );
    await tester.pumpAndSettle();
  }
  if (storyboard) {
    await tester.tap(
      find.byKey(const ValueKey<String>('timeline-mode-storyboard-button')),
    );
    await tester.pumpAndSettle();
  }
  await tester.drag(
    find.byKey(const ValueKey<String>('dock-resize-bottom')),
    const Offset(0, -420),
  );
  await tester.pumpAndSettle();
  await tester.tap(
    find.byKey(const ValueKey<String>('floating-bottom-collapse')),
  );
  await tester.pumpAndSettle();
}

Finder _cutBlocks() => find.descendant(
  of: find.byType(CollapsedRowOverlay),
  matching: find.byKey(
    const ValueKey<String>('collapsed-storyboard-cut-blocks'),
  ),
);

void main() {
  itsTestsLeaveScreensOfTheEngine({ScreensLeft.ofAShot});
  opensTheEnginesScreens();
  testWidgets('a folded STORYBOARD shows the track row — its cuts, not the '
      'timeline\'s frames', (tester) async {
    await _pumpFolded(tester, storyboard: true);

    expect(find.byType(CollapsedRowOverlay), findsOneWidget);
    expect(
      _cutBlocks(),
      findsOneWidget,
      reason: 'D15 ①: the frame half is the CUT blocks',
    );
    expect(
      find.descendant(
        of: find.byType(CollapsedRowOverlay),
        matching: find.byType(TimelineLayerControlsRow),
      ),
      findsNothing,
      reason:
          'D15 ②: the timeline\'s rail row is what made the folded '
          'storyboard read as "an old version" — it was never this panel\'s',
    );
    final rail = tester.widget<StoryboardTrackLabelRow>(
      find.descendant(
        of: find.byType(CollapsedRowOverlay),
        matching: find.byType(StoryboardTrackLabelRow),
      ),
    );
    expect(
      rail.chromeless,
      isTrue,
      reason:
          'the folded row keeps no ground — 「chromeless는 셀이 아니라 '
          '행의 성질」, so the storyboard\'s rail row reads it too',
    );
  });

  testWidgets('the folded row is as tall as the row it folded — the V '
      'splitter\'s height on the storyboard, a layer row on the timeline', (
    tester,
  ) async {
    await _pumpFolded(tester, storyboard: true);
    final folded = tester.widget<CollapsedRowOverlay>(
      find.byType(CollapsedRowOverlay),
    );
    expect(
      folded.height,
      StoryboardPanel.defaultTrackLaneHeight,
      reason:
          'D15 ④ (유저: 「높이도 해당 행 높이에따라서 맞춤」) — a V track '
          'is as tall as its own splitter left it',
    );
    // …and the picture is drawn at that same height, not at the constant
    // the overlay used to carry.
    final painter =
        tester.widget<CustomPaint>(_cutBlocks()).painter!
            as StoryboardCutBlocksPainter;
    expect(painter.crossAxisExtent, folded.height);
    expect(
      tester.getSize(find.byType(CollapsedRowOverlay)).height,
      folded.height,
      reason:
          'the space the fold reserves is the same number the row draws '
          'at — one height, read everywhere (유저: 「그래야 수정했을때 '
          '아무것도 안고치고 반영되니까」)',
    );
  });

  testWidgets('the folded row asks its pictures at the screen\'s density, as '
      'the open row does (유저 2026-09-25: 「화면이 필요한 만큼(최대 원본)」 · '
      '「같은로직으로 법 통일」)', (tester) async {
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.resetDevicePixelRatio);
    await _pumpFolded(tester, storyboard: true);
    final painter =
        tester.widget<CustomPaint>(_cutBlocks()).painter!
            as StoryboardCutBlocksPainter;
    expect(painter.devicePixelRatio, 2);
  });

  testWidgets('I-150: the folded row, which has no press, draws the link '
      'glyph itself — the open row stands a button there — and a '
      "동기컷's, the sync glyph", (tester) async {
    await _pumpFolded(tester, storyboard: true);
    StoryboardCutBlocksPainter painter() =>
        tester.widget<CustomPaint>(_cutBlocks()).painter!
            as StoryboardCutBlocksPainter;
    expect(painter().drawsLinkGlyphs, isTrue);

    final s = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session;
    s.selectGlobalFrame(1);
    s.selectTrackRow(s.repository.requireProject().tracks.single.id);
    StoryboardToolbarPanelContext(s).copyFrame();
    s.timelineVerbs.addTimeline();
    StoryboardToolbarPanelContext(s).pasteLinkedFrame();
    await tester.pumpAndSettle();

    final made = s.repository.requireProject().tracks.single.cuts.last.id;
    expect(painter().syncedCutIds, {made});
    expect(painter().badgesOf(made), [LinkKind.sync]);
  });

  testWidgets('F-234: the folded row prints its words from the ambient style '
      'the open row prints them from', (tester) async {
    await _pumpFolded(tester, storyboard: true);
    final painter =
        tester.widget<CustomPaint>(_cutBlocks()).painter!
            as StoryboardCutBlocksPainter;
    expect(
      painter.baseTextStyle,
      DefaultTextStyle.of(tester.element(_cutBlocks())).style,
      reason: '↩️it was the theme\'s labelSmall, a style no other block '
          'word reads',
    );
  });

  testWidgets('the folded row writes a length as the rulers count — under '
      'the seconds display, seconds and koma', (tester) async {
    await _pumpFolded(
      tester,
      storyboard: true,
      rulerView: FrameRulerView.secondsPlusFrames,
    );
    final painter =
        tester.widget<CustomPaint>(_cutBlocks()).painter!
            as StoryboardCutBlocksPainter;
    expect(painter.showSeconds, isTrue);
  });

  testWidgets('F-755: the folded row says the length a cut\'s O.L draws it '
      'for, as the open row does', (tester) async {
    final blank = createDefaultProject();
    final track = blank.tracks.single;
    final end = track.cuts.first.duration;
    await _pumpFolded(
      tester,
      storyboard: true,
      project: blank.copyWith(
        tracks: [
          track.copyWith(
            transitionLayer: track.transitionLayer.copyWith(
              instructions: {
                end - 2: const InstructionEvent(instructionId: 'ol', length: 6),
              },
            ),
          ),
        ],
      ),
    );
    final session = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session;

    final painter =
        tester.widget<CustomPaint>(_cutBlocks()).painter!
            as StoryboardCutBlocksPainter;
    final word = conteWordsIn(
      session.languageSettings.value.notationLanguage,
    ).olLength;
    expect(painter.blocks().first.drawnLength, '(${end + 4})');
    expect(painter.drawnLengthWord, word);
  });

  testWidgets('D15 ③: thumbnails are ON in the folded row, because the same '
      'painter draws them in the open one', (tester) async {
    await _pumpFolded(tester, storyboard: true);
    final painter =
        tester.widget<CustomPaint>(_cutBlocks()).painter!
            as StoryboardCutBlocksPainter;
    expect(painter.showThumbnails, isTrue);
    expect(painter.thumbnails, isNotNull);

    // …and a picture that lands repaints it, as it does the open row.
    // ↩️The folded row took the resolver alone and heard nothing: its
    // pictures showed whenever something else happened to repaint it.
    final render = tester.renderObject<RenderCustomPaint>(_cutBlocks());
    expect(render.debugNeedsPaint, isFalse, reason: 'the premise: settled');
    // A picture of the row's cut at a height no block asks for, rendered
    // and landed on the real clock, with no frame drawn after it.
    final thumbnails = painter.thumbnails!;
    final cut = painter.entries.first.cut;
    thumbnails.resolve(cut, 0, shownHeight: 1000);
    expect(thumbnails.pending(), isTrue, reason: 'the premise: it renders');
    expect(
      await tester.runAsync(
        () => pollUntil(() {
          turnThePumpedClock(tester);
          return !thumbnails.pending();
        }),
      ),
      isTrue,
      reason: 'the premise: it landed',
    );
    expect(render.debugNeedsPaint, isTrue, reason: 'the folded row heard it');
  });

  // F-248: the cut you stand on wears the standing wash over its band
  // ground here too, while the conte's row you stand on is this one — one
  // standing place — on a layer over the row (F-657-Q2).
  List<CutId> standing(WidgetTester tester) {
    final wash = tester.widget<StoryboardCutWash>(
      find.byKey(const ValueKey<String>('collapsed-storyboard-cut-wash')),
    );
    final cut = wash.cut.value;
    return [if (cut != null && wash.blocks.washOf(cut) != null) cut];
  }

  testWidgets('F-248: standing on the V row, the cut under the playhead is '
      'the one stood on — the same channel as the open row', (tester) async {
    await _pumpFolded(tester, storyboard: true);
    expect(standing(tester), hasLength(1));
    // Painted as it is handed: in the cut's corners, its band ground alone.
    expect(
      find.byKey(const ValueKey<String>('collapsed-storyboard-cut-wash')),
      paints
        ..clipRRect()
        ..path(color: timelineStandingWashColor),
    );
  });

  // ↩️F-322 (유저 2026-10-09: 「콘티패널 간편오버레이가 … V행고정인데
  // 서있는곳 보여주도록」): standing on an S row, the folded row is that S
  // row, so no cut row is shown to wear the wash. ↩️F-248 had the V row
  // stay, its bands unwashed.
  testWidgets('F-248 ↩️F-322: standing on an S row instead, the folded row '
      'is that row — no cut row is left to wear the wash', (tester) async {
    await _pumpFolded(tester, storyboard: true);
    final session = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session;
    final rows = session.activeTrack.seLayers;
    expect(rows, isNotEmpty, reason: 'premise: an S row to stand on');
    expect(_cutBlocks(), findsOneWidget, reason: 'premise: the V row first');
    session.standing.selectRow(LayerRowAddress(rows.first.id));
    await tester.pumpAndSettle();
    expect(_cutBlocks(), findsNothing);
  });

  testWidgets('a folded TIMELINE is untouched — it still shows its own rail '
      'row and its own height', (tester) async {
    await _pumpFolded(tester, storyboard: false);

    expect(_cutBlocks(), findsNothing);
    expect(
      find.descendant(
        of: find.byType(CollapsedRowOverlay),
        matching: find.byType(TimelineLayerControlsRow),
      ),
      findsOneWidget,
    );
    expect(
      tester
          .widget<CollapsedRowOverlay>(find.byType(CollapsedRowOverlay))
          .height,
      CollapsedRowOverlay.defaultHeight,
    );
  });

  testWidgets('the folded storyboard draws at the conte zoom of a timeline '
      'opened after it folded — each timeline keeps its own (H78)', (
    tester,
  ) async {
    await _pumpFolded(tester, storyboard: true);
    final session = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session;
    double shown() => tester
        .widget<CollapsedRowOverlay>(find.byType(CollapsedRowOverlay))
        .pixelsPerFrame;
    session.timelineVerbs.addTimeline();
    await tester.pumpAndSettle();
    expect(
      shown(),
      PanelViewMemory.defaultStoryboardPixelsPerFrame,
      reason: '⛔전제: the new timeline, at the default',
    );

    session.panelViews.storyboardPixelsPerFrame.value = 3;
    await tester.pump();

    expect(shown(), 3);
  });
}
