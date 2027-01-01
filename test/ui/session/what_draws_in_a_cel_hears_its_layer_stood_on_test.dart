import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/ui/editor_canvas_area.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';

import '../../helpers/a_session_of_painted_rows.dart';

/// 🚨WHATEVER DRAWS INTO A CEL HEARS WHICH OF ITS LAYERS IS STOOD ON
/// (card a-cel-holds-layers-of-its-own; 검증/서피스 2026-12-31): the canvas
/// and the conte are built again only for what they say they show of the
/// session, and neither said the layer stood on — a layer pressed left both
/// drawing into the one before. The conte hears the turns themselves
/// (`StandingCelLayers.turns`): a seek is no news of the session's.
void main() {
  /// A row of cels at 0, 2 and 4, the first of two layers, stood on its
  /// second.
  EditorSessionManager stood() {
    final s = sessionOf((s) => drawingRow(s, [2, 4]));
    s.selectLayer(s.layers.firstWhere((row) => row.frames.length > 2).id);
    s.selectFrameIndex(0);
    s.celLayers.add(s.activeLayer!.id, s.selectedFrame!.id);
    return s;
  }

  test('🎯another layer of the cel stood on is heard, and nothing where it '
      'is the one', () {
    final s = stood();
    final cel = s.selectedFrame!;
    final over = s.standingCelLayers.numberIn(s.activeLayerId!, cel);
    expect(over, isNot(1), reason: '⛔premise');
    var heard = 0;
    s.standingCelLayers.turns.addListener(() => heard += 1);
    final before = EditorCanvasArea.shownBy(s);

    s.celLayers.standOn(s.activeLayerId!, cel.id, over);
    expect((EditorCanvasArea.shownBy(s), heard), (before, 0));
    s.celLayers.standOn(s.activeLayerId!, cel.id, 1);
    final first = EditorCanvasArea.shownBy(s);
    expect(first, isNot(before));
    expect(heard, greaterThan(0));
    heard = 0;
    s.celLayers.standOn(s.activeLayerId!, cel.id, over);
    expect(EditorCanvasArea.shownBy(s), isNot(first));
    expect(heard, greaterThan(0));
  });

  test('⛔the playhead going over cels of one layer each is no news of it', () {
    final s = stood();
    s.selectFrameIndex(2);
    final turns = s.standingCelLayers.turns.value;
    for (final frame in [4, 2, 4]) {
      s.selectFrameIndex(frame);
    }
    expect(s.selectedFrame, isNotNull, reason: '⛔premise: on a cel');
    expect(s.standingCelLayers.turns.value, turns);
  });

  test('🎯another name to go by is: a cel not come to yet is stood on by '
      'it', () {
    final s = stood();
    final [_, second, _] = s.activeLayer!.frames;
    s.celLayers.add(s.activeLayer!.id, second.id);
    var heard = 0;
    s.standingCelLayers.turns.addListener(() => heard += 1);
    s.selectFrameIndex(4);
    expect(heard, 1, reason: 'and a seek tells it by itself');
  });
}
