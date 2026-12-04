/// 🚨THE 30-SECOND DEFAULT IS NOT THIS FILE'S BOUND (2026-09-16).
///
/// These cases raster tiles for real and wait for the landing off-frame.
/// Alone they are slow but green; under load — another lane gating on the
/// same machine — they cross the test package's DEFAULT 30s and die with a
/// bare `TimeoutException` that says nothing about what was being waited
/// for. Three landings lost a cycle to that in one evening (i22a, f95,
/// f101), each time with the product perfectly green on the re-run.
///
/// ⛔This is not 「상한을 올려 숨긴다」. The default was never chosen for a
/// rasterising test; the real bound is stated here, and the COST itself —
/// 4m27s for three cases, measured — stays open as its own round
/// (`tile-count-timeout-under-load`).
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/ui/timeline/timeline_grid_tile_picture.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/timeline_coverage.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/ui/timeline/timeline_cell_exposure_state.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_window.dart';
import 'package:anicel/src/ui/text/laid_out_glyph.dart';
import 'package:anicel/src/ui/timeline/timeline_grid_tile_store.dart';
import 'package:anicel/src/ui/timeline/timeline_row_cells_painter.dart';
import 'package:anicel/src/ui/timeline/timeline_row_run_labels_painter.dart';

import '../../helpers/a_word_that_waits.dart';
import '../../helpers/poll_until.dart';
import 'timeline_frame_geometry_probe.dart';
import '../../helpers/cel_of.dart' show celNamed;

