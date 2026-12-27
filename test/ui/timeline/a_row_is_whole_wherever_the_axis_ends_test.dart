import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/audio_clip.dart';
import 'package:anicel/src/models/block_marker.dart';
import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/key_mark.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_coverage.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_frame_range.dart'
    show TimelineLaneSelection;
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/audio/audio_peaks_extractor.dart';
import 'package:anicel/src/ui/audio/sound_cannot_play.dart';
import 'package:anicel/src/ui/media/media_asset_drag_data.dart';
import 'package:anicel/src/ui/timeline/axis_turn.dart';
import 'package:anicel/src/ui/timeline/property_lane_model.dart';
import 'package:anicel/src/ui/timeline/timeline_cell_exposure_state.dart';
import 'package:anicel/src/ui/timeline/timeline_exposure_comma_drag_policy.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_cells_row.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_geometry.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_range_gesture.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_span_layout.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_window.dart'
    show timelineFrameWindowSpanFor;
import 'package:anicel/src/ui/timeline/timeline_grid_metrics.dart';
import 'package:anicel/src/ui/timeline/timeline_instruction_row_visual.dart'
    show instructionCellExposureState;
import 'package:anicel/src/ui/timeline/timeline_lane_rows.dart'
    show TimelineLaneFrameRow;
import 'package:anicel/src/ui/timeline/timeline_orientation.dart';
import 'package:anicel/src/ui/timeline/timeline_row_built_to.dart';
import 'package:anicel/src/ui/timeline/timeline_row_cells_painter.dart';
import 'package:anicel/src/ui/timeline/timeline_row_edit_chrome.dart';
import 'package:anicel/src/ui/widgets/named.dart';

import '../../helpers/named_finders.dart';
import '../../helpers/timeline_host.dart';
import '../../helpers/timeline_zoom.dart';

