import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/painting.dart' show MatrixUtils;
import 'package:vector_math/vector_math_64.dart' show Matrix4;

import '../../models/canvas_size.dart';
import '../../models/cel_number_letters.dart';
import '../../models/text_cel_style.dart';
import '../canvas/display_resample.dart' show wholeLevelPixelsOutward;
import '../timeline/head_ring.dart'
    show headRingBoxScaledTo, headRingContours, headRingLineFor, headRingWordAt;
import '../timesheet/timesheet_words_in.dart';
import 'canvas_letter_shapes.dart';
import 'text_cel_render.dart';

/// A CEL NUMBER's letters (I-65) — the one implementation every walk that
/// composites a row calls ([CompositeCelNumber]), so the canvas, the camera
/// and the files cannot disagree on where the letters stand or how they
/// look.
///
/// Set as the text tool sets letters ([layoutTextCel] — the app's own faces,
/// at the tool's size and in [CelNumberLetters.color]), the middle of the
/// number's box on [CelNumberLetters.center] of the row's paper and scaled
/// about it — the last number's word hangs under it, so a row's numbers
/// stand in one place from its first cel to its last.
///
/// 🚨★★★CANVAS PIXELS, LAID AS THE ROW'S PICTURE IS (card
/// cel-number-letters-drawn-as-vectors, 유저 2026-11-07 「지금까지가 셀번호가
/// 벡터엿던게 버그야. 통일하지 않았던거니까」): the letters are a plate on the
/// row's paper, which the engine's letters raster from these shapes
/// (cel-number-on-the-engine-letters, `EngineLetters.celNumberPlate`) and
/// the plan lays as it lays the row's picture. ↩️They were drawn as vectors
/// under the row's placement: a file showed them at its own resolution, and
/// a row turned or scaled showed them smooth over its pixels. ↩️The app
/// rastered the plate itself too (`keptLetterPlate`) while a walk drew in
/// Flutter, until the last — the SE name tags — moved onto the engine
/// (the-flutter-fx-chain-is-a-second-chain).
///
/// The layers of the one layout, and where it stands on the row's paper —
/// the six floats a, b, c, d, e, f of x' = a·x + c·y + e, y' = b·x + d·y +
/// f. Null for letters that paint nothing.
({List<CanvasLetterShapes> layers, List<double> stand})? celNumberShapes(
  CelNumberLetters letters,
) {
  if (celNumberExtent(letters).isEmpty) {
    return null;
  }
  final laid = _laidOf(letters);
  final stand = _standOf(letters, laid).storage;
  return (
    layers: laid.shapes,
    stand: [stand[0], stand[1], stand[4], stand[5], stand[12], stand[13]],
  );
}

/// The word on the line under [letters]' number ([CelNumberLetters.under],
/// F-781): the sheet's hold word in its notation, the one the sheet prints
/// ([timesheetWordsIn]), or [celNumberEndWord] — null under a number that is
/// not its row's last.
String? celNumberWordUnder(CelNumberLetters letters) =>
    switch (letters.under) {
      (holdIn: final notation?) => timesheetWordsIn(notation).hold,
      (holdIn: null) => celNumberEndWord,
      null => null,
    };

/// The rect of the row's paper [letters] may paint, on whole pixels — the
/// plate they are drawn from, and what a buffer that holds them must cover.
ui.Rect celNumberExtent(CelNumberLetters letters) => wholeLevelPixelsOutward(
  _onThePaper(letters, (laid) => laid.paintBounds),
  0,
);

/// The box of [letters]' ink on the row's paper, where they stand — what
/// the canvas's box frames them by (F-477), as a row's box frames its ink.
ui.Rect celNumberBox(CelNumberLetters letters) =>
    _onThePaper(letters, (laid) => laid.inkBounds);

/// [rectOf] [letters]' layout, on the row's paper where they stand.
ui.Rect _onThePaper(
  CelNumberLetters letters,
  ui.Rect Function(_Laid laid) rectOf,
) {
  final laid = _laidOf(letters);
  return MatrixUtils.transformRect(_standOf(letters, laid), rectOf(laid));
}

/// The layout of [letters]' number, whole ([_layoutOf]).
@visibleForTesting
TextCelLayout celNumberLayoutOf(CelNumberLetters letters) =>
    _layoutOf(letters.text, letters.color);

/// [letters] laid with their anchor at the origin: the shapes they cover,
/// their ink's box, where they may paint, and the point that stands on
/// their [CelNumberLetters.center] — the middle of the number's own box.
typedef _Laid = ({
  List<CanvasLetterShapes> shapes,
  ui.Rect inkBounds,
  ui.Rect paintBounds,
  ui.Offset middle,
});

/// [letters] laid ([_Laid]): their number's line ([_lineOf]), and the word
/// under it ([celNumberWordUnder]) as a line of its own, middle under
/// middle.
///
/// 🗣️F-781 (유저 2027-01-01): 「end나 토메 이런건 개행해서 붙이도록. 지금
/// B14end 이런식으로 같은줄에서 표시됨」.
_Laid _laidOf(CelNumberLetters letters) {
  final line = _lineOf(letters);
  final says = celNumberWordUnder(letters);
  if (says == null) {
    return line;
  }
  final word = _layoutOf(says, letters.color);
  final by = ui.Offset(
    line.middle.dx - word.inkBounds.center.dx,
    line.inkBounds.bottom - word.inkBounds.top,
  );
  return (
    shapes: [
      ...line.shapes,
      for (final layer in word.shapes) _shifted(layer, by),
    ],
    inkBounds: line.inkBounds.expandToInclude(word.inkBounds.shift(by)),
    paintBounds: line.paintBounds.expandToInclude(word.paintBounds.shift(by)),
    middle: line.middle,
  );
}

