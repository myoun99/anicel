import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/block_marker.dart';
import 'package:anicel/src/models/exposure_instruction.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/ruler_marker.dart' show RulerMarkerColor;
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/ui/theme/ruler_marker_palette.dart';
import 'package:anicel/src/ui/timeline/axis_turn.dart';
import 'package:anicel/src/ui/timeline/timeline_beat_lines.dart'
    show timelineBlockPaperShape;
import 'package:anicel/src/ui/timeline/timeline_block_markers.dart';
import 'package:anicel/src/ui/timeline/timeline_cell_exposure_state.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_cells_row.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_geometry.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_span_layout.dart';
import 'package:anicel/src/ui/timeline/timeline_row_cells_painter.dart'
    show timelineRowWritingAcross;
import 'package:anicel/src/ui/timeline/timeline_row_run_labels_painter.dart'
    show TimelineRowRunLabelsPainter;

import '../../helpers/raster_parity.dart';
import 'timeline_frame_geometry_probe.dart';

/// 🗣️I-186 (유저 2026-12-01): 「블록에 마크를 달 수 있도록」, and its Q1
/// (2026-12-04): the ruler marker's ribbon, 「이름보단 아래있어서 이름
/// 보이게하면서 모양은 B? 블록 실루엣 안나가고 딱맞는」.
///
/// A block marker is the ruler marker's ribbon over its cell, under the
/// words, and what cuts it is its block's paper (F-270) — pinned by the
/// shapes its painter lays and by the pixels they leave.
void main() {
  const cell = 8.0;
  const row = 28.0;
  const frames = 20;
  const origin = Offset(20, 20);
  const pink = BlockMarker(text: 'ここ', color: RulerMarkerColor.pink);

  /// A drawing row with one block over 2..6, a marker on its head and one
  /// on its last cell.
  Layer marked({LayerKind kind = LayerKind.animation}) => Layer(
    id: const LayerId('A'),
    name: 'A',
    kind: kind,
    frames: [Frame(id: const FrameId('a1'), duration: 1)],
    timeline: {
      2: const TimelineExposure.drawing(
        FrameId('a1'),
        length: 4,
        markers: {0: BlockMarker(), 3: pink},
      ),
    },
  );

  final across = timelineBlockMarkerAcross(
    timelineRowWritingAcross(row, blockPictures: false, devicePixelRatio: 1),
    wordExtent: 12,
  );

  test('it stands under a word centred in the band it writes in', () {
    expect(across, (from: 19.5, to: 27.0), reason: 'paper 27, word 12');
    expect(
      timelineBlockMarkerAcross((from: 0, to: 20), wordExtent: 12),
      (from: 16.0, to: 20.0),
    );
  });

  List<Widget> markersOf(Layer layer, Axis axis) => timelineRowBlockMarkers(
    layer: layer,
    frameStartIndex: 0,
    frameEndIndexExclusive: frames,
    geometry: ValueNotifier(
      const TimelineFrameGeometry(
        frameCellExtent: cell,
        frameStartIndex: 0,
        frameEndIndexExclusive: frames,
      ),
    ),
    crossAxisExtent: row,
    across: across,
    axis: axis,
  );

  Future<ByteData> shoot(WidgetTester tester, Axis axis) async {
    final box = sizeAlong(axis, along: frames * cell, across: row);
    await pumpSurface(
      tester,
      TimelineFrameSpanLayout(
        geometry: ValueNotifier(
          const TimelineFrameGeometry(
            frameCellExtent: cell,
            frameStartIndex: 0,
            frameEndIndexExclusive: frames,
          ),
        ),
        crossAxisExtent: row,
        axis: axis,
        children: markersOf(marked(), axis),
      ),
      left: origin.dx,
      width: box.width,
      height: box.height,
    );
    await tester.pump();
    return captureBytes(tester);
  }

  for (final axis in Axis.values) {
    testWidgets('what cuts it is its block\'s paper, from its cell — the '
        'ribbon the ruler marker wears, in its colour ($axis)', (tester) async {
      await shoot(tester, axis);
      final paper = timelineBlockPaperShape(
        axis: axis,
        along: 4 * cell,
        rowExtent: row,
        frameCellExtent: cell,
      );
      expect(paper.tlRadius, const Radius.circular(4), reason: '⛔전제');

      final head = _laidUnder(tester, 'timeline-block-marker-A-2');
      final last = _laidUnder(tester, 'timeline-block-marker-A-5');
      // Laid in its band under the word, from its cell.
      expect(head.clips, [
        paper.shift(offsetAlong(axis, along: 0, across: -across.from)),
      ]);
      expect(last.clips, [
        paper.shift(offsetAlong(axis, along: -3 * cell, across: -across.from)),
      ]);
      // The ruler's ribbon over the band: half a pixel in from each end, a
      // pixel in from its near edge.
      final ribbon = rectAlong(
        axis,
        along: (from: 0.5, to: cell - 0.5),
        across: (from: 1, to: across.to - across.from),
      );
      expect(head.paths.single.getBounds(), ribbon);
      expect(
        head.colors.single,
        rulerMarkerRibbon(RulerMarkerColor.yellow).toARGB32(),
      );
      expect(
        last.colors.single,
        rulerMarkerRibbon(RulerMarkerColor.pink).toARGB32(),
      );
    });

    testWidgets('🚨on the block\'s first and last cells it keeps to the '
        'block\'s rounded corner, and its notch and the word over it show '
        'the block ($axis)', (tester) async {
      final bytes = await shoot(tester, axis);
      final ratio = tester.view.devicePixelRatio;
      int alphaAt(double along, double across) {
        final at = origin + offsetAlong(axis, along: along, across: across);
        final width = (parityCaptureWidth * ratio).round();
        final x = (at.dx * ratio).floor();
        final y = (at.dy * ratio).floor();
        return bytes.getUint8((y * width + x) * 4 + 3);
      }

      // The head's cell is 16..24 along; the block's corner circle stands 4
      // in from its start and from the paper's far edge (27).
      expect(alphaAt(20, 21.5), greaterThan(0), reason: '⛔전제: painted');
      expect(alphaAt(44, 21.5), greaterThan(0), reason: '⛔전제: the last');
      expect(
        alphaAt(16.6, 26.9),
        0,
        reason: 'past the block\'s corner, inside the ribbon\'s tail',
      );
      expect(alphaAt(47.4, 26.9), 0, reason: 'the last cell\'s corner');
      expect(alphaAt(20, 26.8), 0, reason: 'the notch');
      expect(alphaAt(20, 15), 0, reason: 'where the word is written');
      expect(alphaAt(28, 21.5), 0, reason: 'a cell with no marker');
    });
  }

  group('on the timeline\'s rows', () {
    TimelineCellExposureState stateFor(Layer layer, int frameIndex) =>
        TimelineCellExposureState.uncovered;

    /// What the row was asked to do, in order.
    late List<String> heard;

    Future<void> mount(WidgetTester tester, Layer layer) async {
      heard = [];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Material(
              child: BlockMarkerDragScope(
                verbs: (
                  onBegin: (layerId, frame) {
                    heard.add('begin $layerId $frame');
                    return true;
                  },
                  onUpdate: (frames) => heard.add('update $frames'),
                  onEnd: () => heard.add('end'),
                  onCancel: () => heard.add('cancel'),
                ),
                child: TimelineFrameCellsRow(
                  layer: layer,
                  drawnFrameCount: 12,
                  geometry: testFrameGeometry(
                    frameCellExtent: 48,
                    frameEndIndexExclusive: 12,
                  ),
                  crossAxisExtent: 52,
                  exposureStateForLayer: stateFor,
                  onSelectLayer: (_) {},
                  onSelectFrame: (frame) => heard.add('select $frame'),
                  onActivateCell: (layerId, frame) =>
                      heard.add('open $layerId $frame'),
                ),
              ),
            ),
          ),
        ),
      );
    }

    /// The row's point [along] its frames and [across] it.
    Offset at(WidgetTester tester, double along, double across) =>
        tester.getTopLeft(find.byType(TimelineFrameCellsRow)) +
        Offset(along, across);

    // 🗣️I-186-Q2: 「블록이 있는 모든 행(SE · 연출 · 트랜지션 포함)」.
    for (final kind in [LayerKind.animation, LayerKind.se]) {
      testWidgets('a ${kind.name} row shows its blocks\' markers', (
        tester,
      ) async {
        await mount(tester, marked(kind: kind));

        for (final frame in [2, 5]) {
          expect(
            find.byKey(ValueKey<String>('timeline-block-marker-A-$frame')),
            findsOneWidget,
            reason: '$frame',
          );
        }
        expect(
          find.byKey(const ValueKey<String>('timeline-block-marker-A-3')),
          findsNothing,
        );
      });
    }

    testWidgets('a direction row shows its blocks\' markers', (tester) async {
      await mount(
        tester,
        Layer(
          id: const LayerId('d'),
          name: 'D',
          kind: LayerKind.instruction,
          frames: const [],
          timeline: {
            1: const TimelineExposure.drawing(
              FrameId('d-f1'),
              length: 3,
              instruction: ExposureInstruction(instructionId: 'pan'),
              markers: {1: pink},
            ),
          },
        ),
      );

      expect(
        find.byKey(const ValueKey<String>('timeline-block-marker-d-2')),
        findsOneWidget,
      );
    });

    testWidgets('🚨a marker lies over its cells and under the lengths the '
        'strip prints over them — on a block\'s last cell it hides no koma', (
      tester,
    ) async {
      await mount(tester, marked());

      final strip = find.ancestor(
        of: find.byKey(const ValueKey<String>('timeline-block-marker-A-5')),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is CustomPaint &&
              widget.foregroundPainter is TimelineRowRunLabelsPainter,
        ),
      );
      expect(strip, findsOneWidget);
      expect(
        tester.widget<CustomPaint>(strip).painter,
        isNotNull,
        reason: 'its cells, under it',
      );
    });

    // Cells of 48 on a row of 52: paper 51, the word's 12 centred — the
    // ribbon's band is 31.5..51 across. The head's cell is 96..144 along.
    testWidgets('🗣️Q3: a drag on a marker moves it by whole frames, through '
        'the verbs its panel hands down', (tester) async {
      await mount(tester, marked());

      await tester.dragFrom(at(tester, 120, 42), const Offset(96, 0));
      await tester.pumpAndSettle();

      expect(heard.first, 'begin A 2');
      expect(heard, contains('update 2'));
      expect(heard.last, 'end');
    });

    testWidgets('a tap on a marker is the marker\'s, a double tap opens the '
        'cell, and a drag above it is no marker\'s', (tester) async {
      await mount(tester, marked());

      await tester.tapAt(at(tester, 120, 12));
      await tester.pump(const Duration(milliseconds: 500));
      expect(heard, ['select 2']);

      heard.clear();
      await tester.tapAt(at(tester, 120, 42));
      await tester.pump(const Duration(milliseconds: 500));
      expect(heard, isEmpty);

      heard.clear();
      await tester.tapAt(at(tester, 120, 42));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(at(tester, 120, 42));
      await tester.pump(const Duration(milliseconds: 500));
      expect(heard, contains('open A 2'));
      expect(heard.where((said) => said.startsWith('begin')), isEmpty);

      heard.clear();
      await tester.dragFrom(at(tester, 120, 12), const Offset(96, 0));
      await tester.pumpAndSettle();
      expect(heard.where((said) => said.startsWith('begin')), isEmpty);
    });
  });
}

/// What the painter of the marker keyed [key] lays, at the size it is
/// mounted at.
_RibbonSpy _laidUnder(WidgetTester tester, String key) {
  final paint = find
      .descendant(
        of: find.byKey(ValueKey<String>(key)),
        matching: find.byWidgetPredicate(
          (widget) => widget is CustomPaint && widget.painter != null,
        ),
      )
      .first;
  final spy = _RibbonSpy();
  tester.widget<CustomPaint>(paint).painter!.paint(spy, tester.getSize(paint));
  return spy;
}

/// The shapes a painter clips to and lays, and the colour it lays each in.
class _RibbonSpy implements Canvas {
  final clips = <RRect>[];
  final paths = <Path>[];
  /// As 32-bit ARGB: a paint holds its colour in single precision.
  final colors = <int>[];

  @override
  void clipRRect(RRect rrect, {bool doAntiAlias = true}) => clips.add(rrect);

  @override
  void drawPath(Path path, Paint paint) {
    paths.add(path);
    colors.add(paint.color.toARGB32());
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
