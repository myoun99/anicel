//! The pool's tiles kept folded (F-610, 2026-11-19 — 🗣️유저, F-610-Q5:
//! 「압축은 … 결국은 3번대로 하자. 결과가 제일 좋으니까」): a tile's bytes
//! folded on the GPU (`kernels/fold`) and laid in as many granules as hold
//! them on a page of folded tiles, read there by every pass
//! (`shared/stored.wgsl`). One that folds to more than a folded tile
//! takes moves there whole ([`Takes::Whole`]).
//!
//! 🚨A TILE'S NAME STAYS, ITS BYTES MOVE: the slot a tile was handed out at
//! names it for as long as it is held — in the app's ledger, an undo
//! record, a copy's table, a picture's telling by its stamp — and the
//! slot's book says where the tile lies now ([`Pool::lies`], [`Lying`]):
//! there as it is, or folded on another page of the pool. ⛔Not a place of
//! its own name for the folded tile, its holders told to take the new one
//! (the first draft, 11-19): every holder would let the old go and hold
//! the new, and one that did not would keep a slot of 64 KiB for good.
//!
//! A STORED TILE IS NEVER WRITTEN OVER (gpu-canonical-store 1a ①), so a
//! tile is folded once and what was read of it before stays true: the
//! bytes in its slot stand as they were, and a plan laid on the pool as it
//! was taken reads them there.
//!
//! IN TWO STEPS, the books the caller's as ever: a fold is handed to the
//! engine's thread, which waits for the GPU to say what each tile folds to
//! ([`Pool::folds_unwaited`]); once told, the caller's thread gives each a
//! place of that size and hands the copy over
//! ([`Pool::settles_unwaited`]) — whatever is handed over after that reads
//! the tile folded, behind the copy. The caller's thread waits for nothing
//! of either: the page the places need is made on the pages' thread
//! before the fold is told ([`Room`]).
//!
//! THE MEMORY COMES BACK WHERE A PAGE OF TILES HAS NO TILE LYING ON IT:
//! its buffer is given back, the slots its tiles are named by still
//! ([`Pool::gives_back_where_no_tile_lies`]). ⛔But for one page, the
//! pool's room ([`Pool::room_page`]) — its tiles are handed to no fold, and it
//! stays made: 🔢브러시/렌더링's (2026-11-19, said on F-610), no rule of
//! the user's. The next tiles go to its free slots, so it stays made
//! whatever its tiles lie as, and one folded there is held twice — in its
//! slot, and on a page of folded tiles made for it: a project of one page
//! would hold a page more for folding. And the tiles a hand is at are the
//! last stored: each rest would fold what the next stroke lets go.
//! ↩️But where a page made ahead stands beside it at a rest (2026-11-20):
//! that page is the room then, and the one that was folds
//! ([`Pool::rooms_on_the_page_ahead`]).

use std::collections::HashMap;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex, MutexGuard, OnceLock, PoisonError};

use super::{Ahead, Bounds, Page, Pool, Slots, Spare, Stamps, let_go_on_the_pages_thread};
use crate::device::{Engine, Sent};
use crate::kernels::composite::{FOLDED, GRANULE_BYTES, NO_TILE, TILE_BYTES, TileAt};
use crate::kernels::fold::{Fold, Folded};
use crate::kernels::shared::{Copied, copied, kept_or_made};
use crate::told::Telling;

/// The most a page of folded tiles holds: the granules a folded place's
/// number names under its bit ([`FOLDED`]) — 32 MiB.
pub(super) const MOST_FOLDED_PAGE_BYTES: u64 = FOLDED as u64 * GRANULE_BYTES;

/// A page of folded tiles: its granules, each tile's — folded, or whole
/// ([`Takes`]) — in a run of them.
pub(super) struct Arena {
    /// The runs of granules no tile lies in — where each begins and how
    /// many it is —, in their order, no two side by side.
    free: Vec<(u32, u32)>,
    /// The granules of each tile lying on it, by where it begins.
    held: HashMap<u32, u16>,
    /// The stamp of the tile lying from each granule — its slot's, as it
    /// was handed out ([`super::Stamps`]): a tile folded is the bytes it
    /// was. 0 where none begins.
    pub(super) stamps: Arc<Vec<u64>>,
}

impl Arena {
    /// A page of `granules` granules, no tile on it.
    pub(super) fn of(granules: u32) -> Self {
        Self {
            free: vec![(0, granules)],
            held: HashMap::new(),
            stamps: Arc::new(vec![0; granules as usize]),
        }
    }

    /// A run for a tile of `stamp` that takes `takes`, the first one that
    /// holds it ([`run_taken`]): where it begins; none where no run does.
    pub(super) fn taken(&mut self, takes: Takes, stamp: u64) -> Option<u32> {
        let first = run_taken(&mut self.free, takes)?;
        self.held.insert(first, takes.granules());
        Arc::make_mut(&mut self.stamps)[first as usize] = stamp;
        Some(first)
    }

    /// Whether no tile lies on it.
    fn is_empty(&self) -> bool {
        self.held.is_empty()
    }

    /// Lets the run of the tile lying from `first` go, one with the free
    /// runs beside it. Nothing where no tile lies from there.
    pub(super) fn let_go(&mut self, first: u32) {
        let Some(granules) = self.held.remove(&first) else {
            return;
        };
        Arc::make_mut(&mut self.stamps)[first as usize] = 0;
        let (mut first, mut room) = (first, u32::from(granules));
        let after = self.free.partition_point(|&(begins, _)| begins < first);
        if self.free.get(after).is_some_and(|&(begins, _)| begins == first + room) {
            room += self.free.remove(after).1;
        }
        if after > 0 && self.free[after - 1].0 + self.free[after - 1].1 == first {
            let before = self.free.remove(after - 1);
            (first, room) = (before.0, before.1 + room);
            self.free.insert(after - 1, (first, room));
        } else {
            self.free.insert(after, (first, room));
        }
    }

    /// The bytes of the granules tiles lie in.
    pub(super) fn held_bytes(&self) -> u64 {
        self.held.values().map(|&granules| u64::from(granules) * GRANULE_BYTES).sum()
    }

    /// The bytes of the granules the tile lying from `first` lies in —
    /// none where no tile lies from there.
    fn bytes_from(&self, first: u32) -> u64 {
        self.held.get(&first).map_or(0, |&granules| u64::from(granules) * GRANULE_BYTES)
    }
}

/// The granules of a tile's bytes as it is.
const A_TILE: u16 = (TILE_BYTES / GRANULE_BYTES) as u16;

