import '../../models/label_words.dart';
import '../command.dart';
import '../project_repository.dart';

/// The work's own words for its colour labels ([Project.labelWords]) as one
/// undo step — a save of their settings window, or a file of them brought
/// in.
class UpdateProjectLabelWordsCommand implements Command {
  UpdateProjectLabelWordsCommand({
    required this.repository,
    required this.words,
  });

  final ProjectRepository repository;
  final LabelWords words;

  LabelWords? _before;

  @override
  String get description => 'Edit colour label words';

  @override
  void execute() {
    _before ??= repository.requireProject().labelWords;
    _write(words);
  }

  @override
  void undo() {
    final before = _before;
    if (before == null) {
      throw StateError('Command has not been executed.');
    }
    _write(before);
  }

  void _write(LabelWords value) => repository.updateProject(
    (project) => project.copyWith(labelWords: value),
  );
}
