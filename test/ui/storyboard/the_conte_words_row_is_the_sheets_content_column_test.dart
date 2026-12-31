import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart'
    show OffsetLayer, RenderBox;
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
import 'package:anicel/src/models/track_conte_row.dart' show trackConteRowId;
import 'package:anicel/src/models/track_conte_words_row.dart';
import 'package:anicel/src/models/track_frame_range.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/working_panel.dart';
import 'package:anicel/src/services/project_lookup.dart' show requireCut;
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/storyboard_layer_policy.dart'
    show storyboardLayerForCut;
import 'package:anicel/src/ui/storyboard/storyboard_rows_channel.dart';
import 'package:anicel/src/ui/storyboard_panel.dart' show StoryboardPanel;
import 'package:anicel/src/ui/theme/app_theme.dart' show AppColors;
import 'package:anicel/src/ui/timeline/timeline_cell_style.dart'
    show storyboardCutBlockBackgroundColor;
import 'package:anicel/src/ui/timeline/timeline_double_tap.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_geometry.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_hover.dart';
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart'
    show StoryboardEditConteWords, StoryboardToolbarPanelContext;
import 'package:anicel/src/ui/widgets/app_tooltip.dart';

import '../../helpers/storyboard_host.dart';
import '../../helpers/text_finders.dart';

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
///
/// 🗣️I-219-Q1 b (유저 2026-12-12, 관제 전달): 「아래 끝에 얼림」 — and in chat,
/// 「메모레이어 고정은 상단에 카메라섹션 고정하듯이 아래에도 고정하는거고, 아래
/// 공간 비어있어도 패널의 최하단에 고정임」: the row stands at the panel's
/// foot however few the rows over it, frozen there as a pin freezes the
/// camera section at its top (F-689).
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
final _viewport = _key('storyboard-vertical-viewport');
final _wordsRow = LayerRowAddress(trackConteWordsRowId(_trackId));

/// The panel in a view [height] tall — every row in it at the default, a
/// view too short for them under [_short].
Future<EditorSessionManager> _pump(
  WidgetTester tester, {
  double conteWordsHeight = StoryboardPanel.defaultConteWordsHeight,
  double Function(double delta)? onResizeConteWords,
  double height = 1300,
}) {
  TimelineDoubleTapGate.reset();
  return pumpStoryboardHost(
    tester,
    _project(),
    surface: Size(1400, height),
    pixelsPerFrame: _pixelsPerFrame,
    conteWordsHeight: conteWordsHeight,
    onResizeConteWords: onResizeConteWords,
  );
}

/// [_pump] with the words row as tall as [height] says, its splitter
/// writing it there — the workspace's wiring.
Future<void> _pumpResized(
  WidgetTester tester,
  ValueNotifier<double> height, {
  required double view,
}) => pumpStoryboardHost(
  tester,
  _project(),
  surface: Size(1400, view),
  pixelsPerFrame: _pixelsPerFrame,
  conteWordsHeightOf: height,
);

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

/// A view too short for the rows: they scroll under the words row.
const double _short = 220;

ScrollPosition _rows(WidgetTester tester) => tester
    .state<ScrollableState>(
      find.descendant(of: _viewport, matching: find.byType(Scrollable)).first,
    )
    .position;

/// The conte row's strip — the carried row the words row reads — and the V
/// row's label.
final _conteStrip = find.byWidgetPredicate((widget) {
  final key = widget.key;
  return key is ValueKey<String> &&
      key.value.startsWith('storyboard-conte-row-');
});
final _vLabel = _key('storyboard-track-label-${_trackId.value}');

/// A mouse drag from [from] to [to], a frame of travel a step.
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

/// The frames area AS DRAWN: the colours along the screen's line [y] over
/// frames [from] to [to] — every pixel of the strips' picture, the grid
/// sheet under the rows included.
///
/// ↩️The empty space's pin read a box's colour (12-13): a box laid with no
/// width, which hid nothing while the pin stayed green (12-14).
Future<Set<int>> _drawnAlong(
  WidgetTester tester, {
  required double y,
  required int from,
  required int to,
}) async {
  final frames = _key('storyboard-timeline-horizontal-viewport');
  var boundary = tester.renderObject(frames);
  while (!boundary.isRepaintBoundary) {
    boundary = boundary.parent!;
  }
  final box = boundary as RenderBox;
  final origin = box.localToGlobal(Offset.zero);
  final zero = tester.getRect(_blockA).left;
  late ui.Image image;
  late List<int> bytes;
  await tester.runAsync(() async {
    image = await (box.debugLayer! as OffsetLayer).toImage(box.paintBounds);
    bytes = (await image.toByteData())!.buffer.asUint8List();
  });
  return {
    for (
      var x = zero + from * _pixelsPerFrame;
      x < zero + to * _pixelsPerFrame;
      x += 1
    )
      if (((y - origin.dy).round() * image.width + (x - origin.dx).round()) *
              4
          case final at)
        Color.fromARGB(
          bytes[at + 3],
          bytes[at],
          bytes[at + 1],
          bytes[at + 2],
        ).toARGB32(),
  };
}

