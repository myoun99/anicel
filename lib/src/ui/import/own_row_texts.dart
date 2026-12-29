import '../../core/on_a_worker.dart';
import '../../native/app_file.dart';
import '../../services/persistence/file_type_groups.dart';

/// What files that come into the import window as rows of their own — a
/// settings file, a digital timesheet — hold as text, each by its path:
/// empty where it did not read, or had nothing in it.
typedef OwnRowTexts = Map<String, String>;

/// The texts of those of [paths] that come in as rows of their own, read on
/// a worker.
///
/// ↩️The window read each as it listed it, on the thread the app is drawn
/// on: one a cloud drive had yet to bring down stood the app still till it
/// was here (card sound-export-trim-and-sheets-use-the-disk-on-the-screens-
/// thread, 2026-12-27).
Future<OwnRowTexts> ownRowTextsOf(Iterable<String> paths) async {
  final own = [
    for (final path in paths)
      if (openedAs(path) case OpenedAs.settings || OpenedAs.timesheet) path,
  ];
  return own.isEmpty ? const {} : await onAWorker(_reading(own));
}

/// A function of its own, so the closure that crosses carries [paths] alone.
OwnRowTexts Function() _reading(List<String> paths) =>
    () => {for (final path in paths) path: _textOf(path)};

/// What the file at [path] holds as text — none where it does not read.
String _textOf(String path) {
  try {
    return AppFile.readAsStringSync(path);
  } on Object {
    return '';
  }
}