/// What a tile takes of a page of folded tiles.
#[derive(Clone, Copy)]
pub(super) enum Takes {
    /// Folded: as many granules as hold its words, from any granule.
    Folded(u16),
    /// Whole, a tile that folds to more than a folded tile takes
    /// (`fold::MOST_FOLDED_BYTES`): a tile's bytes, from where a slot of the
    /// page would begin, and its place that slot's number — read there
    /// as a tile as it is by whatever reads one, no pass told of it.
    ///
    /// 🔢브러시/렌더링's (2026-11-19, said on F-610 to 관제), no rule of
    /// the user's: left in its slot, one such tile would keep its whole
    /// page of tiles made — 128 MiB for its 64 KiB — once a page whose
    /// every tile lies elsewhere gives its buffer back (the lane to
    /// come). ↩️It stayed as it was till here.
    Whole,
}

impl Takes {
    /// What the tile takes that folds to `granules` — none for one that
    /// folds to more than a folded tile takes ([`Folded::granules`]).
    fn of(granules: Option<u16>) -> Self {
        granules.map_or(Self::Whole, Self::Folded)
    }

    /// The granules of its run.
    fn granules(self) -> u16 {
        match self {
            Self::Folded(granules) => granules,
            Self::Whole => A_TILE,
        }
    }

    /// Its run begins at a multiple of this many granules.
    fn every(self) -> u16 {
        match self {
            Self::Folded(_) => 1,
            Self::Whole => A_TILE,
        }
    }

    /// What the tile lying at `place` — a place on `arena`'s page — takes
    /// there: folded as many granules as its run, or whole, as its place
    /// says ([`Takes::place`]).
    fn lying_at(place: TileAt, arena: &Arena) -> Self {
        match place.slot & FOLDED {
            0 => Self::Whole,
            _ => Self::Folded(arena.held[&lies_from(place)]),
        }
    }

    /// The place of the tile whose run begins at granule `first` of page
    /// `page` ([`lies_from`] reads it back).
    fn place(self, page: u16, first: u32) -> TileAt {
        match self {
            Self::Folded(_) => TileAt { page, slot: FOLDED | first as u16 },
            Self::Whole => TileAt { page, slot: (first / u32::from(A_TILE)) as u16 },
        }
    }
}

/// The granule the tile at `lies` — a place on a page of folded tiles
/// ([`Takes::place`]) — lies from.
pub(super) fn lies_from(lies: TileAt) -> u32 {
    match lies.slot & FOLDED {
        0 => u32::from(lies.slot) * u32::from(A_TILE),
        _ => u32::from(lies.slot ^ FOLDED),
    }
}

/// A run for what a tile takes — `takes` — off the free runs `free`: the
/// first that holds it from where such a run may begin
/// ([`Takes::every`]), what is left of the run before it and after it
/// free still. Where it begins, or none where no run holds it. What a
/// page of folded tiles gives a tile ([`Arena::taken`]), and what a fold
/// counts on of the runs as they stood ([`Room::holds`]) — one giving, so
/// the two never part.
fn run_taken(free: &mut Vec<(u32, u32)>, takes: Takes) -> Option<u32> {
    let (granules, every) = (u32::from(takes.granules()), u32::from(takes.every()));
    let held_from = |&(first, room): &(u32, u32)| {
        let begins = first.next_multiple_of(every);
        (begins + granules <= first + room).then_some(begins)
    };
    let (run, begins) = free.iter().enumerate().find_map(|(run, free)| Some((run, held_from(free)?)))?;
    let (first, ends) = (free[run].0, free[run].0 + free[run].1);
    let left = [(first, begins - first), (begins + granules, ends - (begins + granules))];
    free.splice(run..=run, left.into_iter().filter(|&(_, room)| room > 0));
    Some(begins)
}

/// Encodes the copy of each tile `moves` names — its bytes, off the slot
/// that names it — to the whole place it was given on the pool's `pages`
/// ([`Takes::Whole`]).
fn moved_whole(encoder: &mut wgpu::CommandEncoder, pages: &[wgpu::Buffer], moves: &[(TileAt, TileAt)]) {
    let begins = |at: &TileAt| at.as_it_is().expect("a tile whole lies as it is, in its slot and in its place");
    let whole = |(at, to): &(TileAt, TileAt)| Copied {
        from: (&pages[usize::from(at.page)], begins(at)),
        into: (&pages[usize::from(to.page)], begins(to)),
        bytes: TILE_BYTES,
    };
    copied(encoder, moves.iter().map(whole));
}

/// Submits a settle's copies in one: the words of the tiles folded, to
/// the places `writes` says, and the tiles whole `moves` names. The
/// tiles whole are copied whatever the put of the folded ones says,
/// which encodes nothing where it fails: the books say each lies in its
/// place already. What the put said.
pub(super) fn copies_submitted(
    engine: &Engine,
    pages: &[wgpu::Buffer],
    folded: &Folded,
    writes: &[(usize, TileAt)],
    moves: &[(TileAt, TileAt)],
) -> Option<()> {
    let mut encoder = engine
        .device()
        .create_command_encoder(&wgpu::CommandEncoderDescriptor::default());
    let put = folded.put(&mut encoder, pages, writes);
    moved_whole(&mut encoder, pages, moves);
    engine.queue.submit([encoder.finish()]);
    put
}

/// Where each tile a pool holds lies, as it stood when this was taken
/// ([`Pool::lying`]) — with the pages, where what names tiles by their
/// slots is laid on them: a tile folded since lies where it lay then, its
/// slot's bytes untouched.
///
/// 🚨WHAT NAMES A TILE OVER THE C ABI IS READ TO A PLACE BY THIS, and
/// nothing is laid on a name (`composite::Named`, [`Lying::of_word`]): a
/// pass laid on a name reads the slot, whose bytes are the tile's no more
/// once the page of a folded tile is given back. None is made but by a
/// pool ([`Pool::lying`]) — a test's of no pool apart, where every name
/// is its own place.
#[derive(Clone)]
#[cfg_attr(test, derive(Default))]
pub(crate) struct Lying {
    /// Each page of tiles' slots — where the tile named by each lies
    /// folded, as a tile's word, or [`NO_TILE`] for one as it is; none for
    /// a page that is no page of tiles.
    pages: Vec<Option<Arc<Vec<u32>>>>,
    /// The pool's last move of a tile as this was taken ([`moved`]).
    as_of: u64,
}

/// The number of the next move of a tile, across every pool: no two
/// takings of books that differ say one number.
static MOVES: AtomicU64 = AtomicU64::new(1);

/// A move's number, each its own.
pub(super) fn moved() -> u64 {
    MOVES.fetch_add(1, Ordering::Relaxed)
}

impl Lying {
    /// Where the tile named `at` lies: `at` itself, as it is, or its
    /// folded place. A name of no slot of the pool's — a page laid after
    /// the pool's, a stroke's or a stamp's — is its own place.
    pub(crate) fn of(&self, at: TileAt) -> TileAt {
        let page = self.pages.get(usize::from(at.page)).and_then(Option::as_ref);
        let lies = page.and_then(|page| page.get(usize::from(at.slot))).copied();
        lies.and_then(TileAt::of_word).unwrap_or(at)
    }

