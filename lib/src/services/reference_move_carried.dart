import '../core/turn_trig.dart';
import '../models/attached_layer_resolve.dart' show attachRowWearsBaseComposite;
import '../models/canvas_point.dart';
import '../models/canvas_size.dart';
import '../models/cut.dart';
import '../models/fx_basis.dart';
import '../models/layer.dart';
import '../models/media_reference.dart';
import '../models/movie_cel.dart' show isMovieReference;
import '../models/position_told_apart.dart' show positionToldApart;
import '../models/property_track.dart';
import '../models/property_track_cut.dart' show rowsSaidByKeys;
import '../models/rows_of_numbers.dart' show transformWithRowsOfNumbers;
import '../models/timeline_coverage.dart' show drawingBlocks;
import '../models/transform_track.dart';
import 'cut_frame_composite_plan.dart'
    show
        referenceMoveAt,
        resolveLayerAnchorPointAt,
        resolveLayerPoseAt,
        rowAsItWearsItsFile;
import 'import/camera_track.dart' show transformTrackOfFramePoses;
import 'layer_pose_matrix.dart'
    show LayerPlacement, LayerPoseSample, placementOf;

/// One use of a reference row's cels — a member of its 겸용 link group, or
/// the row alone — with the cut it stands in.
typedef ReferenceUse = ({Cut cut, Layer layer});

/// How RASTERIZE keeps where a reference row shows its file as it lets the
/// reference go — ⛔ONE answer for every door that rasterizes (F-374-Q7,
/// 유저 2026-10-17: 「①은 스위치를 켜고 키로, ②③만 굽는다」), asked of every
/// one of [uses] together:
///
/// * a use's MOVING file becomes its own transform's
///   ([transformCarryingReferenceMove]) — F-374-Q3's keys, its switch on,
///   the picture one where the file was laid (🗣️H86-Q1, 유저 2026-11-26
///   「권고대로」 — 「지금대로 — 움직임은 트랜스폼 키로」; ↩️a picture a
///   moving frame, as a movie's are, was the other way asked);
/// * a use whose file stands STILL away from where it was laid takes the
///   picture where it stands, at the size it shows — no key
///   ([standsStillAway]; 🗣️H86, 유저 2026-11-26: 「참조fx로 위치옮기고
///   래스터라이즈하면 변형fx로 키 만들어서 이전위치에 두는데 그게아니라
///   그림자체를 그곳에 두개하면 … 키 없이 되잖아」). ↩️Its one pose was
///   carried as keys too, from F-374-Q3 · Q7 ① (2026-10-17) until H86;
/// * where a transform cannot carry it, the cels take the picture where
///   the use shows it ([ReferenceUseLetGo]'s `asShown`) — a still's fx
///   that MOVES it a picture a position, as a movie's frames are taken
///   ([ReferenceMoveCarried.framed]: 🗣️I-120-Q5, 유저 2026-11-04 「바꾼다 —
///   애니메이션 레이어로, 움직이는 프레임마다 한 장」);
/// * and where the uses of a still's cels show the picture at different
///   places, each place is a picture of its own, the link kept
///   (🗣️I-120-Q22, 유저 2026-11-05 「바꾼다 — 링크를 둔 채 셀을 나눠
///   굽는다(Q20 · 동영상 참조와 같은 법)」). ↩️Every use waited there and
///   the row said why (F-374-Q11 「막고 경고」) until Q22, and a still the
///   fx moves waited too, for what kept the keys from carrying it, until
///   Q5.
///
/// 🗣️F-374-Q10 (유저 2026-10-17: 「같은 셀을 보는 쓰임을 전부 같이」 —
/// 「겸용컷이니까 다른컷이 바뀌는거는 인지하고있는게 사용자 기준」): the uses
/// of one cel let go of it TOGETHER. Their switch is one — the row's HEAD
/// (유저 2026-08-06) — so where it comes on, the keys each use kept while it
/// was off give way. A still's cel is ONE picture
/// (`SwapLayerReferenceCommand`): baked in place, every use shows it moved,
/// so its uses take their moves as keys all or none, and the cel takes the
/// picture in place only where every use shows it at one place. A movie's
/// cels are made a position apiece, so each of its uses takes its own way.
///
/// [othersKeepKeys]: a row that wears their head but shows none of their
/// cels — a track's conte row (`headMirrorRows`) — keeps transform keys of
/// its own, which the switch coming on would show. Q10 answered for the
/// uses alone, so those keys never give way: the uses bake instead.
ReferenceMoveCarried referenceLetGo({
  required List<ReferenceUse> uses,
  required bool othersKeepKeys,
}) {
  final carries = [
    for (final use in uses)
      transformCarryingReferenceMove(
        cut: use.cut,
        layer: use.layer,
        nameIsFree: (_, _) => true,
      ),
  ];
  // How each use shows its file: a row wearing another's fx wears none of
  // its own reference fx's move ([rowAsItWearsItsFile]).
  final shown = [
    for (final use in uses)
      (cut: use.cut, layer: rowAsItWearsItsFile(use.cut, use.layer)),
  ];
  // The uses whose cels take the picture where they show it: a move no
  // transform carries, and a file standing still away from where it was
  // laid (H86).
  final bakes = [
    for (final (use, carry) in carries.indexed)
      carry is ReferenceUncarried || standsStillAway(shown[use].layer),
  ];
  final turnsOn = [
    for (final (use, carry) in carries.indexed)
      !bakes[use] &&
          carry is ReferenceCarried &&
          carry.enabled &&
          !uses[use].layer.transformEnabled,
  ];
  final movie = uses.any((use) => isMovieReference(use.layer));
  final showsOthers = othersKeepKeys && turnsOn.contains(true);
  final keyed = [
    for (final bake in bakes)
      !showsOthers && !bake && (movie || !bakes.contains(true)),
  ];
  final on = [
    for (final (use, key) in keyed.indexed) key && turnsOn[use],
  ].contains(true);
  return ReferenceMoveCarried(
    _usesLetGo(uses, carries, keyed: keyed, on: on),
    switchOn: on,
    framed:
        movie ||
        !keyed.contains(true) &&
            (shown.any((use) => referenceMoves(use.layer)) ||
                _usesApart(shown)),
  );
}

