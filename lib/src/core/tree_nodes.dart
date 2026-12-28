/// A node that knows what it contains — the only thing a walk over a tree
/// needs, and the only thing every composite hierarchy in this app agrees
/// on.
///
/// ⛔`children` is ABSTRACT on purpose: a new node kind cannot compile
/// until it says what it holds, which is the same protection the sealed
/// switches give and the reason the recursion can be shared without
/// weakening them. What a leaf MEANS stays a switch at each reader.
abstract interface class TreeNode<N extends TreeNode<N>> {
  List<N> get children;
}

/// Every node under [roots], depth-first, parent before its children —
/// bottom → top for the composite trees, whose lists paint in order.
///
/// The RECURSION is what was written out three times (twice for the
/// signature and stack `layers`, once for the active-node lookup); the
/// exhaustive leaf dispatch stays at each call site, where it belongs.
///
/// 🚨MET AND WRITTEN DOWN, NOT HANDED OUT ONE BY ONE: a step of a stroke
/// walks its cut's rows, on the thread that draws the line. ↩️It was a
/// `sync*`, a generator within a generator at each node (till 2026-12-29).
/// 🔬Compiled, main PC, 63 rows: 12 us lying flat and 17 in folders of
/// folders, where a plain walk is 2 and 4.
List<N> preorderNodes<N extends TreeNode<N>>(Iterable<N> roots) {
  final met = <N>[];
  _meet(roots, met);
  return met;
}

void _meet<N extends TreeNode<N>>(Iterable<N> nodes, List<N> met) {
  for (final node in nodes) {
    met.add(node);
    _meet(node.children, met);
  }
}
