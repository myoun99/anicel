import 'dart:typed_data';
import 'dart:ui' show ImageByteFormat;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import '../helpers/device_viewport.dart';

import '../helpers/canvas_pill.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/project_background.dart';
import 'package:anicel/src/ui/brush/brush_canvas_panel.dart';
import 'package:anicel/src/ui/brush/brush_edit_cache_invalidation_sink.dart';
import 'package:anicel/src/ui/brush/canvas_floor_insets.dart';
import 'package:anicel/src/models/app_workspace_colors.dart';
import 'package:anicel/src/ui/widgets/app_scrollbar_lane.dart';
import 'package:anicel/src/ui/widgets/color_swatch_button.dart';
import 'package:anicel/src/ui/widgets/field_slider.dart';

import '../helpers/brush_canvas_fixture.dart';

/// R28 #9: the canvas surface colors.
///
/// Three contracts: the default paper is PURE white (it was 0xFFEDEDED,
/// the near-white the user spotted, spelled out separately in five
/// files); both swatches sit immediately right of the horizontal
/// scrollbar; and picking goes through the ONE shared color control so
/// restyling the picker restyles every caller.
void main() {
  test('R28 #9: the default paper is pure white, from one constant', () {
    expect(ProjectBackground.defaultPaperArgb, 0xFFFFFFFF);
    expect(ProjectBackground.defaultBackground.argb, 0xFFFFFFFF);
    expect(
      ProjectBackground.fromJson(const {}).argb,
      0xFFFFFFFF,
      reason: 'the JSON fallback reads the same constant',
    );
  });

  testWidgets('🚨the panel lays the FLOOR alone — the backdrop, all the way '
      'under where the pasteboard is: the canvas\'s planes are laid with '
      'its picture on its screen', (tester) async {
    // R2 #3, the three stage colours three PLACES, and their pixels on the
    // editing canvas: the_editing_canvas_lays_its_stage_on_its_screen_test.
    // ↩️The panel laid the pasteboard and an absent paper's checkerboard
    // by Flutter's rasteriser (`StagePlanesPainter`), and an O.L's other
    // cut had the same planes laid by the engine on the canvas's screen —
    // a turned edge and a corner up to 26 levels apart (card the-stage-
    // planes-on-one-rasteriser).
    await tester.binding.setSurfaceSize(const Size(900, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final frameKeys = BrushCanvasFixture.createFrameKeys();
    const backdrop = 0xFF102030;
    const pasteboard = 0xFF00A0FF;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RepaintBoundary(
            key: const ValueKey<String>('stage-capture'),
            child: BrushCanvasPanel(
              coordinator: BrushCanvasFixture.createCoordinator(
                frameKeys: frameKeys,
              ),
              availableFrameKeys: frameKeys,
              cacheInvalidationSink: BrushEditCacheInvalidationSink(),
              canvasSize: BrushCanvasFixture.canvasSize,
              backdropArgb: backdrop,
              pasteboardColor: pasteboard,
              // Zoomed out far enough that the panel shows the apron AND
              // what lies beyond it.
              viewport: seedFromRender(
                tester,
                CanvasViewport(zoom: 0.05, panX: 450, panY: 300),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey<String>('stage-capture')),
    );
    final image = boundary.toImageSync();
    late Uint8List bytes;
    await tester.runAsync(() async {
      final data = await image.toByteData(format: ImageByteFormat.rawRgba);
      bytes = data!.buffer.asUint8List();
    });
    image.dispose();
    int rgbAt(int x, int y) {
      final i = (y * 900 + x) * 4;
      return (bytes[i] << 16) | (bytes[i + 1] << 8) | bytes[i + 2];
    }

    // The corners of a 900×600 panel at 5% zoom are far outside the
    // apron.
    expect(rgbAt(2, 2), backdrop & 0xFFFFFF, reason: 'top-left corner');
    // The bottom-right corner of what the lanes leave: a docked panel's
    // scrollbars stand in lanes of their own on those edges (F-209).
    const lane = AppScrollbarLane.thin;
    expect(
      rgbAt((897 - lane).toInt(), (597 - lane).toInt()),
      backdrop & 0xFFFFFF,
      reason: 'bottom-right',
    );
    // Just outside the paper, inside the apron: the floor still — the
    // pasteboard there is the screen's.
    expect(
      rgbAt(450 - 12, 300 - 12),
      backdrop & 0xFFFFFF,
      reason: 'no pasteboard laid by the panel',
    );
  });

  testWidgets('🚨F-114: an ABSENT backdrop is the checkerboard where the '
      'floor is — and an absent pasteboard\'s or paper\'s is not the '
      'panel\'s to lay', (tester) async {
    // 유저 2026-09-15: 「없음버튼 누르면 없는상태. 즉 해당 용지부분이
    // 체크무늬되도록. 페이스트보드도 백그라운드도 동일하게」. The same stage
    // as the test above: the corner is backdrop, (438, 288) is apron, and
    // the paper begins at (450, 300). An absent pasteboard's and paper's
    // checkerboard, laid with the canvas's picture on its screen:
    // the_editing_canvas_lays_its_stage_on_its_screen_test.
    await tester.binding.setSurfaceSize(const Size(900, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final frameKeys = BrushCanvasFixture.createFrameKeys();
    const backdrop = 0xFF102030;
    const pasteboard = 0xFF00A0FF;

    Future<int Function(int x, int y)> capture({
      required bool backdropNone,
      required bool pasteboardNone,
      bool paperNone = false,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RepaintBoundary(
              key: const ValueKey<String>('stage-capture'),
              child: BrushCanvasPanel(
                coordinator: BrushCanvasFixture.createCoordinator(
                  frameKeys: frameKeys,
                ),
                availableFrameKeys: frameKeys,
                cacheInvalidationSink: BrushEditCacheInvalidationSink(),
                canvasSize: BrushCanvasFixture.canvasSize,
                backdropArgb: backdrop,
                backdropNone: backdropNone,
                pasteboardColor: pasteboard,
                pasteboardNone: pasteboardNone,
                paperNone: paperNone,
                // As the canvas area mounts it: the paper is the stack's,
                // laid under the canvas — none here, so the planes show
                // where it is. A panel without one lays a page of its own.
                viewportUnderlayBuilder: (_, _, _, _) =>
                    const SizedBox.expand(),
                viewport: seedFromRender(
                  tester,
                  CanvasViewport(zoom: 0.05, panX: 450, panY: 300),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const ValueKey<String>('stage-capture')),
      );
      final image = boundary.toImageSync();
      late Uint8List bytes;
      await tester.runAsync(() async {
        final data = await image.toByteData(format: ImageByteFormat.rawRgba);
        bytes = data!.buffer.asUint8List();
      });
      image.dispose();
      return (int x, int y) {
        final i = (y * 900 + x) * 4;
        return (bytes[i] << 16) | (bytes[i + 1] << 8) | bytes[i + 2];
      };
    }

    bool checker(int rgb) => rgb == 0xFFFFFF || rgb == 0xCCCCCC;
    // Two pixels a cell apart inside the paper: both its colours where the
    // checkerboard lies, whatever its phase.
    Set<int> paperPlace(int Function(int x, int y) shown) => {
      shown(460, 320),
      shown(468, 320),
    };

    final noBackdrop = await capture(backdropNone: true, pasteboardNone: false);
    expect(
      checker(noBackdrop(2, 2)),
      isTrue,
      reason: 'beyond the pasteboard, the absent backdrop is the checkerboard',
    );

    final noPasteboard = await capture(
      backdropNone: false,
      pasteboardNone: true,
    );
    expect(
      noPasteboard(2, 2),
      backdrop & 0xFFFFFF,
      reason: 'the backdrop that is there lies beyond the pasteboard',
    );
    expect(
      noPasteboard(438, 288),
      backdrop & 0xFFFFFF,
      reason: 'no checkerboard laid by the panel where the pasteboard is',
    );

    final noPaper = await capture(
      backdropNone: false,
      pasteboardNone: false,
      paperNone: true,
    );
    expect(
      paperPlace(noPaper),
      {backdrop & 0xFFFFFF},
      reason: 'no checkerboard laid by the panel where the paper is',
    );
  });

  testWidgets('유저 R4 #2: a canvas panel given NO stage colours takes the '
      'shell\'s', (tester) async {
    // The drawing floor dug the project's colours out of the session and
    // passed them down; the timesheet, the conte, the cut envelope and the
    // media viewer construct `BrushCanvasPanel` without them and so sat on
    // the CONSTANT DEFAULT — four canvas panels on hard black while the
    // floor followed the project. Nothing about that was visible in a test,
    // because every colour test passed the colours in explicitly.
    //
    // ↩️F-272 (below) took those four back out of the room, onto black on
    // purpose; the floor is who this pins now.
    //
    // ⚠️This test passes NONE, which is the whole point: it is the only
    // shape that can tell the scope apart from a default. Rip
    // `CanvasStageColors` back out of the panel and these pixels fall back
    // to #141517 and go red.
    await tester.binding.setSurfaceSize(const Size(900, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final frameKeys = BrushCanvasFixture.createFrameKeys();
    const backdrop = 0xFF102030;
    const pasteboard = 0xFF00A0FF;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CanvasStageColors(
            backdropArgb: backdrop,
            pasteboardArgb: pasteboard,
            child: RepaintBoundary(
              key: const ValueKey<String>('scoped-stage-capture'),
              child: BrushCanvasPanel(
                coordinator: BrushCanvasFixture.createCoordinator(
                  frameKeys: frameKeys,
                ),
                availableFrameKeys: frameKeys,
                cacheInvalidationSink: BrushEditCacheInvalidationSink(),
                canvasSize: BrushCanvasFixture.canvasSize,
                viewport: seedFromRender(
                  tester,
                  CanvasViewport(zoom: 0.05, panX: 450, panY: 300),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey<String>('scoped-stage-capture')),
    );
    final image = boundary.toImageSync();
    late Uint8List bytes;
    await tester.runAsync(() async {
      final data = await image.toByteData(format: ImageByteFormat.rawRgba);
      bytes = data!.buffer.asUint8List();
    });
    image.dispose();
    int rgbAt(int x, int y) {
      final i = (y * 900 + x) * 4;
      return (bytes[i] << 16) | (bytes[i + 1] << 8) | bytes[i + 2];
    }

    // The pasteboard the scope says is the panel's swatch's: the canvas's
    // screen lays the one the session shows, the scope's own source.
    expect(rgbAt(2, 2), backdrop & 0xFFFFFF, reason: 'backdrop from the scope');
  });

  testWidgets('유저 R4 #2: a panel\'s own colours still win over the shell — '
      'the fixtures and the dev harness mount outside it', (tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final frameKeys = BrushCanvasFixture.createFrameKeys();
    const scoped = 0xFF102030;
    const own = 0xFF902010;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CanvasStageColors(
            backdropArgb: scoped,
            pasteboardArgb: scoped,
            child: RepaintBoundary(
              key: const ValueKey<String>('override-stage-capture'),
              child: BrushCanvasPanel(
                coordinator: BrushCanvasFixture.createCoordinator(
                  frameKeys: frameKeys,
                ),
                availableFrameKeys: frameKeys,
                cacheInvalidationSink: BrushEditCacheInvalidationSink(),
                canvasSize: BrushCanvasFixture.canvasSize,
                backdropArgb: own,
                viewport: seedFromRender(
                  tester,
                  CanvasViewport(zoom: 0.05, panX: 450, panY: 300),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey<String>('override-stage-capture')),
    );
    final image = boundary.toImageSync();
    late Uint8List bytes;
    await tester.runAsync(() async {
      final data = await image.toByteData(format: ImageByteFormat.rawRgba);
      bytes = data!.buffer.asUint8List();
    });
    image.dispose();
    const i = (2 * 900 + 2) * 4;
    expect(
      (bytes[i] << 16) | (bytes[i + 1] << 8) | bytes[i + 2],
      own & 0xFFFFFF,
    );
  });

  testWidgets('🚨F-272: a canvas-base panel lies on BLACK — whatever the '
      'room says, its absences, or a colour handed to the panel itself', (
    tester,
  ) async {
    // 유저 2026-10-03: 「캔버스 베이스 패널들은 배경색 캔버스의 배경색
    // 따라가는데, 그냥 검정색 고정/통일」. The stage of the tests above: the
    // corner is backdrop, (438, 288) is where a pasteboard would be.
    await tester.binding.setSurfaceSize(const Size(900, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final frameKeys = BrushCanvasFixture.createFrameKeys();

    Future<int Function(int x, int y)> capture({
      bool canvasBase = true,
      bool none = false,
      int? own,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CanvasStageColors(
              backdropArgb: 0xFF102030,
              pasteboardArgb: 0xFF00A0FF,
              backdropNone: none,
              pasteboardNone: none,
              child: RepaintBoundary(
                key: const ValueKey<String>('canvas-base-capture'),
                child: BrushCanvasPanel(
                  coordinator: BrushCanvasFixture.createCoordinator(
                    frameKeys: frameKeys,
                  ),
                  availableFrameKeys: frameKeys,
                  cacheInvalidationSink: BrushEditCacheInvalidationSink(),
                  canvasSize: BrushCanvasFixture.canvasSize,
                  canvasBase: canvasBase,
                  backdropArgb: own,
                  viewport: seedFromRender(
                    tester,
                    CanvasViewport(zoom: 0.05, panX: 450, panY: 300),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const ValueKey<String>('canvas-base-capture')),
      );
      final image = boundary.toImageSync();
      late Uint8List bytes;
      await tester.runAsync(() async {
        final data = await image.toByteData(format: ImageByteFormat.rawRgba);
        bytes = data!.buffer.asUint8List();
      });
      image.dispose();
      return (int x, int y) {
        final i = (y * 900 + x) * 4;
        return (bytes[i] << 16) | (bytes[i + 1] << 8) | bytes[i + 2];
      };
    }

    // The control: the same stage as the floor stands in the room — so the
    // black below is the flag's doing, not a scope that never arrived. And
    // the panel that turns canvas-base next is the same State, re-reading.
    final floor = await capture(canvasBase: false);
    expect(floor(2, 2), 0x102030, reason: 'the floor: the room\'s backdrop');

    for (final (said, rgbAt) in [
      ('the room\'s colours', await capture()),
      ('the room\'s planes absent', await capture(none: true)),
      ('a backdrop of its own', await capture(own: 0xFF902010)),
    ]) {
      expect(rgbAt(2, 2), 0x000000, reason: 'the backdrop under $said');
      expect(
        rgbAt(438, 288),
        0x000000,
        reason: 'no pasteboard under $said — the stage is black there too',
      );
    }
  });

  testWidgets('R28 #9: both surface swatches mount right of the scrollbar, '
      'through the shared color control', (tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final frameKeys = BrushCanvasFixture.createFrameKeys();
    var paper = ProjectBackground.defaultPaperArgb;
    var pasteboard = AppWorkspaceColors.defaultPasteboardArgb;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BrushCanvasPanel(
            coordinator: BrushCanvasFixture.createCoordinator(
              frameKeys: frameKeys,
            ),
            availableFrameKeys: frameKeys,
            cacheInvalidationSink: BrushEditCacheInvalidationSink(),
            // A canvas standing on its own IS the floor, and that is where the
            // view controls live (법: 뷰 컨트롤은 바닥에만).
            paperColor: paper,
            onPaperColorChanged: (value) => paper = value,
            pasteboardColor: pasteboard,
            onPasteboardColorChanged: (value) => pasteboard = value,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final paperButton = find.byKey(
      const ValueKey<String>('canvas-paper-color-button'),
    );
    final pasteboardButton = find.byKey(
      const ValueKey<String>('canvas-pasteboard-color-button'),
    );
    // 유저 확정 2026-08-13: the swatches are no longer IN the pill. They
    // are the clearest case of "한 프로젝트에 한 번 만지는 것" — the rule
    // that decides what the pill shows — so they moved behind the gear
    // with the rest of the settings.
    expect(paperButton, findsNothing);
    await openViewSettings(tester);
    expect(paperButton, findsOneWidget);
    expect(pasteboardButton, findsOneWidget);
    expect(find.byType(ColorSwatchButton), findsNWidgets(2));

    // The ORDER the user asked for survives the move: paper first, then
    // the pasteboard around it, reading outwards from the paper in the
    // same order the two are stacked on screen.
    expect(
      tester.getRect(pasteboardButton).left,
      greaterThanOrEqualTo(tester.getRect(paperButton).right),
    );
    // And the panbar is no longer beside them at all — it floats.
    expect(find.byType(CanvasViewportHorizontalScrollbar), findsOneWidget);
  });

  testWidgets('R28 #9: the swatch opens the shared picker and edits commit', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(900, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final frameKeys = BrushCanvasFixture.createFrameKeys();
    final commits = <int>[];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BrushCanvasPanel(
            coordinator: BrushCanvasFixture.createCoordinator(
              frameKeys: frameKeys,
            ),
            availableFrameKeys: frameKeys,
            cacheInvalidationSink: BrushEditCacheInvalidationSink(),
            // A canvas standing on its own IS the floor, and that is where the
            // view controls live (법: 뷰 컨트롤은 바닥에만).
            // A THINNED paper: the pick below has to keep its alpha.
            paperColor: 0x80FFFFFF,
            onPaperColorChanged: commits.add,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // One tap more than it used to take: the swatch lives in the pill's
    // settings list now, and the picker opens from there.
    await tapInViewSettings(tester, 'canvas-paper-color-button');

    expect(
      find.byKey(const ValueKey<String>('color-picker-wheel')),
      findsOneWidget,
      reason: 'the shared picker opened in the shared sub-window',
    );

    // Drag on the wheel: a pick keeps the paper's own alpha.
    //
    // ⚠️Aimed at the RING, not at the box's edge. The wheel takes its
    // radius from `size.shortestSide`, so the moment the popup grew wider
    // than tall (F-23 widened it for the hex/RGB readout) the box's left
    // edge stopped being on the wheel at all.
    final wheel = find.byKey(const ValueKey<String>('color-picker-wheel'));
    final wheelRect = tester.getRect(wheel);
    await tester.dragFrom(
      wheelRect.center - Offset(wheelRect.shortestSide / 2 - 6, 0),
      const Offset(2, 2),
    );
    await tester.pumpAndSettle();

    expect(commits, isNotEmpty);
    for (final color in commits) {
      expect(
        (color >> 24) & 0xFF,
        0x80,
        reason: 'this read 「surfaces are opaque — never a stencil」 until '
            'F-114 (유저 2026-09-15: 「불투명도는 … 진짜 불투명도를 '
            '낮추는행위」): the canvas planes keep the alpha their window '
            'says, and a colour pick does not reset it',
      );
    }

    // A pointer-down outside dismisses (the shared window's rule, R27 #5).
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('color-picker-wheel')),
      findsNothing,
    );
  });

  testWidgets('🚨F-114: the BACKDROP swatch has 「없음」 and a real opacity, '
      'like the two planes beside it', (tester) async {
    // 유저 2026-09-15: 「페이스트보드, 백그라운드 설정에도 동일적용」 · 「없음버튼
    // 누르면 없는상태 … 페이스트보드도 백그라운드도 동일하게」. The absent-backdrop
    // pin above sets the flag on the panel; this one goes through the door
    // the user actually has.
    await tester.binding.setSurfaceSize(const Size(900, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final frameKeys = BrushCanvasFixture.createFrameKeys();
    final commits = <int>[];
    var nones = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BrushCanvasPanel(
            coordinator: BrushCanvasFixture.createCoordinator(
              frameKeys: frameKeys,
            ),
            availableFrameKeys: frameKeys,
            cacheInvalidationSink: BrushEditCacheInvalidationSink(),
            backdropArgb: 0xFF102030,
            onBackdropColorChanged: commits.add,
            onBackdropNone: () => nones += 1,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tapInViewSettings(tester, 'canvas-backdrop-color-button');
    final bar = tester.widget<FieldSlider>(
      find.byKey(const ValueKey<String>('color-picker-opacity')),
    );
    expect(bar.onChanged, isNotNull, reason: 'the backdrop keeps a real alpha');
    bar.onChanged!(0.25);
    await tester.pump();
    expect(commits, isNotEmpty);
    expect(
      commits.last >>> 24,
      (0.25 * 255).round(),
      reason: 'not forced back to opaque on the way out',
    );

    await tester.tap(find.byKey(const ValueKey<String>('color-picker-none')));
    await tester.pumpAndSettle();
    expect(nones, 1, reason: 'the backdrop can be absent');
  });
}
