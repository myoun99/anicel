//! A camera lens blur by its spectrum (spectrum.wgsl): what the gather puts,
//! to the byte, at a cost no radius changes.
//!
//! 🚨WHY (card a-lens-costs-the-same-at-any-radius, 2026-12-31): the gather
//! reads a row of the iris for every pixel within the radius. 🔬A new
//! project's canvas on the Galaxy Tab S11 Ultra, each pixel's rows read by
//! half already: 512 ms at a radius of 50 and 1344 at 150, where this took
//! 330 and 325; on an RTX 4080 7.1 and 16.2 against 5.6 and 5.8.
//!
//! What a circle puts is cut into blocks ([`Blocks`]), each turned into its
//! spectrum with the iris's reach past what it puts, a channel at a time:
//! its rows, then its columns — multiplied by the iris's and turned back
//! while they are in hand —, then its rows back, divided by what the iris
//! covers. A small radius is gathered yet: which of the two a circle goes by
//! is reckoned in one coin, a device's charges ([`Turning::charges`]).

#[cfg(test)]
#[path = "spectrum_tests.rs"]
mod tests;

use super::*;
use crate::kernels::shared::{passes_on_the_plan, pipeline_unzeroed, range};

/// A block's points across or down, the least first: spectrum.wgsl's LINE.
const SIDES: [u32; 3] = [512, 1024, 2048];
/// The order of the root the lines are turned by: spectrum.wgsl's ROOTS.
const ROOTS: u32 = 2048;
/// The points of a line an invocation turns.
const EACH: u32 = 8;
/// The words of spectrum.wgsl's `Spectrum`.
const SPECTRUM_WORDS: usize = 28;
/// A point's bytes: a number of two words.
const POINT_BYTES: u64 = 8;
/// The prime its numbers are counted by.
const PRIME: u128 = 0xffff_ffff_0000_0001;

/// What a point costs in the charges a device's [`Pace`] is measured in, in
/// a block's rows, its columns and its rows back.
///
/// 🔬Release, blocks of 2048, by each device's own clock against its rows of
/// the gather ([`ROW_CHARGES`]), 2026-12-31: 2800 · 9300 · 2400 on an RTX
/// 4080, 1750 · 7100 · 900 on the Galaxy Tab S11 Ultra. The most of them: a
/// chunk is but smaller, and a circle near where the two ways cost alike is
/// gathered — the same bytes.
const POINT_CHARGES: [u32; 3] = [2800, 9300, 2400];
/// What a pixel costs as the means are stored.
const STORED_CHARGES: u32 = 3000;
/// What a pixel's sums cost, in rows of the gather ([`ROW_CHARGES`]): 15 on
/// the Galaxy Tab, 28 on the RTX 4080, as above.
const SUMS_ROWS: u32 = 20;

fn power(base: u128, mut exponent: u128) -> u128 {
    let (mut base, mut out) = (base, 1u128);
    while exponent > 0 {
        if exponent & 1 == 1 {
            out = out * base % PRIME;
        }
        base = base * base % PRIME;
        exponent >>= 1;
    }
    out
}

/// The powers of a root of one of the order [`ROOTS`], two words each: the
/// one whose 32nd power is 8, so that a step of 64 is turned by shifts.
fn roots() -> Vec<u32> {
    let any = power(7, (PRIME - 1) / u128::from(ROOTS));
    let root = (1..ROOTS).step_by(2).map(|k| power(any, u128::from(k))).find(|&root| power(root, u128::from(ROOTS / 64)) == 8);
    let root = root.expect("8 is a root of one of the order 64");
    (0..ROOTS)
        .flat_map(|k| {
            let word = power(root, u128::from(k)) as u64;
            [word as u32, (word >> 32) as u32]
        })
        .collect()
}

/// What of a circle a dispatch works out: a pass over lines of a block — the
/// iris's or the picture's —, or the means as they are stored.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Pass {
    IrisRows,
    IrisColumns,
    Rows,
    Columns,
    Means,
    Stored,
}

/// The passes over lines of `SIDES`' own lengths.
const LINED: [(Pass, &str); 5] = [
    (Pass::IrisRows, "spectrum_iris_rows"),
    (Pass::IrisColumns, "spectrum_iris_columns"),
    (Pass::Rows, "spectrum_rows"),
    (Pass::Columns, "spectrum_columns"),
    (Pass::Means, "spectrum_means"),
];

impl Pass {
    /// Which side of a block's its lines are as long as.
    fn along(self) -> usize {
        usize::from(matches!(self, Pass::IrisColumns | Pass::Columns))
    }

