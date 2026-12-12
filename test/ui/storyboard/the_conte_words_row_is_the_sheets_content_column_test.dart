import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/exposure_memo.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_conte_words_row.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/working_panel.dart';
import 'package:anicel/src/services/project_lookup.dart' show requireCut;
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/storyboard_layer_policy.dart'
    show storyboardLayerForCut;
import 'package:anicel/src/ui/storyboard_panel.dart' show StoryboardPanel;
import 'package:anicel/src/ui/timeline/timeline_double_tap.dart';
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart'
    show StoryboardEditConteWords, StoryboardToolbarPanelContext;
import 'package:anicel/src/ui/widgets/app_tooltip.dart';

import '../../helpers/storyboard_host.dart';

/// 🗣️I-219 (유저 2026-12-12): 「콘티패널 최하단 … 내용레이어 추가. 내용레이어는
/// 최하단에 항상 고정. 섹션옵션에서 표시/비표시 가능. 이는 콘티용지패널에서의
/// 내용칸에 해당하는 텍스트를 표시/편집하기 위한 레이어 … 행 높이는 자유롭게
/// 스플리터로 조절가능. 내용 텍스트는 표시가능한만큼 알아서 보여줌. 블록
/// 내에서. 블록에서 편집버튼 통해서 편집창 열면 내용 편집가능. 블록에
/// 호버하면 툴팁으로 내용 보여줌」.
///
/// The words row is the conte sheet's content column on the track's frames:
/// one block a conte panel, its words the panel's own — the very field the
/// sheet writes.
///
/// Cut a [0, 8) holds a conte of two panels: A over [0, 4), its words
/// written, and B over [4, 8), none. Four frames of gap, then cut b
/// [12, 20), with no conte.
const _trackId = TrackId('t1');
const _words = 'ハヤト走る';
const _pixelsPerFrame = 20.0;

Project _project() => Project(
  id: const ProjectId('conte-words'),
  name: 'Conte words',
  createdAt: DateTime.utc(2026, 12, 12),
  tracks: [
    Track(
      id: _trackId,
      name: 'V1',
      cuts: [
        Cut(
          id: const CutId('a'),
          name: 'a',
          duration: 8,
          canvasSize: const CanvasSize(width: 640, height: 360),
          layers: [
            Layer(
              id: const LayerId('a-conte'),
              name: 'Conte',
              kind: LayerKind.storyboard,
              frames: [
                Frame(id: const FrameId('fa'), duration: 1, name: 'A'),
                Frame(id: const FrameId('fb'), duration: 1, name: 'B'),
              ],
              timeline: {
                0: const TimelineExposure.drawing(
                  FrameId('fa'),
                  length: 4,
                  memo: ExposureMemo(actionMemo: _words),
                ),
                4: const TimelineExposure.drawing(FrameId('fb'), length: 4),
              },
            ),
          ],
        ),
        Cut(
          id: const CutId('b'),
          name: 'b',
          duration: 8,
          leadingGapFrames: 4,
          canvasSize: const CanvasSize(width: 640, height: 360),
          layers: [
            Layer(
              id: const LayerId('b-cel'),
              name: 'Cel',
              kind: LayerKind.animation,
              frames: const [],
            ),
          ],
        ),
      ],
    ),
  ],
);

Finder _key(String value) => find.byKey(ValueKey<String>(value));

final _label = _key('storyboard-conte-words-label-${_trackId.value}');
final _row = _key('storyboard-conte-words-row-${_trackId.value}');
final _splitter = _key('storyboard-conte-words-splitter-${_trackId.value}');
final _blockA = _key('storyboard-conte-words-a-0');
final _blockB = _key('storyboard-conte-words-a-1');
final _window = _key('conte-words-window');

Future<EditorSessionManager> _pump(
  WidgetTester tester, {
  double conteWordsHeight = StoryboardPanel.defaultConteWordsHeight,
  double Function(double delta)? onResizeConteWords,
}) {
  TimelineDoubleTapGate.reset();
  return pumpStoryboardHost(
    tester,
    _project(),
    surface: const Size(1400, 1300),
    pixelsPerFrame: _pixelsPerFrame,
    conteWordsHeight: conteWordsHeight,
    onResizeConteWords: onResizeConteWords,
  );
}

Future<void> _doubleClick(WidgetTester tester, Finder target) async {
  final at = tester.getCenter(target);
  await tester.tapAt(at, kind: PointerDeviceKind.stylus);
  await tester.pump(const Duration(milliseconds: 60));
  await tester.tapAt(at, kind: PointerDeviceKind.stylus);
  await tester.pumpAndSettle();
}

