import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:collection/collection.dart' show IterableIntegerExtension;
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_cel_of_one_tile.dart';
import '../../helpers/a_session_of_painted_rows.dart' show drawingRow, redOf;
import '../../helpers/two_linked_cuts.dart';

/// Card a-cel-holds-layers-of-its-own (2026-12-31): which layer of a cel the
/// hand is left on, and the number a new one takes. A step undone takes its
/// layer out of the cel and leaves the layer's picture under its number, for
/// the redo to find ([CelLayerVerbs]).
void main() {
  late EditorSessionManager session;
  late LayerId row;
  late FrameId cel;

  setUp(() {
    session = EditorSessionManager(initialProject: createDefaultProject());
    row = drawingRow(session, const [4]);
    cel = session.layerById(row)!.frames.first.id;
    session.selectFrameIndex(0);
  });
  tearDown(() => session.dispose());

  Frame held() => session.layerById(row)!.frameById(cel)!;
  bool drawn(int number) =>
      session.renderCaches.brushFrameStore.celHasRenderableContent(
        session.brushFrameKeyForCut(
          session.activeCutOrNull!,
          row,
          PictureId.at(cel, number),
        ),
      );

  test('🚨a layer made after a copy was undone is blank: it takes a number '
      'the copy did not', () {
    session.renderCaches.brushFrameStore.storeBakedSurface(
      session.brushFrameKeyForCut(
        session.activeCutOrNull!,
        row,
        PictureId.first(cel),
      ),
      aCelOfManyColours(session.activeCutOrNull!.canvasSize, 1),
    );
    session.celLayers.duplicate(
      (row: row, cel: cel, at: const [0]),
      nameOf: (node) => node.name,
    );
    final copy = held().layers.layers.last.number;
    expect(drawn(copy), isTrue, reason: '⛔premise: the copy has its picture');

    session.undo();
    expect(held().layers.layers, hasLength(1), reason: '⛔premise: undone');
    session.celLayers.add(row, cel);

    final made = held().layers.layers.last.number;
    expect(held().layers.layers, hasLength(2));
    expect(drawn(made), isFalse);
    expect(made, greaterThan(copy));
    expect(session.standingCelLayers.numberIn(held()), made);
  });

  test('and so is one made in a cut that shows the cel of another', () {
    final cuts = TwoLinkedCuts();
    final s = cuts.s;
    s.selectCut(cuts.two);
    s.celLayers.duplicate(
      (row: cuts.rowInTwo, cel: cuts.cel, at: const [0]),
      nameOf: (_) => null,
    );
    s.undo();
    s.celLayers.add(cuts.rowInTwo, cuts.cel);

    final layers = cuts.rowOf(cuts.two).frameById(cuts.cel)!.layers.layers;
    expect(layers, hasLength(2));
    expect(redOf(s, cuts.inTwo.atLayer(layers.last.number)), 0);
  });

  test("a layer's number counts the layers of its own cel alone", () {
    final other = drawingRow(session, const [4]);
    final beside = session.layerById(other)!.frames.first.id;
    for (final _ in [1, 2, 3]) {
      session.celLayers.add(other, beside);
    }
    session.renderCaches.brushFrameStore.storeBakedSurface(
      session.brushFrameKeyForCut(
        session.activeCutOrNull!,
        other,
        PictureId.at(beside, 4),
      ),
      aCelOfManyColours(session.activeCutOrNull!.canvasSize, 1),
    );

    session.celLayers.add(row, cel);
    expect(held().layers.layers.last.number, 2);
  });

  // 상담 2027-01-01: a movie row's one cel is one a picture once rasterized,
  // and a layer of it copied then copied nothing, with no word.
  test('🎯a layer held in a cel its file was taken apart from is the one '
      'drawn where it was seen: under the playhead, or where it first is', () {
    final verbs = session.celLayers;
    final whole = (row: row, cel: cel, at: const [0]);
    // As a movie's one cel is shown: over many frames.
    final born = session.layerById(row)!;
    session.repository.replaceLayer(
      layer: born.copyWith(
        timeline: {
          ...born.timeline,
          0: TimelineExposure.drawing(cel, length: 4),
        },
      ),
    );
    final under = verbs.heldPastItsFile(whole, here: 2);
    final elsewhere = verbs.heldPastItsFile(whole, here: 9);
    expect(under(), whole, reason: 'it is there yet');

    final before = session.layerById(row)!;
    session.repository.replaceLayer(
      layer: before.copyWith(
        frames: [
          for (final frame in before.frames)
            if (frame.id != cel) frame,
          for (var at = 0; at < 4; at += 1)
            Frame(id: FrameId('picture $at'), duration: 1),
        ],
        timeline: {
          ...before.timeline,
          for (var at = 0; at < 4; at += 1)
            at: TimelineExposure.drawing(FrameId('picture $at'), length: 1),
        },
      ),
    );

    expect(
      under(),
      (row: row, cel: const FrameId('picture 2'), at: const [0]),
    );
    expect(elsewhere()?.cel, const FrameId('picture 0'));
    verbs.duplicate(under()!, nameOf: (node) => node.name);
    expect(
      session
          .layerById(row)!
          .frameById(const FrameId('picture 2'))!
          .layers
          .layers,
      hasLength(2),
    );
  });

  // 🔬Clip Studio Paint EX's own (검증/메인PC 2027-01-01, card
  // a-cel-holds-layers-of-its-own), its four rows and the one between: the
  // cel holds 1 and 2 over it. Left on [left], or on the one made.
  for (final (said, from, edit, left)
      in <(String, int, void Function(), int?)>[
    ('a new layer', 1, () => session.celLayers.add(row, cel), null),
    (
      'one taken out',
      2,
      () => session.celLayers.delete((row: row, cel: cel, at: const [1])),
      1,
    ),
    (
      'a copy',
      1,
      () => session.celLayers.duplicate(
        (row: row, cel: cel, at: const [0]),
        nameOf: (node) => node.name,
      ),
      null,
    ),
    (
      'a merge down',
      2,
      () {
        final upper = (row: row, cel: cel, at: const [1]);
        session.celLayers.landMergeDown(
          upper,
          session.celLayers.mergeDownOf(upper)!,
          aCelOfManyColours(session.activeCutOrNull!.canvasSize, 1),
        );
      },
      null,
    ),
    (
      'a name',
      1,
      () => session.celLayers.rename((
        row: row,
        cel: cel,
        at: const [1],
      ), 'lines'),
      1,
    ),
  ]) {
    test('🎯$said undone stands the hand where it stood right before it, and '
        'redone where it was left right after — moved in between or not', () {
      session.celLayers.add(row, cel);
      int stood() => session.standingCelLayers.numberIn(held());
      for (final moved in [false, true]) {
        session.celLayers.standOn(cel, from);
        final steps = session.historyManager.undoCount;
        edit();
        final numbers = [
          for (final layer in held().layers.layers) layer.number,
        ];
        final after = left ?? numbers.max;
        expect(stood(), after);
        expect(session.historyManager.undoCount, steps + 1);

        if (moved) {
          session.celLayers.standOn(
            cel,
            numbers.firstWhere((it) => it != from, orElse: () => after),
          );
        }
        session.undo();
        expect(stood(), from, reason: 'undone, moved: $moved');

        session.celLayers.standOn(cel, from == 1 ? 2 : 1);
        session.redo();
        expect(stood(), after, reason: 'redone, moved: $moved');
        session.undo();
        expect(stood(), from, reason: 'and undone again');
      }
    });
  }

  test('the canvas hears where an undo stands the hand', () {
    session.celLayers.add(row, cel);
    session.celLayers.standOn(cel, 1);
    session.celLayers.add(row, cel);
    var turns = 0;
    void turned() => turns += 1;
    session.standingCelLayers.turns.addListener(turned);
    addTearDown(
      () => session.standingCelLayers.turns.removeListener(turned),
    );
    session.undo();
    expect(turns, greaterThan(0));
  });

  test('one taken out hands the hand on to the one right under it, and to '
      'the lowest where none was', () {
    session.celLayers
      ..add(row, cel)
      ..add(row, cel);
    expect(session.standingCelLayers.numberIn(held()), 3);

    session.celLayers.delete((row: row, cel: cel, at: const [2]));
    expect(session.standingCelLayers.numberIn(held()), 2);

    session.celLayers.standOn(cel, 1);
    session.celLayers.delete((row: row, cel: cel, at: const [0]));
    expect(session.standingCelLayers.numberIn(held()), 2);
  });

  test('and one that stood over it takes no hand: neither of one taken out, '
      'nor of two made one', () {
    int stood() => session.standingCelLayers.numberIn(held());
    session.celLayers
      ..add(row, cel)
      ..add(row, cel)
      ..standOn(cel, 2);
    final middle = (row: row, cel: cel, at: const [1]);
    final merged = session.celLayers.mergeDownOf(middle)!;
    session.celLayers.landMergeDown(
      middle,
      merged,
      aCelOfManyColours(session.activeCutOrNull!.canvasSize, 1),
    );
    expect(held().layers.layers.last.number, 3, reason: '⛔premise');
    expect(stood(), merged.number);

    session.undo();
    expect(stood(), 2, reason: '⛔premise');
    session.celLayers.delete(middle);
    expect(stood(), 1);

    session.undo();
    session.celLayers.standOn(cel, 1);
    session.celLayers.delete((row: row, cel: cel, at: const [0]));
    expect(stood(), 2, reason: 'none under it: the lowest left');
  });

  test('another layer picked in a cel beside the one stood on is a turn, '
      'and the same one again none', () {
    final other = session.layerById(row)!.frames.last;
    expect(other.id, isNot(cel), reason: '⛔premise');
    session.celLayers.add(row, other.id);
    final standing = session.standingCelLayers;
    final turns = standing.turns.value;
    standing.pick(other.id, 1);
    expect(standing.turns.value, turns + 1);
    standing.pick(other.id, 1);
    expect(standing.turns.value, turns + 1);
  });
}
