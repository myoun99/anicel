import '../../models/brush_frame_key.dart';
import '../../services/brush_frame_editing_coordinator.dart';

/// Where the canvas leaves the live editing coordinator, and where the
/// pixel verbs pick it up.
///
/// 🚨★★★A SIBLING, NOT A NAME ON THE SESSION — what [LiveStrokeLanding]
/// already is, and filled in from the same build. It was the session's
/// field and a member of the interface the audit counted down to nothing
/// (the nineteenth family, 2026-09-28): 「a host name a collaborator needs is
/// either a ROLE, a SIBLING it takes by constructor, or code that moves INTO
/// the collaborator」. `PixelVerbs` takes it, the canvas fills it in.
///
/// 🚨Null only where no canvas has been built — a test that mounts the
/// timeline alone: the canvas makes one as it is built, whatever the
/// playhead stands on (`MainCanvasBrushHost`). Every pixel verb asks, and
/// the buttons dim rather than the press throwing.
class PixelEditing {
  /// The live editing coordinator, published by the canvas host.
  BrushFrameEditingCoordinator? coordinator;

  /// Whether an edit of cels may begin — false where a picture of one
  /// would not read, the canvas's window up over them
  /// (`MainCanvasBrushHost._anEditMayBegin`), published with
  /// [coordinator].
  bool Function(Iterable<BrushFrameKey> cels)? anEditMayBegin;

  /// 🚨Asked by every pixel verb of the cels it writes, before it writes
  /// them: an edit of a cel whose picture would not read is refused as it
  /// begins (card an-edit-can-start-from-an-empty-cel-when-its-room-file-
  /// misses-a-read).
  bool mayEdit(Iterable<BrushFrameKey> cels) =>
      anEditMayBegin?.call(cels) ?? true;
}
