import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_blend_mode.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/services/cut_frame_composite_plan.dart';
import 'package:anicel/src/services/playback/cut_frame_composite_signature.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timeline/timeline_action_toolbar.dart';
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart';
import 'package:anicel/src/ui/timeline/timeline_grid_metrics.dart';
import 'package:anicel/src/ui/timeline/timeline_layer_controls_row.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/widgets/panel_flyout.dart';
import 'package:anicel/src/ui/widgets/rail_glyph_button.dart';

import '../../helpers/named_finders.dart';

/// R26 #30/#30-1: the layer's composite blend mode — model round-trip,
/// the shared composite visit, cache identity, the session commit and
/// the toolbar's PS/CSP-style blend dropdown (user rule 07-22: the type
/// button went back to function-TBD).
void main() {
  test('JSON: normal is omitted (pre-blend files read back unchanged); a '
      'non-normal blend round-trips', () {
    final plain = Layer(id: const LayerId('a'), name: 'A', frames: const []);
    expect(plain.toJson().containsKey('blendMode'), isFalse);
    expect(Layer.fromJson(plain.toJson()).blendMode, LayerBlendMode.normal);

    final multiplied = plain.copyWith(blendMode: LayerBlendMode.multiply);
    expect(multiplied.toJson()['blendMode'], 'multiply');
    expect(
      Layer.fromJson(multiplied.toJson()).blendMode,
      LayerBlendMode.multiply,
    );
    expect(multiplied == plain, isFalse, reason: 'blend joins equality');
  });

  test('the session commit lands on the layer and the shared composite '
      'visit carries it', () {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    s.createDrawingAtCurrentFrame();
    final layerId = s.activeLayer!.id;

    s.layerSwitches.setLayerBlendMode(layerId, LayerBlendMode.screen);
    expect(s.activeLayer!.blendMode, LayerBlendMode.screen);

    final entries = resolveCutFrameCompositeEntries(
      cut: s.activeCutOrNull!,
      frameIndex: 0,
    );
    final entry = entries.singleWhere((e) => e.layer.id == layerId);
    expect(entry.blendMode, LayerBlendMode.screen);
  });

  test('a blend change changes the composite cache identity', () {
    const base = CompositeLayerSignature(
      layerId: LayerId('a'),
      pictureId: PictureId.first(FrameId('f1')),
      opacity: 1,
      sourceRevision: 3,
    );
    const blended = CompositeLayerSignature(
      layerId: LayerId('a'),
      pictureId: PictureId.first(FrameId('f1')),
      opacity: 1,
      sourceRevision: 3,
      blendMode: LayerBlendMode.multiply,
    );
    expect(base == blended, isFalse);
    expect(
      base ==
          const CompositeLayerSignature(
            layerId: LayerId('a'),
            pictureId: PictureId.first(FrameId('f1')),
            opacity: 1,
            sourceRevision: 3,
          ),
      isTrue,
    );
  });

  testWidgets('R27 #6: the blend dropdown lives in the LAYER LABEL — it '
      'reads the row\'s own mode, commits a pick, speaks CSP Japanese in '
      'ja, and the toolbar no longer carries one', (tester) async {
    final committed = <(LayerId, LayerBlendMode)>[];
    addTearDown(() => AppText.settings.value = const AppLanguageSettings());
    // The chip asks the PROGRAM language itself (F-170) — nothing hands it
    // one — so the host sets the app's.
    Widget rowHost(Layer layer, AppLanguage language) {
      AppText.settings.value = AppLanguageSettings(programLanguage: language);
      return MaterialApp(
        home: Material(
          child: TimelineLayerControlsRow(
            layer: layer,
            active: false,
            metrics: TimelineGridMetrics.defaults,
            onSelectLayer: (_) {},
            onToggleLayerVisibility: (_) {},
            onLayerOpacityChanged: (_, _) {},
            onToggleLayerTimesheet: (_) {},
            onLayerMarkSelected: (_, _) {},
            onLayerBlendModeSelected: (id, mode) =>
                committed.add((id, mode)),
          ),
        ),
      );
    }

    final drawing = Layer(
      id: const LayerId('a'),
      name: 'A',
      kind: LayerKind.animation,
      frames: const [],
    );
    final chip = find.named('timeline-layer-blend-a');

    await tester.pumpWidget(rowHost(drawing, AppLanguage.en));
    expect(chip, findsOneWidget);
    expect(find.text('Normal'), findsOneWidget);

    await tester.tap(chip);
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(
        const ValueKey<String>('timeline-layer-blend-option-multiply'),
      ),
    );
    await tester.pumpAndSettle();
    expect(committed, [(const LayerId('a'), LayerBlendMode.multiply)]);

    // The chip prints the row's OWN mode.
    await tester.pumpWidget(
      rowHost(drawing.copyWith(blendMode: LayerBlendMode.multiply),
          AppLanguage.en),
    );
    expect(find.text('Multiply'), findsOneWidget);

    // ja: Clip Studio's terms (user rule 07-22 — ja localized first).
    await tester.pumpWidget(
      rowHost(drawing.copyWith(blendMode: LayerBlendMode.multiply),
          AppLanguage.ja),
    );
    expect(find.text('乗算'), findsOneWidget);

    // A non-compositing row (CAM) reserves the slot but shows no chip.
    await tester.pumpWidget(
      rowHost(
        Layer(
          id: const LayerId('a'),
          name: 'CAM',
          kind: LayerKind.camera,
          frames: const [],
        ),
        AppLanguage.en,
      ),
    );
    expect(chip, findsNothing);

    // ...and the toolbar's dropdown is gone for good.
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          // ⚠️The horizontal overflow scroller belongs to
          // [TimelineCommandBar], not to the toolbar — mounting the toolbar
          // bare means nothing absorbs a bar wider than the surface, and it
          // overflows as soon as a button is added anywhere on it. Stood in
          // for here rather than widening the surface to whatever today's
          // bar happens to measure.
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: TimelineActionToolbar(
              session: s,
              panelContext: TimelineToolbarPanelContext(s),
              onAddLayer: () {},
              onDeleteLayer: () {},
            ),
          ),
        ),
      ),
    );
    expect(
      find.byKey(const ValueKey<String>('timeline-layer-blend-menu-button')),
      findsNothing,
    );
  });

  testWidgets('🗣️I-203: the steps right of the opacity bar walk the chip '
      'list a mode a press, up and down — a folder from Pass through — and '
      'go dark at its ends', (tester) async {
    // 유저 2026-12-09: 「블렌드 리스트 순서기준 위/아래로 누를때마다 변경
    // 하는 동작. 블렌드모드 하나하나 결과 확인할때용」.
    final committed = <(LayerId, LayerBlendMode)>[];
    Future<void> show(LayerKind kind, LayerBlendMode mode) =>
        tester.pumpWidget(
          MaterialApp(
            home: Material(
              child: TimelineLayerControlsRow(
                layer: Layer(
                  id: const LayerId('a'),
                  name: 'A',
                  kind: kind,
                  blendMode: mode,
                  frames: const [],
                ),
                active: false,
                metrics: TimelineGridMetrics.defaults,
                onSelectLayer: (_) {},
                onToggleLayerVisibility: (_) {},
                onLayerOpacityChanged: (_, _) {},
                onToggleLayerTimesheet: (_) {},
                onLayerMarkSelected: (_, _) {},
                onLayerBlendModeSelected: (id, mode) =>
                    committed.add((id, mode)),
              ),
            ),
          ),
        );
    final up = find.named('timeline-layer-blend-step-up-a');
    final down = find.named('timeline-layer-blend-step-down-a');
    bool live(Finder half) =>
        tester.widget<RailGlyphButton>(half).onPressed != null;
    const a = LayerId('a');

    await show(LayerKind.animation, LayerBlendMode.multiply);
    await tester.tap(down);
    await tester.pump();
    await tester.tap(up);
    await tester.pump();
    expect(committed, [
      (a, LayerBlendMode.colorBurn),
      (a, LayerBlendMode.darken),
    ], reason: 'the chip list: …darken, multiply, color burn…');

    // 🗣️F-748 (유저 2026-12-23): 「연타하면 … 씹히거나 느리게 반응」 —
    // presses inside one frame each step on from the one before.
    committed.clear();
    await tester.tap(up);
    await tester.tap(up);
    await tester.tap(up);
    expect(committed, [
      (a, LayerBlendMode.darken),
      (a, LayerBlendMode.normal),
    ], reason: 'and none past the end of the list');
    await tester.pump();

    await show(LayerKind.animation, LayerBlendMode.normal);
    expect(live(up), isFalse, reason: 'a drawing row starts at Normal');
    expect(live(down), isTrue);

    await show(LayerKind.animation, LayerBlendMode.luminosity);
    expect(live(down), isFalse, reason: 'the list ends at Luminosity');
    expect(live(up), isTrue);

    committed.clear();
    await show(LayerKind.folder, LayerBlendMode.normal);
    await tester.tap(up);
    expect(committed, [(a, LayerBlendMode.passThrough)]);

    await show(LayerKind.camera, LayerBlendMode.normal);
    expect(up, findsNothing, reason: 'no chip, no steps — the slot stays');
  });

  testWidgets('R28 #2: the row blend control IS the tool-settings button — '
      'shared widget, no caret, centered in the blend slot', (tester) async {
    final drawing = Layer(
      id: const LayerId('a'),
      name: 'A',
      kind: LayerKind.animation,
      frames: const [],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: Align(
            alignment: Alignment.topLeft,
            child: TimelineLayerControlsRow(
              layer: drawing,
              active: false,
              metrics: TimelineGridMetrics.defaults,
              onSelectLayer: (_) {},
              onToggleLayerVisibility: (_) {},
              onLayerOpacityChanged: (_, _) {},
              onToggleLayerTimesheet: (_) {},
              onLayerMarkSelected: (_, _) {},
              onLayerBlendModeSelected: (_, _) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final chip = find.named('timeline-layer-blend-a');
    // The SHARED chip, not a bespoke label: the same picture the brush
    // panel's blend row shows ([PanelFlyoutChip]) — pressed as the rail
    // presses, through its plate face (I-57 ①).
    expect(
      chip,
      findsOneWidget,
      reason: 'the blend control keeps its name across the widget swap',
    );
    expect(tester.widget(chip), isA<RailPlateButton>());
    expect(
      find.descendant(of: chip, matching: find.byType(PanelFlyoutChip)),
      findsOneWidget,
    );

    // The user asked for the caret to go — text-only button.
    expect(
      find.descendant(of: chip, matching: find.byIcon(Icons.arrow_drop_down)),
      findsNothing,
      reason: 'R28 #2: the layer rail drops the dropdown caret',
    );

    // ...and the label sits CENTERED in the reserved slot, so the button
    // lines up under the legend's BLND header instead of hugging the
    // opacity bar on its left.
    final slot = find.ancestor(of: chip, matching: find.byType(SizedBox));
    final slotCenter = tester.getCenter(slot.first).dx;
    final buttonCenter = tester.getCenter(chip).dx;
    expect(
      (buttonCenter - slotCenter).abs(),
      lessThan(1.0),
      reason: 'R28 #2: the blend button is centered in its column',
    );
  });

  // 🗣️F-577 (유저 2026-11-10): 「레전드행의 블렌드 일괄조작은 지금처럼
  // 카메라랑 s행 무시」 — their blend cells hold their own buttons now.
  test('R27 #6: the legend bulk sets every DISPLAYED compositing row and '
      'leaves the rest alone — the camera row and an S row', () {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    s.layerStack.addLayerOfKind(LayerKind.se);
    final camera = s.layers.firstWhere((l) => l.kind == LayerKind.camera);
    final sound = s.layers.firstWhere((l) => l.kind == LayerKind.se);
    final drawing = s.layers.firstWhere(
      (l) => l.kind == LayerKind.animation,
    );

    s.layerSwitches.setBlendModeForLayers({
      drawing.id,
      camera.id,
      sound.id,
    }, LayerBlendMode.screen);

    LayerBlendMode blendOf(Layer layer) =>
        s.layers.firstWhere((l) => l.id == layer.id).blendMode;
    expect(blendOf(drawing), LayerBlendMode.screen);
    expect(
      blendOf(camera),
      LayerBlendMode.normal,
      reason: 'the camera row does not composite artwork',
    );
    expect(
      blendOf(sound),
      LayerBlendMode.normal,
      reason: 'nor does an S row',
    );
  });
}
