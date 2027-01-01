import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';

import '../../helpers/a_session_of_painted_rows.dart';
import '../../helpers/reference_to.dart';

/// 🚨A ROW THAT SHOWS A FILE TAKES NO BLOCK OF ANOTHER ROW, AND NO PICTURE —
/// dragged there as pasted there (🗣️유저 2026-09-11: 「이미지 · 참조 레이어의
/// 프레임 영역 → 받지 않는다」; F-593's 「not a row whose picture is a file's」).
/// A landing trades, so its own block goes onto no other row either, and is
/// still slid along its own.
///
/// ↩️A picture row's file turned them away and a cel row's took them: a
/// movie has no pixels of its own, so a drawing dragged onto its row was
/// under it unseen, an empty cel where it had been, and it was gone for good
/// as the movie was made cels (the save's random hands, 2027-01-01).
void main() {
  for (final file in ['a.png', 'a.mp4']) {
    group('🎯on the row of $file', () {
      late LayerId plain;
      late LayerId otherPlain;
      late LayerId base;
      late LayerId mirror;
      late LayerId image;
      late LayerId shown;
      late LayerId shownToo;
      late LayerId rider;

      EditorSessionManager rows() {
        final s = sessionOf((s) {
          shownToo = drawingRow(s, []);
          rider = mirrorsOn(s, shownToo, 1).single;
          s.selectLayer(shownToo);
          s.layerStack.addLayerOfKind(LayerKind.image);
          image = s.activeLayer!.id;
          base = drawingRow(s, []);
          mirror = mirrorsOn(s, base, 1).single;
          s.selectLayer(base);
          shown = drawingRow(s, []);
          plain = drawingRow(s, []);
          otherPlain = drawingRow(s, []);
        });
        for (final row in [shown, shownToo]) {
          s.repository.updateLayer(
            layerId: row,
            update: (layer) =>
                layer.copyWith(mediaReference: referenceTo('media/$file')),
          );
        }
        return s;
      }

      /// The picture of every row at its first block.
      Map<LayerId, int> pictures(EditorSessionManager s) => {
        for (final row in [
          plain,
          otherPlain,
          base,
          mirror,
          image,
          shown,
          shownToo,
          rider,
        ])
          row: redAt(s, row, 0),
      };

      for (final (name, from, onto) in [
        ("a plain row's block", () => plain, () => shown),
        ("a synced row's picture", () => mirror, () => shown),
        ("a picture row's picture", () => image, () => shown),
        ('a picture of the row synced on it', () => rider, () => shownToo),
        ('its own block, onto a plain row', () => shown, () => plain),
        ('its own, onto a synced row', () => shown, () => mirror),
        ('its own, onto a picture row', () => shown, () => image),
        ('its own, onto the row synced on it', () => shownToo, () => rider),
      ]) {
        test('⛔$name', () {
          final s = rows();
          final was = pictures(s);
          final rowsWere = s.requireActiveCut.layers;
          final steps = s.historyManager.undoCount;

          sweep(s, from(), from: 0, to: 0);
          drag(s, from(), onto: onto());
          s.rangeMove.endFrameRangeMoveDrag();

          expect(pictures(s), was);
          expect(s.requireActiveCut.layers, rowsWere);
          expect(s.historyManager.undoCount, steps);
        });
      }

      test('⛔one of two rows carried together', () {
        final s = rows();
        final was = redAt(s, shown, 0);
        final rowWas = s.layerById(shown);

        sweep(s, plain, from: 0, to: 0, over: otherPlain);
        drag(s, plain, onto: shown);
        s.rangeMove.endFrameRangeMoveDrag();

        expect(redAt(s, shown, 0), was);
        expect(s.layerById(shown), rowWas);
      });

      test('🎯carried with another row it stays, and the other goes', () {
        final s = rows();
        final was = pictures(s);

        sweep(s, plain, from: 0, to: 0, over: shown);
        drag(s, plain, onto: otherPlain);
        s.rangeMove.endFrameRangeMoveDrag();

        expect(pictures(s), {
          ...was,
          plain: was[otherPlain],
          otherPlain: was[plain],
        });
      });

      test('🎯its own block still slides along it', () {
        final s = rows();
        final was = redAt(s, shown, 0);

        sweep(s, shown, from: 0, to: 0);
        drag(s, shown, onto: shown, frames: 3);
        s.rangeMove.endFrameRangeMoveDrag();

        expect(s.layerById(shown)!.timeline.keys, [3]);
        expect(redAt(s, shown, 3), was);
      });
    });
  }
}
