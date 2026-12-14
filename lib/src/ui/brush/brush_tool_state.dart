import '../../models/brush_anti_alias.dart';
import '../../models/brush_blend_mode.dart';
import '../../models/brush_correction.dart';
import '../../models/brush_in_and_out.dart';
import '../../models/separable_blend_mode.dart';
import '../../models/brush_input_source.dart';
import '../../models/brush_mixing_method.dart';
import '../../models/brush_pressure_curve.dart';
import '../../models/brush_preset.dart';
import '../../models/brush_preset_id.dart';
import '../../models/brush_settings.dart';
import '../../models/brush_settings_row.dart';
import '../../models/brush_shape.dart';
import '../../models/brush_tip_mask.dart';
import '../../models/brush_tip_order.dart';
import '../../models/brush_texture_mode.dart';
import '../../models/brush_tip_rotation_mode.dart';
import '../../models/canvas_shape_kind.dart';
import '../../models/fill_gradient_options.dart';
import '../../models/per_tile.dart';
import '../../models/shape_tool_options.dart';
import '../../models/brush_edit_canvas_input_settings.dart';
import '../../services/canvas_flood_fill.dart' show FloodFillOptions;
import '../../services/canvas_read_source.dart';
import '../../services/canvas_selection.dart' show SelectionMaskOptions;
import '../../services/canvas_selection_region.dart' show SelectionCombineMode;

/// The strip's standing hand settings — the group whose members a tool
/// either honours or has no use for (TP2). See [BrushToolState.supports].
enum ToolParameter { blend, size, opacity, pressure }

/// Which canvas tool the pointer drives — the VERB only.
///
/// The eraser reuses every brush option (size, hardness, tip) but its dabs
/// remove alpha instead of painting color; the eyedropper samples the
/// composite (P5), the fill commits one region-mask dab (P6), SELECT (P9)
/// drags out a region, and the MOVE tool (R11-⑧: selection ≠ move) drags
/// the selected content — none of them start strokes.
///
/// The SHAPE a drag-out verb traces is NOT encoded here: it is
/// [CanvasShapeKind], carried beside the tool (see
/// [BrushToolState.selectShape] / [BrushToolState.cutShape]). Select and
/// cut used to spell their rectangle and lasso variants out as tool values
/// — a cross product that doubles every time either axis grows.
enum CanvasTool {
  brush,
  eraser,
  eyedropper,
  fill,

  /// Drags out an outline and fills it with the current colour, whatever
  /// is inside it. Which outline it drags is [BrushToolState.fillShape].
  ///
  /// Separate from [fill], which floods from a tap: they are two verbs, and
  /// the tool library lists them side by side as the bucket and the
  /// shapes. Photoshop and Clip Studio split them the same way — filling
  /// an outline you drew is never the paint bucket in either.
  fillShape,

  /// Drags out a region and folds it into the selection. Which outline it
  /// drags is [BrushToolState.selectShape].
  select,
  move,

  /// Edits the cut's drawing guides (symmetry, perspective). It marks
  /// nothing itself — the guides it edits steer the OTHER tools, and they
  /// keep doing so while this one is not selected.
  guide,

  /// Drags out a region and COPIES the pixels under it into the held
  /// piece; the source is never removed (유저 확정: "잘라내기는 원본 남기는
  /// 복사"). Which outline it drags is [BrushToolState.cutShape].
  /// ↩️I-90 (유저 2026-10-10): unless its 「원본 삭제」 is on
  /// ([BrushToolState.cutDeletesSource]) — then the cut takes them off the
  /// cel too, once the piece is in the hand.
  cut,

  /// The CUT tool's stamp variant: click to drop the held piece, drag to
  /// draw with it.
  ///
  /// Grab and stamp stay two tools — unlike rectangle/lasso, which are one
  /// tool wearing two shapes. That split is what makes the gesture question
  /// disappear: within the grab tool a drag means exactly one thing and
  /// within the stamp tool it means exactly one other, so no modifier is
  /// needed and both work on a tablet with no keyboard. TVPaint solves the
  /// same problem with two separate tools (Cutting tool / Custom Brush).
  cutStamp,

  /// The CUT tool's whole variant — 전체 잘라내기: nothing to trace, its
  /// settings stand in the tool settings panel and its 「실행」 runs it.
  ///
  /// 🗣️유저 2026-09-30 (I-28): 「잘라내기 툴의 도구 라이브러리에 전체
  /// 잘라내기 신설」 · I-28-Q1 「지금 서 있는 셀의 그림 전체」 — 「잘라내기
  /// 도구를 화면전체로 한거랑 똑같은 결과. 물론 좀 더 효율적인 로직으로」.
  /// The stamp follows as it follows every cut: the slot arms it.
  ///
  /// 🗣️I-163 (유저 2026-11-05): 「전체 잘라내기는 바로 실행 버튼이 아니라
  /// 옵션(표시/레이어 · 원본 삭제 등)을 다 두고 밑에 「실행」 버튼으로 실행」.
  /// ↩️It was a tile that RAN at the press (I-28-Q2 「누르는 순간 실행」), so
  /// it had no state to be current in and no place to show what it would do.
  ///
  /// ⚠️Its NAME is a file token (`tool_choice.dart` writes a tool by name).
  cutWhole,

  /// Sets TEXT on the cel (R9-rest). 🗣️유저 2026-10-02: 「클튜나 포토샵이랑
  /// 동일하게 텍스트툴로 캔버스에 클릭하면 텍스트 박스가 생김. 거기서 입력 …
  /// 텍스트 레이어가 존재하지않음 … 기존 그림 레이어에 텍스트툴로 텍스트
  /// 들어가고, 복수 텍스트 들어갈수있음」. A click starts a text, a drag a box
  /// that wide, and a press on a text takes hold of it; what it sets lives
  /// in the cel's own picture (`BitmapSurface.texts`).
  ///
  /// ⚠️Its NAME is a file token (`tool_choice.dart` writes a tool by name).
  text,

  /// Drags out a shape — a rectangle, an ellipse, a line — and DRAWS it
  /// with the brush in hand, as a stroke of that brush: the same dabs, the
  /// same landing, the same undo. 🗣️I-69 (유저 2026-10-04): 「도형 그리는
  /// 도구 … 사각형,원형,직선. 그냥 새로운 도구로 하자 … 브러시 상태를 그대로
  /// 사용해서 도형그림. 샤프 브러시 그대로 사각형 그린다던가 … 포토샵처럼
  /// 그린뒤에 변형가능한 그런게아니라 그냥 진짜 브러시랑 똑같이
  /// 래스터라이즈되있는 도형」. Which shape it draws is
  /// [BrushToolState.drawShape]; the blend it lays it down with is its own
  /// ([BrushToolState.shapeBlendMode]).
  ///
  /// ↩️That is its line of the BRUSH type. It also draws a PLAIN line of
  /// its own (「일반」) and fills the shape in (「채움」), and neither reads
  /// the brush: which of the three it lays, [BrushToolState.shapeOptions]
  /// says.
  ///
  /// ⚠️Its NAME is a file token (`tool_choice.dart` writes a tool by name).
  shape,
}

/// Whether [tool] lifts a piece into the cut slot.
bool canvasToolCuts(CanvasTool tool) => tool == CanvasTool.cut;

/// Whether [tool] stamps the held piece onto the cel.
bool canvasToolStamps(CanvasTool tool) => tool == CanvasTool.cutStamp;

/// Whether [tool] is one of the cut tool's variants — what the rail button
/// lights up for, and what the tool library lists tiles for: the cut
/// button's group ([canvasToolRailGroup]), asked there and nowhere else.
bool canvasToolUsesCutPiece(CanvasTool tool) =>
    canvasToolRailGroup(tool) == CanvasTool.cut;

/// The outline the cut tool drags while it is ARMED, and null otherwise —
/// all a surface that can only CUT needs of the tool (I-14: the media
/// viewer, which has nothing to draw on).
CanvasShapeKind? armedCutShape(BrushToolState state) =>
    canvasToolCuts(state.tool) ? state.cutShape : null;

/// Whether [tool] is the SHAPE tool — the verb that draws what its drag
/// traces.
bool canvasToolDrawsShapes(CanvasTool tool) => tool == CanvasTool.shape;

/// Whose brush [tool] holds while it is in hand: a painting tool its own,
/// the SHAPE tool the BRUSH tool's, and any other tool none — it carries
/// whatever was in hand when it was taken up, and draws with none of it.
///
/// 🗣️I-69 (유저 2026-10-04): 「브러시 누른상태면 브러시로 선택된 펜? 브러시
/// 상태를 그대로 사용해서 도형그림 … 브러시 선택하면 브러시 값 따르기 마련
/// (사이즈나 불투명도나 전부다)」 — so the shape tool does not hold a copy
/// that can drift from the brush: what it holds IS the brush tool's, taken
/// up whenever it is and handed back whenever it is put down
/// (`PaintToolStateNotifier`). A size set on the strip with the shape tool
/// in hand is the brush's size, and coming from the eraser it does not draw
/// with the eraser's tip.
CanvasTool? canvasToolBrushOwner(CanvasTool tool) {
  if (canvasToolPaints(tool)) {
    return tool;
  }
  return canvasToolDrawsShapes(tool) ? CanvasTool.brush : null;
}

/// Whether [tool] paints strokes through the interactive canvas (the
/// non-painting tools mount a tool overlay instead).
bool canvasToolPaints(CanvasTool tool) =>
    tool == CanvasTool.brush || tool == CanvasTool.eraser;

/// Whether Alt, held, is [tool]'s OWN modifier: the selection's outline
/// subtracts with it (Shift+Alt intersects — R26 #16), and the transform's
/// box scales about the far corner with it (유저 2026-09-22 「수정자로서
/// 클튜방식의 현재꼭짓점만 늘리는 로직 두도록」), and the shape tool draws
/// from the centre with it (🗣️I-190-Q2, 유저 2026-12-04: 「설정 스위치 +
/// Alt(누르는 동안 반대로)」 — the answer's own cost: 「도형 도구 위에서는
/// Alt 가 스포이트가 아니게 됩니다」).
///
/// Under every other tool Alt held is the eyedropper (I-15).
///
/// 🗣️F-299 (유저 2026-10-05): 「채우기 도구인상태에서 스포이드 단축키로 도구
/// 안바뀜. **어떤 도구 들고있던 규칙 만들지말고 법 통일해서 작동하도록**」.
/// ↩️The hold asked whether the DRAWING VIEW takes the tool's presses — the
/// brush, the eraser and the bucket — because that view was where the
/// eyedropper's Alt had lived before it became a hold. Nobody had asked for
/// the shape fill, the cut, the stamp or the guides to be left out; they
/// were, by the shape of the question.
///
/// ⚠️Which of the two meanings a tool that reads Alt keeps is asked on the
/// board (F-299-Q1); this is its recommended answer, in force until another
/// is given.
/// 🗣️F-672-Q1 (유저 2026-12-09, 「지금대로 (F-299-Q1 유지)」): asked again
/// when Alt under the select tool took no eyedropper (F-672) — the select,
/// shape and transform tools keep their Alt.
bool canvasToolReadsAlt(CanvasTool tool) =>
    tool == CanvasTool.select ||
    tool == CanvasTool.shape ||
    canvasToolTransforms(tool);

