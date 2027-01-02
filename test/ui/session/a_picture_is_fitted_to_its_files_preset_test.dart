import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/attached_mode.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/media_asset.dart';
import 'package:anicel/src/models/media_reference.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/services/import/raster_cel_import.dart'
    show placedReference;
import 'package:anicel/src/services/media/media_asset_uses.dart'
    show RowMediaUse;
import 'package:anicel/src/services/media/media_preset_sync.dart';
import 'package:anicel/src/services/project_lookup.dart' show requireLayer;
import 'package:anicel/src/ui/editor_session_manager.dart';

const _cloud = 'C:/media/cloud.png';
const _cutId = CutId('c1');
const _oneCel = LayerId('p1');
const _twoCels = LayerId('p2');

/// The cut's canvas, and the still twice its size — its preset fits it
/// inside the cut, at half its size, as an image.
const _canvas = CanvasSize(width: 640, height: 360);
const _picture = CanvasSize(width: 1280, height: 720);

/// The still as it was placed 1:1, and keyed since: moved once, and grown
/// from half its size to four fifths of it.
MediaReference _placed() =>
    placedReference(_cloud, _picture, _canvas, MediaFitMode.none).copyWith(
      fx: TransformTrack.properties(
        anchorPoint: PropertyTrack.empty(),
        position: PropertyTrack(
          keys: {0: PropertyKey(CanvasPoint(x: 100, y: 120))},
        ),
        halves: null,
        scale: PropertyTrack(
          keys: {
            0: PropertyKey(CanvasPoint(x: 0.5, y: 0.5)),
            10: PropertyKey(CanvasPoint(x: 0.8, y: 0.8)),
          },
        ),
        rotation: PropertyTrack.empty(),
        opacity: PropertyTrack.empty(),
      ),
    );

Layer _row(LayerId id, {required int cels}) => Layer(
  id: id,
  name: id.value,
  frames: [
    for (var cel = 0; cel < cels; cel++)
      Frame(id: FrameId('${id.value}-$cel'), duration: 1),
  ],
  timeline: {
    for (var cel = 0; cel < cels; cel++)
      cel * 12: TimelineExposure.drawing(
        FrameId('${id.value}-$cel'),
        length: 12,
      ),
  },
  mediaReference: _placed(),
);

/// A free attach row of [cels] cels riding the row of one cel.
Layer _rider({required int cels, required AttachedMode mode}) => Layer(
  id: const LayerId('r1'),
  name: 'r1',
  frames: [
    for (var cel = 0; cel < cels; cel++)
      Frame(id: FrameId('r1-$cel'), duration: 1),
  ],
  timeline: {
    for (var cel = 0; cel < cels; cel++)
      cel * 12: TimelineExposure.drawing(FrameId('r1-$cel'), length: 12),
  },
  attachedToLayerId: _oneCel,
  attachedPlacement: AttachedPlacement.above,
  attachedMode: mode,
);

/// The still on two animation rows: one of one cel — with [riders] on it —
/// and one of two.
Project _project({List<Layer> riders = const []}) => Project(
  id: const ProjectId('fit-a-picture'),
  name: 'Fit a picture',
  createdAt: DateTime.utc(2026, 11, 18),
  mediaAssets: [
    MediaAsset(
      path: _cloud,
      name: 'cloud',
      kind: MediaAssetKind.image,
      preset: const MediaPreset(
        fit: MediaFitMode.contain,
        pictureKind: LayerKind.image,
      ),
    ),
  ],
  tracks: [
    Track(
      id: const TrackId('t1'),
      name: 'Video',
      cuts: [
        Cut(
          id: _cutId,
          name: 'c1',
          duration: 24,
          canvasSize: _canvas,
          layers: [
            _row(_oneCel, cels: 1),
            ...riders,
            _row(_twoCels, cels: 2),
          ],
        ),
      ],
    ),
  ],
);

const MediaSyncLengths _known = (sound: null, pictures: null);

List<MediaSyncPlace> _placesIn(Project project) =>
    syncPlacesOf(project, project.mediaAssets.single, lengths: _known);

const _fitAndKind = {MediaSyncField.fit, MediaSyncField.kind};

/// What a still's row holds: its fit and kind, and its name (F-705-Q1).
const _rowFields = {..._fitAndKind, MediaSyncField.layerName};

