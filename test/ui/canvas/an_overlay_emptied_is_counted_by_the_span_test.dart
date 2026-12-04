import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/core/stroke_by_the_span.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/services/brush_live_stroke_rasterizer.dart';
import 'package:anicel/src/ui/canvas/active_stroke_overlay.dart';

/// 🔬F-642 (검증/서피스 2026-12-04 04:2x): a rectangle dragged and held went
/// from the screen at its press +1.26–1.33 s, the overlay never said to
/// empty in a widget test — the span's row of the overlay emptied
/// ([StrokeDid.cleared]) says whether it did in the app.
void main() {
  const tileSize = defaultCelTileSize;
  const canvasSize = CanvasSize(width: 4 * tileSize, height: 4 * tileSize);
  final tile = BitmapTile.blank(size: tileSize);
  const pressedAt = 9000000;

  setUp(() {
    StrokeByTheSpan.debugMicros = () => pressedAt;
    StrokeByTheSpan.forget();
    StrokeByTheSpan.pressed();
  });
  tearDown(() {
    StrokeByTheSpan.debugMicros = null;
    StrokeByTheSpan.forget();
  });

  ActiveStrokeOverlayModel overlayOn() {
    final model = ActiveStrokeOverlayModel(tileSize: tileSize)
      ..preBlendBase = BitmapSurface(canvasSize: canvasSize, tileSize: tileSize);
    addTearDown(model.dispose);
    return model;
  }

  ActiveStrokeOverlayModel showing() => overlayOn()
    ..showResultTiles([PromotedStrokeTile(TileCoord(x: 1, y: 1), tile, 1)]);

  int cleared() => StrokeByTheSpan.counted(StrokeDid.cleared).first;

  /// Who the span says emptied the overlay first ([StrokeByTheSpan.emptied]).
  String emptiedBy() {
    final lines = StrokeByTheSpan.lines();
    return lines[lines.length - 2];
  }

  test('an overlay that showed tiles and is reset is counted emptied; one '
      'that showed none is not', () {
    overlayOn().reset();
    expect(cleared(), 0, reason: 'it showed nothing to empty');

    final model = showing();
    expect(model.shownTiles, isNotEmpty, reason: '⛔premise: it shows');
    model.reset();

    expect(cleared(), 1);
    expect(emptiedBy(), contains('+0 ms  reset < '));
  });

  test('a stroke staged with no tile, shown in place of tiles shown, is '
      'counted emptied', () {
    final model = showing();

    model.showStaged(const []);

    expect(model.shownTiles, isEmpty, reason: '⛔premise: it emptied');
    expect(cleared(), 1);
    expect(
      emptiedBy(),
      contains('+0 ms  showStaged < '),
    );
  });
}
