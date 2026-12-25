//! A picture kept in the pictures' pool: the canvas's composite a screen
//! reads (screen.rs), a frame's picture kept for playback.
//!
//! ↩️halvings.rs till 2026-11-19: the screen's halving stages lay here
//! beside the picture they were made of, kept as it is
//! ([`super::screen::show_screens`] has what they were, and why they
//! went).

#[cfg(test)]
#[path = "kept_tests.rs"]
pub(crate) mod tests;

use std::collections::HashMap;
use std::ops::Range;

use crate::device::Engine;
use crate::fail;
use crate::kernels::pool::{Cel, Pictures};

use super::parts::in_halves;
use super::still::Still;
use super::{
    Budget, Composite, MadeOf, Named, Placed, Plan, Step, TILE, TILE_BYTES, TileAt, TileSet,
};

/// Tiles to lay as a row: the pages and the tile set on them — a test's
/// one picture ([`plan`]).
#[cfg(test)]
#[derive(Clone, Copy)]
pub(crate) struct Tiles<'a> {
    pub(crate) pages: &'a [wgpu::Buffer],
    pub(crate) set: &'a TileSet,
}

/// Kept pictures' tiles as one plan is laid on them all ([`laid`]): each
/// picture's set, every tile where it lies as this was taken, and the
/// pages those lie on — one list, which every set names its pages in.
pub(crate) struct Laid {
    pages: Vec<wgpu::Buffer>,
    sets: Vec<TileSet>,
}

impl Laid {
    /// The plan laying `steps` over the pictures' tiles: their sets in the
    /// order they were laid in, set k picture k's.
    pub(crate) fn plan<'a>(&'a self, steps: &'a [Step]) -> Plan<'a> {
        plan_of(&self.pages, &self.sets, steps)
    }

    /// The pages it lays from.
    #[cfg(test)]
    pub(crate) fn pages(&self) -> &[wgpu::Buffer] {
        &self.pages
    }
}

/// A picture kept in the pictures' pool (`pool::Pictures`): its tiles over
/// the pixels `extent`, [left, top, right, bottom), that anything is laid
/// on, each in a slot held for it — the canvas's composite a screen reads
/// (screen.rs). A tile nothing is laid on is none ([`Plan::lays_on`]), and
/// shows as nothing. Dropped, it lets its slots go; the pages stay made for
/// the next picture.
///
/// ONE TILE FOR THE SAME INPUT (F-610, 유저 2026-11-18 「같은 타일은 한 벌만」):
/// a tile the pool keeps one made of the same for is that one, held once
/// more and not made ([`Kept::make`]) — a frame's paper and the rows no
/// frame of its cut changes are kept once for every frame's picture
/// (pool/mod.rs's `Told` has what was measured).
///
/// ↩️On pages of its own till 2026-11-13, made with it and gone with it:
/// `Pictures` says what that cost. ↩️Every tile of `extent` till 2026-11-18
/// (the-screen-premultiplies-ram-tiles-to-show-them (A)): a sheet's ink
/// window on a screen of its own kept its whole cel — a page at 300 dpi,
/// tens of MB — for the few tiles a pen wrote on.
pub(crate) struct Kept {
    pictures: Pictures,
    /// What names the pages its tiles go to first, as a cel's does.
    cel: Cel,
    /// Its tiles, each named by the slot it is held in — what a tile
    /// lies as since is the pool's to say ([`laid`]).
    set: TileSet,
    extent: [i32; 4],
    /// The tiles it made, of those it holds — what it weighs
    /// ([`Kept::bytes`]) —, and how many of its tiles each is: a solid's
    /// is held once for every tile of the picture that is it, and its own
    /// till the last of them is another. One it holds that another picture
    /// made — the film's it was laid over, or one the pool kept of the same
    /// input — is none of them.
    ///
    /// ⚠️Counted, not asked of the set each time a tile is let go: a pen's
    /// stroke makes a tile or two again a hundred times a second, and each
    /// would walk every tile of the canvas for it.
    own: HashMap<TileAt, Made>,
    /// What its own tiles weigh together ([`Made::bytes`]), summed as
    /// they come and go — counted, as they are (⚠️ above).
    bytes: u64,
    /// What stands still of it from one making again to the next
    /// ([`Kept::made_again`]), till the hand rests.
    ///
    /// ⛔Not in what it weighs ([`Kept::bytes`]): it is a gesture's own and
    /// gone with it, and the playback's line would let go of pictures that
    /// are to stay for it.
    still: Still,
}

