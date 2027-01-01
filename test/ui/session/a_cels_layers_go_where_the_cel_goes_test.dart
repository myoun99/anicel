import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/cel_layers.dart';
import 'package:anicel/src/models/cel_layers_edited.dart';
import 'package:anicel/src/models/cel_owners.dart';
import 'package:anicel/src/models/cel_pictures.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_blend_mode.dart';
import 'package:anicel/src/models/layer_color.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/services/commands/convert_to_linked_cut_plan.dart'
    show LayerMergeResolution;
import 'package:anicel/src/services/editing/default_layer_helpers.dart'
    show linkedCopyCoveringCelFor;
import 'package:anicel/src/services/editing/rows_being_linked.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/project_file_door.dart' show SaveAsked;

import '../../helpers/a_cel_of_one_tile.dart';
import '../../helpers/a_session_of_painted_rows.dart';
import '../../helpers/opened_session.dart';
import '../../helpers/pill_row_clipboard.dart';
import '../../helpers/project_scratch_folder.dart';
import '../../helpers/reference_to.dart';

/// What a cel holds: its layers, and the red of each picture, 0 for an
/// empty one.
typedef Held = ({CelLayers layers, String reds});

/// The rows a cel is about to leave one of.
typedef _Left = ({EditorSessionManager s, LayerId row, LayerId other});

