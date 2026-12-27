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

use std::cmp::Reverse;
use std::ops::Range;

use super::{Budget, Nesting, Over, Plan, Step, TILE, WHOLE, chain_of, runs_first};
use crate::fail;
use crate::kernels::blend::mode::NORMAL;
use crate::kernels::chain::{Chained, tiles_of};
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

/// The tiles the steps a run runs first hold together ([`Run::holds`]) past
/// which an output is laid in runs that hold less, where cutting it makes
/// them so ([`within`]) — and past which a hold keeps no chain, which would
/// run whole for it: 2 GiB. 🔢캔버스 베이스's (2026-12-25; no rule of the
/// user's): what a blur of ink all over a 4K paper's pasteboard takes, and a
/// fifth more.
pub(super) const TOGETHER: u64 = 1 << 15;

/// The tiles past which a run is halved where that costs next to nothing
/// ([`Run::light`]): 256 MiB.
///
/// 🚨WHAT A RUN HOLDS IS MADE ANEW FOR EVERY VALUE SET AT REST (`spares`
/// lets go of it as the hand rests), and making it costs more than running a
/// blur over it. 🔬On the Surface Pro 11, a Gaussian on 55 by 39 tiles of
/// ink, a sheet's pasteboard full, at 10 and at 60 pixels (캔버스 베이스
/// 2026-12-25): in one run 313 and 414 ms, its buffers 720 and 1008 MiB; a
/// page of the pool at a time, as till that day, 173 and 211, 391 and 592 —
/// so in one the canvas was half as quick, which 검증/서피스 saw first. In
/// runs of so much, beside the pages on a busier machine: 138 to their 135
/// and 241 to 235, on 296 and 384 MiB. Runs of twice as much took 167 and
/// 303; with the buffers kept, as in a drag, all of them alike.
pub(super) const LIGHT: u64 = 1 << 12;

/// How many times what an output asks at once its runs may ask in all: past
/// it the plan is refused, as a picture that takes many times what it is
/// worth is none to draw by (관제 2026-12-25 「들어가는 일의 양에도 천장을
/// 둔다 — 한 장에 몇 초가 걸리는 것은 나눠 돌아도 쓸 수 없다」). 🔢Four is
/// from F-747's 「가능은 해야함… 서너배 느린건 개선해야할사항」 (유저).
///
/// Each run reads what lies round its own tiles, so where a chain reads
/// nearly a page round one tile, a run more reads nearly all of it again —
/// 🔬a Wave Warp 86 tiles high over 188 by 188 of them would be cut to a
/// tile a run, 35,344 runs of a page each, hours of the GPU's.
const MOST_OVER: u64 = 4;

/// A run of an output's tiles, and what it asks of each step of the plan
/// ([`parts_of`]).
pub(super) struct Run<'a> {
    pub(super) tiles: Range<usize>,
    pub(super) parts: Vec<Option<Asked<'a>>>,
    /// The tiles the buffers of what it asks take while it is laid: what
    /// each step puts, held till the walk that lays them, and what the
    /// widest runs by besides ([`Chained::holds`]). ⛔Not a hold's: that is
    /// run whole for whichever run asks it first — in runs of its own where
    /// it holds much ([`keeps`]) —, and is the hold's from there on.
    pub(super) holds: u64,
    /// Whether it is laid once the GPU is through with those before it: they
    /// and it hold more together than runs are cut to ([`within`]).
    pub(super) waits: bool,
}

impl<'a> Run<'a> {
    /// What the output tiles `of` of `tiles` ask of `plan` ([`parts_of`]).
    fn of(plan: &Plan<'a>, tiles: &[(i32, i32)], of: Range<usize>, budget: Budget) -> Self {
        let parts = parts_of(plan, &tiles[of.clone()], budget);
        let own = |part: &&Asked| part.chain().is_none_or(|(chained, _)| chained.held.is_none());
        let own = || parts.iter().flatten().filter(own);
        let puts = own().map(|part| part.rect().tiles()).sum::<u64>();
        let besides = |part: &Asked| {
            part.chain().map_or(0, |(chained, _)| chained.holds().saturating_sub(chained.rect.tiles()))
        };
        let holds = puts + own().map(besides).max().unwrap_or(0);
        Self { tiles: of, parts, holds, waits: false }
    }

    /// Its halves, where each holds a quarter less than it.
    fn halved(&self, run: &impl Fn(Range<usize>) -> Self) -> Option<[Self; 2]> {
        let Range { start, end } = self.tiles;
        let middle = start + (end - start) / 2;
        let halves = (middle > start).then(|| [middle..end, start..middle].map(run))?;
        halves.iter().all(|half| half.holds <= self.holds - self.holds / 4).then_some(halves)
    }

