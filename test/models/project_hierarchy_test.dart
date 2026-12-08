import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';

void main() {
  test(
    'creates the full Project -> Track -> Cut -> Layer -> Frame hierarchy',
    () {
      final frame = Frame(id: const FrameId('frame-1'), duration: 1);
      final layer = Layer(
        id: const LayerId('layer-1'),
        name: 'Line',
        frames: [frame],
      );
      final cut = Cut(
        id: const CutId('cut-1'),
        name: 'Cut 1',
        layers: [layer],
        duration: 24,
        canvasSize: const CanvasSize(width: 1280, height: 720),
      );
      final track = Track(
        id: const TrackId('track-1'),
        name: 'Video',
        cuts: [cut],
      );
      final project = Project(
        id: const ProjectId('project-1'),
        name: 'Project',
        tracks: [track],
        createdAt: DateTime.utc(2026),
      );

      expect(project.tracks.single, track);
      expect(project.tracks.single.cuts.single, cut);
      expect(project.tracks.single.cuts.single.layers.single, layer);
      expect(
        project.tracks.single.cuts.single.layers.single.frames.single,
        frame,
      );
    },
  );

  test('defensively copies child lists as unmodifiable lists', () {
    final frames = <Frame>[Frame(id: const FrameId('frame-1'), duration: 1)];
    final layer = Layer(
      id: const LayerId('layer-1'),
      name: 'Line',
      frames: frames,
    );

    frames.clear();

    expect(layer.frames, hasLength(1));
    expect(
      () => layer.frames.add(layer.frames.first),
      throwsUnsupportedError,
    );
  });
}
