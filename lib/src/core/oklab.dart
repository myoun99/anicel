/// OKLAB, A COLOUR AS THE EYE TELLS IT FROM ANOTHER — how light it is, and
/// how green to red and how blue to yellow: how far two lie apart is how
/// unlike they look, a turn round the grey axis is a hue's alone, and a
/// grey is a grey.
///
/// 📐Björn Ottosson, "A perceptual color space for image processing" (2020),
/// his matrices of 2021 as CSS Color 4 §9.3 has them. What the colour
/// effects choose and move a colour in (effects-made-our-own-way, 유저
/// 2026-12-26). ↩️HLS, the double hexcone, as After Effects' do: a turn
/// there makes a yellow a blue as light by its number and far darker to
/// look at.
///
/// 🚨INTEGERS ALONE, STEP FOR STEP WITH THE ENGINE'S `oklab.wgsl`: each of
/// the three is 2^18 at one ([oklabOne]), a matrix's figures 2^16 at one,
/// each row's together what the row's are — 1, or of the two a grey has
/// none of 0.
library;

import 'dart:math' as math;

import 'light_table.dart';

/// Where a colour lies: its [light], [oklabOne] at white; how red it is, or
/// below 0 how green, [red]; and how yellow, or how blue, [yellow].
typedef Oklab = ({int light, int red, int yellow});

const int oklabOne = 1 << 18;

/// The table the engine works it out by: sRGB's light, then the cubes.
final List<int> oklabWords = [
  ...LightTable.srgb.words,
  ...LightTable.cube.words,
];

/// Where [colour] lies, each channel 0…65535.
Oklab oklabOf(List<int> colour) {
  final light = [
    for (final channel in colour) LightTable.srgb.lightOf(channel),
  ];
  final cones = [
    for (final row in const [
      [27015, 35149, 3372],
      [13887, 44610, 7039],
      [5787, 18463, 41286],
    ])
      _root(_row(light, row)),
  ];
  return (
    light: _row(cones, const [13792, 52011, -267]),
    red: _row(cones, const [129630, -159160, 29530]),
    yellow: _row(cones, const [1698, 51300, -52998]),
  );
}


/// How far apart two lie, so far one way and the other.
int oklabApart(int x, int y) => math.sqrt(x * x + y * y).round();

/// How strong what lies [at] is, [oklabOne] at one: how far from the greys,
/// taken of the halves as the engine's words hold them.
int oklabChroma(Oklab at) => 2 * oklabApart(at.red >> 1, at.yellow >> 1);

/// The straight colour that lies [at] — and where a screen has none there,
/// the strongest it has as light, of that hue: CSS Color 4 §13.2 brings a
/// colour into its gamut so, halving the way.
List<int> oklabColour(Oklab at) {
  final (:light, :red, :yellow) = at;
  final apart = [
    oklabPart(red, 25974) + oklabPart(yellow, 14143),
    -oklabPart(red, 6918) - oklabPart(yellow, 4185),
    -oklabPart(red, 5864) - oklabPart(yellow, 84639),
  ];
  var keeps = 1024;
  if (!_isShown(_lightOf(light, apart, keeps))) {
    keeps = 0;
    for (var step = 512; step > 0; step >>= 1) {
      if (_isShown(_lightOf(light, apart, keeps + step))) {
        keeps += step;
      }
    }
  }
  return [
    for (final channel in _lightOf(light, apart, keeps))
      LightTable.srgb.valueOf(math.max(channel, 0)),
  ];
}

/// The red, green and blue light of a colour as [light] as this, its cones
/// as far from a grey's as [keeps] of 1024 of [apart].
List<int> _lightOf(int light, List<int> apart, int keeps) {
  final cones = [for (final off in apart) _cube(light + (off * keeps >> 10))];
  return [
    for (final row in const [
      [267173, -216774, 15137],
      [-83128, 171033, -22369],
      [-275, -46099, 111910],
    ])
      _row(cones, row),
  ];
}

/// Whether a screen has it, by what the sums above may be out.
bool _isShown(List<int> light) => light.every(
  (channel) => channel >= -0x800 && channel <= wholeLight + 0x800,
);

/// [value] by a [figure] of 2^16 at one.
int oklabPart(int value, int figure) {
  final part = lightPart(value.abs(), figure.abs());
  return (value < 0) != (figure < 0) ? -part : part;
}

int _row(List<int> of, List<int> figures) =>
    oklabPart(of[0], figures[0]) +
    oklabPart(of[1], figures[1]) +
    oklabPart(of[2], figures[2]);

/// As much of [light], under 2^26, as [cone] of [oklabOne] is — the high
/// bits and the low twelve apart, as they fit a word in the engine.
int _ofCone(int light, int cone) =>
    ((light >> 12) * cone + (((light & 4095) * cone) >> 12) + 32) >> 6;

/// A cone's light, the cube of what it answers with — no more than one and a
/// half either way, past which no colour's lies.
int _cube(int cone) {
  final far = math.min(cone.abs(), 0x60000);
  final cube = _ofCone(_ofCone(far << 6, far), far);
  return cone < 0 ? -cube : cube;
}

/// What a cone answers [light] with, its cube root: where the table's line
/// has it, and that put right by how far its cube is out.
int _root(int light) {
  final cubes = LightTable.cube.words;
  final place = LightTable.cube.placeOf(light);
  final gap = cubes[place + 1] - cubes[place];
  int over(int part) => ((part << 10) + (gap >> 1)) ~/ gap;
  final on = (place << 10) + over(light - cubes[place]);
  final out = _cube(on) - light;
  return out < 0 ? on + over(-out) : on - over(out);
}
