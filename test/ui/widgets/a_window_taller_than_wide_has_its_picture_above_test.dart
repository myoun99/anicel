import 'package:anicel/src/ui/widgets/dock_edge_splitter.dart';
import 'package:anicel/src/ui/widgets/preview_beside_or_above.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🗣️the-import-windows-list-is-narrow-on-an-upright-phone-Q1 (유저
/// 2026-12-24): 「앞으로 이렇게 공간부족해서 미리보기옮길땐 위쪽이 규칙」.
void main() {
  const preview = ValueKey<String>('preview');
  const rest = ValueKey<String>('rest');
  const edge = ValueKey<String>('edge');
  final grip = find.byType(DockEdgeSplitter);

  Future<void> stand(
    WidgetTester tester, {
    required Size window,
    required Size room,
  }) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1000, 1000);
    addTearDown(tester.view.reset);
    return tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox.fromSize(
            size: room,
            child: PreviewBesideOrAbove(
              window: window,
              preview: const _Counts(key: preview),
              rest: const _Counts(key: rest),
              restWidth: 120,
              edge: const SizedBox(key: edge, width: 1),
            ),
          ),
        ),
      ),
    );
  }

  Rect at(WidgetTester tester, Key key) => tester.getRect(find.byKey(key));
  int counted(WidgetTester tester, Key key) =>
      tester.state<_CountsState>(find.byKey(key)).presses;

  for (final window in const [Size(800, 500), Size(500, 500)]) {
    testWidgets('$window: side by side, the picture at the right with what '
        'the rest and the edge leave', (tester) async {
      await stand(tester, window: window, room: const Size(500, 400));
      expect(at(tester, rest), const Rect.fromLTWH(0, 0, 120, 400));
      expect(at(tester, edge), const Rect.fromLTWH(120, 0, 1, 400));
      expect(at(tester, preview), const Rect.fromLTWH(121, 0, 379, 400));
      expect(grip, findsNothing);
    });
  }

  testWidgets('🎯taller than wide: the picture above, what stands with it '
      'under it, each the whole width — 9 to 11, as it was drawn for the '
      'user', (tester) async {
    await stand(
      tester,
      window: const Size(400, 800),
      room: const Size(400, 605),
    );
    expect(at(tester, preview), const Rect.fromLTWH(0, 0, 400, 270));
    expect(tester.getRect(grip), const Rect.fromLTWH(0, 270, 400, 5));
    expect(at(tester, rest), const Rect.fromLTWH(0, 275, 400, 330));
    expect(find.byKey(edge), findsNothing);
  });

  for (final (room, left) in const [(225.0, 100.0), (125.0, 0.0), (65.0, 0.0)]) {
    testWidgets('🚨the window says which, not the room: a keyboard that leaves '
        'the body $room turns nothing — what is typed in has its least first, '
        'and the picture is cut at its foot', (tester) async {
      await stand(
        tester,
        window: const Size(400, 800),
        room: Size(400, room),
      );
      expect(tester.getRect(grip), Rect.fromLTWH(0, left, 400, 5));
      expect(at(tester, rest), Rect.fromLTRB(0, left + 5, 400, room));
      expect(at(tester, preview), const Rect.fromLTWH(0, 0, 400, 120));
      // It is cut, not laid over what stands under it.
      final cut = find.ancestor(
        of: find.byKey(preview),
        matching: find.byType(ClipRect),
      );
      expect(tester.getRect(cut.first), Rect.fromLTWH(0, 0, 400, left));
      await tester.tapAt(Offset(200, left + 8));
      expect(counted(tester, rest), 1);
      expect(counted(tester, preview), 0);
    });
  }

  testWidgets('the edge goes with the hand, and stops where either has its '
      'least', (tester) async {
    await stand(
      tester,
      window: const Size(400, 800),
      room: const Size(400, 605),
    );
    final hand = await tester.startGesture(
      tester.getCenter(grip),
      kind: PointerDeviceKind.mouse,
    );
    // Two moves with no frame between them: neither is lost.
    await hand.moveBy(const Offset(0, 20));
    await hand.moveBy(const Offset(0, 20));
    await tester.pump();
    expect(at(tester, preview).height, 310);
    expect(at(tester, rest).height, 290);
    await hand.moveBy(const Offset(0, 500));
    await tester.pump();
    expect(at(tester, rest).height, 120);
    await hand.moveBy(const Offset(0, -500));
    await tester.pump();
    expect(at(tester, rest).height, 290, reason: 'the hand is on it again');
    await hand.moveBy(const Offset(0, -500));
    await tester.pump();
    expect(at(tester, preview).height, 200);
    await hand.up();
    await tester.pump();
    expect(at(tester, preview).height, 200, reason: 'it stays there');
  });

  testWidgets('a device turned keeps both as they were', (tester) async {
    await stand(tester, window: const Size(400, 800), room: const Size(400, 605));
    for (final key in [preview, rest, rest]) {
      await tester.tapAt(at(tester, key).center);
    }
    await stand(tester, window: const Size(800, 400), room: const Size(700, 300));
    expect((counted(tester, preview), counted(tester, rest)), (1, 2));
  });
}

class _Counts extends StatefulWidget {
  const _Counts({super.key});

  @override
  State<_Counts> createState() => _CountsState();
}

class _CountsState extends State<_Counts> {
  int presses = 0;

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.opaque,
    onPointerDown: (_) => presses += 1,
    child: const SizedBox.expand(),
  );
}
