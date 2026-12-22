import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/painting.dart';

import '../../core/lru.dart';
import '../../models/canvas_size.dart';
import '../../models/text_cel_style.dart';
import 'canvas_letter_lines.dart';
import 'canvas_letter_passes.dart';
import 'canvas_letter_shapes.dart';
import 'canvas_letter_style.dart';
import 'text_measure.dart';

/// ONE canvas-text implementation (R5, ⓣ): the SE NAME TAG draws it live
/// over the picture. ↩️The TEXT LAYER baked it into cels until F-154
/// removed the kind — the text tool the user plans for ordinary layers
/// writes with this same machinery. ✅It does, since 2026-10-06: the
/// letters' recipe is `canvasLetterTextStyle`, which a text on a cel
/// (`layoutCelText`) is set with too. Engine text in the app's BUNDLED
/// faces (`AppTypography.bundledFamily`, 유저 2026-09-25: 「글꼴 앱에서 정한거
/// 통일」) — declared in `pubspec.yaml`, so the engine has them from the
/// first frame and a picture prints the same letters on every machine.
/// ↩️A text with no chosen face used to print in the OS's, with the conte's
/// own faces catching CJK behind it.
///
/// Layout: hard newlines only (no auto-wrap in v1); [TextCelStyle.align]
/// spreads lines around the anchor's x, the first line's TOP sits at the
/// anchor's y. A null anchor centers the block on the canvas.

/// A laid-out text block: where it lands and how to draw it. Built
/// SYNCHRONOUSLY so a CustomPainter can use it.
class TextCelLayout {
  TextCelLayout._({
    required this.inkBounds,
    required this.topLeft,
    required CanvasLetterPasses<TextPainter> letters,
    required CanvasLetterLines lines,
    required this.style,
    required this.pad,
    required this.textSize,
    required this.letterSize,
  }) : _letters = letters,
       _lines = lines;

  /// The block's painted extent in canvas coordinates — text bounds plus
  /// the background box / outline, snapped to whole pixels so a bake's
  /// placement stays a 1:1 integer mapping.
  final ui.Rect inkBounds;

  /// The text block's own top-left (inside [inkBounds]).
  final ui.Offset topLeft;

  final TextCelStyle style;

  /// Background-box padding (zero when the box is off).
  final double pad;

  /// The text block's laid-out size.
  final ui.Size textSize;

  /// The letters' size as they are drawn: the style's, or less where the
  /// block was shrunk to fit ([layoutTextCel]'s `maxWidth`).
  final double letterSize;

  /// The letters, set for drawing — stroke under fill, smooth or hard
  /// (the passes a text on a cel is drawn in too).
  final CanvasLetterPasses<TextPainter> _letters;

  /// The lines they wear, where they are drawn.
  final CanvasLetterLines _lines;

  /// Draws at the layout's canvas coordinates — the caller sets up any
  /// viewport/camera transform first.
  void paint(ui.Canvas canvas) {
    final background = style.backgroundColor;
    if (background != null) {
      _letters.paintBoxBehind(canvas, box, background);
    }
    _letters.paintAt(canvas, topLeft, within: paintBounds, lines: _lines);
  }

  /// The アフレコ box: text bounds plus breathing room, the SE red-box
  /// vocabulary.
  ui.Rect get box => ui.Rect.fromLTWH(
    topLeft.dx - pad,
    topLeft.dy - pad,
    textSize.width + pad * 2,
    textSize.height + pad * 2,
  );

  /// The box its one line's letters fill, the leading its pitch puts over
  /// and under them ([_tagLineHeight]) taken off: [letterSize] high about
  /// its baseline — the box the timeline sets a block's word in
  /// (`timelineWordInkCentred`), whose middle is the letters' own. What a
  /// head ring closes round (`cel_number_paint.dart`).
  ui.Rect get wordBox {
    final baseline = _letters.fill.computeLineMetrics().first.baseline;
    return ui.Rect.fromLTWH(
      topLeft.dx,
      topLeft.dy + baseline * (1 - 1 / _tagLineHeight),
      textSize.width,
      letterSize,
    );
  }

