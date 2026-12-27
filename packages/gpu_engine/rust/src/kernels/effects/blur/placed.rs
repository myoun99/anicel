//! What lays a whole picture elsewhere — by one map, fx Offset, Mirror,
//! Corner Pin and Magnify (placed.wgsl); a row at a time, a pin no one map
//! lays (rows.wgsl); over and over, fx Motion Tile (tiled.wgsl); or bent
//! round its middle, fx Polar Coordinates (polar.wgsl) —: what the app names
//! one by, held to what its kernel's sums do (each file's head has the
//! words), and what of the picture it reads.

use crate::kernels::effects::{SOFT_WORDS, Tabled, is_a_shape, lays_by};
use crate::kernels::shared::ResampleMap;

/// The kernels; their host defines `law_word` and `table_word`. Each needs
/// shared/wide.wgsl and round.wgsl, the first shared/resample_place.wgsl too.
pub(super) const PLACED_WGSL: &str = include_str!("placed.wgsl");
pub(super) const TILED_WGSL: &str = include_str!("tiled.wgsl");
pub(super) const POLAR_WGSL: &str = include_str!("polar.wgsl");
pub(super) const ROWS_WGSL: &str = include_str!("rows.wgsl");

/// The words the app names one map by: its own, then the map's nine doubles
/// — a pixel it lays to where that is read, both corners at whole pixels, row
/// after row, each its low word first —, then how much of a pixel its lens
/// takes.
pub(crate) const PLACED_NAMED: usize = PLACED_WORDS + 2 * 9 + SOFT_WORDS;
const PLACED_WORDS: usize = 18;

/// placed.wgsl's bits, the two that say what is read past the paper one
/// number (round.wgsl's `round_far`).
const WRAPS: u32 = 1;
const PAPER: u32 = 2;
const PAST: u32 = 4;
const LENS: u32 = 8;
const NOWHERE: u32 = 16;

/// `words` as placed.wgsl runs them, and their map's and their lens's.
#[derive(Clone)]
pub(crate) struct Placed {
    pub(super) words: [u32; PLACED_WORDS],
    pub(super) table: Box<[u32; ResampleMap::WORDS + SOFT_WORDS]>,
    map: Option<ResampleMap>,
}

/// `named` as `placed.wgsl` may run it, its map told in that's integers —
/// one that lands nothing by the bit for it; `None` where it goes a way it
/// has none for, or past what the sums there hold: a paper or what it lays
/// 2^19 pixels away or farther or of no pixel, a middle 2^18, a way out
/// longer than one, a lens that is no shape of soft.wgsl's, more laid than
/// all of it, or by no blend.
pub(crate) fn placed_words(named: [u32; PLACED_NAMED]) -> Option<Placed> {
    let (words, told) = named.split_at(PLACED_WORDS);
    let (doubles, taken) = told.split_at(2 * 9);
    let mut words: [u32; PLACED_WORDS] = words.try_into().ok()?;
    let near = |at: usize| (words[at] as i32).unsigned_abs() < 1 << 28;
    let whole = words[4] < NOWHERE
        && words[4] & (WRAPS | PAPER) != WRAPS | PAPER
        && words[4] & (PAST | LENS) != PAST | LENS
        && holds(rect(&words, 0))
        && holds(rect(&words, 5))
        && [9, 10].into_iter().all(near)
        && words[11..13].iter().all(|&way| (way as i32).unsigned_abs() <= 1 << 16)
        && is_a_shape(taken, words[13], words[14])
        && words[15] < 2
        && words[16] <= 65535
        && lays_by(words[17]);
    if !whole {
        return None;
    }
    let entry = |at: usize| f64::from_bits(pair(doubles, 2 * at));
    let [left, top, right, bottom] = rect(&words, 5);
    let map = ResampleMap::facing(std::array::from_fn(entry), (right - left) as u32, (bottom - top) as u32);
    if map.is_none() {
        words[4] |= NOWHERE;
    }
    let map_words = map.map_or([0; ResampleMap::WORDS], |map| map.words());
    let table = [&map_words[..], taken].concat().try_into().ok()?;
    Some(Placed { words, table: Box::new(table), map })
}