    /// What a point of a line costs ([`POINT_CHARGES`]).
    fn charges(self) -> u32 {
        match self {
            Pass::IrisRows | Pass::Rows => POINT_CHARGES[0],
            Pass::IrisColumns | Pass::Columns => POINT_CHARGES[1],
            Pass::Means => POINT_CHARGES[2],
            Pass::Stored => STORED_CHARGES,
        }
    }
}

/// The kernels of spectrum.wgsl, compiled once: each pass over lines at each
/// of [`SIDES`], and the roots they are turned by.
#[derive(Clone)]
pub(super) struct Spectrum {
    lined: Vec<[wgpu::ComputePipeline; 3]>,
    stored: wgpu::ComputePipeline,
    roots: wgpu::Buffer,
}

impl Spectrum {
    pub(super) fn new(engine: &Engine) -> Self {
        let more = [WIDE_WGSL, LUMA_WGSL, PREMULTIPLY_WGSL, include_str!("light.wgsl")];
        let own = concat!(include_str!("lit.wgsl"), include_str!("spectrum.wgsl"));
        let made = |entry, side: u32| {
            pipeline_unzeroed(engine, &super::super::sources(&more, own), entry, &[("LINE", f64::from(side))])
        };
        Self {
            lined: LINED.iter().map(|&(_, entry)| SIDES.map(|side| made(entry, side))).collect(),
            stored: made("spectrum_stored", ROOTS),
            roots: words_buffer(engine, "spectrum roots", &roots(), wgpu::BufferUsages::STORAGE),
        }
    }

    fn pipeline(&self, pass: Pass, sides: [u32; 2]) -> &wgpu::ComputePipeline {
        let Some(at) = LINED.iter().position(|&(lined, _)| lined == pass) else {
            return &self.stored;
        };
        let side = sides[pass.along()];
        let of = SIDES.iter().position(|&known| known == side).expect("a side of a block's");
        &self.lined[at][of]
    }
}

/// A block of a circle's: the pixel its first point is, and which of its
/// pixels it puts, [left, top, right, bottom).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
struct Block {
    first: [i32; 2],
    puts: [i32; 4],
}

/// What a circle puts cut into blocks, those of the same sides together: the
/// iris is turned once for each.
#[derive(Clone, Debug, PartialEq, Eq)]
struct Blocks(Vec<([u32; 2], Vec<Block>)>);

impl Blocks {
    /// Those that put `put` by the irises of so many `colours` that read
    /// `far` pixels past a pixel, the fewest points of every way they are cut
    /// ([`cuts`]) — none where no block is as large as the iris.
    fn over(put: [i32; 4], far: i32, colours: u32) -> Option<Self> {
        let across = cuts([put[0], put[2]], far);
        let down = cuts([put[1], put[3]], far);
        let ways = across.iter().flat_map(|across| down.iter().map(move |down| Self::laid(across, down, far)));
        ways.min_by_key(|blocks| blocks.points(4, colours.into()))
    }

    fn laid(across: &[Cut], down: &[Cut], far: i32) -> Self {
        let mut shapes: Vec<([u32; 2], Vec<Block>)> = Vec::new();
        for &([top, bottom], high) in down {
            for &([left, right], wide) in across {
                let block = Block { first: [left - far, top - far], puts: [left, top, right, bottom] };
                match shapes.iter_mut().find(|(sides, _)| *sides == [wide, high]) {
                    Some((_, blocks)) => blocks.push(block),
                    None => shapes.push(([wide, high], vec![block])),
                }
            }
        }
        Self(shapes)
    }

    /// The points turned of them for so many channels, and of the iris for so
    /// many colours.
    fn points(&self, channels: u64, colours: u64) -> u64 {
        let of = |(sides, blocks): &([u32; 2], Vec<Block>)| {
            u64::from(sides[0]) * u64::from(sides[1]) * (blocks.len() as u64 * channels + colours)
        };
        self.0.iter().map(of).sum()
    }
}

/// The pixels a block puts along a side of it, [first, end), and that side.
type Cut = ([i32; 2], u32);

/// The ways [first, end) is cut into blocks that read `far` past what they
/// put: by each of [`SIDES`] as often as what is left takes one, and the
/// least that takes the rest.
fn cuts([first, end]: [i32; 2], far: i32) -> Vec<Vec<Cut>> {
    let puts = |side: u32| side as i32 - 2 * far;
    let by = |&most: &u32| {
        let mut at = first;
        let mut cut = Vec::new();
        while at < end {
            let side = SIDES.into_iter().find(|&side| side == most || puts(side) >= end - at)?;
            let next = end.min(at + puts(side));
            cut.push(([at, next], side));
            at = next;
        }
        Some(cut)
    };
    SIDES.iter().filter(|&&side| puts(side) > 0).filter_map(by).collect()
}