  /// The layers [paint] draws, bottom to top, as the shapes each covers in
  /// its one paint — the box behind the letters, then the letters' own
  /// layers ([letterLayers]) — for an engine that sets the letters itself
  /// (`engine_letters.dart`).
  List<CanvasLetterShapes> get shapes => [
    if (style.backgroundColor case final background?)
      rectLayer(box, background),
    ...letterLayers,
  ];

  /// [rect] in [argb] as a layer of the block's, cut as its box is
  /// ([CanvasLetterPasses.boxIsHard]): the box behind its letters — its
  /// own, or the one a host has grown round it (the SE name tag's,
  /// `se_name_tag_paint.dart`) — and a rule drawn in that box.
  CanvasLetterShapes rectLayer(ui.Rect rect, int argb) => (
    argb: argb,
    hard: _letters.boxIsHard,
    outline: 0,
    shapes: [CanvasLetterRect(rect)],
  );

  /// The letters' own layers ([CanvasLetterPasses.layers]), bottom to top
  /// — [shapes] with no box behind them.
  List<CanvasLetterShapes> get letterLayers => [
    for (final (:set, :pass, :hard) in _letters.layers)
      if (pass.draws(style))
        _shapesOf(set, pass.paintOf(style), hard: hard),
  ];

  /// The shapes [set] covers in a pass that draws the block's one style —
  /// the letters in [paint] (null being their own colour), cut in [hard]
  /// where it is named — and the lines they wear there, every one of them
  /// the style's.
  CanvasLetterShapes _shapesOf(
    TextPainter set,
    ui.Paint? paint, {
    required int? hard,
  }) => (
    argb: hard ?? paint?.color.toARGB32() ?? style.color,
    hard: hard != null,
    outline: paint?.style == ui.PaintingStyle.stroke ? paint!.strokeWidth : 0,
    shapes: [
      for (final clusters in canvasLetterClustersOf(set, topLeft))
        CanvasLetterClusters(
          letters: style,
          size: letterSize,
          clusters: clusters,
        ),
      for (final rect in _lines.rects) CanvasLetterRect(rect),
    ],
  );

  /// Where the block may paint, in canvas coordinates: ⚠️a letter's size
  /// past the ink the layout counts — that box is the lines' own, and a
  /// glyph reaches out of its line.
  ui.Rect get paintBounds => inkBounds.inflate(style.fontSize);

  void dispose() => _letters.dispose();
}

/// A tag line's pitch, as a multiple of its letters' size.
const double _tagLineHeight = 1.25;

/// [content] laid out against [canvas] within [maxWidth] ([layoutTextCel])
/// — once for each such content, canvas and budget the fonts set alike
/// ([TextMeasure.fontsNow]), and kept. 🚨THE LAYOUT IS KEPT HERE, NOT BY
/// THE CALLER: never dispose it — the next one asking the same draws it.
///
/// 🔬Laid out afresh at every paint, a stroke's every step laid each
/// numbered row's letters out twice, wherever the step was (`layoutTextCel`
/// 4.3% of the UI isolate over a stroke beside 8 numbered rows, profile,
/// Windows), and every paint of the SE name tags — each frame of a pan, a
/// zoom or a run — laid each tag's blocks out twice, to measure and where
/// they go (card paint-walk-redoes-the-same-work-each-step, 2026-10-27).
/// ↩️The cel numbers kept their own until the tags asked the same.
TextCelLayout textCelLaidOut({
  required TextCelContent content,
  required CanvasSize canvas,
  double? maxWidth,
}) => _laid.resolve(
  (
    content: content,
    canvas: canvas,
    maxWidth: maxWidth,
    fonts: TextMeasure.fontsNow,
  ),
  () => layoutTextCel(content: content, canvas: canvas, maxWidth: maxWidth),
);

