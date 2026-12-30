import 'dart:math' as math;

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../../models/cut.dart';
import '../../models/cut_warm_extent.dart';
import '../../models/frame_id.dart';
import '../../models/layer_id.dart';
import '../cut_frame_composite_plan.dart' show debugCheckFilmRowsKept;
import 'cut_frame_composite_signature.dart';
import 'cut_frame_composite_spans.dart';
import 'still_stretches.dart';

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
/// bar draws what is known and learns the rest between frames. So a
/// stretch that shows nothing between two blocks turns ready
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

/// Learns on the first chunk of [cut]'s frames in `[start, end)` that is not
/// learned yet — the work [knownCompositeStructureSpansIn] leaves to its
/// asker — till it is whole, or [enough] says so first: at least one frame
/// of it, kept for the next learning to go on from.
///
/// 🚨A CHUNK IS NO ONE TURN'S WORK (card opening-a-cut-holds-the-ui-before-
/// the-band-starts): a learner of the app's says [enough] once its turn is
/// spent (`TurnOfWork`). ↩️It learned the 64 frames in one go — 🔬main PC,
/// profile, S5_BA cut 354 (37 rows) stood on for the first time,
/// 2026-12-19: as many stops of the event loop of 20–23 ms as it has chunks.
StructureLearning learnCompositeStructureIn(
  Cut cut, {
  required int start,
  required int end,
  bool Function() enough = _never,
}) => _tableOf(cut).learnOn(start, end, enough);

bool _never() => false;

/// What a learning came to ([learnCompositeStructureIn]).
enum StructureLearning {
  /// Every chunk there was learned already.
  nothingLeft,

  /// Some of a chunk's frames: nothing more is said of them yet.
  underWay,

  /// A chunk is whole, and said from now on.
  aChunk,
}

_StructureTable _tableOf(Cut cut, {Cut? before}) => _tables[cut] ??=
    _StructureTable(cut, carried: before == null ? null : _tables[before]);

/// How many frames the structure tables have resolved so far — the work a
/// span table exists to save, read by the tests that pin it.
@visibleForTesting
int get debugCompositeStructureFramesResolved => _framesResolved;

int _framesResolved = 0;

/// Frames per chunk learned.
const int _chunkFrames = 64;

int _noRevision(LayerId layerId, PictureId pictureId) => 0;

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

  /// The spans of each chunk learned in part, from its first frame on: the
  /// last ends where the learning goes on ([learnOn]).
  final Map<int, List<CutFrameCompositeSpan>> _begun = {};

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

  StructureLearning learnOn(int start, int end, bool Function() enough) {
    for (final index in _chunksIn(start, end)) {
      if (!_chunks.containsKey(index)) {
        return _learn(index, enough);
      }
    }
    return StructureLearning.nothingLeft;
  }

  CutFrameCompositeSignature _signatureAt(int frameIndex) =>
      computeCutFrameCompositeSignature(
        cut: cut,
        frameIndex: frameIndex,
        revisionOf: _noRevision,
      );

  StructureLearning _learn(int index, bool Function() enough) {
    final spans = _begun[index] ??= [];
    final to = math.min((index + 1) * _chunkFrames, _extent);
    final still = stillStretchesOf(cut.layers);
    var at = spans.lastOrNull?.endExclusive ?? index * _chunkFrames;
    do {
      // The frames that show what this one does, by its rows' own word: one
      // laid for them all.
      final end = math.min(still.endAt(at) ?? to, to);
      final signature = _signatureAt(at);
      assert(
        !debugCheckFilmRowsKept ||
            [
              for (var held = at + 1; held < end; held += 1) held,
            ].every((held) => _signatureAt(held) == signature),
        'frames $at to $end of ${cut.id} are said to show one thing '
        '(stillStretchesOf), and do not — a row moves by what it does not '
        'name',
      );
      joinCompositeSpan(
        spans,
        start: at,
        endExclusive: end,
        signature: signature,
      );
      _framesResolved += 1;
      at = end;
    } while (at < to && !enough());
    if (at < to) {
      return StructureLearning.underWay;
    }
    _chunks[index] = spans;
    _begun.remove(index);
    return StructureLearning.aChunk;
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
      joinCompositeSpan(
        spans,
        start: clippedFrom,
        endExclusive: clippedTo,
        signature: structure,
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
