import 'dart:ui' as ui;
import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../core/contain_rect.dart';
import '../core/convex_clip.dart' show convexContains, convexIntersection;
import '../core/display_filter.dart';
import '../models/brush_frame_key.dart';
import '../models/canvas_size.dart';
import '../models/canvas_viewport.dart';
import '../models/cel_photo.dart';
import '../models/sheet_fixed_lines.dart' show SheetLine, sheetRunOn;
import '../models/sheet_marks.dart';
import '../models/sheet_paint_layer.dart';
import 'canvas/display_resample.dart';
import 'canvas/viewport_canvas_transform.dart';
import 'layout/device_grid.dart';
import 'media/viewer_render_tier.dart' show pictureRenderWidthFor;
import 'sheet/sheet_image_cache.dart' show SheetImageLookup;
import 'sheet/sheet_photos.dart' show paintSheetPhotos;
import 'text/laid_out_glyph.dart' show laidOutGlyph, laidOutWords;

/// What a sheet's windows show of their ink, laid side by side on one
/// raster (`SheetInkPaper`), and where on the paper that raster lies — for
/// an export, which has no view to draw the ink through.
typedef SheetInkLaid = ({ui.Image picture, Rect onPaper});

/// Draws a sheet's [ink] in the paper's own space.
///
/// ⛔EVERY SHEET DRAWS INK THIS WAY, and in one draw: two windows drawn
/// each by itself let the paper through where they meet (`SheetInkPaper`
/// has why).
void paintSheetInkLaid(Canvas canvas, SheetInkLaid ink) {
  final (:picture, :onPaper) = ink;
  canvas.drawImageRect(
    picture,
    Rect.fromLTWH(0, 0, picture.width.toDouble(), picture.height.toDouble()),
    onPaper,
    Paint()..filterQuality = FilterQuality.medium,
  );
}

/// Draws the [photos] laid on one ink window's surface (I-97), each from
/// its file ([photoFiles]), where its [placement] lays them — clipped to
/// the window, so one that reaches past the box does not lie on its
/// neighbour. Under all the sheet's ink ([paintSheetInkLaid]).
///
/// They are drawn by the screen's own painter ([paintSheetPhotos]), sampled
/// by the display's law: [displayScale] is how many target pixels one unit
/// of the paper is (`displayScaleOf`).
void paintSheetWindowPhotos(
  Canvas canvas,
  SheetInkPlacement placement, {
  required List<CelPhoto> photos,
  required SheetImageLookup? photoFiles,
  required double displayScale,
}) {
  final files = photoFiles;
  if (photos.isEmpty || files == null) {
    return;
  }
  final paperFromSurface = sheetInkPaperFromSurface(placement);
  canvas
    ..save()
    ..clipRect(placement.window)
    ..transform(paperFromSurface.storage);
  paintSheetPhotos(
    canvas,
    photos,
    imageFor: files,
    // Target pixels per pixel of the surface, on its narrower axis.
    displayScale:
        displayScale *
        math.min(paperFromSurface.entry(0, 0), paperFromSurface.entry(1, 1)),
  );
  canvas.restore();
}

/// Where [placement] lays its surface on the paper, as a transform: what
/// is drawn in the surface's own pixels rather than laid as its raster —
/// the photos on it (I-97) — on an export's canvas and in the PDF. Read off
/// [SheetInkPlacement.paperOf] itself, so the two cannot drift.
Matrix4 sheetInkPaperFromSurface(SheetInkPlacement placement) {
  final origin = placement.paperOf(Offset.zero);
  final x = placement.paperOf(const Offset(1, 0)) - origin;
  final y = placement.paperOf(const Offset(0, 1)) - origin;
  return Matrix4(
    x.dx,
    x.dy,
    0,
    0,
    y.dx,
    y.dy,
    0,
    0,
    0,
    0,
    1,
    0,
    origin.dx,
    origin.dy,
    0,
    1,
  );
}

/// Draws [image] contained in [slot] — as large as fits, centred, its own
/// shape kept — the way every sheet prints a media image. (A cell's picture
/// fills the frame its mark names instead — [SheetPicture.frame].)
void paintSheetImageContained(
  Canvas canvas,
  ui.Image image,
  Rect slot,
  FilterQuality quality,
) {
  if (slot.width <= 0 || slot.height <= 0) {
    return;
  }
  paintSheetImageIn(
    canvas,
    image,
    containRect(Size(image.width.toDouble(), image.height.toDouble()), slot),
    quality,
  );
}

