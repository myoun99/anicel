import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/services/commands/link_mirror.dart'
    show linkedCutSiblings;
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/app_clipboard.dart';

import '../../helpers/a_session_of_painted_rows.dart';
import '../../helpers/pill_row_clipboard.dart';

/// A cut put down — a paste here or in another project, a duplicate, alone or
/// with the 겸용 it is one with — holds its rows as the cut copied did: two
/// that were one layer there are one here, and each shows what it showed.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppClipboard board;
  setUp(() => board = AppClipboard());

  List<Cut> cutsOf(EditorSessionManager s) => s.activeTrack.cuts;

  /// The rows of [cut] that hold a cel, from the bottom up.
  List<Layer> drawnRowsOf(Cut cut) => [
    for (final row in cut.layers)
      if (row.frames.isNotEmpty) row,
  ];

  /// The red each row of [cut] shows on its first block, from the bottom up.
  List<int?> shownBy(EditorSessionManager s, Cut cut) => [
    for (final row in drawnRowsOf(cut))
      s.renderCaches.brushFrameStore
          .bakedSurfaceOrNull(
            s.brushFrameKeyForCut(
              cut,
              row.id,
              PictureId.first(row.timeline.values.first.frameId!),
            ),
          )
          ?.tiles
          .values
          .first
          .readPixels((_, bytes) => bytes.first),
  ];

  /// A cut with a row and that row pasted linked beside it.
  ({EditorSessionManager s, LayerId row, LayerId beside}) twins() {
    late LayerId row;
    final s = sessionOf(
      (s) => row = drawingRow(s, const [0]),
      board: board,
    );
    s.selectLayer(row);
    copyRowsWithThePill(s);
    pasteLinkedWithThePill(s);
    final beside = s.activeLayer!.id;
    expect(beside, isNot(row), reason: '⛔전제');
    return (s: s, row: row, beside: beside);
  }

  void bandOverAll(EditorSessionManager s) {
    final cuts = cutsOf(s);
    s.updateStoryboardCutSelectionByFrame(
      anchorGlobalFrame: 0,
      headGlobalFrame: cuts.fold(0, (at, cut) => at + cut.duration) - 1,
    );
  }

  /// Each way the cuts in hand are put down: the project they land in, and
  /// the cuts made there.
  final ways =
      <
        String,
        (EditorSessionManager, List<Cut>) Function(EditorSessionManager s)
      >{
        'pasted': (s) {
          final had = {for (final cut in cutsOf(s)) cut.id};
          s.cutClipboard
            ..copy()
            ..paste();
          return (
            s,
            [for (final cut in cutsOf(s)) if (!had.contains(cut.id)) cut],
          );
        },
        'duplicated': (s) {
          final had = {for (final cut in cutsOf(s)) cut.id};
          s.cutVerbs.duplicateActiveCut();
          return (
            s,
            [for (final cut in cutsOf(s)) if (!had.contains(cut.id)) cut],
          );
        },
        'pasted in another project': (s) {
          final other = EditorSessionManager(
            initialProject: createDefaultProject(),
            appClipboard: board,
          );
          addTearDown(other.dispose);
          final had = {for (final cut in cutsOf(other)) cut.id};
          s.cutClipboard.copy();
          other.cutClipboard.paste();
          return (
            other,
            [for (final cut in cutsOf(other)) if (!had.contains(cut.id)) cut],
          );
        },
      };

  for (final MapEntry(key: how, value: putDown) in ways.entries) {
    for (final withItsPartner in [false, true]) {
      final what = withItsPartner ? 'a cut and its 겸용' : 'a cut';

      // ↩️Each copy's rows went down apart from each other.
      test('🎯$what $how: two rows that were one layer are one there, and not '
          'one with those copied', () {
        final (:s, :row, :beside) = twins();
        final cut = s.requireActiveCut.id;
        if (withItsPartner) {
          s.cutVerbs.createLinkedCutFromActiveCut();
          bandOverAll(s);
        }
        final had = s.repository.requireProject().linkRegistry.groups.length;

        final (into, made) = putDown(s);

        expect(made, hasLength(withItsPartner ? 2 : 1), reason: '⛔전제');
        final links = into.repository.requireProject().linkRegistry;
        for (final copy in made) {
          final [low, high] = drawnRowsOf(copy);
          final group = links.groupOf(cutId: copy.id, layerId: low.id)!;
          expect(links.groupOf(cutId: copy.id, layerId: high.id), same(group));
          expect(
            {for (final member in group.members) member.cutId},
            {for (final one in made) one.id},
          );
        }
        if (identical(into, s)) {
          expect(
            links.groupOf(cutId: cut, layerId: row)!.members,
            hasLength(withItsPartner ? 4 : 2),
          );
          s.undo();
          expect(cutsOf(s), hasLength(withItsPartner ? 2 : 1));
          expect(
            s.repository.requireProject().linkRegistry.groups,
            hasLength(had),
          );
        }
      });
    }

    // ↩️The cels a 겸용 takes its partner's of were told by their ids alone,
    // and a row let out of its link has those of the row it was one with: its
    // picture was left behind with that row's (2027-01-02, 1.0.1 too).
    test('🎯a cut and its 겸용 $how: a row once linked with another shows its '
        'own drawing there', () {
      final (:s, :row, :beside) = twins();
      s.layerVerbs.unlinkLayers([beside]);
      paint(s, beside, shownRow(s, beside).timeline[0]!.frameId!, 99);
      s
        ..selectLayer(row)
        ..selectFrameIndex(0);
      s.frameVerbs.renameSelectedFrame('1');
      s.cutClipboard
        ..copy()
        ..pasteLinked();
      final cuts = cutsOf(s);
      expect(
        linkedCutSiblings(
          s.repository.requireProject(),
          cutId: cuts.first.id,
        ),
        [cuts.last.id],
        reason: '⛔전제',
      );
      final shown = [for (final cut in cuts) shownBy(s, cut)];
      expect(shown.first.toSet(), hasLength(2), reason: '⛔전제');
      expect(shown.last, shown.first, reason: 'pasted linked');
      bandOverAll(s);

      final (into, made) = putDown(s);

      expect([for (final cut in made) shownBy(into, cut)], shown);
    });
  }
}
