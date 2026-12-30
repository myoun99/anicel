import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/ui/timeline/layer_drop_policy.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🗣️the-fx-system-grows-with-its-users-Q3 (유저 2026-12-29): 「레이어
/// 추가버튼의 폴더 그대로 사용하면 될거같은데」 — an effect goes into a folder
/// and out of it as a layer does: dropped ON it, or into a gap of what it
/// holds.
void main() {
  const folder = EffectId('f');
  const blur = EffectId('blur');
  const inner = EffectId('g');
  const deep = EffectId('deep');
  const last = EffectId('last');
  const mask = EffectId('mask');

  LayerEffect effect(
    EffectId id, {
    EffectId? inside,
    EffectKind kind = EffectKind.blur,
  }) => LayerEffect.defaults(id: id, kind: kind).copyWith(folderId: inside);

  final chain = [
    effect(folder, kind: EffectKind.folder),
    effect(blur, inside: folder),
    effect(inner, inside: folder, kind: EffectKind.folder),
    effect(deep, inside: inner),
    effect(last),
  ];
  const open = [folder, blur, inner, deep, last];

  /// The chain after the drop, each with the folder it is in — null where it
  /// is no landing.
  List<(EffectId, EffectId?)>? drop(
    List<EffectId> moving, {
    int slot = 0,
    EffectId? under,
    EffectId? onto,
    List<EffectId> headers = open,
    bool turned = false,
    List<LayerEffect>? on,
    List<LayerEffect> arriving = const [],
  }) {
    final into = on ?? chain;
    final plan = resolveEffectDrop(
      chain: into,
      moving: [
        for (final each in into)
          if (moving.contains(each.id)) each,
        ...arriving,
      ],
      at: (
        headers: headers,
        turned: turned,
        slot: slot,
        under: under,
        onto: onto,
      ),
    );
    return plan == null
        ? null
        : [for (final each in plan.chain) (each.id, each.folderId)];
  }

  test('🎯dropped on a folder it is in it, first of what it holds — folded '
      'or not, and from another row alike', () {
    const taken = [
      (folder, null),
      (last, folder),
      (blur, folder),
      (inner, folder),
      (deep, inner),
    ];
    expect(drop([last], slot: 1, onto: folder), taken);
    expect(
      drop([last], slot: 1, onto: folder, headers: const [folder, last]),
      taken,
    );
    expect(
      drop(
        const [],
        slot: 1,
        onto: inner,
        arriving: [effect(mask, inside: const EffectId('elsewhere'))],
      ),
      const [
        (folder, null),
        (blur, folder),
        (inner, folder),
        (mask, inner),
        (deep, inner),
        (last, null),
      ],
    );
  });

  test('🎯the first of a folder dropped on that folder goes nowhere, over '
      'either half of its header, as a layer does', () {
    for (final (slot, turned) in [
      (0, false),
      (1, false),
      (5, true),
      (4, true),
    ]) {
      expect(
        drop(
          [blur],
          slot: slot,
          under: folder,
          onto: folder,
          headers: turned ? [...open.reversed] : open,
          turned: turned,
        ),
        isNull,
        reason: 'gap $slot, turned $turned',
      );
    }
  });

  test('🎯between two of a folder\'s it is in it', () {
    for (final (slot, at) in [(1, 1), (2, 2)]) {
      expect(
        drop([last], slot: slot)![at],
        (last, folder),
        reason: 'gap $slot',
      );
    }
    for (final under in [inner, deep]) {
      expect(
        drop([last], slot: 3, under: under)![3],
        (last, inner),
        reason: 'right under a folder in a folder, over $under',
      );
    }
  });

  test('🎯the gap past a folder\'s last is in it over its rows and out of it '
      'past them', () {
    final flat = [
      effect(folder, kind: EffectKind.folder),
      effect(blur, inside: folder),
      effect(deep),
      effect(last),
    ];
    const headers = [folder, blur, deep, last];
    List<(EffectId, EffectId?)>? at(EffectId? under) =>
        drop([last], slot: 2, under: under, on: flat, headers: headers);
    expect(at(blur), const [
      (folder, null),
      (blur, folder),
      (last, folder),
      (deep, null),
    ]);
    const out = [(folder, null), (blur, folder), (last, null), (deep, null)];
    expect(at(deep), out);
    expect(at(null), out, reason: 'past every effect');
  });

  test('🎯its last goes out by the row past it, and stays by its own', () {
    expect(drop([deep], slot: 4, under: deep), isNull);
    expect(drop([deep], slot: 4, under: last), const [
      (folder, null),
      (blur, folder),
      (inner, folder),
      (deep, null),
      (last, null),
    ]);
  });

  test('past a folded folder is past what it holds, and in no folder', () {
    const headers = [folder, last];
    expect(
      drop(
        const [],
        slot: 1,
        under: folder,
        headers: headers,
        arriving: [effect(mask)],
      ),
      const [
        (folder, null),
        (blur, folder),
        (inner, folder),
        (deep, inner),
        (mask, null),
        (last, null),
      ],
    );
  });

  test('🎯a folder goes with what it holds, and never into itself', () {
    expect(drop([folder, blur, inner, deep], slot: 5), const [
      (last, null),
      (folder, null),
      (blur, folder),
      (inner, folder),
      (deep, inner),
    ]);
    expect(drop([folder, blur, inner, deep], slot: 3, under: deep), isNull);
    expect(drop([inner, deep], slot: 3, onto: inner), isNull);
    expect(drop([inner, deep], slot: 5, under: last), const [
      (folder, null),
      (blur, folder),
      (last, null),
      (inner, null),
      (deep, inner),
    ]);
  });

  test('the sheet runs the chain the other way, and lands the same', () {
    final headers = [...open.reversed];
    expect(
      drop([last], slot: 5 - 2, headers: headers, turned: true),
      drop([last], slot: 2),
    );
    expect(
      drop([deep], slot: 1, under: last, headers: headers, turned: true),
      drop([deep], slot: 4, under: last),
    );
  });

  test('a mask stands first, in no folder', () {
    final masked = [effect(mask, kind: EffectKind.mask), ...chain];
    expect(
      drop([mask], slot: 1, onto: folder, on: masked, headers: [mask, ...open]),
      isNull,
    );
  });

  test('headers that are not the chain\'s are no landing', () {
    expect(drop([last], slot: 1, headers: const [last, folder]), isNull);
    expect(drop([last], slot: 9), isNull);
  });
}
