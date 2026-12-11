import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/services/editing/active_cut_helpers.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';

import '../helpers/a_track_of_a_kind_unread.dart';

void main() {
  group('defaultActiveCutIdFor', () {
    test('the first cut of the first track with cuts — past a track of a '
        'kind this build has no word for, whatever its file holds', () {
      final project = _projectWithTracks([
        aTrackOfAKindUnread(
          wrote: {
            'cuts': [_cut('holo-cut').toJson()],
          },
        ),
        _track(
          id: 'video-track-1',
          cuts: [_cut('video-cut-1'), _cut('video-cut-2')],
        ),
        _track(id: 'video-track-2', cuts: [_cut('video-cut-3')]),
      ]);

      expect(defaultActiveCutIdFor(project), const CutId('video-cut-1'));
    });

    test('skips empty tracks', () {
      final project = _projectWithTracks([
        _track(id: 'empty-video-track', cuts: []),
        _track(id: 'video-track', cuts: [_cut('video-cut')]),
      ]);

      expect(defaultActiveCutIdFor(project), const CutId('video-cut'));
    });

    test('a project with no cut at all stands on its gap — no cut, and no '
        'throw (R28 #14: 「컷도 1개도 없는 상황 허용」, I-156)', () {
      final project = _projectWithTracks([
        _track(id: 'empty-video-track', cuts: []),
        aTrackOfAKindUnread(),
      ]);

      expect(defaultActiveCutIdFor(project), isNull);
    });

    test('sample project resolves to the existing sample cut id', () {
      final project = _projectWithTracks([
        _track(id: 'sample-track', cuts: [_cut('sample-cut')]),
      ]);

      expect(defaultActiveCutIdFor(project), const CutId('sample-cut'));
    });
  });

}

Project _projectWithTracks(List<Track> tracks) {
  return Project(
    id: const ProjectId('project'),
    name: 'Project',
    tracks: tracks,
    createdAt: DateTime.utc(2026),
  );
}

Track _track({required String id, required List<Cut> cuts}) {
  return Track(id: TrackId(id), name: id, cuts: cuts);
}

Cut _cut(String id) {
  return Cut(
    id: CutId(id),
    name: id,
    layers: const [],
    duration: 1,
    canvasSize: const CanvasSize(width: 1280, height: 720),
  );
}
