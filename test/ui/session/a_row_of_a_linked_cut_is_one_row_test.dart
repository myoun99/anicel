import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_blend_mode.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/services/project_lookup.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/session_row_button_presses.dart';
import 'package:anicel/src/ui/timeline/layer_row_drag.dart'
    show LayerRowSubject;
import 'package:anicel/src/ui/timeline/property_lane_model.dart'
    show laneGroupKey;
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart'
    show StoryboardToolbarPanelContext;
import 'package:anicel/src/ui/timeline/transform_lane_policy.dart'
    show transformGroupHeaderLane;

import '../../helpers/a_folder_made_by_hand.dart';
import '../../helpers/library_source.dart';

/// 🗣️F-744 (유저 2026-12-22): 「겸용컷 디렉션레이어가 링크안되있음.
/// 다시말하지만 글로벌아닌이상 링크되야하고 디렉션레이어는 몇번이나 문제가
/// 발생하는지 모를정돈데.」 · 🗣️F-743 (유저 2026-12-22): 「겸용컷, 시트
/// 올리기 내리기 버튼도 그냥 동기화. 링크되있도록.」
///
/// THE MATRIX, closed: every kind of row a cut holds × every way two cuts
/// become 겸용, a row comes to be, is renamed, moved and deleted — and every
/// button on a row. A row of a 겸용 cut is one row; its eye alone, its
/// timing and its keys are each cut's own (F-278: 「보이기만 독립적으로」).
///
/// ⛔Both axes are READ, never listed: the kinds off [LayerKind.values], the
/// buttons off [SessionRowButtonPresses]'s own source. A kind or a button
/// added stands here the day it is.
void main() {
  /// The kinds a cut's own rows are of. What is left out is the track's —
  /// one row over all its cuts, so there is no twin to link to — and a row
  /// this build cannot read, which 겸용 leaves where it is and says so
  /// (🗣️files-open-across-versions…-Q5: 「막고 이유를 알린다」).
  final kinds = [
    for (final kind in LayerKind.values)
      if (!kind.isTrackOwned && kind != LayerKind.unread) kind,
  ];

  test('the track\'s own rows are its sounds and its transitions — every '
      'other kind is a cut\'s, and links', () {
    expect(
      [
        for (final kind in LayerKind.values)
          if (kind.isTrackOwned) kind,
      ],
      [LayerKind.se, LayerKind.transition],
    );
    for (final kind in kinds) {
      expect(kind.linksIntoLinkedCut, isTrue, reason: kind.name);
    }
  });

  group('two cuts become 겸용', () {
    for (final kind in kinds) {
      test('🚨a ${kind.name} row is linked in a 겸용 cut made of its cut', () {
        final r = _Rig()..linkACut();
        r.expectOneRow(kind);
      });

      test('a ${kind.name} row is linked in the cut a linked paste makes, '
          'which keeps its timing', () {
        (_Rig()..pasteTheCutLinked()).expectOneRow(kind);
      });

      // Only the camera is in a cut from its birth.
      if (kind != LayerKind.camera) {
        test('🚨a ${kind.name} row only one of two cuts holds is in both once '
            'they are made 겸용 by hand, where it stands', () {
          final r = _Rig()..makeABareCutLinked();
          expect(
            r.namesIn(r.linked),
            r.namesIn(r.origin),
            reason: 'the two stacks read alike — ⛔what it grades, what it '
                'covers and what holds it follow',
          );
          r.expectOneRow(kind);
        });
      }
    }
  });

  group('in a 겸용 cut', () {
    for (final kind in kinds) {
      // A cut holds one camera, born with it.
      if (kind != LayerKind.camera) {
        test('🚨a ${kind.name} row added is in its twin too, and one undo '
            'takes both', () {
          final r = _Rig(bare: true)..linkACut();
          final before = r.rowsIn(r.origin);
          final depth = r.s.historyManager.undoCount;

          r.s.layerStack.addLayerOfKind(kind);

          final added = r.s.activeLayer!;
          expect(added.kind, kind, reason: '⛔전제');
          expect(r.rowsIn(r.origin), hasLength(before.length + 1));
          expect(r.twinOf(added.id), isNotNull);
          expect(r.worn(added.id), r.worn(r.twinOf(added.id)!));

          expect(r.s.historyManager.undoCount, depth + 1);
          r.s.undo();
          expect(r.rowsIn(r.origin), before);
        });
      }

      test('a ${kind.name} row renamed is renamed in its twin', () {
        final r = _Rig()..linkACut();
        final row = r.row(kind);

        r.s.layerVerbs.renameLayer(row, 'said');

        expect(r.layer(row).name, 'said', reason: '⛔전제');
        expect(r.layer(r.twinOf(row)!).name, 'said');
      });

      // The camera is never deleted, and a cut keeps a direction row
      // (below).
      if (kind != LayerKind.camera && kind != LayerKind.instruction) {
        test('a ${kind.name} row deleted goes from its twin\'s cut, and one '
            'undo brings both back', () {
          final r = _Rig()..linkACut();
          final row = r.row(kind);
          final twin = r.twinOf(row)!;

          r.s.selectLayer(row);
          r.s.layerVerbs.deleteActiveLayer();
          expect(r.rowsIn(r.linked), isNot(contains(row)));
          expect(r.rowsIn(r.origin), isNot(contains(twin)));

          r.s.undo();
          expect(r.rowsIn(r.linked), contains(row));
          expect(r.rowsIn(r.origin), contains(twin));
        });
      }
    }

    test('🚨a second DIRECTION row deleted goes from its twin\'s cut too — '
        'and the last one of either cut stays', () {
      final r = _Rig()..linkACut();
      r.s.layerStack.addLayerOfKind(LayerKind.instruction);
      final second = r.s.activeLayerId!;
      final twin = r.twinOf(second)!;

      expect(r.s.layerVerbs.canDeleteActiveLayer, isTrue);
      r.s.layerVerbs.deleteActiveLayer();
      expect(r.rowsIn(r.linked), isNot(contains(second)));
      expect(r.rowsIn(r.origin), isNot(contains(twin)));

      r.s.selectLayer(r.row(LayerKind.instruction));
      expect(r.s.layerVerbs.canDeleteActiveLayer, isFalse);
    });

    test('🚨a direction row its twin\'s cut holds alone is not deleted, '
        'though this cut has another', () {
      final r = _Rig()..linkACut();
      final linkedRow = r.row(LayerKind.instruction);
      final twin = r.twinOf(linkedRow)!;
      // A second row of this cut's own: made in both, let go of its link,
      // and taken off the other.
      r.s.layerStack.addLayerOfKind(LayerKind.instruction);
      final second = r.s.activeLayerId!;
      r.unlink(second);
      r.s.selectCut(r.origin);
      r.s.selectLayer(
        r.rowsIn(r.origin).singleWhere(
          (id) => r.layer(id).kind == LayerKind.instruction && id != twin,
        ),
      );
      r.s.layerVerbs.deleteActiveLayer();
      r.s.selectCut(r.linked);
      r.s.selectLayer(linkedRow);
      expect(
        [
          for (final cut in [r.origin, r.linked])
            [
              for (final id in r.rowsIn(cut))
                if (r.layer(id).kind == LayerKind.instruction) id,
            ].length,
        ],
        [1, 2],
        reason: '⛔전제',
      );

      expect(r.s.layerVerbs.canDeleteActiveLayer, isFalse);
      r.s.layerVerbs.deleteActiveLayer();
      expect(r.rowsIn(r.origin), contains(twin));
      expect(r.rowsIn(r.linked), contains(linkedRow));
    });

    test('🚨direction rows put in another order stand so in the twin', () {
      final r = _Rig()..linkACut();
      r.s.layerStack.addLayerOfKind(LayerKind.instruction);
      final second = r.s.activeLayerId!;
      // Each named as the origin cut names it.
      LayerId? atTheOrigin(LayerId id) =>
          r.rowsIn(r.origin).contains(id) ? id : r.twinOf(id);
      List<LayerId?> directions(CutId cut) => [
        for (final id in r.rowsIn(cut))
          if (r.layer(id).kind == LayerKind.instruction) atTheOrigin(id),
      ];
      expect(directions(r.linked), directions(r.origin), reason: '⛔전제');
      final before = directions(r.origin);

      final drag = r.s.layerRowDragVerbs;
      final layers = r.s.layers;
      int at(LayerId id) => layers.indexWhere((layer) => layer.id == id);
      final first = r.row(LayerKind.instruction) == second
          ? r.rowsIn(r.linked).lastWhere(
              (id) => r.layer(id).kind == LayerKind.instruction,
            )
          : r.row(LayerKind.instruction);
      drag.beginLayerRowDrag(LayerRowSubject(second));
      drag.updateLayerRowDrag(
        layers,
        at(second) < at(first) ? at(first) + 1 : at(first),
      );
      drag.endLayerRowDrag();

      expect(directions(r.origin), before.reversed.toList());
      expect(directions(r.linked), directions(r.origin));
    });
  });

  // ── the buttons ────────────────────────────────────────────────────────

  /// Every button on a row, pressed on [row] of the rig's linked cut.
  final buttons = <String, void Function(_Rig r, LayerId row)>{
    'toggleTimesheet': (r, row) => r.presses.toggleTimesheet(row),
    'toggleClip': (r, row) => r.presses.toggleClip(row),
    'matteHands': (r, row) {
      final lent = r.presses.matteHands.rowsFor(row).firstOrNull;
      if (lent != null) {
        r.presses.matteHands.pick(row, lent.id);
        r.presses.matteHands.read(row, byLuminance: true, inverted: true);
      }
    },
    'toggleFx': (r, row) => r.presses.toggleFx(row),
    'toggleOnionSkin': (r, row) => r.presses.toggleOnionSkin(row),
    'pickMark': (r, row) => r.presses.pickMark(
      row,
      (_) => const LayerMark(process: LayerProcess.finish),
    ),
    'kindMenu': (r, row) {
      final kind = LayerKind.values
          .where(
            (kind) =>
                kind != r.layer(row).kind && r.presses.kindMenu.takes(row, kind),
          )
          .firstOrNull;
      if (kind != null) {
        r.presses.kindMenu.pick(row, kind);
      }
    },
    'toggleColor': (r, row) => r.presses.toggleColor(row),
    'pickColor': (r, row) => r.presses.pickColor(row, main: 0xFF123456),
    'pickBlendMode': (r, row) =>
        r.presses.pickBlendMode(row, LayerBlendMode.multiply),
    'commitOpacity': (r, row) => r.presses.commitOpacity(row, 0.25),
    'toggleLanes': (r, row) => r.presses.toggleLanes(row),
    'toggleLaneGroup': (r, row) => r.presses.toggleLaneGroup(
      laneGroupKey(row, transformGroupHeaderLane.laneId),
    ),
    'toggleGroupFold': (r, row) => r.presses.toggleGroupFold(row, null),
    'toggleBigRow': (r, row) => r.presses.toggleBigRow(row),
  };

  /// The presses that are no button of a cut's row, each for its reason.
  const others = {
    // 🗣️F-278 (유저 2026-10-04): 「보이기만 독립적으로 하고」 (below).
    'toggleVisibility',
    // An attach row's, and every row above rides none (below).
    'toggleAttachSynced',
    // Shown, not written.
    'previewColor',
    'previewOpacity',
    // The track's own rows: the S row's speaker and its Total.
    'toggleMute',
    'setTotalVolume',
    // A graph's and a lane's, in a header: the rail's view, one for every
    // use by its own key (`a_linked_row_folds_as_one_test`).
    'laneGraphVerbs',
    'toggleLaneGraph',
    'enlargeLaneGraph',
    'toggleLanePin',
    'plotLaneGraph',
    'penLaneGraph',
    'transformBoxLaneGraph',
    'snapLaneGraph',
    'resizeLaneGraph',
    // What a button reads.
    'colorOf',
  };

  test('🚨every press the rail has is in this matrix', () {
    final source = librarySource(
      'lib/src/ui/session/session_row_button_presses.dart',
    );
    final pressed = RegExp(
      r'^  (?:void|[A-Z][A-Za-z]*) (?:get )?([a-z]\w*)(?= ?[({=])',
      multiLine: true,
    ).allMatches(source).map((match) => match[1]!).toSet();
    expect(pressed, isNotEmpty, reason: '⛔전제');
    expect(pressed, {...buttons.keys, ...others});
  });

  for (final MapEntry(key: button, value: press) in buttons.entries) {
    test('🚨$button pressed on a row of a 겸용 cut is pressed on its twin — '
        'whatever the row', () {
      final answered = <LayerKind>{};
      for (final kind in kinds) {
        final r = _Rig()..linkACut();
        final row = r.row(kind);
        final twin = r.twinOf(row)!;
        final before = r.worn(row);
        expect(r.worn(twin), before, reason: '⛔전제: ${kind.name}');

        press(r, row);

        expect(r.worn(twin), r.worn(row), reason: kind.name);
        if ('${r.worn(row)}' != '$before') {
          answered.add(kind);
        }
      }
      expect(answered, isNotEmpty, reason: '⛔전제: a row that has the button');
    });
  }

  test('🚨a row written by one undo is put back in both cuts: the sheet, '
      'the clip and the matte', () {
    for (final button in ['toggleTimesheet', 'toggleClip', 'matteHands']) {
      final r = _Rig()..linkACut();
      final row = r.row(LayerKind.animation);
      final twin = r.twinOf(row)!;
      final before = r.worn(twin);
      final depth = r.s.historyManager.undoCount;

      buttons[button]!(r, row);
      expect(r.worn(twin), isNot(before), reason: '⛔전제: $button');
      while (r.s.historyManager.undoCount > depth) {
        r.s.undo();
      }

      expect(r.worn(twin), before, reason: button);
    }
  });

  test('🚨the arrow of an attach row pressed in a 겸용 cut turns its twin too, '
      'and one undo turns both back', () {
    final r = _Rig()..linkACut();
    final base = r.row(LayerKind.animation);
    final rider = r.s.requireActiveCut.layers
        .firstWhere((layer) => layer.attachedToLayerId == base)
        .id;
    final twin = r.twinOf(rider)!;
    final before = r.layer(rider).attachedMode;
    expect(r.layer(twin).attachedMode, before, reason: '⛔전제');
    final depth = r.s.historyManager.undoCount;

    r.presses.toggleAttachSynced(rider);

    expect(r.layer(rider).attachedMode, isNot(before), reason: '⛔전제');
    expect(r.layer(twin).attachedMode, r.layer(rider).attachedMode);
    expect(r.worn(twin), r.worn(rider));
    expect(r.s.historyManager.undoCount, depth + 1);

    r.s.undo();
    expect(r.layer(twin).attachedMode, before);
  });

  test('the EYE is each cut\'s own', () {
    for (final kind in kinds) {
      // A track's cameras wear one eye (F-363), and so do its conte rows
      // (I-73), 겸용 or not.
      if (kind.isSingletonPerCut) {
        continue;
      }
      final r = _Rig()..linkACut();
      final row = r.row(kind);

      r.presses.toggleVisibility(row);

      expect(r.layer(row).isVisible, isFalse, reason: kind.name);
      expect(r.layer(r.twinOf(row)!).isVisible, isTrue, reason: kind.name);
    }
  });

  test('🚨a matte names each cut\'s own row, and takes that one\'s eye off '
      'in its cut', () {
    final r = _Rig()..linkACut();
    final row = r.row(LayerKind.animation);
    final lent = r.presses.matteHands.rowsFor(row).first.id;

    r.presses.matteHands.pick(row, lent);

    expect(r.layer(row).matte!.row, lent, reason: '⛔전제');
    expect(r.layer(r.twinOf(row)!).matte!.row, r.twinOf(lent));
    expect(r.layer(lent).isVisible, isFalse);
    expect(r.layer(r.twinOf(lent)!).isVisible, isFalse);
  });

  test('🚨a matte lent by a row the twin\'s cut does not hold is this '
      'cut\'s alone', () {
    final r = _Rig()..linkACut();
    final row = r.row(LayerKind.animation);
    final lent = r.presses.matteHands.rowsFor(row).first.id;
    r.unlink(lent);

    r.presses.matteHands.pick(row, lent);
    expect(r.layer(row).matte!.row, lent, reason: '⛔전제');
    expect(r.layer(r.twinOf(row)!).matte, isNull);

    r.presses.matteHands.pick(row, null);
    expect(r.layer(row).matte, isNull);
  });

  test('…and leaves the matte the twin wears as it was', () {
    final r = _Rig()..linkACut();
    final row = r.row(LayerKind.animation);
    final lent = r.row(LayerKind.image);
    final first = r.presses.matteHands
        .rowsFor(row)
        .firstWhere(
          (lending) =>
              lending.kind == LayerKind.animation &&
              lending.attachedToLayerId == null,
        )
        .id;
    r.presses.matteHands.pick(row, first);
    expect(
      r.layer(r.twinOf(row)!).matte?.row,
      r.twinOf(first),
      reason: '⛔전제',
    );
    r.unlink(lent);

    r.presses.matteHands.pick(row, lent);

    expect(r.layer(row).matte!.row, lent, reason: '⛔전제');
    expect(r.layer(r.twinOf(row)!).matte?.row, r.twinOf(first));
  });

  test('🚨a row made in a folder stands in the twin\'s folder, among the '
      'same rows — added, and pasted linked', () {
    final r = _Rig()..linkACut();
    final held = r.row(LayerKind.image);
    final folder = r.layer(held).folderId;
    expect(folder, isNotNull, reason: '⛔전제');

    r.s.selectLayer(held);
    r.s.layerStack.addLayerOfKind(LayerKind.animation);
    expect(r.s.activeLayer!.folderId, folder, reason: '⛔전제');
    expect(r.namesIn(r.origin), r.namesIn(r.linked));

    final before = r.rowsIn(r.origin).length;
    r.s.rowSelectionVerbs.rowSelection.value = [
      LayerRowAddress(r.row(LayerKind.animation)),
    ];
    r.s.layerClipboard.copySelectedRows();
    r.s.selectLayer(held);
    r.s.layerClipboard.pasteRowsLinked();
    expect(r.s.activeLayer!.folderId, folder, reason: '⛔전제');
    expect(r.rowsIn(r.origin).length, greaterThan(before), reason: '⛔전제');
    expect(r.namesIn(r.origin), r.namesIn(r.linked));
  });

  test('🚨every row on the sheet, or off it, at one press — and in the '
      'twin; so a sweep of the clips and the mattes', () {
    final r = _Rig()..linkACut();
    final row = r.row(LayerKind.animation);
    final twin = r.twinOf(row)!;
    r.presses.toggleClip(row);
    r.presses.matteHands.pick(row, r.presses.matteHands.rowsFor(row).first.id);
    expect(
      (r.layer(twin).clipsToBelow, r.layer(twin).matte != null),
      (true, true),
      reason: '⛔전제',
    );

    r.s.layerSwitches.setAllLayersOnTimesheet(false);
    r.s.layerSwitches.clearAllClips();
    r.s.layerSwitches.clearAllMattes();

    for (final id in r.rowsIn(r.origin)) {
      final layer = r.layer(id);
      if (layer.kind == LayerKind.animation) {
        expect(
          (layer.onTimesheet, layer.clipsToBelow, layer.matte),
          (false, false, null),
          reason: layer.name,
        );
      }
    }
  });

  test('two cuts made 겸용 by hand wear the origin\'s sheet flag, clip and '
      'matte, the matte naming each cut\'s own row', () {
    final r = _Rig();
    final row = r.row(LayerKind.animation);
    r.duplicateTheCut();
    final other = r.linked;
    final twin = r.row(LayerKind.animation);
    expect(twin, isNot(row), reason: '⛔전제');
    r.s.selectCut(r.origin);
    r.presses
      ..toggleTimesheet(row)
      ..toggleClip(row);
    r.presses.matteHands.pick(row, r.presses.matteHands.rowsFor(row).first.id);
    expect(r.layer(twin).matte, isNull, reason: '⛔전제: no link yet');

    r.s.cutVerbs.convertActiveCutToLinked(other);

    expect(r.twinOf(twin), row, reason: '⛔전제');
    expect(r.worn(twin), r.worn(row));
    expect(r.layer(twin).matte!.row, r.twinOf(r.layer(row).matte!.row));
  });

  test('…and a cut that was 겸용 with the joined one, and holds no row the '
      'matte names, keeps the matte it had', () {
    final r = _Rig();
    final row = r.row(LayerKind.animation);
    r.duplicateTheCut();
    final twin = r.row(LayerKind.animation);
    r.presses.matteHands.pick(
      twin,
      r.presses.matteHands.rowsFor(twin).first.id,
    );
    r.s.cutVerbs.createLinkedCutFromActiveCut();
    final third = r.s.requireActiveCut.id;
    LayerId? inTheThird(LayerId id) =>
        r.s.repository.requireProject().linkRegistry.counterpartIn(
          cutId: r.linked,
          layerId: id,
          targetCutId: third,
        );
    final its = r.layer(inTheThird(twin)!).matte;
    expect(its, isNotNull, reason: '⛔전제');

    r.s.selectCut(r.linked);
    r.unlink(r.row(LayerKind.image));
    r.s.selectCut(r.origin);
    final lent = r.row(LayerKind.image);
    r.presses.matteHands.pick(row, lent);
    r.s.cutVerbs.convertActiveCutToLinked(r.linked);

    expect(r.layer(twin).matte!.row, r.twinOf(lent), reason: '⛔전제');
    expect(inTheThird(r.twinOf(lent)!), isNull, reason: '⛔전제');
    expect(r.layer(inTheThird(twin)!).matte, its);
  });
}