/// The quality a cell's picture, a raster [width] pixels wide, is laid into
/// its [shot] with: what is left of the reduction, as the canvas's display
/// takes it — the picture was rendered down by the display's own filter
/// (`frameOnTheEngine`), so the print and the live composite reduce one
/// way (F-215, 유저
/// 2026-09-30: 「왜 브러시허용이랑 렌더링이랑 연관있는거냐고」). ↩️It was
/// `medium`, which mipmaps where an engine has mips and does not where it
/// has none.
FilterQuality sheetPictureQuality(
  int width,
  Rect shot,
  double devicePixelRatio,
) => filterQualityForDisplayScale(shot.width * devicePixelRatio / width);

/// The raster a cell's picture is shown from, its brush on or off: as many
/// pixels as its [shot] shows on a screen of [devicePixelRatio], never more
/// than what it shows has — [original], the camera's frame or the region
/// its moving camera sweeps (`pictureRenderWidthFor`, the print's own law).
///
/// 🗣️F-215-Q1 (유저 2026-10-08): 「둘 다 카메라 해상도로」 — 「어차피 실제
/// 인쇄시 카메라해상도기때문」. The print is rendered at this size and the
/// live composite is drawn into a raster of this size; both are laid on
/// the screen at [pictureLaid] with [sheetPictureQuality]. ↩️The live
/// composite drew the canvas's own pixels straight onto the screen:
/// magnified past the camera it was sharper than the print, and the brush
/// switch changed the picture (10-02 재발).
CanvasSize pictureRasterOf(
  Rect shot,
  double devicePixelRatio,
  CanvasSize original,
) => original.scaledToWidth(
  pictureRenderWidthFor(
    shot.height * devicePixelRatio,
    Size(original.width.toDouble(), original.height.toDouble()),
  ),
);

/// Draws [image] filling [rect] — the one image draw a sheet prints a
/// picture or a media image through, owning the quality its caller names.
void paintSheetImageIn(
  Canvas canvas,
  ui.Image image,
  Rect rect,
  FilterQuality quality,
) {
  canvas.drawImageRect(
    image,
    Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
    rect,
    Paint()..filterQuality = quality,
  );
}

/// Lays down a sheet's PAPER — the one way the timesheet, the conte and the
/// cut envelope fill it.
///
/// 🚨CUT ON THE PIXEL GRID (F-179, 유저 2026-09-25: 「용지 외곽에 반투명 라인
/// 있는데 이런거 필요없어」). A sheet's view never rotates, and its paper
/// edge lands wherever zoom × page size puts it — a fractional device
/// position more often than not. A fill covers that pixel partly: a
/// one-pixel line of paper blended over the backdrop, around every page.
/// Cut on the pixel centres, the edge is the same hard boundary F-67 gives
/// the drawing canvas's paper, by the same move ([cutOnThePixelGrid], and
/// [pixelRatio] as there).
///
/// ↩️`isAntiAlias = false` alone was the cut until 2026-10-31, and Impeller
/// does not honour it: 192 of 255 down the edge, back on every device since
/// the move to Impeller (board `impeller-sweep-sheet-playback-reds`).
///
/// ↩️The timesheet also stroked a 1.4px border ON its page edge, half of
/// it over the backdrop — the other line. It is gone, not moved here.
void paintSheetPaper(
  Canvas canvas,
  Rect rect,
  Color color, {
  required double pixelRatio,
}) {
  canvas.drawRect(
    cutOnThePixelGrid(canvas, rect, pixelRatio),
    Paint()
      ..color = color
      ..isAntiAlias = false,
  );
}

/// Puts [canvas] into a sheet's PAPER units, either through the panel's
/// live viewport or by fitting the paper into [size].
///
/// ⛔BOTH SHEETS OPEN THIS WAY, AND THE COMMENT THAT MATTERS IS THE SHARED
/// ONE: the snap ALREADY HAPPENED at the host, so this viewport and the
/// one the ink windows derive from are the same value — which is what
/// keeps written ink on its cell. Passing the ratio here keeps that snap
/// idempotent rather than re-rounding to a coarser grid. Written out per
/// sheet, one of them starts re-rounding and its ink drifts off the boxes.
///
/// With no viewport it is the EXPORT/PREVIEW path: the export renders at
/// paper size (scale 1) and a preview at a fraction of it, both from these
/// same paper units ([_paperFittedInto]).
void enterSheetPaperSpace(
  Canvas canvas,
  Size size,
  ({CanvasViewport? viewport, double devicePixelRatio, Size paper}) sheet,
) {
  final viewport = sheet.viewport;
  if (viewport != null) {
    canvas.clipRect(Offset.zero & size);
    applyViewportTransform(
      canvas,
      viewport,
      devicePixelRatio: sheet.devicePixelRatio,
    );
    return;
  }
  final (:scale, :origin) = _paperFittedInto(size, sheet.paper);
  canvas.translate(origin.dx, origin.dy);
  canvas.scale(scale, scale);
}