    /// Where the tile `word` names lies ([`TileAt::word`]); none for
    /// [`NO_TILE`]. A tile the app names by itself, beside no set.
    pub(crate) fn of_word(&self, word: u32) -> Option<TileAt> {
        TileAt::of_word(word).map(|at| self.of(at))
    }

    /// What tells this taking from one a tile has moved since: two that
    /// say one number say one place of every name, and what was laid by
    /// the one stands by the other (a plan's sets, `composite/abi.rs`).
    pub(crate) fn as_of(&self) -> u64 {
        self.as_of
    }
}

/// A pool as a body handed over unwaited lays a plan on it: its pages,
/// where each tile lies on them, and what names their bytes — taken
/// together on the caller's thread, whose books go on. ⛔ONE taking: the
/// weigh and the screen's two composes each spelled what they took.
pub(crate) struct Taken {
    pub(crate) pages: Vec<wgpu::Buffer>,
    pub(crate) lying: Lying,
    pub(crate) stamps: Stamps,
}

/// The tiles a fold handed over unwaited folded, each by its name and its
/// stamp as the fold was asked: what the books give places to
/// ([`Pool::settles_unwaited`]).
struct Batch {
    tiles: Vec<(TileAt, u64)>,
    /// None where the fold failed.
    folded: Option<Folded>,
}

/// What the folds handed over unwaited left, put where the engine's thread
/// has them folded and taken where the pool's caller settles them.
#[derive(Clone, Default)]
pub(super) struct Foldings(Arc<Mutex<Vec<Batch>>>);

impl Foldings {
    fn held(&self) -> MutexGuard<'_, Vec<Batch>> {
        self.0.lock().unwrap_or_else(PoisonError::into_inner)
    }
}

/// What a fold's body is handed of the books, to have the page its tiles'
/// places need made before it is told ([`Pool::folds_unwaited`]): the free
/// runs as they stood, the page the pool may make
/// ([`Pool::folded_page_to_come`]), and where one made ahead is kept for
/// the settle ([`Pool::folded_page_taken`]).
///
/// 🚨THE CALLER'S THREAD WAITS FOR NO PAGE
/// (the-ui-thread-never-enters-the-driver): a settle is the UI's, and a pen
/// put down as it settles waits behind it. 🔬A page of tiles made while
/// its store's caller waited was 11 to 28 ms of the UI's thread, 35 to
/// 57 ms on the Surface ([`Pool::claimed`], [`Pool::make_a_page_ahead`]);
/// a page of folded tiles is a quarter of one. ↩️Till the verbs came
/// (2026-11-19) the settle made it on the pages' thread and waited, called
/// by the crate's tests alone.
///
/// The body knows what each tile folded takes, so no page is asked for
/// that the tiles do not need: it gives them runs as a settle will
/// ([`run_taken`]), of the runs as they stood. ⚠️One fold at a time, which
/// is its caller's to keep: a fold handed over before the last was settled
/// counts on runs the last one's tiles then take, and a tile of its own
/// that finds none is a fold's to take again.
/// What a fold handed over unwaited is told by ([`Pool::folds_unwaited`]):
/// whether its tiles folded, on whatever thread of the engine's learns it.
pub(crate) type FoldTold = Arc<dyn Fn(bool) + Send + Sync>;

/// The telling of a fold a caller over the C ABI asked for: `told`, with
/// the `number` it gave the fold (`gpu_engine_pool_fold`) — ⚠️made for
/// the app as the caller asked ([`crate::told::Listener::now`]), wherever
/// this runs.
pub(crate) fn told_by(told: Telling, number: u64) -> FoldTold {
    Arc::new(move |worked| told.tell(number, worked))
}

struct Room {
    runs: Vec<Vec<(u32, u32)>>,
    page: Option<(u64, (Bounds, u64))>,
    ahead: Spare,
}

impl Room {
    /// Whether each of `takes` — what a tile of the fold takes, in the
    /// order a settle gives them places — finds a run: a page's first that
    /// holds it, a page after another ([`Pool::folded_room`]).
    fn holds(&mut self, takes: impl IntoIterator<Item = Takes>) -> bool {
        let mut taken = |takes| self.runs.iter_mut().any(|free| run_taken(free, takes).is_some());
        takes.into_iter().all(&mut taken)
    }
}

impl Slots {
    /// The stamp of the tile in `slot` where it is held and lies as it
    /// is; none for a slot nobody holds, or of no such page, and for a
    /// tile that lies folded.
    fn as_it_is(&self, slot: usize) -> Option<u64> {
        let held = self.holds.get(slot).is_some_and(|&holds| holds > 0);
        (held && self.lying[slot] == NO_TILE).then(|| self.stamps[slot])
    }

    /// [`Slots::as_it_is`] where a fold is to take the tile: one handed to
    /// none as it is (`asked_to_fold`).
    fn to_fold(&self, slot: usize) -> Option<u64> {
        self.as_it_is(slot).filter(|&stamp| self.asked_to_fold[slot] != stamp)
    }
}

impl Pool {
    /// Where the tile named `at` lies now ([`Lying::of`]).
    pub(crate) fn lies(&self, at: TileAt) -> TileAt {
        let lies = self.slots_at(at).and_then(|slots| slots.lying.get(usize::from(at.slot))).copied();
        lies.and_then(TileAt::of_word).unwrap_or(at)
    }

    /// The bytes the tile named `at`, held, keeps made: its slot's while
    /// the page it is named on stands — away, a slot is bytes no more
    /// ([`Slots::away`]) —, and those of the granules it lies in on a
    /// page of folded tiles. One that lies folded while its page stands
    /// keeps both, till the page goes
    /// ([`Pool::gives_back_where_no_tile_lies`]). Nothing for a name of no
    /// slot.
    ///
    /// EVERY HELD TILE'S, TOGETHER, ARE THE PAGES MADE LESS WHAT IS IDLE
    /// ON THEM ([`Pool::bytes`], [`Pool::idle_bytes`]): what the pictures
    /// weigh by (F-610, 2026-11-21 — `Pictures::bytes_of`), so the weights
    /// and the idle bytes come to what the GPU holds for them.
    pub(crate) fn bytes_of(&self, at: TileAt) -> u64 {
        let Some(slots) = self.slots_at(at) else {
            return 0;
        };
        let in_its_slot = if slots.away { 0 } else { TILE_BYTES };
        // One that lies in its slot lies on a page of tiles: the page
        // its name is on, whose slots were read above.
        let lies = self.lies(at);
        let folded = match self.pages.get(usize::from(lies.page)) {
            Some(Some(Page::Folded(arena))) => arena.bytes_from(lies_from(lies)),
            _ => 0,
        };
        in_its_slot + folded
    }

