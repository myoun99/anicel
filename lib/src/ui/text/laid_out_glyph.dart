import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/painting.dart';

import '../../core/bounded_memo.dart';
import '../../core/hashed_once.dart';
import '../../core/lru.dart';

/// UI-R16: ONE laid-out TextPainter cache for every painter that sets
/// writing glyph by glyph or word by word — the timeline family (row cell
/// glyphs, ruler labels, x-sheet rail numbers), the vertical-writing
/// renderer and the SE dialogue's placers.
/// Text layout is the priciest part of a painter repaint in debug, and
/// the same strings recur endlessly across repaints, rows and panels —
/// cache per (text, style) with LRU eviction.
///
/// 🚨I-57 (10-13, profile, the user's project): the dialogue's placers and
/// the vertical-writing renderer laid each glyph out afresh at every paint,
/// and an SE span measured its dialogue the same way at every layout — a
/// cut crossing built every one of them again. They lay out from here, so
/// it lives with them in `text/`: the timeline reaches the vertical writer
/// (`axis_turn.dart`), and the cache in `timeline/` would have closed the
/// circle.
///
/// ⛔The key is the WHOLE style. It used to be (color, weight, size) —
/// and the painters that set their type from scratch never named a face,
/// so the koma, the rulers and the flip window drew in the OS's font while
/// the names beside them drew in the app's (「앱은 한 글꼴」, 08-28). Once
/// the painters all carry the app's face, the same number in two faces —
/// or two heights, or two spacings — must be two entries, not whichever
/// was laid out first.
final Lru<_GlyphKey, TextPainter> _cache = Lru(limit: () => _cacheCap);

/// What a glyph is cached by — hashed once a lookup ([HashedOnce]): a
/// style's hash walks every field it has, and the cache is asked for nearly
/// every glyph a reopen paints. Its style by the style's own key
/// ([_styleKeys]); then how it is set ([_Setting]).
typedef _GlyphKey = HashedOnce<(String, HashedOnce<TextStyle>, _Setting)>;

/// How a glyph or words are set past their style: what each letter gap
/// gives way ([laidOutGlyph]'s tightening), the width the lines break at,
/// the lines it stops at — ellipsized — and how its lines align.
typedef _Setting = ({
  double tightening,
  double? wrapAt,
  int? maxLines,
  TextAlign align,
});

/// Each style's key, made and hashed once for as long as the style lives —
/// as a span's is for the baked words (`word_bake.dart`'s `_inklessOf`).
///
/// 🔬WHY (F-658, 2026-12-09 — Surface Pro 11, the user's OP, the conte
/// zoomed a notch at a time, profile): the glyph key hashed its style whole
/// at every lookup, its colour's channels too — 1.3% of the UI thread
/// across a step, and its compare on a hit 0.8% more: the most the rows'
/// numbers spent on anything but drawing, every block of the window asked
/// at every step. A word set in the same style object every paint
/// ([styleInked], `timelineBlockWordStyle`) is found here by that object.
final Expando<HashedOnce<TextStyle>> _styleKeys = Expando("a style's key");

HashedOnce<TextStyle> _keyOf(TextStyle style) {
  debugStyleKeysMade += 1;
  return _styleKeys[style] = HashedOnce(style);
}

/// How many style keys [laidOutGlyph] has made ([_styleKeys]) — one a style
/// object a word was set in: what a test counts a paint's styles by.
/// ⚠️TEST ONLY.
@visibleForTesting
int debugStyleKeysMade = 0;

/// [style] in [ink] — the same object for the same ink, for as long as
/// [style] lives ([BoundedMemoOn]): a word recoloured where it is painted
/// (the ground it stands on, its block's own ink) is set in one style a
/// look, never one a word a paint, and found in the glyph cache by it
/// ([_styleKeys]).
TextStyle styleInked(TextStyle style, Color ink) =>
    _inked.resolve(style, ink, () => style.copyWith(color: ink));

final BoundedMemoOn<Color, TextStyle> _inked = BoundedMemoOn(
  'a style in an ink',
  _inksAStyleKeeps,
);

/// The inks [styleInked] keeps of one style before it starts over — the
/// ground law's two, and a row's few block inks.
const int _inksAStyleKeeps = 32;

/// [style] at [fontSize] — the same object for the same size, as
/// [styleInked] is for an ink: a ruler's numbers fitted to the cells of a
/// zoom.
TextStyle styleSized(TextStyle style, double fontSize) =>
    _sized.resolve(style, fontSize, () => style.copyWith(fontSize: fontSize));

