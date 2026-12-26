//! fx Gaussian Blur — AE's, and the walk's (Flutter's `ImageFilter.blur`):
//! each way one pass of the Gaussian itself, the rows' first (🗣️유저
//! gpu-canonical-store-Q2, 2026-11-08: 「모든 흐림을 진짜 가우시안」 — at
//! every Blurriness, on the picture as it is: Impeller blurs a picture made
//! smaller past a sigma, and that is not done here).
//!
//! ↩️It went by the blur brush's three boxes (gpu-canonical-store ⑦, 관제
//! 11-05 12:19) — the AI's choice, never the user's: three boxes blur no
//! thinner than about two pixels, so a Blurriness under 6 spread a line
//! past what the screen shows (Q2: up to 190 apart). Its boxes are the
//! brush's alone now (`boxes`).
//!
//! A way's weights are the Gaussian's at the whole pixels its reach holds,
//! integers summing to 65536 ([`weights`]), and a pass's pixel their sum
//! over the pixels about it on held.wgsl's premultiplied 16-bit scale,
//! rounded half up once: a sum of integers, the same in any order on any
//! device. Where each pass reads and puts is `ways`'.
//!
//! A way that reaches far goes in two ([`taps_of`]): every pixel through a
//! cubic B-spline, then a Gaussian of the pixels each some pixels on from
//! the last.
//!
//! A way may have its curve let down ([`Way::less`]): what fx Luma Key's
//! edge is feathered by.

#[cfg(test)]
#[path = "gaussian_tests.rs"]
mod tests;

use super::ways::{Pass, Reads, Spread, WAY_WGSL, WayBlur};
use super::{Spends, compile_unzeroed};
use crate::device::Engine;
use crate::fail;

/// The weights' sum: 65535 under each of them is 65535·65536 at most, and
/// with half of one for the rounding it stays a u32 (gaussian.wgsl).
const WHOLE: u32 = 65536;

/// A workgroup's threads (gaussian.wgsl's `GAUSSIAN_THREADS`).
const THREADS: u32 = 256;

/// The Gaussian's kernel, and a Gaussian as a chain runs it.
pub(crate) type Gaussian = WayBlur<Way>;
pub(crate) type Blur = super::ways::Blur<Way>;

/// One way of a Gaussian: its sigma in pixels, and how many pixels either
/// side of a pixel its weights reach — none where the way is not blurred.
///
/// `less` is how far down the curve is let, of its middle's height: a weight
/// is what stands over that, and nothing under it. None is a Gaussian; what
/// it is where a curve is to end is one that comes down to nothing there.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(crate) struct Way {
    pub(crate) sigma: f64,
    pub(crate) reach: u32,
    pub(crate) less: f64,
}

impl Spread for Way {
    fn reach(&self) -> u32 {
        self.reach
    }

    fn held(&self) -> Option<()> {
        if self.reach > 0 && !(self.sigma > 0.0) {
            return fail(format!("{self:?}: a way that reaches has a sigma"));
        }
        if !self.sigma.is_finite() {
            return fail(format!("{self:?}: a sigma is a number"));
        }
        if !(0.0..1.0).contains(&self.less) {
            return fail(format!("{self:?}: a curve let down stands over it at its middle"));
        }
        Some(())
    }

    /// Its weights where its own word says, its middle's first.
    fn reads(&self, down: bool, words: &mut Vec<u32>) -> Vec<Reads> {
        taps_of(*self)
            .into_iter()
            .map(|taps| {
                let own = words.len() as u32;
                let (each_side, stride) = (taps.each_side(), taps.stride);
                words.extend(taps.weights);
                Reads { down, each_side, stride, own, anew: false }
            })
            .collect()
    }

    /// A workgroup of 256 threads, as many of them side by side along a row
    /// as gaussian.wgsl's `gaussian_beside` says, the rest a stride on from
    /// each other: the columns' eight lines 32 down, the rows' one line 256
    /// along — or, where they go strides, up to eight pixels of it. The
    /// groups between two strides take the pixels between.
    fn groups(pass: &Pass) -> (u32, u32) {
        let Reads { down, stride, .. } = pass.reads;
        let along = (pass.along[1] - pass.along[0]) as u32;
        let lines = (pass.lines[1] - pass.lines[0]) as u32;
        let beside = if down { 8 } else { stride.min(8) };
        let (lines_a_group, between) = if down { (beside, stride) } else { (1, stride / beside) };
        let along_groups = along.div_ceil(THREADS / beside * stride) * between;
        let line_groups = lines.div_ceil(lines_a_group);
        if down { (line_groups, along_groups) } else { (along_groups, line_groups) }
    }

    /// A thread a pixel, by every tap either side of it.
    ///
    /// 🔬A pixel of a pass (`what_a_pixel_of_a_pass_charges`, 2026-12-25):
    /// the Surface 587 of 5 taps, 1,602 of 61 and 2,480 of 99, some 7,800
    /// of 255 and 88,000 of 2,047 — the farther its taps lie, the more each
    /// costs; the Galaxy Tab 917 of 61.
    fn spends(reads: &Reads) -> Spends {
        let taps = u64::from(2 * reads.each_side + 1);
        Spends { threads: THREADS, charges: 600 + if taps <= 128 { 26 } else { 45 } * taps }
    }

    /// Unzeroed: what a thread reads of the window its workgroup wrote in the
    /// same stretch, before the barrier it reads after (gaussian.wgsl).
    fn compile(engine: &Engine) -> wgpu::ComputePipeline {
        compile_unzeroed(engine, &[WAY_WGSL], include_str!("gaussian.wgsl"), "gaussian_blur")
    }
}

