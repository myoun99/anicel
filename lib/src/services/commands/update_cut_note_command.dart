import '../../models/cut_id.dart';
import '../../models/cut_metadata.dart';
import '../../models/sheet_memo_side.dart';
import '../command.dart';
import '../project_lookup.dart';
import '../project_repository.dart';

/// Writes the memo on one side of a cut's timesheet ([CutMetadata.memo] ·
/// [CutMetadata.rightMemo]).
class UpdateCutNoteCommand implements Command {
  UpdateCutNoteCommand({
    required this.repository,
    required this.cutId,
    required this.note,
    this.side = SheetMemoSide.left,
  });

  final ProjectRepository repository;
  final CutId cutId;
  final String note;
  final SheetMemoSide side;

  CutMetadata? _previousMetadata;
  bool _hasExecuted = false;

  @override
  String get description => 'Update cut note $cutId';

  @override
  void execute() {
    _previousMetadata ??= requireCut(
      repository.requireProject(),
      cutId,
    ).metadata;
    repository.updateCutMetadata(
      cutId: cutId,
      metadata: _previousMetadata!.withMemo(note, side: side),
    );
    _hasExecuted = true;
  }

  @override
  void undo() {
    final previousMetadata = _previousMetadata;
    if (!_hasExecuted || previousMetadata == null) {
      throw StateError('Command has not been executed.');
    }

    repository.updateCutMetadata(cutId: cutId, metadata: previousMetadata);
  }
}
