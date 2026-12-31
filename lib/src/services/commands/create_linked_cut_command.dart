import '../../models/cel_pictures.dart';
import '../editing/default_cut_helpers.dart';
import '../editing/default_layer_helpers.dart';
import '../editing/editing_session_state.dart';
import '../../models/brush_frame_key.dart';
import '../../models/cut.dart';
import '../../models/cut_id.dart';
import '../../models/frame.dart';
import '../../models/frame_id.dart';
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../models/layer_link_join.dart';
import '../../models/layer_link_registry.dart';
import '../../models/layer_section_defaults.dart';
import '../brush_frame_store.dart';
import '../command.dart';
import '../project_lookup.dart';
import '../project_tree_editor.dart';
import '../project_repository.dart';
import 'cut_insertion.dart';
import 'link_group_parts.dart' show LinkPartCopies, LinkPartCopy;
import 'linked_cut_field_command.dart' show withLinkedCutFieldsOf;
import 'transitions_ride_the_cuts.dart';

/// 겸용컷 생성 (L2): a NEW cut whose drawing layers are linked copies of
/// the source's — same FrameIds and names (the pictures are one), with
/// **EMPTY timelines**: the bank re-exposes to a new rhythm. "겸용 설정은
/// 그림만 잇는다, 타임라인 불간섭" — full-timing reuse is the plain
/// duplicate → 겸용 변경 composition instead, which a linked paste is
/// (`createLinkedCutAsItStands`, F-555). ↩️A linked paste made THIS cut,
/// put down where the paste landed (I-150), until 유저 2026-11-04 (F-555):
/// 「컷버튼의 겸용컷 작성은 지금처럼 빈 타임라인인채로 … 링크붙여넣기할땐
/// 같은 타임라인인채로」.
///
/// Per the confirmed design:
/// - Every row whose kind links (`LayerKind.linksIntoLinkedCut`) is
///   copied linked: the drawing rows and the FOLDER rows holding them, and
///   — F-84, 유저 2026-09-11 — the conte row and the CAMERA row, which is
///   how the linked cut has a camera at all, and — F-744, 유저 2026-12-22 —
///   the DIRECTION rows: 「글로벌아닌이상 링크되야하고」, all but the track's
///   own. ↩️A direction row was made anew here, 「a per-use fixture」, and
///   linked nowhere. The camera's KEYS do not come along: its timeline
///   starts empty, as every linked row's does — 🗣️유저 2026-10-09
///   (I-73-camera-row-Q6): 「겸용컷이 키를 복사하는게 의도한게아님. 겸용컷은
///   소재는 링크되도 타임라인은 초기화되어야하는건데」. ↩️They arrived
///   copied, and a source longer than a new cut put keys past the new
///   cut's end. A NAMED key still carries a value across once both cuts
///   hold the name — the transform law.
/// - Attach structure and folder membership mirror onto planned ids.
/// - The registry gains one pair per linked row (extending existing
///   groups, so a second 겸용 joins the same bank) — folder rows included,
///   which is what makes a folder's name, blend and static opacity mirror
///   through the ordinary layer path with no folder mirror table. Its eye
///   is each use's own, like every row's since T9 (유저 확정 2026-08-13) —
///   ↩️the blend and the static opacity were too, until 유저 2026-10-04
///   (F-278).
///
/// ↩️F-97 · F-99 (유저 2026-09-12) — the new cut is a NEW CUT first:
/// - It is as long as a new cut, not as its source: 「겸용컷 만든다고 해서
///   현재 컷이랑 컷길이 똑같이 하지않음. 새 컷만드는거랑 똑같은 컷길이로.
///   하드코딩하지말고」.
/// - It takes its room the way every cut landing in front of others does —
///   THE one insertion ([projectWithCutInserted]), made part of this
///   command's own write so the registry lands with the cut it names. It
///   used to push every cut behind it, and then to spell the insertion's
///   arithmetic out a second time here.
/// - A row BORN WITH A FRAME — the conte row — is born covering the cut
///   with a fresh panel, the way a new conte row is: 「콘티레이어
///   생성시 기본적으로 프레임 생성되는데 그 법 그대로 재사용/통일」. The panel
///   joins the shared bank on every member of the row's group.
///
/// ↩️F-98 (유저 2026-09-12) · F-278 (유저 2026-10-04) — the IMAGE row is
/// born the same way. It used to come across showing its source's picture,
/// unnamed: 「이미지 레이어는 이름이 없는 상태인데도 겸용컷이랑 링크되는데,
/// 그게아니라 애니메이션 레이어랑 똑같이 이름이 같아야만 링크되도록. 이름
/// 안정해지면 별개것임」. The source's pictures are still in the bank the two
/// rows share; a frame NAMED like one of them is that picture. A REFERENCE
/// row's copy is born with the picture of the file its source shows
/// (🗣️I-120-Q24, [linkedCopyCoveringCelFor]).
class CreateLinkedCutCommand implements Command {
  CreateLinkedCutCommand({
    required this.repository,
    required this.editingSession,
    required this.sourceCutId,
    required this.newCutId,
    required this.newName,
    required this.layerIdMap,
    required this.newGroupIdBySource,
    required this.coveringFrameIdBySource,
    BrushFrameStore? brushFrameStore,
  }) : _pictures = LinkPartCopies(brushFrameStore);

