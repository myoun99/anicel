import '../../models/attached_layer_resolve.dart' show isSyncedAttachedLayer;
import '../../models/covering_storyboard_normalize.dart'
    show timelineMadeAConte;
import '../../models/cut_id.dart';
import '../../models/frame.dart';
import '../../models/frame_id.dart';
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../models/layer_kind.dart';
import '../../models/layer_kind_choices.dart'
    show canTurnInto, ridersTurningWith;
import '../../models/project.dart';
import '../../models/storyboard_coverage.dart'
    show panelsFromTheConteStart, storyboardDivisionKeys;
import '../../models/timeline_exposure.dart';
import '../../models/track_transitions.dart' show cutTransitionHandlesIn;
import '../editing/default_layer_helpers.dart' show coveringCelFor;
import '../project_lookup.dart' show requireCut, requireLayerAnywhere;
import 'link_mirror.dart' show linkMirrorTargets;
import 'mirrored_field_command.dart';

/// Whether the row ([cutId], [layerId]) can turn into [kind]: it turns in
/// every cut linked with its own ([UpdateLayerKindCommand]), so in each it
/// has to be one that can ([canTurnInto]) — and a cut holding two of the
/// linked rows would hold two contes.
///
/// ↩️The row pressed was asked alone: empty in its cut it was offered the
/// image, and the cels the others show became one block; the conte was
/// offered where another had one, and the press threw (상담 2027-01-01).
bool rowCanTurnInto(
  Project project, {
  required CutId cutId,
  required LayerId layerId,
  required LayerKind kind,
}) {
  final members = linkMirrorTargets(project, cutId: cutId, layerId: layerId);
  final cuts = {for (final member in members) member.cutId};
  if (kind == LayerKind.storyboard && cuts.length < members.length) {
    return false;
  }
  return members.every(
        (member) => canTurnInto(
          requireLayerAnywhere(project, member.layerId),
          kind,
          cut: requireCut(project, member.cutId),
        ),
      ) &&
      (kind != LayerKind.storyboard ||
          rowsTurningTogether(
            project,
            cutId: cutId,
            layerId: layerId,
            kind: kind,
          ).every((row) => _hasAFrameForEach(project, row)));
}

/// Whether the conte of [row]'s cut has a frame for each block [row] would
/// make a panel of — those in the のりしろ before it too
/// ([panelsFromTheConteStart]).
bool _hasAFrameForEach(
  Project project,
  ({CutId cutId, LayerId layerId}) row,
) {
  final duration = requireCut(project, row.cutId).duration;
  return storyboardDivisionKeys(
        timeline: requireLayerAnywhere(project, row.layerId).timeline,
        cutDuration: duration,
        conteStart: cutTransitionHandlesIn(project, row.cutId).head,
      ).length <=
      duration;
}

/// The rows that turn into [kind] with the row ([cutId], [layerId]), itself
/// first: those of its link group, each with the rows riding it that wear
/// its kind ([ridersTurningWith], F-708).
List<({CutId cutId, LayerId layerId})> rowsTurningTogether(
  Project project, {
  required CutId cutId,
  required LayerId layerId,
  required LayerKind kind,
}) => [
  for (final member in linkMirrorTargets(
    project,
    cutId: cutId,
    layerId: layerId,
  )) ...[
    member,
    for (final rider in ridersTurningWith(
      requireLayerAnywhere(project, member.layerId),
      kind,
      requireCut(project, member.cutId),
    ))
      (cutId: member.cutId, layerId: rider.id),
  ],
];

/// The row [row] laid over the whole of its cut, as one that turns into the
/// conte is.
///
/// A storyboard row TILES its cut, so a row that becomes one is filled
/// to cover before it changes kind ([timelineMadeAConte]) — otherwise its
/// holes would show as "X" cells in the timeline while the strip, which
/// reads the coverage rule, showed none. An empty row takes a fresh blank
/// panel, [mintCel] its cel's id, which is what a new storyboard row is born
/// with — one riding another is a conte's row with nothing on it, and stays
/// that.
///
/// ↩️It took a whole new storyboard row's place (#752), the row's name
/// carried over and nothing else — what the row wears went, its label
/// first (F-424). The panel is the birth's; the row stays the row.
/// ↩️The panel stood alone in its bank: a cut linked with this one lost
/// every cel it showed there (상담 2027-01-01).
Layer rowCoveringItsCut(
  Project project,
  ({CutId cutId, LayerId layerId}) row, {
  required FrameId Function() mintCel,
}) {
  final layer = requireLayerAnywhere(project, row.layerId);
  // A synced row's timing is its base's.
  if (isSyncedAttachedLayer(layer) ||
      (isAttachedLayer(layer) && layer.timeline.isEmpty)) {
    return layer;
  }
  final cutDuration = requireCut(project, row.cutId).duration;
  Frame? made;
  final timeline = timelineMadeAConte(
    layer.timeline,
    cutDuration: cutDuration,
    // The row's drawings stay where they are in the cut's frames; its
    // panels take the conte's timing from where the conte starts in them —
    // after the のりしろ an arriving O.L asks for (F-227).
    handles: cutTransitionHandlesIn(project, row.cutId),
    blank: () {
      final cel = coveringCelFor(frameId: mintCel(), cutDuration: cutDuration);
      made = cel.frame;
      return cel.timeline.values.single;
    },
  );
  return layer.copyWith(
    frames: [...layer.frames, ?made],
    timeline: timeline,
  );
}

