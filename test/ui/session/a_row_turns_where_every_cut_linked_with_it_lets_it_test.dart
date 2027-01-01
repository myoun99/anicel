import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';

import '../../helpers/a_session_of_painted_rows.dart';

/// A row's type button (F-613) turns it in every cut linked with its own:
/// so it offers what each of them can take, and what it lays in the one cut
/// takes nothing from the others (상담 2027-01-01). ↩️It asked the row
/// pressed alone: an empty row of a linked cut made the conte put its blank
/// panel in the place of every cel the other cut shows, and one made an
/// image left the other cut's cels one block.
void main() {
  Cut cutOf(EditorSessionManager s, CutId id) =>
      s.activeTrack.cuts.firstWhere((cut) => cut.id == id);

  /// The red of each block of [row] in cut [id], by where it starts.
  Map<int, int> blocks(EditorSessionManager s, CutId id, LayerId row) => {
    for (final MapEntry(key: start, value: block)
        in cutOf(s, id).layers.byId(row)!.timeline.entries)
      if (block.frameId case final cel? when !block.ghost)
        start: redOf(
          s,
          s.brushFrameKeyForCut(cutOf(s, id), row, PictureId.first(cel)),
        ),
  };

  /// The frames of cut [id] no block of [row] covers.
  Set<int> uncovered(EditorSessionManager s, CutId id, LayerId row) => {
    for (var frame = 0; frame < cutOf(s, id).duration; frame += 1) frame,
  }.difference({
    for (final MapEntry(key: start, value: block)
        in cutOf(s, id).layers.byId(row)!.timeline.entries)
      for (var at = 0; at < (block.length ?? 1); at += 1) start + at,
  });

  /// A cut of a row with cels on 0, 2 and 4, and one linked with it whose
  /// row shows [shown] of them.
  ({EditorSessionManager s, CutId one, CutId two, LayerId row, LayerId there})
  linkedCuts({required int shown}) {
    late CutId one;
    late LayerId row;
    late LayerId there;
    final s = sessionOf((s) {
      row = drawingRow(s, [2, 4]);
      one = s.requireActiveCut.id;
      s.cutVerbs.createLinkedCutFromActiveCut();
      there = s.repository.requireProject().linkRegistry.counterpartIn(
        cutId: one,
        layerId: row,
        targetCutId: s.requireActiveCut.id,
      )!;
      final bank = cutOf(s, one).layers.byId(row)!.timeline;
      s.repository.replaceLayer(
        layer: s.requireActiveCut.layers.byId(there)!.copyWith(
          timeline: {
            for (final start in [0, 2, 4].take(shown)) start: bank[start]!,
          },
        ),
      );
    });
    final two = s.requireActiveCut.id;
    expect(blocks(s, one, row), hasLength(3), reason: '⛔premise');
    expect(blocks(s, two, there), hasLength(shown), reason: '⛔premise');
    return (s: s, one: one, two: two, row: row, there: there);
  }

  for (final shown in [0, 1, 3]) {
    for (final kind in [LayerKind.storyboard, LayerKind.image]) {
      test('🚨a linked row showing $shown cels turned into ${kind.name}: the '
          'other cut has its pictures where they were', () {
        final (:s, :one, :two, :row, :there) = linkedCuts(shown: shown);
        final was = blocks(s, one, row);
        final layers = [for (final id in [one, two]) cutOf(s, id).layers];

        final can = s.layerSwitches.canChangeLayerKind(there, kind);
        s.layerSwitches.changeLayerKind(there, kind);

        expect(blocks(s, one, row), was);
        expect(can, kind != LayerKind.image, reason: 'three are no image');
        if (can) {
          expect(uncovered(s, one, row), isEmpty);
          expect(uncovered(s, two, there), isEmpty);
        }
        for (final (id, its) in [(one, row), (two, there)]) {
          final turned = cutOf(s, id).layers.byId(its)!;
          expect(turned.kind, can ? kind : LayerKind.animation);
          expect(
            {for (final cel in turned.frames) cel.id},
            containsAll([
              for (final cel in layers.first.byId(row)!.frames) cel.id,
            ]),
          );
        }
        if (can) {
          expect(blocks(s, two, there), isNotEmpty, reason: 'it is covered');
          s.historyManager.undo();
        }
        expect([for (final id in [one, two]) cutOf(s, id).layers], layers);
      });
    }
  }

  test('🚨the row that has the cels turned into the conte covers the cut '
      'whose row shows none', () {
    final (:s, :one, :two, :row, :there) = linkedCuts(shown: 0);
    final was = blocks(s, one, row);
    final layers = [for (final id in [one, two]) cutOf(s, id).layers];
    final steps = s.historyManager.undoCount;

    s.layerSwitches.changeLayerKind(row, LayerKind.storyboard);

    expect(blocks(s, one, row), was);
    expect(uncovered(s, one, row), isEmpty);
    expect(uncovered(s, two, there), isEmpty);
    expect(s.historyManager.undoCount, steps + 1);
    s.historyManager.undo();
    expect([for (final id in [one, two]) cutOf(s, id).layers], layers);
  });

  test('🚨it is no conte where a cut linked with it has one', () {
    final (:s, :one, :two, :row, :there) = linkedCuts(shown: 3);
    // A conte row made in one is made in both: this one comes alone, as a
    // row linked into a cut that has a conte finds it there.
    s.repository.addLayer(
      cutId: one,
      layer: Layer(
        id: const LayerId('conte'),
        name: 'Conte',
        kind: LayerKind.storyboard,
        frames: const [],
        timeline: const {},
      ),
    );
    final was = cutOf(s, one).layers;

    expect(
      s.layerSwitches.canChangeLayerKind(there, LayerKind.storyboard),
      isFalse,
    );
    s.layerSwitches.changeLayerKind(there, LayerKind.storyboard);
    expect(cutOf(s, one).layers, was);
    expect(cutOf(s, two).layers.byId(there)!.kind, LayerKind.animation);
  });

  test('a row that shows one cel in each cut is an image in both', () {
    final (:s, :one, :two, :row, :there) = linkedCuts(shown: 1);
    s.repository.replaceLayer(
      layer: cutOf(s, one).layers.byId(row)!.copyWith(
        timeline: {0: cutOf(s, one).layers.byId(row)!.timeline[0]!},
      ),
    );
    s.layerSwitches.changeLayerKind(there, LayerKind.image);
    expect(
      [
        cutOf(s, one).layers.byId(row)!.kind,
        cutOf(s, two).layers.byId(there)!.kind,
      ],
      [LayerKind.image, LayerKind.image],
    );
  });
}
