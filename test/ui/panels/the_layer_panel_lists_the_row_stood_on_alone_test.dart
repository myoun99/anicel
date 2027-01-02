import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/panels/layer_cel_row.dart';
import 'package:anicel/src/ui/panels/layers_panel.dart';
import 'package:anicel/src/ui/panels/layers_panel_view.dart';
import 'package:anicel/src/ui/session/tab_rail_wiring.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';

import '../../helpers/a_folder_written_around_a_row.dart';
import '../../helpers/a_session_of_painted_rows.dart'
    show drawingRow, mirrorsOn;
import '../../helpers/named_finders.dart';

/// 🗣️유저 2027-01-02 (card the-layer-panel-shows-the-stood-layer-alone):
/// 「지금 레이어 보기/모든 레이어 보기 이렇게 토글. 지금 레이어 보기+지금 셀
/// 보기로 하면 지금 레이어에 지금 셀만 나오는 아주 심플한 상태를 만들수있도록」.
///
/// The row stood on, whatever kind it is; and every hand on it does what it
/// does with every row listed.
void main() {
  const none = LayersPanelPictures.none;
  const alone = LayersPanelView(allLayers: false, pictures: none);
  const folder = LayerId('folder');

  /// A cut of a row under two attached to it, and one in a folder over them,
  /// three cels in each of the two that hold their own.
  late LayerId base;
  late LayerId rider;
  late LayerId member;

  EditorSessionManager sessionOfAll() {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    drawingRow(s, const []);
    base = drawingRow(s, const [2, 4]);
    rider = mirrorsOn(s, base, 2).first;
    s.selectLayer(base);
    member = drawingRow(s, const [2, 4]);
    writeAFolderAround(
      s.repository,
      cutId: s.activeCutId!,
      member: member,
      folderId: folder,
    );
    s.selectLayer(base);
    s.selectFrameIndex(0);
    return s;
  }

  Future<ValueNotifier<LayersPanelView>> pumpPanel(
    WidgetTester tester,
    EditorSessionManager session,
    LayersPanelView view,
  ) async {
    final shown = ValueNotifier(view);
    addTearDown(shown.dispose);
    await tester.binding.setSurfaceSize(const Size(520, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Material(
          child: ListenableBuilder(
            listenable: Listenable.merge([
              session,
              session.railView.drawn,
              shown,
            ]),
            builder: (context, _) => LayersPanel(
              session: session,
              rail: TabRailWiring.of(session),
              view: shown.value,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return shown;
  }

  /// The rows listed, and how many cels' lines stand under each.
  Map<LayerId, int> listed(EditorSessionManager session) => {
    for (final layer in session.layers)
      if (find.named('layers-layer-name-${layer.id}').evaluate().isNotEmpty)
        layer.id: find
            .byWidgetPredicate(
              (it) =>
                  it is LayerCelRow &&
                  it.face.layer.id == layer.id &&
                  it.face.node == null,
            )
            .evaluate()
            .length,
  };

  testWidgets('🗣️every layer or the one stood on, each with every cel or the '
      'one stood on', (tester) async {
    final session = sessionOfAll();
    final view = await pumpPanel(
      tester,
      session,
      const LayersPanelView(pictures: none),
    );
    final every = {for (final layer in session.layers) layer.id};
    expect(listed(session).keys.toSet(), every, reason: 'as it opens');
    expect(listed(session)[base], 1);

    view.value = view.value.copyWith(allCels: true);
    await tester.pumpAndSettle();
    expect(listed(session).keys.toSet(), every);
    expect(listed(session)[base], 3);

    view.value = view.value.copyWith(allLayers: false);
    await tester.pumpAndSettle();
    expect(listed(session), {base: 3});

    view.value = view.value.copyWith(allCels: false);
    await tester.pumpAndSettle();
    expect(listed(session), {base: 1});
  });

  testWidgets('it goes with the stand, to a row of any kind', (tester) async {
    final session = sessionOfAll();
    await pumpPanel(tester, session, alone);
    for (final row in [rider, member, folder, base]) {
      session.standOnRow(LayerRowAddress(row));
      await tester.pumpAndSettle();
      expect(listed(session).keys, [row]);
    }
  });

  testWidgets('a row a shut folder hides is listed where it is stood on', (
    tester,
  ) async {
    final session = sessionOfAll();
    await pumpPanel(tester, session, alone);
    session.folders.toggleLayerCollapsed(folder);
    session.selectLayer(member);
    await tester.pumpAndSettle();
    expect(session.activeLayerId, member, reason: '⛔premise');
    expect(listed(session).keys, [member]);
  });

  testWidgets('the one listed deleted, the one stood on next is', (
    tester,
  ) async {
    final session = sessionOfAll();
    await pumpPanel(tester, session, alone);
    session.selectLayer(member);
    await tester.pumpAndSettle();
    session.layerVerbs.deleteLayers([member], step: 'delete');
    await tester.pumpAndSettle();
    expect(session.layerById(member), isNull, reason: '⛔CONTROL');
    expect(listed(session).keys, [session.activeLayerId]);

    session.undo();
    await tester.pumpAndSettle();
    expect(listed(session).keys, [session.activeLayerId]);
  });

  testWidgets('its eye is its own, and no other row\'s', (tester) async {
    final session = sessionOfAll();
    await pumpPanel(tester, session, alone);
    for (final row in [base, rider, member]) {
      session.selectLayer(row);
      await tester.pumpAndSettle();
      await tester.tap(find.named('layers-layer-visibility-$row'));
      await tester.pumpAndSettle();
      expect([
        for (final layer in session.layers)
          if (!layer.isVisible) layer.id,
      ], [row]);
      session.undo();
      await tester.pumpAndSettle();
    }
  });

  testWidgets('🚨carried, it goes nowhere: no row is listed for it to go '
      'past, in or out of', (tester) async {
    final session = sessionOfAll();
    await pumpPanel(tester, session, alone);
    List<Object?> stack() => [
      for (final layer in session.layers)
        (layer.id, layer.folderId, layer.attachedToLayerId),
    ];
    final before = stack();
    final steps = session.historyManager.undoCount;
    for (final row in [base, rider, member, folder]) {
      for (final by in const [-400.0, -30.0, 30.0, 90.0, 400.0]) {
        session.standOnRow(LayerRowAddress(row));
        session.rowSelection.value = [LayerRowAddress(row)];
        await tester.pumpAndSettle();
        final hand = await tester.startGesture(
          tester.getCenter(find.named('layers-layer-name-$row')),
          kind: PointerDeviceKind.mouse,
        );
        for (var part = 1; part <= 4; part += 1) {
          await hand.moveBy(Offset(0, by / 4));
          await tester.pump();
        }
        await hand.up();
        await tester.pumpAndSettle();
        expect(stack(), before, reason: '$row by $by');
        expect(session.historyManager.undoCount, steps, reason: '$row by $by');
      }
    }
  });
}
