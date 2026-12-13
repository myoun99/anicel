import 'dart:io';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/bitmap_surface.dart' show defaultCelTileSize;
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/brush_history_policy.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_link_registry.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/services/brush_frame_edit_session_store.dart';
import 'package:anicel/src/services/brush_frame_editing_coordinator.dart';
import 'package:anicel/src/services/brush_frame_store.dart' show CelRead;
import 'package:anicel/src/services/editing/default_cut_helpers.dart'
    show createBareCut;
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/project_file_door.dart'
    show SaveAsked, readProjectFile;
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/project_scratch_folder.dart';

/// 🗣️a-drawing-is-gone-after-save-and-reopen (유저 2026-12-14:
/// 「CSM14의 컷98의 B+1의 2번 프레임에서 그림 그리고 저장하면
/// 다시열었을때 사라져있어. 이경우만 안되는건지 다른곳도 저장안되는건지는
/// 모르겟는데」 · 「컷98은 컷95랑 겸용컷이라서 그쪽이 문제있을지도」): a
/// stroke on any row, linked or not, is there when the file is opened again
/// — and still there after an open that only saves.
///
/// Laid as CSM_14's cuts 95 and 98 are: cut 95 the group's first member, its
/// B and B+1 (B+1 mirrors B); cut 98 linked to them row for row, its B with
/// a picture of its own cut 95's B does not list, and its B+1 that
/// picture's mirror. A cut linked to none beside them.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const canon = CutId('cut-95');
  const member = CutId('cut-98');
  const alone = CutId('cut-7');
  const b95 = LayerId('b95');
  const m95 = LayerId('m95');
  const b98 = LayerId('b98');
  const m98 = LayerId('m98');
  const c7 = LayerId('c7');
  const p1 = FrameId('p1');
  const p4 = FrameId('p4');
  const p327 = FrameId('p327');
  const q1 = FrameId('q1');
  final mirrorP1 = FrameId.mirror(under: m95, base: p1);
  final mirrorP327 = FrameId.mirror(under: m95, base: p327);

  Layer row(LayerId id, List<FrameId> pictures) => Layer(
    id: id,
    name: id.value,
    frames: [for (final id in pictures) Frame(id: id, duration: 1)],
  );

  Project linkedProject() {
    final project = createDefaultProject();
    final track = project.tracks.first;
    final first = track.cuts.first;
    LayerLinkMember at(CutId cut, LayerId layer) =>
        LayerLinkMember(trackId: track.id, cutId: cut, layerId: layer);
    return project.copyWith(
      tracks: [
        track.copyWith(
          cuts: [
            first.copyWith(
              id: canon,
              name: '95',
              layers: [
                row(b95, [p1, p4]),
                row(m95, [mirrorP1]),
              ],
            ),
            createBareCut(cutId: member, name: '98').copyWith(
              layers: [
                row(b98, [p1, p327]),
                row(m98, [mirrorP1, mirrorP327]),
              ],
            ),
            createBareCut(cutId: alone, name: '7').copyWith(
              layers: [
                row(c7, [q1]),
              ],
            ),
          ],
        ),
        ...project.tracks.skip(1),
      ],
      linkRegistry: LayerLinkRegistry(
        groups: [
          LayerLinkGroup(id: 'b', members: [at(canon, b95), at(member, b98)]),
          LayerLinkGroup(id: 'm', members: [at(canon, m95), at(member, m98)]),
        ],
      ),
    );
  }

  /// Every place a stroke lands, by the row it is drawn on.
  final places = <String, (CutId, LayerId, FrameId)>{
    'cut 95 B, a picture of its own': (canon, b95, p4),
    'cut 98 B, a picture cut 95 shares': (member, b98, p1),
    'cut 98 B, a picture of its own': (member, b98, p327),
    'cut 98 B+1, a shared picture\'s mirror': (member, m98, mirrorP1),
    'cut 98 B+1, its own picture\'s mirror': (member, m98, mirrorP327),
    'a cut linked to none': (alone, c7, q1),
  };

  Future<EditorSessionManager> open(String path) async {
    final read = await readProjectFile(path);
    final session = EditorSessionManager(initialProject: read.project);
    session.projectDoor.settle(read);
    return session;
  }

  Cut cutOf(EditorSessionManager session, CutId id) => [
    for (final track in session.repository.requireProject().tracks)
      ...track.cuts,
  ].singleWhere((cut) => cut.id == id);

  BrushFrameKey keyOf(EditorSessionManager session, String place) {
    final (cut, layer, frame) = places[place]!;
    return session.brushFrameKeyForCut(cutOf(session, cut), layer, frame);
  }

  /// The pixels [place] shows ink on.
  int inkedAt(EditorSessionManager session, String place) {
    final surface = session.renderCaches.brushFrameStore.bakedSurfaceOrNull(
      keyOf(session, place),
      read: CelRead.look,
    );
    if (surface == null) {
      return 0;
    }
    var inked = 0;
    for (final tile in surface.tiles.values) {
      for (var alpha = 3; alpha < tile.pixels.length; alpha += 4) {
        if (tile.pixels[alpha] != 0) {
          inked += 1;
        }
      }
    }
    return inked;
  }

  void strokeAt(EditorSessionManager session, String place, int round) {
    final (cut, _, _) = places[place]!;
    final size = cutOf(session, cut).canvasSize;
    var sequence = 0;
    BrushFrameEditingCoordinator(
      initialFrameKey: keyOf(session, place),
      frameStore: session.renderCaches.brushFrameStore,
      sessionStore: BrushFrameEditSessionStore(
        canvasSize: size,
        tileSize: defaultCelTileSize,
      ),
      historyPolicy: const BrushHistoryPolicy(),
    ).commitSourceStroke(
      sourceDabs: [
        for (var x = 0; x < size.width; x += 24)
          BrushDab(
            center: CanvasPoint(
              x: x.toDouble(),
              y: size.height * (0.2 + 0.1 * round),
            ),
            color: 0xFF2244CC,
            size: 12,
            opacity: 1,
            flow: 1,
            hardness: 1,
            tipShape: BrushTipShape.round,
            pressure: 1,
            sequence: sequence++,
          ),
      ],
    );
  }

  late String path;

  setUp(() async {
    final folder = Directory.systemTemp.createTempSync('linked-rows');
    deleteAfterSessionEnds(folder);
    path = '${folder.path.replaceAll(r'\', '/')}/linked.anicel';
    final session = EditorSessionManager(initialProject: linkedProject());
    await session.projectDoor.saveProjectToFile(
      path,
      asked: SaveAsked.byAPerson,
    );
    session.dispose();
  });

  test('🎯a stroke on every row — linked or not, its first member\'s or '
      'another\'s, a picture or a mirror — is there when the file is '
      'opened again', () async {
    final drawn = <String, int>{};
    final session = await open(path);
    for (final (round, place) in places.keys.indexed) {
      strokeAt(session, place, round);
      drawn[place] = inkedAt(session, place);
    }
    expect(drawn.values, everyElement(greaterThan(0)), reason: '⛔premise');
    await session.projectDoor.saveProjectToFile(
      path,
      asked: SaveAsked.byAPerson,
    );
    expect(
      session.renderCaches.brushFrameStore.dirtyCelKeysSinceSave,
      isEmpty,
      reason: 'the save took every stroke',
    );
    session.dispose();

    final again = await open(path);
    addTearDown(again.dispose);
    expect({for (final place in places.keys) place: inkedAt(again, place)}, drawn);
  });

  test('an open that only saves keeps them: what it reads it does not let '
      'go of', () async {
    final drawn = <String, int>{};
    final session = await open(path);
    for (final (round, place) in places.keys.indexed) {
      strokeAt(session, place, round);
      drawn[place] = inkedAt(session, place);
    }
    await session.projectDoor.saveProjectToFile(
      path,
      asked: SaveAsked.byAPerson,
    );
    session.dispose();

    final opened = await open(path);
    await opened.projectDoor.saveProjectToFile(
      path,
      asked: SaveAsked.byAPerson,
    );
    opened.dispose();

    final again = await open(path);
    addTearDown(again.dispose);
    expect({for (final place in places.keys) place: inkedAt(again, place)}, drawn);
  });
}
