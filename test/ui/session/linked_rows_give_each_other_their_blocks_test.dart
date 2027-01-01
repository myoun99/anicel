import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/timeline_coverage.dart';
import 'package:anicel/src/ui/dialogs/app_progress_dialog.dart';
import 'package:anicel/src/ui/dialogs/frame_name_conflict_dialog.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/paste_linked_asking_first.dart';
import 'package:anicel/src/ui/text/place_lines.dart';
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart';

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
  void drawn(EditorSessionManager s, LayerId row, int frame, {String? name}) {
    s.selectLayer(row);
    s.selectFrameIndex(frame);
    s.createDrawingAtCurrentFrame();
    final cel = s.requireActiveCut.layers.byId(row)!.timeline[frame]!.frameId!;
    paint(s, row, cel, red += 1);
    if (name != null) {
      s.frameVerbs.renameSelectedFrame(name);
    }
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

  for (final up in [true, false]) {
    for (final linked in [true, false]) {
      for (final named in [true, false]) {
        test('🚨the cels of one and of the row beyond it pasted '
            '${linked ? 'linked' : 'on their own'} a row ${up ? 'up' : 'down'}, '
            '${named ? 'named' : 'with no name'}: each row has what came to '
            'it', () {
          final (:s, :rows) = fourRows();
          final (near, far) = up ? (2, 3) : (1, 0);
          final ahead = up ? 1 : 2;
          drawn(s, rows[near], at, name: named ? 'near' : null);
          drawn(s, rows[far], at, name: named ? 'far' : null);
          final before = blocks(s, rows);
          final layers = s.requireActiveCut.layers;

          s.clearFrameRangeSelection();
          sweep(s, rows[near], from: at, to: at, over: rows[far]);
          final pill = TimelineToolbarPanelContext(s)..copyFrame();
          s.clearFrameRangeSelection();
          sweep(s, rows[ahead], from: at, to: at, over: rows[near]);
          linked
              ? s.clipboard.pasteLinkedFrameAtCurrentFrame(joinTakenNames: true)
              : pill.pasteIndependentFrame();

          final after = blocks(s, rows);
          expect(after, {
            ...before,
            (ahead, at): before[(near, at)],
            (near, at): before[(far, at)],
          });
          expectOneBank(s, rows);
          s.historyManager.undo();
          expect(s.requireActiveCut.layers, layers);
          expect(blocks(s, rows), before);
        });
      }
    }
  }

  for (final first in [true, false]) {
    test('🚨a name held beyond the press joins a cel ${first ? 'the upper' : 'the lower'} '
        'of the two shows alone', () {
      final (:s, :rows) = fourRows();
      final (row, other) = first ? (rows[1], rows[2]) : (rows[2], rows[1]);
      drawn(s, rows[1], 10, name: '1');
      final held = blocks(s, rows)[(1, 10)];
      drawn(s, row, at);
      drawn(s, other, at + 1);
      final steps = s.historyManager.undoCount;

      s.clearFrameRangeSelection();
      sweep(s, rows[1], from: at, to: at + 1, over: rows[2]);
      final plan = s.blockNaming.plan(
        s.blockNaming.timelineTargets!,
        from: 1,
      );
      expect(plan.hasJoins, isTrue, reason: '⛔premise');
      s.blockNaming.apply(plan);

      expect(s.historyManager.undoCount, steps + 1);
      expect(blocks(s, rows).values.where((each) => each == held), hasLength(2));
      expectOneBank(s, rows);
    });
  }

  /// Two drawings of one name, each on a row of its own, beside the two
  /// linked rows: swept, both of them.
  ({EditorSessionManager s, List<LayerId> rows, FrameId one, FrameId other})
  twoOfOneName() {
    final (:s, rows: four) = fourRows();
    final top = drawingRow(s, const []);
    final shown = [for (final row in s.layers) row.id];
    final rows = [...four, top]
      ..sort((a, b) => shown.indexOf(a) - shown.indexOf(b));
    if (rows.first == top) {
      rows
        ..clear()
        ..addAll([...four.reversed, top]);
    }
    expect({rows[1], rows[2]}, {four[1], four[2]}, reason: '⛔premise');
    drawn(s, rows[3], at, name: '1');
    drawn(s, rows[4], at, name: '1');
    FrameId celOf(LayerId row) =>
        s.requireActiveCut.layers.byId(row)!.timeline[at]!.frameId!;
    final (one, other) = (celOf(rows[3]), celOf(rows[4]));
    s.clearFrameRangeSelection();
    sweep(s, rows[3], from: at, to: at, over: rows[4]);
    return (s: s, rows: rows, one: one, other: other);
  }

  /// [twoOfOneName], in the hand over the two linked rows.
  ({EditorSessionManager s, List<LayerId> rows, FrameId one, FrameId other})
  twoOfOneNameOverTheLinkedRows() {
    final two = twoOfOneName();
    drag(two.s, two.rows[3], onto: two.rows[1], frames: 0);
    return two;
  }

  /// That the two linked rows of [rows] show one drawing at [at], the only
  /// one of its name in their bank.
  void expectOneOfTheName(EditorSessionManager s, List<LayerId> rows) {
    final bank = s.requireActiveCut.layers.byId(rows[1])!.frames;
    expect(bank.where((cel) => cel.name == '1'), hasLength(1));
    final after = blocks(s, rows);
    expect(after[(1, at)], after[(2, at)], reason: 'one drawing on both');
    expectOneBank(s, rows);
  }

  test('🚨two drawings of one name come to the two at once: the second is '
      'asked of as of a name its row holds, and linked it is the first', () {
    final (:s, :rows, :one, :other) = twoOfOneNameOverTheLinkedRows();
    final steps = s.historyManager.undoCount;
    final layers = s.requireActiveCut.layers;

    final joins = s.rangeMove.endFrameRangeMoveDrag();
    expect(s.requireActiveCut.layers, layers, reason: 'nothing is written');
    expect(joins, hasLength(1));
    final (:from, :onto, :held) = joins!.single;
    expect(
      (from, onto, held.keys.single, held.values.single),
      anyOf((rows[4], rows[2], other, one), (rows[3], rows[1], one, other)),
    );

    s.rangeMove.endFrameRangeMoveDrag(joinTakenNames: true);
    expectOneOfTheName(s, rows);
    expect(s.historyManager.undoCount, steps + 1);
    s.historyManager.undo();
    expect(s.requireActiveCut.layers, layers);
  });

  test('🚨two drawings of one name pasted on the two at once: the second is '
      'asked of, and linked it is the first', () {
    final (:s, :rows, :one, :other) = twoOfOneName();
    final reds = {redOfCel(s, rows[3], one), redOfCel(s, rows[4], other)};
    expect(reds, hasLength(2), reason: '⛔premise');
    TimelineToolbarPanelContext(s).copyFrame();
    s.clearFrameRangeSelection();
    sweep(s, rows[1], from: at, to: at, over: rows[2]);
    final steps = s.historyManager.undoCount;
    final layers = s.requireActiveCut.layers;

    final joins = s.clipboard.pasteLinkedFrameAtCurrentFrame();
    expect(s.requireActiveCut.layers, layers, reason: 'nothing is written');
    expect(joins, hasLength(1));

    s.clipboard.pasteLinkedFrameAtCurrentFrame(joinTakenNames: true);
    expectOneOfTheName(s, rows);
    expect(s.historyManager.undoCount, steps + 1);
    s.historyManager.undo();
    expect(s.requireActiveCut.layers, layers);
  });

  for (final pasted in [true, false]) {
    test('🚨two of a name their bank holds, ${pasted ? 'pasted' : 'moved'} '
        'onto the two at once, each join the one held', () {
      final (:s, :rows, one: _, other: _) = twoOfOneName();
      if (pasted) {
        TimelineToolbarPanelContext(s).copyFrame();
      }
      drawn(s, rows[2], 10, name: '1');
      final kept = blocks(s, rows)[(2, 10)];
      final held = s.requireActiveCut.layers
          .byId(rows[2])!
          .timeline[10]!
          .frameId!;
      s.clearFrameRangeSelection();
      if (pasted) {
        sweep(s, rows[1], from: at, to: at, over: rows[2]);
        expect(
          [
            for (final join in s.clipboard.pasteLinkedFrameAtCurrentFrame()!)
              join.held,
          ],
          [
            [held],
            [held],
          ],
        );
        s.clipboard.pasteLinkedFrameAtCurrentFrame(joinTakenNames: true);
      } else {
        sweep(s, rows[3], from: at, to: at, over: rows[4]);
        drag(s, rows[3], onto: rows[1], frames: 0);
        expect(
          [
            for (final join in s.rangeMove.endFrameRangeMoveDrag()!)
              join.held.values.single,
          ],
          [held, held],
        );
        s.rangeMove.endFrameRangeMoveDrag(joinTakenNames: true);
      }

      expect(blocks(s, rows)[(1, at)], kept);
      expect(blocks(s, rows)[(2, 10)], kept);
      expectOneOfTheName(s, rows);
    });
  }

  testWidgets('🚨and the window asks by the row it comes to: the drawing it '
      'would be is on no row yet', (tester) async {
    final (:s, :rows, one: _, other: _) = twoOfOneName();
    TimelineToolbarPanelContext(s).copyFrame();
    s.clearFrameRangeSelection();
    sweep(s, rows[1], from: at, to: at, over: rows[2]);
    final asked = s.clipboard.pasteLinkedFrameAtCurrentFrame()!.single.layerId;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => pasteLinkedAskingFirst(
              context,
              s,
              place: () => s.clipboard.timelinePlace,
              window: AppWaitWindow.working('paste'),
            ),
            child: const Text('paste'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('paste'));
    await tester.pumpAndSettle();

    final window = tester.widget<FrameNameConflictDialog>(
      find.byType(FrameNameConflictDialog),
    );
    expect(window.subject, LinkSubject.pastedFrames);
    expect(window.targets, rowPlaceLines(s.repository.requireProject(), asked));
    expect(window.targets, hasLength(1));
  });

  test('🚨one drawing pasted on the two at once is one drawing there, and '
      'nothing is asked: none is left out', () {
    final (:s, :rows, one: _, other: _) = twoOfOneName();
    s.clearFrameRangeSelection();
    sweep(s, rows[3], from: at, to: at);
    TimelineToolbarPanelContext(s).copyFrame();
    s.clearFrameRangeSelection();
    sweep(s, rows[1], from: at, to: at, over: rows[2]);

    expect(s.clipboard.pasteLinkedFrameAtCurrentFrame(), isNull);
    expect(blocks(s, rows)[(1, at)], blocks(s, rows)[(3, at)]);
    expectOneOfTheName(s, rows);
  });

  test('a drawing pasted linked on the row linked with its own is that '
      'drawing, and nothing is asked, as on its own row', () {
    final (:s, :rows) = fourRows();
    drawn(s, rows[1], at, name: '1');
    final cel = s.requireActiveCut.layers.byId(rows[1])!.timeline[at]!.frameId;
    s.clearFrameRangeSelection();
    sweep(s, rows[1], from: at, to: at);
    TimelineToolbarPanelContext(s).copyFrame();
    for (final (row, start) in [(rows[2], at), (rows[1], at + 2)]) {
      s.clearFrameRangeSelection();
      sweep(s, row, from: start, to: start);
      expect(s.clipboard.pasteLinkedFrameAtCurrentFrame(), isNull);
      expect(
        s.requireActiveCut.layers.byId(row)!.timeline[start]!.frameId,
        cel,
      );
    }
    expectOneOfTheName(s, rows);
  });

  for (final first in [true, false]) {
    test('🚨a drawing cut off the ${first ? 'upper' : 'lower'} of the two and '
        'pasted on both comes back as it was, on both', () {
      final (:s, :rows) = fourRows();
      final row = first ? rows[2] : rows[1];
      drawn(s, row, at, name: '1');
      final cel = s.requireActiveCut.layers.byId(row)!.timeline[at]!.frameId!;
      final red = blocks(s, rows)[(first ? 2 : 1, at)];
      s.clearFrameRangeSelection();
      sweep(s, row, from: at, to: at);
      TimelineToolbarPanelContext(s).cutRun();
      s.clearFrameRangeSelection();
      sweep(s, rows[1], from: at, to: at, over: rows[2]);

      expect(s.clipboard.pasteLinkedFrameAtCurrentFrame(), isNull);
      expect(blocks(s, rows)[(1, at)], red);
      expectOneOfTheName(s, rows);
      for (final id in [rows[1], rows[2]]) {
        final shown = s.requireActiveCut.layers.byId(id)!.timeline[at];
        expect(shown!.frameId, cel);
      }
    });
  }

  final lettingGo = <String, void Function(EditorSessionManager, LayerId)>{
    'deleted': (s, _) => s.cells.deleteCellAtCurrentFrame(),
    'cut': (s, _) => TimelineToolbarPanelContext(s).cutRun(),
    'thinned out by an edge': (s, row) {
      final begun = s.edgeDrag.beginExposureEdgeDrag(
        layerId: row,
        blockStartIndex: 2,
        edge: TimelineBlockEdge.start,
      );
      expect(begun, isTrue, reason: '⛔premise');
      s.edgeDrag
        ..updateExposureEdgeDrag(1)
        ..endExposureEdgeDrag();
    },
  };
  for (final MapEntry(key: what, value: hand) in lettingGo.entries) {
    test('a cel both rows show, $what in both at once, is in their bank no '
        'more', () {
      final (:s, :rows) = fourRows();
      final before = blocks(s, rows);
      final layers = s.requireActiveCut.layers;

      sweep(s, rows[1], from: 0, to: 3, over: rows[2]);
      hand(s, rows[1]);

      final after = blocks(s, rows);
      expect(
        after.values.where((red) => red == before[(1, 2)]).length +
            after.values.where((red) => red == before[(1, 0)]).length,
        lessThan(4),
        reason: '⛔liveness',
      );
      expectOneBank(s, rows);
      s.historyManager.undo();
      expect(s.requireActiveCut.layers, layers);
      expect(blocks(s, rows), before);
    });
  }
}
