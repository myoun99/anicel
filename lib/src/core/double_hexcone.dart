/// HLS, THE DOUBLE HEXCONE — a colour as its hue, its lightness and how far
/// apart its channels lie, as After Effects' colour effects work in it: a
/// grey's hue is red's.
///
/// 🚨INTEGERS ALONE, STEP FOR STEP WITH THE ENGINE'S `hexcone.wgsl`: the
/// engine runs the laws that work in it over a picture, and these over the
/// eyedropper's one pixel (`color_change.dart`, `hls_change.dart`). Every
/// product and quotient there fits 32 bits, so it is written here as there.
library;

/// Six sextants of a hue, 2^16 each.
const int hueTurn = 6 << 16;

/// White's lightness: a colour's highest and lowest channel together.
const int hlsWhite = 2 * 65535;

/// The whole of a share, and of a saturation.
const int wholeShare = 1 << 16;

/// Where a colour lies: its [hue], [hueTurn] all the way round; its [light],
/// [hlsWhite] at white; and its [chroma], its highest channel less its
/// lowest.
typedef Hls = ({int hue, int light, int chroma});

/// The most a colour's channels lie apart at [light].
int mostChroma(int light) => _smaller(light, hlsWhite - light);

/// The turn of [degrees], the shorter way round to the same hue.
int hueTurnOf(double degrees) =>
    shorterTurn((degrees / 360 * hueTurn).round());

/// [turn] as the shorter way round to the same hue.
int shorterTurn(int turn) {
  final on = turn % hueTurn;
  return on < hueTurn >> 1 ? on : on - hueTurn;
}

/// [x] of [whole], [x] at most it, in 2^16ths.
int shareOf(int x, int whole) {
  final down = whole.bitLength > 16 ? whole.bitLength - 16 : 0;
  final all = whole >> down;
  return (((x >> down) << 16) + (all >> 1)) ~/ all;
}

/// As much of [x] as [share] of 2^16 is.
int partOf(int x, int share) => (x * share + 0x8000) >> 16;

/// [value] moved [share] of the way [by] says, to either side alike.
int movedBy(int value, int by, int share) =>
    by < 0 ? value - partOf(-by, share) : value + partOf(by, share);

/// [colour] moved [share] of the way to [made], a channel at a time.
List<int> movedToward(List<int> colour, List<int> made, int share) => [
  for (final (channel, was) in colour.indexed)
    movedBy(was, made[channel] - was, share),
];

/// Where [colour] lies, each channel 0…65535.
Hls hlsOf(List<int> colour) {
  final [red, green, blue] = colour;
  final high = _larger(red, _larger(green, blue));
  final low = _smaller(red, _smaller(green, blue));
  final chroma = high - low;
  int past(int sextant, int next, int before) => next >= before
      ? (sextant << 16) + shareOf(next - before, chroma)
      : ((sextant << 16) + hueTurn - shareOf(before - next, chroma)) % hueTurn;
  return (
    hue: chroma == 0
        ? 0
        : high == red
        ? past(0, green, blue)
        : high == green
        ? past(2, blue, red)
        : past(4, red, green),
    light: high + low,
    chroma: chroma,
  );
}

/// The colour that lies [at].
List<int> hlsColour(Hls at) {
  int channel(int sextants) {
    final hue = (at.hue + (sextants << 16)) % hueTurn;
    final ramp = ((hue - (3 << 16)).abs() - wholeShare).clamp(0, wholeShare);
    return (at.light - at.chroma + 1 + 2 * partOf(at.chroma, ramp)) >> 1;
  }

  return [channel(0), channel(4), channel(2)];
}

int _larger(int a, int b) => a > b ? a : b;

int _smaller(int a, int b) => a < b ? a : b;
