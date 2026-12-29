import 'package:flutter_test/flutter_test.dart';
import '../helpers/run_edge_fixtures.dart';
import 'package:anicel/src/models/audio_clip.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/media_asset.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/project_lookup.dart';

// Direct coverage for the shared Project -> Track -> Cut -> Layer lookups.
// Command tests used to each carry a private copy of these walks (the
// `_cutById`/`_layerById` reimplementations); those now call these functions,
// but nothing named them directly, so this pins their found / not-found and
// track-owned-SE behaviour.
Cut _cut(String id, {List<Layer> layers = const []}) => Cut(
  id: CutId(id),
  name: id,
  duration: 1,
  canvasSize: const CanvasSize(width: 8, height: 8),
  layers: layers,
);

Layer _layer(String id) => Layer(
  id: LayerId(id),
  name: id,
  frames: const [],
  kind: LayerKind.animation,
);

Project _project({
  List<Cut> cuts = const [],
  List<Layer> seLayers = const [],
  List<MediaAsset> mediaAssets = const [],
}) => Project(
  id: const ProjectId('p'),
  name: 'p',
  createdAt: DateTime.utc(2026, 6, 11),
  tracks: [
    Track(id: const TrackId('t'), name: 't', cuts: cuts, seLayers: seLayers),
  ],
  mediaAssets: mediaAssets,
);

Layer _seLayer(String id, List<String> clipPaths) => Layer(
  id: LayerId(id),
  name: id,
  frames: const [],
  kind: LayerKind.se,
  audioClips: [
    for (final path in clipPaths)
      AudioClip(filePath: path, frameId: FrameId('$id-frame')),
  ],
);

MediaAsset _asset(String path, MediaAssetKind kind, {bool carried = true}) =>
    MediaAsset(
      path: path,
      name: path,
      kind: kind,
      carriedAs: carried ? (token: 'c1', modified: null) : null,
    );

