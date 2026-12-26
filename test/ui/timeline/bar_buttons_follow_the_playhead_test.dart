import '../../helpers/screens_left_of_the_engine.dart';
import '../../helpers/shared_pill.dart';
import 'package:flutter/material.dart';
import 'package:anicel/src/ui/widgets/app_icon_button.dart';
import 'package:anicel/src/ui/widgets/rail_glyph_button.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/panels/panel_collapsed_scope.dart';
import 'package:anicel/src/ui/playback/playback_transport_controls.dart';
import 'package:anicel/src/ui/timeline/timeline_action_toolbar.dart'
    show SharedCommandPill;
import 'package:anicel/src/ui/timeline/timeline_command_bar.dart';

/// 🚨#10 (유저 정정 2026-08-21): 「접어서 간편오버레이 상태가 됐을때,
/// **타임라인이나 스토리보드에있는 버튼**이 제대로 **인덱스에 맞춰서
/// 활성화/비활성화가 안된다.** 그거를 제대로 **버튼 싹 다** 맞춰서
/// 해달라는것」
///
/// 🎯**Measured, the fold was innocent** — and that mattered, because the
/// obvious reading (「접었을 때만 그렇다」) would have sent the fix into the
/// collapse machinery. Folded and open answered identically on every path
/// this file drives. What was actually broken was the **ruler drag**, in
/// both states alike: a committed seek fires on the RELEASE, so for the
/// whole gesture the bar showed the frame the drag began on and snapped
/// when the finger came up. While the panel is folded the command bar is
/// all that is left of it (「접으면 버튼행만 남는다」), which is why the
/// report arrived attached to the fold.
///
/// ⚠️Buttons are ENUMERATED from the tree, never listed here. 「버튼 싹 다」
/// is the ask, and a hand-written list is a list of the buttons that
/// existed the day it was written — the previous contract file's ten
/// missed fifteen, including every one this round fixed.
EditorSessionManager _sessionOf(WidgetTester tester) =>
    tester.widget<EditorWorkspace>(find.byType(EditorWorkspace)).session;

bool _isCollapsed(WidgetTester tester) => tester
    .widgetList<PanelCollapsedScope>(find.byType(PanelCollapsedScope))
    .any((scope) => scope.collapsed);

/// Every keyed, enable-able widget under the command bar.
///
/// The bar's, the transport's, which stands on the bar only while the panel
/// is folded to it, and the shared verbs' the bar opens over the canvas
/// (I-228).
Map<String, bool> _bar(WidgetTester tester) {
  final out = <String, bool>{};
  for (final bar in [
    ...find.byType(TimelineCommandBar).evaluate(),
    ...find.byType(PlaybackTransportControls).evaluate(),
    ...find.byType(SharedCommandPill).evaluate(),
  ]) {
    void visit(Element element) {
      final widget = element.widget;
      final key = widget.key;
      if (key is ValueKey<String>) {
        final enabled = switch (widget) {
          TextButton(:final onPressed) => onPressed != null,
          AppIconButtonFace(:final onPressed) => onPressed != null,
          InkWell(:final onTap) => onTap != null,
          _ => null,
        };
        if (enabled != null) {
          out[key.value] = enabled;
        }
      }
      element.visitChildren(visit);
    }

    bar.visitChildren(visit);
  }
  return out;
}

/// The ink each keyed button is actually PAINTING.
///
/// 🚨결정 3 (유저 2026-08-22, 세 번째 요청) — this file used to say it could
/// see only STATE and that 「the user watches COLOUR」. It can see colour now,
/// because a collapsed panel's tickers run: an `IconButton`'s colour crosses
/// an `AnimatedTheme`, and a muted ticker left that tween evaluating to the
/// value it held at the instant of the fold.
/// (Until 2026-09-10. The app's icon button paints its colour directly now —
/// there is no AnimatedTheme left to freeze — and this stays because the user
/// still watches COLOUR.)
///
/// ⚠️Read off the glyph's own `RichText`, not off `Icon.color` — the buttons
/// whose colour froze are exactly the ones that pass `color: null` and take
/// the icon theme. Reading `Icon.color` would have found `null` on every one
/// of them and proved nothing.
Map<String, Color?> _barInk(WidgetTester tester) {
  final out = <String, Color?>{};
  Color? inkOf(Element root) {
    Color? found;
    void look(Element element) {
      if (found != null) {
        return;
      }
      final widget = element.widget;
      // A face that draws its glyph itself holds no RichText: its ink
      // is read off the face (2026-10-25).
      if (widget is RailGlyphButton) {
        found = (element.renderObject! as RenderRailGlyphFace).debugGlyphInk;
        return;
      }
      if (widget is RichText) {
        found = widget.text.style?.color;
        return;
      }
      element.visitChildren(look);
    }

    root.visitChildren(look);
    return found;
  }

  for (final bar in [
    ...find.byType(TimelineCommandBar).evaluate(),
    ...find.byType(SharedCommandPill).evaluate(),
  ]) {
    void visit(Element element) {
      final widget = element.widget;
      final key = widget.key;
      if (key is ValueKey<String> &&
          (widget is AppIconButtonFace || widget is TextButton)) {
        out[key.value] = inkOf(element);
      }
      element.visitChildren(visit);
    }

    bar.visitChildren(visit);
  }
  return out;
}

