import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/cel_pictures.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';

import '../../helpers/a_session_of_painted_rows.dart';
import '../../helpers/pill_row_clipboard.dart';

/// Two rows linked in one cut hold the same cels, and a picture dragged from
/// one onto another cel of the other trades with it, the layers of each with
/// it (F-546 · card inner-layers-are-proven-from-every-side): each row was
/// written with what it holds as the drag found it, and the second write
/// gave the first one's cel its own layers back — a layer that had come
/// there was in no list, and seen no more (2026-12-31, by verbs in any
/// order).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// A row riding a base of two cels, and the one linked with it, riding the
  /// base linked with that.
  ({EditorSessionManager s, LayerId rides, LayerId linked}) twins() {
    late LayerId rides;
    final s = sessionOf((s) {
      final base = drawingRow(s, [2]);
      rides = mirrorsOn(s, base, 1).single;
      s.selectLayer(base);
      copyRowsWithThePill(s);
      pasteLinkedWithThePill(s);
    });
    return (
      s: s,
      rides: rides,
      linked: s.layers
          .lastWhere((row) => row.attachedToLayerId != null && row.id != rides)
          .id,
    );
  }

  /// The red of every layer of each cel of the synced row [row], from the
  /// frame 0 on.
  List<List<int>> layers(EditorSessionManager s, LayerId row) {
    final cut = s.requireActiveCut;
    final shown = shownRow(s, row);
    return [
      for (final block in shown.timeline.values)
        [
          for (final picture in picturesOf(shown.frameById(block.frameId!)!))
            redOf(s, s.brushFrameKeyForCut(cut, row, picture)),
        ],
    ];
  }

  // A cel the linked row's base alone shows is named by that row alone.
  for (final (into, back) in [(false, false), (true, false), (true, true)]) {
    test('🎯the layers of a cel only the one row shows are traded with it'
        '${into ? ' into that row' : ''}${back ? ', and back' : ''}', () {
      final (:s, :rides, :linked) = twins();
      final base = shownRow(s, linked).attachedToLayerId!;
      s
        ..selectLayer(base)
        ..selectFrameIndex(5);
      s.createDrawingAtCurrentFrame();
      final own = shownRow(s, linked).timeline[5]!.frameId!;
      paint(s, linked, own, 200);
      final cel = shownRow(s, rides).timeline[0]!.frameId!;
      s.celLayers.add(rides, cel);
      expect(shownRow(s, rides).frameById(own), isNull, reason: '⛔전제');

      final (from, onto) = into ? (rides, linked) : (linked, rides);
      void trade() {
        sweep(s, from, from: into ? 0 : 5, to: into ? 0 : 5);
        drag(s, from, onto: onto, frames: into ? 5 : -5);
        s.rangeMove.endFrameRangeMoveDrag();
      }

      int held(LayerId row, FrameId cel) =>
          shownRow(s, row).frameById(cel)!.layers.layers.length;

      trade();
      expect((held(rides, cel), held(linked, own)), (1, 2));
      if (back) {
        trade();
        expect((held(rides, cel), held(linked, own)), (2, 1));
      }
      while (held(rides, cel) != 2 || held(linked, own) != 1) {
        s.undo();
      }
    });
  }

  for (final (name, from, to) in [
    ('the cel of two layers onto one of one', 0, 2),
    ('the cel of one layer onto the one of two', 2, 0),
  ]) {
    test('🎯$name, from a synced row onto the row linked with it: each has '
        'the other\'s layers, on both rows, and its own once undone', () {
      final (:s, :rides, :linked) = twins();
      final cel = shownRow(s, rides).timeline[0]!.frameId!;
      s
        ..selectLayer(rides)
        ..selectFrameIndex(0);
      s.celLayers.add(rides, cel);
      final second = shownRow(s, rides).frameById(cel)!.layers.layers.last;
      final key = s.brushFrameKeyForCut(
        s.requireActiveCut,
        rides,
        PictureId.at(cel, second.number),
      );
      final first = s.pixelEditing.coordinator!.currentSurfaceOf(
        s.brushFrameKeyForCut(
          s.requireActiveCut,
          rides,
          PictureId.first(shownRow(s, rides).timeline[2]!.frameId!),
        ),
      );
      s.pixelEditing.coordinator!.restoreSurfaceSnapshot(key, first);
      final was = layers(s, rides);
      expect([for (final cel in was) cel.length], [2, 1], reason: '⛔전제');
      expect(first.tileAt(TileCoord(x: 0, y: 0)), isNotNull);
      expect(layers(s, linked), was, reason: '⛔전제: one bank');

      sweep(s, rides, from: from, to: from);
      drag(s, rides, onto: linked, frames: to - from);
      s.rangeMove.endFrameRangeMoveDrag();
      for (final row in [rides, linked]) {
        expect(layers(s, row), [was[1], was[0]]);
      }

      s.undo();
      for (final row in [rides, linked]) {
        expect(layers(s, row), was);
      }
    });
  }
}
