import 'audio_clip.dart';
import 'cut_id.dart';
import 'frame.dart';
import 'frame_id.dart';
import 'layer.dart';
import 'layer_id.dart';
import 'timeline_exposure.dart';

/// A cel a move carries onto another row: its pixels are stored under the
/// row that owns it, so they stay under [from] until the release re-keys
/// them to [to] — and until then, whatever shows the cel on [to] reads them
/// under [from] (F-313).
typedef CelRekey = ({LayerId from, LayerId to, FrameId frameId});

/// A PICTURE a move hangs in another cel, the cels staying where they are
/// (F-330): the pixels of [fromCel] on [fromRow] go to [toCel] on [toRow]
/// on the release — and until then, whatever shows [toCel] on [toRow]
/// reads them where they still are.
typedef CelPictureMove = ({
  LayerId fromRow,
  FrameId fromCel,
  LayerId toRow,
  FrameId toCel,
});

/// Whether [moves] trade pictures: no cel gives its own to two. [bankOf] is
/// the bank a row's cels stand in — the one cel of two rows linked with each
/// other is ONE giver, however many of its rows the moves name.
///
/// ⚠️Mine: such a landing is no trade, so the drag holds — a cel that gave
/// twice would take two pictures back and keep one. ↩️Asked by row and cel,
/// a band over two linked rows whose blocks stand in another order lost a
/// picture, and its undo another (상담 2027-01-01).
bool everyCelGivesOnce(
  Iterable<CelPictureMove> moves, {
  required Object Function(LayerId row) bankOf,
}) {
  final givesTo = <(Object, FrameId), (Object, FrameId)>{};
  return moves.every((move) {
    final to = (bankOf(move.toRow), move.toCel);
    return (givesTo[(bankOf(move.fromRow), move.fromCel)] ??= to) == to;
  });
}

/// A cel a move carries into ANOTHER CUT (I-73-cross-cut-sweep ②): a
/// conte panel joining the cut it was dragged into, and the cels the
/// synced rows riding the conte hang on it. Its pixels are stored under
/// the cut and the row that own it, so they stay under [from]'s [fromRow]
/// until the release re-keys them — and until then, whatever shows the cel
/// on [toRow] reads them there (F-313).
typedef CelCutCrossing = ({
  CutId from,
  LayerId fromRow,
  CutId to,
  LayerId toRow,
  FrameId cel,
});

/// What [crossings] carry from row to row: each cel's frame and sounds,
/// read off the rows they cross between as those stand before the move.
///
/// The one answer for the rows a crossing leaves — the conte's panels moved
/// along the track's cuts ([planConteLineMove]) and every row of the conte
/// lines laid back into its cuts ([ConteTrackLines]). ↩️Each wrote it, and
/// the conte's left a panel's sounds in the cut it left.
class CelCutCarry {
  CelCutCarry(Iterable<Layer> rows, this.crossings) {
    for (final row in rows) {
      for (final frame in row.frames) {
        _frames[frame.id] = frame;
      }
      for (final clip in row.audioClips) {
        (_sounds[clip.frameId] ??= []).add(clip);
      }
    }
  }

  final List<CelCutCrossing> crossings;
  final _frames = <FrameId, Frame>{};
  final _sounds = <FrameId, List<AudioClip>>{};

  /// Whether a cel crosses off the row [rowId] or onto it.
  bool touches(LayerId rowId) => crossings.any(
    (crossing) => crossing.fromRow == rowId || crossing.toRow == rowId,
  );

  /// [row] laid with [timeline]: the cels crossing off it gone with their
  /// sounds, and those crossing onto it come with theirs. Null where a cel
  /// coming is one of its name already there.
  Layer? relaid(Layer row, Map<int, TimelineExposure> timeline) {
    final leaving = {
      for (final crossing in crossings)
        if (crossing.fromRow == row.id) crossing.cel,
    };
    final arriving = [
      for (final crossing in crossings)
        if (crossing.toRow == row.id) crossing.cel,
    ];
    if (arriving.any((cel) => row.frames.any((frame) => frame.id == cel))) {
      return null;
    }
    return row.copyWith(
      timeline: timeline,
      frames: [
        for (final frame in row.frames)
          if (!leaving.contains(frame.id)) frame,
        for (final cel in arriving) _frames[cel]!,
      ],
      audioClips: [
        for (final clip in row.audioClips)
          if (!leaving.contains(clip.frameId)) clip,
        for (final cel in arriving) ...?_sounds[cel],
      ],
    );
  }
}
