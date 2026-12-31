import 'dart:typed_data';
import 'dart:ui' as ui;

import '../../native/lost_screen.dart';
import 'display_resample.dart' show drawShadedRect;

/// A SMALL PICTURE REPEATED OVER WHATEVER IS DRAWN WITH IT: one period of a
/// pattern, repeated both ways from the origin of whatever space the canvas
/// is in, so it zooms and pans with what it lies on — the checker of an
/// absent plane (`paintAbsentPlane`), the fill range's mark
/// (`FillRangeMark`), the ants' dashes (`AntsStrip`). Nearest: a cell has
/// an edge, not a ramp.
///
/// 🚨MADE AGAIN EACH TIME THE SCREEN STANDS AGAIN IN A CONTEXT MADE ANEW
/// (board the-screen-stands-again-but-the-apps-own-pictures-do-not, 검증
/// 2026-11-26): the tile was drawn in the context that went, and draws
/// empty in the new one.
///
/// ↩️The two checkers each made their own shader so, till the ants' was the
/// third (card near-miss-copies-with-no-single-owner, 2026-12-04: 「the
/// third is the one that makes them one maker」).
final class RepeatedTile {
  RepeatedTile(this._draw);

  /// One period of the pattern, drawn.
  final ui.Image Function() _draw;

  final _stands = ScreenStandsSeen();
  ui.Image? _tile;
  ui.ImageShader? _shader;

  /// Fills [rect] with it, repeated from the origin, the rect's edge cut by
  /// [antiAlias] — ⛔the one way a rect is filled with it, for no shader is
  /// handed out for one ([drawShadedRect]'s limit).
  void fill(ui.Canvas canvas, ui.Rect rect, {bool antiAlias = true}) {
    final tile = _tileNow;
    drawShadedRect(
      canvas,
      rect,
      ui.Paint()
        ..shader = _shader ??= _repeated(tile, 0)
        ..isAntiAlias = antiAlias,
    );
  }

  /// The tile repeated from [x] along the first axis — a pattern that
  /// marches, along a strip of triangles. The caller's to dispose of.
  ui.ImageShader shaderFrom(double x) => _repeated(_tileNow, x);

  ui.Image get _tileNow {
    if (_stands.stoodSince) {
      _shader?.dispose();
      _shader = null;
      _tile?.dispose();
      _tile = null;
    }
    return _tile ??= _draw();
  }

  static ui.ImageShader _repeated(ui.Image tile, double x) => ui.ImageShader(
    tile,
    ui.TileMode.repeated,
    ui.TileMode.repeated,
    Float64List(16)
      ..[0] = 1
      ..[5] = 1
      ..[10] = 1
      ..[12] = x
      ..[15] = 1,
    filterQuality: ui.FilterQuality.none,
  );
}
