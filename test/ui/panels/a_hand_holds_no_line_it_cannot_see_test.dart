import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/cel_layers.dart';
import 'package:anicel/src/models/cel_layers_edited.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/services/playback/playback_scope.dart';
import 'package:anicel/src/services/project_lookup.dart'
    show layerAnywhereOrNull;
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/panels/layer_cel_row.dart';
import 'package:anicel/src/ui/panels/layers_panel.dart';
import 'package:anicel/src/ui/panels/layers_panel_view.dart';
import 'package:anicel/src/ui/session/tab_rail_wiring.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';

import '../../helpers/a_folder_made_by_hand.dart';
import '../../helpers/a_session_of_painted_rows.dart' show drawingRow;

/// 🚨H6 (유저 2026-08-21): 「접을 때 선택범위 바꿔서 사라진 건 선택 안 하게」 —
/// of the layer panel's lines too, whatever takes one off the panel. A cel
/// or an inner layer still selected where nobody sees it goes with the next
/// Delete, and no window asks (F-759, 상담 2027-01-01: selected in one cut
/// with every cel listed, deleted from the next).
void main() {
  late EditorSessionManager session;
  late CutId first;
  late CutId second;
  late LayerId folder;
  late LayerId row;
  late List<FrameId> cels;

  Frame cel(int index) => layerAnywhereOrNull(
    session.repository.requireProject(),
    row,
  )!.frameById(cels[index])!;
  CelNodeRowAddress node(int index, CelNodePlace at) =>
      CelNodeRowAddress((row: row, cel: cels[index], at: at));
  Set<SelectableRowAddress> held() => {
    ...session.rowSelectionVerbs.rowSelection.value,
  };

  /// A cut beside another: in it a row in a folder, of two cels of two
  /// layers each, those of the first in a folder of their own.
  setUp(() {
    session = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(session.dispose);
    first = session.requireActiveCut.id;
    session.cutVerbs.createCut();
    second = session.requireActiveCut.id;
    expect(second, isNot(first), reason: '⛔premise');
    session.selectCut(first);
    row = drawingRow(session, const [4]);
    cels = [
      for (final shown in celsFirstShownIn(session.layerById(row)!)) shown.cel,
    ];
    folder = groupTheActiveRowIntoAFolder(session);
    session.selectFrameIndex(0);
    session.celLayers
      ..add(row, cels[0])
      ..add(row, cels[1])
      ..folder([
        (row: row, cel: cels[0], at: const [0]),
        (row: row, cel: cels[0], at: const [1]),
      ], laying: laidPlain)
      ..turn((row: row, cel: cels[0], at: const [0]), collapsed: true)
      ..turn((row: row, cel: cels[0], at: const [0]), collapsed: false);
    expect(cel(0).layers.nodeAt(const [0, 1]), isA<CelLayer>());
  });

  Future<void> pump(WidgetTester tester, LayersPanelView view) async {
    await tester.binding.setSurfaceSize(const Size(520, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Material(
          child: ListenableBuilder(
            listenable: Listenable.merge([session, session.railView.drawn]),
            builder: (context, _) => LayersPanel(
              session: session,
              rail: TabRailWiring.of(session),
              view: view,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Every cel and layer inside one the panel shows.
  Set<SelectableRowAddress> shown(WidgetTester tester) => {
    for (final line in tester.widgetList<LayerCelRow>(
      find.byType(LayerCelRow),
    ))
      if (line.face.cel case final cel?)
        CelNodeRowAddress((
          row: line.face.layer.id,
          cel: cel.cel,
          at: line.face.at,
        )),
  };

  final ways = <String, (void Function(), Set<SelectableRowAddress> Function())>{
    'the folder its row is in shut': (
      () => session.folders.toggleLayerCollapsed(folder),
      () => {LayerRowAddress(folder)},
    ),
    'another cut gone to': (() => session.selectCut(second), () => const {}),
    'the empty film past the last cut stood in': (
      () {
        session.selectGlobalFrame(5000);
        expect(session.activeCutOrNull, isNull, reason: '⛔premise');
      },
      () => const {},
    ),
    'a run that went into another cut, and stopped': (
      () {
        final playback = session.playbackRig.playback;
        final film = session.repository.requireProject().tracks.single.cuts;
        playback
          ..play(scope: PlaybackScope.allCuts)
          ..seekToGlobalFrame(film.first.duration + 1)
          ..stop();
        expect(session.requireActiveCut.id, second, reason: '⛔premise');
      },
      () => const {},
    ),
    'the undo of its folder\'s opening': (() => session.undo(), () => const {}),
  };

  for (final view in const [
    LayersPanelView(pictures: LayersPanelPictures.none),
    LayersPanelView(allCels: true, pictures: LayersPanelPictures.none),
  ]) {
    for (final way in ways.keys) {
      testWidgets('🚨${view.allCels ? 'every cel' : 'the cel stood on'} '
          'listed: a line gone with $way is held no longer, and a Delete '
          'takes none', (tester) async {
        final (go, left) = ways[way]!;
        await pump(tester, view);
        final hand = <SelectableRowAddress>[
          node(0, const [0, 0]),
          node(0, const [0, 1]),
        ];
        expect(shown(tester), containsAll(hand), reason: '⛔premise');
        session.rowSelectionVerbs.rowSelection.value = hand;
        await tester.pumpAndSettle();
        expect(held(), hand.toSet(), reason: 'what is seen is held');

        go();
        await tester.pumpAndSettle();
        expect(shown(tester).intersection(hand.toSet()), isEmpty);
        expect(held(), left());
        if (left().isEmpty) {
          expect(session.rowsHoldWhatDeleteTakes, isFalse);
        }
        expect(cel(0).layers.layers, hasLength(2));
      });
    }
  }

  testWidgets('its attach group shut, a line of a row in it goes into the '
      'base', (tester) async {
    session.folders.addAttachedLayer(AttachedPlacement.above);
    final attached = session.activeLayerId!;
    await pump(
      tester,
      const LayersPanelView(allCels: true, pictures: LayersPanelPictures.none),
    );
    final cel = session.layerById(attached)!.frames.first.id;
    final line = CelNodeRowAddress((row: attached, cel: cel, at: const []));
    expect(shown(tester), contains(line), reason: '⛔premise');
    session.rowSelectionVerbs.rowSelection.value = [line];
    session.folders.setAttachFolds(row, {AttachedPlacement.above});
    session.handOffCurrentRowOnAttachFold(row, {AttachedPlacement.above});
    await tester.pumpAndSettle();
    expect(held(), {LayerRowAddress(row)});
  });

  test('🚨before the panel is drawn again, a Delete takes nothing of the cut '
      'left', () {
    session.rowSelectionVerbs.rowSelection.value = [node(0, const [0, 0])];
    expect(session.celNodesToDelete, hasLength(1), reason: '⛔premise');
    session.selectCut(second);
    expect(session.celNodesToDelete, isEmpty);
    expect(session.rowsHoldWhatDeleteTakes, isFalse);
  });
}
