import 'package:flutter/foundation.dart';

import '../../models/frame.dart' show InbetweenMark;
import '../../models/key_mark.dart' show KeyMark;
import '../../models/layer_kind.dart';

/// What the flip HUD DRAWS — a read-only snapshot of the rows the timeline
/// is showing, taken after a flip step has landed.
///
/// The HUD never computes movement. The gesture emits the same action ids
/// the arrow keys do, the session decides where that lands, and the HUD
/// asks for a fresh snapshot and redraws. That is what keeps it a display:
/// change the navigation rules (R10 made property rows landable) and the
/// HUD follows without knowing it happened.

/// One stretch of CONTENT on a row: a drawing block, a key, an SE span.
///
/// Emptiness is deliberately NOT a run — the app's timeline model does not
/// author empty entries either ("Emptiness is NOT a timeline entry"), so a
/// gap here is the absence of a run, exactly as it is there.
@immutable
class FlipHudRun {
  const FlipHudRun({
    required this.startIndex,
    required this.length,
    this.label = '',
    this.headMark,
    this.keyMark,
  }) : assert(length >= 1, 'A run covers at least one frame.');

  final int startIndex;
  final int length;

  /// The cel name printed in the block. Empty wears the in-between mark.
  final String label;

  /// The head mark of the drawing the block shows (I-185) — the ring
  /// around [label], or the mark an unnamed one wears in its place.
  final InbetweenMark? headMark;

  /// A property key rather than a picture: the mark its lane draws it with
  /// (I-89 ②), instead of a paper body. Null on a picture's run.
  ///
  /// ↩️An `isKey` flag beside a `holdKey` one, which could only say diamond
  /// or square — and could say "a hold that is no key".
  final KeyMark? keyMark;

  bool get isKey => keyMark != null;

  int get endIndexExclusive => startIndex + length;

  bool covers(int frameIndex) =>
      frameIndex >= startIndex && frameIndex < endIndexExclusive;
}

/// One row of the HUD — a layer row or one of its property lanes, named
/// and ordered exactly as the timeline stacks them.
@immutable
class FlipHudRow {
  const FlipHudRow({
    required this.name,
    required this.kind,
    required this.runs,
    this.isLane = false,
    this.isGroupHeader = false,
    this.holdsDrawings = true,
    this.showsKindIcon = true,
    this.keyLineStretches,
  });

  final String name;

  /// Where the line between its keys runs, as its row in the panel says
  /// (`PropertyLaneRow.keyLineStretches` — the camera row's moves), or null
  /// where it runs from its first key to its last.
  final List<({int first, int last})>? keyLineStretches;

  /// Drives the rail's kind icon — the same [LayerKind] the rails read.
  final LayerKind kind;

  /// Whether the rail draws that icon. A property lane carries its
  /// property's name, not its owner's kind, and a TRACK row is not a
  /// layer at all; neither should be stamped with a layer glyph the
  /// timeline has never drawn on them.
  final bool showsKindIcon;

  /// Content runs in frame order, non-overlapping.
  final List<FlipHudRun> runs;

  final bool isLane;

  /// Whether this lane heads a group — its keys are unions, drawn at a
  /// union's size as the panels draw them (`PropertyLaneRow.isGroupHeader`).
  final bool isGroupHeader;

  /// Whether an uncovered cell on this row prints the timesheet `X`. The
  /// cells painter's own rule: only rows that hold drawings do.
  final bool holdsDrawings;

  FlipHudRun? runAt(int frameIndex) {
    for (final run in runs) {
      if (run.covers(frameIndex)) {
        return run;
      }
    }
    return null;
  }

  /// The FIRST cell of an empty stretch — where the `X` goes.
  bool emptyRunStartsAt(int frameIndex) =>
      runAt(frameIndex) == null &&
      (frameIndex == 0 || runAt(frameIndex - 1) != null);
}

/// What the strip down the rows stacks, and which of them is stood on.
typedef FlipHudStack = ({List<FlipHudRow> rows, int rowIndex});

@immutable
class FlipHudSnapshot {
  const FlipHudSnapshot({
    required this.rows,
    required this.rowIndex,
    required this.frameIndex,
    required this.frameCount,
    this.inside,
    this.playbackFrameCount,
    this.countsTrackFrames = false,
  });

  /// Whether [frameIndex] and the runs count the TRACK's frames — the
  /// storyboard's rows, or the track a gap stands on — rather than the
  /// active cut's own. A row that draws this snapshot follows the playhead
  /// channel that counts the same way ([PlayheadCursors]).
  final bool countsTrackFrames;

  static const FlipHudSnapshot empty = FlipHudSnapshot(
    rows: <FlipHudRow>[],
    rowIndex: 0,
    frameIndex: 0,
    frameCount: 0,
  );

  /// Where the CUT ends, when the axis reaches past it. The timeline's
  /// frame axis is endless — the flip can stand in the runway beyond the
  /// last frame — and out there its cells carry no timesheet X, so the
  /// window's do not either. Null means the whole axis plays.
  final int? playbackFrameCount;

