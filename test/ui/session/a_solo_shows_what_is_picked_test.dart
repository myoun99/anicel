import 'dart:math' as math;

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track_projection_row.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/visibility_solo.dart';
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_session_of_painted_rows.dart' show drawingRow, sweep;
import '../../helpers/conte_track_fixture.dart';

/// 🗣️places-that-act-on-one-of-several-picked-Q2 (유저 2027-01-01):
/// 「모두보이게. 이는 솔로인 상태에서 선택풀면 서있는레이어만으로 바뀌고 다시
/// 선택시작하면 모두보이게 되기시작하고 그렇게되도록」 — a solo shows every
/// layer selected, and the one stood on where none is, whenever that changes.
void main() {
  VisibilitySolo soloOf(EditorSessionManager s) => s.visibilitySolo;

  Map<LayerId, bool> eyesOf(EditorSessionManager s) => {
    for (final layer in s.layers)
      if (layer.kind.hasPictureEye) layer.id: layer.isVisible,
  };

  Set<LayerId> shownIn(EditorSessionManager s) => {
    for (final MapEntry(:key, :value) in eyesOf(s).entries)
      if (value) key,
  };

  void pick(EditorSessionManager s, Iterable<LayerId> rows) =>
      s.rowSelectionVerbs.rowSelection.value = [
        for (final row in rows) LayerRowAddress(row),
      ];

  void hide(EditorSessionManager s, LayerId row) => s.repository.updateLayer(
    layerId: row,
    update: (row) => row.copyWith(isVisible: false),
  );

  /// Three drawing rows over the cut's first, standing on the topmost.
  ({EditorSessionManager s, LayerId a, LayerId b, LayerId c}) threeRows() {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    final a = drawingRow(s, const []);
    final b = drawingRow(s, const []);
    final c = drawingRow(s, const []);
    return (s: s, a: a, b: b, c: c);
  }

  test('🎯all that is selected shows, step by step as it is swept; let go of, '
      'the one stood on alone; swept again, all again', () {
    final (:s, :a, :b, :c) = threeRows();
    final before = eyesOf(s);
    final drawn = [for (final row in [c, b, a]) LayerRowAddress(row)];
    soloOf(s).toggleLayerVisibilitySolo();
    expect(shownIn(s), {c});

    for (var round = 0; round < 2; round += 1) {
      s.rowSelectionVerbs.beginRowSelection(LayerRowAddress(c));
      expect(shownIn(s), {c});
      s.rowSelectionVerbs.updateRowSelectionOver(drawn, 1);
      expect(shownIn(s), {c, b});
      s.rowSelectionVerbs.updateRowSelectionOver(drawn, 2);
      expect(shownIn(s), {c, b, a});
      s.rowSelectionVerbs.updateRowSelectionOver(drawn, 1);
      expect(shownIn(s), {c, b});
      s.rowSelectionVerbs.endRowSelection();
      expect(shownIn(s), {c, b});
      s.clearRowSelection();
      expect(shownIn(s), {c});
    }

    soloOf(s).toggleLayerVisibilitySolo();
    expect(eyesOf(s), before);
  });

  test('a solo begun on what is selected shows all of it, and once off the '
      'selection turns no eye', () {
    final (:s, :a, :b, :c) = threeRows();
    final before = eyesOf(s);
    pick(s, [a, c]);
    soloOf(s).toggleLayerVisibilitySolo();
    expect(shownIn(s), {a, c});
    soloOf(s).toggleLayerVisibilitySolo();
    expect(eyesOf(s), before);
    pick(s, [b]);
    expect(eyesOf(s), before);
  });

  test('a press that stands outside what is selected shows that row alone, '
      'one inside it all of them still', () {
    final (:s, :a, :b, :c) = threeRows();
    pick(s, [a, b]);
    soloOf(s).toggleLayerVisibilitySolo();
    s.standing.standOnRow(LayerRowAddress(b));
    expect(s.activeLayerId, b, reason: '⛔premise');
    expect(shownIn(s), {a, b});
    s.standing.standOnRow(LayerRowAddress(c));
    expect(s.rowSelection.value, isEmpty, reason: '⛔premise');
    expect(shownIn(s), {c});
  });

  test('what a move waits for the picture of is what it lands on showing', () {
    final (:s, :a, :b, :c) = threeRows();
    for (final picked in [
      <LayerId>[],
      [a, b],
      [b, c],
    ]) {
      for (final row in [a, b, c]) {
        s.selectLayer(c);
        pick(s, picked);
        soloOf(s).toggleLayerVisibilitySolo();
        // As the move asks: after the press has let go of what it is outside.
        if (!picked.contains(row)) {
          s.clearRowSelection();
        }
        final told = soloOf(s).cutStoodOn(s.requireActiveCut, row);
        s.standing.standOnRow(LayerRowAddress(row));
        expect(
          [for (final layer in told.layers) (layer.id, layer.isVisible)],
          [
            for (final layer in s.requireActiveCut.layers)
              (layer.id, layer.isVisible),
          ],
          reason: 'to $row, $picked selected',
        );
        soloOf(s).toggleLayerVisibilitySolo();
        s.clearRowSelection();
      }
    }
  });

  test('of a folder and a row in it selected together, the row shows '
      'whatever its eye was, and what is beside it there as it was', () {
    final (:s, :a, :b, :c) = threeRows();
    s.selectLayer(b);
    pick(s, [a, b]);
    s.layerStack.addLayerOfKind(LayerKind.folder);
    final folder = s.layers.firstWhere((row) => row.kind.groupsLayers).id;
    expect(s.layers.byId(a)!.folderId, folder, reason: '⛔premise');
    s.clearRowSelection();
    hide(s, a);
    hide(s, b);
    s.selectLayer(c);
    pick(s, [folder]);
    soloOf(s).toggleLayerVisibilitySolo();
    expect(shownIn(s), {folder});
    pick(s, [folder, a]);
    expect(shownIn(s), {folder, a});
    pick(s, [a]);
    expect(shownIn(s), {folder, a});
  });

  test('each that clips to the one below shows with what it clips to', () {
    final (:s, :a, :b, :c) = threeRows();
    final first = s.layers.firstWhere(
      (row) => row.kind == LayerKind.animation && ![a, b, c].contains(row.id),
    );
    for (final row in [a, c]) {
      s.repository.updateLayer(
        layerId: row,
        update: (row) => row.copyWith(clipsToBelow: true),
      );
    }
    pick(s, [a, c]);
    soloOf(s).toggleLayerVisibilitySolo();
    expect(shownIn(s), {a, first.id, c, b});
  });

  test('a range of blocks, a lane and a cel selected select no layer: the '
      'one stood on shows', () {
    final (:s, :a, :b, :c) = threeRows();
    soloOf(s).toggleLayerVisibilitySolo();
    sweep(s, c, from: 0, to: 0, over: a);
    expect(s.frameRangeSelection.value, isNotNull, reason: '⛔premise');
    expect(shownIn(s), {c});
    s.rowSelectionVerbs.rowSelection.value = [
      CelNodeRowAddress((
        row: a,
        cel: s.layerById(a)!.frames.first.id,
        at: const [],
      )),
    ];
    expect(shownIn(s), {c});
    s.rowSelectionVerbs.rowSelection.value = [
      LaneRowAddress(b, 'opacity'),
    ];
    expect(shownIn(s), {c});
  });

  test('what is selected in no cut stood in is none of it, and an undo that '
      'takes a selected row leaves the rest', () {
    final (:s, :a, b: _, :c) = threeRows();
    final d = drawingRow(s, const []);
    pick(s, [a, d]);
    soloOf(s).toggleLayerVisibilitySolo();
    expect(shownIn(s), {a, d});
    while (s.layers.byId(d) != null) {
      s.undo();
    }
    expect(s.layers.byId(a), isNotNull, reason: '⛔premise');
    expect(shownIn(s), {a});

    pick(s, [a, c]);
    s.cutVerbs.createCut();
    expect(s.layers.byId(a), isNull, reason: '⛔premise');
    expect(shownIn(s), {s.activeLayerId});
  });

  test('a track\'s conte rows selected are the rows of each cut come to, and '
      'its picture is waited for with them all', () {
    final s = EditorSessionManager(initialProject: conteTrackProject());
    addTearDown(s.dispose);
    Cut first() => s.repository.requireProject().tracks.first.cuts.first;
    Iterable<LayerId> contesOf(Cut cut) => [
      for (final row in cut.layers)
        if (row.kind == LayerKind.storyboard) row.id,
    ];
    final id = first().id;
    s
      ..selectCut(id)
      ..selectLayer(contesOf(first()).first);
    s.folders.addAttachedLayer(AttachedPlacement.above);
    s.selectTrackRow(conteTrackId);
    StoryboardToolbarPanelContext(s)
      ..copyFrame()
      ..pasteIndependentFrame();
    final other = s.repository
        .requireProject()
        .tracks
        .first
        .cuts
        .firstWhere((cut) => cut.id != id && contesOf(cut).isNotEmpty);
    expect(contesOf(other), hasLength(2), reason: '⛔premise');
    s.selectCut(other.id);
    final lands = s.activeLayerId!;
    s.selectCut(id);

    pick(s, [
      for (final row in contesOf(first()))
        projectionRowIdOf(conteTrackId, first(), row)!,
    ]);
    soloOf(s).toggleLayerVisibilitySolo();
    expect(shownIn(s), {...contesOf(first())});
    final told = soloOf(s).cutStoodOn(other, lands);
    s.selectCut(other.id);
    expect(shownIn(s), {...contesOf(other)});
    expect(
      [for (final layer in told.layers) (layer.id, layer.isVisible)],
      [
        for (final layer in s.requireActiveCut.layers)
          (layer.id, layer.isVisible),
      ],
    );
  });

  test('🚨it is no step, and tells nobody where no eye turns', () {
    final (:s, :a, :b, :c) = threeRows();
    soloOf(s).toggleLayerVisibilitySolo();
    final steps = s.historyManager.undoCount;
    var told = 0;
    s.addListener(() => told += 1);
    pick(s, [c]);
    expect(told, 0);
    pick(s, [c, a]);
    expect(told, 1);
    pick(s, [a, c]);
    expect(told, 1);
    pick(s, [b]);
    expect(told, 2);
    expect(s.historyManager.undoCount, steps);
    expect(
      [
        for (final row in soloOf(s).projectAsSaved.tracks.first.cuts.first
            .layers)
          if (row.kind.hasPictureEye) row.isVisible,
      ],
      everyElement(isTrue),
      reason: 'and the file has them all on',
    );
  });

  test('🎲in any order of selecting, letting go, standing and switching it, '
      'what shows is what is selected, or the one stood on', () {
    for (var seed = 1; seed <= 30; seed += 1) {
      final dice = math.Random(seed);
      final (:s, :a, :b, :c) = threeRows();
      final rows = [a, b, c];
      hide(s, rows[dice.nextInt(3)]);
      final before = eyesOf(s);
      var on = false;
      final told = <String>[];
      for (var step = 0; step < 30; step += 1) {
        final some = [
          for (final row in rows)
            if (dice.nextBool()) row,
        ];
        switch (dice.nextInt(5)) {
          case 0 || 1:
            told.add('pick $some');
            pick(s, some);
          case 2:
            told.add('let go');
            s.clearRowSelection();
          case 3:
            final row = rows[dice.nextInt(3)];
            told.add('stand on $row');
            s.standing.standOnRow(LayerRowAddress(row));
          case _:
            told.add('switch');
            on = !on;
            soloOf(s).toggleLayerVisibilitySolo();
        }
        final picked = {
          for (final row in s.rowSelection.value)
            if (row is LayerRowAddress) row.layerId,
        };
        final why = '#$seed $told';
        if (on) {
          expect(
            shownIn(s),
            picked.isEmpty ? {s.activeLayerId} : picked,
            reason: why,
          );
        } else {
          expect(eyesOf(s), before, reason: why);
        }
      }
    }
  });
}
