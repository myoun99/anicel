import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/core/display_filter.dart' show PictureLanding;
import 'package:anicel/src/core/tree_nodes.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/camera_instruction.dart' show InstructionEvent;
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/composite_tree.dart';
import 'package:anicel/src/models/drawing_guide.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart'
    show PasteboardBounds, PasteboardReach;
import 'package:anicel/src/models/playback_mode.dart';
import 'package:anicel/src/native/composite_tree_plan.dart' show strengthOf;
import 'package:anicel/src/native/engine_frame_tools.dart';
import 'package:anicel/src/services/layer_pose_matrix.dart'
    show placementMatrix;
import 'package:anicel/src/services/playback/frame_demand.dart'
    show FrameGhosts;
import 'package:anicel/src/services/viewport_transform_matrix.dart'
    show viewportAfter;
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/brush/main_canvas_brush_host.dart';
import 'package:anicel/src/ui/canvas/canvas_layer_stack_view.dart';
import 'package:anicel/src/ui/canvas/guide_overlay.dart';
import 'package:anicel/src/ui/canvas/interactive_brush_edit_canvas_view.dart';
import 'package:anicel/src/ui/debug/measurement_mode.dart';
import 'package:anicel/src/ui/debug/playhead_trace.dart';
import 'package:anicel/src/ui/editor_canvas_area.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/playback/canvas_playback_controller.dart'
    show PlaybackScope;
import 'package:anicel/src/ui/playback/camera_shot.dart';
import 'package:anicel/src/ui/playback/canvas_track_stack_view.dart';
import 'package:anicel/src/ui/playback/frame_picture_view.dart';
import 'package:anicel/src/ui/playback/playback_clock_mount.dart';
import 'package:anicel/src/ui/playback/playback_run_layer.dart';
import 'package:anicel/src/ui/session/frame_scrub.dart';
import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/draw_on_current_frame.dart' show inkEveryCel;
import '../../helpers/name_tags_laid.dart';

