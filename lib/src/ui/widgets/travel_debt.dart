/// Travel a drag could not use, in pointer pixels, signed — one axis of it.
///
/// It is the distance the hand has run past the edge — so it is also
/// exactly the distance the hand must come back before the edge is
/// entitled to move, which is what makes the return trip line up
/// (`DockEdgeSplitter`'s law). What moves both ways keeps one per axis: a
/// panel's corner, a floating window.
class TravelDebt {
  double _owed = 0;

  /// Hands [use] this frame's [delta] with the debt folded in, and keeps
  /// what it did not use.
  void apply(double delta, double Function(double delta) use) {
    final wanted = _owed + delta;
    // A debt of the SAME sign as the new travel is the hand going further
    // out; it is not repaid by going further out.
    final used = use(wanted);
    _owed = wanted - used;
  }

  /// A new drag owes nothing.
  void clear() => _owed = 0;
}
