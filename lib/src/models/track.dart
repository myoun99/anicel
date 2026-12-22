import '../core/collection_equality.dart';
import '../core/frozen_collections.dart';
import 'cut.dart';
import 'layer.dart';
import 'layer_effect.dart';
import 'layer_section_defaults.dart';
import 'track_burn_in.dart';
import 'track_conte.dart';
import 'track_id.dart';
import 'unread_json.dart';

/// What a V row wears over its film — its effect chain, its burn-in and the
/// master over both — written together as one edit ([Track.fx]).
typedef TrackFx = ({
  List<LayerEffect> effects,
  TrackBurnIn burnIn,
  bool fxEnabled,
});

class Track {
  Track({
    required this.id,
    required this.name,
    required List<Cut> cuts,
    List<Layer> seLayers = const [],
    Layer? transitionLayer,
    List<LayerEffect> effects = const [],
    TrackBurnIn? burnIn,
    this.fxEnabled = true,
    TrackConte? conte,
    this.lanesExpanded = false,
    Set<String> expandedLaneGroups = const {},
    this.unread,
  }) : cuts = unread == null || cuts.isEmpty && seLayers.isEmpty
           ? frozenList(cuts)
           // What it holds is in what the file wrote, which this build does
           // not read: a cut or row given it would be lost on the next save.
           : throw ArgumentError.value(
               id,
               'id',
               'a track of a kind this build has no word for takes no cut or '
                   'row',
             ),
       seLayers = frozenList(seLayers),
       // ⛔NOT NORMALIZED, the same as a row — order is free and it means
       // what it says.
       // Its masks before the rest, as a row's are ([Layer.effects]).
       effects = frozenList(effectsInTheirOrder(effects)),
       burnIn = burnIn ?? TrackBurnIn.untouched,
       transitionLayer = transitionLayer ?? createTrackTransitionLayer(id),
       conte = conte ?? TrackConte.none,
       expandedLaneGroups = frozenSet(expandedLaneGroups);

  final TrackId id;
  final String name;
  final List<Cut> cuts;

  /// The track's SE rows (S1·S2·…): TRACK-owned, timeline keys on the
  /// track's GLOBAL frame axis so a sound may cross cut boundaries. Row
  /// order is list order and the display name is [Layer.name] — the single
  /// ordering every panel renders. Cut trims/reorders do NOT move SE
  /// content (NLE audio-track semantics — the precondition for
  /// cut-crossing sounds).
  final List<Layer> seLayers;

  /// The track's ONE transition row: O.L / F.I / F.O spans on the track's
  /// GLOBAL frame axis, exactly like [seLayers] and for the same reason —
  /// an O.L straddles a cut boundary, so it cannot belong to either cut.
  ///
  /// What it holds are ordinary [InstructionEvent]s; the span gestures, the
  /// edit dialog and the bowtie painter are the direction row's, unchanged.
  /// A CUT's timeline PROJECTS this row, and an edit made there is written
  /// here — the data lives on the global axis only (유저 2026-09-25: 「원본
  /// 데이터는 글로벌에서 가지고있음. 일방적인 투영만 하되 편집은 가능하게」;
  /// it had been 「컷 타임라인은 보여주기만」 since 08-09).
  ///
  /// Always present (a fixture like the cut's camera row): older files
  /// backfill one on load, so no consumer has to handle its absence.
  final Layer transitionLayer;

  // A track HAD a transform of its own — pose lanes plus the fade's opacity
  // lane, on the global axis. It is gone (user, 2026-08-09/08-10), and what
  // replaces it is a RULE rather than a deletion: [timelineRowOwnsTransform],
  // which the rails ask, so another row can be given the same answer in one
  // case instead of a hand-edit per rail.
  //
  // It meant AE PRECOMP: a whole track's finished output posed on the camera's
  // stage. That needs several tracks to mean anything, and with no V-track
  // authoring there is only ever one — moving it is moving the film, which is
  // the camera's job. Its opacity lane carried the cut fade; F.I/F.O spans on
  // [transitionLayer] carry that now, where the span's length IS the ramp and
  // two overlapping cuts can hold different values.

  /// The V track's EFFECT CHAIN — the same [LayerEffect] vocabulary a layer
  /// carries, one level up: a layer's chain filters that layer's picture,
  /// and this one filters the whole COMPOSITED CUT under the playhead (user
  /// 2026-08-08: "레이어에 fx 거는 거랑 똑같이 컷에 fx를 거는 느낌").
  ///
  /// TRACK-owned with keys on the GLOBAL frame axis (R4): a cut trim or
  /// reorder must not drag the V row's authoring with it. A grade that should
  /// end with a cut is keyed to end there.
  ///
  /// STAYS through the transform teardown, on purpose — the user's rule was
  /// "the transform member goes, but effects must still be addable".
  ///
  /// Applied around the cut's composited picture in each render route, never
  /// baked, and bypassed by [fxEnabled].
  final List<LayerEffect> effects;

