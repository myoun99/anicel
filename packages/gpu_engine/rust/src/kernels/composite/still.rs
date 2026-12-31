//! What stands still of a picture while a part of it moves: what the steps
//! under that part lay, and what those over it do, laid once and kept, so
//! that a picture made again for each step of a drag walks what moves and
//! two steps ([`Step::Still`]) where it walked every row.
//!
//! 🗣️유저 2026-11-25 (card a-rotated-transform-drags-slower-than-an-
//! unrotated-one, on the Galaxy Tab, every row of CSM 14's cut 346 shown):
//! 「변형시 대상 따라오는게 너무 느리고 변형 ui사각형은 상관없이 바로따라오는데」.
//! 🔬There (검증/메인PC 12-15) the picture came 78 ms behind the box, at 0°
//! and at 30° alike: one row of twelve moved, and each step composited all
//! twelve over every tile it met — some 8 ms of the GPU a row.
//!
//! FOUND BY WHAT THE PLANS SAY, AND BY NOTHING ELSE: the plan a picture is
//! made again of is held against the one before it, part by part
//! ([`Parts`]), each by what it lays ([`Plan::lays_of`]). The parts alike
//! from the bottom and from the top stand still; what lies between moved.
//! No one says that a drag began, which row is in hand, or that it ended —
//! a stroke, a box, a value scrubbed and an undo are one case.
//!
//! WHAT IS LAID IS THE PICTURE. The part under is the stack's own bottom
//! level as a walk cut there keeps it between two passes, so nothing of it
//! is rounded ([`Target::Still`]). What lies over is kept as it lies on
//! nothing, which a part laid in normal alone allows ([`alone`]): over
//! anything it is the same pixels laid in one step where they were laid in
//! as many as they have rows. ⚠️There alone a channel may come out one byte
//! off what the walk whole gives — where two rows or more over the moving
//! one are each neither clear nor whole at a pixel, and the 16-bit scale
//! rounds in another order. So a tile made so is told by nothing
//! ([`Plan::made_of`]): no picture holds it for one made whole, and it goes
//! as its picture is made again or let go of.
//!
//! It is let go of as the hand rests ([`super::kept::Kept::weighed_again`]),
//! with the picture, and where the part that moves is another.

#[cfg(test)]
#[path = "still_tests.rs"]
mod tests;

use std::collections::HashMap;
use std::ops::Range;

use super::{
    Budget, Composite, Lent, MadeOf, NORMAL, Nesting, Placed, Plan, Step, TILE_BYTES, TileAt, TileSet,
};
use crate::device::{Encoding, Engine};
use crate::kernels::shared::{Copied, copied, tiles_a_page};

/// The steps a picture made again walks — counted once for each tile they
/// are walked over — from which on what stands still of it is worth
/// keeping: fewer are through in a few milliseconds on a tablet (🔬the
/// Galaxy Tab, 12-19: a step over a tile some 10 µs), a pen's few tiles
/// among them, whose picture is so the walk's own.
const WORTH: usize = 512;

/// The steps that must stand still of a plan: two are no more than what is
/// laid in their place.
const STILL: usize = 3;

/// The tiles kept at most, a tile of what is under and one of what is over
/// each their own: 256 MiB of them, at 16 bits a channel — both of every
/// tile of a canvas of 4096². 🔢브러시/렌더링's (2026-12-19; no rule of the
/// user's): it is a gesture's own and gone as the hand rests, as the
/// buffers a compose runs in are (spares.rs), which came to 171 to 496 MiB
/// while a hand was at work on S5_BA. 🔬At half of it a row in the middle of
/// twelve over cut 346's canvas (858 tiles) went on being walked whole on
/// the Galaxy Tab. What is past it is walked whole.
pub(super) const MOST: usize = 2048;

/// A plan's steps on the picture itself, in parts: a step that draws, or a
/// buffer from its open to its close.
struct Parts(Vec<Part>);

struct Part {
    steps: Range<usize>,
    /// What it lays — none where nothing tells ([`Plan::lays_of`]): no such
    /// part is like another, so it always moved.
    lays: Option<MadeOf>,
    /// Whether what it lays is the same whatever is under it ([`alone`]).
    alone: bool,
}

