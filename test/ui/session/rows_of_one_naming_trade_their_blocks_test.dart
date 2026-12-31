import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timeline/timeline_drag_preview.dart';

import '../../helpers/a_session_of_painted_rows.dart';
import '../../helpers/pill_row_clipboard.dart';

/// Two rows of one cut can each hold a cel of one name, two drawings: a row
/// made independent of its links keeps its cels' names. A block carried from
/// one onto the other lands beside or in place of a cel of its own name, and
/// each drawing is still there — after the move, its undo and its redo
/// (`namesOnto`; card inner-layers-are-proven-from-every-side ②, 2026-12-31:
/// one of the two was gone, and the undo brought it back no more).
void main() {
  /// A direction row over the active one, with a drawing on frames 0 and 2.
  LayerId directionRow(EditorSessionManager s) {
    final before = {for (final row in s.layers) row.id};
    s.layerStack.addLayerOfKind(LayerKind.instruction);
    final row = s.layers.firstWhere((row) => !before.contains(row.id)).id;
    for (final start in [0, 2]) {
      s.instructionVerbs.upsertInstructionEventAt(
        row,
        start,
        const InstructionEvent(instructionId: 'pan', length: 1),
      );
    }
    return row;
  }

  /// Three rows whose cels, on frames 0 and 2, go by the same names, each
  /// its own red: a row — [make]'s, a drawing row where nobody says — and
  /// two copies pasted linked and made independent. A [label] is written on
  /// the cel on frame 0 before they are.
  ({EditorSessionManager s, List<LayerId> rows}) rowsOfOneNaming({
    LayerId Function(EditorSessionManager s)? make,
    String? label,
  }) {
    final made = <LayerId>[];
    final s = sessionOf((s) {
      final first = make?.call(s) ?? drawingRow(s, [2]);
      made.add(first);
      if (label != null) {
        s
          ..selectLayer(first)
          ..selectFrameIndex(0);
        expect(s.frameVerbs.renameSelectedFrame(label), isNull);
      }
      for (var copy = 0; copy < 2; copy += 1) {
        s.selectLayer(first);
        copyRowsWithThePill(s);
        pasteLinkedWithThePill(s);
        made.add(s.activeLayer!.id);
      }
      s.layerVerbs.unlinkLayers(made);
    });
    expect(
      {for (final row in made) shownRow(s, row).timeline[0]!.frameId},
      hasLength(1),
      reason: '전제: one name, three rows',
    );
    expect(
      {for (final row in made) redAt(s, row, 0)},
      hasLength(3),
      reason: '전제: three drawings',
    );
    return (
      s: s,
      rows: [
        for (final row in s.layers)
          if (made.contains(row.id)) row.id,
      ],
    );
  }

  /// The red of every block of [rows], by row and frame.
  Map<(LayerId, int), int> reds(EditorSessionManager s, List<LayerId> rows) => {
    for (final row in rows)
      for (final frame in shownRow(s, row).timeline.keys)
        (row, frame): redAt(s, row, frame),
  };

  void expectThereAndBack(
    EditorSessionManager s,
    List<LayerId> rows, {
    required void Function() move,
    required Map<(LayerId, int), int> after,
  }) {
    final before = reds(s, rows);
    final project = jsonEncode(s.repository.requireProject().toJson());

    move();
    s.rangeMove.endFrameRangeMoveDrag();
    expect(reds(s, rows), after);

    s.undo();
    expect(reds(s, rows), before);
    expect(jsonEncode(s.repository.requireProject().toJson()), project);

    s.redo();
    expect(reds(s, rows), after);
  }

  for (final (what, make) in [
    ('a block', null),
    ('a direction row\'s drawing', directionRow),
  ]) {
    test('🎯$what let go of on another of its name trades places with it', () {
      final (:s, :rows) = rowsOfOneNaming(make: make);
      final [a, b, _] = rows;
      final was = reds(s, rows);

      expectThereAndBack(
        s,
        rows,
        move: () {
          sweep(s, a, from: 0, to: 0);
          drag(s, a, onto: b);
        },
        after: {...was, (a, 0): was[(b, 0)]!, (b, 0): was[(a, 0)]!},
      );
    });
  }

  test('🎯…and let go of beside it, both are on the row', () {
    final (:s, :rows) = rowsOfOneNaming();
    final [a, b, _] = rows;
    final was = reds(s, rows);

    expectThereAndBack(
      s,
      rows,
      move: () {
        sweep(s, a, from: 0, to: 0);
        drag(s, a, onto: b, frames: 1);
      },
      after: {...was, (b, 1): was[(a, 0)]!}..remove((a, 0)),
    );
  });

  test('🎯two rows carried together, one onto the row the other leaves', () {
    final (:s, :rows) = rowsOfOneNaming();
    final [a, b, c] = rows;
    final was = reds(s, rows);

    expectThereAndBack(
      s,
      rows,
      move: () {
        sweep(s, a, from: 0, to: 0, over: b);
        drag(s, a, onto: b);
      },
      after: {
        ...was,
        (b, 0): was[(a, 0)]!,
        (c, 0): was[(b, 0)]!,
        (a, 0): was[(c, 0)]!,
      },
    );
  });

  test('🎯labelled alike too, one let go of beside the other asks whether '
      'they are one — and made one, the row\'s own is what both show', () {
    final (:s, :rows) = rowsOfOneNaming(label: '1');
    final [a, b, _] = rows;
    final was = reds(s, rows);
    final own = shownRow(s, b).timeline[0]!.frameId!;
    final cels = shownRow(s, b).frames.length;
    sweep(s, a, from: 0, to: 0);
    drag(s, a, onto: b, frames: 1);
    final carried = _landedOn(s, b, 1)!;

    final asked = s.rangeMove.endFrameRangeMoveDrag()!.single;
    expect((asked.from, asked.onto), (a, b));
    expect(asked.held, {carried: own});
    expect(reds(s, rows), was, reason: 'nothing is written till it is said');

    s.rangeMove.endFrameRangeMoveDrag(joinTakenNames: true);
    expect(shownRow(s, b).timeline[1]!.frameId, own);
    expect(shownRow(s, b).frames, hasLength(cels));
    expect(reds(s, rows), {...was, (b, 1): was[(b, 0)]!}..remove((a, 0)));

    // The move and the joining are one press or two.
    for (var press = 0; press < 2; press += 1) {
      if (shownRow(s, a).timeline[0] == null) {
        s.undo();
      }
    }
    expect(reds(s, rows), was);
  });

  test('the hand carrying it calls it one thing all the way', () {
    final (:s, :rows) = rowsOfOneNaming();
    final [a, b, _] = rows;
    sweep(s, a, from: 0, to: 0);
    drag(s, a, onto: b, frames: 1);
    final named = _landedOn(s, b, 1);

    s.rangeMove
      ..updateFrameRangeMoveDrag(frameDelta: 4, targetLayerId: b)
      ..updateFrameRangeMoveDrag(frameDelta: 1, targetLayerId: b);

    expect(named, isNotNull);
    expect(_landedOn(s, b, 1), named);
    s.rangeMove.endFrameRangeMoveDrag();
    expect(shownRow(s, b).timeline[1]!.frameId, named);
  });
}

/// What the block at [frame] of [row] shows while a drag is on, as the
/// timeline is told it.
FrameId? _landedOn(EditorSessionManager s, LayerId row, int frame) =>
    switch (s.dragPreview.value) {
      BlockMoveDragPreview(:final previewLayers) =>
        previewLayers[row]?.timeline[frame]?.frameId,
      _ => null,
    };
