import '../../models/brush_frame_key.dart';
import '../../models/cut.dart';
import '../../models/cut_id.dart';
import '../../models/layer.dart' show LayerStackQueries;
import '../../models/movie_cel.dart' show movieCelOf;
import '../../services/brush_frame_editing_coordinator.dart'
    show CelThatWouldNotReadDoors;
import '../dialogs/unread_cel_window.dart' show UnreadPictures;
import '../export/unread_cels_of_a_run.dart' show unreadPictureNamed;
import 'pixel_editing.dart';
import 'render_caches.dart';

/// [UnreadPictures] as a session knows them: a picture named as every
/// window of one names it ([unreadPictureNamed] — a sheet's handwriting by
/// its cut, a cel by its row and frame), and read again where it is kept.
/// The export window's, a take's and a rasterize's alike — handed out as
/// the session's `unreadPictures`.
final class UnreadPicturesOf implements UnreadPictures {
  const UnreadPicturesOf({
    required Cut? Function(CutId id) cutById,
    required RenderCaches caches,
    required PixelEditing pixelEditing,
    required Future<bool> Function(String path) movieOpensReadAgain,
  }) : _cutById = cutById,
       _caches = caches,
       _pixelEditing = pixelEditing,
       _movieOpensReadAgain = movieOpensReadAgain;

  final Cut? Function(CutId id) _cutById;
  final RenderCaches _caches;
  final PixelEditing _pixelEditing;
  final Future<bool> Function(String path) _movieOpensReadAgain;

  @override
  String nameOf(BrushFrameKey cel) => unreadPictureNamed(
    cel,
    cut: _cutById(cel.cutId),
    ofASheet: _caches.sheetInkStoreFor(cel) != null,
  );

  /// A sheet's handwriting by the sheet ink store that keeps it
  /// (`RenderCaches.storeOf`); a cel by the canvas's coordinator where one
  /// is up — as the edit's window reads it again (`UnreadCelsOfAnEdit`):
  /// the session it showed as nothing meanwhile seeded of what it read, and
  /// the canvas told — else by the store alone. ↩️A take's read again went
  /// to the store alone: the cel read, and the canvas went on showing it as
  /// nothing, its coordinator still holding the miss.
  ///
  /// A movie's by its movie, opened again (`MovieCelHydrator`): no store
  /// keeps bytes of it.
  @override
  Future<bool> readAgain(BrushFrameKey cel) {
    if (movieCelOf(cel.frameId) != null) {
      final row = _cutById(cel.cutId)?.layers.byId(cel.layerId);
      return switch (row?.mediaReference?.assetPath) {
        final path? => _movieOpensReadAgain(path),
        null => Future.value(false),
      };
    }
    if (_caches.sheetInkStoreFor(cel) case final ink?) {
      return ink.readAgain(cel);
    }
    final coordinator = _pixelEditing.coordinator;
    return coordinator == null
        ? _caches.brushFrameStore.readAgain(cel)
        : coordinator.readAgain(
            cel,
            cacheInvalidationSink: _caches.cacheInvalidationHub,
          );
  }
}
