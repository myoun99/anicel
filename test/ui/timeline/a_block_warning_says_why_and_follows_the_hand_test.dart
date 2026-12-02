import 'dart:collection';

import 'package:flutter/gestures.dart'
    show PointerDeviceKind, kLongPressTimeout;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RendererBinding;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/models/timeline_coverage.dart'
    show TimelineBlockEdge;
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/storyboard_tab_host.dart' show StoryboardTabHost;
import 'package:anicel/src/ui/text/app_strings.dart' show AppText;
import 'package:anicel/src/ui/timeline/axis_turn.dart'
    show extentAcross, extentAlong, offsetAlong;
import 'package:anicel/src/ui/timeline/timeline_exposure_comma_drag_handle.dart'
    show TimelineBlockEdgeGrip;
import 'package:anicel/src/ui/timeline/timeline_orientation.dart';
import 'package:anicel/src/ui/timeline/timeline_drag_preview.dart'
    show BlockMoveDragPreview, CutTrimDragPreview, MovieEndDragPreview;
import 'package:anicel/src/ui/timeline_tab_host.dart' show TimelineTabHost;
import 'package:anicel/src/ui/widgets/panel_flyout.dart' show PanelFlyoutItem;

import '../../helpers/storyboard_host.dart';
import '../../helpers/timeline_host.dart';

