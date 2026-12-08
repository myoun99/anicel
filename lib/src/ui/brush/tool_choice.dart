import '../../models/brush_blend_mode.dart';
import '../../models/brush_preset_id.dart';
import '../../models/brush_shape.dart';
import '../../models/canvas_shape_kind.dart';
import '../../models/shape_tool_options.dart';
import '../../services/canvas_read_source.dart';
import 'brush_tool_state.dart';
import 'paint_tool_state_notifier.dart';

/// What a person's tools were holding when the project was saved (F-123):
/// the tool in hand, the brush each paint tool held, the tile each rail
/// group was left on, the outline each tracing verb drags, the blend and
/// the settings each shape-tool tile kept, the blend and the opacity each
/// fill tile kept, the stamp's blend, opacity and spacing, whether each cut
/// tile takes what it cuts and what it reads.
///
/// 유저 2026-09-13: 「저장시 마지막으로 고른 툴 상태(무슨 브러시인지, 무슨
/// 지우개인지, 채우기툴에서 뭐 골라져있는지 등) … 존재안하는게 있으면 해당
/// 분야만 초기값으로」.
///
/// ⛔NOT the colour: every tool shares it (the notifier's own law), so it is
/// not something one tool was holding. (The stabilizer was shared too until
/// it became the brush's own — F-418-Q6.)
///
/// 🚨EVERY PART ANSWERS FOR ITSELF. A name this build does not know, an
/// opacity out of range — that part reads as absent and keeps its default,
/// and the rest still lands. This reads names; which tile a group may hold
/// and which tools hold a brush are the notifier's and the workspace's laws,
/// and they apply them when the choice is resumed.
class ToolChoice {
  const ToolChoice({
    this.tool,
    this.presets = const {},
    this.railTiles = const {},
    this.selectShape,
    this.cutShape,
    this.fillShape,
    this.drawShape,
    this.fillBlendModeByTile = const {},
    this.cutStampBlendMode,
    this.shapeBlendModeByTile = const {},
    this.shapeOptionsByTile = const {},
    this.fillOpacityByTile = const {},
    this.cutStampOpacity,
    this.cutStampSpacing,
    this.cutDeletesSourceByTile = const {},
    this.cutSourceByTile = const {},
    this.polygonCornersByTile = const {},
  });

  final CanvasTool? tool;

  /// The brush each paint tool held, by the preset it came from.
  final Map<CanvasTool, BrushPresetId> presets;

  /// The tile each rail group was left on.
  final Map<CanvasTool, CanvasTool> railTiles;

  final CanvasShapeKind? selectShape;
  final CanvasShapeKind? cutShape;
  final CanvasShapeKind? fillShape;
  final CanvasShapeKind? drawShape;

  /// The fill's blend and opacity, by the fill tile that kept them
  /// (I-190-Q8).
  final Map<ToolTile, BrushBlendMode> fillBlendModeByTile;
  final BrushBlendMode? cutStampBlendMode;

  /// The shape tool's blend and settings, by the tile that kept them
  /// (I-190-Q8) — only the tiles holding other than a fresh tile's.
  final Map<ToolTile, BrushBlendMode> shapeBlendModeByTile;
  final Map<ToolTile, ShapeToolOptions> shapeOptionsByTile;

  final Map<ToolTile, double> fillOpacityByTile;
  final double? cutStampOpacity;
  final double? cutStampSpacing;

  /// Whether a cut takes what it cuts, and what it reads, by the cut tile
  /// that kept them (I-190-Q8).
  final Map<ToolTile, bool> cutDeletesSourceByTile;
  final Map<ToolTile, CanvasReadSource> cutSourceByTile;

  /// How many corners the regular polygon has, by the tile of whichever
  /// verb kept it (I-190-Q3).
  final Map<ToolTile, int> polygonCornersByTile;

