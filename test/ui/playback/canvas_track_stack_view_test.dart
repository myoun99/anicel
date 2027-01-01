import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:anicel/src/core/display_filter.dart' show PictureLanding;
import 'package:anicel/src/models/camera_instruction.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/camera_pose.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/composite_tree.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_background.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/transition_geometry.dart';
import 'package:anicel/src/native/engine_frame_tools.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/camera_projection_matrix.dart'
    show shotPlacement;
import 'package:anicel/src/services/layer_pose_matrix.dart'
    show placementMatrix;
import 'package:anicel/src/services/viewport_transform_matrix.dart'
    show viewportAfter;
import 'package:anicel/src/services/playback/frame_demand.dart';
import 'package:anicel/src/services/playback/playback_frame_mapping.dart';
import 'package:anicel/src/ui/canvas/canvas_layer_stack_view.dart';
import 'package:anicel/src/ui/canvas/frame_on_canvas.dart';
import 'package:anicel/src/ui/canvas/stage_planes_painter.dart';
import 'package:anicel/src/ui/debug/measurement_mode.dart';
import 'package:anicel/src/ui/debug/playhead_trace.dart';
import 'package:anicel/src/ui/playback/canvas_track_stack_view.dart';
import 'package:anicel/src/ui/playback/frame_picture_view.dart';
import 'package:anicel/src/ui/playback/frame_pictures.dart';
import 'package:anicel/src/ui/playback/layer_frame_image_cache.dart';

import 'package:anicel/src/ui/playback/stacked_frame_picture.dart';
import 'package:anicel/src/models/storyboard_timeline_layout.dart';
import '../../helpers/a_canvas_standing_on_a_frame.dart';

/// One covered cut's share of the frame as the stack lays it on its one
/// screen: the unit's fade, the stage's planes it lays under its picture —
/// on the screen, its own or a guest's alike (`stagePlaneParts`) —, the
/// thinning on its picture, the picture — the frame's one picture, parked
/// or under a run — and what is laid with it.
typedef _Unit = ({
  double fade,
  List<ScreenStackPart> planes,
  double thinning,
  FramePictureView picture,
  List<ScreenStackPart> parts,
});

/// What a run on the stack hands it: the signal its pictures landed, and
/// whether a frame goes up when asked for.
typedef _Run = ({
  ValueNotifier<int> landings,
  bool Function(int frame) frameIsThere,
});