    /// Where each tile it holds lies now ([`Lying`]): taken with the
    /// pages, where a plan is laid on them.
    pub(crate) fn lying(&self) -> Lying {
        let of = |page: &Option<Page>| {
            page.as_ref().and_then(Page::slots).map(|slots| slots.lying.clone())
        };
        Lying { pages: self.pages.iter().map(of).collect(), as_of: self.lying_as_of }
    }

    /// The pool as it stands, for a body handed over unwaited to lay a
    /// plan on ([`Taken`]).
    pub(crate) fn taken(&self) -> Taken {
        Taken { pages: self.buffers.clone(), lying: self.lying(), stamps: self.stamps() }
    }

    /// The pool's room: of the pages of tiles made, the one with the most
    /// slots free — the first such —, none where none has one free. Its
    /// tiles are handed to no fold, and it stays made (the module's head
    /// has why).
    fn room_page(&self) -> Option<usize> {
        let rooms = self.pages.iter().enumerate().filter_map(|(page, book)| {
            let room = book.as_ref()?.slots()?.room();
            (room > 0).then_some((page, room))
        });
        // The last of the widest from the end is the first of them.
        rooms.rev().max_by_key(|&(_, room)| room).map(|(page, _)| page)
    }

    /// Takes the page made ahead ([`Pool::make_a_page_ahead`]) as a page
    /// of nobody's, every slot of it free — the pool's room from here
    /// ([`Pool::room_page`]), so the tiles of the page that was are a
    /// fold's and its buffer given back once they lie folded —, where the
    /// pool has a room, is still half a page from needing the page, and
    /// may make one ([`Pool::place_of_a_page_more`]): what a rest that
    /// finds no tile to fold asks (`gpu_engine_pool_fold`). Whether it
    /// took one. Waits for nothing: the page is made.
    ///
    /// 🔬WHY (브러시/렌더링 2026-11-20, F-610 — the main PC, S5_BA cut 352
    /// as its band filled, no window, six runs): wherever the fill ended
    /// with less than half a page free the page made ahead stood through
    /// the rest, 128 MiB no tile lies on, beside a room more than half
    /// full that no fold is handed — `pool 320 MiB + ahead 128 MiB` at
    /// the end of three runs, `pool 352 + ahead 0` in the three whose
    /// fill ended over the half.
    ///
    /// ⛔Not let go at the rest: half a page from needing it, the next
    /// store asks for it again, and waits where it is not made by the
    /// tile that needs it ([`Pool::make_a_page_ahead`] has what that wait
    /// was). Taken, the next tiles have a page whole and none is asked.
    /// ⛔Not at a fold that has tiles next: a band being filled would turn
    /// every page out half full, a page made and let go for each half.
    /// ⛔Nor where half a page is free again (tiles let go since it was
    /// asked for), nor where no page has a slot free — no room, whose
    /// place it would take, and every tile a fold's already: when a page
    /// is asked ahead, and how long one made stands, is as it was
    /// (캔버스 베이스, 11-15) — this says only what a rest makes of one
    /// beside a room the pool is that near to filling.
    /// 🔢브러시/렌더링's, said on F-610; no rule of the user's.
    ///
    /// ⛔But one of a pool past its line goes here, taken or not
    /// ([`Pool::stands_past_its_line`]): it is more than the pool was
    /// given, had for the stores of a hand at work.
    pub(super) fn rooms_on_the_page_ahead(&mut self, engine: &Engine) -> bool {
        if self.stands_past_its_line() {
            self.let_the_page_ahead_go(engine);
            return false;
        }
        if self.room_page().is_none() || !self.half_a_page_from_its_next() {
            return false;
        }
        let Ok(given_back) = self.place_of_a_page_more(engine) else {
            return false;
        };
        let Some(buffer) = self.ahead.taken_as(self.bounds().asked()) else {
            return false;
        };
        let book = super::tiles_page(&buffer, None);
        self.page_put(given_back, buffer, book);
        true
    }

    /// Gives back the buffer of every page no tile lies on, waiting for
    /// nothing ([`Pool::buffer_let_go`]): a page of tiles whose every tile
    /// lies on another page — away from here, its slots their names still
    /// ([`Slots::away`]) —, the pool's room apart ([`Pool::room_page`]); and a
    /// page of folded tiles no tile lies on — given back, its place the
    /// next page's.
    ///
    /// What was handed over before reads the tiles there by a hold of its
    /// own on the buffer (a settle's copies, a plan laid on the pool as it
    /// was taken): the bytes go once the last of those is through.
    pub(super) fn gives_back_where_no_tile_lies(&mut self, engine: &Engine) {
        let room = self.room_page();
        for page in 0..self.pages.len() {
            let given_back = match &mut self.pages[page] {
                Some(Page::Tiles(slots)) => {
                    let lies = (0..slots.holds.len()).any(|slot| slots.as_it_is(slot).is_some());
                    let names = slots.free.len() < slots.holds.len();
                    if slots.away || lies || !names || room == Some(page) {
                        continue;
                    }
                    slots.away = true;
                    false
                }
                Some(Page::Folded(arena)) if arena.is_empty() => true,
                Some(Page::Folded(_)) | None => continue,
            };
            self.buffer_let_go(engine, page);
            if given_back {
                self.pages[page] = None;
            }
        }
    }

    /// 🚨THE GAPS OF THE PAGES OF FOLDED TILES COME BACK AS A PAGE (F-610,
    /// 브러시/렌더링 2026-11-27 — 🗣️유저 F-610-Q5 「할수있는거 다하면서」):
    /// where the runs the other pages of folded tiles have free hold every
    /// tile lying on the one that holds the fewest granules, each moves
    /// there — its name stays, its bytes move, as a fold's do (the
    /// module's head) — and that page, lying empty, is given back; again
    /// while one is so emptied. What a rest asks once none is next to
    /// fold ([`Pool::folds_next_unwaited`]). ↩️Till then such a page went
    /// only once its last tile was let go: 🔬the main PC, master
    /// e8eeafa1c, a copy of the user's line art opened, its band filled,
    /// played and rested — 30.6 MiB of the pictures' pool free in the
    /// gaps of its pages of folded tiles, about a page of them.
    ///
    /// The copies go to the engine's thread behind what it was handed
    /// before, so whatever is handed after reads each tile where it lies
    /// now; what was handed before reads the page it lay on, by a hold of
    /// its own on that buffer. ⛔The page emptied takes none of the tiles
    /// moved, and goes before any place it gave up is handed out.
    ///
    /// 🚨AGAIN ONLY WHERE THE LAST PAGE WENT: one that was not emptied
    /// ends the gathering. 🔬2026-11-27, a mutant that let a tile move
    /// onto its own page: the page never emptied, the loop asked it again
    /// without end, each round handing the engine's thread more copies —
    /// the main PC's commit limit (about 101 GB) went, and its services
    /// with it.
    fn gathers_the_folded_pages(&mut self, engine: &Engine) {
        while let Some((page, lying)) = self.folded_page_to_empty() {
            self.empties_the_folded_page(engine, page, &lying);
            self.gives_back_where_no_tile_lies(engine);
            if self.pages[page].is_some() {
                return;
            }
        }
    }

