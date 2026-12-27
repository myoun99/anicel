import 'dart:collection' show SplayTreeMap;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_run_behavior.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_geometry.dart';
import 'package:anicel/src/ui/timeline/timeline_row_edit_chrome.dart';

import '../../helpers/run_edge_fixtures.dart';
import 'timeline_frame_geometry_probe.dart';

/// A ROW'S GLUED RUNS ARE READ OFF ITS BLOCKS ONCE, and a tile that asks
/// where its block edges stand reads none of them (card
/// eight-px-scroll-sits-on-the-line).
///
/// 🔬2026-12-27, the main PC, profile, 24 rows over 480 frames, a wheel's
/// notch of 240px: every frame that scrolled built in 20–79 ms, and 302 of
/// 526 CPU samples of them stood in the walk of the runs. Each tile asked
/// the row's whole edit chrome where its grips stand
/// ([TimelineRowPaperGrips.gripsIn]) and threw the run buttons away.
void main() {
  /// Forty runs of three glued blocks, a frame of air between two of them.
  const runs = 40;
  const blockLength = 3;
  const runStride = blockLength * 3 + 1;
  const frames = runs * runStride;

  _ReadLayer readRow() => _ReadLayer(
    Layer(
      id: const LayerId('row'),
      name: 'row',
      frames: [Frame(id: const FrameId('f'), duration: 1)],
      timeline: {
        for (var run = 0; run < runs; run += 1)
          for (var block = 0; block < 3; block += 1)
            run * runStride + block * blockLength:
                const TimelineExposure.drawing(
                  FrameId('f'),
                  length: blockLength,
                ),
      },
    ),
  );

  TimelineRowChromeResolver resolverOf(Layer layer) =>
      TimelineRowChromeResolver(
        gripBlocks: timelineLayerGripBlocks(layer),
        gripIdScope: 'row',
        layer: layer,
        baseLayer: layer,
        crossAxisExtent: 28,
        axis: Axis.horizontal,
        includeRunEdges: true,
      );

  TimelineFrameGeometry at(double cell) => testFrameGeometry(
    frameCellExtent: cell,
    frameEndIndexExclusive: frames,
  ).value;

  /// Windows of forty frames, side by side along the whole row.
  final windows = [
    for (var from = 0; from < frames; from += 40)
      (startIndex: from, endIndexExclusive: from + 40),
  ];

  test('🎯a tile asks where its block edges stand, and reads none of the '
      'row\'s runs', () {
    final layer = readRow();
    final grips = TimelineRowPaperGrips(
      resolver: resolverOf(layer),
      state: ValueNotifier((hovered: null, dragging: null)),
      gripGround: const Color(0xFFF2BDB7),
    );
    final before = layer.reads;

    var found = 0;
    for (final span in windows) {
      final geometry = at(8);
      found += grips
          .gripsIn(
            geometry,
            axis: Axis.horizontal,
            span: span,
            along: (
              from: geometry.edgeAt(span.startIndex),
              to: geometry.edgeAt(span.endIndexExclusive),
            ),
          )
          .length;
    }

    expect(found, greaterThanOrEqualTo(runs * 3 * 2), reason: '⛔premise');
    expect(layer.reads - before, 0);
  });

  test('🎯the window crosses and the zoom steps, and the runs are not read '
      'off the blocks again', () {
    final layer = readRow();
    final resolver = resolverOf(layer);
    Set<String> buttons(double cell, _Frames window) => {
      for (final target in resolver.modelOf(at(cell), drawn: window).targets)
        if (target is TimelineRowRunAddTarget) target.id,
    };

    final first = buttons(24, windows.first);
    expect(first, isNotEmpty, reason: '⛔premise: the row has run buttons');
    final before = layer.reads;

    final seen = <String>{};
    for (final cell in [24.0, 8.0, 7.0]) {
      for (final window in windows) {
        seen.addAll(buttons(cell, window));
      }
    }

    expect(seen, hasLength(runs * 2 - 1), reason: '⛔premise: every run was '
        'met — two buttons each, and none before frame 0');
    expect(layer.reads - before, 0);
  });

  test('a window holds the buttons of the runs that reach it, and no other '
      'run\'s', () {
    final resolver = resolverOf(readRow());
    for (final window in windows) {
      final geometry = at(8);
      final met = [
        for (final target
            in resolver.modelOf(geometry, drawn: window).targets)
          if (target is TimelineRowRunAddTarget) target.blockStartIndex,
      ];
      expect(met, isNotEmpty, reason: '⛔premise');
      expect(met.toSet(), {
        for (var run = 0; run < runs; run += 1)
          if (run * runStride <= window.endIndexExclusive &&
              run * runStride + blockLength * 3 >= window.startIndex)
            run * runStride,
      }, reason: '$window');
    }
  });

  test('a repeat pattern bounded at a block covers that block whole, at '
      'either edge, and only the window its run reaches holds it', () {
    TimelineExposure block({
      TimelineRunEdgeMark start = TimelineRunEdgeMark.none,
      TimelineRunEdgeMark end = TimelineRunEdgeMark.none,
    }) => TimelineExposure.drawing(
      const FrameId('f'),
      length: blockLength,
      startEdge: start,
      endEdge: end,
    );
    // Two runs of three blocks: 10–19 repeats before itself what stands up
    // to the block at 13, 100–109 repeats after itself from the one at 103.
    final resolver = resolverOf(
      Layer(
        id: const LayerId('row'),
        name: 'row',
        frames: [Frame(id: const FrameId('f'), duration: 1)],
        timeline: {
          10: block(),
          13: block(start: repeatBoundMark),
          16: block(),
          100: block(),
          103: block(end: repeatBoundMark),
          106: block(),
        },
      ),
    );
    List<(double, double)> patternsIn(int from, int to) => [
      for (final span in resolver.modelOf(
        at(8),
        drawn: (startIndex: from, endIndexExclusive: to),
      ).patternSpans)
        (span.left / 8, span.right / 8),
    ];

    expect(patternsIn(0, 40), [(10.0, 16.0)]);
    expect(patternsIn(40, 80), isEmpty);
    expect(patternsIn(80, 120), [(103.0, 109.0)]);
  });
}

typedef _Frames = ({int startIndex, int endIndexExclusive});

/// [of] as a row that counts each time its blocks are read.
class _ReadLayer extends Layer {
  _ReadLayer(Layer of)
    : super(id: of.id, name: of.name, frames: of.frames, timeline: of.timeline);

  int reads = 0;

  @override
  SplayTreeMap<int, TimelineExposure> get timeline {
    reads += 1;
    return super.timeline;
  }
}