  Map<String, Object?> toJson() => {
    if (tool != null) 'tool': tool!.name,
    if (presets.isNotEmpty)
      'presets': {
        for (final entry in presets.entries)
          entry.key.name: entry.value.value,
      },
    if (railTiles.isNotEmpty)
      'railTiles': {
        for (final entry in railTiles.entries)
          entry.key.name: entry.value.name,
      },
    if (selectShape != null) 'selectShape': selectShape!.name,
    if (cutShape != null) 'cutShape': cutShape!.name,
    if (fillShape != null) 'fillShape': fillShape!.name,
    if (drawShape != null) 'drawShape': drawShape!.name,
    if (fillBlendModeByTile.isNotEmpty)
      'fillBlendModeByTile': _byTileJson(
        fillBlendModeByTile,
        (mode) => mode.name,
      ),
    if (cutStampBlendMode != null)
      'cutStampBlendMode': cutStampBlendMode!.name,
    if (shapeBlendModeByTile.isNotEmpty)
      'shapeBlendModeByTile': _byTileJson(
        shapeBlendModeByTile,
        (mode) => mode.name,
      ),
    if (shapeOptionsByTile.isNotEmpty)
      'shapeOptionsByTile': _byTileJson(
        shapeOptionsByTile,
        (options) => options.toJson(),
      ),
    if (fillOpacityByTile.isNotEmpty)
      'fillOpacityByTile': _byTileJson(fillOpacityByTile, (opacity) => opacity),
    if (cutStampOpacity != null) 'cutStampOpacity': cutStampOpacity,
    if (cutStampSpacing != null) 'cutStampSpacing': cutStampSpacing,
    if (cutDeletesSourceByTile.isNotEmpty)
      'cutDeletesSourceByTile': _byTileJson(
        cutDeletesSourceByTile,
        (deletes) => deletes,
      ),
    if (cutSourceByTile.isNotEmpty)
      'cutSourceByTile': _byTileJson(cutSourceByTile, (source) => source.name),
    if (polygonCornersByTile.isNotEmpty)
      'polygonCornersByTile': _byTileJson(
        polygonCornersByTile,
        (corners) => corners,
      ),
  };

  /// The choice [json] holds; any part it does not hold readably is absent.
  static ToolChoice fromJson(Map<String, Object?> json) => ToolChoice(
    tool: _toolNamed(json['tool']),
    presets: {
      for (final entry in _entries(json['presets']))
        if (_toolNamed(entry.key) case final tool?)
          if (entry.value case final String id when id.isNotEmpty)
            tool: BrushPresetId(id),
    },
    railTiles: {
      for (final entry in _entries(json['railTiles']))
        ?_toolNamed(entry.key): ?_toolNamed(entry.value),
    },
    selectShape: _shapeNamed(json['selectShape'], of: CanvasTool.select),
    cutShape: _shapeNamed(json['cutShape'], of: CanvasTool.cut),
    fillShape: _shapeNamed(json['fillShape'], of: CanvasTool.fillShape),
    drawShape: _shapeNamed(json['drawShape'], of: CanvasTool.shape),
    fillBlendModeByTile: _byTile(
      json['fillBlendModeByTile'],
      _fillTiles,
      (mode) => BrushBlendMode.named(_string(mode)),
    ),
    cutStampBlendMode: BrushBlendMode.named(
      _string(json['cutStampBlendMode']),
    ),
    shapeBlendModeByTile: _byTile(
      json['shapeBlendModeByTile'],
      _tilesOf(CanvasTool.shape),
      (mode) => BrushBlendMode.named(_string(mode)),
    ),
    shapeOptionsByTile: _byTile(
      json['shapeOptionsByTile'],
      _tilesOf(CanvasTool.shape),
      ShapeToolOptions.fromJson,
    ),
    fillOpacityByTile: _byTile(
      json['fillOpacityByTile'],
      _fillTiles,
      _opacity,
    ),
    cutStampOpacity: _opacity(json['cutStampOpacity']),
    cutStampSpacing: _spacing(json['cutStampSpacing']),
    cutDeletesSourceByTile: _byTile(
      json['cutDeletesSourceByTile'],
      _cutTiles,
      (deletes) => deletes is bool ? deletes : null,
    ),
    cutSourceByTile: _byTile(
      json['cutSourceByTile'],
      _cutTiles,
      (source) => CanvasReadSource.values.asNameMap()[_string(source)],
    ),
    polygonCornersByTile: _byTile(
      json['polygonCornersByTile'],
      _regularPolygonTiles,
      (corners) =>
          corners is int &&
              corners >= RegularPolygonCorners.fewest &&
              corners <= RegularPolygonCorners.most
          ? corners
          : null,
    ),
  );
}

String? _string(Object? json) => json is String ? json : null;

CanvasTool? _toolNamed(Object? json) =>
    CanvasTool.values.asNameMap()[_string(json)];