impl Placed {
    /// What it reads to put `put`: what the map lands on as much of that as
    /// it lays, no more than the paper where it reads that alone — all of
    /// that where what lies past it comes from its other side —, and the
    /// pixels themselves where some stay as they were.
    pub(super) fn reads(&self, put: [i32; 4]) -> [i32; 4] {
        let how = self.words[4];
        let paper = paper_of(&self.words);
        let lays = rect(&self.words, 5);
        let laid = meets(put, lays);
        let (Some(map), true) = (self.map, some(laid)) else { return put };
        let [left, top, ..] = lays;
        let own = [laid[0] - left, laid[1] - top, laid[2] - left, laid[3] - top].map(i64::from);
        let Some(landed) = map.taps_read(own) else { return paper };
        let landed = landed.map(|side| side.clamp(-(1 << 30), 1 << 30) as i32);
        let read = match how & (WRAPS | PAPER) {
            0 => landed,
            WRAPS if meets(landed, paper) != landed => paper,
            _ => meets(landed, paper),
        };
        match (some(read), how & (PAST | LENS) != 0) {
            (false, _) => put,
            (true, false) => read,
            (true, true) => [
                put[0].min(read[0]),
                put[1].min(read[1]),
                put[2].max(read[2]),
                put[3].max(read[3]),
            ],
        }
    }
}

/// The words of one wall of tiles.
pub(crate) const TILED_WORDS: usize = 19;

/// `words` as `tiled.wgsl` may run them; `None` where it goes a way it has
/// none for, or past what the sums there hold: a paper 2^19 pixels away or
/// farther or of no pixel, what is laid 2^18, a pixel that covers less than
/// one, or a place on the wall 2^30 pixels off or farther, or pushed 2^29.
pub(crate) fn tiled_words(words: [u32; TILED_WORDS]) -> Option<[u32; TILED_WORDS]> {
    const HELD: u64 = 1 << 53;
    let (paper, laid) = (rect(&words, 0), rect(&words, 15));
    if words[4] >= 4 || !holds(paper) || laid.iter().any(|side| side.unsigned_abs() >= 1 << 28) {
        return None;
    }
    // How far off a pixel that is laid reads the wall, a side.
    let reach = |way: usize| {
        let covers = pair(&words, 5 + 2 * way);
        let begins = (pair(&words, 9 + 2 * way) as i64).unsigned_abs();
        let far = u64::from(laid[way].unsigned_abs().max(laid[way + 2].unsigned_abs()) >> 10) + 1;
        let far = covers.checked_mul(far).filter(|&far| covers >= 1 << 24 && far < HELD && begins < HELD)?;
        Some(begins + far)
    };
    let reaches = [reach(0)?, reach(1)?];
    // The last tile it reads there, of the side the pushed ones are counted
    // by, is pushed as often.
    let counted = words[4] as usize >> 1;
    let tile = u64::from((paper[2 + counted] - paper[counted]).unsigned_abs()) << 24;
    let pushed = (pair(&words, 13) as i64).unsigned_abs().checked_mul(reaches[counted] / tile + 2)?;
    (pushed < HELD).then_some(words)
}

/// The words of one turn and those of its table, and those the app names one
/// by: its own, then its table's.
pub(crate) const POLAR_WORDS: usize = 10;
pub(crate) const POLAR_TABLE: usize = 2 * POLAR_STEPS;
pub(crate) const POLAR_NAMED: usize = POLAR_WORDS + POLAR_TABLE;
/// How many numbers each of the two in it is.
const POLAR_STEPS: usize = 1024 + 1;

pub(crate) type Polar = Tabled<POLAR_WORDS, POLAR_TABLE>;

