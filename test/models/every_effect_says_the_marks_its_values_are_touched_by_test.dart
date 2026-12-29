import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/effect_handle.dart';
import 'package:anicel/src/models/effect_handles.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/services/effect_handle_places.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🗣️the-fx-system-grows-with-its-users-Q1 (유저 2026-12-29): 「캔버스에서
/// 최대한 조작하게하고싶어서」 — what each kind says of its marks is of
/// values it has, and a mark carried by nothing changes none of them.
void main() {
  const paper = CanvasSize(width: 1920, height: 1080);

  Map<String, EffectParameterSpec> specsOf(EffectKind kind) => {
    for (final spec in kind.parameters) spec.id: spec,
  };

  /// Every handle, by what it is of.
  final every = {
    for (final kind in EffectKind.values)
      for (final handle in effectHandlesOf(kind))
        '${kind.name} ${handle.mark.name} ${handle.carries.join(' + ')}': (
          kind: kind,
          handle: handle,
        ),
  };

  for (final MapEntry(key: name, value: (:kind, :handle)) in every.entries) {
    test('$name is of values its kind has', () {
      final specs = specsOf(kind);
      if (handle.value case final id?) {
        expect(handle.mark.carries(specs[id]!.unit), isTrue, reason: id);
      }
      for (final id in [?handle.turn, ?handle.follows]) {
        expect(specs[id]?.unit, EffectParameterUnit.degrees, reason: id);
      }
      for (final id in [?handle.about, ?handle.between, ...handle.past]) {
        expect(specs, contains(id));
      }
      if (handle.when case (:final id, :final words)?) {
        final read = specs[id]!;
        expect(read.holds, isTrue, reason: id);
        for (final word in words) {
          expect(read.clamp(word.toDouble()), word, reason: id);
        }
      }
    });
  }

  test('no two of one kind carry the same value', () {
    for (final kind in EffectKind.values) {
      final carried = [
        for (final handle in effectHandlesOf(kind)) ...handle.carries,
      ];
      expect(carried.toSet(), hasLength(carried.length), reason: kind.name);
    }
  });

  /// [kind] as it is added, but for what is on every number: a third of its
  /// range, so no length is nothing.
  EffectHandlePlaces placesOf(EffectKind kind, Map<String, double> says) =>
      EffectHandlePlaces(
        effectHandlesOf(kind),
        paper: paper,
        number: (id) => says[id]!,
        point: (id) => switch (specsOf(kind)[id]) {
          EffectParameterSpec(
            unit: EffectParameterUnit.point,
            :final restsAt,
          ) =>
            CanvasPoint(
              x: paper.width * restsAt.x,
              y: paper.height * restsAt.y,
            ),
          _ => null,
        },
      );

  Map<String, double> thirdsOf(EffectKind kind) => {
    for (final spec in kind.parameters)
      if (spec.isANumber)
        spec.id: spec.holds
            ? spec.defaultValue
            : spec.minimum + (spec.maximum - spec.minimum) / 3,
  };

  test('🚨a mark let go where it stands leaves its values as they are', () {
    var asked = 0;
    for (final kind in EffectKind.values) {
      final says = thirdsOf(kind);
      final places = placesOf(kind, says);
      for (final (:handle, :at, from: _, past: _) in places.shown()) {
        if (!handle.mark.reaches) {
          continue;
        }
        asked += 1;
        final carried = places.carried(handle, at!);
        expect(carried.keys, handle.carries, reason: kind.name);
        for (final MapEntry(key: id, :value) in carried.entries) {
          expect(
            value,
            handle.mark == EffectMark.corner
                ? says[id]!.roundToDouble()
                : closeTo(says[id]!, 1e-6 * (1 + says[id]!.abs())),
            reason: '${kind.name} $id',
          );
        }
      }
    }
    expect(asked, greaterThan(80));
  });
}
