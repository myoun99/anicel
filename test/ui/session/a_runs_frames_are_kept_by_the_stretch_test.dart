import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/services/playback/frame_demand.dart';
import 'package:anicel/src/ui/session/run_frames.dart';

/// Frames one after another that show the same pictures are kept as one
/// ([RunFrames]), so whoever walks a run passes them by at once.
void main() {
  Project project() => Project(
    id: const ProjectId('p'),
    name: 'P',
    createdAt: DateTime.utc(2026),
    tracks: const [],
  );
  Cut cut(String id) => Cut(
    id: CutId(id),
    name: id,
    duration: 100,
    canvasSize: const CanvasSize(width: 4, height: 4),
    layers: const [],
  );
  final a = cut('a');
  final b = cut('b');

  DemandedPicture picture(
    Cut cut,
    int frame, {
    bool paper = true,
    FrameGhosts ghosts = FrameGhosts.none,
  }) => (cut: cut, frameIndex: frame, paintPaper: paper, ghosts: ghosts);

  /// Frames 0–4 show a's first, 5–6 its fifth, 7 on b's first.
  List<DemandedPicture> film(int frame) => switch (frame) {
    < 5 => [picture(a, 0)],
    < 7 => [picture(a, 5)],
    _ => [picture(b, 0)],
  };

  late List<int> read;
  late Project stood;
  late bool dragged;
  RunFrames frames(List<DemandedPicture> Function(int frame) shown) =>
      RunFrames(
        project: () => stood,
        inFlight: () => dragged,
        read: (frame) {
          read.add(frame);
          return shown(frame);
        },
      );

  setUp(() {
    read = [];
    stood = project();
    dragged = false;
  });

  test('each frame is read once, and those that show the same are handed the '
      'very same list', () {
    final run = frames(film);
    final lists = [for (var at = 0; at < 9; at += 1) run.at(at)];
    expect(read, [0, 1, 2, 3, 4, 5, 6, 7, 8]);
    expect([for (final list in lists) list.single], [
      for (var at = 0; at < 9; at += 1) film(at).single,
    ]);
    expect(lists.toSet(), hasLength(3));
    expect([for (var at = 0; at < 9; at += 1) run.at(at)], lists);
    expect(read, hasLength(9), reason: 'and none is read again');
  });

  test('🚨how far a frame\'s pictures are known to be shown on grows as the '
      'frames after it are read', () {
    final run = frames(film);
    expect(run.alikeTo(0), 1, reason: 'it alone is read');
    run.at(1);
    run.at(2);
    expect(run.alikeTo(0), 3);
    for (var at = 3; at < 9; at += 1) {
      run.at(at);
    }
    expect(
      [for (final at in [0, 3, 4, 5, 6, 7]) run.alikeTo(at)],
      [5, 5, 5, 7, 7, 9],
    );
  });

  test('a frame read before the one before it starts a stretch of its own',
      () {
    final run = frames(film);
    run.at(3);
    run.at(1);
    expect((run.alikeTo(1), run.alikeTo(3)), (2, 4));
    run.at(2);
    expect((run.alikeTo(1), run.alikeTo(3)), (3, 4));
  });

  test('a frame read past ones not read yet is no part of the stretch before '
      'them, whatever it shows', () {
    // Frames 0 to 2 show a's first, 3 its fifth, and 4 its first again.
    final run = frames((frame) => [picture(a, frame == 3 ? 5 : 0)]);
    run.at(0);
    run.at(4);
    expect((run.alikeTo(0), run.alikeTo(4)), (1, 5));
    expect(run.at(3).single, picture(a, 5));
  });

  test('a walk that goes back and on again is answered for the frame it '
      'asks', () {
    final run = frames(film);
    for (var at = 0; at < 9; at += 1) {
      run.at(at);
    }
    for (final at in [0, 8, 2, 7, 6, 1]) {
      expect(run.at(at).single, film(at).single, reason: '$at');
    }
  });

  test('a picture that differs in any of what names it is another', () {
    for (final other in [
      picture(b, 0),
      picture(a, 1),
      picture(a, 0, paper: false),
      picture(a, 0, ghosts: FrameGhosts.nameTags),
    ]) {
      final run = frames((frame) => [if (frame == 0) picture(a, 0) else other]);
      run.at(0);
      run.at(1);
      expect(run.alikeTo(0), 1, reason: '$other');
    }
    final more = frames(
      (frame) => [picture(a, 0), if (frame > 0) picture(b, 0)],
    );
    more.at(0);
    more.at(1);
    expect(more.alikeTo(0), 1);
  });

  test('🚨an edit lets go of them, and a drag in flight keeps none', () {
    final run = frames(film);
    run.at(0);
    run.at(1);
    stood = project();
    run.at(1);
    expect(read, [0, 1, 1]);
    expect(run.alikeTo(1), 2);

    dragged = true;
    run.at(1);
    run.at(1);
    expect(read, [0, 1, 1, 1, 1]);
    expect(run.alikeTo(1), 2);
    dragged = false;
    run.at(1);
    expect(read, hasLength(5), reason: 'what stood before it stands');
  });
}
