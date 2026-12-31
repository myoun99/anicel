import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track_conte_row.dart';
import 'package:anicel/src/models/track_frame_range.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';

import '../../helpers/a_cel_of_one_tile.dart';
import '../../helpers/a_session_of_painted_rows.dart'
    show redOf, standUpTheCanvasOn;
import '../../helpers/conte_track_fixture.dart' show conteTrackId;
import '../../helpers/two_linked_cuts.dart';

/// Card a-picture-written-over-is-kept-for-the-undo (관제 2026-12-31): the
/// steps that lay a cel's picture on another cel, each over a picture no row
/// shows any more and an undo is to bring back — pressed by the verbs the
/// menus press, and undone.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const one = TwoLinkedCuts.one;
  const shared = TwoLinkedCuts.shared;
  const drawnApart = TwoLinkedCuts.drawnApart;

  group('a cel two linked cuts showed', () {
    test('🎯parted again after it was linked again: what the second cut drew '
        'while it was apart is there two undos later', () {
      final cuts = TwoLinkedCuts()
        ..drawApart()
        ..linkAgain();
      expect(cuts.shown(), (shared, shared), reason: '⛔premise: linked again');
      cuts.part();
      expect(cuts.shown(), (shared, shared), reason: 'each what they showed');
      expect(cuts.linked, isFalse, reason: '⛔premise');

      for (final _ in [1, 2]) {
        cuts.s.historyManager.undo();
        expect(cuts.shown(), (shared, shared));
        cuts.s.historyManager.undo();
        expect(cuts.shown(), (shared, drawnApart));

        cuts.s.historyManager.redo();
        expect(cuts.shown(), (shared, shared));
        cuts.s.historyManager.redo();
        expect(cuts.shown(), (shared, shared));
      }
    });

    test('🎯the cut that kept their picture deleted after they were linked '
        'again: the same', () {
      final cuts = TwoLinkedCuts()
        ..drawApart()
        ..linkAgain();
      cuts.s.selectCut(one);
      cuts.s.cutVerbs.deleteActiveCut();
      expect(cuts.stands(one), isFalse, reason: '⛔premise');
      expect(redOf(cuts.s, cuts.inTwo), shared, reason: 'handed on');

      cuts.s.historyManager.undo();
      expect(cuts.shown(), (shared, shared));
      cuts.s.historyManager.undo();
      expect(cuts.shown(), (shared, drawnApart));

      cuts.s.historyManager
        ..redo()
        ..redo();
      expect(redOf(cuts.s, cuts.inTwo), shared);
    });

    // The two ways a cel leaves its row and keeps its picture for the undo.
    final leaves = <String, void Function(TwoLinkedCuts)>{
      'its block deleted': (cuts) {
        cuts.s.cells.deleteCellAtCurrentFrame();
      },
      "joined to another's name": (cuts) {
        final s = cuts.s;
        s.selectFrameIndex(6);
        s.createDrawingAtCurrentFrame();
        s.frameVerbs.renameSelectedFrame('B');
        s.selectFrameIndex(1);
        s.frameVerbs.linkSelectedFrame(
          s.frameVerbs.renameSelectedFrame('B')!,
        );
      },
    };
    for (final MapEntry(key: how, value: leave) in leaves.entries) {
      test('🎯$how in the first cut, then the second linked to it with its '
          'own: the one that left is there once all is undone', () {
        final cuts = TwoLinkedCuts()..drawApart();
        final s = cuts.s;
        s.selectCut(one);
        s.selectLayer(cuts.row);
        s.selectFrameIndex(1);
        final steps = s.historyManager.undoCount;
        leave(cuts);
        expect(
          cuts.rowOf(one).frameById(cuts.cel),
          isNull,
          reason: '⛔premise: the cel left its row',
        );
        cuts.linkAgain();
        expect(
          cuts.shown(),
          (drawnApart, drawnApart),
          reason: '⛔premise: joined',
        );

        s.historyManager.undo();
        expect(redOf(s, cuts.inTwo), drawnApart);
        while (s.historyManager.undoCount > steps) {
          s.historyManager.undo();
        }
        expect(cuts.rowOf(one).frameById(cuts.cel), isNotNull);
        expect(cuts.shown(), (shared, drawnApart));
      });
    }

    test("🎯a panel dragged from the first cut's conte into the second's, "
        'which had let go of its own: that one is there two undos later', () {
      final cuts = TwoLinkedCuts();
      final s = cuts.s;
      Layer conteOf(CutId cut) => cuts
          .cutOf(cut)
          .layers
          .firstWhere((row) => row.kind == LayerKind.storyboard);
      const panel = PictureId.first(FrameId('p1'));
      BrushFrameKey keyIn(CutId cut) =>
          s.brushFrameKeyForCut(cuts.cutOf(cut), conteOf(cut).id, panel);
      // One name is one panel: both cuts show the first one's.
      for (final cut in [one, cuts.two]) {
        s.selectCut(cut);
        s.selectLayer(conteOf(cut).id);
        s.selectFrameIndex(0);
        if (s.frameVerbs.renameSelectedFrame('A') case final taken?) {
          s.frameVerbs.linkSelectedFrame(taken);
        }
      }
      cuts.paint(keyIn(one), shared);
      cuts.part();
      cuts.paint(keyIn(cuts.two), drawnApart);
      (int, int) shown() => (redOf(s, keyIn(one)), redOf(s, keyIn(cuts.two)));
      expect(shown(), (shared, drawnApart), reason: '⛔premise');
      s.cells.deleteCellAtCurrentFrame();
      expect(conteOf(cuts.two).frameById(panel.cel), isNull, reason: '⛔');

      final seat = LayerRowAddress(trackConteRowId(conteTrackId, seat: 0));
      s.trackFrameRangeSelection.value = TrackFrameRangeSelection(
        trackId: conteTrackId,
        anchorRow: seat,
        rows: [seat],
        startFrame: 0,
        endFrameExclusive: 4,
      );
      expect(s.rangeMove.beginTrackRangeMoveDrag(seat.layerId), isTrue);
      s.rangeMove
        ..updateFrameRangeMoveDrag(frameDelta: 9, targetLayerId: seat.layerId)
        ..endFrameRangeMoveDrag();
      expect(conteOf(one).frameById(panel.cel), isNull, reason: '⛔premise');
      expect(redOf(s, keyIn(cuts.two)), shared, reason: '⛔premise: carried');

      s.historyManager
        ..undo()
        ..undo();
      expect(shown(), (shared, drawnApart));
    });
  });

  // 관제 2026-12-31, card a-cel-changed-apart-is-replaced-without-a-word.
  group('the re-link window, of a cel both cuts hold under one id', () {
    test('🎯drawn on while they were apart, it is named — by its place in the '
        'cut whose drawing goes', () async {
      final cuts = TwoLinkedCuts()..drawApart();

      expect(await cuts.saidReplaced(), [
        startsWith('${cuts.cutOf(cuts.two).name} · '),
      ]);

      cuts.linkAgain();
      expect(cuts.shown(), (10, 10), reason: "the origin's, as it said");
      cuts.s.historyManager.undo();
      expect(cuts.shown(), (10, 200));
    });

    test('drawn on in the cut that stays, it is named all the same: the '
        'other shows something else from then on', () async {
      final cuts = TwoLinkedCuts()..part();
      cuts.paint(cuts.inOne, 90);

      expect(await cuts.saidReplaced(), hasLength(1));
    });

    test('left as it was, it is not', () async {
      expect(await (TwoLinkedCuts()..part()).saidReplaced(), isEmpty);
    });

    test('its block gone from the cut, it is not: nothing there '
        'changes', () async {
      final cuts = TwoLinkedCuts();
      final s = cuts.s;
      s.selectCut(cuts.two);
      s.selectLayer(cuts.rowInTwo);
      s.selectFrameIndex(1);
      s.cells.deleteCellAtCurrentFrame();
      cuts.part();
      cuts.paint(cuts.inOne, 90);

      expect(await cuts.saidReplaced(), isEmpty);
    });

    // A synced attach row keeps no block of its own: it shows its drawings on
    // its base's (상담 2026-12-31).
    test("🎯a synced attach row's drawn on, it is named where its base shows "
        "it, by its base's name", () async {
      final cuts = TwoLinkedCuts();
      final s = cuts.s;
      s.selectCut(one);
      s.selectLayer(cuts.row);
      s.folders.addAttachedLayer(AttachedPlacement.above);
      final mirror = s.activeLayer!;
      final cel = mirror.baseFrameLinks[cuts.cel]!;
      BrushFrameKey keyIn(CutId cut, LayerId row) => s.brushFrameKeyForCut(
        cuts.cutOf(cut),
        row,
        PictureId.first(cel),
      );
      final inTwo = keyIn(cuts.two, cuts.there(mirror.id));
      cuts
        ..paint(keyIn(one, mirror.id), shared)
        ..part();
      expect(await cuts.saidReplaced(), isEmpty, reason: 'one picture yet');

      cuts
        ..paint(cuts.inTwo, drawnApart)
        ..paint(inTwo, drawnApart);
      String placed(String row) =>
          '${cuts.cutOf(cuts.two).name} · $row · A · 2';
      expect(
        await cuts.saidReplaced(),
        unorderedEquals([
          placed(cuts.rowOf(one).name),
          placed(mirror.name),
        ]),
      );
    });

    for (final drawn in [true, false]) {
      test('saved and opened again meanwhile, it is ${drawn ? 'named where it '
          'was drawn on' : 'not where it was left'}', () async {
        final cuts = TwoLinkedCuts();
        drawn ? cuts.drawApart() : cuts.part();
        final opened = await cuts.reopened();

        final told = opened.s.cutVerbs.convertToLinkedCutPreviewData(cuts.two);
        expect(told, isA<Future<Object?>>(), reason: 'read to be told');
        expect((await told)!.replacedDrawings, hasLength(drawn ? 1 : 0));
      });
    }
  });

  // 상담 2026-12-31: the second cut's cel takes the first's layers by the
  // link, and its own third keeps its picture for the undo — under a number
  // the cel has given no layer it still has.
  group('a cel that had a layer more before it was linked again and parted', () {
    final makes =
        <String, ({int shows, void Function(TwoLinkedCuts cuts) press})>{
          'one of its layers copied': (
            shows: shared,
            press: (cuts) => cuts.s.celLayers.duplicate(
              [(row: cuts.rowInTwo, cel: cuts.cel, at: const [0])],
              nameOf: (_) => null,
            ),
          ),
          'a layer added to it': (
            shows: 0,
            press: (cuts) => cuts.s.celLayers.add(cuts.rowInTwo, cuts.cel),
          ),
          'its second merged into its first': (
            shows: 77,
            press: (cuts) {
              final held = (row: cuts.rowInTwo, cel: cuts.cel, at: const [1]);
              cuts.s.celLayers.landMergeDown(
                held,
                cuts.s.celLayers.mergeDownOf(held)!,
                aCelFilled(cuts.cutOf(cuts.two).canvasSize, [77, 0, 0, 255]),
              );
            },
          ),
        };
    for (final (how, made, third, again) in [
      for (final MapEntry(key: how, value: made) in makes.entries)
        for (final third in [200, 0])
          for (final again in [true, false]) (how, made, third, again),
    ]) {
      test('🎯$how${again ? ', opened again meanwhile' : ''}: the layer made '
          'shows what it was made of, and the third, '
          '${third > 0 ? 'drawn' : 'blank'}, is as it was three undos '
          'later', () async {
        final drawn = TwoLinkedCuts();
        drawn.s.selectCut(one);
        drawn.s.celLayers.add(drawn.row, drawn.cel);
        drawn.part();
        drawn.s.selectCut(drawn.two);
        drawn.s.celLayers.add(drawn.rowInTwo, drawn.cel);
        if (third > 0) {
          drawn.paint(drawn.inTwo.atLayer(3), third);
        }
        final cuts = again ? await drawn.reopened() : drawn;
        List<int> numbers() => [
          for (final layer
              in cuts.rowOf(cuts.two).frameById(cuts.cel)!.layers.layers)
            layer.number,
        ];
        expect(numbers(), [1, 2, 3], reason: '⛔premise');
        final steps = cuts.s.historyManager.undoCount;

        cuts
          ..linkAgain()
          ..part();
        expect(numbers(), [1, 2], reason: "⛔premise: the first cut's");
        cuts.s.selectCut(cuts.two);
        final before = numbers().toSet();
        made.press(cuts);
        final number = numbers().toSet().difference(before).single;
        expect(redOf(cuts.s, cuts.inTwo.atLayer(number)), made.shows);

        while (cuts.s.historyManager.undoCount > steps) {
          cuts.s.historyManager.undo();
        }
        expect(numbers(), [1, 2, 3]);
        expect(redOf(cuts.s, cuts.inTwo.atLayer(3)), third);
      });
    }
  });

  // A layer added to a cel and never drawn on holds nothing, and comes back
  // holding nothing.
  for (final (drawn, what) in [(80, 'drawn on'), (0, 'left blank')]) {
    test("🎯a cel's second layer, $what, deleted, and the cel's pictures "
        "traded with another's of two: it has its own two undos later", () {
      const others = 60;
      final s = EditorSessionManager(initialProject: createDefaultProject());
      addTearDown(s.dispose);
      final base = s.activeLayer!.id;
      s.createDrawingAtCurrentFrame();
      s.folders.addAttachedLayer(AttachedPlacement.above);
      final mirror = s.activeLayer!.id;
      final baseCel = s.layerById(base)!.frames.first.id;
      final mirrorCel = s.layerById(mirror)!.baseFrameLinks[baseCel]!;
      BrushFrameKey layerOf(LayerId row, FrameId cel, int number) =>
          s.brushFrameKeyForCut(
            s.requireActiveCut,
            row,
            PictureId.at(cel, number),
          );
      standUpTheCanvasOn(s, layerOf(base, baseCel, 1));
      void paint(BrushFrameKey key, int red) =>
          s.pixelEditing.coordinator!.restoreSurfaceSnapshot(
            key,
            aCelFilled(s.requireActiveCut.canvasSize, [red, 0, 0, 255]),
          );
      s.celLayers.add(base, baseCel);
      s.celLayers.add(mirror, mirrorCel);
      paint(layerOf(base, baseCel, 1), 10);
      paint(layerOf(base, baseCel, 2), others);
      paint(layerOf(mirror, mirrorCel, 1), 20);
      if (drawn > 0) {
        paint(layerOf(mirror, mirrorCel, 2), drawn);
      }
      int layersOf(LayerId row, FrameId cel) =>
          s.layerById(row)!.frameById(cel)!.layers.layers.length;
      ({List<int> base, List<int> mirror}) reds() => (
        base: [
          for (final number in [1, 2]) redOf(s, layerOf(base, baseCel, number)),
        ],
        mirror: [
          for (final number in [1, 2])
            redOf(s, layerOf(mirror, mirrorCel, number)),
        ],
      );
      final before = reds();
      expect(before.base, [10, others], reason: '⛔premise');
      expect(before.mirror, [20, drawn], reason: '⛔premise');

      s.celLayers.delete([(row: mirror, cel: mirrorCel, at: const [1])]);
      expect(layersOf(mirror, mirrorCel), 1, reason: '⛔premise: deleted');
      s.selectLayer(base);
      s.updateFrameRangeSelectionDrag(
        layerId: base,
        anchorIndex: 0,
        headIndex: 0,
      );
      expect(s.rangeMove.beginFrameRangeMoveDrag(base), isTrue);
      s.rangeMove
        ..updateFrameRangeMoveDrag(frameDelta: 0, targetLayerId: mirror)
        ..endFrameRangeMoveDrag();
      expect(layersOf(mirror, mirrorCel), 2, reason: '⛔premise: traded');
      expect(reds().mirror, [10, others], reason: '⛔premise: traded');

      for (final _ in [1, 2]) {
        s.historyManager
          ..undo()
          ..undo();
        expect(layersOf(mirror, mirrorCel), 2);
        expect(reds().base, before.base);
        expect(reds().mirror, before.mirror);

        s.historyManager
          ..redo()
          ..redo();
        expect(reds().mirror, [10, others]);
      }
    });
  }
}
