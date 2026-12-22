import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/storyboard_tab_host.dart';

import '../../helpers/app_shortcuts.dart';
import '../../helpers/home_page_probes.dart';
import '../../helpers/the_bottom_panel_up.dart';
import '../../helpers/until_the_panel_pictures_land.dart';

/// 🗣️H76 (card no-conte-layer-shows-the-add-button): 「콘티에서 콘티
/// 레이어를 지우면 콘티 행의 + 버튼이 아니라 빈 공간이 된다」 — the way
/// there, in the conte tab, end to end: the conte row's head dragged
/// selects its row (a press stands on it, in both rails), Delete asks, and
/// what the window confirms takes the cut's conte layer.
void main() {
  EditorSessionManager sessionOf(WidgetTester tester) =>
      tester.widget<EditorWorkspace>(find.byType(EditorWorkspace)).session;

  Finder keyed(RegExp pattern) => find.byWidgetPredicate(
    (widget) =>
        widget.key is ValueKey<String> &&
        pattern.hasMatch((widget.key! as ValueKey<String>).value),
  );

  List<LayerKind> kinds(EditorSessionManager session) => [
    for (final layer in session.layers) layer.kind,
  ];

  testWidgets('the conte row\'s head dragged, then Delete and its window, '
      'takes the cut\'s conte layer', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(home: HomePage()));
    await tester.pumpAndSettle();
    await pullTheBottomPanelUp(tester);
    await useAnicelKeys(tester);
    final session = sessionOf(tester);
    await showStoryboardPanel(tester);

    // The cut's + — over the cut's first frames, not the row's.
    final row = tester.getRect(keyed(RegExp('^storyboard-conte-create-')));
    await tester.tapAt(Offset(row.left + 12, row.center.dy));
    await tester.pumpAndSettle();
    expect(
      kinds(session),
      contains(LayerKind.storyboard),
      reason: '⛔premise: the + made the cut its conte layer',
    );

    final head = tester.getCenter(keyed(RegExp('^storyboard-conte-label-')));
    final drag = await tester.startGesture(
      head,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump(const Duration(milliseconds: 20));
    await drag.moveBy(const Offset(0, -30));
    await tester.pump();
    await drag.moveBy(const Offset(0, 30));
    await tester.pump();
    await drag.up();
    await tester.pumpAndSettle();
    expect(
      session.rowsHoldWhatDeleteTakes,
      isTrue,
      reason: 'the dragged head selected its row — the cut\'s conte layer',
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pumpAndSettle();
    final confirm = find.byKey(
      const ValueKey<String>('delete-layer-confirm-button'),
    );
    expect(confirm, findsOneWidget, reason: 'Delete asks before a row goes');
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(
      kinds(session),
      isNot(contains(LayerKind.storyboard)),
      reason: 'the conte layer went with its row',
    );
    await untilThePanelPicturesLand(
      tester,
      tester
          .widget<StoryboardTabHost>(find.byType(StoryboardTabHost))
          .thumbnails!,
    );
  });
}
