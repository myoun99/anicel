import 'package:flutter/material.dart';

import '../../core/convex_clip.dart' show convexContains, convexInset;
import '../../models/brush_frame_key.dart';
import '../../models/canvas_point.dart';
import '../../models/canvas_viewport.dart';
import '../../models/dirty_region.dart';
import '../../models/sheet_marks.dart';
import '../../models/sheet_paint_layer.dart';
import '../../services/canvas_selection_region.dart';
import '../../services/canvas_selection_shape.dart';
import '../../services/layer_pose_paint.dart'
    show
        LayerPlacement,
        canvasToArtwork,
        placementMatrix,
        placementViewportWrapMatrix;
import '../canvas/active_stroke_overlay.dart';
import '../sheet_painting.dart'
    show
        SheetDeviceGrid,
        SheetPictureOverInk,
        pictureCanvasViewport,
        pictureOutline,
        pictureShowsOnScreen,
        pictureShowsPasteboard;

/// A window the sheet's brush draws through: where it sits on the paper,
/// how the brush sees its surface, and which of that surface's pixels it
/// can show — for the sheet's own ink ([SheetInkWindow]) and for a picture
/// that draws into a cel ([SheetPictureWindow]) alike, so [SheetInkLayer]
/// asks nothing about which one it holds.
@immutable
sealed class SheetWindow {
  const SheetWindow({required this.id, required this.key, this.plane});

  /// WHICH of the panel's planes this window belongs to — the conte's cell
  /// or a picture's canvas. ⛔This layer never reads it: it hands the window
  /// back to [SheetInkLayer.sessionStateFor] and
  /// [SheetInkLayer.onStrokeCommitted], and the panel that made the window
  /// is the only thing that knows what its planes mean. A sheet with one
  /// plane (the timesheet, the envelope) leaves it null.
  final Object? plane;

  /// Identifies the WINDOW — the view the layer mounts for it is keyed by
  /// this — not the surface.
  final String id;

  final BrushFrameKey key;

  /// The window's rect in the sheet's document space.
  Rect get documentRect;

  /// The viewport the interactive brush view needs so surface pixel (x, y)
  /// lands exactly where the sheet shows it.
  CanvasViewport inkViewport(CanvasViewport panelViewport);

  /// [paper], a point of the sheet's document space, in this window's
  /// SURFACE pixels: the one map the window has.
  CanvasPoint surfacePointOf(Offset paper);

  /// The outline [paper] in this window's SURFACE pixels
  /// ([surfacePointOf]).
  CanvasSelectionShape surfaceShapeOf(List<Offset> paper) =>
      CanvasSelectionShape([for (final point in paper) surfacePointOf(point)]);

  /// What of the paper this window takes — its rect, unless it shows less
  /// of it: a picture's slot, only where its canvas is. The windows
  /// under it keep the rest ([sheetInkRegions]), and a press there is its.
  List<Offset> get paperOutline => [
    documentRect.topLeft,
    documentRect.topRight,
    documentRect.bottomRight,
    documentRect.bottomLeft,
  ];

  /// Which of its surface's pixels this window shows at all, before the
  /// windows stacked above it take theirs ([sheetInkRegions]).
  CanvasSelectionRegion? get shows;

  /// Where on the screen this window shows its own surface, so that no
  /// window under it shows its there: its rect, or where a picture shows
  /// its cut's canvas ([SheetPictureWindow]) — on [grid], the one rounding
  /// every edge of the sheet goes through (F-216).
  Path takesOnScreen(SheetDeviceGrid grid, CanvasViewport panelViewport) =>
      Path()..addRect(shownOn(grid));

  /// The window's rect as the screen shows it: cut on [grid] — the one
  /// rounding every edge of the sheet goes through — so the live frame and
  /// the print clip the same whole pixels, whichever space they reach the
  /// rect from (F-215: a book's live layer reaches its pages' windows moved
  /// down the stack, each page's print reaches them where they lie, and
  /// the unrounded corner of one came out a level apart). Nearest lines: a
  /// pixel on the edge two windows share is exactly one of theirs.
  Rect shownOn(SheetDeviceGrid grid) => grid.snap(documentRect);