/// A tile a picture made, of those it holds ([`Kept::own`]).
struct Made {
    /// How many of the picture's tiles it is.
    tiles: usize,
    /// What it weighs, as it was last weighed: a tile's bytes as it is
    /// made, in a fresh slot of a page made, and what the pool keeps made
    /// for it since the last rest's folds were through
    /// ([`Kept::weighed_again`]).
    bytes: u64,
}

/// A picture another is laid over, and which of its tiles are fresh on it:
/// made, not shared ([`Kept::made_over`]).
pub(crate) type Film<'a> = (&'a Kept, &'a dyn Fn((i32, i32)) -> bool);

/// The grid of the tiles the pixels `extent`, [left, top, right, bottom),
/// meet, none of them placed yet ([`TileSet::unplaced`]).
fn unplaced_over([left, top, right, bottom]: [i32; 4]) -> Option<TileSet> {
    TileSet::unplaced((left, top), (right.abs_diff(left), bottom.abs_diff(top)))
}

/// The tiles the pixels `extent` meet that `plan` lays anything on
/// ([`Plan::lays_on`]), row by row: what a picture made over them runs.
pub(super) fn laid_on(plan: &Plan, extent: [i32; 4]) -> Option<Vec<(i32, i32)>> {
    let grid = unplaced_over(extent)?.grid();
    Some(grid.into_iter().filter(|&tile| plan.lays_on(tile)).collect())
}

impl Kept {
    /// `plan` composited over the pixels `extent`, [left, top, right,
    /// bottom), nothing past it, and kept.
    pub(crate) fn made(
        engine: &Engine,
        composite: &Composite,
        plan: &Plan,
        extent: [i32; 4],
        budget: Budget,
    ) -> Option<Self> {
        Self::made_in(engine, composite, plan, extent, None, &engine.pictures, budget)
    }

    /// `made` on the tiles `fresh` names alone, every other tile `film`
    /// keeps held with it as it is — a frame laid over the frame its
    /// ghosts lie on (onion-ghosts-in-place ②, 유저 2026-10-26 「보통 합성이
    /// 아닌 경우라도 최대한 극한으로 개선해보자」), where the tiles its ghosts
    /// do not reach are that frame's. A tile `film` does not keep is made.
    ///
    /// ↩️Copied from the film, tile by tile, till 2026-11-13: a slot held
    /// twice is the same bytes with nothing copied, and neither picture
    /// writes over it ([`Kept::made_again`]).
    pub(crate) fn made_over(
        engine: &Engine,
        composite: &Composite,
        plan: &Plan,
        extent: [i32; 4],
        film: &Kept,
        fresh: impl Fn((i32, i32)) -> bool,
        budget: Budget,
    ) -> Option<Self> {
        let over: Film = (film, &fresh);
        Self::made_in(engine, composite, plan, extent, Some(over), &engine.pictures, budget)
    }

