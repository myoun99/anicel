import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/core/display_filter.dart' show PictureLanding;
import 'package:anicel/src/models/camera_pose.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart';
import 'package:anicel/src/models/project_background.dart';
import 'package:anicel/src/models/transition_geometry.dart'
    show TransitionVeil;
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/playback/frame_demand.dart'
    show FrameGhosts;
import 'package:anicel/src/services/playback/playback_frame_mapping.dart';
import 'package:anicel/src/ui/canvas/canvas_layer_stack_view.dart'
    show StackedOutline, stackCornersOf;
import 'package:anicel/src/ui/playback/camera_shot.dart' show laidCutTo;
import 'package:anicel/src/ui/playback/canvas_track_stack_view.dart';
import 'package:anicel/src/ui/playback/frame_picture_view.dart';
import 'package:anicel/src/ui/playback/frame_pictures.dart';
import 'package:anicel/src/ui/playback/layer_frame_image_cache.dart';
import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/settle_async.dart';

/// 🗣️a-cut-change-remounts-every-timeline-row-Q2 (유저 「한 화면에 섞어
/// 그린다(근본)」): an O.L's other cut is laid on the screen of the cut
/// under it ([CanvasTrackStackView.shownOver], the film's own guests) —
/// its picture a guest of that screen, and what its unit lays around the
/// picture parts of the same stack — and the cut a screen is its own lays
/// its planes on it the same way (`stagePlaneParts`, card the-stage-planes-
/// on-one-rasteriser), and its fade by the floor washed over it.
///
/// What a cut shows as a guest is what it shows as the screen's own where
/// it takes the screen's seat — whole, the O.L it came in by over: the
/// stage's planes under the picture — the pasteboard as far as it reaches,
/// an absent plane's checkerboard —, the picture cut where the camera cuts
/// it, its veils. Else the cut an O.L leaves alone jumps there.
///
/// ⚠️Not at a share under whole: there the screen's own is thinned by the
/// floor washed over it, as the editing canvas thins its own (`_laidFirst`,
/// `_cutFadeOver`), and a guest as one group by the engine — the two part
/// by a few levels on a plane's edge a pixel cuts part-way (🔬12-09: the
/// wash's edge covers that pixel as the plane's does, so the plane shows
/// through it by both). No cut takes the seat at a share under whole.
void main() {
  opensTheEnginesScreens();
  const frameSize = CanvasSize(width: 8, height: 8);
  const wide = CanvasSize(width: 16, height: 8);
  const screenSize = Size(140, 90);
  final view = CanvasViewport(zoom: 2, panX: 40, panY: 30);
  final screen = GlobalKey();

  Cut cutOf(String id, CanvasSize canvasSize) => Cut(
    id: CutId(id),
    name: id,
    layers: const [],
    duration: 6,
    canvasSize: canvasSize,
  );
  final live = cutOf('cut-a', frameSize);
  final other = cutOf('cut-b', wide);

  /// Pictures of cuts nothing is drawn on: the stage alone, the paper
  /// [background] where a picture lays its paper, the pasteboard as far as
  /// [reach].
  StackRun stageAlone(
    ProjectBackground background, {
    PasteboardReach reach = PasteboardReach.whole,
  }) {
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
          pasteboardReach: reach,
          paintPaper: picture.paintPaper,
          paperBackground: background,
          look: null,
        ),
      ),
    );
  }

  /// The other cut, the stage's, whole — the O.L it came in by over —
  /// under [veils].
  TrackStackContribution theOther({List<TransitionVeil> veils = const []}) =>
      TrackStackContribution(
        cut: other,
        localFrameIndex: 1,
        globalFrameIndex: 3,
        trackIndex: 1,
        opacity: 1,
        isBottomTrack: true,
        veils: veils,
      );

  /// A screen of a cut that lays nothing on it — a track's above the stage
  /// with nothing drawn, on no paper — for the other cut to be a guest of.
  final nothing = TrackStackContribution(
    cut: live,
    localFrameIndex: 3,
    globalFrameIndex: 3,
    trackIndex: 0,
    opacity: 1,
    isBottomTrack: false,
    veils: const [],
  );

  /// The live cut's picture, cut to [cutTo].
  FramePictureView theLiveCut(
    StackRun pictures, {
    List<StackedOutline> cutTo = const [],
  }) => FramePictureView(
    run: pictures,
    picture: (
      cut: live,
      frameIndex: 3,
      paintPaper: true,
      ghosts: FrameGhosts.none,
    ),
    nodes: const [],
    viewport: view,
    landing: PictureLanding.fitted,
    laysWhatItMisses: true,
    around: laidCutTo(cutTo),
  );

  /// The track stack of [positions].
  CanvasTrackStackView theStack(
    StackRun pictures,
    List<TrackStackContribution> positions, {
    required bool throughTheCamera,
    required int pasteboardArgb,
    required bool pasteboardNone,
    required ProjectBackground background,
    PasteboardReach reach = PasteboardReach.whole,
    double scale = 1,
    bool square = false,
    CanvasViewport? seenThrough,
    PictureLanding landing = PictureLanding.fitted,
  }) => CanvasTrackStackView(
    globalFrame: const AlwaysStoppedAnimation<int?>(3),
    positionsOf: (_) => positions,
    stackOf: (_, _) => const [],
    pictures: pictures,
    cameraFrameSize: frameSize,
    cameraViewEnabled: throughTheCamera,
    cameraLanding: landing,
    // Turned, so the camera's frame and the canvas cut it on edges that
    // are no pixel's — unless [square].
    cameraPoseOf: (_, _) => CameraPose(
      center: CanvasPoint(x: 9, y: 4),
      scale: scale,
      rotationDegrees: square ? 0 : 12,
    ),
    viewport: seenThrough ?? view,
    pasteboardReach: reach,
    pasteboardArgb: pasteboardArgb,
    pasteboardNone: pasteboardNone,
    background: background,
  );

  Widget onTheScreen(Widget child) => MaterialApp(
    home: Align(
      alignment: Alignment.topLeft,
      child: RepaintBoundary(
        key: screen,
        child: SizedBox.fromSize(
          size: screenSize,
          child: ColoredBox(color: const Color(0xFF203040), child: child),
        ),
      ),
    ),
  );

  /// The screen once what it shows stands still: two shots alike.
  Future<Shot> settled(WidgetTester tester) async {
    var last = await shotOf(tester, screen);
    for (var round = 0; round < 40; round += 1) {
      await lendBothClocks(tester, rounds: 2);
      await tester.pump();
      final now = await shotOf(tester, screen);
      if (_alike(now.rgba, last.rgba)) {
        return now;
      }
      last = now;
    }
    fail('LIVENESS: the screen never stood still');
  }


  /// What a cut shows as a guest of a screen, against what it shows as the
  /// screen's own, seen as the case says.
  Future<void> asItsOwn(
    WidgetTester tester, {
    required bool throughTheCamera,
    required bool pasteboardNone,
    required bool paperNone,
    required bool veils,
    required bool wide,
    required bool offGrid,
    required bool square,
    bool corners = false,
    PictureLanding landing = PictureLanding.fitted,
  }) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    final background = paperNone
        ? const ProjectBackground.color(0xFFFFFFFF, none: true)
        : ProjectBackground.defaultBackground;
    final reach = wide ? PasteboardReach.quarter : PasteboardReach.whole;
    // ⚠️So far in that the pasteboard's corners are off the screen
    // (above): its edges are cut part-way, its corners not seen.
    final seenThrough = corners
        ? CanvasViewport(zoom: 1.3, panX: 40.4, panY: 30.3)
        : offGrid
        ? CanvasViewport(zoom: 3.9, panX: 40.4, panY: 30.3)
        : view;
    final pictures = stageAlone(background, reach: reach);
    await itsToolsOpen(tester, pictures.pictures.store);
    final theCut = theOther(
      veils: veils ? const [(color: 0xFFE02060, opacity: 0.5)] : const [],
    );
    Widget stackOf(List<TrackStackContribution> positions) => onTheScreen(
      theStack(
        pictures,
        positions,
        throughTheCamera: throughTheCamera,
        pasteboardArgb: 0xFF123456,
        pasteboardNone: pasteboardNone,
        background: background,
        reach: reach,
        scale: wide ? 2 : 1,
        square: square,
        seenThrough: seenThrough,
        landing: landing,
      ),
    );

    await tester.pumpWidget(stackOf([theCut]));
    final itsOwn = await settled(tester);
    await tester.pumpWidget(stackOf([nothing, theCut]));
    final aGuest = await settled(tester);

    final (:most, :count) = _apart(aGuest.rgba, itsOwn.rgba);
    expect(
      (most: most <= 2, count: count),
      (most: true, count: 0),
      reason: 'a guest as the screen\'s own: the most a channel differs '
          '($most) and the pixels past two levels',
    );
  }

  for (final (
        name,
        throughTheCamera,
        pasteboardNone,
        paperNone,
        veils,
        wide,
        offGrid,
        square,
      )
      in [
        ('its pasteboard under it', false, false, false, false, false, false,
            false),
        ('absent planes, checkered', false, true, true, false, false, false,
            false),
        // The paper's checker on the pasteboard's colour — an absent
        // pasteboard's checker is the paper's cells too, and hides it —
        // seen at a zoom and pan whose canvas edges are no pixel's.
        ('an absent paper on its pasteboard, off the grid', false, false,
            true, false, false, true, false),
        ('through the camera', true, false, false, false, false, false,
            false),
        ('through the camera, absent planes', true, true, true, false, false,
            false, false),
        // A camera square to the screen, here and below: the planes' edges
        // inside its frame on whole pixels. Turned, and with a plane's
        // corners on the screen, below the list.
        ('through the camera, an absent paper on its pasteboard', true,
            false, true, false, false, false, true),
        // Zoomed out on a pasteboard a quarter deep: the camera sees past
        // its wall, where the apron stops.
        ('through a camera that sees past the pasteboard', true, false,
            false, false, true, false, true),
        // …and past the paper, absent: its checker where the camera sees
        // the paper, not where the panel's view would lay it.
        ('through a camera that sees past an absent paper', true, false,
            true, false, true, false, true),
        ('veiled', false, false, false, true, false, false, false),
        ('veiled, through the camera', true, false, false, true, false,
            false, false),
      ]) {
    testWidgets('🚨a cut laid as a guest of a screen shows what it shows as '
        'the screen\'s own: $name', (tester) async {
      await asItsOwn(
        tester,
        throughTheCamera: throughTheCamera,
        pasteboardNone: pasteboardNone,
        paperNone: paperNone,
        veils: veils,
        wide: wide,
        offGrid: offGrid,
        square: square,
      );
    });
  }

  // 🚨One rasteriser for both: a turned edge — the wall of the pasteboard
  // the camera sees, an absent paper's edge — and the corner of a plane.
  // ↩️The screen's own had its planes painted by Flutter's rasteriser
  // (`StagePlanesPainter`, `PlaybackFramePainter`), a guest by the engine on
  // the screen, and the two anti-aliased those 5 to 26 levels apart
  // (🔬12-09, every case below), so the cases above kept the camera square
  // and the corners off the screen.
  for (final (name, throughTheCamera, paperNone, wide, corners) in [
    ('through a turned camera, an absent paper on its pasteboard', true,
        true, false, false),
    ('through a turned camera that sees past the pasteboard', true, false,
        true, false),
    ('through a turned camera that sees past an absent paper', true, true,
        true, false),
    ('its pasteboard\'s corners seen, an absent paper on it, off the grid',
        false, true, false, true),
    ('through the camera, its pasteboard\'s corners seen', true, false,
        true, true),
  ]) {
    testWidgets('🚨a cut laid as a guest of a screen shows what it shows as '
        'the screen\'s own: $name', (tester) async {
      await asItsOwn(
        tester,
        throughTheCamera: throughTheCamera,
        pasteboardNone: false,
        paperNone: paperNone,
        veils: false,
        wide: wide,
        offGrid: false,
        square: false,
        corners: corners,
      );
    });
  }

  // F-652-Q1: a shot whose look is smooth lands a part of a pixel off the
  // grid — a guest's picture as the screen's own, or the cut an O.L
  // leaves alone slides that part of a pixel as it takes the seat.
  testWidgets('🚨a cut laid as a guest of a screen shows what it shows as '
      'the screen\'s own: through a camera whose look is smooth, off the '
      'grid', (tester) async {
    await asItsOwn(
      tester,
      throughTheCamera: true,
      pasteboardNone: false,
      paperNone: false,
      veils: false,
      wide: false,
      offGrid: true,
      square: true,
      landing: PictureLanding.smooth,
    );
  });

  testWidgets('🚨a picture cut anew, and nothing else changed, shows its new '
      'cut', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    final pictures = stageAlone(ProjectBackground.defaultBackground);
    await itsToolsOpen(tester, pictures.pictures.store);
    Widget cutTo(Rect rect) => onTheScreen(
      theLiveCut(
        pictures,
        cutTo: [
          StackedOutline(
            stackCornersOf(rect),
            viewport: view,
            landing: PictureLanding.fitted,
          ),
        ],
      ),
    );

    await tester.pumpWidget(cutTo(const Rect.fromLTWH(0, 0, 8, 8)));
    final whole = await settled(tester);
    await tester.pumpWidget(cutTo(const Rect.fromLTWH(0, 0, 4, 8)));
    final half = await settled(tester);

    expect(
      _apart(half.rgba, whole.rgba).count,
      greaterThan(0),
      reason: 'the half the cut leaves out goes',
    );
  });
}

bool _alike(List<int> one, List<int> two) {
  if (one.length != two.length) {
    return false;
  }
  for (var at = 0; at < one.length; at += 1) {
    if (one[at] != two[at]) {
      return false;
    }
  }
  return true;
}

/// How far [one] stands from [two]: the most a channel differs, and the
/// pixels a channel of which differs by more than two levels.
({int most, int count}) _apart(List<int> one, List<int> two) {
  var most = 0;
  var count = 0;
  for (var pixel = 0; pixel < one.length; pixel += 4) {
    var far = 0;
    for (var at = pixel; at < pixel + 4; at += 1) {
      final by = (one[at] - two[at]).abs();
      far = by > far ? by : far;
    }
    most = far > most ? far : most;
    if (far > 2) {
      count += 1;
    }
  }
  return (most: most, count: count);
}