  /// How this window's view is LAID on the screen past what its viewport
  /// says ([inkViewport]) — null where the viewport says it all.
  ///
  /// A view draws through a pan, a zoom and a turn, and a viewport holds
  /// nothing else. What a window shows otherwise — the sheet's ink wider
  /// than its surface's own shape, a picture's cel where its row's placement
  /// puts it — is laid over the view, and a press reaches the view back
  /// through the same map, so the brush writes the pixel under the pen.
  /// ONE answer for the views ([SheetInkLayer]) and for what the ink's
  /// screens lay under the cel ([SheetInkScreens]).
  Matrix4? viewLaidBy(CanvasViewport panelViewport) => null;

  /// The live stroke's overlay when SOMEONE ELSE paints this window's
  /// surface, in its place in a composite — a picture's cel inside the
  /// cut's composite. Null when the window's own view paints it.
  ActiveStrokeOverlayModel? get overlay => null;

  /// Why this window takes no ink, said at the cursor when a press lands on
  /// it — the canvas's answer on an empty cell it may not fill. Null while
  /// it takes ink.
  ///
  /// A refusing window still covers what lies under it: nothing of a stroke
  /// is kept where it shows, by it or by the paper below.
  String? get refusal => null;

  /// The same window on a page that lies [by] further on in a stack of
  /// pages (F-201): one layer hears the strokes of every page on screen, so
  /// its windows must stand in ONE space — two pages' first cells share a
  /// rect on their own pages, and would take each other's ink
  /// ([sheetInkRegions]). The surface under it does not move.
  SheetWindow shiftedBy(Offset by);

  /// The window's on-screen rect under the panel transform, unrounded —
  /// where its view lays its surface ([viewLaidBy]). What the screen
  /// shows of it is cut on the grid ([shownOn]).
  Rect screenRect(CanvasViewport panelViewport) => Rect.fromLTWH(
    panelViewport.panX + panelViewport.zoom * documentRect.left,
    panelViewport.panY + panelViewport.zoom * documentRect.top,
    panelViewport.zoom * documentRect.width,
    panelViewport.zoom * documentRect.height,
  );
}

/// 🚨★★★ONE ON-SHEET INK WINDOW, for every sheet that has them.
///
/// The timesheet, the conte and the cut envelope each had their own
/// `XInkWindow` + `XInkLayer` + a private `_WindowRectClipper`, and an
/// audit on 2026-08-28 (유저: 「사본은 특히 위험한대상이야」) found the
/// three [screenRect] bodies **byte-identical** and the three `build`
/// methods identical down to their comments. Only three things actually
/// differed: the widget-key prefix, whether the panel has a plane axis,
/// and where the ink scale came from.
///
/// ⛔THE THREE [inkViewport] FORMULAS WERE ALREADY ONE. The conte and the
/// envelope map surface pixel (0,0) to the window's top-left; the
/// timesheet maps [inkOffset] there instead. With `inkOffset` at the
/// origin the timesheet's expression IS the other two, term for term — so
/// this is one law with a default, not a law with an exception.
class SheetInkWindow extends SheetWindow {
  const SheetInkWindow({
    required super.id,
    required super.key,
    required this.placement,
    super.plane,
    this.refusal,
  });

  /// The window of an ink mark a sheet's walk yields — the walk the sheet's
  /// printers read too, so the brush writes where the paper shows.
  SheetInkWindow.of(
    SheetInk ink, {
    required String id,
    Object? plane,
    String? refusal,
  }) : this(
         id: id,
         key: ink.key,
         placement: ink.placement,
         plane: plane,
         refusal: refusal,
       );

  @override
  final String? refusal;

  /// Where this window shows its surface — the one mapping between ink
  /// pixels and the paper the printers lay the ink back by.
  final SheetInkPlacement placement;

  @override
  Rect get documentRect => placement.window;

  /// Ink-surface pixels per document unit.
  double get surfaceScale => placement.scale;

  /// Ink-surface pixel that maps to [documentRect]'s top-left.
  Offset get inkOffset => placement.origin;

