import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/brush_history_policy.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/brush_frame_edit_session_store.dart';
import 'package:anicel/src/services/brush_frame_editing_coordinator.dart';
import 'package:anicel/src/services/brush_frame_store.dart';

void main() {
  const canvasSize = CanvasSize(width: 8, height: 8);

  BrushFrameKey key(String frameId) => BrushFrameKey(
    projectId: const ProjectId('project'),
    trackId: const TrackId('track'),
    cutId: const CutId('cut'),
    layerId: const LayerId('layer'),
    pictureId: PictureId.first(FrameId(frameId)),
  );

  BrushFrameEditingCoordinator coordinator() {
    return BrushFrameEditingCoordinator(
      initialFrameKey: key('frame-a'),
      frameStore: BrushFrameStore(),
      sessionStore: BrushFrameEditSessionStore(
        canvasSize: canvasSize,
        tileSize: 128,
      ),
      historyPolicy: const BrushHistoryPolicy(),
    );
  }

  /// The cut's cels laid at [size], as its resize step lays them, and the
  /// canvas gone along to it.
  void resize(BrushFrameEditingCoordinator c, CanvasSize size) {
    c.frameStore.adoptCutCanvasSize(
      cutId: const CutId('cut'),
      canvasSize: size,
    );
    c.adoptCanvasSize(size);
  }

  group('a canvas gone along to its cut\'s new size', () {
    test('rebuilds the active session surface at the new size', () {
      final c = coordinator();
      c.commitSourceStroke(sourceDabs: [_dab(x: 1, y: 1)]);
      expect(_alphaAt(c, x: 1, y: 1), greaterThan(0));

      resize(c, const CanvasSize(width: 12, height: 12));

      final surface = c.activeSessionState.canvasState.currentSurface;
      expect(surface.canvasSize, const CanvasSize(width: 12, height: 12));
      expect(_alphaAt(c, x: 1, y: 1), greaterThan(0));
    });

    test('shrinking crops the raster (PS semantics) — surviving pixels '
        'stay byte-true; the resize COMMAND owns restoration via its '
        'reference snapshot', () {
      final c = coordinator();
      // One dab inside the shrunken bounds, one outside.
      c.commitSourceStroke(sourceDabs: [_dab(x: 1, y: 1)]);
      c.commitSourceStroke(sourceDabs: [_dab(x: 6, y: 6)]);

      resize(c, const CanvasSize(width: 4, height: 4));
      expect(_alphaAt(c, x: 1, y: 1), greaterThan(0));
      expect(
        c.activeSessionState.canvasState.currentSurface.canvasSize,
        const CanvasSize(width: 4, height: 4),
      );

      // Growing back keeps the surviving content; the cropped tile is
      // gone (raster truth — ResizeCutCanvasCommand's undo restores it).
      resize(c, canvasSize);
      expect(_alphaAt(c, x: 1, y: 1), greaterThan(0));
    });

    test('same size is a no-op that keeps session state', () {
      final c = coordinator();
      c.commitSourceStroke(sourceDabs: [_dab(x: 1, y: 1)]);
      final before = c.activeSessionState;

      resize(c, canvasSize);

      expect(identical(c.activeSessionState, before), isTrue);
    });

    test('no display cache survives a resize at the OLD size', () {
      final c = coordinator();
      final frameA = c.activeFrameKey;
      c.commitSourceStroke(sourceDabs: [_dab(x: 1, y: 1)]);
      c.selectFrame(key('frame-b'));
      c.commitSourceStroke(sourceDabs: [_dab(x: 2, y: 2)]);
      expect(c.frameStore.hasValidDisplayCache(frameA), isTrue);

      resize(c, const CanvasSize(width: 12, height: 12));

      // The active frame's session rebuild immediately donates a fresh
      // preview at the NEW size…
      final active = c.frameStore.displayCacheOrNull(c.activeFrameKey)!;
      expect(active.isValid, isTrue);
      expect(
        active.previewSurface.canvasSize,
        const CanvasSize(width: 12, height: 12),
      );
      // …while inactive frames' old-size caches are simply dropped (they
      // rebuild lazily on selection).
      expect(c.frameStore.displayCacheOrNull(frameA), isNull);
    });

    test('inactive frames rebuild lazily when selected after resize', () {
      final c = coordinator();
      c.commitSourceStroke(sourceDabs: [_dab(x: 1, y: 1)]);
      c.selectFrame(key('frame-b'));
      c.commitSourceStroke(sourceDabs: [_dab(x: 2, y: 2)]);

      resize(c, const CanvasSize(width: 12, height: 12));
      c.selectFrame(key('frame-a'));

      expect(
        c.activeSessionState.canvasState.currentSurface.canvasSize,
        const CanvasSize(width: 12, height: 12),
      );
      expect(_alphaAt(c, x: 1, y: 1), greaterThan(0));
    });

    // R27: canvas sizes are per cut, and a cel takes a new size from its
    // own cut's resize alone — laying another cut's cel on this canvas
    // would crop it to a size that is not its own. ↩️Its session seeded
    // blank till 2026-12-31, and an undo that came before the canvas
    // followed the cut took the blank for the cel.
    test('🚨a cel of ANOTHER size is never laid on the canvas: its session '
        'stands on the cel exactly as it was', () {
      final c = coordinator();
      final other = key('frame-other');
      BrushFrameEditingCoordinator(
        initialFrameKey: other,
        frameStore: c.frameStore,
        sessionStore: BrushFrameEditSessionStore(
          canvasSize: const CanvasSize(width: 16, height: 16),
          tileSize: 128,
        ),
        historyPolicy: const BrushHistoryPolicy(),
      ).commitSourceStroke(sourceDabs: [_dab(x: 13, y: 13)]);
      final kept = c.frameStore.bakedSurfaceOrNull(other)!;

      c.selectFrame(other);

      expect(c.activeSessionState.canvasState.currentSurface, same(kept));
      expect(identical(c.frameStore.bakedSurfaceOrNull(other), kept), isTrue);
    });
  });
}

BrushDab _dab({required int x, required int y}) => BrushDab(
  center: CanvasPoint(x: x.toDouble(), y: y.toDouble()),
  color: 0xFF000000,
  size: 2,
  opacity: 1,
  flow: 1,
  hardness: 1,
  tipShape: BrushTipShape.round,
  pressure: 1,
  sequence: 0,
);

int _alphaAt(
  BrushFrameEditingCoordinator coordinator, {
  required int x,
  required int y,
}) {
  final surface = coordinator.activeSessionState.canvasState.currentSurface;
  final tileSize = surface.tileSize;
  final tile = surface.tileAt(TileCoord(x: x ~/ tileSize, y: y ~/ tileSize));
  if (tile == null) {
    return 0;
  }
  final offset = tile.byteOffsetForPixel(x: x % tileSize, y: y % tileSize);
  return tile.pixels[offset + 3];
}
