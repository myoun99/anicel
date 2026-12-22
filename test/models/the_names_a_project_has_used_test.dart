import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/media_asset.dart';
import 'package:anicel/src/models/names_used.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_run_behavior.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🗣️I-236 (유저 2026-12-22): 「프로젝트에 썼던 이름들 눌러서 간편하게
/// 쓸수있도록」 — what a name's ▾ lists is what the project says at that
/// moment, the one written most first.
void main() {
  /// A project whose first SE row has a block a name of [spoken], a frame each.
  Project speaking(
    List<String?> spoken, {
    List<MediaAsset> pool = const [],
    int? ghostsOfTheLast,
  }) {
    final project = createDefaultProject();
    final track = project.tracks.single;
    final [first, ...others] = track.seLayers;
    return project.copyWith(
      mediaAssets: pool,
      tracks: [
        track.copyWith(
          seLayers: [
            first.copyWith(
              frames: [
                for (final (at, name) in spoken.indexed)
                  Frame(id: FrameId('f$at'), duration: 1, seName: name),
              ],
              timeline: {
                for (final at in spoken.indexed.map((each) => each.$1))
                  at: TimelineExposure.drawing(FrameId('f$at'), length: 1),
                for (var held = 0; held < (ghostsOfTheLast ?? 0); held += 1)
                  spoken.length + held: TimelineExposure.drawing(
                    FrameId('f${spoken.length - 1}'),
                    length: 1,
                    ghostOf: const TimelineRunEdgeGhost(
                      side: TimelineRunEdgeSide.end,
                      mode: TimelineRunEdgeMode.repeat,
                    ),
                  ),
              },
            ),
            ...others,
          ],
        ),
      ],
    );
  }

  test('🎯who speaks: the one with the most blocks first, and of two with as '
      'many the one met first — each once', () {
    expect(
      speakersUsedIn(speaking(['母', 'B子', 'A子', 'A子', 'B子', 'A子'])),
      ['A子', 'B子', '母'],
    );
    expect(speakersUsedIn(speaking(['B子', 'A子'])), ['B子', 'A子']);
  });

  test('a block with no name says none, and a space round one is not of it', () {
    expect(speakersUsedIn(speaking([null, '', '  ', ' A子', 'A子 '])), ['A子']);
    expect(speakersUsedIn(speaking(const [])), isEmpty);
  });

  test('what repeats of itself is not written again', () {
    expect(
      speakersUsedIn(speaking(['A子', 'A子', 'B子'], ghostsOfTheLast: 5)),
      ['A子', 'B子'],
    );
  });

  test('🎯the tag a sound of the pool is placed with is a speaker\'s', () {
    MediaAsset sound(String path, {String? tag}) => MediaAsset(
      path: path,
      name: path,
      preset: MediaPreset(seName: tag),
    );
    expect(
      speakersUsedIn(
        speaking(
          ['A子'],
          pool: [sound('C:/a.wav', tag: 'C男'), sound('C:/b.wav')],
        ),
      ),
      ['A子', 'C男'],
    );
  });

  test('🎯who works on it: the work\'s staff and each cut\'s, whichever stage '
      'the name is of', () {
    const conte = LayerMark(process: LayerProcess.conte);
    const key = LayerMark(process: LayerProcess.key);
    const inbetween = LayerMark(process: LayerProcess.inbetween);
    final project = createDefaultProject();
    final track = project.tracks.single;
    final cut = track.cuts.single;
    expect(staffUsedIn(project), isEmpty);
    expect(
      staffUsedIn(
        project.copyWith(
          timesheetInfo: project.timesheetInfo.withStaffName(conte, '佐藤'),
          tracks: [
            track.copyWith(
              cuts: [
                cut.copyWith(
                  metadata: cut.metadata
                      .withStaffName(key, '田中')
                      .withStaffName(inbetween, '田中'),
                ),
              ],
            ),
          ],
        ),
      ),
      ['田中', '佐藤'],
    );
  });
}
