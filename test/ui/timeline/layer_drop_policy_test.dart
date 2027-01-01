import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/attached_mode.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_folder.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/ui/timeline/layer_drop_policy.dart';
import 'package:anicel/src/ui/timeline/layer_timeline_display_adapter.dart';

/// The row-order drag's whole judgement, with no widgets in the way: what
/// travels, which way the surface runs, where the run lands, and what the
/// drop is not allowed to do.

Layer _row(
  String id, {
  LayerKind kind = LayerKind.animation,
  String? folderId,
  String? attachedTo,
  AttachedPlacement placement = AttachedPlacement.above,
}) => Layer(
  id: LayerId(id),
  name: id,
  frames: const [],
  kind: kind,
  folderId: folderId == null ? null : LayerId(folderId),
  attachedToLayerId: attachedTo == null ? null : LayerId(attachedTo),
  attachedPlacement: placement,
  attachedMode: AttachedMode.free,
);

List<String> _ids(List<LayerId> order) => [for (final id in order) id.value];

void main() {
  group('what travels', () {
    test('a plain row takes itself', () {
      final stack = [_row('a'), _row('b'), _row('c')];
      expect(layerDragRun(stack, const LayerId('b')), (
        start: 1,
        endExclusive: 2,
      ));
    });

    test('a folder takes its subtree, and the folder sits at the run top', () {
      // Stack invariant: members first, folder DIRECTLY above them.
      final stack = [
        _row('below'),
        _row('m1', folderId: 'F'),
        _row('m2', folderId: 'F'),
        _row('F', kind: LayerKind.folder),
        _row('above'),
      ];
      expect(layerDragRun(stack, const LayerId('F')), (
        start: 1,
        endExclusive: 4,
      ));
    });

    test('an attach BASE takes its group; an attach ROW takes only itself', () {
      final stack = [
        _row('under', attachedTo: 'base', placement: AttachedPlacement.below),
        _row('base'),
        _row('over', attachedTo: 'base'),
        _row('other'),
      ];
      expect(layerDragRun(stack, const LayerId('base')), (
        start: 0,
        endExclusive: 3,
      ));
      expect(layerDragRun(stack, const LayerId('over')), (
        start: 2,
        endExclusive: 3,
      ));
    });

    test('a base between two chosen rows takes its group, and a folder its '
        'subtree, past the one chosen last', () {
      final stack = [
        _row('p'),
        _row('m', folderId: 'F'),
        _row('base', folderId: 'F'),
        _row('over', attachedTo: 'base', folderId: 'F'),
        _row('outer', attachedTo: 'base', folderId: 'F'),
        _row('F', kind: LayerKind.folder),
        _row('q'),
      ];
      expect(
        layerDragRun(
          stack,
          const LayerId('p'),
          alsoMoving: {const LayerId('p'), const LayerId('over')},
        ),
        (start: 0, endExclusive: 5),
      );
      expect(
        layerDragRun(
          stack,
          const LayerId('q'),
          alsoMoving: {const LayerId('q'), const LayerId('outer')},
        ),
        (start: 1, endExclusive: 7),
      );
    });
  });

  group('rows carried with one that stays in its group', () {
    final stack = [
      _row('p'),
      _row('under', attachedTo: 'B', placement: AttachedPlacement.below),
      _row('B'),
      _row('over', attachedTo: 'B'),
      _row('outer', attachedTo: 'B'),
      _row('q'),
      _row('r'),
    ];
    LayerDropPlan? drop(String held, String beside, int at) => resolveLayerDrop(
      stack: stack,
      movingId: LayerId(held),
      insertAt: at,
      alsoMoving: {LayerId(held), LayerId(beside)},
    );
    List<String> mounted(LayerDropPlan? plan) => [
      for (final mount in plan!.attach.mounts)
        '${mount.layerId}>${mount.baseId}:${mount.placement.name}',
    ];

    test('🎯between two rows of it they ride too, whoever is held, and the one '
        'that rode is not mounted again', () {
      for (final (held, beside) in [('outer', 'q'), ('q', 'outer')]) {
        final plan = drop(held, beside, 3);
        expect(_ids(plan!.order), ['p', 'under', 'B', 'outer', 'q', 'over', 'r']);
        expect(mounted(plan), ['q>B:above']);
        expect(plan.attach.detachIds, isEmpty);
        expect(plan.attach.sideChanges, isEmpty);
      }
    });

    test('carried to its other side, the one that rode turns to it', () {
      final plan = drop('outer', 'q', 2);
      expect(_ids(plan!.order), ['p', 'under', 'outer', 'q', 'B', 'over', 'r']);
      expect(mounted(plan), ['q>B:below']);
      expect(
        [for (final change in plan.attach.sideChanges) change.layerId.value],
        ['outer'],
      );
    });

    test('🎯at its edge, what stands between it and the one that stays rides '
        'too', () {
      for (final (held, beside) in [('p', 'under'), ('under', 'p')]) {
        final plan = drop(held, beside, 5);
        expect(_ids(plan!.order), ['B', 'over', 'outer', 'p', 'under', 'q', 'r']);
        expect(mounted(plan), ['p>B:above']);
      }
    });

    test('⛔put down where they stood, the other joins nothing', () {
      for (final (held, beside, at) in [
        ('p', 'under', 0),
        ('under', 'p', 0),
        ('q', 'outer', 6),
        ('outer', 'q', 6),
      ]) {
        expect(drop(held, beside, at), isNull, reason: held);
      }
    });

    test('an empty folder that rides moves in its group, mounted no more', () {
      final plan = resolveLayerDrop(
        stack: [
          _row('B'),
          _row('F', kind: LayerKind.folder, attachedTo: 'B'),
          _row('over', attachedTo: 'B'),
        ],
        movingId: const LayerId('F'),
        insertAt: 3,
      );
      expect(_ids(plan!.order), ['B', 'over', 'F']);
      expect(mounted(plan), isEmpty);
    });

    test('⛔let go ON the base it rides, one of a conte leaves it to the gap, '
        'whatever folder it comes out of', () {
      final conte = [
        _row('C', kind: LayerKind.storyboard),
        _row('c', kind: LayerKind.storyboard, attachedTo: 'C', folderId: 'F'),
        _row('F', kind: LayerKind.folder),
        _row('d', kind: LayerKind.storyboard, attachedTo: 'C'),
      ];
      for (final held in ['c', 'd']) {
        expect(
          resolveLayerDropOnRow(
            stack: conte,
            movingId: LayerId(held),
            targetId: const LayerId('C'),
          ),
          isNull,
          reason: held,
        );
      }
    });

    test('⛔and what stands past that one rides nothing', () {
      // Put down where they stood, the other leaves its folder and no more.
      final plan = resolveLayerDrop(
        stack: [
          _row('B'),
          _row('outer', attachedTo: 'B'),
          _row('q', folderId: 'F'),
          _row('m', folderId: 'F'),
          _row('F', kind: LayerKind.folder),
        ],
        movingId: const LayerId('outer'),
        insertAt: 1,
        alsoMoving: {const LayerId('outer'), const LayerId('q')},
      );
      expect(_ids(plan!.order), ['B', 'outer', 'q', 'm', 'F']);
      expect(plan.folderIds, {const LayerId('q'): null});
      expect(mounted(plan), isEmpty);
      expect(plan.attach.detachIds, isEmpty);
    });

    test('⛔no landing where one of them may ride nothing', () {
      final withBase = [
        _row('B'),
        _row('over', attachedTo: 'B'),
        _row('outer', attachedTo: 'B'),
        _row('C'),
        _row('c', attachedTo: 'C'),
      ];
      expect(
        resolveLayerDrop(
          stack: withBase,
          movingId: const LayerId('outer'),
          insertAt: 1,
          alsoMoving: {const LayerId('outer'), const LayerId('C')},
        ),
        isNull,
      );
    });
  });

  group('which way the surface runs is inferred, not declared', () {
    final stack = [_row('a'), _row('b'), _row('c')];

    test('the horizontal rail renders the stack reversed', () {
      final rows = horizontalLayerDisplayOrder(stack); // c, b, a
      expect([for (final row in rows) row.id.value], ['c', 'b', 'a']);
      // Every gap, top of the list → bottom.
      expect(
        [
          for (var slot = 0; slot <= rows.length; slot += 1)
            modelInsertionForSlot(stack: stack, displayRows: rows, slot: slot),
        ],
        [3, 2, 1, 0],
      );
    });

    test('the sheet renders it raw', () {
      final rows = xsheetLayerDisplayOrder(stack); // a, b, c
      expect(
        [
          for (var slot = 0; slot <= rows.length; slot += 1)
            modelInsertionForSlot(stack: stack, displayRows: rows, slot: slot),
        ],
        [0, 1, 2, 3],
      );
    });

    test('a caret among rows this stack does not own answers null', () {
      final foreign = [_row('se1', kind: LayerKind.se)];
      expect(
        modelInsertionForSlot(stack: stack, displayRows: foreign, slot: 0),
        isNull,
      );
    });

    // 🗣️F-372 ② (검증 2026-10-23): the track's rows stand between the cut's
    // on screen and nowhere in its stack, so a line on either side of them
    // named one seat — and the row is drawn on one side only.
    test('beside another owner\'s rows a line names its seat only where the '
        'seat\'s own rows are', () {
      final cut = [
        _row('a'),
        _row('b'),
        _row('d', kind: LayerKind.instruction),
        _row('cam', kind: LayerKind.camera),
      ];
      final film = [
        ...cut,
        _row('tr', kind: LayerKind.transition),
        _row('s1', kind: LayerKind.se),
        _row('s2', kind: LayerKind.se),
      ];
      List<int?> seats(List<Layer> rows) => [
        for (var slot = 0; slot <= rows.length; slot += 1)
          modelInsertionForSlot(stack: cut, displayRows: rows, slot: slot),
      ];

      // cam · tr · d · s2 · s1 · b · a
      expect(seats(horizontalLayerDisplayOrder(film)), [
        4,
        null, // over the transition row: a Direction row lands under it
        3,
        null, // over the SE rows: a drawing row lands under them
        null,
        2,
        1,
        0,
      ]);
      // a · b · s1 · s2 · d · tr · cam
      expect(seats(xsheetLayerDisplayOrder(film)), [
        0,
        1,
        2,
        null,
        null,
        3,
        null,
        4,
      ]);
    });
  });

  group('where the run lands', () {
    test('a plain move rewrites the order and touches no membership', () {
      final stack = [_row('a'), _row('b'), _row('c')];
      final plan = resolveLayerDrop(
        stack: stack,
        movingId: const LayerId('a'),
        insertAt: 3,
      )!;
      expect(_ids(plan.order), ['b', 'c', 'a']);
      expect(plan.folderIds, isEmpty);
      expect(plan.joinedFolderId, isNull);
    });

    test('dropping between a folder\'s members JOINS the folder', () {
      final stack = [
        _row('loose'),
        _row('m1', folderId: 'F'),
        _row('m2', folderId: 'F'),
        _row('F', kind: LayerKind.folder),
      ];
      final plan = resolveLayerDrop(
        stack: stack,
        movingId: const LayerId('loose'),
        insertAt: 2,
      )!;
      expect(_ids(plan.order), ['m1', 'loose', 'm2', 'F']);
      expect(plan.folderIds, {const LayerId('loose'): const LayerId('F')});
      expect(plan.joinedFolderId, const LayerId('F'));
    });

    test('dropping above the folder ROW leaves the folder', () {
      final stack = [
        _row('m1', folderId: 'F'),
        _row('m2', folderId: 'F'),
        _row('F', kind: LayerKind.folder),
        _row('top'),
      ];
      final plan = resolveLayerDrop(
        stack: stack,
        movingId: const LayerId('m1'),
        insertAt: 4,
      )!;
      expect(_ids(plan.order), ['m2', 'F', 'top', 'm1']);
      expect(plan.folderIds, {const LayerId('m1'): null});
      expect(plan.joinedFolderId, isNull);
    });

    test('a folder travels whole, and only IT changes hands', () {
      final stack = [
        _row('bottom'),
        _row('m1', folderId: 'F'),
        _row('F', kind: LayerKind.folder),
        _row('o1', folderId: 'OUTER'),
        _row('OUTER', kind: LayerKind.folder),
      ];
      final plan = resolveLayerDrop(
        stack: stack,
        movingId: const LayerId('F'),
        insertAt: 4,
      )!;
      expect(_ids(plan.order), ['bottom', 'o1', 'm1', 'F', 'OUTER']);
      // The member kept pointing at the folder that carried it.
      expect(plan.folderIds, {const LayerId('F'): const LayerId('OUTER')});
      expect(plan.joinedFolderId, const LayerId('OUTER'));
    });
  });

  group('what the drop may not do', () {
    test('a slot inside the run itself is a no-op, not a move', () {
      final stack = [
        _row('m1', folderId: 'F'),
        _row('m2', folderId: 'F'),
        _row('F', kind: LayerKind.folder),
      ];
      expect(
        resolveLayerDrop(
          stack: stack,
          movingId: const LayerId('F'),
          insertAt: 2,
        ),
        isNull,
      );
    });

    test('it cannot cross a SECTION — the display would spring it back', () {
      final stack = [
        _row('draw'),
        _row('se', kind: LayerKind.se),
        _row('cam', kind: LayerKind.camera),
      ];
      expect(
        resolveLayerDrop(
          stack: stack,
          movingId: const LayerId('draw'),
          insertAt: 3,
        ),
        isNull,
        reason: 'the drawing row would land in the camera section',
      );
      expect(
        resolveLayerDrop(
          stack: stack,
          movingId: const LayerId('cam'),
          insertAt: 0,
        ),
        isNull,
      );
    });

    test('a row that cannot join a group may not land INSIDE one either — '
        'the group is unsplittable', () {
      // 'F' sits clear of the group on purpose: since ④ a row's own two gaps
      // are not landings, so a mover parked on the edge it is meant to prove
      // reachable would answer null for a reason that has nothing to do with
      // the group.
      final stack = [
        _row('under'),
        _row('base'),
        _row('over', attachedTo: 'base'),
        _row('spare'),
        _row('F', kind: LayerKind.folder),
        _row('se', kind: LayerKind.se),
      ];
      expect(folderStructureProblem(stack), isNull, reason: 'fixture is sound');
      // ↩️**IT USED TO SAY 「A FOLDER CANNOT BE SOMEBODY'S ATTACH ROW」** and
      // refused this slot. 🗣️유저 2026-09-18 (F-139) named this landing
      // too: 「폴더를 드래그로 다른 레이어에 어태치장착할수없게됨. **어태치로
      // 사이에 넣는것도**」. An empty folder joining the group EXTENDS the
      // run rather than cutting it, which is what the old rule was
      // protecting.
      expect(
        resolveLayerDrop(
          stack: stack,
          movingId: const LayerId('F'),
          insertAt: 2,
        ),
        isNotNull,
        reason: '빈 폴더는 그룹 안으로 들어간다 — 규칙은 하나다',
      );
      // ⛔The protection itself is untouched: an SE row still cannot join,
      // and the slot inside the group is where that is refused.
      expect(
        resolveLayerDrop(
          stack: stack,
          movingId: const LayerId('se'),
          insertAt: 2,
        ),
        isNull,
        reason: 'the group stays unsplittable for a row that cannot ride',
      );
      // Its outer edges stay open: "next to the group" is always reachable.
      expect(
        resolveLayerDrop(
          stack: stack,
          movingId: const LayerId('F'),
          insertAt: 3,
        ),
        isNotNull,
      );
      expect(
        resolveLayerDrop(
          stack: stack,
          movingId: const LayerId('F'),
          insertAt: 1,
        ),
        isNotNull,
      );
    });
  });

  // ---------------------------------------------------------------------
  // P3: the drop MAKES and BREAKS attach relationships.
  // ---------------------------------------------------------------------

  group('a drop strictly INSIDE a group mounts', () {
    List<Layer> groupStack() => [
      _row('bottom'),
      _row('base'),
      _row('over', attachedTo: 'base'),
      _row('top'),
    ];

    test('above the base when the slot is above it', () {
      final plan = resolveLayerDrop(
        stack: groupStack(),
        movingId: const LayerId('top'),
        insertAt: 2, // between base and over
      )!;
      expect(plan.attach.mounts.firstOrNull, (
        layerId: const LayerId('top'),
        baseId: const LayerId('base'),
        placement: AttachedPlacement.above,
      ));
      expect(plan.attach.detachIds, isEmpty);
      expect(_ids(plan.order), ['bottom', 'base', 'top', 'over']);
    });

    test('below the base when the slot is below it', () {
      final stack = [
        _row('bottom'),
        _row('under', attachedTo: 'base', placement: AttachedPlacement.below),
        _row('base'),
        _row('top'),
      ];
      final plan = resolveLayerDrop(
        stack: stack,
        movingId: const LayerId('top'),
        insertAt: 2, // between under and base
      )!;
      expect(plan.attach.mounts.firstOrNull?.placement, AttachedPlacement.below);
    });

    test('NOT at the group\'s outer edges — passing above or below a group '
        'commits nothing', () {
      for (final slot in [1, 3]) {
        final plan = resolveLayerDrop(
          stack: groupStack(),
          movingId: const LayerId('top'),
          insertAt: slot,
        );
        expect(
          plan?.attach.mounts.firstOrNull,
          isNull,
          reason: 'slot $slot touches the group but is not inside it',
        );
      }
    });

    test('and a bare drawing row is not a group at all — the ordinary '
        're-order over another layer stays ordinary', () {
      final stack = [_row('a'), _row('b'), _row('c')];
      for (var slot = 0; slot <= 3; slot += 1) {
        expect(
          resolveLayerDrop(
            stack: stack,
            movingId: const LayerId('c'),
            insertAt: slot,
          )?.attach.mounts.firstOrNull,
          isNull,
          reason: 'slot $slot',
        );
      }
    });

    test('landing among a 공정 ORGANIZER\'s members mounts on THAT group\'s '
        'base and joins the folder', () {
      final stack = [
        _row('base'),
        _row('a1', attachedTo: 'base', folderId: 'ORG'),
        _row('ORG', kind: LayerKind.folder),
        _row('loose'),
      ];
      expect(folderStructureProblem(stack), isNull, reason: 'fixture is sound');
      final plan = resolveLayerDrop(
        stack: stack,
        movingId: const LayerId('loose'),
        insertAt: 2,
      )!;
      expect(plan.attach.mounts.firstOrNull?.baseId, const LayerId('base'));
      expect(plan.folderIds, {const LayerId('loose'): const LayerId('ORG')});
    });
  });

  group('leaving a group detaches', () {
    test('an attach row dragged clear of its group', () {
      final stack = [
        _row('base'),
        _row('over', attachedTo: 'base'),
        _row('one'),
        _row('two'),
      ];
      final plan = resolveLayerDrop(
        stack: stack,
        movingId: const LayerId('over'),
        insertAt: 4,
      )!;
      expect(plan.attach.detachIds, {const LayerId('over')});
      expect(plan.attach.mounts.firstOrNull, isNull);
    });

    test('but re-ordering INSIDE the group does not — either direction, and '
        'crossing the base flips the side instead', () {
      final stack = [
        _row('base'),
        _row('a1', attachedTo: 'base'),
        _row('a2', attachedTo: 'base'),
        _row('top'),
      ];
      // The topmost attach row nudged one place up: still the group's.
      final up = resolveLayerDrop(
        stack: stack,
        movingId: const LayerId('a1'),
        insertAt: 3,
      )!;
      expect(up.attach.detachIds, isEmpty);
      expect(_ids(up.order), ['base', 'a2', 'a1', 'top']);
      // And one place down, past the base: attached still, other side.
      final down = resolveLayerDrop(
        stack: stack,
        movingId: const LayerId('a1'),
        insertAt: 0,
      )!;
      expect(down.attach.detachIds, isEmpty);
      expect(_ids(down.order), ['a1', 'base', 'a2', 'top']);
    });
    test('and at the boundary the POINTER picks the half — inside keeps the '
        'attach, the row past it lets go', () {
      // F-31② (user, 2026-08-29): 「영역을 반으로 나눠서 어태치 안쪽이면
      // 어태치 유지한 채로 외곽에 두는 로직, 바깥쪽이면 어태치 해제하는
      // 로직」. Both drops land on the SAME gap — only the half differs.
      final stack = [
        _row('under'),
        _row('base'),
        _row('a1', attachedTo: 'base'),
        _row('a2', attachedTo: 'base'),
        _row('top'),
      ];
      final inside = resolveLayerDrop(
        stack: stack,
        movingId: const LayerId('a1'),
        insertAt: 4,
        pointer: const PointerInRow(LayerId('a2')),
      )!;
      expect(inside.attach.detachIds, isEmpty);
      expect(_ids(inside.order), ['under', 'base', 'a2', 'a1', 'top']);
      final outside = resolveLayerDrop(
        stack: stack,
        movingId: const LayerId('a1'),
        insertAt: 4,
        pointer: const PointerInRow(LayerId('top')),
      )!;
      expect(outside.attach.detachIds, {const LayerId('a1')});
      expect(_ids(outside.order), ['under', 'base', 'a2', 'a1', 'top']);
    });

    test('the pointer only splits the boundary — well inside the group it '
        'cannot detach, and well outside it cannot hold on', () {
      final stack = [
        _row('under'),
        _row('base'),
        _row('a1', attachedTo: 'base'),
        _row('a2', attachedTo: 'base'),
        _row('a3', attachedTo: 'base'),
        _row('top'),
        _row('far'),
      ];
      // Between two riders: both neighbours are the group's, so there is no
      // half to pick and the pointer has nothing to say.
      final within = resolveLayerDrop(
        stack: stack,
        movingId: const LayerId('a1'),
        insertAt: 4,
        pointer: const PointerInRow(LayerId('far')),
      )!;
      expect(within.attach.detachIds, isEmpty);
      expect(_ids(within.order), [
        'under',
        'base',
        'a2',
        'a1',
        'a3',
        'top',
        'far',
      ]);
      // And a landing clear of the group detaches even with the pointer
      // pointing back into it — the gap has already left.
      final beyond = resolveLayerDrop(
        stack: stack,
        movingId: const LayerId('a1'),
        insertAt: 6,
        pointer: const PointerInRow(LayerId('a2')),
      )!;
      expect(beyond.attach.detachIds, {const LayerId('a1')});
    });


    test('a LONE attach row can cross its base and stay attached — the base '
        'still reads as a base while its only rider is in the air', () {
      final stack = [_row('base'), _row('over', attachedTo: 'base')];
      final plan = resolveLayerDrop(
        stack: stack,
        movingId: const LayerId('over'),
        insertAt: 0,
      )!;
      expect(plan.attach.detachIds, isEmpty);
      expect(_ids(plan.order), ['over', 'base']);
    });

    test('an ORGANIZER folder carried out of the group detaches its MEMBERS, '
        'and carried within it does not', () {
      final stack = [
        _row('base'),
        _row('a1', attachedTo: 'base', folderId: 'ORG'),
        _row('ORG', kind: LayerKind.folder),
        _row('one'),
        _row('two'),
      ];
      final out = resolveLayerDrop(
        stack: stack,
        movingId: const LayerId('ORG'),
        insertAt: 5,
      )!;
      expect(out.attach.detachIds, {const LayerId('a1')});
      final within = resolveLayerDrop(
        stack: stack,
        movingId: const LayerId('ORG'),
        insertAt: 0,
      )!;
      expect(within.attach.detachIds, isEmpty);
      expect(_ids(within.order), ['a1', 'ORG', 'base', 'one', 'two']);
    });

    test('a BASE dragged away carries its group, so nothing detaches', () {
      final stack = [
        _row('base'),
        _row('over', attachedTo: 'base'),
        _row('one'),
      ];
      final plan = resolveLayerDrop(
        stack: stack,
        movingId: const LayerId('base'),
        insertAt: 3,
      )!;
      expect(plan.attach.detachIds, isEmpty);
      expect(_ids(plan.order), ['one', 'base', 'over']);
    });
  });

  group('F-312 (10-08): the OUTERMOST row lets go where it stands', () {
    // 유저: 「가장 바깥에 있는 어태치레이어는 그게 적용안됨. 적용되도록하고
    // 다른 곳에서도 법 다른거있으면 통일」. Its own outer gap is a boundary
    // F-31② splits like any other: the half past the group lets go, without
    // the row having to travel one row further to be let out.
    final above = [
      _row('under'),
      _row('base'),
      _row('a1', attachedTo: 'base'),
      _row('a2', attachedTo: 'base'),
      _row('top'),
    ];

    test('the pointer past the group: let go, and nothing else moves', () {
      // Both of the row's own gaps are the one seat it stands in.
      for (final gap in [3, 4]) {
        final plan = resolveLayerDrop(
          stack: above,
          movingId: const LayerId('a2'),
          insertAt: gap,
          pointer: const PointerInRow(LayerId('top')),
        )!;
        expect(_ids(plan.order), [
          'under',
          'base',
          'a1',
          'a2',
          'top',
        ], reason: 'gap $gap');
        expect(plan.attach.detachIds, {const LayerId('a2')}, reason: '$gap');
      }
    });

    test('the pointer in the group, on the row, or nowhere changes nothing '
        '— which is no landing (④)', () {
      for (final pointer in ['a1', 'a2', null]) {
        expect(
          resolveLayerDrop(
            stack: above,
            movingId: const LayerId('a2'),
            insertAt: 4,
            pointer: pointer == null ? null : PointerInRow(LayerId(pointer)),
          ),
          isNull,
          reason: 'pointer $pointer',
        );
      }
    });

    test('and the outermost row BELOW the base the same', () {
      final below = [
        _row('under'),
        _row('u', attachedTo: 'base', placement: AttachedPlacement.below),
        _row('base'),
        _row('top'),
      ];
      final plan = resolveLayerDrop(
        stack: below,
        movingId: const LayerId('u'),
        insertAt: 1,
        pointer: const PointerInRow(LayerId('under')),
      )!;
      expect(_ids(plan.order), ['under', 'u', 'base', 'top']);
      expect(plan.attach.detachIds, {const LayerId('u')});
      expect(
        resolveLayerDrop(
          stack: below,
          movingId: const LayerId('u'),
          insertAt: 1,
          pointer: const PointerInRow(LayerId('base')),
        ),
        isNull,
      );
    });
  });

  group('F-312 (10-08): a FOLDER\'s edge splits the same way', () {
    // 「다른 곳에서도 법 다른거있으면 통일」: the line under a folder said 「out」
    // to its own members whichever half the pointer was in, so the folder's
    // bottom could not be reached from inside it at all.
    final stack = [
      _row('A'),
      _row('m1', folderId: 'F'),
      _row('m2', folderId: 'F'),
      _row('F', kind: LayerKind.folder),
      _row('top'),
    ];

    test('a member with the pointer still in the folder stays in, at the '
        'bottom', () {
      final plan = resolveLayerDrop(
        stack: stack,
        movingId: const LayerId('m2'),
        insertAt: 1,
        pointer: const PointerInRow(LayerId('m1')),
      )!;
      expect(_ids(plan.order), ['A', 'm2', 'm1', 'F', 'top']);
      expect(plan.folderIds, isEmpty);
      expect(plan.joinedFolderId, const LayerId('F'));
    });

    test('past the folder\'s rows it goes out', () {
      final plan = resolveLayerDrop(
        stack: stack,
        movingId: const LayerId('m2'),
        insertAt: 1,
        pointer: const PointerInRow(LayerId('A')),
      )!;
      expect(_ids(plan.order), ['A', 'm2', 'm1', 'F', 'top']);
      expect(plan.folderIds, {const LayerId('m2'): null});
    });

    test('the bottom member goes out where it stands; from inside, nothing '
        'changes and nothing lands', () {
      final out = resolveLayerDrop(
        stack: stack,
        movingId: const LayerId('m1'),
        insertAt: 1,
        pointer: const PointerInRow(LayerId('A')),
      )!;
      expect(_ids(out.order), ['A', 'm1', 'm2', 'F', 'top']);
      expect(out.folderIds, {const LayerId('m1'): null});
      // The folder's own ROW is the folder's too.
      for (final pointer in ['m1', 'm2', 'F']) {
        expect(
          resolveLayerDrop(
            stack: stack,
            movingId: const LayerId('m1'),
            insertAt: 1,
            pointer: PointerInRow(LayerId(pointer)),
          ),
          isNull,
          reason: pointer,
        );
      }
    });

    test('a row from OUTSIDE is beside the folder on that line, wherever the '
        'pointer is — the folder row is the way in', () {
      final plan = resolveLayerDrop(
        stack: stack,
        movingId: const LayerId('top'),
        insertAt: 1,
        pointer: const PointerInRow(LayerId('m1')),
      )!;
      expect(_ids(plan.order), ['A', 'top', 'm1', 'm2', 'F']);
      expect(plan.folderIds, isEmpty);
      expect(plan.joinedFolderId, isNull);
    });

    test('over the folder ROW the only meaning is out: in its half there is '
        'no landing, since a member cannot sit above its folder', () {
      final out = resolveLayerDrop(
        stack: stack,
        movingId: const LayerId('m1'),
        insertAt: 4,
        pointer: const PointerInRow(LayerId('top')),
      )!;
      expect(_ids(out.order), ['A', 'm2', 'F', 'm1', 'top']);
      expect(out.folderIds, {const LayerId('m1'): null});
      expect(
        resolveLayerDrop(
          stack: stack,
          movingId: const LayerId('m1'),
          insertAt: 4,
          pointer: const PointerInRow(LayerId('F')),
        ),
        isNull,
      );
    });

    test('with no pointer the line under the folder is what it was: out', () {
      final plan = resolveLayerDrop(
        stack: stack,
        movingId: const LayerId('m2'),
        insertAt: 1,
      )!;
      expect(plan.folderIds, {const LayerId('m2'): null});
    });
  });

  group('🚨F-393: past a group is any row not its own, and no row at all', () {
    // 검증 2026-11-16: a rider under a track's SE row (on the rail, in no
    // cut), a rider at the end of the list, and a folder's top member
    // under that SE row stayed where they were let go of — a row missing
    // from the stack was read as one the drag carries, and past the end as
    // no pointer.
    const outside = [PointerInRow(LayerId('se')), PointerPastTheRows()];
    String said(RowPointer? pointer) => switch (pointer) {
      null => 'no pointer',
      PointerInRow(:final layerId) => 'in ${layerId.value}',
      PointerPastTheRows() => 'past the rows',
    };

    test('the outermost rider above lets go on its own outer line', () {
      final stack = [_row('base'), _row('over', attachedTo: 'base')];
      for (final pointer in outside) {
        final plan = resolveLayerDrop(
          stack: stack,
          movingId: const LayerId('over'),
          insertAt: 2,
          pointer: pointer,
        );
        expect(plan?.attach.detachIds, {
          const LayerId('over'),
        }, reason: said(pointer));
        expect(_ids(plan!.order), ['base', 'over']);
      }
      // The row the drag carries, the group's own, and no pointer at all
      // keep it — so nothing changes, and nothing lands.
      for (final pointer in [
        const PointerInRow(LayerId('over')),
        const PointerInRow(LayerId('base')),
        null,
      ]) {
        expect(
          resolveLayerDrop(
            stack: stack,
            movingId: const LayerId('over'),
            insertAt: 2,
            pointer: pointer,
          ),
          isNull,
          reason: said(pointer),
        );
      }
    });

    test('and so does the outermost rider below', () {
      final stack = [
        _row('under', attachedTo: 'base', placement: AttachedPlacement.below),
        _row('base'),
      ];
      for (final pointer in outside) {
        final plan = resolveLayerDrop(
          stack: stack,
          movingId: const LayerId('under'),
          insertAt: 0,
          pointer: pointer,
        );
        expect(plan?.attach.detachIds, {
          const LayerId('under'),
        }, reason: said(pointer));
      }
    });

    test('a folder\'s top member goes out on the line above its folder', () {
      final stack = [
        _row('m1', folderId: 'F'),
        _row('m2', folderId: 'F'),
        _row('F', kind: LayerKind.folder),
      ];
      for (final pointer in outside) {
        final plan = resolveLayerDrop(
          stack: stack,
          movingId: const LayerId('m2'),
          insertAt: 3,
          pointer: pointer,
        );
        expect(plan?.folderIds, {
          const LayerId('m2'): null,
        }, reason: said(pointer));
        expect(_ids(plan!.order), ['m1', 'F', 'm2']);
      }
      expect(
        resolveLayerDrop(
          stack: stack,
          movingId: const LayerId('m2'),
          insertAt: 3,
          pointer: const PointerInRow(LayerId('F')),
        ),
        isNull,
        reason: 'in the folder row\'s half it stays in, and a member cannot '
            'sit above its folder',
      );
    });
  });

  group('every slot at once', () {
    // A group with a rider on each side, and an ordinary row on each side of
    // it. Sweeping EVERY slot is the only way to see the answer table whole:
    // the P2b defect was an asymmetry that showed up in one direction only,
    // and hand-picked slots are how it survived.
    List<Layer> stack() => [
      _row('x'),
      _row('u', attachedTo: 'base', placement: AttachedPlacement.below),
      _row('base'),
      _row('o', attachedTo: 'base'),
      _row('y'),
    ];

    /// One letter per slot: `A`/`B` mount above/below, `a`/`b` a side change
    /// on a row that stays, `D` detach, `.` a plain move, `X` refused.
    String sweep(String movingId) {
      final out = StringBuffer();
      for (var slot = 0; slot <= stack().length; slot += 1) {
        final plan = resolveLayerDrop(
          stack: stack(),
          movingId: LayerId(movingId),
          insertAt: slot,
        );
        if (plan == null) {
          out.write('X');
          continue;
        }
        final mount = plan.attach.mounts.firstOrNull;
        final side = plan.attach.sideChanges.firstOrNull;
        if (mount != null) {
          out.write(mount.placement == AttachedPlacement.above ? 'A' : 'B');
        } else if (plan.attach.detachIds.isNotEmpty) {
          out.write('D');
        } else if (side != null) {
          out.write(side.placement == AttachedPlacement.above ? 'a' : 'b');
        } else {
          out.write('.');
        }
      }
      return out.toString();
    }

    test('a plain row mounts only in the two INNER slots, and never lands '
        'on its own two gaps', () {
      // slots:      0    1    2    3    4    5
      // rows:     x    u    base o    y
      //
      // ④: a row owns the gap above it AND the gap below it, and neither is
      // a landing — the X pair in each sweep is the moving row itself. It
      // used to read '.' there: a plan whose order was the order it started
      // with, which is what drew a caret the instant a drag began.
      expect(sweep('y'), '..BAXX');
      expect(sweep('x'), 'XXBA..');
    });

    test('an attach row stays while it touches the group, and says which '
        'side it is on', () {
      // 'o' rides ABOVE. The group's run starts at 'u', so slot 1 is the
      // group's bottom EDGE — an attach row keeps its base there and simply
      // changes sides; only slots 0 and 5 are clear of the group.
      expect(sweep('o'), 'DbbXXD');
      // 'u' rides BELOW and its own gaps are slots 1/2 — crossing the base
      // makes it an above row.
      expect(sweep('u'), 'DXXaaD');
    });

    String sweepRefusals(List<Layer> rows, String movingId) => [
      for (var slot = 0; slot <= rows.length; slot += 1)
        if (resolveLayerDrop(
              stack: rows,
              movingId: LayerId(movingId),
              insertAt: slot,
            ) ==
            null)
          'X'
        else
          '.',
    ].join();

    test('🆕an EMPTY folder reaches the inner slots too — 유저: 「어태치로 '
        '사이에 넣는것도」', () {
      final withFolder = [...stack(), _row('F', kind: LayerKind.folder)];
      // ↩️It read '..XX.XX' until F-139: the two inner slots were X because
      // 「a folder cannot be somebody's attach row」. That rule was nobody's
      // order — ⑦ (2026-08-12) said 「폴더도 드래그 드롭으로 어태치 장착
      // 가능(**동일 규칙**)」 and named ONE exception, which was lifted on
      // 2026-08-29.
      //
      // The folder sits LAST, so the final pair is its own two gaps — X for
      // ④'s reason, not because a folder is refused there.
      expect(sweepRefusals(withFolder, 'F'), '.....XX');
    });

    test('⛔a row that cannot ride anything is still refused in the inner '
        'slots, never silently split', () {
      // The protection F-139 did NOT touch. ⚠️A STORYBOARD row, because it
      // is the one kind that re-orders in the cut and still cannot ride a
      // base — a cut holds exactly one, so it can never be somebody's
      // attach row ([canMountLayerOnBase]'s singleton clause). 🧪An SE,
      // camera or instruction row answers X at every slot: they are section
      // rows and cannot land here at all, so they would prove nothing about
      // the group.
      final withBoard = [...stack(), _row('B', kind: LayerKind.storyboard)];
      expect(sweepRefusals(withBoard, 'B'), '..XX.XX');
    });
  });

  group('the MENU detach\'s landing', () {
    test('is nothing when the row is already the outermost on its side', () {
      final stack = [
        _row('base'),
        _row('a1', attachedTo: 'base'),
        _row('a2', attachedTo: 'base'),
      ];
      expect(detachLandingIndex(stack, const LayerId('a2')), isNull);
      // a1 is buried INSIDE the run: leaving it there would cut the group.
      expect(detachLandingIndex(stack, const LayerId('a1')), 3);
    });

    test('is the group\'s edge on the row\'s own side', () {
      final stack = [
        _row('under', attachedTo: 'base', placement: AttachedPlacement.below),
        _row('base'),
        _row('a1', attachedTo: 'base'),
      ];
      expect(detachLandingIndex(stack, const LayerId('under')), isNull);
      final buried = [
        _row('u2', attachedTo: 'base', placement: AttachedPlacement.below),
        _row('u1', attachedTo: 'base', placement: AttachedPlacement.below),
        _row('base'),
      ];
      expect(detachLandingIndex(buried, const LayerId('u1')), 0);
    });

    test('always moves a row out of a 공정 ORGANIZER, even the outermost one '
        '— the folder\'s purity is the second reason to step', () {
      final stack = [
        _row('base'),
        _row('a1', attachedTo: 'base', folderId: 'ORG'),
        _row('ORG', kind: LayerKind.folder),
      ];
      expect(detachLandingIndex(stack, const LayerId('a1')), 3);
    });

    test('is nothing for a row that rides nothing, or whose base is gone', () {
      final stack = [_row('a'), _row('b', attachedTo: 'gone')];
      expect(detachLandingIndex(stack, const LayerId('a')), isNull);
      expect(detachLandingIndex(stack, const LayerId('b')), isNull);
    });
  });

  group('SE rows are a flat permutation', () {
    test('a move rewrites the track list', () {
      final se = [
        _row('s1', kind: LayerKind.se),
        _row('s2', kind: LayerKind.se),
        _row('s3', kind: LayerKind.se),
      ];
      final rows = horizontalLayerDisplayOrder(se); // s3, s2, s1
      final order = resolveTrackSeDrop(
        seLayers: se,
        displayRows: rows,
        movingId: const LayerId('s1'),
        slot: 0,
      )!;
      expect(_ids(order), ['s2', 's3', 's1']);
    });

    test('landing back where it started is not a move', () {
      final se = [
        _row('s1', kind: LayerKind.se),
        _row('s2', kind: LayerKind.se),
      ];
      final rows = horizontalLayerDisplayOrder(se); // s2, s1
      expect(
        resolveTrackSeDrop(
          seLayers: se,
          displayRows: rows,
          movingId: const LayerId('s1'),
          slot: 2,
        ),
        isNull,
      );
    });

    /// 🚨A5-3 (유저 2026-08-22) — **THE TIMELINE'S REAL DISPLAY LIST.**
    ///
    /// > 「se레이어가 **2개 있을경우 se행끼리 순서바꾸기가 안됐음** … 레이어
    /// > 2개일땐 그냥 안되고 **3개일땐 2번째 레이어가 드래그가 안 되고 1번
    /// > 3번은 됨.** 뭔가 이상한 규칙이 있는듯」
    ///
    /// ⚠️Every test above hands in an SE-ONLY list, which is what the
    /// STORYBOARD's rail does — and it works there. The timeline composes
    /// the whole film (camera, then se, then drawing, each section
    /// reversed), so the SE block sits in the MIDDLE and both ends of the
    /// list fall outside the stack. That is the only shape that failed, and
    /// nothing covered it, so the panel was broken while this file was green.
    group('…through the composed list the timeline actually renders', () {
      /// What the layer controller composes and the display adapter
      /// reverses: the cut's layers, then the track's SE clones.
      List<Layer> composed(List<Layer> se) => horizontalLayerDisplayOrder([
        _row('draw-1'),
        _row('draw-2'),
        _row('cam-1', kind: LayerKind.camera),
        ...se,
      ]);

      /// [slot] counted from the TOP of the SE block, which is where the
      /// track's last SE row renders.
      List<String>? move(List<Layer> se, String movingId, int slot) {
        final rows = composed(se);
        final top = rows.indexWhere((row) => row.id == se.last.id);
        final order = resolveTrackSeDrop(
          seLayers: se,
          displayRows: rows,
          movingId: LayerId(movingId),
          slot: top + slot,
        );
        return order == null ? null : _ids(order);
      }

      test('the premise: the SE block really is in the middle', () {
        final se = [
          _row('s1', kind: LayerKind.se),
          _row('s2', kind: LayerKind.se),
        ];
        final rows = composed(se);
        expect(rows.first.id.value, isNot(startsWith('s')));
        expect(rows.last.id.value, isNot(startsWith('s')));
      });

      test('TWO SE rows can trade places — every landing used to collapse '
          'onto one seat and the guard refused both', () {
        final se = [
          _row('s1', kind: LayerKind.se),
          _row('s2', kind: LayerKind.se),
        ];
        expect(move(se, 's1', 0), ['s2', 's1']);
        expect(move(se, 's2', 2), ['s2', 's1']);
      });

      test('and with THREE the MIDDLE one moves like the others', () {
        final se = [
          _row('s1', kind: LayerKind.se),
          _row('s2', kind: LayerKind.se),
          _row('s3', kind: LayerKind.se),
        ];
        expect(
          move(se, 's2', 0),
          ['s1', 's3', 's2'],
          reason: 's2 to the top of the block — the reachable set used to be '
              '{1, 2}, and both of those are s2\'s own seat',
        );
        expect(move(se, 's2', 3), ['s2', 's1', 's3']);
      });

      test('a landing on its own seat is still refused', () {
        final se = [
          _row('s1', kind: LayerKind.se),
          _row('s2', kind: LayerKind.se),
          _row('s3', kind: LayerKind.se),
        ];
        expect(move(se, 's3', 0), isNull, reason: 's3 already renders first');
        expect(move(se, 's1', 3), isNull, reason: 's1 already renders last');
      });
    });
  });

  // R5 #15. A caret lives BETWEEN rows, and two intents have no gap to
  // live in: the inside of a folder with no members, and the first rider
  // on a base with no group. Both are "put the thing ON the thing", and
  // what the target IS decides which answer you get.
  group('dropping ON a row', () {
    Layer folder(String id, {String? parent}) =>
        createFolderLayer(id: LayerId(id), name: id).copyWith(
          folderId: parent == null ? null : LayerId(parent),
        );

    test('an EMPTY folder can be filled — the case a gap cannot reach', () {
      final stack = [_row('a'), _row('b'), folder('f')];
      final plan = resolveLayerDropOnRow(
        stack: stack,
        movingId: const LayerId('a'),
        targetId: const LayerId('f'),
      );

      expect(plan, isNotNull);
      expect(plan!.joinedFolderId, const LayerId('f'));
      expect(plan.folderIds, {const LayerId('a'): const LayerId('f')});
      // The folder invariant survives: members first, folder directly above.
      expect(_ids(plan.order), ['b', 'a', 'f']);
    });

    test('a folder with members takes the new row at the TOP of them', () {
      final stack = [
        _row('a'),
        _row('m', folderId: 'f'),
        folder('f'),
        _row('z'),
      ];
      final plan = resolveLayerDropOnRow(
        stack: stack,
        movingId: const LayerId('z'),
        targetId: const LayerId('f'),
      );

      expect(plan, isNotNull);
      expect(_ids(plan!.order), ['a', 'm', 'z', 'f']);
      expect(plan.folderIds, {const LayerId('z'): const LayerId('f')});
    });

    test('a folder dropped on ITS OWN member is refused — that is a cycle, '
        'and the run carries the member anyway', () {
      final stack = [_row('m', folderId: 'f'), folder('f'), _row('z')];
      expect(
        resolveLayerDropOnRow(
          stack: stack,
          movingId: const LayerId('f'),
          targetId: const LayerId('m'),
        ),
        isNull,
      );
      expect(
        resolveLayerDropOnRow(
          stack: stack,
          movingId: const LayerId('f'),
          targetId: const LayerId('f'),
        ),
        isNull,
      );
    });

    test('🎯a rider is in the folder of the row it is let go on, from under '
        'the folder too', () {
      final stack = [
        _row('n'),
        _row('m', folderId: 'f'),
        folder('f'),
        _row('b-1', folderId: 'g', attachedTo: 'b', placement: .below),
        _row('b', folderId: 'g'),
        folder('g'),
      ];
      for (final target in ['m', 'b-1', 'b']) {
        final plan = resolveLayerDropOnRow(
          stack: stack,
          movingId: const LayerId('n'),
          targetId: LayerId(target),
        )!;
        expect(plan.folderIds, {
          const LayerId('n'): stack.byId(LayerId(target))!.folderId,
        });
        expect(plan.attach.mounts.single.layerId, const LayerId('n'));
      }
    });

    test('a DRAWING row takes the dropped row as its first rider, above it',
        () {
      final stack = [_row('base'), _row('rider')];
      final plan = resolveLayerDropOnRow(
        stack: stack,
        movingId: const LayerId('rider'),
        targetId: const LayerId('base'),
      );

      expect(plan, isNotNull);
      expect(plan!.attach.mounts.firstOrNull?.layerId, const LayerId('rider'));
      expect(plan.attach.mounts.firstOrNull?.baseId, const LayerId('base'));
      expect(plan.attach.mounts.firstOrNull?.placement, AttachedPlacement.above);
      expect(_ids(plan.order), ['base', 'rider']);
    });

    test('the mount rules still apply — a row that carries riders of its own '
        'cannot become one', () {
      final stack = [
        _row('base'),
        _row('carrier'),
        _row('its-rider', attachedTo: 'carrier'),
      ];
      expect(
        resolveLayerDropOnRow(
          stack: stack,
          movingId: const LayerId('carrier'),
          targetId: const LayerId('base'),
        ),
        isNull,
        reason: 'attach does not nest, and the group is unsplittable',
      );
    });

    // ⑦ (user, 2026-08-12): 「폴더도 드래그 드롭으로 어태치 장착 가능(동일
    // 규칙). 불가능한 경우는 「어태치 폴더 안에 폴더」 구조뿐」.
    test('a folder dropped on a drawing row mounts its MEMBERS — the folder '
        'becomes that base\'s organizer', () {
      final stack = [
        _row('base'),
        _row('m1', folderId: 'f'),
        _row('m2', folderId: 'f'),
        folder('f'),
      ];
      final plan = resolveLayerDropOnRow(
        stack: stack,
        movingId: const LayerId('f'),
        targetId: const LayerId('base'),
      );

      expect(plan, isNotNull);
      // The folder itself never becomes a rider: an organizer folder IS its
      // members riding one base, so the folder follows by derivation.
      expect(
        [for (final mount in plan!.attach.mounts) mount.layerId.value],
        ['m1', 'm2'],
      );
      expect(
        plan.attach.mounts.map((mount) => mount.baseId).toSet(),
        {const LayerId('base')},
      );
      expect(
        plan.attach.mounts.map((mount) => mount.placement).toSet(),
        {AttachedPlacement.above},
        reason: '⑤: the folder came from above the base, so it rides above',
      );
    });

    test('🆕a folder carrying a FOLDER lands too — nesting is allowed', () {
      // 🪦⑦ used to exclude exactly this shape, because an organizer folder
      // was FLAT. 유저 2026-08-29 lifted it: nothing about drawing required
      // the ban, and plain folders already nest. The model reads the
      // subtree's leaves now, so a carried folder is structure and its
      // leaves are the riders.
      final stack = [
        _row('base'),
        _row('deep', folderId: 'inner'),
        folder('inner', parent: 'outer'),
        folder('outer'),
      ];
      final plan = resolveLayerDropOnRow(
        stack: stack,
        movingId: const LayerId('outer'),
        targetId: const LayerId('base'),
      );
      expect(plan, isNotNull, reason: '중첩 폴더를 든 폴더도 base 에 붙는다');
      expect(
        plan!.attach.mounts.map((m) => m.layerId),
        contains(const LayerId('deep')),
        reason: '붙는 것은 폴더가 아니라 그 안의 잎이다',
      );
    });

    /// ↩️**IT USED TO READ THE OTHER WAY** — 「an EMPTY folder has no members
    /// to mount, so it does not」. 🗣️유저 2026-09-18 (`F-139-Q1`): 「폴더에
    /// 내용물이 있으면 … 드래그드롭으로 어태치 장착되는데 **아무것도 없으면
    /// 안되. 규칙 다른거 두지않도록**」.
    ///
    /// ⛔And nobody ever ordered that refusal. The round that wrote it
    /// (`ac7a2736`) was carrying out 유저's ⑦ — 「폴더도 드래그 드롭으로
    /// 어태치 장착 가능(**동일 규칙**). 불가능한 경우는 「어태치 폴더 안에
    /// 폴더」 구조뿐」 — and that one named exception was lifted on
    /// 2026-08-29. The empty case fell out of 「a folder attaches by
    /// attaching its MEMBERS」 and was never anyone's decision.
    test('🆕an EMPTY folder attaches too — it names the base itself', () {
      final stack = [_row('base'), folder('f')];
      final plan = resolveLayerDropOnRow(
        stack: stack,
        movingId: const LayerId('f'),
        targetId: const LayerId('base'),
      );

      expect(plan, isNotNull, reason: '유저: 「규칙 다른거 두지않도록」');
      expect(
        [for (final mount in plan!.attach.mounts) mount.layerId.value],
        ['f'],
        reason:
            'a folder with leaves lets the LEAVES ride and follows by '
            'derivation — with none, there is no leaf to carry the relation, '
            'so the folder row carries it (`attachGroupBaseOf` has always '
            'read a row\'s own field before deriving one)',
      );
      expect(
        plan.attach.mounts.single.baseId,
        const LayerId('base'),
      );
    });

    /// 🗣️F-436② (유저 2026-10-21): 「여러 레이어 드래그로 한 레이어에
    /// 어태치장착 가능. 지금은 한 레이어만 드래그해야 장착가능. 그래서
    /// 여러번 드래그해야함」. ↩️This pinned a refusal (2026-09-18), chosen
    /// over mounting the held row alone and leaving the rest behind — the
    /// half-mount stays wrong: EVERY row of the selection rides.
    test('🚨a SELECTION dropped on a base mounts every row of it — not the '
        'held row alone, and not refused', () {
      final stack = [_row('base'), _row('p'), _row('q')];
      final plan = resolveLayerDropOnRow(
        stack: stack,
        movingId: const LayerId('p'),
        targetId: const LayerId('base'),
        alsoMoving: {const LayerId('p'), const LayerId('q')},
      );
      expect(plan, isNotNull, reason: '㊵: a selection travels together');
      expect(
        {for (final mount in plan!.attach.mounts) mount.layerId.value},
        {'p', 'q'},
        reason: 'mounting the held row alone would be the drop quietly '
            'doing something else',
      );
      expect(
        {for (final mount in plan.attach.mounts) mount.baseId.value},
        {'base'},
      );
      // The same drag with no selection is the ordinary one-rider case.
      expect(
        resolveLayerDropOnRow(
          stack: stack,
          movingId: const LayerId('p'),
          targetId: const LayerId('base'),
        )?.attach.mounts.single.layerId,
        const LayerId('p'),
      );
    });

    test('⛔an attach row is never a base: the folder dropped on one rides '
        'ITS base', () {
      // ↩️It read `isNull` until F-312 — dropping on a rider asked to ride
      // the rider, and the base-side gate ([canCarryAttachedLayers]) said
      // no. The gate is untouched; the question changed: ON an attach row
      // is 「join its group」, and a group has one base.
      final stack = [
        _row('base'),
        _row('rider', attachedTo: 'base'),
        folder('f'),
      ];
      final plan = resolveLayerDropOnRow(
        stack: stack,
        movingId: const LayerId('f'),
        targetId: const LayerId('rider'),
      );

      expect(plan, isNotNull);
      expect(
        [for (final mount in plan!.attach.mounts) mount.baseId.value],
        ['base'],
        reason: '⛔never the rider — the relation would chain, which is the '
            'one thing it may never do',
      );
      expect(plan.attach.mounts.single.layerId, const LayerId('f'));
    });

    test('a nested EMPTY folder is reachable too', () {
      final stack = [
        _row('a'),
        folder('inner', parent: 'outer'),
        folder('outer'),
      ];
      final plan = resolveLayerDropOnRow(
        stack: stack,
        movingId: const LayerId('a'),
        targetId: const LayerId('inner'),
      );

      expect(plan, isNotNull);
      expect(plan!.folderIds, {const LayerId('a'): const LayerId('inner')});
      expect(_ids(plan.order), ['a', 'inner', 'outer']);
    });
  });

  /// 🚨F-312 (유저 2026-10-06): 「어태치쪽에 가까우면 어태치, 아니면 사이 …
  /// 위아래 어태치레이어가 있는 곳의, 기준레이어의 사이에 두고싶은건데 해당
  /// 어태치레이어들의 기준레이어가 펼쳐져있으면 사이에 넣는거밖에 안되고
  /// **어태치의 마지막/위어태치 이렇게 두는게 안됨**. 접혀있을땐 사이에
  /// 두는게 안되고 **어태치에 넣는거밖에 안됨**」.
  ///
  /// The user's scene, bottom → top: two groups FACING each other, a loose
  /// row on either side.
  ///
  /// ```
  /// 7 p                     loose
  /// 6 B2                    base
  /// 5 b2d1  → B2, below
  /// 4 b2d2  → B2, below     B2's last row
  /// 3 b1u2  → B1, above     B1's top row
  /// 2 b1u1  → B1, above
  /// 1 B1                    base
  /// 0 q                     loose
  /// ```
  ///
  /// One seat — between b1u2 and b2d2 — and THREE things a row can be in
  /// it: B2's last attach, B1's top attach, or nobody's.
  group('F-312: a seat between two groups, said three ways', () {
    List<Layer> facing() => [
      _row('q'),
      _row('B1'),
      _row('b1u1', attachedTo: 'B1'),
      _row('b1u2', attachedTo: 'B1'),
      _row('b2d2', attachedTo: 'B2', placement: AttachedPlacement.below),
      _row('b2d1', attachedTo: 'B2', placement: AttachedPlacement.below),
      _row('B2'),
      _row('p'),
    ];

    /// What a plan made of the run: `id>base:side` for a mount, `-id` for a
    /// detach, `id~side` for a side change, and nothing for a plain move.
    String attachOf(LayerDropPlan? plan) {
      if (plan == null) {
        return 'REFUSED';
      }
      return [
        for (final mount in plan.attach.mounts)
          '${mount.layerId.value}>${mount.baseId.value}:'
              '${mount.placement.name}',
        for (final id in plan.attach.detachIds) '-${id.value}',
        for (final side in plan.attach.sideChanges)
          '${side.layerId.value}~${side.placement.name}',
      ].join(' ');
    }

    LayerDropPlan? on(String moving, String target, {List<Layer>? stack}) =>
        resolveLayerDropOnRow(
          stack: stack ?? facing(),
          movingId: LayerId(moving),
          targetId: LayerId(target),
        );

    const pInTheSeat = ['q', 'B1', 'b1u1', 'b1u2', 'p', 'b2d2', 'b2d1', 'B2'];
    const qInTheSeat = ['B1', 'b1u1', 'b1u2', 'q', 'b2d2', 'b2d1', 'B2', 'p'];

    test('ON the upper group\'s last row: its new last attach — 「어태치의 '
        '마지막」', () {
      // From above and from below: the seat is the row's OUTER side either
      // way. ⛔By the side the run came from (⑤'s rule, which is about a
      // base's picture) a row arriving from above would land between b2d1
      // and b2d2 and could never be the last.
      final fromAbove = on('p', 'b2d2');
      expect(attachOf(fromAbove), 'p>B2:below');
      expect(_ids(fromAbove!.order), pInTheSeat);

      final fromBelow = on('q', 'b2d2');
      expect(attachOf(fromBelow), 'q>B2:below');
      expect(_ids(fromBelow!.order), qInTheSeat);
    });

    test('ON the lower group\'s top row: its new top attach — 「위어태치」', () {
      final fromAbove = on('p', 'b1u2');
      expect(attachOf(fromAbove), 'p>B1:above');
      expect(
        _ids(fromAbove!.order),
        pInTheSeat,
        reason: 'the SAME seat as B2\'s last — what differs is whose it is',
      );

      final fromBelow = on('q', 'b1u2');
      expect(attachOf(fromBelow), 'q>B1:above');
      expect(_ids(fromBelow!.order), qInTheSeat);
    });

    test('the LINE between them: nobody\'s — 「아니면 사이」', () {
      // Whichever row the pointer stands in. ⛔Splitting this line in half
      // by the pointer's row (F-31②'s rule for a row LEAVING its group)
      // would hand each half to a group and leave no way to put a row
      // between two of them.
      for (final inRow in [null, 'b1u2', 'b2d2']) {
        final plan = resolveLayerDrop(
          stack: facing(),
          movingId: const LayerId('p'),
          insertAt: 4,
          pointer: inRow == null ? null : PointerInRow(LayerId(inRow)),
        );
        expect(attachOf(plan), '', reason: 'pointer in $inRow');
        expect(_ids(plan!.order), pInTheSeat);
      }
    });

    test('ON a row that is not the edge: the seat on its outer side, which '
        'is the gap a caret names anyway', () {
      final under = on('p', 'b2d1');
      expect(attachOf(under), 'p>B2:below');
      expect(_ids(under!.order), [
        'q', 'B1', 'b1u1', 'b1u2', 'b2d2', 'p', 'b2d1', 'B2', //
      ]);

      final over = on('q', 'b1u1');
      expect(attachOf(over), 'q>B1:above');
      expect(_ids(over!.order), [
        'B1', 'b1u1', 'q', 'b1u2', 'b2d2', 'b2d1', 'B2', 'p', //
      ]);
    });

    test('a row already at the edge joins WITHOUT moving', () {
      // q stands directly under b: the seat it would take is the one it is
      // in. The intent is still real (④ exempts a forced landing).
      final stack = [
        _row('q'),
        _row('b', attachedTo: 'B', placement: AttachedPlacement.below),
        _row('B'),
      ];
      final plan = on('q', 'b', stack: stack);
      expect(attachOf(plan), 'q>B:below');
      expect(_ids(plan!.order), ['q', 'b', 'B']);
    });

    test('a row of the OTHER group changes base, and nothing else', () {
      final plan = on('b1u1', 'b2d2');
      expect(attachOf(plan), 'b1u1>B2:below');
      expect(_ids(plan!.order), [
        'q', 'B1', 'b1u2', 'b1u1', 'b2d2', 'b2d1', 'B2', 'p', //
      ]);
    });

    test('⛔and it is not ALSO told to change sides on the base it left', () {
      // m rides under B1, and the seat under r touches B1's group from
      // above. Read as 「still touching its own group」 the plan carried a
      // side change for B1 next to the mount on B2 — two instructions for
      // one row. The pointer is in r's row, and r is not B1's.
      final stack = [
        _row('m', attachedTo: 'B1', placement: AttachedPlacement.below),
        _row('B1'),
        _row('r', attachedTo: 'B2', placement: AttachedPlacement.below),
        _row('B2'),
      ];
      final plan = on('m', 'r', stack: stack);
      expect(attachOf(plan), 'm>B2:below');
      expect(_ids(plan!.order), ['B1', 'm', 'r', 'B2']);
    });

    test('a row of the SAME group has nothing to join — the gap answers', () {
      // Where it sits among its own is a move (F-31② splits the edge for
      // it). ⛔Mounting it again would re-decide synced / free for a row
      // that only moved.
      expect(on('b2d1', 'b2d2'), isNull);
      expect(on('b2d2', 'b2d1'), isNull);
      expect(on('b1u1', 'b1u2'), isNull);
    });

    test('nor has the group\'s own ORGANIZER folder', () {
      // The folder holds nothing but B's attaches, so it IS B's
      // ([attachOrganizerBaseOf]) though the folder row itself names no
      // base.
      final stack = [
        _row('B'),
        _row('r', attachedTo: 'B'),
        _row('m', attachedTo: 'B', folderId: 'ORG'),
        _row('ORG', kind: LayerKind.folder),
        _row('y'),
      ];
      expect(on('ORG', 'r', stack: stack), isNull);
    });

    test('a folder brings its members, as it does onto a base (⑦)', () {
      final stack = [
        _row('B'),
        _row('r', attachedTo: 'B'),
        _row('g', folderId: 'F'),
        _row('F', kind: LayerKind.folder),
      ];
      final plan = on('F', 'r', stack: stack);
      expect(attachOf(plan), 'g>B:above');
      expect(_ids(plan!.order), ['B', 'r', 'g', 'F']);
    });

    test('⛔the mount rules still apply', () {
      // A base that carries its own cannot ride (the relation would chain);
      // a storyboard row rides nothing; a selection travels together — and
      // joins together (F-436②).
      expect(on('B1', 'b2d2'), isNull);
      final withBoard = [...facing(), _row('S', kind: LayerKind.storyboard)];
      expect(on('S', 'b2d2', stack: withBoard), isNull);
      final withTwo = [...facing(), _row('p2')];
      expect(
        attachOf(
          resolveLayerDropOnRow(
            stack: withTwo,
            movingId: const LayerId('p'),
            targetId: const LayerId('b1u2'),
            alsoMoving: {const LayerId('p'), const LayerId('p2')},
          ),
        ),
        'p>B1:above p2>B1:above',
      );
      // ...and one rider that cannot ride refuses the whole selection.
      expect(
        resolveLayerDropOnRow(
          stack: withBoard,
          movingId: const LayerId('p'),
          targetId: const LayerId('b1u2'),
          alsoMoving: {const LayerId('p'), const LayerId('S')},
        ),
        isNull,
      );
    });

    test('a row whose base is gone names no group to join', () {
      final stack = [_row('a'), _row('ghost', attachedTo: 'gone')];
      expect(() => on('a', 'ghost', stack: stack), returnsNormally);
      expect(on('a', 'ghost', stack: stack), isNull);
    });
  });

  /// F-312's other half, and F-31's sentence finished (유저 2026-08-24):
  /// 「보이는것중에서만 이동하도록」. A folded group is rows of the stack
  /// with no row on screen, so a line drawn between two rows on screen has
  /// to land clear of them.
  group('F-312: a line beside a FOLDED group lands outside it', () {
    List<Layer> facing() => [
      _row('q'),
      _row('B1'),
      _row('b1u1', attachedTo: 'B1'),
      _row('b1u2', attachedTo: 'B1'),
      _row('b2d2', attachedTo: 'B2', placement: AttachedPlacement.below),
      _row('b2d1', attachedTo: 'B2', placement: AttachedPlacement.below),
      _row('B2'),
      _row('p'),
    ];

    List<Layer> shown(List<Layer> stack, List<String> ids) => [
      for (final id in ids) stack.firstWhere((layer) => layer.id.value == id),
    ];

    List<int?> seats(List<Layer> stack, List<String> onScreen) {
      final rows = shown(stack, onScreen);
      return [
        for (var slot = 0; slot <= rows.length; slot += 1)
          modelInsertionForSlot(stack: stack, displayRows: rows, slot: slot),
      ];
    }

    test('between two folded groups the line is the seat BETWEEN them', () {
      // ↩️The rail's line under B2 read 6 — directly under B2, which is
      // over its own below riders: the run went in as B2's attach and
      // 「사이에 두는게 안되고」.
      expect(seats(facing(), ['p', 'B2', 'B1', 'q']), [8, 7, 4, 1, 0]);
      // The sheet runs the other way and names the same seats.
      expect(seats(facing(), ['q', 'B1', 'B2', 'p']), [0, 1, 4, 7, 8]);
    });

    test('and the run dropped on that line is nobody\'s attach', () {
      final stack = facing();
      final plan = resolveLayerDrop(
        stack: stack,
        movingId: const LayerId('p'),
        insertAt: modelInsertionForSlot(
          stack: stack,
          displayRows: shown(stack, ['p', 'B2', 'B1', 'q']),
          slot: 2,
        )!,
      );
      expect(plan!.attach.isEmpty, isTrue);
      expect(_ids(plan.order), [
        'q', 'B1', 'b1u1', 'b1u2', 'p', 'b2d2', 'b2d1', 'B2', //
      ]);
    });

    test('a NEW row may land on that line too', () {
      // ↩️It answered null: the seat was inside B2's group, where a new row
      // may not go, so the pool's file had no line to land on at all.
      final stack = facing();
      expect(
        newRowInsertionForSlot(
          stack: stack,
          displayRows: shown(stack, ['p', 'B2', 'B1', 'q']),
          slot: 2,
        ),
        4,
      );
    });

    test('past the END row is past what it carries', () {
      // A folded base at the foot of the rail, its below rider under it.
      final foot = [
        _row('d', attachedTo: 'B', placement: AttachedPlacement.below),
        _row('B'),
        _row('u', attachedTo: 'B'),
        _row('t'),
      ];
      // ↩️The rail's last line read 1: between d and B, B's attach.
      expect(seats(foot, ['t', 'B']), [4, 3, 0]);
      // …and at the head of it, its above rider over it.
      final head = [
        _row('t'),
        _row('d', attachedTo: 'B', placement: AttachedPlacement.below),
        _row('B'),
        _row('u', attachedTo: 'B'),
      ];
      // ↩️[3, 2, 0]: the first line between B and u, the second between d
      // and B.
      expect(seats(head, ['B', 't']), [4, 1, 0]);
      // The sheet's two ends are the same seats.
      expect(seats(head, ['t', 'B']), [0, 1, 4]);
      expect(seats(foot, ['B', 't']), [0, 3, 4]);
    });

    test('a folded FOLDER is the same sentence', () {
      // Members first, the folder row directly above them.
      final stack = [
        _row('a'),
        _row('m1', folderId: 'F'),
        _row('m2', folderId: 'F'),
        _row('F', kind: LayerKind.folder),
        _row('z'),
      ];
      expect(seats(stack, ['z', 'F', 'a']), [5, 4, 1, 0]);
      expect(seats(stack, ['a', 'F', 'z']), [0, 1, 4, 5]);

      final plan = resolveLayerDrop(
        stack: stack,
        movingId: const LayerId('z'),
        insertAt: 1,
      );
      expect(plan!.joinedFolderId, isNull, reason: 'under F, not inside it');
      expect(_ids(plan.order), ['a', 'z', 'm1', 'm2', 'F']);
    });

    test('an OPEN group is untouched: the line under its head is its inside',
        () {
      final folder = [
        _row('a'),
        _row('m1', folderId: 'F'),
        _row('m2', folderId: 'F'),
        _row('F', kind: LayerKind.folder),
        _row('z'),
      ];
      expect(seats(folder, ['z', 'F', 'm2', 'm1', 'a']), [5, 4, 3, 2, 1, 0]);
      expect(seats(folder, ['a', 'm1', 'm2', 'F', 'z']), [0, 1, 2, 3, 4, 5]);

      final group = [
        _row('x'),
        _row('u', attachedTo: 'base', placement: AttachedPlacement.below),
        _row('base'),
        _row('o', attachedTo: 'base'),
        _row('y'),
      ];
      expect(seats(group, ['y', 'o', 'base', 'u', 'x']), [5, 4, 3, 2, 1, 0]);
    });

    test('a folded folder INSIDE an open one stays inside the open one', () {
      final stack = [
        _row('a', folderId: 'outer'),
        _row('m', folderId: 'inner'),
        _row('inner', kind: LayerKind.folder, folderId: 'outer'),
        _row('outer', kind: LayerKind.folder),
        _row('z'),
      ];
      // Rail: z, outer, inner (folded), a.
      expect(seats(stack, ['z', 'outer', 'inner', 'a']), [5, 4, 3, 1, 0]);
      final plan = resolveLayerDrop(
        stack: stack,
        movingId: const LayerId('z'),
        insertAt: 1,
      );
      expect(plan!.joinedFolderId, const LayerId('outer'));
    });
  });
}