/// Where a sheet's [paper] lies in a box of [size] with no view to lay it
/// by — an export's image, a preview: as large as fits, its shape kept,
/// CENTRED ([containRect], the one contain).
///
/// ↩️It was laid from the box's corner — the smaller of the two ratios and
/// nothing to centre it, written out twice here (the painter's way in and
/// the grid's). A paper a hair off its box's shape left the whole of the
/// hair on one side: the conte's page is A4 in points and its image A4 in
/// pixels (F-294), 841.89pt come to 3507.4 of the 3508, and the fill cut on
/// the grid stopped a row short of the image's foot.
({double scale, Offset origin}) _paperFittedInto(Size size, Size paper) => (
  scale: containFit(paper, size).scale,
  origin: containRect(paper, Offset.zero & size).topLeft,
);

/// Where a sheet's paper units land on the device: the panel's snapped
/// viewport, or the export's fit.
class SheetDeviceGrid {
  const SheetDeviceGrid._({
    required this.scale,
    required this.dx,
    required this.dy,
    required this.devicePixelRatio,
  });

  /// [enterSheetPaperSpace]'s two ways, said as a transform: the panel's
  /// viewport (already snapped by the host — P8 — and snapped again here,
  /// which changes nothing), or the paper fitted into [size] one pixel per
  /// canvas unit.
  factory SheetDeviceGrid.of(
    Size size,
    ({CanvasViewport? viewport, double devicePixelRatio, Size paper}) sheet,
  ) {
    final viewport = sheet.viewport;
    if (viewport != null) {
      return SheetDeviceGrid.through(viewport, sheet.devicePixelRatio);
    }
    final (:scale, :origin) = _paperFittedInto(size, sheet.paper);
    return SheetDeviceGrid._(
      scale: scale,
      dx: origin.dx,
      dy: origin.dy,
      devicePixelRatio: 1,
    );
  }

  /// The panel's way alone: its [viewport] at [devicePixelRatio] — for a
  /// layer over the page that has no size of its own to fit.
  factory SheetDeviceGrid.through(
    CanvasViewport viewport,
    double devicePixelRatio,
  ) {
    final snapped = renderSnappedViewport(viewport, devicePixelRatio);
    return SheetDeviceGrid._(
      scale: snapped.zoom,
      dx: snapped.panX,
      dy: snapped.panY,
      devicePixelRatio: devicePixelRatio,
    );
  }

  final double scale;
  final double dx;
  final double dy;
  final double devicePixelRatio;

  /// 🚨THE ONE ROUNDING every fill, rule and picture edge on a sheet goes
  /// through, from paper units to the device grid and back to canvas units:
  /// a silhouette that ends at x and a rule whose edge is x land on the same
  /// device pixel because they are the same call (유저 2026-09-25: 「절대
  /// 어긋나지않도록」). A rule drawn anti-aliased over a fill cut on the grid
  /// is a line and an edge that disagree by a fraction of a pixel.
  double _x(double paperX) =>
      DeviceGrid(devicePixelRatio).nearest(dx + scale * paperX);

  double _y(double paperY) =>
      DeviceGrid(devicePixelRatio).nearest(dy + scale * paperY);

  /// [rect] cut on the device grid.
  Rect snap(Rect rect) => Rect.fromLTRB(
    _x(rect.left),
    _y(rect.top),
    _x(rect.right),
    _y(rect.bottom),
  );

  /// The device pixels [rect] covers WHOLLY — its edges moved in to the
  /// grid, where [snap] moves them to the nearest line. For a view laid over
  /// the page that must never show past what it draws.
  Rect inside(Rect rect) {
    double on(double at, double Function(double device) round) =>
        round(at * devicePixelRatio) / devicePixelRatio;
    const slack = 1e-6;
    double up(double device) => (device - slack).ceilToDouble();
    double down(double device) => (device + slack).floorToDouble();
    return Rect.fromLTRB(
      on(dx + scale * rect.left, up),
      on(dy + scale * rect.top, up),
      on(dx + scale * rect.right, down),
      on(dy + scale * rect.bottom, down),
    );
  }

