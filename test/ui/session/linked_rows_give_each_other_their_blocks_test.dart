import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';

import '../../helpers/a_session_of_painted_rows.dart';
import '../../helpers/pill_row_clipboard.dart';

/// 상담 2027-01-01 (card inner-layers-are-proven-from-every-side): rows
/// linked with each other show ONE bank of cels, so a cel whose block goes
/// from one of them to the other leaves no bank. ↩️Each row was written as
/// though the cel were its own alone: the one let it go as the other came to
/// show it, and the block went with it — in 1.0.1 too.
void main() {
  // A row copied is laid out for the engine, whose faces come out of the
  // bundle.
  TestWidgetsFlutterBinding.ensureInitialized();

  const at = 6;

  /// Four rows as the panels draw them, the two in the middle linked with
  /// each other. Each of the two shows a cel of its own.
  ({EditorSessionManager s, List<LayerId> rows}) fourRows() {
    late LayerId low;
    late LayerId linked;
    late LayerId copy;
    late LayerId high;
    final s = sessionOf((s) {
      low = drawingRow(s, const []);
      linked = drawingRow(s, [2]);
      final before = {for (final row in s.requireActiveCut.layers) row.id};
      s.selectLayer(linked);
      copyRowsWithThePill(s);
      pasteLinkedWithThePill(s);
      copy = s.requireActiveCut.layers
          .singleWhere((row) => !before.contains(row.id))
          .id;
      high = drawingRow(s, const []);
    });
    s.clearFrameRangeSelection();
    final shown = [for (final row in s.layers) row.id];
    final rows = [low, linked, copy, high]
      ..sort((a, b) => shown.indexOf(a) - shown.indexOf(b));
    expect({rows[1], rows[2]}, {linked, copy}, reason: '⛔premise');
    return (s: s, rows: rows);
  }

  var red = 100;
  void drawn(EditorSessionManager s, LayerId row, int frame) {
    s.selectLayer(row);
    s.selectFrameIndex(frame);
    s.createDrawingAtCurrentFrame();
    final cel = s.requireActiveCut.layers.byId(row)!.timeline[frame]!.frameId!;
    paint(s, row, cel, red += 1);
  }

  /// The red of every block of [rows], by its row and where it starts.
  Map<(int, int), int> blocks(EditorSessionManager s, List<LayerId> rows) => {
    for (final (n, id) in rows.indexed)
      for (final MapEntry(key: start, value: block)
          in s.requireActiveCut.layers.byId(id)!.timeline.entries)
        if (block.frameId case final cel?) (n, start): redOfCel(s, id, cel),
  };

  void expectOneBank(EditorSessionManager s, List<LayerId> rows) {
    final held = [for (final id in rows) s.requireActiveCut.layers.byId(id)!];
    expect(held[1].frames, held[2].frames, reason: 'one bank');
    for (final row in held) {
      final cels = [for (final cel in row.frames) cel.id];
      expect(cels.toSet(), hasLength(cels.length), reason: 'each cel once');
      final showing = [
        row,
        if (row == held[1]) held[2],
        if (row == held[2]) held[1],
      ];
      expect(
        cels.toSet(),
        {
          for (final each in showing)
            for (final block in each.timeline.values) block.frameId,
        },
        reason: 'each block its cel, and none left behind by one that went',
      );
    }
  }

  for (final both in [false, true]) {
    for (final down in [false, true]) {
      for (final frames in [0, 1]) {
        for (final onABlock in [false, true]) {
          test('🚨${both ? 'the blocks of both' : 'a block of the one'} '
              '${down ? 'down' : 'up'} a row, $frames frames along, '
              '${onABlock ? 'over a block' : 'where none is'}: none is '
              'lost', () {
            final (:s, :rows) = fourRows();
            final step = down ? 1 : -1;
            // One alone goes to the other linked row; of two, the one in
            // front goes past them and the other where it was.
            final from = both == down ? 2 : 1;
            final onto = from + step;
            drawn(s, rows[from], at);
            if (both) {
              drawn(s, rows[from - step], at);
            }
            if (onABlock) {
              drawn(s, rows[onto], at + frames);
            } else if (!both) {
              drawn(s, rows[onto], at + 4);
            }
            final before = blocks(s, rows);
            final layers = s.requireActiveCut.layers;
            expectOneBank(s, rows);

            s.clearFrameRangeSelection();
            sweep(
              s,
              rows[from],
              from: at,
              to: at,
              over: both ? rows[from - step] : null,
            );
            drag(s, rows[from], onto: rows[onto], frames: frames);
            s.rangeMove.endFrameRangeMoveDrag();

            final after = blocks(s, rows);
            expect(
              after[(onto, at + frames)],
              before[(from, at)],
              reason: 'it stands where it was put',
            );
            if (both) {
              expect(after[(from, at + frames)], before[(from - step, at)]);
            }
            expect(
              after.values,
              unorderedEquals(before.values),
              reason: 'and every other stands somewhere',
            );
            expectOneBank(s, rows);

            s.historyManager.undo();
            expect(s.requireActiveCut.layers, layers);
            expect(blocks(s, rows), before);
            s.historyManager.redo();
            expect(blocks(s, rows), after);
          });
        }
      }
    }
  }
}