    /// The page of folded tiles that holds the fewest granules, and each
    /// tile lying on it ([`Pool::lying_on`]) — where the runs the other
    /// such pages have free hold them all, given as a settle gives them
    /// ([`run_taken`]); none where they do not.
    fn folded_page_to_empty(&self) -> Option<(usize, Vec<(TileAt, TileAt)>)> {
        let arenas: Vec<(usize, &Arena)> = self
            .pages
            .iter()
            .enumerate()
            .filter_map(|(page, book)| match book {
                Some(Page::Folded(arena)) if !arena.is_empty() => Some((page, arena)),
                Some(Page::Folded(_) | Page::Tiles(_)) | None => None,
            })
            .collect();
        let &(page, fewest) = arenas.iter().min_by_key(|(_, arena)| arena.held_bytes())?;
        let lying = self.lying_on(page);
        let mut free: Vec<Vec<(u32, u32)>> =
            arenas.iter().filter(|&&(other, _)| other != page).map(|(_, arena)| arena.free.clone()).collect();
        let holds = lying.iter().all(|&(_, place)| {
            let takes = Takes::lying_at(place, fewest);
            free.iter_mut().any(|runs| run_taken(runs, takes).is_some())
        });
        (holds && lying.len() == fewest.held.len()).then_some((page, lying))
    }

    /// Each held tile that lies on page `page`: its name, and its place
    /// there.
    fn lying_on(&self, page: usize) -> Vec<(TileAt, TileAt)> {
        let mut lying = Vec::new();
        for (named, book) in self.pages.iter().enumerate() {
            let Some(slots) = book.as_ref().and_then(Page::slots) else {
                continue;
            };
            for (slot, &word) in slots.lying.iter().enumerate() {
                let place = TileAt::of_word(word).filter(|place| usize::from(place.page) == page);
                if let Some(place) = place.filter(|_| slots.holds[slot] > 0) {
                    lying.push((TileAt { page: named as u16, slot: slot as u16 }, place));
                }
            }
        }
        lying
    }

    /// Moves each tile `lying` names off page `page` — one of folded
    /// tiles — to the first other such page with a run that holds it
    /// ([`Pool::folded_room`]), its slot's book saying it lies there
    /// ([`Pool::lies_at`]), and hands the engine's thread the copies of
    /// their bytes.
    fn empties_the_folded_page(&mut self, engine: &Engine, page: usize, lying: &[(TileAt, TileAt)]) {
        let mut moves = Vec::new();
        for &(named, from) in lying {
            let (first, takes, stamp) = match &self.pages[page] {
                Some(Page::Folded(arena)) => {
                    let first = lies_from(from);
                    (first, Takes::lying_at(from, arena), arena.stamps[first as usize])
                }
                Some(Page::Tiles(_)) | None => unreachable!("a page of folded tiles"),
            };
            let to = self.folded_room(takes, stamp, Some(page)).expect("a run counted to hold it");
            if let Some(Page::Folded(arena)) = &mut self.pages[page] {
                arena.let_go(first);
            }
            self.lies_at(named, to.word());
            moves.push((from, to, takes.granules()));
        }
        let handed = Sent((engine.clone(), self.buffers.clone(), moves));
        engine.posted(move || {
            let (engine, pages, moves) = handed.taken();
            let mut encoder = engine
                .device()
                .create_command_encoder(&wgpu::CommandEncoderDescriptor::default());
            let at = |place: TileAt| u64::from(lies_from(place)) * GRANULE_BYTES;
            let moved = |&(from, to, granules): &(TileAt, TileAt, u16)| Copied {
                from: (&pages[usize::from(from.page)], at(from)),
                into: (&pages[usize::from(to.page)], at(to)),
                bytes: u64::from(granules) * GRANULE_BYTES,
            };
            copied(&mut encoder, moves.iter().map(moved));
            engine.queue.submit([encoder.finish()]);
            Some(())
        });
    }

    /// The tiles a fold is next handed — held, lying as they are, and
    /// handed to none as they are ([`Slots::to_fold`]), on a page that is
    /// not the pool's room ([`Pool::room_page`]) —, a page's before
    /// the next page's and `most` at most: no more than a page of folded
    /// tiles holds at the most each may take — a tile whole
    /// ([`Takes::Whole`]) —, so the one page a fold has made holds them
    /// whatever they fold to ([`Room`]).
    ///
    /// None while no folded place was let go since a settle last left a
    /// tile for want of one ([`Pool::settles_unwaited`]) and the pool
    /// may make no page: handed over again as the pool stands it would
    /// fold to find none again, at every rest. 🔢브러시/렌더링's guard
    /// (11-19), no rule of the fold's: a smaller tile that a run left
    /// would hold waits with it, till a folded place is let go or the
    /// pool may make a page.
    pub(crate) fn to_fold(&self, most: usize) -> Vec<TileAt> {
        if self.left_for_room == Some(self.folded_let_gos) && !self.folded_page_may_come() {
            return Vec::new();
        }
        let most = most.min((self.folded_page_bytes() / TILE_BYTES) as usize);
        let room = self.room_page();
        let pages = self.pages.iter().enumerate().filter(|&(page, _)| Some(page) != room);
        let slots = pages.filter_map(|(page, book)| Some((page as u16, book.as_ref()?.slots()?)));
        let tiles = slots.flat_map(|(page, slots)| {
            let to_fold = move |slot: usize| slots.to_fold(slot).map(|_| TileAt { page, slot: slot as u16 });
            (0..slots.holds.len()).filter_map(to_fold)
        });
        tiles.take(most).collect()
    }

