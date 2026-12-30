@Tags(['benchmark'])
library;

import 'package:flutter_test/flutter_test.dart';

import '../helpers/a_canvas_standing_on_a_frame.dart';
import '../helpers/a_fill_on_the_engine.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/brush_history_policy.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/brush_frame_edit_session_store.dart';
import 'package:anicel/src/services/brush_frame_editing_coordinator.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/canvas_flood_fill.dart';
import 'package:anicel/src/services/persistence/brush_drawing_binary_codec.dart';

/// R21 fill verdict bench (user report: fill still slow at 2340×1654):
/// the whole tap — the frame's picture and its flood on the engine, the
/// range's mark, the range cut into stamp pieces, their commit — timed per
/// stage at the user's canvas size: a fill inside the line art, the same
/// line art let out past the canvas, and what nothing closes there — round
/// the line art, and on a cel of nothing (F-747). Prints FILL2340 lines,
/// each tap twice: its first compiles the flood's kernels, its second is
/// the tap a user repeats — and what the cel holds after it: its tiles, how
/// many of them hold pixels of their own, and its bytes in a file. Run with
/// `--dart-define=BRUSH_LAB_PROFILE=true` for the inner probes too.
void main() {
  opensTheEnginesScreens();

  test(
    'fill tap staged timings at 2340x1654',
    () async {
      const canvasSize = CanvasSize(width: 2340, height: 1654);
      const key = BrushFrameKey(
        projectId: ProjectId('p'),
        trackId: TrackId('t'),
        cutId: CutId('c'),
        layerId: LayerId('ink'),
        pictureId: PictureId.first(FrameId('f')),
      );

      // Ink: a big box outline 40px from the edges — the fill floods the
      // interior (~3.6MP), the realistic "paint the cel" tap.
      const black = [0, 0, 0, 255];
      final reads = fillReadsOfRows([
        fillRow(
          celOfPixels(canvasSize, {
            for (var x = 40; x < canvasSize.width - 40; x += 1) ...{
              (x, 40): black,
              (x, canvasSize.height - 41): black,
            },
            for (var y = 40; y < canvasSize.height - 40; y += 1) ...{
              (40, y): black,
              (canvasSize.width - 41, y): black,
            },
          }),
        ),
      ], canvasSize: canvasSize);

      final nothing = fillReadsOfRows(const [], canvasSize: canvasSize);

      final middle = CanvasPoint(x: 1170, y: 827);
      final corner = CanvasPoint(x: 10, y: 10);
      for (final (where, reads, at, past, gapClose) in [
        ('inside', reads, middle, false, 0),
        ('inside', reads, middle, false, 4),
        ('inside, past the canvas on', reads, middle, true, 0),
        ('round it', reads, corner, false, 0),
        ('round it, past the canvas on', reads, corner, true, 0),
        ('nothing drawn', nothing, middle, false, 0),
        ('nothing drawn, past the canvas on', nothing, middle, true, 0),
      ]) {
        for (final tap in ['first', 'again', 'again']) {
          final floodWatch = Stopwatch()..start();
          final range = await fillRangeAt(
            canvasSize: canvasSize,
            reads: reads,
            point: at,
            options: FloodFillOptions(
              gapClosePx: gapClose,
              extendBeyondCanvas: past,
            ),
          );
          floodWatch.stop();
          final markWatch = Stopwatch()..start();
          range?.coveredWithin(null);
          markWatch.stop();
          final piecesWatch = Stopwatch()..start();
          final dabs = range?.dabsIn(0xFF3366CC) ?? const [];
          piecesWatch.stop();

          final coordinator = BrushFrameEditingCoordinator(
            initialFrameKey: key,
            frameStore: BrushFrameStore(),
            sessionStore: BrushFrameEditSessionStore(
              canvasSize: canvasSize,
              tileSize: defaultCelTileSize,
            ),
            historyPolicy: const BrushHistoryPolicy(),
          );
          final commitWatch = Stopwatch()..start();
          coordinator.commitSourceStroke(sourceDabs: dabs);
          commitWatch.stop();
          final cel = coordinator.currentSurfaceOf(key);
          final own = {
            for (final tile in cel.tiles.values)
              if (tile.isOnlyOnEngine) tile,
          };
          final fileWatch = Stopwatch()..start();
          final file = AnicelCelBlob.ofSurface(key, cel).bytes;
          fileWatch.stop();

          // ignore: avoid_print
          print(
            'FILL2340 $where gapClose=$gapClose $tap '
            'flood=${floodWatch.elapsedMilliseconds}ms '
            'mark=${markWatch.elapsedMilliseconds}ms '
            'pieces=${piecesWatch.elapsedMilliseconds}ms '
            'commit=${commitWatch.elapsedMilliseconds}ms '
            'count=${dabs.length} tiles=${cel.tiles.length} '
            'of their own=${own.length} file=${file.length}B '
            'in ${fileWatch.elapsedMilliseconds}ms',
          );
        }
      }
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
