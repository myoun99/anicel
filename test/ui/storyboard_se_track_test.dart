import '../helpers/screens_left_of_the_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/storyboard_panel.dart';
import 'package:anicel/src/ui/timeline/dialogue_fit_text.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_coordinate_policy.dart'
    show timelineFrameEdge;
import 'package:anicel/src/ui/timeline/timeline_se_row_visual.dart'
    show SeSpanVisual;

import '../helpers/a_move_lands.dart';
import '../helpers/named_finders.dart';
import '../helpers/storyboard_host.dart';
import 'timeline/timeline_row_chrome_probe.dart';

Cut _cut(String id, int duration) {
  return Cut(
    id: CutId(id),
    name: id,
    duration: duration,
    canvasSize: const CanvasSize(width: 640, height: 360),
    layers: [
      Layer(
        id: LayerId('$id-cel'),
        name: 'A',
        frames: const [],
        timeline: const {},
      ),
    ],
  );
}

/// A point on the storyboard's CUT row over [globalFrame] — the row that
/// owns cuts, and so the one that takes one active.
Offset _storyboardCutRowPoint(WidgetTester tester, {required int globalFrame}) {
  final panel = tester.widget<StoryboardPanel>(find.byType(StoryboardPanel));
  final row = find.byKey(
    const ValueKey<String>('storyboard-track-timeline-area-sb-se-track'),
  );
  final topLeft = tester.getTopLeft(row);
  return Offset(
    topLeft.dx + (globalFrame + 0.5) * panel.pixelsPerFrame,
    topLeft.dy + tester.getSize(row).height / 2,
  );
}

Frame _frame(String id, String name, int length, {String? seName}) => Frame(
  id: FrameId(id),
  duration: length,
  name: name,
  seName: seName,
);

/// TRACK-owned SE row on the global frame axis: an entry inside cut 1, an
/// entry CROSSING the cut-1→cut-2 boundary (frame 8), and one inside
/// cut 2 — [named] after their words.
Project _project({bool named = false}) {
  String? seName(String words) => named ? words.replaceAll('!', '') : null;
  return Project(
    id: const ProjectId('sb-se-project'),
    name: 'SB SE Project',
    createdAt: DateTime.utc(2026, 7, 8),
    tracks: [
      Track(
        id: const TrackId('sb-se-track'),
        name: 'Video',
        cuts: [_cut('cut-1', 8), _cut('cut-2', 6)],
        seLayers: [
          Layer(
            id: const LayerId('se-row-1'),
            name: 'S1',
            kind: LayerKind.se,
            frames: [
              _frame('f-one', 'One!', 3, seName: seName('One!')),
              _frame('f-cross', 'Cross!', 4, seName: seName('Cross!')),
              _frame('f-two', 'Two!', 2, seName: seName('Two!')),
            ],
            timeline: {
              1: const TimelineExposure.drawing(FrameId('f-one'), length: 3),
              6: const TimelineExposure.drawing(FrameId('f-cross'), length: 4),
              10: const TimelineExposure.drawing(FrameId('f-two'), length: 2),
            },
          ),
          Layer(
            id: const LayerId('se-row-2'),
            name: 'S2',
            kind: LayerKind.se,
            frames: const [],
            timeline: const {},
          ),
        ],
      ),
    ],
  );
}

/// The storyboard tab alone ([pumpStoryboardHost]), as the app's window of
/// 800 × 600 laid it — what the conte draws and drags of a sound is the
/// panel's. A case that walks between the two panels keeps the app.
Future<void> _openStoryboard(WidgetTester tester, Project project) async {
  await pumpStoryboardHost(tester, project, surface: const Size(640, 320));
}