  /// [SheetInkPlacement.stretch] times as wide from the window's left edge
  /// on screen — null where it is not stretched.
  @override
  Matrix4? viewLaidBy(CanvasViewport panelViewport) {
    final stretch = placement.stretch;
    if (stretch == 1) {
      return null;
    }
    final left = screenRect(panelViewport).left;
    return Matrix4.identity()
      ..translateByDouble(left, 0, 0, 1)
      ..scaleByDouble(stretch, 1, 1, 1)
      ..translateByDouble(-left, 0, 0, 1);
  }

  /// The same stretch in the cel's own pixels ([viewLaidBy] lays it on the
  /// screen): as many times as wide from the surface pixel at the window's
  /// left edge — where the engine lays the cel ([LiveCelScreen]), resampled
  /// once. Null where it is not stretched.
  LayerPlacement? get celLaidBy {
    final stretch = placement.stretch;
    if (stretch == 1) {
      return null;
    }
    final left = placement.origin.dx;
    return LayerPlacement(stretch, 0, 0, 1, left * (1 - stretch), 0);
  }

  /// The panel transform composed with where surface pixel (0, 0) lies on
  /// the paper — the window at its surface's own shape
  /// ([SheetInkPlacement.unstretched]): a stretched window's view is laid
  /// wider by the layer ([SheetInkLayer]), which hands the brush the press
  /// where the view has it.
  @override
  CanvasViewport inkViewport(CanvasViewport panelViewport) {
    final origin = placement.unstretched.paperOf(Offset.zero);
    return CanvasViewport(
      zoom: panelViewport.zoom / placement.scale,
      panX: panelViewport.panX + panelViewport.zoom * origin.dx,
      panY: panelViewport.panY + panelViewport.zoom * origin.dy,
    );
  }

  /// The window's slice of its ink surface, in SURFACE pixels.
  Rect get surfaceRect => placement.surfaceRect;

  /// The surface's pixels that are this window's: those whose middle lies in
  /// its slice ([surfaceRect]), as the pen keeps them ([shows]). None of a
  /// slice too thin to hold a middle.
  DirtyRegion? get pixels {
    final Rect(:left, :top, :right, :bottom) = surfaceRect;
    final (l, t, r, b) = (
      left.round(),
      top.round(),
      right.round(),
      bottom.round(),
    );
    return l < r && t < b
        ? DirtyRegion(left: l, top: t, rightExclusive: r, bottomExclusive: b)
        : null;
  }

  @override
  CanvasPoint surfacePointOf(Offset paper) =>
      _pointAt(placement.pixelOf(paper));

  @override
  CanvasSelectionRegion? get shows => refusal != null
      ? null
      : CanvasSelectionRegion.shape(_surfaceShape(surfaceRect));

  /// This window as the mark a printer lays its ink by.
  SheetInk get mark =>
      SheetInk(SheetPaintLayer.ink, key: key, placement: placement);

  @override
  SheetInkWindow shiftedBy(Offset by) => SheetInkWindow(
    id: id,
    key: key,
    placement: placement.shiftedBy(by),
    plane: plane,
    refusal: refusal,
  );
}

/// A PICTURE the brush draws into: a cel a sheet shows in a slot, seen
/// through the camera and the layer's placement — the conte's picture,
/// whose part of a stroke goes to its block's cel (유저 2026-09-25,
/// conte-drawing-target: 「그림 칸 안의 부분은 그 블록의 콘티 레이어
/// 그림으로」).
///
/// ⛔ONE map, the printer's: [canvasToPaper] is the camera
/// (`cameraProjectionMatrix`) and the slot's contain (`containRect`), and
/// [placement] the layer's (`layerPlacementAt`) — the ones the picture is
/// painted with, so the pen lands where the picture shows the stroke.
///
/// 🗣️F-256-Q1 (유저 2026-10-06): 「가른다 — AE 처럼 Scale X · Y(마이너스 =
/// 반전)」. The camera and the slot are each a zoom, a turn and a move, so
/// the canvas they show is one brush viewport ([inkViewport]). A row's
/// placement no longer is one, so it is not in that viewport: the view
/// sees the cut's CANVAS and is laid through the placement ([viewLaidBy]) —
/// the main canvas's own draw-through wrap (`placementViewportWrapMatrix`).
/// ↩️The whole chain, placement and all, was read back as one viewport
/// (`viewportOfSimilarity(…)!`). A row stretched along one axis, or
/// flipped, has none to read, and the unwrap threw.
class SheetPictureWindow extends SheetWindow {
  const SheetPictureWindow({
    required super.id,
    required super.key,
    super.plane,
    required this.picture,
    required this.placement,
    required this.overlay,
    this.refusal,
  });

