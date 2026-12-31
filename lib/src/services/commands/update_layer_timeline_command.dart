import '../../core/collection_equality.dart';
import '../../models/cut_id.dart';
import '../../models/direction_spans_normalize.dart';
import '../../models/layer.dart';
import '../../models/layer_link_registry.dart';
import '../../models/project.dart';
import '../../models/row_on_its_bank.dart';
import '../../models/timeline_repeat.dart';
import '../../models/track_transitions.dart';
import '../command.dart';
import '../project_lookup.dart';
import '../project_repository.dart';

/// The timeline/frame-bank edit funnel: swaps a layer's before/after
/// states — and, when the layer is LINKED and the edit changed its FRAME
/// BANK (cel added/removed/renamed), mirrors the bank onto every member
/// in the same command.
///
/// "레인만 각자": timelines are per-use lanes and never mirror; the bank is
/// the shared entity, so members simply ADOPT the
/// edited layer's frames list wholesale (the invariant says the lists
/// were identical before the edit — no delta math needed). Exposures of
/// a member that referenced a now-removed cel are swept: the cel ceased
/// to exist everywhere ("한 실체"). One undo restores every member.
///
/// 🚨ONE STEP MAY WRITE TWO ROWS OF ONE BANK — a block of each carried onto
/// two rows linked with each other, pasted there or made there — and each
/// write was made from its row as it stood before the step. So a write lays
/// its own part on the bank as the writes before it left it
/// ([rowOnItsBank]), whoever makes the step. ↩️The second handed every
/// member the bank as it had been: the cel come to the first row was gone
/// with its picture, and a cel of several layers listed the ones it had had
/// (상담 2027-01-01).
///
/// 🚨A DIRECTION ROW'S BANK SAYS THINGS (F-744). Its drawings are named by
/// what their blocks say ([directionDrawingsNamed]) — the start, the end and
/// the instruction, 🗣️I-72: 「세개 같으면 같은 링크로서」 — and a drawing says
/// one thing wherever it is shown. So for such a row:
/// - the bank the members adopt is the one the write leaves, its drawings
///   named: a block laid in one cut is found by its words in the others;
/// - an edit that [says] something is said on every member's blocks of the
///   drawings it said it on;
/// - any other edit — a paste, a move — carries blocks, not words: a
///   drawing the row or a member already says something on keeps it, or a
///   copy older than the last edit would say the old words again, and one
///   drawing would wear two names in two cuts.
class UpdateLayerTimelineCommand implements Command {
  UpdateLayerTimelineCommand({
    required this.repository,
    required this.before,
    required this.after,
    this.says = false,
  });

  final ProjectRepository repository;
  final Layer before;
  final Layer after;

  /// Whether what the blocks of [after], a direction row, SAY is the edit
  /// (`CutCommandCoordinator.updateDirectionSpans`).
  final bool says;

  _Landing? _landing;

  @override
  String get description => 'Update layer timeline ${after.id}';

  @override
  void execute() {
    final landing = _landing ??= _land();
    repository.replaceLayer(layer: landing.row);
    for (final pair in landing.mirrors) {
      repository.replaceLayer(layer: pair.after);
    }
  }

  @override
  void undo() {
    repository.replaceLayer(layer: _landing?.stood ?? before);
    for (final pair
        in _landing?.mirrors ?? const <({Layer before, Layer after})>[]) {
      repository.replaceLayer(layer: pair.before);
    }
  }

  _Landing _land() {
    final project = repository.requireProject();
    final stood = _asLinkedRowsLeftIt(project);
    if (stood == null) {
      return _landed(project, stood: before, after: after);
    }
    return _landed(
      project,
      stood: stood,
      after: rowOnItsBank(after, before: before, bank: stood.frames),
    );
  }