/// Each of [uses] as it lets go ([referenceLetGo]): the track [carries]
/// gives a use that takes its move as keys ([keyed]), the row's own to one
/// that does not — none where the switch comes on ([on]) over keys it kept
/// while off.
///
/// The uses are one naming space (`transformTrackHoldingName`): a name a
/// key the fx named takes on one of them is free only where no other holds
/// it once they have let go — two that carry it would join keys the fx
/// never named, and neither keeps it.
List<ReferenceUseLetGo> _usesLetGo(
  List<ReferenceUse> uses,
  List<ReferenceCarry> carries, {
  required List<bool> keyed,
  required bool on,
}) {
  TransformTrack tracked(int use, ReferenceCarry carry) => switch (carry) {
    ReferenceCarried(:final track, enabled: true) when keyed[use] => track,
    _ when on && !uses[use].layer.transformEnabled => TransformTrack.empty(),
    _ => uses[use].layer.transformTrack,
  };
  final tracks = [
    for (final (use, carry) in carries.indexed) tracked(use, carry),
  ];
  bool heldElsewhere(int use, TransformPropertyId property, String name) => [
    for (final (other, track) in tracks.indexed)
      if (other != use) track,
  ].any((track) => transformLaneUsesName(track, property, name));
  return [
    for (final (index, use) in uses.indexed)
      (
        use: use,
        track: tracked(
          index,
          transformCarryingReferenceMove(
            cut: use.cut,
            layer: use.layer,
            nameIsFree: (property, name) =>
                !heldElsewhere(index, property, name),
          ),
        ),
        asShown: !keyed[index],
      ),
  ];
}

