import 'package:anicel/src/core/argb_channels.dart';
import 'package:anicel/src/core/color_change.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🔬After Effects 2027's own answers (관제 2026-12-22, a chart of 32,768
/// colours through each case, 16 bits a channel): the app's change gives
/// each to within what a byte tells apart. A few of every case's, some it
/// leaves, some it changes part of the way and some all of it.
void main() {
  const red = 0xFFCC4D33;
  const blue = 0xFF3366E6;
  const grey = 0xFF808080;

  /// Change Color from [red], its mask shown where nothing moves.
  ColorChange by(
    ColorChoice choice, {
    int chosen = red,
    double tolerance = 0.15,
    double softness = 0.5,
    double hue = 0,
    double lightness = 0,
    double saturation = 0,
    bool inverted = false,
  }) => ColorChange.by(
    chosen: chosen,
    choice: choice,
    tolerance: tolerance,
    softness: softness,
    hueDegrees: hue,
    lightness: lightness,
    saturation: saturation,
    inverted: inverted,
    showsTheChoice: hue == 0 && lightness == 0 && saturation == 0,
  );

  /// Change to Color from [red] to [blue], as wide as it opens or, where
  /// [all], choosing every colour near enough at the furthest.
  ColorChange to({
    bool light = false,
    bool saturated = false,
    bool transforms = false,
    bool matte = false,
    bool all = false,
  }) => ColorChange.to(
    from: red,
    to: blue,
    hueTolerance: all ? 2 : 0.1,
    lightnessTolerance: all ? 2 : 1,
    saturationTolerance: all ? 2 : 1,
    softness: all ? 0 : 0.5,
    light: light,
    saturated: saturated,
    transforms: transforms,
    showsTheChoice: matte,
  );

  /// [off] a half for the byte the answer is written as, and a quarter.
  void expectMade(
    ColorChange change,
    int from,
    List<int> bytes, {
    double off = 0.75,
  }) {
    final made = change.through(
      argbRed(from) * 257,
      argbGreen(from) * 257,
      argbBlue(from) * 257,
    );
    final said = from.toRadixString(16).padLeft(6, '0');
    for (final (channel, (is_, wanted)) in [
      (made.red, bytes[0]),
      (made.green, bytes[1]),
      (made.blue, bytes[2]),
    ].indexed) {
      expect(is_ / 257, closeTo(wanted, off), reason: '$said, $channel');
    }
  }

  final pictures = <String, (ColorChange, Map<int, int>)>{
    'the colours like red turned a quarter round': (
      by(ColorChoice.rgb, hue: 90),
      {
        0x1052EF: 0x1052EF, 0x29D6DE: 0x29D6DE, 0xB5CECE: 0xBAC3CE,
        0x635A63: 0x635E5B, 0x10BDC5: 0x11BBC5, 0x84E6C5: 0x89C8CF,
        0x8CDEDE: 0x96CADE, 0x42A594: 0x53729D, 0xF7739C: 0xE2E379,
      },
    ),
    'every colour turned, lightened and dulled': (
      by(
        ColorChoice.rgb,
        tolerance: 1,
        softness: 0,
        hue: 60,
        lightness: 0.3,
        saturation: -0.4,
      ),
      {0xE6E6FF: 0xFFFFFF, 0xCE6B5A: 0xE4E5DC, 0x29DE10: 0xA8DFD8},
    ),
    'a hue set': (
      to(),
      {
        0xF76394: 0xF76394, 0x8CEFAD: 0x8CEFAD, 0x632900: 0x502613,
        0x4A3A3A: 0x3F3D45, 0x5A3110: 0x553015, 0x8C3A42: 0x803D4D,
        0xAD0010: 0x9A0521, 0xBD423A: 0x3A5FBD, 0xAD5A5A: 0x6B6D9C,
      },
    ),
    'hue, lightness and saturation set': (
      to(light: true, saturated: true),
      {
        0xDE94EF: 0xDE94EF, 0x738484: 0x738484, 0x520008: 0x51030F,
        0xF77B19: 0xE4792D, 0xDE7B29: 0xD17937, 0xE64A5A: 0xD04D6B,
        0x422108: 0x402A24, 0xEF5A19: 0x3366E6, 0xF77B5A: 0x3366E6,
      },
    ),
    'hue, lightness and saturation moved, as far as chosen': (
      to(light: true, saturated: true, transforms: true),
      {
        0xC50042: 0xC50042, 0x8CDE21: 0x8CDE21, 0xCE6310: 0xCF5A10,
        0x8C1019: 0x8F0F34, 0xA50010: 0xA50012, 0xDE6300: 0xDE6200,
        0x311919: 0x281937, 0xAD7B63: 0x7664BB, 0xF7847B: 0x8DB9FF,
      },
    ),
    'hue and lightness set, every colour chosen': (
      to(light: true, all: true),
      {
        0x4284A5: 0x5B77BE, 0x5A84A5: 0x6B7EAE, 0x6B73AD: 0x6C7EAD,
        0x3A63C5: 0x4E72CB, 0x849C94: 0x808799, 0xDE10FF: 0x1A5BFF,
        0x0010DE: 0x1A5BFF,
      },
    ),
    'hue and saturation moved, every colour chosen': (
      to(saturated: true, transforms: true, all: true),
      {
        0x000000: 0x000000, 0xFFFFFF: 0xFFFFFF, 0x424A4A: 0x574735,
        0xEFE6DE: 0xDADAF3, 0x001019: 0x191700, 0xC5BDB5: 0xABA9D1,
        0x100019: 0x001905, 0x943AD6: 0x24EC3D, 0x524AE6: 0x85F937,
      },
    ),
  };

  /// How much of a colour is chosen, of 255.
  final choices = <String, (ColorChange, Map<int, int>)>{
    'by red, green and blue': (
      by(ColorChoice.rgb),
      {
        0x19FFF7: 0, 0x089CF7: 0, 0x42008C: 144, 0x943ACE: 165,
        0x083173: 104, 0x004AA5: 60, 0x4A2952: 198, 0xF76329: 255,
        0xC52921: 255,
      },
    ),
    'by all but red, green and blue': (
      by(ColorChoice.rgb, inverted: true),
      {
        0xBD293A: 0, 0xAD4A6B: 0, 0xA5C5C5: 128, 0x216BA5: 151,
        0xA5195A: 5, 0x290063: 118, 0x3AF79C: 221, 0x08E6A5: 255,
        0x19B5F7: 255,
      },
    ),
    'by hue': (
      by(ColorChoice.hue),
      {
        0x107BE6: 0, 0x7BD6F7: 0, 0xC5BD94: 243, 0xEF21C5: 220,
        0x00EF21: 77, 0xB5DE29: 211, 0x4A4A9C: 36, 0xDE1029: 255,
        0x422121: 255,
      },
    ),
    // AE's tolerance is a 255th wider than the number says.
    'by hue, just past a quarter of the way round to the far side': (
      by(ColorChoice.hue, tolerance: 0.25, softness: 0),
      {
        0x7B1952: 255, 0x847B10: 255, 0x9C3A73: 255, 0xA59C31: 255,
        0x00FF00: 0,
      },
    ),
    "by a grey's hue, red's": (
      by(ColorChoice.hue, chosen: grey),
      {
        0x08A55A: 0, 0x19424A: 0, 0xBD9463: 251, 0xB5C55A: 201,
        0x7B19C5: 165, 0xBD5AEF: 178, 0x521084: 165, 0xD62100: 255,
        0xD66321: 255,
      },
    ),
    'by chroma': (
      by(ColorChoice.chroma),
      {
        0x08BDCE: 0, 0x10EF52: 0, 0x635ACE: 190, 0xEFE6DE: 240,
        0x7B52F7: 184, 0x7BE631: 144, 0xD610EF: 199, 0xEF6308: 255,
        0xD6005A: 255,
      },
    ),
    "by blue's chroma": (
      by(ColorChoice.chroma, chosen: blue),
      {
        0xFF1010: 0, 0xFF1029: 0, 0xB52108: 94, 0xDE0831: 45,
        0x4A6B21: 214, 0x84293A: 185, 0xB5197B: 155, 0x524A7B: 255,
        0xA5D6D6: 255,
      },
    ),
    'by chroma, twice as far off': (
      by(ColorChoice.chroma, tolerance: 0.3),
      {
        0x00FFAD: 0, 0x00FFDE: 0, 0x00EF52: 37, 0x63C510: 239,
        0x5AEF19: 174, 0x29CE42: 157, 0x08BD4A: 129, 0xFF7BF7: 255,
        0x8C3A84: 255,
      },
    ),
    'by hue, lightness and saturation, each by its own': (
      to(matte: true),
      {
        0x5A8C08: 0, 0x21084A: 0, 0x63524A: 216, 0xE66300: 39,
        0x8C4242: 200, 0xCE4A5A: 10, 0x4A4242: 172, 0xDE6352: 255,
        0xBD5242: 255,
      },
    ),
  };

  for (final MapEntry(key: name, value: (change, answers))
      in pictures.entries) {
    test('$name, as After Effects has it', () {
      for (final MapEntry(key: from, value: made) in answers.entries) {
        expectMade(change, from, [
          argbRed(made),
          argbGreen(made),
          argbBlue(made),
        ]);
      }
    });
  }

  for (final MapEntry(key: name, value: (change, answers))
      in choices.entries) {
    test('chosen $name, as After Effects has it', () {
      for (final MapEntry(key: from, value: chosen) in answers.entries) {
        expectMade(change, from, [chosen, chosen, chosen]);
      }
    });
  }

  /// 🔬Of the same chart: what After Effects keeps as it is, takes part of
  /// the way and takes all of it. It works this one in bytes, so a colour
  /// that fades is within three.
  ColorChange leave(
    ColorChoice choice, {
    double tolerance = 0.15,
    double softness = 0,
    double amount = 1,
  }) => ColorChange.leave(
    kept: red,
    choice: choice,
    tolerance: tolerance,
    softness: softness,
    amount: amount,
  );
  final left = <String, (ColorChange, Map<int, int>)>{
    'by its channels': (leave(ColorChoice.rgb), {
      0xA54A08: 0xA54A08, 0xAD2152: 0xAD2152, //
      0x00005A: 0x0A0A0A, 0x001963: 0x1A1A1A, 0x004A73: 0x383838,
    }),
    'by its channels, fading': (leave(ColorChoice.rgb, softness: 0.3), {
      0xA56310: 0xA56310, 0x106321: 0x394A3C, 0x19085A: 0x171420,
      0x193A6B: 0x2F3741, 0x00005A: 0x0A0A0A,
    }),
    'two fifths of the way': (leave(ColorChoice.rgb, amount: 0.4), {
      0xA57B19: 0xA57B19, 0x00005A: 0x03033B, 0x00316B: 0x102E51,
      0x007B84: 0x226D73,
    }),
    'by its hue': (leave(ColorChoice.hue), {
      0x5A1900: 0x5A1900, 0x733A08: 0x733A08, //
      0x00005A: 0x0A0A0A, 0x00316B: 0x292929,
    }),
    'by its hue, fading': (leave(ColorChoice.hue, softness: 0.3), {
      0x732100: 0x732100, 0x296B21: 0x4A5349, 0x31105A: 0x241F2A,
      0x425A19: 0x45552C, 0x004A73: 0x383838,
    }),
  };
  for (final MapEntry(key: name, value: (change, answers)) in left.entries) {
    test('left $name, as After Effects has it', () {
      for (final MapEntry(key: from, value: made) in answers.entries) {
        expectMade(change, from, [
          argbRed(made),
          argbGreen(made),
          argbBlue(made),
        ], off: 3);
      }
    });
  }

  test('one that takes nothing out leaves every colour', () {
    expect(leave(ColorChoice.rgb, amount: 0).changesNothing, isTrue);
    expect(leave(ColorChoice.rgb, amount: 0.01).changesNothing, isFalse);
  });

  test('of no tolerance and no softness, the colour named itself is chosen '
      'by chroma alone', () {
    ColorChange none(ColorChoice choice) =>
        by(choice, tolerance: 0, softness: 0);
    expectMade(none(ColorChoice.rgb), red, [0, 0, 0]);
    expectMade(none(ColorChoice.hue), red, [0, 0, 0]);
    expectMade(none(ColorChoice.chroma), red, [255, 255, 255]);
  });

  test('a whole turn, or none, changes nothing', () {
    ColorChange turned(double degrees) => ColorChange.by(
      chosen: red,
      choice: ColorChoice.rgb,
      tolerance: 1,
      softness: 0,
      hueDegrees: degrees,
      lightness: 0,
      saturation: 0,
    );
    expect(turned(0).changesNothing, isTrue);
    expect(turned(-720).changesNothing, isTrue);
    expect(turned(1).changesNothing, isFalse);
    expect(by(ColorChoice.rgb).changesNothing, isFalse, reason: 'its mask');
    expect(by(ColorChoice.rgb, lightness: 0.01).changesNothing, isFalse);
    expect(by(ColorChoice.rgb, saturation: 0.01).changesNothing, isFalse);
    expect(to().changesNothing, isFalse);
  });
}
