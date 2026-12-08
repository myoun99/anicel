import 'package:flutter_test/flutter_test.dart';

import '../helpers/dart_sources.dart';

/// 🚨A BAND CARRIED ACROSS ROWS IS PLANNED AS A SPAN OF SEVERAL ROWS IS.
///
/// 🗣️F-660 (유저 2026-12-08): 「같은 선택상황에서 기준인 콘티행 잡고 위로
/// 이동하면 콘티행블록만 이동함. 분명 선택범위로 3블록 잡은건데도. 이런식의
/// 짜증나는 버그가 콘티패널에만 있다는것임」 — the conte panel's ride
/// (`ConteLineRide.hop`) carried a band of ONE row onto another seat and
/// refused one of several, while the timeline carried the same band whole
/// by `planMultiRowRangeMove`: the free rows riding the conte moved
/// nothing, and the conte's row went alone.
///
/// Both panels carry a band alike now (the conte panel ↔ timeline pin,
/// `a_band_carried_across_rows_answers_alike_on_both_panels_test`); this
/// holds every machine to it: one that lands a band's blocks on another
/// row (`LandingSwapsThem` — the landing that trades with what it lands
/// on) carries a band of several rows by the one planner of a span of
/// several rows.
void main() {
  test('every machine that carries a band across rows carries several '
      'rows by planMultiRowRangeMove', () {
    final alone = <String>[];
    for (final file in dartFilesUnder('lib/src/ui')) {
      if (_carriesOneRowAlone(file.readAsStringSync())) {
        alone.add(file.path);
      }
    }
    expect(alone, isEmpty);
  });

  test('the scan sees a machine that carries one row alone, and one that '
      'carries several', () {
    const one = '''
final plan = planDrawingRangeMove(
  source: source,
  target: landing,
  landing: LandingSwapsThem(bank),
);
''';
    const several = '''
$one
final rigid = planMultiRowRangeMove(orderedLayers: lines);
''';
    expect(
      [_carriesOneRowAlone(one), _carriesOneRowAlone(several)],
      [true, false],
    );
  });
}

/// Whether [source] lands a band's blocks on another row
/// (`LandingSwapsThem(`) with no plan for a band of several rows
/// (`planMultiRowRangeMove(`).
bool _carriesOneRowAlone(String source) =>
    source.contains('LandingSwapsThem(') &&
    !source.contains('planMultiRowRangeMove(');