/// Whether [uses] of a still's cels show the picture at different places
/// at a frame — the move each one's fx makes there ([referenceMoveAt]) —
/// which one cel taking the picture in place cannot hold: each place is a
/// picture of its own (🗣️I-120-Q22). A move holds on from its last key,
/// so the frames up to the last key any of them has say every place.
bool _usesApart(List<ReferenceUse> uses) {
  final last = [
    for (final use in uses)
      if (use.layer.mediaReference case final reference?)
        for (final lane in reference.fx.lanes) ...lane.keys.keys,
  ].fold(0, (last, frame) => frame > last ? frame : last);
  for (var frame = 0; frame <= last; frame += 1) {
    final moves = {for (final use in uses) referenceMoveAt(use.layer, frame)};
    if (moves.length > 1) {
      return true;
    }
  }
  return false;
}

/// Whether [layer]'s file stands still away from where it was laid — its
/// reference fx stands it at ONE pose ([referenceMoves] says it does not
/// move) other than the lay: what RASTERIZE takes as a picture where it
/// stands, no key (🗣️H86, 유저 2026-11-26 「그림자체를 그곳에 … 키 없이」).
bool standsStillAway(Layer layer) {
  final reference = layer.mediaReference;
  return reference != null &&
      !referenceMoves(layer) &&
      reference.poseAt(0) != reference.laid;
}

/// Whether [layer]'s reference fx moves its picture from frame to frame:
/// a lane of it keyed more than once.
bool referenceMoves(Layer layer) =>
    layer.mediaReference?.fx.lanes.any((lane) => lane.keys.length > 1) ??
    false;

/// What [referenceLetGo] answers: every use lets go of the reference, each
/// the way [uses] says, and where [switchOn] the switch they share comes on
/// with them.
final class ReferenceMoveCarried {
  const ReferenceMoveCarried(
    this.uses, {
    required this.switchOn,
    required this.framed,
  });

  final List<ReferenceUseLetGo> uses;
  final bool switchOn;

  /// Whether the cels are made a position apiece, as a movie's are — a
  /// movie's always, a still's where the uses take the picture as shown and
  /// one cel cannot hold it in place: its fx moves it (🗣️I-120-Q5), or the
  /// uses show it apart (🗣️I-120-Q22) — rather than taking it in place.
  final bool framed;

  /// Whether a cel takes a picture where a use shows it — the rasterize
  /// that bakes.
  bool get bakes => uses.any((use) => use.asShown);

  /// How many cels the uses' make where each picture is one of its own
  /// ([framed]): a cel at each place a use stands it, a movie's at each
  /// position of its block besides — one that two blocks or two uses show
  /// alike once, the bank being one. ⚠️A movie slower than the project shows
  /// a frame of it for several positions, and makes fewer: only its file
  /// says.
  int get picturesShown => {
    for (final letGo in uses)
      if (letGo.use.layer case final layer when layer.mediaReference != null)
        for (final poseAt in [celPosesOf(letGo)])
          for (final block in drawingBlocks(layer.timeline))
            for (var at = 0; at < block.length; at += 1)
              (
                file: layer.mediaReference!.assetPath,
                cel: block.frameId,
                position: isMovieReference(layer) ? at : 0,
                pose: poseAt(block.startIndex + at),
              ),
  }.length;
}

/// Where a cel made of what [letGo]'s use shows at a frame stands its
/// picture: where the reference fx the row wears stands the file there
/// ([rowAsItWearsItsFile]), or — the move its own transform's now — where
/// the file is laid.
TransformPose Function(int frame) celPosesOf(ReferenceUseLetGo letGo) {
  final (:use, track: _, :asShown) = letGo;
  final reference = rowAsItWearsItsFile(use.cut, use.layer).mediaReference!;
  return asShown ? reference.poseAt : (_) => reference.laid;
}

