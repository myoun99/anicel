import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/ui/widgets/face_well.dart';
import 'package:anicel/src/ui/widgets/tile_well.dart';

/// A list's row that is a button ([TileWell]): pressed as every button is,
/// its chosen ground told by colour alone.
void main() {
  const row = ValueKey<String>('row');

  Future<void> show(
    WidgetTester tester, {
    bool selected = false,
    VoidCallback? onPressed,
  }) => tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: ListView(
          children: [
            TileWell(
              selected: selected,
              onPressed: onPressed,
              tile: ListTile(
                key: row,
                selected: selected,
                title: const Text('Row'),
              ),
            ),
            const SizedBox(height: 4000),
          ],
        ),
      ),
    ),
  );

  testWidgets('a press presses it once — a press that wandered too, and the '
      'list stays', (tester) async {
    var presses = 0;
    await show(tester, onPressed: () => presses += 1);
    await tester.tap(find.byKey(row));
    expect(presses, 1);
    await tester.drag(find.byKey(row), const Offset(0, -12));
    await tester.pumpAndSettle();
    expect(presses, 2);
    expect(
      tester.state<ScrollableState>(find.byType(Scrollable)).position.pixels,
      0,
    );
  });

  testWidgets('a key presses it, and a screen reader, which hears a button', (
    tester,
  ) async {
    final reads = tester.ensureSemantics();
    var presses = 0;
    await show(tester, onPressed: () => presses += 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(presses, 1);
    final node = tester.getSemantics(find.text('Row'));
    expect(
      node,
      matchesSemantics(
        label: 'Row',
        isButton: true,
        hasEnabledState: true,
        isEnabled: true,
        hasSelectedState: true,
        isFocusable: true,
        isFocused: true,
        hasTapAction: true,
      ),
    );
    tester.semantics.tap(find.semantics.byLabel('Row'));
    expect(presses, 2);
    reads.dispose();
  });

  testWidgets('the chosen row wears its ground, another none, and a dead one '
      'hears nothing', (tester) async {
    Color? ground() => tester.widget<FaceWell>(find.byType(FaceWell)).fill;
    await show(tester, selected: true, onPressed: () {});
    expect(
      ground(),
      Theme.of(
        tester.element(find.byKey(row)),
      ).colorScheme.surfaceContainerHigh,
    );
    await show(tester, onPressed: () {});
    expect(ground(), isNull);

    Future<MouseCursor?> cursor() async {
      final mouse = await tester.createGesture(
        kind: PointerDeviceKind.mouse,
        pointer: 1,
      );
      await mouse.addPointer(location: tester.getCenter(find.byKey(row)));
      await tester.pump();
      final shown = RendererBinding.instance.mouseTracker
          .debugDeviceActiveCursor(1);
      await mouse.removePointer();
      return shown;
    }

    expect(await cursor(), SystemMouseCursors.click);
    await show(tester);
    expect(await cursor(), SystemMouseCursors.basic);
    await tester.tap(find.byKey(row), warnIfMissed: false);
  });
}
