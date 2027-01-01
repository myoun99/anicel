import '../../models/cut_id.dart';
import '../../models/frame.dart';
import '../../models/frame_id.dart';
import '../../models/layer.dart';
import '../../models/layer_effect.dart';
import '../../models/layer_id.dart';
import '../../models/layer_link_registry.dart';
import '../../models/project.dart';
import '../../models/timeline_exposure.dart';
import '../../models/track_matte.dart';
import '../command.dart';
import '../editing/cut_duplicate_helpers.dart'
    show duplicateFrameContent, remapTimelineExposure;
import '../editing/default_layer_helpers.dart' show linkedCopyCoveringCelFor;
import '../project_lookup.dart';
import '../project_repository.dart';
import '../project_tree_editor.dart';
import 'link_mirror.dart';
import '../../core/inserted_at.dart';

/// One 겸용 sibling's copy of a layer being created: the cut it lands in,
/// the id it takes there, and its ANCHORS resolved to that cut's own rows.
///
/// Ids are PLANNED by the caller (the repo's rule for every mirroring
/// command) so undo/redo replay the same addresses. The anchors matter
/// because a new row inherits the active row's folder and may ride an
/// attach base — ids from the ORIGIN cut, which would point at a stranger's
/// rows if copied verbatim.
class AddLayerMirror {
  const AddLayerMirror({
    required this.cutId,
    required this.layerId,
    this.folderId,
    this.attachedToLayerId,
    required this.effects,
    required this.matte,
    this.bornCelId,
  });

  final CutId cutId;
  final LayerId layerId;

  /// The sibling's own folder row, when the source sits in one.
  final LayerId? folderId;

  /// The sibling's own attach base, when the source rides one.
  final LayerId? attachedToLayerId;

  /// The source's effects, naming the sibling's own rows where they name
  /// the source's ([effectsWithRowsRenamed]).
  final List<LayerEffect> effects;

  /// The row it is shown through, the sibling's own where the source's is.
  final TrackMatte? matte;

  /// The cel of its own this copy is born with, when the row is one born
  /// with a frame — a covering row's fresh panel over ITS cut (F-99), an
  /// animation row's first cel (I-138) — null for a row whose copies start
  /// with nothing on their lane.
  final FrameId? bornCelId;
}

/// Adds a layer, and the same layer to every 겸용 (linked) sibling cut in
/// [mirrors] — layer EXISTENCE is shared structure, so a row created in
/// one use site appears in all of them ("존재는 공유, 내용은 각자").
///
/// The copies share the source's cels by construction (same FrameIds, the
/// bank the registry group makes canonical) and start with an EMPTY
/// timeline, as a 겸용's rows do however they come to it
/// ([CreateLinkedCutCommand], [ConvertToLinkedCutCommand]): its pictures are
/// theirs together, its timing each cut's own. Everything after creation
/// follows the ordinary rules — lane edits stay per-use, mirrored properties
/// fan out through [linkMirrorTargets].
///
/// ↩️They started with the source's timeline — 「a row created empty has no
/// lane worth protecting yet」, written when a row created was all that came
/// this way. A row PUT in a cut came to (F-398) with its timing: pictures
/// brought into one cut stood a frame each over the drawings of the others
/// (캔버스 베이스 패널 2026-12-22). The cuts of a 동기컷 are one cut, and are
/// kept so where every write is (`projectWithItsSyncsAligned`).
///
/// ↩️A ROW BORN WITH A FRAME IS BORN WITH ITS OWN IN EVERY CUT — the conte
/// row and the image row, and an animation row Add Layer makes, born with
/// its first cel (I-138) ([AddLayerMirror.bornCelId]). The copies
/// used to start on the source's own cel, an UNNAMED picture the cuts
/// shared: 유저 2026-09-12 (F-98) 「이미지 레이어는 이름이 없는 상태인데도
/// 겸용컷이랑 링크되는데, 그게아니라 애니메이션 레이어랑 똑같이 이름이
/// 같아야만 링크되도록. 이름 안정해지면 별개것임」, and of the conte row
/// 2026-09-26 「동작은 링크안하고 독립인상태 그대로」. It is the birth 겸용컷
/// 생성 already gives such a row (F-99: 「생성시 기본적으로 프레임 생성되는데
/// 그 법 그대로 재사용/통일」): every panel joins the one bank, and each lane
/// shows its own. A REFERENCE row's copy is born with the picture of the
/// file its source shows, as 겸용컷 생성 gives it (🗣️I-120-Q24 · Q29,
/// [linkedCopyCoveringCelFor]): a file placed, or a reference row pasted or
/// duplicated, in a cut with a 겸용 ([picturedPanels]). ↩️It was born blank
/// here, which took the row's 参照 header off in every cut.
class AddLayerCommand implements Command {
  AddLayerCommand({
    required this.repository,
    required this.cutId,
    required this.layer,
    this.insertionIndex,
    this.mirrors = const [],
    this.linkGroupId,
  }) : assert(
         mirrors.isEmpty || linkGroupId != null,
         'Mirrored creation needs a planned link-group id.',
       );

  final ProjectRepository repository;
  final CutId cutId;
  final Layer layer;
  final int? insertionIndex;