/// `steps` in parts: a step that draws, or a buffer from its open to its
/// close.
fn parts(steps: &[Step]) -> Vec<Range<usize>> {
    let mut parts = Vec::new();
    let (mut begin, mut depth) = (0, 0usize);
    for (index, step) in steps.iter().enumerate() {
        match step.nesting() {
            Nesting::Opens => depth += 1,
            Nesting::Closes => depth = depth.saturating_sub(1),
            Nesting::Draws => {}
        }
        if depth == 0 {
            parts.push(begin..index + 1);
            begin = index + 1;
        }
    }
    parts
}

impl Parts {
    fn of(plan: &Plan) -> Self {
        let part = |steps: Range<usize>| {
            let part = Plan { steps: &plan.steps[steps.clone()], ..*plan };
            Part { lays: part.lays_of(), alone: alone(part.steps), steps }
        };
        Self(parts(plan.steps).into_iter().map(part).collect())
    }

    /// How many parts it and `before` have alike from the bottom, and how
    /// many from the top: none counted twice.
    fn like(&self, before: &Self) -> (usize, usize) {
        let like = |(a, b): &(&Part, &Part)| a.lays.is_some() && a.lays == b.lays;
        let under = self.0.iter().zip(&before.0).take_while(like).count();
        let left = self.0.len().min(before.0.len()) - under;
        let over = self.0.iter().rev().zip(before.0.iter().rev()).take(left).take_while(like).count();
        (under, over)
    }

    /// Of the `over` parts from the top, how many may be laid as one: up to
    /// the first from the top that reads what is under it.
    fn alone(&self, over: usize) -> usize {
        self.0.iter().rev().take(over).take_while(|part| part.alone).count()
    }

    /// The steps from the bottom up to part `under`, those between, and
    /// those of the `over` parts from the top.
    fn cut(&self, under: usize, over: usize) -> [Range<usize>; 3] {
        let begins = |part: usize| self.0.get(part).map_or(self.0.last().map_or(0, |last| last.steps.end), |part| part.steps.start);
        let (from, to, end) = (begins(under), begins(self.0.len() - over), begins(self.0.len()));
        [0..from, from..to, to..end]
    }
}

/// Whether the part `steps` lays the same whatever is under it: one that
/// closes in normal a buffer opened on nothing, or a step laid in normal —
/// what the steps within a buffer lay in is the buffer's own. And a passing
/// folder all of whose parts do ([`Step::CloseMixed`]): over anything it is
/// what they make on nothing, laid at its share.
fn alone(steps: &[Step]) -> bool {
    if let [Step::OpenCopy, held @ .., Step::CloseMixed { .. }] = steps {
        return parts(held).into_iter().all(|part| alone(&held[part]));
    }
    let opened = steps.len() == 1 || matches!(steps.first(), Some(Step::Open));
    opened
        && match steps.last() {
            Some(
                Step::Row { mode, .. }
                | Step::Close { mode, .. }
                | Step::CloseRow { mode, .. }
                | Step::CloseInPlace { mode, .. },
            ) => *mode == NORMAL,
            Some(Step::Solid { .. }) => true,
            _ => false,
        }
}

/// What stands still of one kept picture ([`super::kept::Kept`]), from one
/// making again of it to the next.
pub(super) struct Still {
    /// The parts of the plan it was last made again of.
    last: Option<Parts>,
    kept: Option<Halves>,
    /// The passes the composite had made as the last walk of what is kept
    /// found none that takes it: not asked again till another is made
    /// ([`super::passes::Passes::count`]). ⛔Not the engine's count of its
    /// compiles: a pass whose pipeline the engine had is made with none.
    waits: Option<usize>,
    room: Room,
    /// The output tiles laid by what is kept, counted for the tests.
    #[cfg(test)]
    laid: usize,
}

/// How much is kept of what stands still.
#[derive(Clone, Copy)]
struct Room {
    /// The tiles kept at most ([`MOST`], but for a test's).
    most: usize,
    /// The tiles a page of them holds at most, where a binding holds as
    /// many ([`tiles_a_page`]) — all it does, but for a test's.
    a_page: usize,
}