  /// The picture as the sheet prints it, where its cut's canvas lies on
  /// the paper and the map that lays it there — THE shape the pen takes
  /// ([paperOutline]), the one the paper's ink yields to on screen
  /// ([takesOnScreen]) and the map the print is laid by (F-215).
  final SheetPictureOverInk picture;

  /// Where the picture sits on the paper.
  Rect get slot => picture.picture.slot;

  /// What the picture shows of its slot — the outline the sheet clips it
  /// to, as its corners on the paper: in the slot's rounded corners, and
  /// only where its canvas is, since a picture is cropped at the canvas
  /// after the placement (「페이스트보드는 포함 안 시킴」). The rest of the
  /// slot is the windows' under it: a stroke there shows, so it is kept.
  @override
  List<Offset> get paperOutline => pictureOutline(picture);

  /// Where its live composite shows the cut's canvas on [grid] — cut
  /// INSIDE (F-197), the same call the composite is clipped by, and the one
  /// the print's ink yields to (F-215).
  @override
  Path takesOnScreen(SheetDeviceGrid grid, CanvasViewport panelViewport) =>
      pictureShowsOnScreen(grid, picture);

  @override
  final String? refusal;

  /// The picture is painted live in the cut's composite while the brush is
  /// on, its stroke in the cel's place there (유저 답 conte-picture-display-Q1
  /// 「실시간 합성 (정확)」) — so its view hands the painter this and paints
  /// nothing itself.
  @override
  final ActiveStrokeOverlayModel overlay;

  /// The cut's canvas → the paper.
  Matrix4 get canvasToPaper => picture.canvasToPaper;

  /// Where the cel's own pixels lie on the cut's canvas — null for a row
  /// that lies as it is drawn.
  final LayerPlacement? placement;

  @override
  Rect get documentRect => slot;

  Matrix4 get _artworkToPaper => switch (placement) {
    null => canvasToPaper,
    final placement => canvasToPaper.multiplied(placementMatrix(placement)),
  };

  /// The view the cut's CANVAS is seen through — the one its live composite
  /// is drawn through ([pictureCanvasViewport]). The cel's own pixels are
  /// laid on that canvas by [viewLaidBy].
  @override
  CanvasViewport inkViewport(CanvasViewport panelViewport) =>
      pictureCanvasViewport(panelViewport, canvasToPaper);

  /// The row's placement, as the main canvas lays its own over its view:
  /// the wrap shows the cel placed, and a press comes back through it into
  /// the cel's own pixels.
  ///
  /// ⛔ALWAYS a matrix — the identity for a row that lies as it is drawn. A
  /// view that changes parent is a view mounted again (the main canvas's
  /// lesson, F-195), and a row's placement comes and goes with a key on a
  /// lane.
  @override
  Matrix4 viewLaidBy(CanvasViewport panelViewport) => switch (placement) {
    null => Matrix4.identity(),
    final placement => placementViewportWrapMatrix(
      placement,
      inkViewport(panelViewport),
    ),
  };

  @override
  CanvasPoint surfacePointOf(Offset paper) => _pointAt(
    MatrixUtils.transformPoint(Matrix4.inverted(_artworkToPaper), paper),
  );