/// The words cut [id]'s conte keeps on the panel opening at its frame
/// [start] — what the conte sheet's content column reads.
String _wordsOf(EditorSessionManager session, String id, int start) =>
    storyboardLayerForCut(
      requireCut(session.repository.requireProject(), CutId(id)),
    )!.timeline[start]?.memo?.actionMemo ??
    '';

void main() {
  testWidgets('the words row lies at the foot of its track, under the conte, '
      'a block on each panel with the panel\'s words in it', (tester) async {
    await _pump(tester);
    final conte = tester.getRect(
      _key('storyboard-section-zone-${_trackId.value}-conte'),
    );
    final words = tester.getRect(
      _key('storyboard-section-zone-${_trackId.value}-conte-words'),
    );
    expect(words.top, greaterThanOrEqualTo(conte.bottom), reason: '「최하단」');
    for (final zone in ['camera', 'v']) {
      expect(
        words.top,
        greaterThanOrEqualTo(
          tester
              .getRect(_key('storyboard-section-zone-${_trackId.value}-$zone'))
              .bottom,
        ),
        reason: 'under the $zone rows too',
      );
    }
    expect(
      tester.getRect(_row).top,
      closeTo(tester.getRect(_label).top, 0.01),
      reason: 'its strip beside its label',
    );

    expect(
      find.descendant(of: _blockA, matching: find.text(_words)),
      findsOneWidget,
      reason: 'the panel\'s words, in its block',
    );
    expect(
      find.descendant(of: _blockB, matching: find.byType(Text)),
      findsNothing,
      reason: 'a panel with none writes nothing',
    );
    expect(
      tester.getRect(_blockB).left - tester.getRect(_blockA).left,
      closeTo(4 * _pixelsPerFrame, 0.01),
      reason: 'each block over its panel\'s frames',
    );
    expect(
      _key('storyboard-conte-words-b-0'),
      findsNothing,
      reason: 'a cut with no conte has no panel to hang words on',
    );
  });

  testWidgets('words too long for the block show as much as it holds, the '
      'rest cut short — and a taller row holds more lines', (tester) async {
    final long = List.filled(40, _words).join(' ');
    final session = await _pump(tester);
    session.storyboardCursor.setStoryboardCellAction(
      cutId: const CutId('a'),
      cellIndex: 0,
      action: long,
    );
    await tester.pumpAndSettle();
    Text text() => tester.widget<Text>(
      find.descendant(of: _blockA, matching: find.byType(Text)),
    );
    expect(text().overflow, TextOverflow.ellipsis);
    final lines = text().maxLines!;
    expect(
      tester.getRect(find.descendant(of: _blockA, matching: find.byType(Text)))
          .bottom,
      lessThanOrEqualTo(tester.getRect(_blockA).bottom),
      reason: '「블록 내에서」',
    );

    final taller = await _pump(tester, conteWordsHeight: 120);
    taller.storyboardCursor.setStoryboardCellAction(
      cutId: const CutId('a'),
      cellIndex: 0,
      action: long,
    );
    await tester.pumpAndSettle();
    expect(text().maxLines, greaterThan(lines), reason: 'more room, more lines');
  });

  testWidgets('a hover on a block shows its words whole; a block with none '
      'shows nothing', (tester) async {
    await _pump(tester);
    expect(
      tester
          .widget<AppTooltip>(_key('storyboard-conte-words-tip-a-0'))
          .message,
      _words,
    );
    expect(_key('storyboard-conte-words-tip-a-1'), findsNothing);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(_blockA));
    await tester.pump(const Duration(seconds: 2));
    expect(
      find.text(_words),
      findsNWidgets(2),
      reason: 'the block\'s own and the tooltip\'s — the hover reaches the '
          'block over its press',
    );
  });

  testWidgets('a double click on a block opens its words; saved, they are the '
      'panel\'s — the conte sheet\'s — and one undo takes them back', (
    tester,
  ) async {
    final session = await _pump(tester);
    await _doubleClick(tester, _blockB);
    expect(_window, findsOneWidget);
    expect(
      session.storyboardStandingRow,
      LayerRowAddress(trackConteWordsRowId(_trackId)),
      reason: 'the first click stood on the row',
    );

    await tester.enterText(_key('conte-words-text-field'), '振り向く');
    await tester.tap(_key('save-conte-words-button'));
    await tester.pumpAndSettle();
    expect(_window, findsNothing);
    expect(_wordsOf(session, 'a', 4), '振り向く');
    expect(_wordsOf(session, 'a', 0), _words, reason: 'its own panel alone');
    expect(
      find.descendant(of: _blockB, matching: find.text('振り向く')),
      findsOneWidget,
    );

    session.undo();
    await tester.pumpAndSettle();
    expect(_wordsOf(session, 'a', 4), '');
  });

  testWidgets('the window opens with what the panel says, and cancelling '
      'writes nothing', (tester) async {
    final session = await _pump(tester);
    await _doubleClick(tester, _blockA);
    final field = tester.widget<EditableText>(
      find.descendant(
        of: _key('conte-words-text-field'),
        matching: find.byType(EditableText),
      ),
    );
    expect(field.controller.text, _words);
    final steps = session.historyManager.undoCount;
    await tester.tap(_key('cancel-conte-words-button'));
    await tester.pumpAndSettle();
    expect(session.historyManager.undoCount, steps);
    expect(_wordsOf(session, 'a', 0), _words);
  });

  testWidgets('a double click where no panel stands — a cut with no conte, a '
      'gap — opens nothing', (tester) async {
    await _pump(tester);
    final strip = tester.getRect(_row);
    final start = tester.getRect(_blockA).left;
    for (final frame in [9, 14]) {
      TimelineDoubleTapGate.reset();
      final at = Offset(
        start + (frame + 0.5) * _pixelsPerFrame,
        strip.center.dy,
      );
      await tester.tapAt(at, kind: PointerDeviceKind.stylus);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tapAt(at, kind: PointerDeviceKind.stylus);
      await tester.pumpAndSettle();
      expect(_window, findsNothing, reason: 'frame $frame');
    }
  });

  testWidgets('the Edit button stood on the row names the panel under the '
      'playhead, and nothing where none stands', (tester) async {
    final session = await _pump(tester);
    final row = LayerRowAddress(trackConteWordsRowId(_trackId));
    for (final (frame, named) in [(2, true), (6, true), (9, false), (14, false)]) {
      session.standing.standOnRow(
        row,
        panel: WorkingPanel.storyboard,
        globalFrameIndex: frame,
      );
      await tester.pumpAndSettle();
      expect(
        StoryboardToolbarPanelContext(session).editTarget,
        named ? isA<StoryboardEditConteWords>() : isNull,
        reason: 'frame $frame',
      );
    }
  });

  testWidgets('the sections\' options hide and show the row — and a stand on '
      'it moves off it', (tester) async {
    final session = await _pump(tester);
    session.standing.standOnRow(
      LayerRowAddress(trackConteWordsRowId(_trackId)),
      panel: WorkingPanel.storyboard,
      globalFrameIndex: 2,
    );
    await tester.pumpAndSettle();
    expect(
      session.storyboardStandingRow,
      LayerRowAddress(trackConteWordsRowId(_trackId)),
      reason: '⛔전제: the stand is on the words row',
    );

    Future<void> toggle() async {
      await tester.tap(_key('legend-sections'));
      await tester.pumpAndSettle();
      await tester.tap(_key('legend-section-conte-words'));
      await tester.pumpAndSettle();
    }

    await toggle();
    expect(_label, findsNothing);
    expect(_row, findsNothing);
    expect(session.railView.conteWordsShown.value, isFalse);
    expect(
      isTrackConteWordsRow(session.storyboardStandingRow),
      isFalse,
      reason: 'nothing stands on a row off the screen',
    );

    await toggle();
    expect(_label, findsOneWidget, reason: 'and it comes back');
    expect(_row, findsOneWidget);
  });

  testWidgets('the row stands as tall as its height, and its splitter moves '
      'it', (tester) async {
    final moved = <double>[];
    await _pump(
      tester,
      conteWordsHeight: 72,
      onResizeConteWords: (delta) {
        moved.add(delta);
        return delta;
      },
    );
    expect(tester.getSize(_label).height, closeTo(72, 0.01));
    expect(tester.getSize(_row).height, closeTo(72, 0.01));
    expect(
      tester.getRect(_splitter).bottom,
      closeTo(tester.getRect(_label).bottom, 0.01),
      reason: 'on its bottom edge, as the V rows\' is',
    );

    final gesture = await tester.startGesture(
      tester.getCenter(_splitter),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveBy(const Offset(0, 30));
    await gesture.up();
    await gesture.removePointer();
    await tester.pumpAndSettle();
    expect(moved.fold<double>(0, (sum, delta) => sum + delta), 30);
  });
}