/// 🗣️유저 2026-11-18 (card 「파일마다 배치 기본값」-Q7 kind-too-off · Q8
/// same-switch · Q9 「키는 유지함. 거기서 크기만 새롭게」 · Q10 「크기 키를
/// 새 맞춤 비율만큼 함께 바꾼다」): a placed picture's fit is its reference's
/// placed size, and syncing it sets that size and carries the size keys by
/// the same ratio; its kind is set through the layer kind switch.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a still\'s row holds its fit — the size it was placed at, and the '
      'one its preset\'s fit makes on the cut — and its kind; it holds no '
      'start and no length, so it parts at neither', () {
    final project = _project();
    final [one, two] = _placesIn(project);
    expect(one.fields, _rowFields);
    expect(one.size, (
      held: CanvasPoint(x: 1, y: 1),
      placed: CanvasPoint(x: 0.5, y: 0.5),
      heldFit: MediaFitMode.none,
    ));
    expect(one.kind, LayerKind.animation);
    expect(one.placed.kind, LayerKind.image);
    expect(one.partsFrom(MediaSyncField.values.toSet()), _rowFields);
    expect(one.partsFrom(MediaSyncField.asked), isEmpty);
    expect(one.canSetAt(_fitAndKind), isTrue);
    expect(
      two.canSetAt(_fitAndKind),
      isFalse,
      reason: 'an image holds one cel, and this row holds two',
    );
    expect(two.canSetAt({MediaSyncField.fit}), isTrue);
  });

  test('syncing the fit sets the size it was placed at and carries every '
      'size key by the same ratio — where it stands, its other keys and '
      'where its pixels are laid as they were; the kind turns it into an '
      'image — ONE undo takes all of it back', () {
    final session = EditorSessionManager(initialProject: _project());
    addTearDown(session.dispose);
    Layer row() => requireLayer(
      session.repository.requireProject(),
      cutId: _cutId,
      layerId: _oneCel,
    );
    final before = row();
    final was = before.mediaReference!;
    session.mediaPool.syncPlaces(
      _cloud,
      fields: _fitAndKind,
      places: [_placesIn(session.repository.requireProject()).first],
    );
    final now = row().mediaReference!;
    expect(now.pose, was.pose.copyWith(scaleX: 0.5, scaleY: 0.5));
    expect(
      {
        for (final MapEntry(:key, :value) in now.fx.scale.keys.entries)
          key: value.value,
      },
      {
        0: CanvasPoint(x: 0.25, y: 0.25),
        10: CanvasPoint(x: 0.4, y: 0.4),
      },
    );
    expect(now.fx.position, was.fx.position);
    expect(now.laid, was.laid, reason: 'its pixels stay where they lie');
    expect(row().kind, LayerKind.image);
    session.historyManager.undo();
    expect(row(), before);
  });

  test('a row of more cels than an image holds keeps its kind — its fit '
      'is set all the same', () {
    final session = EditorSessionManager(initialProject: _project());
    addTearDown(session.dispose);
    session.mediaPool.syncPlaces(
      _cloud,
      fields: _fitAndKind,
      places: [_placesIn(session.repository.requireProject()).last],
    );
    final row = requireLayer(
      session.repository.requireProject(),
      cutId: _cutId,
      layerId: _twoCels,
    );
    expect(row.kind, LayerKind.animation);
    expect(row.mediaReference!.pose.scale, CanvasPoint(x: 0.5, y: 0.5));
  });

  // ↩️The row in the cut of the place was asked alone, and the cut linked
  // with it was left one block of the cels it showed (상담 2027-01-01).
  test('🚨a row of one cel keeps its kind where a cut linked with its own '
      'shows more', () {
    final session = EditorSessionManager(initialProject: _project());
    addTearDown(session.dispose);
    session.selectCut(_cutId);
    session.cutVerbs.createLinkedCutFromActiveCut();
    Layer rowIn(CutId cut) => requireLayer(
      session.repository.requireProject(),
      cutId: cut,
      layerId: switch (cut) {
        _cutId => _twoCels,
        _ => session.repository.requireProject().linkRegistry.counterpartIn(
          cutId: _cutId,
          layerId: _twoCels,
          targetCutId: cut,
        )!,
      },
    );
    final there = session.requireActiveCut.id;
    expect(there, isNot(_cutId), reason: '⛔premise');
    final was = rowIn(_cutId);
    session.repository.replaceLayer(
      layer: rowIn(there).copyWith(timeline: {0: was.timeline[0]!}),
    );

    session.mediaPool.syncPlaces(
      _cloud,
      fields: {MediaSyncField.kind},
      places: [
        for (final place in _placesIn(session.repository.requireProject()))
          if (place.use case RowMediaUse(:final layerId)
              when layerId == rowIn(there).id)
            place,
      ],
    );

    expect(rowIn(there).kind, LayerKind.animation);
    // Not the row whole: what the rows beside it show is told it anew.
    expect(rowIn(_cutId).kind, was.kind);
    expect(rowIn(_cutId).frames, was.frames);
    expect(rowIn(_cutId).timeline, was.timeline);
  });

  // 🗣️유저 2026-12-20: 「레이어이름 B 프레임이름 1 이런식으로 … 법 통일」: the
  // row the pool's 「B12e」 made is B, so the sync holds it to B.
  test('the layer name synced is the one a landing gives the row — its '
      'picture\'s number its frame\'s, and the letters of the correction it '
      'wears its label\'s', () {
    List<String> namesIn({required LayerMark mark}) {
      final project = _project();
      final [track] = project.tracks;
      final [cut] = track.cuts;
      return [
        for (final place in _placesIn(
          project.copyWith(
            mediaAssets: [project.mediaAssets.single.copyWith(name: 'B12e')],
            tracks: [
              track.copyWith(
                cuts: [
                  cut.copyWith(
                    layers: [
                      for (final layer in cut.layers)
                        layer.copyWith(mark: mark),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ))
          place.placed.layerName,
      ];
    }

    expect(namesIn(mark: LayerMark.none), ['Be', 'Be']);
    expect(
      namesIn(
        mark: const LayerMark(
          process: LayerProcess.layout,
          revise: LayerRevise.direction,
        ),
      ),
      ['B', 'B'],
    );
  });

  // 🗣️F-705 (유저 2026-12-13): 「이름 바꿨을때 이름 동기화가 없음」 and its
  // Q1 「「레이어 이름」 칸 추가 — 처음엔 꺼 둠」: a row placed from the file
  // took the pool's name then; renamed in the pool since, the sync names
  // the row again, as the layer's own rename would.
  test('syncing the layer name names the row as the pool names its file '
      'now — one undo; a row already named so parts at nothing', () {
    final session = EditorSessionManager(initialProject: _project());
    addTearDown(session.dispose);
    Layer row(LayerId id) => requireLayer(
      session.repository.requireProject(),
      cutId: _cutId,
      layerId: id,
    );
    final before = row(_oneCel);
    final [one, two] = _placesIn(session.repository.requireProject());
    expect(one.placed.layerName, 'cloud');
    expect(one.layerName, 'p1');

    session.mediaPool.syncPlaces(
      _cloud,
      fields: {MediaSyncField.layerName},
      places: [one],
    );

    expect(row(_oneCel).name, 'cloud');
    expect(row(_oneCel).mediaReference, before.mediaReference);
    expect(row(_oneCel).kind, before.kind, reason: 'the kind was not asked');
    expect(row(_twoCels).name, 'p2', reason: 'a place not picked');
    expect(
      _placesIn(
        session.repository.requireProject(),
      ).first.partsFrom({MediaSyncField.layerName}),
      isEmpty,
    );
    expect(two.partsFrom(MediaSyncField.asked), isEmpty, reason: 'off');
    session.historyManager.undo();
    expect(row(_oneCel), before);
  });

  // 🗣️F-708 (유저 2026-12-14): 「…싱크행의 아이콘이 안따라감」 — the sync
  // switches a row's kind as its type button does (Q8 same-switch), so the
  // rows riding it turn with it, and it asks what that button asks.
  // 🗣️I-229 (유저 2026-12-20): a free attach row's kind is its own — the
  // synced ones turn with their base, a free one stays and holds none back.
  group('a row with an attach row on it', () {
    Layer row(EditorSessionManager session, LayerId id) => requireLayer(
      session.repository.requireProject(),
      cutId: _cutId,
      layerId: id,
    );
    const rider = LayerId('r1');

    test('🎯its kind synced turns its synced rider with it — one undo', () {
      final session = EditorSessionManager(
        initialProject: _project(
          riders: [_rider(cels: 1, mode: AttachedMode.synced)],
        ),
      );
      addTearDown(session.dispose);
      final [one, _] = _placesIn(session.repository.requireProject());
      expect(one.canSetAt(_fitAndKind), isTrue, reason: 'premise');

      session.mediaPool.syncPlaces(_cloud, fields: _fitAndKind, places: [one]);

      expect(row(session, _oneCel).kind, LayerKind.image, reason: 'premise');
      expect(row(session, rider).kind, LayerKind.image);
      session.historyManager.undo();
      expect(row(session, rider).kind, LayerKind.animation);
    });

    test('🎯a free rider of two cels holds the row back from nothing and '
        'keeps its own kind, as its type button leaves it', () {
      final session = EditorSessionManager(
        initialProject: _project(
          riders: [_rider(cels: 2, mode: AttachedMode.free)],
        ),
      );
      addTearDown(session.dispose);
      final [one, _] = _placesIn(session.repository.requireProject());
      expect(
        session.layerSwitches.canChangeLayerKind(_oneCel, LayerKind.image),
        isTrue,
        reason: 'premise: its type button offers the image',
      );

      expect(one.canSetAt(_fitAndKind), isTrue);
      session.mediaPool.syncPlaces(_cloud, fields: _fitAndKind, places: [one]);
      expect(row(session, _oneCel).kind, LayerKind.image);
      expect(row(session, rider).kind, LayerKind.animation);
    });
  });
}