#[cfg(test)]
impl Still {
    /// It keeps at most `tiles` from here on: none, and a picture is made
    /// again as it was before anything of it was kept (picture_cost.rs).
    pub(super) fn most(&mut self, tiles: usize) {
        self.room.most = tiles;
    }

    /// The output tiles laid by what is kept so far.
    pub(super) fn laid(&self) -> usize {
        self.laid
    }
}

impl Default for Still {
    fn default() -> Self {
        Self {
            last: None,
            kept: None,
            waits: None,
            room: Room { most: MOST, a_page: usize::MAX },
            #[cfg(test)]
            laid: 0,
        }
    }
}

/// What the parts under and those over lay, tile by tile.
struct Halves {
    /// How many parts are under what moves, and how many over.
    parts: (usize, usize),
    /// Where each output tile's two are — neither where nothing is laid.
    tiles: HashMap<(i32, i32), [Option<TileAt>; 2]>,
    /// One tile for the same input, as in the pictures' pool: a page's
    /// paper under a row that moves is one tile of it.
    made: HashMap<MadeOf, TileAt>,
    pages: Vec<Page>,
}

/// A page of what stands still: `held` tiles of it on a buffer with room
/// for `room`.
struct Page {
    on: Lent,
    room: usize,
    held: usize,
}

/// The steps of a plan: under what moves, what moves, and over it.
pub(super) struct Moves([Range<usize>; 3]);

impl Still {
    /// What moves of `plan`, held against the plan the picture was last made
    /// again of, over the `tiles` it is made again on — none where nothing
    /// is worth keeping of it, which is said to be so for fewer steps than
    /// [`WORTH`] over them without asking what either plan lays.
    pub(super) fn moves(&mut self, plan: &Plan, tiles: &[(i32, i32)]) -> Option<Moves> {
        if tiles.len() * plan.steps.len() < WORTH {
            return None;
        }
        let parts = Parts::of(plan);
        let before = self.last.take();
        let parts = self.last.insert(parts);
        let (under, over) = before.map_or((0, 0), |before| parts.like(&before));
        // What is kept stands while what moved lies between it.
        let stands = |kept: &&Halves| kept.parts.0 <= under && kept.parts.1 <= over;
        let (under, over) = match self.kept.as_ref().filter(stands) {
            Some(kept) => kept.parts,
            None => {
                self.kept = None;
                (under, parts.alone(over))
            }
        };
        let cut = parts.cut(under, over);
        if cut[0].len() + cut[2].len() < STILL {
            return None;
        }
        let parts = (under, over);
        let kept = self.kept.get_or_insert_with(|| Halves::of(parts));
        // What moves wanders, and the tiles it left are kept for its way
        // back — till they leave no room for those it comes to: let go of
        // then, where what it meets now takes half the room at most, so
        // that as much again goes by before the next time.
        let fresh = tiles.iter().filter(|tile| !kept.tiles.contains_key(tile)).count();
        if kept.held() + 2 * fresh > self.room.most && 4 * tiles.len() <= self.room.most {
            *kept = Halves::of(parts);
        }
        Some(Moves(cut))
    }

    /// How many of the output `tiles`, the first of them, `plan` is laid on
    /// by what is kept of what stands still ([`Self::lay`]) — laid there
    /// now where it was not yet, `at_a_time` of them at a time: none while
    /// no pass that takes it is made, and none past what is kept at most.
    /// The caller walks `plan` whole over the rest.
    #[allow(clippy::too_many_arguments)]
    pub(super) fn reaches(
        &mut self,
        engine: &Engine,
        composite: &Composite,
        plan: &Plan,
        moves: &Moves,
        tiles: &[(i32, i32)],
        at_a_time: usize,
        budget: Budget,
    ) -> usize {
        let passes = composite.passes.count();
        let Some(kept) = self.kept.as_mut().filter(|_| self.waits != Some(passes)) else {
            return 0;
        };
        let mut filled = |some: &&[(i32, i32)]| {
            let laid = kept.filled(engine, composite, plan, moves, some, self.room, budget);
            if laid == Some(false) {
                self.waits = Some(passes);
            }
            laid == Some(true)
        };
        tiles.chunks(at_a_time).take_while(|some| filled(some)).map(<[_]>::len).sum()
    }

