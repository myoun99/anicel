import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data' show ByteData, Uint32List;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart'
    show GestureBinding, PointerDownEvent, PointerEvent, PointerHoverEvent;
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:flutter/widgets.dart';
import 'package:gpu_engine/gpu_engine.dart';

import '../../core/display_filter.dart' show PictureLanding;
import '../../core/once_a_microtask.dart';
import '../../core/one_pass_at_a_time.dart';
import '../../core/stroke_times.dart';
import '../../core/tree_nodes.dart';
import '../../core/ui_work_clock.dart';
import '../../core/zero_bytes.dart';
import '../../models/bitmap_surface.dart'
    show BitmapSurface, defaultCelTileSize;
import '../../models/bitmap_tile.dart' show BitmapTile;
import '../../models/brush_frame_key.dart';
import '../../models/canvas_size.dart';
import '../../models/canvas_viewport.dart';
import '../../models/composite_tree.dart';
import '../../models/cut_id.dart';
import '../../models/frame_id.dart';
import '../../models/layer.dart' as film;
import '../../models/layer_id.dart';
import '../../models/pasteboard_bounds.dart' show PasteboardReach;
import '../../models/project_background.dart' show ProjectBackground;
import '../../models/project_id.dart';
import '../../models/tile_coord.dart';
import '../../models/track_id.dart';
import '../../native/app_gpu_engine.dart' show FrameKernelsToCome;
import '../../native/app_kernels_ahead.dart' show appEngineGetsReady;
import '../../native/beneath_the_window.dart';
import '../../native/engine_frame_tools.dart';
import '../../native/screen_texture.dart' show ScreenTexture;
import '../../services/brush_frame_store.dart' show CelUnreadableNow;
import '../../services/layer_pose_matrix.dart' show LayerPlacement;
import '../../services/playback/frame_demand.dart';
import '../brush/canvas_floor_insets.dart' show CanvasFloorInsets;
import '../canvas/after_frame_once.dart';
import '../canvas/bitmap_surface_painter.dart' show BitmapSurfacePainter;
import '../canvas/canvas_layer_stack_view.dart'
    show
        AntsOver,
        CanvasActiveLayerRow,
        CanvasStackRow,
        EngineStackScreen,
        LiftedRowPainters,
        LiveRows,
        LiveSurfaceTokens,
        ScreenStackPart,
        StackColour,
        StackedFloor,
        StackedFrame,
        StackedGroup,
        StackedPrint,
        StackedScreen,
        pluginStepsOf,
        waitsForItsSteps;
import '../canvas/frame_on_canvas.dart';
import '../canvas/fx_plugin_stages.dart' show FxPluginStages;
import '../canvas/ants_in_the_picture.dart' show AntsInThePicture;
import '../canvas/picture_up_view.dart';
import '../canvas/shown_cels.dart' show ShownCels;
import '../canvas/stage_planes_painter.dart'
    show StageFloor, StagePlane, stackPaintOfPlane;
import '../canvas/viewport_canvas_transform.dart' show landedViewport;
import '../debug/picture_writes.dart';
import '../debug/playhead_trace.dart';
import '../effective_device_pixel_ratio.dart';
import '../engine_screen_texture.dart';
import '../picture_seen_through.dart';
import '../told_outside_the_build.dart';
import 'camera_shot.dart' show canvasOutline;
import 'engine_frame_picture_store.dart';
import 'frame_pictures.dart';
import 'frame_wait_mark.dart';
import '../widgets/still_raster.dart';
import 'picture_failure_report.dart';
import 'stacked_frame_picture.dart';
import '../listenable_rebind.dart';

part 'live_cel_screen.dart';
part 'paper_under_ink.dart';
part 'shown_as_a_print.dart';
part 'steps_ready_ahead.dart';

/// What a screen showing frames takes from their maker: the signal that a
/// frame's picture landed, and the pictures the frames are kept in.
typedef StackRun = ({Listenable landings, FramePictures pictures});

/// 🚨★★★A FRAME ON SCREEN IS ITS ONE PICTURE (one-picture-per-frame ②-2 ·
/// ②-3, D7-2-Q3=a): the frame [nodes] stack for [picture], as its maker
/// made it ([FramePictures]) — drawn, never composited here. A frame two
/// screens show the same way is one picture: the canvas standing on a frame
/// and a run playing it show the same one, and pressing Play changes
/// nothing on the screen.
///
/// A frame not there yet is made by the run's maker as it walks ahead of
/// the playhead — or by this view at once ([laysWhatItMisses]); meanwhile
/// the last picture shown stands ([wholeFrames]; 유저 2026-10-08: 「재생바는
/// 지나가고있는데 그림이 없어서 비어있다던가」) or the frame is drawn as it
/// stands. A frame the maker gave up on is drawn from its cels as they
/// stand ([FramePictures.drawingNow]): nothing waits for it, and what it
/// shows is the frame without what would not come. So is a frame of no row
/// — its page alone, of which the store keeps no picture
/// ([FramePictures.drawsOnlyItsPage]).
///
/// 🚨A CANVAS THAT STANDS WRITES ITS LIVE ROWS INTO THE PICTURE ([live],
/// ②-4): each change of theirs is composed in where it lands, in the paint
/// that shows it ([StackedFrame.movedSince] →
/// [EngineFramePictureStore.patch]); a stroke that lands moves the picture
/// to the frame's next key ([EngineFramePictureStore.move]). ↩️Drawn as it
/// stood over the picture until then, a step and its picture were two
/// images of one frame, and their edges drew apart (F-465).
/// A float or a lift in hand is a change like any other, told where it
/// lands a step of the hand at a time (`LiveSurfaceTokens`). Where a change
/// cannot be told by where it lands — a cel a lift holds that is not in
/// hand — the frame is drawn as it stands, on a screen of this view's that
/// is no picture of the frame, until its key moves.
///
/// 🚨★★★SHOWN THROUGH A TEXTURE OF ITS OWN, PRESENTED IN ITS PAINT
/// ([_RenderFrameScreen]): a picture written into shows at the next paint.
/// ↩️A picture was a `ui.Image` over a `flutter_gpu` texture, a new image
/// after every write: the engine takes an image for a value, and on iPhone
/// and iPad (Impeller, Metal) a screen is drawn again only where its drawing
/// changed from the frame before, an image told apart by its identity alone
/// (`DlImage::Equals`) — so a stroke written into the very image the screen
/// drew went nowhere: invisible while drawn and after, until the frame was
/// left and come back to (F-509, 유저 2026-10-30 「홍보 한참인데 진짜
/// 비상사태」; 1079 from its second stroke, every stroke from 1080). A
/// texture's layer is marked dirty whatever it shows
/// (flow/layers/texture_layer.cc:22, `TextureLayer::Diff`).
///
/// ↩️Each screen stacked a frame from its ROWS' images
/// (`CanvasLayerStackView`), and composited them again into a buffer of its
/// own at the display's level.
class FramePictureView extends StatefulWidget {
  const FramePictureView({
    super.key,
    required this.run,
    required this.picture,
    required this.nodes,
    required this.viewport,
    this.panelsView,
    required this.landing,
    this.live,
    this.standsAs,
    this.laysWhatItMisses = false,
    this.wholeFrames = true,
    this.alreadyShown = false,
    this.drawnLive = const {},
    this.print,
    this.carriesTheOverlays = false,
    this.stood,
    this.placedOnPanel,
    this.over = const [],
    this.overBeneath,
    this.around,
  }) : assert(
         print == null || around == null,
         'a print is laid by its own, with nothing around it',
       );

  final StackRun run;

  /// The frame this view shows, and whether its screen paints its paper.
  final DemandedPicture picture;

  /// The tree the screen stacks for [picture] — the key of its picture
  /// ([FramePictures.keyOfStack]).
  final List<CompositeNode<CanvasStackRow>> nodes;

  final CanvasViewport viewport;

  /// The panel's own view — the one a pan moves — where [viewport] sees
  /// the frame through a camera over it; null where [viewport] is the
  /// panel's. What a frame of another cut left up stands moved by
  /// (`_RenderFrameScreen._panStood`).
  final CanvasViewport? panelsView;
  /// How its picture lands on the screen through [viewport] — the camera's
  /// look where it is seen through the camera (`CameraShotAt.landing`),
  /// fitted where through none: the canvas ([landedViewport]).
  final PictureLanding landing;

  /// The rows a canvas that stands draws live ([LiveRows]) — what a stroke,
  /// a float or a lift moves with no new frame. Null for a screen that
  /// draws nothing live: a run, the track stack.
  final LiveRows? live;

  /// The canvas this view is, drawing [live], to what is held of the
  /// chains of the frame it stands on ([EngineChainHolds.settleOnce]):
  /// the session's, whose moves make its frames for it as well
  /// (`StandsWithItsPicture`); where none, the view itself — the conte's
  /// pictures, each on a frame of its own.
  final Object? standsAs;

  /// Whether a frame not there yet is made by this view — at once, at the
  /// front of the store's line ([FramePictures.makeShown]) — rather than
  /// left to the run's maker walking ahead of the playhead.
  final bool laysWhatItMisses;

  /// Whether a frame not there yet leaves the last one shown standing until
  /// it is, or is drawn as it stands meanwhile from the cels in hand
  /// ([FramePictures.frameAsItStands]) — a canvas that stands, where a row
  /// being drawn on may not wait for its neighbours: a frame of the cut it
  /// showed last. 🗣️A frame of a cut nothing of which was there — another
  /// than the one it showed, or any of a file just opened — stands bare
  /// till its picture comes (the-standing-canvas-composes-a-frame-twice-
  /// before-its-picture-Q5 · Q7 = blank, 유저 2026-11-18 「빈 종이로
  /// 기다린다」): a cut a command opened, or a file.
  ///
  /// ⛔Not one flag with [laysWhatItMisses]: who makes a frame and whether
  /// a frame waits to be whole are two questions, and a track stack's
  /// parked cut asks the first and waits. ↩️One flag, `run`, answered both
  /// on `CanvasLayerStackView` until the track stack drew its cuts there
  /// (2026-10-10) and asked the second without the first.
  final bool wholeFrames;

  /// Whether what this view shows is on screen already, painted by another
  /// route it takes over from — the conte's printed pictures, drawn live
  /// while its brush is on. Its first frame then reads every cel it draws
  /// on this thread, whatever it takes: a picture on screen may not go
  /// blank for the frames a read off it takes (F-215, 유저 2026-09-28:
  /// 「브러시 허용 on시 … 그림이 사라졌다가 다시 렌더되서 보이기시작. on하든off하든
  /// 바뀌는게 없어야」).
  ///
  /// ⛔False is every other view's first frame — a project opened, a cut
  /// switched to: nothing of it was on screen, and a whole cold stack read
  /// in one build is a stall nobody asked for.
  ///
  /// ↩️`CanvasLayerStackView.alreadyShown`, until the conte's live picture
  /// was the frame's one picture (one-picture-per-frame ②-3), which left it
  /// behind: the switch's frame drew the picture without its cut's rows.
  final bool alreadyShown;

  /// The cels the canvas under this view draws live — its active rows'
  /// (`CanvasActiveLayerRow.frameKey`). One of them this view is handed at
  /// the next build was on screen a frame ago, and is read on this thread:
  /// the cel you were just drawing, whole as a ghost on the first frame of
  /// the frame you stepped to (유저 2026-09-17: 「보이는 중이랑 결과랑 절대로
  /// 다르면 안 되」).
  ///
  /// ⛔Only those: any other cel this view is handed arrives as it is read
  /// off the UI thread — a whole cold stack read in one build is a stall.
  ///
  /// ↩️`CanvasLayerStackView.drawnLive`, until the ghosts were one picture
  /// too (one-picture-per-frame ②-5b-1).
  final Set<BrushFrameKey> drawnLive;

  /// How it is shown where its print lies — a conte's picture, drawn live
  /// over the page that prints it —, null where it is shown as it is.
  ///
  /// 🗣️F-215 · I-132-Q34 a: nothing of it, its ground neither, while it
  /// draws nothing — a frame that waits for its plugins, its picture not
  /// made yet — so what it took over from shows meanwhile: the conte's
  /// print, the last finished picture (「on하든off하든 바뀌는게 없어야」 ·
  /// 「직전 완성 그림에 머문다」).
  final ShownAsAPrint? print;

  /// Whether what is drawn over the canvas stands on this view's frame up
  /// ([PictureUpView]): the canvas's frame, seen through the panel's view.
  ///
  /// ⛔Not a picture seen through another view — a run seen through the
  /// camera — nor one of a texture beside the frame's — the ghosts over it,
  /// the track stack's cuts: one clock is one picture's, and whether
  /// pictures on textures of their own are put up together is asked
  /// (a-pan-moves-the-overlays-before-the-canvas, 11-16 (ㄱ)).
  /// A picture laid on a panel's paper ([placedOnPanel]) carries the
  /// paper's clock through the paper's view, whatever camera it is seen
  /// through, with every other picture laid there: they go up together
  /// (관제 11-16 (ㄱ) 「덮는 어니언 = 묶는다」, F-673).
  final bool carriesTheOverlays;

  /// Where the playhead stands for the frame this view shows, where that is
  /// the canvas's frame: what is drawn by the playhead is drawn as it goes
  /// up on this view's screen ([FrameOnCanvas]) — seen through a camera or
  /// through none, so ⛔not one question with [carriesTheOverlays]. Null
  /// for every other view.
  final CanvasStand? stood;

  /// Where the view of a panel's paper — [panelsView] — lays this view's
  /// box: its corner on the panel (a conte's picture drawing live, F-673).
  /// Its frame up stands where it was drawn there through a zoom, as a
  /// sheet's ink window's does (`LiveCelScreen`). Null where the box is
  /// the panel's own.
  final Offset? placedOnPanel;

  /// What is shown over the frame on this view's screen, bottom to top: as
  /// one picture with it, on its texture ([ShownOver]).
  final List<ShownOver> over;

  /// What is laid last over the frame where it is seen beneath the window,
  /// and in no other of its pictures: what the app draws over it there
  /// itself, told what the picture up holds of it
  /// ([PictureUpView.heldBeneath]) — the camera view's dim.
  ///
  /// 🚨WHAT MOVES IS THE APP'S TO DRAW (card an-outline-drawn-by-hand-keeps-up-
  /// with-the-cursor, 검증/서피스 2026-12-31). In every picture, the dim was
  /// drawn again with the whole of one at each step of a camera's frame
  /// dragged, and stood 3 px and more off the outline the app draws in 71
  /// pictures of 97; laid by the app, in none of 99. A picture at rest
  /// beneath the window has it, for the app's cursor is over that one and
  /// under all the app draws ([BeneathTheWindow]).
  ///
  /// 🚨WHAT IS IN A PICTURE GOES WITH THAT PICTURE. The first step of a hand
  /// finds one up that holds it, and the next picture is a frame of the app's
  /// away or more: till that is up, what the app draws of the same — the
  /// camera's outline — stands as the picture has it.
  final OverBeneath? overBeneath;

  /// What this view's own picture is laid with on its screen, under what is
  /// [over] it — as a guest's is ([ShownGuest.around]): cut where a run
  /// seen through the camera cuts it (`shotOutlines`), the film's cut with
  /// the planes, veils and fade of its unit (`CanvasTrackStackView`). The
  /// picture alone where null.
  final List<ScreenStackPart> Function(StackedScreen picture)? around;

  @override
  State<FramePictureView> createState() => _FramePictureViewState();
}

/// Whether a frame is drawn as it stands where its picture is shown
/// ([whole]).
///
/// 🚨READ AT EACH PAINT, not handed to the painter at a build: a change of
/// the live rows moves it with no build — a change no patch can follow.
/// Handed at the build before, a frame gone to be drawn as it stands showed
/// the picture without the change until the next build.
final class _DrawnAsItStands {
  /// The live rows moved where no patch can follow: the frame is drawn as
  /// it stands until its key moves.
  bool whole = false;
}

/// How a frame screen's box lays its frame on its texture: the view through
/// `viewport` at `devicePixelRatio`, its corner on the texel `corner`,
/// the texels what it holds lies on with the margin a pan spares,
/// [left, top, right, bottom) — what a frame through another camera draws
/// alone (`EngineStackScreen.show`'s `holding`) —, and the target the
/// frame before was drawn on, if any ([ScreenTexture.drawnOnLast]): what
/// this one takes from, where its own holds nothing of it
/// (`EngineStackScreen.show`'s `last`).
typedef _OnTheTexture = ({
  CanvasViewport viewport,
  double devicePixelRatio,
  PictureLanding landing,
  (int, int) corner,
  (int, int, int, int) holding,
  GpuSurface? last,
  GpuSheets Function(GpuEngine engine)? sheetsOn,
});

/// What a frame screen's box ([_RenderFrameScreen]) asks, in its paint, of
/// what hands it its frames — a frame's picture view ([FramePictureView]),
/// or a cel's live screen ([LiveCelScreen]). The box is one: how a frame
/// goes up through its texture, stands where it was drawn for through a
/// pan, and waits for the engine is the same whoever feeds it.
abstract interface class _FrameFeed {
  /// Writes what moved since the paint before into what is shown, before
  /// it is shown: what this frame's paint moves is what this frame shows.
  /// What it lays on the canvas for this view alone it lays in [_show],
  /// which a paint asks only where it draws a frame: one lay a frame of
  /// the screen's, not one a paint.
  void _catchUp();

  /// Whether there is a frame to show — a picture, or [asItStands] — and
  /// the engine's tools open to show it with.
  bool _hasAFrame(StackedFrame? asItStands);

  /// The screen the frame as it is drawn now is shown from — [frame]'s
  /// where no picture is shown —, laid where it is behind: what the box
  /// shows onto its texture, with what is shown over it
  /// ([FramePictureView.over]).
  EngineStackScreen _screenToShow(StackedFrame? frame);

  /// Tells the place the frame is shown in whether the engine keeps it
  /// from the screen at this paint — [refused] where the paint's lay met
  /// kernels still to be compiled ([FrameKernelsToCome]).
  void _waitsAtPaint({required bool refused});

  /// The frame it was handed last, and whether what it lays is that
  /// frame's picture — null for a feed no run hands frames
  /// ([PlayheadTrace.screenPainted]).
  ScreenHanded? get _handed;

  /// What this feed would show standing on the frame [frame] is of, of what
  /// it shows of the one it stands on: its picture's screen, where that is
  /// [there] — none where it would show nothing.
  ({bool there, EngineStackScreen? screen}) _wouldShowAt(
    DemandedPicture frame,
  );

  /// Whether what the frame to come shows is a step of what is in the hand
  /// — a stroke's, a float's —, as [_catchUp] found it last.
  bool get _showsAStep;

  /// Whether nothing but steps of the stroke in hand came since [_catchUp]
  /// last: what may be drawn between two frames of the app's.
  bool get _onlyStepped;

  /// Whether a stroke is in hand on what it shows.
  bool get _holdsAStroke;
}

/// Reports [thrown], the first throw a cel's reading gave while [doing]
/// — the cel noted and drawn without — or what refused a picture [of] a
/// frame, null where it is of none.
void _report(
  (Object, StackTrace)? thrown,
  String doing, {
  required DemandedPicture? of,
}) {
  if (thrown != null) {
    reportPictureFailure(
      thrown,
      library: 'frame picture view',
      doing: doing,
      of: of == null ? null : (cut: of.cut, frameIndex: of.frameIndex),
    );
  }
}