  /// [paper] where this grid lays it, off the grid — a point of a shape the
  /// grid does not cut: the cut's canvas, turned with its camera.
  Offset onDevice(Offset paper) =>
      Offset(dx + scale * paper.dx, dy + scale * paper.dy);

  /// Where [picture]'s PRINT shows on this grid: the frame it fills, cut
  /// on the NEAREST lines, as the well under it is.
  Rect printedPicture(SheetPicture picture) => snap(picture.frame);

  /// What of [picture]'s print shows on this grid: [printedPicture] clear
  /// of the rules round it ([SheetPicture.ruledRound], F-631).
  Rect printedPictureShows(SheetPicture picture) =>
      _clearOfItsRules(printedPicture(picture), picture);

  /// Where a LIVE composite of [picture] shows on this grid: its frame cut
  /// INSIDE (F-197) — the composite ends where its frame ends, and a clip
  /// reaching past that end showed the ground under the frame's edge, a
  /// light line round a dark picture — and clear of the rules round it, as
  /// its print is ([printedPictureShows]).
  Rect livePicture(SheetPicture picture) =>
      _clearOfItsRules(inside(picture.frame), picture);

  /// [shot] with each side moved off the device pixels the rule beyond it
  /// takes ([snapRule]): a rule widened to a pixel may take one of [shot]'s.
  Rect _clearOfItsRules(Rect shot, SheetPicture picture) {
    final (:over, :under, :left, :right) = picture.ruledRound;
    return Rect.fromLTRB(
      left == null ? shot.left : math.max(shot.left, snapRule(left).right),
      over == null ? shot.top : math.max(shot.top, snapRule(over).bottom),
      right == null ? shot.right : math.min(shot.right, snapRule(right).left),
      under == null
          ? shot.bottom
          : math.min(shot.bottom, snapRule(under).top),
    );
  }

  /// Where [shot] shows the cut's canvas: the shot, and in it the canvas
  /// [canvas] outlines on the paper. The paper's own ink shows everywhere
  /// else — up to this edge, on this grid, and the piece of a stroke either
  /// side keeps a ring past it (`sheetInkApron`, F-216).
  Path pictureCanvas(Rect shot, List<Offset> canvas) => Path.combine(
    PathOperation.intersect,
    Path()..addRect(shot),
    Path()..addPolygon([for (final point in canvas) onDevice(point)], true),
  );

  /// [rule]'s rectangle cut on the grid — never thinner than one device
  /// pixel, so a rule survives any zoom out, and widened AWAY from the edge
  /// it holds ([SheetRule.hold]), so that edge still meets the mark it
  /// shares it with.
  Rect snapRule(SheetRule rule) {
    final cut = snap(rule.rect);
    final pixel = 1 / devicePixelRatio;
    (double, double) across(double near, double far, double middle) {
      if (far - near >= pixel - 1e-9) {
        return (near, far);
      }
      // The device pixel the rule's middle falls in.
      final start = middle.floorToDouble() / devicePixelRatio;
      return switch (rule.hold) {
        SheetRuleHold.near => (near, near + pixel),
        SheetRuleHold.far => (far - pixel, far),
        SheetRuleHold.middle => (start, start + pixel),
      };
    }

    final centre = rule.rect.center;
    if (rule.isUpright) {
      final (left, right) = across(
        cut.left,
        cut.right,
        (dx + scale * centre.dx) * devicePixelRatio,
      );
      return Rect.fromLTRB(
        left,
        cut.top,
        right,
        math.max(cut.bottom, cut.top + pixel),
      );
    }
    final (top, bottom) = across(
      cut.top,
      cut.bottom,
      (dy + scale * centre.dy) * devicePixelRatio,
    );
    return Rect.fromLTRB(
      cut.left,
      top,
      math.max(cut.right, cut.left + pixel),
      bottom,
    );
  }

  void enterPaperSpace(Canvas canvas) {
    canvas.translate(dx, dy);
    canvas.scale(scale, scale);
  }
}

