import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/ui/conte/conte_tab_host.dart';
import 'package:anicel/src/ui/editor_canvas_area.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';

import '../../helpers/a_session_of_painted_rows.dart';

/// 🚨WHATEVER DRAWS INTO A CEL HEARS WHICH OF ITS LAYERS IS STOOD ON
/// (card a-cel-holds-layers-of-its-own; 검증/서피스 2026-12-31): the canvas
/// and the conte are built again only for what they say they show of the
/// session, and neither said the layer stood on — a layer pressed left both
/// drawing into the one before.
void main() {
  final heard = <String, Object Function(EditorSessionManager session)>{
    'the canvas': EditorCanvasArea.shownBy,
    'the conte': ConteTabHost.printedBy,
  };

  /// A row of cels at 0, 2 and 4, the first of two layers, stood on its
  /// second.
  EditorSessionManager stood() {
    final s = sessionOf((s) => drawingRow(s, [2, 4]));
    s.selectLayer(s.layers.firstWhere((row) => row.frames.length > 2).id);
    s.selectFrameIndex(0);
    s.celLayers.add(s.activeLayer!.id, s.selectedFrame!.id);
    return s;
  }

  for (final MapEntry(key: who, value: of) in heard.entries) {
    test('🎯$who hears another layer of the cel stood on, and nothing where '
        'it is the one', () {
      final s = stood();
      final cel = s.selectedFrame!;
      expect(s.standingCelLayers.numberIn(cel), 2, reason: '⛔premise');
      final before = of(s);

      s.celLayers.standOn(cel.id, 2);
      expect(of(s), before);
      s.celLayers.standOn(cel.id, 1);
      final first = of(s);
      expect(first, isNot(before));
      s.celLayers.standOn(cel.id, 2);
      expect(of(s), isNot(first));
    });
  }

  test('⛔the playhead going over cels of one layer each is no news of it', () {
    final s = stood();
    s.selectFrameIndex(2);
    final turns = s.standingCelLayers.turns;
    for (final frame in [4, 2, 4]) {
      s.selectFrameIndex(frame);
    }
    expect(s.selectedFrame, isNotNull, reason: '⛔premise: on a cel');
    expect(s.standingCelLayers.turns, turns);
  });

  test('🎯another name to go by is: a cel not come to yet is stood on by '
      'it', () {
    final s = stood();
    final [_, second, _] = s.activeLayer!.frames;
    s.celLayers.add(s.activeLayer!.id, second.id);
    final turns = s.standingCelLayers.turns;
    s.selectFrameIndex(4);
    expect(s.standingCelLayers.turns, isNot(turns));
  });
}
