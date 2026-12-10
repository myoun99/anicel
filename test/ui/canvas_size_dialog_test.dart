import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_resize_anchor.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/media_asset.dart' show MediaFitMode;
import 'package:anicel/src/ui/dialogs/canvas_size_dialog.dart';
import 'package:anicel/src/ui/widgets/panel_flyout.dart';

import '../helpers/number_pad_keyboard.dart';

void main() {
  CanvasResizeRequest? dialogResult;

  Future<void> pumpOpenDialog(
    WidgetTester tester, {
    CanvasSize initialSize = const CanvasSize(width: 1920, height: 1080),
    VoidCallback? onAdjustOnCanvas,
  }) async {
    dialogResult = null;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                dialogResult = await showDialog<CanvasResizeRequest>(
                  context: context,
                  builder: (context) => CanvasSizeDialog(
                    initialSize: initialSize,
                    onAdjustOnCanvas: onAdjustOnCanvas,
                  ),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  // ButtonStyleButton, not a concrete kind: the window shell decides
  // whether the confirm action renders filled or quiet, and the test only
  // cares whether it is enabled.
  ButtonStyleButton confirmButton(WidgetTester tester) =>
      tester.widget<ButtonStyleButton>(
        find.byKey(const ValueKey<String>('canvas-size-confirm-button')),
      );

  testWidgets('prefills the current canvas size', (tester) async {
    await pumpOpenDialog(tester);

    expect(
      theBoxsNumber(tester, 'canvas-size-width-field'),
      '1920',
    );
    expect(
      theBoxsNumber(tester, 'canvas-size-height-field'),
      '1080',
    );
  });

  testWidgets('confirms with the entered size and the center anchor default', (
    tester,
  ) async {
    await pumpOpenDialog(tester);

    await typeInTheCell(tester, 'canvas-size-width-field', '640');
    await typeInTheCell(tester, 'canvas-size-height-field', '480');
    await tester.pump();
    await tester.tap(
      find.byKey(const ValueKey<String>('canvas-size-confirm-button')),
    );
    await tester.pumpAndSettle();

    expect(
      dialogResult,
      const CanvasResizeRequest(
        size: CanvasSize(width: 640, height: 480),
        anchor: CanvasResizeAnchor.center,
      ),
    );
  });

  // F-683-Q1 b: the size is typed on the pad, so no field takes the
  // keyboard and the window opens on its yes, as every window does (F-638).
  testWidgets('the window opens on its confirm — a size typed on the pad, '
      'Enter resizes to it', (tester) async {
    await pumpOpenDialog(tester);

    await typeInTheCell(tester, 'canvas-size-width-field', '640');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(dialogResult?.size, const CanvasSize(width: 640, height: 1080));
  });

  Future<void> pickFit(WidgetTester tester, MediaFitMode fit) async {
    await tester.tap(find.byKey(const ValueKey<String>('canvas-size-fit')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(ValueKey<String>('canvas-size-fit-${fit.name}')),
    );
    await tester.pumpAndSettle();
  }

  // 🗣️I-180: 원본 크기 (born) is the default, the resize there always was.
  testWidgets('confirms with a picked fit, born by default', (tester) async {
    await pumpOpenDialog(tester);
    await tester.tap(
      find.byKey(const ValueKey<String>('canvas-size-confirm-button')),
    );
    await tester.pumpAndSettle();
    expect(dialogResult!.fit, MediaFitMode.born);

    await pumpOpenDialog(tester);
    await pickFit(tester, MediaFitMode.stretch);
    await tester.tap(
      find.byKey(const ValueKey<String>('canvas-size-confirm-button')),
    );
    await tester.pumpAndSettle();
    expect(dialogResult!.fit, MediaFitMode.stretch);
  });

  // 🗣️I-180-Q5 a: a fit stands the picture in the middle — the grid keeps
  // its place and answers no press under one.
  testWidgets('under a fit the anchor grid stays where it is and takes no '
      'press', (tester) async {
    await pumpOpenDialog(tester);
    final before = tester.getRect(
      find.byKey(const ValueKey<String>('canvas-size-anchor-bottomRight')),
    );
    await pickFit(tester, MediaFitMode.contain);
    expect(
      tester.getRect(
        find.byKey(const ValueKey<String>('canvas-size-anchor-bottomRight')),
      ),
      before,
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('canvas-size-anchor-bottomRight')),
    );
    await tester.pump();
    await tester.tap(
      find.byKey(const ValueKey<String>('canvas-size-confirm-button')),
    );
    await tester.pumpAndSettle();
    expect(dialogResult!.anchor, CanvasResizeAnchor.center);
    expect(dialogResult!.fit, MediaFitMode.contain);
  });

  testWidgets('confirms with a picked anchor', (tester) async {
    await pumpOpenDialog(tester);

    await tester.tap(
      find.byKey(const ValueKey<String>('canvas-size-anchor-bottomRight')),
    );
    await tester.pump();
    await tester.tap(
      find.byKey(const ValueKey<String>('canvas-size-confirm-button')),
    );
    await tester.pumpAndSettle();

    expect(dialogResult!.anchor, CanvasResizeAnchor.bottomRight);
    expect(dialogResult!.size, const CanvasSize(width: 1920, height: 1080));
  });

  testWidgets('disables confirm for empty or out-of-range input', (
    tester,
  ) async {
    await pumpOpenDialog(tester);

    await typeInTheCell(tester, 'canvas-size-width-field', '');
    await tester.pump();
    expect(confirmButton(tester).onPressed, isNull);

    await typeInTheCell(tester, 'canvas-size-width-field', '99999');
    await tester.pump();
    expect(confirmButton(tester).onPressed, isNull);

    await typeInTheCell(tester, 'canvas-size-width-field', '800');
    await tester.pump();
    expect(confirmButton(tester).onPressed, isNotNull);
  });

  // Pins the ceiling itself, not just "some big number is refused": the
  // number moved once (8192 -> 16384, user decision D4) and the old test
  // above stayed green through the move, because 99999 is out of range
  // either way. The numbers here are LITERAL on purpose: written as
  // ${CanvasSizeDialog.maxDimension} the test moves with the constant and
  // proves nothing about which number was agreed (verified -- it stayed
  // green when the constant was mutated back to 8192).
  testWidgets('confirm accepts 16384 and refuses 16385', (tester) async {
    await pumpOpenDialog(tester);

    for (final field in const <String>[
      'canvas-size-width-field',
      'canvas-size-height-field',
    ]) {
      await typeInTheCell(tester, field, '16384');
      await tester.pump();
      expect(
        confirmButton(tester).onPressed,
        isNotNull,
        reason: '$field must accept the agreed ceiling 16384',
      );

      await typeInTheCell(tester, field, '16385');
      await tester.pump();
      expect(
        confirmButton(tester).onPressed,
        isNull,
        reason: '$field must refuse 16385, one past the ceiling',
      );

      await typeInTheCell(tester, field, '800');
      await tester.pump();
    }
  });

  // 🗣️I-79 (유저 2026-10-06): 「프리셋은 리스트팝오버로서」.
  testWidgets('a preset picked from the list fills both fields, and the list '
      'marks the one the fields hold', (tester) async {
    await pumpOpenDialog(tester);
    expect(
      find.byKey(const ValueKey<String>('canvas-size-preset-1280x720')),
      findsNothing,
      reason: 'the presets are a list, not chips on the window',
    );

    await tester.tap(find.byKey(const ValueKey<String>('canvas-size-presets')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('canvas-size-preset-1280x720')),
    );
    await tester.pumpAndSettle();

    expect(
      theBoxsNumber(tester, 'canvas-size-width-field'),
      '1280',
    );
    expect(
      theBoxsNumber(tester, 'canvas-size-height-field'),
      '720',
    );

    final marked = [
      for (final entry in tester
          .widget<PanelFlyoutButton>(
            find.byKey(const ValueKey<String>('canvas-size-presets')),
          )
          .entriesBuilder())
        if (entry is PanelFlyoutItem && entry.selected) entry.keyValue,
    ];
    expect(marked, ['canvas-size-preset-1280x720']);
  });

  // 🗣️I-79-Q4 (유저 2026-10-08): 「용지 크기 + 영상 크기」 — A4 across at
  // 150, 200 and 300 dpi, a line, then HD · FHD · 2K · 4K; 「용지는 특히
  // 홀수만 아니면됨」.
  testWidgets('the list holds the paper sizes, a line, then the video sizes '
      '— none of them odd', (tester) async {
    await pumpOpenDialog(tester);
    final entries = tester
        .widget<PanelFlyoutButton>(
          find.byKey(const ValueKey<String>('canvas-size-presets')),
        )
        .entriesBuilder();

    expect(
      [
        for (final entry in entries)
          if (entry is PanelFlyoutItem) entry.keyValue else '—',
      ],
      [
        'canvas-size-preset-1754x1240',
        'canvas-size-preset-2340x1654',
        'canvas-size-preset-3508x2480',
        '—',
        'canvas-size-preset-1280x720',
        'canvas-size-preset-1920x1080',
        'canvas-size-preset-2560x1440',
        'canvas-size-preset-3840x2160',
      ],
    );
    for (final row in entries.whereType<PanelFlyoutItem>()) {
      final size = RegExp(r'(\d+)x(\d+)$').firstMatch(row.keyValue)!;
      expect(
        int.parse(size[1]!).isEven && int.parse(size[2]!).isEven,
        isTrue,
        reason: row.keyValue,
      );
    }
  });

  testWidgets('⛔no caption explains the anchor grid', (tester) async {
    await pumpOpenDialog(tester);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey<String>('canvas-size-dialog')),
        matching: find.textContaining('16384'),
      ),
      findsNothing,
      reason: 'the range is the fields\' to enforce, not a sentence\'s',
    );
  });

  // 🗣️I-79-Q3 (유저 2026-10-08): 「캔버스에서 조정」.
  testWidgets('🚨「캔버스에서 조정」 closes the window and opens the adjust on '
      'the canvas — and stays, greyed, where there is nothing to open', (
    tester,
  ) async {
    var opened = 0;
    await pumpOpenDialog(tester, onAdjustOnCanvas: () => opened += 1);
    await tester.tap(
      find.byKey(const ValueKey<String>('canvas-size-adjust-on-canvas')),
    );
    await tester.pumpAndSettle();

    expect(opened, 1);
    expect(
      find.byKey(const ValueKey<String>('canvas-size-dialog')),
      findsNothing,
      reason: 'the window steps aside for the canvas',
    );
    expect(dialogResult, isNull, reason: 'nothing resized from the window');

    await pumpOpenDialog(tester);
    expect(
      tester
          .widget<OutlinedButton>(
            find.byKey(const ValueKey<String>('canvas-size-adjust-on-canvas')),
          )
          .onPressed,
      isNull,
    );
  });

  testWidgets('cancel pops without a result', (tester) async {
    await pumpOpenDialog(tester);

    await tester.tap(
      find.byKey(const ValueKey<String>('canvas-size-cancel-button')),
    );
    await tester.pumpAndSettle();

    expect(dialogResult, isNull);
  });
}
