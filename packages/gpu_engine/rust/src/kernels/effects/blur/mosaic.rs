//! fx Mosaic: the paper cut into blocks alike, each one colour, and laid
//! back. A block is as many pixels as the paper holds of it, whole or
//! not, so mosaic.wgsl tells both by one length: four passes, the pixels
//! into blocks across and then down, and back the same ways.
//!
//! ↩️Till 2026-12-26 it was 「AE's」: what of it was measured there is told in
//! mosaic.wgsl.

#[cfg(test)]
#[path = "mosaic_tests.rs"]
mod tests;

use super::{Dispatch, GROUP, Hands, Held, Spends, TileRect, bands, compile, run};
use crate::device::Engine;
use crate::fail;
use crate::kernels::composite::Lent;
use crate::kernels::shared::room;

/// The most blocks a way, AE's own, and the longest paper: 65535 under each
/// of its pixels is what a u32 holds (mosaic.wgsl).
const MOST_BLOCKS: u32 = 4000;
const LONGEST: i32 = 65536;
/// How far from the paper a pixel's own units, [`MOST_BLOCKS`] of them each,
/// are counted: an i32's.
const FARTHEST: i32 = 1 << 18;

/// The mosaic as a chain runs it: how many blocks lie across and down the
/// `paper` — [left, top, right, bottom) —, and whether each is the pixel its
/// middle lies in `alone`, no mean.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(crate) struct Mosaic {
    pub(crate) paper: [i32; 4],
    pub(crate) blocks: [u32; 2],
    pub(crate) alone: bool,
}

/// The paper along one way: its first pixel, how many it is, and how many
/// blocks.
#[derive(Clone, Copy)]
struct Along {
    first: i32,
    pixels: i32,
    blocks: i32,
}

impl Along {
    /// The blocks `span` — pixels, [first, end) — touches.
    fn blocks_of(self, [first, end]: [i32; 2]) -> [i32; 2] {
        touched([first - self.first, end - self.first], self.blocks, self.pixels)
    }

    /// The pixels `blocks` touch.
    fn pixels_of(self, blocks: [i32; 2]) -> [i32; 2] {
        touched(blocks, self.pixels, self.blocks).map(|at| at + self.first)
    }
}

/// The cells, `theirs` long each, that the cells `span` touch, `mine` long.
fn touched([first, end]: [i32; 2], mine: i32, theirs: i32) -> [i32; 2] {
    [(first * mine).div_euclid(theirs), (end * mine - 1).div_euclid(theirs) + 1]
}

impl Mosaic {
    /// The paper across, then down.
    fn ways(&self) -> [Along; 2] {
        let [left, top, right, bottom] = self.paper;
        let [across, down] = self.blocks.map(|blocks| blocks as i32);
        [
            Along { first: left, pixels: right - left, blocks: across },
            Along { first: top, pixels: bottom - top, blocks: down },
        ]
    }

    /// The pixels it reads to put `puts`: of every block they lie in.
    pub(crate) fn reads(&self, [left, top, right, bottom]: [i32; 4]) -> [i32; 4] {
        let [across, down] = self.ways();
        let [x0, x1] = across.pixels_of(across.blocks_of([left, right]));
        let [y0, y1] = down.pixels_of(down.blocks_of([top, bottom]));
        [x0, y0, x1, y1]
    }

    /// Itself where its kernel can lay it over `rect`; none, the last error,
    /// where not.
    fn held(&self, rect: TileRect) -> Option<()> {
        if self.blocks.iter().any(|blocks| !(1..=MOST_BLOCKS).contains(blocks)) {
            return fail(format!("{:?}: 1 to {MOST_BLOCKS} blocks a way", self.blocks));
        }
        let far = |[left, top, right, bottom]: [i32; 4]| {
            [left, top, right, bottom].iter().any(|side| side.abs() > FARTHEST / 2)
        };
        let [across, down] = self.ways();
        if far(self.paper) || far(rect.pixels()) || [across, down].iter().any(|way| !(1..=LONGEST).contains(&way.pixels)) {
            return fail(format!("{:?} over {rect:?}: no paper a mosaic is counted from", self.paper));
        }
        Some(())
    }

