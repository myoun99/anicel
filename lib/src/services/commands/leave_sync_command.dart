import '../../models/cut_id.dart';
import 'link_registry_snapshot_command.dart';

/// 동기 해제, the sync's half (I-150-Q6, 유저 2026-11-04 「동기 해제 = 독립
/// 컷」): [cutId] leaves its 동기컷 — a sync left with one cut is none. The
/// rows' links are the step's other half (`LinkCommands.unsyncCut`).
///
/// The sheets' handwriting — the conte's blocks, the timesheet's pages, the
/// envelope's boxes — is the sync's ONE paper, and each part goes on with a
/// copy of it (`sheetsHandedOn`), as a duplicated cut's does (유저
/// 2026-09-26, cut-duplicate-sheet-ink-Q1: 「복제는 전부 복사」).
class LeaveSyncCommand extends LinkRegistrySnapshotCommand {
  LeaveSyncCommand({
    required super.repository,
    required this.cutId,
  });

  final CutId cutId;

  @override
  String get description => 'Leave the sync of $cutId';

  @override
  void execute() {
    final project = repository.requireProject();
    final registry = project.linkRegistry;
    final sync = registry.syncOf(cutId);
    if (sync == null) {
      markExecuted();
      return;
    }
    final staying = [
      for (final cut in sync.cuts)
        if (cut != cutId) cut,
    ];
    snapshotRegistry(project);
    repository.updateProject(
      (current) => current.copyWith(
        linkRegistry: current.linkRegistry.copyWith(
          syncs: [
            for (final each in current.linkRegistry.syncs)
              if (each.id != sync.id)
                each
              else if (staying.length >= 2)
                each.copyWith(cuts: staying),
          ],
        ),
      ),
    );

    markExecuted();
  }

  /// Nothing: the table is all it writes.
  @override
  void undoBeforeRegistry() {}
}
