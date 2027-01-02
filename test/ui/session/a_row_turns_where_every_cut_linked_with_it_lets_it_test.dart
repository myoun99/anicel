import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/attached_mode.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/timeline_coverage.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_run_behavior.dart';
import 'package:anicel/src/models/track_transitions.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';

import '../../helpers/a_session_of_painted_rows.dart';
import '../../helpers/pill_row_clipboard.dart';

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

  // 🗣️유저 2027-01-02: 「콘티로 바꾼 순간 길어지도록. 그게 직관적이니까」.
  for (final past in ['one', 'every']) {
    for (final pressed in ['here', 'there']) {
      test('🚨a cut with $past block past its end is as long as to hold it '
          'once its row is made the conte from $pressed', () {
        final (:s, :one, :two, :row, :there) = linkedCuts(shown: 1);
        final end = cutOf(s, one).duration;
        final lane = cutOf(s, one).layers.byId(row)!.timeline;
        s.repository.replaceLayer(
          layer: cutOf(s, one).layers.byId(row)!.copyWith(
            timeline: {
              if (past == 'one') 0: lane[0]!,
              end + 2: lane[2]!.copyWith(length: 3),
            },
          ),
        );
        final was = blocks(s, one, row);
        expect(was, contains(end + 2), reason: '⛔premise');
        s.repository.updateCutLeadingGap(cutId: two, leadingGapFrames: 2);
        final cuts = [cutOf(s, one), cutOf(s, two)];
        final steps = s.historyManager.undoCount;

        s.layerSwitches.changeLayerKind(
          pressed == 'here' ? row : there,
          LayerKind.storyboard,
        );

        expect(cutOf(s, one).layers.byId(row)!.kind, LayerKind.storyboard);
        expect(
          (cutOf(s, one).duration, cutOf(s, two).duration),
          (end + 5, cuts.last.duration),
          reason: 'each to its own last block',
        );
        expect(
          cutOf(s, two).leadingGapFrames,
          0,
          reason: 'the cut after it gives way as to its end line',
        );
        expect(
          blocks(s, one, row),
          past == 'one' ? was : {0: was[end + 2]},
          reason: 'the first panel reaches back to where the cut starts',
        );
        expect(uncovered(s, one, row), isEmpty);
        expect(uncovered(s, two, there), isEmpty);
        expect(s.historyManager.undoCount, steps + 1);
        s.historyManager.undo();
        expect([cutOf(s, one), cutOf(s, two)], cuts);
      });
    }
  }

  // 🗣️유저 2027-01-02, of a block that only runs on past the end: 「블록이
  // 우선이긴해」.
  for (final over in [-1, 0, 1, 4]) {
    for (final pressed in ['here', 'there']) {
      test('🚨a cut whose last block ends $over from its end: no block is cut '
          'short, and the cut moves for none that ends in it — $pressed', () {
        final (:s, :one, :two, :row, :there) = linkedCuts(shown: 1);
        final end = cutOf(s, one).duration;
        final lane = cutOf(s, one).layers.byId(row)!.timeline;
        s.repository.replaceLayer(
          layer: cutOf(s, one).layers.byId(row)!.copyWith(
            timeline: {
              0: lane[0]!,
              end - 2: lane[2]!.copyWith(length: 2 + over),
            },
          ),
        );
        final cuts = [cutOf(s, one), cutOf(s, two)];

        s.layerSwitches.changeLayerKind(
          pressed == 'here' ? row : there,
          LayerKind.storyboard,
        );

        final turned = cutOf(s, one).layers.byId(row)!;
        expect(turned.kind, LayerKind.storyboard);
        expect(
          (cutOf(s, one).duration, cutOf(s, two).duration),
          (over < 0 ? end : end + over, cuts.last.duration),
        );
        expect(
          turned.timeline[end - 2]!.length,
          over < 0 ? 2 : 2 + over,
          reason: 'its own length, or to the end of the cut',
        );
        s.historyManager.undo();
        expect([cutOf(s, one), cutOf(s, two)], cuts);
      });
    }
  }

  test('🚨a cut ends where the furthest of the rows that turn does: one '
      'riding the row too', () {
    final (:s, :one, two: _, :row, there: _) = linkedCuts(shown: 1);
    final end = cutOf(s, one).duration;
    s.selectCut(one);
    s.selectLayer(row);
    s.folders.addAttachedLayer(
      AttachedPlacement.above,
      mode: AttachedMode.free,
    );
    final rider = cutOf(
      s,
      one,
    ).layers.singleWhere((each) => each.attachedToLayerId == row).id;
    s.selectLayer(rider);
    s.selectFrameIndex(0);
    s.createDrawingAtCurrentFrame();
    final cel = cutOf(s, one).layers.byId(rider)!.timeline[0]!.frameId!;
    s.repository.replaceLayer(
      layer: cutOf(s, one).layers.byId(rider)!.copyWith(
        timeline: {end + 1: TimelineExposure.drawing(cel, length: 2)},
      ),
    );

    s.layerSwitches.changeLayerKind(row, LayerKind.storyboard);

    expect(cutOf(s, one).duration, end + 3);
    expect(uncovered(s, one, row), isEmpty);
    expect(uncovered(s, one, rider), isEmpty);
  });

  test('🚨a run repeated through the のりしろ is no block past the end', () {
    final (:s, :one, two: _, :row, there: _) = linkedCuts(shown: 1);
    final end = cutOf(s, one).duration;
    final lane = cutOf(s, one).layers.byId(row)!.timeline;
    s.transitions.updateTransitionInstructions({
      end - 2: const InstructionEvent(instructionId: 'ol', length: 4),
    });
    s.repository.replaceLayer(
      layer: cutOf(s, one).layers.byId(row)!.copyWith(
        timeline: {
          0: lane[0]!.copyWith(
            length: 1,
            endEdge: const TimelineRunEdgeMark(
              mode: TimelineRunEdgeMode.repeat,
            ),
          ),
        },
      ),
    );
    final shown = drawingBlocks(cutOf(s, one).layers.byId(row)!.timeline).last;
    expect(
      (shown.entry.ghost, shown.startIndex >= end),
      (true, true),
      reason: '⛔premise',
    );

    s.layerSwitches.changeLayerKind(row, LayerKind.storyboard);

    expect(cutOf(s, one).layers.byId(row)!.kind, LayerKind.storyboard);
    expect(cutOf(s, one).duration, end);
  });

  // 상담 2027-01-01: the conte starts after the のりしろ an O.L arriving asks
  // for, and its first and last panels hold over it — which the store gives
  // no row with a block past its end.
  for (final past in ['one', 'every']) {
    for (final beyond in [-1, 1, 4]) {
      test('🚨with an O.L between them, $past block $beyond past the end of '
          'each: the cuts end with it, the O.L between them as it was, and '
          'every frame they draw shows a cel', () {
        final (:s, :one, :two, :row, :there) = linkedCuts(shown: 1);
        final bank = cutOf(s, one).layers.byId(row)!.timeline;
        s.transitions.updateTransitionInstructions({
          cutOf(s, one).duration - 2: const InstructionEvent(
            instructionId: 'ol',
            length: 4,
          ),
        });
        final ends = <CutId, int>{};
        for (final (id, its) in [(one, row), (two, there)]) {
          final handles = cutTransitionHandlesIn(
            s.repository.requireProject(),
            id,
          );
          expect(
            (handles.head, handles.tail),
            id == one ? (0, 2) : (2, 0),
            reason: '⛔premise',
          );
          ends[id] = handles.head + cutOf(s, id).duration;
          s.repository.replaceLayer(
            layer: cutOf(s, id).layers.byId(its)!.copyWith(
              timeline: {
                if (past == 'one') handles.head: bank[0]!,
                ends[id]! + beyond: bank[2]!.copyWith(length: 3),
              },
            ),
          );
        }
        final cuts = [cutOf(s, one), cutOf(s, two)];

        s.layerSwitches.changeLayerKind(row, LayerKind.storyboard);

        for (final (id, its) in [(one, row), (two, there)]) {
          final lane = cutOf(s, id).layers.byId(its)!.timeline;
          final handles = cutTransitionHandlesIn(
            s.repository.requireProject(),
            id,
          );
          expect((handles.head, handles.tail), id == one ? (0, 2) : (2, 0));
          final end = handles.head + cutOf(s, id).duration;
          expect(end, ends[id]! + beyond + 3, reason: '$id');
          final last = drawingBlocks(
            lane,
          ).lastWhere((block) => !block.entry.ghost);
          expect(last.entry.frameId, bank[2]!.frameId);
          expect(last.endIndexExclusive, end, reason: 'the cut ends with it');
          expect(
            [
              for (var at = 0; at < end + handles.tail; at += 1)
                if (exposedFrameIdAt(lane, at) == null) at,
            ],
            isEmpty,
            reason: '$id',
          );
        }
        s.historyManager.undo();
        expect([cutOf(s, one), cutOf(s, two)], cuts);
      });
    }
  }

  for (final pressed in ['here', 'there']) {
    for (final rider in [false, true]) {
      test('🚨a block in the のりしろ alone has a frame of the conte, in front '
          'of what follows${rider ? ', on a row riding it too' : ''}: '
          '$pressed', () {
        final (:s, :one, :two, :row, :there) = linkedCuts(shown: 1);
        final bank = cutOf(s, one).layers.byId(row)!.timeline;
        s.transitions.updateTransitionInstructions({
          cutOf(s, one).duration - 2: const InstructionEvent(
            instructionId: 'ol',
            length: 4,
          ),
        });
        expect(
          cutTransitionHandlesIn(s.repository.requireProject(), two).head,
          2,
          reason: '⛔premise',
        );
        if (rider) {
          s.selectCut(two);
          s.selectLayer(there);
          s.folders.addAttachedLayer(
            AttachedPlacement.above,
            mode: AttachedMode.free,
          );
        }
        final its = rider
            ? cutOf(s, two).layers
                  .singleWhere((each) => each.attachedToLayerId == there)
                  .id
            : there;
        final cels = <FrameId>[];
        if (rider) {
          s.selectLayer(its);
          for (final frame in [0, 2, 4]) {
            s.selectFrameIndex(frame);
            s.createDrawingAtCurrentFrame();
          }
          for (final block
              in cutOf(s, two).layers.byId(its)!.timeline.values) {
            if (!block.ghost) cels.add(block.frameId!);
          }
        } else {
          cels.addAll([for (final block in bank.values) ?block.frameId]);
        }
        expect(cels.toSet(), hasLength(3), reason: '⛔premise');
        TimelineExposure of(int n, int length) =>
            TimelineExposure.drawing(cels[n], length: length);
        s.repository.replaceLayer(
          layer: cutOf(s, two).layers.byId(its)!.copyWith(
            timeline: {0: of(0, 1), 1: of(1, 1), 2: of(2, 3)},
          ),
        );
        final layers = [for (final id in [one, two]) cutOf(s, id).layers];
        FrameId? shown(int at) =>
            exposedFrameIdAt(cutOf(s, two).layers.byId(its)!.timeline, at);
        expect([for (var at = 0; at < 3; at += 1) shown(at)], cels);

        s.selectCut(pressed == 'here' ? one : two);
        s.layerSwitches.changeLayerKind(
          pressed == 'here' ? row : there,
          LayerKind.storyboard,
        );

        expect(
          cutOf(s, two).layers.byId(its)!.kind,
          LayerKind.storyboard,
          reason: '⛔live',
        );
        final end = 2 + cutOf(s, two).duration;
        expect(
          [for (var at = 0; at < end; at += 1) shown(at)],
          [
            cels[0], cels[0], cels[0], //
            cels[1],
            for (var at = 4; at < end; at += 1) cels[2],
          ],
          reason: 'the O.L shows the picture it showed first',
        );
        s.historyManager.undo();
        expect([for (final id in [one, two]) cutOf(s, id).layers], layers);
      });
    }
  }

  for (final blocks in [2, 3]) {
    test('🚨a cut of two frames with $blocks blocks, the one in the のりしろ: '
        'the conte is offered where each has a frame', () {
      final (:s, :one, :two, :row, :there) = linkedCuts(shown: 1);
      final bank = cutOf(s, one).layers.byId(row)!.timeline;
      s.repository.updateCutDuration(cutId: two, duration: 2);
      s.transitions.updateTransitionInstructions({
        cutOf(s, one).duration - 1: const InstructionEvent(
          instructionId: 'ol',
          length: 2,
        ),
      });
      expect(
        (
          cutOf(s, two).duration,
          cutTransitionHandlesIn(s.repository.requireProject(), two).head,
        ),
        (2, 1),
        reason: '⛔premise',
      );
      s.repository.replaceLayer(
        layer: cutOf(s, two).layers.byId(there)!.copyWith(
          timeline: {
            for (final (at, start) in [0, 2, 4].take(blocks).indexed)
              at: TimelineExposure.drawing(bank[start]!.frameId!, length: 1),
          },
        ),
      );
      for (final pressed in [row, there]) {
        expect(
          s.layerSwitches.canChangeLayerKind(pressed, LayerKind.storyboard),
          blocks == 2,
        );
      }
    });
  }

  test('🚨three cuts linked, each of a length of its own, are covered each '
      'to its end', () {
    final (:s, :one, :two, :row, :there) = linkedCuts(shown: 0);
    s.cutVerbs.createLinkedCutFromActiveCut();
    final three = s.requireActiveCut.id;
    final third = s.repository.requireProject().linkRegistry.counterpartIn(
      cutId: one,
      layerId: row,
      targetCutId: three,
    )!;
    final duration = cutOf(s, one).duration;
    s.repository
      ..updateCutDuration(cutId: two, duration: duration + 5)
      ..updateCutDuration(cutId: three, duration: duration + 9);
    final cuts = [(one, row), (two, there), (three, third)];
    final was = blocks(s, one, row);
    final layers = [for (final (id, _) in cuts) cutOf(s, id).layers];

    s.layerSwitches.changeLayerKind(third, LayerKind.storyboard);

    expect(blocks(s, one, row), was);
    for (final (id, its) in cuts) {
      expect(cutOf(s, id).layers.byId(its)!.kind, LayerKind.storyboard);
      expect(uncovered(s, id, its), isEmpty, reason: '$id');
    }
    s.historyManager.undo();
    expect([for (final (id, _) in cuts) cutOf(s, id).layers], layers);
  });

  test('🚨a synced attach row turns with it in both cuts', () {
    final (:s, :one, :two, :row, :there) = linkedCuts(shown: 0);
    s.selectCut(one);
    s.selectLayer(row);
    s.folders.addAttachedLayer(AttachedPlacement.above);
    Iterable<Layer> riders(CutId id) =>
        cutOf(s, id).layers.where((each) => each.attachedToLayerId != null);
    for (final id in [one, two]) {
      expect(riders(id), hasLength(1), reason: '⛔premise');
    }
    final was = blocks(s, one, row);
    final layers = [for (final id in [one, two]) cutOf(s, id).layers];

    s.selectCut(two);
    s.layerSwitches.changeLayerKind(there, LayerKind.storyboard);

    expect(blocks(s, one, row), was);
    for (final id in [one, two]) {
      expect(riders(id).single.kind, LayerKind.storyboard);
    }
    s.historyManager.undo();
    expect([for (final id in [one, two]) cutOf(s, id).layers], layers);
  });

  group('two rows of one cut linked with each other', () {
    ({EditorSessionManager s, LayerId row, LayerId twin}) twins({
      List<int> more = const [2, 4],
    }) {
      late LayerId row;
      final s = sessionOf((s) => row = drawingRow(s, more));
      s.selectLayer(row);
      linkDuplicateActiveRow(s);
      final twin = s.repository
          .requireProject()
          .linkRegistry
          .groupOf(cutId: s.requireActiveCut.id, layerId: row)!
          .members
          .singleWhere((member) => member.layerId != row)
          .layerId;
      expect(
        s.requireActiveCut.layers.byId(twin),
        isNotNull,
        reason: '⛔premise',
      );
      return (s: s, row: row, twin: twin);
    }

    test('🚨are no conte, for a cut holds one', () {
      final (:s, :row, :twin) = twins();
      final was = s.requireActiveCut.layers;
      for (final id in [row, twin]) {
        expect(
          s.layerSwitches.canChangeLayerKind(id, LayerKind.storyboard),
          isFalse,
        );
        s.layerSwitches.changeLayerKind(id, LayerKind.storyboard);
      }
      expect(s.requireActiveCut.layers, was);
    });

    test('🚨and a write that asks it all the same leaves neither turned', () {
      final (:s, :row, twin: _) = twins();
      final was = s.requireActiveCut.layers;
      final steps = s.historyManager.undoCount;
      expect(
        () => s.cutCommandCoordinator.updateLayerKind(
          cutId: s.requireActiveCut.id,
          layerId: row,
          kind: LayerKind.storyboard,
        ),
        throwsStateError,
      );
      expect(s.requireActiveCut.layers, was);
      expect(s.historyManager.undoCount, steps);
    });

    for (final (cels, more, image) in const [
      ('one cel', <int>[], true),
      ('three cels', [2, 4], false),
    ]) {
      test('🚨of $cels turn together, by either, into what both can be — with '
          'every picture where it was, and back in one undo', () {
        final (:s, :row, :twin) = twins(more: more);
        final cut = s.requireActiveCut.id;
        List<LayerKind> kinds() => [
          for (final id in [row, twin]) cutOf(s, cut).layers.byId(id)!.kind,
        ];
        List<Map<int, int>> shown() => [
          for (final id in [row, twin]) blocks(s, cut, id),
        ];
        final offered = [
          for (final kind in LayerKind.values)
            if (kind != kinds().first &&
                s.layerSwitches.canChangeLayerKind(row, kind))
              kind,
        ];
        expect(offered.contains(LayerKind.image), image);
        expect(
          [
            for (final kind in offered)
              s.layerSwitches.canChangeLayerKind(twin, kind),
          ],
          everyElement(isTrue),
        );
        final was = cutOf(s, cut).layers;
        final pictures = shown();
        expect(pictures, everyElement(hasLength(more.length + 1)));
        for (final kind in offered) {
          for (final pressed in [row, twin]) {
            final steps = s.historyManager.undoCount;
            s.layerSwitches.changeLayerKind(pressed, kind);
            expect(kinds(), [kind, kind]);
            expect(shown(), pictures, reason: '${kind.name}, by $pressed');
            expect(s.historyManager.undoCount, steps + 1);
            s.historyManager.undo();
            expect(cutOf(s, cut).layers, was);
            expect(shown(), pictures, reason: '${kind.name}, undone');
          }
        }
      });
    }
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