/// [letters]' number laid ([_Laid]): their text as one layout ([_layoutOf])
/// — or, where the drawing's number wears its head ring (I-185, F-735), the
/// words before it, the number and the words after it each laid so, one
/// after the other, the ring under the number and room made for it as a
/// word in its ring takes on the timeline ([headRingBoxScaledTo]).
_Laid _lineOf(CelNumberLetters letters) {
  final says = letters.text;
  final ring = letters.ring;
  if (ring == null) {
    final whole = _layoutOf(says, letters.color);
    return (
      shapes: whole.shapes,
      inkBounds: whole.inkBounds,
      paintBounds: whole.paintBounds,
      middle: whole.inkBounds.center,
    );
  }
  final number = _layoutOf(says.substring(ring.start, ring.end), letters.color);
  final word = number.wordBox;
  final box = headRingBoxScaledTo(word.size);
  final inBox = headRingWordAt(box, word.size);
  // Each piece, and its shift along the line: a piece's text box laid on
  // from [reach], where the one before it ends.
  final pieces = <(TextCelLayout, double)>[];
  var reach = 0.0;
  void lay(TextCelLayout piece) {
    pieces.add((piece, reach - piece.topLeft.dx));
    reach += piece.textSize.width;
  }
  if (ring.start > 0) {
    lay(_layoutOf(says.substring(0, ring.start), letters.color));
  }
  final ringBox = ui.Offset(reach, word.top - inBox.dy) & box;
  pieces.add((number, reach + inBox.dx - word.left));
  reach += box.width;
  if (ring.end < says.length) {
    lay(_layoutOf(says.substring(ring.end), letters.color));
  }
  var inkBounds = ringBox;
  var paintBounds = ringBox;
  for (final (piece, dx) in pieces) {
    final along = ui.Offset(dx, 0);
    inkBounds = inkBounds.expandToInclude(piece.inkBounds.shift(along));
    paintBounds = paintBounds.expandToInclude(piece.paintBounds.shift(along));
  }
  final layers = [
    for (final (piece, dx) in pieces)
      [for (final layer in piece.shapes) _shifted(layer, ui.Offset(dx, 0))],
  ];
  return (
    shapes: [
      // Under the letters: 🗣️유저 2026-12-08 「글자가 우선이니까 도형은
      // 아래」 (head_ring.dart) — in their ink, cut as their fill is.
      (
        argb: letters.color,
        hard: layers.first.last.hard,
        outline: 0,
        shapes: [
          CanvasLetterContours(
            headRingContours(ring.mark, ringBox, headRingLineFor(word.height)),
          ),
        ],
      ),
      for (var at = 0; at < layers.first.length; at += 1)
        (
          argb: layers.first[at].argb,
          hard: layers.first[at].hard,
          outline: layers.first[at].outline,
          shapes: [for (final piece in layers) ...piece[at].shapes],
        ),
    ],
    inkBounds: inkBounds,
    paintBounds: paintBounds,
    middle: inkBounds.center,
  );
}

/// [layer] moved [by].
CanvasLetterShapes _shifted(CanvasLetterShapes layer, ui.Offset by) => (
  argb: layer.argb,
  hard: layer.hard,
  outline: layer.outline,
  shapes: [
    for (final shape in layer.shapes)
      switch (shape) {
        CanvasLetterClusters(:final letters, :final size, :final clusters) =>
          CanvasLetterClusters(
            letters: letters,
            size: size,
            clusters: [
              for (final (:text, :left, :baseline) in clusters)
                (text: text, left: left + by.dx, baseline: baseline + by.dy),
            ],
          ),
        CanvasLetterRect(:final rect) =>
          CanvasLetterRect(rect.shift(by)),
        CanvasLetterContours(:final contours) => CanvasLetterContours([
          for (final contour in contours)
            [for (final corner in contour) corner + by],
        ]),
      },
  ],
);

/// [text] in [color] laid out with its anchor at the origin — once for
/// each text and colour ([textCelLaidOut]): where it stands and how large
/// is [_standOf]'s, not the layout's, so the buffer's bounds
/// ([celNumberExtent]) and the letters themselves ask the one layout
/// wherever a stroke's step is.
TextCelLayout _layoutOf(String text, int color) => textCelLaidOut(
  content: TextCelContent(
    text: text,
    style: TextCelStyle(color: color),
    position: ui.Offset.zero,
  ),
  // ⚠️Read only where a content stands nowhere, and this one stands at the
  // origin.
  canvas: const CanvasSize(width: 0, height: 0),
);

/// Where [laid] stands on the row's paper: its [_Laid.middle] moved onto
/// [CelNumberLetters.center], scaled about it.
Matrix4 _standOf(CelNumberLetters letters, _Laid laid) {
  final middle = laid.middle;
  return Matrix4.translationValues(letters.center.x, letters.center.y, 0)
    ..scaleByDouble(letters.scale.x, letters.scale.y, 1, 1)
    ..translateByDouble(-middle.dx, -middle.dy, 0, 1);
}
