import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show SemanticsNode;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/input/arena_tap_hold.dart';
import 'package:anicel/src/ui/timeline/layer_label_controls.dart'
    show LayerMarkEdit;
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/ui/timeline/layer_rail_columns.dart'
    show layerRailEndPadding, noOptionalRailColumns;
import 'package:anicel/src/ui/timeline/timeline_grid_metrics.dart';
import 'package:anicel/src/ui/timeline/timeline_layer_controls_header.dart';
import 'package:anicel/src/ui/text/app_strings.dart' show AppText;
import 'package:anicel/src/ui/timeline/timeline_layer_controls_row.dart';
import 'package:anicel/src/ui/widgets/field_slider.dart';
import 'package:anicel/src/ui/widgets/panel_flyout.dart';
import 'package:anicel/src/ui/widgets/rail_glyph_button.dart';
import 'package:anicel/src/ui/widgets/row_plate.dart';
import '../helpers/app_icon_button_probe.dart';
import '../helpers/named_finders.dart';

void main() {
  group('TimelineLayerControlsHeader', () {
    testWidgets('the wide add-layer button is GONE — the header is the legend '
        '(R-toolbar round) with the column cells exposed by key', (
      tester,
    ) async {
      await tester.pumpWidget(_header());

      expect(
        find.byKey(const ValueKey<String>('timeline-add-layer-button')),
        findsNothing,
      );
      for (final cell in [
        'legend-sections',
        'legend-sheet',
        'legend-mark',
        'legend-kind',
        'legend-layer',
        'legend-clip',
        'legend-matte',
        'legend-fx',
        'legend-eye',
        'legend-opacity',
      ]) {
        expect(find.byKey(ValueKey<String>(cell)), findsOneWidget);
      }
      // 🗣️F-443 (유저 2026-10-23): 「레전드의 se버튼은 필요없으니 잔재 싹
      // 삭제」 — the speaker is an SE row's own button now.
      expect(
        find.byKey(const ValueKey<String>('legend-mute')),
        findsNothing,
      );
    });

    testWidgets('LAYER is a plain heading now (R4 #3): no flyout, no add '
        'entry — the command bar owns Add Layer', (tester) async {
      await tester.pumpWidget(_header());

      await tester.tap(find.byKey(const ValueKey<String>('legend-layer')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('legend-layer-add')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('legend-lanes-expand')),
        findsNothing,
      );
    });
  });

  group('TimelineLayerControlsRow', () {
    testWidgets('exposes stable row keys', (tester) async {
      final layer = _layer();

      await tester.pumpWidget(_row(layer: layer));

      expect(
        find.named('timeline-layer-row-${layer.id}'),
        findsOneWidget,
      );
      expect(
        find.named('timeline-layer-name-${layer.id}'),
        findsOneWidget,
      );
      expect(
        find.named('timeline-layer-type-button-${layer.id}'),
        findsOneWidget,
      );
      expect(
        find.named('timeline-layer-visibility-${layer.id}'),
        findsOneWidget,
      );
      expect(
        find.named('timeline-layer-opacity-${layer.id}'),
        findsOneWidget,
      );
    });

    testWidgets('the row border stays a constant 1px side/bottom set — the '
        'ACTIVE accent is color only, never a 2px content shift '
        '(UI-R10 #20)', (tester) async {
      final layer = _layer();

      Border borderOf() {
        final plate = tester.widget<RowPlate>(
          find.descendant(
            of: find.named('timeline-layer-row-${layer.id}'),
            matching: find.byType(RowPlate),
          ),
        );
        return plate.decoration!.border! as Border;
      }

      await tester.pumpWidget(_row(layer: layer));
      final restBorder = borderOf();
      expect(
        restBorder.top,
        BorderSide.none,
        reason:
            'the neighbor above '
            '(or the legend header) owns the seam',
      );
      expect(restBorder.bottom.width, 1);
      expect(restBorder.left.width, 1);
      expect(restBorder.right.width, 1);

      await tester.pumpWidget(_row(layer: layer, active: true));
      final activeBorder = borderOf();
      expect(activeBorder.top, BorderSide.none);
      expect(activeBorder.bottom.width, 1);
      // UI-R18 #5: selection speaks through the BACKGROUND alone — the
      // border never changes with activation.
      expect(
        activeBorder.bottom.color,
        restBorder.bottom.color,
        reason: 'no accent border; the row fill carries the selection',
      );
    });

    testWidgets('tapping row selects layer', (tester) async {
      final layer = _layer();
      LayerId? selectedLayerId;

      await tester.pumpWidget(
        _row(
          layer: layer,
          onSelectLayer: (layerId) => selectedLayerId = layerId,
        ),
      );

      await tester.tap(
        find.named('timeline-layer-row-${layer.id}'),
      );

      expect(selectedLayerId, layer.id);
    });

    testWidgets('tapping layer name selects layer', (tester) async {
      final layer = _layer();
      LayerId? selectedLayerId;

      await tester.pumpWidget(
        _row(
          layer: layer,
          onSelectLayer: (layerId) => selectedLayerId = layerId,
        ),
      );

      await tester.tap(
        find.named('timeline-layer-name-${layer.id}'),
      );

      expect(selectedLayerId, layer.id);
    });

    testWidgets('tapping visibility button toggles layer visibility', (
      tester,
    ) async {
      final layer = _layer();
      LayerId? toggledLayerId;

      await tester.pumpWidget(
        _row(
          layer: layer,
          onToggleLayerVisibility: (layerId) => toggledLayerId = layerId,
        ),
      );

      await tester.tap(
        find.named('timeline-layer-visibility-${layer.id}'),
      );

      expect(toggledLayerId, layer.id);
    });

    testWidgets('changing opacity invokes callback with layer id and value', (
      tester,
    ) async {
      final layer = _layer();
      LayerId? changedLayerId;
      double? changedOpacity;

      await tester.pumpWidget(
        _row(
          layer: layer,
          onLayerOpacityChanged: (layerId, opacity) {
            changedLayerId = layerId;
            changedOpacity = opacity;
          },
        ),
      );

      final slider = tester.widget<FieldSlider>(
        find.named('timeline-layer-opacity-${layer.id}'),
      );
      slider.onChanged?.call(0.25);

      expect(changedLayerId, layer.id);
      expect(changedOpacity, 0.25);
    });

    testWidgets('the row slider FOLLOWS a master-bar drag targeting it and '
        'snaps back when the drag ends (UI-R6 #2)', (tester) async {
      final layer = _layer();
      final preview = ValueNotifier<({Set<LayerId> layerIds, double opacity})?>(
        null,
      );
      addTearDown(preview.dispose);

      await tester.pumpWidget(_row(layer: layer, opacityDragPreview: preview));
      final sliderFinder = find.named('timeline-layer-opacity-${layer.id}');
      expect(tester.widget<FieldSlider>(sliderFinder).value, 1.0);

      // A drag step targeting THIS layer moves the slider live.
      preview.value = (layerIds: {layer.id}, opacity: 0.3);
      await tester.pump();
      expect(
        tester.widget<FieldSlider>(sliderFinder).value,
        closeTo(0.3, 1e-9),
      );

      // A drag targeting OTHER rows leaves it at rest.
      preview.value = (layerIds: {const LayerId('someone-else')}, opacity: 0.7);
      await tester.pump();
      expect(tester.widget<FieldSlider>(sliderFinder).value, 1.0);

      // Release: back to the layer's own (repo) value.
      preview.value = null;
      await tester.pump();
      expect(tester.widget<FieldSlider>(sliderFinder).value, 1.0);
    });

    testWidgets('active row exposes selected-layer semantic key', (
      tester,
    ) async {
      final layer = _layer();

      await tester.pumpWidget(_row(layer: layer, active: true));

      expect(
        find.named('timeline-selected-layer'),
        findsOneWidget,
      );

      await tester.pumpWidget(_row(layer: layer));

      expect(
        find.named('timeline-selected-layer'),
        findsNothing,
      );
    });

    testWidgets('the row stands on ONE plate: the tap hold wears the row\'s '
        'name, the plate holds the slots inside its borders and says the '
        'row\'s node over them (card frame-panels-build-in-one-frame)', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final layer = _layer();
      final row = find.named('timeline-layer-row-${layer.id}');
      final plate = find.descendant(of: row, matching: find.byType(RowPlate));
      final slots = find.descendant(of: plate, matching: find.byType(Flex));

      Widget? parentOf(Finder finder) {
        Widget? parent;
        tester.element(finder).visitAncestorElements((element) {
          parent = element.widget;
          return false;
        });
        return parent;
      }

      // Where a screen reader is told the node stands, in the view's
      // pixels — so in logical ones, divided by the pixel ratio.
      Rect placeOf(SemanticsNode node) {
        var rect = node.rect;
        for (SemanticsNode? at = node; at != null; at = at.parent) {
          if (at.transform case final transform?) {
            rect = MatrixUtils.transformRect(transform, rect);
          }
        }
        final ratio = tester.view.devicePixelRatio;
        return Rect.fromLTRB(
          rect.left / ratio,
          rect.top / ratio,
          rect.right / ratio,
          rect.bottom / ratio,
        );
      }

      await tester.pumpWidget(_row(layer: layer));
      expect(tester.widget(row), isA<ArenaTapHold>());
      expect(find.descendant(of: row, matching: plate), findsOneWidget);
      expect(parentOf(slots.first), isA<RowPlate>());
      expect(
        tester.getRect(slots.first),
        const EdgeInsets.fromLTRB(
          timelineLayerRowLeadingBorder,
          0,
          layerRailEndPadding + 1,
          1,
        ).deflateRect(tester.getRect(plate)),
        reason: 'the borders and the end padding stand the slots in',
      );
      final node = tester.getSemantics(plate);
      expect(node.label, 'layer');
      expect(placeOf(node), tester.getRect(slots.first));

      await tester.pumpWidget(_row(layer: layer, active: true));
      expect(tester.getSemantics(plate).label, 'selected layer');
      semantics.dispose();
    });

    testWidgets('the row\'s node speaks the PROGRAM language, as the conte\'s '
        'own rows do — it was English whatever the app read in', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      addTearDown(() => AppText.settings.value = const AppLanguageSettings());
      AppText.settings.value = const AppLanguageSettings(
        programLanguage: AppLanguage.ko,
      );
      final layer = _layer();
      final plate = find.descendant(
        of: find.named('timeline-layer-row-${layer.id}'),
        matching: find.byType(RowPlate),
      );
      expect(
        AppText.strings.semLayer,
        isNot('layer'),
        reason: '⛔전제: the table has the word in Korean',
      );

      await tester.pumpWidget(_row(layer: layer));
      expect(tester.getSemantics(plate).label, AppText.strings.semLayer);

      await tester.pumpWidget(_row(layer: layer, active: true));
      expect(
        tester.getSemantics(plate).label,
        AppText.strings.semSelectedLayer,
      );
      semantics.dispose();
    });

    testWidgets('tapping timesheet toggle reports the layer', (tester) async {
      final layer = _layer();
      LayerId? toggledLayerId;

      await tester.pumpWidget(
        _row(
          layer: layer,
          onToggleLayerTimesheet: (layerId) => toggledLayerId = layerId,
        ),
      );

      expect(find.tooltipSaying('Remove from timesheet'), findsOneWidget);

      await tester.tap(
        find.named('timeline-layer-timesheet-${layer.id}'),
      );

      expect(toggledLayerId, layer.id);
    });

    testWidgets('excluded layer offers the add-to-timesheet tooltip', (
      tester,
    ) async {
      final layer = _layer().copyWith(onTimesheet: false);

      await tester.pumpWidget(_row(layer: layer));

      expect(find.tooltipSaying('Add to timesheet'), findsOneWidget);
      expect(find.tooltipSaying('Remove from timesheet'), findsNothing);
    });

    testWidgets('selecting a mark from the chip popup reports it', (
      tester,
    ) async {
      final layer = _layer();
      LayerId? markedLayerId;
      LayerMark? selectedMark;

      await tester.pumpWidget(
        _row(
          layer: layer,
          onLayerMarkSelected: (layerId, edit) {
            markedLayerId = layerId;
            selectedMark = edit(LayerMark.none);
          },
        ),
      );

      await tester.tap(
        find.named('timeline-layer-mark-${layer.id}'),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey<String>('layer-mark-stage-paper')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(
          const ValueKey<String>('layer-mark-option-paper-layout'),
        ),
      );
      await tester.pumpAndSettle();

      expect(markedLayerId, layer.id);
      expect(selectedMark, const LayerMark.paper(LayerProcess.layout));
    });

    testWidgets('the mark picker opens the SHARED flyout — R6 #4, the last '
        'raw PopupMenuButton and the only one whose rows name colours', (
      tester,
    ) async {
      final layer = _layer();
      await tester.pumpWidget(_row(layer: layer));

      final chip = find.named('timeline-layer-mark-${layer.id}');
      expect(
        chip,
        findsOneWidget,
        reason: 'the rail key survives the migration',
      );
      // The rail's plate face ([RailFlyoutTrigger]), which opens the shared
      // list as [PanelFlyoutTrigger] does — the row height below says it is
      // that list. ↩️It was a [PanelFlyoutTrigger] of its own (I-57 ①).
      expect(tester.widget(chip), isA<RailPlateButton>());

      await tester.tap(chip);
      await tester.pumpAndSettle();

      // The row height is the shared list's, not Material's 48 and not the
      // 36 this menu used to hand-write.
      expect(
        tester
            .widget<PopupMenuItem<PanelFlyoutItem>>(
              find.byKey(const ValueKey<String>('layer-mark-option-none')),
            )
            .height,
        32,
      );
    });

    testWidgets('every kind carries the timesheet toggle (unified layer '
        'controls)', (tester) async {
      final storyboardLayer = _layer().copyWith(kind: LayerKind.storyboard);

      await tester.pumpWidget(_row(layer: storyboardLayer));

      expect(
        find.named('timeline-layer-timesheet-${storyboardLayer.id}'),
        findsOneWidget,
      );
      expect(
        find.named('timeline-layer-mark-${storyboardLayer.id}'),
        findsOneWidget,
      );
    });

    testWidgets('the camera layer carries both chips AND the opacity '
        'slider (camera-view dim, unified layer controls)', (tester) async {
      final cameraLayer = _layer().copyWith(kind: LayerKind.camera);

      await tester.pumpWidget(_row(layer: cameraLayer));

      expect(
        find.named('timeline-layer-timesheet-${cameraLayer.id}'),
        findsOneWidget,
      );
      expect(
        find.named('timeline-layer-mark-${cameraLayer.id}'),
        findsOneWidget,
      );
      expect(
        find.named('timeline-layer-opacity-${cameraLayer.id}'),
        findsOneWidget,
      );
    });
  });

  /// R8: the label's fx switch is a MASTER over the row's per-group
  /// switches, so it has a third look — and the tooltip has to say which
  /// way a tap will resolve the row.
  group('the fx master switch (R8)', () {
    Finder fxButton(Layer layer) =>
        find.named('timeline-layer-fx-${layer.id}');

    TextStyle glyphStyle(WidgetTester tester, Layer layer) {
      final glyph = tester.widget<RailGlyphButton>(fxButton(layer)).glyph;
      expect(glyph, isA<RailTextGlyph>().having((g) => g.text, 'text', 'fx'));
      return (glyph as RailTextGlyph).style;
    }

    testWidgets('MIXED reads as neither on nor off — half accent plus an '
        'underline the colour-blind eye can see', (tester) async {
      final layer = _layer();

      await tester.pumpWidget(
        _row(layer: layer, fxState: LayerFxState.on, onToggleLayerFx: (_) {}),
      );
      final on = glyphStyle(tester, layer);
      expect(on.decoration, TextDecoration.none);

      await tester.pumpWidget(
        _row(layer: layer, fxState: LayerFxState.off, onToggleLayerFx: (_) {}),
      );
      final off = glyphStyle(tester, layer);
      expect(off.decoration, TextDecoration.none);

      await tester.pumpWidget(
        _row(
          layer: layer,
          fxState: LayerFxState.mixed,
          onToggleLayerFx: (_) {},
        ),
      );
      final mixed = glyphStyle(tester, layer);
      expect(mixed.decoration, TextDecoration.underline);
      expect(mixed.color, isNot(on.color));
      expect(mixed.color, isNot(off.color));
      expect(
        mixed.color!.a,
        closeTo(on.color!.a * 0.5, 0.01),
        reason: 'the ON accent held back to half',
      );
    });

    testWidgets('the tooltip names what a tap will do to the whole row', (
      tester,
    ) async {
      final layer = _layer();

      for (final (state, expected) in [
        (LayerFxState.on, 'Bypass layer FX'),
        (LayerFxState.off, 'Apply layer FX'),
        (LayerFxState.mixed, 'Bypass all layer FX (some are off)'),
      ]) {
        await tester.pumpWidget(
          _row(layer: layer, fxState: state, onToggleLayerFx: (_) {}),
        );
        expect(
          tester.appIconButton(fxButton(layer)).tooltip,
          expected,
          reason: 'state $state',
        );
      }
    });

    testWidgets('tapping reports the layer once', (tester) async {
      final layer = _layer();
      final taps = <LayerId>[];

      await tester.pumpWidget(
        _row(
          layer: layer,
          fxState: LayerFxState.mixed,
          onToggleLayerFx: taps.add,
        ),
      );
      await tester.tap(fxButton(layer));
      await tester.pump();

      expect(taps, [layer.id]);
    });
  });
}

