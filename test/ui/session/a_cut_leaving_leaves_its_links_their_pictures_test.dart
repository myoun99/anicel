import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';

import '../../helpers/a_session_of_painted_rows.dart';

/// A cut more, stood in, with a row of its own that is linked with the one
/// the first cut's rows ride: a conte, which takes every seat the track's
/// contes have (F-343), or a drawing row of that one's name with one on it.
CutId _aCutOfItsOwn(EditorSessionManager s) {
  final rows = s.activeTrack.cuts.first.layers;
  s.cutVerbs.createCut();
  if (rows.any((row) => row.kind == LayerKind.storyboard)) {
    conteRow(s, const []);
  } else {
    final ridden = rows.firstWhere((row) => row.attachedToLayerId != null);
    final name = rows
        .firstWhere((row) => row.id == ridden.attachedToLayerId)
        .name;
    LayerId row;
    do {
      row = drawingRow(s, const []);
    } while (s.layers.firstWhere((each) => each.id == row).name != name);
    mirrorsOn(s, row, 1);
  }
  return s.requireActiveCut.id;
}

/// The cut the pictures of linked rows are kept under leaves — deleted, or
/// let go of its links — or joins another's links with the cuts linked to
/// it, and every picture the others show stays: all of the rows' cels, not
/// those one cut's row names (2026-12-31, the random hand's seeds 9018 and
/// 9170).
///
/// ↩️Each handed on the cels ONE row of the bank listed. A row riding the
/// conte lists the panels of its own cut — each linked cut is born with a
/// panel of its own — so what was drawn on a panel of the next cut went when
/// the first was deleted. 1.0.1 does so.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// The row riding the one shown first: a cut linked with another is given
  /// that one's as well, over rows that show nothing there.
  Layer ridingOf(Cut cut) {
    final riding = cut.layers.where((row) => row.attachedToLayerId != null);
    return riding.firstWhere(
      (row) => cut.layers.any(
        (base) =>
            base.id == row.attachedToLayerId && base.timeline[0] != null,
      ),
      orElse: () => riding.first,
    );
  }

  /// The cel [cut]'s riding row shows on its first frame.
  FrameId celOf(Cut cut) {
    final riding = ridingOf(cut);
    final conte = cut.layers.firstWhere(
      (row) => row.id == riding.attachedToLayerId,
    );
    return riding.baseFrameLinks[conte.timeline[0]!.frameId]!;
  }

  /// Three linked cuts, the row riding the one [base] makes painted in the
  /// two linked to the first on the cel each shows first — a conte's panel
  /// each was born with, a drawing row's made there; and the red each shows.
  ({EditorSessionManager s, CutId first, Map<CutId, int> reds}) cuts([
    LayerId Function(EditorSessionManager s, List<int> frames) base = conteRow,
  ]) {
    final s = sessionOf((s) => mirrorsOn(s, base(s, [12]), 1));
    final first = s.requireActiveCut.id;
    for (var n = 0; n < 2; n += 1) {
      s.selectCut(first);
      s.cutVerbs.createLinkedCutFromActiveCut();
    }
    final reds = <CutId, int>{};
    for (final cut in s.repository.requireProject().tracks.first.cuts) {
      if (cut.id == first) {
        continue;
      }
      s.selectCut(cut.id);
      reds[cut.id] = 100 + 50 * reds.length;
      if (base == drawingRow) {
        s
          ..selectLayer(ridingOf(cut).attachedToLayerId!)
          ..selectFrameIndex(0)
          ..createDrawingAtCurrentFrame();
      }
      final now = s.requireActiveCut;
      paint(s, ridingOf(now).id, celOf(now), reds[cut.id]!);
    }
    return (s: s, first: first, reds: reds);
  }

  Map<CutId, int> shown(EditorSessionManager s, Iterable<CutId> of) => {
    for (final cut in s.repository.requireProject().tracks.first.cuts)
      if (of.contains(cut.id))
        cut.id: redOf(
          s,
          s.brushFrameKeyForCut(
            cut,
            ridingOf(cut).id,
            PictureId.first(celOf(cut)),
          ),
        ),
  };

  for (final (does, leave) in [
    (
      'deleted',
      (EditorSessionManager s, CutId cut) {
        s.selectCut(cut);
        s.cutVerbs.deleteActiveCut();
      },
    ),
    (
      'cut to the board',
      (EditorSessionManager s, CutId cut) {
        s.selectCut(cut);
        s.cutClipboard.cut();
      },
    ),
    (
      'let go of its links',
      (EditorSessionManager s, CutId cut) => s.cutVerbs.unlinkCuts([cut]),
    ),
    (
      'let go of its links with the next',
      (EditorSessionManager s, CutId cut) => s.cutVerbs.unlinkCuts([
        for (final each in s.activeTrack.cuts.take(2)) each.id,
      ]),
    ),
    (
      'let go of its links with them all',
      (EditorSessionManager s, CutId cut) => s.cutVerbs.unlinkCuts([
        for (final each in s.activeTrack.cuts) each.id,
      ]),
    ),
    (
      'made another\'s linked one',
      (EditorSessionManager s, CutId cut) {
        _aCutOfItsOwn(s);
        s.cutVerbs.convertActiveCutToLinked(cut);
      },
    ),
    (
      'given another to be linked with it',
      (EditorSessionManager s, CutId cut) {
        final other = _aCutOfItsOwn(s);
        s
          ..selectCut(cut)
          ..cutVerbs.convertActiveCutToLinked(other);
      },
    ),
  ]) {
    for (final (rides, base) in [
      ('the conte', conteRow),
      ('a drawing row', drawingRow),
    ]) {
      test('the first of linked cuts $does leaves the others every picture of '
          'the row riding $rides', () {
        final (:s, :first, :reds) = cuts(base);
        expect(reds, hasLength(2), reason: '전제');
        expect(shown(s, reds.keys), reds, reason: '전제');

        leave(s, first);
        expect(shown(s, reds.keys), reds);

        s.undo();
        expect(shown(s, reds.keys), reds, reason: '되돌린 뒤에도');
        s.redo();
        expect(shown(s, reds.keys), reds, reason: '다시 한 뒤에도');
      });
    }
  }

  test('the timeline of the first of synced cuts deleted leaves the cut in '
      'the other every picture', () {
    final s = sessionOf((s) => mirrorsOn(s, conteRow(s, [12]), 1));
    final verbs = s.timelineVerbs;
    final from = verbs.currentTimelineId;
    s.cutClipboard.copy();
    verbs.addTimeline();
    final to = verbs.currentTimelineId;
    s.cutClipboard.pasteLinked();
    final cut = s.requireActiveCut.id;
    paint(s, ridingOf(s.requireActiveCut).id, celOf(s.requireActiveCut), 90);
    final was = shown(s, [cut]);
    expect(was, {cut: 90}, reason: '전제');
    verbs.openTimeline(from);

    verbs.deleteTimeline(from);

    expect(verbs.currentTimelineId, to);
    expect(shown(s, [cut]), was);
    s.undo();
    verbs.openTimeline(to);
    expect(shown(s, [cut]), was, reason: '되돌린 뒤에도');
  });

  // ↩️The row's whole list was written to the rows of the linked cuts: a cel
  // only one of theirs names, of a panel it shows no more, was named by none
  // — and its drawing in no file saved after.
  for (final (writes, write) in [
    (
      'given an inner layer',
      (EditorSessionManager s) {
        final riding = ridingOf(s.requireActiveCut);
        s.celLayers.add(riding.id, celOf(s.requireActiveCut));
      },
    ),
    (
      'named',
      (EditorSessionManager s) {
        expect(s.frameVerbs.renameSelectedFrame('a'), isNull);
      },
    ),
  ]) {
    test('a cel of the row riding the conte $writes leaves the linked cuts '
        'theirs', () {
      final (:s, first: _, :reds) = cuts();
      List<Frame> cels(CutId cut) => ridingOf(
        s.repository.requireProject().tracks.first.cuts.firstWhere(
          (each) => each.id == cut,
        ),
      ).frames;
      final [here, there] = [...reds.keys];
      // There, the panel drawn on is shown no more, another in its place.
      s.selectCut(there);
      final drawnOn = celOf(s.requireActiveCut);
      final conte = ridingOf(s.requireActiveCut).attachedToLayerId!;
      s.selectLayer(conte);
      s.selectFrameIndex(6);
      s.createDrawingAtCurrentFrame();
      s.selectFrameIndex(0);
      s.cells.deleteCellAtCurrentFrame();
      expect(celOf(s.requireActiveCut), isNot(drawnOn), reason: '전제');
      final theirs = cels(there);
      expect(theirs.map((cel) => cel.id), contains(drawnOn), reason: '전제');
      s.selectCut(here);
      s.selectLayer(ridingOf(s.requireActiveCut).id);
      s.selectFrameIndex(0);

      write(s);

      expect(cels(there), containsAll(theirs));
    });
  }
}