class _FramePictureViewState extends State<FramePictureView>
    implements _FrameFeed {
  /// The frame [_look] was handed last, and the key of its picture.
  ({FramePictureKey key, String cut, int frame})? _looked;

  @override
  ScreenHanded? get _handed => switch (_looked) {
    (:final key, :final cut, :final frame) => (
      cut: cut,
      frame: frame,
      shows: key == _showing,
    ),
    null => null,
  };

  @override
  ({bool there, EngineStackScreen? screen}) _wouldShowAt(
    DemandedPicture frame,
  ) {
    final own = (
      cut: frame.cut,
      frameIndex: frame.frameIndex,
      paintPaper: widget.picture.paintPaper,
      ghosts: widget.picture.ghosts,
    );
    final key = _pictures.keyOfStack(_pictures.stackOf(own), own);
    final picture = _store.peek(key);
    return (
      // A shot that names no one has no view of its tags.
      there:
          picture != null ||
          own.ghosts == FrameGhosts.nameTags && _pictures.drawsOnlyItsPage(key),
      screen: picture?.screen,
    );
  }

  /// The key of the frame shown — its picture, held for this view by the
  /// store; or the frame as it stands.
  FramePictureKey? _showing;

  /// The frame's picture shown, held by this view.
  EngineFramePicture? _shown;

  /// A frame of no row, or one the maker gave up on, drawn as its cels
  /// stand — by a view that draws nothing live ([_live] where it does).
  StackedFrame? _asItStands;

  /// The cut of the frame this view put on its screen last — its picture,
  /// or the frame as it stands ([_show]); null till it puts one there. A
  /// frame of another cut stands bare against it ([_standsBare]).
  CutId? _cutOnScreen;

  /// The frame as it stands with its live rows ([LiveRows]) — drawn
  /// wherever its picture is not shown or [_standing], and the body every
  /// patch is drawn by. Null where this view draws nothing as it stands.
  StackedFrame? _live;

  /// What moves [_live]'s pixels ([StackedFrame.changes]).
  Listenable? _liveChanges;

  /// The cels this view had in hand when it last stood its frame — on
  /// screen, in its picture or as they stand. One an edit takes out of hand
  /// is read on this thread when the view is next handed its tree, at the
  /// next build of every screen that shows one: the frame after an edit
  /// shows the edit, not the drawing before it, nor a blank (H27, iPhone
  /// 2026-08-27: 「이전 변형하기 전 그림이 남아있었음」; 유저 2026-09-17:
  /// 「보이는 중이랑 결과랑 절대로 다르면 안 되」).
  ///
  /// ↩️The editing stack composed on the spot a row it held an image of at
  /// an older revision (`CanvasLayerStackView._wasOnScreen`), until the
  /// ghosts were one picture too (one-picture-per-frame ②-5b-1).
  Set<BrushFrameKey> _onScreen = const {};

  /// The key the frame was last stood by ([FramePictures.keyAsItStands]):
  /// a tree handed under it is that frame handed again.
  FramePictureKey? _stoodBy;

  final LiftedRowPainters _painters = LiftedRowPainters();

  /// What of the live rows the picture shown holds, to measure their next
  /// change from — null while it cannot be told.
  ///
  /// 🚨NULL IS 「nothing held」, never an empty set of tokens: an EMPTY
  /// cel's tokens are empty too, and they are a base to measure from — a
  /// stamp's usual target is an empty cel. ↩️The display buffer marked
  /// 「nothing kept」 with a sentinel it compared by identity, after a check
  /// by emptiness refused the stamp's ghost its patch on every move there
  /// (F-130).
  LiveSurfaceTokens? _held;

  /// Whether the frame is drawn as it stands in place of the picture shown.
  final _DrawnAsItStands _standing = _DrawnAsItStands();

  /// Whether the frame is drawn as it stands, not shown from its picture.
  @visibleForTesting
  bool get drawnAsItStands => _standing.whole;

  /// Whether nothing more of the frame is on its way to its screen: the
  /// picture of the frame as it is stacked now taken, and no change of its
  /// live rows still going through its plugins ([_writeThrough]) — what a
  /// frame that waits for them ([_waits]) shows late. One that does not
  /// wait shows all of it at the paint — once its picture comes, where it
  /// stands bare till it does ([_standsBare]).
  @visibleForTesting
  bool get nothingOnItsWay =>
      (!_waits && !_standsBare && _standsOn == null) ||
      (_shown != null &&
          _showing == _pictures.keyOfStack(widget.nodes, widget.picture) &&
          !_writtenAsAnother &&
          !(_standing.whole && _movedSinceThrough) &&
          !_writesThrough.onItsWay &&
          (_owed == null || _owedThrew));

  /// 🗣️I-132-Q34 a (유저 2026-10-30): 「결과가 올 때까지 그 프레임의 직전
  /// 완성 그림에 머문다」 — whether the frame holds a step run apart, a
  /// plugin's or a camera lens blur's, that only a picture made waiting for
  /// it draws ([waitsForItsSteps]). Such a frame is never drawn as it
  /// stands: the picture shown stays until the next is there, and its live
  /// rows' changes go into it as every frame's do — a stroke shown late by
  /// its steps' time.
  bool _waits = false;

  /// The cel the pen is on, as the key of the picture shown read it.
  CelAsOf? _drawnOn;

  /// The key the store keeps the picture shown under: the frame's own
  /// where it holds what the frame stores, and this view's
  /// ([FramePictureKey.standingOn]) where it holds what only the live rows
  /// show ([_keptUnder]).
  FramePictureKey? _keptAs;

  /// Whether the picture shown was written into as another frame than the one
  /// it was taken for ([_showing]): the pen's ink on a frame stepped to, while
  /// the picture of that frame is on its way.
  /// It is no frame's then: no key of one answers with it ([_keptUnder]), and
  /// the frame it was taken for is asked for anew ([_look]).
  ///
  /// ⚠️Ink on the frame it was taken for is not this: that goes into it as the
  /// rows it was made of draw it ([_standsOn]).
  bool _writtenAsAnother = false;

  /// The frame the picture shown was taken for — the one [_letGo] asks
  /// whether this view leaves it for another picture of ([_frameShown]).
  ({CutId cut, int frame})? _keptFor;

  /// The frame this view is handed now.
  ({CutId cut, int frame}) get _frameShown =>
      (cut: widget.picture.cut.id, frame: widget.picture.frameIndex);

  /// The key this view asked to be made ([FramePictureView.laysWhatItMisses]).
  FramePictureKey? _making;

  /// Ticks when what this view draws changes with no build.
  final ValueNotifier<int> _repaint = ValueNotifier(0);

  FramePictures get _pictures => widget.run.pictures;

  EngineFramePictureStore<FramePictureKey> get _store => _pictures.store;

  /// The frame as it stands where no picture is shown, on the engine: a
  /// screen of this view's, no picture of the frame's — null while nothing
  /// stands on it.
  EngineStackScreen? _standingOn;

  /// The frame last composed on [_standingOn] ...
  StackedFrame? _composedOn;

  /// ... and whether its live rows moved since.
  bool _standingMoved = false;

  /// The compositions laid on [_standingOn], counted: the one that ends
  /// says by it whether it was the last — what the screen holds then
  /// ([_keepWhatStood]).
  int _stood = 0;

  /// The frame [_look] stands on, kept as its key's picture once the paint
  /// has laid it ([_keepWhatStood]) — the store not asked to lay it again.
  ({FramePictureKey key, StackedFrame frame})? _keeping;

  /// Whether the live rows moved since all of the frame last went through
  /// its plugins ([_throughWhole]).
  bool _movedSinceThrough = true;

  /// Whether this view is writing into the picture it shows: the paint that
  /// writes shows the write.
  bool _writing = false;

  @override
  void initState() {
    super.initState();
    widget.run.landings.addListener(_landed);
    _standLive(onScreen: widget.alreadyShown ? (_) => true : null);
    _look();
    _hearItsStore();
  }

  /// Paints again at the store's news of what keeps a frame from the
  /// screen ([EngineFramePictureStore.waits], [_waitsAtPaint]): its tools
  /// opened — or found unable to open, nothing waits for them then — and
  /// its line come behind kernels still to be compiled, or through them.
  ///
  /// And says a frame whose making was given up on, and asks for it again
  /// once it is let be ([FramePictures.givenUpMoved], [_givenUpMoved]).
  void _hearItsStore() {
    _pictures.givenUpMoved.addListener(_givenUpMoved);
    _pictures.layerImages.unreadable.takenBack.addListener(_aCelReads);
    _store.waits.addListener(_paintAgain);
    _store.wentWithItsTools.addListener(_itsPicturesWent);
    _askForItsTools();
  }

  /// Opened by the first that asks. Why they would not open is said to
  /// what asked the engine to open (`compileAppKernelsAhead`) and to every
  /// lay asked of the store (`EngineFramePictureStore._noEngine`); a view
  /// hears of it by [EngineFramePictureStore.waits], as it does of the
  /// rest.
  void _askForItsTools() => _store.tools.ignore();

  /// Hears [pictures] and their store no more ([_hearItsStore]).
  void _hearNoMore(FramePictures pictures) {
    pictures.givenUpMoved.removeListener(_givenUpMoved);
    pictures.layerImages.unreadable.takenBack.removeListener(_aCelReads);
    pictures.store.waits.removeListener(_paintAgain);
    pictures.store.wentWithItsTools.removeListener(_itsPicturesWent);
  }

  /// ⚠️Said here as well as at the paint ([_waitsAtPaint]): a frame given
  /// up on while it stands on the screen is drawn as it stood, and paints
  /// nothing again.
  void _givenUpMoved() {
    _askAgainIfLetBe();
    _place?.saysRefused(this, _refusal);
  }

  /// A cel noted as one that would not read reads: a frame of this view's
  /// made without it is stood anew, and asked for with it. A read can come
  /// mid-build.
  ///
  /// ↩️Nothing told the view of a cel on a row it does not stand on: the
  /// frame stood without it till another was stepped to (2026-12-27).
  void _aCelReads() => tellOutsideTheBuild(() {
    if (mounted &&
        _showing != null &&
        _pictures.keyOfStack(widget.nodes, widget.picture) != _showing) {
      setState(
        () => _standAnew(
          const {},
          _pictures.keyAsItStands(widget.nodes, widget.picture),
        ),
      );
    }
  });

  /// The frame this view stands on, where the graphics device refused it
  /// and it was given up on for that ([FramePictures.refusalAt]).
  RefusedFrame? get _refusal {
    final key = _showing;
    final why = key == null ? null : _pictures.refusalAt(key);
    return why == null ? null : (why: why, again: () => _pictures.letBe(key!));
  }

  /// The frame this view stands on, its picture neither there nor being
  /// made, stood anew and asked for again where it is to come again: its
  /// making was given up on for a cel that would not read, and the cel read.
  /// ↩️Nothing was handed to a view whose cel read: its frame stood without
  /// it till another was stepped to (12-19).
  ///
  /// 🚨BEING MADE IS THIS FRAME'S PICTURE BEING MADE. ↩️Any making in
  /// flight kept it from asking, the frame's just left among them: told in
  /// the moment after a step, it asked for nothing, and nothing told it
  /// again — the frame stood without the cel for good, the pill gone (🔬
  /// 2026-12-23, the moment moved along a step: 61 of 162 never came).
  void _askAgainIfLetBe() {
    final key = _showing;
    if (mounted &&
        key != null &&
        _shown == null &&
        _making != key &&
        _keeping?.key != key &&
        _pictures.toComeAt(key)) {
      _showing = null;
      setState(
        () => _standAnew(
          const {},
          _pictures.keyAsItStands(widget.nodes, widget.picture),
        ),
      );
    }
  }

  /// 🗣️gpu-canonical-store-Q11 (유저 2026-11-10): 「장치를 잃으면 앱은 꺼지지
  /// 않고 새 장치를 열어 사본으로 되살린다」 — the store's pictures went with
  /// the tools they were laid with
  /// ([EngineFramePictureStore.wentWithItsTools]): so do the one this view
  /// shows and the screen it stands a frame on, a screen of those tools,
  /// and its frame is asked for again — laid with the next, or made by
  /// this view as it was the first time ([_look]).
  ///
  /// ⚠️The next tools are asked for here as they were the first time: a
  /// frame that is drawn as it stands lays nothing, and no one else would.
  void _itsPicturesWent() {
    _letGo(_store);
    _standingOn?.free();
    _standingOn = null;
    _composedOn = null;
    _askForItsTools();
    if (mounted) {
      setState(_look);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _place = FrameWaitPlace.of(context);
  }

  void _paintAgain() {
    if (mounted) {
      _repaint.value += 1;
    }
  }

  /// The place this view's frame is shown in, where one marks its frames'
  /// waits ([FrameWaitPlace]).
  FramesWaiting? _place;

  /// 🗣️gpu-canonical-store-Q12 (유저 2026-11-10): 「캔버스 자리에 준비 중 표시를
  /// 둔다」 — tells this view's place whether the engine keeps its frame
  /// from the screen at this paint, ONE answer for every way it does: its
  /// tools still to be opened; [refused], the paint's own lay met kernels
  /// still to be compiled ([FrameKernelsToCome]); the frame's picture,
  /// nothing of the frame drawn meanwhile — a view of whole frames, or one
  /// that stands bare ([_standsBare]: a file just opened, a cut a command
  /// opened) — in a line that stands behind such kernels
  /// ([EngineFramePictureStore.waitsForKernels]).
  ///
  /// ⛔Not a frame drawn as it stands while its picture is on its way: it
  /// is on the screen. Nor one that waits for its plugins alone (🗣️관제
  /// 2026-11-10 23:05: the answer is of the engine's getting ready).
  ///
  /// And whether the graphics device refused the frame ([_refusal]).
  @override
  void _waitsAtPaint({required bool refused}) => _place
    ?..says(
      this,
      waits:
          _store.toolsAreToCome ||
          refused ||
          (_making != null &&
              (!_standsMeanwhile || _standsBare) &&
              _store.waitsForKernels),
    )
    ..saysRefused(this, _refusal);

  @override
  bool _hasAFrame(StackedFrame? asItStands) =>
      (_drawnPicture ?? asItStands) != null && _store.toolsOpen != null;

  /// Whether a frame whose picture is not there yet is drawn as it stands
  /// until it is ([FramePictureView.wholeFrames], [_waits]).
  bool get _standsMeanwhile => !widget.wholeFrames && !_waits;

  @override
  void didUpdateWidget(FramePictureView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.run.landings, widget.run.landings)) {
      oldWidget.run.landings.removeListener(_landed);
      widget.run.landings.addListener(_landed);
    }
    if (!identical(oldWidget.run.pictures, widget.run.pictures)) {
      _hearNoMore(oldWidget.run.pictures);
      _hearItsStore();
      // What keeps its frame from the screen is this store's to say now.
      _paintAgain();
      _letGo(oldWidget.run.pictures.store);
    }
    // 🚨A TREE HANDED AGAIN IS NOT A FRAME HANDED ANEW (F-244): every
    // build of the canvas asks its tree afresh — a block's drag in the
    // timeline builds it at every step with every row as it was — and the
    // frame stood again at each repainted the whole canvas. ↩️Told by the
    // list's identity, which no build kept.
    final asItStands = _pictures.keyAsItStands(widget.nodes, widget.picture);
    final handedAnew =
        _stoodBy != asItStands ||
        !identical(oldWidget.run.pictures, widget.run.pictures) ||
        !_sameLive(oldWidget.live, widget.live) ||
        oldWidget.wholeFrames != widget.wholeFrames;
    if (handedAnew) {
      _standAnew(oldWidget.drawnLive, asItStands);
    } else {
      _look();
    }
  }

  /// The frame stands as it was handed last — [asItStands] its key — and
  /// [drawnLive] as they were last drawn.
  void _standAnew(Set<BrushFrameKey> drawnLive, FramePictureKey asItStands) {
    final shown = _onScreen;
    _standsOn = _toStayOn();
    _standLive(
      onScreen: (cel) => shown.contains(cel) || drawnLive.contains(cel),
      asItStands: asItStands,
    );
    // 🚨THE FRAME FIRST, THEN WHAT ITS LIVE ROWS MOVED: rows handed with
    // another frame are that frame's. Measured against the picture of the
    // frame left, they were patched INTO it — and every screen showing that
    // frame drew the other one wherever the two differ (F-104 again: the
    // frame you left stayed where the frame you went to has nothing, once
    // you went back and forth).
    _lookWhereItStands();
    if (widget.live != null) {
      _liveRowsHandedAnew();
    }
  }

  @override
  void dispose() {
    widget.run.landings.removeListener(_landed);
    _hearNoMore(_pictures);
    _place
      ?..says(this, waits: false)
      ..saysRefused(this, null);
    _liveChanges?.removeListener(_liveMoved);
    _letGo(_store);
    _standingOn?.free();
    if (widget.standsAs == null) {
      _pictures.standDown(this);
    }
    _repaint.dispose();
    super.dispose();
  }

  /// The canvas this view is to what is held of its frame's chains
  /// ([FramePictureView.standsAs]), where it draws live.
  Object? get _canvas => widget.live == null ? null : widget.standsAs ?? this;

  /// A frame's picture landed — any frame's: the one this view is handed is
  /// looked at again, and the view built again where it draws another for
  /// it.
  ///
  /// 🚨NOT AT EVERY LANDING. ↩️It was: the walk makes the pictures of the
  /// frames ahead one after another, under a run and with nothing playing,
  /// and each was a frame drawn of the canvas as it stood (🔬Surface Pro 11,
  /// 12-20: ten seconds of film at 24 a second drew 627 frames, card
  /// conte-view-playback-costs-three-times-the-cpu-on-a-1500-cut-file).
  void _landed() {
    if (_look()) {
      setState(() {});
    }
  }

  static bool _sameLive(LiveRows? a, LiveRows? b) =>
      identical(a?.activeSurfacePainter, b?.activeSurfacePainter) &&
      identical(a?.floatOverlay, b?.floatOverlay) &&
      identical(a?.liftedRows, b?.liftedRows);

  /// The frame as it stands, for a view that draws one ([_live]) — built
  /// again for each tree it is handed, from the cels in hand; the rest are
  /// read and it is built again once they are. The ones [onScreen] picks
  /// are on screen already and read on this thread first
  /// ([FramePictureView.alreadyShown], [FramePictureView.drawnLive],
  /// [_onScreen]).
  ///
  /// 🚨[asItStands] IS THE KEY THE HANDING WAS TOLD BY ([didUpdateWidget]),
  /// not signed again: ↩️each value of a box that draws on the frame (a cel
  /// number's) signed the 68 rows twice (🔬Surface Pro 11, S5_BA cut 352,
  /// F-620, 2026-11-19).
  void _standLive({
    bool Function(BrushFrameKey cel)? onScreen,
    FramePictureKey? asItStands,
  }) {
    _stoodBy =
        asItStands ?? _pictures.keyAsItStands(widget.nodes, widget.picture);
    final nodes = _nodes;
    _waits = waitsForItsSteps(nodes);
    _liveChanges?.removeListener(_liveMoved);
    _liveChanges = null;
    _live = null;
    _movedSinceThrough = true;
    _onScreen = const {};
    final live = widget.live;
    if (live == null) {
      _ready.leave();
    }
    if (live == null && widget.wholeFrames) {
      _standing.whole = false;
      return;
    }
    if (onScreen != null) {
      _report(
        _pictures.readInStackNow(
          nodes,
          widget.picture,
          onScreen: onScreen,
        ),
        'reading what is on screen already',
        of: widget.picture,
      );
    }
    final frame = _pictures.frameAsItStands(
      nodes,
      widget.picture,
      live: live == null ? null : (rows: live, painters: _painters),
    );
    _live = frame;
    if (live != null) {
      _liveChanges = frame.changes..addListener(_liveMoved);
    }
    _onScreen = {
      for (final cel in stackedCelsOf(nodes))
        if (_pictures.inHand(cel, widget.picture)) cel,
    };
    if (frame.leavesCelsOut) {
      _readInThenStandAgain(frame);
    }
  }

  void _liveMoved() {
    _standingMoved = true;
    _movedSinceThrough = true;
    if (_standsOn != null && !_inkIsInHand) {
      _looksAfterTheFrame();
    }
  }

  /// The frame looked at again once the app's next is built: a stroke that
  /// lands lets go of its ink before the build that hands the cel holding it.
  void _looksAfterTheFrame() => _looksAfter.ask(() {
    if (mounted) {
      _landed();
    }
  });

  final AfterFrameOnce _looksAfter = AfterFrameOnce();

  /// The rows this view stands on: the frame's as handed — or those of the
  /// picture it shows, while the one of the frame as handed is on its way
  /// ([_toStayOn]).
  List<CompositeNode<CanvasStackRow>> get _nodes => _standsOn ?? widget.nodes;
  List<CompositeNode<CanvasStackRow>>? _standsOn;

  /// The rows the picture shown was taken for.
  List<CompositeNode<CanvasStackRow>>? _shownOf;

  /// Whether a stroke is in hand, not landed on its cel.
  bool get _inkIsInHand => _live?.tokens.overlay.isNotEmpty ?? false;

  /// The rows to stay on till the picture of the frame as handed comes: those
  /// of the one shown, where that is of the pen's cel — on this frame or on
  /// the one stepped from — and the other waits for its steps — or null.
  ///
  /// 🚨★★★INK WAITS FOR NO LENS (관제 2026-12-31, card a-stroke-drawn-before-a-
  /// lens-picture-comes-is-not-seen). The picture shown meanwhile is of the
  /// row without the lens just laid on it, or at the value before; and what
  /// a pen draws goes into it as that row draws it. ↩️It went in as the row
  /// handed draws it: through the whole of a lens that had never run, behind
  /// the one running for the picture itself (🔬검증/맥, a tamaboke on a
  /// MacBook Neo: a stroke of 2 s begun 0.5 s after it was laid was first
  /// seen at 2.54 s, whole). And the lens ran twice at once for one frame,
  /// the second time for a picture let go of a moment later (card
  /// one-lens-is-run-twice-for-one-frame).
  ///
  /// ⛔Nor does the picture that comes take the place of one with ink in hand
  /// it has not: the stroke would be gone from the screen till it had been
  /// through the lens. Once it lands its cel is another, and so is the
  /// picture of it.
  List<CompositeNode<CanvasStackRow>>? _toStayOn() {
    final of = _shownOf;
    if (of == null ||
        _shown == null ||
        widget.live == null ||
        !waitsForItsSteps(widget.nodes) ||
        _celDrawnOnOf(of) != _celDrawnOnOf(widget.nodes)) {
      return null;
    }
    FramePictureKey asShown(List<CompositeNode<CanvasStackRow>> nodes) =>
        _pictures.keyOfStack(nodes, widget.picture, asOf: _drawnOn);
    if (asShown(widget.nodes) == _showing || asShown(of) != _showing) {
      return null;
    }
    final handed = _pictures.keyOfStack(widget.nodes, widget.picture);
    return _pictures.gaveUpAt(handed) ||
            _store.holds(handed) && !_inkIsInHand
        ? null
        : of;
  }

  /// Reads the cels [frame] stood without, and stands again where the read
  /// brought one into hand and [frame] is still the one standing.
  ///
  /// 🚨STOOD AGAIN ONLY FOR WHAT THE READ BROUGHT INTO HAND. A cel no read
  /// brings in — a movie's not decoded yet, its decode the hydrator's (and
  /// a decoded one, banked nowhere, until it was in hand: 2026-10-30,
  /// `LayerFrameImageCache.storedSurfaceIsInHand`) — or one whose bytes
  /// would not thaw answered the read at once, and the frame
  /// stood again and read again in the same microtask, for ever: from
  /// 2026-10-25 (one picture per frame) the app hung the moment a movie
  /// stood on the canvas (🐞10-30, the hands-on verify's 23.976 `.mov` —
  /// 21 million stands in two minutes). What changes a cel after moves its
  /// revision, and the frame is handed anew ([didUpdateWidget]).
  void _readInThenStandAgain(StackedFrame frame) {
    final nodes = _nodes;
    final picture = widget.picture;
    final inHand = _onScreen;
    unawaited(
      _pictures.readInStack(nodes, picture).then((_) {
        if (!mounted || !identical(_live, frame)) {
          return;
        }
        // 🚨A CEL WHOSE READ AHEAD WOULD NOT READ IS READ HERE, as the
        // picture reads it ([FramePictures.readInStackNow]): the miss told,
        // and the cel in the frame once a read brings it. ↩️Left out of the
        // body till its row changed, and told nowhere (관제's reading of
        // card stroke-tiles-show-another-frames-picture, 12-16).
        _report(
          _pictures.readInStackNow(
            nodes,
            picture,
            onScreen: (cel) => _pictures.keptUnread(cel, picture),
          ),
          'reading a cel its read ahead missed',
          of: picture,
        );
        if (stackedCelsOf(nodes).any(
              (cel) => !inHand.contains(cel) && _pictures.inHand(cel, picture),
            )) {
          setState(_standLive);
        }
      }),
    );
  }

  /// Takes the frame asked for where it is there; leaves what stands where
  /// it is not yet. Whether the view draws another for it.
  bool _look() {
    final stood = _standsOn;
    _standsOn = _toStayOn();
    if (!identical(stood, _standsOn)) {
      _standLive(onScreen: _onScreen.contains);
    }
    return _lookWhereItStands();
  }

  /// [_look], where the rows stood on are settled ([_nodes]).
  bool _lookWhereItStands() {
    final key = _pictures.keyOfStack(widget.nodes, widget.picture);
    _looked = (
      key: key,
      cut: widget.picture.cut.id.value,
      frame: widget.picture.frameIndex,
    );
    if (_standsOn case final of?) {
      _ready.leave();
      if (widget.laysWhatItMisses && !_store.holds(key)) {
        _make(key);
      }
      // A stroke that landed on the picture shown moves it, as it does any.
      final shown = _pictures.keyOfStack(of, widget.picture);
      if (shown == _showing || _moves(shown)) {
        return false;
      }
      _standsOn = null;
      _standLive(onScreen: _onScreen.contains);
    }
    if (key == _showing && _shown != null && !_writtenAsAnother) {
      // Shown for the frame handed now, which may be another of its key's.
      _shown!.tellAs(pluginStepsOf(widget.nodes));
      _shownOf = widget.nodes;
      return false;
    }
    // ⛔Not peeked under this view's own key ([_keptUnder]) where a landing
    // moved the picture there: it is the one shown already, and the view
    // goes on as the move's own until it is given back. Peeked there too,
    // no screen told the two apart (F-473's mutants, 2026-10-26).
    final there = _store.peek(key);
    if (there != null) {
      _take(key, there, of: widget.nodes);
      return true;
    }
    if (key == _showing && !_writtenAsAnother) {
      return _standOnItsPageIfRefused();
    }
    // 🚨A PAGE A PEN DRAWS ON IS A PICTURE TOO ([FramePictures.makeShown]):
    // drawn as it stood, each step of its first stroke composed the whole
    // view (🔬Surface Pro 11, step → ink p50 117–123 ms, 2026-10-28).
    if (_pictures.gaveUpAt(key) ||
        (_pictures.drawsOnlyItsPage(key) && widget.live == null)) {
      _standAsStored(key);
      return true;
    }
    if (_moves(key)) {
      return true;
    }
    // The frame is left, though its picture stays till the next one's comes.
    _ready.leave();
    if (widget.laysWhatItMisses) {
      _makeOrKeep(key);
    }
    if (_standsMeanwhile) {
      // Drawn as it stands until its picture is there.
      _letGo(_store, forAnother: true);
      _showing = key;
    }
    return _standsMeanwhile;
  }

  /// The picture shown was written into — by another view's stroke, or by
  /// a store that was not asked at a paint: shown again. A write made in a
  /// frame's own phases is another view's paint's, and this one's paint
  /// comes after that frame.
  ///
  /// A step that did not go in, the engine says once it is through
  /// ([EngineFramePicture.failed]): the frame is drawn as it stands from
  /// here on, never as the picture without it (F-509), as [_writeIn] does
  /// with a step refused where it is asked.
  void _written() {
    if (_shown?.failed case final failed? when !_standing.whole) {
      _standing.whole = true;
      _report(
        failed,
        'writing a step into the picture shown',
        of: widget.picture,
      );
    }
    if (_writing) {
      return;
    }
    _ranApart?.wentIn();
    tellOutsideTheBuild(_paintAgain);
  }

  /// Shows [there], the picture of [key] and the rows it is [of] — the one
  /// shown already where a stroke's landing moved it here, what it holds of
  /// the live rows kept.
  void _take(
    FramePictureKey key,
    EngineFramePicture there, {
    required List<CompositeNode<CanvasStackRow>> of,
  }) {
    _writtenAsAnother = false;
    there.tellAs(pluginStepsOf(of));
    if (identical(there, _shown)) {
      _shownOf = of;
      // ⛔Not let go and taken again: what the picture holds of the live
      // rows it holds under this one, and the next stroke patches in from
      // there — let go, a stroke whose first step came before the last
      // one's landing would be drawn as it stands whole, a step at a time.
      _showing = key;
      _drawnOn = _celNow();
      return;
    }
    _letGo(_store, forAnother: true);
    _store.retainPin(key);
    _keptAs = key;
    _keptFor = _frameShown;
    _shownOf = of;
    _shown = there.hold();
    there.addListener(_written);
    _showing = key;
    _drawnOn = _celNow();
    _standing.whole = false;
    _movedSinceThrough = true;
    _tell();
    _readiesItsSteps();
  }

  /// The cel the pen is on as the key of the picture shown reads it.
  CelAsOf? _celNow() {
    final cel = _celDrawnOn();
    return cel == null ? null : _pictures.celNow(cel);
  }

  /// A frame with nothing of it to wait for — its page alone where nothing
  /// is drawn live, or one whose making threw — drawn as it stands: its
  /// page alone too where the graphics device refused it ([_refusal]).
  ///
  /// 🚨A CANVAS SHOWS NO OTHER FRAME'S PICTURE FOR ONE THAT WAS REFUSED
  /// (card a-tall-wave-warp-is-refused-by-the-engine-and-blanks-the-canvas,
  /// 검증/메인PC 2026-12-25; 유저 2026-09-17: 「보이는 중이랑 결과랑 절대로
  /// 다르면 안 되」). ↩️Drawn as its cels stand, it was refused at each paint
  /// as its picture had been, and a screen stays on what it showed: the cut
  /// before it stood there, under a warning that was of another.
  void _standAsStored(FramePictureKey key) {
    _letGo(_store, forAnother: true);
    _showing = key;
    final now = _pictures.drawingNow(
      _refusal == null ? widget.nodes : const [],
      widget.picture,
    );
    _asItStands = now.frame;
    _report(
      now.thrown,
      'drawing a frame as its cels stand',
      of: widget.picture,
    );
  }

  /// The frame this view stands on already, drawn as it stood till its
  /// picture came, on its page alone once the graphics device refused that
  /// picture ([_standAsStored]). Whether the view draws another for it.
  bool _standOnItsPageIfRefused() {
    if (_refusal == null || _asItStands != null) {
      return false;
    }
    _standAsStored(_showing!);
    return true;
  }

  /// [_make]s [key]'s frame — or, where the frame drawn as it stands is the
  /// picture the store would lay of it ([_standsAsItsPicture]), keeps what
  /// the paint lays ([_keepWhatStood]): made once the frame is painted
  /// where no paint laid it.
  ///
  /// 🔬F-620 (S5_BA cut 352, 2026-11-19): ↩️a value dragged on the canvas
  /// — a cel number's box, a lane's colour wheel — was composed twice a
  /// value, the frame as it stands and again as its key's picture.
  void _makeOrKeep(FramePictureKey key) {
    final live = _live;
    if (live == null || !_standsAsItsPicture) {
      _keeping = null;
      _make(key);
      return;
    }
    // The making of the key before, if any, is no one's now.
    _making = null;
    _keeping = (key: key, frame: live);
    SchedulerBinding.instance.addPostFrameCallback(
      (_) => _madeUnlessLaid(key, live),
    );
  }

  /// Whether the frame drawn as it stands is the picture the store would
  /// lay of it ([FramePictures.makeShown]) — what its live rows show past
  /// the cels aside, which a composition says as it is laid
  /// ([_screenStoodOn]): every cel it draws in hand
  /// ([FramePictures.frameAsItStands] leaves one out till it is read), its
  /// nodes held where a canvas's picture holds them, and nothing it waits
  /// for ([_standsMeanwhile]).
  ///
  /// 🚨IN HAND AS THE FRAME STOOD ([StackedFrame.leavesCelsOut]), not as
  /// the cels are now. ↩️Asked of the cels now, a frame stood without one
  /// that its read took from a look in the same turn — the band's walk
  /// holding it — was kept under the key that signs it: on cut 23 a drawing
  /// linked to a name another held showed without its rider's paint till a
  /// stroke laid its block (보드/인프라 12-18, card a-stroke-wipes-the-paint-
  /// of-a-tile-it-ends-in).
  ///
  /// 🗣️관제 11-19 22:4x (유저: 「셀번호fx는 사실상 fx의 문제 … 다른 fx 포함해서
  /// 법 통일」): this is every value's law, not a cel number's — any lane's,
  /// any box's — and these are made by the store as ever, each for why it
  /// is not the frame as it stands:
  /// ⛔a frame that waits for its plugins ([_waits]) stands no frame at all
  ///   while its picture comes (🗣️F-215, 「직전 완성 그림에 머문다」): the
  ///   store's is its one composition a value — nothing twice to spare;
  /// ⛔a frame whose live rows show what no cel stores — a step on its way,
  ///   a float, a lifted row ([_showsUnstored]) — stands a picture its
  ///   key's is not.
  /// ★Ghosts in place are no exception: the store lays them over the film
  /// only to spare the tiles they do not reach (`FramePictures._drawAndLay`
  /// `over`) — the same nodes, the same picture.
  bool get _standsAsItsPicture =>
      widget.live != null &&
      _standsMeanwhile &&
      _live?.leavesCelsOut == false &&
      !_penShowsNoneOfItsCel;

  /// Whether the row a pen is on is drawn with nothing on it where its cel
  /// holds a picture: what it is shown as while that would not read
  /// (`BrushFrameEditingCoordinator.shownSurfaceOf`), till who hands it has
  /// heard that it does.
  ///
  /// ↩️Kept as its key's picture meanwhile, the frame was without that cel
  /// wherever it was shown from then on (🔬2026-12-23).
  bool get _penShowsNoneOfItsCel {
    final cel = _celDrawnOn();
    return cel != null &&
        widget.live!.activeSurfacePainter!.surface.holdsNothing &&
        _pictures.celNow(cel).drawn;
  }

  /// Whether the row a pen is on shows a drawing its cel is left out of the
  /// frame's picture for as one that would not read
  /// ([LayerFrameImageCache.unreadable]): its bytes have read, the cel's note
  /// not taken back yet — read for another cel that waits in the same bytes,
  /// a paste's other copy (`BrushFrameStore._readWhereItWaited`).
  ///
  /// 🚨THE NOTE ASKED, not whether the picture is made of the cel
  /// ([FramePictures.celNow]): that is no of a cel with nothing to show too,
  /// and the picture without it is the frame. ↩️Asked so on 2026-12-28, a
  /// cel wiped to blank tiles, or undone to nothing with the pen's row a
  /// build behind it, was taken for one left out, and its next stroke was
  /// drawn with the whole frame composed at every step.
  bool get _penShowsACelLeftOut {
    final cel = _celDrawnOn();
    return cel != null &&
        !widget.live!.activeSurfacePainter!.surface.holdsNothing &&
        _pictures.layerImages.unreadable.has(cel);
  }

  /// [key]'s frame made, where the paint laid nothing of [live] to keep —
  /// a view standing bare ([_standsBare]), or one not painted.
  void _madeUnlessLaid(FramePictureKey key, StackedFrame live) {
    final keeping = _keeping;
    if (!mounted ||
        keeping == null ||
        !identical(keeping.frame, live) ||
        identical(_composedOn, live)) {
      return;
    }
    _keeping = null;
    _make(key);
  }

  /// [frame], laid on [screen] by the composition counted [laidBy], kept as
  /// the picture of the key [_look] stands on it for ([_keeping]) — or made
  /// by the store, where that was not the last laid there, or laid what no
  /// cel stores or threw (null), or the store has the key laid or on its
  /// way.
  void _keepWhatStood(
    EngineStackScreen screen,
    StackedFrame frame, {
    required int? laidBy,
  }) {
    final keeping = _keeping;
    if (!mounted || keeping == null || !identical(keeping.frame, frame)) {
      return;
    }
    _keeping = null;
    final kept = identical(_standingOn, screen) && laidBy == _stood
        ? _store.keepLaid(keeping.key, screen)
        : null;
    if (kept == null) {
      _make(keeping.key);
      return;
    }
    // The store's now: freed once it lets it go and no one shows it.
    _standingOn = null;
    _composedOn = null;
    setState(_look);
  }

  /// Makes [key]'s frame now, as this view stacks it.
  void _make(FramePictureKey key) {
    if (_making == key) {
      return;
    }
    _making = key;
    final nodes = widget.nodes;
    final picture = widget.picture;
    unawaited(
      _pictures
          .makeShown(
            nodes,
            picture,
            shouldAbort: () => !mounted || _making != key,
            canvas: _canvas,
          )
          .then<void>(
            (_) {},
            onError: (Object error, StackTrace stack) {
              // 🚨NOTED, as the warmer notes a making of its own that threw
              // (`PlaybackPrerenderScheduler`): it is not asked for again at
              // this content, and the frame is drawn as its cels stand
              // ([_look]). ↩️Unnoted, a screen that draws nothing of its
              // frame till its picture is there asked for it again the
              // moment it had thrown, for as long as it threw, and came back
              // to no frame of the app's (🔬2026-11-11: its pin never
              // ended; 🗣️관제: 「끝나지 않는 재시도로 가지 않는지」).
              _pictures.noteFailureAt(
                key,
                cels: stackedCelsOf(nodes),
                error: error,
              );
              _report(
                (error, stack),
                'making the frame a screen shows',
                of: picture,
              );
            },
          )
          .whenComplete(() {
            if (!mounted) {
              return;
            }
            if (_making != key) {
              _passedOver(key, nodes, picture);
              return;
            }
            _making = null;
            setState(_look);
          }),
    );
  }

  /// The picture of [key], of [nodes], made though the frame has been handed
  /// anew since: shown where the one shown is older and nothing but the next
  /// is to come — a value dragged is seen at the lens's own pace, each run
  /// for the picture it makes.
  ///
  /// 🗣️I-132-Q34 a as 관제 read it (12-19): 「결과가 올 때까지 그 프레임의 직전
  /// 완성 그림에 머문다」, and the result finished meanwhile is that picture.
  /// ⛔Not one of cels as they no longer are: a stroke landed since is in the
  /// one shown, and not in it.
  void _passedOver(
    FramePictureKey key,
    List<CompositeNode<CanvasStackRow>> nodes,
    DemandedPicture picture,
  ) {
    final there = _store.peek(key);
    if (there == null ||
        _standsOn == null ||
        _inkIsInHand ||
        picture.cut.id != widget.picture.cut.id ||
        picture.frameIndex != widget.picture.frameIndex ||
        _pictures.keyOfStack(nodes, widget.picture) != key) {
      return;
    }
    setState(() {
      _standsOn = nodes;
      _standLive(onScreen: _onScreen.contains);
      _take(key, there, of: nodes);
    });
  }

  /// The cel of the row the pen is on, where a canvas that stands has one.
  BrushFrameKey? _celDrawnOn() => _celDrawnOnOf(_nodes);

  BrushFrameKey? _celDrawnOnOf(List<CompositeNode<CanvasStackRow>> nodes) {
    if (widget.live?.activeSurfacePainter == null) {
      return null;
    }
    for (final node in preorderNodes(nodes)) {
      if (node case CompositeLeaf(
        payload: CanvasActiveLayerRow(frameKey: final cel?),
      )) {
        return cel;
      }
    }
    return null;
  }

  /// 🚨A STROKE THAT LANDS MOVES THE PICTURE IT WAS PATCHED INTO: [key] is
  /// the frame shown but for the cel the pen is on, and every change of
  /// the live rows is in its picture — the stroke's own steps — or goes in
  /// at the next patch, so its texels are [key]'s. ⛔Any other change of the
  /// frame — another row, the pen's own row's opacity, another frame — is a
  /// new picture.
  ///
  /// 🗣️F-525 (유저 2026-11-01): 「솔로할때만 안보임」 — ⛔SO IS A CHANGE THAT
  /// CANNOT GO IN ([_canCatchUp]). What lands on the cel but a stroke — a
  /// paste, a redo — has no step in the picture, all of it to go in at that
  /// patch; moved first and refused it, the picture stayed under the frame's
  /// key without it, and every screen that came back took it. A stack in
  /// solo draws no other row past the page, so a paste from one reached past
  /// its picture and not past the whole frame's.
  bool _moves(FramePictureKey key) {
    final from = _showing;
    final drawnOn = _drawnOn;
    final shown = _shown;
    if (shown == null || from == null || drawnOn == null || _writtenAsAnother) {
      return false;
    }
    if (_pictures.keyOfStack(_nodes, widget.picture, asOf: drawnOn) != from) {
      return false;
    }
    if (!_canCatchUp) {
      return false;
    }
    // What is still out of it goes in under the key it moves to
    // ([_catchUp]) — where the build hands the live rows anew, and at the
    // paint after it. ↩️It was caught up here first, as the move's own,
    // until the change went in under the key a picture moves to: the same
    // texels.
    _repaint.value += 1;
    // The live rows as they are, not as [_held] last saw them: the stroke's
    // lift lets go of its overlay in the call that commits it, and what the
    // picture held of it is stored now — the frame's. (Kept under [_held],
    // the picture went this view's own until the lift's own patch gave it
    // back: no screen told the two apart, F-473's mutants 2026-10-26.)
    final to = _keptUnder(key, _live?.tokens);
    if (_standing.whole || !_store.holds(_keptAs!)) {
      return false;
    }
    // 🚨NOT ONE ANOTHER SCREEN SHOWS: what is written under the key a picture
    // is at goes into that very one, and what is written on its way to
    // another key leaves it to that screen ([EngineFramePictureStore.patch])
    // — so it goes there as it is written, a copy. A stroke that lands moves
    // its own: its first step made it. 🔬↩️Moved first, a stroke redone in one
    // cell of the conte's paper stood in every other that showed the same
    // empty page, and on the canvas (검증/서피스 2026-12-31, card a-stroke-on-
    // a-sheet-runs-on-into-the-next-box). ⛔Not asked besides whether anything
    // is out of it: a picture that lands is told before the build that hands
    // the cel anew ([_landed]), and nothing seems to be then.
    if (!shown.isShownByAnother) {
      _store.move(from: _keptAs!, to: to);
      _keepAs(to);
    }
    _showing = key;
    _shownOf = _nodes;
    _drawnOn = _celNow();
    return true;
  }

  /// Whether what the live rows moved since the picture shown last held them
  /// can go into it: what [_catchUp] would draw the frame as it stands for.
  bool get _canCatchUp {
    final live = _live;
    final held = _held;
    return live != null && held != null && live.movedSince(held).located;
  }

  /// The live rows were handed anew — a lift taken up or put down, the
  /// pen's row's painter once its stroke landed: a change of the live rows
  /// like any other ([_catchUp]).
  ///
  /// ⛔Not left unasked: a box's lift would come with the picture standing,
  /// the float drawn nowhere until the box landed.
  ///
  /// 🚨A pen's row come to a picture that holds nothing of the live rows is
  /// told as its taking told them ([_tell]), with the cel the pen is on —
  /// untold, a blank page's first stroke was drawn as it stands, whole.
  ///
  /// 🚨ANOTHER CEL UNDER THE PEN IS NO CHANGE OF THE PICTURE (I-22): where
  /// the key stays, the picture holds that cel's stored pixels as it holds
  /// every row's, and it is told the same way. ↩️Measured from what the
  /// picture held of the cel left — another cel's tiles, every one of them
  /// 「moved」 — the frame was drawn as it stands until its key moved: on S5
  /// cut 352 5–9 ms a paint in debug, at each click on a row, and the first
  /// stroke on the row clicked composed the whole frame a step at a time.
  /// ⛔Asked of a picture only what no key answers, what it holds past the
  /// cels ([_showsUnstored]): what they store, its key holds it to. Asking
  /// what moved besides caught nothing (the mutants of 2026-11-01).
  void _liveRowsHandedAnew() {
    if (_shown != null) {
      final penMoved = _celDrawnOn() != _drawnOn?.cel;
      if (_held == null || (penMoved && !_showsUnstored(_held))) {
        _drawnOn = _celNow();
        _tell();
      }
      _catchUp();
    }
  }

  /// Tells what of the live rows the picture just taken holds: all of them
  /// where nothing is in hand — what is stored is what they show — and
  /// else what cannot be told, so the frame is drawn as it stands.
  ///
  /// 🚨NOR WHERE THE PICTURE WAS MADE WITHOUT THE CEL THE PEN'S ROW SHOWS
  /// ([_penShowsACelLeftOut]). ↩️Told to hold it, the picture without the
  /// cel was moved to the key that names it once the cel's note was taken
  /// back ([_moves]: nothing had moved since) — blank paper under the
  /// frame's own key, till another frame was stepped to (검증/서피스
  /// 2026-12-28, 5 of 5: pasted, undone and pasted again, its file away a
  /// moment).
  void _tell() {
    final live = _live;
    if (widget.live == null || live == null) {
      return;
    }
    final now = live.tokens;
    if (_showsUnstored(now) || _penShowsACelLeftOut) {
      _standing.whole = true;
      return;
    }
    _held = now;
  }

  /// Whether the live rows, as [tokens] tell them, show what no cel stores
  /// — the overlay's tiles, what floats over the live row, a row a lift
  /// holds.
  static bool _showsUnstored(LiveSurfaceTokens? tokens) =>
      tokens != null &&
      (tokens.overlay.isNotEmpty ||
          tokens.previews.isNotEmpty ||
          tokens.lifted.isNotEmpty);

  /// The key the picture of [key] is kept under once it holds the live
  /// rows as [tokens] tell them: [key] where they show nothing no cel
  /// stores and it is [key]'s frame ([_writtenAsAnother]), else this view's
  /// own ([FramePictureKey.standingOn]) — a picture under the frame's key is
  /// the frame, for every screen that asks for it.
  FramePictureKey _keptUnder(
    FramePictureKey key,
    LiveSurfaceTokens? tokens,
  ) => _showsUnstored(tokens) || _writtenAsAnother
      ? key.standingOn(this)
      : key;

  /// The picture shown is kept under [key] from here on — held there for
  /// this view: the one [key] answers with, another where the one shown
  /// stayed for another screen ([EngineFramePictureStore.patch]).
  void _keepAs(FramePictureKey key) {
    final kept = _keptAs!;
    if (key == kept) {
      return;
    }
    _store.retainPin(key);
    _store.releasePin(kept);
    _keptAs = key;
    final shown = _shown!;
    final there = _store.peek(key)!;
    if (!identical(there, shown)) {
      shown
        ..removeListener(_written)
        ..release();
      _shown = there.hold();
      there.addListener(_written);
    }
  }

  /// What the live rows moved since the picture shown last held them goes
  /// into it, patched in where it lands — or the frame is drawn as it stands
  /// from here on.
  ///
  /// 🚨ASKED AT EACH PAINT ([_RenderFrameScreen.paint]) and where a build
  /// hands the live rows anew — and between two frames of the app's, of a
  /// canvas seen beneath the window, for steps of the stroke in hand alone
  /// ([_onlyStepped]) — not at each change of theirs, where a change and
  /// what goes with it come apart: a stroke that lands
  /// lets go of its overlay in the call that commits it, and the painter of
  /// the cel as committed comes with the next build. Measured at the
  /// change, the overlay letting go was patched in with the stroke gone —
  /// into the frame's one picture, which every screen showing that frame
  /// draws — and the build patched it back. ↩️The display buffer measured at
  /// its paint too (`_planMiss`).
  ///
  /// ↩️⛔NOT ONE STEP ON ITS WAY AT A TIME, HELD FOR ITS LANDING (F-512, 유저
  /// 2026-10-30 「선이 커서 뒤로 처진다」): a patch into a `flutter_gpu` picture
  /// took the store longer than a vsync, so each paint's request queued, and
  /// the line fell further behind the pen the longer it was (🔬Main PC, 144
  /// Hz, input to raster done p50 / p90, fitted 757 / 1346 ms → 49 / 60 ms).
  /// Composed here, in the paint that shows it, there is no line to grow.
  /// ⛔Nor ahead of the paint, or once the frame is out (F-533, undone
  /// 2026-11-03: the main PC gained 28 → 22 ms; on the Surface Pro 11 frames
  /// past 16.7 ms went 89 → 144 at 100%, the step's work landing in the next
  /// frame's way). 🚨The main PC does not speak for the Surface here.
  ///
  /// 🚨★★★ONE STEP A FRAME SHOWN, NOT ONE A PAINT, INTO A PICTURE OF THIS
  /// VIEW'S OWN ([_stepOfItsFrame]) — the law a stroke's dabs go on by
  /// (`_BrushEditOverlay.stepPendingOverlayDabs`, 2026-11-23), for every
  /// change of the live rows. 🗣️유저 2026-11-20 (card a-transform-drag-over-
  /// folder-rows-draws-a-frame-in-a-third-of-a-second): 「첫프레임이멈추는걸
  /// 고치려면 이게아니라 근본적으로 안무겁게 작동하게 하는게 맞지않을까?」.
  /// A frame goes up once the GPU has finished it ([ScreenTexture.present],
  /// 2026-11-12), one at a time, and a paint that finds one on its way
  /// draws none — ↩️and wrote its step all the same, till 2026-11-30: a
  /// float dragged moves at each sample, each paint laid the canvas where
  /// it moved, and the lays stood in a line on the GPU the frame in flight
  /// and every one after it waited behind (🔬Surface Pro 11, 검증/서피스
  /// 2026-11-30, a box over 29 rows of S5_BA cut 352: one frame of the drag
  /// 6.2 s behind 87 lays, each a pass of 54 ms on its GPU).
  @override
  void _catchUp() {
    _stepOfItsFrame = null;
    final live = _live;
    _caughtUpButForItsSteps = live?.liveButForItsSteps;
    final key = _showing;
    if (live == null || _shown == null || key == null) {
      return;
    }
    if (!_standing.whole) {
      _patchIn(key, live);
    }
    if (_standing.whole && _waits) {
      _throughWhole(live);
    }
    if (!_owedThrew) {
      // What a write could not begin or go in with between two of these.
      unawaited(_writesThrough.ask());
    }
  }

  /// [_catchUp] where the frame is not drawn as it stands: what moved goes
  /// into the picture shown, or the frame is drawn as it stands from here.
  void _patchIn(FramePictureKey key, StackedFrame live) {
    final held = _held;
    if (held == null) {
      // Nothing drawn live: where rows are handed, [_tell] holds what the
      // picture holds of them, or draws the frame as it stands.
      // ↩️A live row handed and none held drew the frame as it stands,
      // until the live rows' tokens were never null — then no view reached
      // it (thrown there, the 295 files near it ran green, 2026-11-12).
      return;
    }
    final moved = live.movedSince(held);
    final dirty = moved.dirty;
    if (!moved.located) {
      _standing.whole = true;
      return;
    }
    if (dirty == null || dirty.isEmpty) {
      _held = moved.now;
      return;
    }
    if (_showsUnstored(moved.now)) {
      _stepOfItsFrame = (key: key, live: live, now: moved.now, dirty: dirty);
      return;
    }
    _held = moved.now;
    _writeIn(key, live, dirty);
  }

  /// The step this paint found that leaves the picture this view's own
  /// ([_keptUnder]) — holding what the live rows show that no cel stores,
  /// a float in hand, a stroke in flight: it goes in where the paint draws
  /// a frame ([_show]). Where it draws none — one is on the GPU still —
  /// the picture holds what it held ([_held]), and the paint that draws
  /// the next finds the step again, with all that moved meanwhile, as one.
  ///
  /// ⛔Not a step that leaves the picture under a key of the frame: every
  /// screen of that frame shows it, a walk counts it made and a shot reads
  /// it, as it is — and the key it is kept under moved already where the
  /// frame's did ([_look]). It goes in at the paint that finds it.
  ({
    FramePictureKey key,
    StackedFrame live,
    LiveSurfaceTokens now,
    Rect dirty,
  })?
  _stepOfItsFrame;

  @override
  bool get _showsAStep => _stepOfItsFrame != null;

  /// What the live rows showed when they were last caught up with, but for
  /// the steps of the stroke in hand ([StackedFrame.liveButForItsSteps]).
  Object? _caughtUpButForItsSteps;

  /// Whether nothing but steps of the stroke in hand came since the live
  /// rows were last caught up with ([_catchUp]): what may be drawn between
  /// two frames of the app's — beneath the window
  /// ([_RenderFrameScreen._drawnBeneath]), and what a write through a frame's
  /// plugins may begin with or go in with ([_writeThrough]).
  ///
  /// 🚨★★★ALL ELSE IS A PAINT'S TO DRAW. A stroke that lands lets go of its
  /// overlay in the call that commits it, and the cel as committed comes
  /// with the next build ([_catchUp]'s law): drawn between the two, the
  /// frame had neither. 🗣️유저 2026-12-23 (card a-line-goes-for-one-picture-
  /// as-the-pen-lifts-beneath-the-window): 「펜업시 간헐적으로 1프레임 선이
  /// 사라졌다가 다시 생겨」 — 🔬every lift showed one picture without its
  /// line, 1366 pixels of ink → 0 → 1372.
  ///
  /// 🗣️유저 2026-12-30 (card a-stroke-under-a-lens-blur-misses-a-rectangle):
  /// 「중간에 비어있는 사각형같은게 있어서 그 공간에 있어야할 획부분이 안보이게
  /// 되」 · 「펜 떼도 남아있고 다른 프레임 갔다오면 채워져」. ↩️A write that
  /// waited began the moment the one before it ended, between those two: the
  /// cel handed then showed the very tiles the overlay had — nothing moved,
  /// so nothing was laid there again.
  ///
  /// ⛔Asked since they were caught up with, not of the change at hand: the
  /// step of a next stroke, come before the build that hands the last one's
  /// cel, is a step too, and would show the page without the last.
  @override
  bool get _onlyStepped =>
      _live?.liveButForItsSteps == _caughtUpButForItsSteps;

  @override
  bool get _holdsAStroke =>
      widget.live?.activeSurfacePainter?.overlayModel?.strokeInHand ?? false;

  /// Writes the step this paint found for its frame, which it draws
  /// ([_stepOfItsFrame]) — found anew by each paint ([_catchUp]), so
  /// written by the one that found it or by none.
  void _writeTheStepOfItsFrame() {
    final step = _stepOfItsFrame;
    if (step == null) {
      return;
    }
    _held = step.now;
    _writeIn(step.key, step.live, step.dirty);
  }

  /// Writes the live rows' change at [dirty] into the picture of [key]
  /// shown — or draws the frame as it stands from here on, where it cannot
  /// be: a step that did not go in shows as the frame stands, never as the
  /// picture without it (F-509). Its time is the steps' ([UiWork.steps]).
  void _writeIn(FramePictureKey key, StackedFrame live, Rect dirty) =>
      UiWorkClock.timed(UiWork.steps, () => _writeInNow(key, live, dirty));

  void _writeInNow(FramePictureKey key, StackedFrame live, Rect dirty) {
    if (_waits) {
      _writeThrough(dirty);
      return;
    }
    final to = _keptUnder(key, _held);
    _writing = true;
    try {
      if (!_store.patch(
        from: _keptAs!,
        to: to,
        rect: dirty,
        frame: live,
        holds: _pictures.heldNodes,
      )) {
        _standing.whole = true;
        return;
      }
    } on FrameKernelsToCome {
      // Drawn as it stands, which waits for them in this paint's show.
      _standing.whole = true;
      return;
    } on Object catch (error, stack) {
      // A picture that would not read, as the engine's own refusal: the
      // frame is drawn as it stands, and that is where it is told.
      if (error is! StateError && error is! CelUnreadableNow) {
        rethrow;
      }
      _standing.whole = true;
      _report(
        (error, stack),
        'writing a step into the picture shown',
        of: widget.picture,
      );
      return;
    } finally {
      _writing = false;
    }
    _pictures.giveWayToSteps();
    _keepAs(to);
  }

  /// Lets go of what is shown, and of [store]'s hold on its picture.
  ///
  /// A picture kept as this view's own goes with it: what it holds past
  /// the frame's stored pixels is no picture of the frame's
  /// ([FramePictureKey.standingOn]).
  ///
  /// 🚨LEFT [forAnother] PICTURE OF THE FRAME IT WAS TAKEN FOR, it goes,
  /// but where another screen holds it: one picture a frame (D7-2-Q3=a) —
  /// the frame changed under the screen by what no picture is moved by, a
  /// value dragged, an edit of a chain, and what it was is no picture of
  /// it now. A frame left for another frame stays as it was: the window it
  /// lies in is the line's to keep (card an-effect-drag-fills-the-frame-
  /// pictures-line). 🔬↩️Left in the store till the line ran out, a blur
  /// value dragged 180 steps over S5_BA cut 352 held a picture of every
  /// value passed over — 444 → 4,088 MB of the 6,244 the line had, and
  /// none let go 4 s after the release (2026-12-17, test VM). ⛔Not asked
  /// of the line's window first, as a panel's and a shot's pictures are
  /// (`PlaybackCacheBudget.letGoUnwanted`): a value in flight moves the tree
  /// every frame is read under, and the window was stacked and signed anew
  /// at each step — 150 ms a step there, the drag's frames 20–30 → 54–230
  /// ms (2026-12-17).
  void _letGo(
    EngineFramePictureStore<FramePictureKey> store, {
    bool forAnother = false,
  }) {
    _ready.leave();
    if (_shown case final picture?) {
      picture.removeListener(_written);
      final kept = _keptAs!;
      store.releasePin(kept);
      if (kept.standingFor != null) {
        store.letGo(kept);
      } else if (forAnother && _keptFor == _frameShown) {
        store.letGoUnpinned(kept);
      }
      picture.release();
    }
    _shown = null;
    _asItStands = null;
    _showing = null;
    _keptAs = null;
    _keptFor = null;
    _shownOf = null;
    _held = null;
    _owed = null;
  }

  /// What [_RenderFrameScreen] asks of this view in its paint — of a guest
  /// on another's screen, that screen's box ([ShownGuest]).
  ///
  /// The screen of the frame as it is drawn now — what [frame] stands for
  /// where no picture is shown.
  @override
  EngineStackScreen _screenToShow(StackedFrame? frame) {
    _cutOnScreen = _showing?.cutId ?? _cutOnScreen;
    _pictures.putOnScreen();
    // Before the picture is read: a step that cannot go in draws the frame
    // as it stands from here ([_writeIn]).
    _writeTheStepOfItsFrame();
    final shown = _drawnPicture;
    if (shown != null) {
      _standingOn?.free();
      _standingOn = null;
      _composedOn = null;
      return shown.screen;
    }
    return _screenStoodOn(frame!);
  }

  /// Where the live rows moved that the picture shown does not hold yet, of
  /// a frame that waits for its plugins ([_writeThrough]) — but for what a
  /// write on its way took, which is owed again where it does not go in.
  Rect? _owed;

  /// Whether the last write threw: what is owed is asked for again once the
  /// live rows move, not at each paint — a write that throws asks for
  /// nothing itself.
  bool _owedThrew = false;

  /// A stroke's steps the write on its way holds ([StrokeTimes]): in the
  /// picture as it is told written ([_written]).
  StepsApart? _ranApart;

  /// The writes through them, one at a time ([_writeThrough]) — and before
  /// the first, its steps run ahead of it ([_ready]), which a write has given
  /// up.
  late final _writesThrough = OnePassAtATime(
    due: () => mounted && _live != null && (_mayWrite || _ready.isDue),
    pass: () => _mayWrite ? _writeWhatIsOwed() : _runItsStepsAhead(),
  );

  bool get _mayWrite => _owed != null && _showing != null && _onlyStepped;

  /// The steps of the frame stood on, run before the pen is down.
  late final _StepsReadyAhead _ready = _StepsReadyAhead(
    () => unawaited(_writesThrough.ask()),
  );

  /// Has the steps of the frame just shown run once it rests, where a pen may
  /// come down on it and it waits for them.
  void _readiesItsSteps() {
    if (_waits && !_standing.whole && _celDrawnOn() != null) {
      _ready.stands();
    }
  }

  Future<bool> _runItsStepsAhead() async {
    final (live, shown) = (_live!, _shown);
    await _ready.run((givenUp, keeps) async {
      await await FxPluginStages.recordedThrough<Future<void>?>(
        // The last step run as the frame was left: its chains are for nobody.
        () => givenUp.isSo
            ? null
            : shown?.screen.runWhatItReads(live, holds: _pictures.heldNodes),
        discard: (round) => round?.ignore(),
        keeps: keeps,
        givenUp: givenUp,
      );
    });
    return true;
  }

  /// 🗣️I-132-Q34 a with F-240 (유저 2026-09-29: 「변형중에도 필터 통일적용하도록」):
  /// a frame that waits for its plugins is never drawn as it stands
  /// ([_drawnPicture]) — where its live rows moved where no patch can
  /// follow ([StackedFrame.movedSince]), all of it goes through them at
  /// each change, on the picture shown meanwhile. ↩️A float and a lift were
  /// two of those, until they were told (a-float-in-hand-draws-the-frame-
  /// as-it-stands, 2026-11-12): through them whole at every step, a
  /// plug-in's row paid ~29 ms a step on the Surface Pro 11.
  ///
  /// ↩️It stayed on the picture shown until its key moved (ef44c1e56,
  /// 2026-10-30 — the choice of who built Q34 a, not the user's answer), and
  /// a float carried on such a row was drawn nowhere until it landed: met
  /// only past a chain's head until a plugin there was a step of the chain
  /// too (float-warp-resamples-in-the-c-engine (2), 2026-11-11), when
  /// F-240's six tests on a plugin's row read 16,048 pixels apart — the
  /// sheet where it was lifted from, all the drag.
  void _throughWhole(StackedFrame live) {
    if (!_movedSinceThrough) {
      return;
    }
    _movedSinceThrough = false;
    _writeThrough(live.extent);
  }

  /// [_writeIn] of a frame that waits for its plugins: the screen stays on
  /// the picture as it is until they have run (🗣️I-132-Q34 a), one write at
  /// a time — the steps meanwhile go in together, in the next.
  ///
  /// 🚨A WRITE THAT HAS RUN GOES IN THOUGH THE FRAME MOVED ON MEANWHILE
  /// (관제 12-19 03:2x, reading I-132-Q34 a 「결과가 올 때까지 그 프레임의 직전
  /// 완성 그림에 머문다」: the result finished meanwhile is that picture):
  /// it is newer than the one shown, and the next write takes all that
  /// moved since it was asked. It goes in nowhere where this view took
  /// another picture since ([_whereItGoes]) — no older one over a newer.
  /// ↩️A write whose live rows were handed anew before its steps had run
  /// went in nowhere, nor one whose picture a landing had moved to the key
  /// it lands as, the store asked under the keys the write was asked with
  /// (ef44c1e56, 2026-10-30 — the session's, never the user's): on the
  /// Galaxy Tab a camera lens blur takes 34 s, and a hand that drew again
  /// sooner saw none of its strokes till it stopped (🔬검증/메인PC 12-19
  /// 02:54, two strokes 23 s apart: the first came with the second at
  /// 61.9 s, where it had come at 43.5 s before the lens ran apart).
  void _writeThrough(Rect dirty) {
    StrokeTimes.waits();
    _writtenAsAnother =
        _writtenAsAnother || _standsOn == null && _looked?.key != _showing;
    _ready.writes();
    _owes(dirty);
    _owedThrew = false;
    unawaited(_writesThrough.ask());
  }

  void _owes(Rect moved) => _owed = _bothOf(_owed, moved);

  static Rect _bothOf(Rect? one, Rect other) =>
      one?.expandToInclude(other) ?? other;

  /// What is owed written through the plugins into the picture of the frame
  /// shown, as the live rows are at each round — false where it did not go
  /// in: they threw, said, or more than a step came meanwhile
  /// ([_onlyStepped]). It is owed again then, but where this view took
  /// another picture since, which holds it.
  Future<bool> _writeWhatIsOwed() async {
    final (owed, live, shown) = (_owed!, _live!, _shown);
    final picture = widget.picture;
    _owed = null;
    final steps = _ranApart = StrokeTimes.runApart();
    final FramePictureKey? went;
    try {
      went = await _store.patchThrough(
        into: () =>
            mounted &&
                shown != null &&
                identical(_shown, shown) &&
                _onlyStepped
            ? _whereItGoes(live, owed: owed)
            : null,
        holds: _pictures.heldNodes,
      );
    } on Object catch (error, stack) {
      _report(
        (error, stack),
        'writing a step through its plugins',
        of: picture,
      );
      steps?.oweAgain();
      _owedThrew = true;
      _owesAgain(owed, shown);
      return false;
    }
    if (went == null) {
      steps?.oweAgain();
      return !_owesAgain(owed, shown);
    }
    steps?.wentIn();
    if (mounted) {
      final before = _shown;
      _pictures.giveWayToSteps();
      _keepAs(went);
      if (!identical(_shown, before)) {
        // 🚨IT WENT INTO A PICTURE NOT YET SHOWN HERE, which told nobody it
        // was written. A stroke's next step had it shown; its last did not
        // (검증/서피스 2026-12-31, card a-stroke-under-a-lens-blur-lags-the-
        // pen: strokes stood 6 to 60 px short of where the pen lifted, till
        // something else painted).
        _written();
      }
    }
    return true;
  }

  /// [moved] is owed to [picture] again, where it is the one shown still.
  bool _owesAgain(Rect moved, EngineFramePicture? picture) {
    final still = identical(_shown, picture);
    if (still) {
      _owes(moved);
    }
    return still;
  }

  /// Where a write of [live] through its frame's steps goes, from the
  /// picture shown, once they have run, and the frame as it is by then —
  /// the one handed last, whose live rows are whole: under the key the
  /// frame is shown for where nothing moved since it was asked — else this
  /// view's own ([FramePictureKey.standingOn]), a picture of what no key
  /// answers for.
  /// Whole, it holds what no patch could tell: this view's own too.
  ///
  /// 🚨AND WHERE IT IS LAID IS WHAT IS [owed], WITH ALL THAT MOVED SINCE: a row
  /// that wears no step is laid as it is by then, and laid at what was owed
  /// alone, a dab come meanwhile showed cut off at the edge of that for a step
  /// (검증/맥 2026-12-31, card the-rounds-apple-tests-run-on-the-users-mac).
  /// ⛔INK WAITS FOR NO LENS (관제 2026-12-31): not that row held as it was when
  /// the write was asked for — its ink would wait for another row's lens, half
  /// a minute on the Galaxy Tab.
  /// 🚨And so a lens that READS that row is a write behind its ink, till the
  /// next: what moved since is owed still, so the last one always comes.
  ///
  /// 🚨THE FRAME'S KEY ANSWERS WITH THE FRAME ALONE (관제 12-19 03:2x: 「보관
  /// · 내보내기 · 재생은 지금처럼 맞는 판만」): what a write that the frame
  /// moved on from made is the canvas's to show, and every other screen of
  /// the frame — a shot, the line, a save — asks for its key.
  WriteThrough<FramePictureKey> _whereItGoes(
    StackedFrame live, {
    required Rect owed,
  }) {
    final key = _showing!;
    final now = _live!;
    final notYetOwed = switch (_held) {
      final held? => now.movedSince(held).dirty,
      null => null,
    };
    final asItWas = _owed == null &&
        (notYetOwed?.isEmpty ?? true) &&
        identical(now, live);
    return (
      frame: now,
      rect: _bothOf(_owed, _bothOf(notYetOwed, owed)),
      from: _keptAs!,
      to: asItWas && !_standing.whole
          ? _keptUnder(key, _held)
          : key.standingOn(this),
    );
  }

  /// The picture to show, where the frame is not drawn as it stands: a
  /// frame that waits for its plugins keeps the picture shown whatever.
  EngineFramePicture? get _drawnPicture =>
      _standing.whole && !_waits ? null : _shown;

  /// Whether this view stands bare till the picture of its frame comes,
  /// where it would draw it as it stands: its picture still to come, of a
  /// cut nothing of which was there — another than the one it put on
  /// screen last (Q5 = blank), or, before it put one there, any of a
  /// project none of whose frames a view showed yet: a file just opened
  /// (🗣️Q7 = blank, 유저 2026-11-18 「빈 종이로 기다린다」,
  /// [FramePictures.anyOnScreen]). ⛔Not a page alone, nor a frame given up
  /// on: there is nothing of them to come, and a move lands on them at once
  /// ([FramePictures.toComeAt]).
  bool get _standsBare {
    final showing = _showing;
    if (!_standsMeanwhile || showing == null) {
      return false;
    }
    final onScreen = _cutOnScreen;
    final nothingThere = onScreen == null
        ? !_pictures.anyOnScreen
        : showing.cutId != onScreen;
    return nothingThere && _pictures.toComeAt(showing);
  }

  /// [frame] composed on this view's own screen, where it or its live rows
  /// moved since it last was.
  EngineStackScreen _screenStoodOn(StackedFrame frame) {
    final EngineFrameTools(:composite, :letters) = _store.toolsOpen!;
    final screen = _standingOn ??= EngineStackScreen(composite, letters);
    if (!identical(_composedOn, frame) || _standingMoved) {
      PictureWrites.wrote(PictureWrite.whole);
      // Laid whole for the canvas this view is: what it stood on before is
      // let go of (🔬a blur value dragged on S5_BA cut 352 held 3.6 GB of
      // values passed over, 2026-11-20).
      final composed = screen.compose(
        frame,
        holds: widget.live == null ? null : _pictures.heldNodes,
        standing: _canvas,
      );
      _composedOn = frame;
      _standingMoved = false;
      final stood = ++_stood;
      // What no cel stores is no part of the frame's picture ([_keptUnder]).
      final keepable = !_showsUnstored(frame.tokens);
      final picture = widget.picture;
      unawaited(
        composed.then<void>(
          (_) => _keepWhatStood(
            screen,
            frame,
            laidBy: keepable ? stood : null,
          ),
          onError: (Object error, StackTrace stack) {
            // Composed again at the next paint, as one refused where it was
            // asked was: the screen keeps no canvas it failed on.
            if (identical(_composedOn, frame)) {
              _composedOn = null;
            }
            _report(
              (error, stack),
              'drawing a frame as it stands',
              of: picture,
            );
            _keepWhatStood(screen, frame, laidBy: null);
          },
        ),
      );
    }
    return screen;
  }

  /// 🚨PAINTED AGAIN ONLY FOR WHAT CHANGES IN IT — a layer of its own, as
  /// the brush's own canvas has (`brush_edit_canvas_view.dart`). In its
  /// screen's layer, a neighbour's repaint painted it too: the canvas's
  /// underlay is laid out again at each commit of the timeline (its tick
  /// layer's builder), and a layout marks its layer for paint — so a frame
  /// drawn as it stands, a page of nothing but paper, was composed whole at
  /// each block moved, though nothing in it had (F-244: 🔬1920×1080 a
  /// commit, +25ms in profile, Surface Pro 11, 저장 2026-10-27).
  @override
  Widget build(BuildContext context) {
    // ⛔Not the stored cels where the view draws rows live: a frame of no
    // row is a page the pen may be drawing on — nor the live rows of a
    // frame that waits for its plugins, nor of one it stands bare for
    // ([_standsBare]), nor of one refused ([_standAsStored]).
    final asItStands = _waits || _standsBare || _refusal != null
        ? _asItStands
        : _live ?? _asItStands;
    final repaint = Listenable.merge([_repaint, _liveChanges]);
    if (_GuestScope.of(context) case final slot?) {
      return _GuestFrame(
        slot: slot,
        view: this,
        asItStands: asItStands,
        viewport: widget.viewport,
        landing: widget.landing,
        repaint: repaint,
      );
    }
    // Each guest's view, then its riders' ([ShownGuest.riders]).
    final guests = [
      for (final over in widget.over)
        if (over case final ShownGuest guest) ...[guest.view, ...guest.riders],
    ];
    _keepTheSlots(guests);
    // ⛔Laid in a stack whether or not anything is over the frame: a box
    // that came and went with what is over it would open its texture
    // again — what showing a partner on a screen of its own cost.
    return Stack(
      fit: StackFit.expand,
      children: [
        _screenOf(context, asItStands, repaint, _oversOnTheSlots()),
        for (final (i, guest) in guests.indexed)
          _GuestScope(
            key: switch (guest.key) {
              final key? => ValueKey<Object>((#guest, key)),
              null => null,
            },
            slot: _slots[i],
            child: guest,
          ),
      ],
    );
  }

  /// The guests' slots, one for each [ShownGuest] of [FramePictureView.over]
  /// and then each of its riders, in order.
  List<_GuestSlot> _slots = const [];

  /// A slot for each of [guests], each kept by its view's key: another
  /// coming or going before it moves it onto no other slot.
  void _keepTheSlots(List<FramePictureView> guests) {
    final left = [..._slots];
    _slots = [
      for (final guest in guests)
        switch (left.indexWhere((slot) => slot.key == guest.key)) {
          -1 => _GuestSlot(guest.key),
          final i => left.removeAt(i),
        },
    ];
  }

  /// What is shown over the frame ([FramePictureView.over]), each guest on
  /// its slot and its riders on the slots after it ([_keepTheSlots]).
  List<_Over> _oversOnTheSlots() {
    var slot = 0;
    return [
      for (final over in widget.over)
        switch (over) {
          ShownParts(:final parts) => _OverParts(parts),
          final ShownGuest guest => _OverGuest([
            for (var i = 0; i <= guest.riders.length; i += 1) _slots[slot++],
          ], guest.around),
        },
    ];
  }

  _FrameScreen _screenOf(
    BuildContext context,
    StackedFrame? asItStands,
    Listenable repaint,
    List<_Over> over,
  ) => _FrameScreen(
    view: this,
    shown: _shown,
    asItStands: asItStands,
    over: over,
    overBeneath: widget.overBeneath,
    around: widget.around,
    print: widget.print,
    floor: StageFloor.under(context),
    cut: widget.picture.cut.id,
    rowsStoodOn: widget.live == null ? null : widget.picture.cut.layers,
    viewport: widget.viewport,
    panelsView: widget.panelsView,
    landing: widget.landing,
    devicePixelRatio: EffectiveDevicePixelRatio.of(context),
    panel: null,
    repaint: repaint,
    overlays: widget.carriesTheOverlays
        ? PictureUpViewScope.maybeOf(context)
        : null,
    stood: widget.stood,
    together: PictureUpViewScope.togetherOf(context),
    // The canvas's own picture — on its paper: the editing canvas's frame,
    // the film's stage — is handed on where one screen takes another's
    // place; never the ghosts over it, nor a track over the stage
    // ([PicturesLeftUp], F-599).
    leftUp: widget.picture.paintPaper
        ? PictureUpViewScope.picturesLeftUpOf(context)
        : null,
    placedOnPanel: widget.placedOnPanel,
  );
}

/// How much of a screen is to spare on every side of its box, in device
/// pixels, for the frame drawn last to serve a view panned since
/// ([_RenderFrameScreen._servedByTheFrameDrawnLast]): nearer its edge the
/// next is asked for, and this is how far the view may pan on before that
/// one is up — a frame of the app's or more ([ScreenTexture.present]) —
/// with the box still held whole by the frame that is, moved with it
/// ([_RenderFrameScreen._standingFrom]). Past it, the edge the pan
/// uncovers is bare of any picture till the next comes up.
const int _screenMargin = 128;

/// How far past its box a view's screen holds, in device pixels, along an
/// axis — half to either side ([EngineScreenTexture.windowOf]): the margin
/// on each side, and half as much again that a pan crosses with nothing
/// drawn. ⚠️The least it holds: a texture's sides are rounded up a step
/// ([EngineScreenTexture]), and what that spares is room too.
const int _screenRoom = 3 * _screenMargin;

/// The step a cel's window's screen is rounded up to, in device pixels
/// ([_holdsOver]): a box a few pixels across is not held in a texture a
/// canvas's step on a side. One a zoom grows past its texture stands on
/// what it outgrew till the next shows ([EngineScreenTexture.replaced]).
///
/// And the floor's ([_RenderFrameScreen._floorsOwn]): the side step is
/// there so a panel dragged a pixel at a time opens another texture once a
/// step (관제 2026-11-09 E②), and the floor's box is no panel's to drag —
/// the docks float over it, and only the window sizes it. 🗣️관제 12-12
/// 17:25 (card an-empty-project-holds-timeline-screens-and-idle-slots ⓑ,
/// 유저 확인은 관제가 청함): a window dragged at its edge opens the floor's
/// anew every 64 px, for what the step spared — 🔬the floor of an empty
/// project in a 2880×1814 window at 1.5 held 3584×2560 × three surfaces,
/// 105 MiB, for a box of 2736×1742 (test VM, as the Surface's debug window
/// counted it); 3136×2176, 78 MiB, at this step.
const int _windowSideStep = 64;

/// What of a box its screen holds, in the box's device pixels: the [rect]
/// a frame is laid around ([EngineScreenTexture.windowOf]), the [margin]
/// past it the frame drawn last spares to serve a view panned since
/// ([_RenderFrameScreen._servedByTheFrameDrawnLast]), and the sides its
/// texture is opened at ([wanted]).
typedef _ScreenHolds = ({Rect rect, int margin, (int, int) wanted});

/// A box of [sides] that is the panel's: held whole, a pan uncovering its
/// edge.
_ScreenHolds _holdsWhole((int, int) sides) {
  final (width, height) = sides;
  return (
    rect: Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    margin: _screenMargin,
    wanted: (width + _screenRoom, height + _screenRoom),
  );
}

/// A cel's window of [sides] with the [panel] lying over it where it does
/// ([LiveCelScreen]): along an axis the panel and [_screenMargin] past its
/// edges take in, the box held whole — a pan moves it with the paper and
/// asks for nothing — and along a longer one, what lies within them, its
/// texture no wider.
///
/// ↩️Held as the panel's box is, every window's screen was a texture the
/// panel's size, a step and the room to pan round it — for a band of the
/// conte's a few rows high, or a box of the envelope's among dozens
/// (board the-screen-premultiplies-ram-tiles-to-show-them).
_ScreenHolds _holdsOver((int, int) sides, Rect panel) {
  final around = panel.inflate(_screenMargin.toDouble());
  (double, double) along(int side, double from, double to) {
    if (side <= to - from) {
      return (0, side.toDouble());
    }
    final start = from.clamp(0, side).toDouble();
    return (start, to.clamp(start, side).toDouble());
  }

  final (width, height) = sides;
  final (left, right) = along(width, around.left, around.right);
  final (top, bottom) = along(height, around.top, around.bottom);
  return (
    rect: Rect.fromLTRB(left, top, right, bottom),
    margin: 0,
    wanted: (
      math.min(width, around.width.ceil()),
      math.min(height, around.height.ceil()),
    ),
  );
}

/// What a frame of a view's screen was drawn for: the cut whose canvas it
/// is and where the playhead stood for it ([FramePictureView.stood]), the
/// view it was drawn through and the panel's own
/// ([_FrameScreen.panelsView]), as every painter under them snaps them
/// ([renderSnappedViewport]), the texel of the screen the view's corner
/// stood on, and where the box lay on the panel, where the panel's view
/// lays it ([_RenderFrameScreen._laidAt]) — null where the box is the
/// panel's. And what lies over it where it is seen beneath the window
/// ([FramePictureView.overBeneath]), whether it was drawn to be or not.
/// And what lies under it, where that is in the frame ([PaperUnderInk]), and
/// how it is laid as a print ([FramePictureView.print]).
typedef _DrawnFor = ({
  CutId cut,
  Object? stand,
  CanvasViewport viewport,
  CanvasViewport panel,
  (int, int) corner,
  Rect? laidAt,
  Object? overBeneath,
  Object? paper,
  ShownAsAPrint? print,
  double devicePixelRatio,
});

/// 🚨THE ONE PLACE BENEATH THE WINDOW IS THE PICTURE'S THE PEN IS ON
/// ([BeneathTheWindow]): the box, of those that may be seen there, that a
/// pointer came over last — the canvas, a sheet's ink or a picture on it —,
/// and till one did whichever comes to rest there first.
///
/// 🔬검증/맥 2026-12-30 (card handwriting-on-a-sheets-paper-is-seen-in-the-
/// apps-frames): the canvas at rest had the place from the start on and
/// kept it, whatever was drawn on.
abstract final class _ThePensPlace {
  static final Set<_RenderFrameScreen> _boxes = {};
  static _RenderFrameScreen? _under;

  static bool isHere(_RenderFrameScreen box) => identical(_under, box);

  static bool isElsewhereThan(_RenderFrameScreen box) =>
      _under != null && !identical(_under, box);

  static void comes(_RenderFrameScreen box) {
    if (_boxes.isEmpty) {
      GestureBinding.instance.pointerRouter.addGlobalRoute(_heard);
    }
    _boxes.add(box);
  }

  static void goes(_RenderFrameScreen box) {
    _boxes.remove(box);
    if (_boxes.isEmpty) {
      GestureBinding.instance.pointerRouter.removeGlobalRoute(_heard);
    }
    if (box._print != null || box._isTheCanvasItself) probePlace('goes ${box.probeName} under=${identical(_under, box)}');
    if (identical(_under, box)) {
      _under = null;
      for (final left in _boxes) {
        if (left._isTheCanvasItself) {
          left._comesToTheApp();
        }
      }
    }
  }

  static void _heard(PointerEvent event) {
    if (event is PointerDownEvent || event is PointerUpEvent) {
      probePlace('${event.runtimeType} dev ${event.device} at ${event.position}');
    }
    if (event is! PointerHoverEvent && event is! PointerDownEvent) {
      return;
    }
    final had = _under;
    var now = had != null && had._isUnder(event.position) ? had : null;
    for (final box in _boxes) {
      if (box._isUnder(event.position) &&
          (now == null || box._liesOver > now._liesOver)) {
        now = box;
      }
    }
    if (now == null || identical(now, had)) {
      return;
    }
    probePlace('place ${had?.probeName} -> ${now.probeName} by ${event.runtimeType} dev ${event.device} ${event.kind} at ${event.position}');
    _under = now;
    had?._leavesThePlace();
    now._comesToTheApp();
  }
}

/// The box a [FramePictureView] shows its frame in.
class _FrameScreen extends LeafRenderObjectWidget {
  const _FrameScreen({
    required this.view,
    required this.shown,
    required this.asItStands,
    required this.floor,
    required this.cut,
    required this.rowsStoodOn,
    required this.viewport,
    required this.panelsView,
    required this.landing,
    required this.devicePixelRatio,
    required this.panel,
    required this.repaint,
    required this.overlays,
    required this.together,
    required this.leftUp,
    required this.placedOnPanel,
    this.stood,
    this.over = const [],
    this.overBeneath,
    this.around,
    this.print,
    this.paper,
  });

  final _FrameFeed view;

  /// [LiveCelScreen.paper].
  final PaperUnderInk? paper;

  /// What is shown over the frame, bottom to top
  /// ([FramePictureView.over]).
  final List<_Over> over;

  /// [FramePictureView.overBeneath].
  final OverBeneath? overBeneath;

  /// [FramePictureView.around].
  final List<ScreenStackPart> Function(StackedScreen picture)? around;

  /// [FramePictureView.print].
  final ShownAsAPrint? print;
  final EngineFramePicture? shown;
  final StackedFrame? asItStands;

  /// What the app lays under the box ([StageFloor]) — null where nobody
  /// says.
  final StagePlane? floor;

  /// The cut whose canvas the box shows.
  final CutId cut;

  /// The rows of [cut], where the box is a canvas that stands
  /// ([FramePictureView.live]) — null in a run.
  final List<film.Layer>? rowsStoodOn;
  final CanvasViewport viewport;

  /// [FramePictureView.panelsView] — null where [viewport] is the panel's.
  final CanvasViewport? panelsView;
  /// [FramePictureView.landing].
  final PictureLanding landing;
  final double devicePixelRatio;
  final Listenable repaint;

  /// Where the panel lies over this box, in the box's own space, where the
  /// box is a cel's window on the panel's paper ([LiveCelScreen]) — what of
  /// it a frame holds ([_holdsOver]); null where the box is the panel's.
  final Rect? panel;

  /// The clock of what is drawn over the canvas, where this box carries it
  /// ([FramePictureView.carriesTheOverlays]).
  final PictureUpView? overlays;

  /// [FramePictureView.stood].
  final CanvasStand? stood;

  /// What its frames go up together with: the canvas's other pictures.
  final PicturesUpTogether? together;

  /// Where the canvas's picture is left up for the screen that takes its
  /// place, and taken by one that has put none up — named where this
  /// screen's picture is the canvas's own, on its paper ([PicturesLeftUp]).
  final PicturesLeftUp? leftUp;

  /// Where the view of a panel's paper — [panelsView] — lays this box: its
  /// corner on the panel. Null where the box is the panel's own
  /// ([_RenderFrameScreen._standsMovedBy]).
  final Offset? placedOnPanel;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderFrameScreen(
    view,
    windowed: panel != null,
    floorsOwn:
        placedOnPanel == null &&
        context.getInheritedWidgetOfExactType<CanvasFloorInsets>() != null,
  )
    ..takeFrom(this)
    ..standsCovered(covered: _isCovered(context));

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderFrameScreen)
        ..takeFrom(this)
        ..standsCovered(covered: _isCovered(context));

  /// Whether a window of the app's that takes every pointer stands over the
  /// one this box is in — told as it comes and as it goes.
  static bool _isCovered(BuildContext context) =>
      ModalRoute.isCurrentOf(context) == false;
}