    /// Hands the engine's thread a fold of the tiles named at `places` —
    /// those a fold is to take ([`Slots::to_fold`]): held, as they are and
    /// handed to none before; the rest are passed over — by the kernels
    /// `fold`, its caller waiting for none of it ([`Engine::posted`]):
    /// `told` is called from
    /// a thread of the engine's once the GPU has said what each folds to
    /// and the page their places need is made ([`Room`]), with whether
    /// they folded — the caller's then to settle
    /// ([`Pool::settles_unwaited`]). How many it handed over; none, and
    /// `told` is not called.
    ///
    /// A TILE IS READ BEHIND EVERY PUT HANDED OVER BEFORE ITS FOLD: a slot
    /// is handed out with its put ([`Pool::lands_unwaited`]) or written
    /// before its verb returns, and what is handed to the engine's thread
    /// unwaited runs in the order it was handed, through a compile too
    /// (`EngineThread::stands_aside`). One whose put failed folds to
    /// whatever its slot holds, as it reads there; its holder lets it go
    /// where it is told so. ↩️Till the verbs came (11-19) this said the
    /// namer was to know its tiles written — of an order nobody had read.
    ///
    /// THE KERNELS ARE HANDED IN, COMPILED, and the body makes none: a
    /// body handed over unwaited keeps its turn through a compile, the
    /// jobs behind it waiting, and what it compiles is counted on its
    /// caller's thread ([`Engine::posted`]) — the UI's, which the app
    /// holds at none. A tile lies folded only by a fold, so the read
    /// that first meets one ([`Pool::gathered`]) finds the unfold kept
    /// by the engine: the two are compiled as one ([`Fold::new`]).
    ///
    /// # Safety
    /// `fold` is alive till `told` is called; `told` is one any thread
    /// may call.
    pub(crate) unsafe fn folds_unwaited(
        &mut self,
        engine: &Engine,
        fold: *const Fold,
        places: &[TileAt],
        told: FoldTold,
    ) -> usize {
        let mut tiles = Vec::new();
        for &at in places {
            let slot = usize::from(at.slot);
            let Some(slots) = self.slots_at_mut(at) else {
                continue;
            };
            let Some(stamp) = slots.to_fold(slot) else {
                continue;
            };
            slots.asked_to_fold[slot] = stamp;
            tiles.push((at, stamp));
        }
        if tiles.is_empty() {
            return 0;
        }
        let count = tiles.len();
        let room = Room { runs: self.folded_runs(), page: self.folded_page_to_come(), ahead: self.folded_ahead.clone() };
        let handed = Sent((engine.clone(), fold, self.buffers.clone(), tiles, self.foldings.clone(), room));
        engine.posted(move || {
            let (engine, fold, pages, tiles, foldings, mut room) = handed.taken();
            let places: Vec<TileAt> = tiles.iter().map(|&(at, _)| at).collect();
            let pages_of = engine.clone();
            let then = move |folded: Option<Folded>| {
                let page = folded.as_ref().and_then(|folded| {
                    let (takes, page) = ((0..tiles.len()).map(|tile| Takes::of(folded.granules(tile))), room.page);
                    page.filter(|_| !room.holds(takes))
                });
                let worked = folded.is_some();
                // Kept failed, too: the settle takes back that its
                // tiles were handed to a fold.
                foldings.held().push(Batch { tiles, folded });
                // Told behind the page, where one is asked for: the
                // settle the telling brings finds it made.
                let asked = page.is_some_and(|(bytes, within)| {
                    let page = ("pool page of folded tiles", bytes);
                    let told = Arc::clone(&told);
                    room.ahead.asked_of(&pages_of, page, within, move || told(worked))
                });
                if !asked {
                    told(worked);
                }
            };
            // 🚨THE ENGINE'S THREAD WAITS FOR NO GPU HERE, and goes on
            // to the job behind this one — a stroke's dab: what the
            // tiles fold to is told on a thread of the engine's waits
            // ([`Fold::folded_then`]).
            // SAFETY: alive till `told` is called (the function's contract).
            unsafe { &*fold }.folded_then(&engine, &pages, &places, then);
            // ⛔Not a body that failed, whatever it folded: its caller's
            // next done would fail by it ([`Engine::posted`]) — a
            // screen's frame, for tiles that stay as they are and read
            // as they did. `told` says it.
            Some(())
        });
        count
    }

    /// [`Pool::folds_unwaited`] of the tiles next to fold — `most` of
    /// them at most ([`Pool::to_fold`]). Where none is next and a page
    /// made ahead stands beside a room half a page from needing it,
    /// that page is the room from here and the tiles of the one that
    /// was are next ([`Pool::rooms_on_the_page_ahead`]); and with none
    /// to fold, what the last settle could not give back goes: a page
    /// whose last tile lying on it was let go since, and one of folded
    /// tiles whose tiles the others' gaps hold
    /// ([`Pool::gathers_the_folded_pages`]). What a rest asks
    /// of a pool, the cels' (`gpu_engine_pool_fold`) and the pictures'
    /// (`Pictures::folds_at_rest`) alike.
    ///
    /// # Safety
    /// As [`Pool::folds_unwaited`]'s.
    pub(crate) unsafe fn folds_next_unwaited(
        &mut self,
        engine: &Engine,
        fold: *const Fold,
        most: usize,
        told: FoldTold,
    ) -> usize {
        let mut tiles = self.to_fold(most);
        if tiles.is_empty() && self.rooms_on_the_page_ahead(engine) {
            tiles = self.to_fold(most);
        }
        if tiles.is_empty() {
            self.gives_back_where_no_tile_lies(engine);
            self.gathers_the_folded_pages(engine);
        }
        // SAFETY: the function's contract is that one's.
        unsafe { self.folds_unwaited(engine, fold, &tiles, told) }
    }

    /// Gives each tile the folds told have folded a place of its own on a
    /// page of folded tiles — the first with a run that holds it, the page
    /// made ahead for them among these ([`Pool::folded_page_taken`]) —,
    /// hands the engine's thread the copy of its words there — of its
    /// bytes, where it folds to more than a folded tile takes
    /// ([`Takes::Whole`]) —, and says in its slot's book that it lies
    /// there: whatever names it from here on reads it there, behind the
    /// copy. Waits for nothing, the pages' thread neither ([`Room`]). How
    /// many it settled.
    ///
    /// Passed over, to stay as they are: one let go, or let go and its
    /// slot handed out again, since the fold was asked — told by its stamp
    /// —; one settled already; and, a fold's to take again
    /// ([`Pool::to_fold`]), one no page has a run for and those of a fold
    /// that failed. ⛔Not every tile from the first that found none (the
    /// first cut, 11-19): a smaller one behind it has its run on a page
    /// made, and a rule that leaves it out is nobody's.
    pub(crate) fn settles_unwaited(&mut self, engine: &Engine) -> usize {
        self.folded_page_taken(engine);
        let batches = std::mem::take(&mut *self.foldings.held());
        // With nothing folded to settle, nothing is said of the room: a
        // tile the last settle left waits on as it did.
        if batches.is_empty() {
            return 0;
        }
        let (mut settled, mut left) = (0, false);
        for Batch { tiles, folded } in batches {
            let (mut writes, mut moves) = (Vec::new(), Vec::new());
            for (index, &(at, stamp)) in tiles.iter().enumerate() {
                if self.as_it_is(at) != Some(stamp) {
                    continue;
                }
                // A fold that failed left its tiles as they are, a
                // fold's to take again: a device short of memory
                // refuses one, and is the device a fold serves
                // (🗣️관제 2026-11-15 05:09: 「메모리가 없을 때는 드물지
                // 않다」). Its caller is told it failed, and asks for no
                // more till its next rest.
                let Some(folded) = &folded else {
                    self.next_again(at);
                    continue;
                };
                let takes = Takes::of(folded.granules(index));
                let Some(to) = self.folded_room(takes, stamp, None) else {
                    self.next_again(at);
                    left = true;
                    continue;
                };
                self.lies_at(at, to.word());
                match takes {
                    Takes::Folded(_) => writes.push((index, to)),
                    Takes::Whole => moves.push((at, to)),
                }
            }
            settled += writes.len() + moves.len();
            // What was folded goes to the engine's thread whether a tile
            // of it was given a place or not: its words are a buffer, and
            // a buffer let go is the driver's. ⚠️No test tells where one
            // is let go.
            let Some(folded) = folded else {
                continue;
            };
            let handed = Sent((engine.clone(), self.buffers.clone(), folded, writes, moves));
            engine.posted(move || {
                let (engine, pages, folded, writes, moves) = handed.taken();
                copies_submitted(&engine, &pages, &folded, &writes, &moves)
            });
        }
        self.left_for_room = left.then_some(self.folded_let_gos);
        self.gives_back_where_no_tile_lies(engine);
        settled
    }

