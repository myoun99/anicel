import 'package:anicel/src/models/fx_basis.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🗣️유저 12-10 (card files-open-across-versions-from-the-public-release
/// -Q3): 「신 파일이어도 열 수는 있고 못 불러온 항목만 빨간색/경고 아이콘 —
/// fx 경고 UI 와 법 통일」. An effect of a kind this build has no word for
/// — one a newer Anicel has — stays where it stood, draws nothing, and goes
/// back into a file as the file wrote it. ↩️The whole file was refused.
void main() {
  Map<String, dynamic> glow() => {
    'id': {'value': 'fx-glow'},
    'kind': 'glow2',
    'parameters': {
      'radius': {'value': 12},
    },
    'future': [1, 'two'],
  };

  test('🎯it reads as the unread kind, named by the word the file gave', () {
    final effect = LayerEffect.fromJson(glow());

    expect(effect.kind, EffectKind.unread);
    expect(effect.label, 'glow2');
    expect(effect.id, const EffectId('fx-glow'));
    expect(effect.enabled, isTrue);
    expect(
      LayerEffect.fromJson({...glow(), 'enabled': false}).enabled,
      isFalse,
      reason: 'what every effect holds, it reads as any kind\'s',
    );
  });

  test('a word no kind is — the empty one among them — is one it has no '
      'word for, never the unread kind\'s own', () {
    final effect = LayerEffect.fromJson({...glow(), 'kind': ''});

    expect(effect.kind, EffectKind.unread);
    expect(effect.toJson(), {...glow(), 'kind': ''});
  });

  test('🎯it goes back into a file as the file wrote it', () {
    expect(LayerEffect.fromJson(glow()).toJson(), glow());
  });

  test('what it may be told here — its id, whether it is on, its basis — '
      'it writes as told, over what the file said', () {
    final told = LayerEffect.fromJson({
      ...glow(),
      'enabled': false,
    }).copyWith(
      id: const EffectId('fx-pasted'),
      enabled: true,
      basis: FxBasis.block,
    );

    expect(told.toJson(), {
      ...glow(),
      'id': {'value': 'fx-pasted'},
      'basis': FxBasis.block.toJson(),
    });
    expect(LayerEffect.fromJson(told.toJson()), told);
  });

  test('🎯it draws nothing: every sample of it is a no-op the resolver '
      'drops', () {
    final effect = LayerEffect.fromJson(glow());

    expect(
      resolveLayerEffectsAt(
        effects: [effect],
        frameIndex: 0,
        blocks: null,
        worn: null,
      ),
      isEmpty,
    );
  });

  test('a row keeps it where it stood among its others', () {
    final blur = LayerEffect.defaults(
      id: const EffectId('fx-blur'),
      kind: EffectKind.blur,
    );
    final row = Layer.fromJson({
      ...Layer(id: const LayerId('l'), name: 'L', frames: const []).toJson(),
      'effects': [glow(), blur.toJson()],
    });

    expect([for (final effect in row.effects) effect.kind], [
      EffectKind.unread,
      EffectKind.blur,
    ]);
    expect(row.toJson()['effects'], [glow(), blur.toJson()]);
  });

  test('two that the file wrote alike are one, and two it wrote apart are '
      'two — what the composite\'s caches compare', () {
    expect(LayerEffect.fromJson(glow()), LayerEffect.fromJson(glow()));
    expect(
      LayerEffect.fromJson({...glow(), 'future': 3}),
      isNot(LayerEffect.fromJson(glow())),
    );
  });
}
