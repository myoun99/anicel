import 'package:flutter/widgets.dart';

import '../../models/canvas_point.dart';
import '../../services/canvas_color_sampler.dart';
import '../widgets/color_swatch_button.dart';
import 'row_transform_box.dart' show RowBoxLanding;

/// A colour of an effect on the canvas: the app's one colour button, its
/// middle [at] on screen. The colour turned in its window is shown as it
/// turns and written once, as the window closes — as in its lane.
class CanvasSwatch extends StatelessWidget {
  const CanvasSwatch({
    required this.id,
    required this.argb,
    required this.at,
    required this.landing,
    super.key,
  });

  final String id;
  final int argb;
  final Offset at;
  final RowBoxLanding<int> landing;

  @override
  Widget build(BuildContext context) {
    int? turned;
    return Positioned(
      left: at.dx,
      top: at.dy,
      child: FractionalTranslation(
        translation: const Offset(-0.5, -0.5),
        child: ColorSwatchButton(
          keyValue: 'canvas-effect-colour-$id',
          color: argb,
          onChanged: (picked) {
            turned = picked;
            landing.changed(picked);
          },
          onSettled: () {
            if (turned case final picked?) {
              landing.committed(picked);
            }
          },
        ),
      ),
    );
  }
}

/// The picture one press takes its colours off: opened as the press first
/// asks and held until it is let go, as the eyedropper's is
/// ([CanvasColourSamplerOpener]) — or a colour taken would be read back off
/// the picture it had just changed.
class ReadingOfAPress {
  ReadingOfAPress(this._open);

  final CanvasColourSamplerOpener _open;
  CanvasColourSampler? _held;

  /// The last colour the press was on: what it takes let go where there is
  /// none.
  int? _taken;

  void close() {
    _held = null;
    _taken = null;
  }

  int? _at(CanvasPoint point) => _taken =
      (_held ??= _open())(point, (_, _) => null) ?? _taken;

  /// Hands [landing] the colour where a mark is carried, and [none] where
  /// the whole press met no colour.
  RowBoxLanding<CanvasPoint> takenBy(
    RowBoxLanding<int> landing, {
    required VoidCallback none,
  }) => (
    changed: (at) {
      if (_at(at) case final argb?) {
        landing.changed(argb);
      }
    },
    committed: (at) {
      final argb = _at(at);
      close();
      argb == null ? none() : landing.committed(argb);
    },
  );
}
