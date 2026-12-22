import '../../models/track.dart';
import '../../models/track_id.dart';
import '../command.dart';
import '../project_repository.dart';

/// Writes the V row's FX in one undo step ([TrackFx]): its effect chain,
/// its burn-in and the master over both.
///
/// A track is not a layer, so this is not `UpdateLayerEffectsCommand` with
/// a different id: there is no 겸용 link group to mirror into (a track is
/// one row of the film, held once) and no per-use values to merge. What it
/// wears is simply the track's, keyed on the global axis.
///
/// It carries the WHOLE of it rather than an edit, the same shape the layer
/// command uses: one gesture may add, re-order and re-key at once, and the
/// lane editors all hand back a finished chain.
///
/// ↩️A command apiece for the chain and for the master, until the burn-in
/// would have been the third of one shape (I-234).
class UpdateTrackFxCommand implements Command {
  UpdateTrackFxCommand({
    required this.repository,
    required this.trackId,
    required this.fx,
    this.description = 'Edit track fx',
  });

  final ProjectRepository repository;
  final TrackId trackId;
  final TrackFx fx;

  @override
  final String description;

  TrackFx? _before;

  @override
  void execute() {
    _before ??= repository
        .requireProject()
        .tracks
        .firstWhere((track) => track.id == trackId)
        .fx;
    repository.updateTrackFx(trackId: trackId, fx: fx);
  }

  @override
  void undo() {
    final before = _before;
    if (before == null) {
      throw StateError('Command has not been executed.');
    }
    repository.updateTrackFx(trackId: trackId, fx: before);
  }
}
