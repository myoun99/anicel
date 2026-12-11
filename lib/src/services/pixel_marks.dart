import 'dart:typed_data';

import 'cel_source_effect_pass.dart';

/// A pixel CHECK's mark — 🗣️I-213 ④⑥ (유저 2026-12-10, 「시아게 기능용
/// 패널」): the key run that leaves of a row's stored pixels the ones the
/// check looks for, and the colour they are shown in, laid over the frame
/// ([KeyRgbaTables] — the engine's key run, kernels/effects/key.wgsl).
typedef PixelMark = ({List<KeyRgbaTables> keys, int argb});

/// ④ Every pixel neither empty nor whole — a semi-transparent one, which
/// a finished cel holds none of where it is painted — whole, in red.
final PixelMark semiTransparentMark = (
  keys: [_wholeWhereSemiTransparent()],
  argb: 0xFFFF2020,
);

/// ⑥ Every pixel of a pure trace colour — red, green or blue, the colours
/// a trace line is drawn in before it is painted its own — in sky blue.
final PixelMark traceColourMark = (
  keys: keysKeeping(const [0xFF0000, 0x00FF00, 0x0000FF]),
  argb: 0xFF00B0FF,
);

/// The key run that keeps of a row's pixels those of [colours] alone —
/// each 0xRRGGBB, as a colour key names one —, every other emptied: all
/// erased, then each colour given back. What ⑥ marks the trace colours by,
/// and what ⑦ shows the colours picked by (🗣️I-213-Q4 1, 「나머지는 안
/// 보이게」).
List<KeyRgbaTables> keysKeeping(Iterable<int> colours) => keyRgbaTablesOf([
  CelColorKey(
    red: 0,
    green: 0,
    blue: 0,
    tolerance: 255,
    amount: 1,
    operation: CelKeyOperation.eraseMatches,
  ),
  for (final colour in colours)
    CelColorKey(
      red: colour >> 16 & 0xFF,
      green: colour >> 8 & 0xFF,
      blue: colour & 0xFF,
      tolerance: 0,
      amount: 1,
      operation: CelKeyOperation.restoreMatches,
    ),
]);

/// One key naming every colour, its alpha map leaving a pixel neither
/// empty nor whole whole and every other none.
///
/// 🚨NOT A COLOUR KEY ([CelColorKey]): the check asks a pixel its alpha,
/// which no colour key reads. The kernel walks any table the app makes; its
/// "an alpha is never above the one before the run" holds for the runs a
/// restore is in, which compute back from it — this run holds one key and
/// no restore, and raises a faint pixel whole so the check shows it.
KeyRgbaTables _wholeWhereSemiTransparent() => (
  red: Uint32List(256)..fillRange(0, 256, 1),
  green: Uint32List(256)..fillRange(0, 256, 1),
  blue: Uint32List(256)..fillRange(0, 256, 1),
  restores: 0,
  // 0 and 255 to none, every alpha between to whole.
  alphaMaps: Uint8List(256)..fillRange(1, 255, 255),
);
