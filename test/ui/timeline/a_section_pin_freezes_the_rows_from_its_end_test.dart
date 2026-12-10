import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/layer_sections.dart';
import 'package:anicel/src/ui/timeline/timeline_row_freeze.dart';
import 'package:anicel/src/ui/timeline/timeline_section_runs.dart';

/// 🗣️F-689 (유저 2026-12-10): 「동작은 엑셀이나 구글스프레드시트 행/열
/// 고정이랑 똑같음」 — the rows a pin keeps in view, counted from the end
/// the sections stand at: one freeze line, under the last leading section
/// pinned (F-689-Q4, 유저 12-10: 「엑셀 틀 고정처럼」).
void main() {
  const camera = TimelineSection.camera;
  const se = TimelineSection.se;
  const drawing = TimelineSection.drawing;

  /// Runs of [counts] rows each, in that order from the end.
  List<TimelineSectionRun> runs(List<(TimelineSection, int)> counts) {
    var start = 0;
    return [
      for (final (section, count) in counts)
        TimelineSectionRun(
          section: section,
          startRowIndex: (start += count) - count,
          rowCount: count,
        ),
    ];
  }

  final timeline = runs([(camera, 2), (se, 3), (drawing, 10)]);

  test('nothing pinned freezes nothing', () {
    expect(timelineFrozenRowCount(timeline, const {}), 0);
  });

  test('the camera pinned freezes its rows alone', () {
    expect(timelineFrozenRowCount(timeline, const {camera}), 2);
  });

  test('the SE pinned freezes down to its last row — the camera rows over '
      'it with it: one line', () {
    expect(timelineFrozenRowCount(timeline, const {se}), 5);
    expect(timelineFrozenRowCount(timeline, const {camera, se}), 5);
  });

  test('a hidden section has no run: the pinned one under it freezes from '
      'the end', () {
    final noCamera = runs([(se, 3), (drawing, 10)]);
    expect(timelineFrozenRowCount(noCamera, const {camera}), 0);
    expect(timelineFrozenRowCount(noCamera, const {camera, se}), 3);
  });

  test('a camera row among the drawing rows is no section at the end', () {
    final stray = runs([(se, 3), (drawing, 4), (camera, 1), (drawing, 5)]);
    expect(timelineFrozenRowCount(stray, const {camera}), 0);
    expect(timelineFrozenRowCount(stray, const {se}), 3);
  });

  test('the drawing rows never freeze, whatever is said of them', () {
    expect(timelineFrozenRowCount(timeline, const {drawing}), 0);
  });
}