    /// The tiles [`Self::made`] makes of `plan` over the pixels `extent`,
    /// kept in `pictures` as it stands: of those it lays anything on
    /// ([`Plan::lays_on`]), the ones run for ([`run_for`]) — what the
    /// picture weighs ([`Kept::bytes`]), before it is made (the playback's
    /// room is asked for it).
    ///
    /// 🚨BY THE MAKING'S OWN COUNT (F-610, 2026-11-19): it counted every
    /// tile the plan lays on till then — 「the most it comes to weigh」 —,
    /// and one tile for the same input (유저 2026-11-18 「같은 타일은 한 벌만」)
    /// left that several times the weight: a frame's paper is one tile and
    /// the rows no frame of its cut changes are the picture's before it.
    /// The room asked for more than a picture needs lets go of more
    /// (card playback-picture-weight-estimates).
    ///
    /// ⚠️As the pool stands: a picture on its way to it is told by nothing
    /// yet, and the tiles this one will hold of it are counted as made.
    ///
    /// ↩️ITS TELLINGS STAY HERE (card
    /// a-warm-picture-composites-six-times-slower-on-the-galaxy-tab,
    /// 2026-11-26): from 0f908b6e7 to 4553e805e the weigh left them on its
    /// plan for the making, told again by nothing where the pool had not
    /// moved, and none ever reached one — the app plans a frame afresh to
    /// weigh it and again to lay it, each plan let go of once used
    /// (layer_stack_engine_screen.dart: `bytesToMake` and `_laid`, each
    /// through `_planned`). 🔬Main PC, CSM 14 cut 346: 0 of 36 pictures
    /// made were handed one, 1.4 ms of telling a picture as before. A
    /// telling handed across plans needs them told apart by what they hold.
    pub(crate) fn tiles_made(plan: &Plan, extent: [i32; 4], pictures: &Pictures) -> Option<usize> {
        let plan = &Plan { variant: pictures.variant(), ..*plan };
        let made_of: Vec<Option<MadeOf>> =
            laid_on(plan, extent)?.into_iter().map(|tile| plan.made_of(tile, extent)).collect();
        let kept = pictures.keeps(&made_of);
        Some(run_for(&made_of, |tile| kept[tile]).into_iter().filter(|&(tile, first)| tile == first).count())
    }

    /// `made_over` over `over` — `made` where none —, kept in `pictures`:
    /// the engine's, or a test's of fewer tiles a page.
    pub(crate) fn made_in(
        engine: &Engine,
        composite: &Composite,
        plan: &Plan,
        extent: [i32; 4],
        over: Option<Film>,
        pictures: &Pictures,
        budget: Budget,
    ) -> Option<Self> {
        let set = unplaced_over(extent)?;
        if over.is_some_and(|(film, _)| !film.pictures.is(pictures)) {
            return fail("a picture is laid over a film kept in another pool");
        }
        let cel = pictures.cel(engine)?;
        // Dropped where it is not made after all, it lets go the slots it
        // holds by then.
        let (pictures, own) = (pictures.clone(), HashMap::new());
        let still = Still::default();
        let mut kept = Self { pictures, cel, set, extent, own, bytes: 0, still };
        // The film's tile a tile is, where it is not made.
        let shared = |(column, row): (i32, i32)| {
            let (film, fresh) = over?;
            if fresh((column, row)) {
                return None;
            }
            film.set.at(column, row)
        };
        let (mut theirs, mut made) = (Vec::new(), Vec::new());
        for tile in kept.set.grid() {
            match shared(tile) {
                Some(at) => theirs.push((tile, at)),
                // A tile nothing lays on is none: kept as nothing, shown as
                // nothing.
                None if plan.lays_on(tile) => made.push(tile),
                None => {}
            }
        }
        let held: Vec<TileAt> = theirs.iter().map(|&(_, at)| at).collect();
        kept.pictures.hold(engine, &held)?;
        kept.place(theirs.into_iter());
        kept.make(engine, composite, plan, &made, false, budget).map(|()| kept)
    }

