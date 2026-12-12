import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/ui/sheet/sheet_text_edit_layer.dart';

/// Card text-fields-share-one-set-of-habits: a sheet's words opened as
/// every edit opened in place opens ([InPlaceEdit], F-353) — taking the
/// keyboard from whoever holds it. ↩️They opened by `autofocus`, which takes
/// it from nobody: with another field holding it, what was typed went there.
void main() {
  testWidgets('🚨the sheet\'s field takes the keyboard from the field that '
      'held it, and hands it back as it goes', (tester) async {
    final holder = FocusNode(debugLabel: 'holder');
    addTearDown(holder.dispose);
    final committed = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              Positioned.fill(
                child: SheetTextEditLayer(
                  viewport: CanvasViewport(zoom: 2, panX: 10, panY: 20),
                  fieldKey: 'field',
                  barrierKey: 'barrier',
                  targets: [
                    SheetTextTarget(
                      keyValue: 'target',
                      box: const Rect.fromLTWH(0, 0, 100, 40),
                      textRect: const Rect.fromLTWH(4, 4, 92, 32),
                      text: 'A',
                      style: const TextStyle(fontSize: 8),
                      onCommitted: committed.add,
                    ),
                  ],
                ),
              ),
              Positioned(
                left: 400,
                top: 400,
                width: 200,
                child: TextField(focusNode: holder),
              ),
            ],
          ),
        ),
      ),
    );
    holder.requestFocus();
    await tester.pumpAndSettle();
    expect(holder.hasPrimaryFocus, isTrue);

    await tester.tap(find.byKey(const ValueKey<String>('target')));
    await tester.pumpAndSettle();
    final field = find.byKey(const ValueKey<String>('field'));
    expect(
      tester.widget<TextField>(field).focusNode!.hasPrimaryFocus,
      isTrue,
      reason: 'the keyboard is the open field\'s',
    );
    tester.testTextInput.enterText('B');
    await tester.pump();
    expect(tester.widget<TextField>(field).controller!.text, 'B');

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(field, findsNothing);
    expect(committed, isEmpty, reason: 'Escape takes it back');
    expect(
      holder.hasPrimaryFocus,
      isTrue,
      reason: 'the field held the keyboard until it went, and it went back',
    );
  });
}
