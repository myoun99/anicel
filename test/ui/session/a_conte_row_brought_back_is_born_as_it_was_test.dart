import 'package:anicel/src/models/attached_mode.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/conte_group.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_folder.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_conte.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timeline/layer_row_drag.dart'
    show LayerRowSubject;
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_folder_made_by_hand.dart';
import '../../helpers/a_session_of_painted_rows.dart';

/// 🚨A CONTE'S ROW DELETED AND UNDONE IS IN ITS TRACK'S STRUCTURE AS IT WAS
/// (card a-deleted-conte-row-comes-back-as-it-was-turned, 저장's random
/// test, 2027-01-01): in the same place, and given to the next cut the way
/// it was before — a row born synced and let go free in one cut is synced in
/// a new one. The structure forgot it with the delete, and made it anew of
/// the row the undo put back, as that one had been turned.
void main() {
  const cutId = CutId('a');

  Layer riding(
    String id, {
    AttachedPlacement placement = AttachedPlacement.above,
  }) => Layer(
    id: LayerId(id),
    name: id,
    kind: LayerKind.storyboard,
    frames: const [],
    attachedToLayerId: const LayerId('conte'),
    attachedPlacement: placement,
  );

  EditorSessionManager open() {
    final session = EditorSessionManager(
      initialProject: Project(
        id: const ProjectId('p'),
        name: 'P',
        createdAt: DateTime.utc(2027),
        tracks: [
          Track(
            id: const TrackId('t'),
            name: 'V',
            cuts: [
              Cut(
                id: cutId,
                name: '1',
                duration: 12,
                canvasSize: const CanvasSize(width: 64, height: 36),
                layers: [
                  riding('under', placement: AttachedPlacement.below),
                  Layer(
                    id: const LayerId('conte'),
                    name: 'conte',
                    kind: LayerKind.storyboard,
                    frames: const [],
                  ),
                  riding('low'),
                  riding('middle'),
                  riding('top'),
                ],
              ),
            ],
          ),
        ],
      ),
    );
    addTearDown(session.dispose);
    return session;
  }

  Project projectOf(EditorSessionManager session) =>
      session.repository.requireProject();

  TrackConte conteOf(EditorSessionManager session) =>
      projectOf(session).tracks.single.conte;

  void delete(EditorSessionManager session, String id) =>
      session.cutCommandCoordinator.deleteLayer(
        cutId: cutId,
        layerId: LayerId(id),
      );

  for (final id in ['under', 'low', 'middle', 'top']) {
    test('🎯$id, let go free, deleted and undone: the project is the one '
        'before the delete, and a new cut is given it synced', () {
      final session = open();
      session.layerSwitches.toggleAttachSynced(LayerId(id));
      final (before, conte) = (projectOf(session).toJson(), conteOf(session));
      expect(
        conte.entries.map((entry) => entry.attachedMode).toSet(),
        {AttachedMode.synced},
        reason: '⛔premise',
      );

      delete(session, id);
      expect(conteOf(session).entries, hasLength(3), reason: '⛔premise');
      session.undo();
      expect(conteOf(session), conte);
      expect(projectOf(session).toJson(), before);

      session.redo();
      expect(conteOf(session).entries, hasLength(3), reason: 'and gone again');
      session
        ..undo()
        ..cutVerbs.createCut()
        ..layerStack.addLayerOfKind(LayerKind.storyboard);
      final given = conteGroupOf(session.requireActiveCut);
      expect(
        {
          for (final (:row, seat: _) in given)
            if (row.attachedToLayerId != null) row.name: row.attachedMode,
        },
        {
          for (final name in ['under', 'low', 'middle', 'top'])
            name: AttachedMode.synced,
        },
      );
    });
  }

  test('several deleted in steps of their own and undone one by one, each to '
      'its place', () {
    final session = open();
    final kept = [conteOf(session)];
    for (final id in ['low', 'top', 'middle', 'under']) {
      delete(session, id);
      kept.add(conteOf(session));
    }
    expect(conteOf(session).entries, isEmpty, reason: '⛔premise');
    for (final conte in kept.reversed.skip(1)) {
      // The history's own: the session's walks to the row's place first.
      session.historyManager.undo();
      expect(conteOf(session), conte);
    }
  });

  // ↩️The structure forgot the folder the carry emptied, and made it anew of
  // the first cut's as that one came back — on the side of the conte the row
  // had been carried to, where the linked cut's folder does not stand: that
  // cut was given one more of the name, and a redo threw (저장's random
  // hands, 2027-01-01).
  test('🎯the last row carried out of a folder on the conte and back is in '
      'the one folder of it each linked cut has', () {
    late LayerId conte;
    final session = sessionOf((s) {
      conte = conteRow(s, const [2]);
      s.selectLayer(drawingRow(s, const [4]));
      groupTheActiveRowIntoAFolder(s);
      s.cutVerbs.createLinkedCutFromActiveCut();
    });
    session.selectCut(session.activeTrack.cuts.first.id);
    void letGoOnTheConte(Layer held) => session.layerRowDragVerbs
      ..beginLayerRowDrag(LayerRowSubject(held.id))
      ..updateLayerRowDropOnRow(
        session.layers,
        session.layers.indexWhere((row) => row.id == conte),
        conte,
      )
      ..endLayerRowDrag();
    List<List<Layer>> rows() => [
      for (final cut in session.activeTrack.cuts) cut.layers,
    ];

    final folder = session.layers.folderLayers.single;
    letGoOnTheConte(folder);
    final before = rows();
    letGoOnTheConte(
      session.layers.singleWhere((row) => row.folderId == folder.id),
    );
    final after = rows();
    expect(
      session.layers.where((row) => row.folderId == folder.id),
      isEmpty,
      reason: '⛔premise',
    );

    session.undo();
    expect(rows(), before);
    session.redo();
    expect(rows(), after);
  });

  group('a structure with rows of another brought back (withRowsBack)', () {
    ConteEntry entry(String id) => ConteEntry(
      key: ConteKey(id),
      head: ConteHead(name: id),
    );
    TrackConte conteWith({String below = '', String above = ''}) => TrackConte(
      below: [for (final id in below.split('')) entry(id)],
      above: [for (final id in above.split('')) entry(id)],
    );
    Set<ConteKey> keys(String ids) => {
      for (final id in ids.split('')) ConteKey(id),
    };

    test('each over the nearest it stood over that is there', () {
      final was = conteWith(below: 'xy', above: 'abcd');
      expect(
        conteWith(below: 'y', above: 'bd').withRowsBack(was, keys('xac')),
        was,
      );
      expect(
        conteWith(above: 'da').withRowsBack(was, keys('c')),
        conteWith(above: 'dac'),
        reason: 'the ones there stay in the order they are in',
      );
    });

    test('one there already, or not named, is not put in', () {
      final was = conteWith(above: 'abc');
      final now = conteWith(above: 'a');
      expect(now.withRowsBack(was, keys('ab')), conteWith(above: 'ab'));
    });
  });
}
