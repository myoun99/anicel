import 'package:flutter_test/flutter_test.dart';

import '../helpers/dart_sources.dart';
import '../helpers/source_ledger.dart';

/// 🚨A LAW'S MATERIAL IS USED WHERE THE LAW IS — a file that uses a block
/// lane's raw material outside the file that defines it is in the ledger,
/// with what it builds from it.
///
/// Card copies-caught-the-professional-way ② (유저 2026-12-04 「사본같은건
/// 프로들방식대로 잡고」): 「what a row's blocks are」 was answered by the cut
/// rows' `_blockLanesOf` (exposures · instruction events · folder runs) and
/// by the track rows' `RowSpans.trackRowSnapLane` in other words (card
/// conte-band-pixel-verbs-and-attach-snap), and the copy ratchet, which
/// sees text, saw neither. A second assembly of a law has to take the law's
/// materials in hand, so the materials' users are where it shows; a new one
/// goes red until it says, here, what it builds.
///
/// 🔬RECALL, measured before this was written: on 1a6c6738f (before the
/// conte band fix) `row_spans.dart` takes `exposureBlockAt` outside its
/// file — the track rows' assembly beside the cut rows' one.
/// ⚠️A copy that re-derives a material instead of calling it is not seen
/// by the call — `trackRowMaterialBlocks`' span branch reads the covering
/// event itself where `instructionBlockAt` takes the union — it shows only
/// because its file is listed for another material (③ is for that).
///
/// A use is a call or a tear-off by name; imports and comments are cut
/// off. 3의 규칙 (CLAUDE.md 절대명령 1): a user listed here is a candidate,
/// not a verdict — a copy found goes to its area's card (⚠️ in the entry).
void main() {
  test('every use of a law material outside its file is in the ledger, at '
      'its count', () {
    final found = <String, int>{};
    final hits = <String, List<String>>{};
    for (final file in dartFilesUnder('lib')) {
      final path = libPath(file);
      final uses = _uses(path, file.readAsStringSync());
      if (uses.isEmpty) continue;
      found[path] = uses.length;
      hits[path] = uses;
    }
    expectCountsMatchLedger(
      found,
      {for (final MapEntry(:key, :value) in _users.entries) key: value.$1},
      grew:
          'a file takes a block lane\'s raw material in hand — ask the law '
          'that assembles it (snapSpanToRowsBlocks, standingUnitOnRow, '
          'RowSpans.trackRowSnapLane …), or put it in the ledger with what '
          'it builds that the law does not',
      paidOff: 'these use less now — lower their count, or take them off',
      hits: hits,
    );
  });

  test('every ledger entry says what it builds', () {
    expectEveryEntrySaysWhy({
      for (final MapEntry(:key, :value) in _users.entries) key: value.$2,
    });
  });

  test('every material is still defined in its file', () {
    final paths = {
      for (final file in dartFilesUnder('lib')) libPath(file): file,
    };
    for (final MapEntry(key: name, value: home) in _materials.entries) {
      final source = paths[home]?.readAsStringSync() ?? '';
      expect(
        RegExp(
          r'^\s*(?!return\b)[\w<>?, ]+\s' + name + r'\(',
          multiLine: true,
        ).hasMatch(codeOfLines(source)),
        isTrue,
        reason: '$name is not defined in $home any more',
      );
    }
  });

  test('the scan sees a use, and not an import, a comment or its own file', () {
    const planted = '''
import 'x.dart' show exposureBlockAt,
    conteRowPieces;
final a = exposureBlockAt(layer, 3);
final lanes = [axis.cutBlockAt];
// ↩️It called snapSpanToBlocks( here.
final b = exposureBlockAtLater(layer);
''';
    expect(_uses('lib/planted.dart', planted), [
      '3: exposureBlockAt',
      '4: cutBlockAt',
    ]);
    expect(
      _uses('lib/src/models/timeline_frame_range.dart', planted),
      ['4: cutBlockAt'],
    );
  });
}

