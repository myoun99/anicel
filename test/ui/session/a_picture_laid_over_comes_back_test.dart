import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart';

import '../../helpers/a_cel_of_one_tile.dart';
import '../../helpers/a_session_of_painted_rows.dart'
    show redOf, standUpTheCanvasOn;
import '../../helpers/conte_track_fixture.dart';

/// Card a-picture-written-over-is-kept-for-the-undo (관제 2026-12-31): the
/// steps that lay a cel's picture on another cel, each over a picture no row
/// shows any more and an undo is to bring back — pressed by the verbs the
/// menus press, and undone.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('a cel two linked cuts showed', () {
    const one = CutId('cut-1');
    const shared = 10;
    const drawnApart = 200;

    late EditorSessionManager s;
    late CutId two;
    late LayerId row;
    late FrameId cel;
    late BrushFrameKey inOne;
    late BrushFrameKey inTwo;

    Cut cutOf(CutId id) => s.repository
        .requireProject()
        .tracks
        .expand((track) => track.cuts)
        .singleWhere((cut) => cut.id == id);

    bool stands(CutId id) => s.repository
        .requireProject()
        .tracks
        .expand((track) => track.cuts)
        .any((cut) => cut.id == id);

    bool linked() => s.repository.requireProject().linkRegistry.groups.any(
      (group) => group.contains(cutId: one, layerId: row),
    );

    void paint(BrushFrameKey key, int red) =>
        s.pixelEditing.coordinator!.restoreSurfaceSnapshot(
          key,
          aCelFilled(cutOf(one).canvasSize, [red, 0, 0, 255]),
        );

    /// What the cel shows in each cut.
    (int, int) shown() => (redOf(s, inOne), redOf(s, inTwo));

    void unlink() => s.cutVerbs.unlinkCuts([two]);

    void linkAgain() {
      s.selectCut(one);
      s.cutVerbs.convertActiveCutToLinked(two);
    }

    // The first cut's row drawn on, a linked cut of it beside it, then the
    // two parted and the second one's own copy drawn over.
    setUp(() {
      s = EditorSessionManager(initialProject: conteTrackProject());
      addTearDown(s.dispose);
      row = cutOf(one).layers.first.id;
      s.selectGlobalFrame(1);
      s.selectLayer(row);
      s.createDrawingAtCurrentFrame();
      cel = cutOf(one).layers.first.frames.last.id;
      inOne = s.brushFrameKeyForCut(cutOf(one), row, PictureId.first(cel));
      standUpTheCanvasOn(s, inOne);
      paint(inOne, shared);
      final before = {
        for (final cut in s.repository.requireProject().tracks.single.cuts)
          cut.id,
      };
      s.selectTrackRow(conteTrackId);
      StoryboardToolbarPanelContext(s)
        ..copyFrame()
        ..pasteLinkedFrame();
      two = s.repository
          .requireProject()
          .tracks
          .single
          .cuts
          .singleWhere((cut) => !before.contains(cut.id))
          .id;
      inTwo = s.brushFrameKeyForCut(
        cutOf(two),
        s.repository.requireProject().linkRegistry.counterpartIn(
          cutId: one,
          layerId: row,
          targetCutId: two,
        )!,
        PictureId.first(cel),
      );
      expect(shown(), (shared, shared), reason: '⛔premise: linked');
      unlink();
      paint(inTwo, drawnApart);
      expect(shown(), (shared, drawnApart), reason: '⛔premise: parted');
    });

    test('🎯parted again after it was linked again: what the second cut drew '
        'while it was apart is there two undos later', () {
      linkAgain();
      expect(shown(), (shared, shared), reason: '⛔premise: linked again');
      unlink();
      expect(shown(), (shared, shared), reason: 'each with what they showed');
      expect(linked(), isFalse, reason: '⛔premise');

      for (final _ in [1, 2]) {
        s.historyManager.undo();
        expect(shown(), (shared, shared));
        s.historyManager.undo();
        expect(shown(), (shared, drawnApart));

        s.historyManager.redo();
        expect(shown(), (shared, shared));
        s.historyManager.redo();
        expect(shown(), (shared, shared));
      }
    });

    test('🎯the cut that kept their picture deleted after they were linked '
        'again: the same', () {
      linkAgain();
      s.selectCut(one);
      s.cutVerbs.deleteActiveCut();
      expect(stands(one), isFalse, reason: '⛔premise');
      expect(redOf(s, inTwo), shared, reason: 'handed on to the cut left');

      s.historyManager.undo();
      expect(shown(), (shared, shared));
      s.historyManager.undo();
      expect(shown(), (shared, drawnApart));

      s.historyManager
        ..redo()
        ..redo();
      expect(redOf(s, inTwo), shared);
    });

    test('🎯its block deleted in the first cut, then the second linked to it '
        'with its own: the deleted one is there two undos later', () {
      s.selectCut(one);
      s.selectLayer(row);
      s.selectFrameIndex(1);
      s.cells.deleteCellAtCurrentFrame();
      expect(
        cutOf(one).layers.first.frameById(cel),
        isNull,
        reason: '⛔premise: the cel left with its last block',
      );
      linkAgain();
      expect(shown(), (drawnApart, drawnApart), reason: '⛔premise: joined');

      s.historyManager.undo();
      expect(redOf(s, inTwo), drawnApart);
      s.historyManager.undo();
      expect(cutOf(one).layers.first.frameById(cel), isNotNull);
      expect(shown(), (shared, drawnApart));
    });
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

      s.celLayers.delete((row: mirror, cel: mirrorCel, at: const [1]));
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