/// 🗣️F-96 (유저 2026-09-12): 「프레임 블록의 텍스트, 프레임 이름은 해당 칸에
/// 존재하는데 왼쪽정렬? 그니까 텍스트 길어지면 해당 칸에서 좌우로 늘어나는데,
/// 그게아니라 해당 칸에서 오른쪽으로 늘어나도록. 그리고 코마 텍스트는 오른쪽에
/// 있는거니까 오른쪽정렬. 해당 칸에서 왼쪽으로 늘어나도록. 결과적으로 텍스트가
/// 길어져도 해당 블록에서 보이게 하고싶음이 목적」.
///
/// A block's name starts at its cell and grows on into the block; its length
/// ends at its last cell and grows back into it — on every pass that draws
/// them: the classic foreground, a painted window that begins after the name,
/// the baked tile after the name's own, and the storyboard panel's comma.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(openAppGpuEngine);
  readTheEnginesFacesFirst();

  const cell = 24.0;
  const crossExtent = 28.0;
  const longName = 'A-123456789';

  TimelineCellExposureState stateFor(Layer layer, int frameIndex) {
    if (layer.timeline[frameIndex]?.isDrawing ?? false) {
      return TimelineCellExposureState.drawingStart;
    }
    if (coveringDrawingBlockAt(layer.timeline, frameIndex) != null) {
      return TimelineCellExposureState.held;
    }
    return TimelineCellExposureState.uncovered;
  }

  // A four-cell block from [start], named wider than its first cell.
  Layer blockFrom(int start) => Layer(
    id: const LayerId('layer-a'),
    name: 'A',
    frames: [Frame(id: const FrameId('f1'), duration: 1)],
    timeline: {
      start: const TimelineExposure.drawing(FrameId('f1'), length: 4),
    },
  );
  final layer = blockFrom(2);

  // Cells to a span, and so to a tile (`timelineFrameWindowSpanFor`).
  final span = timelineFrameWindowSpanFor(cell);

  TimelineRowCellsPainter cellsPainter({
    TimelineGridTileStore? store,
    ValueNotifier<int>? bucket,
    double viewport = 0,
    int start = 2,
    TextStyle style = const TextStyle(fontSize: 11),
    String name = longName,
  }) => TimelineRowCellsPainter(
    layer: blockFrom(start),
    geometry: testFrameGeometry(
      viewExtentPx: viewport,
      frameCellExtent: cell,
      frameEndIndexExclusive: 3 * span,
    ),
    crossAxisExtent: crossExtent,
    exposureStateForLayer: stateFor,
    celForLayer: (_, frameIndex) =>
        celNamed(frameIndex == start ? name : null),
    colorScheme: const ColorScheme.dark(),
    baseTextStyle: style,
    tileStore: store,
    substrateGeneration: 'g1',
    windowBucket: bucket,
  );

  /// The name's laid-out width, through the painter's own style.
  double nameWidth(TimelineRowCellsPainter painter, {int start = 2}) {
    final model = painter.cellModelAt(start);
    return laidOutGlyph(model.glyph, painter.glyphStyleFor(model))
        .width;
  }

  /// The two roads a tile's word is baked by
  /// (a-grid-row-paints-its-cells-on-a-canvas-beside-its-tiles-Q3 · Q5):
  /// the engine's, in the paint that asks — and Flutter's, landing after
  /// it, for a word the engine is not handed: a font feature is one such
  /// (`EngineWord`), and leaves the letters as they are.
  ///
  /// Each sets its word in a letter of its own: the store keeps a word's
  /// bake by what shapes it, not by the road it took, and for as long as the
  /// process lives — one road would read the other's.
  const roads = <_Road>[
    (name: 'the engine, in its ask', inTheAsk: true, letter: 'A', style:
        TextStyle(fontSize: 11)),
    (name: 'Flutter, landing after it', inTheAsk: false, letter: 'H', style:
        TextStyle(fontSize: 11, fontFeatures: [FontFeature.tabularFigures()])),
  ];

  /// [ask]'s tile once its word is baked by [road]: at the ask on the
  /// engine's, and only after a landing on Flutter's.
  Future<TimelineGridTilePicture> bakedBy(
    _Road road,
    TimelineGridTilePicture? Function() ask,
  ) async {
    if (road.inTheAsk) {
      return ask() ?? fail('fixture: baked in its ask');
    }
    var landings = 0;
    void count() => landings += 1;
    final revision = TimelineGridTileStore.instance.revision
      ..addListener(count);
    addTearDown(() => revision.removeListener(count));
    expect(ask(), isNull, reason: 'fixture: the store starts cold');
    await pollUntil(() => landings > 0);
    return ask() ?? fail('fixture: the tile landed');
  }

  test('a name wider than its cell starts at the cell and grows into its '
      'block', () {
    final painter = cellsPainter();
    expect(painter.cellModelAt(2).glyph, longName, reason: 'fixture');
    expect(nameWidth(painter), greaterThan(cell), reason: 'fixture');
    final spy = _Spy();
    painter.paint(spy, const Size(cell * 40, crossExtent));
    // In frame order: the X opening the empty run at 0, then the name.
    expect(spy.texts.length, greaterThanOrEqualTo(2), reason: 'fixture');
    expect(
      spy.texts[1].dx,
      closeTo(painter.cellRectFor(2).left, 0.5),
      reason: 'the name starts at its own cell instead of spilling back '
          'over the cells before its block',
    );
    // B (유저 2026-09-24): 「이름은 블록안에서만」 — and it ends inside it.
    expect(
      spy.boxes[1].right,
      lessThanOrEqualTo(painter.cellRectFor(6).left + 0.5),
      reason: 'the name stops at its block\'s end instead of running on '
          'over the cells after it',
    );
  });

  test('a name that starts before the painted window still shows the part '
      'that grows into it', () {
    final bucket = ValueNotifier<int>(1);
    addTearDown(bucket.dispose);
    // A cell before the second span's window, which its overscan opens two
    // cells early.
    final start = span - 3;
    final painter = cellsPainter(bucket: bucket, viewport: 96, start: start);
    final window = painter.visibleFrameWindow();
    expect(window.startIndex, greaterThan(start), reason: 'fixture');
    expect(
      painter.cellRectFor(start).left + nameWidth(painter, start: start),
      greaterThan(painter.cellRectFor(window.startIndex).left),
      reason: 'fixture: the name reaches into the window',
    );
    final spy = _Spy();
    painter.paint(spy, Size(cell * 3 * span, crossExtent));
    expect(
      spy.texts.map((offset) => offset.dx),
      anyElement(closeTo(painter.cellRectFor(start).left, 0.5)),
      reason: 'the window lays the word that grows into it',
    );
  });

  Future<void> growsPastItsTile(_Road road) async {
    final store = TimelineGridTileStore.instance..clear();
    addTearDown(store.clear);
    // Two cells before a tile's end: the name lives in [0, span) and runs
    // on through [span, 2 * span).
    final start = span - 2;
    final painter = cellsPainter(
      store: store,
      start: start,
      style: road.style,
      name: '${road.letter}${longName.substring(1)}',
    );

    TimelineGridTilePicture? nextTile() => store.tileFor(
      painter: painter,
      spanStartIndex: span,
      spanEndIndexExclusive: 2 * span,
      devicePixelRatio: 1.0,
    );
    expect(
      painter.cellRectFor(start).left + nameWidth(painter, start: start),
      greaterThan(painter.cellRectFor(span).left + 22),
      reason: 'fixture: the name covers the first cell of the next tile',
    );
    final image = await bakedBy(road, nextTile);
    final bytes = image.picture.read();
    int sumAt(int x, int y) {
      final i = (y * image.width + x) * 4;
      return bytes[i] + bytes[i + 1] + bytes[i + 2];
    }

    // The tile's first frame is a held cell of the block: paper, with a
    // seam at each end. Between the seams and above the row's bottom seam,
    // only the name can put ink on it (the X of the empty run sits two
    // frames on).
    final paper = sumAt(12, 25);
    var inked = 0;
    for (var y = 6; y < 22; y += 1) {
      for (var x = 2; x < 22; x += 1) {
        if ((sumAt(x, y) - paper).abs() > 60) {
          inked += 1;
        }
      }
    }
    expect(
      inked,
      greaterThan(4),
      reason: 'the part of the name past its own tile is baked into the '
          'next one instead of stopping at the tile edge',
    );
  }

  for (final road in roads) {
    test(
      'a name that grows past its tile is baked into the next tile too — '
      'by ${road.name}',
      () => growsPastItsTile(road),
    );
  }

  /// B (유저 2026-09-24): a name longer than its BLOCK narrows into it — and
  /// the baked tile must narrow it too, not bake it wide and let the glyph's
  /// own box cut it off (what the classic pass and the tile would then show
  /// is a whole name and half a name).
  Future<void> narrowsEveryLetter(_Road road) async {
    final store = TimelineGridTileStore.instance..clear();
    addTearDown(store.clear);
    // Four letters with gaps between them, in a TWO-cell block: 7 em-wide
    // glyphs (the test face) at 11px against 48px of block.
    final gapped = List.filled(4, road.letter).join(' ');
    final short = Layer(
      id: const LayerId('layer-short'),
      name: 'S',
      frames: [Frame(id: const FrameId('s1'), duration: 1)],
      timeline: {0: const TimelineExposure.drawing(FrameId('s1'), length: 2)},
    );
    final painter = TimelineRowCellsPainter(
      layer: short,
      geometry: testFrameGeometry(
        frameCellExtent: cell,
        frameEndIndexExclusive: 40,
      ),
      crossAxisExtent: crossExtent,
      exposureStateForLayer: stateFor,
      celForLayer: (_, frameIndex) => celNamed(frameIndex == 0 ? gapped : null),
      colorScheme: const ColorScheme.dark(),
      baseTextStyle: road.style,
      tileStore: store,
      substrateGeneration: 'g-short',
    );
    final model = painter.cellModelAt(0);
    final natural = laidOutGlyph(
      model.glyph,
      painter.glyphStyleFor(model),
    ).size;
    expect(natural.width, greaterThan(2 * cell), reason: 'fixture');
    TimelineGridTilePicture? tile() => store.tileFor(
      painter: painter,
      spanStartIndex: 0,
      spanEndIndexExclusive: 4,
      devicePixelRatio: 1.0,
    );
    final image = await bakedBy(road, tile);
    final bytes = image.picture.read();
    int sumAt(int x, int y) {
      final i = (y * image.width + x) * 4;
      return bytes[i] + bytes[i + 1] + bytes[i + 2];
    }

    // Across the block (x 0-47), where the word's band holds ink: one run
    // per letter. A letter is not its advance — the narrowing shows in how
    // far apart they start.
    final layout = painter.cellWordSetFor(
      0,
      model.glyph,
      painter.glyphStyleFor(model),
    );
    final tight = laidOutGlyph(
      model.glyph,
      painter.glyphStyleFor(model),
      tightening: layout.tightening,
    );
    double leftOf(int at) => tight
        .getBoxesForSelection(
          TextSelection(baseOffset: at, extentOffset: at + 1),
        )
        .single
        .left;
    final top = layout.origin.dy.floor();
    final bottom = (layout.origin.dy + natural.height * layout.fit.y).ceil();
    final paper = sumAt(24, 25);
    bool inked(int x) => [
      for (var y = top; y < bottom; y += 1) y,
    ].any((y) => (sumAt(x, y) - paper).abs() > 60);
    final starts = <int>[];
    var inRun = false;
    for (var x = 1; x < 2 * cell - 1; x += 1) {
      final ink = inked(x);
      if (ink && !inRun) {
        starts.add(x);
      }
      inRun = ink;
    }
    expect(
      starts,
      hasLength(4),
      reason: 'all four letters are in the tile, inside the block — a name '
          'baked wide shows the first two or three and is cut off',
    );
    // The second and third: the first is cut by the scan's edge.
    expect(
      starts[2] - starts[1],
      closeTo((leftOf(4) - leftOf(2)) * layout.fit.x, 1),
      reason: 'narrowed as the classic pass narrows it — its gaps set '
          '(${layout.tightening}), then fit ${layout.fit.x}',
    );
  }

  for (final road in roads) {
    test(
      'a name longer than its block is BAKED narrowed, every letter of it '
      '— by ${road.name}',
      () => narrowsEveryLetter(road),
    );
  }

  test('a length wider than its last cell ends at that cell and grows back '
      'into the block', () {
    const smallCell = 12.0;
    final painter = TimelineRowRunLabelsPainter(
      baseTextStyle: const TextStyle(fontSize: 14),
      layer: layer,
      geometry: testFrameGeometry(
        frameCellExtent: smallCell,
        frameEndIndexExclusive: 40,
      ),
      crossAxisExtent: crossExtent,
      showSeconds: true,
      countingBase: 24,
    );
    final label = painter.runLabels().single;
    final width = laidOutGlyph(label.text, painter.labelStyle).width;
    expect(width, greaterThan(smallCell), reason: 'fixture');
    final spy = _Spy();
    painter.paintWords(spy, const Size(smallCell * 40, crossExtent));
    const blockEnd = smallCell * 6;
    expect(
      spy.texts.single.dx + width,
      closeTo(blockEnd, 0.001),
      reason: 'the length ends at its last cell instead of running past '
          'the block it counts',
    );
  });

  // ↩️The storyboard's cut block printed each panel's comma itself, and this
  // pin held that second printer to the law — `timelineBlockWordLayout`,
  // growing back toward the block's start, as the run label does. The panels
  // are the conte row's blocks now (I-73, 2026-10-08) and their lengths are
  // that row's own run labels: the law's first reader, with no second
  // printer left to be asked to follow it.
  test('the storyboard panel\'s comma IS the row\'s run label', () {
    expect(
      File('lib/src/ui/storyboard_cut_blocks_painter.dart').readAsStringSync(),
      isNot(contains('lastCellCentre - glyph.width / 2')),
      reason: 'no comma is centred on its last cell by hand',
    );
    expect(
      File(
        'lib/src/ui/storyboard/storyboard_conte_row.dart',
      ).readAsStringSync(),
      contains(RegExp(r'_runLabels\(\s*context,\s*shown\b')),
      reason: 'the conte row prints its panels\' lengths the way every row '
          'prints a run\'s',
    );
  });
}

