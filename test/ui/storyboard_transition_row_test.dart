import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/timeline_coverage.dart'
    show TimelineBlockEdge;
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/ui/dialogs/instruction_event_dialog.dart'
    show InstructionEventDialog;
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/transitions.dart';
import 'package:anicel/src/ui/storyboard_panel.dart';
import 'package:anicel/src/ui/storyboard_playhead_mapping.dart';
import 'package:anicel/src/ui/storyboard_tab_host.dart';
import 'package:anicel/src/ui/timeline/instance_editor_commands.dart'
    show editOnPanel;
import 'package:anicel/src/ui/timeline/timeline_drag_preview.dart'
    show timelineDragPreviewGlobalLayerFor;
import 'package:anicel/src/ui/timeline/timeline_action_toolbar.dart'
    show SharedCommandPill, TimelineActionToolbar;
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart'
    show StoryboardToolbarPanelContext;

import '../helpers/storyboard_host.dart';
import 'flyout_test_helpers.dart' show readCommandEnabled;

/// The GLOBAL surface authors transitions. The transition row is track-owned
/// and its spans address the track's frame axis, so this panel — not the cut
/// timeline, which shows the same spans read-only — is where an O.L is made,
/// sized and named.
///
/// The conte as its tab hosts it ([pumpStoryboardHost]) — its bar is the
/// tab's own.
Future<StoryboardPanel> _openStoryboard(WidgetTester tester) async {
  await pumpStoryboardHost(
    tester,
    createDefaultProject(),
    surface: const Size(1400, 800),
    sharedPill: true,
  );
  return tester.widget<StoryboardPanel>(find.byType(StoryboardPanel));
}

StoryboardPanel _panel(WidgetTester tester) =>
    tester.widget<StoryboardPanel>(find.byType(StoryboardPanel));

Track _track(WidgetTester tester) => _panel(tester).project.tracks.single;

/// Stand on the transition row at [frame].
///
/// 🚨It has to be THIS row and not the track row: the verb dispatches off the
/// rail's `selectedRow`, because the storyboard rail's standing row is separate
/// state from the cut's drawing target (user 2026-07-27) and the transition row
/// is invisible to anything reading `activeLayer`.
Future<void> _standOnTransitionRow(WidgetTester tester, int frame) async {
  _panel(tester).onRowFramePress!(
    LayerRowAddress(_track(tester).transitionLayer.id),
    frame,
  );
  await tester.pumpAndSettle();
}

/// Open the frame pill and press Edit Instance — the real path, not the
/// callback. Which button the rail grows is exactly what this round changed,
/// so the test drives the button.
/// ① moved Edit Instance out of the frame MENU and onto the frame pill, so
/// there is nothing to open first — and opening the menu now actively
/// breaks the tap, because the barrier swallows it while the button sits
/// behind. The bar scrolls, so scroll to it before pressing.
Future<void> _tapEditInstance(WidgetTester tester) async {
  final button = find.byKey(const ValueKey<String>('shared-edit-button'));
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
}

/// Whether the pill offers the verb here.
Future<bool> _editInstanceEnabled(WidgetTester tester) async {
  return readCommandEnabled(
    tester,
    const ValueKey<String>('shared-edit-button'),
  );
}

/// The frame pill's ＋ — the verb that CREATES (F-105). Driven through the
/// button for the reason [_tapEditInstance] gives.
Future<void> _tapNew(WidgetTester tester) async {
  final button = find.byKey(const ValueKey<String>('new-frame-button'));
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
}

/// The collaborator the storyboard authors through — named so
/// `tool/mutation_run.dart` runs this file for it: the cut-view suite that
/// also names it only READS the row, and creation is where 유저 #17's
/// selection-length law lives.
Transitions transitionsOf(EditorSessionManager session) =>
    session.transitions;

