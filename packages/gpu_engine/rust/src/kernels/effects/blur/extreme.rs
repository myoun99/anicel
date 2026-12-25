//! fx Minimax — AE's: each pixel the most, or the least, of the square about
//! it, a channel at a time: the rows' passes first, then the columns'.
//! Where each pass reads and puts is `ways`'.
//! What it was held to till 2026-12-26 is told in extreme.wgsl.

#[cfg(test)]
#[path = "extreme_tests.rs"]
mod tests;

use super::ways::{Pass, Passes, Reads, Spread, WAY_WGSL, WayBlur};
use super::{GROUP, Spends, compile};
use crate::device::Engine;
use crate::fail;

/// The most a pass reads either side of a pixel.
const EACH_SIDE: u32 = 8;

/// Of what an [`ExtremeWay`] says: that the other one follows it.
const BACK: u32 = 32;

/// The kernel, and the most or the least about each pixel as a chain runs
/// it.
pub(crate) type ExtremeBlur = WayBlur<Picked>;
pub(crate) type Extremes = super::ways::Blur<ExtremeWay>;

/// One way of it: how many pixels either side of a pixel it takes in — none
/// where it goes the other way alone — and what of them (extreme.wgsl's own
/// word): bit 0 the most, not the least, and bits 1 to 4 which of red,
/// green, blue and alpha. Bit 5, that the least of that follows the most, or
/// the most the least ([`Spread::again`]): in one go, for what it hands on
/// is straight, and a pixel that is clear itself holds for the second what
/// the first put there.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(crate) struct ExtremeWay {
    pub(crate) reach: u32,
    pub(crate) what: u32,
}

impl Spread for ExtremeWay {
    type By = Picked;

    fn reach(&self) -> u32 {
        if self.what & BACK == 0 { self.reach } else { self.reach.saturating_mul(2) }
    }

    fn held(&self) -> Option<()> {
        if !(2..32).contains(&(self.what & !BACK)) {
            return fail(format!("{self:?}: of one channel at least, and of four at most"));
        }
        Some(())
    }

    /// Passes of [`EACH_SIDE`] pixels either side at most, each as far apart
    /// as those before it took in together, or closer: of what lies about a
    /// pixel none is left out, and none twice changes nothing.
    fn reads(&self, down: bool, _: &mut Vec<u32>) -> Vec<Reads> {
        let mut reads = Vec::new();
        let mut left = self.reach;
        while left > EACH_SIDE {
            let stride = (2 * left + 1) / (2 * EACH_SIDE + 1);
            reads.push(Reads { down, each_side: EACH_SIDE, stride, anew: false, own: self.what });
            left -= stride * EACH_SIDE;
        }
        if left > 0 {
            reads.push(Reads { down, each_side: left, stride: 1, anew: false, own: self.what });
        }
        reads.reverse();
        reads
    }

    fn again(&self) -> Option<Self> {
        (self.what & BACK != 0).then_some(Self { what: (self.what & !BACK) ^ 1, ..*self })
    }
}

/// The most or the least picked of what a pass reads (extreme.wgsl).
pub(crate) struct Picked;

impl Passes for Picked {
    /// A thread a pixel.
    fn groups(pass: &Pass) -> (u32, u32) {
        let [along, lines] = [pass.along, pass.lines].map(|[first, end]| ((end - first) as u32).div_ceil(GROUP));
        (along, lines)
    }

    /// 🔬A pixel of a pass (`what_a_pixel_of_a_pass_charges`, 2026-12-25):
    /// the Surface 490 of 3 and 1,481 of 17, 2,460 where they lie far apart;
    /// the Galaxy Tab 1,208 of 17.
    fn spends(reads: &Reads) -> Spends {
        Spends { threads: GROUP * GROUP, charges: 500 + 140 * u64::from(2 * reads.each_side + 1) }
    }

    fn compile(engine: &Engine) -> wgpu::ComputePipeline {
        compile(engine, &[WAY_WGSL], include_str!("extreme.wgsl"), "extreme_run")
    }
}