/// The multitrack display path's canvas content: every track's covered cut
/// stacks as one camera projection per track (the bottom's paper under it,
/// the rest composite transparently), drawn from its rows' images as the
/// canvas draws them, and uncovered frames stay the void.
void main() {
  opensTheEnginesScreens();
  const canvasSize = CanvasSize(width: 8, height: 8);
  const cameraFrameSize = CanvasSize(width: 4, height: 2);

  Cut cutOf(String id, int duration, {int leadingGap = 0}) => Cut(
    id: CutId(id),
    name: id,
    layers: const [],
    duration: duration,
    leadingGapFrames: leadingGap,
    canvasSize: canvasSize,
  );

  /// track-1: cut-a [0,4) — track-2: cut-c [2,12). Frame 3 is covered by
  /// both; frame 5 by track-2 alone; frame 12+ by nobody.
  Project project() => Project(
    id: const ProjectId('project'),
    name: 'Project',
    cameraSize: cameraFrameSize,
    tracks: [
      Track(
        id: const TrackId('track-1'),
        name: 'One',
        cuts: [cutOf('cut-a', 4)],
      ),
      Track(
        id: const TrackId('track-2'),
        name: 'Two',
        cuts: [cutOf('cut-c', 10, leadingGap: 2)],
      ),
    ],
    createdAt: DateTime.utc(2026),
  );

  /// A cut's frame as the stack is told it — one row naming the cut and the
  /// frame, so a unit says which frame of which cut it was handed.
  List<CompositeNode<CanvasStackRow>> stackOf(Cut cut, int frameIndex) => [
    CompositeLeaf(
      CanvasLayerImageRequest(
        frameKey: BrushFrameKey(
          projectId: const ProjectId('project'),
          trackId: const TrackId('track-1'),
          cutId: cut.id,
          layerId: const LayerId('layer'),
          pictureId: PictureId.first(FrameId('${cut.id.value}@$frameIndex')),
        ),
        opacity: 1,
      ),
    ),
  ];

  String? toldFrame(FramePictureView picture) =>
      stackedCelsOf(picture.nodes).single.pictureId.cel.spelling;

  ({ValueNotifier<int?> frame, List<StoryboardTimelineLayoutEntry> layout})
  fixture() => (
    frame: ValueNotifier<int?>(null),
    layout: buildStoryboardTimelineLayout(project()),
  );

  /// The frames' pictures a stack of [stackOf]'s shows — their shots'
  /// name tags [tagsOf]'s, none where it is not told —, kept in a store of
  /// their own, landing on [landings] — none where nothing is told.
  StackRun picturesOf(
    List<CompositeNode<CanvasStackRow>> Function(Cut cut, int frameIndex)
    stackOf, {
    ValueNotifier<int>? landings,
    List<CompositeNode<CanvasStackRow>> Function(Cut cut, int frameIndex)?
    tagsOf,
  }) {
    final images = LayerFrameImageCache(frameStore: BrushFrameStore());
    addTearDown(images.dispose);
    final store = aStoreOfPictures();
    addTearDown(store.dispose);
    final told = landings ?? ValueNotifier<int>(0);
    if (landings == null) {
      addTearDown(told.dispose);
    }
    return (
      landings: told,
      pictures: FramePictures(
        store: store,
        layerImages: images,
        stackOf: (picture) => switch (picture.ghosts) {
          FrameGhosts.nameTags =>
            tagsOf?.call(picture.cut, picture.frameIndex) ?? const [],
          _ => stackOf(picture.cut, picture.frameIndex),
        },
        pageOf: (picture) => (
          canvasSize: picture.cut.canvasSize,
          pasteboardReach: PasteboardReach.whole,
          paintPaper: picture.paintPaper,
          paperBackground: ProjectBackground.defaultBackground,
          look: null,
        ),
      ),
    );
  }

  Future<void> pumpView(
    WidgetTester tester, {
    required ValueNotifier<int?> frame,
    required List<StoryboardTimelineLayoutEntry> layout,
    List<TransitionSpan> Function(TrackId trackId)? spansOf,
    _Run? run,
    bool cameraViewEnabled = true,
    bool backdropNone = false,
    bool pasteboardNone = false,
    CameraPose Function(Cut cut, int frameIndex)? cameraPoseOf,
    List<CompositeNode<CanvasStackRow>> Function(Cut cut, int frameIndex)?
    tagsOf,
    TrackStackStands? stands,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CanvasTrackStackView(
            globalFrame: frame,
            positionsOf: (globalFrame) => resolveTrackStackContributions(
              layout: layout,
              spansOf: spansOf ?? (_) => const [],
              globalFrameIndex: globalFrame,
            ),
            stackOf: stackOf,
            pictures: picturesOf(
              stackOf,
              landings: run?.landings,
              tagsOf: tagsOf,
            ),
            cameraFrameSize: cameraFrameSize,
            cameraViewEnabled: cameraViewEnabled,
            cameraLanding: PictureLanding.smooth,
            cameraPoseOf:
                cameraPoseOf ??
                (cut, frameIndex) =>
                    CameraPose(center: CanvasPoint(x: 4, y: 4)),
            run: switch (run) {
              (landings: _, :final frameIsThere) => (
                frameIsThere: frameIsThere,
              ),
              null => null,
            },
            stands: stands,
            pasteboardArgb: 0xff123456,
            backdropNone: backdropNone,
            pasteboardNone: pasteboardNone,
          ),
        ),
      ),
    );
  }

  /// The units of the frame on screen, the screen's own first and its
  /// guests after it in the order they are laid — each read off what it
  /// lays with a picture standing in for its own.
  List<_Unit> unitsOf(WidgetTester tester) {
    final frames = find.byKey(
      const ValueKey<String>('canvas-track-stack-frames'),
    );
    if (frames.evaluate().isEmpty) {
      return const [];
    }
    final [floor, host] = tester.widget<Stack>(frames).children;
    expect(
      (floor as CustomPaint).painter,
      isA<StageFloorPainter>(),
      reason: 'the floor alone under the screen',
    );
    final screen = host as FramePictureView;
    final EngineFrameTools(:composite, :letters) = appEngineFrameToolsOpen!;
    final standIn = StackedScreen(
      EngineStackScreen(composite, letters),
      viewport: CanvasViewport(),
      landing: PictureLanding.fitted,
    );
    addTearDown(standIn.screen.free);
    double share(int strength) => strength / 65535;
    // What the first cut lays with its picture, and over it what lies
    // over that — its shot naming no one here, no picture of its tags.
    final [ShownOver overFirst, ...guests] = screen.over;
    final laid = [
      ...screen.around?.call(standIn) ?? [standIn],
      ...(overFirst as ShownParts).parts,
    ];
    // The picture, alone or cut where the camera's shot cuts it.
    final at = laid.indexWhere(
      (part) =>
          identical(part, standIn) ||
          (part is StackedGroup && part.parts.contains(standIn)),
    );
    final washes = [
      for (final part in laid.skip(at + 1))
        if (part case StackedGroup(
          parts: [StackedQuad()],
          :final opacity,
        ))
          share(opacity),
    ];
    return [
      (
        fade: 1 - (washes.singleOrNull ?? 0),
        planes: laid.take(at).toList(),
        thinning: 1,
        picture: screen,
        parts: laid,
      ),
      for (final over in guests)
        if (over case ShownGuest(:final view, :final around, :final riders))
          () {
            expect(riders, isEmpty, reason: 'a shot that names no one');
            final unit = around(standIn, const []).single as StackedGroup;
            final picture = unit.parts.whereType<StackedGroup>().singleWhere(
              (group) => group.parts.contains(standIn),
            );
            return (
              fade: share(unit.opacity),
              planes: unit.parts.takeWhile((part) => part != picture).toList(),
              thinning: share(picture.opacity),
              picture: view,
              parts: unit.parts,
            );
          }(),
    ];
  }

  /// Where [unit]'s planes are cut, seen through the camera: the camera's
  /// frame — null seen through none, a canvas's planes uncut.
  StackCorners? frameOf(_Unit unit) => switch (unit.planes) {
    [StackedGroup(within: [final frame])] => frame.corners,
    _ => null,
  };

  /// What [unit]'s planes lay, bottom first: a colour's ARGB, or the
  /// checker an absent plane is.
  List<Object> paintsOf(_Unit unit) {
    List<Object> of(List<ScreenStackPart> parts) => [
      for (final part in parts)
        ...switch (part) {
          StackedQuad(paint: StackColour(:final argb)) => [argb],
          StackedQuad(:final paint) => [paint],
          StackedGroup(:final parts) => of(parts),
          StackedScreen() ||
          StackedPrint() ||
          StackedFloor() ||
          StackedAllBut() => const <Object>[],
        },
    ];
    return of(unit.planes);
  }

  final cameraFrame = stackCornersOf(cameraFrameSize.canvasRect);
  const pasteboard = 0xff123456;

  const backdrop = 0xFF2040C0;
  final screen = GlobalKey();

  /// The stack at [frame] seen through the camera, twenty screen pixels a
  /// canvas pixel — the camera's frame is the screen's top left 80×40 — and
  /// what it put on screen, as the colour at a pixel. [cameraViewEnabled]
  /// false sees it through none.
  Future<int Function(int x, int y)> seenAt(
    WidgetTester tester,
    int frame, {
    required List<StoryboardTimelineLayoutEntry> layout,
    List<TransitionSpan> Function(TrackId trackId)? spansOf,
    bool backdropNone = false,
    bool cameraViewEnabled = true,
  }) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    final run = picturesOf((_, _) => const []);
    await itsToolsOpen(tester, run.pictures.store);
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: RepaintBoundary(
            key: screen,
            child: SizedBox(
              width: 100,
              height: 60,
              child: CanvasTrackStackView(
                globalFrame: ValueNotifier<int?>(frame),
                positionsOf: (globalFrame) => resolveTrackStackContributions(
                  layout: layout,
                  spansOf: spansOf ?? (_) => const [],
                  globalFrameIndex: globalFrame,
                ),
                // Nothing drawn: what shows is the stage alone.
                stackOf: (_, _) => const [],
                pictures: run,
                cameraFrameSize: cameraFrameSize,
                cameraViewEnabled: cameraViewEnabled,
                cameraLanding: PictureLanding.smooth,
                cameraPoseOf: (cut, frameIndex) =>
                    CameraPose(center: CanvasPoint(x: 4, y: 4)),
                viewport: CanvasViewport(zoom: 20),
                backdropArgb: backdrop,
                backdropNone: backdropNone,
                pasteboardArgb: 0xff123456,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final render =
        screen.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final rgba = (await tester.runAsync<Uint8List>(() async {
      final image = await render.toImage();
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      image.dispose();
      return data!.buffer.asUint8List();
    }))!;
    return (int x, int y) {
      final o = (y * 100 + x) * 4;
      return (rgba[o + 3] << 24) |
          (rgba[o] << 16) |
          (rgba[o + 1] << 8) |
          rgba[o + 2];
    };
  }

  testWidgets('a frame covered by both tracks stacks one camera projection '
      'per track — the bottom papers, the one above composites '
      'transparently', (tester) async {
    final f = fixture();
    f.frame.value = 3;
    await pumpView(tester, frame: f.frame, layout: f.layout);

    final units = unitsOf(tester);
    expect(units, hasLength(2));
    expect(frameOf(units[0]), cameraFrame, reason: 'camera framing');
    expect(units[0].picture.picture.paintPaper, isTrue);
    expect(
      units[1].picture.panelsView,
      isNotNull,
      reason: 'the track above seen through the camera too',
    );
    expect(units[1].picture.picture.paintPaper, isFalse, reason: 'stacks over the bottom');
    expect(units[1].planes, isEmpty, reason: 'the stage\'s are the bottom\'s');
    expect(
      paintsOf(units[0]),
      [pasteboard],
      reason: 'the apron alone — the letterbox is the floor\'s, under every '
          'track',
    );
  });

  testWidgets('🚨each unit is its OWN cut\'s tree at its own frame, drawn '
      'through the camera from the canvas\'s images', (tester) async {
    final f = fixture();
    f.frame.value = 3;
    await pumpView(tester, frame: f.frame, layout: f.layout);

    final units = unitsOf(tester);
    expect(
      [for (final unit in units) toldFrame(unit.picture)],
      ['cut-a@3', 'cut-c@1'],
      reason: 'cut-a at its frame 3, cut-c — two frames in — at its frame 1',
    );
    expect(
      units.first.picture.viewport,
      isNot(CanvasViewport()),
      reason: 'seen through the camera: the panel\'s view with the '
          'projection under it',
    );
  });

  testWidgets('a frame covered on one track alone paints just that track '
      '(the gap on the other contributes nothing)', (tester) async {
    final f = fixture();
    f.frame.value = 5; // track-1 has no cut here
    await pumpView(tester, frame: f.frame, layout: f.layout);

    final units = unitsOf(tester);
    expect(units, hasLength(1));
    expect(units.single.picture.picture.paintPaper, isTrue);
    expect(
      paintsOf(units.single),
      [pasteboard],
      reason: 'the apron alone: the paper is the canvas\'s own, drawn with '
          'its rows, and the letterbox the floor\'s',
    );
  });

  testWidgets('seen through the camera, the floor is the letterbox past its '
      'frame and the backdrop in it — or the checkerboard, where there is '
      'none (F-114)', (tester) async {
    final layout = buildStoryboardTimelineLayout(project());
    var at = await seenAt(tester, 20, layout: layout);
    expect(at(40, 20), backdrop, reason: 'in the frame, no track covers it');
    expect(at(90, 50), stageLetterbox.toARGB32());

    at = await seenAt(tester, 20, layout: layout, backdropNone: true);
    expect(
      at(40, 20),
      isNot(anyOf(backdrop, stageLetterbox.toARGB32())),
      reason: 'the checkerboard',
    );
  });

  testWidgets('a frame no track covers (and the null no-parking state) '
      'keeps the void', (tester) async {
    final f = fixture();

    f.frame.value = 20;
    await pumpView(tester, frame: f.frame, layout: f.layout);
    expect(
      find.byKey(const ValueKey<String>('canvas-track-stack-void')),
      findsOneWidget,
    );

    f.frame.value = null;
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('canvas-track-stack-void')),
      findsOneWidget,
    );
  });

  testWidgets('moving the parking repaints the stack to the new frame\'s '
      'coverage', (tester) async {
    final f = fixture();
    f.frame.value = 3;
    await pumpView(tester, frame: f.frame, layout: f.layout);
    expect(unitsOf(tester), hasLength(2));

    f.frame.value = 5;
    await tester.pump();
    expect(unitsOf(tester), hasLength(1), reason: 'track-1 gapped away');
    expect(toldFrame(unitsOf(tester).single.picture), 'cut-c@3');

    f.frame.value = 20;
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('canvas-track-stack-void')),
      findsOneWidget,
    );
  });

  testWidgets('a run\'s pictures are the warmer\'s; a parked frame\'s, each '
      'cut makes its own', (tester) async {
    final f = fixture();
    f.frame.value = 3;
    await pumpView(tester, frame: f.frame, layout: f.layout);
    expect(
      [for (final unit in unitsOf(tester)) unit.picture.laysWhatItMisses],
      [true, true],
      reason: 'parked: 「스크럽하던 뭐던 존재하는게 보여야함」 (F-206)',
    );
    expect(
      [for (final unit in unitsOf(tester)) unit.picture.wholeFrames],
      [true, true],
      reason: 'and a drag that parks frame after frame shows each cut\'s last '
          'whole frame until the next is made, never its bare paper',
    );

    final landings = ValueNotifier<int>(0);
    addTearDown(landings.dispose);
    await pumpView(
      tester,
      frame: f.frame,
      layout: f.layout,
      run: (landings: landings, frameIsThere: (_) => true),
    );
    final played = [for (final unit in unitsOf(tester)) unit.picture];
    expect(
      [for (final view in played) view.laysWhatItMisses],
      [false, false],
      reason: 'a run: the warmer is the one maker of its pictures',
    );
    expect(
      [for (final view in played) view.run.landings],
      [same(landings), same(landings)],
      reason: 'and every cut it shows waits on it',
    );
    expect(
      played.last.run.pictures,
      same(played.first.run.pictures),
      reason: 'and shows the one maker\'s pictures',
    );
    expect(
      [for (final view in played) view.picture.paintPaper],
      [true, false],
      reason: 'the stage\'s picture is on its paper, the track over it on '
          'none — two pictures of one frame',
    );
  });

  /// F-365-Q2 (유저 2026-10-15: 「컷을 넘을 때도 직전 그림을 남기고」): a cut
  /// coming in is a view of its own, with no last whole frame to leave
  /// standing — it showed its bare paper wherever the clock went on without
  /// its picture (skipping frames).
  testWidgets('🚨a run crossing into a cut whose picture is not there yet '
      'shows the last whole frame, and the new one once it is whole', (
    tester,
  ) async {
    final f = fixture();
    final landings = ValueNotifier<int>(0);
    addTearDown(landings.dispose);
    var made = false;
    f.frame.value = 1;
    await pumpView(
      tester,
      frame: f.frame,
      layout: f.layout,
      run: (landings: landings, frameIsThere: (frame) => frame != 2 || made),
    );
    List<String?> told() => [
      for (final unit in unitsOf(tester)) toldFrame(unit.picture),
    ];
    expect(told(), ['cut-a@1']);

    // cut-c comes in at its frame 0.
    f.frame.value = 2;
    await tester.pump();
    expect(
      told(),
      ['cut-a@1'],
      reason: 'the last whole frame stands — never cut-c\'s bare paper',
    );

    made = true;
    landings.value += 1;
    await tester.pump();
    expect(told(), ['cut-a@2', 'cut-c@0'], reason: 'whole, it goes up');

    f.frame.value = 3;
    await tester.pump();
    expect(
      told(),
      ['cut-a@3', 'cut-c@1'],
      reason: 'a frame already whole goes up as it is asked for',
    );
  });

  // D7-2-Q4 (유저 2026-12-19, `FrameOnCanvas`): the playhead is drawn for
  // the frame the canvas shows — the film's, where it shows the film.
  testWidgets('🚨the film says where the playhead stood for the frame it '
      'shows, and that it waits for the one asked for', (tester) async {
    final f = fixture();
    final landings = ValueNotifier<int>(0);
    addTearDown(landings.dispose);
    final canvas = FrameOnCanvas();
    addTearDown(canvas.dispose);
    final there = {1};
    Object playhead = 'on 1';
    Future<void> film() => pumpView(
      tester,
      frame: f.frame,
      layout: f.layout,
      run: (landings: landings, frameIsThere: there.contains),
      stands: (
        canvas: canvas,
        stand: () => playhead,
        carried: () => false,
      ),
    );
    f.frame.value = 1;
    await film();
    expect(canvas.screen?.standHanded, 'on 1');
    expect(canvas.awaitsTheFilm, isFalse);

    playhead = 'on 2';
    f.frame.value = 2;
    // Built again meanwhile, it is the frame shown whose stand is told.
    await film();
    expect(canvas.screen?.standHanded, 'on 1');
    expect(canvas.awaitsTheFilm, isTrue);

    there.add(2);
    landings.value += 1;
    await tester.pump();
    expect(canvas.screen?.standHanded, 'on 2');
    expect(canvas.awaitsTheFilm, isFalse);

    f.frame.value = 3;
    expect(canvas.awaitsTheFilm, isTrue, reason: '⛔premise: 3 is not there');
    await tester.pumpWidget(const SizedBox());
    expect(canvas.awaitsTheFilm, isFalse, reason: 'a film gone waits for none');
    expect(canvas.screen, isNull);
  });

  // card the-playhead-cell-draws-a-frame-or-two-behind-the-camera-view-in-
  // playback (관제 12-15): the playhead trace reads the frame the film
  // shows while the debug window is up — and nothing while it is down. It
  // hears it from each screen as it paints (검증/서피스 12-16: heard from
  // this stack alone, a cut played on the canvas told none).
  for (final up in [true, false]) {
    testWidgets('the playhead trace ${up ? 'hears' : '⛔with the window down '
        'hears none of'} the frame a run shows: the last whole one while the '
        'one asked for is not there', (tester) async {
      final counted = MeasurementMode.debugWindow.value;
      addTearDown(() => MeasurementMode.debugWindow.value = counted);
      PlayheadTrace.debugReset();
      addTearDown(PlayheadTrace.debugReset);
      MeasurementMode.debugWindow.value = up;
      final f = fixture();
      final landings = ValueNotifier<int>(0);
      addTearDown(landings.dispose);
      var made = false;
      Future<void> pump() => pumpView(
        tester,
        frame: f.frame,
        layout: f.layout,
        run: (landings: landings, frameIsThere: (frame) => frame != 2 || made),
      );
      // The frames the screens painted since last asked, as `cut@frame`.
      var turnedAway = 0;
      Set<String> heard() {
        final frames = {
          for (final screen in PlayheadTrace.debugScreensPainted)
            if (screen.split(':') case [_, final cut, final frame, ...])
              '$cut@$frame',
        };
        turnedAway += PlayheadTrace.debugTurnedAway;
        PlayheadTrace.debugReset();
        return frames;
      }

      f.frame.value = 1;
      await pump();
      final first = heard();
      f.frame.value = 2;
      await pump();
      final held = heard();
      made = true;
      landings.value += 1;
      await tester.pump();
      final landed = heard();

      if (!up) {
        expect([first, held, landed], everyElement(isEmpty));
        // 🔬검증/메인PC 12-16: without the paint's own question, the trace
        // turned each paint away and nothing told.
        expect(
          turnedAway,
          0,
          reason: 'a paint asks the window before it gathers what it tells',
        );
        return;
      }
      expect(first, contains('cut-a@1'));
      expect(held, everyElement('cut-a@1'), reason: 'the last whole stands');
      expect(landed, containsAll(['cut-a@2', 'cut-c@0']), reason: 'whole');
    });
  }

  testWidgets('a run that takes over a parked stack leaves its frame '
      'standing until the run\'s is whole — and parked again, the frame '
      'asked for goes up at once', (tester) async {
    final f = fixture();
    List<String?> told() => [
      for (final unit in unitsOf(tester)) toldFrame(unit.picture),
    ];
    f.frame.value = 1;
    await pumpView(tester, frame: f.frame, layout: f.layout);
    expect(told(), ['cut-a@1']);

    final clock = ValueNotifier<int?>(2);
    addTearDown(clock.dispose);
    final landings = ValueNotifier<int>(0);
    addTearDown(landings.dispose);
    var made = false;
    await pumpView(
      tester,
      frame: clock,
      layout: f.layout,
      run: (landings: landings, frameIsThere: (_) => made),
    );
    expect(told(), ['cut-a@1'], reason: 'the run\'s frame is not whole yet');

    made = true;
    landings.value += 1;
    await tester.pump();
    expect(told(), ['cut-a@2', 'cut-c@0']);

    f.frame.value = 3;
    await pumpView(tester, frame: f.frame, layout: f.layout);
    expect(told(), ['cut-a@3', 'cut-c@1']);
  });

  // ↩️Two pins stood here for the V row's own gates, which left its head on
  // 2026-10-08 (I-73): the EYE dropped one track's picture alone, and the
  // track's STATIC opacity (0.5 on the bottom track, 0.25 on the one above)
  // drove the split below. What thins a contribution now is a transition,
  // and the split by stack position is unchanged — the bottom track's half
  // is pinned in the O.L group under this, the upper track's here.
  testWidgets('an O.L on an UPPER track thins its own pictures instead of '
      'washing the stage below', (tester) async {
    // track-1: cut-a [0,10) — the stage. track-2: cut-c [0,4) then cut-d
    // [4,10), with the O.L over [2,6).
    final frame = ValueNotifier<int?>(3);
    addTearDown(frame.dispose);
    await pumpView(
      tester,
      frame: frame,
      layout: buildStoryboardTimelineLayout(
        Project(
          id: const ProjectId('project'),
          name: 'Project',
          cameraSize: cameraFrameSize,
          tracks: [
            Track(
              id: const TrackId('track-1'),
              name: 'One',
              cuts: [cutOf('cut-a', 10)],
            ),
            Track(
              id: const TrackId('track-2'),
              name: 'Two',
              cuts: [cutOf('cut-c', 4), cutOf('cut-d', 6)],
            ),
          ],
          createdAt: DateTime.utc(2026),
        ),
      ),
      spansOf: (trackId) => trackId == const TrackId('track-2')
          ? const [(start: 2, length: 4, mark: CameraInstructionMarkType.ol)]
          : const [],
    );

    final units = unitsOf(tester);
    expect(units, hasLength(3), reason: 'the stage, and the O.L\'s two');
    expect(units[0].fade, 1);
    expect(units[0].thinning, 1);
    for (final upper in units.skip(1)) {
      expect(
        upper.fade,
        1,
        reason: 'an upper wash would cover the whole frame below',
      );
    }
    // Frame 3 = offset 1 of 4: the leaving cut opaque, the arriving one at
    // the ramp's 1/3 — the bottom track's own two weights, on the picture.
    expect(units[1].thinning, 1);
    expect(
      units[2].thinning,
      closeTo(1 / 3, 1e-4),
      reason: 'its own picture thins',
    );
  });

  group('a cut-crossing O.L', () {
    /// ONE track, cut-a [0,4) then cut-b [4,10), with a 4-frame transition
    /// spanning [2,6) — dead centre on the boundary, so frames 2..5 have two
    /// pictures and the ramp runs 0, 1/3, 2/3, 1.
    Project olProject() => Project(
      id: const ProjectId('project'),
      name: 'Project',
      cameraSize: cameraFrameSize,
      tracks: [
        Track(
          id: const TrackId('track-1'),
          name: 'One',
          cuts: [cutOf('cut-a', 4), cutOf('cut-b', 6)],
        ),
      ],
      createdAt: DateTime.utc(2026),
    );

    List<TransitionSpan> spans(TrackId _) =>
        const [(start: 2, length: 4, mark: CameraInstructionMarkType.ol)];

    testWidgets('puts BOTH cuts on screen, leaving one first, and both paint '
        'the stage — a 場面転換 cross-fades the paper too, so keying it to the '
        'bottom CONTRIBUTION would superimpose line art over the old paper', (
      tester,
    ) async {
      final frame = ValueNotifier<int?>(3);
      await pumpView(
        tester,
        frame: frame,
        layout: buildStoryboardTimelineLayout(olProject()),
        spansOf: spans,
      );

      final units = unitsOf(tester);
      expect(units, hasLength(2));
      expect(units[0].picture.picture.paintPaper, isTrue);
      expect(units[1].picture.picture.paintPaper, isTrue, reason: 'the arriving cut too');
      expect(
        [toldFrame(units[0].picture), toldFrame(units[1].picture)],
        ['cut-a@3', 'cut-b@1'],
        reason: 'the leaving cut first, each at its own frame — the '
            'arriving cut\'s own frames begin at its head のりしろ, two '
            'before its place on the track (cutMediaRange)',
      );
      expect(
        [paintsOf(units[0]), paintsOf(units[1])],
        everyElement(isNot(contains(stageLetterbox.toARGB32()))),
        reason: 'neither cut lays a letterbox the arriving one would '
            'dissolve through — the floor holds it, under both',
      );
    });

    // F-652-Q1: through the camera each cut's picture lands as its shot
    // does (`Camera.shotLanding`) — the cut laid as a guest of the screen
    // as the screen's own —, and seen through none as the canvas does.
    testWidgets('each cut\'s picture lands as the camera\'s shot does, and '
        'fitted seen through no camera', (tester) async {
      final frame = ValueNotifier<int?>(3);
      for (final throughIt in [true, false]) {
        await pumpView(
          tester,
          frame: frame,
          layout: buildStoryboardTimelineLayout(olProject()),
          spansOf: spans,
          cameraViewEnabled: throughIt,
        );
        final landing = throughIt
            ? PictureLanding.smooth
            : PictureLanding.fitted;
        expect(
          [for (final unit in unitsOf(tester)) unit.picture.landing],
          [landing, landing],
          reason: throughIt
              ? 'through the camera, its look smooth'
              : 'through no camera',
        );
      }
    });

    /// A stack holds its last whole frame until the next one is: a cut's
    /// stack that went to the other cut would show the other's picture
    /// until its own is made.
    testWidgets('🚨each cut keeps its own stack as the other comes and goes '
        '— the cut left alone does not take over the one that left', (
      tester,
    ) async {
      final frame = ValueNotifier<int?>(1);
      await pumpView(
        tester,
        frame: frame,
        layout: buildStoryboardTimelineLayout(olProject()),
        spansOf: spans,
      );
      State stackOf(String cut) => tester.state(
        find.byKey(
          TrackStackPictureKey(
            const ValueKey<String>('canvas-track-stack-view'),
            CutId(cut),
          ),
        ),
      );
      final a = stackOf('cut-a');

      frame.value = 3;
      await tester.pump();
      expect(unitsOf(tester), hasLength(2), reason: '⛔premise: the O.L');
      expect(stackOf('cut-a'), same(a), reason: 'the leaving cut keeps its own');
      final b = stackOf('cut-b');
      expect(b, isNot(same(a)));

      frame.value = 6;
      await tester.pump();
      expect(unitsOf(tester), hasLength(1), reason: '⛔premise: past the O.L');
      expect(
        stackOf('cut-b'),
        same(b),
        reason: 'the arriving cut, alone now in the first slot, keeps its own '
            '— not the stack the leaving cut held its pictures in',
      );
    });

    testWidgets('lays the leaving cut down OPAQUE and the arriving one at the '
        'ramp — painting both at their own share leaves t(1-t) of the floor '
        'showing, which is a dip to black mid-dissolve', (tester) async {
      final frame = ValueNotifier<int?>(3);
      await pumpView(
        tester,
        frame: frame,
        layout: buildStoryboardTimelineLayout(olProject()),
        spansOf: spans,
      );

      // Frame 3 = offset 1 of 4 → the canonical ramp bottoms out ON the last
      // frame, so t = 1/3 and the leaving cut owns 2/3.
      final units = unitsOf(tester);
      expect(units[0].fade, 1, reason: 'no floor may show through');
      expect(units[1].fade, closeTo(1 / 3, 1e-4));
      expect(
        [units[0].thinning, units[1].thinning],
        [1, 1],
        reason: 'the stage thins as one unit — paper, picture, names — never '
            'its picture alone',
      );
      // The mix the two weights actually produce IS the ramp: source-over of
      // 1 then 1/3 gives 2/3 of the leaving picture and 1/3 of the arriving.
      expect((1 - 1 / 3) * 1, closeTo(2 / 3, 1e-9));
    });

    /// 10-10: each stage contribution laid its own letterbox over the whole
    /// screen, under its fade, so the arriving cut covered the leaving one
    /// with it — two white papers met at (99,102,104).
    testWidgets('🚨seen through the camera, it dissolves one paper into the '
        'other — no letterbox shows through', (tester) async {
      final at = await seenAt(
        tester,
        3,
        layout: buildStoryboardTimelineLayout(olProject()),
        spansOf: spans,
      );
      expect(at(40, 20), 0xFFFFFFFF, reason: 'paper into paper is paper');
      expect(at(90, 50), stageLetterbox.toARGB32());
    });

    testWidgets('outside the span nothing changes — one contribution, its own '
        'share, exactly as a project with no transition', (tester) async {
      final frame = ValueNotifier<int?>(8);
      await pumpView(
        tester,
        frame: frame,
        layout: buildStoryboardTimelineLayout(olProject()),
        spansOf: spans,
      );

      final units = unitsOf(tester);
      expect(units, hasLength(1));
      expect(units.single.fade, 1);
      expect(units.single.picture.picture.paintPaper, isTrue);
    });
  });

  testWidgets('🗣️F-651: each cut\'s shot\'s name tags ride its picture — '
      'through the camera on the frame the panel holds still, a sub-pixel '
      'pan moving none of them; through none, where the camera stands on '
      'the canvas', (tester) async {
    final f = fixture();
    // A camera that pans a third of a pixel a frame.
    CameraPose poseOf(Cut cut, int frameIndex) =>
        CameraPose(center: CanvasPoint(x: 4 + frameIndex * 0.37, y: 4));
    final EngineFrameTools(:composite, :letters) = appEngineFrameToolsOpen!;
    StackedScreen standIn() {
      final screen = StackedScreen(
        EngineStackScreen(composite, letters),
        viewport: CanvasViewport(),
        landing: PictureLanding.fitted,
      );
      addTearDown(screen.screen.free);
      return screen;
    }

    final picture = standIn();
    final tags = standIn();
    for (final throughTheCamera in [true, false]) {
      // Both tracks covered at each.
      for (final frame in [2, 3]) {
        f.frame.value = frame;
        await pumpView(
          tester,
          frame: f.frame,
          layout: f.layout,
          cameraViewEnabled: throughTheCamera,
          cameraPoseOf: poseOf,
          // Any row stands for the tags: the shot's own picture of them.
          tagsOf: stackOf,
        );
        final why = 'frame $frame, through the camera: $throughTheCamera';
        final frames = find.byKey(
          const ValueKey<String>('canvas-track-stack-frames'),
        );
        final screen =
            tester.widget<Stack>(frames).children[1] as FramePictureView;
        final over = screen.over;
        expect(
          [for (final part in over) part.runtimeType],
          [ShownGuest, ShownParts, ShownGuest],
          reason: 'the first cut\'s tags over its picture, under its veils, '
              'and the cut above with its own riding it — $why',
        );
        final first = over[0] as ShownGuest;
        final above = over[2] as ShownGuest;
        expect(
          first.around(tags, const []),
          [tags],
          reason: 'laid as they are — $why',
        );
        final unit = above.around(picture, [tags]).single as StackedGroup;
        final [shown, named] = [
          for (final part in unit.parts)
            if (part case StackedGroup(:final parts))
              if (parts.contains(picture) || parts.contains(tags)) part,
        ];
        // Over the picture of the cut they stand on, thinned with it,
        // uncut: their picture is the shot's.
        expect(shown.parts, [picture], reason: why);
        expect(named.parts, [tags], reason: why);
        expect(named.opacity, shown.opacity, reason: why);
        expect(named.within, isEmpty, reason: why);
        for (final view in [first.view, ...above.riders]) {
          final DemandedPicture(:cut, :frameIndex, :ghosts) = view.picture;
          expect(ghosts, FrameGhosts.nameTags, reason: why);
          expect(
            (view.viewport, view.landing),
            (
              throughTheCamera
                  ? CanvasViewport()
                  : viewportAfter(
                      CanvasViewport(),
                      placementMatrix(
                        shotPlacement(
                          poseOf(cut, frameIndex),
                          cameraFrameSize,
                        ),
                      ),
                    ),
              PictureLanding.fitted,
            ),
            reason: '${cut.id.value}@$frameIndex — $why',
          );
        }
      }
    }
  });

  testWidgets('CAMERA VIEW OFF leaves the stack in canvas space — no crop, no '
      'letterbox, no apron. A storyboard ruler drag parks per move, so this '
      'stack is what shows while scrubbing, and it used to reframe into the '
      'camera whatever the toggle said', (tester) async {
    final f = fixture();
    f.frame.value = 3;

    await pumpView(
      tester,
      frame: f.frame,
      layout: f.layout,
      cameraViewEnabled: false,
    );
    var units = unitsOf(tester);
    expect(frameOf(units[0]), isNull, reason: 'no crop');
    expect(
      paintsOf(units[0]),
      [pasteboard],
      reason: 'the editing canvas\'s planes — no letterbox: the pasteboard '
          'in the canvas\'s space, not the camera\'s apron',
    );
    expect(
      units[0].picture.picture.paintPaper,
      isTrue,
      reason: 'the paper is not the crop',
    );
    expect(
      units[0].picture.viewport,
      CanvasViewport(),
      reason: 'the cut in its own canvas space, the panel\'s view',
    );

    // Toggle on: the crop is back, so framing stays available while scrubbing
    // rather than being reserved for playback.
    await pumpView(tester, frame: f.frame, layout: f.layout);
    units = unitsOf(tester);
    expect(frameOf(units[0]), cameraFrame);
    expect(paintsOf(units[0]), [pasteboard], reason: 'the apron');
  });

  testWidgets('🚨F-114: an ABSENT backdrop is the checkerboard floor, and an '
      'absent pasteboard is a checkerboard on the screen', (
    tester,
  ) async {
    // 유저 2026-09-15: 「없음버튼 누르면 없는상태. 즉 해당 용지부분이
    // 체크무늬되도록. 페이스트보드도 백그라운드도 동일하게」 — the law the
    // editing canvas keeps, so a scrub into playback does not trade the
    // checkerboard for a colour.
    // Seen through no camera the floor is the box: a frame no track covers
    // shows it alone.
    final layout = buildStoryboardTimelineLayout(project());
    var at = await seenAt(
      tester,
      20,
      layout: layout,
      cameraViewEnabled: false,
    );
    expect(
      at(90, 50),
      backdrop,
      reason: 'control: a backdrop that is there — past where a camera\'s '
          'frame would end, the box is the floor',
    );

    at = await seenAt(
      tester,
      20,
      layout: layout,
      cameraViewEnabled: false,
      backdropNone: true,
    );
    expect(
      [at(4, 4), at(12, 4)],
      everyElement(isNot(backdrop)),
      reason: 'the checkerboard floor',
    );
    expect(
      (at(4, 4), at(12, 4)),
      (at(12, 12), at(4, 12)),
      reason: 'its cells the box\'s, eight pixels from its corner — the '
          'editing canvas\'s',
    );
    expect(at(4, 4), isNot(at(12, 4)), reason: 'two cells, not one colour');

    // Seen through the camera, the floor is in the frame (pinned by pixels
    // in the camera floor group).
    final f = fixture();
    f.frame.value = 3;
    await pumpView(
      tester,
      frame: f.frame,
      layout: f.layout,
      backdropNone: true,
      pasteboardNone: true,
    );
    expect(
      paintsOf(unitsOf(tester).first),
      [absentPlaneChecker],
      reason: 'on screen the absent apron checkers — an export prints none',
    );
  });
}
