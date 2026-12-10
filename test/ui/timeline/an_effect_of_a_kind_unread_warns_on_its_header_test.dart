import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/ui/timeline/effect_lane_policy.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🗣️유저 12-10 (card files-open-across-versions-from-the-public-release
/// -Q3): 「못 불러온 항목만 빨간색/경고 아이콘 — fx 경고 UI 와 법 통일」. The
/// header of an effect of a kind this build has no word for greys as a
/// plugin's this device has not does, and its ⚠ slot is lit at every frame,
/// as a failed plugin's is where it failed — the one header code for both.
void main() {
  final glow = LayerEffect.fromJson({
    'id': {'value': 'fx-glow'},
    'kind': 'glow2',
  });
  final blur = LayerEffect.defaults(
    id: const EffectId('fx-blur'),
    kind: EffectKind.blur,
  );

  test('🎯its header greys and warns at every frame, named by the file\'s '
      'word — an app kind\'s beside it does neither', () {
    final headers = effectPropertyLanes(
      [glow, blur],
      isExpanded: (_) => true,
    ).where((row) => row.isGroupHeader).toList();

    expect([for (final header in headers) header.notOnDevice], [true, false]);
    expect(headers.first.label, 'glow2');
    final failures = headers.first.failures!;
    expect([for (final at in [0, 7, 400]) failures.failedAt(at)], [
      true,
      true,
      true,
    ]);
    expect(headers.last.failures, isNull, reason: 'no ⚠ slot of its own');
  });

  test('it lays no lane under its header: it declares no parameter', () {
    expect(effectPropertyLanes([glow], isExpanded: (_) => true), hasLength(1));
  });
}
