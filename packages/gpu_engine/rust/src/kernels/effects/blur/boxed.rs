//! fx Fast Box Blur — AE's: each pixel the mean of the box about it, laid as
//! many times over as its Iterations say, the rows' boxes first. Its law is
//! the blur brush's (box.wgsl), its boxes any 64th of a pixel wide: a radius
//! that runs on past a pixel takes as much of the next one out, either end.
//!
//! A pass is one sum slid along a run of pixels (pass.wgsl), so a wide box
//! costs little more than a narrow one — and a narrow one little less than a
//! wide one: where a way's boxes reach no further than that is worth, they go
//! in one sum by weights instead ([`Boxes::in_one_sum`]). Where each reads
//! and puts is `ways`'.

#[cfg(test)]
#[path = "boxed_tests.rs"]
mod tests;

use super::boxes::{BOX_WGSL, PASS_WGSL, RUN, slid};
use super::gaussian::{WHOLE, Weighed, integers};
use super::ways::{Blur, Pass, Passes, Reads, Spread, WAY_WGSL, WayBlur};
use super::{GROUP, Spends, compile};
use crate::device::Engine;
use crate::fail;

/// The parts of a pixel a radius is told in (boxed.wgsl's `BLUR_PARTS`).
pub(crate) const PARTS: u32 = 64;
/// The widest box, 511 pixels either side: 65535 under each of its parts,
/// 65472 of them, is what a u32 holds (box.wgsl).
const MOST_RADIUS: u32 = 511 * PARTS;

/// What a box slid along a way takes, in the pixels either side a sum takes
/// one more of in the same time — and how many such a sum takes before its
/// first.
///
/// 🔬The Galaxy Tab S9 Ultra, 2340 × 1654 both ways (검증/메인PC 2026-12-26,
/// `what_a_box_costs_by_its_radius`): slid, one box 15 ms and three 41,
/// however wide; in one sum 10 and 0.76 for each pixel either side.
const SLID: u64 = 17;
const A_SUM: u64 = 10;

/// The boxes' kernel, and boxes as a chain runs them.
pub(crate) type BoxBlur = WayBlur<Slid>;
pub(crate) type Boxes = Blur<BoxWay>;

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

impl Boxes {
    /// The same boxes, each way's in one sum by how many of them take a
    /// pixel in ([`Summed`]), where that takes less than sliding them one
    /// after another: none where it does not.
    ///
    /// ⚠️By the ways alone, and by one measure on every device: a part of a
    /// picture and the whole of it, here and there, are blurred one way —
    /// the two put a pixel up to a byte's level apart. The measure is the
    /// Galaxy Tab's ([`SLID`]), the slower of those met. 🔬The Surface Pro
    /// 11 would go in one sum further out (2026-12-26): three boxes of 5
    /// pixels take it 26 ms slid and 8 in one sum, of 10 35 and 14, but of
    /// 20 39 and 25 yet, where the tablet's take 41 and 55; one box of 10
    /// takes it 7 either way, of 20 8 and 11.
    ///
    /// ↩️It went by what a pass is said to spend ([`Passes::spends`]), which
    /// tells how much of the GPU's work goes in one submit and is said over:
    /// the tablet took up to 1.7 times as long in one sum as slid.
    pub(crate) fn in_one_sum(&self) -> Option<Blur<Summed>> {
        let Blur { across, down, picture, edge, puts } = *self;
        let slid: u64 = self.ways().map(|way| SLID * u64::from(way.times)).sum();
        let summed: u64 = self.ways().map(|way| A_SUM + u64::from(way.reach())).sum();
        (summed < slid).then_some(Blur { across: Summed(across), down: Summed(down), picture, edge, puts })
    }

    /// The ways it blurs.
    fn ways(&self) -> impl Iterator<Item = BoxWay> {
        [self.across, self.down].into_iter().filter(|way| way.reach() > 0)
    }

    /// How many passes it goes in.
    pub(crate) fn passes(&self) -> usize {
        match self.in_one_sum() {
            Some(_) => self.ways().count(),
            None => self.ways().map(|way| way.times as usize).sum(),
        }
    }
}

/// A way's boxes in one sum: each pixel about one by the weight it has once
/// they are laid over each other, one laid once a run of the same, three a
/// curve much like a Gaussian's — whose kernel sums by them ([`Weighed`]).
#[derive(Clone, Copy, Debug, PartialEq)]
pub(crate) struct Summed(BoxWay);

impl Spread for Summed {
    type By = Weighed;

    fn reach(&self) -> u32 {
        self.0.reach()
    }

    fn held(&self) -> Option<()> {
        self.0.held()
    }

    fn reads(&self, down: bool, words: &mut Vec<u32>) -> Vec<Reads> {
        if self.reach() == 0 {
            return Vec::new();
        }
        let own = words.len() as u32;
        words.extend(weights(self.0));
        vec![Reads { down, each_side: self.reach(), stride: 1, own, anew: false }]
    }
}

/// The weights of `way`'s boxes laid over each other, their middle's first:
/// one box's are as much of it as each pixel is, and each more laid over it
/// sums them by its own — by sums and products alone, the same on every
/// device.
fn weights(way: BoxWay) -> Vec<u32> {
    let share = |parts: u32| f64::from(parts) / f64::from(2 * way.radius + PARTS);
    let mut one = vec![share(PARTS); 2 * way.each_side() as usize + 1];
    if let (part @ 1.., [first, .., last]) = (way.radius % PARTS, &mut one[..]) {
        (*first, *last) = (share(part), share(part));
    }
    let mut laid = vec![1.0];
    for _ in 0..way.times {
        let mut over = vec![0.0; laid.len() + one.len() - 1];
        for (at, had) in laid.iter().enumerate() {
            for (on, by) in one.iter().enumerate() {
                over[at + on] += had * by;
            }
        }
        laid = over;
    }
    let from_the_middle = &laid[laid.len() / 2..];
    integers(&from_the_middle.iter().map(|share| share * f64::from(WHOLE)).collect::<Vec<f64>>())
}

impl Spread for BoxWay {
    type By = Slid;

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
}

/// A box's sum slid along a line (boxed.wgsl).
pub(crate) struct Slid;

impl Passes for Slid {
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