/// F-495 (유저 2026-10-28): 「FI같은거 컷에 걸쳐있어서 위에 빨간줄
/// 생기는거 … 이유가 뭔지 모르겠으니 블록에 호버하면 툴팁 띄우도록. 그리고
/// 제대로 엣지 조작해서 컷 안에 넣으면 빨간줄 사라지는데, 컷 안에 넣고 나서
/// 손 떼야 빨간줄 사라짐. 우리 원칙은 뭐든 최대한 라이브로 보여주는거니까」.
///
/// ① The block says why under a hover anywhere on it — its red line only
/// shows it. ② The line follows the hand: a drag that brings the fade inside
/// its cut takes it off while the hand is still down, and the same drag
/// taken back out puts it back — on the cut's row and the conte's.
void main() {
  /// The span's whole cut view and the conte at this size: every frame of
  /// cut 1 on screen, where a hover can find it.
  const wide = Size(2400, 700);
  const tall = Size(1400, 2400);

  /// Cut 1 of two, open, its transition row holding an F.O inside it at 2
  /// and one at [crossingOf] that runs four frames past its end — refused
  /// and marked (D26).
  Future<void> fadesOnCutOne(
    WidgetTester tester,
    EditorSessionManager session,
  ) async {
    session.cutVerbs.createCut();
    await tester.pumpAndSettle();
    final first = session.repository.requireProject().tracks.first.cuts.first;
    session.transitions.updateTransitionInstructions(
      SplayTreeMap<int, InstructionEvent>.from({
        2: const InstructionEvent(instructionId: 'fo', length: 4),
        first.duration - 4: const InstructionEvent(
          instructionId: 'fo',
          length: 8,
        ),
      }),
    );
    session.selectCut(first.id);
    await tester.pumpAndSettle();
  }

  /// Where the crossing fade starts — on the track and, cut 1 standing at
  /// its frame 0, in the cut.
  int crossingOf(EditorSessionManager session) =>
      session.repository.requireProject().tracks.first.cuts.first.duration -
      4;

  String rowId(EditorSessionManager session) =>
      session.activeTrack.transitionLayer.id.value;

  String warning() => AppText.strings.tlTransitionCrossingWarning;

  Future<EditorSessionManager> theCutView(
    WidgetTester tester, {
    required bool xsheet,
  }) async {
    final session = await pumpTimelineHost(
      tester,
      createDefaultProject(),
      surface: xsheet ? tall : wide,
      orientation: xsheet
          ? TimelineOrientation.vertical
          : TimelineOrientation.horizontal,
    );
    await fadesOnCutOne(tester, session);
    return session;
  }

  Future<EditorSessionManager> theConte(WidgetTester tester) async {
    final session = await pumpStoryboardHost(
      tester,
      createDefaultProject(),
      surface: wide,
    );
    await fadesOnCutOne(tester, session);
    return session;
  }

  /// The test's one mouse, resting at [at] as long as a tooltip waits.
  TestGesture? mouse;
  Future<void> hoverAt(WidgetTester tester, Offset at) async {
    if (mouse == null) {
      final added = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await added.addPointer(location: Offset.zero);
      addTearDown(() async {
        await added.removePointer();
        mouse = null;
      });
      mouse = added;
    }
    await mouse!.moveTo(at);
    await tester.pump(const Duration(seconds: 2));
  }

  /// A point on [block] off the lines it meets: a quarter along it — the
  /// crossing fade straddles its cut's end line, the end's own grip — and
  /// halfway across, off its near edge, where its red line lies.
  Offset onTheBlock(
    WidgetTester tester,
    Finder block,
    Type host, {
    Axis axis = Axis.horizontal,
  }) {
    final rect = tester.getRect(block);
    final at =
        rect.topLeft +
        offsetAlong(
          axis,
          along: extentAlong(axis, rect.size) / 4,
          across: extentAcross(axis, rect.size) / 2,
        );
    expect(
      tester.getRect(find.byType(host)).contains(at),
      isTrue,
      reason: '⛔전제: the block is on screen',
    );
    return at;
  }

  /// The cut view's key namespace: the timeline's, or the X-sheet's.
  String surfaceOf({required bool xsheet}) => xsheet ? 'xsheet' : 'timeline';

  group('① the block says why under a hover anywhere on it', () {
    for (final xsheet in [false, true]) {
      testWidgets('on the cut\'s row${xsheet ? ' (X-sheet)' : ''}', (
        tester,
      ) async {
        final session = await theCutView(tester, xsheet: xsheet);
        final id = rowId(session);
        final crossing = crossingOf(session);
        final surface = surfaceOf(xsheet: xsheet);
        expect(
          find.byKey(
            ValueKey<String>('$surface-instruction-crossing-$id-$crossing'),
          ),
          findsOneWidget,
          reason: '⛔전제: the crossing fade wears the line',
        );

        await hoverAt(
          tester,
          onTheBlock(
            tester,
            find.byKey(ValueKey<String>('$surface-instruction-$id-2')),
            TimelineTabHost,
            axis: xsheet ? Axis.vertical : Axis.horizontal,
          ),
        );
        expect(find.text(warning()), findsNothing, reason: 'a clean fade');

        final block = find.byKey(
          ValueKey<String>('$surface-instruction-$id-$crossing'),
        );
        await hoverAt(
          tester,
          onTheBlock(
            tester,
            block,
            TimelineTabHost,
            axis: xsheet ? Axis.vertical : Axis.horizontal,
          ),
        );
        expect(find.text(warning()), findsOneWidget);

        // …and on its start grip, which a pointer meets first (10-30).
        final grip = tester
            .getRect(
              find.descendant(
                of: find.byType(TimelineTabHost),
                matching: find.byWidgetPredicate(
                  (widget) =>
                      widget is TimelineBlockEdgeGrip &&
                      widget.layer.id ==
                          session.activeTrack.transitionLayer.id &&
                      widget.edge == TimelineBlockEdge.start &&
                      widget.blockStartIndex == crossing,
                ),
              ),
            )
            .intersect(tester.getRect(block));
        expect(grip.isEmpty, isFalse, reason: '⛔전제: the grip is on it');
        await hoverAt(tester, const Offset(4, 4));
        expect(find.text(warning()), findsNothing, reason: 'off the block');
        await hoverAt(tester, grip.center);
        expect(find.text(warning()), findsOneWidget, reason: 'on its grip');
      });
    }

    // The warning summons on the hover alone: the block keeps every press
    // any block takes. ↩️「Any block」 selected under a hand held past a
    // long press and then moved, until I-188 (유저 2026-12-02): a hold on
    // any block opens its press menu.
    testWidgets('and a hand on the block keeps its press — moved, it selects '
        'as on any block', (tester) async {
      final session = await theCutView(tester, xsheet: false);
      final block = find.byKey(
        ValueKey<String>(
          'timeline-instruction-${rowId(session)}-${crossingOf(session)}',
        ),
      );
      final cell = tester.getRect(block).width / 8;
      final hand = await tester.startGesture(
        onTheBlock(tester, block, TimelineTabHost),
        kind: PointerDeviceKind.touch,
      );
      await tester.pump();
      await hand.moveBy(Offset(-cell * 3, 0));
      await tester.pump();
      await hand.up();
      await tester.pumpAndSettle();

      final picked = session.frameRangeSelection.value;
      expect(picked?.layerId, session.activeTrack.transitionLayer.id);
      expect(picked!.endIndexExclusive - picked.startIndex, greaterThan(1));
    });

    testWidgets('…and held past a long press, it opens the block\'s press '
        'menu as any block does', (tester) async {
      final session = await theCutView(tester, xsheet: false);
      final block = find.byKey(
        ValueKey<String>(
          'timeline-instruction-${rowId(session)}-${crossingOf(session)}',
        ),
      );
      final hand = await tester.startGesture(
        onTheBlock(tester, block, TimelineTabHost),
        kind: PointerDeviceKind.touch,
      );
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
      await tester.pump();
      expect(
        find.byType(PopupMenuItem<PanelFlyoutItem>),
        findsWidgets,
        reason: 'the hold is the block\'s, not the warning\'s',
      );
      await hand.up();
      await tester.pumpAndSettle();
      expect(session.frameRangeSelection.value, isNull);
    });

    testWidgets('on the conte\'s row', (tester) async {
      final session = await theConte(tester);
      final id = rowId(session);
      final crossing = crossingOf(session);

      await hoverAt(
        tester,
        onTheBlock(
          tester,
          find.byKey(
            ValueKey<String>('storyboard-transition-paper-$id-$crossing'),
          ),
          StoryboardTabHost,
        ),
      );
      expect(find.text(warning()), findsOneWidget);
    });

    // The hands-on check (10-30, the conte at its 80%): a cut alone, its F.O
    // run past its end — the movie's — and the playhead on the fade's first
    // frame. The conte said nothing on the playhead's column: the fade's
    // start grip covers that frame whole at this zoom, and the warning lay
    // under it. Just past the end line, under the MOVIE's end handle, is the
    // next test's.
    testWidgets('on the conte\'s row — under its start grip, where the '
        'playhead stood, and past the movie\'s end', (tester) async {
      final session = await pumpStoryboardHost(
        tester,
        createDefaultProject(),
        surface: wide,
      );
      final cut = session.repository.requireProject().tracks.first.cuts.first;
      final end = cut.duration;
      final start = end - 3;
      session.transitions.updateTransitionInstructions(
        SplayTreeMap<int, InstructionEvent>.from({
          start: const InstructionEvent(instructionId: 'fo', length: 6),
        }),
      );
      session.selectCut(cut.id);
      session.selectFrameIndex(start);
      await tester.pumpAndSettle();
      final block = tester.getRect(
        find.byKey(
          ValueKey<String>(
            'storyboard-transition-paper-${rowId(session)}-$start',
          ),
        ),
      );
      final cell = block.width / 6;
      Offset onFrame(int frame) =>
          Offset(block.left + cell * (frame - start + 0.5), block.center.dy);
      bool covers(Finder finder, Offset at) =>
          tester.getRect(finder).contains(at);
      final startGrip = find.byWidgetPredicate(
        (widget) =>
            widget is TimelineBlockEdgeGrip &&
            widget.edge == TimelineBlockEdge.start &&
            widget.blockStartIndex == start,
      );
      expect(
        covers(
          find.byKey(const ValueKey('storyboard-playhead')),
          onFrame(start),
        ),
        isTrue,
        reason: '⛔전제: the playhead stands on the fade\'s first frame',
      );
      expect(covers(startGrip, onFrame(start)), isTrue, reason: '⛔전제');
      expect(
        covers(
          find.byKey(const ValueKey('storyboard-cut-end-handle')),
          onFrame(end + 2),
        ),
        isFalse,
        reason: '⛔전제: past the end handle',
      );

      for (final (where, frame) in [
        ('the playhead\'s column, under the start grip', start),
        ('past the movie\'s end', end + 2),
      ]) {
        await hoverAt(tester, const Offset(4, 4));
        expect(find.text(warning()), findsNothing, reason: 'off the block');
        await hoverAt(tester, onFrame(frame));
        expect(find.text(warning()), findsOneWidget, reason: where);
      }
    });

    /// Under an end line's grip — the panel's, over every row — on [block]:
    /// the warning says why, the cursor stays the grip's arrows, and a press
    /// there is the line's drag ([lineDrag]), never the block's (F-495-Q1,
    /// 유저 2026-11-07: 「잡이 위에서도 블록 툴팁을 띄운다」).
    Future<void> underTheEndGrip(
      WidgetTester tester,
      EditorSessionManager session, {
      required Finder grip,
      required Finder block,
      required MouseCursor arrows,
      required Matcher lineDrag,
      required Offset offTheGrips,
    }) async {
      final under = tester.getRect(grip).intersect(tester.getRect(block));
      expect(under.isEmpty, isFalse, reason: '⛔전제: the grip is on it');

      // Only the hover goes under: a press that never moves is no drag of
      // the grip's, and it must not fall to the block either.
      Object? picked() => (
        session.currentFrameIndex,
        session.frameRangeSelection.value,
      );
      Future<void> tapAt(Offset at) async {
        await mouse!.down(at);
        await tester.pump(const Duration(milliseconds: 16));
        await mouse!.up();
        await tester.pumpAndSettle();
      }

      await hoverAt(tester, const Offset(4, 4));
      final before = picked();
      await tapAt(under.center);
      expect(picked(), before, reason: 'a tap under the grip is no block\'s');
      await tapAt(offTheGrips);
      expect(picked(), isNot(before), reason: '⛔전제: one on it is');

      await hoverAt(tester, const Offset(4, 4));
      expect(find.text(warning()), findsNothing, reason: 'off the block');
      await hoverAt(tester, under.center);
      expect(find.text(warning()), findsOneWidget, reason: 'under the grip');
      expect(
        RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
        arrows,
        reason: 'the grip\'s cursor',
      );

      await mouse!.down(under.center);
      await tester.pump(const Duration(milliseconds: 16));
      await mouse!.moveBy(
        Offset(
          arrows == SystemMouseCursors.resizeColumn ? 40 : 0,
          arrows == SystemMouseCursors.resizeRow ? 40 : 0,
        ),
      );
      await tester.pump(const Duration(milliseconds: 16));
      expect(session.dragPreview.value, lineDrag, reason: 'the line\'s drag');
      await mouse!.up();
      await tester.pumpAndSettle();
    }

    testWidgets('on the conte\'s row — under the movie\'s end handle', (
      tester,
    ) async {
      final session = await pumpStoryboardHost(
        tester,
        createDefaultProject(),
        surface: wide,
      );
      final cut = session.repository.requireProject().tracks.first.cuts.first;
      final start = cut.duration - 3;
      session.transitions.updateTransitionInstructions(
        SplayTreeMap<int, InstructionEvent>.from({
          start: const InstructionEvent(instructionId: 'fo', length: 6),
        }),
      );
      session.selectCut(cut.id);
      await tester.pumpAndSettle();
      final block = find.byKey(
        ValueKey<String>(
          'storyboard-transition-paper-${rowId(session)}-$start',
        ),
      );
      final paper = tester.getRect(block);

      await underTheEndGrip(
        tester,
        session,
        grip: find.byKey(const ValueKey('storyboard-cut-end-handle')),
        block: block,
        arrows: SystemMouseCursors.resizeColumn,
        lineDrag: isA<MovieEndDragPreview>(),
        // The fade's third frame of six: inside the cut, off both its grips.
        offTheGrips: Offset(
          paper.left + paper.width / 6 * 2.5,
          paper.center.dy,
        ),
      );
    });

    for (final xsheet in [false, true]) {
      testWidgets('on the cut\'s row — under the cut end\'s grip'
          '${xsheet ? ' (X-sheet)' : ''}', (tester) async {
        final session = await theCutView(tester, xsheet: xsheet);
        final block = find.byKey(
          ValueKey<String>(
            '${surfaceOf(xsheet: xsheet)}-instruction-${rowId(session)}-'
            '${crossingOf(session)}',
          ),
        );
        final axis = xsheet ? Axis.vertical : Axis.horizontal;
        await underTheEndGrip(
          tester,
          session,
          grip: find.descendant(
            of: find.byType(TimelineTabHost),
            matching: find.byKey(const ValueKey('timeline-cut-end-handle')),
          ),
          block: block,
          arrows: xsheet
              ? SystemMouseCursors.resizeRow
              : SystemMouseCursors.resizeColumn,
          lineDrag: isA<CutTrimDragPreview>(),
          offTheGrips: onTheBlock(tester, block, TimelineTabHost, axis: axis),
        );
      });
    }
  });

  group('② the line follows the hand', () {
    /// The end grip of the crossing fade on [host]'s row.
    Finder endGrip(EditorSessionManager session, Type host) => find.descendant(
      of: find.byType(host),
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is TimelineBlockEdgeGrip &&
            widget.layer.id == session.activeTrack.transitionLayer.id &&
            widget.edge == TimelineBlockEdge.end &&
            widget.blockStartIndex == crossingOf(session),
      ),
    );

    /// Drags the crossing fade's end five frames in, then back out, the
    /// hand down throughout — what [line] finds at each, and once let go.
    Future<void> inAndOut(
      WidgetTester tester,
      EditorSessionManager session, {
      required Type host,
      required Finder line,
      Axis axis = Axis.horizontal,
    }) async {
      final grip = endGrip(session, host);
      expect(grip, findsOneWidget, reason: '⛔전제');
      expect(line, findsOneWidget, reason: '⛔전제: it crosses');
      final cell = tester
          .widget<TimelineBlockEdgeGrip>(grip)
          .geometry
          .value
          .frameCellExtent;
      final step = offsetAlong(axis, along: -cell, across: 0);
      final hand = await tester.startGesture(tester.getCenter(grip));
      for (var frame = 0; frame < 5; frame += 1) {
        await hand.moveBy(step);
        await tester.pump();
      }
      expect(line, findsNothing, reason: 'inside, the hand still down');
      expect(
        session.activeTrack.transitionLayer.instructions[crossingOf(session)]!
            .length,
        8,
        reason: '⛔전제: nothing is written until the release',
      );

      for (var frame = 0; frame < 5; frame += 1) {
        await hand.moveBy(-step);
        await tester.pump();
      }
      expect(line, findsOneWidget, reason: 'out again, the hand still down');

      for (var frame = 0; frame < 5; frame += 1) {
        await hand.moveBy(step);
        await tester.pump();
      }
      await hand.up();
      await tester.pumpAndSettle();
      expect(line, findsNothing, reason: 'and let go inside');
    }

    for (final xsheet in [false, true]) {
      testWidgets('an edge dragged on the cut\'s row'
          '${xsheet ? ' (X-sheet)' : ''}', (tester) async {
        final session = await theCutView(tester, xsheet: xsheet);
        await inAndOut(
          tester,
          session,
          host: TimelineTabHost,
          axis: xsheet ? Axis.vertical : Axis.horizontal,
          line: find.byKey(
            ValueKey<String>(
              '${surfaceOf(xsheet: xsheet)}-instruction-crossing-'
              '${rowId(session)}-${crossingOf(session)}',
            ),
          ),
        );
      });
    }

    testWidgets('an edge dragged on the conte\'s row', (tester) async {
      final session = await theConte(tester);
      await inAndOut(
        tester,
        session,
        host: StoryboardTabHost,
        line: find.byKey(
          ValueKey<String>(
            'storyboard-instruction-crossing-${rowId(session)}-'
            '${crossingOf(session)}',
          ),
        ),
      );
    });

    test('a block moved — the cut\'s row and the conte\'s read the row the '
        'move shows', () {
      final session = EditorSessionManager(
        initialProject: createDefaultProject(),
      );
      addTearDown(session.dispose);
      session.cutVerbs.createCut();
      final first = session.repository.requireProject().tracks.first.cuts.first;
      final crossing = first.duration - 4;
      session.transitions.updateTransitionInstructions(
        SplayTreeMap<int, InstructionEvent>.from({
          crossing: const InstructionEvent(instructionId: 'fo', length: 8),
        }),
      );
      session.selectCut(first.id);
      final transitions = session.transitions;
      final row = session.activeTrack.transitionLayer.id;
      String? inTheCut(int start) =>
          transitions.transitionCrossingWarningInCutAt(start);
      String? onTheConte(int start) =>
          transitions.transitionCrossingWarningAtGlobalKey(start);
      expect(inTheCut(crossing), warning(), reason: '⛔전제');
      expect(onTheConte(crossing), warning(), reason: '⛔전제');

      session.updateFrameRangeSelectionDrag(
        layerId: row,
        anchorIndex: crossing,
        headIndex: crossing + 3,
      );
      expect(session.rangeMove.beginFrameRangeMoveDrag(row), isTrue);
      session.rangeMove.updateFrameRangeMoveDrag(frameDelta: -4);
      final moved = crossing - 4;
      expect(
        (session.dragPreview.value! as BlockMoveDragPreview)
            .previewLayers[row]!
            .instructions
            .keys,
        [moved],
        reason: '⛔전제: the cut\'s row shows it moved',
      );
      expect(inTheCut(moved), isNull);
      expect(onTheConte(moved), isNull);

      session.rangeMove.updateFrameRangeMoveDrag(frameDelta: 0);
      expect(inTheCut(crossing), warning());
      expect(onTheConte(crossing), warning());
      session.rangeMove.endFrameRangeMoveDrag();
    });
  });
}
