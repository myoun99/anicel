import 'dart:io';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/cel_layers.dart';
import 'package:anicel/src/models/cel_layers_edited.dart';
import 'package:anicel/src/models/pixel_clipboard_verb.dart';
import 'package:anicel/src/services/cel_pixel_overwrite.dart'
    show CelPixelVerb;
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/panels/inner_layer_hands.dart'
    show stepInnerLayer;

import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/every_work_on_a_cel.dart';

/// 🗣️유저 2026-12-31: 「이너레이어는 … 절대 버그 안나도록 최대한 다방면으로
/// 검증하고 철저하게하자」 (card inner-layers-are-proven-from-every-side, ①).
///
/// EVERY WORK THAT WRITES A CEL'S PIXELS, IN THE WHOLE APP: it writes the
/// layer stood on and no other of the cel's, one undo takes it back whole,
/// and a redo lays it again. The works are the tools of [CanvasTool], the
/// rows of [CelPixelVerb] and [PixelClipboardVerb], the nudge and the
/// stroke laid again — [worksOnACel] is asked to name every value of the
/// three, so one added is asked here too. A hand does them on the canvas, and
/// on the conte's picture of the cel as well: each cel in a file of its own
/// ([WorkedCel]), and here what is asked of them all.
void main() {
  opensTheEnginesScreens();

  test('⛔every tool, every row of the colour edit list and of its clipboard '
      'is a work here, or says why it is none', () {
    final named = {for (final work in worksOnACel) ...work.of};
    expect(
      {
        ...CanvasTool.values,
        ...CelPixelVerb.values,
        ...PixelClipboardVerb.values,
      }.difference(named).difference(worksWritingNoCel.keys.toSet()),
      isEmpty,
    );
  });

  test('⛔every cel the works are done in has a file that does them', () {
    final said = [
      for (final file in Directory('test/ui/canvas').listSync())
        if (file is File && file.path.endsWith('_test.dart'))
          file.readAsStringSync(),
    ];
    expect(
      [
        for (final cel in WorkedCel.values)
          if (!said.any((file) => file.contains('everyWorkOn($cel)'))) cel,
      ],
      isEmpty,
    );
  });

  // F-761's key, pressed with the pen down (검증/메인PC 2027-01-01) — and
  // the rows' own, and a press on either by another hand.
  for (final (:by, :stands)
      in <({String by, void Function(AppOfWorks) stands})>[
    (by: 'nothing', stands: (_) {}),
    (
      by: 'the key of the layers in the cel',
      stands: (app) => stepInnerLayer(app.session, up: false),
    ),
    (
      by: 'a press on a layer in the cel',
      stands: (app) => app.session.celLayers.standOn(app.row, app.cel, 1),
    ),
    (
      by: 'the key of the rows',
      stands: (app) => app.session.walkToRow(app.anotherRow),
    ),
    (
      by: 'a press on a row',
      stands: (app) => app.session.standOnRow(app.anotherRow),
    ),
  ]) {
    testWidgets('🚨a stroke is whole in the layer it began on, whatever would '
        'stand elsewhere under the pen: $by', (tester) async {
      final app = await AppOfWorks.open(
        tester,
        CelLayers(nodes: const [CelLayer.first, CelLayer(number: 2)]),
        on: 2,
        hand: PointerDeviceKind.stylus,
      );
      final before = app.pictures();
      await app.drag(CanvasTool.brush);
      final whole = app.pictures();
      expect(layersMoved(before, whole), {2}, reason: '⛔premise');
      app.session.undo();
      await app.lands();

      final steps = app.steps;
      await app.drag(CanvasTool.brush, midway: () => stands(app));
      expect(layersMoved(whole, app.pictures()), isEmpty);
      expect(app.steps, steps + 1);
      expect(
        (
          app.session.activeLayerId,
          app.session.standingCelLayers.numberIn(
            app.session.activeLayerId!,
            app.session.selectedFrame!,
          ),
        ),
        (app.row, 2),
        reason: 'it waits for the pen, as the playhead does',
      );
      stands(app);
      await app.lands();
      expect(
        (
          app.session.activeLayerId,
          app.session.standingCelLayers.numberIn(
            app.row,
            app.session.layerById(app.row)!.frames.single,
          ),
        ),
        by == 'nothing' ? (app.row, 2) : isNot((app.row, 2)),
        reason: '⛔premise: with the pen up it stands there',
      );
    });
  }

  // ↩️The selection's pill cut a layer whose eye was shut (검증/서피스
  // 2026-12-31).
  for (final (cel: (:cel, :layers, :on), :conte) in [
    for (final cel in _shut)
      for (final conte in [false, true]) (cel: cel, conte: conte),
  ]) {
    testWidgets('🚨no work writes a layer that does not show, nor any other '
        'in its place: $cel, on the ${conte ? 'conte' : 'canvas'}', (
      tester,
    ) async {
      final app = await AppOfWorks.open(
        tester,
        layers,
        on: on,
        hand: PointerDeviceKind.mouse,
        conte: conte,
      );
      final wrong = <String>[];
      final (before, steps) = (app.pictures(), app.steps);
      for (final work in worksOnACel.where((work) => !conte || work.byHand)) {
        await work.done(app);
        await app.letGo();
        if (layersMoved(before, app.pictures()) case final wrote
            when wrote.isNotEmpty) {
          wrong.add('${work.name}: wrote $wrote');
        }
        if (app.steps != steps) {
          wrong.add('${work.name}: ${app.steps - steps} steps');
        }
        while (app.steps > steps) {
          app.session.undo();
          await app.lands();
        }
      }
      expect(wrong, isEmpty);
    });
  }
}

/// The cels nothing may be written in: the one stood on does not show.
final List<({String cel, CelLayers layers, int on})> _shut = [
  (
    cel: 'its own eye shut',
    layers: CelLayers(
      nodes: [
        CelLayer.first,
        CelLayer(number: 2, laying: laidPlain.withEye(isVisible: false)),
      ],
    ),
    on: 2,
  ),
  (
    cel: 'its folder\'s eye shut',
    layers: CelLayers(
      nodes: [
        CelLayer.first,
        CelFolder(
          name: 'folder',
          laying: laidPlain.withEye(isVisible: false),
          nodes: const [CelLayer(number: 2)],
        ),
      ],
    ),
    on: 2,
  ),
];