/// How many layouts [textCelLaidOut] keeps: a frame's tags lay up to seven
/// blocks each, the ones measured to place the others among them, beside
/// every numbered row's letters. ↩️64 while the cel numbers kept theirs
/// alone.
@visibleForTesting
const int textCelLayoutsKept = 128;

/// The layouts kept — an [Lru] and not a memo: a layout holds its painters,
/// let go with it.
final Lru<
  ({TextCelContent content, CanvasSize canvas, double? maxWidth, int fonts}),
  TextCelLayout
>
_laid = Lru(
  entryCap: () => textCelLayoutsKept,
  letGo: (_, layout) => layout.dispose(),
);

/// Lays [content] out against [canvas]'s geometry — a layout of its own,
/// the caller's to dispose. A painter asks [textCelLaidOut].
///
/// [maxWidth] SHRINKS the type until the block fits (the SE name tag's
/// budget — a long line must stay inside the picture instead of running
/// off it). Null keeps the block unbounded, where the author's size is
/// the contract. Shrinking rather than wrapping is
/// deliberate: the tag's anchor puts its single line above a margin, so
/// wrapped lines would flow down off the edge and collide with the row
/// below.
TextCelLayout layoutTextCel({
  required TextCelContent content,
  required CanvasSize canvas,
  double? maxWidth,
}) {
  final style = content.style;

  // The letters' recipe is [canvasLetterTextStyle] — the one a text on a
  // cel is set with too (R9-rest, 2026-10-06).
  TextPainter build({ui.Paint? foreground, double? fontSize}) => TextPainter(
    text: TextSpan(
      text: content.text,
      style: canvasLetterTextStyle(
        style,
        lineHeight: _tagLineHeight,
        fontSize: fontSize,
        foreground: foreground,
      ),
    ),
    textAlign: canvasTextAlign(style.align),
    textDirection: TextDirection.ltr,
  )..layout();

  var fill = build();
  var drawnSize = style.fontSize;
  if (maxWidth != null && maxWidth > 0 && fill.width > maxWidth) {
    // ONE re-measure at the scale that fits — the tag stays a single
    // line, so the stacked rows keep their pitch.
    drawnSize = style.fontSize * (maxWidth / fill.width);
    fill.dispose();
    fill = build(fontSize: drawnSize);
  }
  final textSize = ui.Size(fill.width, fill.height);
  final outlined = canvasLetterOutlinePaint(style) != null;
  // The tag is one run in one style. What was set to measure it is its
  // fill pass, where its letters are smooth — the tag is set every frame.
  final passes = canvasLetterPainterPasses(
    [style],
    (pass) => build(fontSize: drawnSize, foreground: pass.paintOf(style)),
    measured: fill,
  );

  final anchor =
      content.position ??
      ui.Offset(canvas.width / 2, (canvas.height - textSize.height) / 2);
  final topLeft = ui.Offset(
    anchor.dx - textSize.width * style.align.shareBefore,
    anchor.dy,
  );

  // The pad follows the DRAWN size, so a shrunk tag keeps its proportions.
  final pad = style.backgroundColor == null ? 0.0 : drawnSize * 0.25;
  final outlineInflate = outlined ? style.outlineWidth / 2 : 0.0;
  final ink = (topLeft & textSize).inflate(
    pad > outlineInflate ? pad : outlineInflate,
  );

  return TextCelLayout._(
    inkBounds: ui.Rect.fromLTRB(
      ink.left.floorToDouble(),
      ink.top.floorToDouble(),
      ink.right.ceilToDouble(),
      ink.bottom.ceilToDouble(),
    ),
    topLeft: topLeft,
    letters: passes,
    // The tag's one run, at the size it is drawn — a shrunk tag's lines
    // shrink with its letters.
    lines: canvasLetterLinesOf(
      passes.fill,
      [
        (
          start: 0,
          end: content.text.length,
          letters: style.copyWith(fontSize: drawnSize),
        ),
      ],
      at: topLeft,
    ),
    style: style,
    pad: pad,
    textSize: textSize,
    letterSize: drawnSize,
  );
}
