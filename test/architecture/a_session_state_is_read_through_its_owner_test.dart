import 'package:flutter_test/flutter_test.dart';

import '../helpers/dart_sources.dart';
import '../helpers/source_ledger.dart';

/// 🚨A SESSION STATE IS ASKED OF ITS OWNER — a file outside the owner that
/// reads the state's `.value` itself is in the ledger, with what it asks.
///
/// Card copies-caught-the-professional-way ① (유저 2026-12-04 「사본같은건
/// 프로들방식대로 잡고」): the copy ratchet (one_algorithm_one_place_test)
/// sees text — forty tokens alike. Two answers to one question in different
/// words pass it: 「which cells does the band hold」 was answered by
/// `RangeSelections.cellBandRows` over both axes and by `PixelVerbs` over
/// the cut's band alone (card conte-band-pixel-verbs-and-attach-snap).
/// A second answer to a question about a state has to read that state, so
/// the state's readers are where it shows: a new one goes red until it
/// says, here, what it asks that the owner does not answer.
///
/// 🔬RECALL, measured before this was written: on 1a6c6738f (before the
/// conte band fix) the census lists `pixel_verbs.dart`; on cf836d1b2^
/// (before I-73-cross-cut-sweep ② moved the band verbs onto
/// `cellBandRows`) it lists three of the six files that fix changed —
/// block_naming, cell_verbs and the session — and not exposure_verbs,
/// layer_marks or storyboard_cursor, which asked the owner's own cut-only
/// answers. ⚠️So this sees a copy that reads the state; one that asks an
/// owner's method in a narrower sense than another is not seen here.
///
/// ⚖️READS, NOT WRITES: a write is the selection changing, which goes
/// through its own door (a_tap_lets_every_selection_go_through_one_door).
/// ⚠️A read through an alias (`final s = session.frameRangeSelection;`
/// then `s.value`) is not seen — no file does that today.
///
/// 3의 규칙 (CLAUDE.md 절대명령 1): a reader listed here is a candidate, not
/// a verdict — whether two answers are one is read, and a copy found goes
/// to its area's card (⚠️ in the entry), not fixed by this test.
void main() {
  test('every reader of a session state outside its owner is in the ledger, '
      'at its count', () {
    final found = <String, int>{};
    final hits = <String, List<int>>{};
    for (final file in dartFilesUnder('lib')) {
      final path = libPath(file);
      if (_owners.contains(path)) continue;
      final lines = _reads(file.readAsStringSync());
      if (lines.isEmpty) continue;
      found[path] = lines.length;
      hits[path] = lines;
    }
    expectCountsMatchLedger(
      found,
      {for (final MapEntry(:key, :value) in _readers.entries) key: value.$1},
      grew:
          'a file reads a session state itself — ask its owner '
          '(RangeSelections: onTrack, cellBandRows, cellBandIsLive, '
          'holdBand …), or put it in the ledger with what it asks that the '
          'owner does not answer',
      paidOff: 'these read less now — lower their count, or take them off',
      hits: hits,
    );
  });

  test('every ledger entry says what it asks', () {
    expectEveryEntrySaysWhy({
      for (final MapEntry(:key, :value) in _readers.entries) key: value.$2,
    });
  });

  test('the owners are still where the ledger says', () {
    final paths = {for (final file in dartFilesUnder('lib')) libPath(file)};
    expect(_owners.difference(paths), isEmpty);
  });

  test('the scan sees a read, and not a write or a comment', () {
    const planted = '''
final a = _selection.frameRangeSelection.value;
if (session.trackFrameRangeSelection?.value != null) {}
_selection.laneRangeSelection.value = null;
_selection.frameRangeSelection.value ??= x;
if (laneRangeSelection.value == other) {}
// ↩️It read frameRangeSelection.value here.
final b = frameRangeSelectionTick.value;
''';
    expect(_reads(planted), [1, 2, 5]);
  });
}

/// The states asked of their owner: the three range selections, whose
/// questions — what the band holds, whether one is live, what it covers on
/// the track — `RangeSelections` answers.
final _read = RegExp(
  r'\b(?:frameRangeSelection|trackFrameRangeSelection|laneRangeSelection)'
  r'\??\.value\b(?!\s*(?:=(?!=)|\?\?=))',
);

/// The files the states' questions are answered in.
const _owners = {'lib/src/ui/session/range_selections.dart'};

/// The 1-based lines of [source] that read one of the states, comments cut
/// off ([codeOfLines]).
List<int> _reads(String source) {
  final lines = codeOfLines(source).split('\n');
  return [
    for (var i = 0; i < lines.length; i++)
      for (final _ in _read.allMatches(lines[i])) i + 1,
  ];
}

