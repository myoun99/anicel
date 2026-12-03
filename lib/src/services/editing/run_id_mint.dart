import '../../core/run_count.dart';
import '../../models/conte/conte_ink_keys.dart' show conteInkRowLayerId;
import '../../models/cut_id.dart';
import '../../models/frame_id.dart';
import '../../models/layer_id.dart';
import '../../models/timeline_id.dart';
import '../../models/track_id.dart';

/// A drawing id no other in this run has — for every project open in it
/// (I-7), and for a project being MADE before any session holds it (a
/// .tvpp becoming one: its session is born after its drawings are named).
///
/// ⚠️THE COUNT IS THE IDENTITY; the wall clock in here is decoration. Its
/// resolution on Windows is coarser than a tight mint loop, so two ids made
/// in the same tick differ only by the count — and equal frame ids are ONE
/// drawing. So nothing formats an id without advancing the count: a
/// formatter that read it without advancing (`nextFrameId`, until
/// 2026-09-26) left every caller to remember the increment first, and the
/// ones that forgot were an import's whole layer coming out as one drawing.
///
/// ONE count for the process rather than one per session: a session born
/// for a project that was named before it existed goes on counting past
/// every drawing already in it, instead of starting again from one.
///
/// ↩️The id IS the count now — a number, no wall clock, no row (12-03,
/// card a-drawing-is-three-objects-on-the-dart-heap): the row, the
/// microseconds and the count it was spelled with
/// (`ui-frame-{row}-{microseconds}-{count}`) were 43 characters a drawing.
/// What the clock
/// did — no two RUNS meet — an open does instead: the run counts past every
/// drawing a file holds as it reads it (`FrameId.read`, and the worker's
/// highest — `countedSoFar`). [layerId] names nothing any more; it is the
/// shape every mint a planner is handed has (`FrameId Function(LayerId)`),
/// which a test's mint answers by.
FrameId mintFrameId(LayerId layerId) => FrameId.minted();

/// A conte block's handwriting id (`ExposureMemo.inkId`) no other has — in
/// this run or any other.
///
/// ⛔NOT A COUNTED NUMBER, though it came from the drawings' mint until
/// they were counted (12-03): a handwriting id is kept as a plain string in
/// its block's memo, which no read counts past, so a number of one run
/// could come again in the next and two blocks would write on one paper.
/// It keeps the spelling it always had, the wall clock in it.
String mintConteInkId() =>
    'ui-frame-${conteInkRowLayerId.value}-${_nextInRun()}';

/// A cut id no other in this run has, from the same count.
///
/// 🚨AN ID FREE IN THE PROJECT IS NOT FREE IN THE SESSION. A cut that is
/// undone or deleted gives its id up while the session still holds what
/// was written under it — its envelope's and its timesheet's handwriting —
/// for the redo that hands the id back. A new cut that took the first
/// number the project had free took that handwriting too (card
/// `undone-paste-reuses-ids`, 2026-09-26). The same lesson made the
/// drawings' ids the run's ([mintFrameId]) and the conte's handwriting ids
/// (`StoryboardCursor.conteInkIdFor`).
CutId mintCutId() => CutId('cut-${_nextInRun()}');

/// A timeline id no other in this run has, from the same count (I-150).
TimelineId mintTimelineId() => TimelineId('timeline-${_nextInRun()}');

/// A track id no other in this run has, from the same count (I-150).
///
/// A new timeline's track is its own: a cel's picture is kept under its
/// track's id with the rest of its key, and so are the track's own SE rows
/// and transition row, which are named after it.
TrackId mintTrackId() => TrackId('track-${_nextInRun()}');

/// The count advanced, as the tail of an id: the wall clock, then the
/// run's count ([countInRun] — [mintFrameId]'s warning says which of the
/// two is the identity).
String _nextInRun() =>
    '${DateTime.now().microsecondsSinceEpoch}-${countInRun()}';
