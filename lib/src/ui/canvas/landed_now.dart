/// What landing the work in the hand did (`StrokeLander`): whether anything
/// [landed] as it was asked, and the rest [coming] — let go of by the hand
/// and still being worked out by the engine, a fill's range or a text's last
/// letters: done once that has landed too, null where nothing is owed.
typedef LandedNow = ({bool landed, Future<void>? coming});