/// How one use lets go ([ReferenceMoveCarried]): the transform [track] it
/// is left with, and whether its cels take the picture where it shows it
/// ([asShown] — F-374-Q7 ②③: 「멈춘 참조는 한 장 (보이는 크기 그대로),
/// 움직이는 참조는 움직이는 프레임마다 한 장」) or where the file is laid,
/// the move its track's now.
typedef ReferenceUseLetGo = ({
  ReferenceUse use,
  TransformTrack track,
  bool asShown,
});

/// What [transformCarryingReferenceMove] answers.
sealed class ReferenceCarry {
  const ReferenceCarry();
}

/// The move carried: the row's transform [track], its switch [enabled].
final class ReferenceCarried extends ReferenceCarry {
  const ReferenceCarried(this.track, {required this.enabled});

  final TransformTrack track;
  final bool enabled;
}

/// The row's transform cannot carry the move — an attach row whose base
/// is gone, a file not laid 1:1, a shear, a transform read by blocks.
final class ReferenceUncarried extends ReferenceCarry {
  const ReferenceUncarried();
}

/// [layer]'s own transform with its REFERENCE FX's move carried into it —
/// what RASTERIZE leaves the row at as it lets the reference go (§6-f): the
/// cels stand at every frame where the fx stood the file, by the row's own
/// keys now.
///
/// 🗣️F-374-Q3 (유저 2026-10-17, 「움직임을 그 행의 트랜스폼 키로 옮긴다
/// (추천)」): the pictures stay as the cels hold them — laid where the file
/// was laid, 1:1 since Q1 — and the fx's keys become the row's.
/// 🔄RASTERIZE takes this only of a file that MOVES since H86 (유저
/// 2026-11-26 「그림자체를 그곳에 두개하면 … 키 없이 되잖아」): one standing
/// still away from its lay takes the picture where it stands
/// ([standsStillAway], [referenceLetGo]). The row
/// turns and scales them about where the file was laid, the picture's own
/// centre on its cels, as the fx turned the picture about its centre: that
/// place is the row's Anchor Point (none while it is the canvas's centre,
/// the lane's own default).
///
/// While none of the row's own lanes is keyed twice, the fx's keys are
/// carried AS THEY ARE — their frames, sides, paths and roving — each value
/// through the row's own pose, so the picture moves exactly as it did,
/// between keys too: but for a curved way under a row scaled unevenly,
/// which the walk by distance (I-89 ④) paces a little otherwise once the
/// scale has stretched it. A lane of the fx with no key carries its unkeyed
/// value as ONE key where the row starts — the way [transformTrackOfFramePoses]
/// keys a lane that never moves — none at the lane's identity, and a lane
/// the fx leaves as the row had it stays the row's ([_StillLanes]). Once
/// the row's own lanes move as well, the two moves are one only frame by
/// frame: the pose on every frame from the first key to the last is keyed
/// by [transformTrackOfFramePoses] — the keys of both on their frames, a
/// lane neither keys left as above, and a key more wherever a way between
/// them would stray from the picture by more than a pixel (유저 10-13 「1px
/// 까지 허용」).
///
/// A carried key keeps its NAME where [nameIsFree] says the row's naming
/// space holds no such name: the fx named its keys on itself alone, and the
/// row's lanes name across its 겸용 link group, where a name another use
/// holds would join keys the fx never named — and move them. The keys made
/// frame by frame carry none: their values are no longer the fx's.
///
/// The switch comes ON with the move (F-374-Q7 ①, 유저 2026-10-17: 「①은
/// 스위치를 켜고 키로」): a row whose transform is switched off shows none of
/// its own — the fx has no switch (I-68-Q1) — so the move is carried over
/// none, and the keys the row kept while it showed nothing give way.
/// A row with no move to carry keeps its transform and its switch as they
/// are — one that wears another's fx among them: it wears none of its own
/// reference fx ([rowAsItWearsItsFile]). ↩️It was [ReferenceUncarried] —
/// its file moved by its own fx then, and its transform was its base's.
///
/// [ReferenceUncarried] when the row's transform cannot carry the move
/// (F-374-Q7 ②③ — the cels take it): an attach row whose base is gone has
/// none of its own to key — its lanes are its base's — and a row scaled
/// unevenly under a picture turned other than by a quarter would have to
/// SHEAR it, which no pose does.
ReferenceCarry transformCarryingReferenceMove({
  required Cut cut,
  required Layer layer,
  required bool Function(TransformPropertyId property, String name)
  nameIsFree,
}) {
  final reference = rowAsItWearsItsFile(cut, layer).mediaReference;
  if (reference == null || reference.standsWhereLaid) {
    return ReferenceCarried(
      layer.transformTrack,
      enabled: layer.transformEnabled,
    );
  }
  final laid = reference.laid;
  // A row whose lanes are its base's has no transform of its own to key
  // ([attachRowWearsBaseComposite]) — one whose base is gone, which moves
  // by its own fx still: one whose base is there wears none of its own,
  // and stands where its file is laid (above).
  if (attachRowWearsBaseComposite(layer, cut.layers)) {
    return const ReferenceUncarried();
  }
  // A file is laid 1:1 and upright since F-374-Q1 (`placedReference`): the
  // carry reads the fx's pose as the row's over the cel's own pixels, and a
  // lay that is not would need that lay undone first.
  if (laid != TransformPose(center: laid.center)) {
    return const ReferenceUncarried();
  }
  // A row read by blocks reads the carried keys by blocks too: an fx that
  // moves the picture every frame would move it once a block.
  if (layer.fxBlocks != null &&
      layer.transformBasis == FxBasis.block &&
      referenceMoves(layer)) {
    return const ReferenceUncarried();
  }
  final canvas = cut.canvasSize;
  final (:shown, :moved) = _saidByKeys(cut, layer, reference);
  final row = shown.transformTrack;
  final own = [
    row.anchorPoint,
    ...row.positionLanes,
    row.scale,
    row.rotation,
  ];
  final track = own.every((lane) => lane.keys.length < 2)
      ? _keysCarried(shown, moved, canvas, nameIsFree)
      : _framesCarried(shown, moved, canvas, own);
  return track == null
      ? const ReferenceUncarried()
      : ReferenceCarried(track, enabled: true);
}

