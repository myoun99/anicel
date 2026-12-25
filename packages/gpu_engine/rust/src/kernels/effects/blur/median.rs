//! fx Median: each channel of a pixel the middle one of the square about it
//! (median.wgsl has the law).
//!
//! Found two ways, to the same bits: of a square no farther than
//! [`NEAREST`] in one pass that reads all of it a few times over
//! (median_near.wgsl), and of a larger one by counts, which cost as much
//! however large it is (median.wgsl). What the second keeps between its
//! passes is held for a block of the picture's tiles at a time, a channel at
//! a time: 128 bytes a pixel and more, so it goes by its block and not by
//! its picture.

#[cfg(test)]
#[path = "median_tests.rs"]
mod tests;

use super::{Dispatch, GROUP, Hands, Spends, TileRect, checked, compile, compile_unzeroed, held_words, run, submits};
use crate::device::Engine;
use crate::fail;
use crate::kernels::composite::{Lent, TILE, TILE_BYTES, TILE_TEXELS};
use crate::kernels::plugin::Pace;
use crate::kernels::shared::{Encoded, encode, flat, room, whole, words_buffer};

/// How far a square reaches at most, AE's own: the window down a column is
/// then the 511 its nine bits hold (median.wgsl).
pub(crate) const FARTHEST: u32 = 255;
/// The farthest a square of the one pass reaches, and as far as its
/// workgroup's memory holds (median_near.wgsl's NEAR_HELD).
///
/// 🔬2048 pixels square on the Surface Pro 11, beside other work (캔버스
/// 베이스 2026-12-25, `what_a_median_costs`): in the one pass 8.5, 118 and
/// 300 ms at 1, 5 and 8 pixels of noise, 8.6, 114 and 235 of flat fields
/// and lines; by counts 840, 900 and 640, and 330, 410 and 340. At 11 the
/// counts were the quicker of the fields, at 14 of both.
const NEAREST: u32 = 8;
/// The side of its workgroup.
const NEAR_SIDE: u32 = 16;
/// The bytes of a tile's columns' windows, sixteen words a pixel at the most
/// (median_sums.wgsl).
const COLUMNS_BYTES: u64 = TILE_TEXELS * 64;
/// The most tiles' windows a block holds, its margins' among them: 64 MiB.
const MOST_TILES: u64 = 64;
/// median.wgsl's MEDIAN_FIRST: the pass that tells the sixteens apart.
const FIRST: u32 = 16;
/// The alpha's place among a pixel's channels.
const ALPHA: u32 = 3;

/// The median as a chain runs it: of the square `reach` pixels either way,
/// a pixel on the `paper` — [left, top, right, bottom) — counting none past
/// it, and whether the alpha is made as the colours are, or kept.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) struct Median {
    pub(crate) paper: [i32; 4],
    pub(crate) reach: u32,
    pub(crate) with_alpha: bool,
}

impl Median {
    /// The pixels it reads to put `puts`.
    pub(crate) fn reads(&self, [left, top, right, bottom]: [i32; 4]) -> [i32; 4] {
        let reach = self.reach as i32;
        [left - reach, top - reach, right + reach, bottom + reach]
    }

    /// The tiles read past a block on each side.
    fn margin(&self) -> u32 {
        self.reach.div_ceil(TILE as u32)
    }

    /// `rect` in blocks whose windows a binding of `room` bytes holds, as
    /// large as [`MOST_TILES`] lets them be — none where a tile's own do not
    /// fit.
    fn blocks(&self, rect: TileRect, room: u64) -> Option<Vec<TileRect>> {
        let most = (room / COLUMNS_BYTES).min(MOST_TILES) as u32;
        let columns = most.checked_sub(2 * self.margin()).filter(|&left| left > 0)?.min(rect.columns);
        let rows = (most / (columns + 2 * self.margin())).min(rect.rows);
        let cut = |along: u32, by: u32| {
            (0..along).step_by(by as usize).map(move |at| (at as i32, by.min(along - at)))
        };
        let blocks = cut(rect.rows, rows).flat_map(|(down, rows)| {
            cut(rect.columns, columns).map(move |(across, columns)| TileRect {
                x0: rect.x0 + across,
                y0: rect.y0 + down,
                columns,
                rows,
            })
        });
        Some(blocks.collect())
    }