/// Whether [tool] puts marks on the CEL — the strokes and the fill.
///
/// The question "would this press actually draw?" used to be spelled out at
/// its one call site as `!canvasToolPaints(tool) && tool != CanvasTool.fill`,
/// which quietly meant "and every tool added later draws too". It does not:
/// the guide tool edits the guides, the eyedropper reads a colour, and the
/// selection tools mark nothing.
bool canvasToolMarksCel(CanvasTool tool) =>
    canvasToolPaints(tool) ||
    canvasToolFills(tool) ||
    // The stamp drops pixels on the cel, so a press with it armed has to
    // count as drawing — the empty-cel guard this predicate feeds must not
    // let a stamp land on nothing.
    canvasToolStamps(tool) ||
    // A text is set ON a cel (유저 2026-10-06: 「주인은 셀임」), so a press
    // on a frame with none makes one first, as a stroke's does.
    tool == CanvasTool.text ||
    // A shape IS a stroke of the brush, laid by the tool.
    canvasToolDrawsShapes(tool);

/// Whether [tool] mounts the selection interaction layer (the P9
/// marquee/lasso tools and the move tool that drags their region).
///
/// The CUT tool mounts it too — it needs the very same marquee/lasso drag,
/// and rebuilding that geometry beside it would be a second copy of the
/// trickiest input code in the app. What differs is only what a finished
/// drag DOES: select commits a region, cut fills the slot and leaves the
/// region alone (유저 확정: "잘라내기는 잘라내기만이야. 그러니 선택으로 남지
/// 않아"). The stamp variant does not mount it — it paints. The SHAPE tool
/// mounts it for the same reason the cut does: its rectangle and its
/// ellipse are that very drag, and what a finished one does is draw.
bool canvasToolSelects(CanvasTool tool) =>
    tool == CanvasTool.select ||
    tool == CanvasTool.move ||
    tool == CanvasTool.fillShape ||
    canvasToolCuts(tool) ||
    canvasToolDrawsShapes(tool);

/// Whether [tool] is one of the FILL tool's tiles — what the rail's single
/// Fill button lights up for. The bucket floods from a tap and the shape
/// fill drags an outline; both are the fill.
bool canvasToolFills(CanvasTool tool) =>
    tool == CanvasTool.fill || tool == CanvasTool.fillShape;

/// Whether [tool] is the TRANSFORM tool — the one whose library lists
/// 일반/퍼스/메쉬 and whose settings panel shows the numeric channels.
///
/// Spelled as a predicate rather than `== CanvasTool.move` at each of its
/// call sites for the reason the cut tool learned: the question "is the
/// transform tool armed?" is asked by the rail, the library, the settings
/// panel, the edit gate and the canvas layer, and every one of those had
/// to be found and changed by hand the last time the answer grew.
///
/// The three transform MODES are deliberately not three tool values. A
/// tool change confirms the open session on the way out
/// (`canvas_selection_layer`'s didUpdateWidget), so a mode picked from the
/// library would land the pixels and reopen — which is the opposite of the
/// lossless promotion the modes are built on. The mode rides
/// [TransformToolOptions] instead.
bool canvasToolTransforms(CanvasTool tool) => tool == CanvasTool.move;

/// Which RAIL BUTTON [tool] lives under, named by that group's default tile.
///
/// The rail has fewer buttons than there are tools: the bucket and the shape
/// fill share one, the grab and the stamp share another. Each of those
/// buttons used to spell its own membership test AND its own re-entry rule
/// by hand (`canvasToolFills(tool) ? tool : CanvasTool.fill`), which is two
/// hand-written lists to keep in step and the reason a new tile could be
/// added without either button hearing about it.
///
/// 🚨Spelled as a SWITCH over every value rather than a couple of `if`s, so
/// a tool added tomorrow cannot slip in without saying which button it
/// answers to — the same discipline `supports` uses for the strip (TP2).
CanvasTool canvasToolRailGroup(CanvasTool tool) => switch (tool) {
  CanvasTool.brush => CanvasTool.brush,
  CanvasTool.eraser => CanvasTool.eraser,
  CanvasTool.eyedropper => CanvasTool.eyedropper,
  CanvasTool.fill || CanvasTool.fillShape => CanvasTool.fill,
  CanvasTool.guide => CanvasTool.guide,
  CanvasTool.select => CanvasTool.select,
  // MOVE is its own button even though it drags what SELECT traced: its
  // three modes are settings, not tiles (see [canvasToolTransforms]).
  CanvasTool.move => CanvasTool.move,
  CanvasTool.cut ||
  CanvasTool.cutStamp ||
  CanvasTool.cutWhole => CanvasTool.cut,
  CanvasTool.text => CanvasTool.text,
  CanvasTool.shape => CanvasTool.shape,
};

/// The shapes [tool] speaks, in tile order — none for a tool that traces
/// nothing.
///
/// Select, cut and the shape fill act on what an outline ENCLOSES, so they
/// speak every shape that has an inside ([canvasShapeEncloses]) — a shape
/// added there still reaches all three from its one entry. The shape tool
/// draws the three the card names (🗣️I-69, 유저 2026-10-04: 「사각형,원형,
/// 직선」) and the regular polygon (🗣️I-190-Q3 「정다각형 타일」) beside them.
///
/// 🚨A SWITCH over every value, like [canvasToolRailGroup]: a tool added
/// tomorrow says which shapes it speaks, or that it speaks none.
List<CanvasShapeKind> canvasToolShapes(CanvasTool tool) => switch (tool) {
  CanvasTool.select || CanvasTool.cut || CanvasTool.fillShape => [
    for (final shape in CanvasShapeKind.values)
      if (canvasShapeEncloses(shape)) shape,
  ],
  CanvasTool.shape => const [
    CanvasShapeKind.rect,
    CanvasShapeKind.ellipse,
    CanvasShapeKind.regularPolygon,
    CanvasShapeKind.line,
  ],
  CanvasTool.brush ||
  CanvasTool.eraser ||
  CanvasTool.eyedropper ||
  CanvasTool.fill ||
  CanvasTool.move ||
  CanvasTool.guide ||
  CanvasTool.cutStamp ||
  CanvasTool.cutWhole ||
  CanvasTool.text => const [],
};

/// One TILE of the tool rail: a tool, and the shape it drags where it drags
/// one ([canvasToolShapes]) — what a tool's settings belong to
/// ([PerTile], 🗣️I-190-Q8 「타일(서브도구)마다 전부 따로」).
typedef ToolTile = ({CanvasTool tool, CanvasShapeKind? shape});

/// Editor-session state for the active brush tool options.
///
/// This is UI/tool state owned by the editor session. It is intentionally
/// separate from project, cut, layer, frame, stroke, cache, and save/load
/// data.
///
/// The shared brush parameters live in [shape] ([BrushShape]); the fields
/// below forward to it, and [toBrushSettings]/[toInputSettings]/
/// [fromBrushSettings] carry the whole shape across in one hop so a parameter
/// can never be dropped on a converter boundary (D4).
///
/// ⛔THERE IS NO LONGER A "HAND SETTINGS PRESETS NEVER CARRY" LIST, which is
/// what this used to describe. Size and opacity left it when H25 was
/// answered ([withPreset] applies them), and the blend left it in
/// 2026-09-08 when 유저 retired the split outright: 「툴/손 설정 구분 없애고
/// 모든 설정이 내보낼때 나르도록 … 그냥 위치만 지금처럼 나눈채로 두고」.
/// What survives is the LAYOUT — size and opacity on the strip, the rest in
/// the panel — not two kinds of value.
///
/// What is genuinely the tool state's own is [tool] and the NON-BRUSH tools'
/// settings ([fillBlendMode], [cutStampBlendMode], [fillOpacity],
/// [cutStampOpacity], [cutStampSpacing]): those tools have no preset for a
/// value to belong to.
/// ↩️The stabilizer was here too, as hand feel (P7); it is the brush's own
/// now, as in Clip Studio ([correction], 유저 2026-10-20 F-418-Q6).
class BrushToolState {
  factory BrushToolState({
    double size = defaultSize,
    double opacity = defaultOpacity,
    int color = defaultColor,
    double spacing = defaultSpacing,
    double hardness = defaultHardness,
    double flow = defaultFlow,
    BrushPressureCurve? sizePressureCurve,
    BrushPressureCurve? opacityPressureCurve,
    BrushPressureCurve? flowPressureCurve,
    BrushPressureCurve? hardnessPressureCurve,
    double roundness = defaultRoundness,
    double angleDegrees = defaultAngleDegrees,
    List<BrushTipMask> tips = const [],
    BrushTipOrder tipOrder = BrushTipOrder.repeat,
    int tipsPerTurn = 1,
    BrushTipRotationMode rotationMode = BrushTipRotationMode.fixed,
    double angleJitter = 0.0,
    double scatterRadiusRatio = 0.0,
    int scatterCount = 1,
    bool scatterBothAxes = true,
    BrushTipMask? dualMask,
    double dualMaskScale = 1.0,
    double dualDensity = 1.0,
    SeparableBlendMode dualCompositeMode = SeparableBlendMode.multiply,
    double dualSpacing = 0.1,
    double dualRoundness = 1.0,
    double dualAngleDegrees = 0.0,
    BrushTipRotationMode dualRotationMode = BrushTipRotationMode.fixed,
    double dualAngleJitter = 0.0,
    double dualScatterRadiusRatio = 0.0,
    int dualScatterCount = 1,
    bool dualScatterBothAxes = true,
    BrushTipMask? textureMaskSource,
    bool textureInvert = false,
    double textureBrightness = 0.0,
    double textureContrast = 0.0,
    double textureScale = 1.0,
    double textureDensity = 1.0,
    BrushTextureMode textureMode = BrushTextureMode.multiply,
    CanvasTool tool = CanvasTool.brush,
    CanvasShapeKind selectShape = CanvasShapeKind.rect,
    CanvasShapeKind cutShape = CanvasShapeKind.rect,
    CanvasShapeKind fillShape = CanvasShapeKind.rect,
    CanvasShapeKind drawShape = CanvasShapeKind.rect,
    BrushCorrection correction = const BrushCorrection(),
    BrushInAndOut inAndOut = BrushInAndOut.none,
    BrushBlendMode blendMode = BrushBlendMode.color,
    BrushAntiAlias antiAlias = BrushAntiAlias.high,
    BrushBlendMode fillBlendMode = BrushBlendMode.color,
    BrushBlendMode cutStampBlendMode = BrushBlendMode.color,
    BrushBlendMode shapeBlendMode = BrushBlendMode.color,
    ShapeToolOptions shapeOptions = const ShapeToolOptions(),
    double fillOpacity = 1.0,
    bool cutDeletesSource = false,
    CanvasReadSource cutSource = CanvasReadSource.layer,
    double cutStampOpacity = 1.0,
    double cutStampSpacing = 1.0,
  }) {
    return BrushToolState.clamped(
      size: size,
      opacity: opacity,
      color: color,
      spacing: spacing,
      hardness: hardness,
      flow: flow,
      sizePressureCurve: sizePressureCurve,
      opacityPressureCurve: opacityPressureCurve,
      flowPressureCurve: flowPressureCurve,
      hardnessPressureCurve: hardnessPressureCurve,
      roundness: roundness,
      angleDegrees: angleDegrees,
      tips: tips,
      tipOrder: tipOrder,
      tipsPerTurn: tipsPerTurn,
      rotationMode: rotationMode,
      angleJitter: angleJitter,
      scatterRadiusRatio: scatterRadiusRatio,
      scatterCount: scatterCount,
      scatterBothAxes: scatterBothAxes,
      dualMask: dualMask,
      dualMaskScale: dualMaskScale,
      dualDensity: dualDensity,
      dualCompositeMode: dualCompositeMode,
      dualSpacing: dualSpacing,
      dualRoundness: dualRoundness,
      dualAngleDegrees: dualAngleDegrees,
      dualRotationMode: dualRotationMode,
      dualAngleJitter: dualAngleJitter,
      dualScatterRadiusRatio: dualScatterRadiusRatio,
      dualScatterCount: dualScatterCount,
      dualScatterBothAxes: dualScatterBothAxes,
      textureMaskSource: textureMaskSource,
      textureInvert: textureInvert,
      textureBrightness: textureBrightness,
      textureContrast: textureContrast,
      textureScale: textureScale,
      textureDensity: textureDensity,
      textureMode: textureMode,
      tool: tool,
      selectShape: selectShape,
      cutShape: cutShape,
      fillShape: fillShape,
      drawShape: drawShape,
      correction: correction,
      inAndOut: inAndOut,
      blendMode: blendMode,
      antiAlias: antiAlias,
      fillBlendMode: fillBlendMode,
      cutStampBlendMode: cutStampBlendMode,
      shapeBlendMode: shapeBlendMode,
      shapeOptions: shapeOptions,
      fillOpacity: fillOpacity,
      cutDeletesSource: cutDeletesSource,
      cutSource: cutSource,
      cutStampOpacity: cutStampOpacity,
      cutStampSpacing: cutStampSpacing,
    );
  }

