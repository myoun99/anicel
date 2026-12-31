import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../../models/canvas_point.dart';
import '../../models/canvas_viewport.dart';
import '../dashed_path.dart';
import 'ants_on_texels.dart';
import 'canvas_viewport_offset.dart';
import 'raster_picture.dart';
import 'repeated_tile.dart';
import 'strip_turns.dart';

/// THE ANTS OF A LINE UNDER THE HAND, LAID ONCE WHERE THE LINE HAS BEEN: a
/// strip a screen pixel wide along it, white, its black dashes read off a
/// tile ([antsDashes]) by the way along the line.
///
/// 🗣️유저 2026-12-31 (card an-outline-drawn-by-hand-keeps-up-with-the-
/// cursor): 「지금 사실상 브러시보다 선택도구의 개미행렬선택이 더 느리거든?
/// 긋는동안? 벡터니까 이게 더 빨라야하고 이건 거의 커서랑 동일한곳에
/// 있을수준으로 빨라야할거같은데」.
///
/// 🗣️F-65: 「흰색바탕에 검정 개미가 지나가도록. **앞으로 개미행렬은 이 공통
/// ui를 사용**」 — the white is what keeps the black readable on dark
/// artwork, and the black what keeps the white readable on light: the pair
/// is the line, as it is a standing selection's (`AntsRound`).
///
/// ↩️The line was a path stroked white and its dashes cut out of it, one
/// after another, at every frame — the whole line again for each point it
/// grew by, and for every step of the march. 🔬On the Surface (release,
/// 2026-12-31) a frame of a line of 200 · 2,000 · 8,000 points took the UI
/// thread 0.57 · 1.9 · 6.6 ms; laid so, 0.02 · 0.03 · 0.08.
///
/// The line grows in place and is laid [_piece] points at a time. A piece
/// whose every point has another after it stands ([_whole]); what is past
/// the last of them, and the way on from there that is not the line's for
/// good — back to where an outline began, or to the cursor — is laid at
/// each painting. The march moves the tile and no piece.
///
/// ⚠️The dashes are where [DashPattern.spansAlong] puts them, but for the
/// piece of one before the line's start, which the tile shows.
final class AntsStrip {
  AntsStrip(this.line);

  /// How wide a line's ants are, in the screen's logical pixels.
  static const double aPixel = 1;

  static const int _piece = 128;

  static final _tile = RepeatedTile(_drawTile);

  /// How many points have been laid, by every strip.
  @visibleForTesting
  static int debugLaid = 0;

  /// The line, which may have grown since it was laid.
  final List<CanvasPoint> line;

  /// The same ants as they lie on a target of the engine's.
  late final AntsOnTexels onTexels = AntsOnTexels(line, width: aPixel);

  final List<ui.Vertices> _whole = [];

  /// How far along the pattern each piece of [_whole] starts, and the one
  /// after them.
  final List<double> _from = [0];

  /// What [_whole] was laid for: the line as this view shows it, so wide.
  CanvasViewport? _view;
  double _width = aPixel;

  /// Draws the first [length] points of the line and [then], the way on from
  /// them, as [view] shows them — [phase] along the march. [closed] where
  /// [then] ends at the line's first point.
  void paint(
    ui.Canvas canvas, {
    required int length,
    required List<CanvasPoint> then,
    required bool closed,
    required CanvasViewport view,
    required double phase,
    double width = aPixel,
  }) {
    if (view != _view || width != _width) {
      _letGo();
      _view = view;
      _width = width;
    }
    while ((_whole.length + 1) * _piece + 1 < length) {
      final first = _whole.length * _piece;
      final laid = _laid(
        [
          for (var i = first; i <= first + _piece; i += 1)
            view.canvasToViewportOffset(line[i]),
        ],
        before: first == 0
            ? null
            : view.canvasToViewportOffset(line[first - 1]),
        beyond: view.canvasToViewportOffset(line[first + _piece + 1]),
        from: _from.last,
        width: width,
      );
      _whole.add(laid.strip);
      _from.add(laid.to % antsDashes.period);
    }
    final first = _whole.length * _piece;
    final end = _laid(
      [
        for (var i = first; i < length; i += 1)
          view.canvasToViewportOffset(line[i]),
        for (final point in then) view.canvasToViewportOffset(point),
      ],
      before: first == 0 ? null : view.canvasToViewportOffset(line[first - 1]),
      beyond: closed ? view.canvasToViewportOffset(line[1]) : null,
      from: _from.last,
      width: width,
    );
    march(canvas, [..._whole, end.strip], phase);
    end.strip.dispose();
  }

  /// Draws [strips], laid along a line, with the ants [phase] along their
  /// march.
  static void march(
    ui.Canvas canvas,
    List<ui.Vertices> strips,
    double phase,
  ) {
    final shader = _tile.shaderFrom(-phase);
    final paint = ui.Paint()..shader = shader;
    for (final strip in strips) {
      canvas.drawVertices(strip, ui.BlendMode.srcOver, paint);
    }
    shader.dispose();
  }

  void _letGo() {
    for (final piece in _whole) {
      piece.dispose();
    }
    _whole.clear();
    _from.length = 1;
  }

  /// The strip along [points], the pattern [from] into its period where they
  /// begin, and how far into it they end ([StripTurns.lay]).
  static ({ui.Vertices strip, double to}) _laid(
    List<ui.Offset> points, {
    required ui.Offset? before,
    required ui.Offset? beyond,
    required double from,
    required double width,
  }) {
    debugLaid += points.length;
    final turns = StripTurns(width / 2);
    final to = turns.lay(points, before: before, beyond: beyond, from: from);
    return (strip: turns.vertices(), to: to);
  }

  /// One period of [antsDashes] over the white they march on.
  static ui.Image _drawTile() {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder)
      ..drawColor(const ui.Color(0xFFFFFFFF), ui.BlendMode.src)
      ..drawRect(
        ui.Rect.fromLTWH(0, 0, antsDashes.on, 1),
        ui.Paint()..color = antsColour,
      );
    return rasterPicture(recorder, antsDashes.period.round(), 1);
  }
}
