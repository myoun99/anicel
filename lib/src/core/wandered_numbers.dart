import 'double_hexcone.dart' show partOf;
import 'drawn_numbers.dart';
import 'gradient_noise.dart';

const int _word = 0xFFFFFFFF;

/// Three numbers about nothing, 65536 from the least to the most.
typedef Three = (int, int, int);

/// Six numbers that the corner ([x], [y]) of a lattice holds at the moment of
/// [time]: each goes from one drawn for it to the next, eased as Perlin's
/// noise is, four of them a turn ([GradientNoise]) — each corner in a time of
/// its own, by the plane's golden ratio (Roberts, "The Unreasonable
/// Effectiveness of Quasirandom Sequences", 2018), for all at rest at once
/// would show. What fx Cell Pattern's points stand by, and the lines of fx
/// Focus Lines and Speed Lines.
///
/// 🚨STEP FOR STEP WITH THE ENGINE'S `wandered.wgsl`.
(Three, Three) wanderedNumbers(GradientNoise time, int x, int y) {
  final moment = time.words.first + (x * 49471 + y * 37345 & 0xFFFF) & _word;
  final now = time.comeRound(moment >> 16);
  final here = drawnNumbers(x, y, now);
  final next = drawnNumbers(x, y, time.comeRound(now + 1));
  final way = GradientNoise.faded(moment & 0xFFFF);
  int between(int from, int to) => from - 32768 + partOf(to - from, way);
  int high(int from, int to) => between(from >> 16, to >> 16);
  int low(int from, int to) => between(from & 0xFFFF, to & 0xFFFF);
  return (
    (
      high(here.$1, next.$1),
      high(here.$2, next.$2),
      high(here.$3, next.$3),
    ),
    (low(here.$1, next.$1), low(here.$2, next.$2), low(here.$3, next.$3)),
  );
}
