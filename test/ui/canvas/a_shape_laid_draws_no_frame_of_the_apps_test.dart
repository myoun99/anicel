import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/brush_blend_mode.dart';
import 'package:anicel/src/models/brush_edit_canvas_input_settings.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/ui/canvas/interactive_brush_edit_canvas_view.dart';
import 'package:anicel/src/ui/canvas/shape_show.dart';
import 'package:anicel/src/ui/canvas/view_hand.dart';

import '../../helpers/look_test_binding.dart';

/// 🗣️F-783 (유저 2027-01-02): 「변형도구 느린데 gpu극한으로 사용하고있는거
/// 맞는지? … 변형이나 직선도형같은것도」.
///
/// A shape dragged is laid at the start of a frame, and seen beneath the
/// window: the frame it is laid in is not one of the app's to draw.
/// ↩️Each asked for one, and the window was drawn again for nothing.
void main() {
  final binding = LookTestBinding.ensureInitialized();

  testWidgets('🚨the frames a shape is laid in are begun, and not drawn', (
    tester,
  ) async {
    final shows = ViewHand<ShapeShow>();
    final cel = BitmapSurface(
      canvasSize: const CanvasSize(width: 200, height: 200),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: InteractiveBrushEditCanvasView(
          celNow: () => cel,
          layerId: const LayerId('layer'),
          pictureId: const PictureId.first(FrameId('frame')),
          inputSettings: BrushEditCanvasInputSettings.new,
          onSourceStrokeCommitted: (_) {},
          shapeShow: shows,
        ),
      ),
    );
    await tester.pumpAndSettle();

    var asked = 0;
    shows.now!.show((
      shape: 'a shape whose runs are never told',
      pieces: () => const [],
      blend: BrushBlendMode.color,
      selection: () => null,
      ready: () {
        asked += 1;
        return false;
      },
    ));
    final drawn = binding.drawnFrames;
    for (var frame = 0; frame < 5; frame += 1) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(asked, 5, reason: 'asked at each frame');
    expect(binding.drawnFrames, drawn);
    shows.now!.drop();
    await tester.pumpAndSettle();
  });
}
