import '../../helpers/a_canvas_standing_on_a_frame.dart';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';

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
import 'package:anicel/src/ui/brush/canvas_floor_insets.dart'
    show CanvasStageColors;
import 'package:anicel/src/ui/canvas/paper_background.dart'
    show absentPlaneDark;
import 'package:anicel/src/ui/editor_canvas_area.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/playback/frame_picture_view.dart';

import '../../helpers/panel_finders.dart' show frameOneToOne;

/// 🚨THE EDITING CANVAS LAYS ITS STAGE'S PLANES ON ITS SCREEN, with its
/// picture (`stagePlaneParts`, card the-stage-planes-on-one-rasteriser) —
/// the pasteboard where it is, an absent plane's checkerboard where that
/// plane would be — as the film lays its own and an O.L's other cut, a
/// guest of that screen, lays its: one rasteriser for every cut's planes.
/// The panel under it lays the floor alone (canvas_surface_colors_test).
void main() {
  opensTheEnginesScreens();
  const backdropArgb = 0xFFFF0000;
  const pasteboardArgb = 0xFF2050E0;
  const otherArgb = 0xFFE020C0;
  const paperArgb = 0xFF00FF00;

  /// A canvas small on the panel — one of its pixels to one of the
  /// display's ([frameOneToOne]) —: its pasteboard round it on the screen, the backdrop
  /// past the pasteboard's wall.
  EditorSessionManager aCanvas() {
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
              Cut(
                id: const CutId('a'),
                name: 'a',
                duration: 4,
                canvasSize: const CanvasSize(width: 480, height: 270),
                layers: [
                  Layer(
                    id: const LayerId('row'),
                    name: 'A',
                    frames: [Frame(id: const FrameId('cel'), duration: 1)],
                    timeline: {
                      0: const TimelineExposure.drawing(
                        FrameId('cel'),
                        length: 4,
                      ),
                    },
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
    s.projectSettings.setProjectBackdrop((argb: backdropArgb, none: false));
    s.projectSettings.setPasteboard((argb: pasteboardArgb, none: false));
    s.projectSettings.setProjectBackground(
      const ProjectBackground.color(paperArgb),
    );
    frameOneToOne(s);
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
          // The room's planes, as the workspace says them to its panels:
          // the floor's backdrop is the panel's.
          body: ListenableBuilder(
            listenable: s,
            builder: (context, child) {
              final planes = s.projectSettings.shownPlanes;
              return CanvasStageColors(
                backdropArgb: planes.backdrop.argb,
                pasteboardArgb: planes.pasteboard.argb,
                backdropNone: planes.backdrop.none,
                pasteboardNone: planes.pasteboard.none,
                child: child!,
              );
            },
            child: EditorCanvasArea(
              session: s,
              brushToolState: brushTool,
              cameraViewEnabled: cameraView,
              cameraDimOpacity: cameraDim,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// How many pixels of the canvas area are each colour.
  Future<Map<int, int>> colours(WidgetTester tester) async {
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
    final counts = <int, int>{};
    for (var offset = 0; offset < bytes.lengthInBytes; offset += 4) {
      final rgb =
          0xFF000000 |
          (bytes.getUint8(offset) << 16) |
          (bytes.getUint8(offset + 1) << 8) |
          bytes.getUint8(offset + 2);
      counts[rgb] = (counts[rgb] ?? 0) + 1;
    }
    return counts;
  }

  /// The canvas's own picture view: the one that carries the overlays.
  FramePictureView theCanvas(WidgetTester tester) => tester
      .widgetList<FramePictureView>(
        find.descendant(
          of: find.byType(EditorCanvasArea),
          matching: find.byType(FramePictureView),
        ),
      )
      .singleWhere((view) => view.carriesTheOverlays);

  Future<void> drainWarming(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
  }

  testWidgets('R2 #3: the three stage colours are three PLACES — the '
      'pasteboard round the paper, the backdrop beyond its wall — and the '
      'pasteboard is laid again in the colour it is given', (tester) async {
    // Both planes used to fill the whole panel, one over the other. That
    // is a stack for ALPHA and says nothing about WHERE either one is, so
    // an opaque pasteboard hid the backdrop everywhere and forever: three
    // colours in the settings, two of them ever visible, and changing the
    // pasteboard repainted what the user meant by "the background". Where
    // its wall is: stage_planes_clip_test.
    final s = aCanvas();
    addTearDown(s.dispose);
    await pumpArea(tester, s);
    final shown = await colours(tester);
    expect(shown[paperArgb], greaterThan(10000), reason: 'the paper: $shown');
    expect(
      shown[pasteboardArgb],
      greaterThan(10000),
      reason: 'the pasteboard round it, on its screen: $shown',
    );
    expect(
      shown[backdropArgb],
      greaterThan(10000),
      reason: 'the backdrop past the wall of the pasteboard: $shown',
    );

    s.projectSettings.setPasteboard((argb: otherArgb, none: false));
    await tester.pumpAndSettle();
    final again = await colours(tester);
    expect(
      (again[otherArgb], again[pasteboardArgb]),
      (shown[pasteboardArgb], null),
      reason: 'laid again where it was, in the colour it is given',
    );
    await drainWarming(tester);
  });

  testWidgets('🚨F-114: an ABSENT pasteboard is the checkerboard where it '
      'is, an absent paper where the paper is — and the planes that are '
      'there stay where they are', (tester) async {
    final s = aCanvas();
    addTearDown(s.dispose);
    await pumpArea(tester, s);
    final shown = await colours(tester);
    expect(shown[absentPlaneDark], isNull, reason: '⛔premise: $shown');

    s.projectSettings.setPasteboard((argb: pasteboardArgb, none: true));
    await tester.pumpAndSettle();
    final noPasteboard = await colours(tester);
    expect(noPasteboard[pasteboardArgb], isNull);
    expect(
      noPasteboard[absentPlaneDark],
      greaterThan(shown[pasteboardArgb]! ~/ 3),
      reason: 'the checkerboard where the pasteboard is: $noPasteboard',
    );
    expect(
      (noPasteboard[paperArgb], noPasteboard[backdropArgb]),
      (shown[paperArgb], shown[backdropArgb]),
      reason: 'the paper and the backdrop where they were',
    );

    s.projectSettings.setPasteboard((argb: pasteboardArgb, none: false));
    s.projectSettings.setProjectBackground(
      const ProjectBackground.color(paperArgb, none: true),
    );
    await tester.pumpAndSettle();
    final noPaper = await colours(tester);
    expect(noPaper[paperArgb], isNull);
    expect(
      noPaper[absentPlaneDark],
      greaterThan(shown[paperArgb]! ~/ 3),
      reason: 'the checkerboard where the paper is: $noPaper',
    );
    expect(
      (noPaper[pasteboardArgb], noPaper[backdropArgb]),
      (shown[pasteboardArgb], shown[backdropArgb]),
      reason: 'the pasteboard round it and the backdrop where they were',
    );
    await drainWarming(tester);
  });

  testWidgets('🚨a build that changes nothing it is laid from hands the '
      'screen what it handed it', (tester) async {
    // What it lays them with is kept while what it is laid from stays: the
    // screen tells one from another by identity, and one made anew at each
    // build would ask it for its frame again at each.
    final s = aCanvas();
    addTearDown(s.dispose);
    await pumpArea(tester, s);
    final laid = theCanvas(tester).around;
    expect(laid, isNotNull, reason: '⛔premise: the stage laid with it');

    s.selectFrameIndex(2);
    await tester.pumpAndSettle();
    expect(
      theCanvas(tester).picture.frameIndex,
      2,
      reason: '⛔premise: built again, at another frame',
    );
    expect(
      identical(theCanvas(tester).around, laid),
      isTrue,
      reason: 'the same planes, the same view: the same laying',
    );

    s.projectSettings.setPasteboard((argb: otherArgb, none: false));
    await tester.pumpAndSettle();
    expect(
      identical(theCanvas(tester).around, laid),
      isFalse,
      reason: 'another pasteboard: another laying',
    );
    await drainWarming(tester);
  });
}