/// [layer] as it shows, and [reference] as it moves, by keys alone: what an
/// expression says is carried frame by frame, as a move of keys that cannot
/// be carried one by one is.
({Layer shown, MediaReference moved}) _saidByKeys(
  Cut cut,
  Layer layer,
  MediaReference reference,
) {
  final byKeys = rowsSaidByKeys(frames: cut.duration);
  return (
    shown: layer.copyWith(
      transformTrack: !layer.transformEnabled
          ? TransformTrack.empty()
          : transformWithRowsOfNumbers(
              layer.transformTrack,
              byKeys,
              rest: layerIdentityPose(cut.canvasSize),
            ).copyWith(opacity: layer.transformTrack.opacity),
    ),
    moved: reference.copyWith(
      fx: transformWithRowsOfNumbers(
        reference.fx,
        byKeys,
        rest: reference.pose,
      ),
    ),
  );
}

/// The fx's keys through the row's one pose ([transformCarryingReferenceMove]).
TransformTrack? _keysCarried(
  Layer layer,
  MediaReference reference,
  CanvasSize canvas,
  bool Function(TransformPropertyId property, String name) nameIsFree,
) {
  final carry = _KeysCarry(layer, reference, canvas, nameIsFree);
  // An uneven row scale carries only a picture the fx never turns other
  // than by a quarter.
  final turns = reference.fx.rotation.keys.length;
  if (!carry.carrier.carries(carry.turn) ||
      (!carry.carrier.even && turns > 1)) {
    return null;
  }
  final carried = TransformTrack.properties(
    anchorPoint: carry.still.anchorPoint(reference.laid.center),
    position: carry.position,
    halves: null,
    scale: carry.scale,
    rotation: carry.rotation,
    opacity: layer.transformTrack.opacity,
  );
  // A row that told its position apart does still where the fx says one
  // place; a move is keyed as the fx's keys are, whole — their path is no X
  // and Y's to walk ([positionToldApart]).
  return layer.transformTrack.halves == null ||
          carried.position.keys.length > 1
      ? carried
      : positionToldApart(carried, heldElsewhere: (_, _) => null);
}

