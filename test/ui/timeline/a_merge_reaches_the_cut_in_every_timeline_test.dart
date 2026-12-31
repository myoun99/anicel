import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/ui/timeline/merge_layer_rows.dart';

import '../../helpers/a_session_of_painted_rows.dart';
import '../../helpers/wait_window.dart';

/// Rows made one in a cut that stands in another timeline too are made one
/// there: the cut is one, wherever it stands (I-150-Q3).
///
/// ↩️The merge asked the open timeline's cuts alone. The other's kept both
/// rows, linked with nothing any more, and their pictures were kept under
/// the rows the merge took: blank there, and gone from the file with the
/// next save (상담, 01-01 — card a-row-takes-a-drawing-that-is-not-its-own).
void main() {
  testWidgets('🎯rows of a cut in two timelines are made one in both, and an '
      'undo gives both back', (tester) async {
    late LayerId below;
    late LayerId above;
    final s = sessionOf((s) {
      below = drawingRow(s, [2]);
      above = drawingRow(s, [2]);
    });
    final here = s.requireActiveCut.id;
    final timeline = s.timelineVerbs.timelines.single.id;
    s.cutClipboard.copy();
    s.timelineVerbs.addTimeline();
    s.cutClipboard.pasteLinked();
    final there = s.requireActiveCut.id;
    s.timelineVerbs.openTimeline(timeline);
    s.selectCut(here);

    Cut cutOf(CutId id) => s.repository
        .requireProject()
        .tracksOfEveryTimeline
        .expand((track) => track.cuts)
        .firstWhere((cut) => cut.id == id);
    // What each drawing row shows, block by block.
    List<List<int>> shown(CutId id) {
      final cut = cutOf(id);
      return [
        for (final Layer(id: row, :kind, :timeline) in cut.layers)
          if (kind == LayerKind.animation && timeline.isNotEmpty)
            [
              for (final block in timeline.values)
                redOf(
                  s,
                  s.brushFrameKeyForCut(
                    cut,
                    row,
                    PictureId.first(block.frameId!),
                  ),
                ),
            ],
      ];
    }

    final before = shown(here);
    expect(before, hasLength(2), reason: '⛔전제');
    expect(shown(there), before, reason: '⛔전제');
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (hosted) {
              context = hosted;
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );
    s.rowSelection.value = [LayerRowAddress(above), LayerRowAddress(below)];
    expect(s.layerMerging.mergesSelection, isTrue, reason: '⛔전제');

    unawaited(mergeLayerRows(context, s));
    await settleBehindTheWaitWindow(
      tester,
      () =>
          cutOf(here).layers.byId(below) == null &&
          find
              .byKey(const ValueKey<String>('layer-merge-progress'))
              .evaluate()
              .isEmpty,
    );

    final after = shown(here);
    expect(after, hasLength(1));
    expect(after.single, everyElement(isNonZero));
    expect(shown(there), after);

    s.undo();
    expect(shown(here), before);
    expect(shown(there), before);
  });
}