  const BrushToolState._raw({
    required this.shape,
    this.tool = CanvasTool.brush,
    this.selectShape = CanvasShapeKind.rect,
    this.cutShape = CanvasShapeKind.rect,
    this.fillShape = CanvasShapeKind.rect,
    this.drawShape = CanvasShapeKind.rect,
    this.fillBlendModeByTile = _freshFillBlends,
    this.cutStampBlendMode = BrushBlendMode.color,
    this.shapeBlendModeByTile = _freshShapeBlends,
    this.shapeOptionsByTile = _freshShapeOptions,
    this.fillOpacityByTile = _freshFillOpacities,
    this.fillOptionsByTile = _freshFillOptions,
    this.cutStampOpacity = 1.0,
    this.cutStampSpacing = 1.0,
    this.cutDeletesSourceByTile = _freshCutDeletes,
    this.cutSourceByTile = _freshCutSources,
    this.selectionCombineModeByTile = _freshCombineModes,
    this.selectionMaskOptionsByTile = _freshMaskOptions,
    this.polygonCornersByTile = _freshPolygonCorners,
    this.presetId,
    this.shown = BrushSettingsRow.shownByDefault,
  });

  /// Builds tool state from a loose [BrushShape] and the values that still
  /// live outside it (tool, the non-brush tools' own blends and
  /// opacities — see the class doc), clamping every shared parameter into the
  /// panel's ranges (see [_clampShape]). This is the wholesale hop the
  /// preset-load path takes — [fromBrushSettings] routes through it — so no
  /// shared parameter can be dropped when a preset is applied.
  ///
  /// The BRUSH's blend is not a parameter here: it rides in [shape] like its
  /// size does.
  factory BrushToolState.fromShape(
    BrushShape shape, {
    CanvasTool tool = CanvasTool.brush,
    CanvasShapeKind selectShape = CanvasShapeKind.rect,
    CanvasShapeKind cutShape = CanvasShapeKind.rect,
    CanvasShapeKind fillShape = CanvasShapeKind.rect,
    CanvasShapeKind drawShape = CanvasShapeKind.rect,
    BrushBlendMode fillBlendMode = BrushBlendMode.color,
    BrushBlendMode cutStampBlendMode = BrushBlendMode.color,
    BrushBlendMode shapeBlendMode = BrushBlendMode.color,
    ShapeToolOptions shapeOptions = const ShapeToolOptions(),
    double fillOpacity = 1.0,
    bool cutDeletesSource = false,
    CanvasReadSource cutSource = CanvasReadSource.layer,
    double cutStampOpacity = 1.0,
    double cutStampSpacing = 1.0,
    Set<BrushSettingsRow> shown = BrushSettingsRow.shownByDefault,
  }) {
    return BrushToolState._raw(
      shape: _clampShape(shape),
      tool: tool,
      selectShape: selectShape,
      cutShape: cutShape,
      fillShape: fillShape,
      drawShape: drawShape,
      fillBlendModeByTile: _freshFillBlends.withTile(
        fillToolTile(tool, fillShape),
        fillBlendMode,
      ),
      cutStampBlendMode: cutStampBlendMode,
      shapeBlendModeByTile: _freshShapeBlends.withTile(
        shapeToolTile(drawShape),
        shapeBlendMode,
      ),
      shapeOptionsByTile: _freshShapeOptions.withTile(
        shapeToolTile(drawShape),
        shapeOptions,
      ),
      fillOpacityByTile: _freshFillOpacities.withTile(
        fillToolTile(tool, fillShape),
        clampOpacity(fillOpacity),
      ),
      cutDeletesSourceByTile: _freshCutDeletes.withTile(
        cutToolTile(tool, cutShape),
        cutDeletesSource,
      ),
      cutSourceByTile: _freshCutSources.withTile(
        cutToolTile(tool, cutShape),
        cutSource,
      ),
      cutStampOpacity: clampOpacity(cutStampOpacity),
      cutStampSpacing: clampSpacing(cutStampSpacing),
      shown: shown,
    );
  }

  factory BrushToolState.clamped({
    double? size,
    double? opacity,
    int? color,
    double? spacing,
    double? hardness,
    double? flow,
    BrushPressureCurve? sizePressureCurve,
    BrushPressureCurve? opacityPressureCurve,
    BrushPressureCurve? flowPressureCurve,
    BrushPressureCurve? hardnessPressureCurve,
    double? roundness,
    double? angleDegrees,
    List<BrushTipMask>? tips,
    BrushTipOrder? tipOrder,
    int? tipsPerTurn,
    BrushTipRotationMode? rotationMode,
    double? angleJitter,
    double? scatterRadiusRatio,
    int? scatterCount,
    bool? scatterBothAxes,
    BrushTipMask? dualMask,
    double? dualMaskScale,
    double? dualDensity,
    SeparableBlendMode? dualCompositeMode,
    double? dualSpacing,
    double? dualRoundness,
    double? dualAngleDegrees,
    BrushTipRotationMode? dualRotationMode,
    double? dualAngleJitter,
    double? dualScatterRadiusRatio,
    int? dualScatterCount,
    bool? dualScatterBothAxes,
    BrushTipMask? textureMaskSource,
    bool? textureInvert,
    double? textureBrightness,
    double? textureContrast,
    double? textureScale,
    double? textureDensity,
    BrushTextureMode? textureMode,
    bool? mixesGroundColor,
    BrushMixingMethod? mixingMethod,
    double? paintAmount,
    double? paintDensity,
    double? colorStretch,
    CanvasTool? tool,
    CanvasShapeKind? selectShape,
    CanvasShapeKind? cutShape,
    CanvasShapeKind? fillShape,
    CanvasShapeKind? drawShape,
    BrushCorrection? correction,
    BrushInAndOut? inAndOut,
    BrushBlendMode? blendMode,
    BrushAntiAlias? antiAlias,
    BrushBlendMode? fillBlendMode,
    BrushBlendMode? cutStampBlendMode,
    BrushBlendMode? shapeBlendMode,
    ShapeToolOptions? shapeOptions,
    double? fillOpacity,
    bool? cutDeletesSource,
    CanvasReadSource? cutSource,
    double? cutStampOpacity,
    double? cutStampSpacing,
  }) {
    return BrushToolState.fromShape(
      BrushShape(
        color: color ?? defaultColor,
        size: size ?? defaultSize,
        opacity: opacity ?? defaultOpacity,
        flow: flow ?? defaultFlow,
        hardness: hardness ?? defaultHardness,
        spacing: spacing ?? defaultSpacing,
        curves: brushPressureCurves(
          size: sizePressureCurve,
          opacity: opacityPressureCurve,
          flow: flowPressureCurve,
          hardness: hardnessPressureCurve,
        ),
        roundness: roundness ?? defaultRoundness,
        angleDegrees: angleDegrees ?? defaultAngleDegrees,
        tips: tips ?? const [],
        tipOrder: tipOrder ?? BrushTipOrder.repeat,
        tipsPerTurn: tipsPerTurn ?? 1,
        rotationMode: rotationMode ?? BrushTipRotationMode.fixed,
        angleJitter: angleJitter ?? 0.0,
        scatterRadiusRatio: scatterRadiusRatio ?? 0.0,
        scatterCount: scatterCount ?? 1,
        scatterBothAxes: scatterBothAxes ?? true,
        dualMask: dualMask,
        dualMaskScale: dualMaskScale ?? 1.0,
        dualDensity: dualDensity ?? 1.0,
        dualCompositeMode:
            dualCompositeMode ?? SeparableBlendMode.multiply,
        dualSpacing: dualSpacing ?? 0.1,
        dualRoundness: dualRoundness ?? 1.0,
        dualAngleDegrees: dualAngleDegrees ?? 0.0,
        dualRotationMode: dualRotationMode ?? BrushTipRotationMode.fixed,
        dualAngleJitter: dualAngleJitter ?? 0.0,
        dualScatterRadiusRatio: dualScatterRadiusRatio ?? 0.0,
        dualScatterCount: dualScatterCount ?? 1,
        dualScatterBothAxes: dualScatterBothAxes ?? true,
        textureMaskSource: textureMaskSource,
        textureInvert: textureInvert ?? false,
        textureBrightness: textureBrightness ?? 0.0,
        textureContrast: textureContrast ?? 0.0,
        textureScale: textureScale ?? 1.0,
        textureDensity: textureDensity ?? 1.0,
        textureMode: textureMode ?? BrushTextureMode.multiply,
        mixesGroundColor: mixesGroundColor ?? false,
        mixingMethod: mixingMethod ?? BrushMixingMethod.mix,
        paintAmount: paintAmount ?? 1.0,
        paintDensity: paintDensity ?? 1.0,
        colorStretch: colorStretch ?? 0.0,
        blendMode: blendMode ?? BrushBlendMode.color,
        antiAlias: antiAlias ?? BrushAntiAlias.high,
        correction: correction ?? const BrushCorrection(),
        inAndOut: inAndOut ?? BrushInAndOut.none,
      ),
      tool: tool ?? CanvasTool.brush,
      selectShape: selectShape ?? CanvasShapeKind.rect,
      cutShape: cutShape ?? CanvasShapeKind.rect,
      fillShape: fillShape ?? CanvasShapeKind.rect,
      drawShape: drawShape ?? CanvasShapeKind.rect,
      fillBlendMode: fillBlendMode ?? BrushBlendMode.color,
      cutStampBlendMode: cutStampBlendMode ?? BrushBlendMode.color,
      shapeBlendMode: shapeBlendMode ?? BrushBlendMode.color,
      shapeOptions: shapeOptions ?? const ShapeToolOptions(),
      fillOpacity: fillOpacity ?? 1.0,
      cutDeletesSource: cutDeletesSource ?? false,
      cutSource: cutSource ?? CanvasReadSource.layer,
      cutStampOpacity: cutStampOpacity ?? 1.0,
      cutStampSpacing: cutStampSpacing ?? 1.0,
    );
  }

