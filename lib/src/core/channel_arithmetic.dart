/// A CHANNEL WORKED WITH A NUMBER — fx Arithmetic, each of red, green and
/// blue by itself (`ChannelTables.of` lays them as the tables the engine and
/// the eyedropper read).
///
/// 📐Every sum is its own word's meaning, over the bytes a channel is
/// counted in: what the bits of two bytes are, more, less, how far apart,
/// the lesser, the greater, their product and their screen as shares of 255.
/// What the two Blocks, the Slice and the clipping do is as Adobe's help words
/// the effect (Channel effects, read in excerpts, 2026-12-27).
library;

/// What is done with a channel's value and its number, in the menu's order.
enum ChannelSum {
  and,
  or,
  xor,
  add,
  subtract,
  difference,
  minimum,
  maximum,

  /// Nothing of a value above the number; the rest as it is.
  blockAbove,

  /// Nothing of a value below the number; the rest as it is.
  blockBelow,

  /// All there is of a value above the number, and nothing of the rest.
  slice,
  multiply,
  screen,
}

/// One channel's [sum] with [number], 0…255.
final class ChannelArithmetic {
  const ChannelArithmetic(this.sum, this.number, {required this.clips});

  final ChannelSum sum;
  final double number;

  /// Whether what comes to more than all there is is all, and what comes to
  /// less than nothing is nothing — or else each comes round from the other
  /// end, 256 after 255 the first again.
  final bool clips;

  /// What [value] comes out as, 0…1 both: of the byte it is nearest.
  double of(double value) {
    final made = _of((value * 255).round());
    return (clips ? made.clamp(0.0, 255.0) : made % 256) / 255;
  }

  /// Whether every byte comes out as it went in.
  bool get changesNone {
    for (var byte = 0; byte < 256; byte += 1) {
      if (of(byte / 255) != byte / 255) {
        return false;
      }
    }
    return true;
  }

  double _of(int byte) => switch (sum) {
    // Bits are a whole number's.
    ChannelSum.and => (byte & number.round()) + 0.0,
    ChannelSum.or => (byte | number.round()) + 0.0,
    ChannelSum.xor => (byte ^ number.round()) + 0.0,
    ChannelSum.add => byte + number,
    ChannelSum.subtract => byte - number,
    ChannelSum.difference => (byte - number).abs(),
    ChannelSum.minimum => byte < number ? byte + 0.0 : number,
    ChannelSum.maximum => byte > number ? byte + 0.0 : number,
    ChannelSum.blockAbove => byte > number ? 0 : byte + 0.0,
    ChannelSum.blockBelow => byte < number ? 0 : byte + 0.0,
    ChannelSum.slice => byte > number ? 255 : 0,
    ChannelSum.multiply => byte * number / 255,
    ChannelSum.screen => 255 - (255 - byte) * (255 - number) / 255,
  };
}