  /// The V row's burn-in ([TrackBurnIn]), on the track's frames as its
  /// [effects] are, and off with them ([fxEnabled]).
  final TrackBurnIn burnIn;

  /// Whether [burnIn] is on the picture: by its own switch and the row's.
  bool get burnsIn => fxEnabled && burnIn.enabled;

  /// The row's fx as one ([TrackFx]).
  TrackFx get fx => (effects: effects, burnIn: burnIn, fxEnabled: fxEnabled);

  /// What the file wrote of a track of a kind this build has no word for
  /// — all of it but what this build was told of the track, its id and
  /// name ([_toldOfUnread]), written back as it came ([toJson]). Its cuts
  /// and rows are in it, unread: the track shows nothing, plays nothing
  /// and holds every picture under its name (`CelOwners`), and nothing
  /// that picks a track to work on picks it. Null on every track of the
  /// kind this build knows, the one a file names `video`.
  ///
  /// 🗣️files-open-across-versions-from-the-public-release-Q3 (유저
  /// 2026-12-10, 「메모대로 — 늘 열고, 못 불러온 것은 경고 행으로」) — a
  /// track as a row of a kind this build has no word for is kept
  /// (`Layer.unread`). ↩️The kind was read by name and an unknown one
  /// refused the whole file; and `audio` was a kind no code made a track
  /// of, which a newer build's sound track would have been read as a
  /// picture track by (저장 2026-12-11).
  final UnreadJson? unread;

  // ↩️A track HAD a static opacity of its own (R9 #21) — the resting value
  // its fade lane multiplied, set by a bar on the V row's head. The fade
  // lane went with the transform (above), and the bar and the value went
  // on 2026-10-08 (I-73, 유저: 「V행의 불투명도랑 비지블 필요없어보여서
  // 삭제하고싶은데 어때」 · 「5. 값도지움」): a track is not seen through.

  /// The track's fx MASTER (R9 #21), persisted like every fx switch since
  /// R8. False bypasses the track's whole cut-level fx work — the pose, the
  /// fade AND the [effects] chain — on every cut it owns, which is what the
  /// V row's switch means when the user reaches for it: the per-cut switches
  /// under it stay as they were.
  final bool fxEnabled;

  /// The STRUCTURE every cut's conte wears (F-343): the rows and 공정
  /// folders riding the conte, in order, and what each one wears. The
  /// rows themselves stay each cut's — this says only which there are and
  /// how they stand ([TrackConte]).
  final TrackConte conte;

  /// Whether the V row's property-lane twirl-down is open — the lanes of
  /// its [effects] live under it. The row's own, as a layer row's is
  /// ([Layer.lanesExpanded], F-360): it undoes, and the file keeps it. The
  /// rails name the row by its lane carrier (`trackTransformLaneCarrierId`).
  /// ↩️It was the storyboard's `RailView.storyboardTransformTracks`,
  /// session-only.
  final bool lanesExpanded;

  /// The LANE GROUPS twirled open inside the V row's twirl-down, by lane id
  /// — one header per effect — as a layer row's are
  /// ([Layer.expandedLaneGroups]). ↩️They were the storyboard's
  /// `RailView.storyboardTransformGroups`, session-only.
  final Set<String> expandedLaneGroups;

  Track copyWith({
    TrackId? id,
    String? name,
    List<Cut>? cuts,
    List<Layer>? seLayers,
    Layer? transitionLayer,
    List<LayerEffect>? effects,
    TrackBurnIn? burnIn,
    bool? fxEnabled,
    TrackConte? conte,
    bool? lanesExpanded,
    Set<String>? expandedLaneGroups,
  }) {
    return Track(
      id: id ?? this.id,
      name: name ?? this.name,
      cuts: cuts ?? this.cuts,
      seLayers: seLayers ?? this.seLayers,
      transitionLayer: transitionLayer ?? this.transitionLayer,
      effects: effects ?? this.effects,
      burnIn: burnIn ?? this.burnIn,
      fxEnabled: fxEnabled ?? this.fxEnabled,
      conte: conte ?? this.conte,
      lanesExpanded: lanesExpanded ?? this.lanesExpanded,
      expandedLaneGroups:
          expandedLaneGroups ?? this.expandedLaneGroups,
      unread: unread,
    );
  }

  /// The one kind of track this build has a word for, as a file names it.
  static const _video = 'video';

  /// The fields [unread] leaves out: what this build was told of the
  /// track.
  static const _toldOfUnread = {'id', 'name'};

  Map<String, dynamic> toJson() => switch (unread) {
    // A track of a kind this build has no word for goes back as the file
    // wrote it, with what this build was told of it — as a row of one does
    // (`Layer.toJson`).
    final unread? => {...unread.json, 'id': id.toJson(), 'name': name},
    null => _ownJson(),
  };