    /// The bytes its passes hold between them over `block`: the pixels read,
    /// a plane of the columns' windows — of which there are two —, the
    /// ranks, the middles, and what the tiles ask for.
    fn scratch(&self, block: TileRect) -> [u64; 5] {
        let margins = 2 * u64::from(self.margin());
        let (wide, rows) = (u64::from(block.columns) + margins, u64::from(block.rows));
        let texels = block.tiles() * TILE_TEXELS;
        [wide * (rows + margins) * TILE_TEXELS * 8, wide * rows * COLUMNS_BYTES, texels * 4, texels * 8, block.tiles() * 4]
    }

    /// The tiles whose bytes its passes hold between them over `rect`: a
    /// block's, however many it goes in.
    pub(crate) fn holds(&self, rect: TileRect) -> u64 {
        if self.reach <= NEAREST {
            return 0;
        }
        let first = self.blocks(rect, u64::MAX).and_then(|blocks| blocks.first().copied());
        first.map_or(0, |block| {
            let [flat, columns, ranks, made, asks] = self.scratch(block);
            (flat + 2 * columns + ranks + made + asks).div_ceil(TILE_BYTES)
        })
    }

    /// The channels it makes, one after another: the alpha first where it
    /// makes that, for a pixel of none is made no colour.
    fn channels(&self) -> &'static [u32] {
        if self.with_alpha { &[ALPHA, 0, 1, 2] } else { &[0, 1, 2] }
    }

    /// median.wgsl's `Median` for a pass over `block`.
    fn words(&self, block: TileRect, (channel, high): (u32, u32)) -> [u32; 16] {
        let [x0, y0, ..] = block.pixels().map(|edge| edge as u32);
        let [left, top, right, bottom] = self.paper.map(|edge| edge as u32);
        let alpha = u32::from(self.with_alpha);
        [
            x0, y0, block.columns, block.rows, //
            self.margin(), self.reach, alpha, 0, //
            left, top, right, bottom, //
            channel, high, 0, 0,
        ]
    }

    /// What a workgroup of a pass along lines of a tile spends at most: a
    /// line of it an invocation, each of its pixels two lines of the window,
    /// and the window whole where it begins and at the paper's two edges.
    ///
    /// 🔬A pixel of one of them took the Surface some 2,500 at most, and of
    /// the one pass ([`NEAREST`]) 2,500, 34,500 and 88,000 at 1, 5 and 8 —
    /// of the times [`NEAREST`] has.
    fn spends(&self) -> Spends {
        let reads = 2 * TILE + 3 * (2 * self.reach + 1);
        Spends { threads: TILE, charges: 3000 * u64::from(TILE) + 40 * u64::from(reads) }
    }
}

/// The median's passes, compiled once.
pub(crate) struct Medians {
    near: wgpu::ComputePipeline,
    lay: wgpu::ComputePipeline,
    put: wgpu::ComputePipeline,
    counts: Summed,
    sums: Summed,
}

/// The passes that sum the squares' counts, with the windows between them
/// kept in a way (median_counts.wgsl, median_sums.wgsl).
///
/// ↩️The sums alone till 2026-12-26: a pass took as long as sixteen words a
/// pixel took to write and to read again, and a median of a canvas of 2340 ×
/// 1654 1.04 s on the Galaxy Tab S9 Ultra.
struct Summed {
    down: wgpu::ComputePipeline,
    across: wgpu::ComputePipeline,
}

/// What a block's passes hold between them: the pixels read, the columns'
/// windows — two planes, taken in turn (`plane_turns` has why) —, the ranks,
/// the middles and what the tiles ask for.
struct Scratch {
    flat: Lent,
    columns: [Lent; 2],
    ranks: Lent,
    made: Lent,
    asks: Lent,
}

impl Scratch {
    /// What `median`'s passes over `block`, or over one no larger, hold.
    fn of(engine: &Engine, median: &Median, block: TileRect) -> Self {
        let [flat, columns, ranks, made, asks] = median.scratch(block);
        let spare = |bytes: u64| engine.spares.of(engine, bytes);
        Self {
            flat: spare(flat),
            columns: [spare(columns), spare(columns)],
            ranks: spare(ranks),
            made: spare(made),
            asks: spare(asks),
        }
    }
}

