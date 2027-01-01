import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/widgets/face_well.dart';
import 'package:anicel/src/ui/widgets/icon_button_box.dart';
import 'package:anicel/src/ui/widgets/live_sheet.dart';
import 'package:anicel/src/ui/widgets/pill_strip.dart';
import 'package:anicel/src/ui/widgets/rail_glyph_button.dart';

import '../../helpers/drawn_shapes.dart';
import '../../helpers/raster_parity.dart';

/// 🗣️a-live-dock-frame-costs-a-whole-draw-Q12 (유저 2026-11-08, 2: 「호버 ·
/// 포커스를 테두리 안쪽 채움의 색으로 그리고, 넷도 채우기 둘로」): a well's
/// hover and focus are its face's inside — the ground it stands on, its own
/// fill over that, the highlight over both — and its edge two fills.
void main() {
  const size = Size(40, 24);
  const key = ValueKey<String>('well');
  final theme = buildAppTheme();
  final edge = AppShapes.container(
    AppShapes.wellRadius,
    side: BorderSide(color: AppColors.hairline),
  );
  final outer = edge.borderRadius
      .resolve(TextDirection.ltr)
      .toRSuperellipse(Offset.zero & size);
  Color whole(Color ink) => ink.withAlpha((ink.a * 255).round());
  final hover = whole(theme.hoverColor);
  final focus = whole(theme.focusColor);

  Future<RenderObject> pumpWell(
    WidgetTester tester, {
    RoundedSuperellipseBorder? shape,
    Color? fill,
    bool live = true,
    bool groundSaid = false,
    Color? ground,
  }) async {
    Widget well = FaceWell(
      key: key,
      edge: shape ?? edge,
      fill: fill,
      onTap: live ? () {} : null,
      child: SizedBox.fromSize(size: size),
    );
    if (groundSaid) {
      well = FaceGround(ground: ground, child: well);
    }
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: Material(
          child: Align(alignment: Alignment.topLeft, child: well),
        ),
      ),
    );
    return tester.renderObject(find.byKey(key));
  }

  Future<void> hoverIt(WidgetTester tester) async {
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: tester.getCenter(find.byKey(key)));
    // ⛔One frame: the face shows the hover at once, as an icon button's
    // does — an InkWell's ink faded in over 50 ms.
    await tester.pump();
  }

  PaintPattern twoFills(Color inside) => paints
    ..rsuperellipse(rsuperellipse: outer, color: AppColors.hairline)
    ..rsuperellipse(rsuperellipse: outer.deflate(1), color: inside);

  testWidgets('at rest, its inside is the ground it stands on, and its edge '
      'two fills', (tester) async {
    expect(await pumpWell(tester), twoFills(AppColors.surface));
  });

  testWidgets('under the mouse, the hover fills its inside over the ground — '
      'on the first frame', (tester) async {
    final well = await pumpWell(tester);
    await hoverIt(tester);
    expect(well, twoFills(Color.alphaBlend(hover, AppColors.surface)));
  });

  testWidgets('a chosen cell\'s fill lies over the ground, the hover over '
      'the fill', (tester) async {
    final fill = theme.colorScheme.surfaceContainerHigh;
    final well = await pumpWell(tester, fill: fill);
    expect(well, twoFills(fill), reason: 'at rest');
    await hoverIt(tester);
    expect(
      well,
      twoFills(Color.alphaBlend(hover, fill)),
      reason: 'hovered',
    );
  });

  testWidgets('a dead well shows no hover — and does, live again under the '
      'pointer that rests on it', (tester) async {
    final well = await pumpWell(tester, live: false);
    await hoverIt(tester);
    expect(well, twoFills(AppColors.surface));
    expect(await pumpWell(tester), same(well));
    expect(well, twoFills(Color.alphaBlend(hover, AppColors.surface)));
  });

  testWidgets('its margin is round its face', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: Align(
          alignment: Alignment.topLeft,
          child: FaceWell(
            key: key,
            edge: edge,
            margin: const EdgeInsets.symmetric(vertical: 1),
            onTap: () {},
            child: SizedBox.fromSize(size: size),
          ),
        ),
      ),
    );
    final well = tester.renderObject<RenderBox>(find.byKey(key));
    expect(well.size, Size(size.width, size.height + 2));
    expect(
      well,
      paints..rsuperellipse(rsuperellipse: outer.shift(const Offset(0, 1))),
    );
  });

  testWidgets('its sheet is told as it comes alive under the pointer, and as '
      'it dies there', (tester) async {
    Future<int?> laid({required bool live}) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: LiveSheet(
            child: Align(
              alignment: Alignment.topLeft,
              child: FaceWell(
                key: key,
                edge: AppShapes.container(AppShapes.wellRadius),
                onTap: live ? () {} : null,
                child: SizedBox.fromSize(size: size),
              ),
            ),
          ),
        ),
      );
      return LiveSheet.underOf(tester.element(find.byKey(key)))?.debugLaid;
    }

    expect(await laid(live: false), 0);
    await hoverIt(tester);
    expect(await laid(live: false), 0);
    expect(await laid(live: true), 1);
    expect(await laid(live: false), 0);
  });

  testWidgets('a well and a button carried in the tree, the pointer resting '
      'on them, stay lit', (tester) async {
    final well = GlobalKey();
    final button = GlobalKey();
    Widget page({required bool deep}) {
      Widget carried(Widget child) => deep ? Center(child: child) : child;
      return MaterialApp(
        theme: theme,
        home: Row(
          children: [
            SizedBox(
              width: 60,
              height: 40,
              child: carried(
                FaceWell(
                  key: well,
                  edge: edge,
                  onTap: () {},
                  child: const SizedBox.expand(),
                ),
              ),
            ),
            SizedBox(
              width: 60,
              height: 40,
              child: carried(
                RailPlateButton(
                  key: button,
                  tooltip: '',
                  shape: edge,
                  onPressed: () {},
                  child: const SizedBox.expand(),
                ),
              ),
            ),
          ],
        ),
      );
    }

    final lit = paints
      ..rsuperellipse()
      ..rsuperellipse(color: Color.alphaBlend(hover, AppColors.surface));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: const Offset(700, 500));
    for (final key in [well, button]) {
      await tester.pumpWidget(page(deep: false));
      final box = tester.renderObject(find.byKey(key));
      await mouse.moveTo(tester.getCenter(find.byKey(key)));
      await tester.pump();
      expect(box, lit);

      await tester.pumpWidget(page(deep: true));
      await tester.pump();
      expect(tester.renderObject(find.byKey(key)), same(box));
      expect(box, lit);

      await mouse.moveTo(const Offset(700, 500));
      await tester.pump();
      expect(box, isNot(lit));
    }
  });

  testWidgets('the keyboard\'s press and a screen reader\'s are its one '
      'press, a pointer\'s is not its to tell, and a double tap is', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final presses = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: Align(
          alignment: Alignment.topLeft,
          child: FaceWell(
            key: key,
            edge: edge,
            onTap: () => presses.add('press'),
            child: const SizedBox(width: 80, height: 40, child: Text('well')),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(key));
    expect(presses, isEmpty);

    final node = tester.getSemantics(find.text('well'));
    expect(node, isSemantics(hasTapAction: true, isFocused: false));
    node.owner!.performAction(node.id, SemanticsAction.tap);
    expect(presses, ['press']);

    Focus.of(tester.element(find.text('well'))).requestFocus();
    await tester.pump();
    expect(
      tester.getSemantics(find.text('well')),
      isSemantics(isFocused: true),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    expect(presses, hasLength(3));

    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: Align(
          alignment: Alignment.topLeft,
          child: FaceWell(
            key: key,
            edge: edge,
            onTap: () {},
            onDoubleTap: () => presses.add('twice'),
            child: const SizedBox(width: 80, height: 40, child: Text('well')),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(key));
    await tester.pump(kDoubleTapMinTime);
    await tester.tap(find.byKey(key));
    await tester.pumpAndSettle();
    expect(presses.last, 'twice');
    semantics.dispose();
  });

  testWidgets('the keyboard\'s focus fills its inside; a pointer\'s does not',
      (tester) async {
    addTearDown(
      () => FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.automatic,
    );
    final well = await pumpWell(tester);
    Focus.of(
      tester.element(
        find.descendant(of: find.byKey(key), matching: find.byType(SizedBox)),
      ),
    ).requestFocus();
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;
    await tester.pump();
    expect(
      well,
      twoFills(Color.alphaBlend(focus, AppColors.surface)),
      reason: 'the keyboard',
    );
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTouch;
    await tester.pump();
    expect(well, twoFills(AppColors.surface), reason: 'a pointer');
  });

  testWidgets('on a ground it is told of, its inside is that ground', (
    tester,
  ) async {
    const wash = Color(0xFF334455);
    expect(
      await pumpWell(tester, groundSaid: true, ground: wash),
      twoFills(wash),
    );
  });

  testWidgets('on no one colour its edge is a stroke, and the hover fills '
      'the shape alone', (tester) async {
    final well = await pumpWell(tester, groundSaid: true);
    expect(
      DrawnShapes.of(well).map((drawn) => drawn.paint.style),
      contains(PaintingStyle.stroke),
      reason: 'at rest, with no inside at all',
    );
    await hoverIt(tester);
    expect(
      DrawnShapes.of(well).map((drawn) => drawn.paint.style),
      containsAll([PaintingStyle.fill, PaintingStyle.stroke]),
    );
    expect(well, isNot(paints..rsuperellipse(color: AppColors.surface)));
    expect(well, paints..rsuperellipse(color: hover));
  });

  testWidgets('a clear well paints nothing at rest, and its hover fills its '
      'shape', (tester) async {
    final clear = AppShapes.container(AppShapes.wellRadius);
    final well = await pumpWell(tester, shape: clear);
    expect(well, paintsExactlyCountTimes(#drawRSuperellipse, 0));
    await hoverIt(tester);
    expect(well, paints..rsuperellipse(rsuperellipse: outer, color: hover));
  });

  // 🗣️card a-hover-in-a-capsule-or-a-dock-takes-the-regions-image-again-Q3
  // (유저 2026-11-26, 「채움까지 불빛 층에」): a sheet draws the whole face,
  // and the face is the one it was.
  group('on a sheet, the pixels it paints in place', () {
    /// [surface] on a sheet and in place, each on the same ground, with the
    /// pointer away and on each of [on] in turn: the same pixels, and the
    /// pointer seen.
    Future<void> lightsAsInPlace(
      WidgetTester tester,
      Widget surface, {
      required int laid,
      required List<Finder> on,
    }) async {
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(400, 280));
      addTearDown(mouse.removePointer);
      Future<List<ByteData>> looksOf(Widget placed) async {
        await pumpSurface(
          tester,
          Theme(
            data: theme,
            child: Material(type: MaterialType.transparency, child: placed),
          ),
          left: 20,
          width: 300,
          height: 200,
        );
        final looks = <ByteData>[];
        for (final at in [null, ...on]) {
          await mouse.moveTo(
            at == null ? const Offset(400, 280) : tester.getCenter(at),
          );
          await tester.pump();
          await tester.pump();
          looks.add(await captureBytes(tester));
        }
        return looks;
      }

      final standing = Align(alignment: Alignment.topLeft, child: surface);
      final inPlace = await looksOf(
        LiveSheet.inPlace(
          child: ColoredBox(color: AppColors.surface, child: standing),
        ),
      );
      final onSheet = await looksOf(
        LiveSheet(ground: AppColors.surface, child: standing),
      );
      expect(
        LiveSheet.underOf(
          tester.element(find.byType(FaceWell).first),
        )?.debugLaid,
        laid,
        reason: 'laid on the sheet, the last of them under the pointer',
      );
      int apart(ByteData a, ByteData b) => compareRasters(
        a,
        b,
        width: (parityCaptureWidth * tester.view.devicePixelRatio).round(),
        tolerance: 0,
      ).over;
      for (final (index, look) in inPlace.indexed) {
        expect(apart(onSheet[index], look), 0, reason: 'look $index');
        if (index > 0) {
          expect(apart(inPlace.first, look), greaterThan(50), reason: 'seen');
        }
      }
    }

    testWidgets('a chosen cell\'s face, a pixel inside its well', (
      tester,
    ) async {
      final (:edge, :fill) = chosenCellFace(theme.colorScheme, selected: true);
      await lightsAsInPlace(
        tester,
        FaceWell(
          key: key,
          edge: edge,
          fill: fill,
          margin: const EdgeInsets.symmetric(vertical: 1),
          onTap: () {},
          child: const SizedBox(width: 120, height: 23),
        ),
        laid: 1,
        on: [find.byKey(key)],
      );
    });

    testWidgets('a clear face, which lays nothing at rest', (tester) async {
      await lightsAsInPlace(
        tester,
        FaceWell(
          key: key,
          edge: AppShapes.container(AppShapes.wellRadius),
          onTap: () {},
          child: const SizedBox(width: 60, height: 40),
        ),
        laid: 1,
        on: [find.byKey(key)],
      );
    });

    testWidgets('a strip\'s one face, its chosen pill and the one under the '
        'pointer each their share of it', (tester) async {
      PillItem pill(String name, {bool selected = false}) => PillItem(
        keyValue: name,
        label: name,
        selected: selected,
        onTap: () {},
      );
      await lightsAsInPlace(
        tester,
        SizedBox(
          width: 160,
          child: PillStrip.even(
            items: [pill('a'), pill('b', selected: true), pill('c')],
          ),
        ),
        // The strip's, the chosen pill's and the lit one's.
        laid: 3,
        on: [
          for (final name in ['a', 'b', 'c'])
            find.byKey(ValueKey<String>(name)),
        ],
      );
    });
  });

  testWidgets('a strip carried onto a sheet lays its face and its pills\' '
      'there, and paints them itself where it is carried off', (tester) async {
    final kept = GlobalKey();
    PillItem pill(String name, {bool selected = false}) => PillItem(
      keyValue: name,
      label: name,
      selected: selected,
      onTap: () {},
    );
    Future<LiveLooks?> carried({required bool onSheet}) async {
      final strip = PillStrip.even(
        key: kept,
        items: [pill('a', selected: true), pill('b')],
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Row(
            children: [
              SizedBox(
                width: 160,
                child: LiveSheet(
                  child: Material(
                    type: MaterialType.transparency,
                    child: onSheet ? strip : null,
                  ),
                ),
              ),
              SizedBox(
                width: 160,
                child: Material(
                  type: MaterialType.transparency,
                  child: onSheet ? null : strip,
                ),
              ),
            ],
          ),
        ),
      );
      return LiveSheet.underOf(tester.element(find.byKey(kept)));
    }

    expect(await carried(onSheet: false), isNull);
    final face = tester.renderObject(find.byType(SharedFace));
    final chosen = tester.renderObject(
      find.byKey(const ValueKey<String>('a')),
    );
    final drawn = paints..rsuperellipse();
    expect(face, drawn);
    expect(chosen, drawn);

    final sheet = await carried(onSheet: true);
    expect(tester.renderObject(find.byType(SharedFace)), same(face));
    expect(sheet?.debugLaid, 2, reason: 'the strip\'s and the chosen pill\'s');
    expect(face, isNot(drawn));

    expect(await carried(onSheet: false), isNull);
    expect(sheet?.debugLaid, 0);
    expect(face, drawn);
    expect(chosen, drawn);
  });

  testWidgets('the well lays no ink of its own', (tester) async {
    await pumpWell(tester);
    await hoverIt(tester);
    await tester.pump(const Duration(milliseconds: 200));
    expect(
      tester.renderObject(find.byType(Material)),
      isNot(paints..path(color: hover)),
    );
    expect(
      tester.renderObject(find.byType(Material)),
      isNot(paints..rect(color: hover)),
    );
  });
}