  /// This, with the layers of the cel stood on ([inside]).
  FlipHudSnapshot withInside(FlipHudStack? inside) => FlipHudSnapshot(
    rows: rows,
    rowIndex: rowIndex,
    frameIndex: frameIndex,
    frameCount: frameCount,
    inside: inside,
    playbackFrameCount: playbackFrameCount,
    countsTrackFrames: countsTrackFrames,
  );

  /// Whether [frameIndex] sits past the cut's last frame.
  bool outsidePlayback(int frameIndex) {
    final playback = playbackFrameCount;
    return playback != null && frameIndex >= playback;
  }

  /// The displayed rows, in the timeline's own order — filtered, folded
  /// and section-hidden exactly as they are on screen.
  final List<FlipHudRow> rows;

  /// Which row the flip is standing on.
  final int rowIndex;

  /// The layers of the cel stood on as the layer panel lists them, and the
  /// one stood on among them — what the extra finger walks (F-769). Null
  /// where no cel a hand draws on is stood on, and along the frames, where
  /// nobody looks at them.
  final FlipHudStack? inside;

  /// What the row axis walks: the rows — or, [fine], the layers [inside] the
  /// cel, and where there are none the row stood on alone: nothing is walked.
  FlipHudStack stack({required bool fine}) => !fine
      ? (rows: rows, rowIndex: rowIndex)
      : inside ?? (rows: [?currentRow], rowIndex: 0);

  final int frameIndex;
  final int frameCount;

  bool get isEmpty => rows.isEmpty || frameCount <= 0;

  FlipHudRow? get currentRow =>
      rowIndex >= 0 && rowIndex < rows.length ? rows[rowIndex] : null;

  /// THE haptic subject: the run under the cursor, as an identity that
  /// changes when — and only when — the picture does.
  ///
  /// One definition serves both axes. Stepping along the frame axis moves
  /// off a block onto another; stepping along the row axis lands on a
  /// different row's run, and among a cel's layers ([inside]) on another
  /// picture of it. Empty space and a clamped end both answer null
  /// or the same value, which is why "tick when this changes" needs no
  /// per-case rules. Where nothing is inside, the row and the run say it all.
  String? get contentKey {
    final row = currentRow;
    final run = row?.runAt(frameIndex);
    if (run == null) {
      return null;
    }
    final onRow = '$rowIndex:${run.startIndex}';
    final among = inside;
    return among == null ? onRow : '$onRow:${among.rowIndex}';
  }
}

/// One column of the HUD strip.
@immutable
class FlipHudSlot {
  const FlipHudSlot({required this.startIndex, required this.frames, this.run});

  final int startIndex;

  /// How many frames this column stands for — 1 on the frame axis, the
  /// run's length (or 1, for an uncovered frame) on the block axis.
  final int frames;

  final FlipHudRun? run;

  bool get filled => run != null;

  bool covers(int frameIndex) =>
      frameIndex >= startIndex && frameIndex < startIndex + frames;
}

/// The BLOCK axis: one column per content run, one column per uncovered
/// frame, every column the same width.
///
/// Giving each empty frame its own column is what lets the block axis stay
/// honest without changing navigation. A flip jumps from block to block, so
/// the empty columns are travelled over rather than landed on — except at a
/// cut's head and tail, where the app already walks one frame at a time and
/// the columns are exactly the steps it takes.
List<FlipHudSlot> flipHudBlockSlots(FlipHudRow row, int frameCount) {
  final slots = <FlipHudSlot>[];
  var frame = 0;
  while (frame < frameCount) {
    final run = row.runAt(frame);
    if (run == null) {
      slots.add(FlipHudSlot(startIndex: frame, frames: 1));
      frame += 1;
      continue;
    }
    slots.add(
      FlipHudSlot(startIndex: run.startIndex, frames: run.length, run: run),
    );
    frame = run.endIndexExclusive;
  }
  return slots;
}

/// The FRAME axis: one column per frame. A run's columns all carry it, so
/// the painter can span one body across a block and still know where the
/// block starts.
List<FlipHudSlot> flipHudFrameSlots(FlipHudRow row, int frameCount) => [
  for (var frame = 0; frame < frameCount; frame += 1)
    FlipHudSlot(startIndex: frame, frames: 1, run: row.runAt(frame)),
];

/// The first column the painter must actually VISIT, given the first one
/// that is visible.
///
/// Only a run's HEAD column paints its body — the head spans the whole
/// run in one piece, the way a timeline block does. So culling to the
/// visible window has to keep the head: a forty-frame block scrolled to
/// its middle would otherwise have nothing left to draw it, and the
/// window would show bare grid where a block plainly is.
int flipHudFirstPaintedIndex(List<FlipHudSlot> slots, int firstVisible) {
  if (slots.isEmpty) {
    return 0;
  }
  var index = firstVisible.clamp(0, slots.length - 1);
  final covering = slots[index].run;
  if (covering == null) {
    return index;
  }
  while (index > 0 && slots[index - 1].run == covering) {
    index -= 1;
  }
  return index;
}

/// Which column holds [frameIndex]; 0 when the list is empty.
int flipHudSlotIndexAt(List<FlipHudSlot> slots, int frameIndex) {
  for (var index = slots.length - 1; index >= 0; index -= 1) {
    if (frameIndex >= slots[index].startIndex) {
      return index;
    }
  }
  return 0;
}
