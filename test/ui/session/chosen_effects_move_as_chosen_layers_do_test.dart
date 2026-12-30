import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_conte_row.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/track_transform_lane_carrier.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timeline/effect_lane_policy.dart'
    show effectGroupLaneId;
import 'package:anicel/src/ui/timeline/layer_row_drag.dart'
    show EffectRowSubject;
import 'package:flutter_test/flutter_test.dart';

/// 🗣️유저 2026-12-29: 「지금 여러개 선택하고 이동하면 선택된것들이아니라 한
/// fx만 움직여지네? 이게 버그였던거같고」 · 「다 기존재료 쓰면 되는것들인데」.
///
/// Chosen effects are carried as chosen layers are: all of them while the
/// pressed one is chosen, it alone while it is not — to any row that takes
/// them.
void main() {
  const trackId = TrackId('t');
  const a = LayerId('a');
  const b = LayerId('b');
  const sound = LayerId('s');
  final carrier = trackTransformLaneCarrierId(trackId);
  const one = EffectId('one');
  const two = EffectId('two');
  const three = EffectId('three');
  const other = EffectId('other');

  LayerEffect effect(EffectId id, [EffectKind kind = EffectKind.blur]) =>
      LayerEffect.defaults(id: id, kind: kind);

  EditorSessionManager open({
    List<LayerEffect>? onA,
    List<EffectId> onB = const [other],
    bool conte = false,
  }) {
    final session = EditorSessionManager(
      initialProject: Project(
        id: const ProjectId('p'),
        name: 'P',
        createdAt: DateTime.utc(2026, 12, 29),
        tracks: [
          Track(
            id: trackId,
            name: 'T',
            seLayers: [
              Layer(
                id: sound,
                name: 'S1',
                kind: LayerKind.se,
                frames: const [],
              ),
            ],
            cuts: [
              Cut(
                id: const CutId('c'),
                name: '1',
                duration: 24,
                canvasSize: const CanvasSize(width: 64, height: 36),
                layers: [
                  Layer(
                    id: a,
                    name: 'A',
                    kind: conte ? LayerKind.storyboard : LayerKind.animation,
                    frames: const [],
                    effects:
                        onA ?? [effect(one), effect(two), effect(three)],
                  ),
                  Layer(
                    id: b,
                    name: 'B',
                    frames: const [],
                    effects: [for (final id in onB) effect(id)],
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
    addTearDown(session.dispose);
    return session;
  }

  LaneRowAddress header(LayerId row, EffectId id) =>
      LaneRowAddress(row, effectGroupLaneId(id));

  List<EffectId> chainOf(EditorSessionManager session, LayerId row) => [
    for (final effect in session.effectsAndFx.effectChainOf(row)!) effect.id,
  ];

  /// Drags [pressed] of [from] to the gap [slot] of [into]'s chain and lets
  /// go; whether the caret said it would land.
  bool drop(
    EditorSessionManager session,
    LayerId from,
    EffectId pressed, {
    required LayerId into,
    required int slot,
  }) {
    final drags = session.layerRowDragVerbs;
    drags.beginLayerRowDrag(EffectRowSubject(from, pressed));
    drags.updateEffectRowDrag(into, (
      headers: chainOf(session, into),
      turned: false,
      slot: slot,
      under: null,
      onto: null,
    ));
    final legal = drags.inFlight.value!.legal;
    drags.endLayerRowDrag();
    return legal;
  }

  test('the chosen effects move together, in the order they stand — one '
      'undo', () {
    final session = open();
    session.rowSelectionVerbs.rowSelection.value = [
      header(a, two),
      header(a, one),
    ];

    expect(drop(session, a, two, into: a, slot: 3), isTrue);
    expect(chainOf(session, a), [three, one, two]);

    session.undo();
    expect(chainOf(session, a), [one, two, three]);
  });

  test('two apart are gathered where they are dropped', () {
    final session = open();
    session.rowSelectionVerbs.rowSelection.value = [
      header(a, one),
      header(a, three),
    ];

    expect(drop(session, a, one, into: a, slot: 1), isTrue);
    expect(chainOf(session, a), [one, three, two]);
  });

  test('one pressed outside the selection moves alone', () {
    final session = open();
    session.rowSelectionVerbs.rowSelection.value = [
      header(a, one),
      header(a, two),
    ];

    expect(drop(session, a, three, into: a, slot: 0), isTrue);
    expect(chainOf(session, a), [three, one, two]);
  });

  /// The first in a folder, and one under that.
  List<LayerEffect> inAFolder() => [
    effect(three, EffectKind.folder),
    effect(one).copyWith(folderId: three),
    effect(two),
  ];

  test('a folder goes with what stands in it, chosen or not', () {
    for (final chosen in [true, false]) {
      final session = open(onA: inAFolder());
      if (chosen) {
        session.rowSelectionVerbs.rowSelection.value = [header(a, three)];
      }
      expect(drop(session, a, three, into: b, slot: 1), isTrue);

      expect(chainOf(session, a), [two], reason: 'chosen: $chosen');
      expect(chainOf(session, b), [other, three, one]);
      expect(session.effectsAndFx.effectChainOf(b)!.last.folderId, three);
    }
  });

  test('🎯one pressed in a chosen folder is not chosen by it: it goes alone, '
      'as a layer does', () {
    final session = open(onA: inAFolder());
    session.rowSelectionVerbs.rowSelection.value = [header(a, three)];
    expect(drop(session, a, one, into: b, slot: 1), isTrue);

    expect(chainOf(session, a), [three, two]);
    expect(chainOf(session, b), [other, one]);
  });

  test('one that goes to another row leaves its folder behind', () {
    final session = open(onA: inAFolder());
    expect(drop(session, a, one, into: b, slot: 1), isTrue);

    expect(chainOf(session, a), [three, two]);
    expect(chainOf(session, b), [other, one]);
    expect(session.effectsAndFx.effectChainOf(b)!.last.folderId, isNull);
  });

  test('where they already stand is no landing', () {
    final session = open();
    session.rowSelectionVerbs.rowSelection.value = [
      header(a, one),
      header(a, two),
    ];

    for (final slot in [0, 1, 2]) {
      expect(
        drop(session, a, one, into: a, slot: slot),
        isFalse,
        reason: '$slot',
      );
    }
    expect(chainOf(session, a), [one, two, three]);
  });

  test('they go to another row as they are, and stay chosen there — one '
      'undo', () {
    final session = open();
    session.rowSelectionVerbs.rowSelection.value = [
      header(a, one),
      header(a, three),
    ];

    expect(drop(session, a, three, into: b, slot: 0), isTrue);
    expect(chainOf(session, a), [two]);
    expect(chainOf(session, b), [one, three, other]);
    expect(session.rowSelectionVerbs.rowSelection.value, [
      header(b, one),
      header(b, three),
    ]);

    session.undo();
    expect(chainOf(session, a), [one, two, three]);
    expect(chainOf(session, b), [other]);
  });

  test('chosen on two rows, they land together on one', () {
    final session = open();
    session.rowSelectionVerbs.rowSelection.value = [
      header(a, one),
      header(b, other),
    ];

    expect(drop(session, b, other, into: b, slot: 1), isTrue);
    expect(chainOf(session, a), [two, three]);
    expect(chainOf(session, b), [one, other]);
  });

  test('🎯chosen on the conte\'s row, its layer\'s in hand are what the drag, '
      'the copy and the delete take', () {
    final session = open(conte: true);
    session.rowSelectionVerbs.rowSelection.value = [
      header(trackConteRowId(trackId), one),
      header(trackConteRowId(trackId), three),
    ];
    expect(
      [for (final each in session.effectClipboard.copyHere) each.id],
      [one, three],
    );
    expect(session.rowsHoldWhatDeleteTakes, isTrue);

    expect(drop(session, a, one, into: b, slot: 0), isTrue);
    expect(chainOf(session, a), [two]);
    expect(chainOf(session, b), [one, three, other]);
    expect(session.rowSelectionVerbs.rowSelection.value, [
      header(b, one),
      header(b, three),
    ]);
  });

  test('🎯over a folder on the conte\'s row, the header the rail draws is lit, '
      'and the drop is in it', () {
    final session = open(
      conte: true,
      onA: [effect(one, EffectKind.folder), effect(two), effect(three)],
    );
    final conte = trackConteRowId(trackId);
    final drags = session.layerRowDragVerbs;
    drags.beginLayerRowDrag(EffectRowSubject(conte, three));
    drags.updateEffectRowDrag(conte, (
      headers: const [one, two, three],
      turned: false,
      slot: 1,
      under: one,
      onto: one,
    ));
    expect(drags.inFlight.value!.onHeader, EffectRowSubject(conte, one));
    drags.endLayerRowDrag();
    expect(
      [
        for (final each in session.effectsAndFx.effectChainOf(a)!)
          (each.id, each.folderId),
      ],
      const [(one, null), (three, one), (two, null)],
    );
  });

  test('the V row takes them, and gives them back', () {
    final session = open();

    expect(drop(session, a, one, into: carrier, slot: 0), isTrue);
    expect(chainOf(session, carrier), [one]);
    expect(chainOf(session, a), [two, three]);

    expect(drop(session, carrier, one, into: b, slot: 1), isTrue);
    expect(chainOf(session, carrier), isEmpty);
    expect(chainOf(session, b), [other, one]);
  });

  test('a row that cannot hold them is no landing', () {
    final session = open();

    expect(drop(session, a, one, into: sound, slot: 0), isFalse);
    expect(chainOf(session, a), [one, two, three]);
    expect(chainOf(session, sound), isEmpty);
  });

  test('a row that holds one of them already — another\'s link — is no '
      'landing', () {
    final session = open(onB: const [one, other]);

    expect(drop(session, a, one, into: b, slot: 2), isFalse);
    expect(chainOf(session, a), [one, two, three]);
    expect(chainOf(session, b), [one, other]);
  });
}
