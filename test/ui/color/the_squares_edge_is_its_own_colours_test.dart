import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/ui/color/color_square_panel.dart';

/// 🗣️F-757 (유저 2027-01-01): 「팔레트패널의 사각형모드의 외곽보면, 빨간색
/// 선이 보여. … 이건 선택한 색대로 선이 보이는데」 — the square is three
/// colours over one another, and the lowest showed in an edge that fell
/// between two pixels.
void main() {
  const ground = Color(0xFF202226);
  const side = 100.0;

  /// The square of [hue] with its corner at 20 + [off], a pixel of it
  /// [scale] of the picture's.
  Future<({Uint8List bytes, int width})> pictured(
    WidgetTester tester, {
    required double hue,
    required double off,
    required double scale,
  }) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: SizedBox(
            width: side,
            height: 200,
            child: ColorSquare(
              hsv: HSVColor.fromAHSV(1, hue, 0.5, 0.5),
              onChanged: (_) {},
            ),
          ),
        ),
      ),
    );
    final painter = tester
        .widget<CustomPaint>(
          find.descendant(
            of: find.byType(ColorSquare),
            matching: find.byType(CustomPaint),
          ),
        )
        .painter!;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)
      ..drawColor(ground, BlendMode.src)
      ..translate(20 + off, 20 + off)
      ..scale(scale);
    painter.paint(canvas, const Size(side, 200));
    final width = (side * scale).ceil() + 45;
    final picture = recorder.endRecording();
    return (await tester.runAsync(() async {
      final image = await picture.toImage(width, width);
      final bytes = await image.toByteData();
      image.dispose();
      picture.dispose();
      return (bytes: bytes!.buffer.asUint8List(), width: width);
    }))!;
  }

  testWidgets('🎯every pixel of the square\'s edge lies between the ground and '
      'the colour beside it, wherever the edge falls', (tester) async {
    final wrong = <String>[];
    var parted = 0;
    for (final hue in const [0.0, 120.0, 240.0]) {
      for (final scale in const [1.0, 1.25, 1.5, 2.0]) {
        for (final off in const [0.0, 0.25, 0.5, 0.75]) {
          final shot = await pictured(
            tester,
            hue: hue,
            off: off,
            scale: scale,
          );
          List<int> at(int x, int y) =>
              shot.bytes.sublist((y * shot.width + x) * 4).take(3).toList();
          final first = 20;
          final last = (20 + off + side * scale).ceil() - 1;
          final under = [
            (ground.r * 255).round(),
            (ground.g * 255).round(),
            (ground.b * 255).round(),
          ];
          // Clear of the ring that marks the colour, in the middle.
          for (final part in const [0.1, 0.25, 0.75, 0.9]) {
            final along = (20 + side * scale * part).round();
            for (final (edge, (x, y), (inX, inY)) in [
              ('left', (first, along), (first + 1, along)),
              ('right', (last, along), (last - 1, along)),
              ('top', (along, first), (along, first + 1)),
              ('bottom', (along, last), (along, last - 1)),
            ]) {
              final (here, inside) = (at(x, y), at(inX, inY));
              // One share of the colour beside it in all three, whatever it
              // is: what a neighbour's step in the gradient moves it is less
              // than [slack].
              const slack = 8;
              final share = _shareOf(here, under, inside);
              if (share > 0.05 && share < 0.95) {
                parted += 1;
              }
              for (var c = 0; c < 3; c += 1) {
                final due = under[c] + (inside[c] - under[c]) * share;
                if ((here[c] - due).abs() > slack) {
                  wrong.add(
                    '$edge at $part, hue $hue, ${scale}x + $off: $here between '
                    '$under and $inside',
                  );
                  break;
                }
              }
            }
          }
        }
      }
    }
    expect(parted, greaterThan(100), reason: '⛔premise: edges between pixels');
    expect(wrong, isEmpty);
  });
}

/// How far [here] is on the way from [from] to [to], by the nearest point of
/// that line.
double _shareOf(List<int> here, List<int> from, List<int> to) {
  var along = 0.0;
  var whole = 0.0;
  for (var c = 0; c < 3; c += 1) {
    along += (here[c] - from[c]) * (to[c] - from[c]);
    whole += (to[c] - from[c]) * (to[c] - from[c]);
  }
  return whole == 0 ? 1 : (along / whole).clamp(0.0, 1.0);
}