    /// `tiles` — each one `plan` lays something on — made of it and held
    /// in their places, the slots they had let go: a tile the pool keeps
    /// one made of the same for holds that one ([`Pictures::held_as`]) and
    /// nothing is run for it; of the rest, the first here of each telling
    /// — and every tile told by nothing ([`Plan::made_of`]) — is run onto
    /// a fresh slot, its own from there on, and told
    /// ([`Pictures::kept_as`]), and the others of its telling hold it. A
    /// held tile is never written over (pool/mod.rs), so a tile made again
    /// takes a slot of its own.
    ///
    /// Made `again`, what stands still of the plan it was last made again
    /// of is laid once for both, where it is worth it (still.rs).
    ///
    /// Nothing where a run fails or the pool makes no page more: none of
    /// those to run is placed.
    fn make(
        &mut self,
        engine: &Engine,
        composite: &Composite,
        plan: &Plan,
        tiles: &[(i32, i32)],
        again: bool,
        budget: Budget,
    ) -> Option<()> {
        let plan = &Plan { variant: self.pictures.variant(), ..*plan };
        let made_of: Vec<Option<MadeOf>> =
            tiles.iter().map(|&tile| plan.made_of(tile, self.extent)).collect();
        let kept = self.pictures.held_as(engine, &made_of)?;
        self.place(tiles.iter().zip(&kept).filter_map(|(&tile, &at)| Some((tile, at?))));
        let left = run_for(&made_of, |tile| kept[tile].is_some());
        let (mut fresh, same): (Vec<_>, Vec<_>) = left.into_iter().partition(|&(tile, first)| tile == first);
        // Laid in as few runs as there may be, where they are laid in runs.
        if plan.runs_any_first() {
            in_halves(&mut fresh, |&(tile, _)| tiles[tile]);
        }
        let these: Vec<(i32, i32)> = fresh.iter().map(|&(tile, _)| tiles[tile]).collect();
        let (places, by_parts) = self.run(engine, composite, plan, &these, again, budget)?;
        // Its own from here on: none of its tiles yet, each one's as it is
        // placed.
        self.own.extend(places.iter().map(|&at| (at, Made { tiles: 0, bytes: TILE_BYTES })));
        self.bytes += places.len() as u64 * TILE_BYTES;
        self.place(these.into_iter().zip(places.iter().copied()));
        // Laid in parts, a tile is told by nothing (still.rs): no other
        // picture's holds it for one made whole.
        let told = fresh.iter().zip(&places).skip(by_parts);
        self.pictures.kept_as(told.filter_map(|(&(tile, _), &at)| Some((made_of[tile].clone()?, at))));
        let at_first = |&(tile, first): &(usize, usize)| {
            let (column, row) = tiles[first];
            Some((tiles[tile], self.set.at(column, row)?))
        };
        let same: Vec<((i32, i32), TileAt)> = same.iter().filter_map(at_first).collect();
        let held: Vec<TileAt> = same.iter().map(|&(_, at)| at).collect();
        self.pictures.hold(engine, &held)?;
        self.place(same.into_iter());
        Some(())
    }

    /// `plan` run over `tiles` onto a fresh slot each: the slots, and how
    /// many of them, the first, were laid by what stands still of it. None
    /// held where a run fails.
    ///
    /// 🚨ONE WALK OF THEM ALL, however many pages their slots are on: each
    /// walk runs the chains no hold keeps over what its tiles ask, so one a
    /// page of the pool ran them again a page. ↩️A walk took no more tiles
    /// than a page of the pool till 2026-12-25, from when they were copied
    /// there after it: 🔬ink all over 188 by 188 tiles, a Wave Warp of 3000
    /// at 45° on it, was walked 70 times, each over what lay 24 tiles round
    /// 512 of them — some 590,000 tiles run through it for 35,344 (card
    /// a-tall-wave-warp-is-refused-by-the-engine-and-blanks-the-canvas).
    fn run(
        &mut self,
        engine: &Engine,
        composite: &Composite,
        plan: &Plan,
        tiles: &[(i32, i32)],
        again: bool,
        budget: Budget,
    ) -> Option<(Vec<TileAt>, usize)> {
        if tiles.is_empty() {
            return Some((Vec::new(), 0));
        }
        // 🚨The walks are one compose: the buffers each made for itself
        // are kept for the next compose, where a walk alone would let go of
        // those the walk before it took (`spares`).
        let _composing = engine.spares.composing();
        let at_a_time = self.pictures.slots(engine)?;
        let (places, pages) = self.pictures.fresh(engine, self.cel, tiles.len())?;
        let onto = |run: Range<usize>| Placed { pages: &pages, at: &places[run] };
        let moves = if again { self.still.moves(plan, tiles) } else { None };
        let by_parts = moves.map_or(0, |moves| {
            let reached = self.still.reaches(engine, composite, plan, &moves, tiles, at_a_time, budget);
            let (some, onto) = (&tiles[..reached], onto(0..reached));
            let laid = reached > 0
                && self.still.lay(engine, composite, plan, &moves, some, self.extent, onto, budget).is_some();
            if laid { reached } else { 0 }
        });
        let rest = &tiles[by_parts..];
        let whole = onto(by_parts..tiles.len());
        if !rest.is_empty() && composite.run_onto(engine, plan, rest, self.extent, whole, budget).is_none() {
            self.pictures.release(places.into_iter(), std::iter::empty());
            return None;
        }
        Some((places, by_parts))
    }

