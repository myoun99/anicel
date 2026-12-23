import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/pill_subject.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_conte_row.dart' show trackConteRowId;
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/working_panel.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timeline/timeline_double_tap.dart';
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart'
    show StoryboardToolbarPanelContext;
import 'package:anicel/src/ui/widgets/ellipsis_text.dart';

import '../../helpers/a_conte_with_words.dart';
import '../../helpers/storyboard_host.dart';

/// 🗣️유저 2026-12-14 (card the-memo-row-takes-selection-range-verbs): 「나중엔
/// 메모행도 선택범위관련 동작 작동하게하고싶음」. The words row (I-219) is a row of
/// its track's band — and what it holds is the words on the conte's panels, so
/// a verb takes the words there and leaves the panels, as a synced attach
/// row's takes its pictures (H101-Q1).
///
/// The conte is [aConteWithWords]'s.
const _other = TrackId('t2');
const _pixelsPerFrame = 20.0;

Finder _key(String value) => find.byKey(ValueKey<String>(value));

final _strip = _key('storyboard-conte-words-row-${wordsTrack.value}');
final _blockA = _key('storyboard-conte-words-a-0');
final _conteStrip = find.byWidgetPredicate(
  (widget) => switch (widget.key) {
    ValueKey<String>(:final value) => value.startsWith('storyboard-conte-row-'),
    _ => false,
  },
);
final _band = _key('storyboard-frame-range-selection');
Future<EditorSessionManager> _pump(
  WidgetTester tester, {
  List<Track> more = const [],
}) {
  TimelineDoubleTapGate.reset();
  return pumpStoryboardHost(
    tester,
    aConteWithWords(more),
    surface: const Size(1400, 1300),
    pixelsPerFrame: _pixelsPerFrame,
  );
}

/// The middle of frame [frame] on the words row's line, or on [row]'s.
Offset _at(WidgetTester tester, int frame, {Finder? row}) => Offset(
  tester.getRect(_blockA).left + (frame + 0.5) * _pixelsPerFrame,
  tester.getRect(row ?? _strip).center.dy,
);

Future<void> _drag(WidgetTester tester, Offset from, Offset to) async {
  final hand = await tester.startGesture(from, kind: PointerDeviceKind.mouse);
  await tester.pump();
  for (var step = 1; step <= 8; step += 1) {
    await hand.moveTo(Offset.lerp(from, to, step / 8)!);
    await tester.pump();
  }
  await hand.up();
  await tester.pumpAndSettle();
}

StoryboardToolbarPanelContext _bar(EditorSessionManager session) =>
    StoryboardToolbarPanelContext(session);

bool _deletes(EditorSessionManager session) =>
    _bar(session).deleteSubject != PillSubject.nothing;

void _stand(EditorSessionManager session, int frame) =>
    session.standing.standOnRow(
      wordsRow,
      panel: WorkingPanel.storyboard,
      globalFrameIndex: frame,
    );