/// The shape [json] names, when it is one [of] speaks
/// ([canvasToolShapes]) — a line written for the selection is a name this
/// verb does not know, and reads as absent like any other.
CanvasShapeKind? _shapeNamed(Object? json, {required CanvasTool of}) {
  final shape = CanvasShapeKind.values.asNameMap()[_string(json)];
  return canvasToolShapes(of).contains(shape) ? shape : null;
}

/// An opacity as written, or null when it is not one (a number from 0 to 1).
double? _opacity(Object? json) =>
    json is num && json >= 0 && json <= 1 ? json.toDouble() : null;

/// A stamp's spacing as written, or null when it is not one the stamp takes
/// ([BrushShape.minSpacing] to [BrushShape.maxSpacing] of the piece).
double? _spacing(Object? json) =>
    json is num &&
        json >= BrushShape.minSpacing &&
        json <= BrushShape.maxSpacing
    ? json.toDouble()
    : null;

Iterable<MapEntry<Object?, Object?>> _entries(Object? json) =>
    json is Map ? json.entries : const [];

/// [tool]'s tiles on the rail — one for each shape it speaks, or the tool
/// alone when it speaks none.
List<ToolTile> _tilesOf(CanvasTool tool) => switch (canvasToolShapes(tool)) {
  [] => [(tool: tool, shape: null)],
  final shapes => [for (final shape in shapes) (tool: tool, shape: shape)],
};

/// The cut's tiles that keep its settings: one for each outline it cuts by,
/// and 전체 잘라내기.
final _cutTiles = [
  ..._tilesOf(CanvasTool.cut),
  ..._tilesOf(CanvasTool.cutWhole),
];

/// The fill's tiles that keep its settings: the bucket, and the shape fill
/// by each outline it drags.
final _fillTiles = [
  ..._tilesOf(CanvasTool.fill),
  ..._tilesOf(CanvasTool.fillShape),
];

/// The tiles that keep a regular polygon's corners: the regular polygon of
/// every verb that drags one.
final _regularPolygonTiles = [
  for (final tool in CanvasTool.values)
    for (final tile in _tilesOf(tool))
      if (tile.shape == CanvasShapeKind.regularPolygon) tile,
];

/// The name [tile] is written under: its tool, then the shape it drags
/// after a slash where it drags one.
String _tileName(ToolTile tile) => switch (tile.shape) {
  final shape? => '${tile.tool.name}/${shape.name}',
  null => tile.tool.name,
};

Map<String, Object?> _byTileJson<T>(
  Map<ToolTile, T> byTile,
  Object? Function(T value) write,
) => {
  for (final entry in byTile.entries) _tileName(entry.key): write(entry.value),
};

/// What [json] kept for each of [tiles] — a tile name this build does not
/// know, or a value it cannot [read], reads as absent like any other part.
Map<ToolTile, T> _byTile<T extends Object>(
  Object? json,
  List<ToolTile> tiles,
  T? Function(Object? json) read,
) {
  final named = {for (final tile in tiles) _tileName(tile): tile};
  return {
    for (final entry in _entries(json))
      ?named[entry.key]: ?read(entry.value),
  };
}

/// What [tools] is holding now, as a project carries it (F-123).
///
/// The tile of a rail group is written only where it is not the group's own
/// tool: [PaintToolStateNotifier.railEntry] answers the group itself for a
/// group never left on another tile, so writing it would say nothing.
ToolChoice toolChoiceOf(PaintToolStateNotifier tools) {
  final live = tools.value;
  final groups = {
    for (final tool in CanvasTool.values) canvasToolRailGroup(tool),
  };
  return ToolChoice(
    tool: live.tool,
    presets: {
      for (final tool in CanvasTool.values)
        if (canvasToolPaints(tool))
          tool: ?tools.presetHeldBy(tool),
    },
    railTiles: {
      for (final group in groups)
        if (tools.railEntry(group) case final tile when tile != group)
          group: tile,
    },
    selectShape: live.selectShape,
    cutShape: live.cutShape,
    fillShape: live.fillShape,
    drawShape: live.drawShape,
    fillBlendModeByTile: live.fillBlendModeByTile.kept,
    cutStampBlendMode: live.cutStampBlendMode,
    shapeBlendModeByTile: live.shapeBlendModeByTile.kept,
    shapeOptionsByTile: live.shapeOptionsByTile.kept,
    fillOpacityByTile: live.fillOpacityByTile.kept,
    cutStampOpacity: live.cutStampOpacity,
    cutStampSpacing: live.cutStampSpacing,
    cutDeletesSourceByTile: live.cutDeletesSourceByTile.kept,
    cutSourceByTile: live.cutSourceByTile.kept,
    polygonCornersByTile: live.polygonCornersByTile.kept,
  );
}

