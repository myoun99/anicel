import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/timeline_coverage.dart';

/// The cel a cell of [layer] prints, read off the layer the way the session
/// reads it (`FrameVerbs.celForLayer`, a row that mirrors nothing): the cel
/// the block at [frameIndex] exposes — for a fixture that hands a row its
/// resolver, as `exposureOf` is for its cells' exposure.
Frame? celOf(Layer layer, int frameIndex) {
  final cel = exposedFrameIdAt(layer.timeline, frameIndex);
  return cel == null ? null : layer.frameById(cel);
}

/// A cel named [name] — or none for none: for a fixture whose resolver
/// hands a row the word its cells print (`celForLayer`) and nothing more.
Frame? celNamed(String? name, {InbetweenMark? headMark}) => name == null
    ? null
    : Frame(
        id: FrameId('cel-$name'),
        duration: 1,
        name: name,
        headMark: headMark,
      );