    /// Takes back that the tile named `at` — one that lies as it is —
    /// was handed to a fold: the next takes it ([`Pool::to_fold`]).
    fn next_again(&mut self, at: TileAt) {
        let slots = self.slots_at_mut(at).expect("a tile as it is lies in a slot");
        slots.asked_to_fold[usize::from(at.slot)] = 0;
    }

    /// The stamp of the tile named `at` where it is held and lies as it
    /// is ([`Slots::as_it_is`]); none for a name of no slot.
    fn as_it_is(&self, at: TileAt) -> Option<u64> {
        self.slots_at(at)?.as_it_is(usize::from(at.slot))
    }

    /// The slots of the page of tiles `at` names; none where it names no
    /// such page.
    fn slots_at(&self, at: TileAt) -> Option<&Slots> {
        self.pages.get(usize::from(at.page))?.as_ref()?.slots()
    }

    fn slots_at_mut(&mut self, at: TileAt) -> Option<&mut Slots> {
        self.pages.get_mut(usize::from(at.page))?.as_mut()?.slots_mut()
    }

    /// Says in its slot's book where the tile named `at` lies — `lies` its
    /// folded place's word, or [`NO_TILE`] for its slot. 🚨THE ONE PLACE
    /// a slot's `lying` is written (`shared/one_name_to_a_place.rs` reads
    /// the source for another): what was taken of the books before says
    /// another number from here on ([`Lying::as_of`]), and what was laid
    /// by it is laid anew.
    pub(super) fn lies_at(&mut self, at: TileAt, lies: u32) {
        let slots = self.slots_at_mut(at).expect("a tile is named by a slot of a page of tiles");
        Arc::make_mut(&mut slots.lying)[usize::from(at.slot)] = lies;
        self.lying_as_of = moved();
    }

    /// A place for a tile of `stamp` that takes `takes`, on the first page
    /// of folded tiles with a run that holds it — but page `off`, the one
    /// a tile moves off ([`Pool::gathers_the_folded_pages`]) —; none where
    /// no page made has one. A page just made has: it is a tile's bytes at
    /// least.
    fn folded_room(&mut self, takes: Takes, stamp: u64, off: Option<usize>) -> Option<TileAt> {
        let mut arenas = self.pages.iter_mut().enumerate().filter_map(|(page, book)| match book {
            Some(Page::Folded(arena)) if Some(page) != off => Some((page, arena)),
            Some(Page::Folded(_) | Page::Tiles(_)) | None => None,
        });
        arenas.find_map(|(page, arena)| {
            let first = arena.taken(takes, stamp)?;
            Some(takes.place(page as u16, first))
        })
    }

    /// The bytes of a page of folded tiles: a page of tiles',
    /// [`MOST_FOLDED_PAGE_BYTES`] at most.
    fn folded_page_bytes(&self) -> u64 {
        self.page_bytes().min(MOST_FOLDED_PAGE_BYTES)
    }

    /// The free runs of each page of folded tiles, a page's after
    /// another's, as they stand: what a fold's body counts on
    /// ([`Room::holds`]), in the order a settle asks the pages
    /// ([`Pool::folded_room`]).
    fn folded_runs(&self) -> Vec<Vec<(u32, u32)>> {
        let runs = |book: &Option<Page>| match book {
            Some(Page::Folded(arena)) => Some(arena.free.clone()),
            Some(Page::Tiles(_)) | None => None,
        };
        self.pages.iter().filter_map(runs).collect()
    }

    /// The page of folded tiles the pool may make next — its bytes, and
    /// the bounds it is made within grown by how many —; none where it may
    /// make none: a `TileAt` names no page more, asked here on the
    /// caller's thread ([`Pool::claimed`] says what asking another thread
    /// that cost).
    ///
    /// 🚨NOT HELD TO THE POOL'S OWN LINE ([`Pool::set_most_bytes`]), ONLY
    /// TO THE BUDGET ([`Bounds::past_its_line`]): the line keeps the
    /// pool's bytes down, and a fold is what brings them down — its page
    /// refused at the line, a pool that stands there stands there for
    /// good. Its tiles left for want of a place are handed to no fold
    /// again till a folded place is let go ([`Pool::to_fold`]), and
    /// nothing lets one go. 🔢브러시/렌더링's (2026-11-20, said on
    /// F-610); no rule of the user's — theirs is F-610-Q5, 「할수있는거
    /// 다하면서」.
    ///
    /// 🔬A Surface Pro 11 (검증/서피스, 2026-11-20, FNK_02 opened and
    /// left alone, a release build, three runs): the pool stood at
    /// 1,440 MiB — eleven pages of tiles and one of folded tiles — for
    /// as long as it was watched in two of them, 70 s and 200 s, where
    /// the build before came to 320 MiB within a second of its band's
    /// end. Its line is 1,440.7 MiB — 512 MiB by its allowance, the
    /// 16,230.4 MB its memory tab says (half its RAM), over the laws'
    /// 5,768 —: a second page of folded tiles, at 1,472, is past it.
    /// The build before folded once the band had
    /// filled, and its first such page took four pages' tiles and more
    /// before it was full; that day's folds as the band fills
    /// (`EngineTileLedger._foldBeforeLong`) had filled it by the band's
    /// end. The main PC's line is 2,170.8 MiB, which nothing measured
    /// there came near; kept to 289 MiB there (a widget test, S5_BA cut
    /// 352 opened and left alone), the pool stood at 288 MiB — two
    /// pages of tiles and one of folded tiles — for the 11 s it was
    /// watched past its band's end, and with this came to 192 MiB
    /// within 1.1 s of it.
    ///
    /// ⚠️Past the line by a page of tiles' bytes at the most, and while
    /// a fold is under way: tiles are handed over a page's before the
    /// next page's ([`Pool::to_fold`]), and a page whose every tile lies
    /// folded is given back — after as many pages of folded tiles as
    /// hold its tiles whole, where none of them folds.
    ///
    /// ↩️Till then none was made, nor one made ahead taken
    /// ([`Pool::folded_page_taken`]), past the pool's bytes (11-19, mine
    /// as well): a pool is at its line where its store filled it, which
    /// is where a fold has the most to give back.
    fn folded_page_to_come(&self) -> Option<(u64, (Bounds, u64))> {
        let bytes = self.folded_page_bytes();
        self.next_page().ok()?;
        Some((bytes, (self.bounds().past_its_line(), bytes)))
    }