    /// Each tile of `placed` held at the place given with it from here on
    /// — a hold taken for it already —, and the slot it had let go
    /// ([`Self::let_go`]).
    fn place(&mut self, placed: impl Iterator<Item = ((i32, i32), TileAt)>) {
        let mut had = Vec::new();
        for ((column, row), at) in placed {
            had.extend(self.set.at(column, row));
            self.set.place((column, row), at);
            if let Some(made) = self.own.get_mut(&at) {
                made.tiles += 1;
            }
        }
        self.let_go(had);
    }

    /// One hold fewer of each of `had`, the slots of tiles placed there no
    /// more: one it made is its own no more once none of its tiles is it
    /// ([`Pictures::release`]).
    fn let_go(&mut self, had: Vec<TileAt>) {
        let (own, bytes) = (&mut self.own, &mut self.bytes);
        let last_of_its_own = |at: &TileAt| {
            let Some(made) = own.get_mut(at) else {
                return false;
            };
            made.tiles -= 1;
            if made.tiles > 0 {
                return false;
            }
            // Weighed no more, by what it was weighed at.
            *bytes -= made.bytes;
            own.remove(at).is_some()
        };
        let left: Vec<TileAt> = had.iter().copied().filter(last_of_its_own).collect();
        self.pictures.release(had.into_iter(), left.into_iter());
    }

    /// Test seam: what stands still of it.
    #[cfg(test)]
    pub(super) fn still(&mut self) -> &mut Still {
        &mut self.still
    }

