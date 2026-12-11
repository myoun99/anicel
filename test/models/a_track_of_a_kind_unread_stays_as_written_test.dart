import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/project_lookup.dart' show firstTrackRead;
import 'package:flutter_test/flutter_test.dart';

/// 🗣️유저 12-10 (card files-open-across-versions-from-the-public-release
/// -Q3 「메모대로 — 늘 열고, 못 불러온 것은 경고 행으로」): a track of a kind
/// this build has no word for is kept as a row of one is
/// (a_row_of_a_kind_unread_stays_as_written_test). ↩️Its kind was read by
/// name and an unknown one refused the whole file.
void main() {
  Map<String, dynamic> hologram() => {
    'id': {'value': 'holo-track'},
    'name': 'Hologram track',
    'type': 'hologram',
    'cuts': [
      {'beam': 3},
    ],
    'seLayers': [
      {'future': true},
    ],
    'future': {'deep': true},
  };

  group('a track of a kind this build has no word for', () {
    test('🎯reads as unread, told only its id and name, holding no cut or '
        'row it could show', () {
      final track = Track.fromJson(hologram());

      expect(track.unread, isNotNull);
      expect(track.unread!.kindWord, 'hologram');
      expect(track.id, const TrackId('holo-track'));
      expect(track.name, 'Hologram track');
      expect(track.cuts, isEmpty);
      expect(track.seLayers, isEmpty);
      expect(track.effects, isEmpty);
    });

    test('🎯goes back into a file as the file wrote it', () {
      expect(Track.fromJson(hologram()).toJson(), hologram());
    });

    test('🎯takes no cut or row — what it holds is in what its file wrote, '
        'which this build does not read, and the next save would lose it',
        () {
      final track = Track.fromJson(hologram());
      final read = createDefaultTrack();

      expect(() => track.copyWith(cuts: read.cuts), throwsArgumentError);
      expect(
        () => track.copyWith(seLayers: read.seLayers),
        throwsArgumentError,
      );
    });

    test('🎯nothing that falls back to 「the」 track takes it', () {
      final project = createDefaultProject();
      final unread = Track.fromJson(hologram());

      expect(
        firstTrackRead(project.copyWith(tracks: [unread, ...project.tracks])),
        project.tracks.first,
      );
      expect(firstTrackRead(project.copyWith(tracks: [unread])), isNull);
    });

    test('a file holding one opens, and saves it where it stood', () {
      final project = createDefaultProject();
      final json = project.toJson();
      final timeline = (json['timelines'] as List).first as Map;
      (timeline['tracks'] as List).insert(0, hologram());

      final read = Project.fromJson(json);

      expect(read.tracks.first.unread, isNotNull);
      expect(read.tracks.last.unread, isNull);
      final again = read.toJson();
      expect(
        (((again['timelines'] as List).first as Map)['tracks'] as List)[0],
        hologram(),
      );
    });

    test('the track this build reads is written `video` and reads back as '
        'itself', () {
      final track = createDefaultTrack();

      expect(track.toJson()['type'], 'video');
      expect(Track.fromJson(track.toJson()), track);
    });
  });
}
