import '../../core/collection_equality.dart';
import '../../models/attached_layer_resolve.dart' show withoutMirrorsGiven;
import '../../models/cut_id.dart';
import '../../models/direction_spans_normalize.dart';
import '../../models/frame_id.dart';
import '../../models/layer.dart';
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
/// the shared entity, so members ADOPT the edited layer's frames list —
/// each keeping, after it, the cels it names and the edited layer did not.
/// A cel a member still shows stays in the bank ([rowOnItsBank]), so no
/// write takes a block out of another's lane. One undo restores every
/// member.
///
/// ↩️Adopted WHOLESALE, on the word that the lists were identical before
/// the edit. They are not on a row riding a base, which names the mirrors
/// of the cels its own cut has shown: an inner layer put on one took from
/// the rows of every linked cut the cels theirs had drawn on, and what was
/// drawn with them (12-31).
///
/// ↩️A member's blocks of a cel the edit left out were swept, as of one that
/// ceased to exist everywhere ("한 실체"): a cel is where it is shown, and
/// the edit had asked its own row alone (01-01).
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
    final stays = _leaves ? _shownBeside(project) : const <FrameId>{};
    if (stood == null && stays.isEmpty) {
      return _landed(project, stood: before, after: after);
    }
    return _landed(
      project,
      stood: stood ?? before,
      after: rowOnItsBank(
        after,
        before: before,
        bank: (stood ?? before).frames,
        shownBeside: stays,
      ),
    );
  }

  /// The cels another row of the bank shows.
  Set<FrameId> _shownBeside(Project project) => {
    for (final lane in celBankLanesOfRow(
      project,
      after.id,
      standing: null,
    ).others)
      for (final block in lane.values) ?block.frameId,
  };

  /// Whether the edit leaves a cel out of the bank.
  bool get _leaves {
    final held = {for (final cel in after.frames) cel.id};
    return before.frames.any((cel) => !held.contains(cel.id));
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
    final row = withoutMirrorsGiven(
      requireLayer(project, cutId: cutId, layerId: after.id),
      since: before,
      cutId: cutId,
    );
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
            for (final (cutId: _, :layer) in members) layer,
          ])
        : after;
    if (!says && listEquals(stood.frames, row.frames)) {
      return (stood: stood, row: row, mirrors: const []);
    }
    final said = saysThings ? saidByDirectionDrawings(row) : null;
    final asked = {
      for (final frame in [...before.frames, ...row.frames]) frame.id,
    };
    final mirrors = <({Layer before, Layer after})>[];
    for (final (:cutId, layer: memberBefore) in members) {
      var memberAfter = memberBefore.copyWith(
        frames: [
          // Adopt the canonical bank (order and metadata included).
          ...row.frames,
          for (final frame in memberBefore.frames)
            if (!asked.contains(frame.id)) frame,
        ],
      );
      if (said != null) {
        memberAfter = rederiveRunBehaviors(
          directionRowSaying(memberAfter, said),
          drawnFrameCount: cutDrawnFrameCount(project, cutId)!,
        );
      }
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

  /// The other rows that hold [after]'s bank ([rowsOfItsBankBeside]) — none
  /// for a track's own row, which is never linked.
  List<({CutId cutId, Layer layer})> _otherMembers(Project project) =>
      switch (cutIdOfLayer(project, after.id, standing: null)) {
        final cutId? => rowsOfItsBankBeside(
          project,
          cutId: cutId,
          layerId: after.id,
        ),
        null => const [],
      };
}

/// What a write lays: the row as it stood under it and as it leaves it, and
/// so each row linked with it.
typedef _Landing = ({
  Layer stood,
  Layer row,
  List<({Layer before, Layer after})> mirrors,
});
