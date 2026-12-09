import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/frame.dart'
    show Frame, InbetweenMark, unnamedDrawingMark;
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/timeline_coverage.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/ui/timeline/property_lane_model.dart';
import 'package:anicel/src/ui/timeline/row_berths.dart';
import 'package:anicel/src/ui/timeline/timeline_cell_exposure_state.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_cells_row.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_geometry.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_rows_scroll_body.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_range_gesture.dart';
import 'package:anicel/src/models/layer_folder.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/ui/timeline/timeline_grid_hooks.dart';
import 'package:anicel/src/ui/timeline/timeline_grid_metrics.dart';
import 'package:anicel/src/ui/timeline/timeline_section_runs.dart'
    show timelineRowEdgesOf;

import '../helpers/exposure_of.dart';
import '../helpers/named_finders.dart';
import '../helpers/row_berths_in_order.dart';
import 'timeline/timeline_cell_probe.dart';
import '../helpers/cel_of.dart' show celNamed;

void main() {
  group('TimelineFrameRowsScrollBody', () {
    testWidgets('exposes the stable body key exactly once', (tester) async {
      await tester.pumpWidget(_body(layers: [_layer('layer-a')]));

      expect(_bodyFinder, findsOneWidget);
      expect(
        _stableKeyFinder('timeline-frame-rows-scroll-body'),
        findsOneWidget,
      );
    });

    testWidgets('renders one frame row per provided layer', (tester) async {
      final layers = [_layer('layer-a'), _layer('layer-b'), _layer('layer-c')];

      await tester.pumpWidget(_body(layers: layers));

      expect(find.byType(TimelineFrameCellsRow), findsNWidgets(layers.length));
      for (final layer in layers) {
        expect(
          find.named('timeline-frame-row-area-${layer.id}'),
          findsOneWidget,
        );
      }
    });

    testWidgets('preserves provided layer order', (tester) async {
      final layers = [_layer('layer-a'), _layer('layer-b'), _layer('layer-c')];

      await tester.pumpWidget(_body(layers: layers));

      final firstTop = tester.getTopLeft(_rowFinder(layers[0])).dy;
      final secondTop = tester.getTopLeft(_rowFinder(layers[1])).dy;
      final thirdTop = tester.getTopLeft(_rowFinder(layers[2])).dy;

      expect(firstTop, lessThan(secondTop));
      expect(secondTop, lessThan(thirdTop));
    });

    testWidgets('renders frame cells for the visible frame range', (
      tester,
    ) async {
      const layerId = LayerId('layer-a');

      await tester.pumpWidget(
        _body(
          layers: [_layer(layerId.value)],
          frameStartIndex: 0,
          frameEndIndexExclusive: 3,
        ),
      );

      expect(timelineCellInWindow(tester, layerId.value, 0), isTrue);
      expect(timelineCellInWindow(tester, layerId.value, 2), isTrue);
      expect(timelineCellInWindow(tester, layerId.value, 3), isFalse);
    });

    /// ↩️The view's breadth was a pass of its own — 「the view grew: laid
    /// afresh」 — and so every pixel the rail splitter or the dock moved
    /// built every row of cells again (row-extent-drag-rebuilds-every-
    /// visible-row). It reaches the kept row through the live geometry now.
    testWidgets('③: a row stays as built through its pass, the view\'s '
        'breadth reaching it through the geometry it follows', (
      tester,
    ) async {
      final layers = [_layer('layer-a')];
      final pass = Object();
      final seats = RowBerths();
      TimelineFrameGeometry laidIn(double breadth) => TimelineFrameGeometry(
        frameCellExtent: TimelineGridMetrics.defaults.frameCellWidth,
        frameStartIndex: 0,
        frameEndIndexExclusive: 3,
        viewExtentPx: breadth,
      );
      final frames = _framesOf(laidIn(300));
      Widget row() => tester.widget(find.named('timeline-row-layer-a-cells'));
      Widget body() =>
          _body(layers: layers, pass: pass, seats: seats, frames: frames);

      await tester.pumpWidget(body());
      final built = row();
      await tester.pumpWidget(body());
      expect(row(), same(built), reason: 'the same pass, the same breadth');
      _publish(frames, laidIn(600));
      await tester.pumpWidget(body());
      expect(row(), same(built), reason: 'the view grew: the row is kept');
      expect(
        timelineRowCellsPainterFor(tester, 'layer-a').viewportMainExtent,
        600,
        reason: 'and its picture is cut for the view it stands in now',
      );
    });

    testWidgets('renders empty layer placeholder without rows or cells, '
        'as long as the frames', (tester) async {
      const metrics = TimelineGridMetrics(layerRowHeight: 64);

      await tester.pumpWidget(
        _body(
          layers: const [],
          metrics: metrics,
          frameEndIndexExclusive: 10,
        ),
      );

      expect(_bodyFinder, findsOneWidget);
      expect(
        find.namedWhere((name) => name.startsWith('timeline-frame-row-area-')),
        findsNothing,
      );
      expect(_keyStartingWith('timeline-cell-'), findsNothing);
      final placeholder = find.descendant(
        of: _bodyFinder,
        matching: find.byType(TimelineFrameAxisBox),
      );
      expect(placeholder, findsOneWidget);
      expect(
        tester.getSize(placeholder),
        Size(10 * metrics.frameCellWidth, metrics.layerRowHeight),
      );
    });

    /// 🚨F-658 ③: a row's box is as long as the frames the host laid, read
    /// as it lays out — a zoom step moves it and builds no row. ↩️Its
    /// length was the content's at the build, so a step built the body.
    testWidgets('a zoom step the host publishes lengthens every row\'s box '
        'and builds no row', (tester) async {
      final layers = [_layer('layer-a'), _layer('layer-b')];
      final pass = Object();
      final seats = RowBerths();
      TimelineFrameGeometry laidAt(double cell) => TimelineFrameGeometry(
        frameCellExtent: cell,
        frameStartIndex: 0,
        frameEndIndexExclusive: 12,
      );
      final frames = _framesOf(laidAt(10));
      final rowArea = find.named('timeline-row-layer-b-cells');
      Widget body() =>
          _body(layers: layers, pass: pass, seats: seats, frames: frames);

      await tester.pumpWidget(body());
      final built = tester.widget(rowArea);
      expect(tester.getSize(rowArea).width, 120);
      _publish(frames, laidAt(20));
      await tester.pump();
      expect(tester.getSize(rowArea).width, 240, reason: 'as long as laid');
      expect(tester.widget(rowArea), same(built), reason: 'no row is built');
    });

    testWidgets('rows are cursor-independent: no selection visuals render '
        'here (they live on the grid cursor layer)', (tester) async {
      const activeLayerId = LayerId('layer-active');

      const drawing = {
        1: TimelineExposure.drawing(FrameId('cel'), length: 1),
      };
      await tester.pumpWidget(
        _body(
          layers: [
            _layer(activeLayerId.value, blocks: drawing),
            _layer('layer-inactive', blocks: drawing),
          ],
          currentFrameIndex: 1,
          exposureStateForLayer: exposureOf,
        ),
      );

      expect(timelineCellInWindow(tester, 'layer-active', 1), isTrue);
      // The playback-performance architecture: the standing cell is the grid
      // cursor layer's job, never the rows'.
      expect(
        find.byKey(const ValueKey<String>('timeline-selected-cell')),
        findsNothing,
      );
    });

    testWidgets('forwards layer and frame selection callbacks from cells', (
      tester,
    ) async {
      final layer = _layer('layer-a');
      LayerId? selectedLayerId;
      int? selectedFrameIndex;

      await tester.pumpWidget(
        _body(
          layers: [layer],
          onSelectLayer: (layerId) => selectedLayerId = layerId,
          onSelectFrame: (frameIndex) => selectedFrameIndex = frameIndex,
        ),
      );

      await tapTimelineCell(tester, layer.id.value, 1);

      expect(selectedLayerId, layer.id);
      expect(selectedFrameIndex, 1);
    });

    testWidgets('forwards exposure, mark, and frame name providers to cells', (
      tester,
    ) async {
      // An unnamed drawing at 0, then a named one at 1 with a dot at 2.
      final layer = _layer(
        'layer-a',
        blocks: const {
          0: TimelineExposure.drawing(FrameId('cel'), length: 1),
          1: TimelineExposure.drawing(
            FrameId('cel'),
            length: 2,
            breakdownMarks: {1: InbetweenMark.two},
          ),
        },
      );

      await tester.pumpWidget(
        _body(
          layers: [layer],
          frameStartIndex: 0,
          frameEndIndexExclusive: 3,
          exposureStateForLayer: exposureOf,
          celForLayer: (_, frameIndex) =>
              celNamed(frameIndex == 1 ? 'Pose A' : null),
        ),
      );

      expect(timelineCellModel(tester, 'layer-a', 0).mark, unnamedDrawingMark);
      expect(timelineCellModel(tester, 'layer-a', 1).glyph, 'Pose A');
      expect(timelineCellModel(tester, 'layer-a', 2).mark, InbetweenMark.two);
    });
  });

  group('R9 #1 — the folder band selects', () {
    testWidgets('a folder row mounts the range gesture, so a drag across '
        'its band is a selection like every other row', (tester) async {
      final folder = createFolderLayer(
        id: const LayerId('f1'),
        name: 'Folder',
      );
      final member = _layer('a').copyWith(folderId: folder.id);
      final selects = <(TimelineRowAddress, int, int)>[];

      await tester.pumpWidget(
        _body(
          layers: [folder, member],
          rangeGesture: TimelineRangeGestureCallbacks(
            isInSelection: (_, _) => false,
            onSelectUpdate: (row, anchor, head, _, {required from}) =>
                selects.add((row, anchor, head)),
            onTapClear: (_) {},
            onMoveBegin: (_, _) => false,
            onMoveUpdate: (_, _) {},
            onMoveEnd: () {},
            onMoveCancel: () {},
          ),
        ),
      );

      // The band used to be pure display — 'taps fall through to nothing' —
      // which made it the one row in the timeline a range drag could not
      // cross. It keeps its comma-less, edge-less band; it gains selection.
      //
      // R10 retired the private band: a folder row is a CELLS row now, so
      // it mounts the shared row's gesture slot rather than a folder one.
      // The contract below — the selection addresses the folder ROW — is
      // what matters, and it reads the same on both.
      final gesture = find.named('timeline-range-gesture-slot-${folder.id}');
      expect(gesture, findsOneWidget);

      final box = tester.getRect(gesture);
      final pointer = await tester.startGesture(
        box.centerLeft + const Offset(4, 0),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await pointer.moveBy(const Offset(60, 0));
      await tester.pump();
      await pointer.up();
      await tester.pumpAndSettle();

      expect(selects, isNotEmpty);
      expect(
        selects.last.$1,
        LayerRowAddress(folder.id),
        reason: 'the selection addresses the FOLDER row itself — not a '
            'member, and not everything under it',
      );
    });

    testWidgets('R10: a folder row has real CELLS, so the playhead can '
        'stand on it — and it stays uneditable', (tester) async {
      final folder = createFolderLayer(
        id: const LayerId('f1'),
        name: 'Folder',
      );
      // The band clone: the folder's own row, carrying the subtree union
      // as an ordinary timeline. That is what the host hands the grid.
      final band = folder.copyWith(
        timeline: {
          0: const TimelineExposure.drawing(FrameId('band:f1:0'), length: 3),
        },
      );
      LayerId? selectedLayerId;
      int? selectedFrameIndex;

      await tester.pumpWidget(
        _body(
          layers: [band],
          frameStartIndex: 0,
          frameEndIndexExclusive: 4,
          exposureStateForLayer: (layer, frameIndex) =>
              coveringDrawingBlockAt(layer.timeline, frameIndex) != null
              ? TimelineCellExposureState.held
              : TimelineCellExposureState.uncovered,
          onSelectLayer: (id) => selectedLayerId = id,
          onSelectFrame: (index) => selectedFrameIndex = index,
        ),
      );

      // Cells EXIST — the whole point. The band frames read as covered.
      expect(
        timelineCellModel(tester, 'f1', 1).exposureState,
        TimelineCellExposureState.held,
      );
      expect(
        timelineCellModel(tester, 'f1', 1).glyph,
        '',
        reason: 'held prints nothing, so the band stays NAMELESS (L5) with '
            'no new gate on the shared marker table',
      );

      // And you can stand there, through the shared press policy rather
      // than a folder-shaped exception.
      await tapTimelineCell(tester, 'f1', 2);
      expect(selectedLayerId, folder.id);
      expect(selectedFrameIndex, 2);
    });
  });

  // R5 #12. Dropping the range on the RELEASE made the same row feel
  // slower than every other row — pressing a DIFFERENT row drops it
  // through the layer select, which is a pointer-DOWN path — and a press
  // that drifted a few pixels never became a tap at all, so it stayed.
  group('a press drops the range on the down', () {
    Future<(List<TimelineRowAddress>, TestGesture)> press(
      WidgetTester tester, {
      required bool inSelection,
      bool moves = false,
    }) async {
      final cleared = <TimelineRowAddress>[];
      await tester.pumpWidget(
        _body(
          layers: [_layer('a')],
          rangeGesture: TimelineRangeGestureCallbacks(
            isInSelection: (_, _) => inSelection,
            onSelectUpdate: (_, _, _, _, {required from}) {},
            onTapClear: cleared.add,
            onMoveBegin: (_, _) => moves,
            onMoveUpdate: (_, _) {},
            onMoveEnd: () {},
            onMoveCancel: () {},
          ),
        ),
      );
      final box = tester.getRect(find.named('timeline-range-gesture-slot-a'));
      final pointer = await tester.startGesture(
        box.center,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      return (cleared, pointer);
    }

    testWidgets('outside the selection: cleared before the finger lifts — '
        'and the release does not say it a second time', (tester) async {
      final (cleared, pointer) = await press(tester, inSelection: false);
      expect(cleared, isNotEmpty);
      await pointer.up();
      await tester.pumpAndSettle();
      expect(cleared, hasLength(1));
    });

    testWidgets('inside it: left alone, because that press may be a MOVE', (
      tester,
    ) async {
      final (cleared, pointer) = await press(tester, inSelection: true);
      expect(cleared, isEmpty);
      // A press that turns out to be only a tap still clears on release —
      // AT the release: the clear rides the raw pointer, so no double tap
      // sharing the row can make it wait (F-255).
      await pointer.up();
      expect(cleared, hasLength(1));
      await tester.pumpAndSettle();
      expect(cleared, hasLength(1));
    });

    // F-238 let a move take its first step inside the slop a release may
    // travel and still be a tap (a narrow cell), so 「did it travel」 no
    // longer tells a tap from a drag: the layer's own pan does.
    testWidgets('🚨a press the pan carried is no tap, however short: a move '
        'of a few pixels clears nothing', (tester) async {
      final (cleared, pointer) = await press(
        tester,
        inSelection: true,
        moves: true,
      );
      await pointer.moveBy(const Offset(3, 0));
      await pointer.moveBy(const Offset(3, 0));
      await tester.pump();
      await pointer.up();
      await tester.pumpAndSettle();
      expect(cleared, isEmpty);
    });
  });
}

Finder get _bodyFinder =>
    find.byKey(const ValueKey<String>('timeline-frame-rows-scroll-body'));

Finder _stableKeyFinder(String key) => find.byWidgetPredicate(
  (widget) =>
      widget.key is ValueKey<String> && widget.key == ValueKey<String>(key),
);

Finder _keyStartingWith(String prefix) => find.byWidgetPredicate((widget) {
  final key = widget.key;
  return key is ValueKey<String> && key.value.startsWith(prefix);
});

Finder _rowFinder(Layer layer) =>
    find.named('timeline-frame-row-area-${layer.id}');

Widget _body({
  required List<Layer> layers,
  int currentFrameIndex = 0,
  int playbackFrameCount = 24,
  int frameStartIndex = 0,
  int frameEndIndexExclusive = 3,
  TimelineGridMetrics metrics = TimelineGridMetrics.defaults,
  TimelineCellExposureState Function(Layer layer, int frameIndex)?
  exposureStateForLayer,
  CelForLayer? celForLayer,
  ValueChanged<LayerId>? onSelectLayer,
  ValueChanged<int>? onSelectFrame,
  TimelineRangeGestureCallbacks? rangeGesture,
  Object? pass,
  RowBerths? seats,
  double viewportMainExtent = 0,
  _Frames? frames,
}) {
  final laid =
      frames ??
      _framesOf(
        TimelineFrameGeometry(
          frameCellExtent: metrics.frameCellWidth,
          frameStartIndex: frameStartIndex,
          frameEndIndexExclusive: frameEndIndexExclusive,
          viewExtentPx: viewportMainExtent,
        ),
      );
  final rows = buildTimelineDisplayRows(
    layers: layers,
    expandedLayerIds: const {},
    lanesForLayer: (_) => const [],
  );
  return MaterialApp(
    home: Scaffold(
      body: Material(
        child: TimelineFrameRowsScrollBody(
          rows: rows,
          pass: pass ?? Object(),
          berths:
              seats?.berthsFor(rows, world: const Object()) ??
              berthsInOrder(rows),
          edges: timelineRowEdgesOf(rows, metrics),
          hooks: TimelineGridHooks(
            activeLayer: ValueNotifier(null),
            frameCursor: ValueNotifier<int>(0),
            playbackFrameCount: playbackFrameCount,
            exposureStateForLayer:
                exposureStateForLayer ??
                ((_, _) => TimelineCellExposureState.uncovered),
            celForLayer: celForLayer,
            onSelectLayer: onSelectLayer ?? (_) {},
            onSelectFrame: onSelectFrame ?? (_) {},
            onToggleLayerVisibility: (_) {},
            onLayerOpacityChanged: (_, _) {},
            onToggleLayerTimesheet: (_) {},
            onLayerMarkSelected: (_, _) {},
          ),
          frames: laid.frames,
          geometry: laid.window,
          metrics: metrics,
          rangeGesture: rangeGesture,
        ),
      ),
    ),
  );
}

/// A row with [blocks] — on the layer, where a row reads where its cells
/// change (I-22); every cel of them is one unnamed frame.
Layer _layer(String id, {Map<int, TimelineExposure> blocks = const {}}) {
  return Layer(
    id: LayerId(id),
    name: 'Layer $id',
    frames: [
      if (blocks.isNotEmpty)
        Frame(id: const FrameId('cel'), duration: 1),
    ],
    timeline: blocks,
  );
}

/// The frames a host lays the rows along and their window — the host's to
/// publish ([TimelineFrameRowsScrollBody.frames]).
typedef _Frames = ({
  ValueNotifier<TimelineFrameGeometry> frames,
  ValueNotifier<TimelineFrameGeometry> window,
});

_Frames _framesOf(TimelineFrameGeometry laid) => (
  frames: ValueNotifier(laid),
  window: ValueNotifier(laid.windowedAt(0)),
);

/// [laid] published as a host publishes the frames it lays.
void _publish(_Frames handles, TimelineFrameGeometry laid) {
  handles.frames.value = laid;
  handles.window.value = laid.windowedAt(0);
}
