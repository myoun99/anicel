import 'dart:math' as math;
import 'dart:typed_data';

import '../core/alike_maths.dart';
import '../core/bounded_memo.dart';
import '../models/brush_dab.dart';

/// 🚨★★★A DAB LAYS ITS SHARE OF ONE STAMP PER TENTH OF ITS SIZE (유저
/// 2026-10-01, board `one-pixel-steps-change-a-brush-with-its-size`: Q1
/// 「엔진이 쌓임을 환산 — 크기와 무관하게(클튜처럼)」, Q2 「획을 정밀하게
/// 쌓고, 환산은 커널에서 — 모든 브러시」).
///
/// A brush lays as many dabs across its width as its spacing asks, and at a
/// finest step in pixels ([finestDabStep]) a big brush lays far more of them
/// than a small one: each laid whole, one flow at size 10 and at size 160
/// piled up to two different brushes. Clip Studio lays about one stamp per
/// tenth of the size at every size. A dab standing for [BrushDab.pathStep] of the
/// stroke is `pathStep / (size / 10)` of such a stamp, capped at one, and
/// lays what that share of a stamp lays: `1 − (1 − a)^share` where it would
/// lay `a` whole — ten dabs of share 0.1 pile up exactly as one stamp.
///
/// ⚠️IN THE KERNEL, on the laid alpha, after the whole coverage cascade
/// (edge, dual, texture): one law for every tip, round or raster, textured,
/// AA none. ↩️The first try baked the share into the stamp's table, and that
/// could be exact only for a round tip without texture or dual and with an
/// edge (board Q2).
///
/// A dab with no path step — a tap, the stamp that opens a stroke — lays
/// whole, and so does one laid a tenth of its size apart or more.
///
/// The share is rounded so the tables repeat ([eveningTableOf]) — to the
/// nearest of [shareSteps], [_sharesAnOctave] to each halving: a share of
/// any size stands within 0.3% of its own.
/// ↩️To the nearest 1/1024 till 2026-12-19 (F-725), which takes 2–3% off a
/// share of a hundredth — what the finest spacing lays — and as much off
/// how dark such a stroke piles.
const int shareSteps = 1024;
const int _sharesAnOctave = 128;

/// Every share a dab may lay: one, and down by a 1/[_sharesAnOctave] of a
/// halving each to 1/256th — under what the finest spacing asks of a dab
/// (a hundredth, or half of it where a move is barely two steps long).
final Float64List _shares = Float64List.fromList([
  for (var step = 0; step < shareSteps; step += 1)
    alikeExp(-step / _sharesAnOctave * math.ln2),
]);

/// Which of [_shares] stands nearest [share], counted in halvings of it: the
/// two it lies between found by halving the list, then the one on its side
/// of the mean of the two.
int _nearestShare(double share) {
  var above = 0;
  var under = shareSteps - 1;
  while (under - above > 1) {
    final middle = (above + under) >> 1;
    if (_shares[middle] >= share) {
      above = middle;
    } else {
      under = middle;
    }
  }
  return share * share >= _shares[above] * _shares[under] ? above : under;
}

/// The stretch of a stroke one whole stamp of a brush [size] across stands
/// for: a tenth of the size.
double stampStepFor(double size) => size * 0.1;

/// The stretch of a stroke one whole stamp of [dab] stands for: a tenth of
/// its size — of a mixing brush's, a tenth of how thick its tip is.
///
/// 🔬Clip Studio works every gap out by the thickness, whichever way the nib
/// is squeezed (검증/메인PC 2026-12-31), and its mixing brush moves the canvas
/// half way a stamp, whatever the gap: a tip 4 px thick whose stamps were
/// told by its 34 px of size moved what it crossed half of the way in all,
/// and only the stroke's first stamp stood whole (2027-01-02).
/// ⚠️A brush that lays ink is not read so: each flat one's flow was set by
/// eye at its size.
double stampStepOf(BrushDab dab) =>
    stampStepFor(dab.mixes ? dab.size * dab.roundness : dab.size);

/// The finest step between two dabs, in pixels, at every size: one stamp's
/// ([stampStepFor]) of the smallest dab there is — a pixel across, which is
/// what a thinner one lands as (`liftedToOnePixel`).
///
/// 🚨★★★A SPACING IS LAID AS IT IS SET (F-725, 유저 2026-12-19: 「1%도
/// 업계표준 1%가 아닐 가능성이 있다는점」 · 「프로툴들대로만 하면되」): its
/// share of the brush's size, at every size. This bounds only what nobody
/// could see laid finer. 📏Against the spacing laid to the letter, at 5%
/// and at 1%, brushes of 0.3 to 12 px (hard, soft, chalk): a tenth of a
/// pixel keeps the ink within 2%; an eighth loses a 1 px chalk brush 17%
/// of it, a quarter 56% — farther apart than a tenth of its size, its dabs
/// no longer add up to their stamps.
///
/// ↩️It was a tenth of the SIZE, not under a quarter of a pixel nor over
/// one (board a-one-pixel-dab-drops-out-by-where-it-lies Q4, 2026-10-25),
/// so that a small brush would pile as a large one and a 1 px line hold its
/// ink — but a brush of 2.5 to 10 px set to 5% laid at 10%, one of 1 px at
/// 25%, and 1% of any brush under 100 px was never laid. ↩️And one pixel at
/// every size from the T2 foundation (2026-07-02) on, 「to prevent excessive
/// dab counts」.
const double finestDabStep = 0.1;

