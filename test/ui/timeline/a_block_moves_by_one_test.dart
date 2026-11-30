import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/key_mark.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/timeline_coverage.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_frame_range.dart';
import 'package:anicel/src/ui/timeline/layer_timeline_grid.dart';
import 'package:anicel/src/ui/timeline/property_lane_model.dart';
import 'package:anicel/src/ui/timeline/timeline_cell_exposure_state.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_range_gesture.dart';
import 'package:anicel/src/ui/timeline/timeline_grid_hooks.dart';
import 'package:anicel/src/ui/timeline/timeline_grid_metrics.dart';
import 'package:anicel/src/ui/timeline/timeline_run_end_handles.dart';
import 'package:anicel/src/ui/widgets/instant_tap_region.dart';

import 'timeline_row_chrome_probe.dart';
import '../../helpers/named_finders.dart';

/// 🗣️F-238 (유저 2026-09-29): 「블록선택하고 이동, 1코마만 움직일려해도
/// 안되고 2콤마 움직이는만큼 커서 움직여야 2콤마 움직이고, 다시 반대로
/// 1콤마 움직이게 해야하는 번거로움 존재. 1콤마만 바로바로 움직이는게
/// 불가능함.」
///
/// A pen's range drag waited out the 18px hit slop and then spent all of it
/// at once: on cells narrower than 12px its first step was already two. The
/// drag now starts at its FIRST STEP when that comes sooner — a move when
/// the block would leave its seat, a select when the pointer leaves the cell
/// it pressed.
void main() {
  const cell = 8.0;

  Layer blockLayer() => Layer(
    id: const LayerId('layer-a'),
    name: 'layer-a',
    frames: [Frame(id: const FrameId('a-f1'), duration: 1, strokes: const [])],
    timeline: {
      0: const TimelineExposure.drawing(FrameId('a-f1'), length: 4),
    },
  );

  TimelineCellExposureState stateFor(Layer layer, int frameIndex) {
    if (layer.timeline[frameIndex]?.isDrawing ?? false) {
      return TimelineCellExposureState.drawingStart;
    }
    if (coveringDrawingBlockAt(layer.timeline, frameIndex) != null) {
      return TimelineCellExposureState.held;
    }
    return TimelineCellExposureState.uncovered;
  }

  TimelineGridHooks gridHooks({
    TimelineFrameRangeHooks? rangeHooks,
    TimelineLaneRangeHooks? laneRange,
    VoidCallback? onSettledPress,
  }) {
    final cursor = ValueNotifier<int>(0);
    addTearDown(cursor.dispose);
    return TimelineGridHooks(
      activeLayer: ValueNotifier(const LayerId('layer-a')),
      frameCursor: cursor,
      playbackFrameCount: 48,
      exposureStateForLayer: stateFor,
      onSelectLayer: (_) {},
      onSelectFrame: (_) {},
      onSettledPress: onSettledPress,
      onToggleLayerVisibility: (_) {},
      onLayerOpacityChanged: (_, _) {},
      onToggleLayerTimesheet: (_) {},
      onLayerMarkSelected: (_, _) {},
      rangeHooks: rangeHooks,
      expandedLaneLayerIds: {if (laneRange != null) const LayerId('layer-a')},
      lanesForLayer: (_) => [
        const PropertyLaneRow(
          laneId: 'position',
          label: 'Position',
          keyMarks: {1: KeyMark.linear},
        ),
      ],
      laneRange: laneRange,
    );
  }

  Future<void> mount(
    WidgetTester tester,
    TimelineGridHooks hooks, {
    double rowHeight = 52,
    double cellWidth = cell,
  }) => tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: LayerTimelineGrid(
          hooks: hooks,
          layers: [blockLayer()],
          metrics: TimelineGridMetrics(
            frameCellWidth: cellWidth,
            layerRowHeight: rowHeight,
          ),
        ),
      ),
    ),
  );

  /// Cells 0..3 selected (the block); returns what the grid told the host
  /// and the middle of cell 1.
  Future<(Heard, Offset)> mountSelected(
    WidgetTester tester, {
    bool moveBegins = true,
    bool rowHolds = false,
    double rowHeight = 52,
    double cellWidth = cell,
  }) async {
    final heard = Heard();
    final selection = ValueNotifier<TimelineFrameRangeSelection?>(
      const TimelineFrameRangeSelection(
        layerId: LayerId('layer-a'),
        startIndex: 0,
        endIndexExclusive: 4,
      ),
    );
    addTearDown(selection.dispose);
    await mount(
      tester,
      gridHooks(
        // The CELLS' own settled press — the session clears every selection
        // on it (T10), beside the range's own clear below.
        onSettledPress: () => heard.settled += 1,
        rangeHooks: TimelineFrameRangeHooks(
          selection: selection,
          onSelectUpdate:
              (
                layerId,
                anchorIndex,
                headIndex, {
                headLayerId,
                spanRows = const [],
              }) => heard.selects.add((anchorIndex, headIndex)),
          onClear: () => heard.clears += 1,
          move: TimelineRangeMoveCallbacks(
            holds: (_) => rowHolds,
            onBegin: (_, _) {
              heard.begins.add(heard.steps.length);
              return moveBegins;
            },
            onUpdate: ({required frameDelta, targetLayerId}) =>
                heard.steps.add(frameDelta),
            onEnd: () => heard.ends += 1,
            onCancel: () {},
          ),
        ),
      ),
      rowHeight: rowHeight,
      cellWidth: cellWidth,
    );
    final layer = find.named('timeline-range-gesture-layer-a');
    // The middle of cell 1, halfway down the row.
    return (
      heard,
      tester.getTopLeft(layer) + Offset(cellWidth * 1.5, rowHeight / 2),
    );
  }

  /// A hand that travels [pixels] one pixel at a time — the slow, careful
  /// motion a one-frame nudge is.
  Future<void> creep(
    WidgetTester tester,
    TestGesture gesture,
    int pixels,
  ) async {
    for (var moved = 0; moved < pixels.abs(); moved += 1) {
      await gesture.moveBy(Offset(pixels.sign.toDouble(), 0));
      await tester.pump();
    }
  }

  group('cells', () {
    for (final kind in [PointerDeviceKind.stylus, PointerDeviceKind.mouse]) {
      testWidgets('🚨F-238: a ${kind.name} that travels ONE cell moves the '
          'selection one frame — the first step is 1, never 2', (
        tester,
      ) async {
        final (heard, middle) = await mountSelected(tester);

        // Two pixels into cell 1: half a cell on, the block has stepped
        // while the pointer is still on the cell it pressed.
        final gesture = await tester.startGesture(
          middle - const Offset(2, 0),
          kind: kind,
        );
        await creep(tester, gesture, 4);
        expect(heard.steps, [1], reason: 'the block steps at half a cell');

        await creep(tester, gesture, 4);
        expect(
          heard.steps,
          [1],
          reason: '↩️the pen reported nothing until 18px, then 2 at once',
        );
        await gesture.up();
        await tester.pump();
        expect(heard.ends, 1, reason: 'one move, committed on the release');
        expect(heard.clears, 0, reason: 'a move is not a tap');
        // 🚨Measured 2026-10-07: the eight pixels this move travelled are
        // inside the twelve a release may travel and still be a tap, so the
        // cells' settled press fired and the session dropped the selection
        // it had just moved. 「Did it travel」 is not the question any more:
        // 「did the drag change anything」 is.
        expect(
          heard.settled,
          0,
          reason: 'a move is not a tap for the cells under it either',
        );
      });
    }

    testWidgets('a MOUSE that wobbles short of a step still settles on the '
        'cells — its pan starts at one pixel, and that alone is no drag', (
      tester,
    ) async {
      final (heard, inside) = await mountSelected(tester);

      final gesture = await tester.startGesture(
        inside,
        kind: PointerDeviceKind.mouse,
      );
      await creep(tester, gesture, 2);
      await gesture.up();
      await tester.pump();

      expect(heard.steps, isEmpty, reason: 'nothing left its seat');
      expect(
        heard.settled,
        1,
        reason: 'the cells are told of a STEP, not of a pan that started — '
            'what they were told before this',
      );
    });

    testWidgets('F-238: a pen trembling short of the first step is still a '
        'TAP — no move begins, and the selection clears (T10)', (
      tester,
    ) async {
      final (heard, inside) = await mountSelected(tester);

      final gesture = await tester.startGesture(
        inside,
        kind: PointerDeviceKind.stylus,
      );
      // Less than half a cell: the block would not leave its seat.
      await creep(tester, gesture, 3);
      await creep(tester, gesture, -2);
      await gesture.up();
      await tester.pump();

      expect(heard.begins, isEmpty, reason: 'nothing was carried');
      expect(heard.steps, isEmpty);
      expect(heard.clears, 1, reason: 'T10 「클릭하고 떼면 뭐든 비우게」');
      expect(heard.settled, 1, reason: 'and the cells\' press settled');
    });

    testWidgets('F-238: a move the host refuses becomes a SELECT from the '
        'press, at the same first step', (tester) async {
      final (heard, inside) = await mountSelected(tester, moveBegins: false);

      final gesture = await tester.startGesture(
        inside,
        kind: PointerDeviceKind.stylus,
      );
      await creep(tester, gesture, cell.toInt());
      await gesture.up();
      await tester.pump();

      expect(heard.begins, [0], reason: 'asked once');
      expect(heard.steps, isEmpty);
      expect(heard.selects.last, (1, 2), reason: 'anchored where it pressed');
    });

    // 🗣️F-263-Q1 (유저 2026-10-07): 「옮길 수 없는 행을 누르면 아무 일도 안
    // 일어난다」 — 「이동도 새 선택도 만들지 않습니다. 선택은 그대로 남고」.
    // At the same first step a move would take, and as short as that step:
    // one cell here is eight pixels, inside the twelve a tap may travel.
    testWidgets('F-263-Q1: on a row that is no grip the same drag is '
        'nobody\'s — no move is asked for, nothing is swept, and its '
        'release is no tap', (tester) async {
      final (heard, inside) = await mountSelected(tester, rowHolds: true);

      final gesture = await tester.startGesture(
        inside,
        kind: PointerDeviceKind.stylus,
      );
      await creep(tester, gesture, cell.toInt());
      await gesture.up();
      await tester.pump();

      expect(heard.begins, isEmpty, reason: 'the move is not asked');
      expect(heard.steps, isEmpty);
      expect(heard.ends, 0);
      expect(heard.selects, isEmpty, reason: 'no new selection');
      expect(heard.clears, 0, reason: 'the selection is not let go');
      expect(
        heard.settled,
        0,
        reason: 'nor by the cells under it: a drag is no tap',
      );
    });

    testWidgets('F-263-Q1: …and a press there that never becomes a drag is '
        'the tap it always was', (tester) async {
      final (heard, inside) = await mountSelected(tester, rowHolds: true);

      await tester.tapAt(inside, kind: PointerDeviceKind.mouse);
      await tester.pump();

      expect(heard.clears, 1, reason: 'a tap lets the selection go');
      expect(heard.settled, 1);
    });

    testWidgets('🚨F-238: a pen SELECT starts where it leaves the pressed '
        'cell — two cells, not three, and not before', (tester) async {
      final (heard, inside) = await mountSelected(tester);

      // Two pixels into cell 6, outside the selection.
      final gesture = await tester.startGesture(
        inside + const Offset(cell * 5 - 2, 0),
        kind: PointerDeviceKind.stylus,
      );
      await creep(tester, gesture, 5);
      expect(heard.selects, isEmpty, reason: 'still on the pressed cell');

      await creep(tester, gesture, 3);
      await gesture.up();
      await tester.pump();
      expect(
        heard.selects.toSet(),
        {(6, 7)},
        reason: '↩️nothing until 18px, and then the head was already 8 — '
            'and the band is shown from the step that left the cell, '
            'eight pixels being no farther than a tap (F-316, F-468)',
      );
      expect(
        heard.settled,
        0,
        reason: '🚨a select that left its cell is no tap: eight pixels of '
            'travel read as one, and the tap dropped what it had selected',
      );
    });

    for (final kind in [PointerDeviceKind.stylus, PointerDeviceKind.mouse]) {
      testWidgets('🚨F-316: a ${kind.name} trembling on the cell it pressed '
          'shows no band — its pan won, and its release is the tap it was', (
        tester,
      ) async {
        final (heard, inside) = await mountSelected(tester);

        // The middle of cell 6, outside the selection.
        final gesture = await tester.startGesture(
          inside + const Offset(cell * 5, 0),
          kind: kind,
        );
        // Three pixels each way, seven times: 21px of path, past a pen's
        // 18px slop, never off the cell nor 12px from the press.
        for (var shake = 0; shake < 7; shake += 1) {
          await creep(tester, gesture, shake.isEven ? 3 : -3);
        }
        expect(
          heard.selects,
          isEmpty,
          reason: '🗣️「선택범위 작동했는데 취소되는게 더 짜증남. '
              '작동하면 작동하도록」 — nothing is shown to be taken back',
        );
        await gesture.up();
        await tester.pump();

        expect(heard.selects, isEmpty);
        expect(
          heard.settled,
          1,
          reason: 'a click that wobbles is still a click (H24)',
        );
      });

      testWidgets('🗣️F-468: a ${kind.name} that travels farther than a tap '
          'on the cell it pressed selects that one koma, and its release '
          'keeps it', (tester) async {
        const wide = 48.0;
        final (heard, inside) = await mountSelected(tester, cellWidth: wide);

        // Two pixels into cell 4, outside the selection and short of the
        // edge the auto-pan scrolls at.
        final gesture = await tester.startGesture(
          inside + const Offset(wide * 2.5 + 2, 0),
          kind: kind,
        );
        await creep(tester, gesture, InstantTapRegion.travelSlop.toInt());
        expect(heard.selects, isEmpty, reason: 'no farther than a tap yet');
        await creep(tester, gesture, 8);
        expect(
          heard.selects.toSet(),
          {(4, 4)},
          reason: '「1코마만 선택 가능하게」 — the pressed koma, never left',
        );
        await gesture.up();
        await tester.pump();

        expect(heard.selects.toSet(), {(4, 4)});
        expect(heard.settled, 0, reason: 'a sweep is no tap: it stays');
      });
    }

    testWidgets('🗣️F-468: what the edge auto-pan scrolls under the hand is '
        'no travel of it — a hand short of a tap still shows nothing', (
      tester,
    ) async {
      const wide = 48.0;
      final (heard, inside) = await mountSelected(tester, cellWidth: wide);

      // Two pixels into cell 6, where the auto-pan scrolls.
      final gesture = await tester.startGesture(
        inside + const Offset(wide * 4.5 + 2, 0),
        kind: PointerDeviceKind.mouse,
      );
      await creep(tester, gesture, 7);
      expect(
        heard.selects,
        isEmpty,
        reason: 'seven pixels of hand, more of scrolled sheet',
      );
      await gesture.up();
      await tester.pump();
    });

    for (final (way, dy) in [('up', -1.0), ('down', 1.0)]) {
      testWidgets('🚨a select that leaves a LOW row ($way) inside a tap\'s '
          'slop is no tap either', (tester) async {
        // Sixteen pixels of row: nine leave it from its middle.
        final (heard, inside) = await mountSelected(tester, rowHeight: 16);

        final gesture = await tester.startGesture(
          inside + const Offset(cell * 5, 0),
          kind: PointerDeviceKind.mouse,
        );
        for (var moved = 0; moved < 9; moved += 1) {
          await gesture.moveBy(Offset(0, dy));
          await tester.pump();
        }
        expect(heard.selects, isNotEmpty, reason: '⛔전제: a select began');
        await gesture.up();
        await tester.pump();

        expect(heard.settled, 0);
      });
    }

    testWidgets('🚨a move that hops a ROW inside a tap\'s slop is no tap', (
      tester,
    ) async {
      // Twelve pixels of row: a hop is three quarters of one, nine.
      final (heard, inside) = await mountSelected(tester, rowHeight: 12);

      final gesture = await tester.startGesture(
        inside,
        kind: PointerDeviceKind.mouse,
      );
      for (var moved = 0; moved < 10; moved += 1) {
        await gesture.moveBy(const Offset(0, 1));
        await tester.pump();
      }
      expect(heard.begins, isNotEmpty, reason: '⛔전제: a move began');
      await gesture.up();
      await tester.pump();

      expect(heard.settled, 0);
    });

    testWidgets('the press AFTER a drag is its own: a click that follows a '
        'move settles', (tester) async {
      final (heard, middle) = await mountSelected(tester);
      final moved = await tester.startGesture(
        middle - const Offset(2, 0),
        kind: PointerDeviceKind.mouse,
      );
      await creep(tester, moved, 8);
      await moved.up();
      await tester.pump();
      expect(heard.settled, 0, reason: '⛔전제: the move was no tap');

      final clicked = await tester.startGesture(
        middle,
        kind: PointerDeviceKind.mouse,
      );
      // One pixel: the hand is not a statue, and nothing starts.
      await clicked.moveBy(const Offset(1, 0));
      await tester.pump();
      await clicked.up();
      await tester.pump();

      expect(heard.settled, 1);
    });

    for (final (way, dy) in [('up', -1.0), ('down', 1.0)]) {
      testWidgets('F-238: a pen select that leaves the pressed ROW ($way) '
          'starts there too — the cell is a box, not a column', (tester) async {
        final (heard, inside) = await mountSelected(tester, rowHeight: 28);

        final gesture = await tester.startGesture(
          inside + const Offset(cell * 5, 0),
          kind: PointerDeviceKind.stylus,
        );
        // Fifteen pixels: out of a 28px row, short of the 18px slop.
        for (var moved = 0; moved < 15; moved += 1) {
          await gesture.moveBy(Offset(0, dy));
          await tester.pump();
        }

        expect(heard.selects, isNotEmpty, reason: 'the select has begun');
        await gesture.up();
        await tester.pump();
      });
    }
  });

  group('lane band', () {
    Future<(Heard, Offset)> mountBand(
      WidgetTester tester, {
      TimelineLaneSelection? selected,
      double rowHeight = 52,
      double cellWidth = cell,
    }) async {
      final heard = Heard();
      final laneSelection = ValueNotifier<TimelineLaneSelection?>(selected);
      addTearDown(laneSelection.dispose);
      await mount(
        tester,
        gridHooks(
          laneRange: TimelineLaneRangeHooks(
            selection: laneSelection,
            onSelectUpdate: (_, _, anchor, head, _) =>
                heard.selects.add((anchor, head)),
            onTapAt: (_, _, _) {},
            onTapClear: () => heard.clears += 1,
            moveLands: (_) => true,
            onMoveBegin: () {
              heard.begins.add(heard.steps.length);
              return true;
            },
            onMoveUpdate: (step, {stretch, values, landings}) =>
                heard.steps.add(step),
            onMoveEnd: () => heard.ends += 1,
            onMoveCancel: () {},
          ),
        ),
        rowHeight: rowHeight,
        cellWidth: cellWidth,
      );
      final band = find.byKey(
        const ValueKey<String>('timeline-lane-range-gesture-layer-a-position'),
      );
      return (heard, tester.getTopLeft(band) + Offset(cellWidth * 1.5, 12));
    }

    testWidgets('🚨F-238: a pen that travels one cell inside the lane '
        'selection moves its keys one frame', (tester) async {
      final (heard, inside) = await mountBand(
        tester,
        selected: const TimelineLaneSelection(
          layerId: LayerId('layer-a'),
          laneId: 'position',
          startIndex: 0,
          endIndexExclusive: 4,
        ),
      );

      // Two pixels into cell 1, as the cells' pin presses.
      final gesture = await tester.startGesture(
        inside - const Offset(2, 0),
        kind: PointerDeviceKind.stylus,
      );
      await creep(tester, gesture, 4);
      expect(heard.steps, [1], reason: 'the keys step at half a cell');

      await creep(tester, gesture, 4);
      await gesture.up();
      await tester.pump();
      expect(heard.steps, [1]);
      expect(heard.ends, 1);
      expect(
        heard.clears,
        0,
        reason: '🚨a move is not a tap: the band\'s release clears on a tap, '
            'and eight pixels read as one',
      );

      // …and the press AFTER the drag is its own: a click that follows —
      // a pixel of hand in it, nothing started — is a tap, and clears.
      final clicked = await tester.startGesture(
        inside,
        kind: PointerDeviceKind.mouse,
      );
      await clicked.moveBy(const Offset(1, 0));
      await tester.pump();
      await clicked.up();
      await tester.pump();
      expect(heard.clears, 1);
    });

    for (final (way, dy) in [('up', -1.0), ('down', 1.0)]) {
      testWidgets('F-238: a pen select on the band that leaves its ROW ($way) '
          'starts there', (tester) async {
        final (heard, _) = await mountBand(tester, rowHeight: 28);
        final band = find.byKey(
          const ValueKey<String>(
            'timeline-lane-range-gesture-layer-a-position',
          ),
        );
        final height = tester.getSize(band).height;
        expect(height, lessThan(36), reason: '⛔전제: left before 18px');

        final gesture = await tester.startGesture(
          tester.getTopLeft(band) + Offset(cell * 1.5, height / 2),
          kind: PointerDeviceKind.stylus,
        );
        for (var moved = 0; moved < height / 2 + 1; moved += 1) {
          await gesture.moveBy(Offset(0, dy));
          await tester.pump();
        }

        expect(heard.selects, isNotEmpty, reason: 'the select has begun');
        await gesture.up();
        await tester.pump();
      });
    }

    testWidgets('🚨F-238: a pen select on the band starts where it leaves '
        'the pressed cell', (tester) async {
      final (heard, middle) = await mountBand(tester);

      // Two pixels into cell 1.
      final gesture = await tester.startGesture(
        middle - const Offset(2, 0),
        kind: PointerDeviceKind.stylus,
      );
      await creep(tester, gesture, 5);
      expect(heard.selects, isEmpty, reason: 'still on the pressed cell');

      await creep(tester, gesture, 3);
      await gesture.up();
      await tester.pump();
      expect(
        heard.selects.toSet(),
        {(1, 2)},
        reason: 'shown from the step that left the cell (F-316)',
      );
      expect(
        heard.clears,
        0,
        reason: '🚨a select that left its cell is no tap — the band cleared '
            'on the release that had just selected',
      );
    });

    testWidgets('🚨F-316: a pen trembling on the band\'s cell it pressed '
        'shows no band, and its release is the tap it was', (tester) async {
      final (heard, middle) = await mountBand(tester);

      final gesture = await tester.startGesture(
        middle,
        kind: PointerDeviceKind.stylus,
      );
      // 21px of path, never off the cell nor 12px from the press.
      for (var shake = 0; shake < 7; shake += 1) {
        await creep(tester, gesture, shake.isEven ? 3 : -3);
      }
      expect(heard.selects, isEmpty, reason: 'nothing to take back');
      await gesture.up();
      await tester.pump();

      expect(heard.selects, isEmpty);
      expect(heard.clears, 1, reason: 'H18: a click on the band clears');
    });

    testWidgets('🗣️F-468: a pen that travels farther than a tap on the '
        'band\'s cell it pressed selects that one koma, and keeps it', (
      tester,
    ) async {
      const wide = 48.0;
      final (heard, middle) = await mountBand(tester, cellWidth: wide);

      final gesture = await tester.startGesture(
        middle - const Offset(wide / 2 - 2, 0),
        kind: PointerDeviceKind.stylus,
      );
      await creep(tester, gesture, 20);
      expect(heard.selects.toSet(), {(1, 1)}, reason: 'the pressed koma');
      await gesture.up();
      await tester.pump();

      expect(heard.selects.toSet(), {(1, 1)});
      expect(heard.clears, 0, reason: 'a sweep is no tap: it stays');
    });

    testWidgets('🗣️F-468: on the band too, what the edge auto-pan scrolls '
        'under the hand is no travel of it', (tester) async {
      const wide = 48.0;
      final (heard, middle) = await mountBand(tester, cellWidth: wide);

      // Two pixels into cell 6, where the auto-pan scrolls.
      final gesture = await tester.startGesture(
        middle + const Offset(wide * 4.5 + 2, 0),
        kind: PointerDeviceKind.mouse,
      );
      await creep(tester, gesture, 7);
      expect(
        heard.selects,
        isEmpty,
        reason: 'seven pixels of hand, more of scrolled sheet',
      );
      await gesture.up();
      await tester.pump();
    });
  });

  testWidgets('🚨F-238: a pen that drags the run\'s end [+] one cell adds '
      'one cel — the count starts at 1, not 2', (tester) async {
    final counts = <int>[];
    final cursor = ValueNotifier<int>(0);
    addTearDown(cursor.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LayerTimelineGrid(
            hooks: TimelineGridHooks(
              activeLayer: ValueNotifier(const LayerId('layer-a')),
              frameCursor: cursor,
              playbackFrameCount: 48,
              exposureStateForLayer: stateFor,
              onSelectLayer: (_) {},
              onSelectFrame: (_) {},
              onToggleLayerVisibility: (_) {},
              onLayerOpacityChanged: (_, _) {},
              onToggleLayerTimesheet: (_) {},
              onLayerMarkSelected: (_, _) {},
              runEdit: TimelineRunEditCallbacks(
                onAddBegin: (_, _, {required atEnd}) => true,
                onAddUpdate: counts.add,
                onAddEnd: () {},
                onAddCancel: () {},
                onEdgeModeSelected:
                    (_, _, _, _, {scopeToSelection = false}) {},
              ),
            ),
            layers: [
              blockLayer().copyWith(
                timeline: {
                  0: const TimelineExposure.drawing(FrameId('a-f1'), length: 8),
                },
              ),
            ],
            metrics: const TimelineGridMetrics(
              frameCellWidth: cell,
              layerRowHeight: 52,
            ),
          ),
        ),
      ),
    );

    final gesture = await tester.startGesture(
      timelineRowChromeCenter(tester, 'layer-a', 'run-add-end-layer-a-0'),
      kind: PointerDeviceKind.stylus,
    );
    await creep(tester, gesture, cell.toInt());

    expect(
      counts.where((count) => count != 0),
      everyElement(1),
      reason: '↩️nothing until 18px, and then two at once',
    );
    expect(counts, contains(1), reason: 'the drag has begun — not a tap yet');
    await gesture.up();
    await tester.pump();
  });
}

/// What the grid told the host, in order. [begins] records how many steps
/// had been reported when each move began.
final class Heard {
  final begins = <int>[];
  final steps = <int>[];
  final selects = <(int, int)>[];
  int ends = 0;
  int clears = 0;

  /// The cells' own settled presses (`TimelineGridHooks.onSettledPress`).
  int settled = 0;
}