/// Each of a row's lanes as the fx's keys carry them through its one pose.
class _KeysCarry {
  _KeysCarry(Layer layer, this.reference, CanvasSize canvas, this.nameIsFree)
    : carrier = _Carrier(_ownAt(layer, canvas, 0), canvas),
      still = _StillLanes(layer, canvas);

  final MediaReference reference;
  final bool Function(TransformPropertyId property, String name) nameIsFree;
  final _Carrier carrier;
  final _StillLanes still;

  TransformTrack get _fx => reference.fx;
  TransformPose get _pose => reference.pose;

  /// The one turn of an fx keyed at most once there.
  double get turn => _fx.rotation.isEmpty
      ? _pose.rotationDegrees
      : _fx.rotation.keys.values.first.value;

  PropertyTrack<CanvasPoint> get position => _fx.position.isEmpty
      ? still.position(carrier.centre(_pose.center))
      : _carried(
          _fx.position,
          TransformPropertyId.position,
          (key) => key.copyWith(
            value: carrier.centre(key.value),
            path: carrier.path(key.path),
          ),
        );

  PropertyTrack<CanvasPoint> get scale => _fx.scale.isEmpty
      ? still.scale(carrier.scaled(_pose.scale, turn))
      : _carried(
          _fx.scale,
          TransformPropertyId.scale,
          (key) => key.copyWith(value: carrier.scaled(key.value, turn)),
        );

  PropertyTrack<double> get rotation => _fx.rotation.isEmpty
      ? still.rotation(carrier.turned(_pose.rotationDegrees))
      : _carried(
          _fx.rotation,
          TransformPropertyId.rotation,
          (key) => key.copyWith(value: carrier.turned(key.value)),
        );

  /// [keys] carried one by one, each keeping its name where that is free.
  PropertyTrack<T> _carried<T>(
    PropertyTrack<T> keys,
    TransformPropertyId property,
    PropertyKey<T> Function(PropertyKey<T> key) carry,
  ) => keys.withKeys(
    keysNamedWhere(
      keys.keys.map((frame, key) => MapEntry(frame, carry(key))),
      (name, _) => nameIsFree(property, name),
    ),
  );
}

/// What one of [layer]'s lanes is left as where it stands at ONE value
/// all along and neither move keys it — the row's own lane while it stands
/// there already, none at the lane's identity, else ONE key where the row
/// starts: the way [transformTrackOfFramePoses] keys a lane that never
/// moves. ⛔One law for a lane the keys carry and a lane the frames do.
class _StillLanes {
  _StillLanes(this.layer, CanvasSize canvas)
    : centre = layerIdentityPose(canvas).center,
      start = layer.timeline.isEmpty ? 0 : layer.timeline.firstKey()!;

  final Layer layer;

  /// The canvas's centre: an empty Position's and Anchor Point's value.
  final CanvasPoint centre;

  /// Where the row starts — the frame a lane that never moves is keyed on.
  final int start;

  TransformTrack get _row => layer.transformTrack;

  PropertyTrack<CanvasPoint> anchorPoint(CanvasPoint value) =>
      _held(_row.anchorPoint, value, centre, _pathKeyed);