  /// Clamps the shared parameters that have panel ranges into those ranges,
  /// carrying every other parameter through untouched. Field-adds that are not
  /// clampable ride along automatically; a new clampable one just needs a line
  /// here (and, if omitted, still travels — it is simply not clamped).
  static BrushShape _clampShape(BrushShape s) => s.copyWith(
    size: clampSize(s.size),
    opacity: clampOpacity(s.opacity),
    spacing: clampSpacing(s.spacing),
    hardness: clampUnit(s.hardness),
    flow: clampUnit(s.flow),
    roundness: clampRoundness(s.roundness),
    angleDegrees: clampAngleDegrees(s.angleDegrees),
    angleJitter: clampZeroToOne(s.angleJitter),
    paintAmount: clampZeroToOne(s.paintAmount),
    paintDensity: clampZeroToOne(s.paintDensity),
    colorStretch: clampZeroToOne(s.colorStretch),
    scatterRadiusRatio: clampScatterRadius(s.scatterRadiusRatio),
    scatterCount: clampScatterCount(s.scatterCount),
    dualMaskScale: clampDualMaskScale(s.dualMaskScale),
    dualDensity: clampZeroToOne(s.dualDensity),
    dualCompositeMode: s.dualCompositeMode,
    dualSpacing: clampSpacing(s.dualSpacing),
    dualRoundness: clampRoundness(s.dualRoundness),
    dualAngleDegrees: clampAngleDegrees(s.dualAngleDegrees),
    dualAngleJitter: clampZeroToOne(s.dualAngleJitter),
    dualScatterRadiusRatio: clampScatterRadius(s.dualScatterRadiusRatio),
    dualScatterCount: clampScatterCount(s.dualScatterCount),
    textureScale: clampDualMaskScale(s.textureScale),
    textureDensity: clampZeroToOne(s.textureDensity),
    textureBrightness: clampSignedUnit(s.textureBrightness),
    textureContrast: clampSignedUnit(s.textureContrast),
    correction: s.correction.copyWith(
      stabilization: clampUpTo(
        s.correction.stabilization,
        BrushCorrection.maxStabilization,
      ),
      postStrength: clampUpTo(
        s.correction.postStrength,
        BrushCorrection.maxPostStrength,
      ),
    ),
    inAndOut: s.inAndOut.copyWith(
      inLength: clampUpTo(s.inAndOut.inLength, BrushInAndOut.maxLength),
      outLength: clampUpTo(s.inAndOut.outLength, BrushInAndOut.maxLength),
      sizeMinimum: clampUnit(s.inAndOut.sizeMinimum),
      flowMinimum: clampUnit(s.inAndOut.flowMinimum),
    ),
  );

  /// −1..1, the range both texture LEVEL knobs live in. Neutral is 0 in the
  /// middle rather than an end, which is why they cannot borrow
  /// [clampZeroToOne].
  static double clampSignedUnit(double value) =>
      !value.isFinite ? 0.0 : value.clamp(-1.0, 1.0).toDouble();

  /// 🗣️유저 2026-10-12 (size-rack-0-7-under-the-brush-floor-Q1): 「브러시
  /// 사이즈 최소치만 0.1까지 내림. 프리셋은 지금이랑 그대로」 — and again
  /// 10-17 「1px밑으로 안내려가는데」. ↩️1.0 came in with the first
  /// implementation (Phase 302) with no reason given, and kept the size
  /// panel's own 0.7 out of reach. A mark under a pixel — a dab, the
  /// shape tool's plain line — lands by `markUnderAPixel`.
  static const double minSize = 0.1;
  // CSP-parity ceiling; the settings slider maps this range exponentially so
  // the small sizes keep their precision.
  static const double maxSize = 2000.0;
  static const double defaultSize = 10.0;
  static const double defaultOpacity = 1.0;
  static const int defaultColor = 0xFF000000;
  static const double defaultSpacing = BrushShape.generalSpacing;
  static const double defaultHardness = 1.0;
  static const double defaultFlow = 1.0;
  static const double minRoundness = 0.05;
  static const double defaultRoundness = 1.0;
  static const double minAngleDegrees = 0.0;
  static const double maxAngleDegrees = 180.0;
  static const double defaultAngleDegrees = 0.0;
  static const BrushToolState defaults = BrushToolState._raw(
    shape: BrushShape(size: defaultSize, spacing: defaultSpacing),
  );

  /// The shared 26-parameter spine; the fields below forward to it, and the
  /// converters carry it across whole. See [BrushShape].
  final BrushShape shape;

  double get size => shape.size;
  double get opacity => shape.opacity;
  int get color => shape.color;
  double get spacing => shape.spacing;

  /// Tip edge falloff: 1.0 paints a hard edge, lower values fade linearly
  /// from `radius * hardness` to the radius (same coverage model as the
  /// commit rasterizer).
  double get hardness => shape.hardness;

  /// Per-dab paint strength; combined multiplicatively with [opacity] when a
  /// dab is sampled.
  double get flow => shape.flow;


  /// BB-3 (R26 #11): per-setting pen-pressure response curves; `null` =
  /// the setting ignores pressure. Part of brush presets (they travel
  /// through [toBrushSettings]/[fromBrushSettings] like the sliders).
  /// [copyWith] PRESERVES them (same contract as [tips]); clearing one
  /// goes through [withPressureCurve].
  BrushPressureCurve? get sizePressureCurve => shape.sizePressureCurve;
  BrushPressureCurve? get opacityPressureCurve => shape.opacityPressureCurve;
  BrushPressureCurve? get flowPressureCurve => shape.flowPressureCurve;
  BrushPressureCurve? get hardnessPressureCurve => shape.hardnessPressureCurve;

  /// Minor-to-major axis ratio of the tip; 1.0 keeps the classic
  /// circle/square, smaller values flatten it into an ellipse/rectangle.
  double get roundness => shape.roundness;

  /// Visual counterclockwise rotation of the tip's major axis from the
  /// horizontal, in degrees (0-180; an ellipse repeats every 180).
  double get angleDegrees => shape.angleDegrees;

  /// Sampled (bitmap) tips, in the order the dabs take them; none uses the
  /// analytic ROUND tip — the two shapes a brush has, Photoshop's and Clip
  /// Studio's pair. Masks arrive via presets, imports and the tip list in
  /// the panel. [copyWith] keeps them when not given, so slider tweaks keep
  /// the textured tip. See `BrushShape.tips`.
  List<BrushTipMask> get tips => shape.tips;

  /// Which tip each dab takes — see `BrushTipOrder`.
  BrushTipOrder get tipOrder => shape.tipOrder;

  /// How many tips each turn holds — see `BrushShape.tipsPerTurn`.
  int get tipsPerTurn => shape.tipsPerTurn;

  /// The first of [tips], or `null` for the round tip.
  BrushTipMask? get tipMask => shape.tipMask;

  /// The tip's 向き — the base it turns from and its random turn, the
  /// rows under the panel's angle (F-176-Q1): see the same-named fields on
  /// `BrushShape`.
  BrushTipRotationMode get rotationMode => shape.rotationMode;
  double get angleJitter => shape.angleJitter;

  /// How this brush composites — see [BrushShape.blendMode].
  BrushBlendMode get blendMode => shape.blendMode;

  /// How hard this brush's edge lands — see [BrushShape.antiAlias].
  BrushAntiAlias get antiAlias => shape.antiAlias;

  /// How this brush corrects its line — see [BrushShape.correction].
  BrushCorrection get correction => shape.correction;

  /// How this brush's line comes in and goes out — see
  /// [BrushShape.inAndOut].
  BrushInAndOut get inAndOut => shape.inAndOut;
  double get scatterRadiusRatio => shape.scatterRadiusRatio;
  int get scatterCount => shape.scatterCount;
  bool get scatterBothAxes => shape.scatterBothAxes;
  BrushTipMask? get dualMask => shape.dualMask;
  double get dualMaskScale => shape.dualMaskScale;

  /// See [BrushShape.dualDensity].
  double get dualDensity => shape.dualDensity;

  /// See [BrushShape.dualCompositeMode].
  SeparableBlendMode get dualCompositeMode => shape.dualCompositeMode;

  /// See [BrushShape.dualSpacing] — the second tip's way along the path.
  double get dualSpacing => shape.dualSpacing;
  double get dualRoundness => shape.dualRoundness;
  double get dualAngleDegrees => shape.dualAngleDegrees;
  BrushTipRotationMode get dualRotationMode => shape.dualRotationMode;
  double get dualAngleJitter => shape.dualAngleJitter;
  double get dualScatterRadiusRatio => shape.dualScatterRadiusRatio;
  int get dualScatterCount => shape.dualScatterCount;
  bool get dualScatterBothAxes => shape.dualScatterBothAxes;
  /// What the PICKER shows — the texture as chosen, before the levels.
  BrushTipMask? get textureMaskSource => shape.textureMaskSource;
  bool get textureInvert => shape.textureInvert;
  double get textureBrightness => shape.textureBrightness;
  double get textureContrast => shape.textureContrast;

  /// What a dab carries — the same texture with the levels baked in.
  BrushTipMask? get textureMask => shape.textureMask;
  double get textureScale => shape.textureScale;
  double get textureDensity => shape.textureDensity;

  /// See [BrushShape.textureMode].
  BrushTextureMode get textureMode => shape.textureMode;
  bool get mixesGroundColor => shape.mixesGroundColor;

  /// See [BrushShape.mixingMethod].
  BrushMixingMethod get mixingMethod => shape.mixingMethod;
  double get paintAmount => shape.paintAmount;
  double get paintDensity => shape.paintDensity;
  double get colorStretch => shape.colorStretch;

  /// The active canvas tool. Not part of presets ([toBrushSettings] omits
  /// it); applying a preset returns to the brush, CSP-style.
  final CanvasTool tool;

  /// The preset this state's brush came from — the one the library
  /// highlights, and the brush what the hand sets is remembered under. Null
  /// until a preset has been applied (a fresh tool before the library lands).
  ///
  /// 🚨H25-again (유저 2026-09-11): 「다시 2 고르면 100이아니라 6이되」. The id
  /// used to live in a map BESIDE this state (`_activePresetByTool`), written
  /// after the state was assigned — so the listener that remembers the hand's
  /// size heard the NEW brush's values while the map still named the OLD
  /// one, and filed them under the old brush. Every switch leaked one
  /// brush's size into the brush before it.
  ///
  /// ⛔ONE FIELD, NOT A SECOND FACT BESIDE THE STATE: the values and the
  /// brush they belong to arrive in one assignment, so no reader can see one
  /// without the other. [withPreset] sets it, [carryingBrushOf] moves it with
  /// the shape when a paint tool is restored, everything else carries it.
  final BrushPresetId? presetId;

  /// The rows of the brush's settings the panel shows — the brush's own,
  /// moving with it as [presetId] does, and remembered with what the hand
  /// changed on it ([BrushSettings.shown], I-141).
  final Set<BrushSettingsRow> shown;

  /// The outline SELECT drags out, remembered separately from the one CUT
  /// drags (유저 확정: 도형은 동사별로 기억). "The shape vocabulary is
  /// shared" is not "the shape value is shared" — wanting the lasso for
  /// selecting and the box for cutting is an ordinary combination, and one
  /// field would make picking either one silently retune the other.
  ///
  /// This is also what the rail's single Select button re-activates: with
  /// the shape held here, "restore the variant I last used" is just
  /// `tool: select` — no last-variant bookkeeping beside it.
  final CanvasShapeKind selectShape;

  /// How the SELECTION's next drag folds into what is already selected —
  /// 갱신 / 추가 / 삭제 / 선택중 (R26 #16, default 추가 — 유저 원문) — each
  /// select tile its own ([selectTile]). ↩️It lived on the selection's
  /// commands, one for every outline.
  SelectionCombineMode get selectionCombineMode =>
      selectionCombineModeByTile.of(selectTile);
  final PerTile<ToolTile, SelectionCombineMode> selectionCombineModeByTile;