    /// Its four passes putting rows `band` of `rect`: the first reads what
    /// is handed in, the last puts what is handed out (`ends`).
    fn passes(&self, rect: TileRect, band: [i32; 2], ends: [Held; 2]) -> [Pass; 4] {
        let [across, down] = self.ways();
        let [left, _, right, _] = rect.pixels();
        let columns = across.blocks_of([left, right]);
        let rows = down.blocks_of(band);
        let read = down.pixels_of(rows);
        // Pixels into blocks — each one of them alone, or their mean —, and
        // blocks into pixels.
        let into = |way: Along| (way.pixels, way.blocks, self.alone, [way.first, 0]);
        let back = |way: Along| (way.blocks, way.pixels, false, [0, way.first]);
        [
            Pass { down: false, by: into(across), along: columns, lines: read, from: ends[0], to: plane(columns, read) },
            Pass { down: true, by: into(down), along: rows, lines: columns, from: plane(columns, read), to: plane(columns, rows) },
            Pass { down: false, by: back(across), along: [left, right], lines: rows, from: plane(columns, rows), to: plane([left, right], rows) },
            Pass { down: true, by: back(down), along: band, lines: [left, right], from: plane([left, right], rows), to: ends[1] },
        ]
    }

    /// The bytes the largest plane between its passes holds for `band`.
    fn planes(&self, rect: TileRect, band: [i32; 2]) -> u64 {
        let puts = |pass: &Pass| [pass.along, pass.lines].map(|[first, end]| (end - first) as u64);
        let passes = self.passes(rect, band, [Held::Tiles; 2]);
        passes[..3].iter().map(|pass| puts(pass).iter().product::<u64>() * 8).max().unwrap_or(0)
    }
}

/// A plane over the cells `across` and `down`.
fn plane([x0, x1]: [i32; 2], [y0, _]: [i32; 2]) -> Held {
    Held::Plane { x0, y0, width: (x1 - x0) as u32 }
}

/// One pass: along the rows or down the columns, how long a cell it puts and
/// one it reads are, whether it takes the one its middle lies in alone, and
/// the first pixel of the paper in the cells it reads and in those it puts;
/// and the cells it puts.
struct Pass {
    down: bool,
    by: (i32, i32, bool, [i32; 2]),
    along: [i32; 2],
    lines: [i32; 2],
    from: Held,
    to: Held,
}

impl Pass {
    /// mosaic.wgsl's `MosaicPass`.
    fn dispatch(self, handed: bool) -> Dispatch {
        let (mine, theirs, alone, first) = self.by;
        let cells = [self.along, self.lines].map(|[first, end]| ((end - first) as u32).div_ceil(GROUP));
        Dispatch {
            from: self.from,
            to: self.to,
            words: vec![
                u32::from(self.down),
                mine as u32,
                theirs as u32,
                u32::from(alone),
                self.along[0] as u32,
                self.along[1] as u32,
                self.lines[0] as u32,
                self.lines[1] as u32,
                first[0] as u32,
                first[1] as u32,
                u32::from(handed),
            ],
            groups: (cells[0], cells[1]),
            // Every cell it takes in that lies in one it puts, and one more
            // where the two do not meet.
            spends: Spends::square((mine / theirs) as u32 + 2),
        }
    }
}

/// The mosaic's kernel, compiled once.
pub(crate) struct Mosaics {
    pipeline: wgpu::ComputePipeline,
}

impl Mosaics {
    pub(crate) fn new(engine: &Engine) -> Self {
        Self { pipeline: compile(engine, &[], include_str!("mosaic.wgsl"), "mosaic_run") }
    }

    /// `tiles` — what is handed in over `rect`, as `hands[0]` says — as
    /// `mosaic` makes them: what it put over the same rectangle, as
    /// `hands[1]` says. Submits the work; the caller waits.
    pub(crate) fn run(
        &self,
        engine: &Engine,
        (tiles, rect, hands): (&wgpu::Buffer, TileRect, [Hands; 2]),
        mosaic: &Mosaic,
    ) -> Option<Lent> {
        self.run_in(engine, (tiles, rect, hands), mosaic, room(engine))
    }

    /// `run`, in bands whose planes a binding of `room` bytes holds
    /// ([`bands`]).
    fn run_in(
        &self,
        engine: &Engine,
        (tiles, rect, hands): (&wgpu::Buffer, TileRect, [Hands; 2]),
        mosaic: &Mosaic,
        room: u64,
    ) -> Option<Lent> {
        mosaic.held(rect)?;
        let [_, top, _, bottom] = rect.pixels();
        let Some(bands) = bands([top, bottom], |band| mosaic.planes(rect, band) <= room) else {
            let row = mosaic.planes(rect, [top, top + 1]);
            return fail(format!("a band of one row holds {row} bytes, past a binding of {room}"));
        };
        let ends = hands.map(|hand| hand.held(rect));
        let dispatches: Vec<Dispatch> = bands
            .iter()
            .flat_map(|&band| mosaic.passes(rect, band, ends).into_iter().enumerate())
            .map(|(at, pass)| pass.dispatch(at == 0))
            .collect();
        let plane = bands.iter().map(|&band| mosaic.planes(rect, band)).max().unwrap_or(0);
        run(engine, &self.pipeline, (tiles, rect, hands), (plane, room), &dispatches, (&[], None))
    }
}
