import 'dart:math' as math;

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../../models/cut.dart';
import '../../models/cut_warm_extent.dart';
import '../../models/frame_id.dart';
import '../../models/layer_id.dart';
import 'cut_frame_composite_signature.dart';
import 'cut_frame_composite_spans.dart';

/// What is KNOWN of [cut]'s frames in `[start, end)` as spans that each
/// composite to ONE tree, clipped to the range — named by their STRUCTURE:
/// the composite signature with every source revision read as 0. [learned]
/// is false where a stretch of the range has not been learned yet
/// ([learnCompositeStructureIn]); nothing is said of such a stretch, or it
/// is said as the cut [before] it said it (below).
///
/// Why structure and not the signature itself: a stroke moves revisions,
/// never where one picture ends and the next begins. Frames with the same
/// structure show the same cels, so they share one full signature too —
/// whoever needs that asks once per span, not once per frame.
///
/// ★Why this exists (I-22, measured 2026-09-26 on the device): the rulers
/// asked readiness PER FRAME, and zoomed out to ten minutes a window is
/// ~15,000 frames — 94% of a playback tick went to resolving those trees
/// one frame at a time. A held drawing is one span however long it holds,
/// and every frame past the cut's authored extent composes to nothing
/// ([cutAuthoredExtent]), so the tail is ONE span whatever its length —
/// known from the start, nothing laid.
///
/// Memoized per cut INSTANCE, held weakly (models are immutable — an edit
/// is a new cut, so the instance is the whole invalidation story), and
/// learned in chunks of [_chunkFrames] so the work costs about the frames
/// asked for, not the whole cut.
///
/// 🗣️ASKING LAYS NO TREE (opening-a-cut-holds-the-ui-before-the-band-starts
/// -Q1 = later, 유저 2026-12-18). The ready bars asked in their paint, and
/// a cut stood on for the first time learned every chunk of the window
/// there: 18% of that frame (main PC, profile, S5_BA cuts 352 · 353 · 354,
/// first stands of 125–149 ms). Learning is the asker's to put off now: a
/// bar draws what is known and learns the rest a chunk at a time between
/// frames. So a stretch that shows nothing between two blocks turns ready
/// a few frames late on a cut's first stand. ↩️Every ask learned what it
/// asked about before it answered.
///
/// [before]: the cut this one was before an edit — the same cut's id, the
/// instance the asker last asked of. Its chunks stand for this one's until
/// this one learns its own, so an edit's bar keeps the spans it had
/// rather than going out and back on (the same -Q1: 「새로 알 때까지 앞의
/// 띠를 그대로」). They are read once, as this cut's table is made.
({List<CutFrameCompositeSpan> spans, bool learned})
knownCompositeStructureSpansIn(
  Cut cut, {
  required int start,
  required int end,
  Cut? before,
}) => _tableOf(cut, before: before).knownIn(start, end);

/// Learns ONE chunk of [cut]'s frames in `[start, end)` that was not learned
/// yet — the work [knownCompositeStructureSpansIn] leaves to its asker.
/// False when every chunk there is learned already.
bool learnCompositeStructureIn(
  Cut cut, {
  required int start,
  required int end,
}) => _tableOf(cut).learnOneIn(start, end);

_StructureTable _tableOf(Cut cut, {Cut? before}) => _tables[cut] ??=
    _StructureTable(cut, carried: before == null ? null : _tables[before]);

/// How many frames the structure tables have resolved so far — the work a
/// span table exists to save, read by the tests that pin it.
@visibleForTesting
int get debugCompositeStructureFramesResolved => _framesResolved;

int _framesResolved = 0;

/// Frames per chunk learned.
const int _chunkFrames = 64;

int _noRevision(LayerId layerId, FrameId frameId) => 0;

final Expando<_StructureTable> _tables = Expando<_StructureTable>(
  'compositeStructureSpans',
);

