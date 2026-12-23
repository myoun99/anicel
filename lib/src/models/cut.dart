import '../core/collection_equality.dart';
import '../core/frozen_collections.dart';
import 'canvas_size.dart';
import 'cut_camera.dart';
import 'cut_id.dart';
import 'cut_metadata.dart';
import 'drawing_guide.dart';
import 'layer.dart';
import 'layer_kind.dart';
import 'layer_section_defaults.dart';
import 'layer_sections.dart';

class Cut {
  /// 🚨[layers] STAND IN SECTION ORDER, whatever order they were handed in
  /// ([sectionedLayerOrder]): drawing rows, then SE, then the camera
  /// section — direction, transition, camera.
  ///
  /// 🗣️F-596 (유저 2026-11-15): 「디렉션레이어는 위치적으로 이거보다 위
  /// 레이어는 없기때문에 액션란들 그림보다 항상 위에 있어야하는데 그게
  /// 아닌거같음」. The timeline sorted the rows into sections as it showed
  /// them, and the picture painted them in the order they were stored, so
  /// the two answered one question twice: a row made in a NEW cut (its
  /// direction row and its camera, nothing else) went in above the
  /// direction row it stands under on the timeline, and painted over its
  /// drawings. Here, the one place a cut's rows are set, there is one
  /// order — and every door that adds, moves or loads a row goes through it.
  Cut({
    required this.id,
    required this.name,
    required List<Layer> layers,
    required this.duration,
    required this.canvasSize,
    this.metadata = const CutMetadata.empty(),
    this.leadingGapFrames = 0,
    CutCamera? camera,
    CutGuides? guides,
  }) : assert(leadingGapFrames >= 0),
       layers = frozenList(
         isInSectionOrder(layers) ? layers : sectionedLayerOrder(layers),
       ),
       camera = camera ?? CutCamera.empty(),
       guides = guides ?? CutGuides.empty;

  final CutId id;
  final String name;
  final List<Layer> layers;
  final int duration;

  /// Empty frames BEFORE this cut on the track's global axis (black on
  /// playback/export). Track list order stays the single source of cut
  /// sequence — a gap is an attribute of the boundary, so overlap is
  /// unrepresentable and reorders need no renumbering.
  final int leadingGapFrames;

  final CanvasSize canvasSize;
  final CutMetadata metadata;
  final CutCamera camera;

  /// The drawing guides (symmetry/perspective) this cut draws with.
  ///
  /// Cut-level because a guide is set up for the BACKGROUND being drawn:
  /// pinned to the viewport it would slide off the artwork on zoom, pinned
  /// to a layer it would need redrawing on every new cel. 겸용 cuts show one
  /// physical cel in two places, so their guides are kept identical — see
  /// the guide command's fan-out over [Project.linkRegistry].
  final CutGuides guides;

  /// Whether a row of a kind this build has no word for stands here
  /// ([LayerKind.unread]) — such a cut is made again by no copy: no 겸용 of
  /// it, no copy or duplicate of it. A row this build cannot make is copied
  /// by none (🗣️유저 12-10, card
  /// files-open-across-versions-from-the-public-release -Q4 「복사 안 됨」
  /// · -Q5 「겸용 컷은 막고 이유를 알린다」).
  bool get holdsUnreadRows =>
      layers.any((row) => row.kind == LayerKind.unread);

  // The V-track transform/fade left the cut (R4): the effects live on
  // [Track.transformTrack], keys on the GLOBAL frame axis — moving a cut
  // does not move them.
  // ⛔A legacy cut-level 'transform' entry is NOT lifted anywhere: since
  // `85ec3f59` tore the V row's transform down there is nothing to load it
  // into, so `Track.fromJson` reads the key and DROPS it and an old project
  // opens one row lighter. This comment said "lifted onto the track at load
  // (track_transform_migration.dart)" — the file went with that commit and
  // the sentence outlived both it and the behaviour it described.

  Cut copyWith({
    CutId? id,
    String? name,
    List<Layer>? layers,
    int? duration,
    CanvasSize? canvasSize,
    CutMetadata? metadata,
    int? leadingGapFrames,
    CutCamera? camera,
    CutGuides? guides,
  }) {
    return Cut(
      id: id ?? this.id,
      name: name ?? this.name,
      layers: layers ?? this.layers,
      duration: duration ?? this.duration,
      canvasSize: canvasSize ?? this.canvasSize,
      metadata: metadata ?? this.metadata,
      leadingGapFrames: leadingGapFrames ?? this.leadingGapFrames,
      camera: camera ?? this.camera,
      guides: guides ?? this.guides,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id.toJson(),
    'name': name,
    'layers': [for (final layer in layers) layer.toJson(posedOn: canvasSize)],
    'duration': duration,
    'canvasSize': canvasSize.toJson(),
    'metadata': metadata.toJson(),
    // Omitted at 0: legacy files load gap-free with no migration.
    if (leadingGapFrames > 0) 'leadingGap': leadingGapFrames,
    'camera': camera.toJson(canvas: canvasSize),
    // Omitted while empty, the same way the gap is: every existing file
    // loads guide-free with no migration step.
    if (guides.isNotEmpty) 'guides': guides.toJson(),
  };

  factory Cut.fromJson(Map<String, dynamic> json) {
    final id = CutId.fromJson(json['id'] as Map<String, dynamic>);
    return Cut(
      id: id,
      name: json['name'] as String,
      // Older files predate the SE/instruction fixture rows; backfill them
      // on load so every cut meets the S1·S2 + CAM floors.
      layers: withEnsuredSectionLayers(
        id,
        (json['layers'] as List<dynamic>)
            .map((layer) => Layer.fromJson(layer as Map<String, dynamic>))
            .toList(),
      ),
      duration: json['duration'] as int,
      canvasSize: CanvasSize.fromJson(
        json['canvasSize'] as Map<String, dynamic>,
      ),
      metadata: json['metadata'] == null
          ? const CutMetadata.empty()
          : CutMetadata.fromJson(json['metadata'] as Map<String, dynamic>),
      leadingGapFrames: (json['leadingGap'] as int?) ?? 0,
      camera: json['camera'] == null
          ? null
          : CutCamera.fromJson(json['camera'] as Map<String, dynamic>),
      guides: json['guides'] == null
          ? null
          : CutGuides.fromJson(json['guides'] as Map<String, dynamic>),
      // Legacy 'transform' entries are read and dropped by Track.fromJson,
      // not here — the cut model carries no transform any more (R4). The old
      // 'folders' table stays ignored the same way (no production data).
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Cut &&
          other.id == id &&
          other.name == name &&
          listEquals(other.layers, layers) &&
          other.duration == duration &&
          other.canvasSize == canvasSize &&
          other.metadata == metadata &&
          other.leadingGapFrames == leadingGapFrames &&
          other.camera == camera &&
          other.guides == guides;

  @override
  int get hashCode => Object.hash(
    id,
    name,
    Object.hashAll(layers),
    duration,
    canvasSize,
    metadata,
    leadingGapFrames,
    camera,
    guides,
  );

  @override
  String toString() =>
      'Cut(id: $id, name: $name, layers: $layers, duration: $duration, canvasSize: $canvasSize, metadata: $metadata, camera: $camera)';
}
