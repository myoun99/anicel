/// The chart After Effects drew its effects over, 256 square: noise and ramps
/// in its first quarter, single pixels and two lines on a flat colour beside
/// it, and under them shapes on nothing — a disc, a half-clear box, lines —
/// and two colours as opaque as they lie far across.
List<int> theAeChart(int x, int y) {
  int noise(int of) {
    var h = (y * 256 + x) * 3 + of + 1;
    h = (h ^ (h >> 15)) * 0x2c1b3c6d & 0xffffffff;
    h = (h ^ (h >> 12)) * 0x297a2d39 & 0xffffffff;
    return (h ^ (h >> 15)) & 255;
  }

  if (x < 64 && y < 64) {
    return [noise(0), noise(1), noise(2), 255];
  }
  if (x < 128 && y < 128) {
    return [
      (x * 5 + y * 2) & 255,
      (x * x ~/ 64 + y) & 255,
      (y * 3 - x) & 255,
      255,
    ];
  }
  if (y < 128) {
    return _marked(x - 128, y);
  }
  final v = y - 128;
  if (x >= 128) {
    return [...v < 64 ? const [255, 255, 255] : _brick, (x - 128) * 2];
  }
  if ((x - 40) * (x - 40) + (v - 40) * (v - 40) < 25 * 25) {
    return const [..._brick, 255];
  }
  if (x >= 80 && x < 110 && v >= 15 && v < 60) {
    return const [51, 102, 230, 128];
  }
  final lines =
      v > 75 &&
      v < 120 &&
      (x == 20 || x == 40 || x == 41 || x >= 60 && x < 63);
  final dots = v == 100 && x >= 80 && x % 12 == 0;
  return lines || dots ? const [30, 200, 90, 255] : const [0, 0, 0, 0];
}

const _brick = [204, 77, 51];

/// Nine single pixels and two lines on a flat colour.
List<int> _marked(int u, int v) {
  const marks = [
    [255, 255, 255], [0, 0, 0], [255, 0, 0], //
    [96, 255, 160], [96, 128, 0], [200, 200, 40],
    [97, 129, 161], [90, 0, 255], [255, 128, 160],
  ];
  if (u % 40 == 20 && v % 40 == 20 && u < 120 && v < 120) {
    return [...marks[(v ~/ 40) * 3 + u ~/ 40], 255];
  }
  return v >= 122 && v < 124 || u >= 121 && u < 124
      ? const [20, 30, 40, 255]
      : const [96, 128, 160, 255];
}