/// A cut holding a row of every kind — two drawing rows, a folder with one
/// in it, a conte, an image, an adjustment, its camera and its direction row
/// — or, [bare], a new cut's rows alone. Once linked, [linked] is in hand.
class _Rig {
  _Rig({bool bare = false})
    : s = EditorSessionManager(initialProject: createDefaultProject()) {
    addTearDown(s.dispose);
    if (bare) {
      s.cutVerbs.createCut();
    }
    origin = s.requireActiveCut.id;
    if (bare) {
      return;
    }
    for (final kind in [
      LayerKind.animation,
      LayerKind.animation,
      LayerKind.image,
      LayerKind.storyboard,
    ]) {
      s.layerStack.addLayerOfKind(kind);
    }
    s.selectLayer(row(LayerKind.image));
    groupTheActiveRowIntoAFolder(s);
    s.selectLayer(row(LayerKind.animation));
    s.layerStack.addLayerOfKind(LayerKind.adjustment);
    // An effect on the drawing row, and a row riding it for its group to
    // fold.
    s.selectLayer(row(LayerKind.animation));
    s.effectsAndFx.addEffectToActiveLayer(EffectKind.brightnessContrast);
    s.folders.addAttachedLayer(AttachedPlacement.above);
  }

  final EditorSessionManager s;
  late final CutId origin;
  late final CutId linked;