  /// The SELECTION's lift-time mask knobs — grow/shrink, inward feather,
  /// edge AA (R26) — each select tile its own ([selectTile]). ↩️They lived
  /// beside the tool state, one set for every outline.
  ///
  /// ⚠️Every tool that works INSIDE the selection — the brush, the fill,
  /// the box, a range's confirm — reads these too: the softness of the
  /// select tile last chosen ([selectShape]). 캔버스 베이스's judgment
  /// (I-190-Q8, 2026-12-04), told to the user through 관제 — 관제 경유 유저
  /// 확인 전. Should they answer otherwise, this getter is the one place
  /// that changes.
  SelectionMaskOptions get selectionMaskOptions =>
      selectionMaskOptionsByTile.of(selectTile);
  final PerTile<ToolTile, SelectionMaskOptions> selectionMaskOptionsByTile;

  /// The select tile whose settings are read and written: the selection by
  /// the outline it drags. 🗣️I-190-Q8 (유저 2026-12-04): 「타일(서브도구)마다
  /// 전부 따로 — 클립 스튜디오식」 — the rectangle selection and the lasso
  /// selection keep their own.
  ToolTile get selectTile => selectToolTile(selectShape);

  /// The select tile of [selectShape].
  static ToolTile selectToolTile(CanvasShapeKind selectShape) =>
      (tool: CanvasTool.select, shape: selectShape);

  static const _freshCombineModes = PerTile<ToolTile, SelectionCombineMode>(
    SelectionCombineMode.defaultMode,
  );
  static const _freshMaskOptions = PerTile<ToolTile, SelectionMaskOptions>(
    SelectionMaskOptions.none,
  );

  /// The outline CUT drags out. See [selectShape].
  final CanvasShapeKind cutShape;

  /// Whether a CUT takes what it cuts off the cel — 「원본 삭제」, each cut
  /// tile's own ([cutTile]). Off, a cut copies, as it always has.
  ///
  /// 🗣️I-90 (유저 2026-10-10): 「올가미잘라내기등 잘라내는 서브도구의
  /// 도구설정으로서 원본 삭제 불리언버튼 추가. 잘라내기시 해당 그림
  /// 없애는것」.
  bool get cutDeletesSource => cutDeletesSourceByTile.of(cutTile);
  final PerTile<ToolTile, bool> cutDeletesSourceByTile;

  /// What a CUT reads — its 대상, each cut tile's own ([cutTile]): the
  /// layer you stand on, or what is shown.
  ///
  /// 🗣️I-163 (유저 2026-11-05): 「잘라내기 서브도구들에 대상 고를수있도록
  /// 버튼배치. 대상 표시/레이어」 · Q1 「다른 이름으로 저장 한 장으로 통일」.
  /// The answers are the eyedropper's and the fill's ([CanvasReadSource]);
  /// [CanvasReadSource.layer] is what a cut always read (유저 확정 「트랜스폼이나
  /// 이런 거 반영 안 한 진짜 순수 픽셀」), so a tool state that names none
  /// keeps it.
  CanvasReadSource get cutSource => cutSourceByTile.of(cutTile);
  final PerTile<ToolTile, CanvasReadSource> cutSourceByTile;

  /// The cut tile whose settings are read and written: 전체 잘라내기 when it
  /// is in hand, else the cut by the outline it drags. 🗣️I-190-Q8 (유저
  /// 2026-12-04): 「타일(서브도구)마다 전부 따로」. ↩️One set for every outline
  /// and for 전체 잘라내기 (I-90 · I-163 asked it of 「잘라내기 서브도구들」).
  ToolTile get cutTile => cutToolTile(tool, cutShape);

  /// The cut tile [tool] stands on with [cutShape] remembered.
  static ToolTile cutToolTile(CanvasTool tool, CanvasShapeKind cutShape) =>
      tool == CanvasTool.cutWhole
      ? (tool: CanvasTool.cutWhole, shape: null)
      : (tool: CanvasTool.cut, shape: cutShape);

  static const _freshCutDeletes = PerTile<ToolTile, bool>(false);
  static const _freshCutSources = PerTile<ToolTile, CanvasReadSource>(
    CanvasReadSource.layer,
  );

  /// The outline SHAPE FILL drags out. See [selectShape].
  final CanvasShapeKind fillShape;

  /// The shape the SHAPE tool draws — one of [canvasToolShapes]'s three for
  /// it. See [selectShape].
  final CanvasShapeKind drawShape;

  /// The outline the ACTIVE tool drags, or null for tools that do not drag
  /// one out (every painting tool, plus MOVE — it drags a region that
  /// already exists rather than tracing a new one).
  CanvasShapeKind? get activeShapeKind => switch (tool) {
    CanvasTool.select => selectShape,
    CanvasTool.cut => cutShape,
    CanvasTool.fillShape => fillShape,
    CanvasTool.shape => drawShape,
    _ => null,
  };

  /// This state with [forTool]'s remembered outline set to [kind], and
  /// [forTool] made active.
  ///
  /// One write, not two: the shape tiles are also how a verb is entered
  /// (tapping "Rectangle Cut" while the stamp is armed means both), and
  /// splitting that into a tool change and a shape change would leave a
  /// state in between where the shape is being written for the wrong verb.
  /// Verbs that trace nothing are returned unchanged rather than silently
  /// storing an outline they will never use — and so is a shape the verb
  /// does not speak ([canvasToolShapes]): a line is nothing to select.
  BrushToolState withShapeKind(
    CanvasShapeKind kind, {
    required CanvasTool forTool,
  }) {
    if (!canvasToolShapes(forTool).contains(kind)) {
      return this;
    }
    return switch (forTool) {
      CanvasTool.select => copyWith(tool: forTool, selectShape: kind),
      CanvasTool.cut => copyWith(tool: forTool, cutShape: kind),
      CanvasTool.fillShape => copyWith(tool: forTool, fillShape: kind),
      CanvasTool.shape => copyWith(tool: forTool, drawShape: kind),
      _ => this,
    };
  }

  /// The FILL's composite mode, kept apart from the brush's (유저 확정:
  /// 블렌드모드 선택은 툴에 산다).
  ///
  /// One shared field would mean painting shadows on multiply and then
  /// reaching for the bucket fills on multiply too — a setting from
  /// another tool arriving unannounced, which is the leak the cut tool had
  /// to block on opacity. Two fields make it structural instead of
  /// remembered. The brush's own blend lives in [shape] for the same
  /// reason its size does; the fill has no preset to keep one in. Each fill
  /// tile its own ([fillTile]).
  BrushBlendMode get fillBlendMode => fillBlendModeByTile.of(fillTile);
  final PerTile<ToolTile, BrushBlendMode> fillBlendModeByTile;

  /// The FILL's own settings — how far a flood reaches, what it reads, its
  /// edge, its gradient ([FloodFillOptions]) — each fill tile its own
  /// ([fillTile]). ↩️They lived beside the tool state, one set for the
  /// bucket and the shape fill alike, until each tile kept its own.
  FloodFillOptions get fillOptions => fillOptionsByTile.of(fillTile);
  final PerTile<ToolTile, FloodFillOptions> fillOptionsByTile;

  /// The fill tile whose settings are read and written: the shape fill by
  /// the outline it drags when it is in hand, else the bucket. 🗣️I-190-Q8
  /// (유저 2026-12-04): 「타일(서브도구)마다 전부 따로 — 클립 스튜디오식」.
  /// ↩️The bucket and the shape fill were one tool wearing two ways of
  /// choosing an area, one set for both (유저 08-13 「채우기 툴 하나로
  /// 공유」).
  ToolTile get fillTile => fillToolTile(tool, fillShape);

  /// The fill tile [tool] stands on with [fillShape] remembered.
  static ToolTile fillToolTile(CanvasTool tool, CanvasShapeKind fillShape) =>
      tool == CanvasTool.fillShape
      ? (tool: CanvasTool.fillShape, shape: fillShape)
      : (tool: CanvasTool.fill, shape: null);

  static const _freshFillBlends = PerTile<ToolTile, BrushBlendMode>(
    BrushBlendMode.color,
  );
  static const _freshFillOpacities = PerTile<ToolTile, double>(1.0);
  static const _freshFillOptions = PerTile<ToolTile, FloodFillOptions>(
    FloodFillOptions(),
  );

  /// The STAMP's composite mode (TS8), its own field for the same reason
  /// the fill got one: 유저 확정 — 값은 툴별 칸. Painting shadows on
  /// multiply and then dropping a stamp must not drop it on multiply.
  final BrushBlendMode cutStampBlendMode;

  /// The SHAPE tool's composite mode — its own, whichever brush it draws
  /// with. 🗣️I-69 (유저 2026-10-04): 「브러시 고르던 일반 고르던 도형도구의
  /// 합성모드가 독립적으로 존재 … 브러시 값 따르기 마련(사이즈나 불투명도나
  /// 전부다)이지만 블렌드모드만 독립시킬까 생각중. 일반/브러시 모드 둘 다
  /// 하나의 독립된 블렌드모드」. The same law the fill and the stamp stand
  /// under ([fillBlendMode]) — each of its tiles its own ([shapeTile]).
  BrushBlendMode get shapeBlendMode => shapeBlendModeByTile.of(shapeTile);
  final PerTile<ToolTile, BrushBlendMode> shapeBlendModeByTile;

  /// The SHAPE tool's own settings — what it lays, what lays its line, and
  /// the values it draws by where it does not draw with the brush
  /// ([ShapeToolOptions]) — each of its tiles its own ([shapeTile]).
  ShapeToolOptions get shapeOptions => shapeOptionsByTile.of(shapeTile);
  final PerTile<ToolTile, ShapeToolOptions> shapeOptionsByTile;

  /// The shape tool's tile whose settings are read and written: the shape
  /// it draws. 🗣️I-190-Q8 (유저 2026-12-04): 「타일(서브도구)마다 전부
  /// 따로 — 클립 스튜디오식」 — the rectangle, the ellipse and the line
  /// each keep their own. ↩️One set for all three.
  ToolTile get shapeTile => shapeToolTile(drawShape);

  /// The shape tool's tile of [drawShape].
  static ToolTile shapeToolTile(CanvasShapeKind drawShape) =>
      (tool: CanvasTool.shape, shape: drawShape);

  static const _freshShapeBlends = PerTile<ToolTile, BrushBlendMode>(
    BrushBlendMode.color,
  );
  static const _freshShapeOptions = PerTile<ToolTile, ShapeToolOptions>(
    ShapeToolOptions(),
  );

  /// How many corners the regular polygon of the tool in hand has — its
  /// tile's own ([dragTile]). 🗣️I-190-Q3 (유저 2026-12-04): 「정다각형 타일
  /// + 꼭짓점 수(3 이상)」, the tile under select, cut and fill as under the
  /// shape tool — and Q8 「타일마다 전부 따로」: each verb's tile keeps its
  /// own. A tool that drags no outline reads a fresh tile's.
  int get polygonCorners => switch (dragTile) {
    final tile? => polygonCornersByTile.of(tile),
    null => RegularPolygonCorners.fresh,
  };
  final PerTile<ToolTile, int> polygonCornersByTile;

  /// The tile the tool in hand drags its outline by — null for a tool that
  /// drags none.
  ToolTile? get dragTile => dragToolTile(tool, (
    select: selectShape,
    cut: cutShape,
    fill: fillShape,
    draw: drawShape,
  ));

