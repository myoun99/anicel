import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/audio_clip.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/envelope/cut_envelope_ink_keys.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/project_timeline.dart';
import 'package:anicel/src/models/timeline_id.dart';
import 'package:anicel/src/models/timesheet_info.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timesheet_ink_keys.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/media/media_asset_uses.dart';
import 'package:anicel/src/services/persistence/cel_places.dart';
import '../../helpers/reference_to.dart';

/// 🚨★★★WHERE A POOL FILE IS USED IS ONE ANSWER (F-118).
///
/// 유저 2026-09-12: 「미디어풀의 타임라인에서 쓰는중 버튼, 정확히 어디서
/// 쓰는건지 모르겠음 … 어디서 쓰는지 리스트로 표시하도록」 — and a remove
/// that asks and then takes the uses away. The mark, the list and the
/// removal all read [mediaAssetUsesOf].
void main() {
  const movie = r'C:\media\walk.mp4';
  const clap = r'C:\media\clap.wav';

  Frame frame(String id, {String? name}) =>
      Frame(id: FrameId(id), duration: 1, name: name);

  Layer picture(String id, String name, {String? reference}) => Layer(
    id: LayerId(id),
    name: name,
    frames: [frame('$id-cel')],
    timeline: {0: TimelineExposure.drawing(FrameId('$id-cel'), length: 4)},
    mediaReference: reference == null
        ? null
        : referenceTo(reference),
  );

  Cut cut(String id, String name, List<Layer> layers) => Cut(
    id: CutId(id),
    name: name,
    duration: 12,
    canvasSize: const CanvasSize(width: 640, height: 360),
    layers: layers,
  );

  final project = Project(
    id: const ProjectId('uses'),
    name: 'Uses',
    createdAt: DateTime.utc(2026, 9, 15),
    tracks: [
      Track(
        id: const TrackId('video'),
        name: 'Video',
        cuts: [
          cut('c1', 'C1', [
            picture('plain', 'A'),
            picture('walk-1', 'walk', reference: movie),
          ]),
          cut('c2', 'C2', [
            picture('walk-2', 'walk again', reference: movie),
          ]),
        ],
        seLayers: [
          Layer(
            id: const LayerId('s1'),
            name: 'S1',
            kind: LayerKind.se,
            frames: [
              frame('step', name: 'walk.mp4'),
              frame('blank', name: ' '),
              frame('hit', name: 'clap'),
            ],
            timeline: {
              0: const TimelineExposure.drawing(FrameId('step'), length: 4),
              4: const TimelineExposure.drawing(FrameId('blank'), length: 2),
              6: const TimelineExposure.drawing(FrameId('hit'), length: 2),
            },
            audioClips: [
              AudioClip(filePath: movie, frameId: const FrameId('step')),
              // The same frame linking the file twice is ONE use.
              AudioClip(
                filePath: movie,
                frameId: const FrameId('step'),
                offsetFrames: 2,
              ),
              AudioClip(filePath: movie, frameId: const FrameId('blank')),
              AudioClip(filePath: clap, frameId: const FrameId('hit')),
              // REC1-A: a link to a frame the row no longer holds.
              AudioClip(filePath: movie, frameId: const FrameId('gone')),
            ],
          ),
        ],
      ),
    ],
  );

  /// Which sheet of which cut, in this test's own words.
  String sheetSaid(CelPlace place) => switch (place) {
    EnvelopeInkPlace(:final owner) => 'envelope ${owner.name}',
    TimesheetInkPlace(:final owner) => 'timesheet ${owner.name}',
    _ => 'elsewhere',
  };

  String described(MediaAssetUse use) => switch (use) {
    WorkPictureMediaUse(:final picture) => 'work ${picture.name}',
    CutPaperMediaUse(:final cutId) => 'paper ${cutId.value}',
    RowMediaUse(
      :final cutId,
      :final layerId,
      :final owner,
      :final layerName,
    ) =>
      'row ${cutId.value}/${layerId.value} = ${owner.name} · $layerName',
    FrameMediaUse(
      :final trackId,
      :final cutId,
      :final layerId,
      :final frameId,
      :final place,
    ) =>
      'frame ${trackId.value}/${cutId?.value}/${layerId.value}/'
          '${frameId.value} = ${place.owner.name} · ${place.layerName} · '
          '${place.celName} @${place.blockStarts}',
    SheetPhotoMediaUse(:final key, :final place) =>
      'sheet ${key.cutId.value}/'
          '${key.pictureId.cel.envelopeBox ?? 'p${key.pictureId.cel.sheetPage}'} = '
          '${sheetSaid(place)}',
  };

  List<String> usesOf(String path) => [
    for (final use in mediaAssetUsesOf(project, path)) described(use),
  ];

  test('🚨every use of the file, in the order the project holds its rows — '
      'the frames that carry it as a sound, once each and only while the row '
      'holds them, then the rows placed from it', () {
    expect(usesOf(movie), [
      // F-284: with the frames its blocks start on (유저 2026-10-04:
      // 「쓰는곳 확인할때, 인덱스도 표시 … S1의 15」).
      'frame video/null/s1/step = Video · S1 · walk.mp4 @[0]',
      // A frame named nothing is found by what the timeline prints — on an
      // SE row, nothing at all (유저 2026-09-26: 「애니메이션 이외 레이어는
      // 이름없으면 진짜 이름없도록」), so the list names the row alone
      // (`celPlaceLine`). ↩️It printed the in-between mark until then.
      'frame video/null/s1/blank = Video · S1 ·  @[4]',
      'row c1/walk-1 = C1 · walk',
      'row c2/walk-2 = C2 · walk again',
    ]);
  });

  // 🗣️I-150 (유저 2026-11-03): 「소재위치 표시할때 트랙위치도 표시」 — the
  // pool is the timelines' one, so a file is used in each.
  test('a use in another timeline knows that timeline; one in the open '
      'timeline does not', () {
    final track = project.tracks.single;
    final apart = project.copyWith(
      timelines: [
        ProjectTimeline(
          id: const TimelineId('main'),
          number: 1,
          tracks: [
            track.copyWith(cuts: [track.cuts.first]),
          ],
        ),
        ProjectTimeline(
          id: const TimelineId('pv'),
          number: 2,
          tracks: [
            track.copyWith(
              id: const TrackId('pv-video'),
              cuts: [track.cuts.last],
              seLayers: const [],
            ),
          ],
        ),
      ],
      currentTimelineId: const TimelineId('main'),
    );

    expect(
      [
        for (final use in mediaAssetUsesOf(apart, movie))
          switch (use) {
            RowMediaUse(:final cutId, :final owner) =>
              '${cutId.value} ${owner.away?.id.value}',
            FrameMediaUse(:final frameId, :final place) =>
              '${frameId.value} ${place.owner.away?.id.value}',
            _ => 'elsewhere',
          },
      ],
      ['step null', 'blank null', 'c1 null', 'c2 pv'],
    );
  });

  test('🚨the work\'s pictures are uses of the file they are taken from — '
      'the work\'s first, then its rows', () {
    final pictured = project.copyWith(
      timesheetInfo: WorkPicture.cover.withPath(
        WorkPicture.logo.withPath(project.timesheetInfo, movie),
        movie,
      ),
    );

    expect(
      [for (final use in mediaAssetUsesOf(pictured, movie)) described(use)],
      ['work logo', 'work cover', ...usesOf(movie)],
    );
  });

  test('🚨a sheet whose ink carries the file as a photo is a use of it '
      '(I-97) — after the project\'s own, as the sheets stand, once a cel '
      'however often the cel shows it', () {
    const walk = 'C:/media/walk.mp4';
    final sheets = {
      timesheetInkPageKey(const CutId('c1'), 0): [walk],
      envelopeInkBoxKey(const CutId('c2'), 'memo'): [walk, walk],
      envelopeInkBoxKey(const CutId('c1'), 'memo'): ['C:/media/clap.wav'],
      envelopeInkBoxKey(const CutId('c1'), 'cel'): ['C:/x.png', walk],
    };

    expect(
      [
        for (final use in mediaAssetUsesOf(
          project,
          movie,
          sheetPhotos: sheets,
        ))
          described(use),
      ],
      [
        ...usesOf(movie),
        'sheet c1/cel = envelope C1',
        'sheet c2/memo = envelope C2',
        'sheet c1/p0 = timesheet C1',
      ],
    );
  });

  test('a file used somewhere else has only its own uses, and a file '
      'nothing uses has none', () {
    expect(usesOf(clap), ['frame video/null/s1/hit = Video · S1 · clap @[6]']);
    expect(mediaAssetUsesOf(project, r'C:\media\unused.png'), isEmpty);
  });
}
