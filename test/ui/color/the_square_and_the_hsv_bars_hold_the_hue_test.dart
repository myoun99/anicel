import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/color/color_hsv_panel.dart';
import 'package:anicel/src/ui/color/color_square_panel.dart';
import 'package:anicel/src/ui/widgets/field_slider.dart';

/// The two views F-684-Q1 added beside the wheel and the RGB bars (유저
/// 2026-12-10: 「넷 — 휠 · 사각형 · RGB 막대 · HSV 막대」): the square,
/// saturation across and value up with the hue on a strip under it, and
/// the HSV bars. Both hold the hue through a grey as the wheel does.
void main() {
  /// [color] in a host that feeds every emission back as the colour, as
  /// the workspace does — the emissions, in order.
  Future<List<int>> pumpFed(
    WidgetTester tester,
    int color,
    Widget Function(int color, ValueChanged<int> onChanged) picker,
  ) async {
    final emitted = <int>[];
    var shown = color;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              height: 400,
              child: StatefulBuilder(
                builder: (context, setState) => picker(
                  shown,
                  (next) => setState(() {
                    emitted.add(next);
                    shown = next;
                  }),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return emitted;
  }

  HSVColor hsvOf(int color) => HSVColor.fromColor(Color(color));

  group('the square', () {
    test('its geometry: saturation across, value up, hue along the strip — '
        'each the inverse of its reading', () {
      final geometry = ColorSquareGeometry(const Size(200, 300));
      expect(geometry.side, 200, reason: 'as wide as its box');
      expect(geometry.strip.top, 200 + ColorSquareGeometry.stripGap);
      expect(geometry.svAt(Offset.zero), (0.0, 1.0), reason: 'white');
      expect(geometry.svAt(const Offset(200, 200)), (1.0, 0.0));
      expect(geometry.svAt(const Offset(-40, 900)), (0.0, 0.0), reason: 'held');
      expect(geometry.svPosition(0.25, 0.75), const Offset(50, 50));
      expect(geometry.hueAt(const Offset(0, 220)), 0);
      expect(geometry.hueAt(const Offset(100, 220)), 180);
      expect(geometry.hueAt(const Offset(200, 220)), 360);
      expect(geometry.huePosition(90).dx, 50);

      final short = ColorSquareGeometry(const Size(200, 120));
      expect(
        short.side,
        120 - ColorSquareGeometry.stripGap - ColorSquareGeometry.stripHeight,
        reason: 'a short box leaves the strip its room under the square',
      );
    });

    test('a press is the square\'s above the gap\'s middle and the strip\'s '
        'below it', () {
      final geometry = ColorSquareGeometry(const Size(200, 300));
      expect(
        geometry.regionAt(const Offset(100, 50)),
        ColorSquareRegion.square,
      );
      expect(
        geometry.regionAt(const Offset(100, 203)),
        ColorSquareRegion.square,
      );
      expect(
        geometry.regionAt(const Offset(100, 205)),
        ColorSquareRegion.hueStrip,
      );
      expect(
        geometry.regionAt(const Offset(100, 290)),
        ColorSquareRegion.none,
        reason: 'past the strip',
      );
    });

    testWidgets('a press on the square picks its saturation and value; a '
        'drag begun there stays the square\'s past the strip', (tester) async {
      final emitted = await pumpFed(
        tester,
        0xFF2050C0,
        (color, onChanged) =>
            ColorSquarePanel(color: color, onColorChanged: onChanged),
      );
      final square = find.byKey(const ValueKey<String>('color-square'));
      final box = tester.getRect(square);
      final hue = hsvOf(0xFF2050C0).hue;

      final gesture = await tester.startGesture(
        box.topLeft + Offset(box.width * 0.5, box.width * 0.25),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      final pressed = hsvOf(emitted.last);
      expect(pressed.saturation, closeTo(0.5, 0.02));
      expect(pressed.value, closeTo(0.75, 0.02));
      expect(pressed.hue, closeTo(hue, 1));

      await gesture.moveTo(box.bottomLeft + const Offset(10, -2));
      await tester.pump();
      await gesture.up();
      expect(
        hsvOf(emitted.last).value,
        0,
        reason: "the drag stayed the square's: on the strip it is the "
            "square's bottom, value none — not a hue off the strip",
      );
    });

    testWidgets('a press on the strip turns the hue and keeps saturation and '
        'value — through a grey, the hue it held', (tester) async {
      final emitted = await pumpFed(
        tester,
        0xFF2050C0,
        (color, onChanged) =>
            ColorSquarePanel(color: color, onColorChanged: onChanged),
      );
      final box = tester.getRect(
        find.byKey(const ValueKey<String>('color-square')),
      );
      final stripY = box.top + ColorSquareGeometry(box.size).stripCenterY;
      final before = hsvOf(0xFF2050C0);

      await tester.tapAt(Offset(box.left + box.width / 2, stripY));
      await tester.pump();
      final turned = hsvOf(emitted.last);
      expect(turned.hue, closeTo(180, 2));
      expect(turned.saturation, closeTo(before.saturation, 0.02));
      expect(turned.value, closeTo(before.value, 0.02));

      // Saturation to none: a grey, whose RGB says no hue at all …
      await tester.tapAt(box.topLeft + Offset(0, box.width / 2));
      await tester.pump();
      expect(hsvOf(emitted.last).saturation, 0, reason: '⛔premise: a grey');
      // … and back across: the hue is the one it held.
      await tester.tapAt(box.topLeft + Offset(box.width - 1, box.width / 2));
      await tester.pump();
      expect(hsvOf(emitted.last).hue, closeTo(180, 2));
    });
  });

  group('the HSV bars', () {
    FieldSlider bar(WidgetTester tester, String channel) =>
        tester.widget<FieldSlider>(
          find.byKey(ValueKey<String>('color-hsv-$channel')),
        );

    testWidgets('hue in whole degrees, saturation and value in whole '
        'percent — the colour\'s own', (tester) async {
      await pumpFed(
        tester,
        0xFF2050C0,
        (color, onChanged) =>
            ColorHsvPanel(color: color, onColorChanged: onChanged),
      );
      final hsv = hsvOf(0xFF2050C0);
      for (final (channel, max, value) in [
        ('h', 360, hsv.hue),
        ('s', 100, hsv.saturation * 100),
        ('v', 100, hsv.value * 100),
      ]) {
        expect(bar(tester, channel).max, max, reason: channel);
        expect(bar(tester, channel).divisions, max, reason: channel);
        expect(bar(tester, channel).value, closeTo(value, 0.001));
      }
      expect(
        find.byType(TextField),
        findsNothing,
        reason: 'the status bar types',
      );
    });

    testWidgets('🚨saturation to none and back keeps the hue — a grey says '
        'none, and the bars held it', (tester) async {
      final emitted = await pumpFed(
        tester,
        0xFF2050C0,
        (color, onChanged) =>
            ColorHsvPanel(color: color, onColorChanged: onChanged),
      );
      final hue = hsvOf(0xFF2050C0).hue;

      bar(tester, 's').onChanged!(0);
      await tester.pump();
      expect(hsvOf(emitted.last).saturation, 0, reason: '⛔premise: a grey');
      expect(bar(tester, 'h').value, closeTo(hue, 0.001));

      bar(tester, 's').onChanged!(80);
      await tester.pump();
      expect(hsvOf(emitted.last).hue, closeTo(hue, 1));
    });

    testWidgets('each bar sets its channel in its own unit — degrees, '
        'percent, percent', (tester) async {
      final emitted = await pumpFed(
        tester,
        0xFF2050C0,
        (color, onChanged) =>
            ColorHsvPanel(color: color, onColorChanged: onChanged),
      );

      bar(tester, 's').onChanged!(40);
      await tester.pump();
      expect(hsvOf(emitted.last).saturation, closeTo(0.4, 0.01));
      bar(tester, 'v').onChanged!(30);
      await tester.pump();
      expect(hsvOf(emitted.last).value, closeTo(0.3, 0.01));
      bar(tester, 'h').onChanged!(300);
      await tester.pump();
      expect(hsvOf(emitted.last).hue, closeTo(300, 2));
    });

    testWidgets('moving one bar leaves the other two alone', (tester) async {
      final emitted = await pumpFed(
        tester,
        0xFF2050C0,
        (color, onChanged) =>
            ColorHsvPanel(color: color, onColorChanged: onChanged),
      );
      final before = hsvOf(0xFF2050C0);

      bar(tester, 'h').onChanged!(30);
      await tester.pump();
      final after = hsvOf(emitted.last);
      expect(after.hue, closeTo(30, 1));
      expect(after.saturation, closeTo(before.saturation, 0.01));
      expect(after.value, closeTo(before.value, 0.01));
    });
  });
}