  /// The row as an earlier write of the step left it, a write of a row
  /// linked with it — null where its cels are the ones [before] was read
  /// with, as every row linked with none holds them.
  Layer? _asLinkedRowsLeftIt(Project project) {
    final cutId = cutIdOfLayer(project, after.id, standing: null);
    if (cutId == null ||
        !project.linkRegistry.isLinked(cutId: cutId, layerId: after.id)) {
      return null;
    }
    final row = requireLayer(project, cutId: cutId, layerId: after.id);
    return listEquals(row.frames, before.frames) ? null : row;
  }

  /// [after] written over the row as it [stood], with what it makes of the
  /// members.
  _Landing _landed(
    Project project, {
    required Layer stood,
    required Layer after,
  }) {
    // Lane-only edits (exposure moves, holds — the overwhelming
    // majority) leave the bank untouched: no mirror, no overhead beyond
    // this list compare.
    final saysThings = after.kind.spansRideBlocks;
    if (!saysThings && listEquals(stood.frames, after.frames)) {
      return (stood: stood, row: after, mirrors: const []);
    }
    final members = _otherMembers(project);
    final row = saysThings
        ? _said(project, after, [
            for (final (:layer, cut: _) in members) layer,
          ])
        : after;
    if (!says && listEquals(stood.frames, row.frames)) {
      return (stood: stood, row: row, mirrors: const []);
    }
    final said = saysThings ? saidByDirectionDrawings(row) : null;
    final bankFrameIds = {for (final frame in row.frames) frame.id};
    final mirrors = <({Layer before, Layer after})>[];
    for (final (layer: memberBefore, :cut) in members) {
      var memberAfter = memberBefore.copyWith(
        // Adopt the canonical bank (order and metadata included).
        frames: row.frames,
        // Sweep exposures of cels that left the bank — their own lanes
        // stay untouched otherwise.
        timeline: {
          for (final entry in memberBefore.timeline.entries)
            if (entry.value.frameId == null ||
                bankFrameIds.contains(entry.value.frameId))
              entry.key: entry.value,
        },
      );
      if (said != null) {
        memberAfter = directionRowSaying(memberAfter, said);
      }
      memberAfter = rederiveRunBehaviors(
        memberAfter,
        drawnFrameCount: cutDrawnFrameCount(project, cut)!,
      );
      if (memberAfter != memberBefore) {
        mirrors.add((before: memberBefore, after: memberAfter));
      }
    }
    return (stood: stood, row: row, mirrors: mirrors);
  }

  /// [after], a direction row, as it lands beside [members], the rows its
  /// drawings are shared with: saying what it was written to, or what its
  /// drawings say already ([says]) — and each drawing named by it.
  Layer _said(
    Project project,
    Layer after,
    List<Layer> members,
  ) => directionDrawingsNamed(
    says
        ? after
        : directionRowSaying(after, {
            for (final member in members) ...saidByDirectionDrawings(member),
            ...saidByDirectionDrawings(before),
          }),
    defById: project.cameraInstructions.defById,
  );

  /// The other rows of [after]'s link group, each with the cut it stands
  /// in — none for a row linked to no other.
  List<({Layer layer, CutId cut})> _otherMembers(Project project) {
    final cutId = cutIdOfLayer(project, after.id, standing: null);
    if (cutId == null) {
      return const []; // Track-owned SE rows are never linked.
    }
    final group = project.linkRegistry.groupOf(
      cutId: cutId,
      layerId: after.id,
    );
    return [
      for (final member in group?.members ?? const <LayerLinkMember>[])
        if (member.cutId != cutId || member.layerId != after.id)
          (
            layer: requireLayer(
              project,
              cutId: member.cutId,
              layerId: member.layerId,
            ),
            cut: member.cutId,
          ),
    ];
  }
}

/// What a write lays: the row as it stood under it and as it leaves it, and
/// so each row linked with it.
typedef _Landing = ({
  Layer stood,
  Layer row,
  List<({Layer before, Layer after})> mirrors,
});
