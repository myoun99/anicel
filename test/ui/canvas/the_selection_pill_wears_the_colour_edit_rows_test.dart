import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart' show layerAcceptsBrushInput;
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/pixel_verb_settings.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/services/canvas_selection_region.dart';
import 'package:anicel/src/services/canvas_selection_shape.dart';
import 'package:anicel/src/services/cel_pixel_overwrite.dart'
    show CelPixelVerb;
import 'package:anicel/src/ui/brush/brush_tool_state.dart' show CanvasTool;
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/shortcuts/editor_action_registry.dart'
    show EditorActionIds;
import 'package:anicel/src/ui/timeline/colour_edit_rows.dart';
import 'package:anicel/src/ui/widgets/panel_flyout.dart';

import '../../helpers/app_icon_button_probe.dart';
import '../../helpers/wait_window.dart' show theStepUnderWayLands;
import '../../helpers/cel_text_tool_harness.dart' show pumpFrames;
import '../../helpers/surface_rgba_in_place.dart';

/// 🗣️I-191 (유저 2026-12-03): 「선택도구로 캔버스에서 선택해서 생기는 알약,
/// 색편집 버튼에 있는것도 전부 오른쪽에 더 넣기. 다만 색 삭제나 남기기는
/// 버튼누르면 추가로 팝오버 뜨도록. 거기에 막대랑 프리뷰버튼이랑 있는느낌.」
/// — and through 관제 the same day: 「버튼 쭉 나열하되, 추가 조작이
/// 필요한항목만 눌러서 추가 팝오버 띄우도록」.
void main() {
  const a = LayerId('row-a');
  const selectionPill = ValueKey<String>('selection-pill');
  const antiAlias = 'selection-pill-anti-alias';
  // The tile the cel is inked over: the canvas's middle one, so the pill
  // under a selection there stands on the view whole, clear of the panels.
  late TileCoord tile;

  /// A drawing row with one cel at the first frame.
  Project fixture() {
    final base = createDefaultProject();
    final track = base.tracks.first;
    final cut = track.cuts.first;
    final row = cut.layers.firstWhere(layerAcceptsBrushInput);
    return base.copyWith(
      tracks: [
        track.copyWith(
          cuts: [
            cut.copyWith(
              layers: [
                for (final layer in cut.layers)
                  if (layer.id == row.id)
                    row.copyWith(
                      id: a,
                      name: a.value,
                      frames: [Frame(id: FrameId('${a.value}-0'), duration: 1)],
                      timeline: {
                        0: TimelineExposure.drawing(
                          FrameId('${a.value}-0'),
                          length: 1,
                        ),
                      },
                    )
                  else
                    layer,
              ],
            ),
          ],
        ),
      ],
    );
  }

  EditorWorkspace workspaceOf(WidgetTester tester) =>
      tester.widget<EditorWorkspace>(find.byType(EditorWorkspace));

  BrushFrameKey celOf(EditorSessionManager session) =>
      session.brushFrameKeyForCut(
        session.requireActiveCut,
        a,
        PictureId.first(FrameId('${a.value}-0')),
      );

  BitmapSurface surfaceOf(EditorSessionManager session) =>
      session.pixelEditing.coordinator!.currentSurfaceOf(celOf(session));

  int alphaAt(EditorSessionManager session, int x, int y) =>
      (surfaceRgbaInPlace(surfaceOf(session), x, y) ?? 0) & 0xFF;

  /// The cel inked at alpha 100 over the canvas's middle tile, whole — then
  /// [tile].
  void ink(EditorSessionManager session) {
    final coordinator = session.pixelEditing.coordinator!;
    final base = surfaceOf(session);
    final size = base.tileSize;
    tile = TileCoord(
      x: base.canvasSize.width ~/ 2 ~/ size,
      y: base.canvasSize.height ~/ 2 ~/ size,
    );
    final pixels = Uint8List(size * size * 4);
    for (var at = 3; at < pixels.length; at += 4) {
      pixels[at] = 100;
    }
    coordinator.restoreSurfaceSnapshot(
      celOf(session),
      base.putTiles([
        (coord: tile, tile: BitmapTile(size: size, pixels: pixels)),
      ]),
    );
  }

  /// The tile's left half, in canvas coordinates.
  ({int left, int top, int right, int bottom}) leftHalf(
    EditorSessionManager session,
  ) {
    final size = surfaceOf(session).tileSize;
    return (
      left: tile.x * size,
      top: tile.y * size,
      right: tile.x * size + size ~/ 2,
      bottom: (tile.y + 1) * size,
    );
  }

  /// The app on the fixture, standing on the inked cel with the Select
  /// tool up and the tile's left half selected.
  ///
  /// ⛔Not `pumpAndSettle` once the region is set, here or in a test after
  /// it: the selection layer mounts holding the region and its ants march
  /// from then on (🗣️F-671), so the wait dies on its own timeout — and a
  /// test that fails there skips the tree's teardown, which reads as
  /// engine screens left unfreed. ↩️Settled till F-671: the ants stood
  /// still at the mount, the bug itself.
  Future<EditorSessionManager> selectOnTheCanvas(WidgetTester tester) async {
    addTearDown(
      () => PixelVerbSettings.settings.value = const PixelVerbSettings(),
    );
    await tester.binding.setSurfaceSize(const Size(1700, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: fixture())),
    );
    await tester.pumpAndSettle();
    final workspace = workspaceOf(tester);
    final session = workspace.session;
    session.selectLayer(a);
    session.selectFrameIndex(0);
    ink(session);
    final brush = workspace.brushTool!;
    brush.value = brush.value.copyWith(tool: CanvasTool.select);
    final half = leftHalf(session);
    workspace.canvasSelectionCommands!.setRegion(
      CanvasSelectionRegion.shape(
        CanvasSelectionShape.rect(
          left: half.left.toDouble(),
          top: half.top.toDouble(),
          right: half.right.toDouble(),
          bottom: half.bottom.toDouble(),
        ),
      ),
    );
    await pumpFrames(tester);
    expect(find.byKey(selectionPill), findsOneWidget, reason: '⛔premise');
    return session;
  }

  /// The 색 편집 list's rows as the menu builds them.
  List<PanelFlyoutItem> rowsOf(
    WidgetTester tester,
    EditorSessionManager session,
  ) => ColourEditRows(session)
      .rows(tester.element(find.byKey(selectionPill)))
      .whereType<PanelFlyoutItem>()
      .toList();

  Finder inThePill(String keyValue) => find.descendant(
    of: find.byKey(selectionPill),
    matching: find.byKey(ValueKey<String>('selection-pill-$keyValue')),
  );

  testWidgets('every row of the 색 편집 list stands in the pill, right of its '
      'four and in the list\'s order — each its row\'s name, icon and key', (
    tester,
  ) async {
    final session = await selectOnTheCanvas(tester);
    final rows = rowsOf(tester, session);
    expect(rows, hasLength(10), reason: '⛔premise: the list\'s ten');

    var left = tester.getRect(find.byKey(const ValueKey(antiAlias))).left;
    for (final row in rows) {
      final button = inThePill(row.keyValue);
      expect(button, findsOneWidget, reason: row.keyValue);
      final reading = tester.appIconButton(button);
      expect(reading.tooltip, row.label, reason: row.keyValue);
      expect(reading.icon, row.icon, reason: row.keyValue);
      if (row.glyph case final glyph?) {
        // 🗣️F-645: the colour convert wears the fill's bucket with its bar
        // — no icon, so the pill wears the row's glyph.
        expect(
          find.descendant(of: button, matching: find.byWidget(glyph)),
          findsOneWidget,
          reason: '${row.keyValue} wears its glyph',
        );
      }
      expect(reading.shortcuts, row.shortcuts, reason: row.keyValue);
      final at = tester.getRect(button).left;
      expect(at, greaterThan(left), reason: '${row.keyValue} — 「오른쪽에」');
      left = at;
    }
  });

  testWidgets('a row that runs as it is pressed runs the list\'s own verb — '
      'on the selection, and nowhere past it', (tester) async {
    final session = await selectOnTheCanvas(tester);
    final half = leftHalf(session);
    final inside = (x: half.left + 4, y: half.top + 4);
    final outside = (x: half.right + 4, y: half.top + 4);
    expect(
      (alphaAt(session, inside.x, inside.y), alphaAt(session, outside.x, 4)),
      (100, 0),
      reason: '⛔premise: the inked tile, and nothing past it',
    );
    expect(alphaAt(session, outside.x, outside.y), 100, reason: '⛔premise');

    await tester.tap(inThePill('shared-clear-pixels-button'));
    await pumpFrames(tester);
    await theStepUnderWayLands(tester);

    expect(alphaAt(session, inside.x, inside.y), 0, reason: '픽셀 비우기');
    expect(
      alphaAt(session, outside.x, outside.y),
      100,
      reason: 'past the selection, kept',
    );
    expect(
      find.byKey(const ValueKey<String>('shared-clear-pixels-button')),
      findsNothing,
      reason: 'it runs — no window with its row',
    );
  });

  testWidgets('a row with a bar opens a window of that one row — its bar and '
      'preview — and leaving it ends the preview', (tester) async {
    final session = await selectOnTheCanvas(tester);
    final preview = session.pixelVerbPreview;
    const ring = ValueKey<String>(
      '${EditorActionIds.editDeleteColour}-preview',
    );

    await tester.tap(inThePill('shared-delete-colour-button'));
    await pumpFrames(tester);

    expect(
      find.byKey(const ValueKey<String>('shared-delete-colour-tolerance')),
      findsOneWidget,
      reason: '「막대랑」',
    );
    expect(find.byKey(ring), findsOneWidget, reason: '「프리뷰버튼이랑」');
    for (final row in rowsOf(tester, session)) {
      expect(
        find.byKey(ValueKey<String>(row.keyValue)),
        row.keyValue == 'shared-delete-colour-button'
            ? findsOneWidget
            : findsNothing,
        reason: '${row.keyValue}: the one row, not the list',
      );
    }

    await tester.tap(find.byKey(ring));
    await pumpFrames(tester);
    expect(preview.verb, CelPixelVerb.deleteColour, reason: '⛔premise');

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await pumpFrames(tester);
    expect(find.byKey(ring), findsNothing, reason: 'the window closed');
    expect(preview.verb, isNull, reason: '「즉 체크해제됨」 — as the menu\'s');
  });

  testWidgets('a row that cannot run is a grey button, and lights when it '
      'can — the pastes, once the pixel board holds a piece', (tester) async {
    final session = await selectOnTheCanvas(tester);
    const paste = 'shared-paste-pixels-above-button';
    expect(
      session.appClipboard.pixels.piece,
      isNull,
      reason: '⛔premise: an empty board',
    );
    expect(tester.appIconButton(inThePill(paste)).onPressed, isNull);

    await tester.tap(inThePill('shared-copy-pixels-button'));
    await pumpFrames(tester);
    await theStepUnderWayLands(tester);

    expect(session.appClipboard.pixels.piece, isNotNull, reason: '⛔premise');
    expect(tester.appIconButton(inThePill(paste)).onPressed, isNotNull);
  });
}
