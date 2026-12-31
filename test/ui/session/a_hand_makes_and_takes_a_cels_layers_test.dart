import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_cel_of_one_tile.dart';
import '../../helpers/a_session_of_painted_rows.dart' show drawingRow;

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
}