void main() {
  group('project_lookup', () {
    test('requireCut returns the matching cut and throws when absent', () {
      final project = _project(cuts: [_cut('a'), _cut('b')]);

      expect(requireCut(project, const CutId('b')).id, const CutId('b'));
      expect(
        () => requireCut(project, const CutId('missing')),
        throwsStateError,
      );
    });

    test('requireCutPosition is ONE walk — the holding track, the cut and '
        'its index are its projections, and an absent id throws', () {
      final project = _project(cuts: [_cut('a'), _cut('b')]);

      final position = requireCutPosition(project, const CutId('b'));
      expect(position.track.id, const TrackId('t'));
      expect(position.trackId, const TrackId('t'));
      expect(position.cut.id, const CutId('b'));
      expect(position.cutId, const CutId('b'));
      expect(position.cutIndex, 1);
      expect(position.cutCount, 2);
      expect(
        () => requireCutPosition(project, const CutId('missing')),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            'Cut not found: missing',
          ),
        ),
      );
    });

    test('cutPositionOf answers null for an id that lives nowhere', () {
      final project = _project(cuts: [_cut('a')]);

      expect(cutPositionOf(project, const CutId('missing')), isNull);
      expect(
        cutPositionOf(project, const CutId('a'))?.cut.id,
        const CutId('a'),
      );
    });

    // 🔬Card conte-view-playback-costs-three-times-the-cpu-on-a-1500-cut-
    // file (2026-12-03): a storyboard run over 1500 cuts asked it per row of
    // every picture it weighed, each ask a walk of every cut.
    test('cutPositionOf walks a project once — each ask after reads what the '
        'walk found — and a project made anew is walked anew', () {
      final project = _project(cuts: [_cut('a'), _cut('b'), _cut('a')]);
      final b = cutPositionOf(project, const CutId('b'));

      expect(b!.cutIndex, 1);
      expect(
        identical(cutPositionOf(project, const CutId('b')), b),
        isTrue,
        reason: 'read off the one walk, not walked again',
      );
      expect(
        cutPositionOf(project, const CutId('a'))!.cutIndex,
        0,
        reason: 'an id held twice is found where the walk met it first',
      );

      final turned = project.withTracksOfEveryTimeline(
        (tracks) => [
          for (final track in tracks)
            track.copyWith(cuts: track.cuts.reversed.toList()),
        ],
      );
      expect(cutPositionOf(turned, const CutId('b'))!.cutIndex, 1);
      expect(cutPositionOf(turned, const CutId('a'))!.cutIndex, 0);
      expect(
        identical(cutPositionOf(turned, const CutId('b')), b),
        isFalse,
        reason: 'a project made anew is walked anew',
      );
    });

    test('brushFrameKeyIn keys a cel once a project — each ask after is '
        'answered the one key — and a project made anew keys it anew, on '
        'the track that holds its cut there', () {
      final a = _cut('a');
      final project = Project(
        id: const ProjectId('p'),
        name: 'p',
        createdAt: DateTime.utc(2026, 12, 3),
        tracks: [
          Track(id: const TrackId('t1'), name: 't1', cuts: [a]),
          Track(id: const TrackId('t2'), name: 't2', cuts: const []),
        ],
      );
      const row = LayerId('row');
      const frame = FrameId('f1');
      final key = brushFrameKeyIn(
        project,
        a,
        row,
        const PictureId.first(frame),
      );

      expect(key.trackId, const TrackId('t1'));
      expect(
        identical(brushFrameKeyIn(
          project,
          a,
          row,
          const PictureId.first(frame),
        ), key),
        isTrue,
        reason: 'one key a cel, not one an ask',
      );
      expect(
        identical(brushFrameKeyIn(
          project,
          a,
          row,
          const PictureId.first(FrameId('f2')),
        ), key),
        isFalse,
        reason: 'another cel is keyed by a key of its own',
      );

      final moved = project.withTracksOfEveryTimeline(
        (tracks) => [
          tracks[0].copyWith(cuts: const []),
          tracks[1].copyWith(cuts: [a]),
        ],
      );
      expect(
        brushFrameKeyIn(moved, a, row, const PictureId.first(frame)).trackId,
        const TrackId('t2'),
        reason: 'a project made anew keys its cels as it stands',
      );
    });

    test('requireLayer is cut-scoped: found, wrong cut, missing layer', () {
      final project = _project(
        cuts: [
          _cut('a', layers: [_layer('la')]),
          _cut('b', layers: [_layer('lb')]),
        ],
      );

      expect(
        requireLayer(
          project,
          cutId: const CutId('a'),
          layerId: const LayerId('la'),
        ).id,
        const LayerId('la'),
      );
      // Layer lb lives in cut b, so it is not found scoped to cut a.
      expect(
        () => requireLayer(
          project,
          cutId: const CutId('a'),
          layerId: const LayerId('lb'),
        ),
        throwsStateError,
      );
      expect(
        () => requireLayer(
          project,
          cutId: const CutId('missing'),
          layerId: const LayerId('la'),
        ),
        throwsStateError,
      );
    });

    test('cutIdOfLayer returns the owning cut, or null for track SE rows', () {
      final project = _project(
        cuts: [
          _cut('a', layers: [_layer('la')]),
        ],
        seLayers: [_layer('se')],
      );

      CutId? holding(String row) =>
          cutIdOfLayer(project, LayerId(row), standing: null);
      expect(holding('la'), const CutId('a'));
      // Track-owned SE rows have no owning cut.
      expect(holding('se'), isNull);
      expect(holding('missing'), isNull);
    });

    test('cutWritingRow is the cut holding the row, stood in or not — the '
        'one stood in for a row no cut holds (I-89-Q23)', () {
      final project = _project(
        cuts: [
          _cut('a', layers: [_layer('la')]),
          _cut('b', layers: [_layer('lb')]),
        ],
        seLayers: [_layer('se')],
      );
      const a = CutId('a');
      const b = CutId('b');

      expect(cutWritingRow(project, const LayerId('lb'), standing: a), b);
      expect(cutWritingRow(project, const LayerId('lb'), standing: null), b);
      expect(cutWritingRow(project, const LayerId('se'), standing: a), a);
      // A gap: nothing is stood in, and no cut holds a track's own row.
      expect(
        cutWritingRow(project, const LayerId('se'), standing: null),
        isNull,
      );
    });

    test('rowPoseSpace is the canvas of the cut writing the row — stood in '
        'or not — and the shot for a row posed in it', () {
      final wide = Cut(
        id: const CutId('b'),
        name: 'b',
        duration: 1,
        canvasSize: const CanvasSize(width: 16, height: 10),
        layers: [_layer('lb')],
      );
      final project = _project(
        cuts: [
          _cut('a', layers: [_layer('la')]),
          wide,
        ],
        seLayers: [_seLayer('se', const [])],
      );
      const a = CutId('a');
      final se = project.tracks.single.seLayers.single;

      expect(
        rowPoseSpace(project, wide.layers.single, standing: a),
        const CanvasSize(width: 16, height: 10),
        reason: 'b\'s canvas, not the one stood in',
      );
      expect(
        rowPoseSpace(project, se, standing: null),
        project.cameraSize,
        reason: 'an S row is posed in the shot, which a gap has too',
      );
      expect(
        rowPoseSpace(project, se, standing: const CutId('b')),
        project.cameraSize,
        reason: 'and in the shot whichever cut is stood in — not that '
            'cut\'s canvas',
      );
      expect(
        rowPoseSpace(project, _layer('nowhere'), standing: null),
        isNull,
        reason: 'a cut\'s kind of row with no cut to be posed in',
      );
    });

    test('requireLayerAnywhere reaches cut layers AND track-owned SE rows', () {
      final project = _project(
        cuts: [
          _cut('a', layers: [_layer('la')]),
        ],
        seLayers: [_layer('se')],
      );

      expect(
        requireLayerAnywhere(project, const LayerId('la')).id,
        const LayerId('la'),
      );
      expect(
        requireLayerAnywhere(project, const LayerId('se')).id,
        const LayerId('se'),
      );
      expect(
        () => requireLayerAnywhere(project, const LayerId('missing')),
        throwsStateError,
      );
    });

    group('requireMemoBlockAt — the block a memo is addressed to', () {
      const cel = FrameId('cel');
      final layer = Layer(
        id: const LayerId('row'),
        name: 'row',
        kind: LayerKind.animation,
        frames: [Frame(id: cel, duration: 1)],
        timeline: const {
          0: TimelineExposure.drawing(cel, length: 1),
          1: TimelineExposure.drawing(
            cel,
            length: 1,
            ghostOf: endHoldGhost,
          ),
        },
      );

      test('a real block start answers the entry itself', () {
        expect(
          identical(requireMemoBlockAt(layer, 0), layer.timeline[0]),
          isTrue,
        );
      });

      test('an index that starts no block is refused by name', () {
        expect(
          () => requireMemoBlockAt(layer, 5),
          throwsA(
            isA<StateError>().having(
              (error) => error.message,
              'message',
              'No exposure block starts at 5 on row.',
            ),
          ),
        );
      });

      test('a GHOST cell is refused — it is rederived, so a memo on it '
          'would be lost on the next run pass', () {
        expect(
          () => requireMemoBlockAt(layer, 1),
          throwsA(
            isA<StateError>().having(
              (error) => error.message,
              'message',
              'A ghost exposure is rederived, so it cannot hold a memo '
                  '(row at 1).',
            ),
          ),
        );
      });
    });
  });

  group('projectAudioSourcePaths', () {
    // 🪦This table used to say audio-only, and half its reason was real: a
    // conform read the WHOLE source into memory before any decoder could
    // reject it, so warming the pool blind cost a full read of every movie
    // on project open. The decoder takes a path and a span now, so that
    // half is gone — and a MOVIE HAS A SOUNDTRACK, which the old answer
    // had made unreachable.
    //
    // ⛔A still and a PDF are still left alone, and not to save a read:
    // they have nowhere to PUT an audio track. Warming one could only ever
    // learn what its format already says, and it would learn it again on
    // every open, because a source with no conform can never match one.
    //
    // The table is the contract: adding a kind without deciding this is a
    // failing test rather than a silent cost.
    for (final (kind, warmed) in const [
      (MediaAssetKind.audio, true),
      (MediaAssetKind.video, true),
      (MediaAssetKind.image, false),
      (MediaAssetKind.pdf, false),
    ]) {
      test('a ${kind.jsonValue} pool entry is '
          '${warmed ? 'warmed' : 'left alone'}', () {
        final project = _project(mediaAssets: [_asset('pool/file', kind)]);

        expect(
          projectAudioSourcePaths(project),
          warmed ? {'pool/file'} : isEmpty,
        );
      });
    }

    test('every kind has an answer — a new one cannot inherit somebody '
        'else\'s', () {
      // 🚨The predicate is exhaustive by switch, so this passes today by
      // construction. It is here for the day the enum grows in a branch
      // that did not touch this file: the table above would still be four
      // rows, and this is what notices.
      expect(
        MediaAssetKind.values.map(mediaKindCanCarrySound).length,
        MediaAssetKind.values.length,
      );
    });

    test('SE clips are warmed whatever the pool holds, and a path in both '
        'appears once', () {
      final project = _project(
        seLayers: [
          _seLayer('se1', ['voice.wav', 'shared.wav']),
          _seLayer('se2', ['footstep.wav']),
        ],
        mediaAssets: [
          _asset('shared.wav', MediaAssetKind.audio),
          _asset('bgm.wav', MediaAssetKind.audio),
          _asset('reference.mp4', MediaAssetKind.video),
        ],
      );

      expect(projectAudioSourcePaths(project), {
        'voice.wav',
        'shared.wav',
        'footstep.wav',
        'bgm.wav',
        // 🚨The movie is IN here, and that is the point of the round: its
        // soundtrack is a sound the project references, and a filter that
        // kept it out was the reason 「the importer cannot see video audio」
        // stood as a bug for months.
        'reference.mp4',
      });
    });
  });

  group('what the project carries', () {
    test('the pool decides, and CARRIED is the whole answer', () {
      final project = _project(
        mediaAssets: [
          _asset('bgm.wav', MediaAssetKind.audio),
          _asset('board.png', MediaAssetKind.image),
          _asset('conte.pdf', MediaAssetKind.pdf),
          _asset('reference.mp4', MediaAssetKind.video),
        ],
      );

      expect(projectArchivedMediaPaths(project), {
        'bgm.wav',
        'board.png',
        'conte.pdf',
        // The movie too, because this fixture says it is carried. The
        // kind used to veto that here, which meant a flag the user had
        // set said yes while the save said no.
        'reference.mp4',
      });
    });

    test('an SE clip is not a registration', () {
      // A clip references audio by path and gets warmed for playback, but
      // what the project CARRIES is what the pool holds. A clip pointing
      // at an unregistered file stays a reference like any other, and
      // packing it would put bytes in the archive that nothing in the pool
      // could ever name again.
      final project = _project(
        seLayers: [
          _seLayer('se1', ['unregistered.wav']),
        ],
        mediaAssets: [_asset('bgm.wav', MediaAssetKind.audio)],
      );

      expect(projectArchivedMediaPaths(project), {'bgm.wav'});
      expect(
        projectAudioSourcePaths(project),
        contains('unregistered.wav'),
        reason: 'still warmed for playback — the two questions differ',
      );
    });

    test('an empty pool carries nothing', () {
      expect(projectArchivedMediaPaths(_project()), isEmpty);
    });

    test('the toggle decides, whatever the kind starts at', () {
      // A sound the user deliberately left linked — the original is shared
      // with another tool — stays linked, and a movie the user asked the
      // project to hold is held. The kind is where each of them STARTED,
      // and this list is about where they ended up.
      final project = _project(
        mediaAssets: [
          _asset('kept.wav', MediaAssetKind.audio),
          _asset('linked.wav', MediaAssetKind.audio, carried: false),
          _asset('movie.mp4', MediaAssetKind.video),
          _asset('take.mp4', MediaAssetKind.video, carried: false),
        ],
      );

      expect(projectArchivedMediaPaths(project), {'kept.wav', 'movie.mp4'});
    });
  });
}
