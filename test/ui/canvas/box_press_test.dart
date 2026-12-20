import 'dart:ui' show ImageByteFormat, PictureRecorder;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/ui/canvas/box_chrome.dart';
import 'package:anicel/src/ui/canvas/box_press.dart';
import 'package:anicel/src/ui/widgets/handle_mark.dart';

/// 🚨★★★**THE CROSS IS GRABBED WHERE IT IS DRAWN** (F-262), **A HANDLE IN
/// THE 16px BOX IT IS DRAWN AS BIG AS UNDER THE HAND** (H79).
///
/// 🗣️유저 2026-10-02: 「변형도구의 사각형 공통ui, 꼭짓점이나 십자가 등
/// 작동박스가 보이는것보다 큰거같음. 박스 외 부분 조작하는데도 크기가
/// 줄어든다거나 십자가가 움직인다거나. **보이는 만큼 존재하도록.** 십자가는
/// 물론 복잡한 모양이니 **십자가크기의 박스**」 · 2026-11-24 (H79):
/// 「일단 범위 더 크게하고, 평소엔 작다가(인식박스크기는 동일) 호버되있거나
/// 조작중에 인식박스크기만큼 커지도록」 · H79-Q2 「16px」.
///
/// ↩️Both were taken anywhere within 16px of their centre — a disc 32px
/// across round a square drawn 9px wide — so a press well clear of
/// everything drawn still scaled the box or carried the cross away. Then a
/// handle was taken on its 9px square alone (F-262), until H79.
///
/// This is the press every box on the canvas asks ([boxPressAt]): the
/// transform tool's, a layer's fx box, the camera's frame.
void main() {
  // A 100×100 box with its top-left corner at (100, 100), a handle on each
  // corner and the cross in the middle.
  const box = Rect.fromLTWH(100, 100, 100, 100);
  final handles = [
    box.topLeft,
    box.topRight,
    box.bottomRight,
    box.bottomLeft,
  ];

  BoxPressHit? pressAt(Offset press, {bool turns = true}) => boxPressAt(
    press,
    crosses: [box.center],
    handles: handles,
    inside: box.contains,
    onStage: (_) => true,
    turns: turns,
  );

  test('a handle is taken in the 16px box round it', () {
    expect(pressAt(box.topLeft), (press: BoxPress.handle, handle: 0));
    for (final within in const [
      Offset(7, 7),
      Offset(-7, -7),
      Offset(7.5, 0),
      Offset(0, -8),
    ]) {
      expect(
        pressAt(box.bottomRight + within),
        (press: BoxPress.handle, handle: 2),
        reason: '$within from the corner is in its box',
      );
    }
  });

  test('🚨beside a handle the press is the box\'s own — the move inside it, '
      'the turn outside', () {
    // 9px is inside the 16px disc the press took before F-262.
    expect(
      pressAt(box.topLeft + const Offset(9, 9)),
      (press: BoxPress.inside, handle: -1),
      reason: '유저: 「박스 외 부분 조작하는데도 크기가 줄어든다거나」',
    );
    expect(
      pressAt(box.topLeft - const Offset(9, 9)),
      (press: BoxPress.turn, handle: -1),
    );
    expect(
      pressAt(box.topLeft + const Offset(8.5, 0)),
      (press: BoxPress.inside, handle: -1),
      reason: 'past the box is past the handle',
    );
  });

  test('the cross is taken on the box its arms span', () {
    expect(pressAt(box.center), (press: BoxPress.anchor, handle: 0));
    // The arms reach 7 from the centre; the corner of that box has no ink
    // in it and is still the cross — 유저: 「십자가크기의 박스」.
    expect(
      pressAt(box.center + const Offset(6, 6)),
      (press: BoxPress.anchor, handle: 0),
    );
  });

  test('🚨beside the cross the press moves the box, not the cross', () {
    for (final beside in const [
      Offset(8, 0),
      Offset(0, 8),
      Offset(-10, 3),
      Offset(11, 11),
    ]) {
      expect(
        pressAt(box.center + beside),
        (press: BoxPress.inside, handle: -1),
        reason: '$beside — 유저: 「십자가가 움직인다거나」',
      );
    }
  });

  test('the cross is on top: dragged onto a handle, it is what is taken', () {
    expect(
      boxPressAt(
        box.topLeft,
        crosses: [box.topLeft],
        handles: handles,
        inside: box.contains,
        onStage: (_) => true,
      ),
      (press: BoxPress.anchor, handle: 0),
    );
  });

  test('of two crosses each is taken where it stands, and the last drawn '
      'where they lie on one another', () {
    BoxPressHit? pressOn(Offset press, List<Offset> crosses) => boxPressAt(
      press,
      crosses: crosses,
      handles: const [],
      inside: (_) => false,
      onStage: (_) => false,
    );
    const one = Offset(40, 40);
    const other = Offset(300, 40);
    expect(pressOn(one, const [one, other]), (
      press: BoxPress.anchor,
      handle: 0,
    ));
    expect(pressOn(other, const [one, other]), (
      press: BoxPress.anchor,
      handle: 1,
    ));
    expect(pressOn(one, const [one, one]), (
      press: BoxPress.anchor,
      handle: 1,
    ));
    expect(pressOn(const Offset(170, 40), const [one, other]), isNull);
  });

  /// ⛔The other half, read off the PAINT: the pixels the chrome puts down
  /// for a handle under the hand and for the cross, against the box a press
  /// is taken in. A box that grew again — or a mark that was drawn bigger
  /// and not taken bigger — parts the two, and this is where it shows.
  testWidgets('⛔what is drawn under the hand is what is taken — the '
      'painted pixels of a handle, a knob and the cross fill the box a press '
      'takes them in', (tester) async {
    const at = Offset(40, 40);

    /// The box of every pixel [paint] puts down, on an 80×80 sheet.
    Future<Rect> painted(void Function(Canvas canvas) paint) async {
      final recorder = PictureRecorder();
      paint(Canvas(recorder));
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

    void chrome(
      Canvas canvas,
      SelectionTransformChrome chrome, {
      int? underHand,
    }) => paintBoxChrome(
      canvas,
      chrome,
      color: const Color(0xFFFF0000),
      underHand: underHand,
    );

    sameBox(
      await painted(
        (canvas) => chrome(canvas, (
          box: const [],
          handles: const [at],
          anchor: null,
        ), underHand: 0),
      ),
      handleGrabBox(at),
      'a handle under the hand',
    );
    // At rest it is drawn 9px across, its line on its edge.
    sameBox(
      await painted(
        (canvas) =>
            chrome(canvas, (box: const [], handles: const [at], anchor: null)),
      ),
      Rect.fromCenter(center: at, width: 10.5, height: 10.5),
      'a handle at rest',
    );
    sameBox(
      await painted(
        (canvas) =>
            chrome(canvas, (box: const [], handles: const [], anchor: at)),
      ),
      boxCrossFootprint(at),
      'the cross',
    );
    // A tangent whose knobs stand on its key: the knob alone, under the
    // hand. Its disc's own box is where the disc reaches — the press is
    // taken in the disc itself (the next test).
    sameBox(
      await painted(
        (canvas) => paintBoxTangents(
          canvas,
          const [(at: at, ahead: at, behind: null)],
          color: const Color(0xFFFF0000),
          underHand: 0,
        ),
      ),
      handleGrabBox(at),
      'a tangent under the hand',
    );
  });

  group('a path\'s tangent (I-89 ④)', () {
    const tangent = Offset(150, 130);

    BoxPressHit? pressOn(Offset press, List<Offset> tangents) => boxPressAt(
      press,
      crosses: [box.center],
      handles: handles,
      tangents: tangents,
      inside: box.contains,
      onStage: (_) => true,
    );

    test('is taken on the disc drawn for it — beside it the press is the '
        'box\'s own', () {
      for (final on in const [Offset.zero, Offset(8, 0), Offset(-5.5, 5.5)]) {
        expect(
          pressOn(tangent + on, const [tangent]),
          (press: BoxPress.tangent, handle: 0),
          reason: '$on',
        );
      }
      for (final beside in const [Offset(6, 6), Offset(0, 8.5)]) {
        expect(
          pressOn(tangent + beside, const [tangent]),
          (press: BoxPress.inside, handle: -1),
          reason: '$beside — a disc, not the box round it',
        );
      }
    });

    test('comes after the cross and a handle, drawn under them', () {
      expect(
        pressOn(box.topLeft, [box.topLeft]),
        (press: BoxPress.handle, handle: 0),
      );
      expect(
        pressOn(box.center, [box.center]),
        (press: BoxPress.anchor, handle: 0),
      );
      expect(
        pressOn(box.topLeft - const Offset(4, 4), [box.topLeft]),
        (press: BoxPress.handle, handle: 0),
        reason: 'on the handle\'s square, under which the disc lies too',
      );
    });

    test('of two that overlap, the one drawn last is taken', () {
      expect(
        pressOn(const Offset(152, 130), const [tangent, Offset(155, 130)]),
        (press: BoxPress.tangent, handle: 1),
      );
    });

    test('outside the box on stage, the disc is still the tangent', () {
      const out = Offset(240, 60);
      expect(
        pressOn(out, const [out]),
        (press: BoxPress.tangent, handle: 0),
      );
      expect(
        pressOn(out + const Offset(9, 0), const [out]),
        (press: BoxPress.turn, handle: -1),
      );
    });
  });

  test('a box that does not turn takes nothing outside it', () {
    expect(pressAt(box.topLeft - const Offset(9, 9), turns: false), isNull);
  });
}