/// The weights of `way`: e^(−i²/2σ²) at i = 0 ..= reach, let down by its
/// `less` — `libm`'s, the same Rust on every device, where `f64::exp` is the
/// device's maths library's (shared/one_maths.rs) — scaled so the
/// 2·reach + 1 of them sum to 65536, taken as integers ([`integers`]).
fn weights(Way { sigma, reach, less }: Way) -> Vec<u32> {
    let twice_variance = 2.0 * sigma * sigma;
    let gaussian: Vec<f64> = (0..=reach)
        .map(|i| (libm::exp(-f64::from(i * i) / twice_variance) - less).max(0.0))
        .collect();
    let total = gaussian[0] + 2.0 * gaussian[1..].iter().sum::<f64>();
    integers(&gaussian.iter().map(|g| g * f64::from(WHOLE) / total).collect::<Vec<f64>>())
}

/// The weights one pass of a way sums by, from its middle's, and how many
/// pixels lie from each pixel it reads to the next.
#[derive(Clone, Debug, PartialEq)]
struct Taps {
    stride: u32,
    weights: Vec<u32>,
}

impl Taps {
    /// How many it reads either side of a pixel.
    fn each_side(&self) -> u32 {
        self.weights.len() as u32 - 1
    }
}

/// What the passes of `way` sum by, one after another — none where it does
/// not reach.
///
/// 🚨★★A FAR REACH IS NOT SUMMED PIXEL BY PIXEL (a-big-blur-lays-one-
/// picture-a-second-while-dragged, 캔버스 베이스 2026-12-19): 2·reach + 1
/// taps a pixel each way, Blurriness 500 was 1001 of them twice over. A
/// Gaussian is, to far less than a byte, cubic B-splines `stride` pixels
/// apart under a Gaussian of their own — a spline's variance is stride²/3,
/// so theirs is what is left of it —, and the splines' middles are the same
/// for every pixel a stride on: so one pass lays the spline over every
/// pixel, and one sums what it put a stride apart. 122 taps for the 1001.
/// 🔬The Surface's Arc 140V, 2340 × 1654 both ways (`what_a_blur_costs_by_
/// its_reach`, 2026-12-20): a reach of 500 193 → 26.5 ms, 250 76 → 17.4,
/// 100 26 → 11.3, and the least that goes in two, 50, 14 → 10.
///
/// ⛔It is the Gaussian still, of the picture as it is (🗣️유저
/// gpu-canonical-store-Q2): nothing is made smaller, and every pixel is
/// read. At a stride a 25th of the reach or less, an edge of white and black
/// blurs to within half of one in 255 of the one sum, which is itself cut
/// at its reach, three sigma, and a third of one off the Gaussian.
///
/// So is a curve let down ([`Way::less`]), to 0.54, the one under the
/// splines let down as far.
fn taps_of(way: Way) -> Vec<Taps> {
    if way.reach == 0 {
        return Vec::new();
    }
    let stride = stride_of(way);
    if stride == 1 {
        return vec![Taps { stride, weights: weights(way) }];
    }
    let apart = f64::from(stride);
    let left = (way.sigma * way.sigma - apart * apart / 3.0).sqrt();
    let spline = 2 * stride - 1;
    vec![
        Taps { stride: 1, weights: spline_weights(stride) },
        Taps {
            stride,
            weights: weights(Way {
                sigma: left / apart,
                reach: (way.reach - spline) / stride,
                ..way
            }),
        },
    ]
}

/// How far apart the splines of `way` lie: the most of 1, 2, 4, 8 … that
/// goes into what it reaches of its Gaussian 25 times ([`taps_of`]).
fn stride_of(way: Way) -> u32 {
    let spread = f64::from(way.reach).min(3.0 * way.sigma);
    let mut stride = 1;
    while f64::from(stride * 2) * STRIDES <= spread {
        stride *= 2;
    }
    stride
}

/// How many strides a way that goes in two reaches at least.
const STRIDES: f64 = 25.0;

/// The cubic B-spline of knots `stride` pixels apart at 0 ..= 2·stride − 1
/// pixels from its middle, scaled and taken as integers as a Gaussian's
/// weights are.
fn spline_weights(stride: u32) -> Vec<u32> {
    let apart = f64::from(stride);
    let shares: Vec<f64> = (0..2 * stride)
        .map(|i| {
            let t = f64::from(i) / apart;
            let share = if t < 1.0 {
                2.0 / 3.0 - t * t + t * t * t / 2.0
            } else {
                (2.0 - t) * (2.0 - t) * (2.0 - t) / 6.0
            };
            share * f64::from(WHOLE) / apart
        })
        .collect();
    integers(&shares)
}

/// `shares` — the middle's, then each pair's one — summing to 65536 both
/// sides, as integers each within one of its share: the floors, then what
/// they fall short given a pair at a time — a weight stands either side —
/// to the largest remainders, the nearer first among equals, and the odd
/// one left to the middle.
fn integers(shares: &[f64]) -> Vec<u32> {
    let mut weights: Vec<u32> = shares.iter().map(|share| share.floor() as u32).collect();
    let mut short = WHOLE - weights[0] - 2 * weights[1..].iter().sum::<u32>();
    let remainder = |i: usize| shares[i] - f64::from(weights[i]);
    let mut pairs: Vec<usize> = (1..weights.len()).collect();
    pairs.sort_by(|&a, &b| remainder(b).total_cmp(&remainder(a)).then(a.cmp(&b)));
    for i in pairs {
        if short < 2 {
            break;
        }
        weights[i] += 1;
        short -= 2;
    }
    weights[0] += short;
    weights
}