/// A circle of a lens over a band, turned: its blocks, how many colours'
/// irises it is multiplied by, and how far it reads.
#[derive(Clone, Debug)]
pub(super) struct Turning {
    blocks: Blocks,
    put: [i32; 4],
    colours: u32,
}

/// A dispatch of a circle turned ([`Turning::turns`]): its pass, the block's
/// sides, the pixel its first point is and those it puts, the iris's colour
/// and the picture's channel, and the lines of it, the first and how many —
/// the means' workgroups across and down where they are stored.
#[derive(Clone, Copy, Debug)]
pub(super) struct Turn {
    pass: Pass,
    sides: [u32; 2],
    block: Block,
    colour: u32,
    channel: u32,
    first: u32,
    groups: (u32, u32),
}

/// What a circle's dispatches read and put: what it reads, its words for
/// that and for storing ([`held_words`]), the plane of its means, what they
/// are stored in — nothing where they are what is handed on —, its iris's
/// table and the words both ways of it share.
pub(super) struct Turned<'a> {
    pub(super) reads: &'a wgpu::Buffer,
    pub(super) held: &'a wgpu::Buffer,
    pub(super) means: &'a wgpu::Buffer,
    pub(super) stored: Option<(&'a wgpu::Buffer, &'a wgpu::Buffer)>,
    pub(super) laid: &'a IrisLaid,
    pub(super) light: [u32; 4],
    pub(super) paper: [i32; 4],
    pub(super) edge: Edge,
    pub(super) fringe: u32,
    pub(super) preserves: u32,
    /// The points of a block, and of the iris's.
    pub(super) planes: [&'a wgpu::Buffer; 2],
}

impl Turning {
    /// A circle that puts `put` for so many `colours`, reading `far` pixels
    /// past each — none where it is not to be turned: no block is as large.
    pub(super) fn of(put: [i32; 4], far: i32, colours: u32) -> Option<Self> {
        Some(Self { blocks: Blocks::over(put, far, colours)?, put, colours })
    }

    /// The bytes of the points it turns at once, and of its iris's.
    pub(super) fn bytes(&self) -> [u64; 2] {
        let points = self.blocks.0.iter().map(|(sides, _)| u64::from(sides[0]) * u64::from(sides[1]));
        [points.max().unwrap_or(0) * POINT_BYTES; 2]
    }

    /// What it costs, in the charges a gather's rows are counted in.
    pub(super) fn charges(&self) -> u64 {
        let [rows, columns, back] = POINT_CHARGES.map(u64::from);
        let (iris, picture) = (self.blocks.points(0, self.colours.into()), self.blocks.points(4, 0));
        iris * (rows + columns) + picture * (rows + columns + back) + pixels_of(self.put) * u64::from(STORED_CHARGES)
    }

    /// What gathering the same costs: `share` charges a pixel
    /// ([`gather_share`]), and its sums.
    pub(super) fn gathered(&self, share: u32) -> u64 {
        pixels_of(self.put) * u64::from(share.saturating_add(SUMS_ROWS * ROW_CHARGES))
    }

    /// Its dispatches, one after another, each of no more than `pace` takes
    /// in a chunk — and what is stored of `drawn`, where any is, last.
    pub(super) fn turns(&self, pace: Pace, drawn: Option<[i32; 4]>) -> Vec<Turn> {
        let mut turns = Vec::new();
        for (sides, blocks) in &self.blocks.0 {
            let mut lined = |pass: Pass, block: Block, colour: u32, channel: u32| {
                let threads = sides[pass.along()] / EACH;
                let most = pace.chunk(EACH * pass.charges(), threads).min(u64::from(ROOTS)) as u32;
                let lines = sides[1 - pass.along()];
                for first in (0..lines).step_by(most as usize) {
                    let groups = (most.min(lines - first), 1);
                    turns.push(Turn { pass, sides: *sides, block, colour, channel, first, groups });
                }
            };
            for colour in 0..self.colours {
                for pass in [Pass::IrisRows, Pass::IrisColumns] {
                    lined(pass, blocks[0], colour, 0);
                }
                // Which colour's circle each channel reads (gather.wgsl).
                let reads = |channel: u32| [0, 1, 2, 1][channel as usize].min(self.colours - 1);
                for channel in (0..4).filter(|&channel| reads(channel) == colour) {
                    for &block in blocks {
                        for pass in [Pass::Rows, Pass::Columns, Pass::Means] {
                            lined(pass, block, colour, channel);
                        }
                    }
                }
            }
        }
        if let Some([left, top, right, bottom]) = drawn {
            let wide = ((right - left) as u32).div_ceil(GROUP);
            let high = ((bottom - top) as u32).div_ceil(GROUP);
            let most = (pace.chunk(STORED_CHARGES, GROUP * GROUP) / u64::from(wide)).clamp(1, u64::from(high)) as u32;
            for first in (0..high).step_by(most as usize) {
                let rows = [first, high.min(first + most)].map(|row| bottom.min(top + (row * GROUP) as i32));
                let block = Block { first: [0; 2], puts: [left, rows[0], right, rows[1]] };
                let groups = (wide, most.min(high - first));
                turns.push(Turn { pass: Pass::Stored, sides: [ROOTS; 2], block, colour: 0, channel: 0, first: 0, groups });
            }
        }
        turns
    }

