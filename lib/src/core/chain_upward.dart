/// THE CHAIN OF FOLDERS ABOVE [first], NEAREST FIRST: [first], then what
/// [above] says holds it, and so on up — for whatever nests by a pointer to
/// what holds it (a layer folder, a folder of the media pool).
///
/// ⛔ONE WALK (CLAUDE.md absolute command 1): the layer folders walked it
/// and the media pool's folders (I-221) walk the same; the third folder law
/// of the app (the brush groups) is flat and walks nothing.
///
/// ⛔THE `seen` SET IS NOT DEFENSIVE PROGRAMMING. A folder chain that
/// loops back on itself — a bad file, a half-applied move — would spin
/// here forever, and the layers' walk runs inside the composite plan's
/// per-layer resolve. The plain queries and the cached index both walked
/// it; a copy that lost the set is a HANG, not a wrong answer. Each step is
/// told apart by [keyOf], so the set holds ids rather than whole entries.
List<T> chainUpward<T extends Object, K>(
  T? first, {
  required K Function(T link) keyOf,
  required T? Function(T link) above,
}) {
  final chain = <T>[];
  final seen = <K>{};
  var current = first;
  while (current != null && seen.add(keyOf(current))) {
    chain.add(current);
    current = above(current);
  }
  return chain;
}
