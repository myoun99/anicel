import '../../models/brush_frame_key.dart';
import '../../services/brush_frame_editing_coordinator.dart'
    show CelThatWouldNotReadDoors;
import '../dialogs/unread_cel_window.dart' show UnreadPictures;
import '../editor_session_manager.dart';
import '../export/unread_cels_of_a_run.dart' show unreadPictureNamed;

/// [UnreadPictures] as [_session] knows them: a picture named as every
/// window of one names it ([unreadPictureNamed] — a sheet's handwriting by
/// its cut, a cel by its row and frame), and read again where it is kept.
/// The export window's, a take's and a rasterize's alike.
final class UnreadPicturesOf implements UnreadPictures {
  const UnreadPicturesOf(this._session);

  final EditorSessionManager _session;

  @override
  String nameOf(BrushFrameKey cel) => unreadPictureNamed(
    cel,
    cut: _session.cutById(cel.cutId),
    ofASheet: _session.renderCaches.sheetInkStoreFor(cel) != null,
  );

  /// A sheet's handwriting by the sheet ink store that keeps it
  /// (`RenderCaches.storeOf`); a cel by the canvas's coordinator where one
  /// is up — as the edit's window reads it again (`UnreadCelsOfAnEdit`):
  /// the session it showed as nothing meanwhile seeded of what it read, and
  /// the canvas told — else by the store alone. ↩️A take's read again went
  /// to the store alone: the cel read, and the canvas went on showing it as
  /// nothing, its coordinator still holding the miss.
  @override
  Future<bool> readAgain(BrushFrameKey cel) {
    final caches = _session.renderCaches;
    if (caches.sheetInkStoreFor(cel) case final ink?) {
      return ink.readAgain(cel);
    }
    final coordinator = _session.pixelEditing.coordinator;
    return coordinator == null
        ? caches.brushFrameStore.readAgain(cel)
        : coordinator.readAgain(
            cel,
            cacheInvalidationSink: caches.cacheInvalidationHub,
          );
  }
}
