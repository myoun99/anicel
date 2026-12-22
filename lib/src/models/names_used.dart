import 'project.dart';
import 'timeline_coverage.dart';

// The names a project has written of one kind, for a field one is written in
// again — read off the project as its window opens: no list of them is kept.
//
// 🗣️I-236 (유저 2026-12-22): 「se편집창등 이름 적는곳, 옆에 … 버튼 만들어서
// 프로젝트에 썼던 이름들 눌러서 간편하게 쓸수있도록」.

/// Who speaks: the names on the blocks of the SE rows, and on the pool's
/// sounds — the tag a block placed from one is born with.
List<String> speakersUsedIn(Project project) => _byUse([
  for (final track in project.tracks)
    for (final row in track.seLayers)
      for (final block in drawingBlocks(row.timeline))
        if (!block.entry.ghost) row.frameById(block.entry.frameId!)?.seName,
  for (final asset in project.mediaAssets) asset.preset.seName,
]);

/// Who works on it: the work's staff and every cut's, whichever stage each is
/// written for — one hand does several.
List<String> staffUsedIn(Project project) => _byUse([
  ...project.timesheetInfo.staff.values,
  for (final track in project.tracks)
    for (final cut in track.cuts) ...cut.metadata.staff.values,
]);

/// The names among [written], each once: the one written most first, and of
/// two written as often the one met first.
List<String> _byUse(Iterable<String?> written) {
  final uses = <String, int>{};
  for (final name in written) {
    if (name?.trim() case final said? when said.isNotEmpty) {
      uses[said] = (uses[said] ?? 0) + 1;
    }
  }
  return [
    for (final often
        in uses.values.toSet().toList()..sort((a, b) => b.compareTo(a)))
      for (final MapEntry(key: name, value: count) in uses.entries)
        if (count == often) name,
  ];
}
