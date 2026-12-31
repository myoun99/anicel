import '../../models/canvas_point.dart';
import '../../models/cut.dart';
import '../../models/layer_id.dart';
import '../../services/canvas_color_sampler.dart';
import '../../services/canvas_read_source.dart';
import '../editor_session_manager.dart';

/// A frame of a cut a tool reads, and the row of it that is the tool's
/// 「현재」.
typedef RowOfAFrame = ({Cut cut, int frameIndex, LayerId? row});

/// The colour at [point] of the frame [on] as the file has it, read by
/// [source] — what the canvas's eyedropper takes there
/// ([sampleCompositeColor]), of a cut [session] need not stand on: a
/// picture of the conte.
int? colourOnFrame(
  EditorSessionManager session,
  CanvasPoint point, {
  required RowOfAFrame on,
  required CanvasReadSource source,
}) => sampleCompositeColor(
  cut: session.standingCelLayers.readBy(
    source,
    on.cut,
    row: on.row,
    frameIndex: on.frameIndex,
  ),
  frameIndex: on.frameIndex,
  overTheCut: session.trackFxOverCuts.writtenOver(on.cut.id, on.frameIndex),
  surfaceResolver: (layer, picture) =>
      session.renderCaches.celSurfaceIn(on.cut, layer.id, picture),
  point: point,
  paperColor: session.projectSettings.shownPlanes.paper.paintedArgb,
  source: source,
  activeLayerId: on.row,
);
