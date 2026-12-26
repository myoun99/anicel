//! What of a chain runs for an ask of some of the pixels it puts
//! ([`Chained::asked`]): worked back from its last op to its first, each
//! reading round what is asked of it as far as its kernel does, so the
//! chain runs over the tiles those reads lie on and no more.
//!
//! 🚨WHY (캔버스 베이스 2026-12-23): a step of a stroke lays again the few
//! tiles its dab reached (`Screen::compose`), and the chain of the row it is
//! drawn on ran over all of the row's ink for them.
//!
//! 🚨IT PUTS THERE WHAT THE WHOLE CHAIN WOULD, TO THE BYTE: a kept picture's
//! other tiles were made of the whole, or of another part. So what its ops
//! hand each other is the whole one's to say ([`Part::whole`]: a plane where
//! a binding holds the whole's), and an op cut to the part keeps the edges
//! it reads past ([`Edge::kept`]). What it puts outside the ask is no
//! picture's: only the ask is right.

use super::{Against, Chained, Op, Put, hands_on, last_against, live};
use crate::kernels::effects::MATRIX_WORDS;
use crate::kernels::effects::blur::colour::Colour;
use crate::kernels::effects::blur::ways::{Blur, Spread};
use crate::kernels::effects::blur::{Edge, Hands, TileRect};

/// Pixels, [left, top, right, bottom): at least one.
pub(crate) type Pixels = [i32; 4];

/// The pixels `a` and `b` have in common — none where they have none.
pub(crate) fn common(a: Pixels, b: Pixels) -> Option<Pixels> {
    let both = [a[0].max(b[0]), a[1].max(b[1]), a[2].min(b[2]), a[3].min(b[3])];
    (both[0] < both[2] && both[1] < both[3]).then_some(both)
}

/// The box round `a` and `b`.
fn round(a: Pixels, b: Pixels) -> Pixels {
    [a[0].min(b[0]), a[1].min(b[1]), a[2].max(b[2]), a[3].max(b[3])]
}

/// `into` the box round it and `pixels`, where there are any.
fn add(into: &mut Option<Pixels>, pixels: Option<Pixels>) {
    *into = match (*into, pixels) {
        (Some(a), Some(b)) => Some(round(a, b)),
        (a, b) => a.or(b),
    };
}

/// A chain as an ask of some of its pixels runs it ([`Chained::asked`]).
pub(crate) struct Part<'a> {
    /// Its ops that run ([`live`]) cut to the tiles they run over, its `rect`.
    pub(crate) chained: Chained<'a>,
    /// The rectangle the whole chain runs over: what says how its ops hand
    /// each other their pixels (`Chain::run`).
    pub(crate) whole: TileRect,
    /// What of what the chain is handed it reads: what is asked of the row
    /// or the buffer it runs on. None where it reads none of it.
    pub(crate) reads: Option<Pixels>,
}

impl<'a> Chained<'a> {
    /// What of it runs to put the pixels `asked` of it: none where it puts
    /// none of them, and so none of it is to run.
    ///
    /// Whole, whatever part is asked: one its hold `keeps` — what it keeps is
    /// laid for asks to come —, and one with an op whose tiles are the whole
    /// rectangle's ([`Op::runs_whole`]). One that keeps what it reads for a
    /// step run apart runs though nothing of it is asked: the host waits for
    /// what it reads ([`Op::Read`]). One its hold does not keep runs as if
    /// none were named.
    pub(crate) fn asked(&self, asked: Option<Pixels>, keeps: bool) -> Option<Part<'a>> {
        let (ops, whole) = (live(&self.ops), self.rect.pixels());
        let waited = ops.iter().any(|op| matches!(op, Op::Read { .. }));
        let held = self.held.filter(|_| keeps);
        let in_part = held.is_none() && !ops.iter().any(Op::runs_whole);
        let asked = match asked.and_then(|asked| common(asked, whole)) {
            None if !waited => return None,
            Some(asked) if in_part => asked,
            _ => whole,
        };
        let needs = needs(ops, asked, whole);
        let rect = self.rect.lain_on(needs.iter().flatten().copied().fold(asked, round));
        let ops = if asked == whole {
            ops.to_vec()
        } else {
            let run = rect.pixels();
            ops.iter().zip(&needs[1..]).map(|(op, &puts)| op.cut(puts, run)).collect()
        };
        Some(Part { chained: Chained { ops, rect, held }, whole: self.rect, reads: needs[0] })
    }

    /// The tiles the buffers it runs by take at once, at most: what it runs
    /// on and what it puts among them ([`at_once`]) — and a median's passes'
    /// own, which go by a block of its size (`Median::holds`).
    pub(crate) fn holds(&self) -> u64 {
        let ops = live(&self.ops);
        // ⚠️Not among what its tiles take: it does not grow with them.
        let blocks = ops.iter().map(|op| match op {
            Op::Median(median) => median.holds(self.rect),
            Op::Told { told, .. } => told.holds(self.rect),
            _ => 0,
        });
        self.rect.tiles() * at_once(ops) + blocks.max().unwrap_or(0)
    }
}

