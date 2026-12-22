import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/transform_track.dart';

/// Named keys: "same name, same value", the frame-name rule said of
/// keyframes. The naming space is ONE lane of ONE effect, and linked
/// rows share effect ids — which is how a value crosses 겸용 cuts now that
/// their chains mirror only their shape.
void main() {
  final radiusId = EffectKind.blur.parameters.first.id;

  PropertyTrack<double> track(Map<int, (double, String?)> spec) =>
      PropertyTrack<double>(
        keys: {
          for (final entry in spec.entries)
            entry.key: PropertyKey(entry.value.$1, name: entry.value.$2),
        },
      );

  LayerEffect blur(String id, PropertyTrack<double> radius) => LayerEffect(
    id: EffectId(id),
    kind: EffectKind.blur,
    parameters: {radiusId: EffectParameter(track: radius)},
  );

  group('PropertyTrack', () {
    test('withNamedKey moves every key of that name — number AND type', () {
      final result = track({
        0: (1, 'A'),
        5: (2, null),
        10: (3, 'A'),
      }).withNamedKey('A', (
        value: 9,
        incoming: KeySide.linear,
        outgoing: KeyExit.hold,
        path: KeyPath.straight,
        roving: false,
      ));

      expect(result.keyAt(0)!.value, 9);
      expect(result.keyAt(0)!.outgoing, KeyExit.hold);
      expect(result.keyAt(10)!.value, 9);
      expect(result.keyAt(10)!.outgoing, KeyExit.hold);
      expect(result.keyAt(5)!.value, 2, reason: 'unnamed keys are untouched');
      expect(
        result.keyAt(5)!.outgoing,
        KeySide.linear,
        reason: 'and so is their type',
      );
    });

    test('a value edit keeps the key TYPE, the way it keeps the name — the '
        'canvas write that turned a hold linear (유저 2026-09-12)', () {
      final held = track({
        4: (1, 'A'),
      }).withKeySides(frames: {4}, edit: KeySidesEdit.hold)!;

      final moved = held.withKey(4, 9);

      expect(moved.keyAt(4)!.value, 9);
      expect(moved.keyAt(4)!.outgoing, KeyExit.hold);
      expect(moved.keyAt(4)!.name, 'A');
    });

    test('a TYPE-only change is a change the link carries', () {
      final before = track({4: (1, 'A')});
      final after = before.withKeySides(
        frames: {4},
        edit: KeySidesEdit.hold,
      )!;

      expect(movedNamedKeys(before, after), {
        'A': (
          value: 1,
          incoming: KeySide.linear,
          outgoing: KeyExit.hold,
          path: KeyPath.straight,
          roving: false,
        ),
      });
    });

    // ↩️A key that JOINED a name carried nothing (09-12), so a pick the
    // window made as it joined landed on it alone and split the name — card
    // `key-window-join-with-a-pick-splits-the-name`.
    test('a key that JOINS a name hands the link what it holds: the name\'s '
        'own, pulled, and what was picked with it', () {
      final before = track({0: (1, 'A'), 4: (3, null)});
      PropertyTrack<double> joined(KeyTypePick pick) => before.withKeysWritten(
        frames: {4},
        naming: (name: 'A', adopted: before.keyAt(0), preferredFrame: null),
        pick: pick,
      )!;

      final pulled = joined(const KeyTypePick());
      expect(
        pulled.withNamedKeys(movedNamedKeys(before, pulled)),
        pulled,
        reason: 'joining PULLS what the name holds: nothing it reaches moves',
      );

      final held = joined(const KeyTypePick(sides: KeySidesEdit.hold));
      final linked = held.withNamedKeys(movedNamedKeys(before, held));
      expect(linked.keyAt(4)!.outgoing, KeyExit.hold);
      expect(
        linked.keyAt(0)!.outgoing,
        KeyExit.hold,
        reason: 'one name, one key',
      );
    });

    group('🚨keys of one name one write moved apart — a bake\'s cut (I-120-'
        'Q15 「같은 이름 키 전부에 새 손잡이」) — hand on what each moved', () {
      const was = EaseSide(influence: 0.6, speed: 0);
      const leaving = EaseSide(influence: 0.2, speed: 1);
      const arriving = EaseSide(influence: 0.4, speed: 2);
      PropertyTrack<double> keys(Map<int, PropertyKey<double>> keys) =>
          PropertyTrack<double>(keys: keys);
      PropertyKey<double> n({
        KeySide incoming = was,
        KeyExit outgoing = was,
        KeyPath path = KeyPath.straight,
      }) => PropertyKey(
        0,
        incoming: incoming,
        outgoing: outgoing,
        path: path,
        name: 'N',
      );

      test('one the way leaving it, another the way arriving: both land', () {
        final moved = movedNamedKeys(
          keys({0: n(), 8: n()}),
          keys({0: n(outgoing: leaving), 8: n(incoming: arriving)}),
        );
        expect(moved['N'], n(incoming: arriving, outgoing: leaving).held);
      });

      test('both one side: the later key\'s — as one key moved alone', () {
        final moved = movedNamedKeys(
          keys({0: n(), 8: n()}),
          keys({0: n(outgoing: leaving), 8: n(outgoing: arriving)}),
        );
        expect(moved['N'], n(outgoing: arriving).held);
        expect(
          movedNamedKeys(keys({0: n(), 8: n()}), keys({0: n(), 8: n()})),
          isEmpty,
        );
      });

      test('a path\'s reach ahead and its reach behind, each its own — one '
          'way through the key; another way, the later\'s', () {
        const joined = JoinedPath(degrees: 30, ahead: 10, behind: 10);
        SplitPath split(double ahead, double behind) => SplitPath(
          ahead: CanvasPoint(x: ahead, y: 0),
          behind: CanvasPoint(x: -behind, y: 0),
        );
        KeyPath? both(KeyPath from, KeyPath one, KeyPath two) =>
            movedNamedKeys(
              keys({0: n(path: from), 8: n(path: from)}),
              keys({0: n(path: one), 8: n(path: two)}),
            )['N']?.path;
        expect(
          [
            both(
              joined,
              const JoinedPath(degrees: 30, ahead: 4, behind: 10),
              const JoinedPath(degrees: 30, ahead: 10, behind: 6),
            ),
            both(
              joined,
              const JoinedPath(degrees: 30, ahead: 10, behind: 6),
              const JoinedPath(degrees: 30, ahead: 4, behind: 10),
            ),
            both(split(10, 10), split(4, 10), split(10, 6)),
            both(split(10, 10), split(10, 6), split(4, 10)),
            both(
              joined,
              const JoinedPath(degrees: 30, ahead: 4, behind: 10),
              const JoinedPath(degrees: 45, ahead: 10, behind: 6),
            ),
          ],
          [
            const JoinedPath(degrees: 30, ahead: 4, behind: 6),
            const JoinedPath(degrees: 30, ahead: 4, behind: 6),
            split(4, 6),
            split(4, 6),
            const JoinedPath(degrees: 45, ahead: 10, behind: 6),
          ],
        );
      });

      test('a path the later key left as it was is the earlier\'s, of any '
          'kind', () {
        const turned = JoinedPath(degrees: 30, ahead: 4, behind: 10);
        final moved = movedNamedKeys(
          keys({0: n(path: KeyPath.auto), 8: n(path: KeyPath.auto)}),
          keys({
            0: n(path: turned),
            8: n(path: KeyPath.auto, incoming: arriving),
          }),
        );
        expect(moved['N'], n(path: turned, incoming: arriving).held);
      });
    });

    test('a name SURVIVES a value edit — it is identity, not content', () {
      final result = track({4: (1, 'A')}).withKey(4, 7);

      expect(result.keyAt(4)!.value, 7);
      expect(result.keyAt(4)!.name, 'A');
    });

    test('withKeyName sets and clears; a missing key is a no-op', () {
      final named = track({2: (1, null)}).withKeyName(2, 'B');
      expect(named.keyAt(2)!.name, 'B');
      expect(named.withKeyName(2, null).keyAt(2)!.name, isNull);

      final absent = track({2: (1, null)});
      expect(absent.withKeyName(9, 'B'), absent);
    });

    test('names round-trip through JSON', () {
      final restored = PropertyTrack.fromJson<double>(
        track({0: (1, 'A'), 3: (2, null)}).toJson((value) => value),
        (value) => (value! as num).toDouble(),
      );

      expect(restored.keyAt(0)!.name, 'A');
      expect(restored.keyAt(3)!.name, isNull);
    });
  });

  group('effect chains', () {
    test('a moved named key is reported as a change', () {
      final before = [blur('e1', track({0: (1, 'A')}))];
      final after = [blur('e1', track({0: (5, 'A')}))];

      final changes = namedEffectKeyChanges(before, after);

      expect(changes, hasLength(1));
      expect(changes.single.name, 'A');
      expect(changes.single.held.value, 5);
      expect(changes.single.lane, radiusId);
    });

    test('a key standing where none stood was moved in time, and carries '
        'nothing', () {
      final before = [blur('e1', track({}))];
      final after = [blur('e1', track({0: (7, 'A')}))];

      expect(namedEffectKeyChanges(before, after), isEmpty);
    });

    test('keyForName reads the KEY a name already holds', () {
      final subject = track({0: (1, null), 4: (6, 'A')});

      expect(subject.keyForName('A')!.value, 6);
      expect(subject.keyForName('B'), isNull);
    });

    test('namedEffectKey reads it through the chain, per parameter', () {
      final effects = [blur('e1', track({4: (6, 'A')}))];

      expect(
        namedEffectKey(
          effects,
          effectId: const EffectId('e1'),
          lane: radiusId,
          name: 'A',
        )!.value,
        6,
      );
      expect(
        namedEffectKey(
          effects,
          effectId: const EffectId('e2'),
          lane: radiusId,
          name: 'A',
        ),
        isNull,
        reason: 'another effect is another naming space',
      );
    });

    test('an unnamed edit reports nothing', () {
      final before = [blur('e1', track({0: (1, null)}))];
      final after = [blur('e1', track({0: (5, null)}))];

      expect(namedEffectKeyChanges(before, after), isEmpty);
    });

    test('applying a change moves the sibling\'s key of that name', () {
      final sibling = [
        blur('e1', track({0: (1, 'A'), 4: (2, 'B'), 8: (3, null)})),
      ];

      final result = effectsWithNamedValues(sibling, [
        NamedEffectKeyChange(
          effectId: const EffectId('e1'),
          lane: radiusId,
          name: 'A',
          held: (
            value: 9.0,
            incoming: KeySide.linear,
            outgoing: KeyExit.hold,
            path: KeyPath.straight,
            roving: false,
          ),
        ),
      ]);

      final radius = result.single.parameters[radiusId]!.track;
      expect(radius.keyAt(0)!.value, 9);
      expect(
        radius.keyAt(0)!.outgoing,
        KeyExit.hold,
        reason: 'the type travels with the number (유저 2026-09-12)',
      );
      expect(radius.keyAt(4)!.value, 2, reason: 'a different name is a '
          'different link');
      expect(radius.keyAt(8)!.value, 3);
    });

    test('a key whose SIDES alone moved carries them to the sibling', () {
      // 유저 2026-09-12: 「싹다링크해야하는데」 — the sides are half the link,
      // so a hold set without touching the number travels as surely as a
      // number does.
      final before = [blur('e1', track({0: (1, 'A')}))];
      final after = [
        blur(
          'e1',
          PropertyTrack<double>(
            keys: {0: const PropertyKey(1, outgoing: KeyExit.hold, name: 'A')},
          ),
        ),
      ];
      final sibling = [blur('e1', track({0: (1, 'A'), 6: (3, null)}))];

      final result = effectsWithNamedValues(
        sibling,
        namedEffectKeyChanges(before, after),
      );

      final radius = result.single.parameters[radiusId]!.track;
      expect(radius.keyAt(0)!.outgoing, KeyExit.hold);
      expect(radius.keyAt(0)!.value, 1);
    });

    test('a change for an effect the sibling lacks is ignored', () {
      final sibling = [blur('e1', track({0: (1, 'A')}))];

      final result = effectsWithNamedValues(sibling, [
        NamedEffectKeyChange(
          effectId: const EffectId('other'),
          lane: radiusId,
          name: 'A',
          held: (
            value: 9.0,
            incoming: KeySide.linear,
            outgoing: KeySide.linear,
            path: KeyPath.straight,
            roving: false,
          ),
        ),
      ]);

      expect(result, sibling);
    });

    test('the naming space is per PARAMETER: the same name in another '
        'effect is another link', () {
      final chain = [
        blur('e1', track({0: (1, 'A')})),
        blur('e2', track({0: (2, 'A')})),
      ];

      final result = effectsWithNamedValues(chain, [
        NamedEffectKeyChange(
          effectId: const EffectId('e1'),
          lane: radiusId,
          name: 'A',
          held: (
            value: 9.0,
            incoming: KeySide.linear,
            outgoing: KeySide.linear,
            path: KeyPath.straight,
            roving: false,
          ),
        ),
      ]);

      expect(result[0].parameters[radiusId]!.track.keyAt(0)!.value, 9);
      expect(result[1].parameters[radiusId]!.track.keyAt(0)!.value, 2);
    });
  });

  // The transform lanes ride the SAME predicate as effect parameters
  // ([movedNamedKeys]) — a transform simply has no effect id to carry its
  // naming space across cuts, so the link group stands in for one.
  group('transform lanes', () {
    TransformTrack lanes({
      PropertyTrack<double>? rotation,
      PropertyTrack<CanvasPoint>? scale,
    }) => TransformTrack.properties(
      anchorPoint: PropertyTrack.empty(),
      position: PropertyTrack.empty(),
      halves: null,
      scale: scale ?? PropertyTrack.empty(),
      rotation: rotation ?? PropertyTrack.empty(),
      opacity: PropertyTrack.empty(),
    );

    test('a moved named key is reported per LANE', () {
      final changes = transformNamedKeyChanges(
        lanes(rotation: track({0: (10, 'A')})),
        lanes(rotation: track({0: (45, 'A')})),
      );

      expect(changes.rotation, {
        'A': (
          value: 45.0,
          incoming: KeySide.linear,
          outgoing: KeySide.linear,
          path: KeyPath.straight,
          roving: false,
        ),
      });
      expect(changes.position, isEmpty);
    });

    test('applying a change moves every key of that name in the lane', () {
      final result = transformTrackWithNamedKeys(
        lanes(rotation: track({0: (10, 'A'), 5: (20, null), 9: (30, 'A')})),
        const TransformNamedChanges(
          rotation: {
            'A': (
              value: 45,
              incoming: KeySide.linear,
              outgoing: KeyExit.hold,
              path: KeyPath.straight,
              roving: false,
            ),
          },
        ),
      );

      expect(result.rotation.keyAt(0)!.value, 45);
      expect(
        result.rotation.keyAt(0)!.outgoing,
        KeyExit.hold,
        reason: 'the type is part of the link (유저 2026-09-12)',
      );
      expect(result.rotation.keyAt(9)!.value, 45);
      expect(result.rotation.keyAt(5)!.value, 20, reason: 'unnamed is free');
      expect(
        result.rotation.keyAt(5)!.outgoing,
        KeySide.linear,
      );
    });

    test('the same name in another LANE is another link', () {
      final result = transformTrackWithNamedKeys(
        lanes(
          rotation: track({0: (10, 'A')}),
          scale: PropertyTrack(
            keys: {0: PropertyKey(uniformScale(2), name: 'A')},
          ),
        ),
        const TransformNamedChanges(
          rotation: {
            'A': (
              value: 45,
              incoming: KeySide.linear,
              outgoing: KeySide.linear,
              path: KeyPath.straight,
              roving: false,
            ),
          },
        ),
      );

      expect(result.rotation.keyAt(0)!.value, 45);
      expect(
        result.scale.keyAt(0)!.value,
        uniformScale(2),
        reason: 'Rotation A and Scale A are different names by construction',
      );
    });
  });

  // Naming a RANGE: the covered keys collapse onto one value, because a
  // shared name MEANS a shared value (user 2026-08-10).
  group('range naming', () {
    test('the covered keys collapse onto ONE value', () {
      final result = track({
        0: (1, null),
        5: (2, null),
        9: (3, null),
      }).withRangeNamed(frames: {0, 5, 9}, name: 'A');

      expect(result!.keyAt(0)!.value, 1, reason: 'the earliest speaks');
      expect(result.keyAt(5)!.value, 1);
      expect(result.keyAt(9)!.value, 1);
      expect(result.keyNames, {'A'});
    });

    test('the key you are STANDING on outranks the earliest', () {
      final result = track({
        0: (1, null),
        5: (2, null),
      }).withRangeNamed(frames: {0, 5}, name: 'A', preferredFrame: 5);

      expect(result!.keyAt(0)!.value, 2);
      expect(result.keyAt(5)!.value, 2);
    });

    test('an ADOPTED key outranks both — joining takes what is there, type '
        'included', () {
      final result = track({0: (1, null), 5: (2, null)}).withRangeNamed(
        frames: {0, 5},
        name: 'A',
        adopted: const PropertyKey(
          9,
          outgoing: KeyExit.hold,
        ),
        preferredFrame: 5,
      );

      expect(result!.keyAt(0)!.value, 9);
      expect(result.keyAt(5)!.value, 9);
      expect(
        result.keyAt(5)!.outgoing,
        KeyExit.hold,
        reason: "the name's TYPE comes with its number (유저 2026-09-12: "
            '「싹다링크해야하는데」)',
      );
    });

    test('un-naming touches no values', () {
      final result = track({
        0: (1, 'A'),
        5: (2, 'A'),
      }).withRangeNamed(frames: {0, 5}, name: null);

      expect(result!.keyAt(0)!.value, 1, reason: 'no shared number left');
      expect(result.keyAt(5)!.value, 2);
      expect(result.keyNames, isEmpty);
    });

    test('frames with no key are skipped; a keyless range is null', () {
      expect(
        track({3: (1, null)}).withRangeNamed(frames: {0, 1}, name: 'A'),
        isNull,
      );

      final result = track({
        3: (1, null),
      }).withRangeNamed(frames: {0, 3}, name: 'A');
      expect(result!.keyNames, {'A'});
      expect(result.keys, hasLength(1));
    });

    test('the collapse lands ONE type as well as one value', () {
      final subject = PropertyTrack<double>(
        keys: {
          0: const PropertyKey(1),
          5: const PropertyKey(
            2,
            outgoing: KeyExit.hold,
          ),
        },
      );

      final result = subject.withRangeNamed(frames: {0, 5}, name: 'A');

      expect(result!.keyAt(5)!.value, 1, reason: 'the earliest key speaks');
      expect(
        result.keyAt(5)!.outgoing,
        KeySide.linear,
        reason:
            "⛔REVERSES 'interpolation survives the collapse' (mine, no user "
            'behind it). 유저 2026-09-12: 「겸용컷끼리 홀드/리니어타입 '
            '링크안되는건가? 싹다링크해야하는데」 — the keys a name gathers '
            'hold one value AND one type',
      );
      expect(result.keyAt(0)!.outgoing, KeySide.linear);
    });

    test('and ONE path: the keys a name gathers walk one way through the '
        'key it is (I-89 ④)', () {
      const handle = JoinedPath(degrees: 45, ahead: 4, behind: 2);
      final subject = PropertyTrack<CanvasPoint>(
        keys: {
          0: PropertyKey(CanvasPoint(x: 0, y: 0), path: handle),
          5: PropertyKey(CanvasPoint(x: 0, y: 0)),
        },
      );

      final result = subject.withRangeNamed(frames: {0, 5}, name: 'A');

      expect(result!.keyAt(5)!.path, handle, reason: 'the earliest speaks');
      expect(result.keyAt(0)!.path, handle);
    });

    test('keyForName can EXCLUDE the keys that are joining', () {
      final subject = track({0: (1, 'A'), 5: (2, null)});

      expect(subject.keyForName('A')!.value, 1);
      expect(
        subject.keyForName('A', excludeFrames: {0}),
        isNull,
        reason: 'a key doing the joining must not answer for the name',
      );
    });
  });

  // I-65: where a cel number stands is keyed lanes of the effect, linked by
  // name as a transform's Position and Scale are.
  group('where an effect stands its picture', () {
    LayerEffect number(Map<int, (CanvasPoint, String?)> position) =>
        LayerEffect(
          id: const EffectId('n'),
          kind: EffectKind.celNumber,
          stand: TransformTrack.empty().copyWith(
            position: PropertyTrack<CanvasPoint>(
              keys: {
                for (final MapEntry(key: frame, value: (point, name))
                    in position.entries)
                  frame: PropertyKey(point, name: name),
              },
            ),
          ),
        );

    test('a moved named key there is reported, by the lane it is on', () {
      final changes = namedEffectKeyChanges(
        [
          number({0: (CanvasPoint(x: 1, y: 1), 'A')}),
        ],
        [
          number({0: (CanvasPoint(x: 5, y: 6), 'A')}),
        ],
      );

      expect(changes, hasLength(1));
      expect(changes.single.lane, 'position');
      expect(changes.single.name, 'A');
      expect(changes.single.held.value, CanvasPoint(x: 5, y: 6));
    });

    test('and carried to the sibling\'s key of that name', () {
      final changes = namedEffectKeyChanges(
        [
          number({0: (CanvasPoint(x: 1, y: 1), 'A')}),
        ],
        [
          number({0: (CanvasPoint(x: 5, y: 6), 'A')}),
        ],
      );
      final sibling = [
        number({
          3: (CanvasPoint(x: 1, y: 1), 'A'),
          7: (CanvasPoint(x: 2, y: 2), null),
        }),
      ];

      final position = effectsWithNamedValues(
        sibling,
        changes,
      ).single.stand.position;
      expect(position.keyAt(3)!.value, CanvasPoint(x: 5, y: 6));
      expect(position.keyAt(7)!.value, CanvasPoint(x: 2, y: 2));
    });

    test('namedEffectKey reads a name there too', () {
      expect(
        namedEffectKey(
          [
            number({4: (CanvasPoint(x: 3, y: 4), 'B')}),
          ],
          effectId: const EffectId('n'),
          lane: 'position',
          name: 'B',
        )!.value,
        CanvasPoint(x: 3, y: 4),
      );
    });
  });
}
