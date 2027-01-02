import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/attached_mode.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/ui/timeline/layer_drop_policy.dart';
import '../../helpers/attached_run.dart';

/// However many rows are chosen, whichever of them the hand holds and
/// wherever it lets go, each attach group stands in one run after it (card
/// a-drag-of-several-rows-cuts-an-attach-group-in-two): every choice of one
/// to three rows, each of them held, on every gap with the pointer in every
/// row, and on every row.
void main() {
  Layer row(
    String id, {
    String? on,
    bool under = false,
    LayerKind kind = LayerKind.animation,
    String? inFolder,
  }) => Layer(
    id: LayerId(id),
    name: id,
    kind: kind,
    frames: const [],
    folderId: inFolder == null ? null : LayerId(inFolder),
    attachedToLayerId: on == null ? null : LayerId(on),
    attachedPlacement: under ? AttachedPlacement.below : AttachedPlacement.above,
    attachedMode: AttachedMode.free,
  );
  const conte = LayerKind.storyboard;

  /// [stack] as [plan] leaves it.
  List<Layer> after(List<Layer> stack, LayerDropPlan plan) {
    final byId = {for (final layer in stack) layer.id: layer};
    for (final MapEntry(key: id, value: folder) in plan.folderIds.entries) {
      byId[id] = byId[id]!.copyWith(folderId: folder);
    }
    for (final mount in plan.attach.mounts) {
      byId[mount.layerId] = byId[mount.layerId]!.copyWith(
        attachedToLayerId: mount.baseId,
        attachedPlacement: mount.placement,
      );
    }
    for (final change in plan.attach.sideChanges) {
      byId[change.layerId] = byId[change.layerId]!.copyWith(
        attachedPlacement: change.placement,
      );
    }
    for (final id in plan.attach.detachIds) {
      byId[id] = byId[id]!.copyWith(attachedToLayerId: null);
    }
    return [for (final id in plan.order) byId[id]!];
  }

  Iterable<Set<LayerId>> choices(List<Layer> stack) sync* {
    for (var a = 0; a < stack.length; a += 1) {
      yield {stack[a].id};
      for (var b = a + 1; b < stack.length; b += 1) {
        yield {stack[a].id, stack[b].id};
        for (var c = b + 1; c < stack.length; c += 1) {
          yield {stack[a].id, stack[b].id, stack[c].id};
        }
      }
    }
  }

  String told(Layer layer) => [
    layer.id.value,
    if (layer.attachedToLayerId case final base?) '→${base.value}',
  ].join();

  for (final (named, stack) in [
    (
      'a conte and a row, each ridden',
      [
        row('A'),
        row('C'),
        row('K', kind: conte),
        row('K1', kind: conte, on: 'K'),
        row('B'),
        row('B1', on: 'B'),
        row('B2', on: 'B'),
      ],
    ),
    (
      'two groups side by side, ridden on both sides',
      [
        row('a', on: 'A', under: true),
        row('A'),
        row('A1', on: 'A'),
        row('b', on: 'B', under: true),
        row('B'),
        row('B1', on: 'B'),
        row('C'),
      ],
    ),
    (
      'a folder of a group beside another group',
      [
        row('A'),
        row('A1', on: 'A'),
        row('B', inFolder: 'F'),
        row('B1', on: 'B', inFolder: 'F'),
        row('C', inFolder: 'F'),
        row('F', kind: LayerKind.folder),
        row('D'),
      ],
    ),
  ]) {
    test('🎯$named', () {
      expect(rowsStandWhole(stack), isTrue, reason: '⛔fixture');
      final cut = <String>[];
      var landed = 0;
      void ask(String said, LayerDropPlan? plan) {
        if (plan == null) {
          return;
        }
        landed += 1;
        final rows = after(stack, plan);
        if (!rowsStandWhole(rows)) {
          cut.add('$said ⇒ ${rows.map(told).join(' ')}');
        }
      }

      for (final chosen in choices(stack)) {
        for (final held in chosen) {
          final who =
              '${[for (final id in chosen) id.value].join('+')} by '
              '${held.value}';
          for (var gap = 0; gap <= stack.length; gap += 1) {
            for (final pointer in <RowPointer?>[
              null,
              const PointerPastTheRows(),
              if (gap > 0) PointerInRow(stack[gap - 1].id),
              if (gap < stack.length) PointerInRow(stack[gap].id),
            ]) {
              ask(
                '$who at $gap, ${switch (pointer) {
                  PointerInRow(:final layerId) => 'in ${layerId.value}',
                  PointerPastTheRows() => 'past',
                  null => 'no pointer',
                }}',
                resolveLayerDrop(
                  stack: stack,
                  movingId: held,
                  insertAt: gap,
                  alsoMoving: chosen,
                  pointer: pointer,
                ),
              );
            }
          }
          for (final target in stack) {
            ask(
              '$who on ${target.id.value}',
              resolveLayerDropOnRow(
                stack: stack,
                movingId: held,
                targetId: target.id,
                alsoMoving: chosen,
              ),
            );
          }
        }
      }
      expect(landed, greaterThan(200), reason: 'LIVENESS');
      expect(
        cut,
        isEmpty,
        reason: '${cut.length} of $landed:\n${cut.take(40).join('\n')}',
      );
    });
  }
}