/// A frame shown through a texture of the engine's, one texel a device
/// pixel, presented in this box's paint and laid as its layer — so what a
/// frame's paint writes into the picture is what that frame shows.
///
/// The texture is cut to the box.
///

/// 🚨★★★THE FRAME UP STANDS WHERE IT WAS DRAWN FOR, AND A PAN MOVES IT WITH
/// THE VIEW ([_standingFrom]) — the frame grid's law on the canvas
/// (`timeline_grid_screen.dart`: a screen wider than what the view shows,
/// laid where it was drawn for, a scroll moving it layer and all; 관제
/// 2026-11-09 08:07 F).
///
/// 🗣️유저 2026-11-15, 최신 빌드 실기: 「캔버스 화면 팬으로 움직일때 카메라
/// 오버레이? 위젯이랑 캔버스랑 어긋나거든? … 더 빠릿하게 따라오고 캔버스는 …
/// 더 늦게 따라오는느낌. 이런 캔버스에 보이는건 동일하게 했으면좋겟는데. 거기서
/// 더 가볍게하는식으로」 — what is seen on the canvas moves as one body: the
/// picture, and what Flutter draws over it for the view as it stands (the
/// camera's frame, the guides, the SE tags, the fade).
/// ↩️The frame up was laid at the box's corner whatever view it was drawn
/// through: a frame is up once the GPU has finished it
/// ([ScreenTexture.present]) — a frame of the app's or more after it was
/// asked for — so through a pan the picture stood a step or more behind
/// everything drawn over it, further the busier the engine.
///
/// ⚠️Not what a-float-in-hand-draws-the-frame-as-it-stands-Q2 let be
/// (「어긋나는거 ok」): that is a picture made again under a box that
/// follows the hand. A pan makes nothing again — the same picture, seen
/// from another place (관제 2026-11-15).
class _RenderFrameScreen extends RenderBox
    implements StandingPicture, CanvasFrameScreen {
  _RenderFrameScreen(
    this._view, {
    required bool windowed,
    required bool floorsOwn,
  }) : _windowed = windowed,
       _floorsOwn = floorsOwn;

  final _FrameFeed _view;

  /// Whether this box is a cel's window's ([_FrameScreen.panel]).
  final bool _windowed;

  /// Whether this box is the own of a panel lying on the floor
  /// ([CanvasFloorInsets], [_FrameScreen.placedOnPanel] none): the window
  /// sizes it, not a dock ([_windowSideStep]). ⛔Not a picture laid on
  /// such a panel's paper — a conte's drawing live — which the paper's
  /// zoom sizes, as it does in a dock.
  final bool _floorsOwn;

  late final EngineScreenTexture _shownThrough = EngineScreenTexture(
    asks: () => attached,
    opened: (_) {
      markNeedsPaint();
      _tellTheOverlays();
    },
    letGo: () {
      _letGoOfTheStandIn();
      markNeedsPaint();
      _tellTheOverlays();
    },
    putUp: _isUp,
    sideStep: _windowed || _floorsOwn ? _windowSideStep : null,
    replaced: (outgrown) => _seen.standOn(outgrown),
  );

  /// A frame of this box's is up, another asked for meanwhile where [behind]
  /// ([ScreenTexture.putUp]).
  void _isUp({required bool behind}) {
    if (_theHoleShowsIt()) {
      if (behind) {
        _drawAgain();
      }
    } else {
      behind ? markNeedsPaint() : _showWhatIsUp();
    }
    _tellTheOverlays();
  }

  /// Which texture this box's picture is seen through: its own, or the
  /// picture it stands on till its own is up.
  late final PictureSeenThrough _seen = PictureSeenThrough(_shownThrough);

  /// The clock of what is drawn over the canvas, where this box carries it.
  PictureUpView? _overlays;

  /// The view of the frame up the clock was last told of, and what that one
  /// holds of what lies over it beneath the window ([heldBeneath],
  /// [isDrawnToBeBeneath]).
  (CanvasViewport?, Object?, bool) _toldUp = (null, null, false);

  /// Where the playhead stands for the frame this box was handed last, and
  /// the canvas it shows it on ([FramePictureView.stood]).
  CanvasStand? _stood;

  /// Whether this box has painted since it was handed [_stood].
  bool _paintedForIt = false;

  /// Whether the paint that drew last could not lay its frame yet
  /// ([FrameKernelsToCome]).
  bool _refused = false;

  @override
  Object? get standHanded => _stood?.stand;

  @override
  Object? get standUp => _frameStanding?.stand;

  /// ⚠️A draw asked of a box no paint has come to since it was handed the
  /// frame is none to wait for: where the box is off the screen no paint
  /// comes, and the playhead would stand for ever.
  @override
  bool get isOnItsWay =>
      _seen.standsIn ||
      _refused ||
      (_drawAsked && _paintedForIt) ||
      _presentsAfter ||
      (_shownThrough.texture?.comesUp ?? false) ||
      !(_view._handed?.shows ?? true);

  /// What its frames go up together with: the canvas's other pictures.
  PicturesUpTogether? _together;

  /// The canvas's picture left up this frame is this box's, where it has
  /// neither a texture nor a picture to stand on
  /// ([PictureSeenThrough.takeWhatIsLeftUp]).
  void _takeWhatIsLeftUp() {
    if (_seen.takeWhatIsLeftUp()) {
      markNeedsPaint();
    }
  }

  /// The picture left up for this box, laid where it was drawn for — while
  /// this box has put none up of its own, its picture made or not yet: a
  /// cut coming in that makes its own has none at its first paint
  /// ([PictureSeenThrough.stoodOn]).
  ///
  /// What is drawn over the canvas is told at the paint that stands on
  /// it, however it was taken — as it was sized, as it was put back, or
  /// here: the view of the picture up is told once ([_tellTheOverlays]),
  /// so this box's own coming up through that view tells nothing more.
  Layer? _standingIn(Offset offset) {
    final standIn = _seen.stoodOn();
    if (standIn == null) {
      return null;
    }
    _tellTheOverlays();
    return EngineScreenTexture.layerOf(standIn, _placeAt(offset));
  }

  void _letGoOfTheStandIn() {
    if (_seen.letGoOfTheStandIn()) {
      _tellTheOverlays();
    }
  }

  /// The frame up is drawn through another view: what is drawn over the
  /// canvas is told — between the app's frames, as a frame goes up
  /// ([ScreenTexture.putUp]), so the frame that shows it draws them with
  /// it. ⛔Not at each frame up: a stroke puts one up a frame, all of one
  /// view, and its overlays would be built again with nothing moved.
  ///
  /// And what is drawn by the playhead ([FrameOnCanvas]), which hears of
  /// each frame up: whose it is, not how it is seen.
  void _tellTheOverlays() {
    _stood?.canvas.moved();
    final shownFor = _shownFor();
    final up = (
      shownFor == null ? null : _upThrough(shownFor),
      heldBeneath,
      isDrawnToBeBeneath,
    );
    if (up == _toldUp) {
      return;
    }
    _toldUp = up;
    _overlays?.moved();
  }

  @override
  Object? get heldBeneath =>
      isDrawnToBeBeneath ? _shownFor()?.overBeneath : null;

  @override
  bool get isDrawnToBeBeneath => _seen.now?.isDrawnToBeBeneath ?? false;

  /// What the frame up was drawn for — null where none is up.
  _DrawnFor? _shownFor() {
    final texture = _seen.now;
    final shownFor = texture?.shownFor;
    return texture != null && texture.showsAFrame && shownFor is _DrawnFor
        ? shownFor
        : null;
  }

  /// Whether the frame up has a sheet's paper in it ([PaperUnderInk]) for
  /// pixels of another size, the window gone to a screen of those: it stands
  /// at another size over the paper itself, and is not laid. The ink is back
  /// with the next.
  bool get _isPaperForOtherPixels => switch (_shownFor()) {
    final up? => up.paper != null && up.devicePixelRatio != _devicePixelRatio,
    null => false,
  };

  /// The view the frame up stands at, the view being [now] — the view it
  /// was drawn through, moved by the pan it stands at ([_panStood]) — or
  /// the view as it is where this box shows none. A window's, the panel's
  /// own view it stands at: [now] is that ([_standsMovedBy]).
  @override
  CanvasViewport standingFor(CanvasViewport now) => switch (_frameStanding) {
    final shownFor? => viewMovedBy(
      _upThrough(shownFor),
      _panStood(shownFor, now),
      _devicePixelRatio,
    ),
    null => now,
  };

  /// What the frame this box stands was drawn for — null where it stands
  /// none: it draws nothing, and stands in for none.
  _DrawnFor? get _frameStanding =>
      _drawsAnything || _seen.standsIn ? _shownFor() : null;

  /// The view a frame drawn for [shownFor] stands for to what is drawn
  /// with it: the view it was drawn through — or, a window's, the panel's
  /// own ([_standsMovedBy]).
  static CanvasViewport _upThrough(_DrawnFor shownFor) =>
      shownFor.laidAt == null ? shownFor.viewport : shownFor.panel;

  /// The frame up and the pan it stood at last ([_panStood]).
  ({_DrawnFor frame, (double, double) pan})? _stoodLast;

  /// The whole device pixels the frame up, drawn for [shownFor], stands
  /// moved by, the view being [now]: the pan since it was drawn
  /// ([panSince]) — and through a zoom, a turn or a flip since, the pan it
  /// stood at last, till the next is up.
  ///
  /// 🗣️F-601 (유저 2026-11-16: 「팬으로 한번 이동한 다음 확대/축소시 캔버스
  /// 화면이 1프레임 다른곳으로 이동했다가 돌아옴」). ↩️Through a zoom it
  /// stood where it was drawn: a pan the frame drawn last served draws
  /// nothing ([_servedByTheFrameDrawnLast]), so the frame up after a pan
  /// was drawn before it, and the zoom's first frame showed the picture —
  /// and everything drawn over it — back where the pan began.
  ///
  /// 🚨A FRAME OF ANOTHER CUT IS MOVED BY NO PAN OF THIS ONE'S VIEW
  /// (a-cut-change-shows-one-blank-frame-where-the-camera-jumps, 유저
  /// 2026-12-05: 「재생중 계속 빈프레임 1프레임있었어 컷 넘어가는구간에서」):
  /// the view moves the frame up while it looks at the canvas the frame
  /// is of — the same picture seen from another place (관제 2026-11-15),
  /// the panel's pan or the camera's over it. A frame another cut's screen
  /// left up ([PicturesLeftUp]) is of another canvas, which the camera this
  /// view sees through says nothing of: it stands as it was drawn, moved
  /// by the panel's own pan since. ↩️Moved by the pan between the two
  /// cuts' cameras, it stood off the screen at the first paint of a cut
  /// whose camera stands far from the last one's (🔬test, 12-05: the
  /// apron showed, not the picture left up).
  ///
  /// 🚨A FRAME SEEN THROUGH A CAMERA IS MOVED BY NO MOVE OF THE CAMERA'S
  /// (camera-view-playback-flashes-the-previous-frame, 검증/서피스
  /// 2026-12-12; F-695, 유저: 「앱에서 재생중 프레임 외곽쪽이 흔들리는것임」):
  /// what it is laid with on its texture — the camera's frame and its cut,
  /// the tags riding the shot ([FramePictureView.around], [over]) — is laid
  /// through the panel's view, which a camera's move moves none of. It
  /// stands moved by the panel's own pan: the frame before, whole, till the
  /// next is up. ↩️Moved by the camera's pan, the picture stood where the
  /// camera now looks and its frame and tags a camera's step off it: at
  /// each frame of a pan, for the refresh till the next was up (🔬Surface,
  /// 120 Hz: 15 to 50% of the captures 3 px off) — the whole pan at the
  /// loop's turn.
  ///
  /// A window's frame — its box laid by the panel's view — stands moved by
  /// the pan of the panel's own view, [now] being that ([_standsMovedBy]).
  (double, double) _panStood(_DrawnFor shownFor, CanvasViewport now) {
    if (shownFor.laidAt != null) {
      return _stoodAt(
        shownFor,
        panSince(
          shownFor.panel,
          now,
          _devicePixelRatio,
          landing: PictureLanding.fitted,
        ),
      );
    }
    final pan = shownFor.cut == _cut && _panelsViewApart == null
        ? panSince(
            shownFor.viewport,
            now,
            _devicePixelRatio,
            landing: _landing,
          )
        // The panel's own view is the canvas seen through no camera — and
        // the view what is laid with a frame seen through one stands in.
        : panSince(
            shownFor.panel,
            _panelsView,
            _devicePixelRatio,
            landing: PictureLanding.fitted,
          );
    return _stoodAt(shownFor, pan);
  }

  /// [pan], where the frame up drawn for [shownFor] stands at one — or,
  /// through a zoom, a turn or a flip since, the one it stood at last.
  (double, double) _stoodAt(_DrawnFor shownFor, (double, double)? pan) {
    if (pan != null) {
      _stoodLast = (frame: shownFor, pan: pan);
      return pan;
    }
    final last = _stoodLast;
    return last != null && last.frame == shownFor ? last.pan : (0.0, 0.0);
  }

  /// 🗣️gpu-canonical-store-Q15 (유저 2026-11-11): 「준비가 끝난 뒤에 그림을
  /// 띄운다 — 그때까지 고리」 — whether this box's frame is kept from the
  /// screen till the app has all it compiles ahead of its engine
  /// ([appEngineGetsReady]): the frame coming to the screen is the word
  /// that it can be worked on. Its picture is made meanwhile all the same,
  /// and shown by the paint that follows the app's being let go.
  ///
  /// ⛔Not a wait its place marks ([_FrameFeed._waitsAtPaint]): the app
  /// stands behind its one wait window for it
  /// (`HomePage._waitForTheEngineBehindTheWindow`).
  bool get _heldForTheEngine => appEngineGetsReady.value;

  /// The compile this box paints again after ([_paintOnceCompiled]).
  Future<void>? _compiling;

  /// Paints again once [compiled] is done: a frame the paint could not lay
  /// yet ([FrameKernelsToCome]) is laid by that one. Once a compile, however
  /// many paints meet it.
  void _paintOnceCompiled(Future<void> compiled) {
    if (identical(_compiling, compiled)) {
      return;
    }
    _compiling = compiled;
    unawaited(
      compiled.then(
        (_) => _paintAgain(),
        onError: (Object error, StackTrace stack) {
          _report(
            (error, stack),
            'compiling the kernels a frame is laid on',
            of: null,
          );
          // Laid by the paint all the same: its run says why it cannot be.
          _paintAgain();
        },
      ),
    );
  }

  void _paintAgain() {
    if (attached) {
      markNeedsPaint();
    }
  }

  /// Whether this box was asked to paint for anything but a frame put up:
  /// a paint for that alone shows it and draws nothing — or every frame
  /// the GPU finished would draw the next, for ever.
  bool _drawAsked = true;

  @override
  void markNeedsPaint() {
    _drawAsked = true;
    super.markNeedsPaint();
  }

  /// What this box's frames are drawn from moved ([_FrameScreen.repaint]):
  /// painted again — or, a step of the stroke in hand whose frame up is seen
  /// beneath the window, drawn again there at the end of this turn, in no
  /// frame of the app's ([_drawnBeneath]) — unless a paint drew it by then: a
  /// playhead that moves is told of here and handed to this box in one build.
  /// ↩️Till 2026-12-27 it was drawn once more all the same: 🔬main PC, by the
  /// app's own record, each frame stepped to was drawn twice, a frame of the
  /// app's after the other.
  void _drawAgain() {
    if (_laidBeneath != null && _view._onlyStepped) {
      _drawAsked = true;
      _atTheTurnsEnd.ask();
    } else {
      markNeedsPaint();
    }
  }

  /// The ants moved ([PictureUpView.ants]) — with the hand that draws a
  /// line, or along their march: drawn where this box's picture has them —
  /// the one up or the one coming is seen beneath the window —, as a
  /// stroke's step is. The app draws them over any other.
  void _antsMoved() {
    final texture = _shownThrough.texture;
    if (texture != null &&
        (texture.isDrawnToBeBeneath || texture.wasLastDrawnToBeBeneath)) {
      _drawAgain();
    }
  }

  late final OnceAMicrotask _atTheTurnsEnd = OnceAMicrotask(() {
    if (attached && _drawAsked && !_drawnBeneath()) {
      markNeedsPaint();
    }
  });

  /// Where the frame the hole laid last is over is seen beneath the window
  /// ([ScreenTexture.shownBeneath]) — null where the app's last frame laid
  /// none.
  PlaceBeneath? _laidBeneath;

  /// The app's frame being put together lays this box's hole [over] that
  /// place, or none ([FramePlace.laidOver]).
  void _laidOver(PlaceBeneath? over) {
    final rose = over == null && _laidBeneath != null;
    _laidBeneath = over;
    _tellTheStrokes();
    if (rose) {
      // Moved with no paint of its own, a paint's to begin its rest. ⛔Not at
      // each frame that lays none: the wait asks for frames, and each would
      // begin it anew.
      _goesBeneathOnceItRests();
    }
  }

  /// Whether the frame gone up is seen through the hole laid already: no
  /// paint is asked for it. And the canvas's strokes are told how its
  /// picture is seen ([PicturesUpTogether.seenBeneath]).
  bool _theHoleShowsIt() {
    final beneath = _shownThrough.texture?.shownBeneath;
    if (beneath == null) {
      _laidBeneath = null;
    }
    _tellTheStrokes();
    return beneath != null && beneath == _laidBeneath;
  }

  void _tellTheStrokes() {
    if (_overlays != null) {
      _together?.isSeenBeneath(this, _laidBeneath != null);
    }
  }

  /// Draws this box's frame as it is now, to be seen beneath the window —
  /// false where a paint is to draw it: more than a step came since the
  /// last ([_FrameFeed._onlyStepped]), or it is to be seen in the app's own
  /// frames ([_beneathNow]).
  bool _drawnBeneath() {
    if (!hasSize || !_drawsAnything || !_view._onlyStepped) {
      if (_shownThrough.texture case final t?) {
        _probe('a paint is to', t, _cornerOn(t));
      }
      return false;
    }
    _view._catchUp();
    final texture = _shownThrough.texture!;
    final corner = _cornerOn(texture);
    final beneath = _beneathNow(texture, corner);
    if (beneath == null) {
      return false;
    }
    try {
      _present(texture, corner, beneath: beneath);
    } on FrameKernelsToCome {
      // The paint waits for them ([_layerNow]).
      return false;
    }
    _drawAsked = false;
    _overlays?.ants.drawn();
    _tellTheTrace();
    return true;
  }

  /// Where a frame drawn now, its view's corner on the texel [corner] of
  /// [texture], is seen beneath the window ([BeneathTheWindow]): the pixel
  /// of the window's that texture's corner stands on. Null where it is seen
  /// in the app's frames, as every frame is but the one of the picture the pen
  /// is on, at rest ([_isTheOneUpAgain]), with its floor in it
  /// ([_hasItsFloor]).
  String get probeName => '${_print != null ? 'print' : _paper != null ? 'ink' : _isTheCanvasItself ? 'canvas' : 'other'}#${identityHashCode(this) % 9973}/t${identityHashCode(_shownThrough.texture) % 9973}';
  static const int probeT0 = 0;
  static bool probing = true;
  void _probe(String said, ScreenTexture texture, (int, int) corner) {
    if (!probing || _print == null && texture.shownBeneath == null && _beneathNowIs(texture, corner) == null) return;
    said = '$probeName here=${_ThePensPlace.isHere(this)} $said';
    final now = _drawnFor(corner);
    final was = texture.shownFor;
    final apart = <String>[
      if (was is _DrawnFor) ...[
        if (was.cut != now.cut) 'cut',
        if (was.stand != now.stand) 'stand',
        if (was.viewport != now.viewport) 'viewport ${was.viewport} ${now.viewport}',
        if (was.panel != now.panel) 'panel',
        if (was.corner != now.corner) 'corner ${was.corner} ${now.corner}',
        if (was.laidAt != now.laidAt) 'laidAt ${was.laidAt} ${now.laidAt}',
        if (was.overBeneath != now.overBeneath) 'over',
        if (was.paper != now.paper) 'paper',
        if (was.print != now.print) 'print ${was.print?.laid} ${now.print?.laid}',
      ] else 'shownFor $was',
    ];
    // ignore: avoid_print
    print('PROBE ${DateTime.now().millisecondsSinceEpoch - probeT0} $said '
        'rests=${_restsFor == now} apart=$apart '
        'shownBeneath=${texture.shownBeneath != null} comesUp=${texture.comesUp} '
        'step=${_view._showsAStep} only=${_view._onlyStepped} '
        'goes=${texture.goesBeneath} may=${texture.mayGoBeneath} '
        'after=$_presentsAfter held=${_view._holdsAStroke}');
  }

  PlaceBeneath? _beneathNow(ScreenTexture texture, (int, int) corner) {
    final to = _beneathNowIs(texture, corner);
    _probe('present to=${to != null}', texture, corner);
    return to;
  }

  PlaceBeneath? _beneathNowIs(ScreenTexture texture, (int, int) corner) =>
      _hasItsFloor &&
          !_ThePensPlace.isElsewhereThan(this) &&
          _isTheOneUpAgain(texture, corner) &&
          texture.goesBeneath
      ? _inTheWindow(corner)
      : null;

  /// Whether this box is the canvas's own picture, whole and nothing drawn
  /// behind it but a floor somebody says ([StageFloor]): the one that is
  /// seen beneath the window, and has that floor in it ([StackedFloor]).
  bool get _isTheCanvasItself =>
      _overlays != null &&
      _floor != null &&
      _stood != null &&
      _print == null &&
      _panel == null &&
      _placedOnPanel == null;

  /// Whether nothing is seen through this box's picture: the canvas's own, a
  /// picture on a sheet as its print lies there, or the sheet's ink with its
  /// paper under it.
  bool get _hasItsFloor =>
      _isTheCanvasItself || _print != null || _stillNow != null;

  /// Which of two boxes the pen is over is the one it draws on
  /// ([_ThePensPlace]): a sheet lies over a canvas where they meet, and a
  /// picture takes the pen off the ink of the sheet it is on.
  int get _liesOver => switch ((_print, _paper)) {
    (_?, _) => 2,
    (null, _?) => 1,
    (null, null) => 0,
  };

  /// What lies under this box, where it is a sheet's ink that is drawn on
  /// ([LiveCelScreen.paper]).
  PaperUnderInk? _paper;

  /// A picture of it, taken as the box came to rest under the pen
  /// ([_goesBeneathOnceItRests]) — and whether one is being taken.
  _PaperStill? _still;
  bool _takesAStill = false;

  /// [_still], while it is what lies there.
  _PaperStill? get _stillNow => (_still?.stands ?? false) ? _still : null;

  void _takeThePaper(PaperUnderInk? paper) {
    if (identical(paper, _paper)) {
      return;
    }
    if (attached) {
      rebindListener(_paper, paper, _thePaperChanged);
    }
    _paper = paper;
    _letGoOfTheStill();
  }

  /// What lies under this box is seen otherwise from the frame up on: the
  /// ink alone is drawn again, over what the app draws.
  void _thePaperChanged() {
    if (_still != null) {
      _letGoOfTheStill();
      markNeedsPaint();
    }
  }

  void _letGoOfTheStill() {
    _still?.free();
    _still = null;
  }

  /// Has a picture of what lies under this box taken, for its frames to be
  /// seen beneath the window with ([_goesBeneathOnceItRests]) — of no use
  /// where the box moved or was drawn for another view meanwhile.
  Future<void> _takeAStill() async {
    final paper = _paper!;
    final from = _drawnFor(_cornerOn(_shownThrough.texture!));
    final changes = paper._changes;
    _takesAStill = true;
    _PaperStill? still;
    try {
      still = await paper._under(this, _devicePixelRatio);
    } on Object catch (error, stack) {
      _report((error, stack), 'taking the paper under a sheet\'s ink', of: null);
    } finally {
      _takesAStill = false;
    }
    if (still != null || paper._changes != changes) {
      // Over — and where neither, something there is seen through: asked
      // again at the next rest, not at each step.
      _restsToTakeAStill = null;
    }
    final texture = _shownThrough.texture;
    if (still == null) {
      if (attached && paper._changes != changes) {
        // It changed as it was taken, and nothing else begins a rest.
        _goesBeneathOnceItRests();
      }
      return;
    }
    if (!attached ||
        !identical(paper, _paper) ||
        texture == null ||
        !still.stands ||
        _drawnFor(_cornerOn(texture)) != from) {
      still.free();
      if (attached) {
        _goesBeneathOnceItRests();
      }
      return;
    }
    _letGoOfTheStill();
    _still = still;
    _goesBeneathNow(texture);
  }

  /// Where a texture stands in the window, this box's own corner being on
  /// its texel [corner].
  PlaceBeneath _inTheWindow((int, int) corner) {
    final (cornerX, cornerY) = corner;
    final at = localToGlobal(Offset.zero) * _devicePixelRatio;
    return (x: at.dx.round() - cornerX, y: at.dy.round() - cornerY);
  }

  /// Whether a window of the app's own lies over this one, dimming all of it
  /// ([_FrameScreen._isCovered]): what is beneath is not seen as it is then,
  /// and it is looked through as that window goes.
  ///
  /// 🔬Main PC, 2026-12-30: a notice was up as the app opened, each of eight
  /// looks in 33 s read it or the canvas dimmed under it, and none was made
  /// as it went — so the first stroke after it went up in the app's frames,
  /// 20 ms behind the pen where every other was 7 (card the-first-strokes-
  /// after-the-app-opens-run-twelve-ms-later).
  void standsCovered({required bool covered}) {
    if (covered == _covered) {
      return;
    }
    _covered = covered;
    if (!covered) {
      markNeedsPaint();
    }
  }

  bool _covered = false;

  /// Has the window looked through at a spot of the frame up, where it is
  /// the canvas's own at rest: a step is seen beneath the window once one
  /// was found ([BeneathTheWindow.looksThrough]).
  void _looksThroughTheWindow() {
    final texture = _shownThrough.texture;
    if (texture == null ||
        _covered ||
        !_hasItsFloor ||
        !texture.isToBeLookedThrough) {
      return;
    }
    final corner = _cornerOn(texture);
    if (texture.shownFor != _drawnFor(corner)) {
      return;
    }
    final (acrossOf, downOf) = _spots[_spot++ % _spots.length];
    final box = size * _devicePixelRatio;
    texture.looksThrough(
      place: _inTheWindow(corner),
      spot: (
        corner.$1 + ((box.width - GpuUnder.spotSide) * acrossOf).floor(),
        corner.$2 + ((box.height - GpuUnder.spotSide) * downOf).floor(),
      ),
      layAgain: _showWhatIsUp,
    );
  }

  /// Where in its box the canvas is looked through at, one after another,
  /// across and down: its middle first, for the docks lie about it.
  static const List<(double, double)> _spots = [
    (0.5, 0.5),
    (0.35, 0.4),
    (0.65, 0.6),
    (0.35, 0.6),
    (0.65, 0.4),
  ];
  int _spot = 0;

  /// What this box's frames are drawn for as it came to rest
  /// ([_goesBeneathOnceItRests]) — null while it does not.
  _DrawnFor? _restsFor;

  /// How often a rest was begun anew ([_goesBeneathOnceItRests]): whether
  /// the one waited for is the last.
  int _rests = 0;

  /// How long a canvas coming to rest leaves the app alone before it goes, and
  /// before each frame it asks for ([_goesBeneathOnceItRests]).
  ///
  /// 🚨NOT ONE FRAME AFTER ANOTHER: a pen that comes down meanwhile is seen
  /// once the app's frame with its line comes to the glass, behind each asked
  /// for before it. 🔬검증/서피스 2026-12-27, filmed, 24 strokes at each (card
  /// a-stroke-a-tenth-of-a-second-behind-the-frame-key-shows-late): from 200
  /// ms behind the key on the first ink stands at 14–15 ms, 73–76 without
  /// this rest.
  /// My choice (2026-12-27): every other frame of a 60 Hz screen's — and
  /// longer than what is left of a held key's 33 ms once its frame is up, so
  /// that none of the frames it runs through goes there.
  static const Duration _aBreath = Duration(milliseconds: 20);
  Timer? _breath;

  /// Where the box stands and what its frames are drawn for through the rest
  /// that a picture of what lies under it is taken after — null where none is
  /// under way ([_goesOnResting]).
  (PlaceBeneath, _DrawnFor)? _restsToTakeAStill;

  /// Whether a step of the stroke in hand leaves the rest as it is: what lies
  /// under a sheet's ink is as still with the pen down as with none.
  ///
  /// ↩️Each step began the rest anew, and a stroke begun as the pen came over
  /// a sheet was seen in the app's frames to its end (2027-01-01).
  bool _goesOnResting(ScreenTexture texture) {
    if (!_view._holdsAStroke || _restsToTakeAStill == null) {
      return false;
    }
    final corner = _cornerOn(texture);
    return _restsToTakeAStill == (_inTheWindow(corner), _drawnFor(corner));
  }

  /// Has the canvas's own picture drawn once more where it stands, to be
  /// seen beneath the window, once it has stood still for [_aBreath] and as
  /// long as Flutter may still show a frame from before it did: nothing
  /// painted here, and the box where it was in the window. Not while the
  /// playhead is carried along ([CanvasStand]).
  ///
  /// Flutter may till it has drawn one that shows this picture
  /// ([ScreenTexture.isShownByNow]) — or, where it does not say, till
  /// [BeneathTheWindow.framesTillShown] of the app's came, [_aBreath] before
  /// each. ↩️Till later on 2026-12-27 it was those frames everywhere:
  /// 🔬main PC, 103 strokes behind a frame key, by the app's own record, the
  /// canvas was beneath 121 ms behind the key though Flutter had drawn its
  /// picture 25 ms behind it, and a pen that came before that waited for a
  /// frame of the app's.
  ///
  /// 🚨BEFORE THE PEN IS DOWN. The first picture seen there waits for a
  /// frame of the app's that lays a hole over it, and for that frame to come
  /// to the glass; each after it is seen from the compositor's next on.
  /// ↩️Till 2026-12-27 the first was a stroke's own first step: 🔬검증/
  /// 서피스, filmed (card a-stroke-a-tenth-of-a-second-behind-the-frame-key-
  /// shows-late), the first stroke on a frame stepped to showed nothing for
  /// 55–84 ms and then all of it at once — two seconds of rest before it or
  /// none —, the next one on the same frame 11–17.
  ///
  /// ⛔Not at once: a frame of Flutter's with the hole of the picture before
  /// would show this one ahead of the playhead it goes with. And a playhead
  /// or a view that goes on moving has none of its pictures drawn twice
  /// (관제 2026-12-27: 「재생하는 동안과 손가락으로 넘기는 동안에는 베끼지 않는
  /// 것」).
  void _goesBeneathOnceItRests() {
    final texture = _shownThrough.texture;
    if (attached && texture != null && _goesOnResting(texture)) {
      return;
    }
    _rests += 1;
    _restsFor = null;
    _restsToTakeAStill = null;
    _breath?.cancel();
    final takesAStill = !_hasItsFloor;
    if (!attached ||
        texture == null ||
        !(_isTheCanvasItself || _liesOver > 0 && _ThePensPlace.isHere(this)) ||
        (_stood?.carried ?? false) ||
        _ThePensPlace.isElsewhereThan(this) ||
        !texture.mayGoBeneath ||
        // Painted again as it goes up — by a stroke's steps, with the next of
        // them on its way each time.
        texture.comesUp && !(takesAStill && _view._holdsAStroke)) {
      return;
    }
    final corner = _cornerOn(texture);
    final place = _inTheWindow(corner);
    if (texture.shownBeneath == place &&
        texture.shownFor == _drawnFor(corner)) {
      return;
    }
    if (!texture.goesBeneath) {
      BeneathTheWindow.onceFree(_goesBeneathOnceItRests);
      return;
    }
    if (takesAStill) {
      _restsToTakeAStill = (place, _drawnFor(corner));
    }
    final rest = _rests;
    bool rests() => attached && _rests == rest;
    void rested([int frames = 0]) {
      final corner = _cornerOn(texture);
      if (_inTheWindow(corner) != place) {
        _goesBeneathOnceItRests();
      } else if (frames < BeneathTheWindow.framesTillShown) {
        _breath = Timer(
          _aBreath,
          () => texture.isShownByNow
              ? rested(BeneathTheWindow.framesTillShown)
              : BeneathTheWindow.onceShown(
                  rests,
                  () => rested(frames + 1),
                  frames: 0,
                ),
        );
      } else if (_hasItsFloor) {
        _goesBeneathNow(texture);
      } else if (!_takesAStill) {
        unawaited(_takeAStill());
      }
    }

    rested();
  }

  /// Draws the picture up once more, to be seen beneath the window.
  void _goesBeneathNow(ScreenTexture texture) {
    _restsFor = _drawnFor(_cornerOn(texture));
    if (!_drawnBeneath()) {
      markNeedsPaint();
    } else if (!texture.comesUp) {
      // As it was drawn, which tells nobody.
      _isUp(behind: false);
    }
  }

  /// Whether the pen, [at] a place of the window's, is on this box — one
  /// that may be seen beneath it, and is in the frame up.
  bool _isUnder(Offset at) =>
      (_isTheCanvasItself || _liesOver > 0) &&
      hasSize &&
      (layer?.attached ?? false) &&
      size.contains(globalToLocal(at)) &&
      _isUncut(at);

  /// Whether what this box lies in cuts none of it off at [at], a place of the
  /// window's: a sheet zoomed in on, or carried to its panel's edge, lies on
  /// past it, and a pen on the canvas beside that panel is on no sheet. ↩️The
  /// box alone was asked, and the sheet kept the place from the canvas there:
  /// each stroke on it was seen in the app's frames (read, 2027-01-01).
  bool _isUncut(Offset at) {
    RenderObject inside = this;
    for (var over = parent; over != null; over = over.parent) {
      final cut = over.describeApproximatePaintClip(inside);
      if (cut != null &&
          !MatrixUtils.transformRect(
            over.getTransformTo(null),
            cut,
          ).contains(at)) {
        return false;
      }
      inside = over;
    }
    return true;
  }

  /// The pen went to another picture ([_ThePensPlace]): this one's is seen in
  /// the app's frames again, and the place is that one's.
  void _leavesThePlace() {
    _letGoOfTheStill();
    if (attached && _shownThrough.texture?.shownBeneath != null) {
      markNeedsPaint();
    }
  }

  /// The place beneath the window is this box's to go to: painted again as it
  /// is, which begins its rest ([_goesBeneathOnceItRests]).
  void _comesToTheApp() => _showWhatIsUp();

  /// Whether a frame drawn now is the one up drawn again where it is seen:
  /// the same cut, at the same frame, through the same view — and seen
  /// beneath the window already, or a step of what is in the hand. Or it is
  /// drawn for the box at rest ([_goesBeneathOnceItRests]): a frame that a
  /// pan moved and drew nothing for among them
  /// ([_servedByTheFrameDrawnLast]).
  ///
  /// 🚨WHAT MOVES THE VIEW, OR THE PLAYHEAD, GOES UP IN THE APP'S FRAMES:
  /// what Flutter draws over the canvas moves with those, and nothing times
  /// the two together. A step of what is in the hand moves neither, and at
  /// rest nothing does: the first drawn after the view came to rest is the
  /// first seen there, and each after it, till the view moves again.
  ///
  /// ⚠️THE ONE PLACE THAT SAYS SO (관제 2026-12-22, card the-under-window-
  /// canvas-loses-its-switch-in-1-0-3, 유저 「일부 남는단게 별로같은데
  /// 해결못해?」): a canvas always seen beneath the window is this rule gone.
  bool _isTheOneUpAgain(ScreenTexture texture, (int, int) corner) {
    if (!texture.showsAFrame) {
      return false;
    }
    final now = _drawnFor(corner);
    return _restsFor == now ||
        texture.shownFor == now &&
            (texture.shownBeneath != null || _view._showsAStep);
  }

  /// A frame the GPU finished is up on the texture: painted again to show
  /// it ([EngineScreenTexture.standing]).
  void _showWhatIsUp() {
    if (attached) {
      super.markNeedsPaint();
    }
  }

  EngineFramePicture? _shown;
  StackedFrame? _asItStands;
  StagePlane? _floor;
  late CutId _cut;
  late CanvasViewport _viewport;

  /// [_FrameScreen.panelsView]: the panel's own view where the box's is
  /// not — seen through a camera, or laid on a panel's paper.
  CanvasViewport? _panelsViewApart;

  /// The panel's own view: the box's where it is the panel's.
  CanvasViewport get _panelsView => _panelsViewApart ?? _viewport;
  PictureLanding _landing = PictureLanding.fitted;
  double _devicePixelRatio = 1;
  Listenable? _repaint;

  /// What is shown over the frame ([FramePictureView.over]), bottom to top.
  List<_Over> _overs = const [];

  /// [FramePictureView.overBeneath].
  OverBeneath? _overBeneath;

  /// What the frame is laid with ([FramePictureView.around]).
  List<ScreenStackPart> Function(StackedScreen picture)? _around;

  /// [FramePictureView.print], and the raster it is shown through.
  ShownAsAPrint? _print;
  final _PrintsRaster _raster = _PrintsRaster();

  @visibleForTesting
  EngineStackScreen? get printsRaster => _raster.screen;

  void takeFrom(_FrameScreen screen) {
    _takeTheRows(screen);
    final changed = _takeTheOvers(screen.over) || _isDrawnOtherwise(screen);
    final moved =
        !identical(screen.viewport, _viewportOrNull) ||
        screen.landing != _landing;
    final another = screen.overBeneath?.says != _overBeneath?.says;
    _overBeneath = screen.overBeneath;
    final shifted = screen.panel != _panel;
    final placed = screen.placedOnPanel != _placedOnPanel;
    if (screen.devicePixelRatio != _devicePixelRatio) {
      markNeedsLayout();
    }
    if (shifted || placed) {
      // Taken for where it stood. A window gone to a screen of other pixels
      // has the paper itself painted anew, which tells it.
      _letGoOfTheStill();
    }
    _shown = screen.shown;
    _around = screen.around;
    _print = screen.print;
    _asItStands = screen.asItStands;
    _floor = screen.floor;
    _viewportOrNull = screen.viewport;
    _cut = screen.cut;
    _viewport = screen.viewport;
    _panelsViewApart = screen.panelsView;
    _landing = screen.landing;
    _devicePixelRatio = screen.devicePixelRatio;
    _panel = screen.panel;
    _placedOnPanel = screen.placedOnPanel;
    _takeTheOverlays(screen.overlays);
    _takeTheStand(screen.stood);
    _takeThePaper(screen.paper);
    _together = screen.together;
    _seen.leftUp = screen.leftUp;
    // Where the panel lies over a window moves what it holds, not what is
    // drawn on it: a texture to hold that, and a frame where the one drawn
    // last does not.
    if (shifted && hasSize) {
      _wantAsHeld();
    }
    // 🚨A picture beneath the window is given what lies over it, or another,
    // by one of the app's own frames between: laid there where the one up is
    // seen, it would be seen by the compositor's next frame, over what the
    // app has drawn of it still.
    if (changed ||
        (another &&
            (_shownThrough.texture?.wasLastDrawnToBeBeneath ?? false)) ||
        ((moved || shifted) && !_servedByTheFrameDrawnLast)) {
      markNeedsPaint();
    } else if (moved || placed || another) {
      // The view alone, and the frame drawn last serves it yet — or the box
      // laid elsewhere on the paper: painted to move what is up with it,
      // nothing drawn ([_standsMovedBy]). Or what lies over it beneath the
      // window, which it does not hold: its rest begins anew.
      super.markNeedsPaint();
    }
    if (attached) {
      rebindListener(_repaint, screen.repaint, _drawAgain);
    }
    _repaint = screen.repaint;
  }

  /// Whether [screen] says otherwise what is drawn, wherever it is seen.
  bool _isDrawnOtherwise(_FrameScreen screen) =>
      !identical(screen.around, _around) ||
      !identical(screen.shown, _shown) ||
      !identical(screen.asItStands, _asItStands) ||
      screen.print != _print ||
      screen.floor != _floor ||
      screen.devicePixelRatio != _devicePixelRatio;

  /// Takes [overlays] for the clock of what is drawn over the canvas.
  void _takeTheOverlays(PictureUpView? overlays) {
    if (identical(overlays, _overlays)) {
      return;
    }
    if (attached) {
      _overlays?.letGoOf(this);
      overlays?.carriedBy(this);
      rebindListener(_overlays?.ants, overlays?.ants, _antsMoved);
    }
    _overlays = overlays;
  }

  void _takeTheRows(_FrameScreen screen) {
    final (was, now) = (_rowsStoodOn, screen.rowsStoodOn);
    _rowsStoodOn = now;
    if (was != null && now != null && !_shownAlike(was, now)) {
      _rowsAreShownOtherwise = true;
    }
  }

  /// Whether [now] are the rows [was] were, each with its eye and as strong
  /// as it lay.
  static bool _shownAlike(List<film.Layer> was, List<film.Layer> now) {
    if (identical(was, now)) {
      return true;
    }
    if (was.length != now.length) {
      return false;
    }
    for (final (index, row) in now.indexed) {
      final before = was[index];
      if (before.id != row.id ||
          before.isVisible != row.isVisible ||
          before.opacity != row.opacity) {
        return false;
      }
    }
    return true;
  }

  /// Takes [stood] for where the playhead stands for the frame handed —
  /// telling the canvas, where the frame up may be its picture already:
  /// nothing is drawn for it then ([CanvasFrameScreen.isOnItsWay]).
  void _takeTheStand(CanvasStand? stood) {
    if (!identical(stood?.stand, _stood?.stand)) {
      _paintedForIt = false;
    }
    if (attached && !identical(stood?.canvas, _stood?.canvas)) {
      _stood?.canvas.letGoOf(this);
      stood?.canvas.shownOn(this);
    }
    final restsAnew = stood != null && !stood.carried && stood != _stood;
    _stood = stood;
    stood?.canvas.moved();
    if (restsAnew && (_shownThrough.texture?.mayGoBeneath ?? false)) {
      // Its rest begins at a paint, and a stand whose picture is the one up
      // asks for none: the next frame of a drawing held.
      _showWhatIsUp();
    }
  }

  CanvasViewport? _viewportOrNull;

  /// Where the panel lies over this box, where it is a cel's window's
  /// ([_FrameScreen.panel]).
  Rect? _panel;

  @override
  bool get isRepaintBoundary => true;

  @override
  bool get alwaysNeedsCompositing => true;

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  /// Takes [overs] for what is shown over the frame: whether they are
  /// others — asked anew at each build, a show drawing only what changed
  /// of them ([EngineStackScreen.showStack]).
  bool _takeTheOvers(List<_Over> overs) {
    if (identical(overs, _overs) || _laySame(overs, _overs)) {
      return false;
    }
    _hearTheGuests(of: _overs, hear: false);
    _overs = overs;
    _hearTheGuests(of: _overs, hear: attached);
    return true;
  }

  /// Whether [one] and [other] are the same parts laid in the same order: a
  /// guest is not told apart from another.
  static bool _laySame(List<_Over> one, List<_Over> other) =>
      one.length == other.length &&
      one.indexed.every(
        (at) => switch ((at.$2, other[at.$1])) {
          (_OverParts(:final parts), _OverParts(parts: final were)) =>
            identical(parts, were),
          _ => false,
        },
      );

  /// Whether the guests of [of] ask this box to paint as their pictures
  /// change ([_GuestSlot.host]): while it is attached.
  void _hearTheGuests({required List<_Over> of, required bool hear}) {
    for (final over in of) {
      if (over case _OverGuest(:final slots)) {
        for (final slot in slots) {
          if (hear) {
            slot.host = markNeedsPaint;
          } else if (slot.host == markNeedsPaint) {
            slot.host = null;
          }
        }
      }
    }
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _hearTheGuests(of: _overs, hear: true);
    _repaint?.addListener(_drawAgain);
    _paper?.addListener(_thePaperChanged);
    BeneathTheWindow.probe = probePlace;
    _ThePensPlace.comes(this);
    appEngineGetsReady.addListener(markNeedsPaint);
    _overlays?.carriedBy(this);
    _overlays?.ants.addListener(_antsMoved);
    _stood?.canvas.shownOn(this);
    _shownThrough.start();
    // A box put back — moved under another parent, laid out with the
    // constraints it had — is not resized, and asks for its texture here
    // (frame-timing-overlay-hides-the-canvas): the grid's slots' law
    // (`_RenderGridScreenSlot.attach`). A box come anew has nothing wanted
    // yet, and asks as it is sized ([performResize]).
    if (hasSize) {
      _takeWhatIsLeftUp();
    }
    unawaited(_shownThrough.open());
  }

  @override
  void detach() {
    _hearTheGuests(of: _overs, hear: false);
    _repaint?.removeListener(_drawAgain);
    _paper?.removeListener(_thePaperChanged);
    _letGoOfTheStill();
    _raster.free();
    _laidBeneath = null;
    _tellTheStrokes();
    _ThePensPlace.goes(this);
    appEngineGetsReady.removeListener(markNeedsPaint);
    _breath?.cancel();
    _overlays?.letGoOf(this);
    _overlays?.ants.removeListener(_antsMoved);
    _stood?.canvas.letGoOf(this);
    _seen.leaveWhatIsUp();
    probePlace('detach $probeName');
    super.detach();
  }

  @override
  void performResize() {
    super.performResize();
    _wantAsHeld();
  }

  /// Asks for a texture as big as what the box holds wants
  /// ([_ScreenHolds.wanted]) — the one the box before it left up, where it
  /// is that ([_takeWhatIsLeftUp]): a box come anew is sized in the frame
  /// the one it takes the place of was taken off, after it.
  void _wantAsHeld() {
    _shownThrough.wanted = _holds.wanted;
    _takeWhatIsLeftUp();
    unawaited(_shownThrough.open());
  }

  /// What of this box its frames hold: the box whole where it is the
  /// panel's ([_holdsWhole]), and where it is a cel's window, what the
  /// panel over it takes in ([_holdsOver]).
  _ScreenHolds get _holds {
    final sides = _sidesInDevicePixels;
    final panel = _panel;
    if (panel == null) {
      return _holdsWhole(sides);
    }
    final ratio = _devicePixelRatio;
    return _holdsOver(
      sides,
      Rect.fromLTRB(
        panel.left * ratio,
        panel.top * ratio,
        panel.right * ratio,
        panel.bottom * ratio,
      ),
    );
  }

  /// This box's sides, in whole device pixels.
  (int, int) get _sidesInDevicePixels => (
    (size.width * _devicePixelRatio).ceil(),
    (size.height * _devicePixelRatio).ceil(),
  );

  /// The texel of [texture] this box's corner stands on: what the texture
  /// spares of what the box holds ([_holds]), half to either side
  /// ([EngineScreenTexture.windowOf]).
  (int, int) _cornerOn(ScreenTexture texture) {
    final window = EngineScreenTexture.windowOf(texture, _holds.rect);
    return (-window.left.toInt(), -window.top.toInt());
  }

  /// The texels what this box holds lies on with its margin to spare on
  /// every side ([_holds]), its corner on the texel [corner] —
  /// [left, top, right, bottom), past the texture where it reaches past it
  /// (the screen takes what lies within, `EngineStackScreen.show`): what a
  /// frame through another camera draws, the rest of its texture drawn by
  /// the first through this one panned, and what the frame drawn last must
  /// hold for a pan it serves ([_servedByTheFrameDrawnLast]).
  (int, int, int, int) _holdingOn((int, int) corner) {
    final (:rect, :margin, wanted: _) = _holds;
    final (cornerX, cornerY) = corner;
    return (
      (rect.left - margin).floor() + cornerX,
      (rect.top - margin).floor() + cornerY,
      (rect.right + margin).ceil() + cornerX,
      (rect.bottom + margin).ceil() + cornerY,
    );
  }

  /// 🚨A PAN THE FRAME DRAWN LAST STILL SERVES DRAWS NOTHING: the frame up
  /// is moved with the view ([_standingFrom]) and the engine is asked for
  /// no other — 「거기서 더 가볍게」 (유저 2026-11-15), the frame grid's law
  /// (관제 2026-11-09 08:07 F: 「픽셀 스크롤은 레이어째 따라가니 다시 깔지
  /// 않고」). Whether the frame drawn last — up, or still on the GPU
  /// ([ScreenTexture.drawnLastFor]) — serves the view as it stands: drawn
  /// through this view a whole number of device pixels of pan away, and
  /// what the box holds still within what its target holds of it
  /// ([EngineStackScreen.heldIn] — all of the texture, but after a frame
  /// through another camera, which draws what the box holds alone
  /// ([_holdingOn]), and the frames through this one after it till a pan
  /// draws the rest), its margin to spare on every side.
  /// ↩️Every step of a pan asked the engine for a frame, a body on its
  /// thread behind whatever else it had been handed.
  ///
  /// ⚠️A view turned pans by parts of a pixel
  /// ([renderSnappedViewport] snaps none of it): moved by the whole pixels
  /// nearest, the frame up would stand that part off what is drawn over it
  /// for as long as nothing else drew it — so it is drawn at every step,
  /// as it was.
  ///
  /// The ground that frame was laid over ([_DrawnFor]'s `over`) is not
  /// asked here: planes of another colour or place are a change of the
  /// box's, drawn whatever the pan ([takeFrom]) — and a frame asked for
  /// while one is being drawn is drawn once that one is up
  /// ([ScreenTexture.present]). 🔬2026-12-01: a check of it here turned
  /// off, every pin of the lane stood.
  bool get _servedByTheFrameDrawnLast {
    final texture = _shownThrough.texture;
    final drawnFor = texture?.drawnLastFor;
    final held = EngineStackScreen.heldIn(texture?.drawnLastKept);
    if (texture == null || drawnFor is! _DrawnFor || held == null) {
      return false;
    }
    final (
      :viewport,
      corner: (cornerX, cornerY),
      cut: _,
      stand: _,
      :panel,
      :laidAt,
      overBeneath: _,
      // Moves as the ink over it does.
      paper: _,
      :print,
      devicePixelRatio: drawnAt,
    ) = drawnFor;
    final ratio = _devicePixelRatio;
    if (drawnAt != ratio || print != _print) {
      return false;
    }
    final now = landedViewport(_viewport, ratio, _landing);
    if (viewport.copyWith(panX: now.panX, panY: now.panY) != now) {
      return false;
    }
    final (pannedX, pannedY) = (
      (now.panX - viewport.panX) * ratio,
      (now.panY - viewport.panY) * ratio,
    );
    final (movedX, movedY) = (pannedX.roundToDouble(), pannedY.roundToDouble());
    // A float's worth off a whole pixel is the snap's own arithmetic.
    if ((pannedX - movedX).abs() > 1e-6 || (pannedY - movedY).abs() > 1e-6) {
      return false;
    }
    // Seen through a camera, the frame up stands moved by the panel's own
    // pan ([_panStood]): a move of the camera's it serves none of.
    final panelsPan = panSince(
      panel,
      _panelsView,
      ratio,
      landing: PictureLanding.fitted,
    );
    if (laidAt == null &&
        _panelsViewApart != null &&
        panelsPan != (movedX, movedY)) {
      return false;
    }
    final (:rect, :margin, wanted: _) = _holds;
    final (left, top) = (movedX - cornerX, movedY - cornerY);
    final (heldLeft, heldTop, heldRight, heldBottom) = held;
    return left + heldLeft <= rect.left - margin &&
        top + heldTop <= rect.top - margin &&
        left + heldRight >= rect.right + margin &&
        top + heldBottom >= rect.bottom + margin;
  }

  /// What a frame drawn now, the view's corner on the texel [corner], is
  /// drawn for.
  _DrawnFor _drawnFor((int, int) corner, {Object? stand}) => (
    cut: _cut,
    stand: stand ?? _stood?.stand,
    viewport: landedViewport(_viewport, _devicePixelRatio, _landing),
    panel: landedViewport(
      _panelsView,
      _devicePixelRatio,
      PictureLanding.fitted,
    ),
    corner: corner,
    laidAt: _laidAt,
    overBeneath: _overBeneath?.says,
    paper: _stillNow,
    print: _print,
    devicePixelRatio: _devicePixelRatio,
  );

  /// Where the view of a panel's paper lays this box
  /// ([_FrameScreen.placedOnPanel]).
  Offset? _placedOnPanel;

  /// Where this box lies on the panel, where the view of the panel's paper
  /// lays it ([_placedOnPanel]) — null where the box is the panel's.
  Rect? get _laidAt {
    final placed = _placedOnPanel;
    return placed == null ? null : placed & size;
  }

  /// The whole device pixels the frame up, drawn for [shownFor], stands
  /// moved by in this box: the pan it stands at ([_panStood]) — and where
  /// the box is a cel's window, the way the box has moved on the panel
  /// since, back.
  ///
  /// 🚨★★★A WINDOW'S FRAME UP STANDS WHERE IT WAS DRAWN ON THE PANEL (F-673,
  /// 유저 2026-12-09: 「캔버스 베이스패널에 그린 잉크가 패널 줌 조작할때마다
  /// 위치가 크게 흔들림」): a window's box is laid where the panel's view
  /// puts it, so a zoom moves and sizes the box at once, and the frame up
  /// — drawn for the view before, till the zoom's is up — moves back by as
  /// much: it stands with what was drawn with it, the page and the other
  /// windows, as the canvas's does ([_standingFrom]). A pan moves the box
  /// and the frame up with it, by the pan the panel's view moved.
  /// ↩️It stood at the box's corner: through a zoom, its window's ink shrank
  /// and grew about the window's top left for a frame or more — furthest
  /// off at the far corner of a window the whole paper's size.
  (double, double) _standsMovedBy(_DrawnFor shownFor) {
    final laidAt = shownFor.laidAt;
    final here = _laidAt;
    if (laidAt == null || here == null) {
      return _panStood(shownFor, _viewport);
    }
    final (panX, panY) = _panStood(shownFor, _panelsView);
    final ratio = _devicePixelRatio;
    return (
      panX + ((laidAt.left - here.left) * ratio).roundToDouble(),
      panY + ((laidAt.top - here.top) * ratio).roundToDouble(),
    );
  }

  /// Where the frame up on the screen stands, this box painting from
  /// [offset]: where it was drawn for ([_DrawnFor]) — its view's corner on
  /// the box's, and the pan it stands at away from there ([_panStood]).
  ///
  /// ⚠️A zoom, a turn or a flip since it was drawn moves it no further: it
  /// stands where it stood till the next is up. Moved with the view there,
  /// it would be shown stretched or turned by Flutter meanwhile.
  Offset _standingFrom(Offset offset, Object? shownFor) {
    if (shownFor is! _DrawnFor) {
      return offset;
    }
    final (cornerX, cornerY) = shownFor.corner;
    final (movedX, movedY) = _standsMovedBy(shownFor);
    return offset +
        Offset(movedX - cornerX, movedY - cornerY) / _devicePixelRatio;
  }

  bool get _drawsAnything =>
      !_heldForTheEngine &&
      _view._hasAFrame(_asItStands) &&
      _shownThrough.texture != null;

  /// The layer of this paint's frame, presented — or, where the frame waits
  /// for kernels still to be compiled ([FrameKernelsToCome]), of the frame
  /// the texture shows already, the box painted again once they are: the
  /// screen stays on the picture it showed, as it does for a plugin
  /// (🗣️I-132-Q34 a). Null where it has shown none; [refused] where the
  /// frame waits so.
  ({Layer? layer, bool refused}) _layerNow(Offset offset) {
    final texture = _shownThrough.texture!;
    final corner = _cornerOn(texture);
    try {
      final after = _goesAfterTheTimeline();
      _presentsAfter = false;
      if (!_isUpAlready(texture, corner)) {
        after
            ? _presentAfterTheScene()
            : _present(texture, corner, beneath: _beneathNow(texture, corner));
      }
      // After it is presented: a frame that failed, or is still being drawn,
      // stands as it stood.
      final layer = EngineScreenTexture.layerOf(texture, _placeAt(offset));
      // Up already, on a screen that shows a frame as soon as it is drawn.
      _tellTheOverlays();
      return (layer: layer, refused: false);
    } on FrameKernelsToCome catch (wait) {
      _paintOnceCompiled(wait.compiled);
      return (layer: _shownThrough.standing(_placeAt(offset)), refused: true);
    }
  }

  /// The rows of the cut stood on, as this box was handed them last
  /// ([_FrameScreen.rowsStoodOn]).
  List<film.Layer>? _rowsStoodOn;

  /// Whether they are other rows than a paint drew last, or shown another
  /// way: another cut's, one more or less or moved, an eye, an opacity.
  ///
  /// ⛔Not the first it stands on: that picture takes another's place, or an
  /// empty one, and goes up in the paint it is handed in. ↩️It went after the
  /// timeline's too, and a canvas that waited for its plug-ins, or took the
  /// place of the picture of its cut, stood without it for a frame (맥,
  /// 2027-01-01).
  bool _rowsAreShownOtherwise = false;

  /// 🚨THE PICTURE OF OTHER ROWS GOES TO THE GPU AFTER THE TIMELINE'S: a
  /// solo, an eye, a row more, another cut lays the whole picture anew, and
  /// the timeline's rows in the same frame of the app's. Those are laid as
  /// that frame's scene is built (`_RenderGridScreen._layAt`), after every
  /// paint — behind this picture on the GPU, so the app's thread waited all
  /// it may for them and then drew them itself.
  ///
  /// 🔬Card a-solos-composite-takes-the-most-of-it (Surface Pro 11,
  /// 2026-12-31): with a heavy picture under the playhead the rows were up in
  /// their frame at none of 40 solos, with a light one at all 40 — 42–46 ms
  /// and 23–24 of the app's thread a solo, the picture seen beneath the
  /// window or not. Card a-frames-build-takes-a-fifth-of-a-second-under-the-
  /// hand (main PC, the same day): at 23 of 23 cuts changed to, 4 ms of the
  /// wait and 2 of the rows drawn, of 30.
  ///
  /// ⛔NOTHING ELSE WAITS: a stroke in hand and the frame its pen lifts in, a
  /// move of the playhead over the same rows and a run's frame go as they are
  /// painted. Named by what does wait, so that a road nobody thought of keeps
  /// that order (브러시/렌더링, 2026-12-31).
  bool _goesAfterTheTimeline() {
    final otherwise = _rowsAreShownOtherwise;
    _rowsAreShownOtherwise = false;
    return otherwise && !_view._holdsAStroke;
  }

  /// Whether this paint's frame is to be presented once the app's is built
  /// ([_presentAfterTheScene]).
  bool _presentsAfter = false;

  /// This box's frame presented once the scene of the app's frame painted now
  /// is built: what is up stands in it, as in any paint a frame is asked in
  /// ([ScreenTexture.present]).
  void _presentAfterTheScene() {
    _presentsAfter = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!_presentsAfter) {
        return;
      }
      _presentsAfter = false;
      // None on a box taken off meanwhile ([detach]).
      final texture = _shownThrough.texture;
      if (texture == null || !_drawsAnything) {
        return;
      }
      final corner = _cornerOn(texture);
      try {
        _present(texture, corner, beneath: _beneathNow(texture, corner));
      } on FrameKernelsToCome {
        // The next paint asks, and stands on what is up ([_layerNow]).
        markNeedsPaint();
        return;
      }
      if (!texture.comesUp) {
        // As it was drawn, which tells nobody.
        _isUp(behind: false);
      }
    });
  }

  /// This box's frame as it is drawn now presented on [texture], its view's
  /// corner on the texel [corner], to be seen [beneath] the window where
  /// that is named ([ScreenTexture.present]).
  void _present(
    ScreenTexture texture,
    (int, int) corner, {
    required PlaceBeneath? beneath,
  }) {
    // Read before the frame is presented: its draw is the frame begun last
    // from there on.
    final last = texture.drawnOnLast;
    try {
      texture.present(
        (next) => _showOn(
          next,
          (texture.width, texture.height),
          _onTheTexture(texture, corner, last: last),
          beneath: beneath != null,
        ),
        drawnFor: _drawnFor(corner),
        upTogether: _together?.joined,
        beneath: beneath,
        goesAhead: _together?.goesAhead,
      );
    } on CelUnreadableNow catch (unread, stack) {
      // 🚨As the engine's own refusal of a frame is, which the texture
      // hears itself: what is up stands, and the paint goes on. ↩️It went
      // out of the paint, and the box it was painting stayed unpainted —
      // of a park held this moment from 12-18, and of a picture kept
      // nowhere from the day that said its cel (found 12-24, card
      // a-cel-pasted-into-another-project-loses-its-picture-once-its-
      // source-closes).
      _report(
        (unread, stack),
        'drawing a frame as it stands',
        // Of no frame: what would not read is a cel, which it names itself.
        of: null,
      );
    }
  }

  /// 🚨THE PICTURE A MOVE GOES TO IS DRAWN AS THE HAND ASKS FOR IT, and the
  /// playhead lands as the GPU is through with it (`StandsWithItsPicture`):
  /// the one frame of the app's that moves the playhead shows it.
  ///
  /// 🔬Card a-jumped-to-frame-reaches-the-canvas-90-ms-after-the-hand (main
  /// PC, S5_BA cut 352, 2026-12-28), a frame far off whose picture was there,
  /// hand → raster end, p50: 21–26 ms, 13 drawn ahead. ↩️It was drawn in the
  /// paint of the frame that landed, beside what Flutter drew of the app, and
  /// up a frame of the app's after the GPU was through with it.
  ///
  /// Drawn with what each view laid with it would show of that frame
  /// ([_FrameFeed._wouldShowAt]) and all else that lies over this one, the
  /// frame put up as the playhead lands ([_putUpAhead]).
  /// ⛔Not where something is told of the frame shown alone ([ShownParts], a
  /// fade): it is another at each frame, and the playhead would wait for a
  /// picture of none. Nor through a camera, which looks elsewhere at each.
  ///
  /// ⛔Nor waited for where the screen draws another frame still: 🔬all 48
  /// moves to frames that had to be made were drawn ahead by that, not 33,
  /// and the slowest took as long (p90 50 and 52 ms, main PC, 2026-12-29) —
  /// it is the GPU they wait for, before the playhead lands or after.
  @override
  Future<PutUpFor>? drawAhead(DemandedPicture frame) {
    final texture = _shownThrough.texture;
    final shown = _shownAt(frame);
    if (texture == null || shown == null) {
      return null;
    }
    texture.letGoOfAhead();
    final corner = _cornerOn(texture);
    final last = texture.drawnOnLast;
    final whole = Completer<void>();
    try {
      // A drawing held shows one picture at each of its frames.
      if (last != null && _isShownOn(last, texture, corner, ahead: shown)) {
        return null;
      }
      if (!texture.drawAhead(
        (next) => _showOn(
          next,
          (texture.width, texture.height),
          _onTheTexture(texture, corner, last: last),
          ahead: shown,
        ),
        drawnFor: _drawnFor(corner),
        whole: whole.complete,
      )) {
        return null;
      }
    } on FrameKernelsToCome {
      // The paint that lands waits for them ([_layerNow]).
      return null;
    } on CelUnreadableNow {
      // The paint that lands says so ([_present]).
      return null;
    } on StateError {
      // As above.
      return null;
    }
    return whole.isCompleted
        ? null
        : whole.future.then((_) => (stand) => _putUpAhead(frame, stand));
  }

  /// The screens the views laid here would show of [frame], another of this
  /// box's cut — null where one of them is not there, or this box can show
  /// none ahead ([drawAhead]).
  Map<_FrameFeed, EngineStackScreen?>? _shownAt(DemandedPicture frame) {
    if (!attached ||
        !hasSize ||
        !_drawsAnything ||
        !_seen.ownUp ||
        _overlays == null ||
        frame.cut.id != _cut ||
        _overs.any((over) => over is _OverParts)) {
      return null;
    }
    final shown = <_FrameFeed, EngineStackScreen?>{};
    for (final feed in _feedsLaid) {
      final (:there, :screen) = feed._wouldShowAt(frame);
      if (!there) {
        return null;
      }
      shown[feed] = screen;
    }
    return shown;
  }

  /// Puts the frame drawn ahead up as [frame]'s, the playhead standing
  /// [stand] for it by now — where it is what this box would show of it
  /// still. Between the app's frames, as every frame goes up ([_isUp]): the
  /// playhead is told in time to be drawn in the one that shows it.
  void _putUpAhead(DemandedPicture frame, Object stand) {
    final texture = _shownThrough.texture;
    final (on, shown) = (texture?.aheadOn, _shownAt(frame));
    if (texture == null || on == null || shown == null) {
      return;
    }
    final corner = _cornerOn(texture);
    try {
      if (_isShownOn(on, texture, corner, ahead: shown) &&
          texture.putUpAhead(standingFor: _drawnFor(corner, stand: stand))) {
        _upAhead = on;
        _isUp(behind: false);
      }
    } on CelUnreadableNow {
      // Drawn as any other, which says so ([_present]).
    } finally {
      texture.letGoOfAhead();
    }
  }

  /// What the frame put up last ([_putUpAhead]) is on, till a paint has asked
  /// whether it is its own.
  GpuSurface? _upAhead;

  /// Whether the frame up, drawn ahead, is what this paint would draw.
  ///
  /// ⚠️A frame ahead the GPU still draws is held on to: this paint is of the
  /// frame stood on yet — a row's eye turned off, say —, and the playhead
  /// waits for that one. ↩️Let go of here, it was waited for all the same and
  /// its frame drawn again after (main PC, 2026-12-29: of 48 moves to frames
  /// that had to be made, 25 went up as drawn ahead). One the GPU is through
  /// with that nobody put up is let go of.
  bool _isUpAlready(ScreenTexture texture, (int, int) corner) {
    if (texture.aheadOn != null) {
      texture.letGoOfAhead();
    }
    final up = _upAhead;
    _upAhead = null;
    try {
      return up != null &&
          identical(up, texture.drawnOnLast) &&
          _isShownOn(up, texture, corner);
    } on CelUnreadableNow {
      // Drawn as any other, which says so ([_present]).
      return false;
    }
  }

  /// Whether [target], one of [texture]'s, shows what this box would draw
  /// now — or, [ahead], of the frame gone to ([drawAhead]).
  bool _isShownOn(
    GpuSurface target,
    ScreenTexture texture,
    (int, int) corner, {
    Map<_FrameFeed, EngineStackScreen?>? ahead,
  }) => EngineStackScreen.isShownOn(
    _laid(_viewport, _landing, ahead: ahead),
    target,
    (texture.width, texture.height),
    (
      devicePixelRatio: _devicePixelRatio,
      corner: corner,
      holding: _holdingOn(corner),
    ),
  );

  /// How this box lays its frame on [texture], its view's corner on the
  /// texel [corner] ([_OnTheTexture]).
  _OnTheTexture _onTheTexture(
    ScreenTexture texture,
    (int, int) corner, {
    required GpuSurface? last,
  }) => (
    viewport: _viewport,
    devicePixelRatio: _devicePixelRatio,
    landing: _landing,
    corner: corner,
    holding: _holdingOn(corner),
    last: last,
    // A print is drawn by the walk over its raster's tiles, as it was made.
    sheetsOn: _print == null ? texture.sheetsOn : null,
  );

  /// The frame as it is drawn now onto [target] of [size] texels, laid [on]
  /// it, with what is shown over it ([FramePictureView.over]) — each
  /// guest's picture as its view draws it now ([ShownGuest]) — as one
  /// picture ([EngineStackScreen.showStack]) — or another frame, the screens
  /// [ahead] names shown in the views' own places ([drawAhead]).
  void _showOn(
    GpuSurface target,
    (int, int) size,
    _OnTheTexture on, {
    bool beneath = false,
    Map<_FrameFeed, EngineStackScreen?>? ahead,
  }) => EngineStackScreen.showStack(
    _laid(on.viewport, on.landing, beneath: beneath, ahead: ahead),
    target,
    size,
    devicePixelRatio: on.devicePixelRatio,
    corner: on.corner,
    holding: on.holding,
    last: on.last,
    sheetsOn: on.sheetsOn,
    ants: beneath ? _antsOver(on) : null,
  );

  /// The ants over the frame laid [on] a texture seen beneath the window:
  /// where the app's own drawing of them lies, through the view the picture
  /// stands at ([PictureUpView.standing]).
  AntsOver? _antsOver(_OnTheTexture on) => switch (_overlays?.ants) {
    null => null,
    AntsInThePicture(:final all, :final phase) => AntsOver(
      all,
      view: landedViewport(on.viewport, on.devicePixelRatio, on.landing),
      phase: phase,
    ),
  };

  /// What this box lays on its texture, through [viewport] and as [landing]
  /// says, bottom to top ([_showOn]) — to be seen [beneath] the window or by
  /// Flutter.
  List<ScreenStackPart> _laid(
    CanvasViewport viewport,
    PictureLanding landing, {
    bool beneath = false,
    Map<_FrameFeed, EngineStackScreen?>? ahead,
  }) {
    final guests = [
      for (final over in _overs)
        if (over case _OverGuest(:final slots))
          for (final slot in slots) ?slot.guest,
    ];
    if (ahead == null) {
      for (final guest in guests) {
        guest._view._catchUp();
      }
    }
    final canvas = StackedScreen(
      ahead?[_view] ?? _view._screenToShow(_asItStands),
      viewport: viewport,
      landing: landing,
    );
    return [
      if (_isTheCanvasItself)
        StackedFloor(stackPaintOfPlane(_floor!)!)
      else
        ?_stillNow?.under(_devicePixelRatio),
      ...switch (_print) {
        final print? => [
          print._floor,
          _raster.of(canvas, print, devicePixelRatio: _devicePixelRatio),
        ],
        null => _around?.call(canvas) ?? [canvas],
      },
      for (final over in _overs)
        ...switch (over) {
          _OverParts(:final parts) => parts,
          _OverGuest(:final slots, :final around) => around(
            slots.first.guest?._picture(ahead),
            [for (final rider in slots.skip(1)) rider.guest?._picture(ahead)],
          ),
        },
      if (beneath) ...?_overBeneath?.parts,
    ];
  }

  /// Where this box, painted at [offset], lays the frame up on its texture.
  FramePlace _placeAt(Offset offset) => (
    from: (shownFor) => _standingFrom(offset, shownFor),
    devicePixelRatio: _devicePixelRatio,
    laidOver: _laidOver,
  );

  /// What feeds the frames laid on this screen: its own view, and each
  /// guest's over it.
  Iterable<_FrameFeed> get _feedsLaid sync* {
    yield _view;
    for (final over in _overs) {
      if (over case _OverGuest(:final slots)) {
        for (final _GuestSlot(:guest) in slots) {
          if (guest != null) {
            yield guest._view;
          }
        }
      }
    }
  }

  /// Each frame laid on this screen, told the playhead trace with the
  /// screen's frame asked and its frame up ([PlayheadTrace.screenPainted])
  /// — nothing gathered for it while the trace hears no screen: a run
  /// passes here every frame, and with the debug window down a paint
  /// would make what it tells only to have it turned away.
  void _tellTheTrace() {
    if (!PlayheadTrace.windowUp) {
      return;
    }
    final texture = _shownThrough.texture;
    for (final view in _feedsLaid) {
      PlayheadTrace.screenPainted(
        texture,
        handed: view._handed,
        asked: texture?.askedLast,
        up: texture?.shownAsked,
      );
    }
  }

  /// Caught up with before it is shown: what this frame's paint moves is
  /// what this frame shows.
  @override
  void paint(PaintingContext context, Offset offset) {
    _view._catchUp();
    final drawAsked = _drawAsked;
    _drawAsked = false;
    final (:layer, :refused) = !_drawsAnything
        ? (layer: null, refused: false)
        : drawAsked
        ? _layerNow(offset)
        : (layer: _shownThrough.standing(_placeAt(offset)), refused: false);
    for (final view in _feedsLaid) {
      view._waitsAtPaint(refused: refused);
    }
    _paintedForIt = true;
    if (drawAsked) {
      _refused = refused;
    }
    _tellTheTrace();
    if (_seen.ownUp) {
      _letGoOfTheStandIn();
    }
    final up = _seen.ownUp ? layer : _standingIn(offset) ?? layer;
    final shown = _isPaperForOtherPixels ? null : up;
    // The layer it lays says so ([_laidOver]).
    _laidBeneath = null;
    _tellTheStrokes();
    if (_overlays != null) {
      _together?.mayLay(this, aHole: shown is SeenThroughAHole);
    }
    if (_seen.ownUp && shown != null) {
      _looksThroughTheWindow();
      _goesBeneathOnceItRests();
    }
    if (shown == null) {
      return;
    }
    // Live between what a still region holds: no image can vouch for a
    // texture, and the conte's picture stands in a dock.
    context.pushLayer(TickSceneLayer(size: size, alwaysLive: true), (
      context,
      offset,
    ) {
      context.pushClipRect(
        true,
        offset,
        _boxShown,
        (context, _) => context.addLayer(shown),
      );
    }, offset);
  }

  /// What the frame shown is cut to: the box — or, where a window's frame up
  /// stands where it was drawn ([_standsMovedBy]), the box it was drawn in,
  /// there: through a zoom out, all of it shows, past the box laid for the
  /// view since.
  Rect get _boxShown {
    final shownFor = _shownFor();
    final laidAt = shownFor?.laidAt;
    if (shownFor == null || laidAt == null) {
      return Offset.zero & size;
    }
    final (x, y) = _standsMovedBy(shownFor);
    return Offset(x, y) / _devicePixelRatio & laidAt.size;
  }
}