  /// Its [paperOutline], and nothing where that is no outline at all — a
  /// camera framing none of the canvas — or where the row's placement has
  /// collapsed it: a cel that shows nothing has no pixel under the pen
  /// ([canvasToArtwork]).
  @override
  CanvasSelectionRegion? get shows =>
      refusal != null || paperOutline.length < 3 || _collapsed
      ? null
      : CanvasSelectionRegion.shape(surfaceShapeOf(paperOutline));

  bool get _collapsed => switch (placement) {
    null => false,
    final placement => canvasToArtwork(placement) == null,
  };

  @override
  SheetPictureWindow shiftedBy(Offset by) {
    return SheetPictureWindow(
      id: id,
      key: key,
      plane: plane,
      picture: (
        picture: picture.picture.shiftedBy(by),
        canvas: [for (final point in picture.canvas) point + by],
        canvasToPaper: Matrix4.translationValues(
          by.dx,
          by.dy,
          0,
        ).multiplied(canvasToPaper),
      ),
      placement: placement,
      overlay: overlay,
      refusal: refusal,
    );
  }
}

CanvasPoint _pointAt(Offset at) => CanvasPoint(x: at.dx, y: at.dy);

/// Something over a window that takes the screen from it where it shows
/// its own: its [rect] on the paper, the shape it [takes] on a grid, and
/// whether what it is over shows on some of it ([pictureShowsPasteboard]).
typedef SheetInkAbove = ({
  Rect rect,
  Path Function(SheetDeviceGrid grid) takes,
  bool isUnderToo,
});

/// [window] as one standing over another ([SheetWindow.takesOnScreen]).
SheetInkAbove sheetInkAbove(SheetWindow window, CanvasViewport viewport) => (
  rect: window.documentRect,
  takes: (grid) => window.takesOnScreen(grid, viewport),
  isUnderToo: false,
);

/// [over] as a picture standing over the paper's ink
/// ([pictureShowsOnScreen]) — the print's stand-in for its window, which
/// only the brush mounts.
SheetInkAbove sheetInkAbovePicture(SheetPictureOverInk over) => (
  rect: over.picture.slot,
  takes: (grid) => pictureShowsOnScreen(grid, over),
  isUnderToo: pictureShowsPasteboard(over),
);

/// Where a [window] shows its own surface on screen: its rect on the grid
/// ([SheetWindow.shownOn]), less what it [yieldsTo] there.
typedef SheetInkShown = ({SheetWindow window, Rect shows, List<Path> yieldsTo});

/// Where each of [windows] shows its own surface on screen, in their order:
/// each yields to every window after it and to [above] where they overlap
/// it (F-216). ONE answer for the views' frames ([SheetInkLayer]) and for
/// the ink's screens ([SheetInkScreens]) — the brush switch must not move a
/// pixel of the ink (F-215, 유저 2026-10-01: 「허용 on하면 칸 잉크는 선명해지고
/// 살짝오른쪽이동 … 대체 왜?」).
List<SheetInkShown> sheetInkWindowsShown(
  List<SheetWindow> windows,
  List<SheetInkAbove> above,
  SheetDeviceGrid grid,
  CanvasViewport viewport,
) => [
  for (var index = 0; index < windows.length; index += 1)
    (
      window: windows[index],
      shows: windows[index].shownOn(grid),
      yieldsTo: [
        for (final upper in [
          for (final later in windows.skip(index + 1))
            sheetInkAbove(later, viewport),
          ...above,
        ])
          if (upper.rect.overlaps(windows[index].documentRect))
            upper.takes(grid),
      ],
    ),
];

/// [shows] less each of [yieldsTo] — null when it yields nothing, and a
/// plain rect, hard-edged, clips it.
Path? sheetInkShownCut(Rect shows, List<Path> yieldsTo) {
  if (yieldsTo.isEmpty) {
    return null;
  }
  var shown = Path()..addRect(shows);
  for (final upper in yieldsTo) {
    shown = Path.combine(PathOperation.difference, shown, upper);
  }
  return shown;
}