/// 🚨A ROW IS WHOLE WHEREVER THE AXIS COMES TO END (card a-sound-past-the-
/// first-windows-edge-loses-its-words, 2026-12-22). An S row shows the
/// sounds after its cut's, past where the axis ends — and an axis' end
/// grows: with a window made wider, a zoom out, a drag past it. No row is
/// built again for that (Q8), so what the growth brought stood as the row's
/// first building left it: blank blocks, no words, no waveform, no edges.
///
/// The law: a row the axis grew under IS the row built there at once.
void main() {
  const cell = 12.0;
  const across = 28.0;

  /// A track's sounds of [length] frames, one from each of [starts]: a line,
  /// a name, a file and a marker each.
  Layer sounds(List<int> starts, {int length = 6}) => Layer(
    id: const LayerId('se'),
    name: 'S1',
    kind: LayerKind.se,
    frames: [
      for (final at in starts)
        Frame(
          id: FrameId('s$at'),
          duration: 1,
          name: 'line $at',
          seName: 'who $at',
        ),
    ],
    timeline: {
      for (final at in starts)
        at: TimelineExposure.drawing(
          FrameId('s$at'),
          length: length,
          markers: {1: BlockMarker(text: 'm$at')},
        ),
    },
    audioClips: [
      for (final at in starts)
        AudioClip(filePath: '$at.wav', frameId: FrameId('s$at')),
    ],
  );

  /// The same places as a track's transitions.
  Layer transitions(List<int> starts, {int length = 6}) => Layer(
    id: const LayerId('tr'),
    name: 'T',
    kind: LayerKind.transition,
    frames: const [],
    timeline: const {},
    instructions: {
      for (final at in starts)
        at: InstructionEvent(
          instructionId: 'fi',
          length: length,
          markers: {1: BlockMarker(text: 'm$at')},
        ),
    },
  );

  final peaks = AudioPeaks(
    bucketsPerSecond: 80,
    peaks: Float32List.fromList(List.filled(800, 0.5)),
  );

  TimelineCellExposureState stateOf(Layer layer, int frame) =>
      layer.kind == LayerKind.transition
      ? instructionCellExposureState(layer, frame)
      : (layer.timeline[frame]?.isDrawing ?? false)
      ? TimelineCellExposureState.drawingStart
      : coveringDrawingBlockAt(layer.timeline, frame) != null
      ? TimelineCellExposureState.held
      : TimelineCellExposureState.uncovered;

  /// The frames of an axis ending at [end], in a view of [view] pixels
  /// standing at its start.
  TimelineFrameGeometry endingAt(int end, {double view = 480}) =>
      TimelineFrameGeometry(
        frameCellExtent: cell,
        frameStartIndex: 0,
        frameEndIndexExclusive: end,
        viewExtentPx: view,
      ).windowedAt(0);

  TimelineFrameCellsRow rowOf(
    Layer layer,
    TimelineFrameGeometryHandle axisEnds,
    Axis axis, {
    void Function(int frame)? onDrop,
  }) => TimelineFrameCellsRow(
    axis: axis,
    layer: layer,
    drawnFrameCount: 24,
    geometry: axisEnds,
    crossAxisExtent: across,
    windowBucket: ValueNotifier<int>(0),
    exposureStateForLayer: stateOf,
    onSelectLayer: (_) {},
    onSelectFrame: (_) {},
    instructionDefById: (id) =>
        CameraInstructionDef(id: id, name: id, iconKey: 'note'),
    instructionCrossingTooltip: (_) => 'crossing',
    audioPeaksFor: (_) => peaks,
    soundCannotPlay: (_) => SoundCannotPlay.missing,
    onDropMediaAssetOnSeBlock: (_, _, _) {},
    onDropMediaAssetOnLayer: (_, frame, _) => onDrop?.call(frame),
    commaDrag: TimelineCommaDragCallbacks(
      onBegin: (_, _, _) => false,
      onUpdate: (_) {},
      onEnd: () {},
      onCancel: () {},
    ),
  );

  Future<void> pumpRow(
    WidgetTester tester,
    Widget row, {
    required Axis axis,
    required Object of,
  }) => tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: OverflowBox(
            alignment: Alignment.topLeft,
            maxWidth: axis == Axis.horizontal ? double.infinity : across,
            maxHeight: axis == Axis.vertical ? double.infinity : across,
            child: KeyedSubtree(key: ValueKey<Object>(of), child: row),
          ),
        ),
      ),
    ),
  );

  TimelineRowCellsPainter cellsOf(WidgetTester tester) => [
    for (final paint in tester.widgetList<CustomPaint>(
      find.byType(CustomPaint),
    ))
      if (paint.painter case final TimelineRowCellsPainter painter) painter,
  ].single;

  /// What a widget is called, or none.
  String? called(Widget? widget) => switch (widget) {
    Named(:final name) => name,
    Widget(key: ValueKey<String>(:final value)) => value,
    _ => null,
  };

  /// Each piece laid on the row and the frames it stands on.
  Set<String> piecesOf(WidgetTester tester) => {
    for (final span in tester.widgetList<TimelineFrameSpan>(
      find.byType(TimelineFrameSpan),
    ))
      '${called(span) ?? called(span.child)} ${span.placement.startIndex}..'
          '${span.placement.endIndexExclusive}',
  };

  /// Everything the row shows of its blocks: each piece laid on it, the
  /// sounds on its paper, its edges — on its paper and for the pointer — and
  /// the tiles it asks for.
  Map<String, Object> shownBy(WidgetTester tester) {
    final cells = cellsOf(tester);
    final frames = cells.geometry.value;
    return {
      'pieces': piecesOf(tester),
      'sounds': [
        for (final sound in cells.sounds?.sounds ?? const <Never>[])
          sound.startFrame,
      ],
      'edges': [
        if (cells.paperGrips case final grips?)
          for (final target
              in grips.resolver
                  .resolve(frames, windowBucket: cells.windowBucket)
                  .targets)
            target.id,
      ],
      'tiles': '${cells.tileSpans}',
    };
  }

  test('a row builds to the first block past the axis\' end — past every end '
      'where none stands', () {
    for (final row in [
      sounds([0, 10, 40]),
      transitions([0, 10, 40]),
    ]) {
      expect(
        [for (final end in [0, 5, 10, 11, 40, 41, 400])
          timelineRowBuiltTo(row, end)],
        [
          0,
          10,
          10,
          40,
          40,
          TimelineFrameGeometry.noEnd,
          TimelineFrameGeometry.noEnd,
        ],
        reason: row.kind.name,
      );
    }
  });

  // The axis ends at 60 when the row is built — inside the block at 58 —
  // and a wider view brings it to 160: past the blocks at 70 and 130, and
  // short of the one at 200.
  const starts = [2, 30, 58, 70, 130, 200, 400];
  for (final axis in Axis.values) {
    for (final layer in [sounds(starts), transitions(starts)]) {
      testWidgets('🚨a ${layer.kind.name} row the axis grew under is the row '
          'built there (${axis.name})', (tester) async {
        final ends = ValueNotifier(endingAt(60));
        addTearDown(ends.dispose);
        await pumpRow(
          tester,
          rowOf(layer, ends, axis),
          axis: axis,
          of: 'grown',
        );
        final before = shownBy(tester);

        ends.value = endingAt(160);
        await tester.pump();
        final grown = shownBy(tester);

        final there = ValueNotifier(endingAt(160));
        addTearDown(there.dispose);
        await pumpRow(
          tester,
          rowOf(layer, there, axis),
          axis: axis,
          of: 'there',
        );
        final built = shownBy(tester);

        expect(grown, built);
        expect(grown, isNot(before), reason: '⛔premise: more came into view');
        expect(
          grown['pieces']! as Set<String>,
          containsAll([
            if (layer.kind == LayerKind.se) ...[
              'timeline-se-label-se-130 130..136',
              'timeline-se-asset-drop-se-130 130..136',
            ],
          ]),
        );
        if (layer.kind == LayerKind.se) {
          expect(grown['sounds'], [2, 30, 58, 70, 130]);
        }
      });
    }
  }

  testWidgets('🚨and an end that grows short of the next block builds '
      'nothing', (tester) async {
    final ends = ValueNotifier(endingAt(72));
    addTearDown(ends.dispose);
    await pumpRow(
      tester,
      rowOf(sounds(starts), ends, Axis.horizontal),
      axis: Axis.horizontal,
      of: 'row',
    );
    List<Widget> built() => [
      ...tester.widgetList(find.byType(TimelineFrameSpan)),
      tester.widget(
        find.byWidgetPredicate(
          (widget) =>
              widget is CustomPaint &&
              widget.painter is TimelineRowCellsPainter,
        ),
      ),
    ];
    final before = built();

    ends.value = endingAt(130);
    await tester.pump();
    final after = built();
    expect(after, hasLength(before.length));
    for (final (at, widget) in before.indexed) {
      expect(after[at], same(widget), reason: '$widget');
    }

    ends.value = endingAt(131);
    await tester.pump();
    expect(built(), hasLength(greaterThan(before.length)));
  });

  for (final axis in Axis.values) {
    testWidgets('🚨a file is let go on a drawing row where the axis has just '
        'grown, and lands on the frame under it (${axis.name})', (
      tester,
    ) async {
      final landed = <int>[];
      final ends = ValueNotifier(endingAt(20));
      addTearDown(ends.dispose);
      final row = Layer(
        id: const LayerId('a'),
        name: 'A',
        frames: const [],
        timeline: const {},
      );
      await pumpRow(
        tester,
        rowOf(row, ends, axis, onDrop: landed.add),
        axis: axis,
        of: 'row',
      );
      ends.value = endingAt(60);
      await tester.pump();

      final corner = tester.getTopLeft(find.byType(TimelineFrameCellsRow));
      Offset at(int frame) => axis == Axis.horizontal
          ? corner + Offset((frame + 0.5) * cell, across / 2)
          : corner + Offset(across / 2, (frame + 0.5) * cell);
      final target = find.named('timeline-layer-asset-drop-a');
      final hit = tester.hitTestOnBinding(at(44));
      expect(
        hit.path.map((entry) => entry.target),
        contains(
          tester.renderObject(
            find
                .descendant(of: target, matching: find.byType(MetaData))
                .first,
          ),
        ),
        reason: 'the target reaches where the axis reaches',
      );
      tester
          .widget<DragTarget<MediaAssetDragData>>(
            find.descendant(
              of: target,
              matching: find.byType(DragTarget<MediaAssetDragData>),
            ),
          )
          .onAcceptWithDetails!(
        DragTargetDetails(
          data: const MediaAssetDragData(path: 'bg.png', name: 'bg'),
          offset: at(44),
        ),
      );
      expect(landed, [44]);
    });
  }

  test('a lane builds to the first key past the axis\' end', () {
    const lane = PropertyLaneRow(
      laneId: 'position',
      label: 'Position',
      keyMarks: {40: KeyMark.linear, 0: KeyMark.linear, 10: KeyMark.linear},
    );
    expect(
      [for (final end in [0, 5, 10, 11, 40, 41]) timelineLaneBuiltTo(lane, end)],
      [0, 10, 10, 40, 40, TimelineFrameGeometry.noEnd],
    );
  });

  for (final axis in Axis.values) {
    testWidgets('🚨a lane the axis grew under is the lane built there, and '
        'takes a press on every frame of it (${axis.name})', (tester) async {
      await tester.binding.setSurfaceSize(const Size(2000, 2000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      const lane = PropertyLaneRow(
        laneId: 'position',
        label: 'Position',
        keyMarks: {
          2: KeyMark.linear,
          30: KeyMark.linear,
          70: KeyMark.linear,
          130: KeyMark.linear,
          200: KeyMark.linear,
        },
        keyNames: {70: 'Walk', 130: 'Run', 200: 'Stop'},
      );
      final pressed = <int>[];
      final selection = ValueNotifier<TimelineLaneSelection?>(null);
      addTearDown(selection.dispose);
      Widget bandOn(TimelineFrameGeometryHandle frames) => TimelineLaneFrameRow(
        layer: transitions(const []),
        lane: lane,
        geometry: frames,
        metrics: TimelineGridMetrics.defaults.copyWith(
          frameCellWidth: cell,
          layerRowHeight: across,
        ),
        windowIsStill: true,
        axis: axis,
        laneRange: TimelineLaneRangeCallbacks(
          selection: selection,
          onSelectUpdate: (_, _, _, _, _, {required from}) {},
          onTapAt: (_, _, frame) => pressed.add(frame),
          onTapClear: () {},
          onMoveBegin: () => false,
          moveLands: (_) => false,
          onMoveUpdate: (_, {stretch, values, landings}) {},
          onMoveEnd: () {},
          onMoveCancel: () {},
        ),
      );
      final ends = ValueNotifier(endingAt(60, view: 1400));
      addTearDown(ends.dispose);
      await pumpRow(tester, bandOn(ends), axis: axis, of: 'grown');
      final before = piecesOf(tester);

      ends.value = endingAt(160, view: 1400);
      await tester.pump();
      final grown = piecesOf(tester);
      final corner = tester.getTopLeft(find.byType(TimelineLaneFrameRow));
      await tester.tapAt(
        corner + offsetAlong(axis, along: 100.5 * cell, across: across / 2),
      );
      await tester.pumpAndSettle();
      expect(pressed, [100]);

      final there = ValueNotifier(endingAt(160, view: 1400));
      addTearDown(there.dispose);
      await pumpRow(tester, bandOn(there), axis: axis, of: 'there');
      expect(grown, piecesOf(tester));
      expect(grown.length, greaterThan(before.length), reason: '⛔premise');
    });
  }

  group('its cells —', () {
    TimelineRowCellsPainter painterFor(Layer layer, int end) =>
        TimelineRowCellsPainter(
          layer: layer,
          geometry: ValueNotifier(endingAt(end)),
          crossAxisExtent: across,
          exposureStateForLayer: stateOf,
          colorScheme: const ColorScheme.dark(),
          baseTextStyle: const TextStyle(fontSize: 11),
          windowBucket: ValueNotifier<int>(0),
        );

    test('🚨a tile that ends where the axis does runs on into a block that '
        'runs on: no line is left there once the axis has grown', () {
      final span = timelineFrameWindowSpanFor(cell);
      final row = sounds([span - 4], length: 12);
      final paper = [
        for (final end in [span, span + 40])
          painterFor(row, end).substrateIn(0, span).paper.single.rect,
      ];
      expect(paper.first, paper.last);
      expect(
        paper.first.right,
        greaterThan(span * cell),
        reason: 'through the boundary, as between any two tiles of a block',
      );
    });

    test('🚨the tiles past the axis\' end are asked for as far as the row '
        'holds a block, and no further', () {
      final span = timelineFrameWindowSpanFor(cell);
      List<(int, int)> asked(Layer layer) {
        final painter = painterFor(layer, span);
        final (:shown, :ahead) = painter.tileSpans;
        expect(
          painter.visibleFrameWindow().endIndexExclusive,
          greaterThanOrEqualTo(span * 2),
          reason: '⛔premise: the window reaches a span past the end',
        );
        return [...shown, ...ahead];
      }

      expect(asked(sounds([0])), [(0, span)]);
      expect(asked(sounds([0, span + 2])), [(0, span), (span, span * 2)]);
    });

    test('🚨a tile past the axis\' end holds its blocks\' edges and its '
        'runs\', drawn before the axis is there', () {
      final span = timelineFrameWindowSpanFor(cell);
      final row = sounds([0, span + 2]);
      List<String> edgesUnder(int end) => [
        for (final target in TimelineRowChromeResolver(
          gripBlocks: timelineLayerGripBlocks(row),
          gripIdScope: 'se',
          layer: row,
          baseLayer: row,
          crossAxisExtent: across,
          axis: Axis.horizontal,
          includeRunEdges: true,
        ).modelOf(
          endingAt(end),
          drawn: (startIndex: span, endIndexExclusive: span * 2),
        ).targets)
          target.id,
      ];
      expect(edgesUnder(span), hasLength(greaterThan(3)));
      expect(edgesUnder(span), edgesUnder(span * 3));
    });

    test('🚨and a page turn has them ready: its spans are the ones the row '
        'asks for there', () {
      final span = timelineFrameWindowSpanFor(cell);
      final row = sounds([0, span + 2, span * 2 + 2]);
      final painter = painterFor(row, span);
      final (:shown, :ahead) = painter.tileSpans;
      expect(
        painter.tileSpansOfThePage((bucket: 0, builtFrames: span, along: 0)),
        [...shown, ...ahead],
      );
      expect(shown.last.$1, greaterThanOrEqualTo(span), reason: '⛔premise');
    });
  });

  // ── the app's own grids ────────────────────────────────────────────────

  Project film() => Project(
    id: const ProjectId('film'),
    name: 'film',
    createdAt: DateTime.utc(2026, 12, 22),
    tracks: [
      Track(
        id: const TrackId('t'),
        name: 'V',
        cuts: [
          for (final (id, duration) in [('c0', 12), ('c1', 400)])
            Cut(
              id: CutId(id),
              name: id,
              duration: duration,
              canvasSize: const CanvasSize(width: 64, height: 36),
              layers: [
                Layer(
                  id: LayerId('a-$id'),
                  name: 'A',
                  frames: const [],
                  timeline: const {},
                ),
              ],
            ),
        ],
        seLayers: [
          sounds([for (var at = 0; at < 400; at += 10) at]),
        ],
      ),
    ],
  );

  for (final (orientation, axis, prefix, strip, small, large) in [
    (
      TimelineOrientation.horizontal,
      Axis.horizontal,
      'timeline',
      'timeline-frame-ruler-scrub-area',
      const Size(700, 700),
      const Size(1500, 700),
    ),
    (
      TimelineOrientation.vertical,
      Axis.vertical,
      'xsheet',
      'xsheet-frame-rail-scrub-area',
      const Size(1400, 480),
      const Size(1400, 1100),
    ),
  ]) {
    /// The frames the S row's axis ends at, and the blocks of it that write
    /// their line.
    (int, Set<int>) written(WidgetTester tester) {
      final row = [
        for (final paint in tester.widgetList<CustomPaint>(
          find.byType(CustomPaint),
        ))
          if (paint.painter case final TimelineRowCellsPainter painter
              when painter.layer.kind == LayerKind.se)
            painter,
      ].single;
      final said = '$prefix-se-label-${row.layer.id}-';
      return (
        row.frameEndIndexExclusive,
        {
          for (final element in find
              .byWidgetPredicate(
                (widget) =>
                    called(widget)?.startsWith(said) ?? false,
              )
              .evaluate())
            int.parse(called(element.widget)!.substring(said.length)),
        },
      );
    }

    void expectEveryBlockWritten(WidgetTester tester, {required int past}) {
      final (end, blocks) = written(tester);
      expect(end, greaterThan(past), reason: '⛔premise: the axis grew');
      expect(
        blocks,
        containsAll([for (var at = 0; at < end; at += 10) at]),
        reason: 'the axis ends at $end',
      );
    }

    testWidgets('🚨the ${orientation.name} grid writes every sound a wider '
        'window brings, and a zoom out', (tester) async {
      final session = await pumpTimelineHost(
        tester,
        film(),
        orientation: orientation,
        surface: small,
      );
      session.selectCut(const CutId('c0'));
      await tester.pumpAndSettle();
      final (first, _) = written(tester);
      expectEveryBlockWritten(tester, past: 12);

      await tester.binding.setSurfaceSize(large);
      await tester.pumpAndSettle();
      expectEveryBlockWritten(tester, past: first);

      final (wide, _) = written(tester);
      await zoomTimelineTo(
        tester,
        math.max(2, timelineZoomShown(tester) / 2),
      );
      expectEveryBlockWritten(tester, past: wide);
    });

    testWidgets('🚨…and every sound a drag past the end brings, held and let '
        'go (${orientation.name})', (tester) async {
      final session = await pumpTimelineHost(
        tester,
        film(),
        orientation: orientation,
        surface: small,
      );
      session.selectCut(const CutId('c0'));
      await tester.pumpAndSettle();
      final (first, _) = written(tester);

      // Held past the far end of the strip, a hair further out at each move,
      // as a hand pushing on does.
      final area = tester.getRect(find.byKey(ValueKey<String>(strip)));
      Offset at(double along) => offsetAlong(
        axis,
        along: startAlong(axis, area) + along,
        across: partAcross(axis, area.center),
      );
      final far = extentAlong(axis, area.size);
      final hand = await tester.startGesture(
        at(far - 40),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      for (var move = 0; written(tester).$1 < first + 40 && move < 2000;) {
        move += 1;
        await hand.moveTo(at(far + 30 + (move % 2)));
        await tester.pump(const Duration(milliseconds: 16));
      }
      expectEveryBlockWritten(tester, past: first + 39);

      await hand.up();
      await tester.pumpAndSettle();
      expectEveryBlockWritten(tester, past: 12);
    });
  }
}