    /// `plan` composited over the output `tiles` onto their places, as
    /// [`Composite::run_onto`] does, by what is kept of what stands still —
    /// each one it reaches ([`Self::reaches`]). None, its places as they
    /// were, where no pass that takes it is made: the caller walks `plan`
    /// whole there.
    #[allow(clippy::too_many_arguments)]
    pub(super) fn lay(
        &mut self,
        engine: &Engine,
        composite: &Composite,
        plan: &Plan,
        moves: &Moves,
        tiles: &[(i32, i32)],
        extent: [i32; 4],
        onto: Placed,
        budget: Budget,
    ) -> Option<()> {
        let passes = composite.passes.count();
        let laid = self.kept.as_ref()?.walked(engine, composite, plan, moves, tiles, extent, onto, budget);
        self.waits = laid.is_none().then_some(passes);
        #[cfg(test)]
        if laid.is_some() {
            self.laid += tiles.len();
        }
        laid
    }
}

impl Halves {
    /// Nothing laid yet of what stands still round what moves: `parts`
    /// under it and over.
    fn of(parts: (usize, usize)) -> Self {
        Self { parts, tiles: HashMap::new(), made: HashMap::new(), pages: Vec::new() }
    }

    /// The tiles on its pages.
    fn held(&self) -> usize {
        self.pages.iter().map(|page| page.held).sum()
    }

    /// Room for up to `asked` tiles more, `a_page` a page: the page, the
    /// first slot free on it, and how many it takes.
    ///
    /// 🚨ONE PAGE FOR AS LONG AS A BINDING HOLDS IT, grown as the pages of
    /// nothing else are: a page more is a pass of its own ([`Compiled`]'s
    /// `pages`), compiled apart while the picture is walked whole. ↩️A page
    /// a run, as first written: what a step met lay on one page of it or on
    /// five, as it wandered, and 🔬on the Galaxy Tab (12-19) a row of twelve
    /// dragged was laid by what stands still at 3 steps of 23.
    ///
    /// [`Compiled`]: super::Compiled
    fn room(&mut self, engine: &Engine, asked: usize, a_page: usize) -> (usize, usize, usize) {
        if self.pages.last().is_none_or(|page| page.held >= a_page) {
            let room = asked.min(a_page);
            self.pages.push(Page { on: engine.spares.out(engine, 2 * room), room, held: 0 });
        }
        let at = self.pages.len() - 1;
        let page = &mut self.pages[at];
        let takes = asked.min(a_page - page.held);
        if page.held + takes > page.room {
            let room = (page.held + takes).max(2 * page.room).min(a_page);
            let grown = engine.spares.out(engine, 2 * room);
            let bytes = 2 * page.held as u64 * TILE_BYTES;
            engine.on_thread(|| {
                let mut encoding = Encoding::new(engine);
                let grown = Copied { from: (page.on.buffer(), 0), into: (grown.buffer(), 0), bytes };
                copied(encoding.encoder(), [grown]);
                encoding.submit();
            });
            (page.on, page.room) = (grown, room);
        }
        (at, page.held, takes)
    }