/// A picture the paper's ink yields to: the picture, [canvas] — the corners
/// of the cut's canvas on the paper, as its camera lays them: what its
/// outline is cut by (`pictureOutline`), and the pen takes exactly that, so
/// a stroke's piece in a corner the picture cuts away stays on the paper
/// that shows it — and
/// [canvasToPaper], the map that lays them there (`conteCanvasToPaper`):
/// the one its live composite is drawn through, and so the one its print
/// is laid by (F-215).
typedef SheetPictureOverInk = ({
  SheetPicture picture,
  List<Offset> canvas,
  Matrix4 canvasToPaper,
});

/// Where [over]'s picture shows its cut's canvas on [grid], the brush on or
/// off: its frame cut INSIDE, as its live composite is
/// ([SheetDeviceGrid.livePicture], F-197), and in it the canvas — what the
/// paper's ink yields to on screen (F-216), in a live window and in the
/// print alike (F-215).
Path pictureShowsOnScreen(SheetDeviceGrid grid, SheetPictureOverInk over) =>
    grid.pictureCanvas(grid.livePicture(over.picture), over.canvas);

/// Whether [over]'s picture shows more than its cut's canvas: its camera sees
/// past it, and the paper's ink lies over the pasteboard there.
bool pictureShowsPasteboard(SheetPictureOverInk over) {
  // An edge of the one on an edge of the other is the canvas's.
  final frame = over.picture.frame.deflate(0.001);
  return ![
    frame.topLeft,
    frame.topRight,
    frame.bottomRight,
    frame.bottomLeft,
  ].every((corner) => convexContains(over.canvas, corner));
}

/// The view a picture's live composite draws its cut's canvas through: the
/// page's [view] after [canvasToPaper]. Its painter snaps it to the device
/// grid at its own scale ([renderSnappedViewport]).
CanvasViewport pictureCanvasViewport(
  CanvasViewport view,
  Matrix4 canvasToPaper,
) => viewportAfter(view, canvasToPaper);

/// Where [picture]'s raster ([pictureRasterOf]) is laid on screen, its
/// print and its live composite alike: its frame through the page's
/// [view] (F-215, 유저 2026-10-01: 「픽쳐칸 그림은 왼쪽위 0.5픽셀?1픽셀?
/// 이동. 대체 왜?」).
///
/// ↩️The print was moved by the snap the live composite's painter gave
/// the canvas, which it drew straight onto the screen; the composite is a
/// raster of the print's size now, laid here too, so nothing is left to
/// follow. Before that it was the frame cut on the page's grid
/// ([SheetDeviceGrid.printedPicture]): the print pinned its edges to the
/// grid, the composite its canvas's origin, and the brush switch moved the
/// picture by the difference.
Rect pictureLaid(SheetPicture picture, CanvasViewport view) {
  final frame = picture.frame;
  return Rect.fromLTRB(
    view.panX + view.zoom * frame.left,
    view.panY + view.zoom * frame.top,
    view.panX + view.zoom * frame.right,
    view.panY + view.zoom * frame.bottom,
  );
}

/// Where [over] shows its cut's canvas, exactly, on the paper: the
/// camera's frame in its slot, and the canvas in it — what the pen takes
/// for the picture, and what no ink on the paper shows in a print that
/// needs no grid (the PDF).
List<Offset> pictureOutline(SheetPictureOverInk over) {
  final frame = over.picture.frame;
  return convexIntersection([
    frame.topLeft,
    frame.topRight,
    frame.bottomRight,
    frame.bottomLeft,
  ], over.canvas);
}

/// [picture]'s image — what its [SheetPicture.key] names — for a window
/// that draws it [shownHeight] device pixels tall: what the panel's picture
/// law is asked with. An export's pictures are rendered before it prints,
/// and ignore it.
typedef SheetPictureLookup =
    ui.Image? Function(SheetPicture picture, double shownHeight);

/// The images a Canvas printer finds by what a mark names.
class SheetMarkImages {
  const SheetMarkImages({
    this.pictureFor,
    this.imageFor,
    this.inkLaid,
    this.inkPhotosFor,
  });

  final SheetPictureLookup? pictureFor;

  /// A media image by its asset path — the logo, and the files the ink's
  /// photos are drawn from (I-97).
  final SheetImageLookup? imageFor;

  /// The sheet's ink, for an export — drawn over every mark, as the pen
  /// writes over the finished paper.
  final SheetInkLaid? inkLaid;

