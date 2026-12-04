import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/brush_blend_mode.dart';
import 'package:anicel/src/models/brush_preset_id.dart';
import 'package:anicel/src/models/canvas_shape_kind.dart';
import 'package:anicel/src/services/canvas_read_source.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/brush/tool_choice.dart';

/// F-123: what the tools were holding travels as names beside the project,
/// and every part of it answers for itself.
void main() {
  const choice = ToolChoice(
    tool: CanvasTool.fillShape,
    presets: {
      CanvasTool.brush: BrushPresetId('pencil'),
      CanvasTool.eraser: BrushPresetId('soft'),
    },
    railTiles: {CanvasTool.fill: CanvasTool.fillShape},
    selectShape: CanvasShapeKind.lasso,
    cutShape: CanvasShapeKind.rect,
    fillShape: CanvasShapeKind.ellipse,
    fillBlendModeByTile: {
      (tool: CanvasTool.fillShape, shape: CanvasShapeKind.ellipse):
          BrushBlendMode.multiply,
    },
    cutStampBlendMode: BrushBlendMode.color,
    fillOpacityByTile: {(tool: CanvasTool.fill, shape: null): 0.5},
    cutStampOpacity: 1.0,
    cutStampSpacing: 0.5,
    cutDeletesSourceByTile: {(tool: CanvasTool.cutWhole, shape: null): true},
    cutSourceByTile: {
      (tool: CanvasTool.cut, shape: CanvasShapeKind.lasso):
          CanvasReadSource.display,
    },
  );

  test('a choice round-trips through its JSON, part by part', () {
    final back = ToolChoice.fromJson(choice.toJson());
    expect(back.tool, CanvasTool.fillShape);
    expect(back.presets, {
      CanvasTool.brush: const BrushPresetId('pencil'),
      CanvasTool.eraser: const BrushPresetId('soft'),
    });
    expect(back.railTiles, {CanvasTool.fill: CanvasTool.fillShape});
    expect(back.selectShape, CanvasShapeKind.lasso);
    expect(back.cutShape, CanvasShapeKind.rect);
    expect(back.fillShape, CanvasShapeKind.ellipse);
    expect(back.fillBlendModeByTile, {
      (tool: CanvasTool.fillShape, shape: CanvasShapeKind.ellipse):
          BrushBlendMode.multiply,
    });
    expect(back.cutStampBlendMode, BrushBlendMode.color);
    expect(back.fillOpacityByTile, {
      (tool: CanvasTool.fill, shape: null): 0.5,
    });
    expect(back.cutStampOpacity, 1.0);
    expect(back.cutStampSpacing, 0.5, reason: "the stamp's spacing");
    expect(back.cutDeletesSourceByTile, {
      (tool: CanvasTool.cutWhole, shape: null): true,
    }, reason: 'I-90 「원본 삭제」');
    expect(back.cutSourceByTile, {
      (tool: CanvasTool.cut, shape: CanvasShapeKind.lasso):
          CanvasReadSource.display,
    }, reason: 'I-163 대상');
  });

  test('nothing chosen writes nothing', () {
    expect(const ToolChoice().toJson(), isEmpty);
  });

  test('🚨a part this build cannot read is ABSENT — the rest still lands', () {
    final back = ToolChoice.fromJson({
      'tool': 'airbrush',
      'presets': {'brush': 'pencil', 'smudge': 'x', 'eraser': ''},
      'railTiles': {'fill': 'bucket', 'cut': 'cutStamp'},
      'selectShape': 'star',
      'cutShape': 'rect',
      'fillBlendModeByTile': {'fill': 'glow', 'fillShape/line': 'multiply'},
      'fillOpacityByTile': {'fill': 1.5, 'fillShape/lasso': 0.25},
      'cutStampOpacity': 0.25,
      'cutStampSpacing': 40,
      'cutDeletesSourceByTile': {'cutWhole': 'yes', 'cut/rect': true},
      'cutSourceByTile': {'cut/rect': 'screen', 'cut/line': 'display'},
    });
    expect(back.tool, isNull, reason: 'a tool this build does not have');
    expect(
      back.presets,
      {CanvasTool.brush: const BrushPresetId('pencil')},
      reason: 'an unknown tool and an empty id are both left out',
    );
    expect(
      back.railTiles,
      {CanvasTool.cut: CanvasTool.cutStamp},
      reason: 'a tile this build does not have is left out',
    );
    expect(back.selectShape, isNull);
    expect(back.cutShape, CanvasShapeKind.rect);
    expect(
      back.fillBlendModeByTile,
      isEmpty,
      reason: 'a blend this build does not have, and a tile the fill has not',
    );
    expect(back.fillOpacityByTile, {
      (tool: CanvasTool.fillShape, shape: CanvasShapeKind.lasso): 0.25,
    }, reason: 'past 1 is not an opacity');
    expect(back.cutStampOpacity, 0.25);
    expect(back.cutStampSpacing, isNull, reason: 'past 400% is not one');
    expect(back.cutDeletesSourceByTile, {
      (tool: CanvasTool.cut, shape: CanvasShapeKind.rect): true,
    }, reason: 'a word is not a switch');
    expect(
      back.cutSourceByTile,
      isEmpty,
      reason: 'a 대상 this build does not have, and a tile the cut has not',
    );
  });
}
