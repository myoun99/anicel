// The pictures of the guide's layer colour page (`layer-color.md`): the
// ball's shadow shown in the shadow's two colours, the layer pill's list
// open on its layer colour level, and the one window the presets are kept
// in. Run with every other scene (guide_shots.dart).
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/layer_color.dart';
import 'package:anicel/src/models/layer_color_preset.dart';
import 'package:anicel/src/ui/timeline/timeline_action_toolbar.dart';

import '../helpers/panel_finders.dart' show visibleCanvasRect;
import 'guide_shots.dart';

/// The two presets a person makes first: a shadow and a highlight.
const _shadow = LayerColor(main: 0xFF3E8CEC, sub: 0xFFD6E6FF);
const _highlight = LayerColor(main: 0xFFE53935, sub: 0xFFFFE0DC);

String _highlightIn(AppLanguage language) => switch (language) {
  AppLanguage.ko => '하이라이트',
  AppLanguage.ja => 'ハイライト',
  AppLanguage.en => 'Highlight',
  AppLanguage.fr => 'Lumière',
  AppLanguage.zhHans => '高光',
  AppLanguage.zhHant => '高光',
};

/// The layer colour's scenes in [language] — after [guideShots] in a
/// `<lang>_test.dart`, whose faces they are drawn in.
void guideLayerColorShots(AppLanguage language) {
  testWidgets(
    'the layer colours, ${language.name}',
    (tester) async {
      outDir = '$outRoot/${language.name}/img';
      Directory(outDir).createSync(recursive: true);
      final words = wordsFor(language);
      await pumpApp(tester, sampleProject(language), language);
      final s = sessionOf(tester);
      await drawSample(tester);
      s.selectCut(cut1);
      await settleReal(tester, 4);
      await fitCanvas(tester);
      await tester.runAsync(() async {
        for (final (id, name, color) in [
          ('shadow', words.shadow, _shadow),
          ('highlight', _highlightIn(language), _highlight),
        ]) {
          await s.layerColorPresets.keep(
            LayerColorPreset(id: id, name: name, color: color),
          );
        }
      });

      // The shadow's row in the shadow's colours, stood on.
      s.layerColors.pickLayerColor(
        shadowLayer,
        main: _shadow.main,
        sub: _shadow.sub,
      );
      s.selectLayer(shadowLayer);
      s.selectFrameIndex(9);
      await settleReal(tester);
      await shot(
        tester,
        'layer-color',
        rect: Rect.fromLTRB(
          bottomDock(tester).left,
          visibleCanvasRect(tester).top - 8,
          bottomDock(tester).right,
          timelineRows(tester).bottom,
        ),
        ratio: 2,
      );

      // The layer pill's list, its layer colour level open.
      final pill = find
          .descendant(
            of: find.byType(TimelineActionToolbar),
            matching: byKey('timeline-layer-menu-button'),
          )
          .first;
      await bringIn(tester, pill);
      await tester.tap(pill);
      await settleReal(tester, 4);
      await tester.tap(byKey('layer-color-button-opener'));
      await settleReal(tester, 4);
      await shot(
        tester,
        'layer-color-menu',
        rect: tester
            .getRect(pill)
            .expandToInclude(keyed(tester, ['layer-color-']))
            .inflate(16),
        ratio: 2,
      );

      // The window the presets are kept in.
      await tester.tap(byKey('layer-color-preset-manage'));
      // Past the window's fade in: caught early, the canvas showed through
      // it.
      await settle(tester, 10);
      await settleReal(tester, 4);
      await shot(
        tester,
        'layer-color-presets',
        rect: tester.getRect(
          find
              .descendant(
                of: byKey('layer-color-preset-window'),
                matching: find.byType(Material),
              )
              .first,
        ),
        ratio: 2,
      );
      await closeWindow(tester);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );
}
