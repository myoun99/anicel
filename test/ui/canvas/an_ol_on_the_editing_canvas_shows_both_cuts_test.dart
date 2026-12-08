import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/a_cel_of_one_tile.dart';
import '../../helpers/a_move_lands.dart';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_background.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/editor_canvas_area.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';

/// 🗣️F-227 (유저 2026-09-29): 「컷ol은 두 컷이 동시에 존재하는 상태면서
/// 오버랩하는건데 아직까지도 이상한 상태임. 컷1이 fo하다가 갑자기 컷2가 fi하는
/// 상태」.
///
/// The PIXELS of the editing canvas standing inside an O.L. Paper is a green
/// sentinel and the backdrop red: the canvas used to thin the cut to the
/// BACKDROP there — a dip, half an O.L on each side of the boundary. The
/// other cut is what takes that share, and it brings its own paper.
void main() {
  opensTheEnginesScreens();
  const paperArgb = 0xFF00FF00;

  // Strict: two green papers mixed are exactly green, while a red wash of
  // even a quarter leaves red in the pixel.
  bool isPaper(int r, int g, int b) => g > 240 && r < 20 && b < 20;

  Cut cut(String id) => Cut(
    id: CutId(id),
    name: id,
    duration: 24,
    canvasSize: const CanvasSize(width: 320, height: 180),
    layers: [
      Layer(
        id: LayerId('row-$id'),
        name: 'A',
        frames: [Frame(id: FrameId('cel-$id'), duration: 1)],
        timeline: {
          0: TimelineExposure.drawing(FrameId('cel-$id'), length: 24),
        },
      ),
    ],
  );

  /// Green paper on a red backdrop, an O.L over frames 18..29, standing on
  /// the first cut's frame 21 — a quarter of the way into the dissolve.
  /// [partnered] false leaves a gap after the first cut instead of the
  /// second, so the O.L closes onto nothing.
  EditorSessionManager standingInAnOl({required bool partnered}) {
    final s = EditorSessionManager(
      initialProject: Project(
        id: const ProjectId('p'),
        name: 'P',
        createdAt: DateTime.utc(2026),
        tracks: [
          Track(
            id: const TrackId('t'),
            name: 'T',
            cuts: [
              cut('a'),
              if (partnered)
                cut('b')
              else
                cut('b').copyWith(leadingGapFrames: 48),
            ],
          ),
        ],
      ),
    );
    s.projectSettings.setProjectBackground(
      const ProjectBackground.color(paperArgb),
    );
    s.projectSettings.setProjectBackdrop((argb: 0xFFFF0000, none: false));
    s.transitions.updateTransitionInstructions({
      18: const InstructionEvent(instructionId: 'ol', length: 12),
    });
    s.selectFrameIndex(21);
    return s;
  }

  Future<void> pumpArea(WidgetTester tester, EditorSessionManager s) async {
    final brushTool = ValueNotifier<BrushToolState>(BrushToolState.defaults);
    final cameraView = ValueNotifier<bool>(false);
    final cameraDim = ValueNotifier<double>(0.5);
    addTearDown(brushTool.dispose);
    addTearDown(cameraView.dispose);
    addTearDown(cameraDim.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: EditorCanvasArea(
            session: s,
            brushToolState: brushTool,
            cameraViewEnabled: cameraView,
            cameraDimOpacity: cameraDim,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// How many pixels of the canvas area are paper, untinted.
  Future<int> paperPixels(WidgetTester tester) async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find
          .descendant(
            of: find.byType(EditorCanvasArea),
            matching: find.byType(RepaintBoundary),
          )
          .first,
    );
    final image = (await tester.runAsync(boundary.toImage))!;
    final bytes = (await tester.runAsync(
      () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
    ))!;
    image.dispose();
    var count = 0;
    for (var offset = 0; offset < bytes.lengthInBytes; offset += 4) {
      if (isPaper(
        bytes.getUint8(offset),
        bytes.getUint8(offset + 1),
        bytes.getUint8(offset + 2),
      )) {
        count += 1;
      }
    }
    return count;
  }

  /// How many pixels of the canvas area are a red cel alone, and how many
  /// that red with green come into it.
  Future<({int red, int mixed})> redsOf(WidgetTester tester) async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find
          .descendant(
            of: find.byType(EditorCanvasArea),
            matching: find.byType(RepaintBoundary),
          )
          .first,
    );
    final image = (await tester.runAsync(boundary.toImage))!;
    final bytes = (await tester.runAsync(
      () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
    ))!;
    image.dispose();
    var red = 0;
    var mixed = 0;
    for (var offset = 0; offset < bytes.lengthInBytes; offset += 4) {
      final (r, g, b) = (
        bytes.getUint8(offset),
        bytes.getUint8(offset + 1),
        bytes.getUint8(offset + 2),
      );
      if (r > 240 && g < 20 && b < 20) {
        red += 1;
      } else if (r > 100 && g > 40 && b < 20) {
        mixed += 1;
      }
    }
    return (red: red, mixed: mixed);
  }

  Future<void> drainWarming(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
  }

  testWidgets('inside an O.L the other cut takes the fade\'s share — its '
      'paper, not the backdrop', (tester) async {
    final s = standingInAnOl(partnered: true);
    addTearDown(s.dispose);
    await pumpArea(tester, s);
    expect(
      find.byKey(const ValueKey<String>('canvas-ol-partner')),
      findsOneWidget,
    );
    expect(
      await paperPixels(tester),
      greaterThan(5000),
      reason: 'two papers mixed are paper — no red dip',
    );
    await drainWarming(tester);
  });

  // 🗣️the-global-edit-canvas-shows-no-ol-overlap-Q1 (유저 2026-12-05,
  // 「당연히 겹쳐보여야함」): the track's own tab stands on a frame by the
  // track's axis (`selectGlobalFrame`), and there too the two cuts show
  // at once. Two green papers mixed are green whether or not the other
  // cut is drawn, so the cut stood in is painted red: the other cut's
  // paper has to come INTO it.
  for (final (frame, cutId) in [
    (21, const CutId('a')),
    (26, const CutId('b')),
  ]) {
    for (final eyeOpen in [true, false]) {
      final where = 'frame $frame, the eye ${eyeOpen ? 'open' : 'shut'}';
      testWidgets('stood on a track frame inside an O.L, the other cut is '
          'drawn into the one stood in — with the eye shut that cut alone '
          '($where)', (tester) async {
        final s = standingInAnOl(partnered: true);
        addTearDown(s.dispose);
        s.selectGlobalFrame(frame);
        await pumpArea(tester, s);
        await theMoveLands(tester, s);
        expect(s.activeCutId, cutId, reason: '⛔전제: $where');
        final cut = s.requireActiveCut;
        final row = cut.layers.firstWhere((layer) => layer.frames.isNotEmpty);
        s.pixelEditing.coordinator!.restoreSurfaceSnapshot(
          s.brushFrameKeyForCut(cut, row.id, row.frames.single.id),
          aCelFilled(cut.canvasSize, const [255, 0, 0, 255]),
        );
        if (!eyeOpen) {
          s.layerSwitches.toggleLayerVisibility(
            s.activeTrack.transitionLayer.id,
          );
        }
        await tester.pumpAndSettle();
        await drainWarming(tester);
        final (:red, :mixed) = await redsOf(tester);
        expect(red + mixed, greaterThan(1000), reason: '⛔전제: $where');
        expect(
          eyeOpen ? (red: 0, mixed: red + mixed) : (red: red + mixed, mixed: 0),
          (red: red, mixed: mixed),
          reason: eyeOpen
              ? '$where: the other cut\'s paper comes into the red'
              : '$where: no transition anywhere',
        );
      });
    }
  }

  testWidgets('CONTROL: an O.L closing onto a gap still thins to the '
      'backdrop — nothing else is there', (tester) async {
    final s = standingInAnOl(partnered: false);
    addTearDown(s.dispose);
    await pumpArea(tester, s);
    expect(
      find.byKey(const ValueKey<String>('canvas-ol-partner')),
      findsNothing,
    );
    expect(
      await paperPixels(tester),
      lessThan(500),
      reason: 'the paper is red-tinted — only its antialiased edge escapes',
    );
    await drainWarming(tester);
  });

  testWidgets('a ruler scrub across the boundary, into the O.L\'s second '
      'half, stands in the next cut — and the cut it left is the O.L\'s '
      'partner there: its paper, no wash', (tester) async {
    final s = standingInAnOl(partnered: true);
    addTearDown(s.dispose);
    await pumpArea(tester, s);
    // Down on the cut's own frame, then across the boundary: the move
    // crosses into the other cut (I-57 ②). ↩️It parked there, and the
    // track stack took the canvas.
    s.frameScrub.scrubGlobalFrame(21);
    s.frameScrub.scrubGlobalFrame(26);
    await theMoveLands(tester, s);
    await tester.pump();
    expect(s.activeCutId, const CutId('b'));
    expect(
      s.currentFrameIndex,
      8,
      reason: 'its own frame: the のりしろ the O.L asks puts its frame 0 at 18',
    );
    expect(
      find.byKey(const ValueKey<String>('canvas-ol-partner')),
      findsOneWidget,
      reason: 'the cut it left is the dissolve\'s other half',
    );
    expect(
      await paperPixels(tester),
      greaterThan(5000),
      reason: 'two papers mixed are paper — no red dip on this side either',
    );
    s.frameScrub.commitFrameScrub();
    await drainWarming(tester);
  });

  // 🗣️a-transition-row-turned-off-still-fades-in-the-cut (유저 2026-12-01):
  // 「눈을 끈 때의 이야기 맞아. 켰을때는 지금이랑 동일 … OL에서 자체적으로
  // FI FO 거는거같아서 그거 없애란거. 어디서보든 트랜지션 없는거처럼 맞음.」
  group('with the transition row\'s eye shut there is no transition '
      'anywhere', () {
    void shutTheEye(EditorSessionManager s) => s.layerSwitches
        .toggleLayerVisibility(s.activeTrack.transitionLayer.id);

    test('neither cut is thinned on its side of the boundary, nor screened',
        () {
      final s = standingInAnOl(partnered: true);
      addTearDown(s.dispose);
      final verbs = s.opacityVerbs;
      expect(
        verbs.activeCutEditingFadeOpacity(),
        lessThan(1),
        reason: 'CONTROL: open, the O.L thins the first cut on frame 21',
      );
      shutTheEye(s);
      for (final frame in [18, 21, 23]) {
        expect(verbs.activeCutEditingFadeOpacity(frameIndex: frame), 1);
        expect(verbs.activeCutEditingVeils(frameIndex: frame), isEmpty);
      }
      s.selectCut(const CutId('b'));
      for (final frame in [0, 3, 8, 11]) {
        expect(verbs.activeCutEditingFadeOpacity(frameIndex: frame), 1);
        expect(verbs.activeCutEditingVeils(frameIndex: frame), isEmpty);
      }
    });

    test('a fade in lays no screen', () {
      final s = standingInAnOl(partnered: true);
      addTearDown(s.dispose);
      s.transitions.updateTransitionInstructions({
        0: const InstructionEvent(instructionId: 'fi', length: 6),
      });
      final verbs = s.opacityVerbs;
      expect(
        verbs.activeCutEditingVeils(frameIndex: 2),
        isNotEmpty,
        reason: 'CONTROL: open, the F.I screens the cut on frame 2',
      );
      shutTheEye(s);
      expect(verbs.activeCutEditingVeils(frameIndex: 2), isEmpty);
      expect(verbs.activeCutEditingFadeOpacity(frameIndex: 2), 1);
    });

    test('where the cut lies does not change: its のりしろ is still there',
        () {
      final s = standingInAnOl(partnered: true);
      addTearDown(s.dispose);
      s.selectCut(const CutId('b'));
      final open = s.transitions.activeCutPlaceShown;
      shutTheEye(s);
      expect(s.transitions.activeCutPlaceShown, open);
      expect(open?.mediaStart, 18, reason: 'its own frame 0 stands at 18');
    });

    testWidgets('in its のりしろ the cut shows itself — not the cut before it, '
        'and no wash', (tester) async {
      final s = standingInAnOl(partnered: true);
      addTearDown(s.dispose);
      s.selectCut(const CutId('b'));
      s.selectFrameIndex(2);
      expect(s.editingGlobalFrame, 20, reason: 'before b\'s place at 24');
      await pumpArea(tester, s);
      expect(
        find.byKey(const ValueKey<String>('canvas-ol-partner')),
        findsOneWidget,
        reason: 'CONTROL: open, the cut before it is the O.L\'s other half',
      );
      shutTheEye(s);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('canvas-ol-partner')),
        findsNothing,
      );
      expect(
        await paperPixels(tester),
        greaterThan(5000),
        reason: 'its own paper, unwashed',
      );
      await drainWarming(tester);
    });
  });
}