  /// The photos laid on a window's ink (I-97), for an export, from the
  /// surface its piece of [inkLaid] is of.
  final List<CelPhoto> Function(BrushFrameKey key)? inkPhotosFor;
}

/// The face a sheet sets its words in.
typedef SheetTextStyle =
    TextStyle Function(double size, {required bool bold, required Color color});

/// The size [words] print at: their own, or for [SheetWordsFit.shrink] the
/// largest up to it that sets the line within the slot's width.
///
/// ⛔ONE MEASUREMENT for every printer — the engine's, in [style]'s face;
/// the PDF prints at the size this returns rather than measuring its own
/// glyph runs, the way it prints the lines `conteWrappedLines` broke.
/// Width scales with size, so one measurement at the largest size gives
/// the fitted one; it is rounded DOWN to a tenth of a point so the line
/// never comes out a hair wider than its slot.
double sheetWordsSize(SheetWords words, SheetTextStyle style) {
  if (words.fit != SheetWordsFit.shrink || words.text.isEmpty) {
    return words.size;
  }
  final width = _wordsWidth(
    words.text,
    style(words.size, bold: words.bold, color: Color(words.argb)),
  );
  if (width <= words.slot.width || width <= 0) {
    return words.size;
  }
  return (words.size * words.slot.width / width * 10).floorToDouble() / 10;
}

/// [words] laid as every printer of the screen lays them, in [style]'s face.
TextPainter _wordsLaid(SheetWords words, SheetTextStyle style) => laidOutWords(
  words.text,
  style(
    sheetWordsSize(words, style),
    bold: words.bold,
    color: Color(words.argb),
  ),
  wrapAt: words.fit == SheetWordsFit.wrap ? words.slot.width : null,
  align: switch (words.h) {
    SheetAlign.start => TextAlign.start,
    SheetAlign.center => TextAlign.center,
    SheetAlign.end => TextAlign.right,
  },
);

/// Where each line [words] were typed in — broken by hand, not by their
/// slot — starts down the paper, as they print.
List<double> sheetLineTops(SheetWords words, SheetTextStyle style) {
  final laid = _wordsLaid(words, style);
  final top = words.v.place(words.slot.top, words.slot.height, laid.height);
  final tops = <double>[];
  var at = 0;
  for (final line in words.text.split('\n')) {
    final head = TextPosition(offset: at);
    tops.add(top + laid.getOffsetForCaret(head, Rect.zero).dy);
    at += line.length + 1;
  }
  return tops;
}

/// Where [words]' letters stand on the paper, as they print — none of it past
/// their slot, which clips them.
Rect sheetWordsBox(SheetWords words, SheetTextStyle style) {
  final slot = words.slot;
  final laid = _wordsLaid(words, style);
  return (_wordsAt(words, laid) & laid.size).intersect(slot);
}

/// Where [words], [laid], are set in their slot.
Offset _wordsAt(SheetWords words, TextPainter laid) => Offset(
  words.h.place(words.slot.left, words.slot.width, laid.width),
  words.v.place(words.slot.top, words.slot.height, laid.height),
);

/// How wide [text] sets in [style] — what [sheetWordsSize] shrinks a line
/// to its slot by and [sheetRunOnLines] breaks one at: measured once, in
/// the one glyph cache (the-sheet-lays-its-own-words-every-paint).
double _wordsWidth(String text, TextStyle style) =>
    laidOutGlyph(text, style).width;

/// [line]'s pieces run on ([sheetRunOn] between them), as lines no wider
/// than [width] set in [style]: each broken before the first piece that
/// would pass it, and a piece never split — one wider than [width] alone
/// is a line of its own, which its paper shrinks ([SheetWordsFit.shrink]).
///
/// 🗣️F-632-Q1 (유저 2026-12-02, 「지시 단위로 다음 줄로」): the words keep
/// their size, and the line goes on under itself an instruction whole.
List<String> sheetRunOnLines(
  SheetLine line, {
  required double width,
  required TextStyle style,
}) {
  final lines = <String>[];
  var running = '';
  for (final piece in line) {
    final longer = running.isEmpty ? piece : '$running$sheetRunOn$piece';
    if (running.isNotEmpty && _wordsWidth(longer, style) > width) {
      lines.add(running);
      running = piece;
    } else {
      running = longer;
    }
  }
  return [...lines, if (running.isNotEmpty) running];
}