/// Puts [choice] back into [tools] THROUGH ITS ONE SETTER, so the tools' own
/// laws decide what the file's words become (F-123): a tile is filed under
/// its own group, a paint tool's brush is banked when another tool is taken
/// up, and a pure switch hands a paint tool back its banked brush.
///
/// [brushFor] answers the state holding [BrushPresetId]'s brush for that
/// tool — null when the library has no such preset, and then that tool keeps
/// what it holds while every other part still lands.
///
/// ⛔No second way into the notifier: a restore that wrote its bank and its
/// rail memory directly would be a second writer of both, and the laws above
/// would have to be spelled again beside it.
void resumeToolChoice(
  PaintToolStateNotifier tools,
  ToolChoice choice, {
  required BrushToolState? Function(
    BrushToolState from,
    CanvasTool tool,
    BrushPresetId preset,
  )
  brushFor,
}) {
  final held = tools.value;
  tools.value = held.copyWith(
    selectShape: choice.selectShape,
    cutShape: choice.cutShape,
    fillShape: choice.fillShape,
    drawShape: choice.drawShape,
    fillBlendModeByTile: held.fillBlendModeByTile.keeping(
      choice.fillBlendModeByTile,
    ),
    cutStampBlendMode: choice.cutStampBlendMode,
    shapeBlendModeByTile: held.shapeBlendModeByTile.keeping(
      choice.shapeBlendModeByTile,
    ),
    shapeOptionsByTile: held.shapeOptionsByTile.keeping(
      choice.shapeOptionsByTile,
    ),
    fillOpacityByTile: held.fillOpacityByTile.keeping(
      choice.fillOpacityByTile,
    ),
    cutStampOpacity: choice.cutStampOpacity,
    cutStampSpacing: choice.cutStampSpacing,
    cutDeletesSourceByTile: held.cutDeletesSourceByTile.keeping(
      choice.cutDeletesSourceByTile,
    ),
    cutSourceByTile: held.cutSourceByTile.keeping(choice.cutSourceByTile),
    polygonCornersByTile: held.polygonCornersByTile.keeping(
      choice.polygonCornersByTile,
    ),
  );
  for (final tile in choice.railTiles.values) {
    tools.value = tools.value.copyWith(tool: tile);
  }
  takeUpBrushes(
    tools,
    presets: choice.presets,
    inHand: choice.tool,
    brushFor: brushFor,
  );
}

/// Each paint tool in [presets] takes up the brush named for it, THROUGH THE
/// ONE SETTER, and [inHand] is taken up again last — what a project's
/// resumed tools do ([resumeToolChoice], F-123) and what a library reset
/// does (F-181), one road for both.
///
/// [brushFor] is [resumeToolChoice]'s: null when the library has no such
/// preset, and then that tool keeps what it holds.
void takeUpBrushes(
  PaintToolStateNotifier tools, {
  required Map<CanvasTool, BrushPresetId> presets,
  required CanvasTool? inHand,
  required BrushToolState? Function(
    BrushToolState from,
    CanvasTool tool,
    BrushPresetId preset,
  )
  brushFor,
}) {
  // The tool in hand takes its brush LAST, so the switch below finds it
  // already there and every other paint tool's brush already banked.
  final brushes = [
    for (final entry in presets.entries)
      if (canvasToolPaints(entry.key) && entry.key != inHand) entry,
    for (final entry in presets.entries)
      if (canvasToolPaints(entry.key) && entry.key == inHand) entry,
  ];
  for (final entry in brushes) {
    final brush = brushFor(tools.value, entry.key, entry.value);
    if (brush != null) {
      // Whole: a brush equal to the one beside it is still this brush, not
      // a switch back to the bank's (F-181).
      tools.holdBrush(brush);
    }
  }
  if (inHand != null) {
    tools.value = tools.value.copyWith(tool: inHand);
  }
}
