import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/ui/dialogs/dialog_verb.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/widgets/anchored_popup.dart';
import 'package:anicel/src/ui/widgets/app_window.dart';
import 'package:anicel/src/ui/widgets/panel_flyout.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🗣️F-712 (유저 2026-12-15): 「마커 편집창같은 우클릭창, 창 이외 클릭하면
/// 잘 사라지는데 창 이외 드래그하면 안사라짐」 — and R27 #5 before it:
/// 「드래그든 뭐든 다른곳 조작하면 사라지도록」. Every kind of window the
/// app opens, by every press that can come down outside it.

const _win = ValueKey<String>('win');
const _under = ValueKey<String>('under');

Widget _windowOf(String name) => AppWindow(
  title: name,
  body: const SizedBox(width: 120, height: 40, key: _win),
);

/// Each kind of window, opened from [anchor] as the app opens it.
final _kinds = <String, void Function(BuildContext anchor)>{
  'a window asked through the dialog verb': (anchor) =>
      showDialogVerb<int>(anchor, (_) => _windowOf('verb')),
  'a window opened by its own showDialog': (anchor) => showDialog<int>(
    context: anchor,
    builder: (_) => _windowOf('own'),
  ),
  'a button list': (anchor) => showPanelFlyout(
    anchor,
    entries: [
      const PanelFlyoutHeader('W'),
      PanelFlyoutItem(keyValue: 'row', label: 'row', onSelected: () {}),
    ],
  ),
  'an anchored popup': (anchor) => showAnchoredPopup<void>(
    anchor,
    label: 'popup',
    width: 120,
    height: 60,
    builder: (_, _) => const SizedBox(width: 120, height: 60, key: _win),
  ),
};

/// What stands while the window is up: a header in a list, the body in
/// a window.
Finder _standing() => find.byWidgetPredicate(
  (widget) =>
      widget.key == _win ||
      (widget is Text && widget.data == 'W'),
);

const _outside = Offset(30, 570);

final _presses = <String, Future<void> Function(WidgetTester tester)>{
  'a click': (tester) => tester.tapAt(_outside),
  'a drag': (tester) async {
    final drag = await tester.startGesture(_outside);
    await tester.pump(const Duration(milliseconds: 30));
    await drag.moveBy(const Offset(140, 0));
    await tester.pump(const Duration(milliseconds: 30));
    await drag.moveBy(const Offset(0, -60));
    await tester.pump(const Duration(milliseconds: 30));
    await drag.up();
  },
  'the other button': (tester) => tester.tapAt(
    _outside,
    buttons: kSecondaryMouseButton,
    kind: PointerDeviceKind.mouse,
  ),
};