  final ProjectRepository repository;
  final EditingSessionState editingSession;
  final CutId sourceCutId;
  final CutId newCutId;
  final String newName;

  /// Source row id → linked copy's id (drawing layers AND folder rows).
  final Map<LayerId, LayerId> layerIdMap;

  /// Planned registry group ids for sources not linked yet.
  final Map<LayerId, String> newGroupIdBySource;

  /// The planned fresh panel of each source row whose copy is born covering
  /// the new cut (F-99).
  final Map<LayerId, FrameId> coveringFrameIdBySource;

  /// The pictures the copies' panels are born with (I-120-Q24): each
  /// source cel copied to its copy's panel once the table links the two,
  /// and emptied again by an undo.
  final LinkPartCopies _pictures;

  CutId? _previousActiveCutId;
  LayerLinkRegistry? _registryBefore;

  /// The followers' leading gaps and the members' banks as they were before
  /// this cut took room and added panels — what undo hands back.
  Map<CutId, int> _gapsBefore = const {};
  Map<LayerId, List<Frame>> _banksBefore = const {};
  bool _hasExecuted = false;

  @override
  String get description => 'Create linked cut $newName';

  @override
  void execute() {
    _previousActiveCutId = editingSession.activeCutId;
    final pictured = <LinkPartCopy>[];
    void insert() => repository.updateProject((project) {
      final position = requireCutPosition(project, sourceCutId);
      final track = position.track;
      final source = position.cut;
      // F-97: a new cut's length, read where a new cut reads it.
      final duration = bornLengthIn(project);

      BrushFrameKey keyOf(CutId cutId, LayerId layerId, PictureId pictureId) =>
          BrushFrameKey(
            projectId: project.id,
            trackId: track.id,
            cutId: cutId,
            layerId: layerId,
            pictureId: pictureId,
          );
      pictured.clear();
      final linkedLayers = <Layer>[
        for (final layer in source.layers)
          if (layerIdMap.containsKey(layer.id))
            _linkedCopyOf(
              layer,
              cutDuration: duration,
              pictured: (from, panel) => pictured.addAll([
                for (final picture in picturesOf(from))
                  (
                    from: keyOf(sourceCutId, layer.id, picture),
                    to: keyOf(
                      newCutId,
                      _requireCopyId(layer.id),
                      picture.of(panel),
                    ),
                    canvasSize: source.canvasSize,
                  ),
              ]),
            ),
      ];
      final newCut = withLinkedCutFieldsOf(
        Cut(
          id: newCutId,
          name: newName,
          // The floor every cut stands on, under a source that has lost its
          // own: a cut holds a direction row at the least.
          layers: withEnsuredSectionLayers(newCutId, linkedLayers),
          duration: duration,
          canvasSize: source.canvasSize,
          // The camera row came across linked; its keys stay behind — a new
          // cut's camera, empty, as a new cut's length is a new cut's.
        ),
        source,
      );

      _registryBefore = project.linkRegistry;
      var groups = [...project.linkRegistry.groups];
      for (final layer in source.layers) {
        if (!layerIdMap.containsKey(layer.id)) {
          continue;
        }
        groups = linkGroupsJoined(
          groups,
          origin: LayerLinkMember(
            trackId: track.id,
            cutId: sourceCutId,
            layerId: layer.id,
          ),
          joiner: LayerLinkMember(
            trackId: track.id,
            cutId: newCutId,
            layerId: _requireCopyId(layer.id),
          ),
          plannedGroupId: newGroupIdBySource[layer.id],
        );
      }
      final registry = project.linkRegistry.copyWith(groups: groups);

      final inserted = projectWithCutInserted(
        project,
        slot: (
          trackId: track.id,
          // Directly behind its source.
          index: track.cuts.indexWhere((cut) => cut.id == sourceCutId) + 1,
        ),
        cut: newCut,
      );
      _gapsBefore = inserted.gapsBefore;
      var next = inserted.project.copyWith(linkRegistry: registry);

      // F-99: a fresh panel joins the SHARED bank — every member of a linked
      // row holds it, beside the cels the member held already. ↩️Each was
      // handed the source's list for its own, and let go of a cel it alone
      // showed (01-01, `UpdateLayerTimelineCommand`'s way since the same day).
      final banksBefore = <LayerId, List<Frame>>{};
      for (final row in source.layers) {
        if (!coveringFrameIdBySource.containsKey(row.id)) {
          continue;
        }
        final copyId = _requireCopyId(row.id);
        final panel = linkedLayers.byId(copyId)!.frames.last;
        final members =
            registry.groupOf(cutId: newCutId, layerId: copyId)?.members ??
            const <LayerLinkMember>[];
        for (final member in members) {
          if (member.layerId == copyId) {
            continue;
          }
          next =
              updateLayerAnywhere(next, member.layerId, (layer) {
                // Of two rows linked beside each other, the first's panel is
                // in the bank as the second's joins it.
                banksBefore.putIfAbsent(layer.id, () => layer.frames);
                return layer.copyWith(frames: [...layer.frames, panel]);
              }) ??
              next;
        }
      }
      _banksBefore = banksBefore;
      return next;
    });
    _ride.carry(insert);
    _pictures.keep(pictured);
    editingSession.setActiveCutId(newCutId);
    _hasExecuted = true;
  }

