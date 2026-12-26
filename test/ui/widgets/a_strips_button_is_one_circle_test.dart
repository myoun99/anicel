import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/brush/tools_panel.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/widgets/app_icon_button.dart';
import 'package:anicel/src/ui/widgets/boolean_dot.dart';
import 'package:anicel/src/ui/widgets/drag_chip.dart';
import 'package:anicel/src/ui/widgets/lifting_button.dart';
import 'package:anicel/src/ui/widgets/press_face.dart';
import 'package:anicel/src/ui/widgets/rail_glyph_button.dart';

import '../../helpers/app_icon_button_probe.dart';
import '../../helpers/rail_group_button.dart';
import '../../helpers/test_window.dart';

/// 🚨A STRIP'S BUTTON IS ONE CIRCLE (card a-lit-strip-button-is-told-at-a-
/// glance). 🗣️유저 2026-12-25: 「호버했을때나 활성화때든 동일하게 원으로
/// 하고싶은데. 버튼 자체를 인식 자체를 원으로」 · 「눌리는 자리까지 원으로
/// 확실하게 통일하면 좋을거같긴해」 · 「버튼은 반전이 좋고」.
void main() {
  /// The two ways a strip's button is made: its glyph drawn by the face, and
  /// a widget one drags it by.
  Widget lifted(Widget face) => LiftingButton<String>(
    data: 'it',
    chip: const [],
    child: face,
  );
  final makes = <String, Widget Function(Widget face)?>{
    'a glyph': null,
    'a glyph one drags': lifted,
  };

  const button = ValueKey<String>('the-button');

  Future<void> pump(
    WidgetTester tester, {
    required Widget child,
  }) => tester.pumpWidget(
    MaterialApp(
      theme: buildAppTheme(),
      home: Material(child: Center(child: child)),
    ),
  );

  PressFace faceOf(WidgetTester tester) =>
      tester.allRenderObjects.whereType<PressFace>().toSet().single;

  /// Where the light falls on the face: its shape, over its whole box.
  Path lit(PressFace face) => face.debugStateLayer!.shape.getOuterPath(
    Offset.zero & face.size,
  );

  for (final MapEntry(key: name, value: lift) in makes.entries) {
    group(name, () {
      late int pressed;
      setUp(() => pressed = 0);

      Widget strip({bool selected = false, bool live = true}) => RailButton(
        keyValue: button.value,
        tooltip: 'The button',
        icon: const Icon(Icons.brush),
        selected: selected,
        onPressed: live ? () => pressed += 1 : null,
        lift: lift,
      );

      testWidgets('🎯the hover, the press and the ON state fill one circle, '
          'in colours of their own', (tester) async {
        await pump(tester, child: strip());
        final face = faceOf(tester);
        Color? fill() => face.debugStateLayer!.color;
        expect(face.size, const Size(42, 42), reason: '⛔premise');
        expect(face.debugStateLayer!.shape, isA<CircleBorder>());
        expect(fill(), isNull, reason: 'nothing lies there at rest');

        final mouse = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await mouse.addPointer(location: tester.getCenter(find.byKey(button)));
        addTearDown(mouse.removePointer);
        await tester.pump();
        final hover = fill();
        expect(hover, isNotNull);
        expect(face.debugStateLayer!.shape, isA<CircleBorder>());

        await mouse.down(tester.getCenter(find.byKey(button)));
        await tester.pump();
        expect(fill(), isNot(hover), reason: 'the press is a shade on');
        expect(face.debugStateLayer!.shape, isA<CircleBorder>());
        await mouse.up();
        await mouse.moveTo(Offset.zero);
        expect(pressed, 1);

        await pump(tester, child: strip(selected: true));
        final on = faceOf(tester);
        expect(on.debugStateLayer!.shape, isA<CircleBorder>());
        expect(on.debugStateLayer!.color, AppColors.accent);
        expect(on.size, const Size(42, 42), reason: 'ON takes no more room');
        expect(
          on is RenderRailGlyphFace
              ? on.debugGlyphInk
              : IconTheme.of(tester.element(find.byIcon(Icons.brush))).color,
          AppColors.onAccent,
          reason: 'the glyph is what stands on the accent',
        );
        expect(
          tester.appIconButton(find.byKey(button)).isSelected,
          isTrue,
        );
      });

      for (final kind in const [
        PointerDeviceKind.touch,
        PointerDeviceKind.stylus,
        PointerDeviceKind.mouse,
      ]) {
        testWidgets('🚨${kind.name}: pressed to the edge of its circle, and '
            'not on the corner round it', (tester) async {
          await pump(tester, child: strip());
          final box = tester.getRect(find.byKey(button));
          Future<void> tap(Offset at) async {
            final hand = await tester.startGesture(at, kind: kind);
            await hand.up();
            await tester.pump();
          }

          // On the diagonal the circle ends 6.2 px in from the corner.
          await tap(box.topLeft + const Offset(7, 7));
          await tap(box.bottomRight - const Offset(7, 7));
          await tap(box.centerLeft + const Offset(1, 0));
          expect(pressed, 3, reason: 'inside the circle');

          await tap(box.topLeft + const Offset(5, 5));
          await tap(box.bottomRight - const Offset(5, 5));
          expect(pressed, 3, reason: 'the corner is not the button');

          // Pressed inside and let go on the corner: gone from the button.
          final hand = await tester.startGesture(box.center, kind: kind);
          await hand.moveTo(box.topLeft + const Offset(5, 5));
          await hand.up();
          await tester.pump();
          expect(pressed, 3, reason: 'let go of off the circle');
        });
      }

      testWidgets('🚨what is pressed is what is lit, wherever one asks', (
        tester,
      ) async {
        await pump(tester, child: strip(selected: true));
        final face = faceOf(tester);
        final shape = lit(face);
        var on = 0;
        for (var y = 0.25; y < face.size.height; y += 0.5) {
          for (var x = 0.25; x < face.size.width; x += 0.5) {
            final at = Offset(x, y);
            expect(face.holdsPress(at), shape.contains(at), reason: '$at');
            on += face.holdsPress(at) ? 1 : 0;
          }
        }
        expect(on * 0.25, closeTo(3.1416 * 21 * 21, 12), reason: 'a circle');
      });
    });
  }

  testWidgets('🚨the shape is said once: a face of another shape is pressed '
      'on that one', (tester) async {
    const shape = StadiumBorder();
    await pump(
      tester,
      child: Builder(
        builder: (context) => IconButtonPressFace(
          tooltip: '',
          onPressed: () {},
          isSelected: true,
          focus: IconButtonFocus.away,
          ink: IconButtonInk.of(
            context,
            isSelected: true,
            danger: false,
            fillsWhenOn: true,
          ),
          shape: shape,
          minWidth: 60,
          maxWidth: 60,
          minHeight: 30,
          maxHeight: 30,
          child: const SizedBox(width: 60, height: 30),
        ),
      ),
    );
    final face = faceOf(tester);
    expect(face.debugStateLayer!.shape, shape);
    expect(face.holdsPress(const Offset(16, 2)), isTrue);
    expect(face.holdsPress(const Offset(2, 2)), isFalse);
  });

  testWidgets('🚨what one drags is lifted as it leaves the circle, still in '
      'the corner of its box', (tester) async {
    await pump(
      tester,
      child: RailButton(
        keyValue: button.value,
        tooltip: '',
        icon: const Icon(Icons.brush),
        selected: false,
        onPressed: () {},
        lift: lifted,
      ),
    );
    final box = tester.getRect(find.byKey(button));
    final hand = await tester.startGesture(box.center);
    await hand.moveTo(box.topLeft + const Offset(7, 7));
    await tester.pump();
    expect(find.byType(DragChip), findsNothing, reason: 'in the circle yet');
    await hand.moveTo(box.topLeft + const Offset(4, 4));
    await tester.pump();
    expect(find.byType(DragChip), findsOneWidget);
    await hand.up();
    await tester.pumpAndSettle();
  });

  testWidgets('a button about something wrong is red, and not filled', (
    tester,
  ) async {
    await pump(tester, child: const SizedBox());
    final ink = IconButtonInk.of(
      tester.element(find.byType(SizedBox)),
      isSelected: true,
      danger: true,
      fillsWhenOn: true,
    );
    expect(ink.fill, isNull);
    expect(ink.foreground(const {}), AppColors.danger);
  });

  group('a button that is no strip\'s', () {
    for (final size in <AppIconButtonMetrics>[
      ...AppIconButtonSize.values.where((size) => !size.fillsWhenOn),
      const AppIconButtonBox(width: 20, height: 22, iconSize: 14),
    ]) {
      for (final outlined in [false, true]) {
        final said = '${size.minWidth} by ${size.height}'
            '${outlined ? ', its edge drawn' : ''}';
        testWidgets('🚨$said: is pressed on what one sees of it, in the room '
            'it has, and says ON by its ink', (tester) async {
          var pressed = 0;
          await pump(
            tester,
            child: AppIconButton(
              keyValue: button.value,
              tooltip: '',
              size: size,
              outlined: outlined,
              icon: const Icon(Icons.brush),
              isSelected: true,
              onPressed: () => pressed += 1,
            ),
          );
          final face = faceOf(tester);
          expect(face.size.width, inInclusiveRange(size.minWidth, size.maxWidth));
          expect(face.size.height, size.height);
          expect(face.debugStateLayer!.color, isNot(AppColors.accent));
          expect(
            face.debugStateLayer!.shape,
            outlined ? isNot(isA<CircleBorder>()) : isA<CircleBorder>(),
          );
          final seen = lit(face);
          final box = tester.getRect(find.byKey(button));
          for (var y = 0.5; y < box.height; y += 1) {
            for (var x = 0.5; x < box.width; x += 1) {
              final at = Offset(x, y);
              expect(face.holdsPress(at), seen.contains(at), reason: '$at');
            }
          }
          await tester.tapAt(box.topLeft + const Offset(0.5, 0.5));
          expect(pressed, 0, reason: 'the corner is what it stands on');
          await tester.tapAt(box.center);
          expect(pressed, 1);
        });
      }
    }
  });

  // ⛔The user was asked of the canvas's and the bars' small buttons (F-750 ②
  // -Q3), never of a rail's: its cells meet, and a sweep down them starts
  // wherever the hand comes down (관제 2026-12-26, the broad check).
  group('🚨a cell of a column whose cells meet is pressed on the whole of it, '
      'and lit on its circle —', () {
    const box = AppIconButtonBox(width: 20, height: 26, iconSize: 14);
    Widget railButton(AppIconButtonMetrics size, VoidCallback press) =>
        RailGlyphButton(
          name: 'the cell',
          tooltip: '',
          glyph: const RailIconGlyph(Icons.visibility),
          size: size,
          onPressed: press,
        );
    final cells = <String, Widget Function(VoidCallback press)>{
      'a rail\'s button': (press) => railButton(box, press),
      'a rail\'s button of a named size': (press) =>
          railButton(AppIconButtonSize.bar, press),
      'a swept list\'s switch': (press) => BooleanDotButton(
        keyValue: 'the cell',
        tooltip: '',
        value: true,
        size: const AppIconButtonBox(
          width: 20,
          height: 26,
          iconSize: 12,
          isACell: true,
        ),
        onChanged: (_) => press(),
      ),
    };
    for (final MapEntry(key: name, value: cell) in cells.entries) {
      testWidgets(name, (tester) async {
        var pressed = 0;
        await pump(tester, child: cell(() => pressed += 1));
        final face = faceOf(tester);
        expect(face.debugStateLayer!.shape, isA<CircleBorder>());
        final at = face.localToGlobal(Offset.zero) & face.size;
        for (final corner in [
          at.topLeft + const Offset(0.5, 0.5),
          at.topRight + const Offset(-0.5, 0.5),
          at.bottomLeft + const Offset(0.5, -0.5),
          at.bottomRight + const Offset(-0.5, -0.5),
        ]) {
          await tester.tapAt(corner);
        }
        expect(pressed, 4);
      });
    }
  });

  testWidgets('a strip\'s circles stand in one column, whatever cluster '
      'they are of', (tester) async {
    // 3 px in is off the pixels here: 4.8 of them.
    tester.view
      ..devicePixelRatio = 1.6
      ..physicalSize = const Size(2880, 1800);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(theme: buildAppTheme(), home: const HomePage()),
    );
    await tester.pumpAndSettle();
    double middleOf(Finder button) => tester.getCenter(button).dx;
    final tool = middleOf(
      find.byKey(const ValueKey<String>('tool-eraser-button')),
    );
    expect(
      middleOf(railGroupButton(EditorWorkspace.leftGroupId)),
      tool,
      reason: 'a tool\'s and a panel\'s',
    );
  });

  testWidgets('🚨the corner of a tool is the strip\'s: a drag from there '
      'scrolls it, a tap changes no tool', (tester) async {
    // Lower than the other strip's pill needs to take the panels' buttons in
    // too: they stay under the tools, and the column is longer than its room.
    openTestWindow(tester, const Size(1400, 500));
    await tester.pumpWidget(
      MaterialApp(theme: buildAppTheme(), home: const HomePage()),
    );
    await tester.pumpAndSettle();
    final eraser = find.byKey(const ValueKey<String>('tool-eraser-button'));
    bool erasing() => tester.appIconButton(eraser).isSelected;
    final column = tester.state<ScrollableState>(
      find.ancestor(of: eraser, matching: find.byType(Scrollable)).first,
    );
    await tester.ensureVisible(eraser);
    await tester.pumpAndSettle();
    expect(column.position.maxScrollExtent, greaterThan(40), reason: '⛔premise');
    expect(erasing(), isFalse, reason: '⛔premise');

    Offset corner() => tester.getRect(eraser).topLeft + const Offset(3, 3);
    await tester.tapAt(corner());
    await tester.pumpAndSettle();
    expect(erasing(), isFalse);

    final stood = column.position.pixels;
    final up = stood > 40;
    await tester.dragFrom(corner(), Offset(0, up ? 60 : -60));
    await tester.pumpAndSettle();
    expect(column.position.pixels, isNot(stood));
    expect(erasing(), isFalse);

    await tester.ensureVisible(eraser);
    await tester.pumpAndSettle();
    await tester.tapAt(tester.getCenter(eraser));
    await tester.pumpAndSettle();
    expect(erasing(), isTrue, reason: 'the circle is the tool');
  });
}