/// 🗣️유저 2026-12-29 (card a-cel-holds-layers-of-its-own): 「셀안에 별개로
/// 레이어 두자는것도 직관적이고 마음에들어」 — and what a cel holds goes where
/// the cel goes: every picture of it, and which layers they are, their
/// order, their names and how each is laid.
void main() {
  // A cel of several layers copied is made one picture on the engine, whose
  // faces come out of the bundle.
  TestWidgetsFlutterBinding.ensureInitialized();

  /// Three made, the second deleted: the first, and the third in a folder.
  final layers = CelLayers(
    nodes: [
      CelLayer.first,
      CelFolder(
        name: 'shadows',
        nodes: const [
          CelLayer(
            number: 3,
            name: 'under the hair',
            laying: (
              opacity: 0.5,
              blendMode: LayerBlendMode.multiply,
              isVisible: false,
              clipsToBelow: true,
              layerColor: LayerColor(main: 0xFFFF0000),
            ),
          ),
        ],
      ),
    ],
  );
  const third = 200;

  Layer rowIn(Cut cut, LayerId row) => cut.layers.byId(row)!;

  BrushFrameKey keyOf(
    EditorSessionManager s,
    Cut cut,
    LayerId row,
    PictureId picture,
  ) => s.brushFrameKeyForCut(cut, row, picture);

  /// What [row]'s cel [cel] in [cut] holds.
  Held heldBy(EditorSessionManager s, Cut cut, LayerId row, FrameId cel) {
    final frame = rowIn(cut, row).frameById(cel)!;
    return (
      layers: frame.layers,
      reds: [
        for (final picture in picturesOf(frame))
          redOf(s, keyOf(s, cut, row, picture)),
      ].join(' '),
    );
  }

  /// What the cel [row] shows at [frame] holds.
  Held heldAt(EditorSessionManager s, LayerId row, int frame) {
    final cut = s.requireActiveCut;
    return heldBy(s, cut, row, rowIn(cut, row).timeline[frame]!.frameId!);
  }

  /// A cel row with cels at 0, 2 and 4, another beside it, and a synced row
  /// on the first — the first row's cel at 0 holding [layers], its third
  /// picture painted [third].
  ({
    EditorSessionManager s,
    LayerId row,
    LayerId other,
    LayerId mirror,
    Held held,
  })
  rows() {
    late LayerId row;
    late LayerId other;
    late LayerId mirror;
    final s = sessionOf((s) {
      row = drawingRow(s, [2, 4]);
      mirror = mirrorsOn(s, row, 1).single;
      s.selectLayer(row);
      other = drawingRow(s, [2]);
    });
    final cut = s.requireActiveCut;
    final layer = rowIn(cut, row);
    final cel = layer.timeline[0]!.frameId!;
    s.repository.replaceLayer(
      layer: rowWithLayersHung(layer, {cel: layers}),
    );
    s.pixelEditing.coordinator!.restoreSurfaceSnapshot(
      keyOf(s, cut, row, PictureId.at(cel, 3)),
      aCelFilled(cut.canvasSize, [third, 0, 0, 255]),
    );
    s.selectLayer(row);
    s.selectFrameIndex(0);
    final held = heldAt(s, row, 0);
    expect(
      held,
      (layers: layers, reds: '${redAt(s, row, 0)} $third'),
      reason: '전제',
    );
    return (s: s, row: row, other: other, mirror: mirror, held: held);
  }

  Set<LayerId> rowsNow(EditorSessionManager s) => {
    for (final layer in s.requireActiveCut.layers) layer.id,
  };

  LayerId theNewRow(EditorSessionManager s, Set<LayerId> before) =>
      s.requireActiveCut.layers
          .where((layer) => !before.contains(layer.id))
          .where((layer) => layer.attachedToLayerId == null)
          .single
          .id;

  group('🎯a copy holds them all, as its own', () {
    /// [copy]'s cel at [frame] holds what the source's did, and a stroke on
    /// the source's third picture since is none of the copy's.
    void expectACopy(
      ({
        EditorSessionManager s,
        LayerId row,
        LayerId other,
        LayerId mirror,
        Held held,
      })
      of,
      LayerId copy,
      int frame, {
      required Cut from,
    }) {
      final s = of.s;
      expect(heldAt(s, copy, frame), of.held);
      final cel = rowIn(from, of.row).timeline[0]!.frameId!;
      s.pixelEditing.coordinator!.restoreSurfaceSnapshot(
        keyOf(s, from, of.row, PictureId.at(cel, 3)),
        aCelFilled(from.canvasSize, [1, 0, 0, 255]),
      );
      expect(heldAt(s, copy, frame), of.held, reason: 'its own pictures');
    }

    test('a row duplicated', () {
      final of = rows();
      final before = rowsNow(of.s);
      of.s.layerVerbs.duplicateActiveLayer();
      expectACopy(
        of,
        theNewRow(of.s, before),
        0,
        from: of.s.requireActiveCut,
      );
    });

    test('a row copied and pasted', () {
      final of = rows();
      copyRowsWithThePill(of.s);
      final before = rowsNow(of.s);
      pasteWithThePill(of.s);
      expectACopy(
        of,
        theNewRow(of.s, before),
        0,
        from: of.s.requireActiveCut,
      );
    });

    test('a cut duplicated', () {
      final of = rows();
      final source = of.s.requireActiveCut;
      final at = source.layers.indexWhere((layer) => layer.id == of.row);
      of.s.cutVerbs.duplicateActiveCut();
      expect(of.s.requireActiveCut.id, isNot(source.id), reason: '전제');
      expectACopy(of, of.s.requireActiveCut.layers[at].id, 0, from: source);
    });

    test('a cut copied and pasted', () {
      final of = rows();
      final source = of.s.requireActiveCut;
      final at = source.layers.indexWhere((layer) => layer.id == of.row);
      of.s.cutClipboard.copy();
      of.s.cutClipboard.paste();
      expect(of.s.requireActiveCut.id, isNot(source.id), reason: '전제');
      expectACopy(of, of.s.requireActiveCut.layers[at].id, 0, from: source);
    });

    test('a block duplicated', () {
      final of = rows();
      of.s.frameVerbs.duplicateActiveBlock(linked: false);
      final starts = [
        for (final MapEntry(:key, :value)
            in rowIn(of.s.requireActiveCut, of.row).timeline.entries)
          if (!value.ghost) key,
      ];
      expectACopy(of, of.row, starts[1], from: of.s.requireActiveCut);
    });

    test('a block pasted on its own', () {
      final of = rows();
      of.s.copyFrameAtCurrentFrame();
      of.s.selectLayer(of.other);
      of.s.selectFrameIndex(2);
      of.s.pasteIndependentFrameAtCurrentFrame();
      final at = [
        for (final MapEntry(:key, :value)
            in rowIn(of.s.requireActiveCut, of.other).timeline.entries)
          if (rowIn(of.s.requireActiveCut, of.other)
                  .frameById(value.frameId!)!
                  .layers
                  .isPlain ==
              false)
            key,
      ].single;
      expectACopy(of, of.other, at, from: of.s.requireActiveCut);
    });
  });

  group('🎯a cel that leaves its links', () {
    /// The cut the verb made beside the one stood in.
    Cut linkedCut(EditorSessionManager s) {
      final before = {
        for (final track in s.repository.requireProject().currentTimeline.tracks)
          for (final cut in track.cuts) cut.id,
      };
      s.cutVerbs.createLinkedCutFromActiveCut();
      return [
        for (final track in s.repository.requireProject().currentTimeline.tracks)
          for (final cut in track.cuts)
            if (!before.contains(cut.id)) cut,
      ].single;
    }

    void paintThird(EditorSessionManager s, Cut cut, LayerId row, FrameId cel) =>
        s.pixelEditing.coordinator!.restoreSurfaceSnapshot(
          keyOf(s, cut, row, PictureId.at(cel, 3)),
          aCelFilled(cut.canvasSize, [1, 0, 0, 255]),
        );

    test('a block shown twice, made two', () {
      final (:s, :row, other: _, mirror: _, :held) = rows();
      s.frameVerbs.duplicateActiveBlock(linked: true);
      List<FrameId> shown() => [
        for (final value
            in rowIn(s.requireActiveCut, row).timeline.values)
          if (!value.ghost) value.frameId!,
      ];
      expect(shown()[0], shown()[1], reason: '전제: one cel, shown twice');
      s.cells.unlinkCells();
      final [first, second, ...] = shown();
      expect(first, isNot(second));
      final cut = s.requireActiveCut;
      expect(heldBy(s, cut, row, first), held);
      expect(heldBy(s, cut, row, second), held);
      paintThird(s, cut, row, first);
      expect(heldBy(s, cut, row, second), held, reason: 'its own pictures');
    });

    test('a linked cut let go of', () {
      final (:s, :row, other: _, mirror: _, :held) = rows();
      final source = s.requireActiveCut;
      final cel = rowIn(source, row).timeline[0]!.frameId!;
      final at = source.layers.indexWhere((layer) => layer.id == row);
      final made = linkedCut(s);
      s.cutVerbs.unlinkCuts([made.id]);
      final cut = s.cutById(made.id)!;
      expect(heldBy(s, cut, cut.layers[at].id, cel), held);
      paintThird(s, source, row, cel);
      expect(
        heldBy(s, cut, cut.layers[at].id, cel),
        held,
        reason: 'its own pictures',
      );
    });

    test('a linked cut whose first is deleted', () {
      final (:s, :row, other: _, mirror: _, :held) = rows();
      final source = s.requireActiveCut;
      final cel = rowIn(source, row).timeline[0]!.frameId!;
      final at = source.layers.indexWhere((layer) => layer.id == row);
      final made = linkedCut(s);
      s.selectCut(source.id);
      s.cutVerbs.deleteActiveCut();
      expect(s.cutById(source.id), isNull, reason: '전제');
      final cut = s.cutById(made.id)!;
      expect(heldBy(s, cut, cut.layers[at].id, cel), held);
    });
  });

  test('🎯the panel a linked copy of a file\'s row is born with holds what the '
      'cel it shows does', () {
    final (:s, :row, other: _, mirror: _, held: _) = rows();
    final layer = rowIn(s.requireActiveCut, row);
    final cel = layer.frameById(layer.timeline[0]!.frameId!)!;
    final shown = cel.copyWith(filePicture: 0);
    final born = linkedCopyCoveringCelFor(
      layer.copyWith(
        frames: [shown],
        mediaReference: referenceTo('a.png'),
      ),
      frameId: const FrameId('panel'),
      cutDuration: 6,
    );
    expect(born.picturedFrom, shown);
    expect(born.frame.layers, layers);
  });

  test('🎯a row joining another\'s links hands over every picture of its '
      'cels', () {
    final (:s, :row, other: _, mirror: _, held: _) = rows();
    final source = s.requireActiveCut;
    final at = source.layers.indexWhere((layer) => layer.id == row);
    s.cutVerbs.duplicateActiveCut();
    final copy = s.requireActiveCut;
    final joining = copy.layers[at].timeline[0]!.frameId!;
    final linking = RowsBeingLinked(s.repository.requireProject())
      ..linkPair(
        origin: (from: source.id, origin: source.layers[at]),
        target: (into: copy.id, target: copy.layers[at]),
        resolution: LayerMergeResolution(
          originLayerId: row,
          targetLayerId: copy.layers[at].id,
          retargetedFrameIds: const {},
          joiningFrameIds: [joining],
        ),
        plannedGroupId: 'g',
      );
    expect(linking.rekeys, [
      for (final number in [1, 3])
        (
          keyOf(s, copy, copy.layers[at].id, PictureId.at(joining, number)),
          keyOf(s, source, row, PictureId.at(joining, number)),
        ),
    ]);
  });

  test('🎯a cel carried into another cut takes every picture along', () {
    final (:s, :row, :other, mirror: _, held: _) = rows();
    final cut = s.requireActiveCut;
    s.cutVerbs.duplicateActiveCut();
    final into = s.requireActiveCut;
    final cel = rowIn(cut, row).timeline[0]!.frameId!;
    expect(
      s.blockMoveCommands.cutCrossingCommand([
        (from: cut.id, fromRow: row, to: into.id, toRow: other, cel: cel),
      ]).pairs,
      [
        for (final number in [1, 3])
          (
            keyOf(s, cut, row, PictureId.at(cel, number)),
            keyOf(s, into, other, PictureId.at(cel, number)),
          ),
      ],
    );
  });

  test('🎯a block pasted on a synced row hangs them all in its cel, and one '
      'undo gives it back the one it held', () {
    final (:s, :row, other: _, :mirror, :held) = rows();
    final cel = s.requireActiveCut.layers
        .byId(mirror)!
        .baseFrameLinks[rowIn(s.requireActiveCut, row).timeline[4]!.frameId!]!;
    Held ofTheMirror() => heldBy(s, s.requireActiveCut, mirror, cel);

    final before = ofTheMirror();
    expect(before.layers.isPlain, isTrue, reason: '전제');
    s.copyFrameAtCurrentFrame();
    s.selectLayer(mirror);
    s.selectFrameIndex(4);
    s.pasteIndependentFrameAtCurrentFrame();
    expect(ofTheMirror(), held);
    // ↩️It kept the blocks it is shown by, its base's, as its own
    // (2026-12-31).
    expect(rowIn(s.requireActiveCut, mirror).timeline, isEmpty);
    s.undo();
    expect(ofTheMirror(), before);
  });

  /// Two synced rows of one cut linked with each other — one bank of cels —
  /// the first cel of [layers] and the second of one plain layer: the row
  /// they ride copied and pasted linked beside itself.
  ({EditorSessionManager s, List<LayerId> pair, List<FrameId> cels})
  linkedMirrors() {
    final (:s, :row, other: _, :mirror, held: _) = rows();
    final base = rowIn(s.requireActiveCut, row).timeline;
    final links = rowIn(s.requireActiveCut, mirror).baseFrameLinks;
    // Its first cel holds the layers.
    sweep(s, row, from: 0, to: 0);
    drag(s, row, onto: mirror);
    s.rangeMove.endFrameRangeMoveDrag();
    s.clearFrameRangeSelection();
    s.selectLayer(row);
    final before = rowsNow(s);
    copyRowsWithThePill(s);
    pasteLinkedWithThePill(s);
    final copy = theNewRow(s, before);
    return (
      s: s,
      pair: [
        mirror,
        s.requireActiveCut.layers
            .singleWhere((layer) => layer.attachedToLayerId == copy)
            .id,
      ],
      cels: [for (final at in [0, 2]) links[base[at]!.frameId!]!],
    );
  }

  /// What each row of [pair] holds in each of [cels].
  List<List<Held>> heldByEach(
    EditorSessionManager s,
    List<LayerId> pair,
    List<FrameId> cels,
  ) => [
    for (final row in pair)
      [for (final cel in cels) heldBy(s, s.requireActiveCut, row, cel)],
  ];

  /// The first row's first block onto the second row's second.
  void tradeTheTwo(EditorSessionManager s, List<LayerId> pair) {
    sweep(s, pair.first, from: 0, to: 0);
    drag(s, pair.first, onto: pair.last, frames: 2);
    s.rangeMove.endFrameRangeMoveDrag();
  }

  // 상담 2027-01-01: a write a row, the second gave the first one's cel its
  // old layers back, and a save and an open let the picture of the other go.
  test('🚨a trade between two rows of one cut linked with each other keeps '
      'every layer of both cels, in both rows', () {
    final (:s, :pair, :cels) = linkedMirrors();
    final [[first, second], others] = heldByEach(s, pair, cels);
    expect(others, [first, second], reason: '⛔premise: the one bank');
    expect(first.layers.isPlain, isFalse, reason: '⛔premise');
    expect(second.layers.isPlain, isTrue, reason: '⛔premise');

    tradeTheTwo(s, pair);
    expect(heldByEach(s, pair, cels), [
      for (final _ in pair) [second, first],
    ]);

    s.historyManager.undo();
    expect(heldByEach(s, pair, cels), [
      for (final _ in pair) [first, second],
    ]);
  });

  test('🚨and a save after it, opened again, has every picture of both',
      () async {
    final (:s, :pair, :cels) = linkedMirrors();
    final [[first, second], _] = heldByEach(s, pair, cels);
    tradeTheTwo(s, pair);

    final folder = Directory.systemTemp.createTempSync('anicel-traded');
    deleteAfterSessionEnds(folder);
    final path = '${folder.path.replaceAll('\\', '/')}/project.anicel';
    await s.projectDoor.saveProjectToFile(path, asked: SaveAsked.byAPerson);
    final opened = await openedSession(path);
    addTearDown(opened.dispose);
    standUpTheCanvasOn(
      opened,
      keyOf(
        opened,
        opened.requireActiveCut,
        pair.first,
        PictureId.first(cels.first),
      ),
    );
    expect(
      [
        for (final row in heldByEach(opened, pair, cels))
          [for (final cel in row) cel.reds],
      ],
      [
        for (final _ in pair) [second.reds, first.reds],
      ],
    );
  });

  // 상담 2027-01-01 (card inner-layers-are-proven-from-every-side): the hand
  // was left on the layer it fell to in the cel with fewer, and the next
  // stroke went there.
  test('🎯a trade and a paste undone stand the hand on the layer it stood on '
      'before them, though the cel had it no more', () {
    final (:s, :row, other: _, :mirror, held: _) = rows();
    final cut = s.requireActiveCut;
    final cel = rowIn(cut, row).timeline[0]!.frameId!;
    final mirrors = rowIn(cut, mirror).baseFrameLinks[cel]!;
    int stood(LayerId row, FrameId cel) => s.standingCelLayers.numberIn(
      row,
      rowIn(s.requireActiveCut, row).frameById(cel)!,
    );

    /// Pressed till it steps: the first press only walks to where the edit
    /// was made (I-41).
    void pressed({required bool undo}) {
      int steps() => s.historyManager.undoCount;
      final before = steps();
      for (var press = 0; press < 2 && steps() == before; press += 1) {
        undo ? s.undo() : s.redo();
      }
      expect(steps(), before + (undo ? -1 : 1), reason: '⛔premise');
    }

    s.celLayers.standOn(row, cel, 3);

    sweep(s, row, from: 0, to: 0);
    drag(s, row, onto: mirror);
    s.rangeMove.endFrameRangeMoveDrag();
    s.selectLayer(row);
    s.selectFrameIndex(0);
    expect(stood(row, cel), 1, reason: '⛔premise: it has no third');
    pressed(undo: true);
    expect(stood(row, cel), 3);
    pressed(undo: false);
    expect(stood(row, cel), 1);

    s.celLayers.standOn(mirror, mirrors, 3);
    s.selectLayer(row);
    s.selectFrameIndex(4);
    s.copyFrameAtCurrentFrame();
    s.selectLayer(mirror);
    s.selectFrameIndex(0);
    s.pasteIndependentFrameAtCurrentFrame();
    expect(
      heldBy(s, s.requireActiveCut, mirror, mirrors).layers.isPlain,
      isTrue,
      reason: '⛔premise: pasted',
    );
    expect(stood(mirror, mirrors), 1);
    pressed(undo: true);
    expect(stood(mirror, mirrors), 3);
  });

  test('🎯a trade with a synced row trades them all, and one undo trades '
      'them back', () {
    final (:s, :row, other: _, :mirror, :held) = rows();
    final cut = s.requireActiveCut;
    final cel = rowIn(cut, mirror)
        .baseFrameLinks[rowIn(cut, row).timeline[0]!.frameId!]!;
    Held ofTheMirror() => heldBy(s, s.requireActiveCut, mirror, cel);

    final mirrors = ofTheMirror();
    final steps = s.historyManager.undoCount;
    sweep(s, row, from: 0, to: 0);
    drag(s, row, onto: mirror);
    s.rangeMove.endFrameRangeMoveDrag();

    expect(ofTheMirror(), held);
    final given = heldAt(s, row, 0);
    expect(given.reds, mirrors.reds);
    expect(given.layers.nodes, mirrors.layers.nodes);
    expect(
      rowIn(s.requireActiveCut, row).frames.first.nextLayerNumber(),
      greaterThan(3),
      reason: 'the next one is numbered past what an undo brings back',
    );
    expect(s.historyManager.undoCount, steps + 1);

    s.undo();
    expect(heldAt(s, row, 0), held);
    expect(ofTheMirror(), mirrors);
  });

  test('🎯a block carried onto another row takes them all along', () {
    final (:s, :row, :other, mirror: _, :held) = rows();
    sweep(s, row, from: 0, to: 0);
    drag(s, row, onto: other, frames: 6);
    s.rangeMove.endFrameRangeMoveDrag();
    final now = rowIn(s.requireActiveCut, other);
    final at = [
      for (final MapEntry(:key, :value) in now.timeline.entries)
        if (!value.ghost && !now.frameById(value.frameId!)!.layers.isPlain)
          key,
    ].single;
    expect(heldAt(s, other, at), held);
    s.undo();
    expect(heldAt(s, row, 0), held);
  });

  test('🎯a block whose first picture is empty is drawn while another of '
      'its pictures is', () {
    final (:s, :row, other: _, mirror: _, held: _) = rows();
    final cut = s.requireActiveCut;
    final cel = rowIn(cut, row).timeline[0]!.frameId!;
    void empty(int number) =>
        s.pixelEditing.coordinator!.restoreSurfaceSnapshot(
          keyOf(s, cut, row, PictureId.at(cel, number)),
          aCelFilled(cut.canvasSize, [0, 0, 0, 0]),
        );
    empty(1);
    expect(s.layerStack.celHoldsAPicture(cut, row, cel), isTrue);
    empty(3);
    expect(s.layerStack.celHoldsAPicture(cut, row, cel), isFalse);
  });

  test('🎯a save keeps every picture its layers list, and none of a deleted '
      'one\'s', () {
    final (:s, :row, other: _, mirror: _, held: _) = rows();
    final cut = s.requireActiveCut;
    final cel = rowIn(cut, row).timeline[0]!.frameId!;
    final owners = CelOwners(s.repository.requireProject());
    expect([
      for (var number = 1; number <= 4; number += 1)
        owners.stillHold(keyOf(s, cut, row, PictureId.at(cel, number))),
    ], [true, false, true, false]);
  });

  test('🎯a cel copied, given another layer, then deleted comes back by a '
      'linked paste with the layers it was left with, and a save holds every '
      'picture of it — under the name it was copied by', () {
    final (:s, :row, other: _, mirror: _, held: _) = rows();
    final cut = s.requireActiveCut;
    final cel = rowIn(cut, row).timeline[0]!.frameId!;
    s.copyFrameAtCurrentFrame();
    s.standingCelLayers.pick(row, cel, 3);
    s.celLayers.add(row, cel);
    final added = s.standingCelLayers.numberIn(row, s.selectedFrame!);
    s.pixelEditing.coordinator!.restoreSurfaceSnapshot(
      keyOf(s, cut, row, PictureId.at(cel, added)),
      aCelFilled(cut.canvasSize, [90, 0, 0, 255]),
    );
    final copied = rowIn(s.requireActiveCut, row).frameById(cel)!.name;
    expect(s.frameVerbs.renameSelectedFrame('left'), isNull);
    final left = heldAt(s, row, 0);
    expect(left.layers.layers, hasLength(3), reason: '⛔premise');
    expect(left.reds, endsWith(' 90'), reason: '⛔premise');

    s.deleteSelectionSubject();
    expect(
      rowIn(s.requireActiveCut, row).frameById(cel),
      isNull,
      reason: '⛔premise: gone from the row',
    );
    s.pasteLinkedFrameAtCurrentFrame();

    final back = s.requireActiveCut;
    expect(heldBy(s, back, row, cel), left);
    expect(rowIn(back, row).frameById(cel)!.name, copied);
    final owners = CelOwners(s.repository.requireProject());
    expect([
      for (final number in [1, 3, added])
        owners.stillHold(keyOf(s, back, row, PictureId.at(cel, number))),
    ], everyElement(isTrue));

    // The board's own copy is as it was copied: a paste of its own is.
    s.selectFrameIndex(4);
    s.pasteIndependentFrameAtCurrentFrame();
    final copy = [
      for (final frame in rowIn(s.requireActiveCut, row).frames)
        if (frame.id != cel && frame.layers == layers) frame,
    ];
    expect(copy, hasLength(1));

    s.historyManager.undo();
    s.historyManager.undo();
    expect(rowIn(s.requireActiveCut, row).frameById(cel), isNull);
    s.historyManager.undo();
    expect(heldAt(s, row, 0), left);
  });

  // ↩️Only a cel its own row's edit let go of was remembered (상담
  // 2027-01-01): merged away, it came back with the layers it was copied
  // with, and one put in it since was in no list.
  for (final (way, leaves) in <(String, void Function(_Left))>[
    ('deleted', (of) => of.s.deleteSelectionSubject()),
    (
      'merged with the block after it',
      (of) {
        sweep(of.s, of.row, from: 0, to: 2);
        final merging = of.s.layerMerging;
        expect(merging.landBlocks(merging.planOfBand()), isTrue);
        of.s.clearFrameRangeSelection();
      },
    ),
    (
      // The topmost row a merge takes is the one that stays.
      'merged with the row under it',
      (of) {
        final under = drawingRow(of.s, [0]);
        final cut = of.s.requireActiveCut;
        final rows = [...cut.layers]..removeWhere((it) => it.id == under);
        of.s.repository.setCutLayers(
          cutId: cut.id,
          layers: [rowIn(cut, under), ...rows],
        );
        of.s.rowSelection.value = [
          LayerRowAddress(under),
          LayerRowAddress(of.row),
        ];
        final merging = of.s.layerMerging;
        final plan = merging.planOfSelection()!;
        expect(plan.result.id, of.row, reason: '⛔premise');
        expect(merging.land(plan), isTrue);
      },
    ),
  ]) {
    for (final before in [false, true]) {
      test('🚨a cel copied, given another layer and then $way comes back by a '
          'linked paste with the layers it was left with'
          '${before ? ', though it had left once before' : ''}', () {
        final (:s, :row, :other, mirror: _, held: _) = rows();
        final cut = s.requireActiveCut;
        final cel = rowIn(cut, row).timeline[0]!.frameId!;
        if (before) {
          s.deleteSelectionSubject();
          s.historyManager.undo();
        }
        s.copyFrameAtCurrentFrame();
        s.standingCelLayers.pick(row, cel, 3);
        s.celLayers.add(row, cel);
        s.pixelEditing.coordinator!.restoreSurfaceSnapshot(
          keyOf(s, cut, row, PictureId.at(cel, 4)),
          aCelFilled(cut.canvasSize, [90, 0, 0, 255]),
        );
        final left = heldAt(s, row, 0);
        expect(left.layers.layers, hasLength(3), reason: '⛔premise');
        expect(left.reds, endsWith(' 90'), reason: '⛔premise');

        leaves((s: s, row: row, other: other));
        expect(
          rowIn(s.requireActiveCut, row).frameById(cel),
          isNull,
          reason: '⛔premise: gone from the row, the row still there',
        );
        s.selectLayer(row);
        s.selectFrameIndex(0);
        s.pasteLinkedFrameAtCurrentFrame();

        final back = s.requireActiveCut;
        expect(heldBy(s, back, row, cel), left);
        expect(
          CelOwners(
            s.repository.requireProject(),
          ).stillHold(keyOf(s, back, row, PictureId.at(cel, 4))),
          isTrue,
          reason: 'a save holds it',
        );
      });
    }
  }

  // What a row let go of once is remembered under the cel, and a cel its row
  // holds is past asking that: two promises, the board's and the paste's.
  test('🚨a cel that left once, came back and was given another layer keeps '
      'them all as it is pasted as a link where it stands', () {
    final (:s, :row, other: _, mirror: _, held: _) = rows();
    final cel = rowIn(s.requireActiveCut, row).timeline[0]!.frameId!;
    s.deleteSelectionSubject();
    s.historyManager.undo();
    s.selectFrameIndex(0);
    s.copyFrameAtCurrentFrame();
    s.celLayers.add(row, cel);
    s.pixelEditing.coordinator!.restoreSurfaceSnapshot(
      keyOf(s, s.requireActiveCut, row, PictureId.at(cel, 4)),
      aCelFilled(s.requireActiveCut.canvasSize, [90, 0, 0, 255]),
    );
    final own = heldAt(s, row, 0);
    expect(own.layers.layers, hasLength(3), reason: '⛔premise');
    expect(
      s.repository.layersLastHeldIn(cel)!.layers,
      hasLength(2),
      reason: '⛔premise: what it left with is another',
    );

    s.selectFrameIndex(6);
    s.pasteLinkedFrameAtCurrentFrame();

    expect(
      rowIn(s.requireActiveCut, row).timeline[6]!.frameId,
      cel,
      reason: '⛔premise: the same cel, twice',
    );
    expect(heldAt(s, row, 0), own);
    expect(heldAt(s, row, 6), own);
  });

  test('🎯a pixel verb takes the picture stood on, and over a range every one '
      'its cel shows', () {
    final (:s, :row, other: _, mirror: _, held: _) = rows();
    final cel = rowIn(s.requireActiveCut, row).timeline[0]!.frameId!;
    List<PictureId> named() => [
      for (final key in s.pixelVerbs.pixelVerbCellKeys()) key.pictureId,
    ];
    expect(named(), [PictureId.first(cel)]);
    sweep(s, row, from: 0, to: 0);
    expect(named(), [PictureId.first(cel)], reason: 'the third is shut');
    void eye({required bool isVisible}) => s.celLayers.lay(
      [(row: row, cel: cel, at: const [1, 0])],
      (now) => now.withEye(isVisible: isVisible).withClip(clips: false),
    );
    eye(isVisible: true);
    sweep(s, row, from: 0, to: 0);
    expect(named(), [PictureId.first(cel), PictureId.at(cel, 3)]);

    s.standingCelLayers.pick(row, cel, 3);
    eye(isVisible: false);
    s.clearTimelineSelections();
    expect(named(), isEmpty, reason: '🚨none, stood on one that is shut');
  });
}
