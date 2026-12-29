import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_sync.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_link_registry.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/project_timeline.dart';
import 'package:anicel/src/models/storyboard_video_row_name.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_id.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/track_transform_lane_carrier.dart';
import 'package:anicel/src/services/media/media_asset_uses.dart';
import 'package:anicel/src/services/persistence/cel_places.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/text/place_lines.dart';

/// A use of a pool file reads as the line a person finds it by (F-118): a
/// row by its cut and its name, a frame the way the save's lost-picture list
/// names a drawing — one line for a frame on a row, in both lists.
void main() {
  /// The ruler's plain count, as a session with the seconds display off
  /// hands it in.
  String counted(int frameIndex) => '${frameIndex + 1}';

  test('a row placed from the file reads as its cut and its name', () {
    expect(
      mediaAssetUseLine(
        const RowMediaUse(
          cutId: CutId('c1'),
          layerId: LayerId('walk'),
          owner: PlaceOwner('C1'),
          layerName: 'walk',
        ),
        framePlace: counted,
      ),
      'C1 · walk',
    );
  });

  test('a frame that carries the file reads the way the lost-picture list '
      'names a drawing', () {
    const place = DrawingCelPlace(
      owner: PlaceOwner('Video'),
      layerName: 'S1',
      celName: 'walk.mp4',
      blockStarts: [14],
    );
    expect(
      mediaAssetUseLine(
        const FrameMediaUse(
          trackId: TrackId('t1'),
          cutId: null,
          layerId: LayerId('s1'),
          frameId: FrameId('step'),
          place: place,
        ),
        framePlace: counted,
      ),
      'Video · S1 · walk.mp4 · 15',
    );
    expect(
      celPlaceLine(place, framePlace: counted),
      'Video · S1 · walk.mp4 · 15',
    );
  });

  test('an image row\'s unnamed cel reads as its cut and its row — the '
      'row\'s name is the picture\'s, and no empty part trails it', () {
    expect(
      celPlaceLine(
        const DrawingCelPlace(
          owner: PlaceOwner('C1'),
          layerName: 'BG',
          celName: '',
          blockStarts: [],
        ),
        framePlace: counted,
      ),
      'C1 · BG',
      reason: 'a drawing no block shows stands nowhere to be written',
    );
  });

  test('🚨handwriting on a conte block says the block it is on: an unnamed '
      'drawing\'s trails no empty part, and two blocks of one drawing are '
      'two lines', () {
    // ↩️「콘티 · C1 · 」 for both.
    String ink(String celName, int blockStart) => celPlaceLine(
      ConteRowInkPlace(
        owner: const PlaceOwner('C1'),
        celName: celName,
        blockStart: blockStart,
      ),
      framePlace: counted,
    );
    final conte = AppText.strings.panelConte;

    expect(ink('', 0), '$conte · C1 · 1');
    expect(ink('2', 0), '$conte · C1 · 2 · 1');
    expect(ink('2', 16), '$conte · C1 · 2 · 17');
  });

  test('🚨two cuts\' first pictures of a row B are two names, each its own '
      'cut\'s', () {
    // ↩️The window of an unread picture said 「B · 1번 칸」 of both.
    BrushFrameKey first(String cut) => BrushFrameKey(
      projectId: const ProjectId('p'),
      trackId: const TrackId('t'),
      cutId: CutId(cut),
      layerId: LayerId('$cut-b'),
      pictureId: const PictureId.first(FrameId('drawn')),
    );
    final project = Project(
      id: const ProjectId('p'),
      name: 'P',
      createdAt: DateTime.utc(2026),
      tracks: [
        Track(
          id: const TrackId('t'),
          name: 'V',
          cuts: [
            for (final cut in ['0401', '0402'])
              Cut(
                id: CutId(cut),
                name: cut,
                duration: 4,
                canvasSize: const CanvasSize(width: 8, height: 8),
                layers: [
                  Layer(
                    id: LayerId('$cut-b'),
                    name: 'B',
                    frames: [
                      Frame(id: const FrameId('drawn'), duration: 1, name: '1'),
                    ],
                    timeline: const {
                      0: TimelineExposure.drawing(FrameId('drawn'), length: 4),
                    },
                  ),
                ],
              ),
          ],
        ),
      ],
    );

    expect(
      celPlaceLines(project, [
        first('0402'),
        first('0401'),
      ], framePlace: counted),
      {first('0401'): '0401 · B · 1 · 1', first('0402'): '0402 · B · 1 · 1'},
    );
  });

  test('🗣️I-150: a place in another timeline says that timeline before '
      'what holds it, on every sheet', () {
    final away = PlaceOwner(
      'C1',
      away: ProjectTimeline(
        id: const TimelineId('pv'),
        number: 2,
        name: '예고',
        tracks: const [],
      ),
    );
    String said(CelPlace place) => celPlaceLine(place, framePlace: counted);
    final strings = AppText.strings;

    expect(
      said(
        DrawingCelPlace(
          owner: away,
          layerName: 'BG',
          celName: '',
          blockStarts: const [],
        ),
      ),
      '예고 · C1 · BG',
    );
    expect(
      said(ConteRowInkPlace(owner: away, celName: '1', blockStart: 8)),
      '${strings.panelConte} · 예고 · C1 · 1 · 9',
    );
    expect(said(EnvelopeInkPlace(away)), '${strings.panelEnvelope} · 예고 · C1');
    expect(
      said(TimesheetInkPlace(away)),
      '${strings.panelTimesheet} · 예고 · C1',
    );
  });

  group('🗣️F-284 — a frame\'s line ends with where its blocks start', () {
    // 유저 2026-10-04: 「링크된 오디오 링크버튼눌러서 쓰는곳 확인할때,
    // 인덱스도 표시. 예를들어 se는 지금 S1 등 트랙이름까지만 표시되는데,
    // S1의 15 … 이런 표기는 초+코마 표기로 바꾼거에 대응하도록 법 통일」.
    DrawingCelPlace sound(List<int> blockStarts) => DrawingCelPlace(
      owner: const PlaceOwner('Video'),
      layerName: 'S1',
      celName: '',
      blockStarts: blockStarts,
    );

    test('a sound, which has no name: its row, then its frame', () {
      expect(
        celPlaceLine(sound(const [14]), framePlace: counted),
        'Video · S1 · 15',
      );
    });

    test('a drawing several blocks show: every block, in the row\'s '
        'order', () {
      expect(
        celPlaceLine(sound(const [0, 14, 30]), framePlace: counted),
        'Video · S1 · 1, 15, 31',
      );
    });

    test('🚨the frame is written by the notation handed in — the '
        'line has none of its own', () {
      expect(
        celPlaceLine(
          sound(const [14, 24]),
          framePlace: (frame) => '${frame ~/ 24}+${frame % 24 + 1}',
        ),
        'Video · S1 · 0+15, 1+1',
      );
    });
  });

  test('a V row is asked for by its lanes\' id and says its label — its '
      'timeline first where that is not the open one', () {
    Track track(String id) => Track(id: TrackId(id), name: 'V', cuts: const []);
    final project = Project(
      id: const ProjectId('p'),
      name: 'P',
      createdAt: DateTime.utc(2026),
      timelines: [
        ProjectTimeline(
          id: const TimelineId('main'),
          number: 1,
          tracks: [track('t1'), track('t2')],
        ),
        ProjectTimeline(
          id: const TimelineId('pv'),
          number: 2,
          name: '예고',
          tracks: [track('away')],
        ),
      ],
    );
    List<String> linesOf(String id) =>
        rowPlaceLines(project, trackTransformLaneCarrierId(TrackId(id)));

    expect(linesOf('t1'), [storyboardVideoRowName(0)]);
    expect(linesOf('t2'), [storyboardVideoRowName(1)]);
    expect(linesOf('away'), ['예고 · ${storyboardVideoRowName(0)}']);
    expect(linesOf('gone'), isEmpty);
  });

  group('linkPartnerLines — where a linked row\'s pictures are shared', () {
    // 🗣️유저 2026-09-25: 「링크버튼통해서 어디랑 링크되고있는지만 제대로
    // 표시하게」.
    Layer row(String id, String name) =>
        Layer(id: LayerId(id), name: name, frames: const []);
    Cut cut(String id, List<Layer> layers) => Cut(
      id: CutId(id),
      name: id.toUpperCase(),
      layers: layers,
      duration: 4,
      canvasSize: const CanvasSize(width: 8, height: 8),
    );
    LayerLinkMember member(String cutId, String layerId) => LayerLinkMember(
      trackId: const TrackId('t1'),
      cutId: CutId(cutId),
      layerId: LayerId(layerId),
    );
    final project = Project(
      id: const ProjectId('p'),
      name: 'P',
      createdAt: DateTime.utc(2026),
      tracks: [
        Track(
          id: const TrackId('t1'),
          name: 'V',
          cuts: [
            cut('c1', [row('bg', 'BG'), row('a', 'A')]),
            cut('c2', [row('bg2', 'BG')]),
            cut('c3', [row('book', 'BOOK')]),
          ],
        ),
      ],
      linkRegistry: LayerLinkRegistry(
        groups: [
          LayerLinkGroup(
            id: 'g',
            members: [
              member('c1', 'bg'),
              member('c2', 'bg2'),
              member('c3', 'book'),
              member('c3', 'gone'),
            ],
          ),
        ],
      ),
    );

    test('every OTHER member, as a row reads — the row itself is not its '
        'own partner, and a member whose row is gone is not listed', () {
      expect(
        linkPartnerLines(
          project,
          cutId: const CutId('c1'),
          layerId: const LayerId('bg'),
        ),
        ['C2 · BG', 'C3 · BOOK'],
      );
      expect(
        linkPartnerLines(
          project,
          cutId: const CutId('c3'),
          layerId: const LayerId('book'),
        ),
        ['C1 · BG', 'C2 · BG'],
      );
    });

    // 🗣️I-150 (유저 2026-11-03): 「소재위치 표시할때 트랙위치도 표시」 — and
    // board I-150-Q3's recommended answer: away from the open one only.
    test('a partner in another timeline says that timeline first; one in '
        'the open timeline does not', () {
      final cuts = project.tracks.single.cuts;
      Project apart({required TimelineId open}) => project.copyWith(
        timelines: [
          ProjectTimeline(
            id: const TimelineId('main'),
            number: 1,
            tracks: [
              Track(
                id: const TrackId('t1'),
                name: 'V',
                cuts: cuts.take(2).toList(),
              ),
            ],
          ),
          ProjectTimeline(
            id: const TimelineId('pv'),
            number: 2,
            name: '예고',
            tracks: [
              Track(id: const TrackId('t2'), name: 'V', cuts: [cuts.last]),
            ],
          ),
        ],
        currentTimelineId: open,
      );

      expect(
        linkPartnerLines(
          apart(open: const TimelineId('main')),
          cutId: const CutId('c1'),
          layerId: const LayerId('bg'),
        ),
        ['C2 · BG', '예고 · C3 · BOOK'],
      );
      final first = AppText.strings.timelineNumbered(1);
      expect(
        linkPartnerLines(
          apart(open: const TimelineId('pv')),
          cutId: const CutId('c3'),
          layerId: const LayerId('book'),
        ),
        ['$first · C1 · BG', '$first · C2 · BG'],
        reason: 'a timeline with no name of its own says its number name',
      );
    });

    // 🗣️I-150-Q3 (유저 2026-11-03): 「배지에도 겸용이란 이름이아니라
    // 동기컷? 뭐 그런식으로 따로 표시」 — and 「소재위치 표시할때 트랙위치도
    // 표시」: away from the open timeline, each says its timeline first.
    test("a 동기컷's other cut is listed apart, not as a 겸용 — the 겸용 of "
        'it in a third timeline is', () {
      final cuts = project.tracks.single.cuts;
      Track track(String id, Cut cut) =>
          Track(id: TrackId(id), name: 'V', cuts: [cut]);
      final synced = project.copyWith(
        timelines: [
          ProjectTimeline(
            id: const TimelineId('main'),
            number: 1,
            tracks: [track('t1', cuts[0])],
          ),
          ProjectTimeline(
            id: const TimelineId('pv'),
            number: 2,
            name: '예고',
            tracks: [track('t2', cuts[1])],
          ),
          ProjectTimeline(
            id: const TimelineId('cm'),
            number: 3,
            tracks: [track('t3', cuts[2])],
          ),
        ],
        currentTimelineId: const TimelineId('main'),
        linkRegistry: project.linkRegistry.copyWith(
          syncs: [
            CutSync(id: 's', cuts: const [CutId('c1'), CutId('c2')]),
          ],
        ),
      );

      expect(
        linkPartnerLines(
          synced,
          cutId: const CutId('c1'),
          layerId: const LayerId('bg'),
        ),
        ['${AppText.strings.timelineNumbered(3)} · C3 · BOOK'],
        reason: 'C2 · BG is the row itself, standing in 예고',
      );
      expect(syncPartnerLines(synced, cutId: const CutId('c1')), [
        '예고 · C2',
      ]);
      expect(syncPartnerLines(synced, cutId: const CutId('c3')), isEmpty);
      expect(cutPlaceLine(synced, const CutId('c1')), 'C1');
      expect(cutPlaceLine(synced, const CutId('gone')), isNull);
    });

    test('an unlinked row has no partners — and no badge', () {
      expect(
        linkPartnerLines(
          project,
          cutId: const CutId('c1'),
          layerId: const LayerId('a'),
        ),
        isEmpty,
      );
    });
  });
}
