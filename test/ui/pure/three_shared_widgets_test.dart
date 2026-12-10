import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/ui/dialogs/size_fields_row.dart';
import 'package:anicel/src/ui/panels/editor_panel_header.dart';
import 'package:anicel/src/ui/timeline/layer_opacity_field.dart';
import 'package:anicel/src/ui/widgets/field_slider.dart';

import '../../helpers/number_pad_keyboard.dart';
import '../../helpers/text_finders.dart';

/// Three shared widgets the audit pulled out of copies, none named by a
/// test (2026-09-05).
void main() {
  Layer row(String id, {double opacity = 1}) => Layer(
    id: LayerId(id),
    name: id,
    frames: const [],
    timeline: const {},
    kind: LayerKind.image,
    opacity: opacity,
  );

  Future<void> pump(WidgetTester tester, Widget child) => tester.pumpWidget(
    MaterialApp(
      home: Scaffold(body: SizedBox(width: 400, child: child)),
    ),
  );

  group('the size fields row', () {
    // 🗣️F-683-Q1 b (유저 2026-12-10): 「상자 칸은 그대로, 칸을 누르면 그
    // 아래 넘버패드」. ↩️The width took the keyboard as its window opened;
    // its windows open on their submit now, as the count windows do (F-479).
    testWidgets('a size is typed on the number pad under its box — digits '
        'alone — and no box takes the keyboard as it opens', (tester) async {
      final width = TextEditingController(text: '1920');
      final height = TextEditingController(text: '1080');
      addTearDown(width.dispose);
      addTearDown(height.dispose);

      await pump(
        tester,
        SizeFieldsRow(
          keyPrefix: 'canvas',
          widthController: width,
          heightController: height,
          onChanged: () {},
        ),
      );

      // The box it stood in: the theme's, lit while its pad is open.
      bool boxLit() => tester
          .widget<InputDecorator>(
            find.descendant(
              of: find.byKey(const ValueKey<String>('canvas-width-field')),
              matching: find.byType(InputDecorator),
            ),
          )
          .isFocused;
      expect(find.byType(EditableText), findsNothing, reason: 'no field');
      expect(boxLit(), isFalse);
      await tester.tap(find.byKey(const ValueKey<String>('canvas-width-field')));
      await tester.pumpAndSettle();
      expect(theNumberPadsNumber, findsOneWidget, reason: 'its pad');
      expect(thePadsLitKeys(tester), (minus: false, point: false));
      expect(boxLit(), isTrue);
      await pressThePadsKey(tester, 'enter');
      expect(boxLit(), isFalse);
    });

    testWidgets('the key prefix names BOTH fields, so two windows on screen '
        'do not answer for each other', (tester) async {
      final width = TextEditingController();
      final height = TextEditingController();
      addTearDown(width.dispose);
      addTearDown(height.dispose);

      await pump(
        tester,
        SizeFieldsRow(
          keyPrefix: 'camera',
          widthController: width,
          heightController: height,
          onChanged: () {},
        ),
      );

      expect(
        find.byKey(const ValueKey<String>('camera-width-field')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('camera-height-field')),
        findsOneWidget,
      );
    });

    testWidgets('⛔only digits go in — a size is not a place for a minus '
        'sign or a decimal point', (tester) async {
      final width = TextEditingController();
      final height = TextEditingController();
      addTearDown(width.dispose);
      addTearDown(height.dispose);

      await pump(
        tester,
        SizeFieldsRow(
          keyPrefix: 'canvas',
          widthController: width,
          heightController: height,
          onChanged: () {},
        ),
      );

      await typeInTheCell(tester, 'canvas-width-field', '-12.5a');

      expect(width.text, '125');
    });

    testWidgets('either field reports a change', (tester) async {
      final width = TextEditingController();
      final height = TextEditingController();
      addTearDown(width.dispose);
      addTearDown(height.dispose);
      var changes = 0;

      await pump(
        tester,
        SizeFieldsRow(
          keyPrefix: 'canvas',
          widthController: width,
          heightController: height,
          onChanged: () => changes += 1,
        ),
      );

      await typeInTheCell(tester, 'canvas-width-field', '8');
      await typeInTheCell(tester, 'canvas-height-field', '9');

      expect(changes, 2);
    });
  });

  group('the panel header', () {
    testWidgets('⛔it never repeats the panel title — the TAB names the '
        'panel', (tester) async {
      await pump(tester, const EditorPanelHeader(trailing: Text('a control')));

      expect(find.text('a control'), findsOneWidget);
      expect(find.anyText(), findsOneWidget);
    });

    testWidgets('🚨its controls are right-aligned and SCROLL when the panel '
        'is squeezed — a bare Row overflowed at the ~100px a drop-zone '
        'preview shrinks to', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 100,
              child: EditorPanelHeader(
                trailing: Row(
                  children: [
                    for (var i = 0; i < 8; i += 1)
                      const SizedBox(width: 40, height: 20),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
      expect(find.byType(SingleChildScrollView), findsOneWidget);
    });
  });

  group('the layer opacity field', () {
    double sliderValue(WidgetTester tester) =>
        tester.widget<FieldSlider>(find.byType(FieldSlider)).value;

    testWidgets('it shows the row\'s own opacity', (tester) async {
      await pump(
        tester,
        layerOpacityField(
          layer: row('a', opacity: 0.4),
          keyPrefix: 'timeline',
          onChanged: (_, _) {},
        ),
      );

      expect(sliderValue(tester), closeTo(0.4, 1e-9));
    });

    testWidgets('🚨it FOLLOWS a drag preview that names this row — the '
        'master bar sweep moves every selected slider live', (tester) async {
      final preview = ValueNotifier<({Set<LayerId> layerIds, double opacity})?>(
        null,
      );
      addTearDown(preview.dispose);

      await pump(
        tester,
        layerOpacityField(
          layer: row('a', opacity: 0.4),
          keyPrefix: 'timeline',
          dragPreview: preview,
          onChanged: (_, _) {},
        ),
      );

      preview.value = (layerIds: {const LayerId('a')}, opacity: 0.9);
      await tester.pump();

      expect(sliderValue(tester), closeTo(0.9, 1e-9));
    });

    testWidgets('⛔a preview naming OTHER rows leaves this one resting', (
      tester,
    ) async {
      final preview = ValueNotifier<({Set<LayerId> layerIds, double opacity})?>(
        null,
      );
      addTearDown(preview.dispose);

      await pump(
        tester,
        layerOpacityField(
          layer: row('a', opacity: 0.4),
          keyPrefix: 'timeline',
          dragPreview: preview,
          onChanged: (_, _) {},
        ),
      );

      preview.value = (layerIds: {const LayerId('b')}, opacity: 0.9);
      await tester.pump();

      expect(sliderValue(tester), closeTo(0.4, 1e-9));
    });

    testWidgets('the bar carries its row\'s name, and stands right under '
        'the preview it follows — no box between that only names or only '
        'hands down a context', (tester) async {
      final preview = ValueNotifier<({Set<LayerId> layerIds, double opacity})?>(
        null,
      );
      addTearDown(preview.dispose);

      await pump(
        tester,
        layerOpacityField(
          layer: row('a', opacity: 0.4),
          keyPrefix: 'timeline',
          dragPreview: preview,
          onChanged: (_, _) {},
        ),
      );

      expect(
        tester.widget<FieldSlider>(find.byType(FieldSlider)).name,
        'timeline-layer-opacity-a',
      );
      final follows = tester.element(
        find.byType(
          ValueListenableBuilder<({Set<LayerId> layerIds, double opacity})?>,
        ),
      );
      final children = <Element>[];
      follows.visitChildren(children.add);
      expect(children.single.widget, isA<FieldSlider>());
    });
  });
}