void main() {
  group('the transition row on the global rail', () {
    testWidgets('is there for every track, ABOVE the SE rows', (tester) async {
      await _openStoryboard(tester);
      final trackId = _track(tester).id.value;

      final label = find.byKey(
        ValueKey<String>('storyboard-transition-label-$trackId'),
      );
      final strip = find.byKey(
        ValueKey<String>('storyboard-transition-row-$trackId'),
      );
      expect(label, findsOneWidget);
      expect(strip, findsOneWidget);

      // Above the S rows on both columns — the rail and the strip mirror one
      // geometry, so a row that led one and trailed the other would drift the
      // selection bands off their rows.
      final seLabel = find.byKey(
        ValueKey<String>('storyboard-se-label-$trackId-1'),
      );
      expect(
        tester.getTopLeft(label).dy,
        lessThan(tester.getTopLeft(seLabel).dy),
      );
      expect(
        tester.getTopLeft(strip).dy,
        lessThan(
          tester
              .getTopLeft(
                find.byKey(const ValueKey<String>('storyboard-se-row-0-1')),
              )
              .dy,
        ),
      );
      // The two columns agree on the row's top, which is what keeps the rail
      // and the strips in lockstep.
      expect(tester.getTopLeft(label).dy, tester.getTopLeft(strip).dy);
    });

    testWidgets('is a layer row that SELECTS, like every other row', (
      tester,
    ) async {
      await _openStoryboard(tester);
      final layer = _track(tester).transitionLayer;
      expect(layer.kind, LayerKind.transition);

      _panel(tester).onRowFramePress!(LayerRowAddress(layer.id), 4);
      await tester.pumpAndSettle();

      expect(_panel(tester).stoodRow!.value, LayerRowAddress(layer.id));
      // Owning no cuts, it lands the playhead and takes no cut active — the
      // SE rows' rule, and for the same reason.
      expect(_panel(tester).playheadFrame?.value, 4);
    });

    testWidgets('the row grows NO button of its own — the pill\'s ＋ and Edit '
        'are its verbs', (tester) async {
      await _openStoryboard(tester);
      final trackId = _track(tester).id.value;

      // 유저 2026-08-11: 「프레임생성하는거 행에 버튼만들어서 넣은거같은데,
      // 그게아니라 인스턴스편집버튼으로 작동하도록. 삭제나 그런거 다 똑같이」.
      // The rail's `＋` was the predecessor and it is gone; a second entrance
      // is how "delete works from the dialog but not from the pill" starts.
      //
      // ↩️「Edit Instance is the whole verb」 is withdrawn (유저 2026-09-15:
      // 「만약 내가 말했던거라면 철회야」 · 「통일 — 편집 버튼은 빈 칸에서
      // 꺼진다」). The row still grows no button: the pill's ＋ creates here as
      // on every row.
      expect(
        find.byKey(ValueKey<String>('storyboard-transition-add-$trackId')),
        findsNothing,
      );
    });

    testWidgets('↩️on an EMPTY frame Edit Instance is dark and makes nothing — '
        'the ＋ makes a one-frame span at the playhead, and the strip draws '
        'it', (tester) async {
      // ↩️This pinned Edit CREATING here (08-11). 09-15: 「통일 — 편집 버튼은
      // 빈 칸에서 꺼진다」.
      await _openStoryboard(tester);
      await _standOnTransitionRow(tester, 6);
      expect(await _editInstanceEnabled(tester), isFalse);
      await _tapEditInstance(tester);
      expect(_track(tester).transitionLayer.instructions, isEmpty);

      await _tapNew(tester);

      final spans = _track(tester).transitionLayer.instructions;
      expect(spans.keys, [6]);
      expect(spans[6]!.length, 1);
      // The paper the strip lays under the span — proof the row renders what
      // the track stores, on the global axis.
      expect(
        find.byKey(
          ValueKey<String>(
            'storyboard-transition-paper-'
            '${_track(tester).transitionLayer.id}-6',
          ),
        ),
        findsOneWidget,
      );
    });

    testWidgets('Edit Instance EDITS where a span covers the frame — it opens '
        'that span and makes no second one', (tester) async {
      await _openStoryboard(tester);
      await _standOnTransitionRow(tester, 2);
      await _tapNew(tester);
      expect(_track(tester).transitionLayer.instructions.keys, [2]);

      // Same frame again. The old `＋` went dark here because it could only
      // create; one verb opens the span instead, which is where its term is
      // repicked and where it is deleted.
      //
      // ↩️The ＋ made it and Edit opens it (F-105, 유저 2026-09-15).
      await _standOnTransitionRow(tester, 2);
      await _tapEditInstance(tester);
      expect(find.byType(InstructionEventDialog), findsOneWidget);
      expect(
        _track(tester).transitionLayer.instructions.keys,
        [2],
        reason:
            'opening the editor must not add a span beside the one it edits',
      );
    });

    testWidgets('↩️Edit Instance is LIT on a span and DARK one frame off it', (
      tester,
    ) async {
      // ↩️It stayed LIVE right across the row while it also created (08-11:
      // 「ON the span it edits, one frame off it it creates」); 09-15 unified
      // it with every other row — 「통일 — 편집 버튼은 빈 칸에서 꺼진다」.
      await _openStoryboard(tester);
      await _standOnTransitionRow(tester, 8);
      await _tapNew(tester);
      expect(_track(tester).transitionLayer.instructions.keys, [8]);

      // ⛔No flyout to close any more (①): reading the button's enablement
      // opens nothing, and the old dismissing tap would land on the canvas.
      await _standOnTransitionRow(tester, 8);
      expect(await _editInstanceEnabled(tester), isTrue);

      await _standOnTransitionRow(tester, 9);
      expect(await _editInstanceEnabled(tester), isFalse);
    });
  });

  group('the playhead a transition is created at', () {
    /// Two cuts with a 4-frame gap before the second — the shape that tells
    /// "cut start + local index" apart from the track-global playhead.
    (EditorSessionManager, CutId, int) gappedSession() {
      final session = EditorSessionManager(
        initialProject: createDefaultProject(),
      );
      addTearDown(session.dispose);
      session.cutVerbs.createCut();
      final track = session.repository.requireProject().tracks.first;
      final second = track.cuts[1].id;
      session.repository.updateCutLeadingGap(
        cutId: second,
        leadingGapFrames: 4,
      );
      return (session, second, track.cuts[0].duration);
    }

    test('a GAP parking creates the span at the gap frame — a gap is a '
        'legitimate partner (the fade to black, and the のりしろ an animator '
        'gets by opening a gap in front of their only cut)', () {
      final (session, _, aEnd) = gappedSession();

      seekStoryboardGlobalFrame(session, aEnd + 2);
      expect(session.activeCutId, isNull, reason: 'a gap holds no cut');

      expect(
        transitionsOf(session).canCreateTransitionSpanAtPlayhead,
        isTrue,
      );
      transitionsOf(session).createTransitionSpanAtPlayhead();

      expect(
        session.activeTrack.transitionLayer.instructions.keys,
        [aEnd + 2],
        reason: 'the span lands where the playhead is, not at cut-start + 0',
      );
    });

    test('a span on the SECOND cut lands at its GLOBAL frame, not its local '
        'one', () {
      final (session, second, aEnd) = gappedSession();
      session.selectCut(second);
      session.selectFrameIndex(1);

      session.transitions.createTransitionSpanAtPlayhead();

      expect(session.activeTrack.transitionLayer.instructions.keys, [
        aEnd + 4 + 1,
      ]);
    });

    /// 🚨★★ 유저 #17 (2026-08-15): 「스토리보드패널의 **트랜지션레이어**,
    /// 선택범위로 프레임생성누르면 **선택범위만큼 생성되는게 일반적인데 이
    /// 레이어만 다름.** 대체 왜? **왜 이렇게 규칙을 가끔가다 통일안하는거지?**」
    ///
    /// The length was the literal `1`. Every other row takes its count from
    /// the range, so this row was a special case with no rule behind it —
    /// and a special case is exactly what "규칙을 통일 안 한다" describes.
    group('a selection range says how long the span is', () {
      (EditorSessionManager, void Function(int, int)) rangedSession() {
        final session = EditorSessionManager(
          initialProject: createDefaultProject(),
        );
        addTearDown(session.dispose);
        void selectOverTransition(int from, int to) {
          session.updateTrackRowRangeSelectionByFrame(
            layerId: session.activeTrack.transitionLayer.id,
            anchorGlobalFrame: from,
            headGlobalFrame: to,
          );
        }

        return (session, selectOverTransition);
      }

      test('the span is as long as the range, and starts where it starts', () {
        final (session, selectOverTransition) = rangedSession();
        selectOverTransition(4, 9);

        expect(session.transitions.canCreateTransitionSpanAtPlayhead, isTrue);
        session.transitions.createTransitionSpanAtPlayhead();

        final spans = session.activeTrack.transitionLayer.instructions;
        expect(spans.keys, [4]);
        expect(
          spans[4]!.length,
          6,
          reason: 'frames 4 through 9 inclusive — 선택범위만큼',
        );
      });

      test('no range is still the playhead and one frame — this adds a rung, '
          'it does not move the ladder', () {
        final (session, _) = rangedSession();
        session.selectGlobalFrame(3);

        session.transitions.createTransitionSpanAtPlayhead();

        final spans = session.activeTrack.transitionLayer.instructions;
        expect(spans.keys, [3]);
        expect(spans[3]!.length, 1);
      });

      test('a range whose start is already covered refuses — and the gate '
          'says so with the SAME sentence the verb uses', () {
        final (session, selectOverTransition) = rangedSession();
        session.selectGlobalFrame(4);
        session.transitions.createTransitionSpanAtPlayhead();
        expect(session.activeTrack.transitionLayer.instructions.keys, [4]);

        selectOverTransition(4, 9);
        expect(
          session.transitions.canCreateTransitionSpanAtPlayhead,
          isFalse,
          reason: 'the button must not light for a press that cannot land',
        );
        session.transitions.createTransitionSpanAtPlayhead();
        expect(
          session.activeTrack.transitionLayer.instructions[4]!.length,
          1,
          reason: 'and the press changed nothing',
        );
      });

      test('a range that runs into an existing span lands SHORT rather than '
          'refusing — the room ran out, the press did not', () {
        final (session, selectOverTransition) = rangedSession();
        session.selectGlobalFrame(8);
        session.transitions.createTransitionSpanAtPlayhead();

        selectOverTransition(4, 20);
        expect(session.transitions.canCreateTransitionSpanAtPlayhead, isTrue);
        session.transitions.createTransitionSpanAtPlayhead();

        final spans = session.activeTrack.transitionLayer.instructions;
        expect(spans.keys, [4, 8]);
        expect(
          spans[4]!.length,
          4,
          reason: 'clamped to where the next span starts, not refused',
        );
      });
    });
  });

  group('sizing a transition span', () {
    test('the END grip lengthens it; ONE undo restores the length', () {
      final session = EditorSessionManager(
        initialProject: createDefaultProject(),
      );
      addTearDown(session.dispose);
      session.selectGlobalFrame(3);
      session.transitions.createTransitionSpanAtPlayhead();
      expect(session.activeTrack.transitionLayer.instructions[3]!.length, 1);

      expect(
        session.edgeDrag.beginTransitionEdgeDrag(
          spanStartIndex: 3,
          edge: TimelineBlockEdge.end,
        ),
        isTrue,
      );
      session.edgeDrag.updateTransitionEdgeDrag(11);
      // The in-flight form is on the preview channel, so the strip can follow
      // the hand while the repository still holds the committed span.
      expect(
        _inFlight(session)!.instructions[3]!.length,
        12,
      );
      expect(
        session.activeTrack.transitionLayer.instructions[3]!.length,
        1,
        reason: 'nothing is committed until release',
      );

      session.edgeDrag.endTransitionEdgeDrag();
      expect(session.dragPreview.value, isNull);
      expect(session.activeTrack.transitionLayer.instructions[3]!.length, 12);

      session.undo();
      expect(
        session.activeTrack.transitionLayer.instructions[3]!.length,
        1,
        reason: 'one release, one undo step',
      );
    });

    test('the START grip moves the start and holds the end', () {
      final session = EditorSessionManager(
        initialProject: createDefaultProject(),
      );
      addTearDown(session.dispose);
      session.selectGlobalFrame(10);
      session.transitions.createTransitionSpanAtPlayhead();
      session.edgeDrag.beginTransitionEdgeDrag(
        spanStartIndex: 10,
        edge: TimelineBlockEdge.end,
      );
      session.edgeDrag.updateTransitionEdgeDrag(5);
      session.edgeDrag.endTransitionEdgeDrag();
      expect(session.activeTrack.transitionLayer.instructions[10]!.length, 6);

      session.edgeDrag.beginTransitionEdgeDrag(
        spanStartIndex: 10,
        edge: TimelineBlockEdge.start,
      );
      session.edgeDrag.updateTransitionEdgeDrag(-4);
      session.edgeDrag.endTransitionEdgeDrag();

      final spans = session.activeTrack.transitionLayer.instructions;
      expect(spans.keys, [6]);
      expect(
        spans[6]!.length,
        10,
        reason: 'the end stayed at 16 — the start is what moved',
      );
    });

    test('a cancelled drag commits nothing and drops the preview', () {
      final session = EditorSessionManager(
        initialProject: createDefaultProject(),
      );
      addTearDown(session.dispose);
      session.selectGlobalFrame(1);
      session.transitions.createTransitionSpanAtPlayhead();

      session.edgeDrag.beginTransitionEdgeDrag(
        spanStartIndex: 1,
        edge: TimelineBlockEdge.end,
      );
      session.edgeDrag.updateTransitionEdgeDrag(20);
      session.edgeDrag.cancelTransitionEdgeDrag();

      expect(session.dragPreview.value, isNull);
      expect(session.activeTrack.transitionLayer.instructions[1]!.length, 1);
    });

    test('a grip on a frame no span starts at is refused', () {
      final session = EditorSessionManager(
        initialProject: createDefaultProject(),
      );
      addTearDown(session.dispose);
      expect(
        session.edgeDrag.beginTransitionEdgeDrag(
          spanStartIndex: 4,
          edge: TimelineBlockEdge.end,
        ),
        isFalse,
      );
    });

    test('a refused grip leaves an in-flight drag exactly as it was', () {
      final session = EditorSessionManager(
        initialProject: createDefaultProject(),
      );
      addTearDown(session.dispose);
      session.selectGlobalFrame(3);
      session.transitions.createTransitionSpanAtPlayhead();

      expect(
        session.edgeDrag.beginTransitionEdgeDrag(
          spanStartIndex: 3,
          edge: TimelineBlockEdge.end,
        ),
        isTrue,
      );
      session.edgeDrag.updateTransitionEdgeDrag(5);

      // A second grip lands where no span starts: refused — and the drag
      // already in flight neither loses its preview nor its commit.
      expect(
        session.edgeDrag.beginTransitionEdgeDrag(
          spanStartIndex: 9,
          edge: TimelineBlockEdge.end,
        ),
        isFalse,
      );
      expect(
        _inFlight(session)!.instructions[3]!.length,
        6,
        reason: 'the refusal must not clear the live preview',
      );

      session.edgeDrag.updateTransitionEdgeDrag(7);
      session.edgeDrag.endTransitionEdgeDrag();
      expect(session.dragPreview.value, isNull);
      expect(session.activeTrack.transitionLayer.instructions[3]!.length, 8);
    });
  });

  group('naming and removing a span', () {
    test('the term is replaced without moving or resizing the span', () {
      final session = EditorSessionManager(
        initialProject: createDefaultProject(),
      );
      addTearDown(session.dispose);
      session.selectGlobalFrame(2);
      session.transitions.createTransitionSpanAtPlayhead();
      session.edgeDrag.beginTransitionEdgeDrag(
        spanStartIndex: 2,
        edge: TimelineBlockEdge.end,
      );
      session.edgeDrag.updateTransitionEdgeDrag(9);
      session.edgeDrag.endTransitionEdgeDrag();

      final terms = session.transitions.transitionInstructionDefs;
      expect(terms.length, greaterThan(1));
      final other = terms.last;
      session.transitions.replaceTransitionEventAt(
        6,
        session.activeTrack.transitionLayer.instructions[2]!.copyWith(
          instructionId: other.id,
        ),
      );

      final spans = session.activeTrack.transitionLayer.instructions;
      expect(spans.keys, [2], reason: 'the start never moves');
      expect(spans[2]!.length, 10, reason: 'the grips own the length');
      expect(spans[2]!.instructionId, other.id);
    });

    test('the vocabulary offered is the 場面転換 terms only, and the editable '
        'set is untouched by that filter', () {
      final session = EditorSessionManager(
        initialProject: createDefaultProject(),
      );
      addTearDown(session.dispose);

      final filtered = session.transitions.transitionInstructionSet.defs;
      expect(filtered, isNotEmpty);
      expect(
        filtered.length,
        lessThan(session.camera.cameraInstructionSet.defs.length),
      );
      expect(
        session.transitions.transitionInstructionDefs.map((def) => def.id),
        filtered.map((def) => def.id),
      );
    });

    test('removing the covering span empties the row', () {
      final session = EditorSessionManager(
        initialProject: createDefaultProject(),
      );
      addTearDown(session.dispose);
      session.selectGlobalFrame(5);
      session.transitions.createTransitionSpanAtPlayhead();
      expect(session.transitions.transitionSpanAt(5), isNotNull);

      session.transitions.removeTransitionSpanAt(5);
      expect(session.activeTrack.transitionLayer.instructions, isEmpty);

      session.undo();
      expect(session.activeTrack.transitionLayer.instructions.keys, [5]);
    });
  });

  /// ③ Edit opens a span from this panel, where it is edited and deleted; on
  /// an empty frame Edit is dark and makes nothing.
  ///
  /// ↩️It was ONE verb that also created (08-11). 유저 2026-09-15: 「통일 —
  /// 편집 버튼은 빈 칸에서 꺼진다」 and 「만약 내가 말했던거라면 철회야」 — the
  /// ＋ creates here as on every row.
  ///
  /// 🚨The dispatch had to be the RAIL's standing row, not `activeLayer`: the
  /// storyboard rail's row selection is separate state from the cut's drawing
  /// target (user 2026-07-27, and `selectRow` says so out loud), so the shared
  /// `editActiveInstance` cannot see this row at all. My first attempt routed
  /// through it with a flag and reached nothing — `activeLayer` was still the
  /// cut's animation layer.
  ///
  /// The cut view's half (it must still refuse) is in
  /// `transition_row_in_cut_test.dart`; between them the fork is pinned from
  /// both sides.
  group('the instance-edit verb on the global axis', () {
    SharedCommandPill pillOf(WidgetTester tester) =>
        tester.widget<SharedCommandPill>(find.byType(SharedCommandPill));

    /// The panel's own dispatch, as its shared pill's Edit button presses it.
    Future<void> editInstance(WidgetTester tester) async {
      final toolbar = tester.widget<TimelineActionToolbar>(
        find.byType(TimelineActionToolbar),
      );
      expect(
        toolbar.panelContext,
        isA<StoryboardToolbarPanelContext>(),
        reason: 'the storyboard must mount ITS OWN dispatch context (B8)',
      );
      expect(
        pillOf(tester).panelContext.canEditInstance,
        isTrue,
        reason: 'the pill has to be ENABLED, or the wiring is unreachable',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('shared-edit-button')),
      );
    }

    testWidgets('opens the span dialog when a span covers the playhead', (
      tester,
    ) async {
      await _openStoryboard(tester);
      final session = tester
          .widget<StoryboardTabHost>(find.byType(StoryboardTabHost))
          .session;
      session.selectGlobalFrame(5);
      session.transitions.createTransitionSpanAtPlayhead();
      await tester.pumpAndSettle();
      session.selectRow(
        LayerRowAddress(session.activeTrack.transitionLayer.id),
      );
      await tester.pumpAndSettle();

      await editInstance(tester);
      await tester.pumpAndSettle();

      expect(find.byType(InstructionEventDialog), findsOneWidget);
      // The picker is the FILTERED vocabulary, and it offers no set editor —
      // committing a filtered copy would drop every camera-work term.
      final dialog = tester.widget<InstructionEventDialog>(
        find.byType(InstructionEventDialog),
      );
      expect(dialog.instructionSet.defs, session.transitions.transitionInstructionDefs);
      expect(dialog.onEditInstructionSet, isNull);
      // Dismiss through the route so the test leaves no dialog standing.
      Navigator.of(tester.element(find.byType(InstructionEventDialog))).pop();
      await tester.pumpAndSettle();
      expect(
        session.activeTrack.transitionLayer.instructions.keys,
        [5],
        reason: 'cancelling changed nothing',
      );
    });

    testWidgets('↩️is DARK on an empty frame, and its dispatch pressed anyway '
        'makes nothing — the ＋ is what creates', (tester) async {
      // ↩️This pinned the verb CREATING here — 「one verb for both, so the
      // rail needs no creation button of its own」 (08-11). 유저 2026-09-15:
      // 「통일 — 편집 버튼은 빈 칸에서 꺼진다」.
      await _openStoryboard(tester);
      final session = tester
          .widget<StoryboardTabHost>(find.byType(StoryboardTabHost))
          .session;
      session.selectGlobalFrame(7);
      session.selectRow(
        LayerRowAddress(session.activeTrack.transitionLayer.id),
      );
      await tester.pumpAndSettle();
      expect(session.activeTrack.transitionLayer.instructions, isEmpty);
      // ⚠️The rail is standing here while `activeLayer` is NOT this row — the
      // separation that made the shared dispatch unusable.
      expect(session.selectedRow, isA<LayerRowAddress>());
      expect(session.activeLayer?.kind, isNot(LayerKind.transition));
      expect(session.editingGlobalFrame, 7);

      final panel = pillOf(tester).panelContext;
      expect(panel.canEditInstance, isFalse);
      // The pill is dark, so press its dispatch directly: a gate that only
      // greyed the button would still create through it.
      unawaited(
        editOnPanel(
          tester.element(find.byType(SharedCommandPill)),
          session,
          panel: panel,
          previewAxis: Axis.horizontal,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(InstructionEventDialog), findsNothing);
      expect(session.transitions.transitionSpanAt(7), isNull);
    });
  });
}

/// The transition row as the drag in flight would leave it, on the global
/// axis — the form the storyboard's strip draws off the one drag-preview
/// channel.
Layer? _inFlight(EditorSessionManager session) =>
    timelineDragPreviewGlobalLayerFor(
      session.dragPreview.value,
      session.activeTrack.transitionLayer.id,
    );
