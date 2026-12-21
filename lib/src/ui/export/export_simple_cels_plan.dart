import '../../models/cut.dart';
import '../../models/cut_warm_extent.dart' show cutAuthoredExtent;
import '../../models/export_cel_naming.dart';
import '../../models/export_spec.dart' show ExportCelKind;
import '../../models/frame.dart';
import '../../models/frame_id.dart';
import '../../models/held_blocks.dart' show FrameSpan;
import '../../models/layer.dart';
import '../../models/project.dart';
import '../../services/cut_frame_composite_plan.dart' show exposedCelIdAt;
import 'export_cel_group_plan.dart'
    show CelDrawn, celGroupCutName, celGroupFileBase, exportCelNamesOf;
import 'export_cels_selection.dart' show exportCelKindOf;
import 'export_plan.dart' show ExportCelFileNamer, ExportFrameTask;

/// One file of the Simple Cels tab (I-220): a drawing of the layer in hand,
/// the frame of its cut that the file is the screen of — where the drawing
/// first shows — and the name it is written under.
class ExportSimpleCel {
  const ExportSimpleCel({
    required this.task,
    required this.drawing,
    required this.fileName,
  });

  /// The frame whose screen the file is.
  final ExportFrameTask task;

  /// The drawing of the layer that shows there.
  final Frame drawing;

  /// Relative to the export directory; may hold `/` subfolders.
  final String fileName;
}

/// The Simple Cels tab's files: each drawing [row] shows within [span], at
/// the first frame of [cut] it shows there, in the order they first show —
/// named as the Cels tab names a cel of that row, by the same calls.
///
/// 🗣️I-220-Q2 (유저 2026-12-12): 「타임라인의 선택 범위」 — and with none,
/// 「컷 전체가 아니라 레이어 전체」: a null [span] reaches as far as anything
/// is drawn in [cut] ([cutAuthoredExtent]), past the cut's end where the
/// layer's drawings go on. The selection is snapped to whole blocks, so a
/// span that starts inside a drawing starts at its head, as the script's.
///
/// A drawing that shows again is the one file, where it first shows (the
/// script's manual: 「같은 이름은 처음 것만」). What the Cels tab writes no
/// file for writes none here either: a drawing with nothing drawn on it
/// ([drawn]), and one with no name that is not the layer's own picture —
/// the in-between mark ([exportCelNamesOf]).
List<ExportSimpleCel> buildExportSimpleCelsPlan({
  required Project project,
  required Cut cut,
  required Layer row,
  required FrameSpan? span,
  required ExportCelNaming naming,
  required String fileExtension,
  required CelDrawn drawn,
}) {
  final namer = ExportCelFileNamer(
    naming: naming,
    fileExtension: fileExtension,
  );
  final nameOf = exportCelNamesOf(row);
  final kind = exportCelKindOf(row, cut.layers) ?? ExportCelKind.cel;
  final cutName = celGroupCutName(project, cut);
  final end = span?.endExclusive ?? cutAuthoredExtent(cut);
  final met = <FrameId>{};
  return [
    for (var frameIndex = span?.start ?? 0; frameIndex < end; frameIndex++)
      if (exposedCelIdAt(cut: cut, layerId: row.id, frameIndex: frameIndex)
          case final id? when met.add(id))
        if (row.frameById(id) case final drawing?
            when drawn(cut, row.id, id))
          if (nameOf(drawing) case final celName?)
            ExportSimpleCel(
              task: ExportFrameTask(cut: cut, frameIndex: frameIndex),
              drawing: drawing,
              fileName: namer.uniqueFileName(
                projectName: project.name,
                cutName: cutName,
                layerName: row.name,
                base: celGroupFileBase(
                  projectName: project.name,
                  cutName: cutName,
                  filed: (
                    kind: kind,
                    label: row.name,
                    correctedBy: row.mark.revise,
                  ),
                  celName: celName,
                  naming: naming,
                  letters: project.labelWords.letters,
                ),
              ),
            ),
  ];
}
