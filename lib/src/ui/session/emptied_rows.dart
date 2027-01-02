import '../../services/brush_frame_store.dart';
import '../../services/cache_invalidation_executor.dart';
import '../../services/commands/give_cel_pictures_command.dart';
import '../../services/editing/links_without_cuts.dart' show CelRekey;
import '../../services/editing/rows_emptied_by_a_delete.dart';
import 'session_roles.dart';

/// What the file a session was born for holds of rows a delete emptied
/// ([rowsEmptiedByADelete]), from the open until the person says what
/// becomes of it: the pictures are in the store under the deleted row's
/// name, where no row shows them.
class EmptiedRows {
  EmptiedRows({
    required ProjectAccess project,
    required BrushFrameStore Function() store,
    required CacheInvalidationSink Function() told,
  }) : _project = project,
       _store = store,
       _told = told;

  final ProjectAccess _project;
  final BrushFrameStore Function() _store;

  /// Whom a picture given or taken back is told to.
  final CacheInvalidationSink Function() _told;

  List<EmptiedRow> _rows = const [];

  /// The rows still to be asked of.
  List<EmptiedRow> get rows => _rows;

  /// The rows the open found, their pictures laid in the store.
  void found(List<EmptiedRow> rows) => _rows = rows;

  /// Each picture given back to the row that lost it, to two that both did —
  /// one step, which an undo takes back.
  void putBack() {
    _project.historyManager.execute(
      GiveCelPicturesCommand(
        store: _store(),
        given: _taken(),
        paperOf: (cel) => _project.cutById(cel.cutId)?.canvasSize,
        cacheInvalidationSink: _told(),
      ),
    );
  }

  /// The pictures let go of, as an open lets go of any that no row owns:
  /// the next save takes them out of the file.
  void letGo() => _store().forgetCelsLostWithTheirFile([
    for (final (from, _) in _taken()) from,
  ]);

  List<CelRekey> _taken() {
    final pictures = [for (final row in _rows) ...row.pictures];
    _rows = const [];
    return pictures;
  }
}
