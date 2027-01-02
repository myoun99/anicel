import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/services/project_tree_editor.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';

import '../../helpers/a_session_of_painted_rows.dart';
import '../../helpers/pill_row_clipboard.dart';

/// An attach group is its base and the rows riding it WHEREVER THEY STAND
/// to the verbs that take a group whole. A project of 1.0.1 may hold an
/// attach row apart from its base, another drawing row between
/// (`an_attach_row_is_pasted_beside_its_base_test`).
///
/// ↩️독립시키기 and the linked copy took the rows of the base's RUN: a cut
/// let go of its links kept the one of the row standing apart — its picture
/// still the other cut's too, though neither was the other's 겸용 to a
/// resize, which then left it on a paper it does not have in the cut not
/// resized, showing nothing.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// B with a row riding it, C standing between the two.
  ({EditorSessionManager s, LayerId b, LayerId riding}) rows() {
    late LayerId b;
    late LayerId riding;
    final s = sessionOf((s) {
      b = drawingRow(s, [2]);
      riding = mirrorsOn(s, b, 1).single;
      drawingRow(s, [3]);
    });
    s.repository.updateProject(
      (project) => updateCutAnywhere(project, s.requireActiveCut.id, (cut) {
        final row = cut.layers.firstWhere((layer) => layer.id == riding);
        final rest = [...cut.layers]..remove(row);
        final c = rest.indexWhere((layer) => layer.id == b) + 1;
        return cut.copyWith(layers: rest..insert(c + 1, row));
      })!,
    );
    return (s: s, b: b, riding: riding);
  }

  test('a cut unlinked keeps no link of a row apart from its base', () {
    final (:s, b: _, :riding) = rows();
    final first = s.requireActiveCut.id;
    s.cutVerbs.createLinkedCutFromActiveCut();
    bool linked(CutId cut) =>
        s.repository.requireProject().linkRegistry.linksARowOf(cut);
    expect(linked(first), isTrue, reason: '전제');
    s.selectCut(first);
    final red = redOfCel(s, riding, shownRow(s, riding).frames.first.id);
    expect(red, isNot(0), reason: '전제');

    s.cutVerbs.unlinkCuts([first]);

    expect(linked(first), isFalse);
    expect(redOfCel(s, riding, shownRow(s, riding).frames.first.id), red);
  });

  test('a linked copy of the base brings the row apart from it', () {
    final (:s, :b, :riding) = rows();
    s.selectLayer(b);
    copyRowsWithThePill(s, [b]);
    pasteLinkedWithThePill(s);

    final layers = s.requireActiveCut.layers;
    final copy = layers.firstWhere(
      (row) => row.name == 'B' && row.id != b && row.attachedToLayerId == null,
    );
    expect(
      layers.where((row) => row.attachedToLayerId == copy.id),
      hasLength(1),
    );
    expect(layers.any((row) => row.id == riding), isTrue);
  });
}