impl Medians {
    pub(crate) fn new(engine: &Engine) -> Self {
        // The one pass writes what it reads of its workgroup's memory.
        type Compile = fn(&Engine, &[&str], &str, &str) -> wgpu::ComputePipeline;
        let (counts, sums) = (include_str!("median_counts.wgsl"), include_str!("median_sums.wgsl"));
        let kernels: [(Compile, &str, &str); 7] = [
            (compile_unzeroed, "", "near_run"),
            (compile, counts, "median_lay"),
            (compile, counts, "median_put"),
            (compile, counts, "median_down"),
            (compile, counts, "median_across"),
            (compile, sums, "median_down"),
            (compile, sums, "median_across"),
        ];
        let made = engine.side_by_side(kernels.map(|(compile, kept, entry)| {
            let own = if kept.is_empty() { include_str!("median_near.wgsl") } else { include_str!("median.wgsl") };
            move || compile(engine, &[include_str!("median_span.wgsl"), kept], own, entry)
        }));
        let [near, lay, put, down, across, sums_down, sums_across] =
            <[_; 7]>::try_from(made).expect("a pipeline an entry");
        let (counts, sums) = (Summed { down, across }, Summed { down: sums_down, across: sums_across });
        Self { near, lay, put, counts, sums }
    }

    /// `tiles` — what is handed in over `rect`, as `hands[0]` says — as
    /// `median` makes them: what it put over the same rectangle, as
    /// `hands[1]` says. Submits the work; the caller waits.
    pub(crate) fn run(
        &self,
        engine: &Engine,
        over: (&wgpu::Buffer, TileRect, [Hands; 2]),
        median: &Median,
    ) -> Option<Lent> {
        match median.reach {
            1..=NEAREST => self.run_near(engine, over, median),
            ..=FARTHEST if median.reach > 0 => self.run_in(engine, over, median, room(engine)),
            reach => fail(format!("a square of {reach} pixels either way: 1 to {FARTHEST}")),
        }
    }

    /// `run` in the one pass.
    fn run_near(
        &self,
        engine: &Engine,
        (tiles, rect, hands): (&wgpu::Buffer, TileRect, [Hands; 2]),
        median: &Median,
    ) -> Option<Lent> {
        let [left, top, right, bottom] = median.paper.map(|edge| edge as u32);
        let whole = 2 * median.reach + 1;
        let dispatch = Dispatch {
            from: hands[0].held(rect),
            to: hands[1].held(rect),
            words: vec![left, top, right, bottom, median.reach, u32::from(median.with_alpha), 0, 0],
            groups: (rect.columns * TILE as u32 / NEAR_SIDE, rect.rows * TILE as u32 / NEAR_SIDE),
            spends: Spends { threads: NEAR_SIDE * NEAR_SIDE, charges: 1000 + 360 * u64::from(whole * whole) },
        };
        run(engine, &self.near, (tiles, rect, hands), (0, room(engine)), &[dispatch], (&[], None))
    }

    /// `run` by counts, in blocks whose windows a binding of `room` bytes
    /// holds ([`Median::blocks`]).
    fn run_in(
        &self,
        engine: &Engine,
        (tiles, rect, hands): (&wgpu::Buffer, TileRect, [Hands; 2]),
        median: &Median,
        room: u64,
    ) -> Option<Lent> {
        checked(engine, tiles, (rect, hands, room), &[], std::iter::empty())?;
        let Some(blocks) = median.blocks(rect, room) else {
            return fail(format!("a tile's windows and its margins' are past a binding of {room}"));
        };
        // The first is as large as any.
        let scratch = Scratch::of(engine, median, blocks[0]);
        let out = engine.spares.of(engine, hands[1].bytes(rect));
        let ends = Ends { tiles, out: out.buffer(), rect, hands };
        for block in blocks {
            for passes in self.passes(engine, &ends, (median, block), &scratch) {
                submit(engine, &ends, &passes);
            }
        }
        Some(out)
    }

