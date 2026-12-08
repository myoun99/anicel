import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderObject, TextureLayer;
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/timeline_coverage.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/screen_texture.dart';
import 'package:anicel/src/ui/engine_screen_texture.dart';
import 'package:anicel/src/ui/timeline/timeline_cell_exposure_state.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_coordinate_policy.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_geometry.dart';
import 'package:anicel/src/ui/timeline/timeline_grid_screen.dart';
import 'package:anicel/src/ui/timeline/timeline_grid_tile_ops.dart';
import 'package:anicel/src/ui/timeline/timeline_grid_tile_picture.dart';
import 'package:anicel/src/ui/timeline/timeline_grid_tile_store.dart';
import 'package:anicel/src/ui/timeline/timeline_row_cells_painter.dart';
import 'package:anicel/src/ui/timeline/timeline_zoom_limits.dart';

import '../../helpers/a_shown_surface.dart';
import '../../helpers/due_timers.dart';
import '../../helpers/settle_async.dart';

/// 🗣️F-658 (유저 2026-12-08: 「콘티패널 줌 조작할때 낮은줌에서 특히 느리고 …
/// 줌도 더 확실하게 극한으로 성능 좋게」), and zoom-step-lays-out-five-times-
/// the-07-25-count-Q1 (유저 2026-10-30: 「줌이 멈출 때까지 늘린 옛 타일만
/// 보여 준다」) carried to the grid's screen (관제 12-08 17:4x): while a zoom
/// is under way the screen lays nothing, its frame up shown stretched to
/// the frames as they stand about frame 0; a row draws itself only what
/// that does not show — the edges a step out leaves bare; past twice the
/// frames the frame up was laid at, and once the zoom stops, it lays.
///
/// ⓒ (관제 12-08 18:0x): at every step — out, in, and under a pixel's cell
/// — ⑴ a tile is up only where its ends, stretched, stand within a pixel
/// of where the frame law lays them, ⑵ a block's edge stands within the
/// law's own rounding of its boundary, (r + 1) / 2 at a ratio r, and none
/// at all under a pixel's cell.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(openAppGpuEngine);

  final store = TimelineGridTileStore.instance;
  final opener = debugOpenEngineScreen;
  final surfaces = <GpuSurface>[];

  /// One a lay presented to be up in its frame — the screen laid.
  final lays = <Duration>[];

  /// Whether a lay's GPU work is done within its bound; and, where it is
  /// not, each lay's done held on a gate of its own.
  var within = true;
  final gates = <Completer<GpuWaited?>>[];

  late DueTimers stops;
  late Timer Function(Duration, void Function()) zoomTimer;

  setUp(() {
    store.clear();
    lays.clear();
    gates.clear();
    within = true;
    stops = DueTimers();
    zoomTimer = store.debugZoomTimer;
    store.debugZoomTimer = stops.arm;
    debugOpenEngineScreen = (_, width, height) async {
      final surface = shownSurfaceOf(width, height);
      surfaces.add(surface);
      return ScreenTexture.debugOnSurface(
        surface,
        done: () {
          if (within) {
            return Future.value();
          }
          gates.add(Completer<GpuWaited?>());
          return gates.last.future;
        },
        doneWithin: (bound) {
          lays.add(bound);
          return within;
        },
      );
    };
  });
  tearDown(() {
    debugOpenEngineScreen = opener;
    store.debugZoomTimer = zoomTimer;
    store.clear();
    for (final gate in gates) {
      if (!gate.isCompleted) {
        gate.complete();
      }
    }
    for (final surface in surfaces) {
      surface.free();
    }
    surfaces.clear();
  });

  /// A view 600 × 100, two of its pixels a logical one.
  void aView(WidgetTester tester) {
    tester.view
      ..physicalSize = const Size(1200, 200)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
  }

  /// A grid as big as the view, of one row of [painter], 10 in from its
  /// left edge — where its frame 0 stands on the screen's box.
  Widget aGrid(CustomPainter painter, {double across = 28}) => Directionality(
    textDirection: TextDirection.ltr,
    child: TimelineGridScreenHost(
      child: Stack(
        children: [
          Positioned(
            left: _zero,
            top: 20,
            width: 2400,
            height: across,
            child: TimelineGridScreenSlot(child: CustomPaint(painter: painter)),
          ),
        ],
      ),
    ),
  );

  TextureLayer shown(WidgetTester tester) =>
      tester.layers.whereType<TextureLayer>().single;

  RenderObject slotOf(WidgetTester tester) =>
      tester.renderObject(find.byType(TimelineGridScreenSlot));

  group('a row of cells on its store', () {
    TimelineCellExposureState stateFor(Layer layer, int frameIndex) {
      if (layer.timeline[frameIndex]?.isDrawing ?? false) {
        return TimelineCellExposureState.drawingStart;
      }
      if (coveringDrawingBlockAt(layer.timeline, frameIndex) != null) {
        return TimelineCellExposureState.held;
      }
      return TimelineCellExposureState.uncovered;
    }

    // Blocks of every length a cut has, edge to edge, over 40 frames.
    const starts = [0, 3, 4, 9, 12, 17, 20, 26, 27, 33];
    final layer = Layer(
      id: const LayerId('zoom-stretch'),
      name: 'Z',
      frames: [
        for (var at = 0; at < starts.length; at += 1)
          Frame(id: FrameId('f$at'), duration: 1),
      ],
      timeline: {
        for (var at = 0; at < starts.length; at += 1)
          starts[at]: TimelineExposure.drawing(
            FrameId('f$at'),
            length: (at + 1 < starts.length ? starts[at + 1] : 40) - starts[at],
          ),
      },
    );

    TimelineFrameGeometry framesAt(double extent) => TimelineFrameGeometry(
      frameCellExtent: extent,
      frameStartIndex: 0,
      frameEndIndexExclusive: 40,
    );

    /// The row at [extent], its geometry its own to step.
    (TimelineRowCellsPainter, TimelineFrameGeometryHandle) aRow(
      double extent,
    ) {
      final geometry = TimelineFrameGeometryHandle(framesAt(extent));
      addTearDown(geometry.dispose);
      return (
        TimelineRowCellsPainter(
          layer: layer,
          geometry: geometry,
          crossAxisExtent: 28,
          exposureStateForLayer: stateFor,
          colorScheme: const ColorScheme.dark(),
          baseTextStyle: const TextStyle(fontSize: 11),
          tileStore: store,
          substrateGeneration: 'zoom-stretch',
        ),
        geometry,
      );
    }

    /// The row laid at [extent], its frame up shown as laid.
    Future<(TimelineFrameGeometryHandle, Rect)> laidAt(
      WidgetTester tester,
      double extent,
    ) async {
      aView(tester);
      final (row, geometry) = aRow(extent);
      await tester.pumpWidget(aGrid(row));
      expect(
        await settleAsync(tester, () async {
          await tester.pump();
          return lays.isNotEmpty && !store.debugBusy;
        }),
        isTrue,
        reason: '⛔premise: the row laid on the screen',
      );
      await tester.pump();
      expect(
        TimelineGridScreenSlot.debugShowsWhatItDrewItself(slotOf(tester)),
        isFalse,
        reason: '⛔premise: the frame up shows it all',
      );
      return (geometry, shown(tester).rect);
    }

    // The zoom's own steps: out and in at 250%, and out under a pixel's
    // cell — 6% to 5%.
    final cases = <(String, double, bool)>[
      ('out', TimelineZoomLimits.atPercent(250), false),
      ('in', TimelineZoomLimits.atPercent(250), true),
      (
        'in, from a cell of no whole pixels',
        TimelineZoomLimits.atPercent(139),
        true,
      ),
      ('out under a pixel\'s cell', TimelineZoomLimits.atPercent(6), false),
    ];
    for (final (what, from, zoomIn) in cases) {
      testWidgets('🚨a step $what lays nothing and shows the frame up stretched '
          'about frame 0, a block\'s edge within the frame law\'s rounding of '
          'its boundary (ⓒ ⑵)', (tester) async {
        final (geometry, laid) = await laidAt(tester, from);
        final layers = lays.length;
        final to = TimelineZoomLimits.stepped(
          from,
          zoomIn: zoomIn,
          framesPerSecond: 24,
        );
        expect(to, isNot(from), reason: '⛔premise: a step');

        geometry.value = framesAt(to);
        await tester.pump();

        expect(
          store.zoomUnderWay,
          isTrue,
          reason: '⛔premise: what the step stretched waits for the stop',
        );
        expect(lays.length, layers, reason: '🚨the screen laid nothing');
        final ratio = to / from;
        final at = shown(tester).rect;
        expect(at.top, laid.top, reason: 'stretched along the frames alone');
        expect(at.bottom, laid.bottom);
        // Where the scene shows a point the frame up was laid at.
        double stretched(double x) => _zero + (x - _zero) * ratio;
        expect(at.left, moreOrLessEquals(stretched(laid.left)));
        expect(
          at.right,
          moreOrLessEquals(stretched(laid.right)),
          reason: '🚨about frame 0: where no rounding stands',
        );
        final bound = from >= 1 && to >= 1 ? (ratio + 1) / 2 : 1e-9;
        for (var frame = 0; frame <= 40; frame += 1) {
          final edge = _zero + timelineFrameEdge(frame, to);
          expect(
            (stretched(_zero + timelineFrameEdge(frame, from)) - edge).abs(),
            lessThanOrEqualTo(bound),
            reason: 'ⓒ ⑵ frame $frame\'s boundary, $from → $to',
          );
        }
      });
    }

    testWidgets('🚨a step in from cells of whole pixels has every tile up — '
        'the row draws none of its cells itself', (tester) async {
      final from = TimelineZoomLimits.atPercent(250);
      expect(from, 24, reason: '⛔premise: a cell of whole pixels');
      final (geometry, _) = await laidAt(tester, from);

      geometry.value = framesAt(
        TimelineZoomLimits.stepped(from, zoomIn: true, framesPerSecond: 24),
      );
      await tester.pump();

      expect(
        TimelineGridScreenSlot.debugShowsWhatItDrewItself(slotOf(tester)),
        isFalse,
        reason: '🚨the frame up, stretched, shows all it lays',
      );
      expect(TimelineGridScreenHost.debugShownOnly(shown(tester)), isNull);
    });

    testWidgets('a zoom of steps lays nothing till it stops — then lays once '
        'its tiles land, the frame up as laid', (tester) async {
      final from = TimelineZoomLimits.atPercent(250);
      final (geometry, laid) = await laidAt(tester, from);
      final layers = lays.length;

      var extent = from;
      for (var step = 0; step < 3; step += 1) {
        extent = TimelineZoomLimits.stepped(
          extent,
          zoomIn: false,
          framesPerSecond: 24,
        );
        geometry.value = framesAt(extent);
        await tester.pump();
      }
      expect(lays.length, layers, reason: 'nothing laid while it zooms');
      expect(extent / from, greaterThan(0.5), reason: '⛔premise: in band');

      stops.armed.last.fire();
      expect(
        await settleAsync(tester, () async {
          await tester.pump();
          return lays.length > layers && !store.debugBusy;
        }),
        isTrue,
        reason: 'stopped, its tiles landed and laid',
      );
      await tester.pump();
      expect(store.zoomUnderWay, isFalse);
      expect(
        shown(tester).rect,
        laid,
        reason: 'the frame up laid at the frames as they stand: as laid',
      );
    });

    // Each step within the band of the one before, the zoom under way all
    // the while: the step that takes the frames past twice those the frame
    // up was laid at is the screen's to tell — its store stood in for every
    // step before it.
    testWidgets('🚨the step of a zoom that takes it past twice the frames the '
        'frame up was laid at lays in that frame (ⓐ, 10-30\'s band)', (
      tester,
    ) async {
      final from = TimelineZoomLimits.atPercent(250);
      final (geometry, _) = await laidAt(tester, from);
      final layers = lays.length;

      var extent = from;
      while (true) {
        final to = TimelineZoomLimits.stepped(
          extent,
          zoomIn: false,
          framesPerSecond: 24,
        );
        geometry.value = framesAt(to);
        await tester.pump();
        expect(store.zoomUnderWay, isTrue, reason: '⛔premise: under way');
        extent = to;
        if (extent / from < 0.5) {
          break;
        }
        expect(lays.length, layers, reason: '⛔premise: in band, none laid');
      }

      expect(lays.length, greaterThan(layers), reason: 'laid in that frame');
    });
  });

  group('a row that lays tiles by its frames', () {
    late TimelineGridTilePicture first;
    late TimelineGridTilePicture second;

    /// A tile on [engine], 120 × 20, one colour.
    TimelineGridTilePicture tileOn(GpuEngine engine, Color color) {
      final batch = GpuGridBatch(engine);
      final ops = TimelineGridTileOpWriter()
        ..fillRect(0, 0, 120, 20, timelineGridPackRgba(color));
      final picture = batch.picture(120, 20)!;
      batch
        ..draw(picture, ops.build())
        ..flush()
        ..free();
      return TimelineGridTilePicture(picture);
    }

    setUpAll(() async {
      final engine = await openAppGpuEngine();
      first = tileOn(engine, const Color(0xFFFF0000));
      second = tileOn(engine, const Color(0xFF00FF00));
    });
    tearDownAll(() {
      first.letGo();
      second.letGo();
    });

    /// The row of [spans] — one tile each — laid at [extent], its frame up
    /// shown as laid, and every lay after held on the GPU.
    Future<(_FramedRow, Rect)> laidAt(
      WidgetTester tester,
      double extent,
      List<(int, int)> spans,
    ) async {
      aView(tester);
      final row = _FramedRow([
        for (var at = 0; at < spans.length; at += 1)
          (picture: at.isEven ? first : second, span: spans[at]),
      ])..extent = extent;
      await tester.pumpWidget(aGrid(row, across: 10));
      await tester.pump();
      await tester.pump();
      expect(lays, isNotEmpty, reason: '⛔premise: the row laid');
      expect(row.answers, isNotEmpty);
      within = false;
      return (row, shown(tester).rect);
    }

    for (final (past, up) in [(0.9, true), (1.1, false)]) {
      testWidgets('🚨a tile whose end, stretched, stands ${past}px from where '
          'the row lays it is ${up ? '' : 'not '}up (ⓒ ⑴)', (tester) async {
        final (row, _) = await laidAt(tester, 24, [(0, 10)]);

        row.step(12, past: past);
        await tester.pump();

        expect(gates, isNotEmpty, reason: '⛔premise: the lay is not up');
        expect(row.answers.last, up);
        expect(
          TimelineGridScreenSlot.debugShowsWhatItDrewItself(slotOf(tester)),
          !up,
        );
      });
    }

    testWidgets('🚨a step out draws itself the tile at the edge the frame up, '
        'stretched, leaves bare — and that alone', (tester) async {
      final (row, laid) = await laidAt(tester, 24, [(0, 10), (10, 30)]);

      row.step(12);
      await tester.pump();

      final at = shown(tester).rect;
      expect(at.right, lessThan(_zero + 30 * 12), reason: '⛔premise: bare');
      expect(at.right, greaterThan(_zero + 10 * 12), reason: '⛔premise');
      expect(at.width, moreOrLessEquals(laid.width / 2));
      expect(row.answers.sublist(row.answers.length - 2), [true, false]);
      final only = TimelineGridScreenHost.debugShownOnly(shown(tester));
      expect(only, isNotNull, reason: 'cut out under the tile it draws');
      expect(
        only!.contains(const Offset(_zero + 60, 25)),
        isTrue,
        reason: 'the tile it does not draw: the frame up',
      );
      expect(only.contains(const Offset(_zero + 200, 25)), isFalse);
    });
  });
}

