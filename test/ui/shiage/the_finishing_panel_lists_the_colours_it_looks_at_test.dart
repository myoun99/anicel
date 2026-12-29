import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/services/canvas_read_source.dart';
import 'package:anicel/src/ui/brush/tool_setting_rows.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/playback/playback_stillness.dart';
import 'package:anicel/src/ui/shiage/shiage_cels.dart';
import 'package:anicel/src/ui/shiage/shiage_colour_list.dart';
import 'package:anicel/src/ui/shiage/shiage_view.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';

import '../../helpers/a_canvas_standing_on_a_frame.dart'
    show opensTheEnginesScreens;
import '../../helpers/a_fill_on_a_session.dart';
import '../../helpers/a_fill_on_the_engine.dart' show celOfPixels;
import '../../helpers/rail_group_button.dart';
import '../../helpers/text_finders.dart';

/// 🗣️I-213 ⑤ (유저 2026-12-10, 「쓰인 색 목록」): the finishing panel lists
/// the colours of the cels its checks look at — the layer stood on, or all
/// that shows, as the eyedropper reads (-Q2) — most pixels first, the
/// faint pixels' colours in a fold shut till opened (-Q3 3), counted again
/// as the cels move and held still while a run plays; a row pressed picks
/// its colour, for the canvas to show alone (⑦, -Q4 1).
void main() {
  opensTheEnginesScreens();
  Finder key(String keyValue) => find.byKey(ValueKey<String>(keyValue));
  const canvas = CanvasSize(width: 8, height: 8);
  const ink = LayerId('ink');
  const paint = LayerId('paint');
  final inkCel = celOfPixels(canvas, {(1, 1): const [255, 0, 0, 255]});
  final paintCel = celOfPixels(canvas, {(2, 2): const [0, 255, 0, 255]});

  EditorSessionManager rows() => sessionOfRows(
    [drawingRow('ink'), drawingRow('paint')],
    canvasSize: canvas,
    cels: {(ink, theCel): inkCel, (paint, theCel): paintCel},
    standOn: paint,
  );

  test('looking at the layer stood on, its cel alone is counted', () {
    final session = rows();

    expect(shiageCelsOf(session, const ShiageView()), [paintCel]);
  });

  test('looking at all that shows, every row\'s cel is counted', () {
    final session = rows();

    expect(
      shiageCelsOf(
        session,
        const ShiageView(source: CanvasReadSource.display),
      ),
      [inkCel, paintCel],
    );
  });

  String? countOn(WidgetTester tester, String row) => tester
      .widget<Text>(
        find.descendant(of: key(row), matching: find.anyText()).last,
      )
      .data;

  Future<void> pumpTheList(
    WidgetTester tester, {
    required ValueNotifier<List<BitmapSurface>> cels,
    ValueNotifier<bool>? playing,
    ValueNotifier<ShiageView>? view,
    bool settle = true,
  }) async {
    final shown = view ?? ValueNotifier(const ShiageView());
    Widget list = ValueListenableBuilder(
      valueListenable: shown,
      builder: (context, view, _) => ShiageColourList(
        view: view,
        cels: (moves: cels, of: (_) => cels.value, giveWay: () async {}),
        onChanged: (next) => shown.value = next,
      ),
    );
    if (playing != null) {
      list = PlaybackStillness(playing: playing, child: list);
    }
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: SizedBox(width: 320, child: ToolSettingSurface(child: list)),
        ),
      ),
    );
    if (settle) {
      await tester.pumpAndSettle();
    }
  }

  BitmapSurface aCel(Map<(int, int), List<int>> pixels) =>
      celOfPixels(canvas, pixels);

  /// The list built again, and its count let land: a count gives way
  /// between its slices, past the frame that asked it.
  Future<void> countedAgain(WidgetTester tester) async {
    await tester.pump();
    await tester.pumpAndSettle();
  }

  testWidgets('the whole pixels\' colours stand most first, the faint '
      'pixels\' colours in a fold under them, shut till opened', (
    tester,
  ) async {
    final cels = ValueNotifier([
      aCel({
        (0, 0): const [0, 0, 255, 255],
        (1, 0): const [255, 0, 0, 255],
        (2, 0): const [255, 0, 0, 255],
        (3, 0): const [255, 0, 0, 40],
        (4, 0): const [9, 9, 9, 200],
      }),
    ]);
    await pumpTheList(tester, cels: cels);

    final rows = tester
        .widgetList<ToolSettingRow>(find.byType(ToolSettingRow))
        .map((row) => row.label)
        .toList();

    expect(rows.take(2), ['#FF0000', '#0000FF']);
    expect(countOn(tester, 'shiage-colour-#FF0000'), '2');
    expect(countOn(tester, 'shiage-colour-#0000FF'), '1');
    expect(find.text(AppText.strings.shiageFaintColours(2)), findsOneWidget);
    expect(key('shiage-faint-colour-#FF0000'), findsNothing);

    await tester.tap(key('shiage-faint-colours'));
    await tester.pumpAndSettle();

    expect(countOn(tester, 'shiage-faint-colour-#FF0000'), '1');
    expect(countOn(tester, 'shiage-faint-colour-#090909'), '1');
  });

  testWidgets('a row pressed picks its colour, again lets it go, and a '
      'colour picked stands while nothing holds it', (tester) async {
    final view = ValueNotifier(const ShiageView());
    final cels = ValueNotifier([
      aCel({
        (0, 0): const [255, 0, 0, 255],
        (1, 0): const [0, 0, 255, 255],
      }),
    ]);
    await pumpTheList(tester, cels: cels, view: view);

    await tester.tap(key('shiage-colour-#FF0000'));
    await tester.pumpAndSettle();
    await tester.tap(key('shiage-colour-#0000FF'));
    await tester.pumpAndSettle();

    expect(view.value.picked, {0xFF0000, 0x0000FF});

    cels.value = [
      aCel({(1, 0): const [0, 0, 255, 255]}),
    ];
    await countedAgain(tester);

    expect(countOn(tester, 'shiage-colour-#FF0000'), '0');

    await tester.tap(key('shiage-colour-#FF0000'));
    await tester.pumpAndSettle();

    expect(view.value.picked, {0x0000FF});
    expect(key('shiage-colour-#FF0000'), findsNothing);
  });

  testWidgets('a cel drawn on is counted again', (tester) async {
    final cels = ValueNotifier([
      aCel({(0, 0): const [255, 0, 0, 255]}),
    ]);
    await pumpTheList(tester, cels: cels);

    cels.value = [
      aCel({
        (0, 0): const [255, 0, 0, 255],
        (1, 0): const [255, 0, 0, 255],
      }),
    ];
    await countedAgain(tester);

    expect(countOn(tester, 'shiage-colour-#FF0000'), '2');
  });

  testWidgets('a count asked before the last lands for nothing, however '
      'late it ends', (tester) async {
    const wide = CanvasSize(width: 128 * 40, height: 8);
    final cels = ValueNotifier([
      celOfPixels(wide, {
        for (var tile = 0; tile < 40; tile += 1)
          (tile * 128, 0): const [255, 0, 0, 255],
      }),
    ]);
    await pumpTheList(tester, cels: cels, settle: false);

    cels.value = [
      aCel({(0, 0): const [0, 0, 255, 255]}),
    ];
    await countedAgain(tester);

    expect(key('shiage-colour-#0000FF'), findsOneWidget);
    expect(key('shiage-colour-#FF0000'), findsNothing);
  });

  testWidgets('while a run plays the list holds what it counted, and counts '
      'again as it stops', (tester) async {
    final playing = ValueNotifier(false);
    final cels = ValueNotifier([
      aCel({(0, 0): const [255, 0, 0, 255]}),
    ]);
    await pumpTheList(tester, cels: cels, playing: playing);

    playing.value = true;
    cels.value = [
      aCel({(0, 0): const [0, 0, 255, 255]}),
    ];
    await countedAgain(tester);

    expect(key('shiage-colour-#FF0000'), findsOneWidget);
    expect(key('shiage-colour-#0000FF'), findsNothing);

    playing.value = false;
    await countedAgain(tester);

    expect(key('shiage-colour-#FF0000'), findsNothing);
    expect(key('shiage-colour-#0000FF'), findsOneWidget);
  });

  testWidgets('in the app the panel counts the cel stood on, again as it is '
      'drawn on', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(theme: buildAppTheme(), home: const HomePage()),
    );
    await tester.pumpAndSettle();
    final session = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session;
    await tester.tap(railGroupButton('rail-L5'));
    await tester.pumpAndSettle();
    await tester.tap(key('panel-tab-${EditorWorkspace.shiageTabId}'));
    await tester.pumpAndSettle();

    final cut = session.requireActiveCut;
    final row = session.activeLayer!;
    final cel = session.brushFrameKeyForCut(
      cut,
      row.id,
      PictureId.first(row.frames.first.id),
    );
    final store = session.renderCaches.brushFrameStore;
    store.storeBakedSurface(
      cel,
      celOfPixels(cut.canvasSize, {(3, 3): const [0x12, 0x34, 0x56, 255]}),
    );
    store.markCelEdited(cel);
    await countedAgain(tester);

    expect(countOn(tester, 'shiage-colour-#123456'), '1');
  });
}
