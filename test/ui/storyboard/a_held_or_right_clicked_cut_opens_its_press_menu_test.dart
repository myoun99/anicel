import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/app_input_settings.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_camera_row.dart' show trackCameraRowId;
import 'package:anicel/src/ui/dialogs/rename_cut_dialog.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/shortcuts/editor_action_registry.dart';
import 'package:anicel/src/ui/widgets/app_icon_button.dart';
import 'package:anicel/src/ui/widgets/panel_flyout.dart';

import '../../helpers/storyboard_host.dart';
import '../storyboard_cut_block_probe.dart';

/// 🗣️I-188 (유저 2026-12-02): 「일단은 컷블록 우클릭하면 컷버튼안에있는 컷
/// 이름변경, 메모편집, 레이어마크, 컷 설정 … 등등 가능하게. 다만 추가로
/// 공용알약에 있는것도 표시 … 레이어에도 동일하게 … 프레임도 마찬가지」 — on
/// the CONTE: a cut block, a row's head and a row's frame, right-clicked or
/// held, open their noun's menu (I-188-Q3 a: 「셋 다 두 패널 모두 한 번에」).
/// The timeline's half: `a_held_or_right_clicked_row_opens_its_press_menu_test`.
void main() {
  Future<EditorSessionManager> pumpTwoCuts(WidgetTester tester) async {
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
    );
    session.cutVerbs.createCut();
    addTearDown(session.dispose);
    await pumpStoryboardHostOn(
      tester,
      session,
      surface: const Size(1600, 900),
      pixelsPerFrame: 12,
      sharedPill: true,
    );
    return session;
  }

  Track trackOf(EditorSessionManager session) =>
      session.repository.requireProject().tracks.first;

  testWidgets('a right-click on a cut block opens the cut\'s menu: the shared '
      'pill\'s buttons, the cut button\'s list without the rename the shared '
      'Edit already does, then the new cut — and Edit renames THAT cut', (
    tester,
  ) async {
    final session = await pumpTwoCuts(tester);
    final second = trackOf(session).cuts[1];
    final shared = _sharedActions(tester);
    final nameList = await _nameCellRows(tester, 'cut-menu-button');
    final renames = [
      for (final item in nameList)
        if (item.shortcuts.contains(EditorActionIds.cutRename)) item.keyValue,
    ];
    expect(shared, hasLength(11), reason: '⛔premise: the pill is drawn');
    expect(renames, isNotEmpty, reason: '⛔premise: the cut button lists it');

    await _rightClick(tester, cutBlockCenter(tester, second.id.value));

    final keys = [for (final item in _menuRows(tester)) item.keyValue];
    expect(keys.take(shared.length), shared);
    expect(keys.sublist(shared.length, keys.length - 1), [
      for (final item in nameList)
        if (!renames.contains(item.keyValue)) item.keyValue,
    ]);
    expect(keys.last, 'new-cut-button');
    expect(_headings(tester), isEmpty, reason: '「항목이름 안띄우도록」');
    expect(session.activeCutId, second.id, reason: 'it stood on the cut');

    await tester.tap(_menuRow('shared-edit-button'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<RenameCutDialog>(find.byType(RenameCutDialog))
          .initialName,
      second.name,
    );
  });

  // 🗣️F-676 (유저 2026-12-09): 「우클릭 시 앱이 만든 선택범위만
  // 지우도록」 — the cuts the hand selected are not the press's.
  testWidgets('🗣️I-188-Q7 「모든 우클릭 메뉴에 같은 규칙으로 하자」: the cut '
      'block\'s menu, opened inside the cuts selected and closed with '
      'nothing chosen, leaves them — and the cut stood on stays', (
    tester,
  ) async {
    final session = await pumpTwoCuts(tester);
    final first = trackOf(session).cuts.first;
    session.updateStoryboardCutSelectionByFrame(
      anchorGlobalFrame: 0,
      headGlobalFrame: 1,
    );
    await tester.pumpAndSettle();

    await _rightClick(tester, cutBlockCenter(tester, first.id.value));
    expect(
      session.storyboardRows.storyboardSelectedCutIds,
      [first.id],
      reason: '⛔premise: a press inside the selection keeps it',
    );
    final stoodOn = session.activeCutId;

    await _dismiss(tester);
    expect(session.storyboardRows.storyboardSelectedCutIds, [first.id]);
    expect(session.activeCutId, stoodOn);
  });

  // 🗣️F-709 (유저 2026-12-15): 「버튼안의 제스처만 인식하도록」 — a cut, and a
  // row's frame, is the button whoever's the finger is: the edit drag's
  // where one finger draws (결정 10), the scroll's where it does anything
  // else. 🐛(card a-finger-dragged-off-its-cell-still-opens-the-frame-menu,
  // 검증 12-17 갤탭): under 넘기기 the scroll's finger opened the menu.
  for (final (oneFinger, settings) in [
    ('그리기', AppInputSettings.testCorpusBaseline),
    ('넘기기', const AppInputSettings()),
  ]) {
    group('one finger set to $oneFinger', () {
      setUp(() => AppInput.settings.value = settings);

      /// A finger held 2 px short of [edge] and crept 4 px over it.
      Future<void> creepOver(WidgetTester tester, Offset edge) async {
        final hand = await tester.startGesture(
          edge - const Offset(2, 0),
          kind: PointerDeviceKind.touch,
        );
        await hand.moveBy(const Offset(4, 0));
        await tester.pump(
          kLongPressTimeout + const Duration(milliseconds: 50),
        );
        await tester.pump();
        expect(_menuRows(tester), isEmpty);
        await hand.up();
        await tester.pumpAndSettle();
      }

      testWidgets('🎯a touch held on a cut that crept onto the next one '
          'opens no menu', (tester) async {
        final session = await pumpTwoCuts(tester);
        final cuts = trackOf(session).cuts;
        final first = cutBlockScreenRect(tester, cuts.first.id.value);
        expect(
          cutBlockScreenRect(tester, cuts.last.id.value).left,
          first.right,
          reason: '⛔premise: the two cuts meet',
        );
        await creepOver(tester, Offset(first.right, first.center.dy));
      });

      testWidgets('…nor on an S row\'s frame crept into the next', (
        tester,
      ) async {
        final session = await pumpTwoCuts(tester);
        final sRow = find.byKey(
          ValueKey<String>(
            'storyboard-se-press-${trackOf(session).seLayers.first.id}',
          ),
        );
        // 12 px a frame: frame 2 ends 36 px along.
        await creepOver(tester, tester.getTopLeft(sRow) + const Offset(36, 8));
      });
    });
  }

  // Under 그리기 the frame crossed is the cut row's own drag's first step.
  testWidgets('🎯under 넘기기, a touch that crossed a frame inside its cut '
      'opens the cut\'s menu — the cut is the button', (tester) async {
    AppInput.settings.value = const AppInputSettings();
    final session = await pumpTwoCuts(tester);
    final first = cutBlockScreenRect(
      tester,
      trackOf(session).cuts.first.id.value,
    );
    // 12 px a frame: frame 1 ends 24 px into the cut.
    expect(first.width, greaterThan(48), reason: '⛔premise');
    final hand = await tester.startGesture(
      Offset(first.left + 22, first.center.dy),
      kind: PointerDeviceKind.touch,
    );
    await hand.moveBy(const Offset(4, 0));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    await tester.pump();
    expect(_menuRows(tester), isNotEmpty);
    await hand.up();
    await tester.pumpAndSettle();
  });

  testWidgets('a touch held on a cut block opens the same menu', (
    tester,
  ) async {
    final session = await pumpTwoCuts(tester);
    final first = trackOf(session).cuts.first;

    final hand = await tester.startGesture(
      cutBlockCenter(tester, first.id.value),
      kind: PointerDeviceKind.touch,
    );
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    await tester.pump();
    final keys = [for (final item in _menuRows(tester)) item.keyValue];
    expect(keys, isNotEmpty);
    expect(keys.last, 'new-cut-button');
    await hand.up();
    await tester.pumpAndSettle();
    expect(_menuRows(tester), isNotEmpty, reason: 'the release took nothing');
  });

  testWidgets('a right-click on a row\'s head opens the row\'s menu, and the '
      'row is what its verbs take — the V row, an S row and the camera row, '
      'whose address is no layer of a cut', (tester) async {
    final session = await pumpTwoCuts(tester);
    final track = trackOf(session);
    final se = track.seLayers.first;

    await _rightClick(
      tester,
      tester.getCenter(
        find.byKey(ValueKey<String>('storyboard-track-label-${track.id.value}')),
      ),
    );
    expect(
      [for (final item in _menuRows(tester)) item.keyValue].last,
      'timeline-toolbar-add-layer-button',
    );
    expect(session.rowSelection.value, [TrackRowAddress(track.id)]);
    await _dismiss(tester);

    await _rightClick(
      tester,
      tester.getCenter(
        find.descendant(
          of: find.byKey(
            ValueKey<String>('storyboard-se-label-${track.id.value}-1'),
          ),
          matching: find.text(se.name),
        ),
      ),
    );
    expect(
      [for (final item in _menuRows(tester)) item.keyValue].last,
      'timeline-toolbar-add-layer-button',
    );
    expect(session.rowSelection.value, [LayerRowAddress(se.id)]);
    await _dismiss(tester);

    await _rightClick(
      tester,
      tester.getCenter(
        find.byKey(
          ValueKey<String>('storyboard-camera-label-${track.id.value}'),
        ),
      ),
    );
    expect(session.rowSelection.value, [
      LayerRowAddress(trackCameraRowId(track.id)),
    ]);
  });

  testWidgets('a row\'s frame opens the frame\'s menu — right-clicked on an '
      'S row, held on the transition row', (tester) async {
    final session = await pumpTwoCuts(tester);
    final track = trackOf(session);

    final sRow = find.byKey(
      ValueKey<String>('storyboard-se-press-${track.seLayers.first.id}'),
    );
    await _rightClick(tester, tester.getTopLeft(sRow) + const Offset(30, 8));
    expect(
      [for (final item in _menuRows(tester)) item.keyValue].last,
      'pull-blocks-button',
    );
    await _dismiss(tester);

    final transition = find.byKey(
      ValueKey<String>(
        'storyboard-transition-press-${track.transitionLayer.id}',
      ),
    );
    final hand = await tester.startGesture(
      tester.getTopLeft(transition) + const Offset(30, 8),
      kind: PointerDeviceKind.touch,
    );
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    await tester.pump();
    expect(
      [for (final item in _menuRows(tester)) item.keyValue].last,
      'pull-blocks-button',
    );
    await hand.up();
    await tester.pumpAndSettle();
  });
}

