import 'layer.dart';
import 'layer_id.dart';
import 'layer_kind.dart';
import 'track.dart';
import 'track_burn_in.dart';
import 'track_id.dart';
import 'track_minted_row_id.dart';

/// The V track's lanes ride the shared lane substrate, which speaks
/// [LayerId] — so a TRACK's lanes borrow a synthetic carrier id (R4b). This
/// is the ONE contract for minting and recognizing it: the storyboard rows
/// mint with [trackTransformLaneCarrierId], and the session's
/// lane-selection verbs recognize it with [trackIdOfTransformLaneCarrier]
/// to write the track's own fx ([Track.effects], [Track.burnIn]) instead of
/// a layer's.
const _prefix = 'v-track:';

LayerId trackTransformLaneCarrierId(TrackId trackId) =>
    mintedTrackRowId(_prefix, trackId);

/// The track behind a carrier id; null for every real layer id.
TrackId? trackIdOfTransformLaneCarrier(LayerId layerId) =>
    trackOfMintedRowId(_prefix, layerId);

/// [track]'s V row as the row its lanes are read and written on: its effect
/// chain, and its burn-in worn as an S row wears its name tag — the tag,
/// the transform that carries it in the shot, and the one switch of the two
/// ([Layer.transformEnabled], `TrackBurnIn`).
///
/// It is of the S rows' kind because its lanes are theirs: on the track's
/// frames, a tag posed in the shot. It plays nothing and holds no block.
Layer trackLaneCarrier(Track track) => Layer(
  id: trackTransformLaneCarrierId(track.id),
  name: 'V',
  kind: LayerKind.se,
  frames: const [],
  effects: track.effects,
  seNameTag: track.burnIn.tag,
  transformTrack: track.burnIn.pose,
  transformEnabled: track.burnIn.enabled,
);

/// [track] wearing what [carrier] does — [trackLaneCarrier] the other way.
Track trackWearing(Track track, Layer carrier) => track.copyWith(
  effects: carrier.effects,
  burnIn: TrackBurnIn(
    enabled: carrier.transformEnabled,
    tag: carrier.seNameTag!,
    pose: carrier.transformTrack,
  ),
);
