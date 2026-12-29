import 'package:anicel/src/models/export_spec.dart' show ExportLayerFx;
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/rows_of_numbers.dart' show effectsCopied;
import 'package:anicel/src/services/layer_as_output.dart' show chainAsOutput;
import 'package:anicel/src/ui/timeline/effect_lane_editing.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🗣️the-fx-system-grows-with-its-users-Q3 (유저 2026-12-29): an effect has
/// a name of its own and stands with others under one — in a folder of its
/// chain, as rows stand in a folder of their stack.
void main() {
  // How far each blurs, to tell it by once it is drawn.
  const blurs = {'a': 1.0, 'deep': 2.0, 'b': 3.0};
  LayerEffect effect(
    String id, {
    EffectKind kind = EffectKind.blur,
    String? inside,
    bool on = true,
    String? name,
  }) => LayerEffect(
    id: EffectId(id),
    kind: kind,
    name: name,
    folderId: inside == null ? null : EffectId(inside),
    enabled: on,
    parameters: {
      if (kind == EffectKind.blur)
        'blurriness': EffectParameter(value: blurs[id] ?? 5),
    },
  );
  LayerEffect folder(String id, {String? inside, bool on = true}) =>
      effect(id, kind: EffectKind.folder, inside: inside, on: on);

  List<String> idsOf(Iterable<LayerEffect> effects) => [
    for (final effect in effects) effect.id.value,
  ];
  List<String> drawnOf(List<LayerEffect> effects) => [
    for (final drawn in resolveLayerEffectsAt(
      effects: effects,
      frameIndex: 0,
      blocks: null,
      worn: null,
    ))
      for (final MapEntry(key: id, value: far) in blurs.entries)
        if (drawn.parameter('blurriness') == far) id,
  ];

  group('a chain is kept', () {
    test('🎯a folder\'s right under it, in the order they came; masks before '
        'all, in none', () {
      final kept = Layer(
        id: const LayerId('row'),
        name: 'A',
        frames: const [],
        effects: [
          effect('a', inside: 'f'),
          effect('out'),
          folder('f'),
          effect('deep', inside: 'g'),
          effect('mask', kind: EffectKind.mask, inside: 'f'),
          folder('g', inside: 'f'),
          effect('b', inside: 'f'),
        ],
      ).effects;
      expect(idsOf(kept), ['mask', 'out', 'f', 'a', 'g', 'deep', 'b']);
      expect(kept.first.folderId, isNull);
      expect(effectsInTheirOrder(kept), same(kept), reason: 'it stands so');
    });

    test('⛔in no folder that is not there, is no folder, or leads back to '
        'itself — and none is lost', () {
      final kept = effectsInTheirOrder([
        effect('gone', inside: 'nowhere'),
        effect('a'),
        effect('on-an-effect', inside: 'a'),
        folder('f', inside: 'g'),
        folder('g', inside: 'f'),
        effect('b', inside: 'g'),
      ]);
      expect(kept, hasLength(6));
      expect(idsOf(kept).toSet(), hasLength(6));
      final standing = {
        for (final effect in kept) effect.id.value: effect.folderId?.value,
      };
      expect(standing['gone'], isNull);
      expect(standing['on-an-effect'], isNull);
      expect(
        [standing['f'], standing['g']],
        contains(null),
        reason: 'the ring is broken',
      );
      expect(standing['b'], 'g');
    });
  });

  group('🚨a folder switched off turns off what it holds', () {
    final chain = [
      folder('f', on: false),
      effect('a', inside: 'f'),
      folder('g', inside: 'f'),
      effect('deep', inside: 'g'),
      effect('b'),
    ];

    test('for what is drawn', () {
      expect(drawnOf(chain), ['b']);
      expect(
        drawnOf([chain.first.copyWith(enabled: true), ...chain.skip(1)]),
        ['a', 'deep', 'b'],
        reason: 'a folder draws nothing itself, and changes no order',
      );
      expect(drawnOf([...chain.skip(1)]), ['a', 'deep', 'b']);
    });

    test('for what is written out', () {
      List<(String, bool)> outputOf(ExportLayerFx fx) => [
        for (final effect in chainAsOutput(chain, fx))
          (effect.id.value, effect.enabled),
      ];
      expect(outputOf(ExportLayerFx.on), [
        ('a', false),
        ('deep', false),
        ('b', true),
      ]);
    });

    test('and each keeps its own switch', () {
      expect(chain[1].enabled, isTrue);
      expect(chain.isOn(chain[1]), isFalse);
      expect(chain.isOn(chain[3]), isFalse, reason: 'however deep');
      expect(chain.isOn(chain[4]), isTrue);
      expect(chain.isOn(chain[4].copyWith(enabled: false)), isFalse);
    });

    test('a chain of no folders is read as it is', () {
      final plain = [effect('a'), effect('b', on: false)];
      expect(effectsAsTheyAct(plain), same(plain));
      expect(idsOf(effectsAsTheyAct(chain)), ['a', 'deep', 'b']);
      expect(
        effectsAsTheyAct(chain).every((each) => each.folderId == null),
        isTrue,
      );
    });
  });

  test('a header heads its effect, or all a folder holds — and no folder', () {
    final chain = [
      folder('f'),
      effect('a', inside: 'f'),
      folder('g', inside: 'f'),
      effect('deep', inside: 'g'),
      effect('b'),
    ];
    List<String> headed(String id) => idsOf(chain.headedBy(EffectId(id)));
    expect(headed('b'), ['b']);
    expect(headed('f'), ['a', 'deep']);
    expect(headed('g'), ['deep']);
    expect(headed('gone'), isEmpty);
    expect(idsOf(chain.subtreeMembersOf(const EffectId('f'))), [
      'a',
      'g',
      'deep',
    ]);
  });

  group('a file', () {
    LayerEffect read(LayerEffect effect) =>
        LayerEffect.fromJson(effect.toJson());

    test('🎯holds the name, the folder it is in and the folder itself', () {
      final named = effect('a', inside: 'f', name: '髪の光');
      expect(read(named), named);
      expect(read(folder('f', on: false)), folder('f', on: false));
      expect(effect('a').toJson().keys, isNot(contains('name')));
      expect(effect('a').toJson().keys, isNot(contains('folderId')));
    });

    test('of a kind this build has no word for keeps both too', () {
      final json = {
        ...effect('a', inside: 'f', name: 'mine').toJson(),
        'kind': 'of-a-day-to-come',
        'more': 3,
      };
      final kept = LayerEffect.fromJson(json);
      expect(kept.kind, EffectKind.unread);
      expect((kept.name, kept.folderId), ('mine', const EffectId('f')));
      expect(kept.toJson(), json);
      expect(kept.copyWith(name: null).toJson().keys, isNot(contains('name')));
    });
  });

  test('two uses of one row share the names and the folders, and keep their '
      'own numbers', () {
    LayerEffect at(LayerEffect effect, double value) => effect.withParameter(
      'blurriness',
      EffectParameter(value: value),
    );
    final here = [folder('f'), at(effect('a', inside: 'f', name: 'Haze'), 9)];
    final there = [at(effect('a'), 2)];
    expect(sameEffectChainShape(here, there), isFalse);
    final shared = effectChainWithSharedShape(here, onto: there);
    expect(sameEffectChainShape(here, shared), isTrue);
    expect(shared.last, at(here.last, 2));
    expect(
      sameEffectChainShape(here, [
        here.first,
        here.last.copyWith(name: 'Mist'),
      ]),
      isFalse,
    );
    expect(
      sameEffectChainShape(here, [
        here.first,
        here.last.copyWith(folderId: null),
      ]),
      isFalse,
    );
  });

  group('copies', () {
    EffectId Function() minting() {
      var made = 0;
      return () => EffectId('new-${made += 1}');
    }

    test('🎯of a folder and what it holds stand so in the copy; of what it '
        'holds alone, in none — or where they are said to', () {
      final chain = [folder('f'), effect('a', inside: 'f')];
      final both = effectsCopied(chain, mint: minting());
      expect(both.last.folderId, both.first.id);
      expect(idsOf(both), ['new-1', 'new-2']);
      expect(effectsCopied([chain.last], mint: minting()).single.folderId, null);
      expect(
        effectsCopied(
          [chain.last],
          mint: minting(),
          inFolder: (folder) => folder,
        ).single.folderId,
        const EffectId('f'),
      );
    });

    test('🚨off two rows that share their effects\' ids are each their own', () {
      final chain = [folder('f'), effect('a', inside: 'f')];
      final four = effectsCopied([...chain, ...chain], mint: minting());
      expect(idsOf(four).toSet(), hasLength(4));
      expect(four[1].folderId, four[0].id);
      expect(four[3].folderId, four[2].id);
    });
  });

  group('put in a folder', () {
    final made = folder('new');
    List<String> standing(List<LayerEffect> effects) => [
      for (final effect in effectsInTheirOrder(effects))
        '${effect.folderId == null ? '' : '${effect.folderId!.value}/'}'
            '${effect.id.value}',
    ];

    test('where the first of them stood, one with a folder going in with '
        'it', () {
      final chain = [
        effect('a'),
        folder('f'),
        effect('b', inside: 'f'),
        effect('c'),
        effect('d'),
      ];
      expect(
        standing(
          effectsInAFolder(chain, made, {
            const EffectId('f'),
            const EffectId('b'),
            const EffectId('d'),
          }),
        ),
        ['a', 'new', 'new/f', 'f/b', 'new/d', 'c'],
      );
      expect(
        standing(effectsInAFolder(chain, made, {const EffectId('b')})),
        ['a', 'f', 'f/new', 'new/b', 'c', 'd'],
        reason: 'in the folder it was in',
      );
    });

    test('holding none: right before the one stood on, or at the end', () {
      final chain = [effect('a'), effect('b')];
      expect(
        standing(
          effectsInAFolder(chain, made, const {}, above: const EffectId('b')),
        ),
        ['a', 'new', 'b'],
      );
      expect(standing(effectsInAFolder(chain, made, const {})), [
        'a',
        'b',
        'new',
      ]);
    });

    test('a bundle is one folder of its name: a new one, or the one it is '
        'already in', () {
      EffectId mint() => const EffectId('new');
      final loose = effectsInOneFolder(
        [effect('a'), effect('b')],
        'Glow up',
        mint: mint,
      );
      expect(standing(loose), ['new', 'new/a', 'new/b']);
      expect(loose.first.name, 'Glow up');
      final held = effectsInOneFolder(
        [folder('f'), effect('a', inside: 'f')],
        'Glow up',
        mint: mint,
      );
      expect(standing(held), ['f', 'f/a']);
      expect(held.first.name, 'Glow up');
    });
  });

  test('a row takes a folder whatever it plays: it holds what its row does', () {
    for (final playsSound in [true, false]) {
      expect(EffectKind.folder.isTakenByARow(playsSound: playsSound), isTrue);
    }
  });
}
