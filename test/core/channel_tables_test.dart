import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/core/channel_tables.dart';
import 'package:anicel/src/core/pixel_law.dart';

/// After Effects' Levels as tables (`channel_tables.dart`), each number
/// here worked out by hand from the law read off it (관제 2026-12-22).
void main() {
  const plain = ChannelLevels();

  ChannelTables tablesOf({
    ChannelLevels all = plain,
    ChannelLevels red = plain,
    ChannelLevels green = plain,
    ChannelLevels blue = plain,
    ChannelLevels alpha = plain,
  }) => ChannelTables.wholeAndEach(
    all: all.of,
    red: red.of,
    green: green.of,
    blue: blue.of,
    alpha: alpha.of,
  );

  test('what is in between the two input levels is spread over all, and '
      'what lies past them held at the ends', () {
    const levels = ChannelLevels(inputBlack: 0.1, inputWhite: 0.7);
    expect(levels.of(0.4), closeTo(0.5, 1e-12));
    expect(levels.of(0.25), closeTo(0.25, 1e-12));
    expect([levels.of(0.05), levels.of(0.9)], [0, 1]);
  });

  test('inputs the other way about turn it over', () {
    const levels = ChannelLevels(inputBlack: 0.8, inputWhite: 0.2);
    expect(levels.of(0.35), closeTo(0.75, 1e-12));
    expect([levels.of(0.1), levels.of(0.9)], [1, 0]);
  });

  test('inputs at one level cut there', () {
    const levels = ChannelLevels(inputBlack: 0.5, inputWhite: 0.5);
    expect([levels.of(0.49), levels.of(0.5), levels.of(1)], [0, 1, 1]);
  });

  test('the middle is raised to one over the gamma, the ends as they are',
      () {
    const lighter = ChannelLevels(gamma: 2);
    expect(lighter.of(0.25), closeTo(0.5, 1e-12));
    const darker = ChannelLevels(gamma: 0.5);
    expect(darker.of(0.25), closeTo(0.0625, 1e-12));
    const none = ChannelLevels(gamma: 0);
    for (final levels in [lighter, darker, none]) {
      expect([levels.of(0), levels.of(1)], [0, 1]);
    }
    expect(none.of(0.999), 0);
  });

  test('it is put between the two output levels, either way about', () {
    const levels = ChannelLevels(outputBlack: 0.2, outputWhite: 0.9);
    expect(levels.of(0.5), closeTo(0.55, 1e-12));
    const over = ChannelLevels(outputBlack: 1, outputWhite: 0);
    expect(over.of(0.25), 0.75);
  });

  test('each channel has its own, after the three together theirs', () {
    const half = ChannelLevels(outputWhite: 0.5);
    const cut = ChannelLevels(inputBlack: 0.5);
    WidePixel white(ChannelTables tables) => tables.through((
      red: 65535,
      green: 65535,
      blue: 65535,
      alpha: 65535,
    ));
    expect(
      white(tablesOf(red: half)),
      (red: 32768, green: 65535, blue: 65535, alpha: 65535),
    );
    expect(white(tablesOf(green: half)).green, 32768);
    expect(white(tablesOf(blue: half)).blue, 32768);
    expect(
      white(tablesOf(alpha: half)),
      (red: 65535, green: 65535, blue: 65535, alpha: 32768),
    );
    // White cut under a half is white, and red's is made half of it. The
    // other way about, a half cut there would be nothing.
    expect(
      white(tablesOf(all: cut, red: half)),
      (red: 32768, green: 65535, blue: 65535, alpha: 65535),
    );
  });

  // Counted by hand, the three's together first: what is in as far as it
  // lies from black to white, to the power of one over gamma, and as far
  // again between what goes out. 60 of 255 is 0.2255 of the way from 0.1 to
  // 0.7, 0.3704 bent by 1.5, and 0.4593 between 0.2 and 0.9: 30101; and that
  // 0.3705 from 0.2 to 0.9, 0.1372 bent by a half, and 0.1961 between red's
  // own 0.1 and 0.8.
  test('the three\'s levels go before red\'s own', () {
    final tables = tablesOf(
      all: const ChannelLevels(
        inputBlack: 0.1,
        inputWhite: 0.7,
        gamma: 1.5,
        outputBlack: 0.2,
        outputWhite: 0.9,
      ),
      red: const ChannelLevels(
        inputBlack: 0.2,
        inputWhite: 0.9,
        gamma: 0.5,
        outputBlack: 0.1,
        outputWhite: 0.8,
      ),
    );
    for (final (grey, red, green) in const [
      (0, 6553, 13107),
      (60, 12849, 30101),
      (100, 24126, 41499),
      (178, 52227, 58881),
      (240, 52428, 58981),
    ]) {
      final at = grey * 257;
      final made = tables.through((
        red: at,
        green: at,
        blue: at,
        alpha: 65535,
      ));
      expect(made.red, closeTo(red, 3), reason: '$grey');
      expect(made.green, closeTo(green, 3), reason: '$grey');
      expect(made.blue, closeTo(green, 3), reason: '$grey');
    }
  });

  test('a value between two bytes lies as far between what they come out as',
      () {
    final tables = tablesOf(red: const ChannelLevels(outputWhite: 0.5));
    // Bytes 1 and 2 come out as 129 (128.5) and 257; 100 of the 257
    // between them is 178.8.
    final made = tables.through((red: 357, green: 357, blue: 0, alpha: 65535));
    expect((made.red, made.green), (179, 357));
  });

  test('counted in whole bytes, a colour is what the byte it is nearest comes '
      'out as, and the alpha lies between two still', () {
    double turned(double value) => 1 - value;
    ChannelTables of({required bool inWholeBytes}) => ChannelTables.of(
      [turned, turned, turned],
      inWholeBytes: inWholeBytes,
    );
    // 128 of the 257 past byte 1 is byte 1's still, 129 is byte 2's.
    const pixel = (red: 385, green: 386, blue: 65535, alpha: 300);
    expect(
      of(inWholeBytes: true).through(pixel),
      (red: 254 * 257, green: 253 * 257, blue: 0, alpha: 300),
    );
    expect(
      of(inWholeBytes: false).through(pixel),
      (red: 65150, green: 65149, blue: 0, alpha: 300),
    );
  });

  test('plain levels give every byte back, and each value alone moves one',
      () {
    final same = [
      for (var table = 0; table < 4; table += 1)
        for (var at = 0; at < 256; at += 2)
          at * 257 | ((at + 1) * 257) << 16,
    ];
    expect(tablesOf().words, same);
    for (final moved in const [
      ChannelLevels(inputBlack: 0.01),
      ChannelLevels(inputWhite: 0.99),
      ChannelLevels(gamma: 1.01),
      ChannelLevels(outputBlack: 0.01),
      ChannelLevels(outputWhite: 0.99),
    ]) {
      expect(tablesOf(all: moved).words, isNot(same));
    }
  });

  test('a clear pixel is black before it shows, and shows where the alpha '
      'of none comes out some', () {
    const lifted = ChannelLevels(outputBlack: 0.2);
    final shown = tablesOf(all: lifted, alpha: lifted);
    const clear = (red: 65535, green: 300, blue: 9, alpha: 0);
    expect(shown.showsTheClear, isTrue);
    expect(
      shown.through(clear),
      (red: 13107, green: 13107, blue: 13107, alpha: 13107),
    );
    for (final tables in [tablesOf(all: lifted), tablesOf(red: lifted)]) {
      expect(tables.showsTheClear, isFalse);
      expect(tables.through(clear).alpha, 0);
    }
  });

  test('what is no more opaque than it says comes out clear, and what is more '
      'shows', () {
    for (final black in const [0.1, 0.5, 0.8]) {
      final tables = tablesOf(alpha: ChannelLevels(inputBlack: black));
      final clear = (tables.clearUpTo * 65535).round();
      expect(tables.through((red: 0, green: 0, blue: 0, alpha: clear)).alpha, 0, reason: '$black');
      expect(
        tables.through((red: 0, green: 0, blue: 0, alpha: clear + 257)).alpha,
        greaterThan(0),
        reason: '$black, a byte on',
      );
    }
    expect(tablesOf().clearUpTo, 0);
  });

  test('⚡one pixel asks a curve for the two entries it lies between, and for '
      'one where it lies on it — as the tables the engine is handed have '
      'them', () {
    final asked = <double>[];
    double curve(double value) {
      asked.add(value);
      return value * value;
    }

    final tables = ChannelTables.of([curve, (value) => value, (_) => 0]);
    WidePixel at(int red) => tables.through(
      (red: red, green: 0, blue: 0, alpha: 65535),
    );
    final between = at(100 * 257 + 57).red;
    expect(asked, [100 / 255, 101 / 255]);
    asked.clear();
    final upon = at(100 * 257).red;
    expect(asked, [100 / 255]);

    int laid(int entry) =>
        (tables.words[entry >> 1] >> ((entry & 1) * 16)) & 0xffff;
    expect(upon, laid(100));
    expect(between, (laid(100) * 200 + laid(101) * 57 + 128) ~/ 257);
  });
}