    /// It in halves, and those in theirs, where one holds more than `light`
    /// tiles and its halves together ask no more than an eighth over it:
    /// what lies round a tile is read again by the next run, and far from
    /// next to nothing where a chain reads far.
    fn light(self, light: u64, run: &impl Fn(Range<usize>) -> Self) -> Vec<Self> {
        let (mut runs, mut left) = (Vec::new(), vec![self]);
        while let Some(next) = left.pop() {
            let halves = if next.holds > light { next.halved(run) } else { None };
            let both = |halves: &[Self; 2]| halves.iter().map(|half| half.holds).sum::<u64>();
            match halves.filter(|halves| both(halves) <= next.holds + next.holds / 8) {
                Some(halves) => left.extend(halves),
                None => runs.push(next),
            }
        }
        runs
    }

    /// The first step it runs over more than `most` tiles, and over how many.
    fn past(&self, most: usize) -> Option<(usize, u64)> {
        let count = |part: &Option<Asked>| part.as_ref().map_or(0, |part| part.rect().tiles());
        self.parts.iter().map(count).enumerate().find(|&(_, count)| count > most as u64)
    }
}

/// The output `tiles` in as few runs as halving them makes, no step of
/// `plan` run for one over more than the `budget.chained` tiles it is run
/// over at once — a page's —, and none holding more than `budget.together`
/// where its halves would each hold a quarter less. Fails, before any is
/// run, where a tile alone asks more of a step, or where the runs ask
/// [`MOST_OVER`] times what all of it at once does. Those left holding more
/// than `budget.light` are cut on where that costs next to nothing
/// ([`Run::light`]) — ⛔never what refuses a plan.
///
/// 🚨THE ONE THAT HOLDS THE MOST FIRST: what it lets go of serves each after
/// it, where a run that held more than the one before found none that does
/// and made its own beside them. 🔬Ink all over 188 by 188 tiles under a
/// Wave Warp of 3000 at 45°, laid 512 tiles a run as they lie, held nine
/// sizes of two buffers each, 8 GiB — and the Surface's device went for
/// want of memory (검증/서피스 2026-12-25, card a-tall-wave-warp-is-refused-
/// by-the-engine-and-blanks-the-canvas).
///
/// 🚨THE QUEUE HOLDS NO MORE THAN `budget.together` OF THEM: a run that would
/// be past it waits for those handed over before ([`Run::waits`]), the
/// buffers a run lets go of being the device's till the GPU is done with
/// them. ↩️All handed over at once till they stood in the queue sixty deep
/// with their buffers, and that device went. ⛔Not a wait a run: 🔬a wait
/// between two took the GPU 10 to 20 ms of standing idle (캔버스 베이스
/// 2026-12-25, a Gaussian of 60 on 55 by 39 tiles in four runs).
pub(super) fn within<'a>(
    plan: &Plan<'a>,
    tiles: &[(i32, i32)],
    budget: Budget,
) -> Option<Vec<Run<'a>>> {
    let Budget { chained: most, together, light, .. } = budget;
    let run = |of: Range<usize>| Run::of(plan, tiles, of, budget);
    let whole = run(0..tiles.len());
    let at_once = whole.holds;
    let (mut runs, mut left, mut in_all) = (Vec::new(), vec![whole], 0);
    while let Some(next) = left.pop() {
        let past = next.past(most);
        if let (Some((step, count)), 0..2) = (past, next.tiles.len()) {
            return fail(format!("step {step} runs on {count} tiles; a page holds {most}"));
        }
        if past.is_some() {
            let Range { start, end } = next.tiles;
            let middle = start + (end - start) / 2;
            left.extend([middle..end, start..middle].map(run));
            continue;
        }
        if let Some(halves) = if next.holds > together { next.halved(&run) } else { None } {
            left.extend(halves);
            continue;
        }
        in_all += next.holds;
        if in_all > MOST_OVER * at_once {
            let (over, many) = (MOST_OVER, at_once);
            return fail(format!("its runs ask over {over} times the {many} tiles all at once do; a page holds {most}"));
        }
        runs.extend(next.light(light, &run));
    }
    runs.sort_by_key(|run| Reverse(run.holds));
    let mut queued = 0;
    for run in &mut runs {
        run.waits = queued > 0 && queued + run.holds > together;
        queued = if run.waits { run.holds } else { queued + run.holds };
    }
    Some(runs)
}

/// `tiles`, each lying where `at` says, in the order whose halves
/// ([`within`]) ask least: the first half of them is one side of the middle
/// of the longer way they lie, and so of each half in turn. In rows, as an
/// output's come, a half is as wide as the whole, and once it is one row
/// each half more reads as many rows round it again — 🔬188 by 188 tiles
/// that read four round them, on a page of 2048, ran 9.4 times what they
/// ask, and so cut 1.6.
pub(super) fn in_halves<T>(tiles: &mut [T], at: impl Fn(&T) -> (i32, i32) + Copy) {
    let spans = |way: fn((i32, i32)) -> i32| {
        let along = tiles.iter().map(|tile| way(at(tile)));
        along.clone().max().zip(along.min()).map_or(0, |(last, first)| last - first)
    };
    let wide = spans(|(column, _)| column) >= spans(|(_, row)| row);
    let middle = tiles.len() / 2;
    if middle == 0 {
        return;
    }
    tiles.select_nth_unstable_by_key(middle, |tile| {
        let (column, row) = at(tile);
        if wide { (column, row) } else { (row, column) }
    });
    let (first, last) = tiles.split_at_mut(middle);
    in_halves(first, at);
    in_halves(last, at);
}

