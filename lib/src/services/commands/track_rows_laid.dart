import '../../models/track.dart';
import '../../models/track_transform_lane_carrier.dart';
import '../command.dart';
import '../project_repository.dart';
import 'track_se_layer_commands.dart';
import 'track_transition_commands.dart';
import 'update_track_display_command.dart';
import 'update_track_effects_command.dart';
import 'update_track_row_twirls_command.dart';

/// The steps that give the track [rows] names, by its id, the rows [rows]
/// holds of its own in place of its own: its SE rows, its transition row,
/// its effect chain, its fx master and its V row's twirls — each by the
/// command that writes it alone, so the one step they are run in takes
/// them back together (a split's, I-227: `CutClipboard.putDownInANewProject`).
List<Command> trackRowsLaid(ProjectRepository repository, Track rows) {
  final track = repository.requireProject().tracks.firstWhere(
    (track) => track.id == rows.id,
  );
  return [
    for (final row in track.seLayers)
      RemoveTrackSeLayerCommand(
        repository: repository,
        trackId: track.id,
        layerId: row.id,
      ),
    for (final row in rows.seLayers)
      AddTrackSeLayerCommand(
        repository: repository,
        trackId: track.id,
        layer: row,
      ),
    UpdateTrackTransitionLayerCommand(
      repository: repository,
      trackId: track.id,
      before: track.transitionLayer,
      after: rows.transitionLayer,
    ),
    UpdateTrackEffectsCommand(
      repository: repository,
      trackId: track.id,
      effects: rows.effects,
    ),
    UpdateTrackDisplayCommand(
      repository: repository,
      trackId: track.id,
      description: 'Edit track display',
      fxEnabled: rows.fxEnabled,
    ),
    UpdateTrackRowTwirlsCommand(
      repository: repository,
      rowId: trackTransformLaneCarrierId(track.id),
      twirls: (
        lanesExpanded: rows.lanesExpanded,
        expandedLaneGroups: rows.expandedLaneGroups,
      ),
    ),
  ];
}