void main() {
  itsTestsLeaveScreensOfTheEngine({ScreensLeft.ofAShot});
  testWidgets("tapping an S-row label selects that row of the STORYBOARD's "
      "rail — and leaves the CUT's row selection alone", (tester) async {
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: _project())),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('timeline-mode-storyboard-button')),
    );
    await tester.pumpAndSettle();

    // Nothing picked yet: the rail rests on the V row.
    expect(
      find.descendant(
        of: find.byKey(
          const ValueKey<String>('storyboard-track-label-row-sb-se-track'),
        ),
        // The lit row's name is on the row's own plate.
        matching: find.named('storyboard-selected-row'),
        matchRoot: true,
      ),
      findsOneWidget,
    );

    // Tap the row's NAME (the row also carries controls; the text is the
    // safe dead zone, like the timeline label tests).
    final label = find.byKey(
      const ValueKey<String>('storyboard-se-label-sb-se-track-1'),
    );
    await tester.tap(find.descendant(of: label, matching: find.text('S1')));
    await tester.pumpAndSettle();

    // Its marker is the timeline row's, which the S row is (I-89 ①).
    expect(
      find.descendant(
        of: label,
        matching: find.named('storyboard-selected-layer'),
      ),
      findsOneWidget,
    );
    // ONE row is selected, never two: the V row let go the moment the S
    // row took it.
    expect(
      find.named('storyboard-selected-row'),
      findsNothing,
    );
    expect(find.named('storyboard-selected-layer'), findsOneWidget);

    // The pick LANDS the editing focus (user 2026-07-29, superseding
    // #741's "row picks never move it") — and ⑭ decides WHICH cut that
    // focus is in: the playhead stands on frame 0, a cut covers it, so the
    // cut stays taken. This used to assert the opposite (the pick released
    // the cut and the timeline had no cel row to show), which was the
    // multitrack reading of the same tap.
    await tester.tap(
      find.byKey(const ValueKey<String>('timeline-mode-timeline-button')),
    );
    await tester.pumpAndSettle();
    expect(
      find.named('timeline-selected-layer'),
      findsOneWidget,
      reason: 'the cut is still active, so its rail has a selected row',
    );
  });

  // 🗣️F-358 (유저 2026-10-19): 「타임라인, 콘티패널 동일적용」 — the name
  // just before its block where the room before it holds it whole
  // (F-358-Q2 「이름칸이 통째로 들어가면 밖, 아니면 안(화면 픽셀로)」), and
  // there on no ground of its own (F-444, 10-23: 「배경 바탕색 삭제하고」).
  testWidgets('🚨a named sound with room before it wears its name just '
      'before it, one without on its head', (tester) async {
    await _openStoryboard(tester, _project(named: true));
    final perFrame = tester
        .widget<StoryboardPanel>(find.byType(StoryboardPanel))
        .pixelsPerFrame;
    Finder span(int start) => find.byKey(
      ValueKey<String>('storyboard-se-label-se-row-1-$start'),
    );
    Rect chipOf(String name) =>
        tester.getRect(find.bySemanticsLabel('SE name $name'));

    // [1, 4) has one free frame before it, [6, 10) two, [10, 12) none. The
    // chip narrows with its words (F-224), and the room is asked of the
    // chip it is: a frame holds 「One」's whole.
    expect(
      chipOf('One').width,
      lessThanOrEqualTo(perFrame),
      reason: '⛔전제: narrowed, the chip fits the one free frame',
    );
    expect(
      chipOf('One').right,
      moreOrLessEquals(tester.getRect(span(1)).left, epsilon: 0.01),
    );
    expect(
      chipOf('Cross').right,
      moreOrLessEquals(tester.getRect(span(6)).left, epsilon: 0.01),
    );
    expect(
      chipOf('Two').left,
      moreOrLessEquals(tester.getRect(span(10)).left, epsilon: 0.01),
    );

    final ground = find
        .descendant(
          of: span(6),
          matching: find.byWidgetPredicate(
            (widget) => widget is CustomPaint && widget.painter != null,
          ),
        )
        .first;
    final laid = _GroundSpy();
    tester
        .widget<CustomPaint>(ground)
        .painter!
        .paint(laid, tester.getSize(ground));
    expect(laid.colors, isEmpty, reason: 'the row shows through it');
  });

  testWidgets('the storyboard renders the TRACK SE row on the global axis: '
      'true lengths across cut ends with a ~ crossing mark', (tester) async {
    await _openStoryboard(tester, _project());

    expect(
      find.byKey(const ValueKey<String>('storyboard-se-label-sb-se-track-1')),
      findsOneWidget,
    );
    expect(find.text('S1'), findsWidgets);

    final rowFinder = find.byKey(
      const ValueKey<String>('storyboard-se-row-0-1'),
    );
    expect(rowFinder, findsOneWidget);

    final spanOne = find.byKey(
      const ValueKey<String>('storyboard-se-label-se-row-1-1'),
    );
    final spanCross = find.byKey(
      const ValueKey<String>('storyboard-se-label-se-row-1-6'),
    );
    final spanTwo = find.byKey(
      const ValueKey<String>('storyboard-se-label-se-row-1-10'),
    );
    expect(spanOne, findsOneWidget);
    expect(spanCross, findsOneWidget);
    expect(spanTwo, findsOneWidget);
    // Dialogue is painted (fitted glyphs) — read the widget fields.
    String dialogueOf(Finder span) => tester
        .widget<DialogueFitText>(
          find.descendant(of: span, matching: find.byType(DialogueFitText)),
        )
        .text;
    expect(dialogueOf(spanOne), 'One!');
    expect(dialogueOf(spanCross), 'Cross!');
    expect(dialogueOf(spanTwo), 'Two!');

    // Global placement with TRUE lengths: the crossing entry [6, 10) keeps
    // its 4 frames straight across the cut boundary at 8…
    final rowLeft = tester.getTopLeft(rowFinder).dx;
    final spanOneRect = tester.getRect(spanOne);
    final spanCrossRect = tester.getRect(spanCross);
    final spanTwoRect = tester.getRect(spanTwo);
    // Every boundary through the axis' one law (F-220), at the panel's own
    // zoom — the conte opens at 40% (7.68px, F-403), not a whole pixel.
    // ↩️A cell read off the first block's left edge, which the law had
    // already laid on a pixel.
    final pixelsPerFrame = tester
        .widget<StoryboardPanel>(find.byType(StoryboardPanel))
        .pixelsPerFrame;
    double edge(int frame) => timelineFrameEdge(frame, pixelsPerFrame);
    expect(
      spanOneRect.left - rowLeft,
      moreOrLessEquals(edge(1), epsilon: 0.01),
    );
    expect(
      spanCrossRect.left - rowLeft,
      moreOrLessEquals(edge(6), epsilon: 0.01),
    );
    expect(
      spanCrossRect.width,
      moreOrLessEquals(edge(10) - edge(6), epsilon: 0.01),
    );
    expect(
      spanTwoRect.left - rowLeft,
      moreOrLessEquals(edge(10), epsilon: 0.01),
    );
    expect(
      spanTwoRect.width,
      moreOrLessEquals(edge(12) - edge(10), epsilon: 0.01),
    );

    // …and each block tells its writing the frames it runs: the name's
    // ground reads the block's corner off them (F-270).
    int framesOf(Finder span) => tester
        .widget<SeSpanVisual>(
          find.descendant(of: span, matching: find.byType(SeSpanVisual)),
        )
        .frames;
    expect(framesOf(spanCross), 4);
    expect(framesOf(spanTwo), 2);

    // …and NO ~ continuation mark here (UI-R7 #6): the storyboard shows
    // the whole flow — the cut-scoped timeline view carries the marks.
    expect(
      find.byKey(const ValueKey<String>('storyboard-se-crossing-se-row-1-8')),
      findsNothing,
    );
  });

  testWidgets('EVERY cut\'s SE blocks carry edge grips (UI-R7 #5) and an '
      'end drag edits + previews LIVE on the strip (UI-R7 #7)', (tester) async {
    await _openStoryboard(tester, _project());

    // The active cut is cut-1, yet the cut-2 block [10,12) has BOTH grips
    // (the active-cut gate is retired).
    final grips = timelineRowChromeIds(
      tester,
      'se-row-1',
      prefix: 'storyboard',
    );
    expect(
      grips,
      containsAll([
        'block-edge-grip-start-se-row-1-2',
        'block-edge-grip-end-se-row-1-2',
      ]),
    );

    final span = find.byKey(
      const ValueKey<String>('storyboard-se-label-se-row-1-10'),
    );
    final widthBefore = tester.getSize(span).width;

    // Drag the end grip rightward and hold: the strip follows LIVE
    // through the drag-preview gate (UI-R7 #7 — it used to update only
    // on release). Stepped moves like a real pointer so the grip's
    // recognizer wins the arena over the scroll view.
    final gesture = await tester.startGesture(
      timelineRowChromeCenter(
        tester,
        'se-row-1',
        'block-edge-grip-end-se-row-1-2',
        prefix: 'storyboard',
      ),
    );
    await tester.pump();
    for (var step = 0; step < 4; step += 1) {
      await gesture.moveBy(const Offset(15, 0));
      await tester.pump();
    }
    final widthDuring = tester.getSize(span).width;
    expect(
      widthDuring,
      greaterThan(widthBefore),
      reason: 'the block stretches DURING the drag',
    );

    await gesture.up();
    await tester.pumpAndSettle();
    expect(
      tester.getSize(span).width,
      greaterThan(widthBefore),
      reason: 'the release commits the global-axis edit',
    );
  });

  testWidgets('the TIMELINE marks the crossing (UI-R7 #6): ~ at the cut '
      'end on the owning cut, ~ at the cut start (no start grip) on the '
      'next cut', (tester) async {
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: _project())),
    );
    await tester.pumpAndSettle();

    // Cut-1 active: the crossing block [6,10) runs past the cut end (8).
    expect(
      find.byKey(const ValueKey<String>('timeline-se-crossing-se-row-1-end')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('timeline-se-crossing-se-row-1-start')),
      findsNothing,
    );

    // Select cut-2 through the CUT row: taking a cut active is that row's
    // own verb (feedback #7 — an S row press moves the playhead and
    // RELEASES the cut, so it can no longer stand in for this). The
    // crossing block then spills IN — ~ at the cut start instead of a grip.
    await tester.tap(
      find.byKey(const ValueKey<String>('timeline-mode-storyboard-button')),
    );
    await tester.pumpAndSettle();
    await tester.tapAt(_storyboardCutRowPoint(tester, globalFrame: 10));
    final session = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session;
    await theMoveLands(tester, session);
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('timeline-mode-timeline-button')),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey<String>('timeline-se-crossing-se-row-1-start')),
      findsOneWidget,
    );
    // The spill block's start grip stands down; its end grip (frame 1,
    // inside cut-2) stays. The cut-2 block [10,12) keeps both.
    expect(
      find.byKey(const ValueKey<String>('timeline-se-crossing-se-row-1-end')),
      findsNothing,
    );
  });
}

/// The colours a painter lays its rounded shapes in.
class _GroundSpy implements Canvas {
  /// As 32-bit ARGB: a paint holds its colour in single precision.
  final colors = <int>[];

  @override
  void drawRRect(RRect rrect, Paint paint) =>
      colors.add(paint.color.toARGB32());

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
