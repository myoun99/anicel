import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/core/floor_math.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_frame_range.dart';
import 'package:anicel/src/services/canvas_selection.dart';
import 'package:anicel/src/services/canvas_selection_region.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart' show CanvasTool;
import 'package:anicel/src/ui/canvas/canvas_selection_pill.dart'
    show SelectionNudgeWay;
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/shortcuts/editor_action_registry.dart';

import '../../helpers/a_move_lands.dart';
import '../../helpers/wait_window.dart' show theStepUnderWayLands;
import '../../helpers/app_icon_button_probe.dart';
import '../../helpers/cel_text_tool_harness.dart' show pumpFrames;
import '../../helpers/shared_pill.dart';
import '../../helpers/surface_rgba_in_place.dart';

/// 🗣️I-200 (유저 2026-12-08, through 관제): the selection pill's ▲▼◀▶ —
/// I-200-Q1 「상 · 하 · 좌 · 우 (TVP 와 같게)」, I-200-Q2 「창처럼 — 개미행렬
/// 안에서만 그림이 미끄러진다」: each press lands at once, inside the marquee
/// the picture moved a pixel, outside it nothing; a line crossing the ants
/// is cut there, and the line a slide leaves takes what lay outside. No
/// float; the buttons stand leftmost in the pill.
void main() {
  // The one drawable row's timeline: three single cels, a cel HELD for two
  // frames (3–4), an empty frame (5) and one more cel (6).
  const cels = ['c0', 'c1', 'c2', 'c3', 'c4'];
  const starts = {0: 'c0', 1: 'c1', 2: 'c2', 3: 'c3', 6: 'c4'};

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
                    layer.copyWith(
                      frames: [
                        for (final id in cels) Frame(id: FrameId(id), duration: 1),
                      ],
                      timeline: {
                        for (final MapEntry(key: at, value: id)
                            in starts.entries)
                          at: TimelineExposure.drawing(
                            FrameId(id),
                            length: id == 'c3' ? 2 : 1,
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

  Layer row(EditorSessionManager session) =>
      session.layers.firstWhere((l) => l.frames.length == cels.length);

  EditorWorkspace workspaceOf(WidgetTester tester) =>
      tester.widget<EditorWorkspace>(find.byType(EditorWorkspace));

  Future<EditorSessionManager> pump(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1700, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: fixture())),
    );
    await tester.pumpAndSettle();
    final session = workspaceOf(tester).session;
    session.selectLayer(row(session).id);
    session.selectFrameIndex(0);
    await tester.pump();
    await theMoveLands(tester, session);
    return session;
  }

  BrushFrameKey keyOf(EditorSessionManager session, String cel) =>
      session.brushFrameKeyForCut(
        session.requireActiveCut,
        row(session).id,
        PictureId.first(FrameId(cel)),
      );

  /// Where the picture is drawn: the canvas's middle tile, so the pill under
  /// a marquee there stands on the view whole, clear of the panels.
  ({int x, int y}) originOf(EditorSessionManager session) {
    final surface = session.pixelEditing.coordinator!.currentSurfaceOf(
      keyOf(session, 'c0'),
    );
    final size = surface.tileSize;
    return (
      x: surface.canvasSize.width ~/ 2 ~/ size * size,
      y: surface.canvasSize.height ~/ 2 ~/ size * size,
    );
  }

  /// [cel] holding [dots] alone — each a pixel at its spot, past [origin].
  void paint(
    EditorSessionManager session,
    String cel,
    Map<(int, int), List<int>> dots,
  ) {
    final key = keyOf(session, cel);
    final coordinator = session.pixelEditing.coordinator!;
    final base = coordinator.currentSurfaceOf(key);
    final size = base.tileSize;
    final origin = originOf(session);
    final tiles = <TileCoord, Uint8List>{};
    for (final MapEntry(key: (x, y), value: rgba) in dots.entries) {
      final (cx, cy) = (origin.x + x, origin.y + y);
      final pixels = tiles.putIfAbsent(
        TileCoord(x: floorDiv(cx, size), y: floorDiv(cy, size)),
        () => Uint8List(size * size * 4),
      );
      final at = ((cy % size) * size + cx % size) * 4;
      pixels.setRange(at, at + 4, rgba);
    }
    coordinator.restoreSurfaceSnapshot(
      key,
      base.putTiles([
        for (final MapEntry(key: coord, value: pixels) in tiles.entries)
          (coord: coord, tile: BitmapTile(size: size, pixels: pixels)),
      ]),
    );
  }

  /// [cel]'s RGBA at ([x], [y]) past [originOf], packed.
  int pixel(EditorSessionManager session, String cel, int x, int y) {
    final origin = originOf(session);
    return surfaceRgbaInPlace(
          session.pixelEditing.coordinator!.currentSurfaceOf(
            keyOf(session, cel),
          ),
          origin.x + x,
          origin.y + y,
        ) ??
        0;
  }

  const red = [255, 0, 0, 255];
  const blue = [0, 0, 255, 255];
  const green = [0, 255, 0, 255];
  const redAt = 0xFF0000FF;
  const blueAt = 0x0000FFFF;
  const greenAt = 0x00FF00FF;

  /// The marquee [left, right) × [top, bottom) past [originOf].
  CanvasSelectionRegion window(
    EditorSessionManager session, {
    int left = 10,
    int top = 10,
    int right = 20,
    int bottom = 20,
  }) {
    final origin = originOf(session);
    return CanvasSelectionRegion.shape(
      CanvasSelectionShape.rect(
        left: (origin.x + left).toDouble(),
        top: (origin.y + top).toDouble(),
        right: (origin.x + right).toDouble(),
        bottom: (origin.y + bottom).toDouble(),
      ),
    );
  }

  void marquee(
    EditorSessionManager session,
    CanvasSelectionRegion? region, {
    SelectionMaskOptions mask = SelectionMaskOptions.none,
  }) {
    session.pixelVerbs.pixelVerbCanvas = () => (
      region: region,
      argb: 0xFF000000,
      mask: mask,
    );
  }

  void nudge(EditorSessionManager session, SelectionNudgeWay way) =>
      session.pixelVerbs.nudgeStep(dx: way.dx, dy: way.dy).step();

  testWidgets('🚨like a window: inside the marquee the picture moves a '
      'pixel, outside it nothing — a line is cut at the ants, and the line '
      'it leaves takes what lay outside', (tester) async {
    final session = await pump(tester);
    // Three columns down past the window: one just outside its left edge,
    // its first and its last.
    paint(session, 'c0', {
      for (var y = 5; y < 25; y += 1) ...{
        (9, y): blue,
        (10, y): red,
        (19, y): green,
      },
    });
    marquee(session, window(session));

    nudge(session, SelectionNudgeWay.right);
    await tester.pump();

    expect(pixel(session, 'c0', 10, 15), blueAt, reason: 'taken in from '
        'outside — 「창처럼」');
    expect(pixel(session, 'c0', 11, 15), redAt, reason: 'moved a pixel');
    expect(pixel(session, 'c0', 19, 15), 0, reason: 'what it left');
    expect(pixel(session, 'c0', 20, 15), 0, reason: 'cut at the ants — the '
        'line does not leave the window');
    expect(pixel(session, 'c0', 9, 15), blueAt, reason: 'outside, kept');
    for (final y in [7, 22]) {
      expect(
        [pixel(session, 'c0', 10, y), pixel(session, 'c0', 11, y)],
        [redAt, 0],
        reason: 'past the window\'s top and bottom, nothing moved',
      );
      expect(pixel(session, 'c0', 19, y), greenAt);
    }

    session.historyManager.undo();
    await tester.pump();
    expect(
      [pixel(session, 'c0', 10, 15), pixel(session, 'c0', 19, 15)],
      [redAt, greenAt],
      reason: 'one undo',
    );
  });

  testWidgets('each of the four moves it its own way — 「상 · 하 · 좌 · 우」', (
    tester,
  ) async {
    final session = await pump(tester);
    marquee(session, window(session));
    for (final (way, x, y) in [
      (SelectionNudgeWay.up, 15, 14),
      (SelectionNudgeWay.down, 15, 16),
      (SelectionNudgeWay.left, 14, 15),
      (SelectionNudgeWay.right, 16, 15),
    ]) {
      paint(session, 'c0', {(15, 15): red});
      nudge(session, way);
      await tester.pump();
      expect(pixel(session, 'c0', x, y), redAt, reason: way.name);
      expect(pixel(session, 'c0', 15, 15), 0, reason: way.name);
    }
  });

  testWidgets('a frame range slides on every cel it names, a held cel once, '
      'as ONE undo — and no cel is made on an empty frame', (tester) async {
    final session = await pump(tester);
    for (final cel in ['c1', 'c2', 'c3']) {
      paint(session, cel, {(15, 15): red});
    }
    final exposuresBefore = Map.of(row(session).timeline);
    marquee(session, window(session));
    session.frameRangeSelection.value = TimelineFrameRangeSelection(
      layerId: row(session).id,
      startIndex: 1,
      endIndexExclusive: 6,
    );
    await tester.pump();

    nudge(session, SelectionNudgeWay.right);
    await tester.pump();

    for (final cel in ['c1', 'c2', 'c3']) {
      expect(pixel(session, cel, 16, 15), redAt, reason: cel);
    }
    expect(
      pixel(session, 'c3', 17, 15),
      0,
      reason: 'held over 3–4, slid once — not once a frame',
    );
    expect(row(session).timeline.keys.toSet(), exposuresBefore.keys.toSet());

    session.historyManager.undo();
    await tester.pump();
    for (final cel in ['c1', 'c2', 'c3']) {
      expect(pixel(session, cel, 15, 15), redAt, reason: '$cel — one undo');
    }
  });

  testWidgets('a feathered marquee slides softly at its edge — its softness '
      'is the one a paste lands by (「선택의 aa 따르게」)', (tester) async {
    final session = await pump(tester);
    paint(session, 'c0', {
      for (var y = 5; y < 25; y += 1) ...{(18, y): blue, (19, y): green},
    });
    marquee(
      session,
      window(session),
      mask: const SelectionMaskOptions(featherPx: 3),
    );

    nudge(session, SelectionNudgeWay.right);
    await tester.pump();

    final edge = pixel(session, 'c0', 19, 15);
    expect(edge, isNot(blueAt), reason: 'a hard window would take it whole');
    expect(edge, isNot(greenAt), reason: 'but it slid, in part');
    expect(
      (edge >> 16) & 0xFF,
      greaterThan(0),
      reason: 'the erase as soft as the stamp: what was there stays in it, '
          'in part',
    );
  });

  // 🗣️I-239 (유저 2027-01-02): 「동작은 선택도구 사용시 등장하는 알약의 오른쪽
  // 1px밀기등과 버튼 법 통일」 — with nothing selected, all of it.
  testWidgets('🎯with no marquee each cel a range names slides whole, what is '
      'off the canvas with it, a held one once — ONE undo', (tester) async {
    final session = await pump(tester);
    final off = -originOf(session).x - 20;
    for (final cel in ['c1', 'c2', 'c3']) {
      paint(session, cel, {
        (15, 15): red,
        (40, 90): [90, 60, 30, 120],
        (off, 15): blue,
      });
    }
    final thin = pixel(session, 'c1', 40, 90);
    marquee(session, null);
    session.frameRangeSelection.value = TimelineFrameRangeSelection(
      layerId: row(session).id,
      startIndex: 1,
      endIndexExclusive: 6,
    );
    await tester.pump();

    for (final (way, x, y) in [
      (SelectionNudgeWay.up, 0, -1),
      (SelectionNudgeWay.down, 0, 1),
      (SelectionNudgeWay.left, -1, 0),
      (SelectionNudgeWay.right, 1, 0),
    ]) {
      final steps = session.historyManager.undoCount;
      nudge(session, way);
      await tester.pump();
      for (final cel in ['c1', 'c2', 'c3']) {
        expect(
          [
            pixel(session, cel, 15, 15),
            pixel(session, cel, 15 + x, 15 + y),
            pixel(session, cel, 40 + x, 90 + y),
            pixel(session, cel, off, 15),
            pixel(session, cel, off + x, 15 + y),
          ],
          [0, redAt, thin, 0, blueAt],
          reason: '$cel ${way.name}',
        );
      }
      expect(session.historyManager.undoCount, steps + 1);
      session.historyManager.undo();
      await tester.pump();
      for (final cel in ['c1', 'c2', 'c3']) {
        expect(pixel(session, cel, 15, 15), redAt);
      }
    }
  });

  testWidgets('🎯slid off the canvas and back, the whole picture is what it '
      'was', (tester) async {
    final session = await pump(tester);
    final edge = -originOf(session).x;
    final dots = {
      for (var x = 0; x < 5; x += 1) (edge + x, 15): [200, 10 * x, 0, 255],
    };
    paint(session, 'c0', dots);
    List<int> line([int by = 0]) => [
      for (final (x, y) in dots.keys) pixel(session, 'c0', x + by, y),
    ];
    final was = line();
    marquee(session, null);

    for (var step = 0; step < 8; step += 1) {
      nudge(session, SelectionNudgeWay.left);
      await tester.pump();
    }
    expect(line(-8), was, reason: 'all of it off the canvas');
    for (var step = 0; step < 8; step += 1) {
      nudge(session, SelectionNudgeWay.right);
      await tester.pump();
    }
    expect(line(), was);
  });

  testWidgets('with no marquee and nothing drawn no step is taken', (
    tester,
  ) async {
    final session = await pump(tester);
    marquee(session, null);
    final steps = session.historyManager.undoCount;

    nudge(session, SelectionNudgeWay.right);
    await tester.pump();

    expect(session.historyManager.undoCount, steps);
  });

  group('in the shared pill', () {
    Finder shared(String name) => find.byKey(ValueKey<String>('shared-$name'));
    Finder button(SelectionNudgeWay way) => shared('nudge-${way.name}');

    testWidgets('🎯the four stand right of the colour edit\'s, in the '
        'selection pill\'s order, and slide the whole picture', (
      tester,
    ) async {
      final session = await pump(tester);
      await openSharedPill(tester);
      for (final way in SelectionNudgeWay.values) {
        expect(tester.appIconButton(button(way)).onPressed, isNull);
      }

      paint(session, 'c0', {(15, 15): red});
      session.selectFrameIndex(1);
      await tester.pumpAndSettle();
      session.selectFrameIndex(0);
      await tester.pumpAndSettle();
      await theMoveLands(tester, session);
      var left = tester.getRect(shared('colour-edit-button')).left;
      for (final way in SelectionNudgeWay.values) {
        final reading = tester.appIconButton(button(way));
        expect(reading.tooltip, way.label);
        final at = tester.getRect(button(way));
        expect(at.left, closeTo(left + at.width, 0.5), reason: way.name);
        left = at.left;
      }

      await tester.tap(button(SelectionNudgeWay.down));
      await pumpFrames(tester);
      await theStepUnderWayLands(tester);

      expect(pixel(session, 'c0', 15, 16), redAt);
      expect(pixel(session, 'c0', 15, 15), 0);
    });
  });

  group('in the pill', () {
    Finder inThePill(String keyValue) => find.descendant(
      of: find.byKey(const ValueKey<String>('selection-pill')),
      matching: find.byKey(ValueKey<String>('selection-pill-$keyValue')),
    );

    /// ⛔Not `pumpAndSettle` once the region is set, here or in a test
    /// after it: the selection layer mounts holding the region and its ants
    /// march from then on (🗣️F-671), so the wait dies on its own timeout.
    Future<EditorSessionManager> selectOnTheCanvas(WidgetTester tester) async {
      final session = await pump(tester);
      final workspace = workspaceOf(tester);
      final brush = workspace.brushTool!;
      brush.value = brush.value.copyWith(tool: CanvasTool.select);
      // Far enough right for the whole pill to stand clear of the panels,
      // and of the brush's own along their edge:
      // it does not move for the room (F-332), and its four are leftmost.
      workspace.canvasSelectionCommands!.setRegion(
        window(session, left: 710, top: 10, right: 720, bottom: 20),
      );
      await pumpFrames(tester);
      expect(
        find.byKey(const ValueKey<String>('selection-pill')),
        findsOneWidget,
        reason: '⛔premise',
      );
      return session;
    }

    testWidgets('the four stand leftmost, ▲▼◀▶ in that order, each named', (
      tester,
    ) async {
      await selectOnTheCanvas(tester);
      var left = double.negativeInfinity;
      const turns = {
        SelectionNudgeWay.up: 0,
        SelectionNudgeWay.down: 2,
        SelectionNudgeWay.left: 3,
        SelectionNudgeWay.right: 1,
      };
      const keys = {
        SelectionNudgeWay.up: EditorActionIds.selectionNudgeUp,
        SelectionNudgeWay.down: EditorActionIds.selectionNudgeDown,
        SelectionNudgeWay.left: EditorActionIds.selectionNudgeLeft,
        SelectionNudgeWay.right: EditorActionIds.selectionNudgeRight,
      };
      for (final way in SelectionNudgeWay.values) {
        final button = inThePill('nudge-${way.name}');
        expect(button, findsOneWidget, reason: way.name);
        final reading = tester.appIconButton(button);
        expect(reading.tooltip, way.label, reason: way.name);
        expect(reading.shortcuts, [keys[way]], reason: 'its key: ${way.name}');
        final glyph = tester.widget<RotatedBox>(
          find.descendant(of: button, matching: find.byType(RotatedBox)),
        );
        expect(
          (glyph.quarterTurns, (glyph.child! as Icon).icon),
          (turns[way], Icons.arrow_drop_up),
          reason: '${way.name}: ONE triangle, turned its way',
        );
        final at = tester.getRect(button).left;
        expect(at, greaterThan(left), reason: way.name);
        left = at;
      }
      expect(
        tester.getRect(inThePill('deselect')).left,
        greaterThan(left),
        reason: '「알약 맨 왼쪽」 — before the pill\'s own four',
      );
    });

    testWidgets('a press slides the picture inside the marquee at once, and '
        'the marquee stays', (tester) async {
      final session = await selectOnTheCanvas(tester);
      paint(session, 'c0', {(715, 15): red});
      final region = workspaceOf(tester).canvasSelectionCommands!.region;

      await tester.tap(inThePill('nudge-down'));
      await pumpFrames(tester);
      await theStepUnderWayLands(tester);

      expect(pixel(session, 'c0', 715, 16), redAt);
      expect(pixel(session, 'c0', 715, 15), 0);
      expect(
        workspaceOf(tester).canvasSelectionCommands!.region,
        region,
        reason: 'the ants stay — a window, not a float',
      );
    });
  });
}