/// The Canvas printer of [SheetMark]s — the screen's and the PNG's (the PDF
/// replays the same list).
///
/// Fills, rules and pictures are cut on the device grid ([SheetDeviceGrid]),
/// flat fills and rules without anti-aliasing; words, lines and ink are
/// drawn in paper space.
class SheetCanvasPrinter {
  const SheetCanvasPrinter({
    required this.style,
    this.layers,
    this.images = const SheetMarkImages(),
    this.picturesOverInk = const [],
  });

  /// The face the words print in.
  final SheetTextStyle style;

  /// The strata printed, or null for every one.
  final Set<SheetPaintLayer>? layers;

  final SheetMarkImages images;

  /// The pictures the paper's ink yields to: no ink shows where one shows
  /// its cut's canvas, up to the edge its print shows it by (F-216).
  final List<SheetPictureOverInk> picturesOverInk;

  /// Prints [marks] onto [canvas], in their order.
  void paint(
    Canvas canvas,
    Size size,
    ({CanvasViewport? viewport, double devicePixelRatio, Size paper}) sheet,
    Iterable<SheetMark> marks,
  ) {
    final page = _SheetCanvas(
      canvas,
      SheetDeviceGrid.of(size, sheet),
      sheet.viewport,
      this,
    );
    canvas.save();
    if (sheet.viewport != null) {
      canvas.clipRect(Offset.zero & size);
    }
    for (final mark in marks) {
      if (drawsSheetLayer(layers, mark.layer)) {
        page.printMark(mark);
      }
    }
    if (images.inkLaid case final ink?
        when drawsSheetLayer(layers, SheetPaintLayer.ink)) {
      page.printInk(ink);
    }
    canvas.restore();
  }
}

/// One [SheetCanvasPrinter.paint]: the canvas, where its paper lands on the
/// device, and the printer's face and images.
class _SheetCanvas {
  _SheetCanvas(this.canvas, this.grid, this.view, this.printer);

  final Canvas canvas;
  final SheetDeviceGrid grid;

  /// The panel's view, as it is handed in — before the grid snaps it — or
  /// null for an export, which has none.
  final CanvasViewport? view;

  final SheetCanvasPrinter printer;

  void printMark(SheetMark mark) {
    final images = printer.images;
    switch (mark) {
      case SheetFill():
        _fill(mark);
      case SheetRule(:final argb):
        _flat(grid.snapRule(mark), argb);
      case SheetWords():
        _inPaperSpace(() => _words(mark));
      case SheetStroke():
        _inPaperSpace(() => _stroke(mark));
      case SheetPicture():
        _picture(mark);
      case SheetImage(:final assetPath, :final slot):
        final image = images.imageFor?.call(assetPath);
        if (image != null) {
          _inPaperSpace(
            () => paintSheetImageContained(
              canvas,
              image,
              slot,
              FilterQuality.high,
            ),
          );
        }
      case SheetInk(:final key, :final placement):
        final photos = images.inkPhotosFor?.call(key) ?? const <CelPhoto>[];
        if (photos.isNotEmpty) {
          _outOfPictures(
            placement.window,
            () => paintSheetWindowPhotos(
              canvas,
              placement,
              photos: photos,
              photoFiles: images.imageFor,
              displayScale: displayScaleOf(grid.scale, grid.devicePixelRatio),
            ),
          );
        }
    }
  }

  /// The sheet's ink, for an export, out of the pictures over it. The screen
  /// hands none: the engine shows its ink (`SheetInkScreens`).
  void printInk(SheetInkLaid ink) =>
      _outOfPictures(ink.onPaper, () => paintSheetInkLaid(canvas, ink));

  /// [draw], in the paper's own space, of what lies in [window], where no
  /// picture over it shows.
  void _outOfPictures(Rect window, void Function() draw) {
    canvas.save();
    _yieldToPictures(window);
    _inPaperSpace(draw);
    canvas.restore();
  }

  /// No ink of [window] shows where a picture over it shows its cut's
  /// canvas — cut at the edge the print shows that picture by, so the ink's
  /// ring past the edge (`sheetInkApron`) never lies over the picture. An
  /// export's: on screen the ink is printed as the live windows draw it,
  /// and yields where they do ([pictureShowsOnScreen], F-215).
  void _yieldToPictures(Rect window) {
    final over = [
      for (final picture in printer.picturesOverInk)
        if (picture.picture.slot.overlaps(window)) picture,
    ];
    if (over.isEmpty) {
      return;
    }
    var shows = Path()
      ..addRect(
        Rect.fromPoints(
          grid.onDevice(window.topLeft),
          grid.onDevice(window.bottomRight),
        ).inflate(1),
      );
    for (final (:picture, canvas: cut, canvasToPaper: _) in over) {
      shows = Path.combine(
        PathOperation.difference,
        shows,
        grid.pictureCanvas(grid.printedPictureShows(picture), cut),
      );
    }
    canvas.clipPath(shows);
  }

