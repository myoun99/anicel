/// Where a net of sixteen — four across by four down, a row after another —
/// draws the place [u] across and [v] down, how it goes from there by the
/// whole of either, and what of the paper's face it shows there: less than
/// none where the patch is turned over.
///
/// By Bernstein's sums, apart from how the app and the engine have them.
({
  (double, double) drawn,
  (double, double) across,
  (double, double) down,
  double face,
})
patchAt(List<(double, double)> net, double u, double v) {
  List<double> own(double t) => [
    (1 - t) * (1 - t) * (1 - t),
    3 * t * (1 - t) * (1 - t),
    3 * t * t * (1 - t),
    t * t * t,
  ];
  List<double> goes(double t) => [
    -3 * (1 - t) * (1 - t),
    3 * (1 - t) * (1 - 3 * t),
    3 * t * (2 - 3 * t),
    3 * t * t,
  ];
  (double, double) sum(List<double> across, List<double> down) {
    var (x, y) = (0.0, 0.0);
    for (final (at, place) in net.indexed) {
      final share = across[at % 4] * down[at ~/ 4];
      x += place.$1 * share;
      y += place.$2 * share;
    }
    return (x, y);
  }

  final (across, down) = (sum(goes(u), own(v)), sum(own(u), goes(v)));
  return (
    drawn: sum(own(u), own(v)),
    across: across,
    down: down,
    face: across.$1 * down.$2 - across.$2 * down.$1,
  );
}