/// Records the box each paragraph is PAINTED in, following the transforms —
/// a word narrowed into its block (B) is drawn at the origin of a scaled
/// canvas, so its offset alone says nothing about where it lands.
class _Spy implements Canvas {
  final boxes = <Rect>[];
  final _saved = <Matrix4>[];
  var _transform = Matrix4.identity();

  List<Offset> get texts => [for (final box in boxes) box.topLeft];

  @override
  void save() => _saved.add(_transform.clone());

  @override
  void restore() => _transform = _saved.removeLast();

  @override
  void translate(double dx, double dy) =>
      _transform = _transform.multiplied(Matrix4.translationValues(dx, dy, 0));

  @override
  void scale(double sx, [double? sy]) => _transform = _transform.multiplied(
    Matrix4.diagonal3Values(sx, sy ?? sx, 1),
  );

  @override
  void drawParagraph(ui.Paragraph paragraph, Offset offset) => boxes.add(
    MatrixUtils.transformRect(
      _transform,
      offset & Size(paragraph.maxIntrinsicWidth, paragraph.height),
    ),
  );

  @override
  int getSaveCount() => _saved.length + 1;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// A road a tile's word is baked by, and the type that sends it there.
typedef _Road = ({
  String name,
  bool inTheAsk,
  String letter,
  TextStyle style,
});
