import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/attached_layer_resolve.dart'
    show attachedRowAsShown;
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timeline/layer_row_drag.dart'
    show LayerRowSubject;

import '../../helpers/a_session_of_painted_rows.dart';

/// A drawing on a row riding another is the picture ON a cel of that one
/// (F-278): where two cuts are made one and the cel takes its namesake's
/// place in the other, the drawing on it goes with it.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  List<Cut> cutsOf(EditorSessionManager s) => s.activeTrack.cuts;

  Cut cutOf(EditorSessionManager s, CutId id) =>
      cutsOf(s).firstWhere((cut) => cut.id == id);

  /// The row with one riding it, and the one riding.
  (Layer, Layer) pairOf(Cut cut) {
    final rider = cut.layers.firstWhere((row) => row.attachedToLayerId != null);
    final base = cut.layers.firstWhere(
      (row) => row.id == rider.attachedToLayerId,
    );
    return (base, rider);
  }

  /// The cels the two rows of [cut] show on its first frame.
  (FrameId, FrameId) celsOf(Cut cut) {
    final (base, rider) = pairOf(cut);
    return (
      base.timeline[0]!.frameId!,
      attachedRowAsShown(rider, cut.layers).timeline[0]!.frameId!,
    );
  }

  /// The reds they show.
  (int, int) redsOf(EditorSessionManager s, CutId id) {
    final cut = cutOf(s, id);
    final (base, rider) = pairOf(cut);
    final (cel, on) = celsOf(cut);
    int redIn(LayerId row, FrameId cel) =>
        redOf(s, s.brushFrameKeyForCut(cut, row, PictureId.first(cel)));
    return (redIn(base.id, cel), redIn(rider.id, on));
  }

  void paintTheRider(EditorSessionManager s, CutId id, int red) {
    s.selectCut(id);
    paint(s, pairOf(cutOf(s, id)).$2.id, celsOf(cutOf(s, id)).$2, red);
  }

  /// Two cuts that are one, the second showing a cel named 2 the first holds
  /// and does not show, with a drawing on it.
  ({EditorSessionManager s, CutId first, CutId second}) twoCuts() {
    late LayerId row;
    final s = sessionOf((s) {
      row = drawingRow(s, const [0]);
      mirrorsOn(s, row, 1);
    });
    final first = s.requireActiveCut.id;
    s.cutVerbs.createLinkedCutFromActiveCut();
    final second = s.requireActiveCut.id;
    s
      ..selectLayer(pairOf(s.requireActiveCut).$1.id)
      ..selectFrameIndex(0)
      ..createDrawingAtCurrentFrame()
      ..frameVerbs.renameSelectedFrame('2');
    final (base, rider) = pairOf(s.requireActiveCut);
    final (cel, on) = celsOf(s.requireActiveCut);
    paint(s, base.id, cel, 70);
    paint(s, rider.id, on, 90);
    expect(redsOf(s, second), (70, 90), reason: '⛔전제');
    expect(
      pairOf(cutOf(s, first)).$2.baseFrameLinks.containsKey(cel),
      isFalse,
      reason: '⛔전제: the first cut has nothing on it',
    );
    return (s: s, first: first, second: second);
  }

  /// A duplicate of the cut [id], alone: a cut of its own.
  CutId aloneFrom(EditorSessionManager s, CutId id) {
    s
      ..selectCut(id)
      ..cutVerbs.duplicateActiveCut();
    return s.requireActiveCut.id;
  }

  /// A linked copy of [row], in the cut it is in.
  LayerId linkedCopyOf(EditorSessionManager s, LayerId row) {
    s.rowSelectionVerbs.rowSelection.value = [LayerRowAddress(row)];
    s.layerClipboard
      ..copySelectedRows()
      ..pasteRowsLinked();
    return s.activeLayer!.id;
  }

  /// [into] made one with [origin], whose drawings stay.
  void link(EditorSessionManager s, {required CutId origin, required CutId into}) {
    s
      ..selectCut(origin)
      ..cutVerbs.convertActiveCutToLinked(into);
  }

  // ↩️The cel came to its namesake of the other cut, and the drawing on it
  // stayed by the cel that was gone: the row showed an empty one there
  // (2027-01-02, 1.0.1 too).
  test('🎯a cut made one with another that has nothing on the cel of that '
      'name: the drawing stays on it', () {
    final (:s, :first, :second) = twoCuts();
    final origin = aloneFrom(s, first);
    final target = aloneFrom(s, second);
    expect(redsOf(s, target), (70, 90), reason: '⛔전제');

    link(s, origin: origin, into: target);

    expect(redsOf(s, target), (70, 90));
    expect(
      celsOf(cutOf(s, target)).$1,
      isIn([for (final cel in pairOf(cutOf(s, origin)).$1.frames) cel.id]),
      reason: '⛔전제: one cel in the two',
    );
    s.undo();
    expect(redsOf(s, target), (70, 90));
    s.redo();
    expect(redsOf(s, target), (70, 90));
  });

  // ↩️The cel came to its namesake in the other cut, and the row had the one
  // that was gone on its base's: an empty one was made there instead
  // (2027-01-02, 1.0.1 too).
  test('🎯a drawing with a name on a cel that has none: the two cuts made one, '
      'the drawing of that name shows on it', () {
    final s = sessionOf((s) {
      final base = drawingRow(s, const []);
      final rider = drawingRow(s, const []);
      s.frameVerbs.renameSelectedFrame('2');
      final rows = s.layers;
      s.layerRowDragVerbs
        ..beginLayerRowDrag(LayerRowSubject(rider))
        ..updateLayerRowDropOnRow(
          rows,
          rows.indexWhere((row) => row.id == base),
          base,
        )
        ..endLayerRowDrag();
    });
    final origin = s.requireActiveCut.id;
    final (base, rider) = pairOf(s.requireActiveCut);
    final (cel, on) = celsOf(s.requireActiveCut);
    expect(base.frameById(cel)!.name, isNull, reason: '⛔전제');
    expect(rider.frameById(on)!.name, '2', reason: '⛔전제');
    final reds = redsOf(s, origin);
    expect(reds.$2, isNot(0), reason: '⛔전제');
    final target = aloneFrom(s, origin);
    expect(redsOf(s, target), reds, reason: '⛔전제');

    link(s, origin: origin, into: target);

    expect(redsOf(s, target), reds);
    expect(celsOf(cutOf(s, target)).$2, on, reason: 'the origin\'s');
    s.undo();
    expect(redsOf(s, target), reds);
    s.redo();
    expect(redsOf(s, target), reds);
  });

  /// The copies of every cut of [s], duplicated together.
  List<CutId> allDuplicated(EditorSessionManager s) {
    final had = [for (final cut in cutsOf(s)) cut.id];
    s
      ..updateStoryboardCutSelectionByFrame(
        anchorGlobalFrame: 0,
        headGlobalFrame:
            cutsOf(s).fold(0, (at, cut) => at + cut.duration) - 1,
      )
      ..cutVerbs.duplicateActiveCut();
    return [
      for (final cut in cutsOf(s))
        if (!had.contains(cut.id)) cut.id,
    ];
  }

  test('🎯two cuts that are one duplicated together: each shows the drawing '
      'it showed', () {
    final (:s, first: _, :second) = twoCuts();

    final made = allDuplicated(s);

    expect(made, hasLength(2), reason: '⛔전제');
    expect(redsOf(s, made.last), redsOf(s, second));
  });

  // ↩️What the cels of the base are was asked of a row linked with it — the
  // one riding it, which asked it of its base again: the press ended in a
  // stack overflow (2027-01-02).
  test('🎯…with a row riding under one it is linked with: each shows what it '
      'did', () {
    late LayerId base;
    final s = sessionOf((s) => base = drawingRow(s, const [0]));
    final rider = linkedCopyOf(s, base);
    // Dropped on a row under the base, it rides under it.
    final [under] = mirrorsOn(s, base, 1, placement: AttachedPlacement.below);
    final rows = s.layers;
    s
      ..layerRowDragVerbs.beginLayerRowDrag(LayerRowSubject(rider))
      ..layerRowDragVerbs.updateLayerRowDropOnRow(
        rows,
        rows.indexWhere((row) => row.id == under),
        under,
      )
      ..layerRowDragVerbs.endLayerRowDrag()
      ..selectLayer(under)
      ..layerVerbs.deleteActiveLayer();
    final first = s.requireActiveCut;
    final (there, riding) = pairOf(first);
    expect((there.id, riding.id), (base, rider), reason: '⛔전제');
    expect(
      first.layers.indexOf(riding),
      lessThan(first.layers.indexOf(there)),
      reason: '⛔전제: under it',
    );
    Object bankOf(Layer row) => s.repository
        .requireProject()
        .linkRegistry
        .bankOf(cutId: first.id, layerId: row.id);
    expect(bankOf(riding), bankOf(there), reason: '⛔전제: one row');
    s.cutVerbs.createLinkedCutFromActiveCut();
    s
      ..selectLayer(pairOf(s.requireActiveCut).$1.id)
      ..selectFrameIndex(0)
      ..createDrawingAtCurrentFrame();
    final (cel, on) = celsOf(s.requireActiveCut);
    paint(s, pairOf(s.requireActiveCut).$1.id, cel, 70);
    paint(s, pairOf(s.requireActiveCut).$2.id, on, 90);
    final reds = [for (final cut in cutsOf(s)) redsOf(s, cut.id)];
    expect(reds, hasLength(2), reason: '⛔전제');
    expect(reds.last, (70, 90), reason: '⛔전제');

    final made = allDuplicated(s);

    expect([for (final cut in made) redsOf(s, cut)], reds);
  });

  /// What the window says is replaced as [into] is made one with [origin].
  Future<List<String>> said(
    EditorSessionManager s, {
    required CutId origin,
    required CutId into,
  }) async {
    s.selectCut(origin);
    return (await s.cutVerbs.convertToLinkedCutPreviewData(into))!
        .replacedDrawings;
  }

  // The row asked is not the whole of its link: each names what its own cut
  // has shown.
  test('🎯the drawing on the cel is in the origin\'s linked cut alone: it '
      'shows, and the window names the one it takes the place of', () async {
    final (:s, :first, :second) = twoCuts();
    final (_, on) = celsOf(cutOf(s, second));
    final target = aloneFrom(s, second);
    expect(pairOf(cutOf(s, first)).$2.frameById(on), isNull, reason: '⛔전제');
    final same = await said(s, origin: first, into: target);
    paintTheRider(s, target, 120);
    expect(
      await said(s, origin: first, into: target),
      hasLength(same.length + 1),
    );

    link(s, origin: first, into: target);

    expect(redsOf(s, second), (70, 90));
    expect(redsOf(s, target), (70, 90));
    for (final id in [second, target]) {
      expect(celsOf(cutOf(s, id)).$2, on);
      expect(pairOf(cutOf(s, id)).$2.frameById(on), isNotNull);
    }
  });

  test('🎯…and it is the cel the other cut has one of by the same id: the '
      'origin\'s shows in every cut', () {
    final (:s, :first, :second) = twoCuts();
    s
      ..selectCut(second)
      ..cutVerbs.createLinkedCutFromActiveCut();
    final target = s.requireActiveCut.id;
    s
      ..selectLayer(pairOf(s.requireActiveCut).$1.id)
      ..selectFrameIndex(0)
      ..createDrawingAtCurrentFrame()
      ..frameVerbs.linkSelectedFrame(celsOf(cutOf(s, second)).$1)
      ..cutVerbs.unlinkCuts([target]);
    paintTheRider(s, target, 120);
    expect(
      pairOf(cutOf(s, first)).$2.frameById(celsOf(cutOf(s, second)).$2),
      isNull,
      reason: '⛔전제: the row asked does not name it',
    );
    expect(
      celsOf(cutOf(s, target)).$2,
      celsOf(cutOf(s, second)).$2,
      reason: '⛔전제: one cel in the two',
    );
    expect(redsOf(s, second), (70, 90), reason: '⛔전제');
    expect(redsOf(s, target), (70, 120), reason: '⛔전제');

    link(s, origin: first, into: target);

    expect(redsOf(s, second), (70, 90));
    expect(redsOf(s, target), (70, 90));
    s.undo();
    expect(redsOf(s, second), (70, 90));
    expect(redsOf(s, target), (70, 120));
  });

  test('🎯the drawing on the cel is in the target\'s linked cut alone: it '
      'becomes the origin\'s there, and the window names it', () async {
    final (:s, :first, :second) = twoCuts();
    final origin = aloneFrom(s, second);
    final same = await said(s, origin: origin, into: first);
    paintTheRider(s, second, 120);
    expect(
      await said(s, origin: origin, into: first),
      hasLength(same.length + 1),
    );
    final gone = celsOf(cutOf(s, second)).$2;

    link(s, origin: origin, into: first);

    expect(redsOf(s, origin), (70, 90));
    expect(redsOf(s, second), (70, 90));
    for (final id in [origin, first, second]) {
      expect([
        for (final cel in pairOf(cutOf(s, id)).$2.frames) cel.id,
      ], isNot(contains(gone)));
    }
  });

  // ↩️One cel of the base showed two drawings on it, each in its cut, on a
  // row that says it is one (2027-01-02, 1.0.1 too).
  test('🎯two cuts parted and each given a row on the cel they both show, '
      'made one again: the origin\'s drawing is on it in both', () async {
    late LayerId row;
    final s = sessionOf((s) => row = drawingRow(s, const [0]));
    s
      ..selectLayer(row)
      ..selectFrameIndex(0)
      ..frameVerbs.renameSelectedFrame('1');
    final first = s.requireActiveCut.id;
    s.cutClipboard
      ..copy()
      ..pasteLinked();
    final second = s.requireActiveCut.id;
    s.cutVerbs.unlinkCuts([second]);
    var red = 60;
    for (final id in [first, second]) {
      s.selectCut(id);
      mirrorsOn(
        s,
        cutOf(s, id).layers.firstWhere((row) => row.timeline.isNotEmpty).id,
        1,
      );
      paintTheRider(s, id, red += 20);
    }
    expect(
      celsOf(cutOf(s, first)).$1,
      celsOf(cutOf(s, second)).$1,
      reason: '⛔전제: one cel in the two',
    );
    expect(redsOf(s, first).$2, 80, reason: '⛔전제');
    expect(redsOf(s, second).$2, 100, reason: '⛔전제');
    expect(await said(s, origin: first, into: second), hasLength(1));

    link(s, origin: first, into: second);

    expect(redsOf(s, first).$2, 80);
    expect(redsOf(s, second).$2, 80);
    s.undo();
    expect(redsOf(s, second).$2, 100);
  });

  /// A cut of one drawn cel named 1, and its duplicate with a row on it the
  /// first has not, drawn on — on the row of it [onRow] answers, where asked.
  ({EditorSessionManager s, CutId first, CutId second}) ridingInTheCopy({
    LayerId Function(EditorSessionManager s, LayerId copied)? onRow,
  }) {
    late LayerId row;
    final s = sessionOf((s) => row = drawingRow(s, const [0]));
    s
      ..selectLayer(row)
      ..selectFrameIndex(0)
      ..frameVerbs.renameSelectedFrame('1');
    final first = s.requireActiveCut.id;
    final second = aloneFrom(s, first);
    final copied = s.requireActiveCut.layers.firstWhere(
      (row) => row.timeline.isNotEmpty,
    );
    paint(s, copied.id, copied.timeline[0]!.frameId!, 70);
    mirrorsOn(s, onRow?.call(s, copied.id) ?? copied.id, 1);
    paintTheRider(s, second, 90);
    expect(redsOf(s, second), (70, 90), reason: '⛔전제');
    return (s: s, first: first, second: second);
  }

  // ↩️The rows that join one of the origin's went with their cel, and a row
  // the origin has none for did not: it rode cels its base showed no more,
  // in the cut it was of and in the one that gained it (검증/서피스
  // 2027-01-02, 1.0.1 too).
  test('🎯a row on the cel that the origin has not: its drawing shows on the '
      'origin\'s, in both', () async {
    final (:s, :first, :second) = ridingInTheCopy();
    final ofFirst = [
      for (final row in cutOf(s, first).layers)
        if (row.timeline[0]?.frameId case final cel?)
          redOf(
            s,
            s.brushFrameKeyForCut(
              cutOf(s, first),
              row.id,
              PictureId.first(cel),
            ),
          ),
    ].single;
    expect(ofFirst, isNot(70), reason: '⛔전제: another drawing');
    expect(
      await said(s, origin: first, into: second),
      hasLength(1),
      reason: 'the one under it alone is replaced',
    );

    link(s, origin: first, into: second);

    expect(redsOf(s, second), (ofFirst, 90));
    expect(redsOf(s, first), (ofFirst, 90));
    s.undo();
    expect(redsOf(s, second), (70, 90));
    s.redo();
    expect(redsOf(s, second), (ofFirst, 90));
    expect(redsOf(s, first), (ofFirst, 90));
  });

  test('🎯…and on a linked copy of the row, in the cut it was pasted in', () {
    final (:s, :first, :second) = ridingInTheCopy(
      onRow: linkedCopyOf,
    );
    List<Layer> drawn(CutId id) => [
      for (final row in cutOf(s, id).layers)
        if (row.attachedToLayerId == null && row.frames.isNotEmpty) row,
    ];
    expect(drawn(first), hasLength(1), reason: '⛔전제');
    expect(drawn(second), hasLength(2), reason: '⛔전제');

    link(s, origin: first, into: second);

    final (under, on) = redsOf(s, second);
    expect(under, isNot(70), reason: 'the origin\'s');
    expect(on, 90);
    s.undo();
    expect(redsOf(s, second), (70, 90));
  });

  // Two cels of the one row become one of the origin's: what is drawn on the
  // second has no cel of its own to hang on.
  for (final onACopy in [false, true]) {
    test('🎯two cels under the row become the one: the drawing on the cel '
        'that stays is on it, in a cut linked with it too, and the window '
        'names the other${onACopy ? ' — on a linked copy of the row' : ''}',
        () async {
      late LayerId row;
      final s = sessionOf((s) => row = drawingRow(s, const [0]));
      s
        ..selectLayer(row)
        ..selectFrameIndex(0)
        ..frameVerbs.renameSelectedFrame('1');
      final first = s.requireActiveCut.id;
      s.cutClipboard
        ..copy()
        ..pasteLinked();
      final second = s.requireActiveCut.id;
      s.cutVerbs.unlinkCuts([second]);
      final drawn = s.requireActiveCut.layers.firstWhere(
        (row) => row.timeline.isNotEmpty,
      );
      // The cel the two cuts both have goes by another name here, and the
      // one beside it takes the name it had.
      s
        ..selectLayer(drawn.id)
        ..selectFrameIndex(0)
        ..frameVerbs.renameSelectedFrame('2')
        ..selectFrameIndex(1)
        ..createDrawingAtCurrentFrame()
        ..frameVerbs.renameSelectedFrame('1');
      final base = onACopy ? linkedCopyOf(s, drawn.id) : drawn.id;
      // A cut linked with it that shows the second cel alone.
      s.cutVerbs.createLinkedCutFromActiveCut();
      final third = s.requireActiveCut.id;
      s.selectCut(second);
      final rider = mirrorsOn(s, base, 1).single;
      FrameId on(CutId cut, int frame) {
        final (_, rider) = pairOf(cutOf(s, cut));
        return attachedRowAsShown(
          rider,
          cutOf(s, cut).layers,
        ).timeline[frame]!.frameId!;
      }

      int redOn(CutId cut) {
        final (_, rider) = pairOf(cutOf(s, cut));
        return redOf(
          s,
          s.brushFrameKeyForCut(
            cutOf(s, cut),
            rider.id,
            PictureId.first(on(cut, 0)),
          ),
        );
      }

      s
        ..selectCut(third)
        ..selectLayer(pairOf(cutOf(s, third)).$1.id)
        ..selectFrameIndex(0)
        ..createDrawingAtCurrentFrame()
        ..frameVerbs.linkSelectedFrame(
          cutOf(s, second).layers.byId(base)!.timeline[1]!.frameId!,
        );
      final quiet = (await said(s, origin: first, into: second)).length;
      s.selectCut(second);
      paint(s, rider, on(second, 0), 80);
      paint(s, rider, on(second, 1), 90);
      expect(redOn(third), 90, reason: '⛔전제');
      expect(
        pairOf(cutOf(s, third)).$2.baseFrameLinks.values,
        isNot(contains(on(second, 0))),
        reason: '⛔전제: it has not shown the other',
      );
      expect(
        await said(s, origin: first, into: second),
        hasLength(quiet + 1),
      );

      link(s, origin: first, into: second);

      expect(redOn(second), 80);
      expect(redOn(third), 80);
      s.undo();
      expect(redOn(second), 80);
      expect(redOn(third), 90);
    });
  }

  // 원본 승리, and the window says so: ↩️the drawing was the origin's from
  // there on and no line had told it, and what it had been stayed in the
  // file on no cel (2027-01-02, 1.0.1 too).
  test('🎯a cut made one with another that has a drawing on the cel of that '
      'name: the origin\'s shows, and the window names the one it takes the '
      'place of', () async {
    final (:s, first: _, :second) = twoCuts();
    final origin = aloneFrom(s, second);
    final target = aloneFrom(s, second);
    final same = await said(s, origin: origin, into: target);
    paintTheRider(s, target, 120);
    expect(redsOf(s, target), (70, 120), reason: '⛔전제');
    expect(
      await said(s, origin: origin, into: target),
      hasLength(same.length + 1),
    );
    final gone = celsOf(cutOf(s, target)).$2;

    link(s, origin: origin, into: target);

    for (final id in [origin, target]) {
      expect(redsOf(s, id), (70, 90));
      expect([
        for (final cel in pairOf(cutOf(s, id)).$2.frames) cel.id,
      ], isNot(contains(gone)));
    }
    s.undo();
    expect(redsOf(s, target), (70, 120));
  });
}