/// Changes a layer's kind — and, when it is LINKED, every member of its
/// group in the same command (kind is a shared property like name/mark:
/// linked members are "the same layer" seen from different cuts), and the
/// attach rows riding each, which wear its kind. One undo step restores
/// every member's previous kind.
///
/// One member at a time ([MirroredOneByOne]): each cut refuses a second
/// storyboard row of its own ([ProjectRepository.updateLayerKind]). ↩️It was
/// a [LinkMirroredLayerFieldCommand] until those wrote every member in one
/// walk (a-shift-click-over-cuts-hangs-the-app-at-1500-cuts, 2026-11-30) —
/// a walk that asks no cut.
class UpdateLayerKindCommand
    extends
        MirroredFieldCommand<({CutId cutId, LayerId layerId}), LayerKind>
    with
        MirroredOneByOne<({CutId cutId, LayerId layerId}), LayerKind> {
  UpdateLayerKindCommand({
    required super.repository,
    required this.cutId,
    required this.layerId,
    required LayerKind kind,
  }) : super(value: kind);

  final CutId cutId;
  final LayerId layerId;

  @override
  String get description => 'Update layer kind $layerId';

  // The kind is what seats a row in a conte group — not something the
  // group's rows share ([LinkMirroredLayerFieldCommand.ofTheHead]): the
  // link group alone, each member with the rows riding it.
  @override
  List<({CutId cutId, LayerId layerId})> membersOf(Project project) =>
      rowsTurningTogether(
        project,
        cutId: cutId,
        layerId: layerId,
        kind: value,
      );

  @override
  LayerKind valueOf(
    Project project,
    ({CutId cutId, LayerId layerId}) member,
  ) => requireLayerAnywhere(project, member.layerId).kind;

  @override
  void writeTo(({CutId cutId, LayerId layerId}) member, LayerKind value) =>
      repository.updateLayerKind(
        cutId: member.cutId,
        layerId: member.layerId,
        kind: value,
      );

  /// Each member's lane and drawings as they stood before the first
  /// execute. The write a kind lands in reshapes the lane of a covering
  /// kind — an image's row is one cell held over its cut
  /// (`covering_image_normalize.dart`) — and the kind put back alone would
  /// leave the lane that shape: an animation's row of twelve frames came
  /// back from an image as one held over the whole cut (card 「파일마다 배치
  /// 기본값」-Q8, the sync's kind). The same write puts down the marks the
  /// kind takes none of — the dots on the lane, the heads' on the drawings
  /// (`inbetween_marks_normalize.dart`, F-662) — so the drawings are kept
  /// too, or an undo gave the dots back and not the heads.
  Map<LayerId, _RowBefore>? _rows;

  @override
  void execute() {
    final project = repository.requireProject();
    _rows ??= {
      for (final member in membersOf(project))
        member.layerId: _rowBefore(
          requireLayerAnywhere(project, member.layerId),
        ),
    };
    try {
      super.execute();
    } on Object {
      // A cut refuses its own ([ProjectRepository.updateLayerKind]), and the
      // rows written before it asked would stay turned, in no step an undo
      // takes back.
      undo();
      rethrow;
    }
  }

  @override
  void undo() {
    super.undo();
    for (final MapEntry(key: layerId, value: row) in _rows!.entries) {
      repository.updateLayer(
        layerId: layerId,
        update: (layer) =>
            layer.copyWith(timeline: row.lane, frames: row.drawings),
      );
    }
  }
}

/// What [UpdateLayerKindCommand] puts back of a row besides its kind.
typedef _RowBefore = ({Map<int, TimelineExposure> lane, List<Frame> drawings});

_RowBefore _rowBefore(Layer row) => (lane: row.timeline, drawings: row.frames);