/// `named` as `polar.wgsl` may run it; `None` where it goes a way it has none
/// for, or past what the sums there hold: a paper or its middle 2^16 pixels
/// away or farther, one of no pixel, a pixel read past all the way to there,
/// or from 2^20 pixels off or farther, or a table that turns back.
pub(crate) fn polar_words(named: [u32; POLAR_NAMED]) -> Option<Polar> {
    const UNROLLS: u32 = 1;
    let turn = Polar::split(&named)?;
    let [_, _, _, _, how, goes, across, down, round, out] = turn.words;
    let paper = paper_of(&turn.words);
    let high = u64::from((paper[3] - paper[1]).unsigned_abs());
    let rises = |table: &[u32], most: u32| {
        table.windows(2).all(|pair| pair[0] <= pair[1]) && table[POLAR_STEPS - 1] <= most
    };
    let (turned, sines) = turn.table.split_at(POLAR_STEPS);
    let whole = how <= UNROLLS
        && holds(paper)
        && paper.iter().all(|side| side.unsigned_abs() < 1 << 16)
        && goes <= 1 << 16
        && [across, down].iter().all(|&middle| (middle as i32).unsigned_abs() < 1 << 26)
        && if how == UNROLLS { round < 1 << 30 } else { high * u64::from(out) < 1 << 36 }
        && rises(turned, 1 << 29)
        && rises(sines, 1 << 30);
    whole.then_some(turn)
}

/// The words of a picture laid a row at a time, those of a run of one before
/// where its spans' ends are read from, and how many runs a row has.
pub(crate) const ROWS_WORDS: usize = 10;
pub(crate) const RUN_HEAD: usize = 3;
pub(crate) const ROW_RUNS: usize = 2;

/// How many words a run is whose spans are halved so often.
pub(crate) fn run_words(halved: u32) -> usize {
    RUN_HEAD + 2 * ((1 << halved) + 1)
}

/// `words` as `rows.wgsl` runs them, and its table of runs: as many as what
/// it lays has rows.
#[derive(Clone)]
pub(crate) struct Rows {
    pub(super) words: [u32; ROWS_WORDS],
    pub(super) table: Vec<u32>,
}

/// `named` as `rows.wgsl` may run it: its words, then its table's; `None`
/// where that has more or fewer runs than its rows, or one is past what the
/// sums there hold: a paper or what it lays 2^19 pixels away or farther or of
/// no pixel, a pixel halved more than three times or a run more than eight, a
/// run that ends before it begins or 2^18 pixels off or farther or is twice as
/// long as its spans or longer, or one read from 2^19 pixels away or farther.
pub(crate) fn rows_words(named: &[u32]) -> Option<Rows> {
    let (words, table) = named.split_at_checked(ROWS_WORDS)?;
    let words: [u32; ROWS_WORDS] = words.try_into().ok()?;
    let lays = rect(&words, 6);
    if words[4] > 3 || words[5] > 8 || !holds(paper_of(&words)) || !holds(lays) {
        return None;
    }
    let rows = ((lays[3] - lays[1]) as usize) << words[4];
    let run = |run: &[u32]| {
        let [begins, ends] = [0, 1].map(|at| i64::from(run[at] as i32));
        begins <= ends
            && begins.abs().max(ends.abs()) < 1 << 28
            && i64::from(run[2]) * (ends - begins) < 1 << (36 + words[5])
            && run[RUN_HEAD..].iter().all(|&at| (at as i32).unsigned_abs() < 1 << 29)
    };
    let each = run_words(words[5]);
    let whole = table.len() == rows * ROW_RUNS * each && table.chunks_exact(each).all(run);
    whole.then(|| Rows { words, table: table.to_vec() })
}

/// The paper of a law whose first four words that is.
pub(super) fn paper_of(words: &[u32]) -> [i32; 4] {
    rect(words, 0)
}

/// The four words from `at` on, a rectangle's sides.
fn rect(words: &[u32], at: usize) -> [i32; 4] {
    std::array::from_fn(|side| words[at + side] as i32)
}

/// Two words, the low one first.
fn pair(words: &[u32], at: usize) -> u64 {
    u64::from(words[at]) | u64::from(words[at + 1]) << 32
}

/// Whether the kernels' sums hold a rectangle, and it a pixel.
fn holds(sides: [i32; 4]) -> bool {
    sides.into_iter().all(|side| side.unsigned_abs() < 1 << 19) && some(sides)
}

fn meets(a: [i32; 4], b: [i32; 4]) -> [i32; 4] {
    [a[0].max(b[0]), a[1].max(b[1]), a[2].min(b[2]), a[3].min(b[3])]
}

fn some([left, top, right, bottom]: [i32; 4]) -> bool {
    left < right && top < bottom
}
