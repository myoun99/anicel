import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/range_snap.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/range_selections.dart';
import 'package:anicel/src/ui/session/row_spans.dart';
import '../../helpers/a_folder_made_by_hand.dart';

/// WHAT A ROW SPANS — the four reads every snap, gate and D40 verb asks of
/// a row before it selects anything: the folder band's aggregate runs, the
/// track row's authored span, the cut row's whole span, and the snap lane
/// each row kind offers.
///
/// They answered from the session itself until round 8's G3 cut, and
/// nothing named them directly — every pin was three layers up, through a
/// drag. These are the characterisation tests written BEFORE the move, so
/// the move has something to be judged against.
/// The two collaborators these cases actually read — named here so
/// `tool/mutation_run.dart` has a suite to run for each of them.
RowSpans rowSpansOf(EditorSessionManager session) => session.rowSpans;

RangeSelections rangeSelectionsOf(EditorSessionManager session) =>
    session.rangeSelections;

/// The block [lanes] name at [index]: the first lane that names one.
RangeBlock? blockOf(List<RangeBlockAt> lanes, int index) => [
  for (final lane in lanes) ?lane(index),
].firstOrNull;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  EditorSessionManager session() {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    return s;
  }

  test('R9 #1: a FOLDER row aggregates its members exposures; a row that '
      'owns its own blocks aggregates nothing', () {
    final s = session();
    s.createDrawingAtCurrentFrame();
    final memberId = s.activeLayer!.id;
    groupTheActiveRowIntoAFolder(s);
    final folder = s.layers.firstWhere(
      (layer) => layer.kind == LayerKind.folder,
    );

    final spans = rowSpansOf(s);
    expect(
      spans.aggregateRunsForRow(folder),
      isNotEmpty,
      reason: 'the band draws its members runs, so the snap reads them',
    );
    expect(
      spans.aggregateRunsForRow(s.layers.firstWhere((l) => l.id == memberId)),
      isEmpty,
      reason: 'const [] for every row that owns its own blocks',
    );
  });

  test('a SINGLE-CEL (image) row is named as one; a drawing row is not', () {
    final s = session();
    s.layerStack.addLayerOfKind(LayerKind.image);
    final image = s.layers.firstWhere((layer) => layer.kind == LayerKind.image);
    final drawing = s.layers.firstWhere(
      (layer) => layer.kind == LayerKind.animation,
    );

    expect(s.rowSpans.isSingleCelLayerId(image.id), isTrue);
    expect(s.rowSpans.isSingleCelLayerId(drawing.id), isFalse);
  });

  test('D40: the cut row spans the first cut start through the last cut end',
      () {
    final s = session();
    final span = s.rowSpans.trackCutSpan(s.selectedTrackId);

    expect(span, isNotNull);
    expect(span!.startFrame, 0);
    expect(span.endFrameExclusive, s.requireActiveCut.duration);

    s.cutVerbs.createCut();
    expect(
      s.rowSpans.trackCutSpan(s.selectedTrackId)!.endFrameExclusive,
      greaterThan(span.endFrameExclusive),
      reason: 'a second cut lengthens the span; the start is still the first',
    );
  });

  test('D40: an EMPTY track row has no authored span, and a cut-owned row '
      'is no track row at all', () {
    final s = session();
    final emptySe = s.activeTrack.seLayers.first;

    expect(s.rowSpans.trackRowAuthoredSpan(emptySe.id), isNull);
    expect(s.rowSpans.trackRowAuthoredSpan(s.activeLayerId!), isNull);
  });

  test('the snap lane a row offers: the cut row snaps to cut blocks, and a '
      'LANE row to nothing — lane keys are POINTS, not blocks', () {
    final s = session();
    final axis = s.trackFrameAxis();

    expect(
      s.rowSpans.trackRowSnapLanes(TrackRowAddress(s.selectedTrackId), axis),
      isNotEmpty,
    );
    expect(
      s.rowSpans.trackRowSnapLanes(
        LaneRowAddress(s.activeLayerId!, 'position'),
        axis,
      ),
      isEmpty,
    );
  });

  test('D40: the standing row selects its WHOLE authored span, and the gate '
      'answers true exactly where that would select something', () {
    final s = session();
    s.createDrawingAtCurrentFrame();
    final rowId = s.activeLayerId!;

    final ranges = rangeSelectionsOf(s);
    expect(ranges.canSelectRowSpanForCurrentRow, isTrue);
    ranges.selectRowSpanForCurrentRow();

    final selection = s.frameRangeSelection.value;
    expect(selection, isNotNull);
    expect(selection!.layerId, rowId);
    expect(selection.startIndex, 0);
    expect(selection.lengthFrames, greaterThan(0));
  });

  // ── carried from the cut/track lane's own characterisation file ──────
  //
  // 🚨Both G3 lanes pinned this same subject before moving it (2026-09-07).
  // `RowSpans` kept the name, so its file keeps the cases the other one
  // had and this one lacked: the empty axis, an authored S row, the block
  // bounds a snap lane actually returns, and the global-frame read.

  test('a track with NO cuts on the axis has no cut span at all', () {
    final s = session();

    expect(s.rowSpans.trackCutSpan(const TrackId('no-such-track')), isNull);
  });

  test('an S row spans its first authored block through its last', () {
    final s = session();
    final se = s.activeTrack.seLayers.first;
    s.selectLayer(se.id);
    s.selectFrameIndex(2);
    s.seEntries.createSeEntryAtCurrentFrame(name: 'boom', lengthFrames: 3);

    final span = s.rowSpans.trackRowAuthoredSpan(se.id);
    expect(span, isNotNull);
    expect(span!.startFrame, 2);
    expect(span.endFrameExclusive, 5);
  });

  test('an id that is no row at all has no authored span', () {
    final s = session();

    expect(
      s.rowSpans.trackRowAuthoredSpan(const LayerId('not-a-row')),
      isNull,
    );
  });

  test('the CUT row snaps to WHOLE cut blocks, edge to edge', () {
    final s = session();
    s.cutVerbs.createCut();
    final trackId = s.selectedTrackId;
    final axis = s.projectSettings.axisForTrack(trackId);

    final lanes = s.rowSpans.trackRowSnapLanes(TrackRowAddress(trackId), axis);
    final first = axis.entries.first;
    final block = blockOf(lanes, first.startFrame);
    expect(block, isNotNull);
    expect(block!.startIndex, first.startFrame);
    expect(block.endIndexExclusive, first.endFrame);
  });

  test('an S row snaps to its own exposure blocks, on its OWN track', () {
    final s = session();
    final se = s.activeTrack.seLayers.first;
    s.selectLayer(se.id);
    s.selectFrameIndex(2);
    s.seEntries.createSeEntryAtCurrentFrame(name: 'boom', lengthFrames: 3);

    final lanes = s.rowSpans.trackRowSnapLanes(
      LayerRowAddress(se.id),
      s.projectSettings.axisForTrack(s.selectedTrackId),
    );
    final block = blockOf(lanes, 3);
    expect(block, isNotNull);
    expect(block!.startIndex, 2);
    expect(block.endIndexExclusive, 5);
    expect(
      blockOf(lanes, 20),
      isNull,
      reason: 'past the authored block there is none',
    );
  });

  test('a cut local frame reads back as its GLOBAL frame on the track axis',
      () {
    final s = session();
    s.cutVerbs.createCut();
    final track = s.repository.requireProject().tracks.single;
    final second = track.cuts[1].id;
    final start = s.projectSettings
        .axisForTrack(track.id)
        .entryFor(second)!
        .startFrame;

    expect(s.rowSpans.trackGlobalFrameOf(second, 2), start + 2);
  });
}