  PropertyTrack<CanvasPoint> position(CanvasPoint value) =>
      _held(_ownPosition, value, centre, _pathKeyed);

  /// Where the row stood, whole: told apart it says one place all along, as
  /// every lane asked here does.
  PropertyTrack<CanvasPoint> get _ownPosition => switch (_row.halves) {
    (:final x, :final y) when x.isEmpty && y.isEmpty => PropertyTrack.empty(),
    final halves? => _pathKeyed(positionHalvesAt(halves, 0, () => centre)),
    null => _row.position,
  };

  PropertyTrack<CanvasPoint> scale(CanvasPoint value) =>
      _held(_row.scale, value, uniformScale(1), _keyed);

  PropertyTrack<double> rotation(double value) =>
      _held(_row.rotation, value, 0.0, _keyed);

  /// [fitted] — a lane fitted frame by frame on the frames [keyedOn] —
  /// left as [held] leaves it where neither move keys it and it came out
  /// ONE key, never moving.
  PropertyTrack<T> settled<T>(
    PropertyTrack<T> fitted,
    Iterable<int> keyedOn,
    PropertyTrack<T> Function(T value) held,
  ) => keyedOn.isEmpty && fitted.keys.length == 1
      ? held(fitted.keys.values.single.value)
      : fitted;

  PropertyTrack<T> _held<T>(
    PropertyTrack<T> own,
    T value,
    T identity,
    PropertyTrack<T> Function(T value) keyed,
  ) {
    final owned = own.keys.isEmpty ? identity : own.keys.values.single.value;
    return value == owned
        ? own
        : value == identity
        ? PropertyTrack<T>.empty()
        : keyed(value);
  }

  PropertyTrack<T> _keyed<T>(T value) =>
      PropertyTrack(keys: {start: PropertyKey(value)});

  /// [_keyed] on a lane whose keys walk a path: its one write
  /// ([pathLaneKeyed]).
  PropertyTrack<CanvasPoint> _pathKeyed(CanvasPoint value) =>
      pathLaneKeyed(PropertyTrack.empty(), start, value);
}

/// The two moves frame by frame ([transformCarryingReferenceMove]).
TransformTrack? _framesCarried(
  Layer layer,
  MediaReference reference,
  CanvasSize canvas,
  List<PropertyTrack<Object?>> own,
) {
  final fx = reference.fx;
  Set<int> keyed(Iterable<PropertyTrack<Object?>> lanes) => {
    for (final lane in lanes) ...lane.keys.keys,
  };
  final frames = keyed([...own, ...fx.lanes]).toList()..sort();
  // A row read by blocks shows its last key from the block after the one
  // it falls in (I-120-Q10): the frames run on to there.
  var last = frames.last;
  while (layer.transformReadFrame(last) < frames.last) {
    last += 1;
  }
  final byFrame = <int, LayerPoseSample>{};
  for (var frame = frames.first; frame <= last; frame += 1) {
    final carrier = _Carrier(_ownAt(layer, canvas, frame), canvas);
    final pose = carrier.pose(reference.poseAt(frame));
    if (pose == null) {
      return null;
    }
    // The anchor is where the file was laid on every frame — a lane of its
    // own, left as a still one is.
    byFrame[frame] = (pose: pose, anchorPoint: null);
  }
  final row = layer.transformTrack;
  final keyedOn = (
    anchorPoint: const <int>{},
    // The picture's centre goes where the row's whole pose puts the fx's:
    // every lane of the row moves it.
    position: keyed([...own, fx.position]),
    scale: keyed([row.scale, fx.scale]),
    rotation: keyed([row.rotation, fx.rotation]),
  );
  final fitted = transformTrackOfFramePoses(
    byFrame,
    keyedOn: keyedOn,
    apart: row.halves != null,
  );
  final still = _StillLanes(layer, canvas);
  return TransformTrack.properties(
    anchorPoint: still.anchorPoint(reference.laid.center),
    position: fitted.position,
    halves: fitted.halves,
    scale: still.settled(fitted.scale, keyedOn.scale, still.scale),
    rotation: still.settled(fitted.rotation, keyedOn.rotation, still.rotation),
    opacity: row.opacity,
  );
}

