/// [value] kept at the end of [kept], and [kept] cut to its newest [room]
/// ([cutToTheNewest]).
void keepTheNewest<T>(List<T> kept, T value, int room) {
  kept.add(value);
  cutToTheNewest(kept, room);
}

/// [kept] cut to its newest [room], the oldest let go first — a record of
/// the last few, grown at its end.
///
/// The one place a bounded record is cut (card
/// push-every-hot-path-to-the-gpus-limit, 12-03): twelve records — the
/// debug window's, a text field's steps back, a screen's lays — each cut
/// itself so, a line or two apiece.
void cutToTheNewest<T>(List<T> kept, int room) {
  if (kept.length > room) {
    kept.removeRange(0, kept.length - room);
  }
}