/// How many tiles' bytes a chain of `ops` holds at once, at most, for each
/// tile it runs over (`Chain::run`): the tiles it was handed; what an op
/// takes of the one before it and what it puts — a plane twice a tile's —,
/// with what an op before was handed that one yet to run lays against; and
/// what the op that goes by the most between the two does. ⛔Not the most of
/// any one op's: what one lets go of is a spare of a size of its own, and
/// serves the next only where it is as large. ⚠️Not what is handed to it
/// beside its tiles, a map's.
fn at_once(ops: &[Op]) -> u64 {
    let tiles = |hands: &Hands| if *hands == Hands::Plane { 2 } else { 1 };
    let puts = hands_on(ops, true);
    let takes = |at: usize| at.checked_sub(1).map_or(0, |before| tiles(&puts[before]));
    let held = |at: usize| (1..at).filter(|&of| last_against(ops, of) >= Some(at)).map(takes).sum::<u64>();
    let handed = (0..ops.len()).map(|at| takes(at) + tiles(&puts[at]) + held(at)).max();
    let between = ops.iter().map(Op::between).max();
    1 + handed.unwrap_or(0) + between.unwrap_or(0)
}

/// What of what each of `ops` is handed is read for the pixels `asked` of
/// what the last puts, and then those — none where none is —, each within
/// the chain's own pixels, `whole`: past them it is handed nothing.
fn needs(ops: &[Op], asked: Pixels, whole: Pixels) -> Vec<Option<Pixels>> {
    let mut needs = vec![None; ops.len()];
    needs.push(Some(asked));
    for (at, op) in ops.iter().enumerate().rev() {
        let Some(puts) = needs[at + 1] else {
            continue;
        };
        add(&mut needs[at], op.reads(puts, whole).and_then(|reads| common(reads, whole)));
        // What it lays that against: handed to an op before it, or the chain.
        let handed = op.against().and_then(|against| match against {
            Against::Back(back) => at.checked_sub(back),
            Against::Head => Some(0),
        });
        if let Some(handed) = handed {
            add(&mut needs[handed], Some(puts));
        }
    }
    needs
}

impl<'a> Op<'a> {
    /// Whether it takes tiles laid over the whole of its chain's rectangle,
    /// or keeps them for a step run apart over it: such a chain runs whole.
    fn runs_whole(&self) -> bool {
        match self {
            Op::Lens { .. } | Op::Read { .. } | Op::Held | Op::Put(Put::Made { .. }) => true,
            Op::Told { row: by, .. } | Op::Mix { by, .. } => by.is_some_and(|by| by.is_laid()),
            Op::Colour(_)
            | Op::Laid { .. }
            | Op::Keys(_)
            | Op::Gaussian(_)
            | Op::Boxes(_)
            | Op::Extremes(_)
            | Op::Mosaic(_)
            | Op::Median(_)
            | Op::Line { .. }
            | Op::Put(Put::Landed(_)) => false,
        }
    }

    /// The tiles' bytes its kernel holds between its passes for each tile
    /// it puts: a plane its next pass reads, two in turn where it goes three
    /// times or more (`effects::blur`'s `run`) — of a lens blur the sums of
    /// its rows, two words a channel.
    fn between(&self) -> u64 {
        let planes = |passes: usize| 2 * passes.saturating_sub(1).min(2) as u64;
        match self {
            Op::Gaussian(blur) => planes(blur.reads().0.len()),
            Op::Boxes(blur) => planes(blur.reads().0.len()),
            Op::Extremes(blur) => planes(blur.reads().0.len()),
            Op::Line { passes, .. } => planes(passes.len()),
            Op::Mosaic(_) => planes(4),
            Op::Lens { .. } => 8,
            // A median's go by a block of its size: [`Chained::holds`].
            Op::Colour(_) | Op::Told { .. } | Op::Laid { .. } | Op::Keys(_) | Op::Median(_) => 0,
            Op::Read { .. } | Op::Put(_) | Op::Held | Op::Mix { .. } => 0,
        }
    }

