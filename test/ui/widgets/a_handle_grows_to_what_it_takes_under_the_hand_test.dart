import 'dart:ui' show ImageByteFormat, PictureRecorder;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/ui/widgets/handle_mark.dart';

/// 🚨★★★**A HANDLE IS TAKEN IN 16px, DRAWN SMALL AT REST, AND AS BIG AS IT
/// IS TAKEN WHILE THE HAND IS ON IT** — every handle the app draws (H79).
///
/// 🗣️유저 2026-11-24: 「변형도구 꼭짓점의 사각형, 일단 범위 더 크게하고,
/// 평소엔 작다가(인식박스크기는 동일) 호버되있거나 조작중에 인식박스크기만큼
/// 커지도록」 · H79-Q1 「동그란 점도 같이」 · H79-Q2 「16px」.
void main() {
  const at = Offset(40, 40);

  group('what a press takes', () {
    test('a square is taken in the 16px box round it, and not past it', () {
      for (final on in const [
        Offset.zero,
        Offset(7.5, 7.5),
        Offset(-8, -8),
        Offset(7.9, 0),
      ]) {
        expect(
          handleMarkTakes(HandleMarkShape.square, at, at + on),
          isTrue,
          reason: '$on',
        );
      }
      for (final off in const [Offset(8.5, 0), Offset(0, -8.5)]) {
        expect(
          handleMarkTakes(HandleMarkShape.square, at, at + off),
          isFalse,
          reason: '$off',
        );
      }
    });

    test('a disc is taken in the disc that box holds — not its corners', () {
      expect(
        handleMarkTakes(HandleMarkShape.disc, at, at + const Offset(0, 8)),
        isTrue,
      );
      expect(
        handleMarkTakes(HandleMarkShape.disc, at, at + const Offset(6, 6)),
        isFalse,
        reason: 'inside the box, outside the disc',
      );
      expect(
        handleMarkTakes(HandleMarkShape.square, at, at + const Offset(6, 6)),
        isTrue,
      );
    });
  });

  /// The box of every pixel the mark puts down, on an 80×80 sheet.
  Future<Rect> painted(
    WidgetTester tester, {
    required HandleMarkShape shape,
    required bool underHand,
  }) async {
    final recorder = PictureRecorder();
    paintHandleMark(
      Canvas(recorder),
      at,
      shape: shape,
      underHand: underHand,
      fill: const Color(0xFFFFFFFF),
      ink: const Color(0xFFFF0000),
    );
    final picture = recorder.endRecording();
    late Rect box;
    await tester.runAsync(() async {
      final image = await picture.toImage(80, 80);
      final data = await image.toByteData(format: ImageByteFormat.rawRgba);
      final bytes = data!.buffer.asUint8List();
      var left = 80;
      var top = 80;
      var right = -1;
      var bottom = -1;
      for (var y = 0; y < 80; y += 1) {
        for (var x = 0; x < 80; x += 1) {
          if (bytes[(y * 80 + x) * 4 + 3] == 0) {
            continue;
          }
          if (x < left) left = x;
          if (x > right) right = x;
          if (y < top) top = y;
          if (y > bottom) bottom = y;
        }
      }
      image.dispose();
      box = Rect.fromLTRB(
        left.toDouble(),
        top.toDouble(),
        right + 1.0,
        bottom + 1.0,
      );
    });
    picture.dispose();
    return box;
  }

  void sameBox(Rect drawn, Rect taken, String what) {
    // Within the pixel an anti-aliased edge spills into.
    for (final (a, b, edge) in [
      (drawn.left, taken.left, 'left'),
      (drawn.top, taken.top, 'top'),
      (drawn.right, taken.right, 'right'),
      (drawn.bottom, taken.bottom, 'bottom'),
    ]) {
      expect(a, closeTo(b, 1), reason: '$what: $edge — $drawn vs $taken');
    }
  }

  for (final shape in HandleMarkShape.values) {
    testWidgets('🎯${shape.name}: under the hand it is drawn across the box '
        'it is taken in', (tester) async {
      sameBox(
        await painted(tester, shape: shape, underHand: true),
        handleGrabBox(at),
        shape.name,
      );
    });

    testWidgets('🎯${shape.name}: at rest it is drawn 9px across, its line '
        'on its edge — smaller than it is taken', (tester) async {
      sameBox(
        await painted(tester, shape: shape, underHand: false),
        Rect.fromCenter(center: at, width: 10.5, height: 10.5),
        shape.name,
      );
    });
  }

  group('the mark the hand is on', () {
    const mark = Offset(50, 50);
    late ValueListenable<Offset?> under;

    Future<void> pumpHand(WidgetTester tester) => tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 200,
            height: 200,
            child: MarkUnderHand<Offset>(
              takes: (local) =>
                  handleMarkTakes(HandleMarkShape.square, mark, local)
                  ? mark
                  : null,
              builder: (context, underHand) {
                under = underHand;
                return const SizedBox.expand();
              },
            ),
          ),
        ),
      ),
    );

    testWidgets('a mouse over a mark has it under the hand, and off it, '
        'none', (tester) async {
      await pumpHand(tester);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(150, 150));
      addTearDown(mouse.removePointer);
      expect(under.value, isNull);
      await mouse.moveTo(mark + const Offset(7, -7));
      expect(under.value, mark);
      await mouse.moveTo(const Offset(150, 150));
      expect(under.value, isNull);
    });

    testWidgets('🎯a mark pressed stays under the hand while the drag leaves '
        'it, until the lift', (tester) async {
      await pumpHand(tester);
      final pen = await tester.startGesture(
        mark,
        kind: PointerDeviceKind.stylus,
      );
      expect(under.value, mark);
      await pen.moveTo(const Offset(150, 150));
      expect(under.value, mark, reason: '「조작중에」');
      await pen.up();
      expect(under.value, isNull, reason: 'a pen lifted is gone');
    });

    testWidgets('a drag begun off every mark takes none it crosses', (
      tester,
    ) async {
      await pumpHand(tester);
      final finger = await tester.startGesture(const Offset(150, 150));
      await finger.moveTo(mark);
      expect(under.value, isNull);
      await finger.up();
    });

    // 🧪Found by the transform tool's own tests (2026-11-25): a press that
    // switches the tool takes the hand's layer away, and its lift is still
    // delivered along the path drawn at the press.
    testWidgets('a lift after the hand was taken away mid-press is heard by '
        'nobody', (tester) async {
      await pumpHand(tester);
      final pen = await tester.startGesture(
        mark,
        kind: PointerDeviceKind.stylus,
      );
      await tester.pumpWidget(const SizedBox());
      await pen.up();
      expect(tester.takeException(), isNull);
    });

    testWidgets('a mouse let go over the mark still has it under the hand', (
      tester,
    ) async {
      await pumpHand(tester);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(150, 150));
      addTearDown(mouse.removePointer);
      await mouse.down(mark);
      await mouse.up();
      expect(under.value, mark);
    });
  });
}