  SessionRowButtonPresses get presses => SessionRowButtonPresses(s);

  void linkACut() {
    s.cutVerbs.createLinkedCutFromActiveCut();
    linked = s.requireActiveCut.id;
  }

  /// The cut in hand copied and pasted linked: 겸용, and its timing kept.
  void pasteTheCutLinked() {
    s.selectTrackRow(s.activeTrack.id);
    StoryboardToolbarPanelContext(s)
      ..copyFrame()
      ..pasteLinkedFrame();
    _standInTheNewCut();
  }

  /// …and duplicated: a cut of its own.
  void duplicateTheCut() {
    s.cutVerbs.duplicateActiveCut();
    _standInTheNewCut();
  }

  /// …and a new cut beside it, with a new cut's own rows, made 겸용 with it:
  /// every other row is one the origin alone holds.
  void makeABareCutLinked() {
    s.cutVerbs.createCut();
    _standInTheNewCut();
    final target = linked;
    s.selectCut(origin);
    s.cutVerbs.convertActiveCutToLinked(target);
    s.selectCut(target);
  }

  /// [cut]'s rows as its stack holds them, bottom first, each with the
  /// folder it stands in.
  List<(String, String?)> namesIn(CutId cut) => [
    for (final id in rowsIn(cut))
      (
        layer(id).name,
        switch (layer(id).folderId) {
          final folder? => layer(folder).name,
          null => null,
        },
      ),
  ];

