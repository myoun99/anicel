import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timeline/timeline_drag_preview.dart';

import 'package:anicel/src/services/commands/link_mirror.dart'
    show celNamesBeside;

import '../../helpers/a_session_of_painted_rows.dart';
import '../../helpers/pill_row_clipboard.dart';

/// Two rows of one cut can each hold a cel of one name, two drawings: a row
/// made independent of its links keeps its cels' names. A block carried from
/// one onto the other lands beside or in place of a cel of its own name, and
/// each drawing is still there — after the move, its undo and its redo
/// (`CelNamer`; card inner-layers-are-proven-from-every-side ②, 2026-12-31:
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
  /// two [copies] pasted linked and made independent. A [label] is written on
  /// the cel on frame 0 before they are. [mirrored], a synced row rides
  /// each, in [mirrors] by the row it rides.
  ({
    EditorSessionManager s,
    List<LayerId> rows,
    Map<LayerId, LayerId> mirrors,
  })
  rowsOfOneNaming({
    LayerId Function(EditorSessionManager s)? make,
    String? label,
    bool mirrored = false,
    int copies = 2,
  }) {
    final mirrors = <LayerId, LayerId>{};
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
      for (var copy = 0; copy < copies; copy += 1) {
        s.selectLayer(first);
        copyRowsWithThePill(s);
        pasteLinkedWithThePill(s);
        made.add(s.activeLayer!.id);
      }
      s.layerVerbs.unlinkLayers(made);
      if (mirrored) {
        for (final row in made) {
          mirrors[row] = mirrorsOn(s, row, 1).single;
        }
      }
    });
    expect(
      {for (final row in made) shownRow(s, row).timeline[0]!.frameId},
      hasLength(1),
      reason: '전제: one name, three rows',
    );
    expect(
      {for (final row in made) redAt(s, row, 0)},
      hasLength(copies + 1),
      reason: '전제: a drawing each',
    );
    return (
      s: s,
      rows: [
        for (final row in s.layers)
          if (made.contains(row.id)) row.id,
      ],
      mirrors: mirrors,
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
      final (:s, :rows, mirrors: _) = rowsOfOneNaming(make: make);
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
    final (:s, :rows, mirrors: _) = rowsOfOneNaming();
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

  // F-276: 「그 경우 물론 싱크 레이어의 그림이 있다면 사라지겠지」 — and it is
  // back the moment the block is, by whatever name the cel went.
  for (final (how, frames) in [('beside', 1), ('in place of', 0)]) {
    test('🎯let go of $how one of its name and carried home again, its synced '
        'row shows what it did — and so does the other\'s', () {
      final (:s, :rows, :mirrors) = rowsOfOneNaming(mirrored: true);
      final [a, b, _] = rows;
      final all = [...rows, ...mirrors.values];
      final was = reds(s, all);
      expect({...was.values}, hasLength(was.length), reason: '⛔전제');

      sweep(s, a, from: 0, to: 0);
      drag(s, a, onto: b, frames: frames);
      s.rangeMove.endFrameRangeMoveDrag();
      expect(
        reds(s, [mirrors[a]!, mirrors[b]!]).values,
        contains(0),
        reason: '⛔전제: a cel new to a row has no picture on the one riding it',
      );
      final away = jsonEncode(s.repository.requireProject().toJson());

      sweep(s, b, from: frames, to: frames);
      drag(s, b, onto: a, frames: -frames);
      s.rangeMove.endFrameRangeMoveDrag();
      expect(reds(s, all), was);

      // A press where the step is not stood on goes to it first (I-41).
      void takeBack() {
        final steps = s.historyManager.undoCount;
        for (var press = 0; press < 2; press += 1) {
          if (s.historyManager.undoCount == steps) {
            s.undo();
          }
        }
      }

      takeBack();
      expect(jsonEncode(s.repository.requireProject().toJson()), away);
      takeBack();
      expect(reds(s, all), was);
    });
  }

  test('🎯two rows carried together and home again, their synced rows show '
      'what they did', () {
    final (:s, :rows, :mirrors) = rowsOfOneNaming(mirrored: true);
    final [a, b, c] = rows;
    final all = [...rows, ...mirrors.values];
    final was = reds(s, all);

    sweep(s, a, from: 0, to: 0, over: b);
    drag(s, a, onto: b);
    s.rangeMove.endFrameRangeMoveDrag();
    expect(redAt(s, c, 0), was[(b, 0)], reason: '⛔전제: they went');

    sweep(s, b, from: 0, to: 0, over: c);
    drag(s, b, onto: a);
    s.rangeMove.endFrameRangeMoveDrag();
    expect(reds(s, all), was);
  });

  void carry(
    EditorSessionManager s,
    LayerId from,
    int frame,
    LayerId onto,
    int frames,
  ) {
    sweep(s, from, from: frame, to: frame);
    drag(s, from, onto: onto, frames: frames);
    s.rangeMove.endFrameRangeMoveDrag();
  }

  test('🎯one carried away and home leaves alone what a synced row keeps of '
      'another that is away', () {
    final (:s, :rows, :mirrors) = rowsOfOneNaming(mirrored: true);
    final [a, b, _] = rows;
    final all = [...rows, ...mirrors.values];
    final was = reds(s, all);

    carry(s, a, 2, b, 3);
    carry(s, a, 0, b, 1);
    carry(s, b, 1, a, -1);
    carry(s, b, 5, a, -3);
    expect(reds(s, all), was);
  });

  // With a third row of the name there, the other goes by another as well.
  for (final copies in [1, 2]) {
    test('🎯the other\'s cel of ${copies + 1}, come where one of its name was, '
        'shows none of the picture that one had on the row riding it', () {
      final (:s, :rows, :mirrors) = rowsOfOneNaming(
        mirrored: true,
        copies: copies,
      );
      final [a, b, ...] = rows;
      final rides = mirrors[a]!;
      final was = reds(s, [...rows, ...mirrors.values]);

      carry(s, a, 0, b, 1);
      carry(s, b, 0, a, 0);
      expect(redAt(s, a, 0), was[(b, 0)], reason: '⛔전제');
      expect(redAt(s, rides, 0), 0);

      paint(s, rides, shownRow(s, rides).timeline[0]!.frameId!, 200);
      carry(s, b, 1, a, 0);
      expect(redAt(s, a, 1), was[(a, 0)], reason: '⛔전제: home, beside it');
      expect(redAt(s, rides, 1), was[(rides, 0)]);
      expect(redAt(s, rides, 0), 200);
    });
  }

  test('🎯nor where that one went to a row with none of its name', () {
    final (:s, :rows, :mirrors) = rowsOfOneNaming(mirrored: true, copies: 1);
    final [a, b] = rows;
    final rides = mirrors[a]!;
    final was = reds(s, [...rows, ...mirrors.values]);
    s.selectLayer(b);
    s.layerStack.addLayerOfKind(LayerKind.animation);
    final other = s.activeLayer!.id;

    carry(s, a, 0, other, 7);
    carry(s, b, 0, a, 0);
    expect(redAt(s, a, 0), was[(b, 0)], reason: '⛔전제');
    expect(redAt(s, rides, 0), 0);

    carry(s, other, 7, a, -6);
    expect(redAt(s, a, 1), was[(a, 0)], reason: '⛔전제: home, beside it');
    expect(redAt(s, rides, 1), was[(rides, 0)]);
    expect(redAt(s, rides, 0), 0);
  });

  test('🎯nor off the row riding it in a linked cut', () {
    final (:s, :rows, :mirrors) = rowsOfOneNaming(mirrored: true, copies: 1);
    final [a, b] = rows;
    final rides = mirrors[a]!;
    final was = reds(s, [...rows, ...mirrors.values]);
    final first = s.requireActiveCut.id;
    s.cutClipboard
      ..copy()
      ..pasteLinked();
    // The first cut alone shows the cel: one another shows is not carried.
    final linked = s.layers.firstWhere(
      (row) => shownRow(s, row.id).timeline[0]?.frameId != null &&
          redAt(s, row.id, 0) == was[(a, 0)],
    );
    s
      ..selectLayer(linked.id)
      ..selectFrameIndex(0);
    s.cells.deleteCellAtCurrentFrame();
    s.selectCut(first);

    carry(s, a, 0, b, 1);
    carry(s, b, 0, a, 0);
    expect(redAt(s, a, 0), was[(b, 0)], reason: '⛔전제');
    expect(redAt(s, rides, 0), 0);
  });

  // A linked cut's row names the mirrors of the cels its own cut has shown.
  for (final showed in [false, true]) {
    test('🎯nor, in a linked cut that ${showed ? 'had' : 'never'} shown that '
        'one, the picture kept for it on the row riding it', () {
      final (:s, :rows, :mirrors) = rowsOfOneNaming(
        mirrored: true,
        copies: 1,
      );
      final [a, b] = rows;
      final cel = shownRow(s, a).timeline[0]!.frameId!;
      final was = reds(s, [...rows, ...mirrors.values]);
      void standOn(LayerId row, int frame) => s
        ..selectLayer(row)
        ..selectFrameIndex(frame);
      for (final (row, name) in [(a, 'the one'), (b, 'the other')]) {
        standOn(row, 0);
        expect(s.frameVerbs.renameSelectedFrame(name), isNull);
      }
      final first = s.requireActiveCut.id;
      s.cutVerbs.createLinkedCutFromActiveCut();
      final second = s.requireActiveCut.id;
      final [a2, b2] = [
        for (final row in s.layers)
          if (row.attachedToLayerId == null && row.frames.length == 2) row.id,
      ];
      final rides2 = s.layers
          .firstWhere((row) => row.attachedToLayerId == a2)
          .id;
      void show(LayerId row, String name) {
        standOn(row, 0);
        s.createDrawingAtCurrentFrame();
        s.frameVerbs.linkSelectedFrame(
          s.frameVerbs.renameSelectedFrame(name)!,
        );
      }

      if (showed) {
        show(a2, 'the one');
        expect(redAt(s, rides2, 0), was[(mirrors[a]!, 0)], reason: '⛔전제');
        s.cells.deleteCellAtCurrentFrame();
      }
      // The second row's is shown in the second cut alone, the first's in
      // the first — and carried there to the second row, by another name.
      show(b2, 'the other');
      s.selectCut(first);
      standOn(b, 0);
      s.cells.deleteCellAtCurrentFrame();
      carry(s, a, 0, b, 1);
      expect(redAt(s, b, 1), was[(a, 0)], reason: '⛔전제: it went');

      s.selectCut(second);
      carry(s, b2, 0, a2, 0);
      expect(shownRow(s, a2).timeline[0]!.frameId, cel, reason: '⛔전제');
      expect(redAt(s, a2, 0), was[(b, 0)]);
      expect(redAt(s, rides2, 0), 0);
    });
  }

  test('🎯the names beside a row are those of the other rows of every cut its '
      'cels are in — and none of its own, by whatever row of its bank', () {
    late LayerId a;
    late LayerId b;
    final s = sessionOf((s) {
      a = drawingRow(s, [2]);
      b = drawingRow(s, [2]);
    });
    s.selectLayer(a);
    copyRowsWithThePill(s);
    pasteLinkedWithThePill(s);
    Set<FrameId> celsOf(LayerId row) => {
      for (final cel in shownRow(s, row).frames) cel.id,
    };
    final its = celsOf(a);
    final others = celsOf(b);
    final first = s.requireActiveCut.id;
    // …and in a linked cut a row let go of the one here, with a cel of its
    // own since.
    s.cutVerbs.createLinkedCutFromActiveCut();
    final apart = drawingRow(s, [2]);
    final both = celsOf(apart);
    s.layerVerbs.unlinkLayers([apart]);
    s
      ..selectLayer(apart)
      ..selectFrameIndex(4);
    s.createDrawingAtCurrentFrame();
    final there = celsOf(apart).difference(both);
    s.selectCut(first);

    final beside = celNamesBeside(
      s.repository.requireProject(),
      cutId: first,
      layerId: a,
    );
    expect(others, isNotEmpty, reason: '⛔전제');
    expect(there, isNotEmpty, reason: '⛔전제');
    expect(beside, containsAll({...others, ...there}));
    expect(beside.intersection(its), isEmpty);
  });

  test('⛔CONTROL: a cel no other row has the name of keeps it', () {
    final s = sessionOf((s) {
      drawingRow(s, [2]);
      drawingRow(s, [2]);
    });
    final [a, b] = [
      for (final row in s.layers)
        if (row.frames.length == 2) row.id,
    ];
    final cel = shownRow(s, a).timeline[0]!.frameId;
    carry(s, a, 0, b, 7);
    expect(shownRow(s, b).timeline[7]!.frameId, cel);
  });

  test('🎯two rows carried together, one onto the row the other leaves', () {
    final (:s, :rows, mirrors: _) = rowsOfOneNaming();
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
    final (:s, :rows, mirrors: _) = rowsOfOneNaming(label: '1');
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
    final (:s, :rows, mirrors: _) = rowsOfOneNaming();
    final [a, b, _] = rows;
    sweep(s, a, from: 0, to: 0);
    drag(s, a, onto: b, frames: 1);
    final named = _landedOn(s, b, 1);
    expect(
      celPixelsOf(s.dragPreview.value, b, named!),
      (cut: null, row: a, cel: shownRow(s, a).frames.first.id),
      reason: 'what shows it reads its picture where it still is',
    );

    s.rangeMove
      ..updateFrameRangeMoveDrag(frameDelta: 4, targetLayerId: b)
      ..updateFrameRangeMoveDrag(frameDelta: 1, targetLayerId: b);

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
