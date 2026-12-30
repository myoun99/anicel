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
import 'package:anicel/src/models/project_background.dart';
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
/// it.
///
/// 🗣️I-187-Q12 (유저 2026-12-02): 「그림이 존재하면 블록이 원래색 돌아가듯이
/// 배경이 캔버스용지색대로.」 — on the paper as the canvas shows it, clear
/// where the paper is off. ↩️Q8 was read as no paper: clear where it is
/// clear.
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
    frames: [Frame(id: FrameId('$id-f'), duration: 1)],
    timeline: {0: TimelineExposure.drawing(FrameId('$id-f'), length: 2)},
  );

  /// Row `a` — a quarter strength, its cel inked black on the canvas's left
  /// quarter, which the camera does not see — under row `over`, inked red
  /// everywhere; a camera smaller than the canvas, and of another shape.
  EditorSessionManager rows() {
    final session = EditorSessionManager(
      initialProject: Project(
        id: const ProjectId('cels'),
        name: 'Cels',
        cameraSize: const CanvasSize(width: 32, height: 16),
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
      session.brushFrameKeyForCut(
        cut,
        const LayerId('a'),
        const PictureId.first(FrameId('a-f')),
      ),
      surface((x, _) => x < 16, 0x000000),
    );
    store.storeBakedSurface(
      session.brushFrameKeyForCut(
        cut,
        const LayerId('over'),
        const PictureId.first(FrameId('over-f')),
      ),
      surface((_, _) => true, 0xFF0000),
    );
    return session;
  }

  /// Row `a`'s cel's picture, 16 pixels wide: its size, and each pixel's
  /// straight RGBA ([rgbaAt]).
  Future<({ui.Size size, List<int> Function(int x, int y) rgbaAt})> celOf(
    EditorSessionManager session,
  ) async {
    final cut = session.requireActiveCut;
    final image = await PanelPictures(session: session).cel(
      cut,
      session.brushFrameKeyForCut(
        cut,
        const LayerId('a'),
        const PictureId.first(FrameId('a-f')),
      ),
      1,
      width: 16,
    );
    final width = image.width;
    final size = ui.Size(width.toDouble(), image.height.toDouble());
    final bytes = (await image.toByteData(
      format: ui.ImageByteFormat.rawStraightRgba,
    ))!;
    image.dispose();
    return (
      size: size,
      rgbaAt: (int x, int y) => [
        for (var channel = 0; channel < 4; channel += 1)
          bytes.getUint8((y * width + x) * 4 + channel),
      ],
    );
  }

  // Each a pixel clear of the edges the reduction reads past: the canvas's
  // left quarter, inked, and its right, clear.
  const ink = (x: 1, y: 8);
  const clear = (x: 13, y: 8);

  testWidgets('🚨a cel\'s picture is its own pixels over the whole canvas — '
      'at full strength, nothing of the row over it — and no frame picture '
      'made for it stays', (tester) async {
    await tester.runAsync(() async {
      final session = rows();
      addTearDown(session.dispose);
      final cel = await celOf(session);
      expect(
        cel.size,
        const ui.Size(16, 16),
        reason: 'the canvas\'s shape, not the camera\'s',
      );
      expect(
        cel.rgbaAt(ink.x, ink.y),
        [0, 0, 0, 255],
        reason: 'its ink, past the camera, black at full strength: not its '
            'row\'s quarter over the paper, nothing of the red row over it',
      );
      expect(
        session.playbackRig.framePictures.store.estimatedBytes,
        0,
        reason: 'a frame picture made for the cel alone is let go',
      );
    });
  });

  // 🗣️a-row-shows-in-one-colour (유저 2026-12-20 「판단 알아서 클튜기준으로
  // 해줘」): CLIP STUDIO's thumbnail of a row whose レイヤーカラー is on.
  testWidgets('🎯a row shown in one colour shows its cel in it — its ink '
      'alone, the paper under it the paper\'s own', (tester) async {
    await tester.runAsync(() async {
      final session = rows();
      addTearDown(session.dispose);
      session.projectSettings.showPaper(
        const ProjectBackground.color(0xFF00C000),
      );
      session.layerColors.toggleLayerColor(const LayerId('a'));
      final cel = await celOf(session);
      expect(cel.rgbaAt(ink.x, ink.y), [0x3E, 0x8C, 0xEC, 255]);
      expect(cel.rgbaAt(clear.x, clear.y), [0, 0xC0, 0, 255]);

      session.layerColors.toggleLayerColor(const LayerId('a'));
      expect(
        (await celOf(session)).rgbaAt(ink.x, ink.y),
        [0, 0, 0, 255],
        reason: 'off: as drawn',
      );
    });
  });

  testWidgets('🎯its clear stands on the paper the canvas shows — the '
      'colour it shows now, and clear where the paper is off (I-187-Q12)', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final session = rows();
      addTearDown(session.dispose);
      expect(
        (await celOf(session)).rgbaAt(clear.x, clear.y),
        [255, 255, 255, 255],
        reason: 'the project\'s paper, white',
      );

      session.projectSettings.showPaper(
        const ProjectBackground.color(0xFF00C000),
      );
      final shown = await celOf(session);
      expect(
        shown.rgbaAt(clear.x, clear.y),
        [0, 0xC0, 0, 255],
        reason: 'the paper a colour window shows, as the canvas shows it',
      );
      expect(shown.rgbaAt(ink.x, ink.y), [0, 0, 0, 255], reason: 'its ink');

      session.projectSettings.showPaper(
        const ProjectBackground.color(0xFF00C000, none: true),
      );
      expect(
        (await celOf(session)).rgbaAt(clear.x, clear.y)[3],
        0,
        reason: 'no paper: clear, and the checker under it shows',
      );
    });
  });
}