  Map<String, dynamic> _ownJson() => {
    'id': id.toJson(),
    'name': name,
    'cuts': cuts.map((cut) => cut.toJson()).toList(),
    'seLayers': seLayers.map((layer) => layer.toJson()).toList(),
    // R8's rule again: a default is silence. An untouched transition row
    // carries no spans and no flag changes, so it writes nothing and a file
    // that never used one keeps exactly the shape it had.
    if (transitionLayer != createTrackTransitionLayer(id))
      'transition': transitionLayer.toJson(),
    if (effects.isNotEmpty)
      'effects': [for (final effect in effects) effect.toJson()],
    if (burnIn != TrackBurnIn.untouched) 'burnIn': burnIn.toJson(),
    'type': _video,
    // R8's rule: a default is silence — a switch that is on writes no key.
    if (!fxEnabled) 'fxEnabled': false,
    // R8's rule again: a track no conte stood on writes nothing.
    if (!conte.isEmpty) 'conte': conte.toJson(),
    // …and a shut twirl nothing, as a layer row's does.
    if (lanesExpanded) 'lanesExpanded': true,
    if (expandedLaneGroups.isNotEmpty)
      'expandedLaneGroups': [...expandedLaneGroups]..sort(),
  };

  factory Track.fromJson(Map<String, dynamic> json) {
    final id = TrackId.fromJson(json['id'] as Map<String, dynamic>);
    if (json['type'] != _video) {
      return Track(
        id: id,
        name: json['name'] as String? ?? '',
        cuts: const [],
        unread: UnreadJson({
          for (final MapEntry(:key, :value) in json.entries)
            if (!_toldOfUnread.contains(key)) key: value,
        }, kind: json['type']),
      );
    }
    final cutsJson = (json['cuts'] as List<dynamic>).cast<Map<String, dynamic>>();
    final cuts = cutsJson.map(Cut.fromJson).toList();
    // No key = an untouched transition row, which the writer leaves out: a
    // fresh empty one, so nothing downstream sees an absence.
    final transitionJson = json['transition'];
    final transitionLayer = transitionJson is Map<String, dynamic>
        ? Layer.fromJson(transitionJson)
        : createTrackTransitionLayer(id);
    final fxEnabled = json['fxEnabled'] as bool? ?? true;
    final effectsJson = json['effects'] as List<dynamic>?;
    final effects = <LayerEffect>[
      for (final effect in effectsJson ?? const [])
        LayerEffect.fromJson(effect as Map<String, dynamic>),
    ];
    return Track(
      id: id,
      name: json['name'] as String,
      cuts: cuts,
      seLayers: withEnsuredTrackSeLayers(id, [
        for (final layer in json['seLayers'] as List<dynamic>)
          Layer.fromJson(layer as Map<String, dynamic>),
      ]),
      transitionLayer: transitionLayer,
      effects: effects,
      burnIn: switch (json['burnIn']) {
        final Map<String, dynamic> burnIn => TrackBurnIn.fromJson(burnIn),
        _ => null,
      },
      fxEnabled: fxEnabled,
      // No key = a track no conte stood on, which the writer leaves out —
      // or one whose cuts' contes say their structure themselves, which
      // the first write lays from them (`trackWithItsConteLaid`).
      conte: switch (json['conte']) {
        final Map<String, dynamic> conte => TrackConte.fromJson(conte),
        _ => TrackConte.none,
      },
      lanesExpanded: json['lanesExpanded'] as bool? ?? false,
      expandedLaneGroups: {
        for (final laneId
            in json['expandedLaneGroups'] as List<dynamic>? ?? const [])
          laneId as String,
      },
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Track &&
          other.id == id &&
          other.name == name &&
          listEquals(other.cuts, cuts) &&
          listEquals(other.seLayers, seLayers) &&
          other.transitionLayer == transitionLayer &&
          listEquals(other.effects, effects) &&
          other.burnIn == burnIn &&
          other.fxEnabled == fxEnabled &&
          other.conte == conte &&
          other.lanesExpanded == lanesExpanded &&
          setEquals(other.expandedLaneGroups, expandedLaneGroups) &&
          other.unread == unread;

  @override
  int get hashCode => Object.hash(
    id,
    name,
    Object.hashAll(cuts),
    Object.hashAll(seLayers),
    transitionLayer,
    Object.hashAll(effects),
    burnIn,
    fxEnabled,
    conte,
    lanesExpanded,
    Object.hashAllUnordered(expandedLaneGroups),
    unread,
  );

  @override
  String toString() =>
      'Track(id: $id, name: $name, cuts: $cuts, seLayers: $seLayers, '
      'transition: $transitionLayer'
      '${unread == null ? '' : ', unread: $unread'})';
}
