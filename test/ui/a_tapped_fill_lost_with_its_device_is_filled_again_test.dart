import 'dart:typed_data';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/app_input_settings.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/native/engine_tile_ledger.dart';
import 'package:anicel/src/services/bitmap_surface_brush_commit.dart';
import 'package:anicel/src/services/brush_frame_editing_coordinator.dart';
import 'package:anicel/src/services/canvas_flood_fill.dart';
import 'package:anicel/src/ui/brush/brush_canvas_panel.dart';
import 'package:anicel/src/ui/brush/brush_edit_cache_invalidation_sink.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/canvas/active_stroke_overlay.dart';

import '../helpers/brush_canvas_fixture.dart';
import '../helpers/the_apps_engine_let_go.dart';

/// 🗣️유저 2026-11-21 (cel-originals-are-held-twice-in-ram-and-on-the-gpu-Q4):
/// 「Q2 대로 끝까지 — 기록이 있는 타일은 RAM 사본을 안 만든다」 — through a real
/// tap of the bucket: the tiles the cel holds once the fill lands are the
/// engine's alone, each keeping the stamp's landing as its record
/// (`StampLandsAgain`), so a rest copies none of them. Read once the app
/// stands on another engine, each is the fill laid again — what the tap
/// showed, not the empty cel it found.
///
/// ⚠️MERGED, as the app's main canvas mounts it (`paintsContent` false —
/// the stack lays the cel from its tiles on the engine). A view that draws
/// its own pictures reads each tile it shows back from the GPU
/// (`BitmapTileImageCache.pictureOfTile`, 🔬2026-11-27: both tiles of this
/// fill, read as the panel painted them), and a tile read back holds its
/// bytes here, record or none.
///
/// On the app's own engine, which the test loses.
void main() {
  late AppInputSettings savedInput;
  setUp(() {
    savedInput = AppInput.settings.value;
    AppInput.settings.value = savedInput.copyWith(
      touchDragOneFinger: CanvasTouchDragAction.draw,
    );
  });
  tearDown(() => AppInput.settings.value = savedInput);

  /// What the bucket flooded: a hard box across a tile edge.
  FillRange range() {
    const left = 100;
    const top = 20;
    const width = 60;
    const height = 40;
    return FillRange.over(
      FloodFillRegion(
        left: left,
        top: top,
        width: width,
        height: height,
        mask: Uint8List(width * height)..fillRange(0, width * height, 255),
      ),
    );
  }

  /// The tiles the cel holds once a finger taps the bucket at (120, 30).
  Future<Map<TileCoord, BitmapTile>> tapped(WidgetTester tester) async {
    final frameKeys = BrushCanvasFixture.createFrameKeys();
    final coordinator = BrushCanvasFixture.createCoordinator(
      frameKeys: frameKeys,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BrushCanvasPanel(
            // Each fill on a canvas of its own.
            key: UniqueKey(),
            coordinator: coordinator,
            availableFrameKeys: frameKeys,
            cacheInvalidationSink: BrushEditCacheInvalidationSink(),
            brushToolState: ValueNotifier(
              BrushToolState.defaults.copyWith(tool: CanvasTool.fill),
            ),
            fillRangeAt: (_, _) async => range(),
            // MERGED, as the app's main canvas stands: the stack lays the
            // cel, and this view takes the input alone.
            activeStrokeOverlayModel: ActiveStrokeOverlayModel(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final finger = await tester.startGesture(
      tester.getTopLeft(
            find.byKey(const ValueKey<String>('brush-canvas-view')),
          ) +
          const Offset(120, 30),
      kind: PointerDeviceKind.touch,
    );
    await tester.pump();
    await finger.up();
    await tester.pumpAndSettle();
    return _tilesOf(coordinator);
  }

  testWidgets('a bucket\'s fill, its device gone as it landed, is laid '
      'again on the next engine as the tap showed it', (tester) async {
    final shown = {
      for (final MapEntry(:key, :value) in (await tapped(tester)).entries)
        key: Uint8List.fromList(value.pixels),
    };
    final lost = await tapped(tester);
    expect(shown, hasLength(2), reason: '⛔premise: the fill crosses a tile');
    expect(lost.keys, shown.keys);
    expect(
      [for (final tile in lost.values) tile.isOnlyOnEngine],
      everyElement(isTrue),
      reason: '⛔premise: no copy of them is here',
    );
    final ledger = EngineTileLedger.instance;
    expect(
      [for (final tile in lost.values) ledger.madeBy(tile)],
      everyElement(isA<StampLandsAgain>()),
      reason: 'each keeps how it is laid again — a rest copies none',
    );

    theAppsEngineLostAndLetGo();

    for (final MapEntry(key: coord, value: tile) in lost.entries) {
      expect(tile.pixels, shown[coord], reason: 'the tile at $coord');
    }
  });
}

/// The tiles [coordinator]'s cel holds now.
Map<TileCoord, BitmapTile> _tilesOf(
  BrushFrameEditingCoordinator coordinator,
) => coordinator.currentSurfaceOf(coordinator.activeFrameKey).tiles;