/// playback-plays-the-screen-material ① (10-09) and ② (10-10): a cut played
/// alone plays ON the editing canvas, through the camera or not. The clock
/// moves the playhead the way a scrub does and the canvas draws the frame
/// it stands on, from the images it draws standing still — 유저 F-296-Q6:
/// 「보인다 — 재생과 정지가 같은 그림」 · 「중복소재 안만들고 싶은것」.
///
/// ↩️A run swapped the canvas for a composite view: a second picture of
/// every frame, the cut's own size, made from the very images the canvas
/// draws, with the canvas hidden under it — and the camera view kept that
/// swap a day longer than the rest.
void main() {
  /// The scrub under test, held by its own type so the mutation campaign
  /// finds this file as its witness.
  FrameScrub scrubOf(EditorSessionManager s) => s.frameScrub;

  Future<(EditorSessionManager, ValueNotifier<bool>)> pumpArea(
    WidgetTester tester, {
    bool cameraView = false,
    void Function(EditorSessionManager session)? prepare,
  }) async {
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
    );
    addTearDown(session.dispose);
    // A cel under the playhead: the row the canvas draws live, standing
    // still.
    session.createDrawingAtCurrentFrame();
    prepare?.call(session);
    final brushTool = ValueNotifier<BrushToolState>(BrushToolState.defaults);
    final camera = ValueNotifier<bool>(cameraView);
    final dim = ValueNotifier<double>(0.5);
    addTearDown(brushTool.dispose);
    addTearDown(camera.dispose);
    addTearDown(dim.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          // The run's clock ticks above the canvas, as the workspace's does
          // (PlaybackClockMount).
          body: PlaybackClockMount(
            controller: session.playbackRig.playback,
            child: EditorCanvasArea(
              session: session,
              brushToolState: brushTool,
              cameraViewEnabled: camera,
              cameraDimOpacity: dim,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    return (session, camera);
  }

  /// The warmer's debounced timers cannot be cancelled by a dispose.
  Future<void> drain(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
  }

  /// The frame the canvas shows — standing still or under a run: its one
  /// picture.
  FramePictureView playedOf(WidgetTester tester) =>
      tester.widget<FramePictureView>(theFramesPicture());

  /// The cels the rows of [nodes] are images of.
  List<BrushFrameKey> celsOf(List<CompositeNode<CanvasStackRow>> nodes) => [
    for (final node in preorderNodes(nodes))
      if (node is CompositeLeaf<CanvasStackRow> &&
          node.payload is CanvasLayerImageRequest)
        (node.payload as CanvasLayerImageRequest).frameKey,
  ];

  /// Whether a row stands LIVE in the tree the canvas paints.
  bool aRowStandsLive(WidgetTester tester) =>
      preorderNodes(playedOf(tester).nodes).any(
        (node) => node is CompositeLeaf<CanvasStackRow> &&
            node.payload is CanvasActiveLayerRow,
      );

  Finder guideOverlay() => find.byWidgetPredicate(
    (widget) => widget is CustomPaint && widget.painter is GuideOverlayPainter,
  );

  for (final cameraView in [false, true]) {
    final seen = cameraView ? 'through' : 'without';
    testWidgets('🚨a cut played alone, seen $seen the camera, plays ON the '
        'canvas: the canvas stays, under the run\'s layer, and no composite '
        'view is built', (tester) async {
      final (s, _) = await pumpArea(tester, cameraView: cameraView);
      s.playbackRig.playback.play(scope: PlaybackScope.activeCut);
      await tester.pump();

      expect(find.byType(CanvasTrackStackView), findsNothing);
      expect(find.byType(PlaybackRunLayer), findsOneWidget);
      expect(
        playedOf(tester).run.landings,
        same(s.playbackRig.prerenderScheduler.landings),
        reason: 'the run\'s pictures are the warmer\'s',
      );
      expect(playedOf(tester).run.pictures, same(s.playbackRig.framePictures));
      s.playbackRig.playback.stop();
      await drain(tester);
    });
  }

  testWidgets('🚨the playhead follows the run: the canvas stands on the frame '
      'the run shows', (tester) async {
    final (s, _) = await pumpArea(tester);
    final playback = s.playbackRig.playback;
    playback.play(scope: PlaybackScope.activeCut);
    await tester.pump();

    for (final frame in [5, 3, 7]) {
      playback.seekToGlobalFrame(frame);
      await tester.pump();
      expect(s.editingFrameCursor.value, frame);
      expect(s.currentFrameIndex, frame);
    }
    expect(
      scrubOf(s).active.value,
      isFalse,
      reason: 'it moves as a scrub moves; it is no scrub gesture',
    );
    playback.stop();
    await drain(tester);
  });

  testWidgets('🚨a step of the run builds the picture again, not the canvas: '
      'the host stays as the run found it, and the rows shown are the '
      'frame\'s the run stands on', (tester) async {
    final (s, _) = await pumpArea(tester);
    // A second cel five frames on: the rows name the frame they are of.
    s.selectFrameIndex(5);
    s.createDrawingAtCurrentFrame();
    s.selectFrameIndex(0);
    await tester.pump();
    final playback = s.playbackRig.playback;
    playback.play(scope: PlaybackScope.activeCut);
    await tester.pump();
    final host = tester.widget<MainCanvasBrushHost>(
      find.byType(MainCanvasBrushHost),
    );
    final atTheStart = celsOf(playedOf(tester).nodes);

    playback.seekToGlobalFrame(5);
    await tester.pump();

    expect(
      tester.widget(find.byType(MainCanvasBrushHost)),
      same(host),
      reason: 'the canvas is not built again for a step',
    );
    expect(celsOf(playedOf(tester).nodes), isNot(atTheStart));
    expect(playedOf(tester).picture.frameIndex, 5);
    expect(
      celsOf(playedOf(tester).nodes),
      celsOf(s.editingCanvas.playingStack.nodes),
      reason: 'the picture is',
    );

    playback.stop();
    await tester.pump();
    expect(
      tester
          .widget<MainCanvasBrushHost>(find.byType(MainCanvasBrushHost))
          .selection
          ?.toBrushFrameKey(),
      allOf(
        isNotNull,
        s.editingCanvas.activeBrushEditorSelection?.toBrushFrameKey(),
        isNot(host.selection?.toBrushFrameKey()),
      ),
      reason: 'the run\'s end builds the canvas again, on the frame it '
          'stopped on',
    );
    await drain(tester);
  });

  testWidgets('the picture standing still is the picture the run plays: its '
      'view is not made again at the run\'s start, nor at its end', (
    tester,
  ) async {
    final (s, _) = await pumpArea(tester);
    final view = tester.state(theFramesPicture());

    s.playbackRig.playback.play(scope: PlaybackScope.activeCut);
    await tester.pump();
    expect(tester.state(theFramesPicture()), same(view));

    s.playbackRig.playback.stop();
    await tester.pump();
    expect(tester.state(theFramesPicture()), same(view));
    await drain(tester);
  });

  testWidgets('🚨seen through the camera, the run is drawn through the '
      'camera\'s view of the frame it stands on — the playhead follows it, '
      'and a canvas that stands again is seen through none', (tester) async {
    final (s, _) = await pumpArea(tester, cameraView: true);
    CameraShot shotOf() => tester.widget<CameraShot>(find.byType(CameraShot));
    expect(
      shotOf().shot,
      isNull,
      reason: '⛔premise: standing still, the camera\'s frame is drawn OVER '
          'the whole canvas — the crop is playback\'s',
    );
    expect(playedOf(tester).viewport, shotOf().view);

    final playback = s.playbackRig.playback;
    playback.play(scope: PlaybackScope.activeCut);
    await tester.pump();
    playback.seekToGlobalFrame(5);
    await tester.pump();

    expect(s.editingFrameCursor.value, 5, reason: 'the playhead follows');
    final shot = shotOf().shot;
    expect(shot, isNotNull);
    expect(shot!.pose, s.camera.cameraPoseForCut(s.requireActiveCut, 5));
    expect(
      playedOf(tester).viewport,
      shot.frameView,
      reason: 'the canvas is seen through the camera at that frame',
    );
    // ↩️The warmer was told the camera the canvas was seen through
    // (`RenderCaches.canvasLook`), to make each row at the level that view
    // drew it at — until a frame became one picture, made whatever it is
    // seen through (D7-2-Q2).

    playback.stop();
    await tester.pump();
    await tester.pump();
    expect(shotOf().shot, isNull);
    await drain(tester);
  });

  /// The first of two cuts run alone and stood three frames before the end
  /// of it, inside [transition] — an O.L into the second, unless a fade out
  /// over its last six frames is named — with a name tag on its SE row:
  /// everything a run lays over its picture.
  Future<EditorSessionManager> runningIntoAnOl(
    WidgetTester tester, {
    required bool cameraView,
    String transition = 'ol',
    bool alone = false,
  }) async {
    late int boundary;
    final (s, _) = await pumpArea(
      tester,
      cameraView: cameraView,
      prepare: (s) {
        // [alone]: no cut after it — the O.L dissolves it into nothing.
        if (!alone) {
          s.cutVerbs.createCut();
        }
        final cuts = s.repository.requireProject().tracks.first.cuts;
        s.selectCut(cuts[0].id);
        boundary = cuts[0].duration;
        // An O.L across the boundary, six frames each side.
        s.transitions.updateTransitionInstructions({
          boundary - 6: InstructionEvent(
            instructionId: transition,
            length: transition == 'ol' ? 12 : 6,
          ),
        });
        // A name tag on the SE row, from the first frame on.
        s.selectLayer(
          s.layers.firstWhere((layer) => layer.kind == LayerKind.se).id,
        );
        s.selectFrameIndex(0);
        s.seEntries.createSeEntryAtCurrentFrame(name: '쿵');
      },
    );
    final playback = s.playbackRig.playback;
    playback.play(scope: PlaybackScope.activeCut);
    await tester.pump();
    playback.seekToGlobalFrame(boundary - 3);
    await tester.pump();
    return s;
  }

  /// The canvas's own picture a run plays on.
  FramePictureView theRunsPicture(WidgetTester tester) =>
      tester.widget<FramePictureView>(theCanvasOwnPictures().first);

  /// The quads the cut's fade lays over the run's picture on its screen
  /// ([FramePictureView.over]), its groups opened.
  List<StackedQuad> theFadesQuads(WidgetTester tester) {
    List<StackedQuad> quadsOf(List<ScreenStackPart> parts) => [
      for (final part in parts)
        ...switch (part) {
          final StackedQuad quad => [quad],
          StackedGroup(:final parts) => quadsOf(parts),
          _ => const <StackedQuad>[],
        },
    ];
    return [
      for (final over in theRunsPicture(tester).over)
        if (over case ShownParts(:final parts)) ...quadsOf(parts),
    ];
  }

  /// The shot's name tags the canvas lays over its picture — their shot's
  /// own picture (`FrameGhosts.nameTags`, 🗣️F-651).
  const theNameTagsKey = ValueKey<String>('canvas-name-tags');
  Finder theNameTags() => find.byKey(theNameTagsKey);

  /// Where the canvas lays its shot's name tags, and how they land.
  (CanvasViewport, PictureLanding) whereTheTagsLie(WidgetTester tester) {
    final tags = tester.widget<FramePictureView>(theNameTags());
    return (tags.viewport, tags.landing);
  }

  /// The O.L's other cut, laid on the run's screen — its picture, not its
  /// shot's name tags riding it.
  FramePictureView thePartner(WidgetTester tester) =>
      tester.widget<FramePictureView>(
        find.byWidgetPredicate(
          (widget) => switch (widget) {
            FramePictureView(
              key: TrackStackPictureKey(picture: FrameGhosts.none),
            ) =>
              true,
            _ => false,
          },
        ),
      );

  /// A screen standing in for the run's, to ask what the run lays its
  /// picture with on it ([FramePictureView.around]).
  StackedScreen aPicture() {
    final EngineFrameTools(:composite, :letters) = appEngineFrameToolsOpen!;
    final standIn = EngineStackScreen(composite, letters);
    addTearDown(standIn.free);
    return StackedScreen(
      standIn,
      viewport: CanvasViewport(),
      landing: PictureLanding.fitted,
    );
  }

  /// Whether the run's picture sits in a clip of Flutter's — which would
  /// cut what its screen lays over it with it.
  Finder aClipAroundThePicture() => find.ancestor(
    of: theCanvasOwnPictures().first,
    matching: find.byType(ShotClip),
  );

  testWidgets('🚨seen through no camera, nothing the run lays is cut — its '
      'picture nor what its screen lays over it — and the O.L\'s other cut '
      'is seen as the canvas sees it (conte-playback-hides-the-pasteboard)', (
    tester,
  ) async {
    final s = await runningIntoAnOl(tester, cameraView: false);

    final picture = aPicture();
    final laid = theRunsPicture(tester).around!(picture);
    expect(
      laid.last,
      same(picture),
      reason: 'a cut played whole is cut nowhere: its picture laid as it '
          'is, over the stage\'s planes laid with it',
    );
    expect(
      laid.whereType<StackedGroup>().where(
        (group) => group.parts.contains(picture),
      ),
      isEmpty,
    );
    expect(aClipAroundThePicture(), findsNothing);
    expect(
      thePartner(tester).panelsView,
      isNull,
      reason: 'the O.L\'s other cut is seen as the canvas sees it',
    );
    final view = tester.widget<CameraShot>(find.byType(CameraShot)).view;
    expect(
      whereTheTagsLie(tester),
      (
        viewportAfter(
          view,
          placementMatrix(
            s.seEntries.shotForCutFrame(
              s.requireActiveCut,
              s.currentFrameIndex,
            ),
          ),
        ),
        PictureLanding.fitted,
      ),
      reason: 'the tags on the frame where the camera stands on the '
          'canvas, in one sample (🗣️F-651)',
    );

    s.playbackRig.playback.stop();
    await drain(tester);
  });

  testWidgets('🚨seen through the camera, what is over the picture is in the '
      'camera\'s frame with it: the SE tags ride the camera, the O.L\'s other '
      'cut is seen through the camera too, and the picture is cut on its '
      'screen as the camera cuts it — not what is laid over it there', (
    tester,
  ) async {
    final s = await runningIntoAnOl(tester, cameraView: true);
    final playback = s.playbackRig.playback;

    final shotWidget = tester.widget<CameraShot>(find.byType(CameraShot));
    final shot = shotWidget.shot!;
    expect(
      nameTagsLaidBy(tester, theNameTags()),
      isNotEmpty,
      reason: 'LIVENESS: the shot names someone',
    );
    expect(
      [for (final node in preorderNodes(theRunsPicture(tester).nodes))
        if (node case CompositeLeaf(payload: CanvasNameTagRow())) node],
      isEmpty,
      reason: 'no tag is a row of the picture the camera reads back',
    );
    expect(
      theRunsPicture(tester).viewport,
      shot.frameView,
      reason: 'the picture is seen through the camera',
    );
    expect(
      whereTheTagsLie(tester),
      (shotWidget.view, PictureLanding.fitted),
      reason: 'the tags stand on the frame the panel holds still, over the '
          'finished shot: a camera\'s move moves none of them (🗣️F-651)',
    );
    final over = theRunsPicture(tester).over;
    final tagsAt = over.indexWhere(
      (part) => part is ShownGuest && part.view.key == theNameTagsKey,
    );
    expect(tagsAt, isNonNegative, reason: 'over the picture');
    expect(
      over.indexWhere((part) => part is ShownParts),
      greaterThan(tagsAt),
      reason: 'under the fade that thins the cut',
    );
    expect(
      thePartner(tester).panelsView,
      shotWidget.view,
      reason: 'the O.L\'s other cut is seen through the camera too',
    );
    (StackCorners, CanvasViewport, bool) seen(StackedOutline outline) =>
        (outline.corners, outline.viewport, outline.cut != null);
    final picture = aPicture();
    // The stage's planes before it, cut at the camera's frame on their own
    // (`stagePlaneParts`).
    final laid = theRunsPicture(tester).around!(picture).last;
    expect(
      laid,
      isA<StackedGroup>().having((group) => group.parts, 'parts', [picture]),
      reason: 'the picture alone is cut',
    );
    expect(
      (laid as StackedGroup).within.map(seen),
      shotOutlines(shotWidget.view, shot, s.requireActiveCut.canvasSize)
          .map(seen),
      reason: 'the picture is cut at its canvas in the camera\'s frame, out '
          'to the whole pixels around each',
    );
    expect(
      aClipAroundThePicture(),
      findsNothing,
      reason: 'what its screen lays over it — the fade, the other cut — is '
          'not cut with it',
    );

    playback.stop();
    await drain(tester);
  });

  // The fade's unit, read where the fade lays something: an O.L's two
  // halves leave the backdrop nothing.
  for (final cameraView in [false, true]) {
    final seen = cameraView ? 'through the camera' : 'through none';
    testWidgets('🚨a run fading out thins the cut\'s unit — seen $seen, '
        '${cameraView ? 'the camera\'s frame' : 'as far as its pasteboard'}: '
        'as the film thins it', (tester) async {
      final s = await runningIntoAnOl(
        tester,
        cameraView: cameraView,
        transition: 'fo',
      );

      final quads = theFadesQuads(tester);
      expect(quads, isNotEmpty, reason: 'LIVENESS: the fade lays its wash');
      final view = cameraView
          ? tester.widget<CameraShot>(find.byType(CameraShot)).view
          : theRunsPicture(tester).viewport;
      final unit = cameraView
          ? s.camera.cameraFrameSize.canvasRect
          : s.requireActiveCut.canvasSize
                .pasteboardAt(PasteboardReach.whole)
                .rect;
      expect(
        [for (final quad in quads) (quad.corners, quad.viewport)],
        everyElement((stackCornersOf(unit), view)),
        reason: cameraView
            ? 'the fade thins the camera\'s frame — apron, paper and picture'
            : 'the pasteboard and what is drawn on it thin with the paper',
      );

      s.playbackRig.playback.stop();
      await drain(tester);
    });
  }

  testWidgets('🚨a cut an O.L dissolves into nothing washes the backdrop '
      'over what it gives up (F-227)', (tester) async {
    final s = await runningIntoAnOl(tester, cameraView: false, alone: true);

    final fade = s.opacityVerbs.activeCutEditingFadeOpacity();
    expect(fade, inExclusiveRange(0, 1), reason: '⛔전제: the cut thins');
    expect(
      [
        for (final over in theRunsPicture(tester).over)
          if (over case ShownParts(:final parts))
            for (final part in parts)
              if (part case StackedGroup(:final opacity)) opacity,
      ],
      [strengthOf(1 - fade)],
      reason: 'no other cut takes a share: the backdrop holds what the cut '
          'gives up',
    );

    s.playbackRig.playback.stop();
    await drain(tester);
  });

  testWidgets('🚨a run keeps its clock, and the canvas its picture, when the '
      'camera view is turned on under it, and off again', (tester) async {
    final (s, camera) = await pumpArea(tester);
    final playback = s.playbackRig.playback;
    // A clock that never waits: what moves it is its ticker alone.
    s.playbackRig.setPlaybackMode(PlaybackMode.skipFrames);
    playback.play(scope: PlaybackScope.activeCut);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final view = tester.state(theFramesPicture());

    for (final throughTheCamera in [true, false]) {
      camera.value = throughTheCamera;
      await tester.pump();
      final before = playback.playlistFrame;
      await tester.pump(const Duration(milliseconds: 250));
      final seen = throughTheCamera ? 'seen through it' : 'seen without it';
      expect(
        playback.playlistFrame,
        isNot(before),
        reason: '$seen, the clock still runs',
      );
      expect(
        tester.state(theFramesPicture()),
        same(view),
        reason: '$seen, the view that holds the run\'s picture is the same — '
            'not made again, and nothing of it made again',
      );
    }
    expect(find.byType(PlaybackRunLayer), findsOneWidget);
    playback.stop();
    await drain(tester);
  });

  testWidgets('a run draws on nothing: no row stands live while it plays, and '
      'one does again the moment it stops', (tester) async {
    final (s, _) = await pumpArea(tester);
    expect(aRowStandsLive(tester), isTrue, reason: '⛔premise: standing still');

    expect(find.byType(InteractiveBrushEditCanvasView), findsOneWidget);

    s.playbackRig.playback.play(scope: PlaybackScope.activeCut);
    await tester.pump();
    expect(
      preorderNodes(playedOf(tester).nodes).any(
        (node) => node is CompositeLeaf<CanvasStackRow> &&
            node.payload is CanvasActiveLayerRow,
      ),
      isFalse,
    );
    expect(
      playedOf(tester).live,
      isNull,
      reason: 'the frame is its one picture: nothing in it is drawn live',
    );
    expect(
      find.byType(InteractiveBrushEditCanvasView),
      findsNothing,
      reason: 'the view a pen draws through is not built under a run',
    );

    s.playbackRig.playback.stop();
    await tester.pump();
    expect(aRowStandsLive(tester), isTrue);
    expect(find.byType(InteractiveBrushEditCanvasView), findsOneWidget);
    await drain(tester);
  });

  testWidgets('the editing chrome leaves for the run: a guide is drawn '
      'standing still, and not while it plays', (tester) async {
    final (s, _) = await pumpArea(tester);
    s.cutVerbs.setActiveCutGuides(
      CutGuides(
        guides: [
          DrawingGuide(
            id: const GuideId('axis'),
            name: 'Axis',
            shape: SymmetryShape(
              axis: GuideAxis(
                origin: CanvasPoint(x: 10, y: 20),
                angleDegrees: 30,
              ),
            ),
          ),
        ],
      ),
    );
    await tester.pump();
    expect(guideOverlay(), findsOneWidget, reason: '⛔premise');

    s.playbackRig.playback.play(scope: PlaybackScope.activeCut);
    await tester.pump();
    expect(guideOverlay(), findsNothing);

    s.playbackRig.playback.stop();
    await tester.pump();
    expect(guideOverlay(), findsOneWidget);
    await drain(tester);
  });

  testWidgets('the warmer makes the canvas\'s pictures for every run — a cut '
      'through the camera or not, and the whole film; the canvas shows a '
      'cut, the track stack the film', (tester) async {
    final (s, camera) = await pumpArea(tester);
    final rig = s.playbackRig;
    expect(rig.prerenderScheduler.pictures, same(rig.framePictures));
    expect(rig.pictures, same(rig.framePictures));

    camera.value = true;
    await tester.pump();
    rig.playback.play(scope: PlaybackScope.activeCut);
    await tester.pump();
    expect(
      rig.playsOnTheCanvas,
      isTrue,
      reason: 'a cut played alone through the camera plays on the canvas',
    );
    rig.playback.stop();
    await tester.pump();

    rig.playback.play(scope: PlaybackScope.allCuts);
    expect(
      rig.playsOnTheCanvas,
      isFalse,
      reason: 'the whole film plays on the track stack',
    );
    expect(
      rig.prerenderScheduler.pictures,
      same(rig.framePictures),
      reason: 'from the same pictures. ↩️It played from composites until '
          '2026-10-10',
    );
    rig.playback.stop();
    await drain(tester);
  });

  group('the run moves the playhead as a scrub does', () {
    test('the cursor and the plan move together, with no session notify, '
        'no scrub flag and no warm', () {
      final s = EditorSessionManager(initialProject: createDefaultProject());
      addTearDown(s.dispose);
      var notices = 0;
      s.addListener(() => notices += 1);

      scrubOf(s).followTheRun(4);

      expect(s.editingFrameCursor.value, 4);
      expect(s.currentFrameIndex, 4);
      expect(scrubOf(s).active.value, isFalse);
      expect(notices, 0, reason: 'the panels are not rebuilt per frame');
    });

    test('a step is a seek: none moves the playhead under a live stroke', () {
      final s = EditorSessionManager(initialProject: createDefaultProject());
      addTearDown(s.dispose);
      s.brushInputActive.value = true;

      scrubOf(s).followTheRun(4);

      expect(s.editingFrameCursor.value, 0);
      expect(s.currentFrameIndex, 0);
    });
  });

  // card the-playhead-cell-draws-a-frame-or-two-behind-the-camera-view-in-
  // playback (검증/서피스 12-16): a cut played alone through the camera on
  // the editing canvas — the very scene measured — wrote no frame shown in
  // 55 seconds of the playhead trace: it was heard from the whole film's
  // stack alone. The canvas's screen tells it as it paints.
  for (final up in [true, false]) {
    testWidgets('🔬the playhead trace ${up ? 'hears' : '⛔with the window '
        'down hears none of'} the frame the canvas played alone through the '
        'camera is handed, and whether it lays its picture', (tester) async {
      final counted = MeasurementMode.debugWindow.value;
      addTearDown(() => MeasurementMode.debugWindow.value = counted);
      PlayheadTrace.install();
      PlayheadTrace.debugReset();
      addTearDown(PlayheadTrace.debugReset);
      MeasurementMode.debugWindow.value = up;
      final (s, _) = await pumpArea(tester, cameraView: true);
      final playback = s.playbackRig.playback;
      playback.play(scope: PlaybackScope.activeCut);
      await tester.pump();

      playback.seekToGlobalFrame(3);
      await tester.pump();
      await tester.pump();
      final cut = s.requireActiveCut.id.value;
      final shownAt3 = [
        for (final line in PlayheadTrace.debugGathered.split('\n'))
          if (line.split('\t') case ['F', _, _, '3', '3', _, _, final screens])
            for (final screen in screens.split(','))
              if (screen.split(':') case [_, final c, '3', final shows, _, _]
                  when c == cut)
                shows,
      ];
      expect(
        shownAt3,
        up ? isNotEmpty : isEmpty,
        reason: 'the frame the head is on, handed to the canvas\'s screen',
      );
      if (up) {
        expect(shownAt3.last, '1', reason: 'its picture laid, as it stands');
      }
      playback.stop();
      await drain(tester);
    });
  }

  testWidgets('🔬…and a frame whose picture is not there yet is told as '
      'handed, the picture before standing in for it', (tester) async {
    final counted = MeasurementMode.debugWindow.value;
    addTearDown(() => MeasurementMode.debugWindow.value = counted);
    PlayheadTrace.install();
    PlayheadTrace.debugReset();
    addTearDown(PlayheadTrace.debugReset);
    MeasurementMode.debugWindow.value = true;
    final (s, _) = await pumpArea(
      tester,
      cameraView: true,
      prepare: (session) {
        // A drawing of its own on 3, inked: a picture to wait for, which
        // nothing makes here.
        session.selectFrameIndex(3);
        session.createDrawingAtCurrentFrame();
        session.selectFrameIndex(0);
        inkEveryCel(session);
      },
    );
    final playback = s.playbackRig.playback;
    playback.play(scope: PlaybackScope.activeCut);
    await tester.pump();

    playback.seekToGlobalFrame(3);
    await tester.pump();
    final cut = s.requireActiveCut.id.value;
    final shows = [
      for (final line in PlayheadTrace.debugGathered.split('\n'))
        if (line.split('\t') case ['F', _, _, '3', '3', _, _, final screens])
          for (final screen in screens.split(','))
            if (screen.split(':') case [_, final c, '3', final shows, _, _]
                when c == cut)
              shows,
    ];
    expect(shows, isNotEmpty, reason: '⛔premise: 3 handed');
    expect(shows, everyElement('0'));
    playback.stop();
    await drain(tester);
  });
}