    /// What of what the op before it put it reads to put `puts` — none
    /// where it reads none of it. One that runs whole is asked for the
    /// `whole` alone.
    fn reads(&self, puts: Pixels, whole: Pixels) -> Option<Pixels> {
        match self {
            Op::Laid { lays, .. } => Some(lays.reads(puts)),
            Op::Mix { .. } | Op::Keys(_) => Some(puts),
            Op::Colour(colour) => Some(colour.reads(puts)),
            Op::Told { told, .. } => Some(told.reads(puts)),
            Op::Gaussian(blur) => blurred_from(blur, puts),
            Op::Boxes(blur) => blurred_from(blur, puts),
            Op::Extremes(blur) => blurred_from(blur, puts),
            Op::Mosaic(mosaic) => Some(mosaic.reads(puts)),
            Op::Median(median) => Some(median.reads(puts)),
            Op::Line { plate, edge, passes } => {
                let mut put = common(puts, *plate);
                let mut reads = put;
                for pass in passes.iter().rev() {
                    put = put.and_then(|put| {
                        let [across, down] = pass.spans(put);
                        kept(*edge, across, down, *plate)
                    });
                    add(&mut reads, put);
                }
                reads
            }
            Op::Put(_) => None,
            Op::Lens { .. } | Op::Read { .. } | Op::Held => Some(whole),
        }
    }

    /// It run over the tiles of the pixels `run` alone, to put `puts` of
    /// them: what it reads and puts cut to those — nothing put where it puts
    /// none of them.
    fn cut(&self, puts: Option<Pixels>, run: Pixels) -> Op<'a> {
        match self {
            Op::Gaussian(blur) => cut_to(blur, puts, run).map_or(NOTHING, Op::Gaussian),
            Op::Boxes(blur) => cut_to(blur, puts, run).map_or(NOTHING, Op::Boxes),
            Op::Extremes(blur) => cut_to(blur, puts, run).map_or(NOTHING, Op::Extremes),
            Op::Line { plate, edge, passes } => match common(*plate, run) {
                Some(plate) => Op::Line { plate, edge: *edge, passes: passes.clone() },
                None => NOTHING,
            },
            _ => self.clone(),
        }
    }
}

/// Puts nothing, whatever it is handed: a blur cut to a part it puts none
/// of.
const NOTHING: Op<'static> = Op::Colour(Colour::Matrix([0; MATRIX_WORDS]));

/// `blur` over the tiles of the pixels `run` alone, to put `puts` of them —
/// none where it puts none.
fn cut_to<W: Spread>(blur: &Blur<W>, puts: Option<Pixels>, run: Pixels) -> Option<Blur<W>> {
    let puts = common(blur.puts, puts?)?;
    let picture = common(blur.picture, run)?;
    Some(Blur { puts, picture, ..*blur })
}

/// What of its picture `blur` reads to put `puts`: round what it puts of
/// them, as far as each way reaches.
fn blurred_from<W: Spread>(blur: &Blur<W>, puts: Pixels) -> Option<Pixels> {
    let [left, top, right, bottom] = common(puts, blur.puts)?;
    let [x, y] = blur.reaches().map(|reach| reach as i32);
    kept(blur.edge, [left - x, right + x], [top - y, bottom + y], blur.picture)
}

/// The pixels of `paper` a cut of it holds for reads of the columns
/// `across` and the rows `down` ([`Edge::kept`]) — none where they take
/// none of it.
fn kept(edge: Edge, across: [i32; 2], down: [i32; 2], paper: Pixels) -> Option<Pixels> {
    let [left, right] = edge.kept(across, [paper[0], paper[2]]);
    let [top, bottom] = edge.kept(down, [paper[1], paper[3]]);
    (left < right && top < bottom).then_some([left, top, right, bottom])
}