/// [layer]'s own pose and anchor at [frame] — its identity while its lanes
/// are empty.
LayerPoseSample _ownAt(Layer layer, CanvasSize canvas, int frame) => (
  pose:
      resolveLayerPoseAt(layer: layer, canvasSize: canvas, frameIndex: frame) ??
      layerIdentityPose(canvas),
  anchorPoint: resolveLayerAnchorPointAt(layer: layer, frameIndex: frame),
);

/// The row's own pose at one frame, as it carries where the fx stands the
/// picture: the fx's centre goes where the row's placement puts it, the
/// fx's turn after the row's, and the fx's two scales — over the cel's own
/// pixels, the file laid 1:1 — under the row's, whose two axes a quarter
/// turn of the picture swaps. ⛔One law for a key carried and a frame
/// carried: the composite's own order, the row's pose over the fx's move
/// (`placementUnderFolders`' `within`).
class _Carrier {
  _Carrier(LayerPoseSample own, CanvasSize canvas)
    : placement = placementOf(own, canvas),
      turn = own.pose.rotationDegrees,
      scale = own.pose.scale;

  final LayerPlacement placement;
  final double turn;
  final CanvasPoint scale;

  bool get even => scale.x == scale.y;

  /// Whether a picture the fx turns by [shown] stands under the row's
  /// scale without a shear: an even scale carries any turn, an uneven one
  /// a quarter's.
  bool carries(double shown) => even || shown % 90 == 0;

  CanvasPoint centre(CanvasPoint shown) => placement.apply(shown);

  /// A key's handles as the placement carries them: a split pair each
  /// stretched and turned, a joined pair's one line turned and both its
  /// reaches stretched as far as the line is — still one line.
  KeyPath path(KeyPath shown) => switch (shown) {
    SplitPath(:final ahead, :final behind) => SplitPath(
      ahead: _stretched(ahead),
      behind: _stretched(behind),
    ),
    JoinedPath() => _joined(shown),
    _ => shown,
  };

  JoinedPath _joined(JoinedPath shown) {
    final JoinedPath(:degrees, :ahead, :behind) = shown;
    final stretch = _stretched(
      CanvasPoint(x: turnCos(degrees), y: turnSin(degrees)),
    ).distanceTo(CanvasPoint(x: 0, y: 0));
    return JoinedPath(
      degrees: placement.mapAxisAngleDegrees(degrees),
      ahead: ahead * stretch,
      behind: behind * stretch,
    );
  }

  CanvasPoint _stretched(CanvasPoint reach) => CanvasPoint(
    x: placement.a * reach.x + placement.c * reach.y,
    y: placement.b * reach.x + placement.d * reach.y,
  );

  double turned(double shown) => turn + shown;

  CanvasPoint scaled(CanvasPoint shown, double shownTurn) {
    final swapped = !even && (shownTurn / 90).round().isOdd;
    return CanvasPoint(
      x: (swapped ? scale.y : scale.x) * shown.x,
      y: (swapped ? scale.x : scale.y) * shown.y,
    );
  }

  /// The row's pose that stands the picture where [shown] does, or null
  /// when it would shear.
  TransformPose? pose(TransformPose shown) {
    if (!carries(shown.rotationDegrees)) {
      return null;
    }
    final scales = scaled(shown.scale, shown.rotationDegrees);
    return TransformPose(
      center: centre(shown.center),
      scaleX: scales.x,
      scaleY: scales.y,
      rotationDegrees: turned(shown.rotationDegrees),
    );
  }
}