Future<void> _rightClick(WidgetTester tester, Offset at) async {
  final hand = await tester.startGesture(
    at,
    kind: PointerDeviceKind.mouse,
    buttons: kSecondaryMouseButton,
  );
  await tester.pump();
  await hand.up();
  await tester.pumpAndSettle();
}

Future<void> _dismiss(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.escape);
  await tester.pumpAndSettle();
  expect(_menuRows(tester), isEmpty, reason: '⛔premise: it closed');
}

/// The open menu's rows, top to bottom.
List<PanelFlyoutItem> _menuRows(WidgetTester tester) => [
  for (final item in tester.widgetList<PopupMenuItem<PanelFlyoutItem>>(
    find.byType(PopupMenuItem<PanelFlyoutItem>),
  ))
    ?item.value,
];

/// The open menu's headings — the rows with no item behind them.
List<Widget> _headings(WidgetTester tester) => [
  for (final item in tester.widgetList<PopupMenuItem<PanelFlyoutItem>>(
    find.byType(PopupMenuItem<PanelFlyoutItem>),
  ))
    if (item.value == null) item,
];

Finder _menuRow(String key) => find.byWidgetPredicate(
  (widget) =>
      widget is PopupMenuItem<PanelFlyoutItem> &&
      widget.key == ValueKey<String>(key),
);

/// The keys of the buttons the shared pill draws, in order — the press
/// menu's first rows, its 색 편집 ▸ the last of them (🗣️I-188-Q5: 「셋 다
/// 넣는다」; ↩️the approved drawing had left that door out).
List<String> _sharedActions(WidgetTester tester) => [
  for (final button in tester.widgetList<AppIconButton>(
    find.descendant(
      of: find.byKey(const ValueKey<String>('timeline-toolbar-shared-group')),
      matching: find.byType(AppIconButton),
      skipOffstage: false,
    ),
  ))
    button.keyValue,
];

/// The rows the name cell [buttonKey] opens — opened by a tap and closed
/// again.
Future<List<PanelFlyoutItem>> _nameCellRows(
  WidgetTester tester,
  String buttonKey,
) async {
  await tester.tap(find.byKey(ValueKey<String>(buttonKey)));
  await tester.pumpAndSettle();
  final rows = _menuRows(tester);
  await _dismiss(tester);
  return rows;
}
