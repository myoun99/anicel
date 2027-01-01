import '../../models/brush_frame_key.dart';
import '../../models/cut_piece.dart';

/// What a pixel copy took: a piece of each picture it read, where that
/// stood — by the row, by the cel along it, by the picture in the cel.
///
/// 🗣️유저 2027-01-01 (places-that-act-on-one-of-several-picked-Q3 = a): every
/// picture picked is held, and a paste lays them one by one, in the same
/// order, from where you stand — the way a timeline's blocks are pasted.
/// ↩️It was one piece, of the cel stood on: 「복사는 여러프레임 선택해도 무시.
/// 현재 그림만 복사임」 (유저 2026-10-01, I-55).
class PixelClip {
  /// [rows], with null where a picture held nothing to take: it keeps its
  /// seat, so those after it meet the seats they were copied from. Where
  /// only one piece was taken there is no order to keep, and it is held
  /// alone.
  factory PixelClip(List<List<List<CutPiece?>>> rows) {
    final held = PixelClip._(rows);
    return held._seated.length == 1 ? PixelClip.one(held.pieces.single) : held;
  }

  PixelClip.one(CutPiece piece)
    : this._([
        [
          [piece],
        ],
      ]);

  PixelClip._(this.rows);

  final List<List<List<CutPiece?>>> rows;

  Iterable<CutPiece> get _seated =>
      rows.expand((row) => row).expand((cel) => cel).nonNulls;

  /// The pieces it holds, each once: two rows that share a cel share its
  /// piece, and each has a seat of it.
  late final Set<CutPiece> pieces = Set.identity()..addAll(_seated);

  /// Which piece goes onto which of the cels [seats] names — by its key —,
  /// each physical cel ([celOf]) taking one: the first to meet it.
  ///
  /// A row's seats are asked for as many cels as the row it takes holds, and
  /// in each as many pictures.
  Map<BrushFrameKey, CutPiece> laidOn(
    List<PixelRowSeats> seats, {
    required BrushFrameKey Function(BrushFrameKey key) celOf,
  }) {
    final ofCel = <BrushFrameKey, CutPiece>{};
    final ofKey = <BrushFrameKey, CutPiece>{};
    for (final (seatsOf, cels) in _inOrder(seats, rows)) {
      for (final (pictures, held) in _inOrder(
        seatsOf([for (final held in cels) held.length]),
        cels,
      )) {
        for (final (key, piece) in _inOrder(pictures, held)) {
          if (piece != null) {
            ofKey[key] = ofCel.putIfAbsent(celOf(key), () => piece);
          }
        }
      }
    }
    return ofKey;
  }

  /// [seats] with what each takes of [held]: one alone goes to every seat,
  /// several one by one — the law a timeline's clip meets its rows by
  /// (`FrameClipboard._landingsOn`), at each of the three depths.
  static Iterable<(S, H)> _inOrder<S, H>(List<S> seats, List<H> held) sync* {
    for (final (index, seat) in seats.indexed) {
      if (held.length == 1) {
        yield (seat, held.single);
      } else if (index < held.length) {
        yield (seat, held[index]);
      }
    }
  }
}

/// The cels of a row a press names, each as the keys of its pictures from the
/// top down: with no band over them and none of them picked, one for each of
/// [cels] from the one at the playhead on, and in each as many pictures as
/// that says from the one stood on down.
typedef PixelRowSeats = List<List<BrushFrameKey>> Function(List<int> cels);
