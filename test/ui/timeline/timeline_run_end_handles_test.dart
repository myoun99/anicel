import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/timeline_coverage.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_repeat.dart';
import 'package:anicel/src/models/timeline_run_edit.dart';
import 'package:anicel/src/models/app_input_settings.dart';
import 'package:anicel/src/ui/timeline/axis_turn.dart'
    show endAlong, offsetAlong, partAcross;
import 'package:anicel/src/ui/timeline/layer_timeline_grid.dart';
import 'package:anicel/src/ui/timeline/timeline_drag_preview.dart';
import 'package:anicel/src/ui/timeline/timeline_cell_exposure_state.dart';
import 'package:anicel/src/ui/timeline/timeline_exposure_comma_drag_policy.dart';
import 'package:anicel/src/ui/timeline/timeline_grid_metrics.dart';
import 'package:anicel/src/ui/timeline/timeline_run_end_handles.dart';
import 'package:anicel/src/ui/timeline/xsheet_timeline_grid.dart';

import '../../helpers/run_edge_fixtures.dart';
import '../../helpers/the_classic_rail.dart';
import 'timeline_cell_probe.dart';
import 'timeline_row_chrome_probe.dart';
import 'package:anicel/src/ui/timeline/timeline_grid_hooks.dart';

/// UI-R9 #10: the run-edge cluster — the accent [+] add chip, the N/H/R
/// property tag + flyout, and the GHOST display.
///
/// The cluster is PAINTED (R28 #4 tier 2): its identity, geometry and hit
/// rects come off the row's chrome model, and every gesture below starts
/// from the rect the row itself hit-tests.
void main() {
  TimelineCellExposureState stateFor(Layer layer, int frameIndex) {
    if (layer.timeline[frameIndex]?.isDrawing ?? false) {
      return TimelineCellExposureState.drawingStart;
    }
    if (coveringDrawingBlockAt(layer.timeline, frameIndex) != null) {
      return TimelineCellExposureState.held;
    }
    return TimelineCellExposureState.uncovered;
  }

  Layer plainLayer() => Layer(
    id: const LayerId('layer-a'),
    name: 'A',
    frames: [
      Frame(id: const FrameId('f1'), duration: 1),
      Frame(id: const FrameId('f2'), duration: 1),
    ],
    timeline: {
      0: const TimelineExposure.drawing(FrameId('f1'), length: 2),
      6: const TimelineExposure.drawing(FrameId('f2'), length: 2),
    },
  );

  /// Block [0,2) with an END REPEAT edge filling ghosts to cut frame 6.
  Layer repeatedLayer() => rederiveRunBehaviors(
    Layer(
      id: const LayerId('layer-r'),
      name: 'R',
      frames: [Frame(id: const FrameId('rf'), duration: 1)],
      timeline: {
        0: const TimelineExposure.drawing(
          FrameId('rf'),
          length: 2,
          endEdge: repeatMark,
        ),
      },
    ),
    drawnFrameCount: 6,
  );

  /// The timeline, or with [axis] vertical the X-sheet.
  Widget harness({
    required List<Layer> layers,
    required TimelineRunEditCallbacks runEdit,
    ValueNotifier<TimelineDragPreview?>? dragPreview,
    Axis axis = Axis.horizontal,
    int frameCount = 24,
  }) {
    final cursor = ValueNotifier<int>(0);
    addTearDown(cursor.dispose);
    final hooks = TimelineGridHooks(
      activeLayer: ValueNotifier(layers.first.id),
      frameCursor: cursor,
      playbackFrameCount: frameCount,
      exposureStateForLayer: stateFor,
      onSelectLayer: (_) {},
      onSelectFrame: (_) {},
      onToggleLayerVisibility: (_) {},
      onLayerOpacityChanged: (_, _) {},
      onToggleLayerTimesheet: (_) {},
      onLayerMarkSelected: (_, _) {},
      runEdit: runEdit,
      dragPreview: dragPreview,
    );
    return MaterialApp(
      home: Scaffold(
        body: axis == Axis.horizontal
            ? LayerTimelineGrid(
                hooks: hooks,
                layers: layers,
                metrics: const TimelineGridMetrics(
                  frameCellWidth: 48,
                  layerRowHeight: 52,
                  layerControlsWidth: classicRailWidth,
                ),
              )
            : XSheetTimelineGrid(hooks: hooks, layers: layers),
      ),
    );
  }

  TimelineRunEditCallbacks recordingCallbacks({
    List<int>? addCounts,
    void Function(LayerId, int, bool)? onAddBegin,
    List<(LayerId, int, TimelineRunEdgeSide, TimelineRunEdgeMode?)>?
    modeSelections,
  }) {
    return TimelineRunEditCallbacks(
      onAddBegin: (layerId, blockStartIndex, {required atEnd}) {
        onAddBegin?.call(layerId, blockStartIndex, atEnd);
        return true;
      },
      onAddUpdate: (count) => addCounts?.add(count),
      onAddEnd: () {},
      onAddCancel: () {},
      onEdgeModeSelected:
          (layerId, blockStartIndex, side, mode, {scopeToSelection = false}) =>
              modeSelections?.add((layerId, blockStartIndex, side, mode)),
    );
  }

  testWidgets('[+] mounts at a free run end and before a run with space; '
      'dragging [+] reports frame counts', (tester) async {
    final addCounts = <int>[];
    final begins = <(LayerId, int, bool)>[];
    await tester.pumpWidget(
      harness(
        layers: [plainLayer()],
        runEdit: recordingCallbacks(
          addCounts: addCounts,
          onAddBegin: (layerId, start, atEnd) =>
              begins.add((layerId, start, atEnd)),
        ),
      ),
    );

    // Target ids carry the COMMITTED run's start — never the DISPLAY index
    // a preview moves (UI-R9 A1) — and, since F-134, no longer the anchor
    // frameId either: linked runs share one.
    final ids = timelineRowChromeIds(tester, 'layer-a');
    expect(ids, contains('run-add-end-layer-a-0'));
    // The second run (frame 6) has free space before it too.
    expect(ids, contains('run-add-start-layer-a-6'));

    await tester.dragFrom(
      timelineRowChromeCenter(tester, 'layer-a', 'run-add-end-layer-a-0'),
      const Offset(96, 0),
      kind: PointerDeviceKind.mouse,
    );
    expect(begins.single, (const LayerId('layer-a'), 0, true));
    expect(addCounts, isNotEmpty);
    expect(addCounts.last, 2);
  });

  // F-15: a [+] held past the view's edge pans it like the ruler, and the
  // cels it pans over count — along the timeline's x, down the sheet's y.
  testWidgets('a [+] drag held in the frame axis\'s trailing band pans the '
      'view, and the count keeps growing — on the timeline and on the '
      'X-sheet', (tester) async {
    for (final axis in Axis.values) {
      final horizontal = axis == Axis.horizontal;
      final addCounts = <int>[];
      await tester.pumpWidget(
        harness(
          axis: axis,
          frameCount: 120,
          layers: [plainLayer()],
          runEdit: recordingCallbacks(addCounts: addCounts),
        ),
      );
      final frameViewport = find.byKey(
        ValueKey<String>(
          horizontal
              ? 'timeline-frame-scroll-viewport'
              : 'xsheet-frame-vertical-viewport',
        ),
      );
      double frameOffset() => tester
          .state<ScrollableState>(
            find
                .descendant(
                  of: frameViewport,
                  matching: find.byType(Scrollable),
                )
                .first,
          )
          .position
          .pixels;
      final viewportRect = tester.getRect(frameViewport);

      final start = timelineRowChromeCenter(
        tester,
        'layer-a',
        'run-add-end-layer-a-0',
        prefix: horizontal ? 'timeline' : 'xsheet',
      );
      final gesture = await tester.startGesture(
        start,
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveTo(
        offsetAlong(
          axis,
          along: endAlong(axis, viewportRect) - 6,
          across: partAcross(axis, start),
        ),
      );
      await tester.pump();
      final offsetAtEdge = frameOffset();
      final countAtEdge = addCounts.last;
      expect(offsetAtEdge, greaterThan(0), reason: '$axis: the reach pans');

      for (var step = 0; step < 8; step += 1) {
        final nudge = step.isEven ? 1.0 : -1.0;
        await gesture.moveBy(offsetAlong(axis, along: nudge, across: 0));
        await tester.pump();
      }
      expect(frameOffset(), greaterThan(offsetAtEdge), reason: '$axis');
      expect(
        addCounts.last,
        greaterThan(countAtEdge),
        reason: '$axis: the cels the view pans over are added too',
      );

      await gesture.up();
      await tester.pump();
    }
  });

  testWidgets('start-side [+] keeps accumulating across preview steps '
      '(UI-R9 A1 regression: the prepend preview shifts the run start, and '
      'an index-keyed/preview-mounted handle remounted mid-gesture, '
      'committing one frame)', (tester) async {
    final layer = plainLayer();
    final dragPreview = ValueNotifier<TimelineDragPreview?>(null);
    addTearDown(dragPreview.dispose);
    final addCounts = <int>[];
    var ends = 0;
    final callbacks = TimelineRunEditCallbacks(
      onAddBegin: (_, _, {required atEnd}) => true,
      onAddUpdate: (count) {
        addCounts.add(count);
        // The session's feedback loop: every step republishes a preview
        // layer whose run start has shifted LEFT by the count.
        final previewed = count == 0
            ? null
            : layerWithNewFramesAtRunEdge(
                layer,
                blockStartIndex: 6,
                atEnd: false,
                count: count,
                frameIdAt: (ordinal) => FrameId('new-$ordinal'),
              );
        dragPreview.value = previewed == null
            ? null
            : ExposureEdgeDragPreview(previewLayer: previewed.layer);
      },
      onAddEnd: () {
        ends += 1;
        dragPreview.value = null;
      },
      onAddCancel: () => dragPreview.value = null,
      onEdgeModeSelected: (_, _, _, _, {scopeToSelection = false}) {},
    );
    await tester.pumpWidget(
      harness(layers: [layer], runEdit: callbacks, dragPreview: dragPreview),
    );

    final gesture = await tester.startGesture(
      timelineRowChromeCenter(tester, 'layer-a', 'run-add-start-layer-a-6'),
      kind: PointerDeviceKind.mouse,
    );
    for (var step = 0; step < 3; step += 1) {
      await gesture.moveBy(const Offset(-48, 0));
      await tester.pump();
    }
    await gesture.up();
    await tester.pumpAndSettle();

    expect(addCounts.last, 3);
    expect(ends, 1);
  });

  testWidgets('the edge tag is ALWAYS visible (UI-R10 #1) and opens the '
      'N/H/R flyout on the lift; picking Hold reports the selection', (
    tester,
  ) async {
    final modeSelections =
        <(LayerId, int, TimelineRunEdgeSide, TimelineRunEdgeMode?)>[];
    await tester.pumpWidget(
      harness(
        layers: [plainLayer()],
        runEdit: recordingCallbacks(modeSelections: modeSelections),
      ),
    );

    const tagId = 'run-edge-tag-layer-a-0-end';
    final ids = timelineRowChromeIds(tester, 'layer-a');
    expect(
      ids,
      contains(tagId),
      reason: 'the tag shows without hover, N state included',
    );
    // Start tags mirror on the second run.
    expect(ids, contains('run-edge-tag-layer-a-6-start'));

    // The flyout opens as the hand lets go on the tag (유저 2026-08-30).
    final gesture = await tester.startGesture(
      timelineRowChromeCenter(tester, 'layer-a', tagId),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('run-edge-mode-none')),
      findsNothing,
      reason: 'the press alone opens nothing',
    );
    await gesture.up();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('run-edge-mode-hold')));
    await tester.pumpAndSettle();

    expect(modeSelections.single, (
      const LayerId('layer-a'),
      0,
      TimelineRunEdgeSide.end,
      TimelineRunEdgeMode.hold,
    ));
  });

  testWidgets('the flyout lists "Repeat selection" only when the live '
      'selection can scope the edge, and picking it reports the scope '
      '(UI-R19 #2)', (tester) async {
    final scoped = <bool>[];
    var canScope = false;
    final callbacks = TimelineRunEditCallbacks(
      onAddBegin: (_, _, {required atEnd}) => true,
      onAddUpdate: (_) {},
      onAddEnd: () {},
      onAddCancel: () {},
      onEdgeModeSelected:
          (layerId, blockStartIndex, side, mode, {scopeToSelection = false}) =>
              scoped.add(scopeToSelection),
      canScopeToSelection: (_, _, _) => canScope,
    );
    await tester.pumpWidget(
      harness(layers: [plainLayer()], runEdit: callbacks),
    );

    const tagId = 'run-edge-tag-layer-a-0-end';
    const selectionEntry = ValueKey<String>('run-edge-mode-repeat-selection');

    // No scopable selection: the entry stays out.
    var gesture = await tester.startGesture(
      timelineRowChromeCenter(tester, 'layer-a', tagId),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.byKey(selectionEntry), findsNothing);
    await tester.tap(find.byKey(const ValueKey<String>('run-edge-mode-none')));
    await tester.pumpAndSettle();

    // A scopable selection: the entry shows; picking it scopes.
    canScope = true;
    gesture = await tester.startGesture(
      timelineRowChromeCenter(tester, 'layer-a', tagId),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.byKey(selectionEntry), findsOneWidget);
    await tester.tap(find.byKey(selectionEntry));
    await tester.pumpAndSettle();

    expect(scoped, [false, true]);
  });

  testWidgets('a repeat edge keeps its cluster ON the authored run edge '
      '(UI-R10 #3), ghosts notwithstanding', (tester) async {
    final modeSelections =
        <(LayerId, int, TimelineRunEdgeSide, TimelineRunEdgeMode?)>[];
    await tester.pumpWidget(
      harness(
        layers: [repeatedLayer()],
        runEdit: recordingCallbacks(modeSelections: modeSelections),
      ),
    );

    const tagId = 'run-edge-tag-layer-r-0-end';
    final ids = timelineRowChromeIds(tester, 'layer-r');
    expect(ids, contains(tagId));

    // The [+] chip stays too: ghost coverage never blocks authored adds.
    expect(ids, contains('run-add-end-layer-r-0'));
    // Both sit at the run end (frame 2), NOT after the ghost tail (6).
    final edgeLeft = timelineCellGlobalRect(tester, 'layer-r', 2).left;
    expect(
      (timelineRowChromeGlobalRect(
                tester,
                'layer-r',
                'run-add-end-layer-r-0',
              ).left -
              edgeLeft)
          .abs(),
      lessThan(4),
      reason: 'cluster hugs the authored edge at frame 2',
    );

    await tester.tapAt(timelineRowChromeCenter(tester, 'layer-r', tagId));
    await tester.pumpAndSettle();
    // Selecting None clears the edge.
    await tester.tap(find.byKey(const ValueKey<String>('run-edge-mode-none')));
    await tester.pumpAndSettle();

    expect(modeSelections.single, (
      const LayerId('layer-r'),
      0,
      TimelineRunEdgeSide.end,
      null,
    ));
  });

  testWidgets('F-134: a run opening on the SAME drawing as an earlier run '
      'wears its own [+] and property tags, at its own edges', (tester) async {
    // 「프레임 복사/붙혀넣기하면 붙여넣어진 프레임의 +버튼이나 성질버튼이
    // 없음」: the chrome found a run's display position by its first block's
    // drawing and settled on the LOWEST block showing it, so a linked
    // paste's run drew its cluster over the original's and had none.
    final linked = Layer(
      id: const LayerId('layer-l'),
      name: 'L',
      frames: [Frame(id: const FrameId('lf'), duration: 1)],
      timeline: {
        0: const TimelineExposure.drawing(FrameId('lf'), length: 1),
        5: const TimelineExposure.drawing(FrameId('lf'), length: 1),
      },
    );
    await tester.pumpWidget(
      harness(layers: [linked], runEdit: recordingCallbacks()),
    );

    expect(
      timelineRowChromeIds(tester, 'layer-l'),
      containsAll(<String>[
        'run-add-end-layer-l-0',
        'run-edge-tag-layer-l-0-end',
        'run-add-end-layer-l-5',
        'run-edge-tag-layer-l-5-end',
        'run-add-start-layer-l-5',
        'run-edge-tag-layer-l-5-start',
      ]),
    );
    final copyEnd = timelineCellGlobalRect(tester, 'layer-l', 6).left;
    expect(
      (timelineRowChromeGlobalRect(
                tester,
                'layer-l',
                'run-add-end-layer-l-5',
              ).left -
              copyEnd)
          .abs(),
      lessThan(4),
      reason: 'the copy\'s end cluster hugs ITS run end, frame 6',
    );
  });

  testWidgets('ghosts wear NO PAPER (UI-R10 #11): repeat ghosts print cel '
      'names on plain cells, every cell of a hold ghost reads ㅡ', (
    tester,
  ) async {
    final holdLayer = rederiveRunBehaviors(
      Layer(
        id: const LayerId('layer-h'),
        name: 'H',
        frames: [
          Frame(id: const FrameId('hf'), duration: 1),
        ],
        timeline: {
          0: const TimelineExposure.drawing(
            FrameId('hf'),
            length: 2,
            endEdge: holdMark,
          ),
        },
      ),
      drawnFrameCount: 6,
    );
    await tester.pumpWidget(
      harness(
        layers: [repeatedLayer(), holdLayer],
        runEdit: recordingCallbacks(),
      ),
    );

    // Repeat ghosts: name glyph at ghost block starts, nothing between,
    // and NO block chrome (no radius — the cell paints as empty paper).
    // UI-R14 #3 rolled the timeline back to plain ghost frames — the
    // SHEET alone carries the repeat-word convention.
    expect(timelineCellModel(tester, 'layer-r', 2).mark, unnamedDrawingMark);
    expect(timelineCellModel(tester, 'layer-r', 3).glyph, '');
    expect(timelineCellModel(tester, 'layer-r', 3).mark, isNull);
    expect(timelineCellModel(tester, 'layer-r', 4).mark, unnamedDrawingMark);
    expect(
      timelineCellDecoration(tester, 'layer-r', 2).borderRadius,
      isNull,
      reason: 'ghost cells carry no block visual',
    );

    // Hold ghosts: ㅡ through the whole span — the value a hold's cell
    // reads by; what is drawn there is the hold's one line
    // (`a_hold_is_one_line_test`).
    for (var frame = 2; frame < 6; frame += 1) {
      expect(
        timelineCellModel(tester, 'layer-h', frame).glyph,
        'ㅡ',
        reason: 'frame $frame',
      );
      expect(timelineCellModel(tester, 'layer-h', frame).ghost, isTrue);
    }
    expect(timelineCellDecoration(tester, 'layer-h', 2).borderRadius, isNull);
  });

  testWidgets('a selection-scoped repeat pattern draws its span outline '
      '(UI-R10 #5)', (tester) async {
    final patterned = rederiveRunBehaviors(
      Layer(
        id: const LayerId('layer-p'),
        name: 'P',
        frames: [
          Frame(id: const FrameId('p1'), duration: 1),
          Frame(id: const FrameId('p2'), duration: 1),
        ],
        timeline: {
          0: const TimelineExposure.drawing(FrameId('p1'), length: 1),
          1: const TimelineExposure.drawing(
            FrameId('p2'),
            length: 1,
            endEdge: repeatBoundMark,
          ),
        },
      ),
      drawnFrameCount: 6,
    );
    await tester.pumpWidget(
      harness(layers: [patterned], runEdit: recordingCallbacks()),
    );

    final spans = timelineRowChromePatternSpans(tester, 'layer-p');
    expect(spans, hasLength(1));
    // The span wraps the pattern block [1,2) only (48px harness cells).
    expect(spans.single.width, 48);
    expect(spans.single.left, 48);
  });

  testWidgets('ghost cells dim and ghost blocks carry no edge grips', (
    tester,
  ) async {
    final cursor = ValueNotifier<int>(0);
    addTearDown(cursor.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LayerTimelineGrid(
            hooks: TimelineGridHooks(
              activeLayer: ValueNotifier(const LayerId('layer-r')),
              frameCursor: cursor,
              playbackFrameCount: 24,
              exposureStateForLayer: stateFor,
              onSelectLayer: (_) {},
              onSelectFrame: (_) {},
              onToggleLayerVisibility: (_) {},
              onLayerOpacityChanged: (_, _) {},
              onToggleLayerTimesheet: (_) {},
              onLayerMarkSelected: (_, _) {},
              commaDrag: TimelineCommaDragCallbacks(
                onBegin: (_, _, _) => true,
                onUpdate: (_) {},
                onEnd: () {},
                onCancel: () {},
              ),
            ),
            layers: [repeatedLayer()],
          ),
        ),
      ),
    );

    bool ghostAt(int index) =>
        timelineCellModel(tester, 'layer-r', index).ghost;
    expect(ghostAt(0), isFalse);
    expect(ghostAt(1), isFalse);
    expect(ghostAt(2), isTrue);
    expect(ghostAt(3), isTrue);
    expect(ghostAt(4), isTrue);
    expect(ghostAt(6), isFalse, reason: 'the tail stops at cut frame 6');

    // Grips: only the SOURCE block's two — the ghost blocks carry none.
    expect(timelineRowChromeIds(tester, 'layer-r'), [
      'block-edge-grip-start-layer-r-0',
      'block-edge-grip-end-layer-r-0',
    ]);
  });

  testWidgets('PEN-12 #6: with touch-timeline-scroll ON, a clean finger '
      'TAP on [+] still adds one cel', (tester) async {
    AppInput.settings.value = const AppInputSettings();
    addTearDown(() {
      AppInput.settings.value = AppInputSettings.testCorpusBaseline;
    });
    final addCounts = <int>[];
    final begins = <(LayerId, int, bool)>[];
    await tester.pumpWidget(
      harness(
        layers: [plainLayer()],
        runEdit: recordingCallbacks(
          addCounts: addCounts,
          onAddBegin: (layerId, start, atEnd) =>
              begins.add((layerId, start, atEnd)),
        ),
      ),
    );

    await tester.tapAt(
      timelineRowChromeCenter(tester, 'layer-a', 'run-add-end-layer-a-0'),
    );
    await tester.pumpAndSettle();
    expect(begins.single, (const LayerId('layer-a'), 0, true));
    expect(addCounts.last, 1, reason: 'a tap adds exactly one cel');
  });

  testWidgets('a REFUSED onAddBegin ends both flows before any count: '
      'neither a tap nor a drag on [+] reports an add', (tester) async {
    final addCounts = <int>[];
    var begins = 0;
    await tester.pumpWidget(
      harness(
        layers: [plainLayer()],
        runEdit: TimelineRunEditCallbacks(
          onAddBegin: (_, _, {required atEnd}) {
            begins += 1;
            return false;
          },
          onAddUpdate: addCounts.add,
          onAddEnd: () => fail('a refused add must not end'),
          onAddCancel: () {},
          onEdgeModeSelected: (_, _, _, _, {scopeToSelection = false}) {},
        ),
      ),
    );
    final center = timelineRowChromeCenter(
      tester,
      'layer-a',
      'run-add-end-layer-a-0',
    );
    await tester.tapAt(center);
    await tester.pumpAndSettle();
    await tester.dragFrom(
      center,
      const Offset(96, 0),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(begins, 2, reason: 'each flow asked once');
    expect(addCounts, isEmpty);
  });

  testWidgets('a press on the run property tag taken by the system opens '
      'nothing, nor does another pointer that lifts there, nor the lift on '
      'another run\'s tag', (tester) async {
    await tester.pumpWidget(
      harness(layers: [plainLayer()], runEdit: recordingCallbacks()),
    );
    const tagId = 'run-edge-tag-layer-a-0-end';
    final menu = find.byKey(const ValueKey<String>('run-edge-mode-none'));
    final tag = timelineRowChromeCenter(tester, 'layer-a', tagId);

    final taken = await tester.startGesture(tag, pointer: 7);
    await taken.cancel();
    await tester.pumpAndSettle();
    expect(menu, findsNothing);

    final dragged = await tester.startGesture(tag, pointer: 10);
    await dragged.moveTo(
      timelineRowChromeCenter(tester, 'layer-a', 'run-edge-tag-layer-a-6-start'),
    );
    await dragged.up();
    await tester.pumpAndSettle();
    expect(menu, findsNothing);

    // The one that pressed it is still down.
    final pressed = await tester.startGesture(tag, pointer: 8);
    final other = await tester.startGesture(
      timelineRowChromeCenter(tester, 'layer-a', 'run-add-end-layer-a-0'),
      pointer: 9,
    );
    await other.moveTo(tag);
    await other.up();
    await tester.pump();
    expect(menu, findsNothing);
    await pressed.up();
    await tester.pumpAndSettle();
    expect(menu, findsOneWidget);
  });

  testWidgets('PEN-12 #3: a drag STARTING on the run property tag never '
      'scrolls the timeline, and opens nothing where it is let go of '
      'elsewhere', (tester) async {
    AppInput.settings.value = const AppInputSettings();
    addTearDown(() {
      AppInput.settings.value = AppInputSettings.testCorpusBaseline;
    });
    await tester.pumpWidget(
      harness(layers: [plainLayer()], runEdit: recordingCallbacks()),
    );

    List<double> scrollOffsets() => tester
        .stateList<ScrollableState>(
          find.byType(Scrollable, skipOffstage: false),
        )
        .map((state) => state.position.pixels)
        .toList();
    final before = scrollOffsets();

    const tagId = 'run-edge-tag-layer-a-0-end';
    expect(timelineRowChromeIds(tester, 'layer-a'), contains(tagId));
    final gesture = await tester.startGesture(
      timelineRowChromeCenter(tester, 'layer-a', tagId),
      kind: PointerDeviceKind.touch,
    );
    for (var step = 0; step < 5; step += 1) {
      await gesture.moveBy(const Offset(24, 0));
      await tester.pump();
    }
    await gesture.up();
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey<String>('run-edge-mode-none')),
      findsNothing,
    );
    expect(
      scrollOffsets(),
      before,
      reason: 'the tag press owns the drag — the scroll must stay put',
    );
  });
}