/// What a view shows over its own frame on its screen
/// ([FramePictureView.over]), bottom to top.
///
/// 🗣️유저 (card a-cut-change-remounts-every-timeline-row-Q2): 「한 화면에
/// 섞어 그린다(근본)」 — what lies over a frame is mixed into the one picture
/// its texture shows ([EngineStackScreen.showStack]), each cut from its one
/// kept picture, as an export mixes them. ↩️The editing canvas's O.L
/// partner was a view of its own over it, opening a texture a panel's size
/// as the playhead came into the O.L and freeing it as it left (🔬198 MB at
/// 4608 × 3584 — the step the Surface measured heavy).
sealed class ShownOver {
  const ShownOver();
}

/// [parts] laid over a frame where it is seen beneath the window
/// ([FramePictureView.overBeneath]), which [says] what they show of the
/// canvas, whatever view shows it: another where that is another.
final class OverBeneath {
  const OverBeneath(this.parts, {required this.says});

  final List<ScreenStackPart> parts;
  final Object says;
}

/// [parts] laid over what is under them — on the canvases their cameras
/// show.
final class ShownParts extends ShownOver {
  const ShownParts(this.parts);

  final List<ScreenStackPart> parts;
}

/// Another frame's picture, followed by [view] — a frame's picture view as
/// any, the picture it shows held, made and let go of by the one law every
/// view's is ([FramePictureView]) — and laid [around] what is laid with it.
/// [view] keeps no screen: its box paints nothing and opens no texture, and
/// its picture is shown on this view's.
final class ShownGuest extends ShownOver {
  const ShownGuest(this.view, {this.riders = const [], required this.around});