  void _standInTheNewCut() {
    linked = s.activeTrack.cuts.singleWhere((cut) => cut.id != origin).id;
    s.selectCut(linked);
  }

  /// [row] let go of its twin, as no button does in a 겸용 cut (F-573) and
  /// an older file can hold one.
  void unlink(LayerId row) {
    s.cutCommandCoordinator.unlinkLayer(cutId: linked, layerId: row);
    expect(twinOf(row), isNull, reason: '⛔전제');
  }

  Layer layer(LayerId id) =>
      requireLayerAnywhere(s.repository.requireProject(), id);

  List<LayerId> rowsIn(CutId cut) => [
    for (final layer
        in requireCut(s.repository.requireProject(), cut).layers)
      layer.id,
  ];

  /// The row of [kind] in the cut in hand: the one lowest in its stack that
  /// rides no other.
  LayerId row(LayerKind kind) => s.requireActiveCut.layers
      .firstWhere(
        (layer) => layer.kind == kind && layer.attachedToLayerId == null,
      )
      .id;

  /// [id]'s self in the other cut, or null.
  LayerId? twinOf(LayerId id) {
    final cut = cutIdOfLayer(
      s.repository.requireProject(),
      id,
      standing: null,
    )!;
    return s.repository.requireProject().linkRegistry.counterpartIn(
      cutId: cut,
      layerId: id,
      targetCutId: cut == origin ? linked : origin,
    );
  }

