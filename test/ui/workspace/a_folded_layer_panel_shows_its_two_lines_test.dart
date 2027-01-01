import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/cel_layers_edited.dart';
import 'package:anicel/src/models/layer.dart' show celsFirstShownIn;
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/ui/brush/canvas_floor_insets.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/panels/editor_panel_tabs.dart';
import 'package:anicel/src/ui/panels/inner_layer_hands.dart'
    show stepInnerLayer;
import 'package:anicel/src/ui/panels/layer_cel_row.dart';
import 'package:anicel/src/ui/panels/layers_folded_lines.dart';
import 'package:anicel/src/ui/panels/layers_panel.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/timeline/collapsed_row_overlay.dart';
import 'package:anicel/src/ui/timeline/timeline_layer_controls_row.dart'
    show layerRowSays;
import 'package:anicel/src/ui/widgets/row_plate.dart';

import '../../helpers/a_session_of_painted_rows.dart' show drawingRow;
import '../../helpers/named_finders.dart';
import '../../helpers/panel_sill.dart';
import '../../helpers/test_window.dart';
import '../../helpers/the_layer_panel.dart';
import '../../helpers/the_tree_goes_first.dart';

/// 🗣️F-771 (유저 2027-01-01): 「레이어패널에도 접힘 오버레이 ui 추가.
/// 셀박스/현 서있는 레이어 이렇게 2단구성으로」 — and (관제, the same day)
/// two lines always: with no cel under the playhead their place stays and
/// what is in it goes.
void main() {
  const region = EditorWorkspace.bottomGroupId;
  const rail = 'rail-L4';

  Finder keyed(String key) => find.byKey(ValueKey<String>(key));
  final folded = find.byType(LayersFoldedLines);
  final lines = find.descendant(of: folded, matching: find.byType(LayerCelRow));

  late EditorSessionManager session;
  late LayerId row;

  /// The app with the layer panel open in the left rail, standing on the
  /// first frame of a row whose one cel holds two layers.
  Future<void> pump(WidgetTester tester) async {
    openTestWindow(tester, const Size(1600, 1100));
    theTreesScreensGo(tester);
    await tester.pumpWidget(
      MaterialApp(theme: buildAppTheme(), home: const HomePage()),
    );
    await tester.pumpAndSettle();
    session = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session;
    row = drawingRow(session, const []);
    session.selectFrameIndex(0);
    session.celLayers.add(
      row,
      celsFirstShownIn(session.layerById(row)!).first.cel,
    );
    await tester.pumpAndSettle();
    await openTheLayerPanel(tester);
  }

  EditorPanelTabs groupOf(WidgetTester tester, String dock) => tester
      .widgetList<EditorPanelTabs>(find.byType(EditorPanelTabs))
      .singleWhere((group) => group.groupId == dock);

  Future<void> dockInTheRegion(WidgetTester tester) async {
    groupOf(tester, region).onPanelsDropped!(
      const PanelsInHand(
        tabIds: [EditorWorkspace.layersTabId],
        front: EditorWorkspace.layersTabId,
        fromGroupId: rail,
      ),
      0,
    );
    await tester.pumpAndSettle();
  }

  Future<void> fold(WidgetTester tester, String dock) async {
    await tester.tap(
      keyed(dock == region ? 'floating-bottom-collapse' : '$dock-collapse'),
    );
    await tester.pumpAndSettle();
  }

  /// What each line is of: the cel — two with no name of their own are
  /// written alike —, the place in it, and the name.
  List<String> said(WidgetTester tester) => [
    for (final LayerCelRow(:face) in tester.widgetList<LayerCelRow>(lines))
      '${face.cel?.cel.value} ${face.at} ${face.nameOf()}',
  ];

  for (final dock in [rail, region]) {
    testWidgets('🎯folded in $dock it lays the cel stood on and the layer '
        'stood on in it, as the open panel lays them, and takes them back as '
        'it opens', (tester) async {
      await pump(tester);
      // Wider than its rows need, so that how wide they are is the room's.
      await tester.drag(keyed('dock-resize-$rail'), const Offset(300, 0));
      await tester.pumpAndSettle();
      if (dock == region) await dockInTheRegion(tester);
      expect(folded, findsNothing);
      final cel = celsFirstShownIn(session.layerById(row)!).first.cel;
      Finder line(List<int> at) => find.named(
        ['layers-cel-row-$row', cel, ...at].join('-'),
      );
      final inner = session.layerById(row)!.frameById(cel)!.layers.placeOf(
        session.standingCelLayers.numberIn(
          row,
          session.layerById(row)!.frameById(cel)!,
        ),
      )!;
      Finder eye(List<int> at) => find.named(
        ['layers-cel-visibility-$row', cel, ...at].join('-'),
      );
      final open = (
        box: tester.getSize(line(const [])),
        inner: tester.getSize(line(inner)),
        eye: tester.getCenter(eye(inner)).dx,
      );

      await fold(tester, dock);

      expect(find.byType(LayersPanel), findsNothing);
      final faces = [
        for (final line in tester.widgetList<LayerCelRow>(lines)) line.face,
      ];
      expect([for (final face in faces) face.at], [
        const <int>[],
        inner,
      ]);
      expect(
        (
          box: tester.getSize(line(const [])),
          inner: tester.getSize(line(inner)),
          eye: tester.getCenter(eye(inner)).dx,
        ),
        open,
        reason: 'as tall, as wide, its buttons where they stood',
      );
      expect(
        tester.getTopLeft(line(inner)).dy,
        moreOrLessEquals(tester.getBottomLeft(line(const [])).dy),
      );
      expect(
        tester
            .widgetList<RowPlate>(
              find.descendant(of: folded, matching: find.byType(RowPlate)),
            )
            .map((plate) => (chromeless: plate.chromeless, says: plate.label)),
        [
          for (final stood in [false, true])
            (chromeless: true, says: layerRowSays(stood: stood)),
        ],
        reason: 'over the artwork, no row has a ground',
      );

      await fold(tester, dock);
      expect(folded, findsNothing);
      expect(find.byType(LayersPanel), findsOneWidget);
    });
  }

  testWidgets('🎯the layer walked to in the cel is the one the second line '
      'says', (tester) async {
    await pump(tester);
    await fold(tester, rail);
    final before = said(tester);

    stepInnerLayer(session, up: false);
    await tester.pumpAndSettle();
    final walked = said(tester);
    expect(walked.first, before.first);
    expect(walked.last, isNot(before.last));
    stepInnerLayer(session, up: true);
    await tester.pumpAndSettle();
    expect(said(tester), before);
  });

  testWidgets('🚨with every cel listed it is still the one stood on', (
    tester,
  ) async {
    await pump(tester);
    session.selectFrameIndex(4);
    session.createDrawingAtCurrentFrame();
    await tester.pumpAndSettle();
    await fold(tester, rail);
    final stood = said(tester);
    await fold(tester, rail);
    await pickPanelSetting(tester, 'layers', 'layers-view');
    expect(
      tester.widget<LayersPanel>(find.byType(LayersPanel)).view.allCels,
      isTrue,
      reason: '⛔premise',
    );

    await fold(tester, rail);
    expect(said(tester), stood);
    session.selectFrameIndex(0);
    await tester.pumpAndSettle();
    expect(said(tester).first, isNot(stood.first));
  });

  testWidgets('🚨on a frame of no cel both lines keep their place and say '
      'nothing, and nothing round them moves', (tester) async {
    await pump(tester);
    await fold(tester, rail);
    final height = tester.getSize(folded).height;
    final glass = find.descendant(
      of: folded,
      matching: find.byType(FoldedOverArtwork),
    );
    expect(height, tester.getSize(lines.first).height * 2);

    session.selectFrameIndex(10);
    await tester.pumpAndSettle();
    expect(
      session.frameVerbs.celForLayer(session.layerById(row)!, 10),
      isNull,
      reason: '⛔premise',
    );
    expect(tester.getSize(folded).height, height);
    expect(glass, findsOneWidget);
    expect(said(tester), ['null [] ']);

    session.selectFrameIndex(0);
    await tester.pumpAndSettle();
    expect(said(tester), hasLength(2));
  });

  testWidgets('🚨it is as tall as two of the open panel\'s lines, whatever '
      'size its pictures are', (tester) async {
    await pump(tester);
    final heights = <double>{};
    for (final pictures in ['none', 'medium', 'large']) {
      await pickPanelSetting(tester, 'layers', 'layers-pictures-$pictures');
      final line = tester.getSize(find.byType(LayerCelRow).first).height;
      await fold(tester, rail);
      expect(tester.getSize(folded).height, line * 2, reason: pictures);
      expect(tester.getSize(lines.last).height, line, reason: pictures);
      heights.add(line);
      await fold(tester, rail);
    }
    expect(heights, hasLength(3), reason: '⛔premise');
  });

  testWidgets('the region holds the two lines\' room off the canvas\'s bar, '
      'and no press lands on them', (tester) async {
    await pump(tester);
    await dockInTheRegion(tester);
    await fold(tester, region);
    expect(
      tester
          .widget<CanvasFloorInsets>(find.byType(CanvasFloorInsets))
          .overlay
          .bottom,
      tester.getSize(folded).height,
    );
    expect(lines.hitTestable(), findsNothing);
  });

  testWidgets('🚨in a rail narrower than its rows need they are cut at its '
      'edge', (tester) async {
    await pump(tester);
    await tester.drag(keyed('dock-resize-$rail'), const Offset(-1200, 0));
    await tester.pumpAndSettle();
    await fold(tester, rail);
    expect(tester.takeException(), isNull);
    expect(lines, findsNWidgets(2));
  });
}
