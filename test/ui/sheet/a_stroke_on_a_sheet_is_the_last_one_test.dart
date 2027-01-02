import 'dart:io';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/canvas_shape_kind.dart';
import 'package:anicel/src/models/shape_tool_options.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/services/last_stroke_slot.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/brush/canvas_floor_insets.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/session/project_file_door.dart' show SaveAsked;
import 'package:anicel/src/ui/sheet/sheet_ink_layer.dart';
import 'package:anicel/src/ui/sheet/sheet_shape_targets.dart';
import 'package:anicel/src/ui/sheet/sheet_windows.dart';
import 'package:anicel/src/ui/timesheet_tab_host.dart';

import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/opened_session.dart';
import '../../helpers/panel_finders.dart';
import '../../helpers/project_scratch_folder.dart';
import '../../helpers/the_tree_goes_first.dart';

/// THE HAND DREW ON A SHEET, AND THE APP KNOWS IT: Enter lays the last
/// stroke again where it was drawn (검증/서피스 2026-12-31, card enter-on-the-
/// conte-paper-lays-the-canvas-stroke-again), and a save a person asks for
/// has the line the pen is in the middle of (card a-save-lands-the-pen-on-a-
/// sheet-too).
void main() {
  opensTheEnginesScreens();

  /// The app over a new project, the timesheet's brush allowed.
  Future<EditorSessionManager> app(WidgetTester tester) async {
    tester.view
      ..physicalSize = const Size(1700, 1000)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    theTreesScreensGo(tester);
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: createDefaultProject())),
    );
    await tester.pumpAndSettle();
    tester
        .widget<TimesheetTabHost>(timesheetPanel())
        .onBrushAllowedChanged!(true);
    await tester.pumpAndSettle();
    return tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session;
  }

  final layer = inTimesheet(find.byType(SheetInkLayer));

  SheetInkLayer sheet(WidgetTester tester) =>
      tester.widget<SheetInkLayer>(layer);

  /// The middle of what the sheet's panel shows of its ink, and the window
  /// a press there writes in.
  (Offset, SheetWindow) onTheSheet(WidgetTester tester) {
    final at = tester.getCenter(layer);
    final viewport = sheet(tester).viewport;
    final paper =
        (tester.renderObject<RenderBox>(layer).globalToLocal(at) -
            Offset(viewport.panX, viewport.panY)) /
        viewport.zoom;
    return (at, sheetInkOwnerAt(sheet(tester).windows, paper)!);
  }

  BitmapSurface inkOf(WidgetTester tester, SheetWindow window) =>
      sheet(tester).sessionStateFor(window).canvasState.currentSurface;

  BitmapSurface canvasOf(EditorSessionManager s) =>
      s.pixelEditing.coordinator!.currentSurfaceOf(
        s.pixelEditing.coordinator!.activeFrameKey,
      );

  Map<TileCoord, List<int>> pixels(BitmapSurface surface) => {
    for (final MapEntry(key: at, value: tile) in surface.tiles.entries)
      if (tile.pixels.any((byte) => byte != 0)) at: [...tile.pixels],
  };

  Future<TestGesture> begin(WidgetTester tester, Offset at) async {
    final pen = await tester.startGesture(at, kind: PointerDeviceKind.stylus);
    for (var i = 0; i < 4; i += 1) {
      await tester.pump(const Duration(milliseconds: 16));
      await pen.moveBy(const Offset(6, 2));
    }
    await tester.pump(const Duration(milliseconds: 16));
    return pen;
  }

  Future<void> stroke(WidgetTester tester, Offset at) async {
    final pen = await begin(tester, at);
    await pen.up();
    await tester.pumpAndSettle();
  }

  testWidgets('🚨Enter lays the stroke drawn on a sheet again there, and '
      'writes nothing on the canvas', (tester) async {
    final s = await app(tester);
    // A stroke on the canvas asks for a cel to go into.
    s.createDrawingAtCurrentFrame();
    await tester.pumpAndSettle();
    await stroke(tester, visibleCanvasPoint(tester));
    final (at, window) = onTheSheet(tester);
    await stroke(tester, at);
    final (canvas, ink) = (pixels(canvasOf(s)), pixels(inkOf(tester, window)));
    expect((canvas.isNotEmpty, ink.isNotEmpty), (true, true));
    final steps = s.historyManager.undoCount;

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(pixels(canvasOf(s)), canvas, reason: 'the canvas is as it was');
    expect(pixels(inkOf(tester, window)), isNot(ink), reason: 'laid over');
    expect(s.historyManager.undoCount, steps + 1);

    s.undo();
    await tester.pumpAndSettle();
    expect(pixels(inkOf(tester, window)), ink);
  });

  testWidgets('a stroke on the canvas is the last one again, and one on a '
      'sheet put away is laid nowhere', (tester) async {
    final s = await app(tester);
    s.createDrawingAtCurrentFrame();
    await tester.pumpAndSettle();
    final (at, window) = onTheSheet(tester);
    await stroke(tester, at);
    await stroke(tester, visibleCanvasPoint(tester));
    final (canvas, ink) = (pixels(canvasOf(s)), pixels(inkOf(tester, window)));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    final again = pixels(canvasOf(s));
    expect(canvas, isNotEmpty, reason: '⛔premise');
    expect(again, isNot(canvas), reason: 'the canvas stroke, laid over');
    expect(pixels(inkOf(tester, window)), ink);

    await stroke(tester, at);
    final steps = s.historyManager.undoCount;
    tester
        .widget<TimesheetTabHost>(timesheetPanel())
        .onBrushAllowedChanged!(false);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(pixels(canvasOf(s)), again);
    expect(s.historyManager.undoCount, steps);
  });

  for (final options in const [
    ShapeToolOptions(),
    ShapeToolOptions(type: ShapeLineType.brush),
    ShapeToolOptions(part: ShapePart.lineAndFill, type: ShapeLineType.brush),
  ]) {
    testWidgets('a shape dragged on a sheet is laid again as a stroke is: '
        '${options.part.name}, ${options.type.name}', (tester) async {
      final s = await app(tester);
      final (at, window) = onTheSheet(tester);
      final tool =
          tester.widget<TimesheetTabHost>(timesheetPanel()).brushToolState!
              as ValueNotifier<BrushToolState>;
      tool.value = tool.value.copyWith(
        tool: CanvasTool.shape,
        drawShape: CanvasShapeKind.rect,
        shapeOptions: options,
      );
      await tester.pumpAndSettle();
      await stroke(tester, at);
      final box = pixels(inkOf(tester, window));
      expect(box, isNotEmpty);
      s.undo();
      await tester.pumpAndSettle();
      expect(pixels(inkOf(tester, window)), isEmpty);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(pixels(inkOf(tester, window)), box);
    });
  }

  testWidgets('every panel with ink on it tells the one slot', (tester) async {
    await app(tester);
    final menu = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .panelsMenu!;
    final told = <LastStrokeSlot?>{};
    for (final tab in [
      EditorWorkspace.timesheetTabId,
      EditorWorkspace.conteTabId,
      EditorWorkspace.envelopeTabId,
      EditorWorkspace.mediaViewerTabId,
      EditorWorkspace.mediaViewerSubTabId,
    ]) {
      menu.selectFloorTab(tab);
      await tester.pumpAndSettle();
      final scopes = tester.widgetList<SheetShapeScope>(
        find.descendant(
          of: find.byType(CanvasFloorInsets),
          matching: find.byType(SheetShapeScope),
        ),
      );
      expect(scopes, hasLength(1), reason: '⛔premise: $tab is on the floor');
      told.add(scopes.single.lastStroke);
    }
    expect(told, [isNotNull]);
  });

  /// Whether the file of a save [asked] now has ink in [window].
  Future<bool> saved(
    WidgetTester tester,
    EditorSessionManager s,
    SheetWindow window,
    SaveAsked asked,
  ) async => (await tester.runAsync(() async {
    final folder = await Directory.systemTemp.createTemp('anicel-sheet-pen');
    deleteAfterSessionEnds(folder);
    final path = '${folder.path}/scene.anicel';
    await s.projectDoor.saveProjectToFile(path, asked: asked);
    final read = await openedSession(path);
    addTearDown(read.dispose);
    final ink = read.renderCaches.timesheetInkStore.bakedSurfaceOrNull(
      window.key,
    );
    return ink != null && ink.tiles.isNotEmpty;
  }))!;

  testWidgets('🚨a save a person asks for with the pen down on a sheet has '
      'the line drawn so far', (tester) async {
    final s = await app(tester);
    final (at, window) = onTheSheet(tester);
    final steps = s.historyManager.undoCount;
    final pen = await begin(tester, at);
    expect(await saved(tester, s, window, SaveAsked.byAPerson), isTrue);
    await tester.pump();
    final landed = pixels(inkOf(tester, window));
    expect(s.historyManager.undoCount, steps + 1);

    // The line is down: the pen still on the sheet draws no more of it.
    await pen.moveBy(const Offset(20, 0));
    await pen.up();
    await tester.pumpAndSettle();
    expect(pixels(inkOf(tester, window)), landed);
    expect(s.historyManager.undoCount, steps + 1);
  });

  testWidgets('the clock\'s save leaves the pen its line', (tester) async {
    final s = await app(tester);
    final (at, window) = onTheSheet(tester);
    final steps = s.historyManager.undoCount;
    final pen = await begin(tester, at);
    expect(await saved(tester, s, window, SaveAsked.byTheClock), isFalse);
    expect(s.historyManager.undoCount, steps);
    await pen.up();
    await tester.pumpAndSettle();
    expect(pixels(inkOf(tester, window)), isNotEmpty);
    expect(s.historyManager.undoCount, steps + 1);
  });
}