  /// The sibling cuts this layer also appears in, with their planned ids.
  final List<AddLayerMirror> mirrors;

  /// The planned id of the link group the source and its mirrors join.
  final String? linkGroupId;

  Project? _previousProject;

  /// The panels [layer]'s copies were born showing a picture of its file
  /// in, each with the cel of [layer] whose picture it is
  /// ([linkedCopyCoveringCelFor]) — none for a row that shows no file.
  ///
  /// ⚠️A row comes in BEFORE its pictures do — an import bakes them, a
  /// paste copies them, after this runs — so the door that lays them gives
  /// each panel its cel's then (`givePanelsTheirPictures`). A redo finds
  /// them where they were laid, as it finds the row's own.
  Map<FrameId, FrameId> get picturedPanels => _picturedPanels;
  Map<FrameId, FrameId> _picturedPanels = const {};

  @override
  String get description => 'Add layer ${layer.name}';

  @override
  void execute() {
    _previousProject = repository.requireProject();
    if (mirrors.isEmpty) {
      repository.insertLayer(cutId: cutId, layer: layer, index: insertionIndex);
      return;
    }

    repository.updateProject((project) {
      final source = requireCut(project, cutId);
      final sourceIndex = insertionIndex ?? source.layers.length;

      // Each copy's own cel — a panel over ITS cut, or the source's first
      // cel under the copy's id — and the one bank every member holds: the
      // source's cels and all of the copies'.
      final panels = {
        for (final mirror in mirrors)
          if (mirror.bornCelId case final cel?)
            mirror.layerId: layer.kind.coversWithoutGaps
                ? linkedCopyCoveringCelFor(
                    layer,
                    frameId: cel,
                    cutDuration: requireCut(project, mirror.cutId).duration,
                  )
                : _firstCelAs(cel),
      };
      _picturedPanels = {
        for (final cel in panels.values) cel.frame.id: ?cel.picturedFrom?.id,
      };
      final row = panels.isEmpty
          ? layer
          : layer.copyWith(
              frames: [
                ...layer.frames,
                for (final cel in panels.values) cel.frame,
              ],
            );

      var next = _withLayerInserted(
        project,
        cutId: cutId,
        layer: row,
        index: sourceIndex,
      );
      for (final mirror in mirrors) {
        final seat = mirroredSeat(
          project.linkRegistry,
          source: (cutId: cutId, layers: source.layers, index: sourceIndex),
          sibling: (
            cutId: mirror.cutId,
            layers: requireCut(next, mirror.cutId).layers,
          ),
          home: (
            folderId: mirror.folderId,
            rides: mirror.attachedToLayerId,
            side: row.attachedPlacement,
          ),
        );
        next = _withLayerInserted(
          next,
          cutId: mirror.cutId,
          layer: row.copyWith(
            id: mirror.layerId,
            // Anchors point at the SIBLING's rows; `folderId` takes null
            // through its sentinel, so a source outside any folder puts
            // its copies outside too.
            folderId: seat.folderId,
            attachedToLayerId: mirror.attachedToLayerId,
            effects: mirror.effects,
            matte: mirror.matte,
            timeline: panels[mirror.layerId]?.timeline ?? const {},
          ),
          index: seat.index,
        );
      }

      return next.copyWith(
        linkRegistry: next.linkRegistry.copyWith(
          groups: [
            ...next.linkRegistry.groups,
            LayerLinkGroup(
              id: linkGroupId!,
              members: [
                LayerLinkMember(
                  // Each member's OWN track: a link group may span tracks,
                  // and stamping the source's id on all of them would file
                  // the copy under a track it does not live in.
                  trackId: requireCutPosition(next, cutId).trackId,
                  cutId: cutId,
                  layerId: layer.id,
                ),
                for (final mirror in mirrors)
                  LayerLinkMember(
                    trackId: requireCutPosition(next, mirror.cutId).trackId,
                    cutId: mirror.cutId,
                    layerId: mirror.layerId,
                  ),
              ],
            ),
          ],
        ),
      );
    });
  }

  /// The first cel [layer] was born with, under [frameId]: a copy's own,
  /// the ＋ press the source's was — not a second spelling of a drawing,
  /// and no picture of a file.
  ({Frame frame, Map<int, TimelineExposure> timeline, Frame? picturedFrom})
  _firstCelAs(FrameId frameId) {
    final born = layer.frames.single;
    return (
      frame: duplicateFrameContent(frame: born, newFrameId: frameId),
      timeline: {
        for (final MapEntry(:key, :value) in layer.timeline.entries)
          key: remapTimelineExposure(
            exposure: value,
            frameIdMap: {born.id: frameId},
          ),
      },
      picturedFrom: null,
    );
  }

  static Project _withLayerInserted(
    Project project, {
    required CutId cutId,
    required Layer layer,
    required int index,
  }) {
    final next = updateCutAnywhere(project, cutId, (cut) {
      final layers = insertedAt(cut.layers, layer, index);
      return cut.copyWith(layers: layers);
    });
    if (next == null) {
      throw StateError('Cut not found: $cutId');
    }
    return next;
  }

  @override
  void undo() {
    final previousProject = _previousProject;
    if (previousProject == null) {
      throw StateError('Command has not been executed.');
    }

    repository.replaceProject(previousProject);
  }
}
