//! fx Median: each channel of a pixel the middle one of the square about it
//! (median.wgsl has the law).
//!
//! Found three ways, to the same bits: of a square no farther than
//! [`NEAREST`] in one pass whose pixels each count a line of it at once
//! (median_near.wgsl); of one to [`LINED_REACH`] by the picture's lines,
//! which a workgroup counts for all its pixels together (median_lined.wgsl);
//! and of a larger one by counts, which cost as much however large it is
//! (median.wgsl). What the last keeps between its passes is held for a block
//! of the picture's tiles at a time, a channel at a time: 128 bytes a pixel
//! and more, so it goes by its block and not by its picture.

#[cfg(test)]
#[path = "median_tests.rs"]
mod tests;

use super::{Dispatch, GROUP, Hands, Pass, Spends, TileRect, checked, compile, compile_unzeroed, run, submit, uniform};
use crate::device::Engine;
use crate::fail;
use crate::kernels::composite::{Lent, TILE, TILE_BYTES, TILE_TEXELS};
use crate::kernels::shared::room;

/// How far a square reaches at most, AE's own: the window down a column is
/// then the 511 its nine bits hold (median.wgsl).
pub(crate) const FARTHEST: u32 = 255;
/// The side of a workgroup of the one pass (median_near.wgsl's NEAR_SIDE):
/// what its squares read is no wider than a word has bits, so a square
/// reaches as far as is left of that either way.
const NEAR_SIDE: u32 = 16;
/// The farthest a square of the one pass reaches.
///
/// 🔬2048 pixels square on the Galaxy Tab S9 Ultra (메인PC 검증 2026-12-29,
/// `what_a_median_costs`), in it and by lines, of flat fields under lines and
/// of noise: at 4 pixels 59 and 55 ms, and 60 and 128; at 8 103 and 68, and
/// 104 and 154. What is painted is flatter than the one and never as unlike
/// as the other, and to 8 no picture is much the slower in the one pass.
///
/// ↩️It went to 12 by a workgroup of a side of 8 till 2026-12-29: 208 ms at
/// 9 pixels and 269 at 12, of either, where by lines the fields take 111 and
/// 131 and the noise 247 and 286.
const NEAREST: u32 = (32 - NEAR_SIDE) / 2;
/// The side of a workgroup of the pass by lines, and the most lines its
/// squares read (median_lined.wgsl): what 16 KiB of its memory holds.
const LINED_SIDE: u32 = 16;
const LINED_LINES: u32 = 64;
/// The farthest a square of that pass reaches.
///
/// 🔬Of the same, by lines and by counts as they were till 2026-12-29: at 14
/// pixels 145 ms of the fields and 278 of the noise where those took 360 and
/// 418, and at 20 190 and 267 where they took 367 and 412.
const LINED_REACH: u32 = (LINED_LINES - LINED_SIDE) / 2;
/// Of how many things its pixels ask for a workgroup of it goes over at the
/// most, before each counts its own.
///
/// 🔬Of the same: as quick as twice as many and as none but two of the
/// fields, and of the noise the quickest at 9 and 10 pixels — 247 ms, where
/// two took 289 and eight 292 — and within a tenth of it past those.
const MOST_ASKED: u32 = 4;
/// The farthest a square reaches whose columns' windows are kept a byte a
/// count (median_counts.wgsl): a line of it is then the 255 one tells.
const BYTES_REACH: u32 = 127;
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

/// The way a median is found (the head of this file).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Way {
    Near,
    Lined,
    Counted,
}

impl Median {
    /// The way it is found over `rect`, handed in as `from` says, where a
    /// binding holds `room` bytes — a picture whose lines none holds goes by
    /// counts, in blocks. None where no way counts its square.
    fn way(&self, rect: TileRect, from: Hands, room: u64) -> Option<Way> {
        match self.reach {
            0 => None,
            ..=NEAREST => Some(Way::Near),
            ..=LINED_REACH if self.lines(rect, from)[0] <= room => Some(Way::Lined),
            ..=FARTHEST => Some(Way::Counted),
            _ => None,
        }
    }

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

