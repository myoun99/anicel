import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/ui/cut_command_group.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timeline/frame_ruler_view.dart';
import 'package:anicel/src/ui/timeline/timeline_drag_preview.dart';
import 'package:anicel/src/ui/widgets/drag_value_label.dart';

import '../../helpers/number_pad_keyboard.dart';

/// 🗣️H105 (유저 2026-11-30): 「엔드라인을 숫자로 직접 변경할수있게. 컷 버튼
/// 안」. The cut button's menu holds the active cut's end line as the app's
/// number box — dragged, stepped or typed — and what it writes is the
/// line's own drag on the cut's end: one undo, the line live while a drag
/// runs.
void main() {
  const box = 'cut-end-line';

  Future<EditorSessionManager> openTheCutMenu(WidgetTester tester) async {
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
    );
    addTearDown(session.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(child: CutCommandGroup(session: session)),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey<String>('cut-menu-button')));
    await tester.pumpAndSettle();
    return session;
  }

  /// The number box whose face is keyed [key].
  DragValueLabel theBox(WidgetTester tester, [String key = box]) =>
      tester.widget<DragValueLabel>(
        find.ancestor(
          of: find.byKey(ValueKey<String>(key)),
          matching: find.byType(DragValueLabel),
        ),
      );

  testWidgets('🎯the box says the frame the active cut ends after, and a '
      'frame typed there is where it ends — one undo takes it back', (
    tester,
  ) async {
    final session = await openTheCutMenu(tester);
    final cut = session.activeCutOrNull!.id;
    final before = session.activeCutOrNull!.duration;
    final steps = session.historyManager.undoCount;
    expect(theBox(tester).text, '$before');
    expect(theBox(tester).enabled, isTrue);

    await typeOnThePad(tester, box, '${before + 6}');

    expect(session.cutById(cut)!.duration, before + 6);
    expect(session.historyManager.undoCount, steps + 1);
    expect(session.dragPreview.value, isNull, reason: 'no drag left open');
    expect(theBox(tester).text, '${before + 6}');

    session.undo();
    await tester.pump();
    expect(session.cutById(cut)!.duration, before);
    expect(theBox(tester).text, '$before');
  });

  testWidgets('a frame typed shorter takes the end in; the same frame '
      'changes nothing', (tester) async {
    final session = await openTheCutMenu(tester);
    final cut = session.activeCutOrNull!.id;
    final before = session.activeCutOrNull!.duration;
    final steps = session.historyManager.undoCount;

    await typeOnThePad(tester, box, '$before');
    expect(session.historyManager.undoCount, steps, reason: 'nothing moved');

    await typeOnThePad(tester, box, '${before - 4}');
    expect(session.cutById(cut)!.duration, before - 4);
  });

  testWidgets('a drag on the box is the line\'s drag: shown live, written '
      'once when it is let go', (tester) async {
    final session = await openTheCutMenu(tester);
    final cut = session.activeCutOrNull!.id;
    final before = session.activeCutOrNull!.duration;
    final steps = session.historyManager.undoCount;
    final face = find.byKey(const ValueKey<String>(box));

    final hand = await tester.startGesture(
      tester.getCenter(face),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    // Two moves, a frame apart: each is the hand's travel since the last,
    // and the line goes the whole way.
    for (final _ in [1, 2]) {
      await hand.moveBy(const Offset(16, 0));
      await tester.pump();
      await tester.pump();
    }

    expect(session.dragPreview.value, isA<CutTrimDragPreview>());
    expect(theBox(tester).text, '${before + 4}', reason: 'live');
    expect(
      session.cutById(cut)!.duration,
      before,
      reason: 'nothing written while the hand is down',
    );

    await hand.up();
    await tester.pumpAndSettle();
    expect(session.cutById(cut)!.duration, before + 4);
    expect(session.historyManager.undoCount, steps + 1);
    expect(session.dragPreview.value, isNull);
  });

  testWidgets('🎯under the ruler\'s seconds view the line reads as every '
      'length does — its seconds and its koma, each a number of its own '
      '(I-24) — and either sets where it stands', (tester) async {
    final session = await openTheCutMenu(tester);
    final cut = session.activeCutOrNull!.id;
    final fps = session.projectSettings.projectFrameRate.countingBase;
    await typeOnThePad(tester, box, '${fps + 3}');

    session.panelViews.rulerView.value = FrameRulerView.secondsPlusFrames;
    await tester.pump();
    expect(find.byKey(const ValueKey<String>(box)), findsNothing);
    expect(theBox(tester, '$box-seconds').text, '1');
    expect(theBox(tester, '$box-koma').text, '3');

    await typeOnThePad(tester, '$box-koma', '5');
    expect(session.cutById(cut)!.duration, fps + 5, reason: 'the koma');
    await typeOnThePad(tester, '$box-seconds', '2');
    expect(session.cutById(cut)!.duration, 2 * fps + 5, reason: 'seconds');

    // A drag on the seconds moves the line a second a unit.
    final hand = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey<String>('$box-seconds'))),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await hand.moveBy(const Offset(8, 0));
    await tester.pump();
    await tester.pump();
    expect(theBox(tester, '$box-seconds').text, '3', reason: 'live');
    await hand.up();
    await tester.pumpAndSettle();
    expect(session.cutById(cut)!.duration, 3 * fps + 5);
  });
}