    /// Submits `turns` of its own ([`together`]), what `lies` under what the
    /// lens puts laid first.
    pub(super) fn submit(&self, engine: &Engine, by: &Spectrum, turned: &Turned<'_>, turns: &[Turn], lies: &[Laid<'_>]) {
        let mut words = Vec::new();
        let starts = passes_on_the_plan(engine, 0, &mut words, turns.iter().map(|turn| turn.words(turned, self.colours)));
        let words = words_buffer(engine, "lens spectrum", &words, wgpu::BufferUsages::UNIFORM);
        let passes: Vec<_> = turns
            .iter()
            .zip(starts)
            .map(|(turn, start)| {
                let start = start as u64 * 4;
                turn.encoded(by, turned, range(&words, start..start + SPECTRUM_WORDS as u64 * 4))
            })
            .collect();
        encode_laid(engine, lies, &passes);
    }
}

impl Turn {
    /// What it costs, in a device's charges.
    fn charges(&self) -> u64 {
        let (wide, high) = self.groups;
        let each = match self.pass {
            Pass::Stored => u64::from(GROUP * GROUP),
            pass => u64::from(self.sides[pass.along()]),
        };
        u64::from(wide) * u64::from(high) * each * u64::from(self.pass.charges())
    }

    /// spectrum.wgsl's `Spectrum` for it.
    fn words(&self, turned: &Turned<'_>, colours: u32) -> Vec<u32> {
        let mut own = turned.light.to_vec();
        own.extend(self.block.first.iter().chain(&self.block.puts).chain(&turned.paper).map(|&side| side as u32));
        own.extend([turned.edge.word(), turned.laid.reach, turned.laid.rows, 2 * colours]);
        own.extend([self.colour, turned.fringe, self.channel, turned.preserves]);
        own.extend(self.sides);
        own.extend([self.first, 0, 0, 0]);
        debug_assert_eq!(own.len(), SPECTRUM_WORDS);
        own
    }

    /// It encoded, its words `own`.
    fn encoded<'a>(&self, by: &'a Spectrum, turned: &Turned<'a>, own: wgpu::BindingResource<'a>) -> Encoded<'a> {
        let ([points, iris], table) = (turned.planes, &turned.laid.table);
        let roots = (7, &by.roots);
        let mut bound = match self.pass {
            Pass::IrisRows => whole(&[(5, iris), (6, table), roots]),
            Pass::IrisColumns => whole(&[(5, iris), roots]),
            Pass::Rows => whole(&[(0, turned.held), (1, turned.reads), (4, points), roots]),
            Pass::Columns => whole(&[(4, points), (5, iris), roots]),
            Pass::Means => whole(&[(0, turned.held), (2, turned.means), (4, points), (6, table), roots]),
            Pass::Stored => {
                let (held, out) = turned.stored.expect("what the means are stored in");
                whole(&[(0, held), (1, turned.means), (2, out)])
            }
        };
        bound.push(wgpu::BindGroupEntry { binding: 3, resource: own });
        Encoded { pipeline: by.pipeline(self.pass, self.sides), bound, groups: flat(self.groups) }
    }
}

/// `turns` as they go together: as many, one after another, as a chunk's
/// budget holds at `pace`, one at least.
pub(super) fn together(turns: &[Turn], pace: Pace) -> Vec<std::ops::Range<usize>> {
    let budget = CHUNK_BUDGET.as_secs_f64();
    let mut out: Vec<std::ops::Range<usize>> = Vec::new();
    let mut taken = 0.0;
    for (at, turn) in turns.iter().enumerate() {
        let takes = turn.charges() as f64 * pace.pixel();
        match out.last_mut() {
            Some(last) if taken + takes <= budget => last.end = at + 1,
            _ => {
                out.push(at..at + 1);
                taken = 0.0;
            }
        }
        taken += takes;
    }
    out
}

fn pixels_of([left, top, right, bottom]: [i32; 4]) -> u64 {
    (right - left) as u64 * (bottom - top) as u64
}
