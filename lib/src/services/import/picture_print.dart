import 'dart:typed_data';

/// What two pictures share exactly when their pixels are the same: 128 bits
/// folded over the rows a picture is handed on as (`RowSink` — where each
/// row lies, and its bytes).
///
/// Asked by a .tvpp's bake of the drawings one layer names alike
/// (`tvpCelsOfTypedNames`): TVPaint stores a re-exposed drawing again at
/// every slot that shows it, and a slot's record may point at the picture
/// before's tiles (`TvppMakeup`), so two records can differ and still be
/// one picture — only the pixels say it.
typedef PicturePrint = ({int high, int low});

/// Folds the rows of a picture into its [PicturePrint] as they are handed
/// on ([add]), each where it lies, a row with no ink not handed on at all.
///
/// A word at a time, in two lanes of xxHash64's round (add, rotate,
/// multiply) with constants of their own, each finished by MurmurHash3's
/// mix — 128 bits, where two pictures of one name meeting by chance is not
/// a case to weigh. Asked of nothing an adversary writes: a file's pictures
/// against each other.
final class PicturePrinter {
  var _high = _seedHigh;
  var _low = _seedLow;

  /// Row [y] of the picture: [rgba]'s bytes, as they are this moment.
  void add(int y, Uint8List rgba) {
    var high = _round(_high, y, _primeHigh, 31);
    var low = _round(_low, y, _primeLow, 27);
    final words = ByteData.sublistView(rgba);
    final whole = rgba.length & ~7;
    for (var at = 0; at < whole; at += 8) {
      final word = words.getUint64(at, Endian.little);
      high = _round(high, word, _primeHigh, 31);
      low = _round(low, word, _primeLow, 27);
    }
    for (var at = whole; at < rgba.length; at += 1) {
      high = _round(high, rgba[at], _primeHigh, 31);
      low = _round(low, rgba[at], _primeLow, 27);
    }
    _high = _round(high, rgba.length, _primeHigh, 31);
    _low = _round(low, rgba.length, _primeLow, 27);
  }

  /// The print of every row [add] was handed.
  PicturePrint get print => (high: _mixed(_high), low: _mixed(_low));

  static const _seedHigh = 0x27D4EB2F165667C5;
  static const _seedLow = 0x165667B19E3779F9;
  static const _primeHigh = -0x61C8864E7A143579; // 0x9E3779B185EBCA87
  static const _primeLow = -0x3D4D51C2D82B14B1; // 0xC2B2AE3D27D4EB4F

  static int _round(int lane, int word, int prime, int turn) {
    final sum = lane + word * prime;
    return ((sum << turn) | (sum >>> (64 - turn))) * prime;
  }

  static int _mixed(int lane) {
    var k = lane ^ (lane >>> 33);
    k *= -0xAE502812AA7333; // 0xFF51AFD7ED558CCD
    k ^= k >>> 33;
    k *= -0x3B314601E57A13AD; // 0xC4CEB9FE1A85EC53
    return k ^ (k >>> 33);
  }
}
