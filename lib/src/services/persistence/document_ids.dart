import '../../models/brush_frame_key.dart';
import '../../models/canvas_size.dart';
import '../../models/cut_id.dart';
import '../../models/frame_id.dart';
import '../../models/layer_id.dart';
import '../../models/project.dart';
import '../../models/project_id.dart';
import '../../models/track_id.dart';

/// The ids a document holds, each as the ONE object the document holds it
/// by — and a cel's key, read off the file, named by those objects.
///
/// 🚨A CEL'S KEY NAMES THE DOCUMENT'S ROWS BY THE DOCUMENT'S OWN IDS (card
/// a-cut-holds-four-thousand-objects-on-the-dart-heap, 2026-11-30). ↩️An
/// open read each cel's head into five ids of its own — five strings and
/// five objects a cel — and a canvas size of its own, beside the same ids
/// the document it had just decoded already held.
///
/// An id the document does not hold stays as it was read: an orphan cel's,
/// which the session prunes, and a sheet's ink — the conte's, the
/// timesheet's, the envelope's, the viewer's — whose row and frame are the
/// sheet's to name (저장 2026-11-30 21:08).
final class DocumentIds {
  DocumentIds(Project project) : _project = project.id {
    for (final track in project.tracksOfEveryTimeline) {
      _tracks.add(track.id);
      for (final cut in track.cuts) {
        _cuts.add(cut.id);
        for (final layer in cut.layers) {
          _layers.add(layer.id);
          for (final frame in layer.frames) {
            _frames.add(frame.id);
          }
        }
      }
    }
  }

  final ProjectId _project;
  final Set<TrackId> _tracks = {};
  final Set<CutId> _cuts = {};
  final Set<LayerId> _layers = {};
  final Set<FrameId> _frames = {};
  final Set<CanvasSize> _sizes = {};

  /// [read] by the document's own ids, where it holds them.
  BrushFrameKey keyOf(BrushFrameKey read) => BrushFrameKey(
    projectId: read.projectId == _project ? _project : read.projectId,
    trackId: _tracks.lookup(read.trackId) ?? read.trackId,
    cutId: _cuts.lookup(read.cutId) ?? read.cutId,
    layerId: _layers.lookup(read.layerId) ?? read.layerId,
    frameId: _frames.lookup(read.frameId) ?? read.frameId,
  );

  /// [read] as the one object every cel of that size holds.
  CanvasSize sizeOf(CanvasSize read) {
    final held = _sizes.lookup(read);
    if (held != null) {
      return held;
    }
    _sizes.add(read);
    return read;
  }
}