/// Where each of [windows] keeps ink, in its OWN surface's pixels: what it
/// [SheetWindow.shows], less every window stacked above it — and a ring of
/// [sheetInkApron] past the edge of a window above it, which the screen
/// never shows it in ([SheetWindow.takesOnScreen]). Null for a window the
/// ones above cover whole — it keeps nothing, so it is not mounted.
///
/// 🚨★★★A STROKE RUNS ON OVER THE SHEET, EACH WINDOW KEEPING ITS PIECE
/// (유저 2026-12-30, F-756; `SheetStrokeAcross`): the window on top where
/// the pen lands has the hand ([sheetInkOwnerAt]), and every window the
/// stroke comes to keeps of it this — what it shows, a picture too (유저
/// 2026-12-30, F-756-Q2: 「옆칸에만」; ↩️a picture kept the whole stroke
/// from 09-30, H49: 「밖으로 나가면 해당 캔버스의 카메라 밖 영역에 그리긴
/// 하게」).
///
/// ↩️Three times over. A stroke first belonged to the window it started in
/// and ran on over its neighbours unclipped — into the paper's ink across a
/// strip or a box, off the bottom of a paged timesheet's left half into
/// the top of the right one, the same band surface. Then every window took
/// the piece of every stroke drawn over it, hearing the pen for itself
/// (유저 2026-09-25, conte-drawing-target: 「진짜 하나의 용지처럼」); then
/// the strokes were split by where they start (H49: 「그냥 선 시작한곳에따라
/// 칸 나누자」).
List<CanvasSelectionRegion?> sheetInkRegions(List<SheetWindow> windows) => [
  for (var index = 0; index < windows.length; index += 1)
    sheetInkRegionOf(windows, index),
];

/// Where the window at [index] of [windows] keeps ink ([sheetInkRegions]).
CanvasSelectionRegion? sheetInkRegionOf(List<SheetWindow> windows, int index) {
  final window = windows[index];
  var region = window.shows;
  for (final upper in windows.skip(index + 1)) {
    if (region == null) {
      break;
    }
    final taken = convexInset(upper.paperOutline, sheetInkApron);
    if (taken.length < 3 || !upper.documentRect.overlaps(window.documentRect)) {
      continue;
    }
    region = region.combinedWith(
      window.surfaceShapeOf(taken),
      SelectionCombineMode.subtract,
    );
  }
  return region;
}

/// The window a stroke that lands at paper point [paper] belongs to: the
/// topmost of [windows] whose outline holds it — a refusing one too, which
/// keeps the stroke from the windows under it — or null off every window.
SheetWindow? sheetInkOwnerAt(List<SheetWindow> windows, Offset paper) {
  for (final window in windows.reversed) {
    if (convexContains(window.paperOutline, paper)) {
      return window;
    }
  }
  return null;
}

/// How far, in paper units, a window keeps a stroke on past the edge of a
/// window stacked above it (F-216, 유저 2026-09-28: 「칸 사이에 흰 빈공간이
/// 존재. 줌 배율에 따라 사라지거나 생기거나 함 … 근본/구조적으로 해결」).
///
/// The screen shows each window up to an edge cut on the device grid —
/// never where the edge lies on the paper — and a surface keeps its pixels
/// on its own grid: the conte's paper ink a point a pixel. A stroke stopped
/// exactly at the edge left a sliver of the pixel the edge falls in that
/// nothing held: measured one to three device pixels, white where the
/// print under the picture showed, black where the silhouette did. Three
/// points hold a device pixel at 50% on a 1× screen and the pixel the edge
/// falls in.
const double sheetInkApron = 3;

CanvasSelectionShape _surfaceShape(Rect rect) => CanvasSelectionShape.rect(
  left: rect.left,
  top: rect.top,
  right: rect.right,
  bottom: rect.bottom,
);

/// [paperView] — a sheet panel's view as it is KEPT, in the paper's pixels
/// — as the sheet's own units read it: a unit is [paperScale] pixels of the
/// paper (`SheetCanvasPanel.paperScale`).
///
/// The one way across, for the panel itself and for a host that reads the
/// view it keeps (the conte's opening page).
CanvasViewport sheetUnitsView(CanvasViewport paperView, double paperScale) =>
    paperScale == 1
    ? paperView
    : paperView.copyWith(zoom: paperView.zoom * paperScale);
