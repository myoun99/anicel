import 'dart:ui' show Rect;

/// A plan of whose canvas all may be seen (`planCompositeTree`'s `shows`):
/// what a test asks of all its chains make, and none of it cut.
const Rect shownEverywhere = Rect.fromLTRB(-65536, -65536, 65536, 65536);