    /// Whether a fold handed over as the pool stands could have a page
    /// made for its tiles: the pool may make one
    /// ([`Pool::folded_page_to_come`]), and none was refused within the
    /// bounds it has now ([`Ahead::Refused`]).
    fn folded_page_may_come(&self) -> bool {
        let refused = |asked| matches!(&*self.folded_ahead.held(), Ahead::Refused(refused) if *refused == asked);
        self.folded_page_to_come().is_some_and(|(_, (bounds, _))| !refused(bounds.asked()))
    }

    /// Puts the page of folded tiles made ahead ([`Room`]) in the books —
    /// where it was made against the budget the pool keeps to now, as a
    /// page of tiles made ahead is taken ([`Pool::claimed`]): one made
    /// against another goes, on the pages' thread. Past the pool's own
    /// line too ([`Pool::folded_page_to_come`]).
    fn folded_page_taken(&mut self, engine: &Engine) {
        let now = self.next_page().ok();
        let made = now.and_then(|given_back| Some((given_back, self.folded_ahead.taken_as(self.bounds().asked())?)));
        if let Some((given_back, page)) = made {
            // Of the buffer's bytes: made ahead at the size a page had then
            // (`tiles_page`, pool/mod.rs).
            let book = Page::Folded(Arena::of((page.size() / GRANULE_BYTES) as u32));
            self.page_put(given_back, page, book);
        }
        let_go_on_the_pages_thread(engine, self.folded_ahead.taken());
    }

    /// Lets the place `lies` names on a page of folded tiles go: its run
    /// free for the next tile settled — and counted, for the fold that
    /// waits for a place ([`Pool::to_fold`]). Nothing where it names none.
    pub(super) fn folded_let_go(&mut self, lies: TileAt) {
        let Some(Some(Page::Folded(arena))) = self.pages.get_mut(usize::from(lies.page)) else {
            return;
        };
        arena.let_go(lies_from(lies));
        self.folded_let_gos += 1;
    }

    /// Copies the tiles named at `places`, each held, into `into` — a
    /// tile's bytes each, in order — and submits ([`Gathering::gathered_into`]).
    pub(super) fn gathered(&self, engine: &Engine, places: &[TileAt], into: &wgpu::Buffer) -> Option<()> {
        self.gathering(places).gathered_into(engine, into)
    }

    /// The tiles named at `places`, each held, as the books say they lie
    /// now — held apart from the pool for the thread that gathers them
    /// ([`Pool::read_out_then`]).
    pub(super) fn gathering(&self, places: &[TileAt]) -> Gathering {
        Gathering {
            pages: self.buffers.clone(),
            lying: places.iter().map(|&at| self.lies(at)).collect(),
            fold: Arc::clone(&self.fold),
        }
    }
}

/// Tiles to gather, held apart from their pool ([`Pool::gathering`]): its
/// pages as they stood, where each tile lay on them, and the pool's unfold
/// — what is read where the books are not, as a landing's write is
/// (`Writing`).
pub(crate) struct Gathering {
    pages: Vec<wgpu::Buffer>,
    lying: Vec<TileAt>,
    fold: Arc<OnceLock<Option<Fold>>>,
}

impl Gathering {
    /// Copies the tiles into `into` — a tile's bytes each, in order — and
    /// submits: one as it is off its slot, one that lies folded unfolded on
    /// the GPU first (`fold/unfold.wgsl`), the unfold compiled where a read
    /// first meets one. What is read of the pool is a tile's bytes,
    /// whatever it lies as.
    pub(crate) fn gathered_into(&self, engine: &Engine, into: &wgpu::Buffer) -> Option<()> {
        gathered_as_they_lie(engine, &self.pages, &self.lying, into, |encoder, folded| {
            let fold = kept_or_made(&self.fold, || Fold::new(engine)).as_ref()?;
            fold.unfolded(engine, encoder, &self.pages, folded)
        })
    }
}

/// Copies the tiles lying at `lying` on `pages` into `into` — a tile's
/// bytes each, in order — and submits: one as it is off its slot, those
/// that lie folded handed to `unfold` first, which encodes their bytes
/// side by side in a buffer of its own. What a pool reads of its tiles
/// ([`Pool::gathered`]), and what a landing's tiles are told of once put
/// (`landing::put_already`) — the pool's pages, there, as they stood
/// where it was asked, with no fold to hand.
pub(crate) fn gathered_as_they_lie(
    engine: &Engine,
    pages: &[wgpu::Buffer],
    lying: &[TileAt],
    into: &wgpu::Buffer,
    unfold: impl FnOnce(&mut wgpu::CommandEncoder, &[TileAt]) -> Option<wgpu::Buffer>,
) -> Option<()> {
    let mut encoder = engine
        .device()
        .create_command_encoder(&wgpu::CommandEncoderDescriptor::default());
    let (mut as_they_are, mut folded) = (Vec::new(), Vec::new());
    for (to, &at) in (0..).step_by(TILE_BYTES as usize).zip(lying) {
        match at.as_it_is() {
            Some(from) => {
                let page = &pages[usize::from(at.page)];
                as_they_are.push(Copied { from: (page, from), into: (into, to), bytes: TILE_BYTES });
            }
            None => folded.push((to, at)),
        }
    }
    copied(&mut encoder, as_they_are);
    if !folded.is_empty() {
        let places: Vec<TileAt> = folded.iter().map(|&(_, at)| at).collect();
        let unfolded = unfold(&mut encoder, &places)?;
        let out = |(from, &(to, _))| Copied { from: (&unfolded, from), into: (into, to), bytes: TILE_BYTES };
        copied(&mut encoder, (0..).step_by(TILE_BYTES as usize).zip(&folded).map(out));
    }
    engine.queue.submit([encoder.finish()]);
    Some(())
}
