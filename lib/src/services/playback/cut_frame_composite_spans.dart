import '../../models/cut.dart';
import 'cut_frame_composite_signature.dart';

/// A run of consecutive frames whose composited picture is one picture.
///
/// Every frame in `[start, endExclusive)` computes the SAME
/// [CutFrameCompositeSignature], so one composite image serves the whole
/// run — this is the unit the composite cache actually stores (today it
/// stores per-frame keys that all point at one deduplicated image; the
/// span makes that identity first-class).
class CutFrameCompositeSpan {
  const CutFrameCompositeSpan({
    required this.start,
    required this.endExclusive,
    required this.signature,
  }) : assert(endExclusive > start);

  /// First frame of the run (inclusive).
  final int start;

  /// One past the last frame of the run.
  final int endExclusive;

  /// The one identity every frame in the run shares. A run past the
  /// authored content has EMPTY [CutFrameCompositeSignature.nodes] — there
  /// is nothing to compose, which readers like the readiness bar treat as
  /// "nothing to prepare = ready by definition".
  final CutFrameCompositeSignature signature;

  int get length => endExclusive - start;

  bool contains(int frameIndex) =>
      frameIndex >= start && frameIndex < endExclusive;

  @override
  String toString() =>
      'CutFrameCompositeSpan([$start, $endExclusive), $signature)';
}

/// Cuts [frames] into maximal runs of frames that share one composite
/// signature.
///
/// ★Spans are DISCOVERED by signature comparison, never claimed from
/// track keyframes: a `PropertyTrack.keys` union would be a second
/// implementation of "what does this frame show" and would silently
/// diverge from the pose/exposure resolution the signature already rides
/// ([computeCutFrameCompositeSignature] and the compose loop share one
/// visit by construction — this function inherits that agreement for
/// free).
///
/// Pure and unmemoized on purpose: the caller owns the invalidation
/// signal, so the caller owns the memo. ⚠️Consumers that ask per cell
/// (the storyboard asks across 1500 cuts) MUST memoize the returned
/// table rather than calling this in a paint path.
///
/// [frames] is the caller's law for which frames the cut spans —
/// this function deliberately does not derive them from the cut's
/// contents, because cut length is unrelated to what material it holds.
List<CutFrameCompositeSpan> computeCutFrameCompositeSpans({
  required Cut cut,
  required ({int startIndex, int endIndexExclusive}) frames,
  required BrushFrameRevisionResolver revisionOf,
}) => spansBySignature(
  frames,
  (frameIndex) => computeCutFrameCompositeSignature(
    cut: cut,
    frameIndex: frameIndex,
    revisionOf: revisionOf,
  ),
);

/// [frames] cut into maximal runs of frames that share the one signature
/// [signatureAt] says of each: a cut's ([computeCutFrameCompositeSpans]),
/// or of a picture drawn apart from it.
List<CutFrameCompositeSpan> spansBySignature(
  ({int startIndex, int endIndexExclusive}) frames,
  CutFrameCompositeSignature Function(int frameIndex) signatureAt,
) {
  final spans = <CutFrameCompositeSpan>[];
  for (
    var frameIndex = frames.startIndex;
    frameIndex < frames.endIndexExclusive;
    frameIndex++
  ) {
    joinCompositeSpan(
      spans,
      start: frameIndex,
      endExclusive: frameIndex + 1,
      signature: signatureAt(frameIndex),
    );
  }
  return spans;
}

/// `[start, endExclusive)`, whose frames share [signature], put after
/// [spans] — one with the last where it goes on from it: the maximal runs
/// [computeCutFrameCompositeSpans] cuts, and a table of them keeps whatever
/// pieces it was told in (`knownCompositeStructureSpansIn`).
void joinCompositeSpan(
  List<CutFrameCompositeSpan> spans, {
  required int start,
  required int endExclusive,
  required CutFrameCompositeSignature signature,
}) {
  final last = spans.lastOrNull;
  final goesOn =
      last != null &&
      last.endExclusive == start &&
      last.signature == signature;
  if (goesOn) {
    spans.removeLast();
  }
  spans.add(
    CutFrameCompositeSpan(
      start: goesOn ? last.start : start,
      endExclusive: endExclusive,
      signature: goesOn ? last.signature : signature,
    ),
  );
}