class _StructureTable {
  _StructureTable(this.cut, {_StructureTable? carried})
    : _extent = cutAuthoredExtent(cut),
      _carried = carried?._known ?? const {} {
    assert(
      computeCutFrameCompositeSignature(
        cut: cut,
        frameIndex: _extent,
        revisionOf: _noRevision,
      ).nodes.isEmpty,
      'past the authored extent every frame must compose to nothing — a row '
      'that paints without a covering block breaks the one-span tail',
    );
  }

  final Cut cut;

  /// Where the cut's drawings end: from here on every frame is [_nothing].
  final int _extent;

  /// The chunks this cut has learned.
  final Map<int, List<CutFrameCompositeSpan>> _chunks = {};

  /// The chunks of the cut it was before an edit — what is said of a chunk
  /// till this one learns it ([knownCompositeStructureSpansIn]'s `before`).
  final Map<int, List<CutFrameCompositeSpan>> _carried;

  /// What this table says of each chunk it says anything of: learned, or
  /// carried — what a cut after an edit carries in turn.
  Map<int, List<CutFrameCompositeSpan>> get _known => {
    ..._carried,
    ..._chunks,
  };

  late final CutFrameCompositeSignature _nothing = CutFrameCompositeSignature(
    canvasSize: cut.canvasSize,
    nodes: const [],
  );

  /// The chunks of `[start, end)` that hold drawings — none past [_extent].
  Iterable<int> _chunksIn(int start, int end) sync* {
    final drawnEnd = math.min(end, _extent);
    for (
      var index = math.max(start, 0) ~/ _chunkFrames;
      index * _chunkFrames < drawnEnd;
      index += 1
    ) {
      yield index;
    }
  }

  bool learnOneIn(int start, int end) {
    for (final index in _chunksIn(start, end)) {
      if (!_chunks.containsKey(index)) {
        _chunks[index] = _learn(index);
        return true;
      }
    }
    return false;
  }

  List<CutFrameCompositeSpan> _learn(int index) {
    final from = index * _chunkFrames;
    final to = math.min(from + _chunkFrames, _extent);
    _framesResolved += to - from;
    return computeCutFrameCompositeSpans(
      cut: cut,
      frames: (startIndex: from, endIndexExclusive: to),
      revisionOf: _noRevision,
    );
  }

  ({List<CutFrameCompositeSpan> spans, bool learned}) knownIn(
    int start,
    int end,
  ) {
    final spans = <CutFrameCompositeSpan>[];
    // Joins [from, to) onto the last span when it continues it — a chunk
    // seam or the tail meeting a last stretch that already shows nothing.
    void add(int from, int to, CutFrameCompositeSignature structure) {
      final clippedFrom = math.max(from, start);
      final clippedTo = math.min(to, end);
      if (clippedFrom >= clippedTo) {
        return;
      }
      final last = spans.isEmpty ? null : spans.last;
      if (last != null &&
          last.endExclusive == clippedFrom &&
          last.signature == structure) {
        spans.last = CutFrameCompositeSpan(
          start: last.start,
          endExclusive: clippedTo,
          signature: structure,
        );
        return;
      }
      spans.add(
        CutFrameCompositeSpan(
          start: clippedFrom,
          endExclusive: clippedTo,
          signature: structure,
        ),
      );
    }

    var learned = true;
    for (final index in _chunksIn(start, end)) {
      final chunk = _chunks[index];
      if (chunk != null) {
        for (final span in chunk) {
          add(span.start, span.endExclusive, span.signature);
        }
        continue;
      }
      learned = false;
      // A carried chunk as the cut before the edit said it, kept to where
      // this one's drawings end and to the chunk's own frames.
      final chunkEnd = math.min((index + 1) * _chunkFrames, _extent);
      for (final span in _carried[index] ?? const <CutFrameCompositeSpan>[]) {
        add(
          math.max(span.start, index * _chunkFrames),
          math.min(span.endExclusive, chunkEnd),
          span.signature,
        );
      }
    }
    add(_extent, end, _nothing);
    return (spans: spans, learned: learned);
  }
}