    /// The bytes the pass by lines finds the picture's in over `rect`, handed
    /// in as `from` says: a bit a pixel of those that show, and one for each
    /// bit of its channels — of a plane's, sixteen.
    fn lines(&self, rect: TileRect, from: Hands) -> [u64; 2] {
        let shown = rect.tiles() * TILE_TEXELS / 8;
        let bits = if from == Hands::Tiles { 8 } else { 16 };
        [shown * bits * self.channels().len() as u64, shown]
    }

    /// The tiles whose bytes its passes hold between them over `rect`: none,
    /// all the picture's lines, or a block's counts, however many it goes in.
    pub(crate) fn holds(&self, rect: TileRect) -> u64 {
        let bytes = match self.way(rect, Hands::Plane, u64::MAX) {
            None | Some(Way::Near) => 0,
            Some(Way::Lined) => self.lines(rect, Hands::Plane).iter().sum(),
            Some(Way::Counted) => {
                let first = self.blocks(rect, u64::MAX).and_then(|blocks| blocks.first().copied());
                first.map_or(0, |block| {
                    let [flat, columns, ranks, made, asks] = self.scratch(block);
                    flat + 2 * columns + ranks + made + asks
                })
            }
        };
        bytes.div_ceil(TILE_BYTES)
    }

    /// The channels it makes, one after another.
    fn channels(&self) -> &'static [u32] {
        if self.with_alpha { &[0, 1, 2, ALPHA] } else { &[0, 1, 2] }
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
    /// the one pass 2,500, 6,000 and 10,300 at 1, 4 and 8 (2026-12-27).
    fn spends(&self) -> Spends {
        let reads = 2 * TILE + 3 * (2 * self.reach + 1);
        Spends { threads: TILE, charges: 3000 * u64::from(TILE) + 40 * u64::from(reads) }
    }
}

/// The median's passes, compiled once.
pub(crate) struct Medians {
    near: wgpu::ComputePipeline,
    lined_lay: wgpu::ComputePipeline,
    lined: wgpu::ComputePipeline,
    lay: wgpu::ComputePipeline,
    put: wgpu::ComputePipeline,
    counts: Summed,
    counts_far: Summed,
    sums: Summed,
}

