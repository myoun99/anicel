import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/ui/dialogs/size_fields_row.dart';
import 'package:anicel/src/ui/shortcuts/focused_text_field.dart';
import 'package:anicel/src/ui/timeline/layer_opacity_field.dart';
import 'package:anicel/src/ui/widgets/field_slider.dart';

import '../../helpers/number_box.dart';

/// Shared widgets the audit pulled out of copies, none named by a test
/// (2026-09-05). ↩️Three: the third, a panel's header row, went with the
/// last panel that wore one (I-212).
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
    testWidgets('no box takes the keyboard as it opens', (tester) async {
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

      expect(find.byType(EditableText), findsNWidgets(2));
      expect(focusedTextField(), isNull);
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

      await typeInTheBox(tester, 'canvas-width-field', '-12.5a');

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

      await typeInTheBox(tester, 'canvas-width-field', '8');
      await typeInTheBox(tester, 'canvas-height-field', '9');

      expect(changes, 2);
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