void main() {
  testWidgets('🚨the grid rules nothing across the empty space over the words '
      'row, and the words row stands black where no conte does, as the '
      'conte row', (tester) async {
    // 🗣️유저 2026-12-14 (card
    // the-conte-panel-draws-a-grid-in-the-gap-above-the-memo-row): 「콘티
    // 레이어랑 메모레이어 사이에 빈 공간 있어도 프레임영역은 그 빈공간에 격자가
    // 그려지는데 근본적으로 안그려지도록 … 그리고 콘티레이어 없는곳은 메모행도
    // 똑같이 검정색 바탕으로」.
    await _pump(tester);
    final room = tester.getRect(_key('storyboard-foot-room'));
    // Frames 24..44: past the film's end (20) and clear of the playhead (0).
    expect(
      await _drawnAlong(tester, y: room.center.dy, from: 24, to: 44),
      hasLength(1),
      reason: 'nothing drawn across the room — not a line of the grid',
    );
    final black = storyboardCutBlockBackgroundColor.toARGB32();
    final conteRow = tester.getRect(_conteStrip.first);
    expect(
      await _drawnAlong(tester, y: conteRow.center.dy, from: 17, to: 19),
      {black},
      reason: '⛔전제: the conte row is black over cut b, which has no conte',
    );
    expect(
      await _drawnAlong(
        tester,
        y: tester.getRect(_row).center.dy,
        from: 13,
        to: 19,
      ),
      {black},
      reason: 'the words row too, over the same cut',
    );
    expect(
      await _drawnAlong(
        tester,
        y: tester.getRect(_row).center.dy,
        from: 9,
        to: 11,
      ),
      isNot(contains(black)),
      reason: 'a gap, where no cut lies, holds nothing — on either row',
    );
  });

  testWidgets('🚨the playhead\'s column and the movie\'s end cross no part '
      'of the empty space over the words row — and both cross the words '
      'row', (tester) async {
    // 🗣️유저 2026-12-14 (card
    // the-conte-foot-room-shows-no-playhead-or-film-end, the grid card's Q1
    // a 「추천대로」): nothing is drawn in the room, as nothing is past the
    // timeline's last row. ↩️Both filled the strips' height (🔬12-14).
    final session = await _pump(tester);
    session.selectGlobalFrame(9);
    await tester.pumpAndSettle();
    final room = tester.getRect(_key('storyboard-foot-room'));
    final words = tester.getRect(_row).center.dy;
    expect(
      await _drawnAlong(tester, y: words, from: 9, to: 10),
      isNot(await _drawnAlong(tester, y: words, from: 10, to: 11)),
      reason: '⛔전제: the playhead stands on the gap\'s frame 9, and its '
          'column crosses the words row there',
    );
    expect(
      await _drawnAlong(tester, y: words, from: 19, to: 21),
      contains(AppColors.danger.toARGB32()),
      reason: '⛔전제: the movie ends at 20, and its line crosses the words row',
    );
    expect(
      await _drawnAlong(tester, y: room.center.dy, from: 0, to: 24),
      hasLength(1),
      reason: 'nothing drawn across the room — not the playhead at 9, not '
          'the movie\'s end at 20',
    );
  });

  testWidgets('the words row stands at the panel\'s foot, under every row '
      'however few — the empty space between — a block on each panel with '
      'the panel\'s words in it', (tester) async {
    await _pump(tester);
    final conte = tester.getRect(
      _key('storyboard-section-zone-${_trackId.value}-conte'),
    );
    final words = tester.getRect(
      _key('storyboard-section-zone-${_trackId.value}-conte-words'),
    );
    final foot = tester.getRect(_viewport).bottom;
    expect(words.top, greaterThanOrEqualTo(conte.bottom), reason: '「최하단」');
    expect(
      words.top - conte.bottom,
      greaterThan(400),
      reason: '⛔전제: the rows end far short of the view',
    );
    expect(
      tester.getRect(_label).bottom,
      closeTo(foot, 0.01),
      reason: '「아래 공간 비어있어도 패널의 최하단에 고정」',
    );
    expect(tester.getRect(_row).bottom, closeTo(foot, 0.01));
    final room = _key('storyboard-foot-room');
    expect(
      tester.getRect(room).top,
      closeTo(conte.bottom, 0.01),
      reason: 'the empty space between',
    );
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
      find.descendant(of: _blockB, matching: find.anyText()),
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
    session.conteWords.write(
      cutId: const CutId('a'),
      cellIndex: 0,
      words: long,
    );
    await tester.pumpAndSettle();
    Text text() => tester.widget<Text>(
      find.descendant(of: _blockA, matching: find.anyText()),
    );
    expect(text().overflow, TextOverflow.ellipsis);
    final lines = text().maxLines!;
    expect(
      tester.getRect(find.descendant(of: _blockA, matching: find.anyText()))
          .bottom,
      lessThanOrEqualTo(tester.getRect(_blockA).bottom),
      reason: '「블록 내에서」',
    );

    final taller = await _pump(tester, conteWordsHeight: 120);
    taller.conteWords.write(
      cutId: const CutId('a'),
      cellIndex: 0,
      words: long,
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

  testWidgets('the sections\' options hide and show the row, its splitter '
      'with it — and a stand on it moves off it', (tester) async {
    final session = await _pump(tester, onResizeConteWords: (delta) => delta);
    expect(_splitter, findsOneWidget);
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
    expect(_splitter, findsNothing);
    expect(_row, findsNothing);
    expect(session.railView.conteWordsShown.value, isFalse);
    expect(
      isTrackConteWordsRow(session.storyboardStandingRow),
      isFalse,
      reason: 'nothing stands on a row off the screen',
    );

    await toggle();
    expect(_label, findsOneWidget, reason: 'and it comes back');
    expect(_splitter, findsOneWidget);
    expect(_row, findsOneWidget);
  });

  testWidgets('the row stands as tall as its height, and its splitter — on '
      'its top edge, as it grows up from the foot — moves it', (tester) async {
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
      tester.getRect(_splitter).top,
      closeTo(tester.getRect(_label).top, 0.01),
      reason: 'on its top edge',
    );

    final gesture = await tester.startGesture(
      tester.getCenter(_splitter),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveBy(const Offset(0, -30));
    await gesture.up();
    await gesture.removePointer();
    await tester.pumpAndSettle();
    expect(
      moved.fold<double>(0, (sum, delta) => sum + delta),
      30,
      reason: 'drawn up, it grows',
    );
  });

  // 🗣️the-words-rows-splitter-lets-go-mid-drag (유저 2026-12-30): the row is
  // laid by the rows' column while there is room over it and by the foot's
  // band once there is none, and a drag goes from one to the other.
  for (final up in [true, false]) {
    testWidgets('🚨its splitter stays in the hand as the room over the row '
        '${up ? 'runs out' : 'comes back'}, and its edge under the hand', (
      tester,
    ) async {
      final height = ValueNotifier<double>(72);
      addTearDown(height.dispose);
      // Room for half of the way the row goes.
      await _pumpResized(tester, height, view: 1300);
      final room = tester.getSize(_key('storyboard-foot-room')).height;
      height.value = up ? 72 : 240;
      await _pumpResized(tester, height, view: 1300 - room + 84);
      final band = _key('storyboard-frozen-foot-band');
      expect(band, up ? findsNothing : findsWidgets, reason: '⛔premise');

      final gesture = await tester.startGesture(
        tester.getCenter(_splitter),
        kind: PointerDeviceKind.mouse,
      );
      final from = height.value;
      final foot = tester.getRect(_viewport).bottom;
      for (var step = 1; step <= 21; step += 1) {
        await gesture.moveBy(Offset(0, up ? -8 : 8));
        await tester.pump();
        expect(height.value, from + (up ? 8 : -8) * step, reason: '$step');
        expect(
          tester.getRect(_splitter).top,
          closeTo(foot - height.value, 0.01),
          reason: '$step',
        );
      }
      expect(band, up ? findsWidgets : findsNothing, reason: '⛔premise');
      await gesture.up();
      await gesture.removePointer();
      await tester.pumpAndSettle();
    });
  }

  testWidgets('the rows scrolled under it stand still as its edge is pulled '
      'down: it is no edge of theirs', (tester) async {
    final height = ValueNotifier<double>(120);
    addTearDown(height.dispose);
    await _pumpResized(tester, height, view: _short + 40);
    final position = _rows(tester);
    expect(position.maxScrollExtent, greaterThan(60), reason: '⛔premise');
    position.jumpTo(20);
    await tester.pumpAndSettle();

    final gesture = await tester.startGesture(
      tester.getCenter(_splitter),
      kind: PointerDeviceKind.mouse,
    );
    for (var step = 1; step <= 5; step += 1) {
      await gesture.moveBy(const Offset(0, 8));
      await tester.pump();
      expect(height.value, 120.0 - 8 * step, reason: '$step');
      expect(position.pixels, 20, reason: '$step');
    }
    await gesture.up();
    await gesture.removePointer();
    await tester.pumpAndSettle();
  });

  testWidgets('scrolled, the words row stays at the panel\'s foot — its label '
      'and its strip, built by its band alone — and the rows scroll under it', (
    tester,
  ) async {
    await _pump(tester, height: _short);
    final position = _rows(tester);
    expect(
      position.maxScrollExtent,
      greaterThan(40),
      reason: '⛔전제: scrolls',
    );
    final foot = tester.getRect(_viewport).bottom;
    final conteAt = tester.getRect(_conteStrip.first).top;
    for (final at in [0.0, position.maxScrollExtent / 2]) {
      position.jumpTo(at);
      await tester.pumpAndSettle();
      expect(tester.getRect(_label).bottom, closeTo(foot, 0.01), reason: '$at');
      expect(tester.getRect(_row).bottom, closeTo(foot, 0.01), reason: '$at');
      expect(_label, findsOneWidget, reason: 'the band\'s alone — $at');
      expect(_row, findsOneWidget, reason: 'the band\'s alone — $at');
    }
    expect(
      tester.getRect(_conteStrip.first).top,
      lessThan(conteAt - 1),
      reason: 'the rows scrolled',
    );
  });

  testWidgets('a press on the foot band stands on the words row — not the row '
      'scrolled under it', (tester) async {
    final session = await _pump(tester, height: _short);
    expect(_rows(tester).maxScrollExtent, greaterThan(40), reason: '⛔전제');
    await tester.tapAt(tester.getCenter(_label));
    await tester.pumpAndSettle();
    expect(session.storyboardStandingRow, _wordsRow);
  });

  testWidgets('a select drag pressed on the foot band\'s label and carried '
      'up over the rows reaches the row it shows there — the band\'s law at '
      'the top, at the foot (F-689)', (tester) async {
    final session = await _pump(tester, height: _short);
    final position = _rows(tester);
    expect(position.maxScrollExtent, greaterThan(40), reason: '⛔전제');
    // Short of the end, where the band still holds the row, with the V
    // row in sight over it.
    position.jumpTo(position.maxScrollExtent - 10);
    await tester.pumpAndSettle();
    final v = tester.getRect(_vLabel);
    expect(
      v.bottom,
      lessThan(tester.getRect(_label).top),
      reason: '⛔전제: the V row shows over the band',
    );
    final from = tester.getCenter(_label);
    await _drag(tester, from, Offset(from.dx, v.center.dy));
    expect(
      session.rowSelection.value,
      unorderedEquals([
        _wordsRow,
        LayerRowAddress(trackConteRowId(_trackId)),
        const TrackRowAddress(_trackId),
      ]),
      reason: 'to the row the pointer shows — not one the scroll would bring '
          'there from the rows\' end',
    );
  });

  testWidgets('standing on the words row, the rows do not scroll to it — it '
      'is always in view', (tester) async {
    final session = await _pump(tester, height: _short);
    expect(_rows(tester).pixels, 0, reason: '⛔전제');
    session.standOnRow(_wordsRow, panel: WorkingPanel.storyboard);
    session.revealSelection();
    await tester.pumpAndSettle();
    expect(_rows(tester).pixels, 0);
  });

  testWidgets('🗣️with two tracks, the foot shows the words of the track the '
      'cut stood in lies on — 「트랙이 여럿이면 선 컷의 트랙 것만」', (
    tester,
  ) async {
    final one = _project().tracks.single;
    final channel = StoryboardRowsChannel();
    final session = await pumpStoryboardHost(
      tester,
      _project().copyWith(
        tracks: [
          one,
          Track(
            id: const TrackId('t2'),
            name: 'V2',
            cuts: [
              Cut(
                id: const CutId('c'),
                name: 'c',
                duration: 8,
                canvasSize: const CanvasSize(width: 640, height: 360),
                layers: [
                  Layer(
                    id: const LayerId('c-conte'),
                    name: 'Conte',
                    kind: LayerKind.storyboard,
                    frames: [
                      Frame(id: const FrameId('fc'), duration: 1, name: 'C'),
                    ],
                    timeline: {
                      0: const TimelineExposure.drawing(
                        FrameId('fc'),
                        length: 8,
                        memo: ExposureMemo(actionMemo: '振り向く'),
                      ),
                    },
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
      surface: const Size(1400, 1300),
      pixelsPerFrame: _pixelsPerFrame,
      rowsChannel: channel,
    );
    final second = _key('storyboard-conte-words-label-t2');

    session.selectCut(const CutId('c'));
    await tester.pumpAndSettle();
    expect(second, findsOneWidget, reason: 'the second track\'s');
    expect(_label, findsNothing, reason: 'one row: the stood track\'s');
    expect(
      find.descendant(
        of: _key('storyboard-conte-words-c-0'),
        matching: find.text('振り向く'),
      ),
      findsOneWidget,
      reason: 'its cut\'s panel, its words',
    );

    session.selectCut(const CutId('a'));
    await tester.pumpAndSettle();
    expect(_label, findsOneWidget, reason: 'crossed back, the first\'s');
    expect(second, findsNothing);
    expect(
      tester.getRect(_label).bottom,
      closeTo(tester.getRect(_viewport).bottom, 0.01),
      reason: 'at the foot still, under the last track\'s rows',
    );

    // The folded overlay draws it as its own track's, though the last
    // track's group lays it.
    final folded = channel.foldedRowFor(_wordsRow)!;
    final strip = folded.frames!(
      tester.element(_viewport),
      TimelineFrameGeometryHandle(
        const TimelineFrameGeometry(
          frameCellExtent: _pixelsPerFrame,
          frameStartIndex: 0,
          frameEndIndexExclusive: 16,
        ),
      ),
    );
    final theme = Theme.of(tester.element(_viewport));
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: Material(
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(width: 800, height: 48, child: strip),
          ),
        ),
      ),
    );
    expect(find.text(_words), findsOneWidget, reason: 'the folded words');
    expect(find.text('振り向く'), findsNothing);
  });

  testWidgets('while the rows run past the view, what stands over a row '
      'stands in the pane that lays it, once', (tester) async {
    final session = await _pump(tester, height: _short);
    expect(
      _rows(tester).maxScrollExtent,
      greaterThan(0),
      reason: '⛔전제: the foot\'s band holds the words row',
    );

    final zones = [
      for (final widget in tester.widgetList(
        find.byWidgetPredicate(
          (widget) => switch (widget.key) {
            ValueKey<String>(:final value) => value.startsWith(
              'storyboard-section-zone-',
            ),
            _ => false,
          },
        ),
      ))
        (widget.key! as ValueKey<String>).value,
    ];
    expect(zones, isNotEmpty, reason: '⛔전제: the zones');
    expect(
      zones.toSet(),
      hasLength(zones.length),
      reason: 'a band lays no zone over rows it does not hold',
    );

    session.trackFrameRangeSelection.value = const TrackFrameRangeSelection(
      trackId: _trackId,
      anchorRow: TrackRowAddress(_trackId),
      startFrame: 0,
      endFrameExclusive: 2,
      rows: [TrackRowAddress(_trackId)],
    );
    await tester.pump();
    expect(
      _key('storyboard-frame-range-selection'),
      findsOneWidget,
      reason: 'over the V row the scroll carries, and none in the band',
    );

    // The conte row: one the scroll carries, and not the V row stood on,
    // whose stood unit wears the standing wash, not the hover's.
    await tester.ensureVisible(_conteStrip);
    await tester.pumpAndSettle();
    final conte = tester.getRect(_conteStrip);
    final at = Offset(conte.left + 50, conte.center.dy);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: at - const Offset(4, 0));
    addTearDown(mouse.removePointer);
    await mouse.moveTo(at);
    await tester.pump();
    final washes = [
      for (final wash in tester.widgetList<TimelineHoverWash>(
        find.byType(TimelineHoverWash),
      ))
        if (wash.hover.value case final hover?) ?wash.washOf(hover),
    ];
    expect(
      tester
          .widget<TimelineHoverWash>(find.byType(TimelineHoverWash).first)
          .hover
          .value
          ?.row,
      LayerRowAddress(trackConteRowId(_trackId)),
      reason: '⛔전제: the conte row hovered',
    );
    expect(washes, hasLength(1), reason: 'the hover\'s wash, once');
  });

  testWidgets('the hover over the foot band stands on the words row', (
    tester,
  ) async {
    await _pump(tester, height: _short);
    final strip = tester.getRect(_row);
    final at = Offset(strip.left + 50, strip.center.dy);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: at - const Offset(4, 0));
    addTearDown(mouse.removePointer);
    await mouse.moveTo(at);
    await tester.pump();
    expect(
      tester
          .widget<TimelineHoverWash>(find.byType(TimelineHoverWash).first)
          .hover
          .value
          ?.row,
      _wordsRow,
    );
  });
}
