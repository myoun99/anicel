import '../../models/brush_frame_key.dart';
import '../brush_frame_editing_coordinator.dart';
import '../brush_stroke_commit_data.dart';
import '../cache_invalidation_executor.dart';
import '../command.dart';
import '../undo_surface_snapshot.dart';
import 'cel_snapshot_step.dart';

/// Bridges a brush source stroke into the app-level [HistoryManager]
/// (R19 P3b surface-snapshot undo).
///
/// What the stroke lands is worked out as the step is made ([of]); the
/// first execute makes it the cel's and keeps its pre/post SURFACE
/// REFERENCES — immutable tile maps, so together they retain only the
/// stroke's changed tiles, and a chain of strokes shares each link. Undo
/// restores the pre-surface, redo the post-surface, both byte-exactly and
/// independent of any session/replay state (the entry is self-contained:
/// it survives session eviction and outlives every cache).
class BrushStrokeHistoryCommand with CelSnapshotStep implements Command {
  BrushStrokeHistoryCommand._(
    this.coordinator,
    BrushStrokeCommitData strokeData,
    BrushStrokeLanding ahead,
    this.cacheInvalidationSink,
  ) : _strokeData = strokeData,
      _ahead = ahead;

  /// The step [strokeData] makes on [coordinator]'s active cel — null for
  /// a stroke that changes no pixels: a no-op stroke must create no undo
  /// entry (`BrushFrameEditingCoordinator.landingOfSourceStroke`, 🗣️F-666).
  /// Made of it, the step is filed or not where steps are
  /// (`HistoryManager.executeAsOneStep`), as a sheet photo's is.
  static BrushStrokeHistoryCommand? of({
    required BrushFrameEditingCoordinator coordinator,
    required BrushStrokeCommitData strokeData,
    CacheInvalidationSink? cacheInvalidationSink,
  }) {
    final ahead = _landingOf(coordinator, strokeData);
    return ahead == null
        ? null
        : BrushStrokeHistoryCommand._(
            coordinator,
            strokeData,
            ahead,
            cacheInvalidationSink,
          );
  }

  static BrushStrokeLanding? _landingOf(
    BrushFrameEditingCoordinator coordinator,
    BrushStrokeCommitData strokeData, {
    BrushFrameKey? key,
  }) => coordinator.landingOfSourceStroke(
    sourceDabs: strokeData.sourceDabs,
    key: key,
    prerasterizedStrokePixels: strokeData.strokePixels,
    prerasterizedStrokeBounds: strokeData.strokeBounds,
    blendMode: strokeData.blendMode,
    strokeOpacity: strokeData.strokeOpacity,
    promotedBase: strokeData.promotedBase,
    promotedTiles: strokeData.promotedTiles,
    selection: strokeData.selection,
  );

  @override
  final BrushFrameEditingCoordinator coordinator;
  @override
  final CacheInvalidationSink? cacheInvalidationSink;

  /// The one-shot commit payload; nulled after the first execute. The
  /// stroke's pre-rasterized pixel buffer can be megabytes, and this
  /// command sits on the app undo stack for the rest of the session —
  /// retaining the payload made drawing sessions gradually accumulate
  /// hundreds of MB (GC pressure = the progressive brush lag).
  BrushStrokeCommitData? _strokeData;

  /// What [of] worked out the stroke lands, till the first execute.
  BrushStrokeLanding? _ahead;

  UndoSurfacePair? _surfaces;

  /// Diagnostic for the accumulation regression guard.
  bool get retainsCommitPayload => _strokeData != null;

  /// Null till the first execute, and for a stroke that changed nothing
  /// there: it has nothing to move, reads nothing ahead and puts nothing
  /// back ([CelSnapshotStep]).
  ///
  /// ONE image of the changed tiles is ours; the other end of every link
  /// is somebody else's. There is no "worst case" where both ends are
  /// unshared: an entry with nothing after it is the newest one, and its
  /// post is what the canvas is showing. See [UndoSurfacePair] for why
  /// the bill and the park name different things.
  @override
  UndoSurfacePair? get surfaces => _surfaces;

  /// What history calls a stroke — this command, and the one step a
  /// stroke's landings on several surfaces fold into (a sheet's windows).
  static const String label = 'Brush stroke';

  @override
  String get description => label;

  @override
  void execute() {
    final strokeData = _strokeData;
    final ahead = _ahead;
    if (strokeData == null || ahead == null) {
      restoreAfter();
      return;
    }
    _strokeData = null;
    _ahead = null;
    // What [of] worked out lands where the cel is still the picture it was
    // worked out on; anything that wrote the cel since (a step folded
    // before this one) lands the stroke again on what it is now — the
    // gate a promotion's tiles pass (`identical(promotedBase, surface)`).
    final landing =
        identical(ahead.preSurface, coordinator.currentSurfaceOf(ahead.key))
        ? ahead
        : _landingOf(coordinator, strokeData, key: ahead.key);
    if (landing == null) {
      return;
    }
    final outcome = coordinator.installSourceStroke(
      landing,
      cacheInvalidationSink: cacheInvalidationSink,
    );
    _surfaces = UndoSurfacePair(
      key: landing.key,
      before: outcome.preSurface,
      after: outcome.postSurface,
    );
  }

  @override
  void undo() => restoreBefore();
}
