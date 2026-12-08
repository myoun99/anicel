/// The tile case rasters for real and waits for the landing, which under a
/// loaded machine crosses the test package's default 30s — see the head of
/// `timeline_grid_tile_store_test.dart` for the bound and the open round.
@Timeout(Duration(minutes: 3))
library;

import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/ui/timeline/timeline_cel_content_source.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_geometry.dart';
import 'package:anicel/src/ui/timeline/timeline_grid_tile_picture.dart';
import 'package:anicel/src/ui/timeline/timeline_grid_tile_store.dart';
import 'package:anicel/src/ui/timeline/timeline_row_cells_painter.dart';
import 'package:anicel/src/ui/timeline/timeline_row_edit_chrome.dart'
    show
        TimelineRowChromeResolver,
        TimelineRowEditChromePainter,
        TimelineRowPaperGrips;
import 'package:anicel/src/ui/timeline/timeline_row_run_labels_painter.dart';

import '../../helpers/a_word_that_waits.dart';
import '../../helpers/exposure_of.dart';
import 'tile_store_idle.dart';
import 'timeline_frame_geometry_probe.dart';
import '../../helpers/cel_of.dart' show celNamed;

/// I-22 ③: A ROW READS EACH CELL ONCE.
///
/// A zoom past the reach of the stale tiles repaints every row the classic
/// way, and the frame after it costs what that pass reads (~190ms at
/// 0.8px/frame, debug). A cell's model asks its own exposure and both its
/// neighbours', the models beside it ask them again, a word's room walks
/// them once more, and a frame line asked a whole model of its own cell —
/// so a cell's state was read several times a pass, each read a search of
/// the layer's blocks. The tile a span bakes read its paper in one pass and
/// its ink outside any.
///
/// 🗣️F-658-Q3 (유저 2026-12-08 「칸마다 진짜 그림을 빠르게 — 구조로」): and
/// once for as long as its painter stands, not once a pass. A zoom step
/// repaints a kept painter (R28 #4), and nothing a cell is reads the zoom —
/// ↩️once a pass, every step read every cell of every row again for the
/// tiles it bakes at the new size (🔬the conte view on this Surface, 12-09:
/// 3.6% of the main isolate's step for the models, 2.9% for what the cels
/// hold).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(openAppGpuEngine);

  /// Blocks of several lengths from frame 0, each named, then empty frames.
  Layer rowLayer({List<int> lengths = const [3, 7, 2, 12, 5]}) {
    final timeline = <int, TimelineExposure>{};
    var start = 0;
    for (final length in lengths) {
      timeline[start] = TimelineExposure.drawing(
        const FrameId('f'),
        length: length,
      );
      start += length;
    }
    return Layer(
      id: const LayerId('row'),
      name: 'row',
      frames: [Frame(id: const FrameId('f'), duration: 1)],
      timeline: timeline,
    );
  }

  /// A row whose exposure resolver counts what it is asked, frame by frame.
  ({TimelineRowCellsPainter painter, Map<int, int> asked}) countedRow(
    Layer layer, {
    required double cellExtent,
    required int frames,
    TimelineGridTileStore? tileStore,
    bool blockFrameLines = false,
    String word = 'ABCD',
    ValueNotifier<TimelineFrameGeometry>? geometry,
    TimelineCelContentSource? celContent,
    void Function(int frame)? onCel,
  }) {
    final asked = <int, int>{};
    return (
      painter: TimelineRowCellsPainter(
        layer: layer,
        geometry:
            geometry ??
            testFrameGeometry(
              frameCellExtent: cellExtent,
              frameEndIndexExclusive: frames,
            ),
        celContent: celContent,
        crossAxisExtent: 28,
        exposureStateForLayer: (layer, frame) {
          asked[frame] = (asked[frame] ?? 0) + 1;
          return exposureOf(layer, frame);
        },
        // A word in every covered cell that starts one, wider than the
        // cell at a narrow zoom — so it grows into its block.
        celForLayer: (layer, frame) {
          onCel?.call(frame);
          return celNamed(word);
        },
        colorScheme: const ColorScheme.dark(),
        baseTextStyle: const TextStyle(fontSize: 11),
        tileStore: tileStore,
        substrateGeneration: tileStore == null ? '' : 'i22',
        blockFrameLines: blockFrameLines,
        framesPerSecond: 24,
      ),
      asked: asked,
    );
  }

  void paintRow(TimelineRowCellsPainter painter, int frames, double extent) {
    final recorder = ui.PictureRecorder();
    painter.paint(Canvas(recorder), Size(frames * extent, 28));
    recorder.endRecording().dispose();
  }

  test('a paint asks each cell for its exposure once — however many of its '
      'neighbours, words and lines ask about it', () {
    // 4px a frame: every word outgrows its cell and walks into its block.
    final (:painter, :asked) = countedRow(
      rowLayer(),
      cellExtent: 4,
      frames: 40,
      blockFrameLines: true,
    );
    paintRow(painter, 40, 4);

    expect(asked, isNotEmpty, reason: 'premise: the paint read the row');
    expect(
      {
        for (final MapEntry(key: frame, value: times) in asked.entries)
          if (times > 1) frame: times,
      },
      isEmpty,
      reason: 'a cell asked twice in one pass is a second search of the '
          "layer's blocks for the same answer",
    );
  });

  test('🚨what a row says to a screen reader asks each cell once too — and '
      'says what the cell\'s model says', () {
    final (:painter, :asked) = countedRow(
      rowLayer(),
      cellExtent: 4,
      frames: 40,
    );

    final said = [
      for (final node in painter.semanticsBuilder(const Size(160, 28)))
        node.properties.label,
    ];

    expect(said, isNotEmpty, reason: 'premise: the row says something');
    expect(
      {
        for (final MapEntry(key: frame, value: times) in asked.entries)
          if (times > 1) frame: times,
      },
      isEmpty,
      reason: '↩️it asked each cell for its whole model outside any pass — '
          'its block off both neighbours — for a sentence that reads its '
          'exposure: the largest cost of a cut crossing\'s frame (I-57)',
    );
    // Blocks of 3, 7, 2, 12 and 5 from frame 1: each block's first cell
    // and its hold, in ONE node (I-57-Q3 c).
    String say(int frame) => painter.cellModelAt(frame).semanticsLabel!;
    expect(said, [
      '${say(0)}, frame 1; ${say(1)}, frames 2 to 3; '
          '${say(3)}, frame 4; ${say(4)}, frames 5 to 10; '
          '${say(10)}, frame 11; ${say(11)}, frame 12; '
          '${say(12)}, frame 13; ${say(13)}, frames 14 to 24; '
          '${say(24)}, frame 25; ${say(25)}, frames 26 to 29',
    ]);
  });

  test('blocks side by side that read alike are said as blocks — a block\'s '
      'first cell never carries on the one before', () {
    // Every block is named alike: three blocks of a frame, then one of two.
    final (:painter, asked: _) = countedRow(
      rowLayer(lengths: const [1, 1, 1, 2]),
      cellExtent: 24,
      frames: 6,
    );
    final said = painter.semanticsBuilder(const Size(144, 28));
    String say(int frame) => painter.cellModelAt(frame).semanticsLabel!;
    expect(say(0), say(1), reason: 'premise: the blocks read alike');
    expect([for (final node in said) node.properties.label], [
      '${say(0)}, frame 1; ${say(1)}, frame 2; ${say(2)}, frame 3; '
          '${say(3)}, frame 4; ${say(4)}, frame 5',
    ]);
  });

  test('a frame line inside a block asks no cell of its own — its stretch '
      'answers for it', () {
    // One long block at 24px a frame, the lines on: a line at every
    // boundary the cadence draws, all of them inside the one block.
    final (:painter, :asked) = countedRow(
      rowLayer(lengths: const [120]),
      cellExtent: 24,
      frames: 120,
      blockFrameLines: true,
    );
    paintRow(painter, 120, 24);

    expect(
      asked.keys.where((frame) => frame > 3 && frame < 116),
      isEmpty,
      reason: 'only the cells about the block\'s two edges paint differently '
          'from their neighbours; every line between them stands on paper '
          'the block\'s own stretch already answered',
    );
  });

  test('a tile asks each of its cells once — its ask, and the raster after '
      'it, which asks none again', () async {
    final store = TimelineGridTileStore.instance..clear();
    addTearDown(store.clear);
    final (:painter, :asked) = countedRow(
      rowLayer(),
      cellExtent: 4,
      frames: 40,
      tileStore: store,
      blockFrameLines: true,
      // A word its tile WAITS for, whatever ran in this process before:
      // the engine sets a word of its own faces in the ask once they
      // are read — once a process — and no raster is sent off the paint
      // then. ↩️'ABCD' waited only where this file was the first to ask
      // (red in a bundle behind a file that read the faces, 11-21).
      word: 'ABCD$aLetterNoBundledFaceHas',
    );

    Map<int, int> twice() => {
      for (final MapEntry(key: frame, value: times) in asked.entries)
        if (times > 1) frame: times,
    };

    // One span, asked for directly — and the raster its word, Flutter's to
    // bake, sends off the ask.
    const span = (start: 0, end: 24);
    TimelineGridTilePicture? tile() => store.tileFor(
      painter: painter,
      spanStartIndex: span.start,
      spanEndIndexExclusive: span.end,
      devicePixelRatio: 1,
    );
    expect(tile(), isNull, reason: 'premise: its word waits for its bake');
    expect(asked, isNotEmpty, reason: 'premise: the ask read the row');
    expect(twice(), isEmpty, reason: 'the ask');
    final inksBefore = store.debugInksWritten;
    final askedByTheAsk = Map.of(asked);
    await tileStoreIdle(store);

    expect(
      store.debugInksWritten,
      greaterThan(inksBefore),
      reason: 'premise: the raster wrote the span',
    );
    expect(
      asked,
      askedByTheAsk,
      reason: 'the raster reads the cells the ask read — ↩️each a pass of '
          'its own, it asked every one of them again',
    );
  });

  /// [rowLayer] laid at [extent] a frame over [from, to), and drawn there.
  void standAt(
    ValueNotifier<TimelineFrameGeometry> geometry,
    TimelineRowCellsPainter painter,
    int from,
    int to, {
    double extent = 24,
  }) {
    geometry.value = TimelineFrameGeometry(
      frameCellExtent: extent,
      frameStartIndex: from,
      frameEndIndexExclusive: to,
    );
    paintRow(painter, to - from, extent);
  }

  /// What a cel holds, answered [holds] and counted ([asked]) at the frames
  /// it is asked at ([at]), its revision moved by hand.
  ({
    TimelineCelContentSource source,
    ValueNotifier<int> revision,
    int Function() asked,
    Set<int> at,
  })
  countedContent(bool Function() holds) {
    var asked = 0;
    final at = <int>{};
    final revision = ValueNotifier(0);
    addTearDown(revision.dispose);
    return (
      source: TimelineCelContentSource(
        hasContent: (_, frame) {
          at.add(frame);
          asked += 1;
          return holds();
        },
        cannotRead: (_, _) => false,
        revision: CelContentRevision.everyRow(revision),
      ),
      revision: revision,
      asked: () => asked,
      at: at,
    );
  }

  test('🎯a zoom step asks no cell anything again — its paper laid at the '
      'new size', () {
    final geometry = testFrameGeometry(
      frameCellExtent: 24,
      frameEndIndexExclusive: 40,
    );
    final content = countedContent(() => true);
    final named = <int, int>{};
    final (:painter, :asked) = countedRow(
      rowLayer(),
      cellExtent: 24,
      frames: 40,
      geometry: geometry,
      celContent: content.source,
      onCel: (frame) => named[frame] = (named[frame] ?? 0) + 1,
    );
    standAt(geometry, painter, 0, 40);
    expect(asked, isNotEmpty, reason: 'premise: the paint read the row');
    expect(named, isNotEmpty, reason: 'and its cels\' names');
    expect(content.asked(), greaterThan(0), reason: 'and what its cels hold');
    final (exposures, names) = (Map.of(asked), Map.of(named));
    final holds = content.asked();
    final paperBefore = painter.substrateIn(0, 40).paper.first.rect;

    standAt(geometry, painter, 0, 40, extent: 7);

    // A word wider than its cell at the new size walks into its block, and
    // may ask a cell no paint asked before — once.
    Map<int, int> askedAgain(Map<int, int> now, Map<int, int> before) => {
      for (final MapEntry(key: frame, value: times) in now.entries)
        if (times != (before[frame] ?? 1)) frame: times,
    };
    expect(
      askedAgain(asked, exposures),
      isEmpty,
      reason: 'the step asked a cell its exposure again',
    );
    expect(
      askedAgain(named, names),
      isEmpty,
      reason: 'and its cel\'s name — its whole model',
    );
    expect(content.asked(), holds, reason: 'and what a cel holds');
    expect(
      painter.substrateIn(0, 40).paper.first.rect.width,
      closeTo(paperBefore.width * 7 / 24, 1e-6),
      reason: 'not vacuous: the paper is laid at the new size',
    );
  });

  test('what a cel holds is asked again once the cels\' revision moves — and '
      'its block wears the new answer', () {
    final geometry = testFrameGeometry(
      frameCellExtent: 24,
      frameEndIndexExclusive: 40,
    );
    var drawn = true;
    final content = countedContent(() => drawn);
    final (:painter, asked: _) = countedRow(
      rowLayer(),
      cellExtent: 24,
      frames: 40,
      geometry: geometry,
      celContent: content.source,
    );
    standAt(geometry, painter, 0, 40);
    final worked = painter.resolvedCellStyleFor(0).background;
    final holds = content.asked();

    drawn = false;
    content.revision.value += 1;
    standAt(geometry, painter, 0, 40);

    expect(content.asked(), greaterThan(holds));
    expect(
      painter.resolvedCellStyleFor(0).background,
      isNot(worked),
      reason: 'an unworked block wears another paper',
    );
  });

  test('a cell farther from where the row stands than its window is let go '
      'of — and asked again, once, when the row comes back', () {
    final geometry = testFrameGeometry(
      frameCellExtent: 24,
      frameEndIndexExclusive: 40,
    );
    final (:painter, :asked) = countedRow(
      rowLayer(lengths: List.filled(40, 10)),
      cellExtent: 24,
      frames: 400,
      geometry: geometry,
    );
    int total() => asked.values.fold(0, (sum, times) => sum + times);
    standAt(geometry, painter, 0, 40);
    final first = total();

    // One window on, then back: within its reach, nothing was let go of.
    standAt(geometry, painter, 40, 80);
    final oneOn = total();
    expect(oneOn, greaterThan(first), reason: 'premise: [40, 80) was read');
    standAt(geometry, painter, 0, 40);
    expect(
      total(),
      oneOn,
      reason: 'a window\'s width away is still near — nothing asked again',
    );

    // Five windows on, then back: the first window was let go of.
    standAt(geometry, painter, 200, 240);
    final far = total();
    standAt(geometry, painter, 0, 40);

    expect(
      total(),
      greaterThan(far),
      reason: 'a painter keeps no cell it stood windows away from — kept for '
          'its life alone, a long look around a cut would keep every frame',
    );
  });

  test('🎯the row\'s 코마 numbers and its grips ask what a cel holds once '
      'too — however often a zoom step asks them again', () {
    final geometry = testFrameGeometry(
      frameCellExtent: 24,
      frameEndIndexExclusive: 40,
    );
    final content = countedContent(() => true);
    final layer = rowLayer();
    final numbers = TimelineRowRunLabelsPainter(
      layer: layer,
      geometry: geometry,
      crossAxisExtent: 28,
      showSeconds: false,
      countingBase: 24,
      baseTextStyle: const TextStyle(fontSize: 11),
      celContent: content.source,
    );
    final blocks = [(0, 3), (3, 10), (10, 12), (12, 24), (24, 29)];
    final resolver = TimelineRowChromeResolver(
      gripBlocks: [
        for (final (ordinal, (start, end)) in blocks.indexed)
          (
            ordinal: ordinal,
            startIndex: start,
            endIndexExclusive: end,
            startGrip: true,
            endGrip: true,
          ),
      ],
      gripIdScope: 'row',
      layer: null,
      baseLayer: null,
      crossAxisExtent: 28,
      axis: Axis.horizontal,
      includeRunEdges: false,
    );
    const gripGround = Color(0xFFF2BDB7);
    final row = (
      layer: layer,
      shown: true,
      content: content.source,
      ground: null,
    );
    final grips = TimelineRowPaperGrips(
      resolver: resolver,
      state: ValueNotifier((hovered: null, dragging: null)),
      gripGround: gripGround,
      gripRow: row,
    );
    final chrome = TimelineRowEditChromePainter(
      resolver: resolver,
      geometry: geometry,
      colorScheme: const ColorScheme.dark(),
      face: const TextStyle(fontSize: 11),
      hoveredId: null,
      operatingId: null,
      draggingGripId: null,
      devicePixelRatio: 1,
      gripGround: gripGround,
      gripRow: row,
    );
    Size size() => Size(40 * geometry.value.frameCellExtent, 28);
    final asks = <String, void Function()>{
      'numbers': () => numbers.paintWords(Canvas(ui.PictureRecorder()), size()),
      'paper grips': () => grips.gripsIn(
        geometry.value,
        axis: Axis.horizontal,
        span: (startIndex: 0, endIndexExclusive: 40),
        along: (from: 0, to: size().width),
      ),
      'chrome grips': () => chrome.paint(Canvas(ui.PictureRecorder()), size()),
    };

    for (final MapEntry(key: who, value: ask) in asks.entries) {
      final before = content.asked();
      ask();
      expect(content.asked(), greaterThan(before), reason: 'premise: $who');
    }

    geometry.value = const TimelineFrameGeometry(
      frameCellExtent: 7,
      frameStartIndex: 0,
      frameEndIndexExclusive: 40,
    );
    for (final MapEntry(key: who, value: ask) in asks.entries) {
      final before = content.asked();
      ask();
      expect(content.asked(), before, reason: 'the step asked the $who again');
    }
  });

  test('what a cel holds is asked at a stretch\'s first cell — a few answers '
      'a block, never one a frame a window starts at', () {
    final geometry = testFrameGeometry(
      frameCellExtent: 24,
      frameEndIndexExclusive: 40,
    );
    final content = countedContent(() => true);
    final layer = rowLayer(lengths: List.filled(40, 10));
    final (:painter, asked: _) = countedRow(
      layer,
      cellExtent: 24,
      frames: 400,
      geometry: geometry,
      celContent: content.source,
    );
    // Windows that start and end inside blocks, at two zooms.
    for (final (from, to) in [(0, 40), (13, 53), (207, 251), (95, 131)]) {
      for (final extent in [24.0, 7.0]) {
        standAt(geometry, painter, from, to, extent: extent);
      }
    }

    expect(content.at, isNotEmpty, reason: 'premise: it was asked');
    expect(
      content.at.difference(timelineRowCellEdges(layer).toSet()),
      isEmpty,
      reason: 'a frame no stretch starts at is one more answer kept for every '
          'window that ever started there',
    );
  });
}