/// Who reads a state outside its owner, how many times, and what it asks.
const _readers = <String, (int, String)>{
  'lib/src/ui/editor_session_manager.dart': (
    4,
    'the notifiers\' home: publishes a lane band\'s cut-local window, asks '
        'whether a glued run\'s edge lies inside the cut band (the cut band '
        'alone, rightly: no row a track band holds takes a run edge — conte '
        'and S rows refuse one, RangeSelections._takesRunEdges, card '
        'a-grip-asks-the-cut-band-alone-whether-the-band-rides-it), and '
        'whether the band names rows a press would miss (cut band first, '
        'then cellBandIsLive)',
  ),
  'lib/src/ui/session/block_shift.dart': (
    4,
    'the shove\'s scope and axis: the track band\'s swept S rows in commit '
        'keys, else the cut band\'s rows; whether the shove aims at cut rows',
  ),
  'lib/src/ui/session/cell_instances.dart': (
    2,
    'whether the track band takes an add of track SE entries over its range',
  ),
  'lib/src/ui/session/cell_verbs.dart': (
    2,
    'hands both bands to Transitions.transitionStartsHeldBy — the transitions '
        'the band holds',
  ),
  'lib/src/ui/session/conte_words.dart': (
    3,
    'the words blocks the track band holds on its own track\'s words row — a '
        'row that is no layer, so none of the owner\'s blocks — and what a '
        'copy takes: those, none under a band over the conte row, whose '
        'panels bring their words, and with no band of either kind the block '
        'stood on',
  ),
  'lib/src/ui/session/cut_move_drag.dart': (
    1,
    'hands the track band to a cut move, which carries it with the cuts',
  ),
  'lib/src/ui/session/cut_placement.dart': (
    1,
    'a new cut\'s plan from the track band on the selected track: refused '
        'where it holds a cut',
  ),
  'lib/src/ui/session/drags/exposure_edge_drag.dart': (
    1,
    'whether an exposure grip acts on the cut band (UI-R17 #3) — the track '
        'band\'s half is _trackBandTheGripActsOn, through the owner\'s '
        'trackSelectionBlockStartsByLayer (card '
        'a-grip-asks-the-cut-band-alone-whether-the-band-rides-it)',
  ),
  'lib/src/ui/session/drags/frame_range_move_drag.dart': (
    4,
    'a band move begun on either axis, and the live span it carries while '
        'it runs',
  ),
  'lib/src/ui/session/frame_clipboard.dart': (
    4,
    'the clipboard\'s band — its rows, length and start — cut band first, '
        'else the track band\'s conte lines (conteLinePieces); and, as '
        'cell_verbs does, both bands to Transitions.transitionStartsHeldBy — '
        'the transition spans a copy of the band takes (F-715)',
  ),
  'lib/src/ui/session/frame_range_move_drag.dart': (
    1,
    'a run-edge drag\'s pattern bound by the band over its row (F-410) — '
        'the cut band alone, rightly: no row a track band holds takes a run '
        'edge (card a-grip-asks-the-cut-band-alone-whether-the-band-rides-it)',
  ),
  'lib/src/ui/session/lane_range_move_drag.dart': (
    1,
    'begins a lane band move from the lane band',
  ),
  'lib/src/ui/session/lane_verbs.dart': (
    8,
    'the lane verbs\' span (the lane band, or a cut band over one camera '
        'row), the group header\'s span, whether a lane band is live, and '
        'the lanes either band rides, and whether a cell band takes the press '
        'from the lane verbs (cellBandTakesThePressFromLanes — a question of '
        'its own, not the conte rail\'s cursor question)',
  ),

  'lib/src/ui/session/standing.dart': (
    1,
    'standing on a row lets a lane band on another layer go — the two '
        'bands it does not cover it asks their owner to let go '
        '(RangeSelections.letTheBandGoOff, card a-stand-outside-the-conte-'
        'band-keeps-it)',
  ),
  'lib/src/ui/session/storyboard_rows.dart': (
    2,
    'the storyboard\'s cut selection — the track band over the cut row — '
        'and clearing it',
  ),
  'lib/src/ui/session/transitions.dart': (
    2,
    'a transition span to create from either band on the active track',
  ),
  'lib/src/ui/timeline/timeline_frame_cursor_layer.dart': (
    3,
    'paints the cut band and the lane band — the listenables it is handed — '
        'and a block move\'s ends inside the cut band that follows the '
        'landing',
  ),
  'lib/src/ui/timeline/toolbar_panel_context.dart': (
    3,
    'whether a selection takes the press from the conte rail\'s cursor '
        '(_selectionTakesThePressFromTheCursor: a cell band, a track band or '
        'a lane range — a question of its own, not the lane verbs\'); '
        'whether the track band misses the standing row',
  ),
};
