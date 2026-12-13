import '../command.dart';
import '../project_repository.dart';

/// Whether the project's SE blocks show their lines in kana
/// ([Project.seLinesRead], I-223-Q3) as one undo step.
class UpdateProjectSeLinesReadCommand implements Command {
  UpdateProjectSeLinesReadCommand({
    required this.repository,
    required this.read,
  });

  final ProjectRepository repository;
  final bool read;

  bool? _before;

  @override
  String get description => 'Show SE lines in kana';

  @override
  void execute() {
    _before ??= repository.requireProject().seLinesRead;
    _write(read);
  }

  @override
  void undo() {
    final before = _before;
    if (before == null) {
      throw StateError('Command has not been executed.');
    }
    _write(before);
  }

  void _write(bool value) => repository.updateProject(
    (project) => project.copyWith(seLinesRead: value),
  );
}
