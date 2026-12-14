import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/storyboard_timeline_layout.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/storyboard_cut_blocks_painter.dart';
import 'package:anicel/src/ui/storyboard_layer_policy.dart';

import '../../helpers/fixed_thumbnails.dart';
import '../timeline/timeline_frame_geometry_probe.dart';

/// 🚨I-57 (10-14): WHAT THE CUT ROW SAYS ASKS ONLY WHAT IT SAYS — the
/// sentences asked each block for its whole picture, its panels' thumbnails
/// too, for a name and a length.
///
/// ↩️It asked where you stand too, once a pass (a fifth of a crossing's
/// paint on the AMMI OP): F-657-Q2 laid the wash of the cut you stand on
/// over the row, and the row asks it nowhere.
void main() {
  const trackId = TrackId('t');

  Cut cut(String id) => Cut(
    id: CutId(id),
    name: id,
    duration: 12,
    canvasSize: const CanvasSize(width: 8, height: 8),
    layers: [Layer(id: LayerId('cel-$id'), name: 'A', frames: const [])],
  );

  final entries = buildStoryboardTimelineLayout(
    Project(
      id: const ProjectId('p'),
      name: 'P',
      createdAt: DateTime.utc(2026, 10, 14),
      tracks: [
        Track(
          id: trackId,
          name: 'T',
          cuts: [for (var i = 0; i < 5; i += 1) cut('c$i')],
        ),
      ],
    ),
  );

  /// The row of five cuts, its pictures counted as they are asked for.
  ({StoryboardCutBlocksPainter painter, List<int> pictures}) countedRow() {
    final pictures = [0];
    return (
      painter: StoryboardCutBlocksPainter(
        entries: entries,
        storyboardCellsByCut: storyboardCellsByCut(entries),
        geometry: testFrameGeometry(
          frameCellExtent: 8,
          frameEndIndexExclusive: 60,
        ),
        crossAxisExtent: 70,
        minBlockWidth: 1,
        selectedRange: null,
        rowAddress: const TrackRowAddress(trackId),
        colorScheme: const ColorScheme.dark(),
        baseTextStyle: const TextStyle(fontSize: 11),
        showSeconds: false,
        countingBase: 1,
        thumbnails: fixedThumbnails((
          cut,
          frameIndex, {
          required shownHeight,
          region,
        }) {
          pictures[0] += 1;
          return null;
        }),
        devicePixelRatio: 1,
      ),
      pictures: pictures,
    );
  }

  test('🚨what the row says to a screen reader asks for no picture — and '
      'says what each block prints', () {
    final (:painter, :pictures) = countedRow();

    final said = painter.semanticsBuilder(const Size(480, 70));

    expect(said, hasLength(5), reason: 'premise: a sentence a block');
    expect(pictures.single, 0, reason: 'a sentence shows no picture');

    final blocks = painter.blocks();
    expect(pictures.single, greaterThan(0), reason: 'premise: they paint');
    expect([for (final node in said) node.rect], [
      for (final block in blocks) block.rect,
    ]);
    expect([for (final node in said) node.properties.label], [
      for (final block in blocks) [block.title, ?block.total].join(' '),
    ]);
  });
}