    /// What stands still laid on those of `tiles` it was not yet: whether a
    /// pass laid it all. None where it is past the `room` kept for it.
    #[allow(clippy::too_many_arguments)]
    fn filled(
        &mut self,
        engine: &Engine,
        composite: &Composite,
        plan: &Plan,
        Moves([under, _, over]): &Moves,
        tiles: &[(i32, i32)],
        room: Room,
        budget: Budget,
    ) -> Option<bool> {
        let fresh: Vec<(i32, i32)> =
            tiles.iter().copied().filter(|tile| !self.tiles.contains_key(tile)).collect();
        if fresh.is_empty() {
            return Some(true);
        }
        // Two words a pixel: twice a tile's bytes each, so a binding holds
        // half the tiles of a page of stored ones.
        let a_page = room.a_page.min(tiles_a_page(engine)? / 2).max(1);
        let halves = [under, over].map(|steps| Plan { steps: &plan.steps[steps.clone()], mask: None, ..*plan });
        let mut at: HashMap<(i32, i32), [Option<TileAt>; 2]> = fresh.iter().map(|&tile| (tile, [None; 2])).collect();
        for (half, plan) in halves.iter().enumerate() {
            let laid = fresh.iter().copied().filter(|&tile| plan.lays_on(tile));
            // Each with what it is made of, the first of each telling made.
            let told: Vec<((i32, i32), Option<MadeOf>)> =
                laid.map(|tile| (tile, plan.made_of(tile, super::NO_EDGE))).collect();
            let mut made: Vec<(i32, i32)> = Vec::new();
            let mut first: HashMap<&MadeOf, usize> = HashMap::new();
            // Where each is: one kept already, or its place in `made`.
            let mut places: Vec<((i32, i32), Result<TileAt, usize>)> = Vec::with_capacity(told.len());
            for (tile, of) in &told {
                let next = made.len();
                let place = match of.as_ref() {
                    Some(of) if self.made.contains_key(of) => Ok(self.made[of]),
                    Some(of) => Err(*first.entry(of).or_insert(next)),
                    None => Err(next),
                };
                if place == Err(next) {
                    made.push(*tile);
                }
                places.push((*tile, place));
            }
            if self.held() + made.len() > room.most {
                return None;
            }
            let mut slots: Vec<TileAt> = Vec::with_capacity(made.len());
            while slots.len() < made.len() {
                let left = &made[slots.len()..];
                let (page, first, takes) = self.room(engine, left.len(), a_page);
                let onto = (self.pages[page].on.buffer(), first);
                if composite.run_still(engine, plan, &left[..takes], onto, budget).is_none() {
                    return Some(false);
                }
                self.pages[page].held += takes;
                let page = u16::try_from(page).ok()?;
                slots.extend((first..first + takes).map(|slot| TileAt { page, slot: slot as u16 }));
            }
            let placed = |place: Result<TileAt, usize>| place.unwrap_or_else(|at| slots[at]);
            self.made.extend(first.into_iter().map(|(of, slot)| (of.clone(), placed(Err(slot)))));
            for (tile, place) in places {
                at.entry(tile).or_default()[half] = Some(placed(place));
            }
        }
        self.tiles.extend(at);
        Some(true)
    }

    /// `plan` walked by what is kept: what is under laid, what moves, then
    /// what is over.
    #[allow(clippy::too_many_arguments)]
    fn walked(
        &self,
        engine: &Engine,
        composite: &Composite,
        plan: &Plan,
        Moves([_, moves, _]): &Moves,
        tiles: &[(i32, i32)],
        extent: [i32; 4],
        onto: Placed,
        budget: Budget,
    ) -> Option<()> {
        let first = u16::try_from(plan.pages.len()).ok()?;
        first.checked_add(u16::try_from(self.pages.len()).ok()?)?;
        let pages: Vec<wgpu::Buffer> =
            plan.pages.iter().cloned().chain(self.pages.iter().map(|page| page.on.buffer().clone())).collect();
        let (xs, ys) = (tiles.iter().map(|tile| tile.0), tiles.iter().map(|tile| tile.1));
        let (x0, y0) = (xs.clone().min()?, ys.clone().min()?);
        let (columns, rows) = ((xs.max()? - x0 + 1) as u32, (ys.max()? - y0 + 1) as u32);
        let nowhere = TileSet { x0, y0, columns, rows, tiles: vec![None; columns as usize * rows as usize].into() };
        let mut halves = [nowhere.clone(), nowhere];
        for &tile in tiles {
            for (half, at) in halves.iter_mut().zip(self.tiles.get(&tile)?) {
                if let Some(at) = *at {
                    half.place(tile, TileAt { page: first + at.page, ..at });
                }
            }
        }
        let [under, over] = [plan.sets.len(), plan.sets.len() + 1].map(|set| Step::Still { set });
        let sets: Vec<TileSet> = plan.sets.iter().cloned().chain(halves).collect();
        let steps: Vec<Step> =
            std::iter::once(under).chain(plan.steps[moves.clone()].iter().copied()).chain([over]).collect();
        let plan = Plan { pages: &pages, sets: &sets, steps: &steps, ..*plan };
        composite.run_onto(engine, &plan, tiles, extent, onto, budget).map(|_| ())
    }
}