  /// The tile [tool] drags its outline by, [shapes] being the outline each
  /// verb remembers — null for a tool that drags none.
  ///
  /// 🚨A SWITCH over every value, like [canvasToolShapes]: a tool added
  /// tomorrow says whether it drags an outline.
  static ToolTile? dragToolTile(
    CanvasTool tool,
    ({
      CanvasShapeKind select,
      CanvasShapeKind cut,
      CanvasShapeKind fill,
      CanvasShapeKind draw,
    })
    shapes,
  ) => switch (tool) {
    CanvasTool.select => selectToolTile(shapes.select),
    CanvasTool.cut => cutToolTile(tool, shapes.cut),
    CanvasTool.fillShape => fillToolTile(tool, shapes.fill),
    CanvasTool.shape => shapeToolTile(shapes.draw),
    CanvasTool.brush ||
    CanvasTool.eraser ||
    CanvasTool.eyedropper ||
    CanvasTool.fill ||
    CanvasTool.move ||
    CanvasTool.guide ||
    CanvasTool.cutStamp ||
    CanvasTool.cutWhole ||
    CanvasTool.text => null,
  };

  static const _freshPolygonCorners = PerTile<ToolTile, int>(
    RegularPolygonCorners.fresh,
  );

  /// [tiles] with [tile] holding [value] — as they are when it is null, the
  /// value [copyWith] was not given.
  static PerTile<ToolTile, T> _onTile<T extends Object>(
    PerTile<ToolTile, T> tiles,
    ToolTile tile,
    T? value,
  ) => value == null ? tiles : tiles.withTile(tile, value);

  /// What the shape tool lays NOW. 🚨A line has no inside: under the line
  /// tile it is the line, whatever the setting says — and the setting
  /// keeps, for the shapes that have one (유저 답 I-69-Q9: 「채움은 타입과
  /// 무관하다」; that the line tile cannot take 「채움」 was put to 유저
  /// with that question).
  ShapePart get shapePart =>
      canvasShapeEncloses(drawShape) ? shapeOptions.part : ShapePart.line;

  /// Whether the shape tool draws with the BRUSH in hand now: a line, of
  /// the brush type — with the inside under it or not (I-190-Q4).
  /// Everything else it lays is its own — 「일반은 브러시랑 전혀 관계없는
  /// 독립적인것임」 (유저 답 I-69-Q8).
  bool get shapeDrawsWithTheBrush =>
      shapePart.laysLine && shapeOptions.type == ShapeLineType.brush;

  /// The gradient the fill in hand is laid with (I-160): the shape tool's
  /// own on the shape tool (🗣️I-190-Q6), the fill tile's elsewhere — the
  /// one a held range's next press drags, whichever tool drew the range.
  FillGradientOptions get activeFillGradient => switch (tool) {
    CanvasTool.shape => shapeOptions.gradient,
    _ => fillOptions.gradient,
  };

  /// The FILL's opacity, and the STAMP's (TP1).
  ///
  /// 유저: *"툴마다 기억하게해서 필 툴도 불투명도 설정하면 그거대로 채워지게
  /// … 거기서 브러시툴로 바꾼다고해서 필 툴의 불투명도 남는다거나 없게."*
  ///
  /// Own fields, exactly like the blends beside them, and for the reason the
  /// blends were split: the brush's opacity is the BRUSH's. Shading at 40%
  /// and then reaching for the bucket must not fill at 40%, and the reverse
  /// must not happen either.
  ///
  /// 🚨The stamp's field is also what RETIRES the hard-coded 100% in
  /// `buildCutStampDab` (TP3). That constant was never about wanting 100% —
  /// it was the only way to stop the brush's opacity leaking in when there
  /// was one field for everybody, and 유저's own reasoning at the time said
  /// so ("브러시마다 고르면 다르지 않나"). With a field of its own the leak
  /// cannot happen, so the stamp can have the setting it was denied.
  ///
  /// ↩️Both fill tiles shared ONE value (유저 확정 「채우기 툴 하나로 공유」,
  /// the same law the fill's blend followed: the bucket and the shape fill
  /// were one tool wearing two ways of choosing an area) until 🗣️I-190-Q8
  /// 「타일(서브도구)마다 전부 따로」 — each fill tile its own ([fillTile]).
  double get fillOpacity => fillOpacityByTile.of(fillTile);
  final PerTile<ToolTile, double> fillOpacityByTile;
  final double cutStampOpacity;

  /// How far apart a stamp's drag lays its stamps: a share of the piece's
  /// own size, as a brush's spacing is a share of its tip's
  /// (`cutStampCentersAlong`) — a whole piece, by default.
  ///
  /// 🗣️a-stamp-drag-undoes-a-stamp-at-a-time-Q1 (유저 2026-11-19): 「간격
  /// 지금 고정이니까 스탬프 도구설정에 간격설정도 두도록」 — the stamp tool's
  /// own, as its opacity is: there is no preset for it to belong to.
  final double cutStampSpacing;

  /// The opacity the ACTIVE tool paints with.
  ///
  /// The brush and the eraser keep theirs in [shape] (it is a brush
  /// parameter, and presets carry it); the tools that are not brushes keep
  /// theirs beside it. One reader either way, so the strip's bar never has
  /// to name a tool.
  double get activeOpacity => switch (tool) {
    CanvasTool.fill || CanvasTool.fillShape => fillOpacity,
    CanvasTool.cutStamp => cutStampOpacity,
    CanvasTool.shape when !shapeDrawsWithTheBrush => shapeOptions.opacity,
    _ => opacity,
  };

  /// This state with the ACTIVE tool's opacity set to [value].
  BrushToolState withActiveOpacity(double value) => switch (tool) {
    CanvasTool.fill || CanvasTool.fillShape => copyWith(fillOpacity: value),
    CanvasTool.cutStamp => copyWith(cutStampOpacity: value),
    CanvasTool.shape when !shapeDrawsWithTheBrush => copyWith(
      shapeOptions: shapeOptions.copyWith(opacity: clampOpacity(value)),
    ),
    _ => copyWith(opacity: value),
  };

  /// The size the ACTIVE tool draws by: the brush's, or the shape tool's
  /// own where it does not draw with the brush. One reader, as
  /// [activeOpacity] is — the strip's bar, the size list and the size drag
  /// never have to name a tool.
  double get activeSize => switch (tool) {
    CanvasTool.shape when !shapeDrawsWithTheBrush => shapeOptions.size,
    _ => size,
  };

  /// This state with the ACTIVE tool's size set to [value].
  BrushToolState withActiveSize(double value) => switch (tool) {
    CanvasTool.shape when !shapeDrawsWithTheBrush => copyWith(
      shapeOptions: shapeOptions.copyWith(size: clampSize(value)),
    ),
    _ => copyWith(size: value),
  };

  /// The blend the ACTIVE tool composites with — the brush's own, or the
  /// mode the non-brush tool was last set to.
  ///
  /// The eraser is not a blend CHOICE: the tool IS the erase blend, and it
  /// wins over what the shape says (R26 #9).
  BrushBlendMode get activeBlendMode => switch (tool) {
    CanvasTool.eraser => BrushBlendMode.erase,
    // ↩️Both fill tiles shared one blend: they were one tool wearing two
    // ways of choosing an area (유저 확정: 채우기 툴 하나로 공유) — I-190-Q8
    // gives each tile its own, and [fillBlendMode] answers the tile in hand.
    CanvasTool.fill || CanvasTool.fillShape => fillBlendMode,
    CanvasTool.cutStamp => cutStampBlendMode,
    CanvasTool.shape => shapeBlendMode,
    _ => blendMode,
  };

  /// Whether the active tool composites at all — whether a blend control
  /// is telling the truth while it is armed.
  ///
  /// This is why the strip's blend button used to lie: it was shown for
  /// every tool, and the fill (and the selection tools, and move) ignored
  /// it outright.
  ///
  /// TS8: the STAMP composites too — 유저 확정, 「블렌드모드가 존재한다면
  /// 다 공통」. It puts pixels on the cel through the same funnel, and the
  /// 위/아래 붙여넣기 pair was already spelling `color`/`behind` by hand.
  bool get toolHasBlendMode => supports(ToolParameter.blend);

  /// Whether the active tool's blend is there to CHOOSE — the one question
  /// the strip's blend chooser and the blend shortcuts (I-31) both ask. The
  /// ERASER is the erase blend, so it has one and no choice: its chooser
  /// stands dimmed on 消去/Erase, by the law every tool's control keeps for
  /// what does not apply (TP2). 🗣️F-442 (유저 2026-10-23 「다른 도구랑 법
  /// 통일해서 지우기 모드인채로 비활성화만」). ↩️It was a padlock box of its
  /// own (2026-08-15).
  bool get blendIsAChoice => toolHasBlendMode && tool != CanvasTool.eraser;

  /// Whether [parameter] means anything for the active tool (TP2).
  ///
  /// 🚨ONE table, because the strip's controls are one group and the user's
  /// complaint was about the group: *"뭐가 적용되고 뭐가 적용안되는지 몰라할거
  /// 같으니까 … 적용안되는툴이나 모드면 비활성화시키도록"*. Before this, the
  /// blend asked its own question and size/opacity/pressure asked none at all
  /// — they were shown for the eyedropper and the guide tool, where nothing
  /// downstream reads them.
  ///
  /// A tool added later shows up here as a row of `false`s and has to be
  /// argued into each one, which is the point: a control that lies is worse
  /// than a control that is missing.
  ///
  /// 유저 확정 표 (2026-08-15):
  /// - brush / eraser: everything (the eraser's blend is FIXED to erase, not
  ///   absent — the strip says that with a padlock, not by dimming).
  /// - fills: blend + opacity. Not size — the area comes from the flood or
  ///   from the drawn outline, never from a tip width. Not pressure — one
  ///   tap is not a stroke.
  /// - stamp: blend + opacity. Its SIZE is the tool settings' `%`, kept off
  ///   the strip's slider on purpose (08-12: 크기 슬라이더와 공유 금지).
  /// - grab / select / move / guide / eyedropper: none. They put no pixels
  ///   down at all.
  /// - text: none. Its letters have a size and a colour of their own, in the
  ///   tool settings — the brush's are not read (유저 2026-10-06).
  /// - shape: blend (its own) + size + opacity — the brush's where it draws
  ///   with the brush (유저 2026-10-04: 「브러시 값 따르기 마련(사이즈나
  ///   불투명도나 전부다)」), its own where it does not ([activeSize],
  ///   [activeOpacity]). Not size where it lays the FILL alone: the area is
  ///   the drawn shape's, as the fill tool's is. Not pressure — the tool
  ///   lays the stroke, and no pen is read while it does.
  bool supports(ToolParameter parameter) => switch (tool) {
    CanvasTool.brush || CanvasTool.eraser => true,
    CanvasTool.shape => switch (parameter) {
      ToolParameter.pressure => false,
      ToolParameter.size => shapePart.laysLine,
      _ => true,
    },
    CanvasTool.fill || CanvasTool.fillShape || CanvasTool.cutStamp =>
      parameter == ToolParameter.blend || parameter == ToolParameter.opacity,
    _ => false,
  };

  /// Builds tool state from a preset's model-layer [BrushSettings], clamping
  /// every value into the panel's ranges.
  factory BrushToolState.fromBrushSettings(BrushSettings settings) =>
      BrushToolState.fromShape(settings.shape, shown: settings.shown);

