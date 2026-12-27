import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_camera.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/timeline/timeline_drag_preview.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🔬a-storyboard-drag-asks-every-cut-at-every-step (2026-12-28): at 1500
/// cuts a comma on the conte took the app 47 ms a step on the Surface, half
/// of it in making the project the step shows — once for each of the views
/// that show it, every row of every cut asked each time. ONE PROJECT A STEP
/// now ([projectWithTimelineDragPreview]), and what the drag left alone is
/// the very object it was.
void main() {
  test('🚨every asker of a step is handed the one project — and another '
      'project, or another step, its own', () {
    final project = _film();
    final step = _comma('b-1');

    final shown = projectWithTimelineDragPreview(project, step);

    expect(projectWithTimelineDragPreview(project, step), same(shown));
    expect(
      projectWithTimelineDragPreview(project, _comma('b-1')),
      isNot(same(shown)),
      reason: 'the next step\'s preview',
    );
    final after = project.copyWith(name: 'after');
    expect(projectWithTimelineDragPreview(after, step).name, 'after');
    expect(projectWithTimelineDragPreview(project, step).name, 'film');
  });

  test('the cuts and the tracks a step leaves alone are the very ones they '
      'were, and the cut it changes shows the row it moved', () {
    final project = _film();

    final shown = projectWithTimelineDragPreview(project, _comma('b-1'));

    final [first, second] = project.tracks;
    expect(shown.tracks.last, same(second));
    expect(shown.tracks.first.cuts.first, same(first.cuts.first));
    expect(shown.tracks.first.cuts.last, same(first.cuts.last));
    expect(
      [for (final row in shown.tracks.first.cuts[1].layers) row.name],
      ['b-0', 'moved', 'b-2'],
    );
    expect(
      shown.tracks.first.cuts[1].layers.first,
      same(first.cuts[1].layers.first),
    );
  });

  test('a row held by two cuts is shown moved in both', () {
    final project = _film(alsoInC: 'b-1');

    final shown = projectWithTimelineDragPreview(project, _comma('b-1'));

    expect([
      for (final cut in shown.tracks.first.cuts)
        [
          for (final row in cut.layers)
            if (row.name == 'moved') cut.id.value,
        ],
    ], [
      <String>[],
      ['b'],
      ['c'],
    ]);
  });

  test('a row no cut holds — a track\'s own — leaves the project itself', () {
    final project = _film();

    expect(
      projectWithTimelineDragPreview(project, _comma('a track\'s own')),
      same(project),
    );
  });

  test('a cut\'s length and the row its drag moves are shown together, '
      'whichever the project was asked for before', () {
    final project = _film();
    // The row is looked for in the project the drag stands on, its cuts not
    // laid again yet.
    projectWithTimelineDragPreview(project, _comma('b-1'));

    final shown = projectWithTimelineDragPreview(
      project,
      CutTrimDragPreview(
        previewDurations: {const CutId('b'): 7},
        previewLayers: {const LayerId('b-1'): _row('b-1', name: 'moved')},
      ),
    );

    final [a, b, c] = shown.tracks.first.cuts;
    expect((a.duration, b.duration, c.duration), (12, 7, 12));
    expect([for (final row in b.layers) row.name], ['b-0', 'moved', 'b-2']);
    expect(a, same(project.tracks.first.cuts.first));
    expect(c, same(project.tracks.first.cuts.last));
  });

  test('a cut whose gap alone is previewed, and one whose camera alone is, '
      'are shown with it', () {
    final project = _film();
    final camera = CutCamera();

    final shown = projectWithTimelineDragPreview(
      project,
      CutTrimDragPreview(
        previewDurations: const {},
        previewGaps: {const CutId('b'): 5},
        previewCameras: {const CutId('c'): camera},
      ),
    );

    final [a, b, c] = shown.tracks.first.cuts;
    expect([a.leadingGapFrames, b.leadingGapFrames, c.leadingGapFrames], [
      0,
      5,
      0,
    ]);
    expect(c.camera, same(camera));
    expect(b.camera, same(project.tracks.first.cuts[1].camera));
    expect(c.camera, isNot(same(project.tracks.first.cuts.last.camera)));
  });
}

ExposureEdgeDragPreview _comma(String row) =>
    ExposureEdgeDragPreview(previewLayer: _row(row, name: 'moved'));

Project _film({String? alsoInC}) => Project(
  id: const ProjectId('film'),
  name: 'film',
  createdAt: DateTime.utc(2026, 12, 28),
  tracks: [
    Track(
      id: const TrackId('t'),
      name: 't',
      cuts: [
        _cut('a'),
        _cut('b'),
        _cut('c', also: alsoInC),
      ],
    ),
    Track(id: const TrackId('u'), name: 'u', cuts: [_cut('d')]),
  ],
);

Cut _cut(String id, {String? also}) => Cut(
  id: CutId(id),
  name: id,
  duration: 12,
  canvasSize: const CanvasSize(width: 8, height: 8),
  layers: [
    for (var i = 0; i < 3; i += 1) _row('$id-$i'),
    if (also != null) _row(also),
  ],
);

Layer _row(String id, {String? name}) =>
    Layer(id: LayerId(id), name: name ?? id, frames: const []);