/// Where frame 0 stands on the screen's box.
const double _zero = 10;

/// A row that lays one tile over each of its spans' frames where the frame
/// law lays them at [extent] — the far end of each [past] that further —
/// and says where its frames stand.
class _FramedRow extends CustomPainter {
  _FramedRow(List<({TimelineGridTilePicture picture, (int, int) span})> tiles)
    : this._(tiles, ValueNotifier(0));

  _FramedRow._(this.tiles, ValueNotifier<int> changed)
    : _changed = changed,
      super(repaint: changed);

  final List<({TimelineGridTilePicture picture, (int, int) span})> tiles;
  final ValueNotifier<int> _changed;

  double extent = 24;
  double past = 0;

  /// What each lay answered: whether the frame up showed it.
  final answers = <bool>[];

  void step(double to, {double past = 0}) {
    extent = to;
    this.past = past;
    _changed.value += 1;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final laying = TimelineGridScreenSlot.laying;
    if (laying == null) {
      return;
    }
    laying.framesStand((axis: Axis.horizontal, zero: 0, extent: extent));
    for (final (:picture, span: (from, to)) in tiles) {
      final up = laying.lay((
        picture: picture,
        from: const Rect.fromLTWH(0, 0, 120, 20),
        onto: Rect.fromLTRB(
          timelineFrameEdge(from, extent),
          0,
          timelineFrameEdge(to, extent) + past,
          size.height,
        ),
      ));
      answers.add(up);
      TimelineGridScreenSlot.drawItselfWhere(up, canvas, (canvas) {});
    }
  }

  @override
  bool shouldRepaint(_FramedRow oldDelegate) => false;
}
