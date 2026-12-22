import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/timeline_frame_range.dart'
    show TimelineLaneSelection;

/// The selection of [lane]'s key on [frame] of [layer] alone, as a press on
/// its mark makes it — what a header graph shows a segment's handles by.
TimelineLaneSelection laneKeyPicked(LayerId layer, String lane, int frame) =>
    TimelineLaneSelection(
      layerId: layer,
      laneId: lane,
      startIndex: frame,
      endIndexExclusive: frame + 1,
    );
