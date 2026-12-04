import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/core/display_filter.dart' show PictureLanding;
import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/models/camera_pose.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_background.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/storyboard_timeline_layout.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/transition_geometry.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/playback/playback_frame_mapping.dart';
import 'package:anicel/src/ui/canvas/stage_planes_painter.dart';
import 'package:anicel/src/ui/canvas/viewport_canvas_transform.dart'
    show renderSnappedViewport, viewportTransformMatrix;
import 'package:anicel/src/ui/playback/canvas_track_stack_view.dart';
import 'package:anicel/src/ui/playback/frame_picture_view.dart';
import 'package:anicel/src/ui/playback/frame_pictures.dart';
import 'package:anicel/src/ui/playback/layer_frame_image_cache.dart';
import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/settle_async.dart';

/// 🚨A UNIT THINNED AS ONE IS ONE PICTURE ON ITS TEXTURE
/// ([FramePictureView.planesUnder]): the cut an O.L brings in is its
/// pasteboard and its picture thinned as one image, and the engine lays the
/// two on the picture's texture — Flutter thins a texture, not the two on a
/// layer the size of the panel.
///
/// 🗣️유저 2026-12-01 (card a-conte-scrub-over-a-cut-ol-reset-the-gpu-
/// driver-on-the-main-pc): 「이 ol부분 자주 무겁거나 튕기는거같은데」.
///
/// What it must never cost: the pasteboard under the picture is there at
/// every frame — before the frame laid over it is up, the view paints it —,
/// lies once, and ends where the pasteboard ends.
void main() {
  opensTheEnginesScreens();
  const small = CanvasSize(width: 8, height: 8);
  const wide = CanvasSize(width: 16, height: 8);
  const backdrop = [0x20, 0x40, 0xC0, 0xFF];
  const pasteboard = [0x12, 0x34, 0x56, 0xFF];
  const pasteboardArgb = 0xFF123456;
  const screenSize = Size(140, 90);
  // The wide cut's pasteboard, and a little past it, on the screen.
  final view = CanvasViewport(zoom: 2, panX: 40, panY: 30);
  final screen = GlobalKey();

  Cut cutOf(String id, int duration, CanvasSize canvasSize) => Cut(
    id: CutId(id),
    name: id,
    layers: const [],
    duration: duration,
    canvasSize: canvasSize,
  );

  /// ONE track, cut-a [0,4) then cut-b [4,10), an O.L over [2,6): at frame
  /// 3 cut-a lies whole and cut-b over it at a third.
  final layout = buildStoryboardTimelineLayout(
    Project(
      id: const ProjectId('project'),
      name: 'Project',
      cameraSize: small,
      tracks: [
        Track(
          id: const TrackId('track-1'),
          name: 'One',
          cuts: [cutOf('cut-a', 4, small), cutOf('cut-b', 6, wide)],
        ),
      ],
      createdAt: DateTime.utc(2026),
    ),
  );
  List<TransitionSpan> spans(TrackId _) => const [
    (start: 2, length: 4, mark: CameraInstructionMarkType.ol),
  ];

  /// Pictures of cuts nothing is drawn on: the stage alone.
  StackRun stageAlone() {
    final images = LayerFrameImageCache(frameStore: BrushFrameStore());
    addTearDown(images.dispose);
    final store = aStoreOfPictures();
    addTearDown(store.dispose);
    final landings = ValueNotifier<int>(0);
    addTearDown(landings.dispose);
    return (
      landings: landings,
      pictures: FramePictures(
        store: store,
        layerImages: images,
        stackOf: (_) => const [],
        pageOf: (picture) => (
          canvasSize: picture.cut.canvasSize,
          pasteboardReach: PasteboardReach.whole,
          paintPaper: picture.paintPaper,
          paperBackground: ProjectBackground.defaultBackground,
        ),
      ),
    );
  }

  /// The film at [frame] seen through no camera, on a screen of its own.
  Widget theFilm(
    StackRun pictures,
    ValueNotifier<int?> frame, {
    int pasteboardArgb = pasteboardArgb,
    bool pasteboardNone = false,
    ProjectBackground background = ProjectBackground.defaultBackground,
  }) => MaterialApp(
    home: Align(
      alignment: Alignment.topLeft,
      child: RepaintBoundary(
        key: screen,
        child: SizedBox.fromSize(
          size: screenSize,
          child: CanvasTrackStackView(
            globalFrame: frame,
            positionsOf: (globalFrame) => resolveTrackStackContributions(
              layout: layout,
              spansOf: spans,
              globalFrameIndex: globalFrame,
            ),
            stackOf: (_, _) => const [],
            pictures: pictures,
            cameraFrameSize: small,
            cameraViewEnabled: false,
            cameraLanding: PictureLanding.smooth,
            cameraPoseOf: (_, _) => CameraPose(center: CanvasPoint(x: 4, y: 4)),
            viewport: view,
            backdropArgb: 0xFF2040C0,
            pasteboardArgb: pasteboardArgb,
            pasteboardNone: pasteboardNone,
            background: background,
          ),
        ),
      ),
    ),
  );

  Finder unitOf(String cut) =>
      find.byKey(ValueKey<Object>(('track-stack-unit', CutId(cut))));

  /// The painter the unit of [cut] lays its planes with, beside its
  /// picture — null where it lays none there.
  CustomPainter? planesBeside(WidgetTester tester, String cut) => tester
      .widgetList<CustomPaint>(
        find.descendant(of: unitOf(cut), matching: find.byType(CustomPaint)),
      )
      .first
      .painter;

  FramePictureView pictureOf(WidgetTester tester, String cut) => tester.widget(
    find.descendant(of: unitOf(cut), matching: find.byType(FramePictureView)),
  );

  /// Whether the box of [cut]'s picture paints anything of its own under
  /// its frame: a picture in its own layer beside the frame's — the frame's
  /// lies under the layers that cut it.
  bool paintsUnderItsFrame(WidgetTester tester, String cut) {
    final box = tester.renderObject(
      find.descendant(of: unitOf(cut), matching: find.byType(FramePictureView)),
    );
    var child = box.debugLayer!.firstChild;
    while (child != null) {
      if (child is PictureLayer) {
        return true;
      }
      child = child.nextSibling;
    }
    return false;
  }

  /// The screen's pixel the canvas's point ([x], [y]) is shown on.
  (int, int) onScreen(double x, double y) {
    final at = MatrixUtils.transformPoint(
      viewportTransformMatrix(renderSnappedViewport(view, 1)),
      Offset(x, y),
    );
    expect(
      (Offset.zero & screenSize).deflate(2).contains(at),
      isTrue,
      reason: '⛔premise: ($x, $y) is on the screen, at $at',
    );
    return (at.dx.floor(), at.dy.floor());
  }

  List<int> pixel(Shot shot, (int, int) at) {
    final (x, y) = at;
    final from = (y * shot.width + x) * 4;
    return shot.rgba.sublist(from, from + 4);
  }

  /// [colour] within a level a channel of [wanted]: a blend rounded once
  /// more or less on its way to the screen.
  void expectNear(
    List<int> colour,
    List<int> wanted, {
    required String reason,
  }) {
    expect(
      [for (var at = 0; at < 4; at += 1) (colour[at] - wanted[at]).abs() <= 1],
      everyElement(isTrue),
      reason: '$reason — $colour, wanted $wanted',
    );
  }

  final wallOfTheSmall = small.pasteboardAt(PasteboardReach.whole).rect;
  final wallOfTheWide = wide.pasteboardAt(PasteboardReach.whole).rect;

  /// The three places that tell where the wide cut's pasteboard lies, at
  /// [share] over the small cut whole — a third at frame 3, two at frame
  /// 4: on both pasteboards, on the wide one's alone, and past both — the
  /// film's floor.
  Future<void> expectTheStage(
    WidgetTester tester, {
    required String when,
    double share = 1 / 3,
    List<int> colour = pasteboard,
  }) async {
    final shot = await shotOf(tester, screen);
    expectNear(
      pixel(shot, onScreen(wallOfTheSmall.left + 2, wallOfTheSmall.top + 2)),
      colour,
      reason: '$when: one pasteboard over the other is the pasteboard',
    );
    expectNear(
      pixel(
        shot,
        onScreen((wallOfTheSmall.right + wallOfTheWide.right) / 2, 4),
      ),
      [
        for (var at = 0; at < 4; at += 1)
          (backdrop[at] + (colour[at] - backdrop[at]) * share).round(),
      ],
      reason: '$when: past the small cut\'s pasteboard, the wide cut\'s lies '
          'at its share over the floor — there under its picture, and once',
    );
    expect(
      pixel(shot, onScreen(wallOfTheWide.right + 3, 4)),
      backdrop,
      reason: '$when: past its pasteboard the cut lays nothing — the floor, '
          'whole',
    );
  }

  testWidgets('🚨the cut an O.L brings in shows its pasteboard under its '
      'picture at every frame — painted by its view till a frame laid over '
      'it is up, and in that frame from there on: no picture beside the '
      'texture, cut where the pasteboard ends', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    final pictures = stageAlone();
    await itsToolsOpen(tester, pictures.pictures.store);
    final frame = ValueNotifier<int?>(3);
    addTearDown(frame.dispose);
    await tester.pumpWidget(theFilm(pictures, frame));

    expect(
      wallOfTheWide.right,
      greaterThan(wallOfTheSmall.right),
      reason: '⛔premise: the wide cut\'s pasteboard reaches past the small',
    );
    expect(
      paintsUnderItsFrame(tester, 'cut-b'),
      isTrue,
      reason: '⛔premise: no frame of the cut coming in is up — its view '
          'paints its planes',
    );
    await expectTheStage(tester, when: 'before its frame is up');

    expect(
      await settleAsync(tester, () => !paintsUnderItsFrame(tester, 'cut-b')),
      isTrue,
      reason: 'LIVENESS: a frame laid over the pasteboard comes up, and the '
          'view paints nothing under it — the unit\'s fade thins a texture',
    );
    await expectTheStage(tester, when: 'its frame up');

    // Past the O.L the cut is whole: its planes its unit's again, and its
    // picture laid over none — the frame up, laid over the pasteboard,
    // stands meanwhile, cut where it ends.
    frame.value = 7;
    await tester.pump();
    expect(planesBeside(tester, 'cut-b'), isA<StagePlanesPainter>());
    final whole = await shotOf(tester, screen);
    expect(
      pixel(whole, onScreen(wallOfTheWide.right + 3, 4)),
      backdrop,
      reason: 'the frame laid over its ground, shown by a unit whole: cut at '
          'the pasteboard\'s end still',
    );
    expectNear(
      pixel(whole, onScreen(wallOfTheWide.right - 3, 4)),
      pasteboard,
      reason: 'the pasteboard whole',
    );
    // Its own frame, laid over none, comes up on the textures that held
    // the pasteboard: drawn again whole, none of the ground left on them.
    await lendBothClocks(tester, rounds: 3);
    final over = await shotOf(tester, screen);
    expect(
      pixel(over, onScreen(wallOfTheWide.right + 3, 4)),
      backdrop,
      reason: 'whole, its frames are laid over none: a texture that held '
          'one over the pasteboard is drawn again, every texel '
          '(EngineStackScreen.show)',
    );
    expectNear(
      pixel(over, onScreen(wallOfTheWide.right - 3, 4)),
      pasteboard,
      reason: 'the pasteboard whole, its unit\'s',
    );

    // Back into the O.L, the same box: its unit lays no planes beside it
    // from this build on, and the frame up was laid over none.
    frame.value = 4;
    await tester.pump();
    expect(planesBeside(tester, 'cut-b'), isNull, reason: '⛔premise');
    await expectTheStage(
      tester,
      when: 'come back into the O.L, the frame up laid over none',
      share: 2 / 3,
    );
    expect(
      await settleAsync(tester, () => !paintsUnderItsFrame(tester, 'cut-b')),
      isTrue,
      reason: 'LIVENESS: a frame laid over the pasteboard comes up again',
    );
    await expectTheStage(tester, when: 'its frame up again', share: 2 / 3);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a pasteboard of another colour is laid again under the '
      'picture: the frame up, laid over the colour it was, stands no more', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    final pictures = stageAlone();
    await itsToolsOpen(tester, pictures.pictures.store);
    final frame = ValueNotifier<int?>(3);
    addTearDown(frame.dispose);
    await tester.pumpWidget(theFilm(pictures, frame));
    expect(
      await settleAsync(tester, () => !paintsUnderItsFrame(tester, 'cut-b')),
      isTrue,
      reason: '⛔premise: a frame laid over the pasteboard is up',
    );
    await expectTheStage(tester, when: '⛔premise');

    await tester.pumpWidget(
      theFilm(pictures, frame, pasteboardArgb: 0xFF654321),
    );
    await lendBothClocks(tester, rounds: 3);

    expect(paintsUnderItsFrame(tester, 'cut-b'), isFalse);
    await expectTheStage(
      tester,
      when: 'the pasteboard another colour',
      colour: const [0x65, 0x43, 0x21, 0xFF],
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a unit hands its planes to its picture where it is thinned '
      'as one and they are a colour that hides what is under it — whole, '
      'absent or see-through, they stay its painter\'s', (tester) async {
    final pictures = stageAlone();
    final frame = ValueNotifier<int?>(3);
    addTearDown(frame.dispose);
    await tester.pumpWidget(theFilm(pictures, frame));
    expect(
      planesBeside(tester, 'cut-a'),
      isA<StagePlanesPainter>(),
      reason: 'the cut going out lies whole: as it was',
    );
    expect(pictureOf(tester, 'cut-a').planesUnder, isNull);
    expect(planesBeside(tester, 'cut-b'), isNull);
    final under = pictureOf(tester, 'cut-b').planesUnder;
    expect(
      (under?.pasteboard, under?.canvasSize),
      ((color: const Color(pasteboardArgb), none: false), wide),
      reason: 'the cut coming in, at a third: its pasteboard, its picture\'s',
    );

    await tester.pumpWidget(theFilm(pictures, frame, pasteboardNone: true));
    expect(
      planesBeside(tester, 'cut-b'),
      isA<StagePlanesPainter>(),
      reason: 'an absent pasteboard is a checkerboard: no colour to lay',
    );
    expect(pictureOf(tester, 'cut-b').planesUnder, isNull);

    await tester.pumpWidget(
      theFilm(
        pictures,
        frame,
        background: const ProjectBackground.color(0xFFFFFFFF, none: true),
      ),
    );
    expect(
      planesBeside(tester, 'cut-b'),
      isA<StagePlanesPainter>(),
      reason: 'an absent paper is a checkerboard among the planes: they are '
          'not the colour of the pasteboard alone',
    );
    expect(pictureOf(tester, 'cut-b').planesUnder, isNull);

    await tester.pumpWidget(
      theFilm(pictures, frame, pasteboardArgb: 0x80123456),
    );
    expect(
      planesBeside(tester, 'cut-b'),
      isA<StagePlanesPainter>(),
      reason: 'a see-through pasteboard in a picture would lie twice where '
          'the editing canvas takes that picture over',
    );
    expect(pictureOf(tester, 'cut-b').planesUnder, isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