/// The raw materials of the block lane laws, each with the file that
/// defines it: the lanes a row's blocks are read from, the shared snap and
/// standing rules, and the conte row's pieces on a track.
const _materials = {
  'exposureBlockAt': 'lib/src/models/timeline_frame_range.dart',
  'instructionBlockAt': 'lib/src/models/timeline_frame_range.dart',
  'aggregateRunBlockAt': 'lib/src/models/timeline_frame_range.dart',
  'conteRowBlockAt': 'lib/src/ui/storyboard_layer_policy.dart',
  'conteRowPieces': 'lib/src/ui/storyboard_layer_policy.dart',
  'trackRowMaterialBlocks': 'lib/src/ui/session/row_spans.dart',
  'snapSpanToBlocks': 'lib/src/models/range_snap.dart',
  'standingUnitAt': 'lib/src/models/range_snap.dart',
  'cutBlockAt': 'lib/src/models/track_frame_axis.dart',
};

final _use = RegExp(r'\b(' + _materials.keys.join('|') + r')\b');

/// An import or export directive, to its `;`.
final _directive = RegExp(r'^(?:import|export)\s[^;]*;', multiLine: true);

/// `line: material` for each use in [source] of a material [path] does not
/// define — directives blanked and comments cut off ([codeOfLines]), the
/// line numbers kept.
List<String> _uses(String path, String source) {
  final code = codeOfLines(source).replaceAllMapped(
    _directive,
    (match) => match[0]!.replaceAll(RegExp(r'[^\n]'), ' '),
  );
  final lines = code.split('\n');
  return [
    for (var i = 0; i < lines.length; i++)
      for (final match in _use.allMatches(lines[i]))
        if (_materials[match[1]] != path) '${i + 1}: ${match[1]}',
  ];
}

/// Who uses a material outside its file, how many times, and what it builds.
const _users = <String, (int, String)>{
  'lib/src/models/timeline_frame_range.dart': (
    2,
    'the CUT rows\' snap and standing unit: hands _blockLanesOf (exposures, '
        'instruction events, folder runs) to the shared snap and standing '
        'rules',
  ),
  'lib/src/models/track_frame_axis.dart': (
    1,
    'the cut row on the track snaps a sweep to whole cuts through the '
        'shared snap rule',
  ),
  'lib/src/ui/session/drags/conte_line_ride.dart': (
    2,
    'a conte line drag cuts the track band into each cut\'s conte pieces',
  ),
  'lib/src/ui/session/drags/picture_trades.dart': (
    1,
    'a picture trade walks the track band\'s conte pieces',
  ),
  'lib/src/ui/session/range_selections.dart': (
    3,
    'a track band\'s sweep and hold snap through the shared rule over '
        'RowSpans.trackRowSnapLane\'s lanes; a band\'s conte row pieces',
  ),
  'lib/src/ui/session/row_spans.dart': (
    3,
    '⚠️trackRowSnapLane assembles a TRACK row\'s lanes (cuts, conte panels, '
        'material exposures) while _blockLanesOf assembles a cut row\'s — two '
        'answers to 「what a row\'s blocks are」 (card '
        'conte-band-pixel-verbs-and-attach-snap); and its span branch reads '
        'the covering event where instructionBlockAt takes the union (card '
        'a-track-row-s-blocks-are-assembled-twice)',
  ),
  'lib/src/ui/session/track_axis_walk.dart': (
    1,
    'the storyboard\'s column step walks the track cut by cut',
  ),
  'lib/src/ui/storyboard/storyboard_standing.dart': (
    4,
    '⚠️the storyboard\'s standing unit assembles a track row\'s lane itself '
        '— the conte row from trackConteRowShown, where '
        'RowSpans.trackRowSnapLane takes conteRowBlockAt — a second answer '
        'to one row\'s blocks (card '
        'a-track-row-s-blocks-are-assembled-twice)',
  ),
  'lib/src/ui/storyboard_layer_policy.dart': (
    1,
    'a conte row\'s panel on the track is its cut layer\'s exposure block, '
        'held inside its cut',
  ),
};
