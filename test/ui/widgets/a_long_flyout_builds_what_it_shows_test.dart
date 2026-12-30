import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/widgets/panel_flyout.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🚨A LIST OF THOUSANDS BUILDS THE ROWS IT SHOWS (card
/// the-cut-list-of-a-long-film-stands-the-app, 검증 12-29): a film of 1,500
/// cuts built all 1,500 as its cut list opened, and the window answered
/// nothing for 239–296 ms. As wide as it was, every row where it was, and
/// open where the row it stands on shows.
void main() {
  const window = Size(900, 600);
  final picked = <int>[];

  setUp(picked.clear);

  PanelFlyoutItem row(int index, {String? label, bool selected = false}) =>
      PanelFlyoutItem(
        keyValue: 'row-$index',
        label: label ?? 'c$index',
        selected: selected,
        onSelected: () => picked.add(index),
      );

  Future<void> open(WidgetTester tester, List<PanelFlyoutEntry> entries) async {
    tester.view
      ..physicalSize = window
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Align(
          alignment: Alignment.topLeft,
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () => showPanelFlyout(context, entries: entries),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    // The very first frame of the list, and no more.
    await tester.pump();
  }

  Finder rowAt(int index) => find.byKey(ValueKey<String>('row-$index'));
  final rows = find.byWidgetPredicate(
    (widget) => switch (widget.key) {
      ValueKey<String>(:final value) => value.startsWith('row-'),
      _ => false,
    },
  );
  double listWidth(WidgetTester tester) => tester
      .getSize(
        find.ancestor(of: rows.first, matching: find.byType(Scrollable)),
      )
      .width;
  bool shows(WidgetTester tester, int index) {
    final box = tester.getRect(rowAt(index));
    return box.top >= 0 && box.bottom <= window.height;
  }

  testWidgets('builds no more rows than the window holds, and a few', (
    tester,
  ) async {
    await open(tester, [for (var n = 0; n < 1500; n += 1) row(n)]);

    final held = window.height ~/ flyoutRowHeight;
    expect(rows.evaluate().length, lessThan(held + 8));
    expect(shows(tester, 0), isTrue);
    expect(rowAt(1499), findsNothing);
  });

  testWidgets('its last row is where it was, and is picked there', (
    tester,
  ) async {
    await open(tester, [
      const PanelFlyoutHeader('all'),
      for (var n = 0; n < 1500; n += 1) row(n),
    ]);
    final scrolled = tester.state<ScrollableState>(find.byType(Scrollable));

    scrolled.position.jumpTo(scrolled.position.maxScrollExtent);
    await tester.pump();

    expect(shows(tester, 1499), isTrue);
    expect(
      scrolled.position.maxScrollExtent + scrolled.position.viewportDimension,
      1500 * flyoutRowHeight + 24 + 16,
      reason: 'as tall as all its rows',
    );
    expect(
      tester.getRect(rowAt(1499)).top - tester.getRect(rowAt(1498)).top,
      flyoutRowHeight,
    );
    expect(rowAt(0), findsNothing);

    await tester.tap(rowAt(1499));
    await tester.pumpAndSettle();
    expect(picked, [1499]);
    expect(rows, findsNothing);
  });

  testWidgets('every step of a scroll shows whole rows, top to bottom', (
    tester,
  ) async {
    await open(tester, [for (var n = 0; n < 200; n += 1) row(n)]);
    final position = tester
        .state<ScrollableState>(find.byType(Scrollable))
        .position;
    for (var at = 0.0; at < position.maxScrollExtent; at += 333) {
      position.jumpTo(at);
      await tester.pump();
      final view = tester.getRect(find.byType(Scrollable));
      final first = ((at - 8) / flyoutRowHeight).floor().clamp(0, 199);
      final last = ((at + view.height - 8) / flyoutRowHeight)
          .ceil()
          .clamp(1, 200);
      for (var index = first; index < last; index += 1) {
        expect(rowAt(index), findsOneWidget, reason: 'row $index at $at');
      }
    }
  });

  testWidgets('is as wide as the widest of the rows it does not show', (
    tester,
  ) async {
    const long = 'a name longer than any other in this whole list';
    PanelFlyoutItem of(int n, int at) =>
        row(n, label: n == at ? long : 'c$n');

    await open(tester, [for (var n = 0; n < 300; n += 1) of(n, 0)]);
    final shown = listWidth(tester);
    await tester.tapAt(window.bottomRight(const Offset(-1, -1)));
    await tester.pumpAndSettle();

    await open(tester, [for (var n = 0; n < 300; n += 1) of(n, 280)]);
    expect(listWidth(tester), shown);
    expect(
      tester.widget<PopupMenuItem<PanelFlyoutItem>>(rowAt(280)).value!.label,
      long,
      reason: 'built, where it stands',
    );
    expect(shows(tester, 280), isFalse);
  });

  testWidgets('a row that carries more beside a shorter name is asked too', (
    tester,
  ) async {
    PanelFlyoutItem of(int n) => PanelFlyoutItem(
      keyValue: 'row-$n',
      label: 'a middling name',
      readout: n == 250 ? 'a readout far wider than any name here' : null,
      onSelected: () {},
    );
    await open(tester, [for (var n = 0; n < 300; n += 1) of(n)]);

    expect(rowAt(250), findsOneWidget);
    final readout = tester.getRect(
      find.byKey(const ValueKey<String>('row-250-readout')),
    );
    expect(
      readout.width,
      lessThan(listWidth(tester)),
      reason: 'the list has room for it',
    );
    expect(
      tester
          .renderObject<RenderBox>(
            find.byKey(const ValueKey<String>('row-250-readout')),
          )
          .getMaxIntrinsicWidth(double.infinity),
      lessThanOrEqualTo(readout.width),
    );
  });

  testWidgets('🚨opens showing its selected row, from its first frame', (
    tester,
  ) async {
    await open(tester, [
      for (var n = 0; n < 1500; n += 1) row(n, selected: n == 700),
    ]);

    expect(rowAt(700), findsOneWidget);
    final at = tester.getRect(rowAt(700)).center.dy;
    expect(at, closeTo(window.height / 2, flyoutRowHeight));
  });

  testWidgets('its last row selected, it opens on its end', (tester) async {
    await open(tester, [
      for (var n = 0; n < 1500; n += 1) row(n, selected: n == 1499),
    ]);

    expect(shows(tester, 1499), isTrue);
    final position = tester
        .state<ScrollableState>(find.byType(Scrollable))
        .position;
    expect(position.pixels, position.maxScrollExtent);
  });

  testWidgets('one its top shows leaves it at the top, the lowest too', (
    tester,
  ) async {
    // Two rows short of the window's height: clear of the list's own edges.
    final lowest = window.height ~/ flyoutRowHeight - 2;
    await open(tester, [
      for (var n = 0; n < 1500; n += 1) row(n, selected: n == lowest),
    ]);

    expect(
      tester.state<ScrollableState>(find.byType(Scrollable)).position.pixels,
      0,
    );
  });

  testWidgets('the arrow keys walk it row by row, past what was built', (
    tester,
  ) async {
    await open(tester, [
      for (var n = 0; n < 1500; n += 1)
        // One far down is the widest, and is built from the first.
        row(n, label: n == 900 ? 'a name longer than any other' : 'c$n'),
    ]);
    await tester.pumpAndSettle();
    int? stoodOn() {
      final at = FocusManager.instance.primaryFocus?.context;
      String? key;
      at?.visitAncestorElements((element) {
        if (element.widget.key case ValueKey<String>(:final value)
            when value.startsWith('row-')) {
          key = value;
        }
        return key == null;
      });
      return key == null ? null : int.parse(key!.substring(4));
    }

    Future<void> press(LogicalKeyboardKey arrow) async {
      await tester.sendKeyEvent(arrow);
      await tester.pumpAndSettle();
    }

    await press(LogicalKeyboardKey.arrowDown);
    final first = stoodOn();
    expect(first, isNotNull, reason: '⛔premise: the keys reach the list');
    for (var step = 1; step <= 40; step += 1) {
      await press(LogicalKeyboardKey.arrowDown);
      expect(stoodOn(), first! + step);
      expect(shows(tester, first + step), isTrue);
    }
    for (var step = 39; step >= 0; step -= 1) {
      await press(LogicalKeyboardKey.arrowUp);
      expect(stoodOn(), first! + step);
      expect(shows(tester, first + step), isTrue);
    }
  });

  testWidgets('a list the window holds builds every row of it', (
    tester,
  ) async {
    await open(tester, [
      for (var n = 0; n < 10; n += 1) row(n, selected: n == 9),
    ]);

    expect(rows, findsNWidgets(10));
    expect(
      tester.state<ScrollableState>(find.byType(Scrollable)).position.pixels,
      0,
    );
  });
}
