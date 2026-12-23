import '../core/mapped_or_same.dart';
import 'camera_instruction.dart';
import 'cut.dart';
import 'exposure_instruction.dart';
import 'frame.dart' show isWrittenDrawingName;
import 'frame_id.dart';
import 'layer.dart';
import 'layer_kind.dart';
import 'layer_rewritten.dart';
import 'timeline_exposure.dart';

/// [cut] with no block carrying an instruction where its row's spans do not
/// ride its blocks ([LayerKind.spansRideBlocks], R27) — a direction block
/// pasted onto a drawing row brings its picture, not its span — and every
/// drawing named by what its block says where they do: a direction row's
/// drawings link by it ([linkNameOfWriting], read against [defById], the
/// project's vocabulary), and a name written so means nothing anywhere
/// else.
///
/// ↩️A DIRECTION row's bare block was given the vocabulary's first entry here
/// too, because a block there IS a span (유저 2026-09-12: 「블록 = 스팬」). A
/// block says nothing now until it is told something (I-72-block-without-
/// instruction, 유저 2026-10-08: 「생성시 기본값 없음」), and a bare block is
/// that span — so the verbs that know nothing of instructions (the first
/// stroke on an empty cell, a one-cell copy pasted, a division) leave it so.
///
/// ★THE NAME IS WHAT THE BLOCK SAYS, by construction (I-72-direction-link):
/// written here, it cannot drift from the writing whichever verb moved,
/// copied or undid it. ⛔The JOIN is not here: blocks coming to say the same
/// show one drawing only when the user takes the link the edit offers —
/// a join throws a picture away.
///
/// Runs as a repository-write normalization, beside the covering rows and
/// the attach mirrors, so it covers every verb at once — undo/redo replay
/// and file load included. Identity-preserving on no-ops.
Cut cutWithSpansOnTheirBlocks(
  Cut cut, {
  required CameraInstructionDef? Function(String instructionId) defById,
}) {
  final layers = mappedOrSame(
    cut.layers,
    (layer) => layer.kind.spansRideBlocks
        ? directionDrawingsNamed(layer, defById: defById)
        : _spansOnTheirBlocks(layer),
  );
  return identical(layers, cut.layers) ? cut : cut.copyWith(layers: layers);
}

Layer _spansOnTheirBlocks(Layer layer) => layerRewritten(
  layer,
  block: (entry) => entry.ghost || entry.instruction == null
      ? entry
      : entry.copyWith(instruction: () => null),
  drawing: (frame) =>
      isWrittenDrawingName(frame.name) ? frame.copyWith(name: null) : frame,
);

/// What each drawing of [row], a direction row, SAYS: the writing on the
/// first block a person laid that shows it — null for one whose blocks say
/// nothing. A drawing no block of the row shows is not in the answer: the
/// row does not know.
Map<FrameId, ExposureInstruction?> saidByDirectionDrawings(Layer row) {
  final said = <FrameId, ExposureInstruction?>{};
  for (final entry in row.timeline.values) {
    if (entry case TimelineExposure(ghost: false, :final frameId?)) {
      said.putIfAbsent(frameId, () => entry.instruction);
    }
  }
  return said;
}

/// [row], a direction row, with each drawing [said] names saying what it
/// says there, on every block that shows it.
///
/// ★WHAT A DRAWING'S BLOCKS SAY IS ONE THING, as the drawing is
/// (I-72-direction-link) — on the row it is written on, and on every row
/// the drawing is shared with: a 겸용's direction row holds the same
/// drawings (F-744), so what one cut writes the others say
/// (`UpdateLayerTimelineCommand`'s mirror).
Layer directionRowSaying(
  Layer row,
  Map<FrameId, ExposureInstruction?> said,
) => layerRewritten(
  row,
  block: (entry) {
    final drawing = entry.frameId;
    if (entry.ghost ||
        !said.containsKey(drawing) ||
        entry.instruction == said[drawing]) {
      return entry;
    }
    return entry.copyWith(instruction: () => said[drawing]);
  },
);

/// [layer], a direction row, with each drawing its blocks show named by
/// what they say ([saidByDirectionDrawings]).
Layer directionDrawingsNamed(
  Layer layer, {
  required CameraInstructionDef? Function(String instructionId) defById,
}) {
  final names = {
    for (final MapEntry(key: drawing, value: writing)
        in saidByDirectionDrawings(layer).entries)
      drawing: linkNameOfWriting(
        writing,
        switch (writing?.instructionId) {
          final id? => defById(id),
          null => null,
        },
      ),
  };
  return layerRewritten(
    layer,
    drawing: (frame) => switch (names[frame.id]) {
      final name when names.containsKey(frame.id) && name != frame.name =>
        frame.copyWith(name: name),
      _ => frame,
    },
  );
}
