import 'package:flutter/foundation.dart' show listEquals;

import '../core/frozen_collections.dart';
import 'cut.dart';
import 'storyboard_timeline_layout.dart' show cutSpansOfCuts;

/// Where the cuts of one track begin and end, read on the frames of a view
/// whose frame 0 is the track's frame [origin]: 0 for a view of the track,
/// its cut's first frame for a view of one cut.
///
/// What an SE line crossing cuts is divided at (`dialogueGlyphSlots`), and
/// the same frames in every view, so each lays the line alike (F-358:
/// 「위치는 같도록. 글로벌기준으로」).
class CutEdges {
  const CutEdges._(this._onTheTrack, this.origin);

  /// The edges of [cuts], a track's in their order, seen from [origin].
  ///
  /// 🔬Walked once a list of cuts and read off it from then on: a track's
  /// cuts are a frozen list, made anew at every write, and a view of a cut
  /// asks at every cut a scrub crosses.
  factory CutEdges.of(List<Cut> cuts, {int origin = 0}) => CutEdges._(
    _walked[cuts] ??= frozenList({
      for (final placed in cutSpansOfCuts(cuts)) ...[
        placed.startFrame,
        placed.endFrame,
      ],
    }),
    origin,
  );

  /// A view of no cuts.
  static const CutEdges none = CutEdges._([], 0);

  static final Expando<List<int>> _walked = Expando<List<int>>('CutEdges');

  /// The edges on the track's own frames, in order, each once.
  final List<int> _onTheTrack;

  /// The track's frame the view's frame 0 is.
  final int origin;

  /// The same edges in a view whose frame 0 is the track's frame [origin].
  CutEdges seenFrom(int origin) => CutEdges._(_onTheTrack, origin);

  /// The edges inside a block `[start, end)` of the view, each as how many
  /// frames into the block it stands — none at the block's own ends.
  List<int> within(int start, int end) {
    final from = start + origin;
    final to = end + origin;
    // The first edge past [from], halving: a film's track has thousands.
    var low = 0;
    var high = _onTheTrack.length;
    while (low < high) {
      final middle = (low + high) >> 1;
      if (_onTheTrack[middle] <= from) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    return [
      for (var at = low; at < _onTheTrack.length && _onTheTrack[at] < to; at += 1)
        _onTheTrack[at] - from,
    ];
  }

  /// By where the cuts stand: a cut renamed, or a row of it edited, writes
  /// the track's cuts anew and moves none of them, and a view that keeps
  /// what it drew by this draws nothing again for it.
  @override
  bool operator ==(Object other) =>
      other is CutEdges &&
      other.origin == origin &&
      listEquals(other._onTheTrack, _onTheTrack);

  @override
  int get hashCode =>
      Object.hash(origin, _onTheTrack.length, _onTheTrack.lastOrNull);
}
