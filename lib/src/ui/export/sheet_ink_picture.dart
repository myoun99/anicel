import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import '../../models/bitmap_surface.dart';
import '../../models/brush_frame_key.dart';
import '../../models/cel_photo.dart';
import '../../models/dirty_region.dart';
import '../../models/sheet_marks.dart';
import '../../services/brush_stroke_blend.dart' show bitmapSurfaceRegionPixels;
import '../../services/cel_text_laying.dart' show celSurfaceWithTextsLaid;
import '../../services/straight_rgba_image.dart'
    show decodeStraightRgbaImageOnAWorker;
import '../canvas/chained_picture.dart' show chainedPictureOf;
import '../sheet_painting.dart' show SheetInkLaid;

/// A sheet's ink for an export: what each of its windows shows of its own
/// surface, side by side on ONE raster of the paper, a pixel of it a pixel
/// of the ink.
///
/// 🚨TWO WINDOWS THAT MEET ARE ONE LINE OF INK (card
/// a-stroke-over-two-rows-of-a-sheet-shows-a-seam, 2027-01-02): a stroke
/// over two of them is kept in two pieces, each cut at the edge they share
/// (`sheetInkRegions`), and no edge lies on a pixel — a conte's row is no
/// whole number of them. ↩️Each window was drawn by itself, its edge soft
/// where it fell in a pixel, and the paper showed between the two: 🔬a
/// black stroke came out at 70 of 255 over the edge at the paper's own
/// size. Here each window takes the whole pixels nearest its own, so every
/// one is exactly one window's, and what prints them draws one picture.
final class SheetInkPaper {
  SheetInkPaper(Iterable<SheetInk> windows, {this.corner = ui.Offset.zero})
    : windows = [...windows] {
    for (final window in this.windows) {
      final box = _pixelsOf(window.placement);
      _bounds = _bounds?.union(box) ?? box;
    }
  }

  /// The windows, bottom of the stack first: one that lies over another
  /// takes its pixels, as on screen.
  final List<SheetInk> windows;

  /// The paper's own corner, which the raster's pixels are counted from: a
  /// timesheet's page lies down its stack, at no whole pixel, and its ink
  /// counted from the stack's corner came out a part of a pixel off its
  /// paper's, and soft.
  final ui.Offset corner;

  /// The photos laid on each window's surface (I-97), which lie under all
  /// the ink and are drawn from their files.
  final Map<BrushFrameKey, List<CelPhoto>> photos = {};

  DirtyRegion? _bounds;
  final Set<BrushFrameKey> _laid = {};

  /// The windows no ink was laid in: a paper whose reading stopped goes on
  /// from there.
  Iterable<SheetInk> get bare =>
      windows.where((window) => !_laid.contains(window.key));

  /// The raster, straight, red first — none till some ink was laid.
  Uint8List? _pixels;

  /// Whether any window has ink to show.
  bool get hasInk => _pixels != null;

  int get width => _bounds!.rightExclusive - _bounds!.left;
  int get height => _bounds!.bottomExclusive - _bounds!.top;

  /// The pixels laid, for a file that keeps them as they are.
  Uint8List get pixels => _pixels!;

  /// Where the raster lies on the paper.
  ui.Rect get onPaper {
    final scale = windows.first.placement.scale;
    return ui.Rect.fromLTRB(
      _bounds!.left / scale,
      _bounds!.top / scale,
      _bounds!.rightExclusive / scale,
      _bounds!.bottomExclusive / scale,
    ).shift(corner);
  }

  /// Lays what [window] shows of its [surface], with the texts it carries
  /// over its ink ([celSurfaceWithTextsLaid]), and notes its photos.
  void lay(SheetInk window, BitmapSurface surface) {
    _laid.add(window.key);
    if (surface.photos.isNotEmpty) {
      photos[window.key] = surface.photos;
    }
    assert(window.placement.stretch == 1, 'no sheet stretches its ink');
    final box = _pixelsOf(window.placement);
    final shown = window.placement.surfaceRect;
    // The pixels it keeps, each whole: the ones whose middle lies in it
    // (`CanvasSelectionRegion.maskFor`, which cuts a stroke at its edge).
    // The last stands for one more where the box is one longer.
    final from = (shown.left.round(), shown.top.round());
    final (columns, rows) = (
      (shown.right.round() - from.$1).clamp(1, box.rightExclusive - box.left),
      (shown.bottom.round() - from.$2).clamp(
        1,
        box.bottomExclusive - box.top,
      ),
    );
    final ink = bitmapSurfaceRegionPixels(
      celSurfaceWithTextsLaid(surface),
      DirtyRegion(
        left: from.$1,
        top: from.$2,
        rightExclusive: from.$1 + columns,
        bottomExclusive: from.$2 + rows,
      ),
    );
    final bounds = _bounds!;
    final into = _pixels ??= Uint8List(width * height * 4);
    for (var y = box.top; y < box.bottomExclusive; y += 1) {
      final row = (y - box.top).clamp(0, rows - 1) * columns * 4;
      final at = ((y - bounds.top) * width + box.left - bounds.left) * 4;
      into.setRange(at, at + columns * 4, ink, row);
      for (var x = columns; x < box.rightExclusive - box.left; x += 1) {
        into.setRange(
          at + x * 4,
          at + x * 4 + 4,
          ink,
          row + (columns - 1) * 4,
        );
      }
    }
  }

  /// What was laid as the picture a sheet lays reduced, premultiplied on a
  /// worker and uploaded ([decodeStraightRgbaImageOnAWorker]) and so with
  /// its chain ([chainedPictureOf]) — null where no window has ink. The
  /// caller's to dispose.
  ///
  /// ↩️It was composed from its tiles' pictures, a block that had none
  /// premultiplied by the C engine (`composeTiledSurfaceImage`) — until an
  /// export left the C premultiply (export-on-engine ⑶-2b, 2026-11-12).
  Future<SheetInkLaid?> picture() async {
    final laid = _pixels;
    if (laid == null) {
      return null;
    }
    final uploaded = await decodeStraightRgbaImageOnAWorker(
      rgba: laid,
      width: width,
      height: height,
    );
    try {
      return (picture: chainedPictureOf(uploaded), onPaper: onPaper);
    } finally {
      // Safe once drawn into the render: the draw holds its own claim.
      uploaded.dispose();
    }
  }

  /// The pixels [placement]'s window takes: its edges each on the nearest,
  /// so two windows that meet meet there too.
  DirtyRegion _pixelsOf(SheetInkPlacement placement) {
    final window = placement.window.shift(-corner);
    final scale = placement.scale;
    final left = (window.left * scale).round();
    final top = (window.top * scale).round();
    return DirtyRegion(
      left: left,
      top: top,
      rightExclusive: math.max(left + 1, (window.right * scale).round()),
      bottomExclusive: math.max(top + 1, (window.bottom * scale).round()),
    );
  }
}
