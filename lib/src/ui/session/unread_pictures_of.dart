import '../../models/brush_frame_key.dart';
import '../../models/cut.dart';
import '../../models/cut_id.dart';
import '../../models/layer.dart' show LayerStackQueries;
import '../../models/movie_cel.dart' show movieCelOf;
import '../../models/project.dart';
import '../../services/brush_frame_editing_coordinator.dart'
    show CelThatWouldNotReadDoors;
import '../dialogs/unread_cel_window.dart' show UnreadPictures;
import '../text/place_lines.dart' show FramePlaceLabel, celPlaceLines;
import 'pixel_editing.dart';
import 'render_caches.dart';

/// [UnreadPictures] as a session knows them: a picture named by where its
/// project shows it ([celPlaceLines]), and read again where it is kept.
///
/// ↩️Named by a law of its own till 2026-12-26 — its row and the frame it
/// first shows on, no cut said — so a save asked of a picture by one name
/// and told of it by another, and two cuts' first pictures of a row B were
/// one line twice (검증, card the-window-that-asks-of-an-unread-picture-
/// names-no-cut).
///
/// The export window's, a take's and a rasterize's alike — handed out as
/// the session's `unreadPictures`.
final class UnreadPicturesOf implements UnreadPictures {
  const UnreadPicturesOf({
    required Project Function() project,
    required FramePlaceLabel framePlaceLabel,
    required Cut? Function(CutId id) cutById,
    required RenderCaches caches,
    required PixelEditing pixelEditing,
    required Future<bool> Function(String path) movieOpensReadAgain,
  }) : _project = project,
       _framePlaceLabel = framePlaceLabel,
       _cutById = cutById,
       _caches = caches,
       _pixelEditing = pixelEditing,
       _movieOpensReadAgain = movieOpensReadAgain;

  final Project Function() _project;

  /// The session's own (`framePlaceLabel`): a frame is said as the ruler
  /// says it.
  final FramePlaceLabel _framePlaceLabel;
  final Cut? Function(CutId id) _cutById;
  final RenderCaches _caches;
  final PixelEditing _pixelEditing;
  final Future<bool> Function(String path) _movieOpensReadAgain;

  @override
  Map<BrushFrameKey, String> namesOf(Iterable<BrushFrameKey> cels) =>
      celPlaceLines(_project(), cels, framePlace: _framePlaceLabel);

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
    if (movieCelOf(cel.pictureId.cel) != null) {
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
