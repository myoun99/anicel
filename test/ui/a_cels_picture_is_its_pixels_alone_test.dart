import '../helpers/a_canvas_standing_on_a_frame.dart';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/panel_pictures.dart';

/// 🗣️I-187-Q8 (유저 2026-12-02): 「이 레이어랑 프레임 썸네일은 순수한 그림만을
/// 보여주는것임. 즉 다른거없이 그 레이어의 그림만 보임」 — a cel's picture is
/// its own pixels over its cut's canvas: through no camera, at full
/// strength whatever its row's look, with nothing of the rows over or under
/// it and no paper — clear where it is clear.
void main() {
  opensTheEnginesScreens();
  const canvas = CanvasSize(width: 64, height: 64);

  /// A tile [canvas] wide whose pixels [inked] says are, in [rgb].
  BitmapSurface surface(bool Function(int x, int y) inked, int rgb) {
    final pixels = Uint8List(defaultCelTileSize * defaultCelTileSize * 4);
    for (var y = 0; y < 64; y += 1) {
      for (var x = 0; x < 64; x += 1) {
        if (!inked(x, y)) {
          continue;
        }
        final at = (y * defaultCelTileSize + x) * 4;
        pixels[at] = (rgb >> 16) & 0xFF;
        pixels[at + 1] = (rgb >> 8) & 0xFF;
        pixels[at + 2] = rgb & 0xFF;
        pixels[at + 3] = 255;
      }
    }
    return BitmapSurface(canvasSize: canvas).putTiles([
      (
        coord: TileCoord(x: 0, y: 0),
        tile: BitmapTile(size: defaultCelTileSize, pixels: pixels),
      ),
    ]);
  }

  Layer row(String id, {double opacity = 1}) => Layer(
    id: LayerId(id),
    name: id,
    kind: LayerKind.animation,
    opacity: opacity,
    frames: [Frame(id: FrameId('$id-f'), duration: 1, strokes: const [])],
    timeline: {0: TimelineExposure.drawing(FrameId('$id-f'), length: 2)},
  );

  /// Row `a` — a quarter strength, its cel inked black on its left half —
  /// under row `over`, inked red everywhere; a camera smaller than the
  /// canvas.
  EditorSessionManager rows() {
    final session = EditorSessionManager(
      initialProject: Project(
        id: const ProjectId('cels'),
        name: 'Cels',
        cameraSize: const CanvasSize(width: 32, height: 32),
        createdAt: DateTime.utc(2026, 12, 2),
        tracks: [
          Track(
            id: const TrackId('track'),
            name: 'Video',
            cuts: [
              Cut(
                id: const CutId('c'),
                name: '1',
                duration: 2,
                canvasSize: canvas,
                layers: [row('a', opacity: 0.25), row('over')],
              ),
            ],
          ),
        ],
      ),
    );
    final store = session.renderCaches.brushFrameStore;
    final cut = session.requireActiveCut;
    store.storeBakedSurface(
      session.brushFrameKeyForCut(cut, const LayerId('a'), const FrameId('a-f')),
      surface((x, _) => x < 32, 0x000000),
    );
    store.storeBakedSurface(
      session.brushFrameKeyForCut(
        cut,
        const LayerId('over'),
        const FrameId('over-f'),
      ),
      surface((_, _) => true, 0xFF0000),
    );
    return session;
  }

  testWidgets('🚨a cel\'s picture is its own pixels over the whole canvas — '
      'at full strength, nothing of the row over it, no paper; and no frame '
      'picture made for it stays', (tester) async {
    await tester.runAsync(() async {
      final session = rows();
      addTearDown(session.dispose);
      final cut = session.requireActiveCut;
      final image = await PanelPictures(session: session).cel(
        cut,
        session.brushFrameKeyForCut(
          cut,
          const LayerId('a'),
          const FrameId('a-f'),
        ),
        1,
        width: 16,
      );
      expect(
        (image.width, image.height),
        (16, 16),
        reason: 'the canvas\'s shape, not the camera\'s',
      );
      final bytes = (await image.toByteData(
        format: ui.ImageByteFormat.rawStraightRgba,
      ))!;
      image.dispose();
      int alphaAt(int x, int y) => bytes.getUint8((y * 16 + x) * 4 + 3);
      int redAt(int x, int y) => bytes.getUint8((y * 16 + x) * 4);
      // The canvas's left quarter — past the camera, which sees its middle
      // — and its right, each a pixel clear of the edges the reduction
      // reads past.
      expect(alphaAt(2, 8), 255, reason: 'its ink, at full strength');
      expect(redAt(2, 8), 0, reason: 'black: nothing of the red row over it');
      expect(alphaAt(13, 8), 0, reason: 'clear where it is clear — no paper');
      expect(
        session.playbackRig.framePictures.store.estimatedBytes,
        0,
        reason: 'a frame picture made for the cel alone is let go',
      );
    });
  });
}
