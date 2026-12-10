import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/session_row_button_presses.dart';
import 'package:flutter_test/flutter_test.dart';
import '../../helpers/a_row_of_a_kind_unread.dart';

/// 🗣️유저 12-10 (card files-open-across-versions-from-the-public-release):
/// -Q4 「제자리에 고정 — 지우기만 된다」 — a row of a kind this build has no
/// word for takes no button's press, no new name, and is deleted; -Q5
/// 「겸용 컷은 막고 이유를 알린다」 — a cut holding one is made again by no
/// 겸용, and, a row this build cannot make being copied by none (-Q4), by
/// no copy, 잘라내기 or duplicate either.
void main() {
  const holoId = LayerId('holo');
  Layer hologram() => aRowOfAKindUnread(told: {'isVisible': true});

  /// A project of two cuts: the first as it is born, the second as born
  /// with [second]'s rows laid over it, on a wider canvas so a convert of
  /// the two has work to do ahead — standing on the second.
  EditorSessionManager sessionWith(List<Layer> second) {
    final track = createDefaultTrack();
    final born = track.cuts.single;
    final other = born.copyWith(
      id: const CutId('other'),
      name: 'Other',
      layers: [...born.layers, ...second],
      canvasSize: CanvasSize(
        width: born.canvasSize.width + 64,
        height: born.canvasSize.height,
      ),
    );
    final session = EditorSessionManager(
      initialProject: createDefaultProject().copyWith(
        tracks: [
          track.copyWith(cuts: [born, other]),
        ],
      ),
    );
    addTearDown(session.dispose);
    session.selectCut(other.id);
    return session;
  }

  Project projectOf(EditorSessionManager session) =>
      session.repository.requireProject();
  List<Cut> cutsOf(EditorSessionManager session) =>
      projectOf(session).tracks.single.cuts;

  group('🎯a cut holding a row of a kind this build has no word for', () {
    test('makes no 겸용 of itself, nor of the cut it would be linked '
        'with', () {
      final session = sessionWith([hologram()]);
      final before = cutsOf(session);

      session.cutVerbs.createLinkedCutFromActiveCut(name: 'Linked');
      expect(cutsOf(session), before);

      session.selectCut(before.first.id);
      expect(
        session.cutVerbs.convertActiveCutToLinkedAhead(const CutId('other')),
        isNull,
        reason: 'nothing is worked out ahead for a convert that stands down',
      );
      session.cutVerbs.convertActiveCutToLinked(const CutId('other'));
      expect(cutsOf(session), before);
      expect(projectOf(session).linkRegistry.groups, isEmpty);
    });

    test('takes no copy, 잘라내기 or duplicate of itself', () {
      final session = sessionWith([hologram()]);
      final before = cutsOf(session);

      expect(session.cutClipboard.handHoldsUnreadRows, isTrue);
      session.cutClipboard.copy();
      expect(session.cutClipboard.holdsCuts, isFalse);
      session.cutClipboard.cut();
      expect(session.cutClipboard.holdsCuts, isFalse);
      expect(cutsOf(session), before);
      session.cutVerbs.duplicateActiveCut();
      expect(cutsOf(session), before);
    });

    test('a cut of known rows alone takes each of them, as it did', () {
      final session = sessionWith(const []);

      expect(session.cutClipboard.handHoldsUnreadRows, isFalse);
      session.selectCut(cutsOf(session).first.id);
      expect(
        session.cutVerbs.convertActiveCutToLinkedAhead(const CutId('other')),
        isNotNull,
        reason: '⛔fixture: a convert of known rows works out ahead',
      );
      session.selectCut(const CutId('other'));
      session.cutVerbs.duplicateActiveCut();
      expect(cutsOf(session), hasLength(3));
      session.cutClipboard.copy();
      expect(session.cutClipboard.holdsCuts, isTrue);
      session.cutVerbs.createLinkedCutFromActiveCut(name: 'Linked');
      expect(cutsOf(session), hasLength(4));
    });
  });

  group('🎯the row itself', () {
    test('every button passes it by: its eye and its label stay as its '
        'file wrote them', () {
      final session = sessionWith([hologram()]);
      final presses = SessionRowButtonPresses(session);
      Layer row() =>
          cutsOf(session).last.layers.singleWhere((row) => row.id == holoId);

      presses.toggleVisibility(holoId);
      presses.pickMark(
        holoId,
        (_) => const LayerMark(process: LayerProcess.layout),
      );
      expect(row().isVisible, isTrue);
      expect(row().mark, LayerMark.none);
      expect(row(), hologram());
    });

    test('a press on a row selected with it sets that row and passes it '
        'by', () {
      final session = sessionWith([hologram()]);
      final known = cutsOf(session).last.layers.first;
      Layer row(LayerId id) =>
          cutsOf(session).last.layers.singleWhere((row) => row.id == id);
      session.rowSelection.value = [
        LayerRowAddress(known.id),
        const LayerRowAddress(holoId),
      ];

      SessionRowButtonPresses(session).toggleVisibility(known.id);
      expect(row(known.id).isVisible, isNot(known.isVisible));
      expect(row(holoId), hologram());
    });

    test('takes no new name', () {
      final session = sessionWith([hologram()]);

      expect(session.layerVerbs.renameableOf([holoId]), isEmpty);
    });

    test('is deleted', () {
      final session = sessionWith([hologram()]);
      session.selectLayer(holoId);

      expect(session.layerVerbs.canDeleteActiveLayer, isTrue);
      session.layerVerbs.deleteActiveLayer();
      expect(
        cutsOf(session).last.layers.map((row) => row.id),
        isNot(contains(holoId)),
      );
    });
  });
}
