import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_color.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/ui/input/control_press_claim.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/timeline/layer_color_dots.dart';
import 'package:anicel/src/ui/timeline/layer_rail_columns.dart';
import 'package:anicel/src/ui/timeline/timeline_grid_metrics.dart';
import 'package:anicel/src/ui/timeline/timeline_layer_controls_row.dart';
import 'package:anicel/src/ui/widgets/icon_button_box.dart' show FaceGround;
import 'package:anicel/src/ui/widgets/swatch_dot.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/named_finders.dart';

/// A ROW SHOWN IN ONE COLOUR WEARS ITS TWO (card a-row-shows-in-one-colour,
/// 유저 2026-12-20): 「레이어컬러랑 서브컬러 두개니까 동그란 위젯 두개달도록.
/// 지금처럼 아래방향이고 왼쪽(레이어컬러) 오른쪽(서브컬러). 그리고 그
/// 버튼으로도 색 바꿀수있게 누르면 공용 컬러휠패널 열리게」 — on the rail's
/// row and on the sheet's header, one widget stood two ways.
void main() {
  const shown = LayerColor(main: 0xFF3E8CEC, sub: 0xFFFFE0C0);
  final kind = find.named('timeline-layer-type-button-a');
  final main_ = find.named('timeline-layer-color-main-a');
  final sub = find.named('timeline-layer-color-sub-a');

  late List<String> heard;
  setUp(() => heard = []);

  Future<void> pump(WidgetTester tester, Axis axis, LayerColor? color) =>
      tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: axis == Axis.horizontal ? null : 64,
                height: axis == Axis.horizontal
                    ? TimelineGridMetrics.defaults.layerRowHeight
                    : 900,
                child: TimelineLayerControlsRow(
                  axis: axis,
                  layer: Layer(
                    id: const LayerId('a'),
                    name: 'A',
                    frames: const [],
                    timeline: const {},
                    layerColor: color,
                  ),
                  active: false,
                  metrics: TimelineGridMetrics.defaults,
                  onSelectLayer: (id) => heard.add('select ${id.value}'),
                  onToggleLayerVisibility: (_) {},
                  onLayerOpacityChanged: (_, _) {},
                  onToggleLayerTimesheet: (_) {},
                  onLayerMarkSelected: (_, _) {},
                  onOpenLayerColor: (_, id, ofThePair) =>
                      heard.add('${ofThePair.name} ${id.value}'),
                ),
              ),
            ),
          ),
        ),
      );

  Color inkOf(WidgetTester tester, Finder dot) => tester
      .widget<SwatchDot>(
        find.descendant(of: dot, matching: find.byType(SwatchDot)),
      )
      .color;

  Rect discOf(WidgetTester tester, Finder dot) => tester.getRect(
    find.descendant(of: dot, matching: find.byType(SwatchDot)),
  );

  for (final axis in Axis.values) {
    testWidgets('🎯the layer colour left, the sub colour right, over the foot '
        'of the kind — and none while it is off ($axis)', (tester) async {
      await pump(tester, axis, shown);
      expect(inkOf(tester, main_), const Color(0xFF3E8CEC));
      expect(inkOf(tester, sub), const Color(0xFFFFE0C0));
      final glyph = tester.getRect(kind);
      final (left, right) = (discOf(tester, main_), discOf(tester, sub));
      expect(left.center.dx, lessThan(glyph.center.dx));
      expect(right.center.dx, greaterThan(glyph.center.dx));
      expect(left.center.dy, right.center.dy);
      expect(
        left.top,
        glyph.center.dy + 1,
        reason: 'the glyph\'s lower half, a pixel clear of the upper',
      );
      expect(left.overlaps(right), isFalse);
      for (final disc in [left, right]) {
        expect(glyph.expandToInclude(disc), glyph, reason: 'inside its slot');
      }
      // One plate of the ground under the two, a pixel past them all round:
      // no speck of the glyph shows between them.
      final plate = find.descendant(
        of: find.byType(LayerColorDots),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Container && widget.decoration is ShapeDecoration,
        ),
      );
      expect(
        tester.getRect(plate),
        left.expandToInclude(right).inflate(1),
      );
      expect(
        (tester.widget<Container>(plate).decoration! as ShapeDecoration).color,
        FaceGround.of(tester.element(plate)) ?? AppColors.surface,
      );

      for (final none in [null, shown.copyWith(isOn: false)]) {
        await pump(tester, axis, none);
        expect(main_, findsNothing);
        expect(sub, findsNothing);
      }
    });

    // ⛔없다가 생기는 UI: a row that shows in a colour stands as it stood.
    testWidgets('⛔it moves nothing: the kind and the row stand where they '
        'stood ($axis)', (tester) async {
      await pump(tester, axis, null);
      final stood = (
        tester.getRect(kind),
        tester.getRect(find.named('timeline-layer-name-a')),
        tester.getRect(find.byType(TimelineLayerControlsRow)),
      );
      await pump(tester, axis, shown);
      expect(
        (
          tester.getRect(kind),
          tester.getRect(find.named('timeline-layer-name-a')),
          tester.getRect(find.byType(TimelineLayerControlsRow)),
        ),
        stood,
      );
    });

    testWidgets('🎯each is a button: the quarter of the slot under it opens '
        'its colour as the press lands, and the glyph over them keeps its '
        'own ($axis)', (tester) async {
      await pump(tester, axis, shown);
      final slot = tester.getRect(find.byType(LayerColorDots));
      expect(tester.getRect(main_).size, slot.size / 2);
      expect(tester.getRect(sub).size, slot.size / 2);
      expect(tester.getRect(main_).bottomLeft, slot.bottomLeft);
      expect(tester.getRect(sub).bottomRight, slot.bottomRight);

      // A pixel inside the slot's sides and its foot, off the discs and the
      // round of a plate's corners: held, not let go — a rail row's button
      // acts on the press.
      final quarter = slot.size / 2;
      for (final (at, of) in [
        (slot.bottomLeft + Offset(1, -quarter.height / 2), 'main'),
        (slot.bottomLeft + Offset(quarter.width / 2, -1), 'main'),
        (slot.bottomRight + Offset(-1, -quarter.height / 2), 'sub'),
        (slot.bottomRight + Offset(-quarter.width / 2, -1), 'sub'),
      ]) {
        final hand = await tester.startGesture(at);
        expect(heard, ['$of a']);
        await hand.up();
        expect(heard, ['$of a']);
        heard.clear();
      }
      await tester.tapAt(tester.getRect(kind).topCenter + const Offset(0, 3));
      expect(heard, ['select a']);
    });
  }

  testWidgets('where nothing opens them they are pictures of it, in the same '
      'place', (tester) async {
    Widget dots(void Function(BuildContext, LayerColorOf)? onOpen) =>
        MaterialApp(
          home: Center(
            child: SizedBox(
              width: layerTypeSlotWidth,
              height: 28,
              child: PressFireScope(
                fireOn: PressFire.down,
                child: LayerColorDots(
                  axis: Axis.horizontal,
                  keyPrefix: 'timeline',
                  idValue: 'a',
                  color: shown,
                  onOpen: onOpen,
                  child: const SizedBox.square(dimension: 18),
                ),
              ),
            ),
          ),
        );
    await tester.pumpWidget(dots((_, ofThePair) => heard.add(ofThePair.name)));
    final discs = (discOf(tester, main_), discOf(tester, sub));
    await tester.pumpWidget(dots(null));
    expect((discOf(tester, main_), discOf(tester, sub)), discs);
    await tester.tap(main_);
    expect(heard, isEmpty);
  });
}