void main() {
  testWidgets('a drag on the words row selects the panels it reaches, across '
      'the cuts, and the row shows the one band every row does', (
    tester,
  ) async {
    final session = await _pump(tester);
    await _drag(tester, _at(tester, 5), _at(tester, 9));

    final band = session.trackFrameRangeSelection.value!;
    expect(band.spanRows, [wordsRow]);
    expect(
      (band.startFrame, band.endFrameExclusive),
      (4, 16),
      reason: 'B whole and C whole: the conte\'s panels',
    );
    final drawn = tester.getRect(_band);
    final row = tester.getRect(_strip);
    expect((drawn.top, drawn.bottom), (row.top, row.bottom));
    expect(drawn.width, 12 * _pixelsPerFrame);
    expect(
      drawn.left,
      tester.getRect(_blockA).left + 4 * _pixelsPerFrame,
    );
  });

  testWidgets('a drag from the conte row down to the words row holds both, '
      'and its band leaves the empty space between them alone', (tester) async {
    final session = await _pump(tester);
    final conte = tester.getRect(_conteStrip);
    final words = tester.getRect(_strip);
    expect(words.top, greaterThan(conte.bottom + 20), reason: '⛔premise');

    await _drag(tester, _at(tester, 1, row: _conteStrip), _at(tester, 2));
    expect(session.trackFrameRangeSelection.value!.spanRows, [
      conteRowOfWords,
      wordsRow,
    ]);
    expect(
      [for (final at in [0, 1]) tester.getRect(_band.at(at))].map(
        (rect) => (rect.top, rect.bottom),
      ),
      [(conte.top, conte.bottom), (words.top, words.bottom)],
    );
  });

  testWidgets('Delete takes the words of every panel the band holds — in one '
      'undo — and leaves the panels', (tester) async {
    final session = await _pump(tester);
    final born = panelsOf(session);
    await _drag(tester, _at(tester, 1), _at(tester, 9));
    expect(_deletes(session), isTrue);
    _bar(session).deleteSelectionSubject();
    await tester.pumpAndSettle();

    expect(panelsOf(session), [
      for (final (cut, at, length, _) in born) (cut, at, length, ''),
    ]);
    expect(session.trackFrameRangeSelection.value, isNull);

    session.historyManager.undo();
    expect(panelsOf(session), born);
  });

  testWidgets('a band over panels with nothing written holds nothing to '
      'delete', (tester) async {
    final session = await _pump(tester);
    await _drag(tester, _at(tester, 5), _at(tester, 6));
    expect(
      session.trackFrameRangeSelection.value!.startFrame,
      4,
      reason: '⛔premise: B alone',
    );
    expect(_deletes(session), isFalse);
  });

  testWidgets('with no band, Delete takes the words of the panel stood on, and '
      'is dark where nothing is written', (tester) async {
    final session = await _pump(tester);
    for (final (frame, lit) in [(5, false), (17, false), (10, true)]) {
      _stand(session, frame);
      await tester.pumpAndSettle();
      expect(_deletes(session), lit, reason: 'frame $frame');
    }
    _bar(session).deleteSelectionSubject();
    expect(wordsOf(session), ['走る', '', '']);
    session.historyManager.undo();
    expect(wordsOf(session).last, '振り向く');
  });

  /// The words the row draws, block by block.
  List<String> shown(WidgetTester tester) => [
    for (final block in ['a-0', 'a-1', 'c-0'])
      switch (find.descendant(
        of: _key('storyboard-conte-words-$block'),
        matching: find.byType(EllipsisText),
      )) {
        final text when text.evaluate().isEmpty => '',
        final text => tester.widget<EllipsisText>(text).data!,
      },
  ];

  testWidgets('🚨a press inside the band carries the words onto the panel '
      'under the hand, which hands its own back — shown as it goes, one '
      'undo, and the band on the panel they went to', (tester) async {
    final session = await _pump(tester);
    await _drag(tester, _at(tester, 1), _at(tester, 2));
    expect(session.trackFrameRangeSelection.value!.endFrameExclusive, 4);
    expect(shown(tester), ['走る', '', '振り向く'], reason: '⛔premise');

    final hand = await tester.startGesture(
      _at(tester, 1),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    for (final frame in [3, 6, 10]) {
      await hand.moveTo(_at(tester, frame));
      await tester.pump();
    }
    expect(shown(tester), ['振り向く', '', '走る']);
    expect(wordsOf(session), ['走る', '', '振り向く'], reason: 'in flight');
    expect(
      session.rangeMove.picturesTheReleaseTrades,
      isEmpty,
      reason: 'no cel is read for them',
    );
    await hand.up();
    await tester.pumpAndSettle();

    expect(wordsOf(session), ['振り向く', '', '走る']);
    expect(shown(tester), ['振り向く', '', '走る']);
    final band = session.trackFrameRangeSelection.value!;
    expect(band.spanRows, [wordsRow]);
    expect((band.startFrame, band.endFrameExclusive), (8, 16));

    session.undo();
    await tester.pumpAndSettle();
    expect(shown(tester), ['走る', '', '振り向く']);
    expect(session.trackFrameRangeSelection.value, isNull);
  });

  testWidgets('two panels\' words carried one panel on: the panel passed '
      'goes round to the one they left', (tester) async {
    final session = await _pump(tester);
    await _drag(tester, _at(tester, 1), _at(tester, 5));
    expect(session.trackFrameRangeSelection.value!.endFrameExclusive, 8);
    await _drag(tester, _at(tester, 1), _at(tester, 5));
    expect(wordsOf(session), ['振り向く', '走る', '']);
    final band = session.trackFrameRangeSelection.value!;
    expect((band.startFrame, band.endFrameExclusive), (4, 16));
  });

  testWidgets('a panel in view shows the words of one far past the view, once '
      'they trade', (tester) async {
    final session = await pumpStoryboardHost(
      tester,
      aConteWithWords().withTracksOfEveryTimeline(
        (tracks) => [
          for (final track in tracks)
            track.copyWith(
              cuts: [
                cutWithWords('a', {0: ('A', 8, '走る')}),
                cutWithWords('gap', const {}, length: 2000),
                cutWithWords('z', {0: ('Z', 8, '遠い')}),
              ],
            ),
        ],
      ),
      surface: const Size(1400, 1300),
      pixelsPerFrame: _pixelsPerFrame,
    );
    String near() => tester
        .widget<EllipsisText>(
          find.descendant(of: _blockA, matching: find.byType(EllipsisText)),
        )
        .data!;
    await _drag(tester, _at(tester, 1), _at(tester, 2));
    expect(_key('storyboard-conte-words-z-0'), findsNothing);
    expect(near(), '走る', reason: '⛔premise');

    expect(
      session.rangeMove.beginTrackRangeMoveDrag(wordsRow.layerId, 1),
      isTrue,
    );
    session.rangeMove.updateFrameRangeMoveDrag(
      frameDelta: 2008,
      targetLayerId: wordsRow.layerId,
    );
    await tester.pump();
    expect(near(), '遠い');

    session.rangeMove.cancelFrameRangeMoveDrag();
    await tester.pump();
    expect(near(), '走る');
  });

  testWidgets('carried out and back to where it was taken, nothing moves', (
    tester,
  ) async {
    final session = await _pump(tester);
    final born = panelsOf(session);
    await _drag(tester, _at(tester, 1), _at(tester, 2));
    final hand = await tester.startGesture(
      _at(tester, 1),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    for (final frame in [5, 10, 1]) {
      await hand.moveTo(_at(tester, frame));
      await tester.pump();
    }
    expect(shown(tester), ['走る', '', '振り向く']);
    await hand.up();
    await tester.pumpAndSettle();
    expect(panelsOf(session), born);
    expect(session.trackFrameRangeSelection.value!.startFrame, 0);
  });

  testWidgets('a block\'s time is the conte\'s: a band on the words row alone '
      'has no length to set and nothing to shove', (tester) async {
    final session = await _pump(tester);
    await _drag(tester, _at(tester, 1), _at(tester, 2));
    expect(session.trackFrameRangeSelection.value, isNotNull);
    expect(_bar(session).canSetComma, isFalse);
    expect(_bar(session).canCreateInstance, isFalse);
  });

  testWidgets('a Shift press selects from the panel stood on', (tester) async {
    final session = await _pump(tester);
    _stand(session, 1);
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.tapAt(_at(tester, 9), kind: PointerDeviceKind.mouse);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();

    final band = session.trackFrameRangeSelection.value!;
    expect(band.spanRows, [wordsRow]);
    expect((band.startFrame, band.endFrameExclusive), (0, 16));
    expect(session.storyboardStandingRow, wordsRow);
    expect(session.editingGlobalFrame, 1, reason: 'where it stood');
  });

  testWidgets('stood on a panel\'s frame, the whole panel is lit', (
    tester,
  ) async {
    final session = await _pump(tester);
    _stand(session, 5);
    await tester.pumpAndSettle();
    final lit = tester.getRect(_key('storyboard-standing-wash'));
    final row = tester.getRect(_strip);
    final left = tester.getRect(_blockA).left;
    expect((lit.top, lit.bottom), (row.top, row.bottom));
    expect(
      (lit.left, lit.right),
      (left + 4 * _pixelsPerFrame, left + 8 * _pixelsPerFrame),
      reason: 'B, over [4, 8)',
    );
  });

  testWidgets('the whole row selects from the first panel to the last', (
    tester,
  ) async {
    final session = await _pump(tester);
    _stand(session, 17);
    await tester.pumpAndSettle();
    expect(_bar(session).canSelectRowSpan, isTrue);
    _bar(session).selectRowSpan();
    final band = session.trackFrameRangeSelection.value!;
    expect(band.spanRows, [wordsRow]);
    expect((band.startFrame, band.endFrameExclusive), (0, 16));
  });

  testWidgets('with two tracks the foot row is swept as its own track\'s, '
      'wherever its track lies', (tester) async {
    final session = await _pump(
      tester,
      more: [
        Track(
          id: _other,
          name: 'V2',
          cuts: [cutWithWords('z', {0: ('Z', 24, '空')}, length: 24)],
        ),
      ],
    );
    session.selectCut(const CutId('a'));
    await tester.pumpAndSettle();
    expect(_strip, findsOneWidget, reason: '⛔premise: the first track\'s');

    await _drag(tester, _at(tester, 1), _at(tester, 5));
    final band = session.trackFrameRangeSelection.value!;
    expect(band.trackId, wordsTrack);
    expect(band.spanRows, [wordsRow]);
    expect((band.startFrame, band.endFrameExclusive), (0, 8));
    expect(
      tester.getRect(_band),
      tester.getRect(_strip).intersect(tester.getRect(_band)),
      reason: 'on that row alone',
    );

    // And up to its own conte row, past the rows of the track between.
    session.clearTimelineSelections();
    await tester.pumpAndSettle();
    await _drag(
      tester,
      _at(tester, 1),
      _at(tester, 1, row: _conteStrip.first),
    );
    final up = session.trackFrameRangeSelection.value!;
    expect(up.trackId, wordsTrack);
    expect(up.spanRows, contains(conteRowOfWords));
    expect(
      up.spanRows,
      isNot(contains(LayerRowAddress(trackConteRowId(_other)))),
    );
  });
}