    /// The slots its tiles are held in, one for each tile placed.
    fn places(&self) -> impl Iterator<Item = TileAt> + '_ {
        self.set.tiles.iter().flatten().copied()
    }

    /// Test seam: its tiles, each named by the slot it is held in.
    #[cfg(test)]
    pub(crate) fn named(&self) -> &TileSet {
        &self.set
    }

    /// `plan` composited again over its tiles `stale` names: each the plan
    /// lays anything on made of it as a new picture's is ([`Self::make`]) —
    /// one made of what it was made of holds the slot it had, and nothing
    /// is run for it — and the slot it had let go; each it lays nothing on
    /// let go and kept as none; the rest kept as they are.
    ///
    /// ↩️It returned those tiles' pixels till 2026-11-19 — every one that
    /// may have changed —, read by the halving stage under the picture
    /// alone.
    pub(crate) fn made_again(
        &mut self,
        engine: &Engine,
        composite: &Composite,
        plan: &Plan,
        stale: impl Fn((i32, i32)) -> bool,
        budget: Budget,
    ) -> Option<()> {
        let stale: Vec<(i32, i32)> =
            self.set.grid().into_iter().filter(|&tile| stale(tile)).collect();
        let (laid, bare): (Vec<_>, Vec<_>) =
            stale.into_iter().partition(|&tile| plan.lays_on(tile));
        // A tile kept that nothing lays on now is let go; one not kept stays
        // none, as it was.
        let kept_at = |(column, row): (i32, i32)| Some(((column, row), self.set.at(column, row)?));
        let emptied: Vec<((i32, i32), TileAt)> = bare.into_iter().filter_map(kept_at).collect();
        for &(tile, _) in &emptied {
            self.set.unplace(tile);
        }
        self.let_go(emptied.iter().map(|&(_, at)| at).collect());
        self.make(engine, composite, plan, &laid, true, budget)
    }

    /// The bytes of the tiles it made, of those it holds: what keeping it
    /// costs past what the other pictures cost — each as it was last
    /// weighed ([`Made::bytes`]).
    ///
    /// ↩️A tile's bytes whole for each till 2026-11-21 (F-610): its tiles
    /// folded at a rest and the pages of their slots given back, a picture
    /// weighed what it took as it was made still, several times what the
    /// GPU kept for it (pool/mod.rs, `Weighs`).
    ///
    /// ↩️Every tile it held till 2026-11-18 — one shared with the film it
    /// was laid over ([`Kept::made_over`]) counted in both, 「as it did
    /// while each kept a copy」. A TILE IS WEIGHED ONCE (F-610): pictures of
    /// one cut hold most of their tiles together ([`Kept::make`]), and
    /// each weighing all it holds, the playback's budget let go of pictures
    /// that cost next to nothing and the memory tab read many times what
    /// the GPU held. The picture that made a tile weighs it; one its maker
    /// let go while others hold it is weighed by none of them, and counted
    /// beside them (`Pictures::unowned_bytes`).
    pub(crate) fn bytes(&self) -> u64 {
        self.bytes
    }

    /// The box round the pixels of the tiles it holds otherwise than
    /// `other` does — each held at another slot, or by one of the two
    /// alone —, [left, top, right, bottom) within its extent; empty where
    /// every tile is the same. None where they are not told apart so:
    /// pictures over other pixels, or kept in other pools.
    ///
    /// A tile held at the same slot by both is the same bytes: a slot is
    /// handed out to one tile, never written over while it is held, and a
    /// tile made again takes a slot of its own ([`Kept::make`]) — the slot
    /// a tile is named by stays as a rest folds where it lies
    /// (pool/folded.rs).
    pub(crate) fn apart(&self, other: &Kept) -> Option<[i32; 4]> {
        if self.extent != other.extent || !self.pictures.is(&other.pictures) {
            return None;
        }
        Some(self.apart_from(&other.set))
    }

    /// [`Kept::apart`] from `set`, the tiles another picture of its pool
    /// over its pixels holds — or held, each slot of them held since by
    /// whoever names it (a sheet's, shown.rs).
    pub(crate) fn apart_from(&self, set: &TileSet) -> [i32; 4] {
        let [left, top, right, bottom] = self.extent.map(i64::from);
        let side = i64::from(TILE);
        let mut apart: Option<[i64; 4]> = None;
        for (column, row) in self.set.grid() {
            if self.set.at(column, row) == set.at(column, row) {
                continue;
            }
            let (x, y) = (i64::from(column) * side, i64::from(row) * side);
            let tile = [x.max(left), y.max(top), (x + side).min(right), (y + side).min(bottom)];
            apart = Some(apart.map_or(tile, |[l, t, r, b]| {
                [l.min(tile[0]), t.min(tile[1]), r.max(tile[2]), b.max(tile[3])]
            }));
        }
        // Within its extent, whose edges are i32s.
        apart.map_or([0; 4], |edges| edges.map(|edge| edge as i32))
    }

    /// The pool its tiles are held in, and its tiles by slot: what a sheet
    /// laid from it holds of it (shown.rs).
    pub(crate) fn held(&self) -> (&Pictures, &TileSet) {
        (&self.pictures, &self.set)
    }

    /// Its own tiles weighed again, each by what the pool keeps made for
    /// it now ([`Pictures::bytes_of`]): a rest's folds have moved them
    /// (pool/mod.rs, `Weighs`). What stands still of it is kept for a hand
    /// at work alone, and the hand rests: it is let go of.
    pub(crate) fn weighed_again(&mut self) {
        self.still = Still::default();
        let made: Vec<TileAt> = self.own.keys().copied().collect();
        let weighed = self.pictures.bytes_of(&made);
        for (at, bytes) in made.iter().zip(weighed) {
            self.own.get_mut(at).expect("its own, named above").bytes = bytes;
        }
        self.bytes = self.own.values().map(|made| made.bytes).sum();
    }

}