final BoundedMemoOn<double, TextStyle> _sized = BoundedMemoOn(
  'a style at a size',
  _sizesAStyleKeeps,
);

/// The sizes [styleSized] keeps of one style before it starts over — a
/// ruler's fitted size at each zoom it passes through.
const int _sizesAStyleKeeps = 32;

/// Roomy enough for the widest live set (a storyboard-zoom ruler shows
/// hundreds of headers × two styles) while bounding memory.
const int _cacheCap = 2048;

/// [maxWidth] turns the glyph into a one-line ELLIPSIZED run — free text
/// (a cut's name) has to stop at its box the way a `Text` with
/// `TextOverflow.ellipsis` did. It joins the cache key: the same string
/// laid out at two widths is two different pictures.
///
/// The style's COLOR is in the key too, which is what lets the
/// ground-law sites (a glyph inked by the ground it stands on) share this
/// one cache: the resolved black and white variants of a string are simply
/// two entries, and neither can serve the other's raster.
///
/// [tightening] is what each LETTER GAP gives way (`wordTightening`): the
/// letters before the last are set that much tighter and the last keeps its
/// spacing, so the painter's box is the word's ink. ⛔Not a tighter
/// `letterSpacing` on the whole style: letter spacing follows every letter,
/// the last one too, and a word set that way measured a gap short of its
/// ink — laid by its box, its ink ran off-centre and out of its room.
TextPainter laidOutGlyph(
  String text,
  TextStyle style, {
  double? maxWidth,
  double tightening = 0,
}) => _laidOut(text, style, (
  tightening: tightening,
  wrapAt: maxWidth,
  maxLines: maxWidth == null ? null : 1,
  align: TextAlign.start,
));

/// [text] in [style] as a sheet sets its words (`SheetCanvasPrinter`):
/// broken into lines at [wrapAt] — or at none but its own where that is
/// null — stopped at [maxLines] with an ellipsis where that is named, each
/// line aligned as [align] says. From the one cache, beside the glyphs: a
/// glyph IS such words ([laidOutGlyph] — one line at its width, or
/// unbroken), one entry.
///
/// 🔬the-sheet-lays-its-own-words-every-paint (12-11): the printer every
/// sheet's words go through — the conte's paper, a header's run-on lines,
/// a value shrunk to its box — laid each one out afresh at every paint,
/// and a shrinking one twice, measured and then set; a timesheet's memo
/// and the viewer's 止メ too.
/// ⛔Shared, as every painter here is: never disposed by who asked.
TextPainter laidOutWords(
  String text,
  TextStyle style, {
  double? wrapAt,
  int? maxLines,
  TextAlign align = TextAlign.start,
}) => _laidOut(text, style, (
  tightening: 0,
  wrapAt: wrapAt,
  maxLines: maxLines,
  align: align,
));

/// [laidOutGlyph] and [laidOutWords]: what the cache holds of [text] in
/// [style] set as [setting] says, or lays it out.
TextPainter _laidOut(String text, TextStyle style, _Setting setting) =>
    _cache.resolve(
      _GlyphKey((text, _styleKeys[style] ?? _keyOf(style), setting)),
      () {
        debugGlyphsLaidOut += 1;
        final (:tightening, :wrapAt, :maxLines, :align) = setting;
        return TextPainter(
          text: tightening == 0
              ? TextSpan(text: text, style: style)
              : _tightSpan(text, style, tightening),
          textAlign: align,
          textDirection: TextDirection.ltr,
          maxLines: maxLines,
          ellipsis: maxLines == null ? null : '…',
        )..layout(maxWidth: wrapAt ?? double.infinity);
      },
    );

/// How many glyphs and words [laidOutGlyph] and [laidOutWords] have laid
/// out — the ones the cache did not hold: what a test counts a paint's
/// layouts by. ⚠️TEST ONLY.
@visibleForTesting
int debugGlyphsLaidOut = 0;

TextSpan _tightSpan(String text, TextStyle style, double tightening) {
  final letters = text.runes.toList();
  return TextSpan(
    style: style,
    children: [
      TextSpan(
        text: String.fromCharCodes(letters, 0, letters.length - 1),
        style: TextStyle(
          letterSpacing: (style.letterSpacing ?? 0) - tightening,
        ),
      ),
      TextSpan(text: String.fromCharCode(letters.last)),
    ],
  );
}