  final FramePictureView view;

  /// Views whose pictures are laid with [view]'s, in what is laid [around]
  /// it — each a guest as [view] is: what stands on a picture and is
  /// thinned, cut and veiled with it as one, a film's cut and its shot's
  /// name tags (`CanvasTrackStackView`, 🗣️F-651).
  final List<FramePictureView> riders;

  /// What is laid with the guest's picture — that picture where its view
  /// has a frame to show ([StackedScreen]), null where it has none yet —
  /// and with its [riders]' pictures, in their order, each the same.
  final List<ScreenStackPart> Function(
    StackedScreen? picture,
    List<StackedScreen?> riders,
  )
  around;
}

/// What a frame box shows over its frame ([_RenderFrameScreen._overs]).
sealed class _Over {
  const _Over();
}

final class _OverParts extends _Over {
  const _OverParts(this.parts);

  final List<ScreenStackPart> parts;
}

final class _OverGuest extends _Over {
  const _OverGuest(this.slots, this.around);

  /// The guest's view's slot, then its riders' ([ShownGuest.riders]).
  final List<_GuestSlot> slots;
  final List<ScreenStackPart> Function(
    StackedScreen? picture,
    List<StackedScreen?> riders,
  )
  around;
}

/// Where a guest's box stands for the screen it is shown on
/// ([ShownGuest]): the box, while one is attached, and what tells that
/// screen's box to paint.
final class _GuestSlot {
  _GuestSlot(this.key);

