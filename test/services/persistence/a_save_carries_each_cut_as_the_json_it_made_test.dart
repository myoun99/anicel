import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_timeline.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timeline_id.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/editing/default_cut_helpers.dart';
import 'package:anicel/src/services/persistence/anicel_file_service.dart';
import 'package:anicel/src/services/persistence/anicel_incremental_writer.dart';
import 'package:anicel/src/services/persistence/anicel_project_archive.dart';
import 'package:anicel/src/services/persistence/save_stretch.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_track_of_a_kind_unread.dart';
import '../../helpers/cel_text_fixture.dart';
import '../../helpers/project_scratch_folder.dart';

/// 🔬F-534 (card a-save-of-the-1500-cut-file-holds-the-hand-nine-seconds,
/// 11-30): every save carried the whole project into its isolate — the
/// copy made on the screen's own isolate — and wrote all of its JSON again.
/// A save carries each cut as the JSON it made of it, and makes only the
/// cuts that are new since ([AnicelProjectPieces]).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// Two timelines; the open one with a track of three cuts and a track of
  /// none — named in Korean and with an emoji, so the bytes are UTF-8 the
  /// whole way, and with what JSON escapes (a quote, a tab, a control, a
  /// lone surrogate): a cut's JSON is written straight to bytes, and those
  /// must be the bytes the string would have made. [tag] keeps one test's
  /// cuts from being another's.
  Project aProject(String tag) {
    Track track(String id, List<String> cuts) => createDefaultTrack(
      trackId: TrackId('$tag-$id'),
    ).copyWith(
      cuts: [
        for (final cut in cuts)
          createDefaultCut(
            cutId: CutId('$tag-$cut'),
            name: '컷 $cut 🎬 "\t\u0001\uD800',
            layerId: LayerId('$tag-$cut-row'),
          ),
      ],
    );
    return createDefaultProject().copyWith(
      timelines: [
        ProjectTimeline(
          id: TimelineId('$tag-a'),
          number: 1,
          tracks: [
            track('a1', ['1']),
          ],
        ),
        ProjectTimeline(
          id: TimelineId('$tag-b'),
          number: 2,
          name: '본편',
          tracks: [
            track('b1', ['2', '3', '4']),
            track('b2', []),
          ],
        ),
      ],
      currentTimelineId: TimelineId('$tag-b'),
    );
  }

  /// What one `jsonEncode` of the whole manifest writes — the bytes the
  /// pieces must come to.
  List<int> wholeJson(Project project, {Map<String, Object?>? resume}) =>
      utf8.encode(
        jsonEncode({
          'formatVersion': anicelFormatVersion,
          'readableFrom': anicelReadableFromFormatVersion,
          'project': project.toJson(),
          'resume': ?resume,
        }),
      );

  /// [project] with the second cut of its open timeline's first track
  /// renamed — the one cut that changed.
  Project oneCutRenamed(Project project, String name) {
    final open = project.timelines.last;
    final track = open.tracks.first;
    return project.copyWith(
      timelines: [
        project.timelines.first,
        open.copyWith(
          tracks: [
            track.copyWith(
              cuts: [
                track.cuts[0],
                track.cuts[1].copyWith(name: name),
                track.cuts[2],
              ],
            ),
            ...open.tracks.skip(1),
          ],
        ),
      ],
    );
  }

  test('🚨the manifest in pieces is the very bytes one jsonEncode of the '
      'whole project writes', () {
    final project = aProject('whole');
    const resume = {'cut': '컷 3', 'frame': 2};

    final bytes = AnicelProjectPieces.of(project).jsonBytes(
      sessionFields: const AnicelSessionFields(resume: resume),
    );

    expect(bytes, wholeJson(project, resume: resume));
  });

  test('🚨a track of a kind this build has no word for goes into the '
      'manifest as its file wrote it, its cuts with it', () {
    final project = aProject('unread').withTracksOfEveryTimeline(
      (tracks) => [
        ...tracks,
        aTrackOfAKindUnread(
          wrote: {
            'cuts': [
              {'beam': 3},
            ],
          },
        ),
      ],
    );

    final bytes = AnicelProjectPieces.of(project).jsonBytes();

    expect(bytes, wholeJson(project));
    expect(utf8.decode(bytes), contains('"cuts":[{"beam":3}]'));
  });

  test('🚨a cut that changed is made again; every other cut is carried as '
      'the JSON it made', () {
    final first = aProject('changed');
    final made = AnicelProjectPieces.of(first);
    expect(made.cutsToMake, 4, reason: 'premise: none made yet');
    made.jsonBytes();

    final again = AnicelProjectPieces.of(first);
    final changed = oneCutRenamed(first, '바뀐 컷');
    final pieces = AnicelProjectPieces.of(changed);
    final bytes = pieces.jsonBytes();

    expect(again.cutsToMake, 0, reason: 'every cut was made once');
    expect(pieces.cutsToMake, 1, reason: 'only the renamed cut is new');
    expect(
      bytes,
      wholeJson(changed),
      reason: 'the renamed cut is written as it is now, not as it was made',
    );
  });

  /// 🔬F-534: the cuts not made yet crossed to the save's isolate as cuts,
  /// copied with the screen standing still.
  test('🎯the cuts not made yet are made HERE, a stretch at a time — the '
      'screen taking its turn between two — and what crosses is bytes',
      () async {
    final project = aProject('stretches');

    final making = AnicelProjectPieces.of(project).madeHere(
      stretch: Duration.zero,
    );

    expect(
      AnicelProjectPieces.of(project).cutsToMake,
      3,
      reason: 'one cut, and then the screen\'s turn',
    );
    // What waits behind a frame waits on the event loop: a turn that let
    // only microtasks in would make every cut before this is heard.
    int? leftWhenTheScreenTurned;
    Timer.run(
      () => leftWhenTheScreenTurned = AnicelProjectPieces.of(
        project,
      ).cutsToMake,
    );
    final pieces = await making;
    expect(
      leftWhenTheScreenTurned,
      greaterThan(0),
      reason: 'the screen had its turn while cuts were still left',
    );
    expect(pieces.cutsToMake, 0, reason: 'nothing crosses as a cut');
    expect(AnicelProjectPieces.of(project).cutsToMake, 0, reason: 'kept here');
    expect(pieces.jsonBytes(), wholeJson(project));
  });

  group('what a save made is kept on this side, for the next', () {
    late String path;
    late BrushFrameStore store;

    setUp(() async {
      final directory = await Directory.systemTemp.createTemp('qa-cut-json');
      deleteAfterSessionEnds(directory);
      path = '${directory.path}/cuts.anicel';
      store = BrushFrameStore()
        ..storeBakedSurface(
          BrushFrameKey(
            projectId: celTextTestKey.projectId,
            trackId: celTextTestKey.trackId,
            cutId: celTextTestKey.cutId,
            layerId: celTextTestKey.layerId,
            pictureId: const PictureId.first(FrameId('one')),
          ),
          drawingOf({
            TileCoord(x: 0, y: 0): tileFilledWith([9, 9, 9, 255]),
          }),
        );
    });

    test('a whole write — the first save — and an append after it',
        () async {
      final first = aProject('saved');
      await const AnicelFileService().save(
        project: first,
        brushFrameStore: store,
        filePath: path,
      );
      expect(
        AnicelProjectPieces.of(first).cutsToMake,
        0,
        reason: 'the whole write made every cut here, and kept it',
      );

      final changed = oneCutRenamed(first, '두 번째 저장');
      final stretches = <SaveStretch>[];
      await const AnicelFileService().save(
        project: changed,
        brushFrameStore: store,
        filePath: path,
        onStretch: stretches.add,
      );

      expect(
        stretches,
        contains(SaveStretch.compacting),
        reason: 'premise: the second save appended',
      );
      expect(
        AnicelProjectPieces.of(changed).cutsToMake,
        0,
        reason: 'the append made the renamed cut here, and kept it',
      );
      final layout = parseAnicelZipLayoutFile(path);
      final entry = layout.projectEntry()!;
      final raf = File(path).openSync();
      try {
        raf.setPositionSync(entry.dataOffset);
        final json = decodeAnicelProjectEntryBytes(
          entry.name,
          raf.readSync(entry.length),
        );
        expect(json, wholeJson(changed), reason: 'what the file holds');
      } finally {
        raf.closeSync();
      }
    });
  });
}