  void expectOneRow(LayerKind kind) {
    final row = this.row(kind);
    expect(twinOf(row), isNotNull, reason: '${kind.name} is linked');
    expect(
      [for (final frame in layer(row).frames) frame.id],
      [for (final frame in layer(twinOf(row)!).frames) frame.id],
      reason: 'one bank',
    );
    expect(worn(row), worn(twinOf(row)!));
  }

  /// What [id]'s row wears that a twin of it wears too: all a file says of
  /// it but what is each cut's own — its id and the rows it stands by (named
  /// here by their names), its eye, its timing and its keys — and the two
  /// buttons no file keeps.
  Map<String, Object?> worn(LayerId id) {
    final row = layer(id);
    String? named(LayerId? row) => row == null ? null : layer(row).name;
    return {
      ...row.toJson()..removeWhere(
        (key, _) => const {
          'id',
          'isVisible',
          'timeline',
          'transform',
          'baseFrameLinks',
          'folderId',
          'attachedTo',
          'matte',
        }.contains(key),
      ),
      'folder': named(row.folderId),
      'rides': named(row.attachedToLayerId),
      if (row.matte case final matte?)
        'shown through': (named(matte.row), matte.byLuminance, matte.inverted),
      'onion': s.onionSkin.isLayerOnionSkinEnabled(id),
      'big': s.railView.bigRowIds.value.contains(id),
    }.map((key, value) => MapEntry(key, '$value'));
  }
}