/// The passes that sum the squares' counts, with the windows between them
/// kept in a way (median_counts.wgsl, median_counts_far.wgsl,
/// median_sums.wgsl).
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
        // The one pass and those by lines write what they read of their
        // workgroup's memory.
        type Compile = fn(&Engine, &[&str], &str, &str) -> wgpu::ComputePipeline;
        let (counts, sums) = (include_str!("median_counts.wgsl"), include_str!("median_sums.wgsl"));
        let counts_far = include_str!("median_counts_far.wgsl");
        let (near, far) = (include_str!("median_near.wgsl"), include_str!("median.wgsl"));
        let lined = include_str!("median_lined.wgsl");
        let kernels: [(Compile, &str, &str, &str); 11] = [
            (compile_unzeroed, "", near, "near_run"),
            (compile_unzeroed, "", lined, "lined_lay"),
            (compile_unzeroed, "", lined, "lined_run"),
            (compile, counts, far, "median_lay"),
            (compile, counts, far, "median_put"),
            (compile, counts, far, "median_down"),
            (compile, counts, far, "median_across"),
            (compile, counts_far, far, "median_down"),
            (compile, counts_far, far, "median_across"),
            (compile, sums, far, "median_down"),
            (compile, sums, far, "median_across"),
        ];
        let made = engine.side_by_side(kernels.map(|(compile, before, own, entry)| {
            move || compile(engine, &[include_str!("median_span.wgsl"), before], own, entry)
        }));
        let [near, lined_lay, lined, lay, put, summed @ ..] = <[_; 11]>::try_from(made).expect("a pipeline an entry");
        let [down, across, far_down, far_across, sums_down, sums_across] = summed;
        let summed = |down, across| Summed { down, across };
        let (counts, counts_far) = (summed(down, across), summed(far_down, far_across));
        Self { near, lined_lay, lined, lay, put, counts, counts_far, sums: summed(sums_down, sums_across) }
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
        let room = room(engine);
        match median.way(over.1, over.2[0], room) {
            Some(Way::Near) => self.run_near(engine, over, median),
            Some(Way::Lined) => self.run_lined(engine, over, median, MOST_ASKED),
            Some(Way::Counted) => self.run_in(engine, over, median, room),
            None => fail(format!("a square of {} pixels either way: 1 to {FARTHEST}", median.reach)),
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
        let dispatch = Dispatch {
            from: hands[0].held(rect),
            to: hands[1].held(rect),
            words: vec![left, top, right, bottom, median.reach, u32::from(median.with_alpha), 0, 0],
            groups: (rect.columns * TILE as u32 / NEAR_SIDE, rect.rows * TILE as u32 / NEAR_SIDE),
            spends: Spends { threads: NEAR_SIDE * NEAR_SIDE, charges: 1800 + 1200 * u64::from(median.reach) },
        };
        run(engine, &self.near, (tiles, rect, hands), (0, room(engine)), &[dispatch], (&[], None))
    }

    /// `run` by the picture's lines, a workgroup going over `most_asked` of
    /// what its pixels ask for at the most ([`MOST_ASKED`]).
    fn run_lined(
        &self,
        engine: &Engine,
        (tiles, rect, hands): (&wgpu::Buffer, TileRect, [Hands; 2]),
        median: &Median,
        most_asked: u32,
    ) -> Option<Lent> {
        let bytes = median.lines(rect, hands[0]);
        checked(engine, tiles, (rect, hands, room(engine)), &bytes, std::iter::empty())?;
        let [lines, shown, out] =
            [bytes[0], bytes[1], hands[1].bytes(rect)].map(|bytes| engine.spares.of(engine, bytes));
        let [left, top, right, bottom] = median.paper.map(|edge| edge as u32);
        let words = || uniform(engine, &[left, top, right, bottom, median.reach, u32::from(median.with_alpha), most_asked, 0]);
        let [from, to] = hands.map(|hands| hands.held(rect));
        let passes = [
            Pass {
                pipeline: &self.lined_lay,
                from,
                to,
                words: words(),
                bound: vec![(1, tiles), (4, lines.buffer()), (5, shown.buffer())],
                groups: (rect.columns, rect.rows * 4),
                spends: Spends { threads: 128, charges: 6000 },
            },
            Pass {
                pipeline: &self.lined,
                from,
                to,
                words: words(),
                bound: vec![(1, tiles), (2, out.buffer()), (4, lines.buffer()), (5, shown.buffer())],
                groups: (rect.columns * TILE as u32 / LINED_SIDE, rect.rows * TILE as u32 / LINED_SIDE),
                // Three times what the one pass is charged at 8 pixels: of the
                // times [`NEAREST`] has, the noise at 12 to that at 8.
                spends: Spends { threads: LINED_SIDE * LINED_SIDE, charges: 34_000 },
            },
        ];
        submit(engine, rect, &passes, &[]);
        Some(out)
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
                submit(engine, rect, &passes, &[]);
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
        let [from, to] = ends.hands.map(|hands| hands.held(ends.rect));
        let words = |of: (u32, u32)| uniform(engine, &median.words(block, of));
        let summed = match ends.hands[0] {
            // Every pixel of a tile is a byte.
            Hands::Tiles if median.reach <= BYTES_REACH => &self.counts,
            Hands::Tiles => &self.counts_far,
            Hands::Plane => &self.sums,
        };
        let lay = Pass {
            pipeline: &self.lay,
            from,
            to,
            words: words((0, FIRST)),
            bound: vec![(1, ends.tiles), (4, flat), (8, asks)],
            groups: (block.columns + margins, block.rows + margins),
            spends: Spends { threads: TILE, charges: u64::from(TILE) * Spends::square(1).charges },
        };
        let put = Pass {
            pipeline: &self.put,
            from,
            to,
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
                    from,
                    to,
                    words: words((channel, high)),
                    bound: vec![(4, flat), (5, windows), (8, asks)],
                    groups: (block.columns + margins, block.rows),
                    spends: median.spends(),
                };
                let across = Pass {
                    pipeline: &summed.across,
                    from,
                    to,
                    words: words((channel, high)),
                    bound: vec![(5, windows), (6, ranks), (7, made), (8, asks)],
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
