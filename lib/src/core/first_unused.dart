/// THE FIRST INDEX NOTHING HOLDS YET: counting up from [firstIndex], the
/// first one [taken] says no to — how a new thing is named, or numbered,
/// past what is already there.
///
/// ⛔ONE COUNT (card near-miss-copies-with-no-single-owner, 2026-12-04).
/// [firstUnusedName] counted this way for the names rows wear, and nine
/// more places counted it again by hand: what they hold is not a set of
/// names — ids (`custom-N`, `user-N`, `layer-N`, `import-cut-N`, a span
/// cel's step, a direction row's `-N`), a minter's counter that goes on
/// from where it stopped — or they were written beside the law without
/// reaching for it (「Folder N」, a new brush preset's name). Same
/// algorithm, so copies by connascence (CLAUDE.md absolute command 1),
/// whatever each one counted.
int firstUnusedIndex(bool Function(int index) taken, {int firstIndex = 1}) {
  var index = firstIndex;
  while (taken(index)) {
    index += 1;
  }
  return index;
}

/// The first name [nameForIndex] makes that [used] does not hold, counting
/// up from [firstIndex] ([firstUnusedIndex]).
String firstUnusedName(
  Set<String> used,
  String Function(int index) nameForIndex, {
  int firstIndex = 1,
}) => nameForIndex(
  firstUnusedIndex(
    (index) => used.contains(nameForIndex(index)),
    firstIndex: firstIndex,
  ),
);

/// The name a new folder is born with: 「Folder N」, the first N no folder
/// among [names] wears — a layer folder's (`nextFolderName`) and a folder
/// of the media pool's (I-221) alike.
String firstFreeFolderName(Iterable<String> names) =>
    firstUnusedName({...names}, (index) => 'Folder $index');