  /// The key of the view the slot is for ([ShownGuest.view]).
  final Key? key;

  _RenderGuestFrame? guest;

  /// The host box's paint, while it is attached.
  VoidCallback? host;

  /// The guest's picture, or what it stands for, changed.
  void changed() => host?.call();
}

/// The guests of a view's screen, each in its slot
/// ([FramePictureView.over]): what a [FramePictureView] under it reads to
/// stand as a guest.
class _GuestScope extends InheritedWidget {
  const _GuestScope({super.key, required this.slot, required super.child});

  final _GuestSlot slot;

  static _GuestSlot? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_GuestScope>()?.slot;

  @override
  bool updateShouldNotify(_GuestScope old) => !identical(old.slot, slot);
}

/// A guest's box ([ShownGuest]): it paints nothing and holds no texture —
/// what its view draws is shown on the host's screen.
class _GuestFrame extends LeafRenderObjectWidget {
  const _GuestFrame({
    required this.slot,
    required this.view,
    required this.asItStands,
    required this.viewport,
    required this.landing,
    required this.repaint,
  });

  final _GuestSlot slot;
  final _FrameFeed view;
  final StackedFrame? asItStands;
  final CanvasViewport viewport;
  final PictureLanding landing;
  final Listenable repaint;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderGuestFrame(slot, view)..takeFrom(this);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderGuestFrame).takeFrom(this);
}