  /// This state after [preset] is applied, on [tool] — its shape, and the
  /// preset itself as the brush the state now holds ([presetId]).
  ///
  /// This used to REBUILD the state from the preset's shape and then hand-list
  /// eleven fields to carry back across, so survival depended on someone
  /// remembering to add the twelfth.
  ///
  /// 🚨⛔It was ALSO named as T26's culprit (「브러시툴로만 바꾸면 모드
  /// 초기화되」) and it is not. Measured 2026-08-14: restoring the old body as
  /// a mutation kills no test — the eleven entries covered every field this
  /// class holds, so nothing was being dropped. The reported symptom is
  /// elsewhere, and the likeliest place is the one that round already
  /// flagged: the selection's COMBINE mode lives on `CanvasSelectionCommands`,
  /// so this class never had it to lose. ⛔Do not read the shape below as
  /// having fixed that.
  ///
  /// ⇒ A preset owns **the shape**, and everything outside the shape survives
  /// because it is never touched rather than because it was listed. The
  /// remembered shape kinds and the per-tool blends are all out there, so a
  /// field added tomorrow is safe without anyone knowing this method exists.
  /// (The stabilizer was out there too until it became the brush's own —
  /// F-418-Q6 — and a preset now carries it.)
  ///
  /// ⚠️Two exceptions stay, and they are named because they are DECISIONS,
  /// not omissions.
  ///
  /// * colour — R9 #2. A preset stores one so it can round-trip through
  ///   export, and most of the roster carries the default black, so without
  ///   this every brush swap silently repainted the palette black.
  /// * size — used to be one too: R26 #10, 「브러시 다른거 선택한다고
  ///   사이즈/블렌딩모드가 바뀌지 않음」, kept the HAND's size across a swap.
  ///   🚨H25 (유저 2026-08-23) asks the opposite and was answered:
  ///   「브러시 고르고 브러시크기 설정하면 다음에 같은 브러시 선택할때 해당
  ///   브러시크기 남아있도록. 불투명도도 마찬가지」 — so a brush wears ITS OWN
  ///   size again. Later ruling wins, and R26 #10 stays written here because
  ///   the next reader will otherwise find this a bug.
  ///   ⛔The BLEND half of that same R26 #10 sentence is retired too (유저
  ///   2026-09-08): it rides in `shape`, so a preset swap carries it and no
  ///   exception is needed here. See [BrushBlendMode].
  ///
  /// [held] is the brush as the hand last left it — [preset]'s own settings
  /// with what the hand changed on it laid over them (`brushSettingsUnderHand`)
  /// — or null for a brush nobody has touched, which then reads what is
  /// baked into its own file (the user's answer to Q-brush-param). 🚨It is
  /// the WHOLE brush (H25-again): the pressure curves, the flow and the tips
  /// come back with it, not three values laid on top of the file.
  ///
  /// The list went from eleven entries to one, and the one that remains is
  /// the only one a reader has to be able to justify. (The remembered shape
  /// kinds were on the old list and no longer need to be — they are outside
  /// the shape, so they are already safe.)
  BrushToolState withPreset(
    BrushPreset preset, {
    required CanvasTool tool,
    BrushSettings? held,
  }) {
    final brush = held ?? preset.settings;
    final applied = copyWith(shape: brush.shape, tool: tool, color: color);
    // ONE assignment carries the values and the brush they belong to — see
    // [presetId] for what two of them did.
    return applied._rebuilt(
      shape: applied.shape,
      presetId: preset.id,
      shown: brush.shown,
    );
  }

  /// This state holding [stored]'s BRUSH — its shape and the preset it came
  /// from, moved together — under this state's colour, which every tool
  /// shares (R9 #2, the same exception [withPreset] makes).
  ///
  /// What `PaintToolStateNotifier` restores when a paint tool is taken up
  /// again (R11-④). ⛔Not `copyWith(shape:)` alone: that keeps THIS state's
  /// [presetId], so the eraser came back holding its own brush under the
  /// brush tool's name — two facts about one brush, disagreeing.
  BrushToolState carryingBrushOf(BrushToolState stored) {
    final carried = copyWith(shape: stored.shape, color: color);
    return carried._rebuilt(
      shape: carried.shape,
      presetId: stored.presetId,
      shown: stored.shown,
    );
  }

  /// Snapshot of this tool state as the model-layer [BrushSettings] — the
  /// payload brush presets store.
  BrushSettings toBrushSettings() =>
      BrushSettings.fromShape(shape, shown: shown);

  BrushEditCanvasInputSettings toInputSettings() {
    return BrushEditCanvasInputSettings.fromShape(
      shape,
      // The eraser tool IS the erase blend (locked); a brush whose blend
      // is erase rides the SAME dab flag and kernels.
      erase: activeBlendMode == BrushBlendMode.erase,
      // A brush that pins a blend wins over the hand setting while it is
      // selected; the hand setting itself is untouched, so leaving the brush
      // restores it. Erase still wins over both: it is the tool, not a blend
      // choice.
      //
      // Mixing does NOT force plain srcOver. Clip Studio runs 下地混色 and a
      // 乗算 composite together on the same brush — they are different
      // stages, one loading the brush and one laying the stroke down — so
      // suppressing the blend was a deviation, not a safeguard.
      blendMode: activeBlendMode,
    );
  }

  BrushToolState copyWith({
    /// Swaps the whole BRUSH out, leaving every setting that is not part of
    /// one alone (T26).
    ///
    /// The state flattens a shape — size, opacity, spacing, the curves, the
    /// masks — so "give me this brush and keep the rest" had no way to be
    /// said before, and callers said it by rebuilding and listing what to
    /// carry back. This is that sentence.
    ///
    /// ⚠️The individual arguments below WIN over it: a caller may lay a
    /// shape down and override one value on top, which is the order
    /// `withPreset` and the sliders both need.
    BrushShape? shape,
    double? size,
    double? opacity,
    int? color,
    double? spacing,
    double? hardness,
    double? flow,
    BrushPressureCurve? sizePressureCurve,
    BrushPressureCurve? opacityPressureCurve,
    BrushPressureCurve? flowPressureCurve,
    BrushPressureCurve? hardnessPressureCurve,
    double? roundness,
    double? angleDegrees,
    List<BrushTipMask>? tips,
    BrushTipOrder? tipOrder,
    int? tipsPerTurn,
    BrushTipRotationMode? rotationMode,
    double? angleJitter,
    double? scatterRadiusRatio,
    int? scatterCount,
    bool? scatterBothAxes,
    BrushTipMask? dualMask,
    double? dualMaskScale,
    double? dualDensity,
    SeparableBlendMode? dualCompositeMode,
    double? dualSpacing,
    double? dualRoundness,
    double? dualAngleDegrees,
    BrushTipRotationMode? dualRotationMode,
    double? dualAngleJitter,
    double? dualScatterRadiusRatio,
    int? dualScatterCount,
    bool? dualScatterBothAxes,
    BrushTipMask? textureMaskSource,
    bool? textureInvert,
    double? textureBrightness,
    double? textureContrast,
    double? textureScale,
    double? textureDensity,
    BrushTextureMode? textureMode,
    bool? mixesGroundColor,
    BrushMixingMethod? mixingMethod,
    double? paintAmount,
    double? paintDensity,
    double? colorStretch,
    BrushBlendMode? blendMode,
    BrushAntiAlias? antiAlias,
    CanvasTool? tool,
    CanvasShapeKind? selectShape,
    CanvasShapeKind? cutShape,
    CanvasShapeKind? fillShape,
    CanvasShapeKind? drawShape,
    BrushCorrection? correction,
    BrushInAndOut? inAndOut,
    BrushBlendMode? fillBlendMode,
    BrushBlendMode? cutStampBlendMode,
    BrushBlendMode? shapeBlendMode,
    ShapeToolOptions? shapeOptions,
    PerTile<ToolTile, BrushBlendMode>? shapeBlendModeByTile,
    PerTile<ToolTile, ShapeToolOptions>? shapeOptionsByTile,
    double? fillOpacity,
    bool? cutDeletesSource,
    CanvasReadSource? cutSource,
    PerTile<ToolTile, bool>? cutDeletesSourceByTile,
    PerTile<ToolTile, CanvasReadSource>? cutSourceByTile,
    FloodFillOptions? fillOptions,
    PerTile<ToolTile, BrushBlendMode>? fillBlendModeByTile,
    PerTile<ToolTile, double>? fillOpacityByTile,
    PerTile<ToolTile, FloodFillOptions>? fillOptionsByTile,
    SelectionCombineMode? selectionCombineMode,
    SelectionMaskOptions? selectionMaskOptions,
    PerTile<ToolTile, SelectionCombineMode>? selectionCombineModeByTile,
    PerTile<ToolTile, SelectionMaskOptions>? selectionMaskOptionsByTile,
    int? polygonCorners,
    PerTile<ToolTile, int>? polygonCornersByTile,
    double? cutStampOpacity,
    double? cutStampSpacing,
    Set<BrushSettingsRow>? shown,
  }) {
    // The base is the caller's shape when it gave one; the named arguments
    // then land on TOP of it, so "this brush, but at my size" is one call.
    final baseShape = shape ?? this.shape;
    return BrushToolState._raw(
      shape: _clampShape(
        baseShape.copyWith(
          size: size,
          opacity: opacity,
          color: color,
          spacing: spacing,
          hardness: hardness,
          flow: flow,
          curves: brushCurvesWithPressure(
            baseShape.curves,
            size: sizePressureCurve,
            opacity: opacityPressureCurve,
            flow: flowPressureCurve,
            hardness: hardnessPressureCurve,
          ),
          roundness: roundness,
          angleDegrees: angleDegrees,
          tips: tips,
          tipOrder: tipOrder,
          tipsPerTurn: tipsPerTurn,
          rotationMode: rotationMode,
          angleJitter: angleJitter,
          scatterRadiusRatio: scatterRadiusRatio,
          scatterCount: scatterCount,
          scatterBothAxes: scatterBothAxes,
          dualMask: dualMask,
          dualMaskScale: dualMaskScale,
          dualDensity: dualDensity,
          dualCompositeMode: dualCompositeMode,
          dualSpacing: dualSpacing,
          dualRoundness: dualRoundness,
          dualAngleDegrees: dualAngleDegrees,
          dualRotationMode: dualRotationMode,
          dualAngleJitter: dualAngleJitter,
          dualScatterRadiusRatio: dualScatterRadiusRatio,
          dualScatterCount: dualScatterCount,
          dualScatterBothAxes: dualScatterBothAxes,
          // 🚨THE ARGUMENTS, NOT THIS STATE'S TEXTURE (board
          // `a-brush-picked-wears-the-texture-of-the-one-before`, 유저
          // 2026-10-01 「초기화가 설마 텍스처항목은 초기화안하나?」). Since G5
          // renamed the argument this line read `textureMask` — no argument
          // any more but the getter, the levelled texture of the brush being
          // LEFT — and the three levels were dropped: every brush picked
          // after a textured one wore its paper, H25 filed it as the hand's,
          // and a library reset took it up again through this same door.
          textureMaskSource: textureMaskSource,
          textureInvert: textureInvert,
          textureBrightness: textureBrightness,
          textureContrast: textureContrast,
          textureScale: textureScale,
          textureDensity: textureDensity,
          textureMode: textureMode,
          mixesGroundColor: mixesGroundColor,
          mixingMethod: mixingMethod,
          paintAmount: paintAmount,
          paintDensity: paintDensity,
          colorStretch: colorStretch,
          blendMode: blendMode,
          antiAlias: antiAlias,
          correction: correction,
          inAndOut: inAndOut,
        ),
      ),
      tool: tool ?? this.tool,
      selectShape: selectShape ?? this.selectShape,
      cutShape: cutShape ?? this.cutShape,
      fillShape: fillShape ?? this.fillShape,
      drawShape: drawShape ?? this.drawShape,
      fillBlendModeByTile: _onTile(
        fillBlendModeByTile ?? this.fillBlendModeByTile,
        fillToolTile(tool ?? this.tool, fillShape ?? this.fillShape),
        fillBlendMode,
      ),
      cutStampBlendMode: cutStampBlendMode ?? this.cutStampBlendMode,
      shapeBlendModeByTile: _onTile(
        shapeBlendModeByTile ?? this.shapeBlendModeByTile,
        shapeToolTile(drawShape ?? this.drawShape),
        shapeBlendMode,
      ),
      shapeOptionsByTile: _onTile(
        shapeOptionsByTile ?? this.shapeOptionsByTile,
        shapeToolTile(drawShape ?? this.drawShape),
        shapeOptions,
      ),
      fillOpacityByTile: _onTile(
        fillOpacityByTile ?? this.fillOpacityByTile,
        fillToolTile(tool ?? this.tool, fillShape ?? this.fillShape),
        fillOpacity == null ? null : clampOpacity(fillOpacity),
      ),
      fillOptionsByTile: _onTile(
        fillOptionsByTile ?? this.fillOptionsByTile,
        fillToolTile(tool ?? this.tool, fillShape ?? this.fillShape),
        fillOptions,
      ),
      cutDeletesSourceByTile: _onTile(
        cutDeletesSourceByTile ?? this.cutDeletesSourceByTile,
        cutToolTile(tool ?? this.tool, cutShape ?? this.cutShape),
        cutDeletesSource,
      ),
      cutSourceByTile: _onTile(
        cutSourceByTile ?? this.cutSourceByTile,
        cutToolTile(tool ?? this.tool, cutShape ?? this.cutShape),
        cutSource,
      ),
      selectionCombineModeByTile: _onTile(
        selectionCombineModeByTile ?? this.selectionCombineModeByTile,
        selectToolTile(selectShape ?? this.selectShape),
        selectionCombineMode,
      ),
      selectionMaskOptionsByTile: _onTile(
        selectionMaskOptionsByTile ?? this.selectionMaskOptionsByTile,
        selectToolTile(selectShape ?? this.selectShape),
        selectionMaskOptions,
      ),
      polygonCornersByTile: switch (dragToolTile(tool ?? this.tool, (
        select: selectShape ?? this.selectShape,
        cut: cutShape ?? this.cutShape,
        fill: fillShape ?? this.fillShape,
        draw: drawShape ?? this.drawShape,
      ))) {
        final tile? => _onTile(
          polygonCornersByTile ?? this.polygonCornersByTile,
          tile,
          polygonCorners == null
              ? null
              : RegularPolygonCorners.held(polygonCorners),
        ),
        null => polygonCornersByTile ?? this.polygonCornersByTile,
      },
      cutStampOpacity: clampOpacity(cutStampOpacity ?? this.cutStampOpacity),
      cutStampSpacing: clampSpacing(cutStampSpacing ?? this.cutStampSpacing),
      presetId: presetId,
      shown: shown ?? this.shown,
    );
  }