  late final TransitionsRideTheCuts _ride = TransitionsRideTheCuts(repository);

  @override
  void undo() {
    final registryBefore = _registryBefore;
    if (!_hasExecuted || registryBefore == null) {
      throw StateError('Command has not been executed.');
    }
    // While the table still links the copies to the cels they were laid in.
    _pictures.takeBack();
    void remove() => repository.updateProject((project) {
      var next = projectWithCutTakenOut(
        project,
        cutId: newCutId,
        gaps: _gapsBefore,
      ).copyWith(linkRegistry: registryBefore);
      for (final MapEntry(key: layerId, value: frames)
          in _banksBefore.entries) {
        next =
            updateLayerAnywhere(
              next,
              layerId,
              (layer) => layer.copyWith(frames: frames),
            ) ??
            next;
      }
      return next;
    });
    _ride.carryBack(remove);
    editingSession.setActiveCutId(_previousActiveCutId);
  }

  /// [layer]'s linked copy in the new cut: the same bank and an EMPTY
  /// timeline the 겸용 cut exposes anew — or, for a row born with a frame,
  /// its fresh panel over the whole cut (F-99), [pictured] told the cel of
  /// [layer] whose picture the panel is born with
  /// ([linkedCopyCoveringCelFor]).
  Layer _linkedCopyOf(
    Layer layer, {
    required int cutDuration,
    required void Function(Frame from, FrameId panel) pictured,
  }) {
    // A row it names that does not come along, it names no more.
    final copy = layer.namingRows((row) => layerIdMap[row]).copyWith(
      id: _requireCopyId(layer.id),
      // EMPTY timeline: the 겸용 re-exposes the shared bank.
      timeline: const {},
      attachedToLayerId: layer.attachedToLayerId == null
          ? null
          : _requireCopyId(layer.attachedToLayerId!),
      folderId: layer.folderId == null ? null : layerIdMap[layer.folderId!],
      // Sounds are per-use; drawing layers should carry none,
      // but strip defensively.
      audioClips: const [],
    );
    final panel = coveringFrameIdBySource[layer.id];
    if (panel == null) {
      return copy;
    }
    final cel = linkedCopyCoveringCelFor(
      layer,
      frameId: panel,
      cutDuration: cutDuration,
    );
    if (cel.picturedFrom case final from?) {
      pictured(from, panel);
    }
    return copy.copyWith(
      frames: [...layer.frames, cel.frame],
      timeline: cel.timeline,
    );
  }

  LayerId _requireCopyId(LayerId sourceId) {
    final copyId = layerIdMap[sourceId];
    if (copyId == null) {
      throw StateError('No planned copy id for $sourceId');
    }
    return copyId;
  }
}
