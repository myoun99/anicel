import 'dart:typed_data';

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
import 'package:anicel/src/services/playback/frame_demand.dart'
    show FrameGhosts;
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/panel_pictures.dart';

import '../helpers/a_canvas_standing_on_a_frame.dart';

/// 🗣️a-row-picture-waits-for-the-bake-after-pen-up (유저 2026-12-04):
/// 「굽는거 관계없이 펜업하면 바로 보이게」 — a big row's picture of its cel
/// is a picture on screen now: laid before the frames the warmer makes
/// ahead, as the frame a screen stands on is (`FramePictures.makeShown`).
/// ↩️It was laid as one made ahead, behind every warmer's lay asked before
/// it.
void main() {
  opensTheEnginesScreens();
  const canvas = CanvasSize(width: 1536, height: 1536);
  const frames = 7;

  FrameId celOf(int frame) => FrameId('f$frame');

  /// Every tile of [canvas] inked, so a frame of it is no quick lay.
  BitmapSurface inked(int shade) {
    final tiles = <({TileCoord coord, BitmapTile tile})>[];
    for (var y = 0; y * defaultCelTileSize < canvas.height; y += 1) {
      for (var x = 0; x * defaultCelTileSize < canvas.width; x += 1) {
        final pixels = Uint8List(defaultCelTileSize * defaultCelTileSize * 4);
        for (var at = 0; at < pixels.length; at += 4) {
          pixels
            ..[at] = shade
            ..[at + 3] = 255;
        }
        tiles.add((
          coord: TileCoord(x: x, y: y),
          tile: BitmapTile(size: defaultCelTileSize, pixels: pixels),
        ));
      }
    }
    return BitmapSurface(canvasSize: canvas).putTiles(tiles);
  }

  /// One row, a cel of its own inked at every frame: each frame another
  /// picture.
  EditorSessionManager aRowOfCels() {
    final session = EditorSessionManager(
      initialProject: Project(
        id: const ProjectId('cels'),
        name: 'Cels',
        cameraSize: canvas,
        createdAt: DateTime.utc(2026, 12, 4),
        tracks: [
          Track(
            id: const TrackId('track'),
            name: 'Video',
            cuts: [
              Cut(
                id: const CutId('c'),
                name: '1',
                duration: frames,
                canvasSize: canvas,
                layers: [
                  Layer(
                    id: const LayerId('a'),
                    name: 'a',
                    kind: LayerKind.animation,
                    frames: [
                      for (var frame = 0; frame < frames; frame += 1)
                        Frame(id: celOf(frame), duration: 1),
                    ],
                    timeline: {
                      for (var frame = 0; frame < frames; frame += 1)
                        frame: TimelineExposure.drawing(
                          celOf(frame),
                          length: 1,
                        ),
                    },
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
    final store = session.renderCaches.brushFrameStore;
    final cut = session.requireActiveCut;
    for (var frame = 0; frame < frames; frame += 1) {
      store.storeBakedSurface(
        session.brushFrameKeyForCut(
          cut,
          const LayerId('a'),
          PictureId.first(celOf(frame)),
        ),
        inked(30 * frame),
      );
    }
    return session;
  }

  testWidgets('🚨a big row\'s picture is laid before the frames asked ahead '
      'of it, not behind them', (tester) async {
    await tester.runAsync(() async {
      final session = aRowOfCels();
      addTearDown(session.dispose);
      final cut = session.requireActiveCut;
      final warmed = session.playbackRig.framePictures;
      var landed = 0;
      final ahead = [
        for (var frame = 1; frame < frames; frame += 1)
          warmed
              .make((
                cut: cut,
                frameIndex: frame,
                paintPaper: true,
                ghosts: FrameGhosts.none,
              ), shouldAbort: () => false)
              .then((made) {
                expect(made, isTrue, reason: '⛔전제: frame $frame made');
                landed += 1;
              }),
      ];

      final picture = await PanelPictures(session: session).cel(
        cut,
        session.brushFrameKeyForCut(
          cut,
          const LayerId('a'),
          PictureId.first(celOf(0)),
        ),
        0,
        width: 16,
      );
      final landedBefore = landed;
      picture.dispose();
      await Future.wait(ahead);

      expect(landed, frames - 1, reason: 'LIVENESS: every frame ahead made');
      expect(
        landedBefore,
        lessThan(frames - 1),
        reason: 'asked after them all, the row\'s picture came before the '
            'last of them',
      );
    });
  });
}