/// The tiles of the pictures `kept` as one plan is laid on them all: each
/// where it lies now — in its slot, or folded on another page of the pool
/// since a rest (`Pictures::rests`) — and the pages any of them lies on,
/// taken from the pool once for all of them ([`Pictures::laid`]), so each
/// picture's set names its pages in the one list. None of either for no
/// picture. Fails where they are kept in two pools — a tile of one is no
/// tile of the other's pages —, or their pool has kept none yet.
///
/// 🚨TAKEN AT EVERY LAYING, and kept by no picture: a tile's bytes move
/// while its picture stands, and the page a name is on is given back once
/// every tile of it lies elsewhere — a pass laid on names would read a
/// page that is the tile's no more (`Named`, composite/mod.rs).
///
/// ↩️One picture's alone (`Kept::laid`) till 2026-12-08: a screen showed
/// one picture. Two shown on one screen (screen.rs's `show_screens`) lay
/// from the one pool's pages, which a list for each would part.
pub(crate) fn laid(kept: &[&Kept]) -> Option<Laid> {
    let Some(first) = kept.first() else {
        return Some(Laid { pages: Vec::new(), sets: Vec::new() });
    };
    if kept.iter().any(|each| !each.pictures.is(&first.pictures)) {
        return fail("pictures kept in two pools are laid as one");
    }
    let Some((pages, lying)) = first.pictures.laid(kept.iter().flat_map(|each| each.places())) else {
        return fail("a picture is laid before its pool kept any");
    };
    let sets = kept.iter().map(|each| Named::laid(&each.set, &lying)).collect();
    Some(Laid { pages, sets })
}

impl Drop for Kept {
    fn drop(&mut self) {
        self.pictures.release(self.places(), self.own.keys().copied());
    }
}

/// Of the tiles told by `made_of`, each the pool keeps none for yet —
/// `kept` says which it does — by the first of them of its telling:
/// itself where it is that one, or is told by nothing. Those are the tiles
/// a picture is run for, and its own ([`Kept::make`]); the others hold the
/// first of their telling.
fn run_for(made_of: &[Option<MadeOf>], kept: impl Fn(usize) -> bool) -> Vec<(usize, usize)> {
    let mut firsts: HashMap<&MadeOf, usize> = HashMap::new();
    let mut first_of = |tile: usize| made_of[tile].as_ref().map_or(tile, |of| *firsts.entry(of).or_insert(tile));
    (0..made_of.len()).filter(|&tile| !kept(tile)).map(|tile| (tile, first_of(tile))).collect()
}

/// The plan laying `steps` over `sets` on `pages`: rows of pictures, which
/// nothing keys, colours or runs a chain on — what a screen is shown by
/// ([`Laid::plan`]).
fn plan_of<'a>(pages: &'a [wgpu::Buffer], sets: &'a [TileSet], steps: &'a [Step]) -> Plan<'a> {
    Plan {
        pages,
        sets,
        keys: &[],
        matrices: &[],
        chains: &[],
        steps,
        mask: None,
        stamps: None,
        variant: 0,
    }
}

/// [`plan_of`] over `tiles`, the one tile set: a test's.
#[cfg(test)]
pub(crate) fn plan<'a>(tiles: Tiles<'a>, steps: &'a [Step]) -> Plan<'a> {
    plan_of(tiles.pages, std::slice::from_ref(tiles.set), steps)
}