  /// A fill cut on the grid, one colour to the pixel.
  void _fill(SheetFill fill) => _flat(grid.snap(fill.rect), fill.argb);

  void _flat(Rect rect, int argb) {
    canvas.drawRect(
      rect,
      Paint()
        ..color = Color(argb)
        ..isAntiAlias = false,
    );
  }

  /// A picture cut on the grid its window is cut on: its frame filled to
  /// the device pixels the well under it fills ([_fill]).
  ///
  /// 🗣️F-197 (유저 2026-09-27): 「해당컷 채우기로 전면 검정색됫는데 …
  /// 줌하거나 팬할때 그림이랑 실루엣 경계에 흰 여백? 선이 생김」 · 「팬은
  /// 아니고 줌할때마다 생김」. The picture was drawn in paper space over a
  /// well cut on the grid: wherever a zoom put the window's edge inside a
  /// device pixel, the picture covered part of that pixel and the light well
  /// showed through the rest. A pan keeps each edge's place in its pixel
  /// (whole pixels, the snap's phase), so only a zoom ever moved it.
  ///
  /// On screen the print is laid again over that, where the live composite
  /// shows each of its pixels ([pictureLaidAsLive], F-215) and cut at the
  /// window's edge: the copy under it keeps the edge covered whichever way
  /// the composite's snap moves the picture.
  void _picture(SheetPicture picture) {
    final shot = grid.printedPicture(picture);
    final image = printer.images.pictureFor?.call(
      picture,
      shot.height * grid.devicePixelRatio,
    );
    if (image == null) {
      return;
    }
    canvas.save();
    canvas.clipRect(grid.printedPictureShows(picture));
    paintSheetImageIn(
      canvas,
      image,
      shot,
      sheetPictureQuality(image.width, shot, grid.devicePixelRatio),
    );
    final laid = _laidAsLive(picture);
    if (laid != null) {
      paintSheetImageIn(
        canvas,
        image,
        laid,
        sheetPictureQuality(image.width, laid, grid.devicePixelRatio),
      );
    }
    canvas.restore();
  }

  /// Where [picture]'s live composite lays its raster, on screen
  /// ([pictureLaid]) — null for an export, and for a picture no ink yields
  /// to, which has no live composite.
  Rect? _laidAsLive(SheetPicture picture) {
    final shown = view;
    if (shown == null ||
        !printer.picturesOverInk.any((over) => over.picture == picture)) {
      return null;
    }
    return pictureLaid(picture, shown);
  }

  /// A line, anti-aliased: a camera's frame may be turned, and no grid
  /// holds a turned edge.
  void _stroke(SheetStroke stroke) {
    if (stroke.points.length < 2) {
      return;
    }
    canvas.drawPath(
      Path()..addPolygon(stroke.points, stroke.closed),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke.width
        ..strokeJoin = StrokeJoin.miter
        ..color = Color(stroke.argb),
    );
  }

  void _inPaperSpace(VoidCallback draw) {
    canvas.save();
    grid.enterPaperSpace(canvas);
    draw();
    canvas.restore();
  }

  /// Words wrapped to their slot's width, clipped to it, set where they are
  /// told. The layout is [TextPainter]'s — the conte's PDF prints the lines
  /// this very layout breaks (`conteWrappedLines`), and aligns EACH line the
  /// way [TextAlign] does here, so a wrapped title centres line by line on
  /// both. Set once, in the one glyph cache ([laidOutWords]).
  void _words(SheetWords words) {
    if (words.printsNothing) {
      return;
    }
    final slot = words.slot;
    final painter = _wordsLaid(words, printer.style);
    canvas.save();
    if (words.turn != 0) {
      canvas.translate(slot.left, slot.top);
      canvas.rotate(words.turn);
      canvas.translate(-slot.left, -slot.top);
    }
    canvas.clipRect(slot);
    painter.paint(canvas, _wordsAt(words, painter));
    canvas.restore();
  }
}
