import '../../core/tree_nodes.dart';
import '../../models/bitmap_surface.dart';
import '../../models/composite_tree.dart';
import '../canvas/canvas_layer_stack_view.dart';
import '../editor_session_manager.dart';
import 'shiage_view.dart';

/// The cels of the frame [session] stands on that [view]'s checks look at
/// ([ShiageView.looksAt]), each as the store holds it: what its colour list
/// counts (🗣️I-213 ⑤). The frame's own rows — an onion ghost is none of
/// them, laid by a canvas over the stack ([EditingCanvas.stackAt] lays
/// none where it is handed none).
List<BitmapSurface> shiageCelsOf(
  EditorSessionManager session,
  ShiageView view,
) {
  final cut = session.activeCutOrNull;
  if (cut == null) {
    return const [];
  }
  final stack = session.editingCanvas.stackAt(
    cut: cut,
    frameIndex: session.currentFrameIndex,
    drawingLayerId: null,
  );
  final standing = session.activeLayerId;
  return [
    for (final node in preorderNodes(stack.nodes))
      if (node case CompositeLeaf(
        payload: CanvasLayerImageRequest(:final frameKey),
      ) when view.looksAt(frameKey.layerId, standing))
        ?session.renderCaches.celSurfaceIn(
          cut,
          frameKey.layerId,
          frameKey.frameId,
        ),
  ];
}
