import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/dart_sources.dart';
import '../helpers/project_scratch_folder.dart';

/// 🚨A BLOCK'S PAPER, CORNERS AND GRIPS ARE THE GRID'S RASTER'S — in a tile
/// (the GPU pass) and in the frame that shows them before one is up (its
/// CPU raster, `paintTimelineGridShapes`), the same bytes.
///
/// 🗣️Card a-fast-vertical-timeline-scroll-paints-row-pictures-a-notch-
/// behind-their-labels, Q1 「블록 꼴의 래스터를 엔진의 CPU 한 벌로」 (유저
/// 2026-11-25) and Q3 「CPU 판은 그 프레임에 그려야 하는 것(대신 그리기 ·
/// 손잡이)만 — 두 쪽을 같은 바이트로 핀」 (2026-11-26). ↩️A row's untiled
/// stretch drew its paper with drawRRect and its rings with drawDRRect, and
/// every grip was a Dart path with a conic for its round end: a second
/// rounding of each corner the pass rounds, which parted from it at the
/// edges (F-604).
///
/// ⛔A behaviour test cannot hold this: a rounded rect drawn by hand is a
/// perfectly good rounded rect. What gives one away is the call it needs.
void main() {
  /// The files under the timeline's and the storyboard's UI that round a
  /// shape themselves, comments apart.
  List<String> rounderUnder(List<String> roots) => [
    for (final root in roots)
      for (final file in dartFilesUnder(root))
        if (file.readAsLinesSync().any(_roundsByHand))
          file.path.replaceAll(r'\', '/'),
  ]..sort();

  test('no block surface rounds its shapes by hand but those still to move',
      () {
    expect(
      rounderUnder(['lib/src/ui/timeline', 'lib/src/ui/storyboard']),
      _stillToMove,
      reason:
          'a block\'s paper, ring or grip is the grid\'s op '
          '(TimelineGridTileOpWriter), drawn in the frame by '
          'paintTimelineGridShapes — a grip by paintBlockEdgeGrip',
    );
  });

  test('🚨the scan sees a shape rounded by hand when there is one', () {
    final planted = Directory.systemTemp.createTempSync('anicel-rounder');
    deleteAfterSessionEnds(planted);
    final root = planted.path.replaceAll(r'\', '/');
    for (final (name, body) in const [
      ('paper.dart', 'void a(Canvas c) => c.drawRRect(r, p);\n'),
      ('ring.dart', 'void a(Canvas c) => c.drawDRRect(o, i, p);\n'),
      ('grip.dart', 'void a(Path path) => path.conicTo(1, 2, 3, 4, 0.7);\n'),
      ('said.dart', '// drawRRect( drew it once\nvoid b() {}\n'),
    ]) {
      File('$root/$name').writeAsStringSync(body);
    }

    expect(rounderUnder([root]), [
      '$root/grip.dart',
      '$root/paper.dart',
      '$root/ring.dart',
    ]);
  });
}

bool _roundsByHand(String line) =>
    !line.trimLeft().startsWith('//') &&
    (line.contains('drawRRect(') ||
        line.contains('drawDRRect(') ||
        line.contains('conicTo('));

/// ⚠️Shrinks only: the surfaces the card's ④ moves next, each a block
/// surface or a mark not yet looked at under it (2026-11-26).
const _stillToMove = [
  'lib/src/ui/storyboard/storyboard_conte_row.dart',
  'lib/src/ui/timeline/collapsed_row_overlay.dart',
  'lib/src/ui/timeline/inbetween_mark_painter.dart',
  'lib/src/ui/timeline/timeline_run_end_handles.dart',
  'lib/src/ui/timeline/timeline_se_row_visual.dart',
  'lib/src/ui/timeline/timeline_silhouette_painter.dart',
];
