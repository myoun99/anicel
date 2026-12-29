import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/app_input_settings.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/canvas_read_source.dart';
import 'package:anicel/src/services/editing/default_cut_helpers.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/widgets/pill_strip.dart';

import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/panel_finders.dart';
import '../../helpers/settle_async.dart';
import '../../helpers/rail_group_button.dart';
import '../../helpers/surface_rgba_in_place.dart';

/// 🚨I-36 (유저 2026-09-24): 「범위를 보여주고」 + 「참조(보이는거 전부) …
/// 현재레이어」 — through the real app: the mode is picked on the fill's own
/// settings, the line under it names what the fill reads, and a tap on the
/// canvas reads exactly that.
///
/// ↩️The middle mode (the flagged layers) and the bucket beside it that
/// flagged the active layer went with I-92 (유저 2026-10-12: 「채우기도구에서
/// 채색참조 기반으로 채우기 이런식으로 구현되있는데, 그런버튼 삭제하고」) —
/// the rail's flag is the layer's clipping now.
///
/// The rig: a LINE layer under a COLOR layer, one red stroke on each, and a
/// blue fill tapped in the empty space between them. What the fill read is
/// what it went around — the stroke of a layer it read is a wall the blue
/// stops at; the stroke of a layer it did not read is floor it paints over.
void main() {
  const lineFrame = FrameId('fr-line-cel');
  const colorFrame = FrameId('fr-color-cel');
  const line = LayerId('fr-line');
  const color = LayerId('fr-color');
  const cutId = CutId('fr-cut');
  const red = 0xFFFF0000;
  const blue = 0xFF0000FF;
  const opaqueBlue = 0x0000FFFF;

  // The fill reads the frame's picture on the engine, and nothing holds a
  // test's app while that opens (`appEngineGetsReady`): a launch's hold is
  // what keeps a tap from coming before it.
  opensTheEnginesScreens();

  setUp(() => AppInput.settings.value = const AppInputSettings());
  tearDown(() => AppInput.settings.value = const AppInputSettings());

  Layer cel(LayerId id, FrameId frame) => Layer(
    id: id,
    name: id.value,
    frames: [
      Frame(id: frame, name: frame.spelling, duration: 1),
    ],
    timeline: {0: TimelineExposure.drawing(frame, length: 1)},
  );

  Project project() => Project(
    id: const ProjectId('fr-project'),
    name: 'Fill reads',
    createdAt: DateTime.utc(2026),
    tracks: [
      Track(
        id: const TrackId('fr-track'),
        name: 'Video Track',
        cuts: [
          Cut(
            id: cutId,
            name: cutId.value,
            duration: defaultCutDuration,
            canvasSize: defaultCutCanvasSize,
            layers: [
              cel(line, lineFrame),
              cel(color, colorFrame),
            ],
          ),
        ],
      ),
    ],
  );

  EditorWorkspace workspaceOf(WidgetTester tester) =>
      tester.widget<EditorWorkspace>(find.byType(EditorWorkspace));

  EditorSessionManager sessionOf(WidgetTester tester) =>
      workspaceOf(tester).session;

  List<int> pixelsOf(WidgetTester tester, LayerId layer, FrameId frame) {
    final coordinator = sessionOf(tester).pixelEditing.coordinator!;
    final surface = coordinator.currentSurfaceOf(
      BrushFrameKey(
        projectId: const ProjectId('fr-project'),
        trackId: const TrackId('fr-track'),
        cutId: cutId,
        layerId: layer,
        pictureId: PictureId.first(frame),
      ),
    );
    final size = surface.canvasSize;
    return [
      for (var y = 0; y < size.height; y += 4)
        for (var x = 0; x < size.width; x += 4)
          surfaceRgbaInPlace(surface, x, y) ?? 0,
    ];
  }

  Future<void> pumpFrames(WidgetTester tester, [int frames = 6]) async {
    for (var i = 0; i < frames; i += 1) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  Future<void> hold(WidgetTester tester, {CanvasTool? tool, int? argb}) async {
    final brush = workspaceOf(tester).brushTool!;
    brush.value = brush.value.copyWith(tool: tool, color: argb);
    await pumpFrames(tester);
  }

  Future<void> strokeAt(WidgetTester tester, Offset offset) async {
    final gesture = await tester.startGesture(
      visibleCanvasPoint(tester, offset: offset),
      kind: PointerDeviceKind.stylus,
    );
    await tester.pump();
    await gesture.moveBy(const Offset(24, 12));
    await tester.pump();
    await gesture.moveBy(const Offset(24, 12));
    await tester.pump();
    await gesture.up();
    await pumpFrames(tester);
  }

  Future<void> standOn(WidgetTester tester, LayerId layer) async {
    sessionOf(tester).selectLayer(layer);
    await pumpFrames(tester);
  }

  Finder segment(String label) => find.descendant(
    of: find.byKey(const ValueKey<String>('fill-source-segments')),
    matching: find.text(label),
  );

  String readout(WidgetTester tester) => tester
      .widget<Text>(find.byKey(const ValueKey<String>('fill-reads')))
      .data!;

  /// A window wide enough for the canvas beside the settings.
  Future<void> pumpApp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: project())),
    );
    await tester.pumpAndSettle();
  }

  /// A press on something in the tool settings — which scroll, so it is
  /// brought into view first.
  Future<void> press(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await pumpFrames(tester);
  }

  /// The tool settings ship closed, behind the second button of the left
  /// sub-strip; a second press closes them again, off the canvas.
  Future<void> toggleToolSettings(WidgetTester tester) async {
    await pressToolSettingsButton(tester);
    await tester.pumpAndSettle();
  }

  /// Opens the settings, picks [label] from the fill's reference segments,
  /// reads the line under them, and closes the settings again.
  Future<String> pickSource(WidgetTester tester, String? label) async {
    await toggleToolSettings(tester);
    if (label != null) {
      await press(tester, segment(label));
    }
    final reads = readout(tester);
    await toggleToolSettings(tester);
    return reads;
  }

  /// The two strokes, then the bucket in hand — standing on the COLOR layer.
  Future<void> pumpRig(WidgetTester tester) async {
    await pumpApp(tester);
    await hold(tester, argb: red);
    await standOn(tester, line);
    await strokeAt(tester, const Offset(-120, -60));
    await standOn(tester, color);
    await strokeAt(tester, const Offset(60, 40));
    await hold(tester, tool: CanvasTool.fill, argb: blue);
  }

  /// Taps the blue in, well away from both strokes, and reports which of
  /// them it went around: the line stroke's cells on the COLOR layer, and
  /// the color stroke's own cells.
  Future<({bool paintedOverLine, bool paintedOverColor})> fill(
    WidgetTester tester,
  ) async {
    final lineStroke = [
      for (final (i, pixel) in pixelsOf(tester, line, lineFrame).indexed)
        if (pixel != 0) i,
    ];
    final colorStroke = [
      for (final (i, pixel) in pixelsOf(tester, color, colorFrame).indexed)
        if (pixel != 0) i,
    ];
    expect(lineStroke, isNotEmpty, reason: '⛔CONTROL: the line was drawn');
    expect(colorStroke, isNotEmpty, reason: '⛔CONTROL: the color was drawn');
    expect(
      lineStroke.toSet().intersection(colorStroke.toSet()),
      isEmpty,
      reason: '⛔CONTROL: the two strokes lie apart',
    );

    await tester.tapAt(
      visibleCanvasPoint(tester, offset: const Offset(-150, 80)),
      kind: PointerDeviceKind.stylus,
    );
    expect(
      await settleAsync(
        tester,
        () => pixelsOf(tester, color, colorFrame).contains(opaqueBlue),
        beat: const Duration(milliseconds: 40),
        step: const Duration(milliseconds: 16),
      ),
      isTrue,
      reason: '⛔CONTROL: the bucket filled',
    );
    final after = pixelsOf(tester, color, colorFrame);
    return (
      paintedOverLine: lineStroke.every((i) => after[i] == opaqueBlue),
      paintedOverColor: colorStroke.every((i) => after[i] == opaqueBlue),
    );
  }

  testWidgets('「보이는거 전부」 — both strokes are walls', (tester) async {
    await pumpRig(tester);
    expect(
      await pickSource(tester, null),
      AppText.strings.toolReadsEveryVisibleLayer,
      reason: 'the first mode is where the fill starts',
    );

    final went = await fill(tester);
    expect(went.paintedOverLine, isFalse);
    expect(went.paintedOverColor, isFalse);
  });

  testWidgets('「현재레이어」 — only the current layer\'s stroke is a wall', (
    tester,
  ) async {
    await pumpRig(tester);
    expect(await pickSource(tester, AppText.strings.tlLayer), color.value);

    final went = await fill(tester);
    expect(went.paintedOverLine, isTrue, reason: 'the line is not read');
    expect(went.paintedOverColor, isFalse);
  });

  for (final (tool, held) in [
    ('fill', CanvasTool.fill),
    ('eyedropper', CanvasTool.eyedropper),
  ]) {
    testWidgets('the $tool offers the two, and a readout instead of a '
        'caption', (tester) async {
      await pumpApp(tester);
      await standOn(tester, color);
      await hold(tester, tool: held);
      await toggleToolSettings(tester);
      final segments = find.byKey(ValueKey<String>('$tool-source-segments'));
      expect(
        tester
            .widgetList<Pill>(
              find.descendant(of: segments, matching: find.byType(Pill)),
            )
            .map((pill) => (pill.key! as ValueKey<String>).value),
        [
          for (final offer in [
            CanvasReadSource.display,
            CanvasReadSource.layer,
          ])
            '$tool-source-${offer.name}',
        ],
      );
      final reads = find.byKey(ValueKey<String>('$tool-reads'));
      expect(
        tester.widget<Text>(reads).data,
        AppText.strings.toolReadsEveryVisibleLayer,
      );
      // ↩️Stood up, one answer a line, while three side by side folded
      // 「References」 — 유저 2026-10-10: 「채우기 참조는 왜 세로로 버튼이
      // 있는건지도 모르겠고」. A choice row like every other now.
      expect(
        tester.widget<PillStrip>(segments).axis,
        Axis.horizontal,
        reason: 'side by side, as every choice of the settings is',
      );
      await press(
        tester,
        find.descendant(
          of: segments,
          matching: find.text(AppText.strings.tlLayer),
        ),
      );
      expect(tester.widget<Text>(reads).data, color.value);
      bool lit(CanvasReadSource offer) => tester
          .widget<Pill>(
            find.byKey(ValueKey<String>('$tool-source-${offer.name}')),
          )
          .selected;
      expect(
        (lit(CanvasReadSource.display), lit(CanvasReadSource.layer)),
        (false, true),
      );
    });
  }
}