Widget _header() {
  return const MaterialApp(
    home: Material(
      child: TimelineLayerControlsHeader(
        metrics: TimelineGridMetrics.defaults,
        optionalColumns: noOptionalRailColumns,
      ),
    ),
  );
}

Widget _row({
  required Layer layer,
  bool active = false,
  ValueChanged<LayerId>? onSelectLayer,
  ValueChanged<LayerId>? onToggleLayerVisibility,
  void Function(LayerId layerId, double opacity)? onLayerOpacityChanged,
  ValueChanged<LayerId>? onToggleLayerTimesheet,
  void Function(LayerId layerId, LayerMarkEdit edit)? onLayerMarkSelected,
  LayerFxState fxState = LayerFxState.on,
  ValueChanged<LayerId>? onToggleLayerFx,
  ValueListenable<({Set<LayerId> layerIds, double opacity})?>?
  opacityDragPreview,
}) {
  return MaterialApp(
    home: Material(
      child: TimelineLayerControlsRow(
        layer: layer,
        active: active,
        metrics: TimelineGridMetrics.defaults,
        onSelectLayer: onSelectLayer ?? (_) {},
        onToggleLayerVisibility: onToggleLayerVisibility ?? (_) {},
        onLayerOpacityChanged: onLayerOpacityChanged ?? (_, _) {},
        onToggleLayerTimesheet: onToggleLayerTimesheet ?? (_) {},
        onLayerMarkSelected: onLayerMarkSelected ?? (_, _) {},
        fxState: fxState,
        onToggleLayerFx: onToggleLayerFx,
        opacityDragPreview: opacityDragPreview,
      ),
    ),
  );
}

Layer _layer() {
  return Layer(
    id: const LayerId('layer-test'),
    name: 'Layer Test',
    frames: const [],
  );
}