Future<void> _pump(WidgetTester tester, {required bool storyboard}) async {
  await tester.binding.setSurfaceSize(const Size(1500, 1000));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(home: HomePage(initialProject: createDefaultProject())),
  );
  await tester.pumpAndSettle();
  await openSharedPill(tester);
  if (storyboard) {
    await tester.tap(
      find.byKey(const ValueKey<String>('timeline-mode-storyboard-button')),
    );
    await tester.pumpAndSettle();
  }
  await tester.drag(
    find.byKey(const ValueKey<String>('dock-resize-bottom')),
    const Offset(0, -420),
  );
  await tester.pumpAndSettle();
}

Future<void> _collapse(WidgetTester tester) async {
  await tester.tap(
    find.byKey(const ValueKey<String>('floating-bottom-collapse')),
  );
  await tester.pumpAndSettle();
}

void main() {
  itsTestsLeaveScreensOfTheEngine({ScreensLeft.ofAShot});
  testWidgets('a ruler DRAG moves the timeline bar, and it already reads what '
      'the release will say', (tester) async {
    await _pump(tester, storyboard: false);
    final session = _sessionOf(tester);
    session.selectFrameIndex(0);
    session.createDrawingAtCurrentFrame();
    await tester.pumpAndSettle();
    final onTheBlock = _bar(tester);
    expect(onTheBlock, isNotEmpty);

    // A SCRUB — the live ruler drag's own caller, and deliberately not a
    // committed seek: the commit is the signal the bar already had.
    session.frameScrub.scrubFrameIndex(6);
    await tester.pumpAndSettle();
    final duringDrag = _bar(tester);
    expect(
      duringDrag,
      isNot(onTheBlock),
      reason:
          'measured before the fix: NINE of twenty-five buttons sat at '
          'the drag\'s starting frame for the whole gesture',
    );

    session.selectFrameIndex(6);
    await tester.pumpAndSettle();
    expect(
      _bar(tester),
      duringDrag,
      reason:
          'and the release changes nothing — a bar that snaps on release '
          'was showing the wrong answer until then',
    );
  });

  testWidgets('the storyboard bar follows its own drag the same way', (
    tester,
  ) async {
    await _pump(tester, storyboard: true);
    final session = _sessionOf(tester);
    session.selectGlobalFrame(0);
    await tester.pumpAndSettle();
    final atStart = _bar(tester);

    session.frameScrub.scrubGlobalFrame(400);
    await tester.pumpAndSettle();
    final duringDrag = _bar(tester);
    expect(duringDrag, isNot(atStart));

    session.selectGlobalFrame(400);
    await tester.pumpAndSettle();
    final afterRelease = _bar(tester);
    // ⚠️One button legitimately waits for the release: the storyboard's 복제
    // copies the ACTIVE CUT (F-455-Q1), and a scrub in empty space is a
    // preview that has not let go of the cut yet. Its answer is about what
    // a press would do RIGHT NOW, so it must not move until the seek
    // commits — measured, not assumed.
    // ↩️The shift pair waited with it: it was anchored on the active cut
    // too, and went dark at the release — in empty space there was no cut
    // to anchor on. It is anchored on the playhead's FRAME now (F-626,
    // `CutShift`), so it reads the drag's, as the rest of the bar does.
    final movedOnRelease = [
      for (final key in afterRelease.keys)
        if (afterRelease[key] != duringDrag[key]) key,
    ];
    expect(movedOnRelease, ['shared-duplicate-button']);
    expect(
      afterRelease['push-blocks-button'],
      isTrue,
      reason: 'F-626: the cut row is pushed from empty space too',
    );
  });

  /// The fold, measured against itself: same panel, same drag, folded and
  /// open. ⚠️One app per test — the second `_pump` in a single test cannot
  /// find the region's splitter, because the first one folded it away.
  Future<void> foldReadsLikeOpen(
    WidgetTester tester, {
    required bool storyboard,
  }) async {
    await _pump(tester, storyboard: storyboard);
    final session = _sessionOf(tester);
    void toStart() =>
        storyboard ? session.selectGlobalFrame(0) : session.selectFrameIndex(0);
    void drag() =>
        storyboard ? session.frameScrub.scrubGlobalFrame(400) : session.frameScrub.scrubFrameIndex(6);

    toStart();
    if (!storyboard) {
      session.createDrawingAtCurrentFrame();
    }
    await tester.pumpAndSettle();
    final openStart = _bar(tester);
    drag();
    await tester.pumpAndSettle();
    final openDragged = _bar(tester);
    expect(openDragged, isNot(openStart), reason: 'the drag moves something');

    await _collapse(tester);
    expect(_isCollapsed(tester), isTrue, reason: 'really folded');
    toStart();
    await tester.pumpAndSettle();
    expect(
      _bar(tester),
      openStart,
      reason:
          'folded at the start frame must read like open at it — button '
          'by button, so a single frozen one names itself',
    );

    drag();
    await tester.pumpAndSettle();
    expect(
      _bar(tester),
      openDragged,
      reason:
          'and folded MID-DRAG must read like open mid-drag. This is the '
          'pair that says the fold is innocent: if the two ever diverge, '
          'the collapse machinery has started eating a signal',
    );
  }

  testWidgets(
    'the folded TIMELINE bar reads exactly like the open one',
    (tester) => foldReadsLikeOpen(tester, storyboard: false),
  );

  testWidgets(
    'the folded STORYBOARD bar reads exactly like the open one',
    (tester) => foldReadsLikeOpen(tester, storyboard: true),
  );

  /// 🚨결정 3 (유저 2026-08-22) — 「아직도 접기 직전의 인덱스 상태 기준으로
  /// 활성/비활성 **색**. **내부 로직 자체는 제대로 작동**하니 **겉모습만**
  /// 갱신 안 되는 듯」
  ///
  /// The state tests above were green while the user was still looking at
  /// the wrong colours, which is the whole reason this one exists. A
  /// collapsed panel's ticker was muted, so every `AnimatedTheme` under it
  /// held the tint it had at the moment of the fold.
  testWidgets('and folded, the bar\'s COLOUR follows too — the half the '
      'state tests could not see', (tester) async {
    await _pump(tester, storyboard: false);
    final session = _sessionOf(tester);
    session.selectFrameIndex(0);
    session.createDrawingAtCurrentFrame();
    await tester.pumpAndSettle();

    await _collapse(tester);
    expect(_isCollapsed(tester), isTrue, reason: 'really folded');

    session.selectFrameIndex(0);
    await tester.pumpAndSettle();
    final onState = _bar(tester);
    final onInk = _barInk(tester);
    expect(onInk, isNotEmpty, reason: 'the bar paints something');

    session.selectFrameIndex(6);
    await tester.pumpAndSettle();
    final offState = _bar(tester);
    final offInk = _barInk(tester);

    // ⚠️NOT `expect(offInk, isNot(onInk))`. That passed with the bug still
    // in — a handful of buttons bake their colour at build time (accent and
    // danger pass `Icon.color`; the comma buttons animate in zero time), so
    // ONE of those moving satisfied a whole-map comparison while every
    // frozen button stayed frozen. Measured, not assumed: the mutation ran
    // green.
    final flipped = [
      for (final key in onState.keys)
        if (offState[key] != null && offState[key] != onState[key]) key,
    ];
    expect(
      flipped,
      isNotEmpty,
      reason: 'the premise: stepping off the block does disable something',
    );
    for (final key in flipped) {
      expect(
        offInk[key],
        isNot(onInk[key]),
        reason: '$key changed what it DOES and not how it LOOKS — 「내부 '
            '로직 자체는 제대로 작동하니 겉모습만 갱신 안 되는 듯」, in one '
            'button. Every entry here is a button the user would see lying',
      );
    }
  });
}