    /// The passes that make `block`'s pixels, those of each list in submits
    /// of their own: what one list reads last the next puts again, and within
    /// a compute pass a device was seen to let the second overtake the first
    /// (`plane_turns`).
    fn passes<'a>(
        &'a self,
        engine: &Engine,
        ends: &Ends<'a>,
        (median, block): (&Median, TileRect),
        scratch: &'a Scratch,
    ) -> Vec<Vec<Pass<'a>>> {
        let margins = 2 * median.margin();
        let Scratch { flat, columns, ranks, made, asks } = scratch;
        let [flat, ranks, made, asks] = [flat, ranks, made, asks].map(Lent::buffer);
        let words = |of: (u32, u32)| {
            words_buffer(engine, "median pass", &median.words(block, of), wgpu::BufferUsages::UNIFORM)
        };
        let summed = match ends.hands[0] {
            // Every pixel of a tile is a byte.
            Hands::Tiles => &self.counts,
            Hands::Plane => &self.sums,
        };
        let lay = Pass {
            pipeline: &self.lay,
            words: words((0, FIRST)),
            bound: vec![(1, ends.tiles), (4, flat), (8, asks)],
            groups: (block.columns + margins, block.rows + margins),
            spends: Spends { threads: TILE, charges: u64::from(TILE) * Spends::square(1).charges },
        };
        let put = Pass {
            pipeline: &self.put,
            words: words((0, FIRST)),
            bound: vec![(2, ends.out), (4, flat), (7, made)],
            groups: (block.columns * TILE as u32 / GROUP, block.rows * TILE as u32 / GROUP),
            spends: Spends::square(2),
        };
        let channel = |channel: u32| {
            let highs = std::iter::once(FIRST).chain(0..FIRST);
            let pair = highs.enumerate().flat_map(|(nth, high)| {
                let windows = columns[nth % 2].buffer();
                let down = Pass {
                    pipeline: &summed.down,
                    words: words((channel, high)),
                    bound: vec![(4, flat), (5, windows), (8, asks)],
                    groups: (block.columns + margins, block.rows),
                    spends: median.spends(),
                };
                let across = Pass {
                    pipeline: &summed.across,
                    words: words((channel, high)),
                    bound: vec![(4, flat), (5, windows), (6, ranks), (7, made), (8, asks)],
                    groups: (block.columns, block.rows),
                    spends: median.spends(),
                };
                [down, across]
            });
            pair.collect::<Vec<_>>()
        };
        let mut lists = vec![vec![lay]];
        lists.extend(median.channels().iter().map(|&of| channel(of)));
        lists.push(vec![put]);
        lists
    }
}

/// What a median reads and puts: the tiles handed in over `rect` and what it
/// hands on, as `hands` say.
struct Ends<'a> {
    tiles: &'a wgpu::Buffer,
    out: &'a wgpu::Buffer,
    rect: TileRect,
    hands: [Hands; 2],
}

/// One pass over a block: its words, what it binds beside them, its
/// workgroups and what one spends.
struct Pass<'a> {
    pipeline: &'a wgpu::ComputePipeline,
    words: wgpu::Buffer,
    bound: Vec<(u32, &'a wgpu::Buffer)>,
    groups: (u32, u32),
    spends: Spends,
}

/// Runs `passes` in turn, in as many submits as the device's pace has them.
fn submit(engine: &Engine, ends: &Ends<'_>, passes: &[Pass<'_>]) {
    let costs: Vec<_> = passes.iter().map(|pass| (pass.groups, pass.spends)).collect();
    for pieces in submits(&costs, Pace::known(engine).unwrap_or(Pace::UNTOLD)) {
        let [from, to] = ends.hands.map(|hands| hands.held(ends.rect));
        let held: Vec<wgpu::Buffer> = pieces
            .iter()
            .map(|&(_, first, _)| {
                words_buffer(engine, "median held", &held_words(from, to, ends.rect, first), wgpu::BufferUsages::UNIFORM)
            })
            .collect();
        let encoded = pieces.iter().zip(&held).map(|(&(at, _, size), held)| {
            let Pass { pipeline, words, bound, .. } = &passes[at];
            let mut all = vec![(0, held), (3, words)];
            all.extend(bound);
            Encoded { pipeline, bound: whole(&all), groups: flat(size.into()) }
        });
        encode(engine, &encoded.collect::<Vec<_>>());
    }
}
