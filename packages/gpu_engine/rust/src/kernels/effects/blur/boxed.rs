//! fx Fast Box Blur — AE's: each pixel the mean of the box about it, laid as
//! many times over as its Iterations say, the rows' boxes first. Its law is
//! the blur brush's (box.wgsl), its boxes any 64th of a pixel wide: a radius
//! that runs on past a pixel takes as much of the next one out, either end.
//!
//! A pass is one sum slid along a run of pixels (pass.wgsl), so a wide box
//! costs little more than a narrow one; where each reads and puts is
//! `ways`'.

#[cfg(test)]
#[path = "boxed_tests.rs"]
mod tests;

use super::boxes::{BOX_WGSL, PASS_WGSL, RUN, slid};
use super::ways::{Pass, Reads, Spread, WAY_WGSL, WayBlur};
use super::{GROUP, Spends, compile};
use crate::device::Engine;
use crate::fail;

/// The parts of a pixel a radius is told in (boxed.wgsl's `BLUR_PARTS`).
pub(crate) const PARTS: u32 = 64;
/// The widest box, 511 pixels either side: 65535 under each of its parts,
/// 65472 of them, is what a u32 holds (box.wgsl).
const MOST_RADIUS: u32 = 511 * PARTS;

/// The boxes' kernel, and boxes as a chain runs them.
pub(crate) type BoxBlur = WayBlur<BoxWay>;
pub(crate) type Boxes = super::ways::Blur<BoxWay>;

/// One way of a box blur: the box's radius in [`PARTS`] of a pixel — none
/// where the way is not blurred — and how many times it is laid.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(crate) struct BoxWay {
    pub(crate) radius: u32,
    pub(crate) times: u32,
}

impl BoxWay {
    /// How many pixels either side of a pixel one box takes any of.
    fn each_side(&self) -> u32 {
        self.radius.div_ceil(PARTS)
    }
}

impl Spread for BoxWay {
    fn reach(&self) -> u32 {
        self.each_side().saturating_mul(self.times)
    }

    fn held(&self) -> Option<()> {
        if self.radius > MOST_RADIUS {
            return fail(format!("{self:?}: a box takes {MOST_RADIUS} parts either side at most"));
        }
        Some(())
    }

    /// The part of a pixel its box runs into at either end is its own word.
    fn reads(&self, down: bool, _: &mut Vec<u32>) -> Vec<Reads> {
        let times = if self.radius == 0 { 0 } else { self.times };
        let reads = Reads { down, each_side: self.each_side(), stride: 1, anew: false, own: self.radius % PARTS };
        vec![reads; times as usize]
    }

    /// A thread a run of a line (pass.wgsl).
    fn groups(pass: &Pass) -> (u32, u32) {
        let runs = ((pass.along[1] - pass.along[0]) as u32).div_ceil(RUN);
        let lines = (pass.lines[1] - pass.lines[0]) as u32;
        (runs.div_ceil(GROUP), lines.div_ceil(GROUP))
    }

    fn spends(reads: &Reads) -> Spends {
        slid(reads.each_side)
    }

    fn compile(engine: &Engine) -> wgpu::ComputePipeline {
        compile(engine, &[WAY_WGSL, BOX_WGSL, PASS_WGSL], include_str!("boxed.wgsl"), "box_blur")
    }
}
