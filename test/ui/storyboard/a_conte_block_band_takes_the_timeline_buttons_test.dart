import '../../helpers/screens_left_of_the_engine.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/frame.dart' show InbetweenMark;
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/ui/dialogs/rename_frame_dialog.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/storyboard_panel.dart';
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart';

import '../../helpers/conte_track_fixture.dart';
import '../../helpers/home_page_probes.dart';
import '../../helpers/shared_pill.dart';
import '../flyout_test_helpers.dart' show readCommandEnabled;
import '../storyboard_conte_row_probe.dart';

/// 🗣️F-186 (유저 2026-09-26): 「콘티패널 컷블록에 대한 선택범위랑 콘티블록에
/// 대한 선택범위있거든? 타임라인 버튼은 기본적으로 선택안한상태에선
/// 컷블록을 대상으로 하고, 콘티블록 선택하면 지금 편집버튼같은거
/// 활성화안되는데 활성화시키고 로직작동가능하도록」.
///
/// The conte-block band is the TRACK's band on the conte row, which holds
/// each cut's conte layer it reaches (I-73-cross-cut-sweep) — and the
/// storyboard's buttons answer it with the timeline's verbs. ↩️It was the
/// conte row's cut-local selection, the timeline's own band on the conte
/// layer the press stood the timeline on (F-187). [conteTrackProject]:
/// cut-1's conte row is three panels, [0,4) [4,8) [8,12).
void main() {
  itsTestsLeaveScreensOfTheEngine({ScreensLeft.ofAShot});
  const conteId = LayerId('cut-1-conte');
  const edit = ValueKey<String>('shared-edit-button');

  EditorSessionManager sessionOf(WidgetTester tester) =>
      tester.widget<EditorWorkspace>(find.byType(EditorWorkspace)).session;

  Future<EditorSessionManager> pumpStoryboard(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: conteTrackProject())),
    );
    await tester.pumpAndSettle();
    await openSharedPill(tester);
    await showStoryboardPanel(tester);
    return sessionOf(tester);
  }

  /// A point on the CONTE row over [globalFrame] (↩️on the V row's strip,
  /// while the conte blocks were drawn inside the cut block — I-73).
  Offset stripPoint(WidgetTester tester, int globalFrame) {
    final rect = conteRowRect(tester, conteTrackId.value);
    final pixelsPerFrame = tester
        .widget<StoryboardPanel>(find.byType(StoryboardPanel))
        .pixelsPerFrame;
    return Offset(
      rect.left + (globalFrame + 0.5) * pixelsPerFrame,
      rect.center.dy,
    );
  }

  /// Sweeps cut-1's SECOND panel, [4, 8), on the conte row.
  Future<void> sweepTheSecondPanel(WidgetTester tester) async {
    final gesture = await tester.startGesture(
      stripPoint(tester, 5),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await gesture.moveTo(stripPoint(tester, 6));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
  }

  testWidgets('with nothing selected Edit is the CUT block\'s; a conte block '
      'selected lights it for the block, and it opens the block\'s own '
      'editor', (tester) async {
    final session = await pumpStoryboard(tester);
    expect(
      StoryboardToolbarPanelContext(session).editTarget,
      isA<StoryboardEditCut>(),
      reason: '「선택안한상태에선 컷블록을 대상으로」',
    );

    await sweepTheSecondPanel(tester);
    expect(
      conteLayersInTheBand(session),
      {conteId},
      reason: 'premise: the strip swept a conte block',
    );
    expect(
      await readCommandEnabled(tester, edit),
      isTrue,
      reason: '「콘티블록 선택하면 … 편집버튼 … 활성화」',
    );

    await tapToolbarButton(tester, edit);
    expect(
      find.byType(RenameFrameDialog),
      findsOneWidget,
      reason: 'the block\'s own editor — what the timeline\'s Edit opens '
          'on that cell',
    );
    Navigator.of(tester.element(find.byType(RenameFrameDialog))).pop();
    await tester.pumpAndSettle();
  });

  testWidgets('the band\'s clipboard, X, mark and 링크 독립 are the timeline\'s '
      'answers', (tester) async {
    final session = await pumpStoryboard(tester);
    await sweepTheSecondPanel(tester);
    final timeline = TimelineToolbarPanelContext(session);

    Future<void> expectTheTimelinesAnswers() async {
      final answers = {
        'shared-cut-button': timeline.canCutRun,
        'shared-copy-button': timeline.canCopyFrame,
        'shared-paste-independent-button': timeline.canPasteIndependentFrame,
        'shared-paste-linked-button': timeline.canPasteLinkedFrame,
        'blank-exposure-button': timeline.canBlankExposure,
        'toggle-mark-one-button': timeline.canToggleMark,
        'toggle-mark-button': timeline.canToggleMark,
        'mark-every-button': timeline.canMarkEvery,
        'shared-unlink-button': timeline.canUnlink,
      };
      for (final MapEntry(:key, :value) in answers.entries) {
        expect(
          await readCommandEnabled(tester, ValueKey<String>(key)),
          value,
          reason: '$key answers the band the way the timeline does',
        );
      }
    }

    await expectTheTimelinesAnswers();
    expect(
      [
        timeline.canCutRun,
        timeline.canCopyFrame,
        timeline.canToggleMark,
        timeline.canMarkEvery,
      ],
      everyElement(isTrue),
      reason: 'LIVENESS: 잘라내기, copy and both marks are lit on the band',
    );

    // The press is the timeline's too: a copy made HERE is what the two
    // pastes then offer.
    await tapToolbarButton(
      tester,
      const ValueKey<String>('shared-copy-button'),
    );
    await expectTheTimelinesAnswers();
    expect(
      timeline.canPasteLinkedFrame,
      isTrue,
      reason: 'LIVENESS: the copy reached the clipboard, and a paste is lit',
    );
  });

  testWidgets('🗣️I-130: the ○ and the ● press the band\'s marks the way the '
      'timeline\'s do — 「타임라인 패널에만 있는 것은 콘티 패널에도」', (
    tester,
  ) async {
    final session = await pumpStoryboard(tester);
    await sweepTheSecondPanel(tester);
    Map<int, InbetweenMark> worn() => session.layers
        .firstWhere((layer) => layer.id == conteId)
        .timeline[4]!
        .breakdownMarks;
    expect(worn(), isEmpty, reason: '⛔전제: the panel wears no mark');

    await tapToolbarButton(
      tester,
      const ValueKey<String>('toggle-mark-one-button'),
    );
    final swept = worn().keys.toList();
    expect(swept, isNotEmpty, reason: 'the press marked the band');
    expect(worn().values, everyElement(InbetweenMark.one));

    await tapToolbarButton(tester, const ValueKey<String>('toggle-mark-button'));
    expect(worn().keys, swept);
    expect(worn().values, everyElement(InbetweenMark.two));
  });
}