class _RenderGuestFrame extends RenderBox {
  _RenderGuestFrame(this._slot, this._view);

  _GuestSlot _slot;
  final _FrameFeed _view;
  StackedFrame? _asItStands;
  late CanvasViewport _viewport;
  late PictureLanding _landing;
  Listenable? _repaint;

  void takeFrom(_GuestFrame frame) {
    if (!identical(frame.slot, _slot) && attached) {
      _repaint?.removeListener(_slot.changed);
      if (identical(_slot.guest, this)) {
        _slot.guest = null;
      }
      _slot.changed();
      frame.slot.guest = this;
      _repaint?.addListener(frame.slot.changed);
    }
    _slot = frame.slot;
    _asItStands = frame.asItStands;
    _viewport = frame.viewport;
    _landing = frame.landing;
    if (attached) {
      rebindListener(_repaint, frame.repaint, _slot.changed);
      _slot.changed();
    }
    _repaint = frame.repaint;
  }

  /// The picture the guest's view draws now — or the one [ahead] names —,
  /// through its camera: null where it has no frame to show.
  StackedScreen? _picture(Map<_FrameFeed, EngineStackScreen?>? ahead) {
    final screen = ahead != null
        ? ahead[_view]
        : _view._hasAFrame(_asItStands)
        ? _view._screenToShow(_asItStands)
        : null;
    return screen == null
        ? null
        : StackedScreen(screen, viewport: _viewport, landing: _landing);
  }

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _slot.guest = this;
    _repaint?.addListener(_slot.changed);
    _slot.changed();
  }

  @override
  void detach() {
    _repaint?.removeListener(_slot.changed);
    if (identical(_slot.guest, this)) {
      _slot.guest = null;
    }
    _slot.changed();
    super.detach();
  }
}

/// PROBE
void probePlace(String said) {
  if (!_RenderFrameScreen.probing) return;
  // ignore: avoid_print
  print('PROBE ${DateTime.now().millisecondsSinceEpoch - _RenderFrameScreen.probeT0} $said');
}
void probeFrames() {
  BeneathTheWindow.probe = probePlace;
  _RenderFrameScreen.probing = true;
}
