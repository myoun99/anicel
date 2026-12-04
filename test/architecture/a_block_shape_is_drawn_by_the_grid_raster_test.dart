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

  test('no block surface rounds its shapes by hand but those no tile shows',
      () {
    expect(
      rounderUnder(['lib/src/ui/timeline', 'lib/src/ui/storyboard']),
      _roundedInFlutter,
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

/// ⚠️Shrinks only: the surfaces that round in Flutter because they neither
/// stand in for a tile nor draw a grip — Q3 keeps the CPU raster to those
/// two (「CPU 판은 그 프레임에 그려야 하는 것(대신 그리기 · 손잡이)만」, the
/// option picked: 「이미 만든 CPU 판은 타일이 아직 안 올라온 프레임의 대신
/// 그리기와 손잡이만 그리고」). ↩️Listed as the ones a step ④ would move to
/// it next (2026-11-26), a step that answer leaves out.
const _roundedInFlutter = [
  // The + plate where a cut has no conte layer: no tile is drawn of it.
  'lib/src/ui/storyboard/storyboard_conte_row.dart',
  // A folded row's strip: its blocks are its own, no row's tiles.
  'lib/src/ui/timeline/collapsed_row_overlay.dart',
  // A head's ring (I-185) round its number on the flip window, the folded
  // strip and the sheet — the in-between mark's case below, no tile drawn
  // of any of them; a row's is the grid's (HeadRingOps.headRing).
  'lib/src/ui/timeline/head_ring.dart',
  // The mark of the flip window, the folded strip and the sheet; a row's
  // is the grid's (InbetweenMarkOps.inbetweenMark).
  'lib/src/ui/timeline/inbetween_mark_painter.dart',
  // A repeat pattern's span, laid over the tiles.
  'lib/src/ui/timeline/timeline_run_end_handles.dart',
  // The SE row's paper, a widget a block: no tile is drawn of it.
  'lib/src/ui/timeline/timeline_se_row_visual.dart',
  // A drag's silhouette, laid over the tiles.
  'lib/src/ui/timeline/timeline_silhouette_painter.dart',
];
