import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/attached_mode.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';

/// 🗣️F-708 (유저 2026-12-14): 「레이어에서 기준행 도중에 이미지에서
/// 애니메이션으로 바꾸면 싱크행의 아이콘이 안따라감」.
///
/// An attach row wears its base's kind (F-650 — the icon the rail draws is
/// the row's kind), so the type button turns the rows riding the base with
/// it, in the one undo step.
void main() {
  EditorSessionManager session() {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    return s;
  }

  Layer row(EditorSessionManager s, LayerId id) =>
      s.layers.firstWhere((each) => each.id == id);

  /// A drawing row of one cel with an attach row of [mode] over it, the
  /// base stood on.
  ({LayerId base, LayerId rider}) aRowWithARider(
    EditorSessionManager s, {
    AttachedMode mode = AttachedMode.synced,
  }) {
    s.createDrawingAtCurrentFrame();
    final base = s.activeLayerId!;
    s.folders.addAttachedLayer(AttachedPlacement.above, mode: mode);
    final rider = s.layers.firstWhere(
      (each) => each.attachedToLayerId == base,
    );
    s.selectLayer(base);
    return (base: base, rider: rider.id);
  }

  void turn(EditorSessionManager s, LayerId id, LayerKind kind) {
    expect(
      s.layerSwitches.canChangeLayerKind(id, kind),
      isTrue,
      reason: 'premise: the type button offers it',
    );
    s.layerSwitches.changeLayerKind(id, kind);
    expect(row(s, id).kind, kind, reason: 'premise: the base turned');
  }

  test('🎯an image base turned into an animation turns its sync row with '
      'it', () {
    final s = session();
    final rows = aRowWithARider(s);
    turn(s, rows.base, LayerKind.image);
    expect(
      row(s, rows.rider).kind,
      LayerKind.image,
      reason: 'premise: the rider wears the image',
    );

    turn(s, rows.base, LayerKind.animation);

    expect(row(s, rows.rider).kind, LayerKind.animation);
  });

  for (final mode in AttachedMode.values) {
    test('🎯a ${mode.name} attach row turns with its base, each way', () {
      final s = session();
      final rows = aRowWithARider(s, mode: mode);

      for (final kind in [
        LayerKind.image,
        LayerKind.storyboard,
        LayerKind.animation,
        LayerKind.storyboard,
        LayerKind.image,
      ]) {
        turn(s, rows.base, kind);
        expect(row(s, rows.rider).kind, kind, reason: kind.name);
      }
    });
  }

  test('🎯one undo gives the base and its rider back their kind', () {
    final s = session();
    final rows = aRowWithARider(s);

    turn(s, rows.base, LayerKind.image);
    s.undo();

    expect(row(s, rows.base).kind, LayerKind.animation);
    expect(row(s, rows.rider).kind, LayerKind.animation);
  });

  test('🎯a base whose free rider holds two cels does not offer the image — '
      'its rider could not wear it', () {
    final s = session();
    final rows = aRowWithARider(s, mode: AttachedMode.free);
    s.selectLayer(rows.rider);
    for (final frame in [0, 3]) {
      s.selectFrameIndex(frame);
      s.createDrawingAtCurrentFrame();
    }
    expect(
      row(s, rows.rider).frames.length,
      greaterThan(1),
      reason: 'premise: the rider holds more than one cel',
    );

    expect(
      s.layerSwitches.canChangeLayerKind(rows.base, LayerKind.image),
      isFalse,
    );
    s.layerSwitches.changeLayerKind(rows.base, LayerKind.image);
    expect(row(s, rows.base).kind, LayerKind.animation);
    expect(row(s, rows.rider).kind, LayerKind.animation);
  });
}