Future<void> _pumpOpener(
  WidgetTester tester,
  void Function(BuildContext anchor) open, {
  VoidCallback? underPressed,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Stack(
          children: [
            // What the press outside lands over — the canvas, a panel.
            Positioned(
              left: 0,
              top: 500,
              width: 400,
              height: 100,
              child: GestureDetector(
                key: _under,
                behavior: HitTestBehavior.opaque,
                onTapDown: (_) => underPressed?.call(),
                onPanStart: (_) => underPressed?.call(),
              ),
            ),
            Center(
              child: Builder(
                builder: (anchor) => TextButton(
                  key: const ValueKey<String>('anchor'),
                  onPressed: () => open(anchor),
                  child: const Text('open'),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
  await tester.tap(find.byKey(const ValueKey<String>('anchor')));
  await tester.pumpAndSettle();
}

void main() {
  for (final language in [AppLanguage.ko, AppLanguage.ja, AppLanguage.en]) {
    testWidgets('a screen reader says the way out of an anchored popup in the '
        'app\'s words (${language.name})', (tester) async {
      AppText.settings.value = AppLanguageSettings(programLanguage: language);
      addTearDown(() => AppText.settings.value = const AppLanguageSettings());
      await _pumpOpener(tester, _kinds['an anchored popup']!);
      expect(_standing(), findsWidgets, reason: '⛔CONTROL');
      expect(
        tester
            .widget<ModalBarrier>(find.byType(ModalBarrier).last)
            .semanticsLabel,
        AppText.strings.commonClose,
      );
    });
  }

  for (final kind in _kinds.entries) {
    group(kind.key, () {
      for (final press in _presses.entries) {
        testWidgets('closes on ${press.key} outside it, and the press '
            'reaches nothing under it', (tester) async {
          var reached = 0;
          await _pumpOpener(
            tester,
            kind.value,
            underPressed: () => reached += 1,
          );
          expect(_standing(), findsWidgets, reason: 'the window is up');

          await press.value(tester);
          await tester.pumpAndSettle();

          expect(_standing(), findsNothing);
          expect(reached, 0, reason: '「지금대로 — 닫기만 한다」');
        });
      }

      testWidgets('is gone while the press that closed it is still down', (
        tester,
      ) async {
        await _pumpOpener(tester, kind.value);

        final press = await tester.startGesture(_outside);
        await tester.pumpAndSettle();

        expect(_standing(), findsNothing);
        await press.up();
      });

      testWidgets('stays for a press inside it', (tester) async {
        await _pumpOpener(tester, kind.value);
        final inside = _standing().first;

        final drag = await tester.startGesture(tester.getCenter(inside));
        await tester.pump(const Duration(milliseconds: 30));
        await drag.moveBy(const Offset(4, 0));
        await drag.up();
        await tester.pumpAndSettle();

        expect(_standing(), findsWidgets);
      });
    });
  }

  final staying = <String, void Function(BuildContext anchor)>{
    'one that stays until it is answered': (anchor) => showDialogVerb<int>(
      anchor,
      (_) => _windowOf('stays'),
      staysUntilAnswered: true,
    ),
    'one its barrier would not dismiss': (anchor) => showDialog<int>(
      context: anchor,
      barrierDismissible: false,
      builder: (_) => _windowOf('held'),
    ),
  };
  for (final stays in staying.entries) {
    testWidgets('a window ${stays.key} stays for a drag outside it as for a '
        'click', (tester) async {
      await _pumpOpener(tester, stays.value);

      await _presses['a drag']!(tester);
      await tester.pumpAndSettle();
      await _presses['a click']!(tester);
      await tester.pumpAndSettle();

      expect(find.byKey(_win), findsOneWidget);
    });
  }

  testWidgets('a press while a window is on its way out is not the '
      'window\'s — it reaches what is under it, as the barrier lets it', (
    tester,
  ) async {
    var reached = 0;
    await _pumpOpener(
      tester,
      _kinds['a window asked through the dialog verb']!,
      underPressed: () => reached += 1,
    );

    await tester.tapAt(_outside);
    await tester.pump(const Duration(milliseconds: 20));
    expect(find.byKey(_win), findsOneWidget, reason: 'still fading out');
    await tester.tapAt(_outside);
    await tester.pumpAndSettle();

    expect(find.byKey(_win), findsNothing);
    expect(reached, 1);
  });

  testWidgets('a list opened from inside a window closes alone — the press '
      'outside both is the list\'s, not the window\'s too', (tester) async {
    await _pumpOpener(
      tester,
      (anchor) => showDialogVerb<int>(
        anchor,
        (_) => AppWindow(
          title: 'holder',
          body: Builder(
            builder: (inside) => TextButton(
              key: const ValueKey<String>('list-opener'),
              onPressed: () => showPanelFlyout(
                inside,
                entries: [const PanelFlyoutHeader('in the window')],
              ),
              child: const Text('list'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey<String>('list-opener')));
    await tester.pumpAndSettle();
    expect(find.text('in the window'), findsOneWidget);

    await _presses['a drag']!(tester);
    await tester.pumpAndSettle();

    expect(find.text('in the window'), findsNothing);
    expect(find.text('holder'), findsOneWidget);
  });
}