/// For each step of `plan`, what of it the output `tiles` ask — none where
/// none, or where it is no step run first ([`runs_first`]) —, a hold keeping
/// none past what `budget` has it ([`keeps`]).
pub(super) fn parts_of<'a>(plan: &Plan<'a>, tiles: &[(i32, i32)], budget: Budget) -> Vec<Option<Asked<'a>>> {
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
            *part = asked_of(plan, step, of, budget);
        }
        if let Nesting::Closes = nesting {
            asked.push(if first { part.as_ref().and_then(Asked::reads) } else { of });
        }
    }
    parts
}

/// What of `step`, run first, is asked where `of` is asked of the buffer it
/// lies in.
fn asked_of<'a>(plan: &Plan<'a>, step: &Step, of: Option<Pixels>, budget: Budget) -> Option<Asked<'a>> {
    let posed = |whole: TileRect| match step {
        Step::Row { map, .. } | Step::CloseRow { map, .. } => read_through(map, of?, whole.pixels()),
        _ => of,
    };
    if let Step::CloseRow { over: Over::Tiles(whole), .. } = step {
        let reads = posed(*whole)?;
        return Some(Asked::Tiles { rect: whole.lain_on(reads), reads });
    }
    let chained = plan.chains.get(chain_of(step)?)?;
    let keeps = chained.held.is_some() && keeps(plan, step, budget);
    chained.asked(posed(chained.rect), keeps).map(Asked::Chain)
}

/// Whether the hold of the chain `step` names keeps what it puts: where a
/// page holds that, and it holds no more than `budget.together` as it runs —
/// at once, or in runs of its tiles beside what is kept of them all
/// ([`held_in`]). A canvas lays its frame twice — the screen's compose and
/// the frame's picture —, and the hold is what lets the second run none of
/// the chain.
fn keeps(plan: &Plan, step: &Step, budget: Budget) -> bool {
    let Some(chained) = chain_of(step).and_then(|chain| plan.chains.get(chain)) else {
        return false;
    };
    let left = budget.beside(chained.rect.tiles());
    let in_runs = || held_in(plan, step, budget).is_some_and(|runs| runs.iter().all(|&holds| holds <= left.together));
    chained.rect.tiles() <= budget.chained as u64 && (chained.holds() <= budget.together || in_runs())
}

/// Whether `chained`, what is run of the chain `step` names, is put in more
/// runs than one ([`within`]): one its hold keeps, that holds much.
pub(super) fn put_in_runs(plan: &Plan, step: &Step, chained: &Chained, budget: Budget) -> bool {
    let much = chained.held.is_some() && chained.holds() > budget.light;
    much && held_in(plan, step, budget).is_some_and(|runs| runs.len() > 1)
}

/// What each run holds of those that put the whole of the chain `step`
/// names, for its hold to keep, beside what is kept of them all — none
/// where they are refused ([`within`]).
fn held_in(plan: &Plan, step: &Step, budget: Budget) -> Option<Vec<u64>> {
    let rect = plan.chains.get(chain_of(step)?)?.rect;
    let (chains, steps) = alone(plan.chains, step, &[]);
    let plan = Plan { chains: &chains, steps: &steps, ..*plan };
    let runs = within(&plan, &tiles_of(rect), budget.beside(rect.tiles()))?;
    Some(runs.iter().map(|run| run.holds).collect())
}

/// `chains` and the steps that put over nothing what the chain `step` names
/// puts, no hold keeping it: the row it is of, where it stands, or a buffer
/// of `drawn` closed through it — over the chain's rectangle, its very
/// bytes ([`Composite::copied`](super::Composite::copied) has the row's).
pub(super) fn alone<'a>(chains: &[Chained<'a>], step: &Step, drawn: &[Step]) -> (Vec<Chained<'a>>, Vec<Step>) {
    let (mut chains, chain) = (chains.to_vec(), chain_of(step));
    if let Some(chained) = chain.and_then(|chain| chains.get_mut(chain)) {
        chained.held = None;
    }
    let steps = match *step {
        Step::Row { set, .. } => vec![Step::Row {
            set,
            keys: None,
            chain,
            map: ResampleMap::moved(0, 0),
            matrix: None,
            opacity: WHOLE,
            mode: NORMAL,
            masked: false,
        }],
        _ => {
            let close = Step::Close { opacity: WHOLE, mode: NORMAL, matrix: None, chain };
            [&[Step::Open][..], drawn, &[close]].concat()
        }
    };
    (chains, steps)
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