  /// This state with the ACTIVE tool's blend set to [mode].
  ///
  /// One control writes to whichever drawer the armed tool owns — the
  /// BRUSH's is its own shape, the non-brush tools' are their fields — so
  /// the strip's blend button never has to name a tool, and picking a mode
  /// for one tool can never reach into another's.
  BrushToolState withActiveBlendMode(BrushBlendMode mode) => switch (tool) {
    CanvasTool.fill || CanvasTool.fillShape => copyWith(fillBlendMode: mode),
    CanvasTool.cutStamp => copyWith(cutStampBlendMode: mode),
    CanvasTool.shape => copyWith(shapeBlendMode: mode),
    _ => copyWith(blendMode: mode),
  };

  /// The pressure curve driving [target], if any.
  BrushPressureCurve? pressureCurveFor(BrushPressureTarget target) =>
      shape.pressureCurveFor(target);

  /// Replaces (or CLEARS, with null) the dual or the texture mask.
  /// [copyWith] preserves them so a slider tweak keeps a textured tip, which
  /// leaves no way to take one off; this is that way.
  ///
  /// ⚠️Every non-shape field is listed: this constructor DEFAULTS the ones
  /// it is not given, so an omission here is not a no-op — it is a silent
  /// reset. Picking a tip used to snap the three remembered outlines back
  /// to the rectangle and the fill's blend back to Color, which is the same
  /// trap [withPreset] carries a comment about.
  BrushToolState withMask(BrushMaskSlot slot, BrushTipMask? mask) {
    return _withShape(shape.withMask(slot, mask));
  }

  /// [shape] replaced, every hand setting carried through untouched.
  BrushToolState _withShape(BrushShape next) =>
      _rebuilt(shape: next, presetId: presetId, shown: shown);

  /// [shape], [presetId] and [shown] — the brush — as given, every other
  /// field exactly as it is: the one list of the fields outside the shape
  /// besides [copyWith]'s.
  BrushToolState _rebuilt({
    required BrushShape shape,
    required BrushPresetId? presetId,
    required Set<BrushSettingsRow> shown,
  }) => BrushToolState._raw(
    shape: _clampShape(shape),
    tool: tool,
    selectShape: selectShape,
    cutShape: cutShape,
    fillShape: fillShape,
    drawShape: drawShape,
    fillBlendModeByTile: fillBlendModeByTile,
    cutStampBlendMode: cutStampBlendMode,
    shapeBlendModeByTile: shapeBlendModeByTile,
    shapeOptionsByTile: shapeOptionsByTile,
    fillOpacityByTile: fillOpacityByTile,
    fillOptionsByTile: fillOptionsByTile,
    cutDeletesSourceByTile: cutDeletesSourceByTile,
    cutSourceByTile: cutSourceByTile,
    selectionCombineModeByTile: selectionCombineModeByTile,
    selectionMaskOptionsByTile: selectionMaskOptionsByTile,
    polygonCornersByTile: polygonCornersByTile,
    cutStampOpacity: cutStampOpacity,
    cutStampSpacing: cutStampSpacing,
    presetId: presetId,
    shown: shown,
  );

  /// Replaces (or CLEARS, with null) one setting's pressure curve —
  /// [copyWith] deliberately preserves curves, so disabling pressure on a
  /// setting comes through here.
  BrushToolState withPressureCurve(
    BrushPressureTarget target,
    BrushPressureCurve? curve,
  ) {
    return _withShape(shape.withPressureCurve(target, curve));
  }

  /// Every source's curve for [target] — what the curve editor opens with.
  Map<BrushInputSource, BrushPressureCurve?> targetCurves(
    BrushPressureTarget target,
  ) => shape.targetCurves(target);

  /// All three sources for one [target] in ONE write. See
  /// [BrushShape.withTargetCurves] for why the editor may not commit them
  /// one at a time.
  BrushToolState withTargetCurves(
    BrushPressureTarget target,
    Map<BrushInputSource, BrushPressureCurve?> bySource,
  ) {
    return _withShape(shape.withTargetCurves(target, bySource));
  }

  static double clampSize(double value) {
    if (!value.isFinite) {
      return defaultSize;
    }
    return value.clamp(minSize, maxSize).toDouble();
  }

  static double clampOpacity(double value) {
    if (!value.isFinite) {
      return defaultOpacity;
    }
    return value.clamp(0.0, 1.0).toDouble();
  }

  static double clampSpacing(double value) {
    if (!value.isFinite) {
      return defaultSpacing;
    }
    return value
        .clamp(BrushShape.minSpacing, BrushShape.maxSpacing)
        .toDouble();
  }

  /// Clamps unit-interval settings (hardness, flow) to [0, 1].
  static double clampUnit(double value) {
    if (!value.isFinite) {
      return 1.0;
    }
    return value.clamp(0.0, 1.0).toDouble();
  }

  /// Clamps roundness to [minRoundness, 1] so the tip never degenerates to
  /// zero width.
  static double clampRoundness(double value) {
    if (!value.isFinite) {
      return defaultRoundness;
    }
    return value.clamp(minRoundness, 1.0).toDouble();
  }

  /// Clamps the tip angle to [0, 180] degrees (an ellipse repeats every 180).
  static double clampAngleDegrees(double value) {
    if (!value.isFinite) {
      return defaultAngleDegrees;
    }
    return value.clamp(minAngleDegrees, maxAngleDegrees).toDouble();
  }

  /// Clamps dynamics ratios (jitters, minimum size) to [0, 1].
  static double clampZeroToOne(double value) {
    if (!value.isFinite) {
      return 0.0;
    }
    return value.clamp(0.0, 1.0).toDouble();
  }

  /// Clamps the scatter radius ratio to a sane non-negative range.
  static double clampScatterRadius(double value) {
    if (!value.isFinite) {
      return 0.0;
    }
    return value.clamp(0.0, 10.0).toDouble();
  }

  /// Clamps the per-step scatter dab count.
  static int clampScatterCount(int value) => value.clamp(1, 16);

  /// Clamps the dual-mask tile scale to a sane positive range.
  static double clampDualMaskScale(double value) {
    if (!value.isFinite || value <= 0.0) {
      return 1.0;
    }
    return value.clamp(0.05, 10.0).toDouble();
  }

  /// Clamps a value on a 0..[max] scale — the 손떨림 보정, the 후보정, the
  /// 入り抜き's lengths.
  static double clampUpTo(double value, double max) {
    if (!value.isFinite) {
      return 0.0;
    }
    return value.clamp(0.0, max).toDouble();
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BrushToolState &&
          other.shape == shape &&
          other.tool == tool &&
          // The shape kinds ride here for the same reason blend does
          // below: a state differing only in the remembered outline must
          // not compare equal, or the tool library's tiles keep painting
          // the old one as selected.
          other.selectShape == selectShape &&
          other.cutShape == cutShape &&
          other.fillShape == fillShape &&
          other.drawShape == drawShape &&
          // BB-3 audit fix: the brush's blend was MISSING from ==/hashCode
          // since BB-1 — two states differing only in blend compared equal,
          // so listeners could skip rebuilding on a blend change. It now
          // rides in `shape` (compared above), which is why every non-shape
          // field below still has to be listed by hand.
          other.fillBlendModeByTile == fillBlendModeByTile &&
          other.cutStampBlendMode == cutStampBlendMode &&
          other.shapeBlendModeByTile == shapeBlendModeByTile &&
          other.shapeOptionsByTile == shapeOptionsByTile &&
          other.fillOpacityByTile == fillOpacityByTile &&
          other.fillOptionsByTile == fillOptionsByTile &&
          other.cutStampOpacity == cutStampOpacity &&
          other.cutStampSpacing == cutStampSpacing &&
          other.cutDeletesSourceByTile == cutDeletesSourceByTile &&
          other.cutSourceByTile == cutSourceByTile &&
          other.selectionCombineModeByTile == selectionCombineModeByTile &&
          other.selectionMaskOptionsByTile == selectionMaskOptionsByTile &&
          other.polygonCornersByTile == polygonCornersByTile &&
          // H25-again: which brush a state holds is part of the state — two
          // states wearing one shape under two names are not the same state.
          other.presetId == presetId &&
          other.shown.length == shown.length &&
          other.shown.containsAll(shown);

  @override
  int get hashCode => Object.hash(
    shape,
    tool,
    selectShape,
    cutShape,
    fillShape,
    drawShape,
    fillBlendModeByTile,
    cutStampBlendMode,
    shapeBlendModeByTile,
    shapeOptionsByTile,
    fillOpacityByTile,
    fillOptionsByTile,
    cutDeletesSourceByTile,
    cutSourceByTile,
    selectionCombineModeByTile,
    // Object.hash takes twenty: the tiles' last two as one.
    Object.hash(selectionMaskOptionsByTile, polygonCornersByTile),
    cutStampOpacity,
    cutStampSpacing,
    presetId,
    Object.hashAllUnordered(shown),
  );
}