/// The longest stretch of a stroke one dab of a brush [size] across sweeps
/// ([BrushDab.sweep]): what its pressure, its way and its ground are read at.
/// A twentieth of the size; of a small brush a tenth, a quarter of a pixel
/// to one.
///
/// ⚖️AS FAR AS THE DABS OF A GENERAL BRUSH STOOD till the sweep (F-511's 5%,
/// over the floor of board a-one-pixel-dab-drops-out-by-where-it-lies Q4):
/// the finest spacing is then as many dabs to make, to keep and to hand the
/// engine as the widest of them was. 🔬Laid a dab a step, a frame of a
/// 100 px line at the finest took the Galaxy Tab 15–20 ms of its GPU, and
/// 2.2 with the dabs so far apart (2026-12-19).
double dabStrideFor(double size) =>
    math.max(size * 0.05, (size * 0.1).clamp(0.25, 1.0));

/// [dab]'s share of one stamp per tenth of its size, in (0, 1] — each of
/// [stamps] laid along its stretch alike.
double stampShareOf(BrushDab dab, {int stamps = 1}) {
  final path = dab.pathStep;
  final stretch = path == null ? null : path / stamps;
  return stretch == null || laysWholeOver(stretch, dab)
      ? 1.0
      : _shares[_nearestShare(stretch / stampStepOf(dab))];
}

/// How many whole stamps [dab] lays, one at the least: a sweep of a mixing
/// tip 4 px thick and 34 wide goes over four of them, and mixes as the four
/// would ([stampStepOf]). Stamps standing farther apart than that are whole
/// each, so it is as many as they are.
double wholeStampsOf(BrushDab dab) {
  final path = dab.pathStep;
  final stamps = dab.sweep?.stamps ?? 1;
  return path == null || laysWholeOver(path / stamps, dab)
      ? stamps.toDouble()
      : math.max(1.0, path / stampStepOf(dab));
}

/// Whether a stamp of [dab] laid over [stretch] of the stroke lays whole,
/// and no share of one: with no stretch to its name, where it does not pile
/// ([BrushDab.keepsDarkest]), or farther than a whole stamp's stretch
/// ([stampStepOf]) from the last. At just that its share is the whole, and
/// it is told as a share: a brush of a pixel is laid there at the finest
/// step ([finestDabStep]), and ends at the pen as every fine line does.
bool laysWholeOver(double? stretch, BrushDab dab) =>
    stretch == null ||
    dab.keepsDarkest ||
    stretch > stampStepOf(dab);

/// Entries past the first in an evening table: a laid alpha `a` in [0, 1]
/// reads entry `a * eveningTableSteps`, linearly between two. One more
/// entry repeats `a = 1`, so a laid alpha of 1 reads its pair like any
/// other, and no pixel branches ([evenedLaid]).
const int eveningTableSteps = 1024;

/// The tables built so far, as many as there are shares to lay
/// ([shareSteps] — 8 KB a table, 8 MB were every one laid). ⚠️Not an LRU:
/// this is asked once per dab, and a recency shuffle a dab (remove,
/// re-insert) was most of what the share cost a stroke of small dabs in a
/// debug build (2026-10-01: a 301-dab size-30 commit, 2.0 ms → 2.8 ms).
/// [_lastShare] answers the run of dabs one move lays, which share one
/// step.
///
/// ↩️64 till 2026-11-12, on 「a stroke lays a few shares」: it lays one a
/// move, each move at its own pace (`BrushDabWalk`'s `pathStep`),
/// and a line whose points lie a pixel apart — a vector layer an import
/// draws (`clipVectorTiles`) — lays 50–130 in 300 px. 🔬Such a stroke of
/// 117 shares built 134 tables, the memo started over under it, and every
/// stroke after built its own again: 1.8–3.2 ms of a stroke's plan against
/// 0.8 with its tables built (main PC, a test's VM, 700 dabs).
final BoundedMemo<double, Float64List> _tables = BoundedMemo(shareSteps);
double _lastShare = -1;
Float64List? _lastTable;

/// The table each of the [stamps] of [dab] lays through, or null where it
/// lays whole ([stampShareOf] is one).
Float64List? eveningTableOf(BrushDab dab, {int stamps = 1}) {
  final share = stampShareOf(dab, stamps: stamps);
  return share >= 1.0 ? null : eveningTableFor(share);
}

/// `1 − (1 − a)^share` at `a = i / eveningTableSteps` — built once per
/// share, and the ONE place `pow` is called: the ground's colour mix and
/// the swatch read these numbers through [evenedLaid], the engine's kernel
/// is handed the same table by the dab's plan (`dab_even`, dab.wgsl), so
/// they agree and no pixel pays a power.
Float64List eveningTableFor(double share) {
  final last = _lastTable;
  if (last != null && share == _lastShare) {
    return last;
  }
  final table = _tables.resolve(share, () {
    final built = Float64List(eveningTableSteps + 2);
    for (var i = 0; i <= eveningTableSteps; i += 1) {
      built[i] = 1.0 - math.pow(1.0 - i / eveningTableSteps, share);
    }
    built[eveningTableSteps + 1] = built[eveningTableSteps];
    return built;
  });
  _lastShare = share;
  _lastTable = table;
  return table;
}

/// What a dab laying [laid] whole lays at the share [table] was built for:
/// read linearly between the table's two nearest entries.
double evenedLaid(Float64List table, double laid) {
  final scaled = laid * eveningTableSteps;
  final x = scaled < eveningTableSteps ? scaled : eveningTableSteps.toDouble();
  final i = x.toInt();
  final low = table[i];
  return low + (table[i + 1] - low) * (x - i);
}
