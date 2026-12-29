//! fx Compound Blur: each pixel laid by a Gaussian of its own, as wide as
//! another row is bright there (compound.wgsl has the law).
//!
//! The levels it reads are the picture halved again and again, one after
//! another in one plane: a third of the picture's pixels in all, however far
//! it blurs.

#[cfg(test)]
#[path = "compound_tests.rs"]
mod tests;

use super::told::ROW_TOLD_BY;
use super::{GROUP, Hands, Pass, Spends, TileRect, checked, compile_unzeroed, submit, uniform};
use crate::device::Engine;
use crate::kernels::composite::{Lent, TILE, TILE_BYTES};
use crate::kernels::shared::room;

/// The words of its law: the paper's left, top, right and bottom, the widest
/// a pixel's Gaussian is, its sigma in 65536ths of a pixel, whether it is
/// where the row is dark (1), and how far from itself a pixel is read at the
/// most.
pub(super) const COMPOUND_WORDS: usize = 7;
/// The widest: a Blurriness of 4000 pixels, a third of that its sigma.
const WIDEST: u32 = 87_381_333;
/// The levels of the widest (compound.wgsl's `COMPOUND_LEVELS`).
const LEVELS: usize = 10;
/// How many texels a way it reads either side of a pixel's.
const EACH_SIDE: i32 = 5;
/// A third, 2^28 at one (compound.wgsl's `COMPOUND_THIRD`).
const THIRD: u32 = 89_478_485;

/// Whether compound.wgsl may run by `words`.
pub(super) fn may_run([.., sigma, inverts, reach]: &[u32; COMPOUND_WORDS]) -> bool {
    (1..=WIDEST).contains(sigma) && *inverts <= 1 && *reach < 1 << 20
}

/// The level a Gaussian of `sigma` is laid over, the picture itself at none:
/// compound.wgsl's `compound_asks`.
fn level_of(sigma: u32) -> u32 {
    let halved = sigma.max(1 << 16).ilog2() - 16;
    let over = sigma >> (halved + 1);
    let all = ((over * over) >> 2) + (THIRD >> (2 * halved));
    halved + u32::from(all >= 11 * THIRD)
}

/// The pixels it reads to put `put`.
///
/// ↩️Worked out here, to the last texel of its last level, till 2026-12-29,
/// while the app said a Gaussian's three sigmas: a pixel that far off and
/// farther still changed one by a level, now and then, and a picture laid a
/// part at a time was not the one laid whole.
pub(super) fn reads(words: &[u32; COMPOUND_WORDS], [left, top, right, bottom]: [i32; 4]) -> [i32; 4] {
    let reach = words[6] as i32;
    [left - reach, top - reach, right + reach, bottom + reach]
}

/// Where a level lies among them all: its first texel, how many it has across
/// and down, and where its words begin.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
struct Level {
    first: [i32; 2],
    size: [u32; 2],
    base: u32,
}

impl Level {
    /// Two words a texel.
    fn end(&self) -> u32 {
        self.base + self.size[0] * self.size[1] * 2
    }

    /// As compound.wgsl's `at` has it.
    fn words(&self) -> [u32; 4] {
        [self.first[0] as u32, self.first[1] as u32, self.size[0] | self.size[1] << 16, self.base]
    }
}

/// The levels a blur of `sigma` over `rect` reads, their texels counted from
/// `corner`: those a pixel of it lies nearest, and as far on as it reads —
/// past which a level holds nothing, as a texel is of less than two on.
fn levels(rect: TileRect, corner: [i32; 2], sigma: u32) -> Vec<Level> {
    let [left, top, right, bottom] = rect.pixels();
    let lies = [(left - corner[0], right - corner[0]), (top - corner[1], bottom - corner[1])];
    let mut base = 0;
    let levels = (1..=level_of(sigma)).map(|halved| {
        let nearest = |at: i32| (at + (1 << halved >> 1)) >> halved;
        let lies = lies.map(|(first, end)| (nearest(first) - EACH_SIDE, nearest(end - 1) + EACH_SIDE + 1));
        let level = Level { first: lies.map(|(first, _)| first), size: lies.map(|(first, end)| (end - first) as u32), base };
        base = level.end();
        level
    });
    levels.collect()
}

/// The bytes `levels` lie in: one texel's at the least, for a buffer has some.
fn bytes_of(levels: &[Level]) -> u64 {
    u64::from(levels.last().map_or(2, Level::end)) * 4
}

/// The tiles whose bytes its levels hold over `rect`.
pub(super) fn holds(words: &[u32; COMPOUND_WORDS], rect: TileRect) -> u64 {
    bytes_of(&levels(rect, [words[0] as i32, words[1] as i32], words[4])).div_ceil(TILE_BYTES)
}

/// Its passes, compiled once: the picture or a level of it halved, and the
/// pixels laid.
pub(super) struct CompoundPass {
    half: wgpu::ComputePipeline,
    lay: wgpu::ComputePipeline,
}

impl CompoundPass {
    pub(super) fn new(engine: &Engine) -> Self {
        // Both write what they read of their workgroup's memory.
        let made = engine.side_by_side(["compound_half", "compound_lay"].map(|entry| {
            move || compile_unzeroed(engine, &ROW_TOLD_BY, include_str!("compound.wgsl"), entry)
        }));
        let [half, lay] = <[_; 2]>::try_from(made).expect("a pipeline an entry");
        Self { half, lay }
    }

    /// What is handed in over `rect` (`hands[0]`) blurred by the tiles of
    /// `row` over the same, handed on as `hands[1]` says. Submits the work;
    /// the caller waits.
    pub(super) fn run(
        &self,
        engine: &Engine,
        (tiles, rect, hands): (&wgpu::Buffer, TileRect, [Hands; 2]),
        own: &[u32; COMPOUND_WORDS],
        row: &wgpu::Buffer,
    ) -> Option<Lent> {
        let [left, top, _, _, sigma, inverts, _] = *own;
        let levels = levels(rect, [left as i32, top as i32], sigma);
        let bytes = bytes_of(&levels);
        checked(engine, tiles, (rect, hands, room(engine)), &[bytes], levels.iter().map(|level| groups_of(level.size)))?;
        let halves = engine.spares.of(engine, bytes);
        let out = engine.spares.of(engine, hands[1].bytes(rect));
        let [from, to] = hands.map(|hands| hands.held(rect));
        let words = |into: usize| {
            let mut words = vec![left, top, sigma, inverts, into as u32, 0, 0, 0];
            words.extend(levels.iter().flat_map(Level::words));
            words.resize(8 + 4 * LEVELS, 0);
            uniform(engine, &words)
        };
        let halved = levels.iter().enumerate().map(|(nth, level)| Pass {
            pipeline: &self.half,
            from,
            to,
            words: words(nth + 1),
            bound: vec![(1, tiles), (5, halves.buffer())],
            groups: groups_of(level.size),
            spends: Spends::square(25),
        });
        let mut passes: Vec<Pass> = halved.collect();
        passes.push(Pass {
            pipeline: &self.lay,
            from,
            to,
            words: words(0),
            bound: vec![(1, tiles), (2, out.buffer()), (4, row), (6, halves.buffer())],
            groups: groups_of([rect.columns, rect.rows].map(|tiles| tiles * TILE as u32)),
            // Eleven texels a way.
            spends: Spends::square(121),
        });
        submit(engine, rect, &passes, &[]);
        Some(out)
    }
}

/// The workgroups that put `size` across and down.
fn groups_of(size: [u32; 2]) -> (u32, u32) {
    (size[0].div_ceil(GROUP), size[1].div_ceil(GROUP))
}
