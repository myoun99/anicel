//! What of each step a walk runs before it lays a plan is asked by the
//! tiles it composites ([`parts_of`]): worked back from its last step to its
//! first, a chained row asked for what its tiles read through its pose, and
//! what lies in a buffer for what the buffer's own chain reads
//! ([`Chained::asked`]).
//!
//! ↩️Every chain ran over its whole rectangle at every walk, whatever tiles
//! the walk made — a step of a stroke's few, a page's of a frame made in
//! more than one — till 2026-12-23; a buffer closed as a row over its own
//! tiles alone was asked for what its output read ([`Step::CloseRow`]).

use super::{Nesting, Over, Plan, Step, TILE, chain_of, runs_first};
use crate::kernels::chain::Chained;
use crate::kernels::chain::part::{Part, Pixels, common};
use crate::kernels::effects::blur::TileRect;
use crate::kernels::shared::ResampleMap;

/// What of a step run first is run: its chain's part, or the tiles of a
/// buffer closed as a row that names none.
pub(super) enum Asked<'a> {
    Chain(Part<'a>),
    Tiles { rect: TileRect, reads: Pixels },
}

impl<'a> Asked<'a> {
    /// The tiles it puts.
    pub(super) fn rect(&self) -> TileRect {
        match self {
            Asked::Chain(part) => part.chained.rect,
            Asked::Tiles { rect, .. } => *rect,
        }
    }

    /// The chain it runs, if any, and the rectangle the whole of it does.
    pub(super) fn chain(&self) -> Option<(&Chained<'a>, TileRect)> {
        match self {
            Asked::Chain(part) => Some((&part.chained, part.whole)),
            Asked::Tiles { .. } => None,
        }
    }

    /// What is asked of what lies in the buffer it closes.
    fn reads(&self) -> Option<Pixels> {
        match self {
            Asked::Chain(part) => part.reads,
            Asked::Tiles { reads, .. } => Some(*reads),
        }
    }
}

/// For each step of `plan`, what of it the output `tiles` ask — none where
/// none, or where it is no step run first ([`runs_first`]).
pub(super) fn parts_of<'a>(plan: &Plan<'a>, tiles: &[(i32, i32)]) -> Vec<Option<Asked<'a>>> {
    let mut parts: Vec<Option<Asked<'a>>> = plan.steps.iter().map(|_| None).collect();
    // What is asked of each buffer open there, the output's first.
    let mut asked = vec![round(tiles)];
    for (part, step) in parts.iter_mut().zip(plan.steps).rev() {
        let nesting = step.nesting();
        if let Nesting::Opens = nesting {
            asked.pop();
            continue;
        }
        let of = asked.last().copied().flatten();
        let first = runs_first(step);
        if first {
            *part = asked_of(plan, step, of);
        }
        if let Nesting::Closes = nesting {
            asked.push(if first { part.as_ref().and_then(Asked::reads) } else { of });
        }
    }
    parts
}

/// What of `step`, run first, is asked where `of` is asked of the buffer it
/// lies in.
fn asked_of<'a>(plan: &Plan<'a>, step: &Step, of: Option<Pixels>) -> Option<Asked<'a>> {
    let posed = |whole: TileRect| match step {
        Step::Row { map, .. } | Step::CloseRow { map, .. } => read_through(map, of?, whole.pixels()),
        _ => of,
    };
    if let Step::CloseRow { over: Over::Tiles(whole), .. } = step {
        let reads = posed(*whole)?;
        return Some(Asked::Tiles { rect: whole.lain_on(reads), reads });
    }
    let chained = plan.chains.get(chain_of(step)?)?;
    chained.asked(posed(chained.rect)).map(Asked::Chain)
}

/// The box round the pixels of `tiles`; none for no tile.
fn round(tiles: &[(i32, i32)]) -> Option<Pixels> {
    let side = TILE as i32;
    let columns = tiles.iter().map(|&(column, _)| column);
    let rows = tiles.iter().map(|&(_, row)| row);
    Some([
        columns.clone().min()? * side,
        rows.clone().min()? * side,
        (columns.max()? + 1) * side,
        (rows.max()? + 1) * side,
    ])
}

/// The pixels of `whole` that `map` reads for the output's `asked` — every
/// one where it is a homography, which bounds no read; none where it reads
/// none of them.
fn read_through(map: &ResampleMap, asked: Pixels, whole: Pixels) -> Option<Pixels> {
    let [left, top, right, bottom] = asked.map(i64::from);
    let Some(reads) = map.reads(left, top, right, bottom) else {
        return Some(whole);
    };
    let near = |at: i64| at.clamp(i64::from(i32::MIN), i64::from(i32::MAX)) as i32;
    common(reads.map(near), whole)
}
