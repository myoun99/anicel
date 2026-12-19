import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart' show GpuRefused;

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/brush_blend_mode.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/services/brush_live_stroke_rasterizer.dart';

import '../helpers/poll_until.dart';

/// 🚨A STROKE THE ENGINE TOLD IT DID NOT PUT A STEP OF FAILS AT PEN-UP,
/// ALOUD (card the-ui-isolate-still-waits-for-the-gpu-in-places ②b): what
/// pen-up lands of a stroke is put on its way with no wait, and one refused
/// tells nobody here — so a stroke refused a step already is landed waiting,
/// which throws. Handed over on its way instead, the cel would keep tiles
/// nothing was put in, and say nothing. In a file of its own: the app's
/// engine is lost here.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a stroke refused a step throws where its pen goes up', () async {
    const canvasSize = CanvasSize(width: 128, height: 128);
    final base = BitmapSurface(canvasSize: canvasSize, tileSize: 128);
    final stroke = BrushLiveStrokeRasterizer(
      pasteboard: canvasSize.pasteboardAt(PasteboardReach.whole),
      tileSize: 128,
    );
    final dabs = [
      BrushDab(
        center: CanvasPoint(x: 40.5, y: 40.5),
        color: 0xFF2266AA,
        size: 26,
        opacity: 1,
        flow: 1,
        hardness: 1,
        tipShape: BrushTipShape.round,
        pressure: 1,
        sequence: 0,
      ),
    ];
    int shownAt() => stroke
        .preBlendedOverlayTile(
          tileX: 0,
          tileY: 0,
          base: base,
          mode: BrushBlendMode.color,
          erase: false,
        )!
        .revision;
    stroke.blendFrom(dabs, from: 0);
    final put = shownAt();
    await patiently(appGpuEngine.done());
    expect(shownAt(), put, reason: '⛔premise: a step put stays as shown');

    // Gone at once, as wgpu says it of a device it gave up for want of
    // memory: what is put after it is not.
    appGpuEngine.debugLose(forMemory: true);
    expect(
      await pollUntil(() => shownAt() > put),
      isTrue,
      reason: '⛔premise: the engine told of a step it did not put',
    );

    // ⛔Mutation: handed over on its way whatever was told → it returns.
    expect(
      () => stroke.promoteStrokeTiles(
        base: base,
        mode: BrushBlendMode.color,
        erase: false,
        dabs: dabs,
      ),
      throwsA(isA<GpuRefused>()),
    );
  });
}
