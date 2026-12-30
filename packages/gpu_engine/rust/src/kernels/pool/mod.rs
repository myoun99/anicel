//! The tile pool — where a cel's tiles are stored on the engine
//! (gpu-canonical-store 1a ①, 브러시/렌더링 11-05 11:45; ④ 13:19): pages of
//! straight RGBA8 128² tiles, a tile a slot, named (page, slot) by a
//! [`TileAt`] — the pages every pass binds and the write path copies to. A
//! page holds what one binding does, 128 MiB at most (2048 tiles at
//! WebGPU's least binding). A cel's tiles go to a page of its own first,
//! then to any page with a slot free, and a page is made only where none
//! has one: a cel stored at once lies on a page or two, and the cels a
//! frame shows on the few pages their tiles fill — on a device that binds
//! few pages a pass, the passes a composite takes.
//!
//! ↩️A cel kept to pages of its own (1a ④, 11-05) until it was measured in
//! the app (캔버스 베이스, gpu-canonical-store 11-08 02:54 — the Surface,
//! S5_BA cut 352): each cel of 17 to 240 tiles opened a page of 128 MiB,
//! nine of them filled 1152 MiB holding 399 of the cut's 8658 tiles, and a
//! frame of its 68 rows would have bound 68 pages. Its 8658 tiles, 541
//! MiB, fit on five.
//!
//! A held tile is never written over: a write takes a fresh slot (the write
//! path's `put` copies where it is told — no caller writes in place,
//! 캔버스 베이스 11-07 08:3x), and the slot it replaces is released. Holds
//! are counted here — a cel's map, an undo record, a stroke's result each
//! hold the slots they name — and a slot held by none is free. The slot
//! released last on a page is the next one it hands out, so a cel that
//! keeps replacing its tiles keeps to its pages. A page with every slot
//! free is the next one a cel needs, and stays made till its store gives
//! back what nobody holds ([`Pool::give_back`] — the memory warning, a
//! project closed, its budget falling under the pages made): making a
//! page is 44 to 89 ms (캔버스 베이스, gpu-canonical-store 11-08 02:54), a
//! lag each time a cut was opened again were pages given back as they
//! emptied.
//!
//! A pool makes no page past the bytes it is given, past the budget the OS
//! gives this process — or the one it is told to keep to instead —, nor one
//! the driver refuses: it is [`Full`], one answer to all three, and its
//! store cools a cel — reads its tiles back, releases them — and asks again
//! (gpu-canonical-store 11-07 09:00, 관제 09:04: 「한 증상에 법 하나」).
//!
//! The next page is made ahead of the tile that needs it — on a thread of
//! its own, waited for by none — once less than half a page is free, and
//! the store takes it with no wait ([`Pool::make_a_page_ahead`]).
//!
//! The app stores through the C ABI below (connection-round-checklist B,
//! screen-on-the-engine): tiles it holds on the CPU, each in a fresh slot
//! of a cel, and back to the pool when it lets one go. A full pool is
//! answered by the app's ledger (lib/src/native/engine_tile_ledger.dart):
//! it lets go the slots of tiles whose bytes it holds and no call of its
//! holds, as the app's tile pictures were, then reads to RAM the tiles the
//! engine alone holds and lets those slots go, and stores what a call holds
//! past the bytes it gives and, last, past the OS's budget. ↩️Till 11-10 it
//! did the first alone and the 11-07 law above stood only in these notes: a
//! tile the engine alone held kept its slot, and at the OS's line a landing
//! had none.

mod folded;
#[cfg(test)]
pub(crate) mod folded_tests;
#[cfg(test)]
mod tests;

use std::collections::HashMap;
use std::sync::atomic::{AtomicU8, AtomicU32, AtomicU64, Ordering};
use std::sync::{Arc, Mutex, MutexGuard, OnceLock, PoisonError, Weak};

use crate::device::{Encoding, Engine, NoWaitHeld, Sent, let_go, let_go_unwaited};
use crate::fail;
use crate::kernels::composite::{FOLDED, MadeOf, NO_TILE, TILE, TILE_BYTES, TileAt};
use crate::kernels::fold::Fold;
use crate::kernels::export::abi::{Readout, readout_to_come};
use crate::kernels::shared::room;
use crate::kernels::write::Write;
use crate::platform::{self, VideoMemory};
use crate::told::Listener;

pub(crate) use folded::{FoldTold, Lying, Taken, gathered_as_they_lie, told_by};
use folded::{Arena, Foldings};

/// The most a page holds where a binding holds more (1a ④).
const MOST_PAGE_BYTES: u64 = 128 << 20;
/// The most a page of the pictures' pool holds ([`Pictures`]): a 4K
/// canvas's tiles — 3840 × 2160 lies on 30 × 17 = 510 tiles, and this is
/// 512.
///
/// ⛔Not the cels' 128 MiB: a page is made whole for the first picture,
/// and the slots of it no picture holds are bytes the app has for
/// nothing — a blank project's pictures are a few MiB. 🔬Main PC, RTX 4080,
/// DX12, a blank project's first strokes (2026-11-13, an allocator that
/// says each block it makes): at 128 MiB the pictures' first page took a
/// new 256 MiB block of the device's allocator beside the cels' first
/// page — 512 to 768 MiB reserved.
// ⏳My number, not measured against the passes a show takes where a
// picture's tiles lie on more pages: to be settled from the Surface's
// probe (H57).
const MOST_PICTURE_PAGE_BYTES: u64 = 32 << 20;
/// The first page of the pictures' pool: each page of tiles after it
/// twice the one before, to [`MOST_PICTURE_PAGE_BYTES`] — 2, 4, 8, 16
/// and 32 MiB, then 32 MiB a page ([`Pool::slots`]).
///
/// 🗣️관제 2026-12-12 22:26 (card an-empty-project-already-holds-1-8-gb):
/// 「그림 풀 페이지 2·4·8·16·32 MiB 로 키우기 — 한다(구형 기기 바닥값 · 26
/// MiB)」 — a light project's pictures take the pages they fill, not a 4K
/// canvas's first. ⚖️What it costs: a picture past the first pages lies
/// over more of them, each bound by a pass that reads it; the landing
/// line has the counts and frame times before and after, and the Galaxy
/// Tab's GLES is measured on the next build — it goes back where a frame
/// takes noticeably longer.
const FIRST_PICTURE_PAGE_BYTES: u64 = 2 << 20;
/// The pages a pool may have: a `TileAt` names each by a u16.
const MOST_NAMED: usize = u16::MAX as usize + 1;

/// The tiles a batch of the pictures' folds at a rest takes
/// ([`Pictures::rests`]): what the engine's thread is held for at a time —
/// the cels' batch (`EngineTileLedger.foldBatch`). 🔢브러시/렌더링's pick
/// (2026-11-21), to measure on the Surface.
const FOLD_BATCH: usize = 64;
/// The slots a page may have: a `TileAt` names each by a u16 under the
/// bit that says a folded tile's ([`FOLDED`]), so no slot of a tile as it
/// is reads as a folded one's.
const MOST_SLOTS: usize = FOLDED as usize;

/// The budget a pool keeps to in place of the OS's till one is set
/// ([`Pool::set_budget_instead`]): none — the OS's — in the app.
#[cfg(not(test))]
const BUDGET_TILL_ONE_IS_SET: Option<u64> = None;

/// cargo test's pool keeps to no budget but its own bytes till a test sets
/// one: the test's numbers, never the machine's as it happens to stand.
///
/// 🗣️관제 2026-11-16 (pool-tests-ride-the-os-vram-budget): 「시험은 기계의
/// 살아 있는 상태에 기대지 않는다 — OS 예산 자체를 재는 시험이 아니면 시험이
/// 쓰는 풀은 예산을 스스로 정한다」. The budget the OS gives this process
/// moves with whatever else runs: 🔬the main PC, 20:13 — 13.9 of 16 GB of
/// VRAM taken by the user's own app and other tests — and 29 tests of this
/// crate found a pool full at its first page, a landing of an unrelated
/// lane refused for it. Set here, where every pool is made, not test by
/// test. A test that keeps a pool to the OS's budget sets it so and says
/// `os` in its name (`kernels/shared/every_test_pool.rs`).
#[cfg(test)]
const BUDGET_TILL_ONE_IS_SET: Option<u64> = Some(u64::MAX);

/// A cel the pool stores tiles for — what names the pages its tiles go to
/// first.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) struct Cel(pub(crate) u32);

/// The pool makes no page more: past its bytes, past the OS's budget,
/// refused by the driver, or past what a `TileAt` names.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) struct Full;

/// What a page holds: tiles as they are, a slot each, or tiles folded,
/// each in as many granules as hold it — and whole, those that fold to
/// more than a folded tile takes (`folded.rs`).
enum Page {
    Tiles(Slots),
    Folded(Arena),
}

impl Page {
    /// Its slots, where it is a page of tiles.
    fn slots(&self) -> Option<&Slots> {
        match self {
            Self::Tiles(slots) => Some(slots),
            Self::Folded(_) => None,
        }
    }

    fn slots_mut(&mut self) -> Option<&mut Slots> {
        match self {
            Self::Tiles(slots) => Some(slots),
            Self::Folded(_) => None,
        }
    }

    /// Whether its buffer is its own: a page away has given it back
    /// ([`Slots::away`]).
    fn is_made(&self) -> bool {
        !matches!(self, Self::Tiles(Slots { away: true, .. }))
    }

    /// Each tile's stamp: by its slot, or by the granule it lies from.
    fn stamps(&self) -> Stamped {
        match self {
            Self::Tiles(slots) => Stamped::BySlot(slots.stamps.clone()),
            Self::Folded(arena) => Stamped::ByGranule(arena.stamps.clone()),
        }
    }
}

/// What a page of tiles' slots hold.
struct Slots {
    /// Each slot's holds; a slot of none is free.
    holds: Vec<u32>,
    /// The free slots, the one released last at the end.
    free: Vec<u16>,
    /// The cel whose tiles go to it first; none while every slot is free.
    cel: Option<Cel>,
    /// Each slot's stamp: the pool's count of slots handed out as it was
    /// handed out last ([`Pool::fresh`]) — 0 for one never handed out.
    /// Shared with the [`Stamps`] taken of it, and copied where a slot is
    /// handed out while one of them stands.
    stamps: Arc<Vec<u64>>,
    /// Where each slot's tile lies folded, as a tile's word — [`NO_TILE`]
    /// for one that lies in its slot as it is (`folded.rs`). Shared with
    /// the [`Lying`] taken of it, and copied where a tile is settled
    /// while one of them stands.
    lying: Arc<Vec<u32>>,
    /// The stamp of the tile each slot held as it was last handed to a
    /// fold ([`Pool::folds_unwaited`]) — 0 for one handed to none, left
    /// for want of a place, or left by a fold that failed: a tile is
    /// folded once, and what its slot is handed out to next is another
    /// tile, told by its stamp. ⛔No mark cleared where a slot is handed
    /// out: a site that forgot would leave its tiles as they are for good.
    asked_to_fold: Vec<u64>,
    /// Whether the page is away: its buffer given back while its slots
    /// name tiles still, each lying on another page
    /// (`folded.rs`, `Pool::gives_back_where_no_tile_lies`). Its slots
    /// are bytes no more — none of them is handed out ([`Slots::room`])
    /// —, and the page is given back whole once the last of its tiles is
    /// let go ([`Pool::release`]).
    away: bool,
}

impl Slots {
    /// The slots a tile may be handed: the free ones, and none of a page
    /// away.
    fn room(&self) -> usize {
        if self.away { 0 } else { self.free.len() }
    }
}

/// What names the bytes of each tile a pool holds, as they were when it
/// was taken ([`Pool::stamps`]): a slot's stamp is its alone among every
/// slot the pool has handed out, and a held tile is never written over, so
/// two tiles of one stamp are the same bytes — a slot handed out again has
/// another. What a picture's tile is told by, with the steps laid on it
/// (composite's `Plan::made_of`): a (page, slot) alone names whatever was
/// stored there last.
///
/// 🗣️F-610 (유저 2026-11-18, in chat: 「셀 원본을 합쳐서 1048 인데 합성 그림이
/// 6000 인 게 아주 말이 안 되네 … 원본이 있는데 재생 소재를 만들 이유가
/// 없잖아」, and F-610-Q2 「같은 타일은 한 벌만」): a frame's picture kept a
/// tile of its own for every tile of its canvas, the ones no frame changes
/// among them.
#[derive(Clone)]
pub(crate) struct Stamps {
    /// The pool they are of ([`Pool::id`]): a stamp is a slot's alone
    /// among its own pool's.
    pool: u64,
    pages: Vec<Option<Stamped>>,
}

/// A page's stamps as they were taken ([`Page::stamps`]): a slot's each on
/// a page of tiles, and on a page of folded tiles the stamp of the tile
/// lying from each granule.
#[derive(Clone)]
enum Stamped {
    BySlot(Arc<Vec<u64>>),
    ByGranule(Arc<Vec<u64>>),
}

impl Stamps {
    /// The pool they are of, one number a pool of this process.
    pub(crate) fn pool(&self) -> u64 {
        self.pool
    }

    /// The stamp of the tile at `at` — its slot's, or, where it lies on
    /// a page of folded tiles, that of the granule it lies from
    /// ([`folded::lies_from`]), which is the stamp of the slot that names
    /// it —; none where the pool had handed no such slot out.
    pub(crate) fn of(&self, at: TileAt) -> Option<u64> {
        let stamp = match self.pages.get(usize::from(at.page))?.as_ref()? {
            Stamped::BySlot(stamps) => stamps.get(usize::from(at.slot)),
            Stamped::ByGranule(stamps) => stamps.get(folded::lies_from(at) as usize),
        };
        stamp.copied().filter(|&stamp| stamp != 0)
    }
}

/// The pools made so far in this process: the next one's number is one
/// more ([`Pool::id`]).
static POOLS: AtomicU64 = AtomicU64::new(0);

pub(crate) struct Pool {
    /// Its number among the pools of this process, from 1: what its stamps
    /// are told apart from another pool's by ([`Stamps::pool`]).
    id: u64,
    buffers: Vec<wgpu::Buffer>,
    /// Each page's slots; none where the page was given back and the
    /// engine's stand-in is its buffer ([`Engine::no_page`]), as a
    /// `TileAt` names a page by its place.
    pages: Vec<Option<Page>>,
    /// The slots of its first page of tiles, each page after it twice the
    /// one before to [`Pool::most_slots`] ([`Pool::slots`]): the cels'
    /// pool's one size, the pictures' growing.
    first_slots: usize,
    most_slots: usize,
    most_pages: usize,
    most_bytes: u64,
    /// The budget kept to in place of the one the OS gives this process —
    /// the OS's where none ([`Pool::set_budget_instead`]).
    budget_instead: Option<u64>,
    cels: u32,
    /// The slots handed out so far: the next one's stamp is one more
    /// ([`Stamps`]).
    handed: u64,
    /// The places a store handed over unwaited held and its write did not
    /// fill ([`Writing::write`]), till its caller asks
    /// ([`gpu_engine_pool_unwritten`]).
    unwritten: Unwritten,
    /// The page made ahead of the store that needs it
    /// ([`Pool::make_a_page_ahead`]).
    ahead: Spare,
    /// The page of folded tiles made ahead of the settle that needs it
    /// (`folded.rs`, `Room`): taken, or let go, by the settle its fold's
    /// telling brings.
    folded_ahead: Spare,
    /// The folded places let go so far ([`Pool::folded_let_go`]).
    folded_let_gos: u64,
    /// What [`Pool::folded_let_gos`] was as a settle last left a tile for
    /// want of a place — none where the last left none: while the two
    /// are one, and no page may come, no fold is handed a tile
    /// ([`Pool::to_fold`]). ⛔No word set where room is out and cleared
    /// where it comes: what clears it is a count that moved, which no
    /// site forgets to say.
    left_for_room: Option<u64>,
    /// What the folds handed over unwaited have folded, till the books
    /// give each a place ([`Pool::settles_unwaited`]).
    foldings: Foldings,
    /// The unfold, compiled where a read first meets a tile that lies
    /// folded ([`Pool::gathered`]) — on the engine's thread, for a read
    /// handed there too ([`Pool::read_out_then`]).
    fold: Arc<OnceLock<Option<Fold>>>,
    /// The last move of a tile of its own ([`Pool::lies_at`]) — its
    /// making, till one moves —, by its number among every pool's
    /// (`folded::moved`): what a taking of where its tiles lie is told
    /// by ([`Lying::as_of`]).
    lying_as_of: u64,
}

/// The places stores handed over unwaited could not write, said where the
/// engine's thread learns it and taken where the store's caller asks.
#[derive(Clone, Default)]
struct Unwritten(Arc<Mutex<Vec<TileAt>>>);

impl Unwritten {
    fn held(&self) -> MutexGuard<'_, Vec<TileAt>> {
        self.0.lock().unwrap_or_else(PoisonError::into_inner)
    }
}

/// What a page is made within: the pool's bytes, the most it may make and
/// the budget kept to in place of the OS's — as the pool stood, for the
/// pages' thread to ask of a page made ahead ([`Pool::make_a_page_ahead`])
/// as it is asked of one a store waits for.
#[derive(Clone, Copy)]
struct Bounds {
    bytes: u64,
    most_bytes: u64,
    budget_instead: Option<u64>,
}

impl Bounds {
    /// Whether the pool's bytes grown by `grows` keep within them, and what
    /// this process uses — the OS's count, the pool's own bytes where it
    /// says none — grown so keeps within the budget: the one kept to
    /// instead where there is one, else the OS's where it says one.
    fn fits(self, memory: Option<VideoMemory>, grows: u64) -> bool {
        let used = memory.as_ref().map_or(self.bytes, |memory| memory.used);
        let budget = self.budget_instead.or(memory.as_ref().and_then(|memory| memory.budget));
        self.within_its_bytes(grows) && platform::within_budget(used, budget, grows)
    }

    fn within_its_bytes(self, grows: u64) -> bool {
        self.bytes + grows <= self.most_bytes
    }

    /// These, the pool's own line set aside — what a fold's page is
    /// made within (`folded.rs`, `Pool::folded_page_to_come`), and the
    /// page ahead of a pool past that line already
    /// ([`Pool::stands_past_its_line`]): the budget still.
    fn past_its_line(self) -> Self {
        Self { most_bytes: u64::MAX, ..self }
    }

    fn asked(self) -> Asked {
        Asked { bytes: self.bytes, budget_instead: self.budget_instead }
    }
}

/// What a page made ahead was asked against: the pool's bytes and the
/// budget kept to in place of the OS's, as they stood. Not the most it may
/// make: its taker asks that again on its own numbers ([`Pool::claimed`]).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
struct Asked {
    bytes: u64,
    budget_instead: Option<u64>,
}

/// The page made ahead of the store that needs it ([`Pool::make_a_page_ahead`]).
#[derive(Debug, Default)]
enum Ahead {
    #[default]
    Unasked,
    /// Handed to the pages' thread, not made yet.
    Making,
    Made(wgpu::Buffer, Asked),
    /// Refused by the budget or the driver, and not asked again as they
    /// were asked.
    ///
    /// ⏳NOT ASKED AGAIN WHILE THE HAND RESTS, where neither moves: a fold
    /// refused its page waits for the pool's bytes or the budget kept to
    /// to move, and what the OS counts of the process moves apart from
    /// both (card a-refused-fold-page-is-not-asked-again-while-the-hand-
    /// rests, closed as a record — 브러시/렌더링 2026-11-20, 관제 asked
    /// where it goes). 🔬No device met has refused one. Of the OS's budget
    /// only Windows tells any — Apple answers what is used and no budget,
    /// Android nothing (`platform::video_memory`) — and there the Surface
    /// stood 14,814 MB under its budget at its most (FNK_02, 42 pages
    /// asked, all granted — 서피스11 캔버스 베이스) and the main PC
    /// 14,597 MB (S5_BA cut 352, its band full). ⛔No rule of when to
    /// ask again, or of who asks in an app at rest, was written for a
    /// refusal nobody has met: where one is seen, the card opens again
    /// on its numbers.
    Refused(Asked),
}

/// [`Ahead`], where the pages' thread makes the page and the store's
/// caller takes it.
#[derive(Clone, Default)]
struct Spare(Arc<Mutex<Ahead>>);

impl Spare {
    fn held(&self) -> MutexGuard<'_, Ahead> {
        self.0.lock().unwrap_or_else(PoisonError::into_inner)
    }

    /// The page made ahead, taken — none left to take; none where none is
    /// made.
    fn taken(&self) -> Option<wgpu::Buffer> {
        self.taken_where(|_| true)
    }

    /// [`Spare::taken`] where the page was asked against the budget
    /// `asked` says is kept to in place of the OS's; none taken where it
    /// was asked against another.
    ///
    /// ⛔Not against the pool's bytes as they stood, which a refusal
    /// alone keeps ([`Ahead::Refused`]: asked again once they move). A
    /// page made within them is made, and the pool's pages come and go
    /// while it waits to be taken: a page of folded tiles is taken at a
    /// settle, and a page of tiles no tile lies on is given back there
    /// (`folded.rs`). ↩️Till those (F-610, 2026-11-19) the two were one
    /// question, a pool's bytes moving only as the page made ahead was
    /// taken — and with them on, a page asked for as a stroke passed half
    /// its page was let go where the stroke needed it, the page made
    /// anew with the stroke waiting.
    fn taken_as(&self, asked: Asked) -> Option<wgpu::Buffer> {
        self.taken_where(|made| made.budget_instead == asked.budget_instead)
    }

    fn taken_where(&self, take: impl Fn(&Asked) -> bool) -> Option<wgpu::Buffer> {
        let mut ahead = self.held();
        if !matches!(&*ahead, Ahead::Made(_, made) if take(made)) {
            return None;
        }
        let Ahead::Made(page, _) = std::mem::take(&mut *ahead) else { unreachable!("matched above") };
        Some(page)
    }

    /// The page made ahead, taken — and one being made called off: its
    /// making lets it go where it is made ([`Spare::made`]). A refusal
    /// stands.
    ///
    /// 🚨A PAGE BEING MADE IS CALLED OFF, NOT LEFT TO COME: made on a thread
    /// of its own, it can be made after a give-back that let go what was
    /// made — 🧪a pool given back to its stand-in held a page more once
    /// the making ended (`screen_tests.rs`, 2026-11-16). On the engine's
    /// thread a page asked for before the give-back was made before it.
    fn called_off(&self) -> Option<wgpu::Buffer> {
        let mut ahead = self.held();
        match std::mem::take(&mut *ahead) {
            Ahead::Made(page, _) => Some(page),
            Ahead::Unasked | Ahead::Making => None,
            refused @ Ahead::Refused(_) => {
                *ahead = refused;
                None
            }
        }
    }

    /// What the making of a page asked against `asked` ended in — the page,
    /// or none where it was refused —, kept where it is still asked for;
    /// where it was called off meanwhile ([`Spare::called_off`]), the page
    /// goes here.
    fn made(&self, page: Option<wgpu::Buffer>, asked: Asked) {
        let mut ahead = self.held();
        if matches!(&*ahead, Ahead::Making) {
            *ahead = page.map_or(Ahead::Refused(asked), |page| Ahead::Made(page, asked));
        }
    }

    /// Has the pages' thread ([`Engine::pages_posted`]) make `page` — its
    /// label and its bytes — within `bounds` grown by `grows`
    /// ([`Bounds::fits`], [`page_made`]), its caller waiting for none of it,
    /// and run `then` there once it is made or refused: where none is made
    /// or being made, and none was refused within these bounds
    /// ([`Ahead::Refused`]). Whether it was asked; where not, `then` is
    /// not run.
    ///
    /// 🚨ONE ASKING (2026-11-19): the page of tiles made ahead of a store
    /// ([`Pool::make_a_page_ahead`]) and the page of folded tiles made
    /// ahead of a settle (`folded.rs`, `Room`) are asked, made and refused
    /// alike — each a spare of its own, taken where its pool needs it.
    fn asked_of(
        &self,
        engine: &Engine,
        (label, bytes): (&'static str, u64),
        (bounds, grows): (Bounds, u64),
        then: impl FnOnce() + Send + 'static,
    ) -> bool {
        let asked = bounds.asked();
        let mut ahead = self.held();
        match &*ahead {
            Ahead::Unasked => {}
            Ahead::Refused(refused) if *refused != asked => {}
            Ahead::Making | Ahead::Made(..) | Ahead::Refused(_) => return false,
        }
        *ahead = Ahead::Making;
        drop(ahead);
        let handed = Sent((engine.clone(), self.clone()));
        engine.pages_posted(move || {
            let (engine, ahead) = handed.taken();
            let page = match bounds.fits(platform::video_memory(&engine.adapter), grows) {
                true => page_made(&engine, label, bytes),
                false => None,
            };
            // A refusal fails nothing: the pool is full where a store next
            // needs a page, as it is told there.
            ahead.made(page, asked);
            then();
        });
        true
    }
}

/// A landing's write, held apart from its pool for the engine's thread
/// ([`Pool::lands_unwaited`]): the pages as they stood, the places its
/// books gave, and where to say it failed.
pub(crate) struct Writing {
    pages: Vec<wgpu::Buffer>,
    places: Vec<TileAt>,
    unwritten: Unwritten,
}

/// Room for `tiles` tiles' bytes on their way to their places, mapped as it
/// is made.
///
/// 🚨WRITTEN WHERE IT IS (`MAP_WRITE`), not only a copy's source: wgpu maps
/// a buffer that says so, and one that does not it fills through another as
/// large, made and zeroed beside it and copied over by the GPU (wgpu-core
/// 30.0.1, device/resource.rs, `create_buffer`) — so till 2026-12-26 a store
/// held each tile twice on its way. 🔬A look at a cel of 324 MB painted
/// whole asked for 1,359 MB at its most, 1,034 so (the Surface,
/// `flutter test`, card `opening-one-big-picture-asks-for-twice-its-size`);
/// and by turns in one run, 150 stores each way, till the GPU was done:
/// 4 tiles 0.51 → 0.44 ms, 64 1.42 → 1.08, 128 8.5 → 2.8, 512 19.1 → 6.9.
fn staging(engine: &Engine, tiles: usize) -> wgpu::Buffer {
    engine.device().create_buffer(&wgpu::BufferDescriptor {
        label: Some("tiles stored"),
        size: tiles as u64 * TILE_BYTES,
        usage: wgpu::BufferUsages::MAP_WRITE | wgpu::BufferUsages::COPY_SRC,
        mapped_at_creation: true,
    })
}

impl Writing {
    /// The pool's pages as they stood when its places were booked: what a
    /// put reads the cel's tiles on, by the places they were given then.
    pub(crate) fn pages(&self) -> &[wgpu::Buffer] {
        &self.pages
    }

    /// Copies `tiles` — straight RGBA8, a tile's bytes each, one a place —
    /// into the places, by the write path in one submit.
    fn write(&self, engine: &Engine, tiles: &[&[u8]]) -> Option<()> {
        let staging = staging(engine, self.places.len());
        let copied = match staging.get_mapped_range_mut(..) {
            Ok(mut mapped) => {
                let bytes = TILE_BYTES as usize;
                for (at, tile) in tiles[..self.places.len()].iter().enumerate() {
                    mapped.slice(at * bytes..(at + 1) * bytes).copy_from_slice(tile);
                }
                Some(())
            }
            Err(error) => fail(format!("get_mapped_range_mut: {error}")),
        };
        staging.unmap();
        copied.and_then(|()| self.put_from(engine, &staging, 0..self.places.len()))
    }

    /// Copies the tiles of `out` — straight RGBA8, tile after tile — that
    /// `tiles` names, the i-th into the i-th place, by the write path in
    /// one submit.
    ///
    /// A device gone is put nothing, and says so: wgpu lays and copies on
    /// one with no error, so a put would be told it went where nothing did
    /// (🔬2026-11-18, a plate of letters on an engine lost for memory).
    /// ⚠️As a store's copy tells one (its staging is not mapped,
    /// [`Writing::write`]): every put handed over unwaited
    /// ([`Pool::lands_unwaited`]) says alike what it did not put.
    pub(crate) fn put_from(
        &self,
        engine: &Engine,
        out: &wgpu::Buffer,
        tiles: impl IntoIterator<Item = usize>,
    ) -> Option<()> {
        self.put_from_on(&mut Encoding::new(engine), engine, out, tiles)
    }

    /// [`Writing::put_from`] encoded on `encoding` after what it holds —
    /// what made `out` —, and submitted with it.
    pub(crate) fn put_from_on(
        &self,
        encoding: &mut Encoding,
        engine: &Engine,
        out: &wgpu::Buffer,
        tiles: impl IntoIterator<Item = usize>,
    ) -> Option<()> {
        if engine.gone() {
            return fail("the device is gone: nothing is put");
        }
        let writes: Vec<(usize, TileAt)> = tiles.into_iter().zip(self.places.iter().copied()).collect();
        Write::put_on(encoding, &self.pages, out, &writes)
    }

    /// [`Writing::write`], its places said unwritten where it fails.
    fn write_or_say(&self, engine: &Engine, tiles: &[&[u8]]) -> Option<()> {
        let written = self.write(engine, tiles);
        if written.is_none() {
            self.unwritten.held().extend_from_slice(&self.places);
        }
        written
    }
}

impl Pool {
    /// [`Pool::paged`] of pages as large as it makes them: the app's.
    #[cfg(test)]
    pub(crate) fn new(engine: &Engine, most_bytes: u64) -> Option<Self> {
        Self::paged(engine, u64::MAX, u64::MAX, most_bytes)
    }

    /// A pool of pages as large as a binding of this device holds, 128 MiB
    /// and `most_page_bytes` at most — its first `first_page_bytes`, each
    /// after it twice the one before to that ([`Pool::slots`]) —, that
    /// makes no more pages than `most_bytes` hold — 1a ③'s budget, its
    /// store's to give.
    fn paged(
        engine: &Engine,
        first_page_bytes: u64,
        most_page_bytes: u64,
        most_bytes: u64,
    ) -> Option<Self> {
        let most = room(engine).min(MOST_PAGE_BYTES).min(most_page_bytes);
        let slots = |bytes: u64| (bytes / TILE_BYTES) as usize;
        // ⚠️No test reaches the pages' bound: 65,536 pages to make. It
        // stands so a page past what a TileAt names is refused, not named
        // as another.
        let mut pool = Self::sized(slots(most), MOST_NAMED, most_bytes)?;
        pool.first_slots = slots(most.min(first_page_bytes)).max(1);
        Some(pool)
    }

    /// The pictures' pool ([`Pictures`]): its pages from
    /// [`FIRST_PICTURE_PAGE_BYTES`] to [`MOST_PICTURE_PAGE_BYTES`], as many
    /// as it makes.
    fn of_pictures(engine: &Engine) -> Option<Self> {
        Self::paged(engine, FIRST_PICTURE_PAGE_BYTES, MOST_PICTURE_PAGE_BYTES, u64::MAX)
    }

    /// A pool of pages of `slots` tiles, `most_pages` pages and
    /// `most_bytes` at most.
    fn sized(slots: usize, most_pages: usize, most_bytes: u64) -> Option<Self> {
        if !(1..=MOST_SLOTS).contains(&slots) {
            return fail(format!("a page of {slots} tiles; one holds 1 to {MOST_SLOTS}"));
        }
        let pages = Vec::new();
        Some(Self {
            id: POOLS.fetch_add(1, Ordering::Relaxed) + 1,
            buffers: Vec::new(),
            pages,
            first_slots: slots,
            most_slots: slots,
            most_pages,
            most_bytes,
            budget_instead: BUDGET_TILL_ONE_IS_SET,
            cels: 0,
            handed: 0,
            unwritten: Unwritten::default(),
            ahead: Spare::default(),
            folded_ahead: Spare::default(),
            folded_let_gos: 0,
            left_for_room: None,
            foldings: Foldings::default(),
            fold: Arc::default(),
            lying_as_of: folded::moved(),
        })
    }

    /// The pages, as a plan and the write path take them.
    pub(crate) fn pages(&self) -> &[wgpu::Buffer] {
        &self.buffers
    }

    /// What names the bytes of each tile it holds now ([`Stamps`]): taken
    /// with the pages, where a plan is laid on them.
    pub(crate) fn stamps(&self) -> Stamps {
        let of = |page: &Option<Page>| page.as_ref().map(Page::stamps);
        Stamps { pool: self.id, pages: self.pages.iter().map(of).collect() }
    }

    /// The pool as one that has handed `handed` slots out already: a
    /// test's, of stamps past a word's reach.
    #[cfg(test)]
    pub(crate) fn handed_already(&mut self, handed: u64) {
        self.handed = handed;
    }

    /// The bytes of the pages made — a page counts whole, its free slots
    /// too, as it stays made, and one given back or away nothing: what
    /// stands in its place is the engine's ([`Engine::no_page`]).
    pub(crate) fn bytes(&self) -> u64 {
        self.made_bytes(|_| true)
    }

    /// The bytes of the pages of folded tiles among [`Pool::bytes`] — the
    /// cels' pool parted in the debug window's memory (card
    /// one-debug-window-shows-everything: every sum shows its parts).
    pub(crate) fn folded_bytes(&self) -> u64 {
        self.made_bytes(|page| matches!(page, Page::Folded(_)))
    }

    /// The bytes of the pages made that `which` takes, each counted whole.
    fn made_bytes(&self, which: impl Fn(&Page) -> bool) -> u64 {
        let made = |(book, buffer): (&Option<Page>, &wgpu::Buffer)| {
            book.as_ref().is_some_and(|page| page.is_made() && which(page)).then(|| buffer.size())
        };
        self.pages.iter().zip(&self.buffers).filter_map(made).sum()
    }

    /// The bytes of the page made ahead of the store that needs it
    /// ([`Pool::make_a_page_ahead`]), and of the page of folded tiles
    /// made ahead of a settle (`folded.rs`, `Room`) — none till it is
    /// made.
    ///
    /// ⛔Not among [`Pool::bytes`], which the budget and the give-back read
    /// as the pages a store took. ★Counted beside them for the memory census
    /// (관제 2026-11-15, a-picture-lay-holds-the-raster-thread): off the books
    /// it would be a share of the GPU's memory that no row names.
    pub(crate) fn ahead_bytes(&self) -> u64 {
        let made = |ahead: &Spare| match &*ahead.held() {
            Ahead::Made(page, _) => page.size(),
            Ahead::Unasked | Ahead::Making | Ahead::Refused(_) => 0,
        };
        made(&self.ahead) + made(&self.folded_ahead)
    }

    /// The bytes of the slots nobody holds on the pages made, and of the
    /// granules no tile lies in. A page away is no bytes, and its slots
    /// none: the tiles they name are counted where they lie.
    pub(crate) fn idle_bytes(&self) -> u64 {
        let held = |page: &Page| match page {
            Page::Tiles(slots) if slots.away => 0,
            Page::Tiles(slots) => (slots.holds.len() - slots.free.len()) as u64 * TILE_BYTES,
            Page::Folded(arena) => arena.held_bytes(),
        };
        self.bytes() - self.pages.iter().flatten().map(held).sum::<u64>()
    }

    /// Makes no page more past `most_bytes`: the pages made stay (its store
    /// gives back what nobody holds, [`Pool::give_back`]), and the next is
    /// made only within it — the budget its store gives, again when the
    /// allowance moves. But the page a fold's tiles need, which brings the
    /// pool under it (`folded.rs`, `Pool::folded_page_to_come`).
    pub(crate) fn set_most_bytes(&mut self, most_bytes: u64) {
        self.most_bytes = most_bytes;
    }

    /// Keeps to `budget` in place of the budget the OS gives this process,
    /// and the OS's again where none: past any budget for the tiles its
    /// store must place — Windows only advises one, and moves a process
    /// past it out to system memory (platform/windows.rs, F-569) —, and
    /// none left as a test has a device at its line.
    pub(crate) fn set_budget_instead(&mut self, budget: Option<u64>) {
        self.budget_instead = budget;
    }

    /// Gives back the pages nobody's — every slot free —, the last first,
    /// till the pages hold `most_bytes` or none is nobody's: those past the
    /// last held cut off, one before it kept the engine's stand-in in its
    /// place ([`Pool::buffer_let_go`]), made again there when a cel next
    /// needs a page. No plan binds one: none of its slots is held, so no
    /// tile set names it. Waits for nothing, and makes nothing: its
    /// caller's thread keeps the books, and the buffers go on the pages'.
    pub(crate) fn give_back(&mut self, engine: &Engine, most_bytes: u64) {
        // The page made ahead first: no tile's, and the last one made.
        if self.bytes() + self.page_bytes() > most_bytes {
            self.let_the_page_ahead_go(engine);
        }
        while let Some(last) = self.pages.last() {
            let gone = match last {
                None => true,
                Some(_) => nobody_s(last) && self.bytes() > most_bytes,
            };
            if !gone {
                break;
            }
            self.pages.pop();
            let_go_on_the_pages_thread(engine, self.buffers.pop());
        }
        for page in (0..self.pages.len()).rev() {
            if self.bytes() <= most_bytes {
                return;
            }
            if !nobody_s(&self.pages[page]) {
                continue;
            }
            self.buffer_let_go(engine, page);
            self.pages[page] = None;
        }
    }

    /// Lets the buffer of page `page` go, on the pages' thread — a buffer
    /// let go is the driver's —, the engine's stand-in in its place
    /// ([`Engine::no_page`]). What the page is from here is its book's to
    /// say: given back, or away ([`Slots::away`]).
    fn buffer_let_go(&mut self, engine: &Engine, page: usize) {
        let buffer = std::mem::replace(&mut self.buffers[page], engine.no_page());
        let_go_on_the_pages_thread(engine, Some(buffer));
    }

    /// The tiles the next page of tiles the pool makes holds: the first
    /// page's, twice that for each page of tiles made — away ones none —,
    /// to [`Pool::most_slots`]. A page holds the slots it was made with:
    /// its book is made of its buffer's bytes ([`Pool::tiles_page`]).
    pub(crate) fn slots(&self) -> usize {
        let made = self.pages.iter().flatten();
        let made = made.filter(|page| page.slots().is_some() && page.is_made());
        let mut slots = self.first_slots;
        for _ in made {
            if slots >= self.most_slots {
                break;
            }
            slots *= 2;
        }
        slots.min(self.most_slots)
    }

    /// The tiles the largest page the pool makes holds.
    pub(crate) fn most_slots(&self) -> usize {
        self.most_slots
    }

    /// A cel: what the pages its tiles go to first are named by.
    pub(crate) fn cel(&mut self) -> Cel {
        self.cels += 1;
        Cel(self.cels)
    }

    /// A free slot for a tile of `cel`, held once: on the first of its
    /// pages with one free, else on a page of nobody's — its then —, else
    /// on the first page with one free, else on a new page, its. And the
    /// next page asked for ahead of the tile that will need it
    /// ([`Pool::make_a_page_ahead`]).
    ///
    /// ⛔ONE PLACE FOR BOTH POOLS (관제 2026-11-16 02:58, card
    /// a-picture-lay-holds-the-raster-thread): the cels' pool asked ahead
    /// at its store alone, and the pictures' ([`Pictures`]) never — its
    /// pages made where a picture needed one, 10 of them 48 to 188 ms of
    /// the engine's thread on the Surface (FNK_02 cut 59, the onion on,
    /// 2026-11-16 02:4x).
    pub(crate) fn fresh(&mut self, engine: &Engine, cel: Cel) -> Result<TileAt, Full> {
        let mut place = Vec::with_capacity(1);
        self.fresh_on_a_page(engine, cel, 1, &mut place)?;
        Ok(place[0])
    }

    /// `count` fresh slots of `cel`, held: as many of them, the first, as
    /// the pool has room for — the books of a store ([`Pool::store`]).
    pub(crate) fn places(&mut self, engine: &Engine, cel: Cel, count: usize) -> Vec<TileAt> {
        let mut places = Vec::with_capacity(count);
        while places.len() < count {
            if self.fresh_on_a_page(engine, cel, count - places.len(), &mut places).is_err() {
                break;
            }
        }
        places
    }

    /// Up to `most` of [`Pool::fresh`]'s slots after `places`, one after
    /// the other: those the page the first of them is handed from has
    /// free, the page ahead asked for once they are.
    ///
    /// 🚨THE PAGES ASKED A PAGE AT A TIME, NOT A SLOT (card
    /// a-warm-picture-composites-six-times-slower-on-the-galaxy-tab,
    /// 2026-11-26): each slot asked every page of the pool whose it is, the
    /// bytes made and the room left — four walks of them —, and a picture
    /// of CSM 14 cut 346 took 5.5 ms of the engine's thread for its ~1000
    /// slots on the main PC, the pictures' pool some 70 pages deep: a third
    /// of making it. The slots are the same ones either way — the page is
    /// the first of the cel's with one free, and the page ahead is asked
    /// for before the next is claimed.
    ///
    /// 🚨THE SLOTS OF ONE ASKING, THE LOWEST FIRST (card a-transform-drag-
    /// over-folder-rows-draws-a-frame-in-a-third-of-a-second ③, 2026-12-02;
    /// ↩️till then the one let go last first, as a slot asked alone is
    /// still): what is put in them is tiles lying side by side, and tiles
    /// put side by side are one copy (`shared/copies.rs`). The slots a
    /// drag's step takes are those its last step let go, side by side as
    /// they were handed out — and the last let go first is side by side
    /// backwards, which no copy goes. 🔬S5_BA cut 352, a box dragged over
    /// three rows (메인 PC 테스트 VM): 193 tiles put on slots let go took
    /// 193 copies, 176 of them a slot back from the one before.
    fn fresh_on_a_page(
        &mut self,
        engine: &Engine,
        cel: Cel,
        most: usize,
        places: &mut Vec<TileAt>,
    ) -> Result<(), Full> {
        let own = |page: &Option<Page>| {
            let slots = page.as_ref().and_then(Page::slots);
            slots.is_some_and(|slots| slots.cel == Some(cel) && slots.room() > 0)
        };
        let page = match self.pages.iter().position(own) {
            Some(page) => page,
            None => self.claimed(engine, cel)?,
        };
        let book = self.pages[page].as_mut().and_then(Page::slots_mut).expect("a page found or made is one of tiles");
        let kept = book.free.len() - most.min(book.room());
        let mut slots = book.free.split_off(kept);
        slots.sort_unstable();
        let stamps = Arc::make_mut(&mut book.stamps);
        for slot in slots {
            self.handed += 1;
            book.holds[usize::from(slot)] = 1;
            stamps[usize::from(slot)] = self.handed;
            places.push(TileAt { page: page as u16, slot });
        }
        self.make_a_page_ahead(engine);
        Ok(())
    }

    /// The write of tiles into `places`, held apart from the pool for the
    /// engine's thread ([`Pool::lands_unwaited`]).
    fn writing(&self, places: Vec<TileAt>) -> Writing {
        Writing { pages: self.buffers.clone(), places, unwritten: self.unwritten.clone() }
    }

    /// `count` fresh places of `cel` booked here ([`Pool::places`]) — all,
    /// or the first few where the pool is full at the next — and `put`
    /// handed to the engine's thread to put their tiles there, its caller
    /// waiting for none of it ([`Engine::posted`]): `told` is called from
    /// that thread once it has run, with `number` and whether it put them;
    /// one that did not is told by the caller's next done too. None booked,
    /// nothing is handed over and `told` is not called. The places, in
    /// their order.
    ///
    /// 🚨ONE ROAD (rule of three, 2026-11-18): the pool's store
    /// (`gpu_engine_pool_store`, B1-b of the-ui-thread-never-enters-the-driver),
    /// the letters' plate (`gpu_engine_letters_land`) and a stroke on its way
    /// (`gpu_engine_stroke_land_unwaited`) each booked its places here and
    /// handed the engine's thread its put — the third came, and they are
    /// one. The books stay the caller's, so its slots are told at once.
    ///
    /// ⛔Told by a call of its own, not the caller's done: a done is told of
    /// the first body handed over that failed since the last, whoever asks
    /// it (`Engine::done_then`), and a landing asking one would take what
    /// the screen's present is to be told of its compose.
    ///
    /// # Safety
    /// What `put` holds is alive, and in no other thread's hands, till it
    /// has run; `told` is one any thread may call.
    pub(crate) unsafe fn lands_unwaited(
        &mut self,
        engine: &Engine,
        (cel, count): (Cel, usize),
        (told, number): (Listener, u64),
        put: impl FnOnce(&Engine, &Writing) -> Option<()> + 'static,
    ) -> Vec<TileAt> {
        let told = told.now();
        let places = self.places(engine, cel, count);
        if places.is_empty() {
            return places;
        }
        let handed = Sent((engine.clone(), self.writing(places.clone()), put));
        engine.posted(move || {
            let (engine, writing, put) = handed.taken();
            let put = put(&engine, &writing);
            told.tell(number, put.is_some());
            put
        });
        places
    }

    /// `tiles` — straight RGBA8, a tile's bytes each — each in a fresh slot
    /// of `cel`, copied there by the write path in one submit: as many of
    /// them, the first, as the pool has room for. A tile is never written
    /// where one is stored ([`Write::put`] where it is told). The crate's
    /// tests' store, on whatever thread they call it — the app's hands its
    /// copy to the engine's thread (`gpu_engine_pool_store`).
    #[cfg(test)]
    pub(crate) fn store(&mut self, engine: &Engine, cel: Cel, tiles: &[&[u8]]) -> Option<Vec<TileAt>> {
        if let Some(tile) = tiles.iter().find(|tile| tile.len() as u64 != TILE_BYTES) {
            return fail(format!("a tile of {} bytes; one holds {TILE_BYTES}", tile.len()));
        }
        let places = self.places(engine, cel, tiles.len());
        if places.is_empty() {
            return Some(places);
        }
        // ⚠️No test reaches the release below: `put` refuses only what this
        // store never hands it (a tile past the staging, a place past the
        // pages — a mutant of it lived, 11-07). It stands so a refusal the
        // write path learns later holds no slot for a tile that never landed.
        if self.writing(places.clone()).write(engine, tiles).is_none() {
            for &at in &places {
                self.release(at);
            }
            return None;
        }
        Some(places)
    }

    /// One more hold of the tile at `at`. Nothing where none holds it: a
    /// free slot is handed out by [`Pool::fresh`], not held. A picture
    /// laid over a film holds the film's tiles it shows as they are
    /// (kept.rs, `Kept::made_over`).
    // ⏳An undo record's or a stroke result's hold: the flip lane's
    // (connection-round-checklist B ⓓ) — while the CPU's tiles are the
    // canonical ones, the app's map holds each slot once.
    pub(crate) fn hold(&mut self, at: TileAt) -> Option<()> {
        let holds = &mut self.held(at)?.holds[usize::from(at.slot)];
        *holds += 1;
        Some(())
    }

    /// One hold fewer of the tile at `at`: its slot free once none holds
    /// it — and the place it lay in on another page, where it did —, and
    /// its page nobody's once every slot of it is: given back there and
    /// then, where it was away. Nothing where none holds it.
    pub(crate) fn release(&mut self, at: TileAt) -> Option<()> {
        let (book, slot) = (self.held(at)?, usize::from(at.slot));
        book.holds[slot] -= 1;
        if book.holds[slot] > 0 {
            return Some(());
        }
        book.free.push(at.slot);
        let nobody_s = book.free.len() == book.holds.len();
        if nobody_s {
            book.cel = None;
        }
        // A page away names no tile more: it is a page given back, whose
        // place the next page made takes.
        let given_back = nobody_s && book.away;
        // Its place on another page goes with it: the slot names no tile,
        // and the one it is handed out to next lies in it as it is.
        if let Some(lies) = TileAt::of_word(book.lying[slot]) {
            self.lies_at(at, NO_TILE);
            self.folded_let_go(lies);
        }
        if given_back {
            self.pages[usize::from(at.page)] = None;
        }
        Some(())
    }

    /// The bytes of the tiles at `places`, each held, copied into `into` —
    /// a tile's bytes each, in order — in one submit and one map: what a
    /// save, a cel cooled and an undo record parked read of the tiles the
    /// pool holds (connection-round-checklist B ⓓ). Nothing where one is
    /// not held or `into` is not their bytes.
    pub(crate) fn read(&self, engine: &Engine, places: &[TileAt], into: &mut [u8]) -> Option<()> {
        let bytes = places.len() as u64 * TILE_BYTES;
        if into.len() as u64 != bytes {
            return fail(format!("{} bytes to read {} tiles into; they hold {bytes}", into.len(), places.len()));
        }
        self.all_held(places)?;
        // ⚠️No test tells this from a read of nothing mapped: DX12 maps a
        // buffer of no bytes as one of some (mutant R03 lived, 11-09). It
        // stands so a read of no tile waits for no GPU and asks no driver
        // for a buffer of no bytes.
        if places.is_empty() {
            return Some(());
        }
        let readback = engine.readback(bytes);
        self.gathered(engine, places, &readback)?;
        engine.mapped_into(&readback, into)
    }

    /// The tiles at `places`, each held, side by side in a buffer of their
    /// own the CPU maps — a tile's bytes each, in order —, gathered and
    /// mapped on the engine's thread, its caller waiting for none of it
    /// ([`Engine::posted`]): `then` is told the buffer, mapped, once the
    /// GPU is done, or why there is none — the copies the app keeps of what
    /// the engine alone holds, taken while a hand rests with no wait on the
    /// thread its frames are built on (🗣️관제 2026-11-12,
    /// a-lost-gpu-device-keeps-the-unsaved-tiles: 「붙잡으면 (B) 안에서
    /// 엔진 스레드 비동기로 옮긴 뒤 착지한다」).
    ///
    /// 🚨THE BYTES ARE THE ONES EACH SLOT HOLDS AS THIS IS ASKED: the books
    /// are read here and the gather is handed over ahead of whatever is
    /// handed the engine's thread after it, so a slot let go and written
    /// over meanwhile is read as it was — the tile that was asked for,
    /// never the one that took its slot.
    ///
    /// ↩️The gather was submitted in a body lent for it (`read_out`), and
    /// its caller stood behind whatever held the engine's thread meanwhile:
    /// a 16 s composite on the Galaxy Tab, and the app not answering
    /// (the-ui-isolate-still-waits-for-the-gpu-in-places ①, 관제 12-18).
    ///
    /// Nothing handed over — nor `then` told — where one is not held, or
    /// none is asked.
    pub(crate) fn read_out_then(
        &self,
        engine: &Engine,
        places: &[TileAt],
        then: impl FnOnce(Result<wgpu::Buffer, String>) + Send + 'static,
    ) -> Option<()> {
        self.all_held(places)?;
        if places.is_empty() {
            return fail("no tile to read out");
        }
        let bytes = places.len() as u64 * TILE_BYTES;
        let handed = Sent((engine.clone(), self.gathering(places)));
        engine.posted(move || {
            let (engine, gathering) = handed.taken();
            let out = engine.readback(bytes);
            let gathered = gathering.gathered_into(&engine, &out);
            match gathered {
                Some(()) => engine.map_then(out, then),
                // ⚠️No test reaches this: a gather of tiles held fails only
                // where the unfold will not build. It stands so its caller
                // is told all the same, never left waiting.
                None => then(Err(crate::last_error())),
            }
            gathered
        });
        Some(())
    }

    /// Whether a tile is held at each of `places` ([`Self::holding`]).
    fn all_held(&self, places: &[TileAt]) -> Option<()> {
        places.iter().try_for_each(|&at| self.holding(at))
    }

    /// The page of the tile at `at`, held; nothing where the pool has no
    /// such slot or none holds it.
    fn held(&mut self, at: TileAt) -> Option<&mut Slots> {
        self.holding(at)?;
        self.pages[usize::from(at.page)].as_mut().and_then(Page::slots_mut)
    }

    /// Whether a tile is held at `at`; nothing where the pool has no such
    /// slot or none holds it.
    fn holding(&self, at: TileAt) -> Option<()> {
        let pages = self.pages.len();
        let book = match self.pages.get(usize::from(at.page)) {
            Some(Some(Page::Tiles(book))) => book,
            // A tile is held by the slot that names it, wherever it lies.
            Some(Some(Page::Folded(_))) => return fail(format!("{at:?} on a page of folded tiles")),
            Some(None) => return fail(format!("{at:?} on a page given back")),
            None => return fail(format!("{at:?} of a pool of {pages} pages")),
        };
        match book.holds.get(usize::from(at.slot)).copied() {
            Some(0) => fail(format!("{at:?} is free")),
            Some(_) => Some(()),
            None => fail(format!("{at:?} past a page of {} tiles", book.holds.len())),
        }
    }

    /// The holds of the tile at `at` — none where the pool has no such
    /// slot. ⚠️Said of none as no failure, where [`Pool::holding`] says one:
    /// a picture let go asks it of every tile it held.
    fn holds(&self, at: TileAt) -> u32 {
        let page = self.pages.get(usize::from(at.page)).and_then(Option::as_ref).and_then(Page::slots);
        page.and_then(|page| page.holds.get(usize::from(at.slot)).copied()).unwrap_or(0)
    }

    /// A page for `cel`'s tiles where it has none with a slot free: one of
    /// nobody's, its then; one of another cel's with a slot free; or a new
    /// one, its — where one was given back, made again in its place.
    fn claimed(&mut self, engine: &Engine, cel: Cel) -> Result<usize, Full> {
        if let Some(page) = self.pages.iter().position(nobody_s) {
            let slots = self.pages[page].as_mut().and_then(Page::slots_mut);
            slots.expect("a page nobody's is one of tiles").cel = Some(cel);
            return Ok(page);
        }
        let with_room = |page: &Option<Page>| {
            page.as_ref().and_then(Page::slots).is_some_and(|slots| slots.room() > 0)
        };
        if let Some(page) = self.pages.iter().position(with_room) {
            return Ok(page);
        }
        // 🚨Its own bytes are asked here, on the caller's thread: only the
        // OS's count is the device's. 🔬The Surface, FNK_02 cut 59 as the
        // onion's ghosts were laid (2026-11-15, card
        // a-picture-lay-holds-the-raster-thread): a pool full by its bytes
        // went to the engine's thread to be told so, behind the copies
        // handed over unwaited — at each of the 567 stores a pass its
        // ledger made room for, 692 ms of the UI's thread a pass against
        // 41, one up to 27.7 ms.
        let (given_back, grows) = (self.place_of_a_page_more(engine)?, self.page_bytes());
        // A page made ahead is taken here, no thread of the engine's asked
        // ([`Pool::make_a_page_ahead`]) — where it was asked against the
        // budget kept to now: one asked against another is a page the
        // budget this pool keeps to never allowed.
        let asked = self.bounds().asked();
        let buffer = match self.ahead.taken_as(asked) {
            Some(page) => page,
            // 🚨The budget is asked and the page made on the pages' thread
            // ([`Engine::on_pages_thread`]), where a store's books are kept
            // on its caller's (B1-b of the-ui-thread-never-enters-the-driver,
            // 2026-11-15): the OS's count and the driver are the device's.
            // ↩️Till 2026-11-16 on the engine's thread, where the bodies
            // handed over behind it waited for it (`Engine`'s `pages`).
            // 🔬Six stores of 371 made a page, S5_BA cut 352 filling its
            // band — 11 to 28 ms each for a page of 128 MiB, the store's
            // caller waiting (k884): the wait a page made ahead spares.
            None => engine
                .on_pages_thread(|| {
                    // The pages' thread runs what it is handed in turn: a
                    // page being made ahead is made by now.
                    // ⚠️No test tells this from the page made again below
                    // (mutant P14 lived, 11-15): the same page either way,
                    // the pages' thread's milliseconds apart.
                    if let Some(page) = self.ahead.taken_as(asked) {
                        return Some(page);
                    }
                    // One made against another budget goes, here where the
                    // pages are let go, and the page is asked for as the
                    // pool stands.
                    drop(self.ahead.taken());
                    // ⚠️No test lowers the budget the OS gives: `fits` is
                    // tried on the numbers, and a page here against a
                    // budget kept to in its place
                    // ([`Pool::set_budget_instead`]).
                    let memory = platform::video_memory(&engine.adapter);
                    if !self.fits(memory, grows) {
                        return None;
                    }
                    // The OS's budget is asked here, not set on the
                    // instance as wgpu's `memory_budget_thresholds`: a
                    // threshold refuses whatever the engine makes, its
                    // other makes have no error scope, and wgpu's default
                    // for an error none catches panics
                    // (wgpu-30.0.1/src/backend/wgpu_core.rs:692) — past the
                    // FFI, the app aborts. A pool refusing at the budget
                    // lets a pass's own buffers go over it a while instead.
                    // Nor `for_device_loss`: the canonical tiles are on the
                    // device (브러시/렌더링 11-07, 관제 09:04).
                    page_made(engine, "pool page", self.page_bytes())
                })
                .ok_or(Full)?,
        };
        let book = tiles_page(&buffer, Some(cel));
        Ok(self.page_put(given_back, buffer, book))
    }

    /// Puts a page made — its buffer and its book — in the place of the
    /// one given back, `given_back`, or after the last: where it is.
    fn page_put(&mut self, given_back: Option<usize>, buffer: wgpu::Buffer, book: Page) -> usize {
        match given_back {
            Some(page) => {
                self.buffers[page] = buffer;
                self.pages[page] = Some(book);
                page
            }
            None => {
                self.buffers.push(buffer);
                self.pages.push(Some(book));
                self.pages.len() - 1
            }
        }
    }

    /// Whether the pool's bytes grown by `grows` keep within them, and what
    /// this process uses grown so keeps within the budget ([`Bounds::fits`]).
    fn fits(&self, memory: Option<VideoMemory>, grows: u64) -> bool {
        self.bounds().fits(memory, grows)
    }

    /// Whether the pool's bytes grown by `grows` keep within the bytes it
    /// may make ([`Pool::set_most_bytes`]): its own numbers, whatever
    /// thread asks.
    fn within_its_bytes(&self, grows: u64) -> bool {
        self.bounds().within_its_bytes(grows)
    }

    /// The bounds a page is made within, as the pool stands.
    fn bounds(&self) -> Bounds {
        Bounds { bytes: self.bytes(), most_bytes: self.most_bytes, budget_instead: self.budget_instead }
    }

    /// Where the next page is made, of tiles or of folded tiles — in the
    /// place of the first one given back, else after the last —; full
    /// where a `TileAt` names no page more. It grows the pool by its own
    /// bytes: what stands in a place given back is none of the pool's
    /// ([`Pool::bytes`]).
    fn next_page(&self) -> Result<Option<usize>, Full> {
        let given_back = self.pages.iter().position(Option::is_none);
        match given_back.is_none() && self.pages.len() >= self.most_pages {
            true => Err(Full),
            false => Ok(given_back),
        }
    }

    /// [`Pool::next_page`] where the pool may make a page of tiles more
    /// within its bytes ([`Pool::within_its_bytes`]) — its own numbers,
    /// whatever thread asks. Full where it may not, and a page made ahead
    /// goes there ([`Pool::let_the_page_ahead_go`]): one it can take no
    /// more — but past its line, where it can
    /// ([`Pool::stands_past_its_line`]).
    fn place_of_a_page_more(&self, engine: &Engine) -> Result<Option<usize>, Full> {
        let place = self.next_page().ok().filter(|_| self.within_its_bytes(self.page_bytes()));
        if place.is_none() && !self.stands_past_its_line() {
            self.let_the_page_ahead_go(engine);
        }
        place.ok_or(Full)
    }

    /// Whether the pages made hold more than the pool may make
    /// ([`Pool::set_most_bytes`]): its store lifted that line for tiles it
    /// had to place and set it back, and lifts it again for the next ones
    /// it can make no room for (the app's ledger, `_shortAsRoomIsMade`).
    /// So the pool's next page comes whatever its line says.
    fn stands_past_its_line(&self) -> bool {
        self.bytes() > self.most_bytes
    }

    /// Whether less than half a page is free on the pages of tiles made —
    /// none of it on a page away ([`Slots::room`]): how near its next page
    /// the pool asks for it ahead ([`Pool::make_a_page_ahead`], which has
    /// whose number the half is).
    fn half_a_page_from_its_next(&self) -> bool {
        let free: usize = self.pages.iter().flatten().filter_map(Page::slots).map(Slots::room).sum();
        2 * free < self.slots()
    }

    /// Has the pages' thread ([`Engine::pages_posted`]) make the pool's next
    /// page ahead of the tile that will need it, waiting for none of it:
    /// where less than half a page is free on the pages made, none is made
    /// or being made, and the pool may make one — within its bytes, asked
    /// here; within the budget and as the driver allows, asked there
    /// ([`Bounds::fits`], [`page_made`]),
    /// and not again till the pool's bytes or the budget kept to instead
    /// move. [`Pool::claimed`] takes it. Where the pool may make no page
    /// more, one made goes.
    ///
    /// 🔬WHY (card a-picture-lay-holds-the-raster-thread, 2026-11-15): with
    /// the onion's cels let go once laid (브러시/렌더링's lane
    /// walk-looks-and-lets-go, the user's Q1 「굽고 나면 놓는다」), the pool
    /// on the Surface held 640 MB and made its pages as FNK_02 cut 59's
    /// ghosts were laid — 35.0, 39.3, 40.6 and 56.6 ms of the UI's thread,
    /// each a store waiting for the engine's thread to make one behind the
    /// copies handed over before it.
    ///
    /// 🗣️AND AS A PROJECT OPENS, ITS FIRST (유저 2026-12-14, card
    /// the-start-of-every-stroke-stalls-on-the-galaxy-tab: 「미리만들기 대가
    /// 24mb쓰는거정도는 문제없어보이는데. 어차피 새 프로젝트라 메모리 남을거고
    /// 언젠간 쓸 메모리기도하고」 — and told the page is a binding of the
    /// device and 128 MiB at most, 🔬128 MiB on the main PC, not the 24 MB
    /// first said, -Q3: 「추천대로 어차피 채워질 메모리라 문제없어」): a pool
    /// with no page has none free, so the
    /// ask the app makes as a project opens (`gpu_engine_pool_page_ahead`)
    /// makes its first. ↩️Till then no page was kept spare from the first
    /// (캔버스 베이스's call, 11-15: on a weak device it is 128 MiB held for
    /// nothing till the pool needs it), and a blank project's first stroke
    /// made it with its store waiting — 🔬build 1109 on a Galaxy Tab, the
    /// paint of that stroke's frame 39 to 52 ms, once an app run (검증/메인PC
    /// 12-14), this page the likeliest share of it. Past the first, one is
    /// made once the pool is half a page from needing it, and none past the
    /// bytes it may make — a pool at its line keeps none.
    ///
    /// 🔬BUT ONE THAT STANDS PAST ITS LINE HAS ITS NEXT MADE AHEAD TOO
    /// (2026-12-29, card the-tile-pool-past-its-line-makes-each-page-with-
    /// the-screen-waiting): its store had to lift the line for a page
    /// ([`Pool::stands_past_its_line`]), and each page after it was made
    /// with the screen waiting — the Surface, a .clip of 194 layers opened
    /// where the tiles' line was under a page: six of them, 16 to 22 ms
    /// each (저장). What it costs is what a pool within its line has: a
    /// page more than its books say, here while the hand works — a rest
    /// lets it go ([`Pool::rooms_on_the_page_ahead`]).
    /// ⏳Half a page is my number, not measured against how fast a pass
    /// fills one. ⛔Not counted in [`Pool::bytes`]: the books count a page
    /// once a store takes it, and the pages' thread makes this one in its
    /// own time — a count that moved with it would answer two reads of a
    /// pool no store touched between them differently.
    ///
    /// 🔬NOT ON THE ENGINE'S THREAD (↩️till 2026-11-16 — the Surface, FNK_02
    /// cut 59 with the onion on, 02:4x): a page made ahead was made there,
    /// 48 to 55 ms, 156 to 195 ms as memory filled, and the UI's waits
    /// handed over behind it stood as long — a screen let go 61.5 ms, a
    /// composite's done 98.7 ms. A store asked for it once its copy was
    /// handed over, which would have waited 11 to 28 ms behind the page;
    /// on a thread of its own it is asked where a slot is taken
    /// ([`Pool::fresh`]).
    pub(crate) fn make_a_page_ahead(&mut self, engine: &Engine) {
        let bounds = match self.place_of_a_page_more(engine) {
            Ok(_) => self.bounds(),
            Err(Full) if self.stands_past_its_line() => self.bounds().past_its_line(),
            Err(Full) => return,
        };
        if !self.half_a_page_from_its_next() {
            return;
        }
        let page = ("pool page", self.page_bytes());
        self.ahead.asked_of(engine, page, (bounds, page.1), || ());
    }

    /// Lets the page made ahead go, on the pages' thread — where pages are
    /// made — and waits for none of it; calls off one being made
    /// ([`Spare::called_off`]).
    fn let_the_page_ahead_go(&self, engine: &Engine) {
        let_go_on_the_pages_thread(engine, self.ahead.called_off());
    }

    /// The bytes of the next page of tiles the pool makes ([`Pool::slots`]).
    fn page_bytes(&self) -> u64 {
        self.slots() as u64 * TILE_BYTES
    }
}

/// The book of a page of tiles just made, every slot of it free: `cel`'s,
/// or nobody's where none. 🚨OF THE BUFFER'S BYTES, NOT THE POOL'S NEXT
/// PAGE: a page made ahead was made at the size the pool's next page had
/// then, and the pages the pictures' pool has made since may have moved it
/// ([`Pool::slots`]) — a book of more slots than its buffer holds puts
/// tiles past its end.
fn tiles_page(buffer: &wgpu::Buffer, cel: Option<Cel>) -> Page {
    let slots = (buffer.size() / TILE_BYTES) as usize;
    // The first slot first: the one handed out last is first in line.
    let free = (0..slots).rev().map(|slot| slot as u16).collect();
    let (holds, stamps) = (vec![0; slots], Arc::new(vec![0; slots]));
    let lying = Arc::new(vec![NO_TILE; slots]);
    let asked_to_fold = vec![0; slots];
    Page::Tiles(Slots { holds, free, cel, stamps, lying, asked_to_fold, away: false })
}

/// Lets `page` go on the pages' thread ([`Engine::pages_posted`]), its
/// caller waiting for none of it: a buffer let go is the driver's.
/// Nothing where there is none. A page's buffer, wherever the crate
/// calls it — of whatever it is handed, so that a test hands it what
/// tells where it was dropped; and that a page's buffer leaves a pool
/// by no other door is read off the source
/// (`shared/a_page_is_let_go_on_its_thread.rs`).
fn let_go_on_the_pages_thread<T: 'static>(engine: &Engine, page: Option<T>) {
    if let Some(page) = page {
        let handed = Sent(page);
        engine.pages_posted(move || drop(handed.taken()));
    }
}

/// The pool the engine keeps its pictures in — a screen's canvas, a
/// frame's picture kept for playback (`composite::kept`, `Kept`): each
/// a cel of it, its tiles in slots held as a cel's are and
/// free once it is dropped, on pages that stay made till they are given
/// back ([`Pictures::give_back`]) — the cels' law, by the cels' code.
///
/// 🗣️유저 2026-11-13 (H57-Q1 「C · 합성 전체를 엔진 스레드로 … 할수있는거
/// 다하고싶음」, and in chat 「B도 하면 좋은건가? 통일적인 면에서도
/// 좋아보이는데 … 근본/구조적 해결을 원해. 작업이 크더라도」 — B is this).
/// ↩️Till then a picture was kept on buffers of its own, made with it and
/// gone with it. 🔬Surface Pro 11, S5_BA cut 352 (캔버스 베이스, H57,
/// 2026-11-13): a picture let go emptied a 256 MiB block of the device's
/// allocator, which destroyed it, and the next picture made it again —
/// 32 to 55 ms each on the thread that asked, five such stops (68 ms the
/// longest) each time the playback's pictures were laid again.
///
/// ITS TILES ARE FOLDED AT A REST, AS THE CELS' ARE ([`Pictures::rests`];
/// F-610, 2026-11-21), and a picture is laid where its tiles lie
/// ([`Pictures::laid`]).
///
/// ⛔Not the cels' pool: that one is [`Full`] at the budget its store
/// gives, and its store cools a cel for it. A picture is let go by the
/// budget of what keeps it — the app's picture stores — so this pool
/// refuses at no budget of its own, only where the driver does, as a
/// picture's own buffer was refused.
#[derive(Clone, Default)]
pub(crate) struct Pictures(Arc<Shelf>);

/// What every hand on the pictures' pool shares: its books, and the bytes
/// of the tiles no picture weighs ([`Told::unowned`]) as the books last
/// left them — read by a thread that waits for no book
/// ([`Pictures::unowned_bytes`]).
#[derive(Default)]
struct Shelf {
    books: Mutex<Books>,
    unowned: AtomicU64,
    /// The turn of the hand: one more at each rest and at each picture
    /// made ([`Pictures::rests`], [`Pictures::fresh`]) — the folds of a
    /// rest go on while it stands where that rest left it.
    turn: AtomicU64,
    /// What weighs itself by the pool's tiles, each till it is dropped
    /// ([`Pictures::weighed_by`]).
    weighing: Mutex<Vec<Weak<dyn Weighs>>>,
    /// The composite variant its pictures are made under from here on
    /// ([`Pictures::made_under`]).
    variant: AtomicU32,
}

/// A rest's folds under way ([`Pictures::rests`]): the kernels they run
/// by, and what tells the rest's caller once they are through — whether
/// the pictures were weighed again by then ([`Weighs`]).
struct Rest {
    fold: Fold,
    told: FoldTold,
}

/// What weighs itself by the pictures' tiles ([`Pictures::bytes_of`]) and
/// tells the bytes where the budgets read them: told to weigh again once
/// a rest's folds are through ([`Pictures::rests`]) — a screen
/// (composite/abi.rs, `ScreenAndBytes`).
///
/// A TILE WEIGHS WHAT IT KEEPS MADE (F-610, 2026-11-21): a picture's
/// tiles are folded at a rest and the pages of their slots given back,
/// and each weighed a tile's bytes whole still — the memory tab's
/// 「프레임 이미지」 row and the playback's budget read what the GPU held
/// no more (🔬F1's landing, the main PC: the GPU's bytes in use fell
/// 1,382 → 742 MiB at a rest on a copy of the user's line art, the row
/// as it was).
pub(crate) trait Weighs: Send + Sync {
    /// Weighs its tiles again, each as the pool keeps it now, and tells
    /// what they come to. On the engine's thread.
    fn weighs_again(&self);
}

/// What the pictures' pool keeps: its pages, and which of the tiles on
/// them a picture need not make ([`Told`]).
#[derive(Default)]
struct Books {
    pool: Option<Pool>,
    told: Told,
}

/// ONE TILE FOR THE SAME INPUT (F-610): the pictures' tiles by what each is
/// made of (composite's `Plan::made_of` — the steps laid on it, and the
/// stamp of every stored tile they read), so a picture whose tile is made
/// of what a kept one is holds that one and makes none.
///
/// 🗣️유저 2026-11-18 (F-610, in chat): 「셀 원본을 합쳐서 1048 인데 합성 그림이
/// 6000 인 게 아주 말이 안 되네. 적어도 1048 이거나 그거보단 낮아야 … 그게
/// 아니라면 원본이 있는데 재생 소재를 만들 이유가 없잖아」 — and F-610-Q2
/// 「같은 타일은 한 벌만」. 🔬Main PC, a copy of the user's .tvpp (canvas
/// 7751×4396, 2135 tiles a picture, 27 pictures of one cut, 2026-11-18):
/// 38.2% of the tiles had the paper alone laid on them and 57.1% one row —
/// nearly all of it a row no frame of the cut changes —, each kept again
/// by every frame's picture: 3602.8 MB, where one tile for the same input
/// is 253.8 MB.
///
/// A tile is told for as long as a picture holds it: its last hold gone,
/// its slot is free and its telling forgotten ([`Pictures::release`]).
#[derive(Default)]
struct Told {
    /// The tile made of each telling.
    made: HashMap<MadeOf, TileAt>,
    /// Each such tile's telling: what is forgotten with the tile.
    of: HashMap<TileAt, MadeOf>,
    /// The tiles their maker let go while another picture holds them:
    /// weighed by no picture (kept.rs, `Kept::bytes` — a picture weighs
    /// the tiles it made), and kept all the same.
    unowned: Unowned,
}

/// The tiles no picture weighs ([`Told::unowned`]), each with the bytes
/// it was last weighed at ([`Pool::bytes_of`]), and those summed as the
/// tiles come and go: a release reads the sum and walks no tile — a
/// pen's stroke lets a tile or two go a hundred times a second.
#[derive(Default)]
struct Unowned {
    tiles: HashMap<TileAt, u64>,
    bytes: u64,
}

impl Unowned {
    /// The tile at `at` is one of them from here on, weighing `bytes`.
    /// ⚠️Put once: a tile its maker let go has no maker to let it go
    /// again (kept.rs, `Kept::let_go` — a picture's own are the tiles it
    /// ran for). Put twice, the sum would count it twice till the next
    /// rest's folds weighed all again.
    fn put(&mut self, at: TileAt, bytes: u64) {
        self.tiles.insert(at, bytes);
        self.bytes += bytes;
    }

    /// The tile at `at` is none of them.
    fn take(&mut self, at: TileAt) {
        if let Some(had) = self.tiles.remove(&at) {
            self.bytes -= had;
        }
    }

    /// Each weighed again, as `pool` keeps it now.
    fn weighed_again(&mut self, pool: &Pool) {
        self.bytes = 0;
        for (&at, bytes) in &mut self.tiles {
            *bytes = pool.bytes_of(at);
            self.bytes += *bytes;
        }
    }
}

impl Told {
    /// The tile at `at` is no picture's: told by nothing, nobody's.
    fn forget(&mut self, at: TileAt) {
        if let Some(of) = self.of.remove(&at) {
            self.made.remove(&of);
        }
        self.unowned.take(at);
    }
}

/// The pictures' books, held — through no wait ([`NoWaitHeld`]).
struct HeldBooks<'a> {
    books: MutexGuard<'a, Books>,
    _held: NoWaitHeld,
}

impl std::ops::Deref for HeldBooks<'_> {
    type Target = Books;

    fn deref(&self) -> &Books {
        &self.books
    }
}

impl std::ops::DerefMut for HeldBooks<'_> {
    fn deref_mut(&mut self) -> &mut Books {
        &mut self.books
    }
}

impl Pictures {
    fn kept(&self) -> HeldBooks<'_> {
        let books = self.0.books.lock().unwrap_or_else(PoisonError::into_inner);
        HeldBooks { books, _held: NoWaitHeld::now() }
    }

    /// 🔬Its pictures are made under the composite variant `variant` from
    /// here on — 0, as their plans lay them; each other leaves a part of
    /// the composite's pass out, its pixels wrong (composite.wgsl's
    /// `composite_variant`), for the debug window to tell what a device's
    /// GPU takes its time on. A picture made under one is told apart from
    /// one made under another (composite's `Plan::variant`).
    ///
    /// 🗣️유저 2026-11-26 (card
    /// a-warm-picture-composites-six-times-slower-on-the-galaxy-tab-Q1, 「지금
    /// 넣어 1104 에 싣는다 — 디버그 창 스위치, 기본은 끔」): a picture of
    /// CSM 14 cut 346 took the Galaxy Tab's GPU 142 ms (build 1095) and the
    /// RTX 4080's 1.45, where the bytes it reads and writes would be ten
    /// ms or so there — and leaving a part out on the RTX moved it little
    /// (the blend's share ~0.2 ms), so only the tab tells which part.
    pub(crate) fn made_under(&self, variant: u32) {
        self.0.variant.store(variant, Ordering::Relaxed);
    }

    /// The composite variant its pictures are made under ([`Self::made_under`]).
    pub(crate) fn variant(&self) -> u32 {
        self.0.variant.load(Ordering::Relaxed)
    }

    /// A pool of pages of `slots` tiles, for a test to see a picture go on
    /// to its next page.
    #[cfg(test)]
    pub(crate) fn sized(slots: usize) -> Option<Self> {
        Some(Self::of(Self::unbounded(Pool::sized(slots, MOST_NAMED, u64::MAX)?)))
    }

    /// The pictures kept in `pool`, for a test to say how many pages it
    /// makes.
    #[cfg(test)]
    fn of(pool: Pool) -> Self {
        let books = Mutex::new(Books { pool: Some(pool), told: Told::default() });
        Self(Arc::new(Shelf { books, ..Shelf::default() }))
    }

    /// `pool` kept to no budget (⛔ above).
    fn unbounded(mut pool: Pool) -> Pool {
        pool.set_budget_instead(Some(u64::MAX));
        pool
    }

    /// What `work` answers of the pool — made here where no picture has
    /// asked yet. ⚠️The pool is held for as long as `work` runs, so no run
    /// is made within it: a picture holds its slots first and is run onto
    /// them after ([`Pictures::fresh`]) — a picture dropped on one thread
    /// waits for no run of another's.
    fn with<T>(&self, engine: &Engine, work: impl FnOnce(&mut Pool) -> Option<T>) -> Option<T> {
        self.told_with(engine, |pool, _| work(pool))
    }

    /// [`Self::with`], and what the pool's tiles are told by beside it.
    fn told_with<T>(
        &self,
        engine: &Engine,
        work: impl FnOnce(&mut Pool, &mut Told) -> Option<T>,
    ) -> Option<T> {
        let mut kept = self.kept();
        if kept.pool.is_none() {
            let pool = Pool::of_pictures(engine)?;
            kept.pool = Some(Self::unbounded(pool));
        }
        let Books { pool, told } = &mut *kept;
        work(pool.as_mut().expect("made above"), told)
    }

    /// A picture's name in the pool ([`Pool::cel`]).
    pub(crate) fn cel(&self, engine: &Engine) -> Option<Cel> {
        self.with(engine, |pool| Some(pool.cel()))
    }

    /// The tiles the largest page of the pool takes ([`Pool::most_slots`]).
    pub(crate) fn slots(&self, engine: &Engine) -> Option<usize> {
        self.with(engine, |pool| Some(pool.most_slots()))
    }

    /// One more hold of each of `places` ([`Pool::hold`]) — and none more
    /// of any where one of them is not held.
    pub(crate) fn hold(&self, engine: &Engine, places: &[TileAt]) -> Option<()> {
        self.with(engine, |pool| {
            let held = places.iter().take_while(|&&at| pool.hold(at).is_some()).count();
            if held < places.len() {
                for &at in &places[..held] {
                    pool.release(at);
                }
                return None;
            }
            Some(())
        })
    }

    /// `count` fresh slots of `cel`, each held once ([`Pool::places`]), and
    /// the pool's pages as they then are: what a run is put onto. None
    /// held where the pool makes no page more.
    pub(crate) fn fresh(
        &self,
        engine: &Engine,
        cel: Cel,
        count: usize,
    ) -> Option<(Vec<TileAt>, Vec<wgpu::Buffer>)> {
        // A hand at work: the folds of the last rest stop behind the
        // batch they wait for ([`Pictures::rests`]).
        self.0.turn.fetch_add(1, Ordering::Relaxed);
        self.with(engine, |pool| {
            let places = pool.places(engine, cel, count);
            if places.len() < count {
                for &at in &places {
                    pool.release(at);
                }
                return fail("the pictures' pool makes no page more");
            }
            Some((places, pool.pages().to_vec()))
        })
    }

    /// One more hold of the tile made of each of `made_of` where one is
    /// kept, and its place — none where no tile is made of it yet, or it
    /// is told by nothing ([`Told`]).
    pub(crate) fn held_as(
        &self,
        engine: &Engine,
        made_of: &[Option<MadeOf>],
    ) -> Option<Vec<Option<TileAt>>> {
        self.told_with(engine, |pool, told| {
            let held = |of: &Option<MadeOf>| {
                let at = *told.made.get(of.as_ref()?)?;
                pool.hold(at).map(|()| at)
            };
            Some(made_of.iter().map(held).collect())
        })
    }

    /// Whether a tile made of each of `made_of` is kept — none where it is
    /// told by nothing: what [`Self::held_as`] would hold, and holds none
    /// of. ⚠️Of the books as they are, no pool made for the asking.
    pub(crate) fn keeps(&self, made_of: &[Option<MadeOf>]) -> Vec<bool> {
        let kept = self.kept();
        made_of.iter().map(|of| of.as_ref().is_some_and(|of| kept.told.made.contains_key(of))).collect()
    }

    /// The tiles at `made` — each in a fresh slot, and run onto — told
    /// from here on by what each is made of: the tile the next picture
    /// made of the same holds ([`Self::held_as`]). A telling that has its
    /// tile keeps it.
    pub(crate) fn kept_as(&self, made: impl Iterator<Item = (MadeOf, TileAt)>) {
        let mut kept = self.kept();
        let told = &mut kept.told;
        for (of, at) in made {
            if !told.made.contains_key(&of) {
                told.made.insert(of.clone(), at);
                told.of.insert(at, of);
            }
        }
    }

    /// One hold fewer of each of `places`: a picture dropped, or its tile
    /// made again in another slot — a tile nobody holds then told by
    /// nothing. `left` are those of them their picture made and holds
    /// nowhere now: nobody's own from here on, for as long as another
    /// picture holds one ([`Self::unowned_bytes`]).
    pub(crate) fn release(
        &self,
        places: impl Iterator<Item = TileAt>,
        left: impl Iterator<Item = TileAt>,
    ) {
        let mut kept = self.kept();
        let Books { pool: Some(pool), told } = &mut *kept else {
            return;
        };
        let places: Vec<TileAt> = places.collect();
        for &at in &places {
            pool.release(at);
        }
        for at in places {
            if pool.holds(at) == 0 {
                told.forget(at);
            }
        }
        for at in left.filter(|&at| pool.holds(at) > 0) {
            told.unowned.put(at, pool.bytes_of(at));
        }
        self.0.unowned.store(told.unowned.bytes, Ordering::Relaxed);
    }

    /// What each of the tiles named at `places`, held, weighs as the pool
    /// keeps it now ([`Pool::bytes_of`]), in their order: what a picture
    /// weighs its own by (kept.rs, `Kept::weighed_again`). Nothing each
    /// before any picture was kept.
    pub(crate) fn bytes_of(&self, places: &[TileAt]) -> Vec<u64> {
        let kept = self.kept();
        let of = |&at: &TileAt| kept.pool.as_ref().map_or(0, |pool| pool.bytes_of(at));
        places.iter().map(of).collect()
    }

    /// `picture` is told to weigh again whenever a rest's folds are
    /// through ([`Self::weighs_again`]), till it is dropped.
    pub(crate) fn weighed_by(&self, picture: Weak<dyn Weighs>) {
        let mut weighing = self.0.weighing.lock().unwrap_or_else(PoisonError::into_inner);
        // Those dropped since go where the list would grow for one more:
        // a playback's pictures come and go by the hundred between two
        // rests.
        if weighing.len() == weighing.capacity() {
            weighing.retain(|picture| picture.strong_count() > 0);
        }
        weighing.push(picture);
    }

    /// Every tile weighed again as the pool keeps it now: those no
    /// picture weighs, here, and each picture told to weigh its own
    /// ([`Weighs`]). On the engine's thread, the books let go before a
    /// picture is told — it asks them itself ([`Self::bytes_of`]).
    fn weighs_again(&self) {
        {
            let mut kept = self.kept();
            let Books { pool: Some(pool), told } = &mut *kept else {
                return;
            };
            told.unowned.weighed_again(pool);
            self.0.unowned.store(told.unowned.bytes, Ordering::Relaxed);
        }
        let weighing: Vec<Arc<dyn Weighs>> = {
            let weighing = self.0.weighing.lock().unwrap_or_else(PoisonError::into_inner);
            weighing.iter().filter_map(Weak::upgrade).collect()
        };
        for picture in weighing {
            picture.weighs_again();
        }
    }

    /// The bytes of the tiles pictures hold that none of them weighs — their
    /// maker gone ([`Told::unowned`]) —, each as it was last weighed
    /// ([`Pool::bytes_of`]), as the last release and the last rest left
    /// them: what the budgets and the census weigh beside each picture's
    /// own (`gpu_engine_pictures_unowned_bytes`). ⚠️Read off no book: the
    /// thread a frame is built on asks it, and a book may be held while a
    /// page is made ([`Self::with`]).
    pub(crate) fn unowned_bytes(&self) -> u64 {
        self.0.unowned.load(Ordering::Relaxed)
    }

    /// Whether this is the pool `other` is: a tile of one is no tile of
    /// another's pages.
    pub(crate) fn is(&self, other: &Self) -> bool {
        Arc::ptr_eq(&self.0, &other.0)
    }

    /// The pool as a plan is laid on a picture's tiles — those named at
    /// `places`, each held —: where each of the pool's tiles lies now
    /// ([`Pool::lying`]), and the pages those of `places` lie on, each at
    /// its own place: up to the last of them, and where none of them lies
    /// on a page before it, the first that one lies on in its place. Taken
    /// together: a tile folded since lies where it lay, its slot's bytes
    /// untouched (`folded.rs`). None before any picture was kept.
    ///
    /// ⚠️NOT THE POOL'S PAGES WHOLE: a plan that kept every page would
    /// keep made a page the pool gave back ([`Pictures::give_back`], a
    /// fold's settle) — a page is its buffer for as long as anyone keeps
    /// it. No pass binds a page none of its tiles is on
    /// (composite/mod.rs, `lay`), so what stands in such a place is read
    /// by nothing.
    ///
    /// ↩️The pages its tiles' NAMES are on, kept by the picture from its
    /// making, till the pictures' tiles were folded (F-610, 2026-11-21):
    /// a name and a place were one.
    pub(crate) fn laid(&self, places: impl Iterator<Item = TileAt>) -> Option<(Vec<wgpu::Buffer>, Lying)> {
        let kept = self.kept();
        let pool = kept.pool.as_ref()?;
        let (pages, lying) = (pool.pages(), pool.lying());
        let mut on = vec![false; pages.len()];
        for at in places {
            on[usize::from(lying.of(at).page)] = true;
        }
        let (first, last) = (on.iter().position(|&on| on), on.iter().rposition(|&on| on));
        let pages = match (first, last) {
            (Some(first), Some(last)) => {
                (0..=last).map(|page| pages[if on[page] { page } else { first }].clone()).collect()
            }
            _ => Vec::new(),
        };
        Some((pages, lying))
    }

    /// The hand rests: the pool's tiles are folded, a batch behind
    /// another ([`Pool::folds_next_unwaited`]), till none is next, a fold
    /// fails, or a picture is made ([`Pictures::fresh`] — a hand at work:
    /// they stop behind the batch they wait for). Waits for nothing. Each
    /// batch is settled on the engine's thread, under the books' lock
    /// ([`Pictures::folds_on`]) — no caller keeps these books
    /// ([`Pool::settles_unwaited`] names the caller's thread for the
    /// cels' pool, whose books are its caller's alone).
    ///
    /// 🗣️유저 2026-11-19 (F-610-Q5, in chat): 「압축은 일단 중복줄이면서
    /// 하는데 결국은 3번대로 하자. 결과가 제일 좋으니까. 할수있는거
    /// 다하면서」 — 3번: the pictures' tiles and the cels'.
    ///
    /// THE TILES A HAND IS AT ARE NOT FOLDED, by the pool's own law: a
    /// frame drawn on makes a tile or two again at every step of a
    /// stroke, each in a fresh slot of the pool's room, whose tiles no
    /// fold is handed (`folded.rs`, the module's head).
    ///
    /// Nothing where the engine has the fold's kernels compiled not yet
    /// ([`Fold::compiled`]): the next rest asks again.
    ///
    /// `told` IS CALLED ONCE THE REST'S FOLDS ARE THROUGH, once — on the
    /// engine's thread, or here where no kernel was compiled and none
    /// began —: whether the pictures were weighed again
    /// ([`Weighs`]) — true where they ended with the hand at rest still;
    /// false where a hand at work ended them, a fold failed, or no
    /// kernel was compiled. What the pictures weigh is the room their
    /// keepers have (the app's playback line), and a keeper resting for
    /// want of room looks again by this — no reader of a weight is told
    /// by the weight (`gpu_engine_screen_bytes` is read, not heard).
    pub(crate) fn rests(&self, engine: &Engine, told: FoldTold) {
        let Some(fold) = Fold::compiled(engine) else {
            told(false);
            return;
        };
        let turn = self.0.turn.fetch_add(1, Ordering::Relaxed) + 1;
        self.steps_on(engine, Arc::new(Rest { fold, told }), turn);
    }

    /// Hands the engine's thread the next step of a rest's folds
    /// ([`Self::folds_on`]), its caller waiting for none of it — run
    /// where it stands, on that thread already ([`Engine::posted`]).
    fn steps_on(&self, engine: &Engine, rest: Arc<Rest>, turn: u64) {
        let (pictures, handed) = (self.clone(), engine.clone());
        engine.posted(move || {
            pictures.folds_on(&handed, &rest, turn);
            Some(())
        });
    }

    /// Test seam: a hand at work, as a picture made says it
    /// ([`Pictures::fresh`]).
    #[cfg(test)]
    pub(crate) fn hand_at_work(&self) {
        self.0.turn.fetch_add(1, Ordering::Relaxed);
    }

    /// Settles what the folds told have folded, and — while the hand
    /// rests as it did at `turn` — hands over the next batch, told here
    /// again ([`Pictures::rests`]). On the engine's thread.
    ///
    /// 🚨ON THE ENGINE'S THREAD ALONE, A STEP A JOB OF ITS OWN: a settle
    /// says in the books where a tile lies from here on and hands over
    /// the copy of it there, and a picture is laid by those books on
    /// this thread ([`Pictures::laid`]) — settled from another, a body
    /// run meanwhile would read the folded place before its copy was
    /// submitted. Here the copy is submitted where it is handed over
    /// (`EngineThread::posts`, on its own thread).
    ///
    /// 🚨A TELLING THAT COMES WHILE THE ASK IS IN HAND IS THE ASK'S TO
    /// TAKE UP ([`FoldAsk`]), the books let go: a body handed over on
    /// this thread runs where it stands, and a fold that submits
    /// nothing tells at once, there (`fold::sized_then`) — gone on from
    /// the telling, it would take the books this ask still holds.
    fn folds_on(&self, engine: &Engine, rest: &Arc<Rest>, mut turn: u64) {
        loop {
            let asked = Arc::new(AtomicU8::new(FoldAsk::ASKING));
            if self.folded_on(engine, rest, turn, &asked) == 0 {
                // No batch is out, and none tells: this rest's folds
                // are through, and what they moved is weighed as it
                // lies ([`Weighs`]) — before the rest is told, so what
                // hears it reads the weights told.
                //
                // 🔢Not where a hand at work ended them (브러시/렌더링
                // 2026-11-21, said on F-610; no rule of the user's): the
                // walk is every picture's own tiles on this thread, where
                // the dab of the stroke that ended them waits — and the
                // next rest's folds, through, weigh all the same.
                let weighed = self.0.turn.load(Ordering::Relaxed) == turn;
                if weighed {
                    self.weighs_again();
                }
                (rest.told)(weighed);
                return;
            }
            let returned = (FoldAsk::ASKING, FoldAsk::RETURNED, Ordering::AcqRel, Ordering::Acquire);
            match asked.compare_exchange(returned.0, returned.1, returned.2, returned.3) {
                Ok(_) => return,
                Err(FoldAsk::TOLD_IT_WORKED) => {}
                // One that failed left its tiles as they are, the next
                // rest's to take again: asked for at once, a device
                // short of memory would be asked without end. Its batch
                // is settled all the same — taken back
                // ([`Pool::settles_unwaited`]).
                Err(_) => turn = 0,
            }
        }
    }

    /// [`Self::folds_on`]'s one step: how many tiles it handed over,
    /// their telling `asked`'s to say where the step has not returned.
    fn folded_on(&self, engine: &Engine, rest: &Arc<Rest>, turn: u64, asked: &Arc<AtomicU8>) -> usize {
        let mut kept = self.kept();
        let Some(pool) = kept.pool.as_mut() else {
            return 0;
        };
        pool.settles_unwaited(engine);
        if self.0.turn.load(Ordering::Relaxed) != turn {
            return 0;
        }
        let (pictures, engine_then, rest_then) = (self.clone(), engine.clone(), Arc::clone(rest));
        let asked = Arc::clone(asked);
        let told: FoldTold = Arc::new(move |worked| {
            let said = if worked { FoldAsk::TOLD_IT_WORKED } else { FoldAsk::TOLD_IT_FAILED };
            let told = (FoldAsk::ASKING, said, Ordering::AcqRel, Ordering::Acquire);
            if asked.compare_exchange(told.0, told.1, told.2, told.3).is_ok() {
                return;
            }
            // The ask has returned: the next step is a job of the
            // engine's thread, in its turn — from a thread of the
            // engine's waits, where the GPU's answer is told.
            let turn = if worked { turn } else { 0 };
            pictures.steps_on(&engine_then, Arc::clone(&rest_then), turn);
        });
        // SAFETY: `told` keeps the rest, and the kernels with it, alive
        // till it is called and let go of, and is any thread's to call.
        unsafe { pool.folds_next_unwaited(engine, &raw const rest.fold, FOLD_BATCH, told) }
    }

    /// The bytes of the tiles named at `places`, each held — a tile's
    /// each, in order, whatever it lies as ([`Pool::read`]) —, for a test
    /// to read a kept picture by. ↩️Copied off the pages a picture named,
    /// each as it is, till the pictures' tiles could lie folded
    /// (2026-11-21).
    ///
    /// 🚨THE BOOKS LET GO BEFORE ITS WAIT: the copy out is submitted with
    /// them held, ahead of whatever is submitted after ([`Pool::gathered`]),
    /// and mapped once they are let go — a wait stands aside, and a body
    /// that takes the turn meanwhile may ask for the books
    /// ([`NoWaitHeld`] has the stand it made). ↩️They were held through the
    /// map till 2026-12-15.
    ///
    /// 🚨ON THE ENGINE'S THREAD, THE BOOKS TAKEN THERE: a read submits,
    /// and a submit is that thread's (`Queue::submit`) — the books taken
    /// on the caller's would be held through its wait for the thread,
    /// where a picture let go waits for the books (a screen's free,
    /// `Kept`'s drop): each for the other, for good. No holder of the
    /// books waits for a run ([`Self::with`]).
    /// 🔬2026-11-21, the crate's screen tests and the composite's ABI
    /// tests run together (main PC, the machine quiet): the tests' engine
    /// stood so in three runs of three, read off its threads' stacks
    /// (cdb) — its own thread in a screen's free at `Pictures::release`,
    /// a test's in this read at `Queue::submit`. ↩️The books were taken
    /// here, on the caller's thread, for the first hours of the day.
    #[cfg(test)]
    pub(crate) fn read(&self, engine: &Engine, places: &[TileAt]) -> Option<Vec<u8>> {
        let mut bytes = vec![0; places.len() * TILE_BYTES as usize];
        if places.is_empty() {
            return Some(bytes);
        }
        engine.on_thread(|| {
            let out = engine.readback(places.len() as u64 * TILE_BYTES);
            {
                let kept = self.kept();
                let pool = kept.pool.as_ref()?;
                pool.all_held(places)?;
                pool.gathered(engine, places, &out)?;
            }
            engine.mapped_into(&out, &mut bytes)
        })?;
        Some(bytes)
    }

    /// Test seam: where the tile named `at` lies now ([`Pool::lies`]).
    #[cfg(test)]
    pub(crate) fn lies(&self, at: TileAt) -> TileAt {
        self.kept().pool.as_ref().map_or(at, |pool| pool.lies(at))
    }

    /// The bytes of the pool's pages made ([`Pool::bytes`]) — one given
    /// back or away counts nothing: what the frame statistics' MEMORY line
    /// says the engine's pictures hold (`gpu_engine_pictures_bytes`), and
    /// what tests count.
    pub(crate) fn bytes(&self) -> u64 {
        self.kept().pool.as_ref().map_or(0, Pool::bytes)
    }

    /// The pool's pages, for a test to count them.
    #[cfg(test)]
    pub(crate) fn pages(&self) -> Vec<wgpu::Buffer> {
        self.kept().pool.as_ref().map_or_else(Vec::new, |pool| pool.pages().to_vec())
    }

    /// Test seam: the bytes the pool keeps made for the tiles pictures
    /// hold — its pages less what is idle on them ([`Pool::bytes`],
    /// [`Pool::idle_bytes`]): what the pictures' weights come to, with the
    /// tiles none of them weighs.
    #[cfg(test)]
    pub(crate) fn held_bytes(&self) -> u64 {
        self.kept().pool.as_ref().map_or(0, |pool| pool.bytes() - pool.idle_bytes())
    }

    /// Test seam: pages of `slots` tiles for these pictures, none kept
    /// yet — an engine's own, for a test to fill a page with a picture of
    /// a few tiles.
    #[cfg(test)]
    pub(crate) fn paged_by(&self, slots: usize) {
        let mut kept = self.kept();
        assert!(kept.pool.is_none(), "a picture is kept already");
        kept.pool = Pool::sized(slots, MOST_NAMED, u64::MAX).map(Self::unbounded);
    }

    /// Test seam: how many are told to weigh again, those dropped and
    /// not yet struck off among them ([`Self::weighed_by`]).
    #[cfg(test)]
    pub(crate) fn told_to_weigh(&self) -> usize {
        self.0.weighing.lock().unwrap_or_else(PoisonError::into_inner).len()
    }

    /// Gives back the pages no picture is on, the last first — the page made
    /// ahead first of all —, till the slots no picture holds are `most_idle`
    /// bytes or no such page is left ([`Pool::give_back`]). ⛔Not till the
    /// pages are that many: a page a picture is on is none of what is idle,
    /// and a line that moved under the pictures leaves them their pages
    /// (`gpu_engine_pictures_give_back`).
    pub(crate) fn give_back(&self, engine: &Engine, most_idle: u64) {
        if let Some(pool) = self.kept().pool.as_mut() {
            let held = pool.bytes() - pool.idle_bytes();
            pool.give_back(engine, held.saturating_add(most_idle));
        }
    }

    /// The bytes of the slots no picture holds on the pages made
    /// ([`Pool::idle_bytes`]), and of the page made ahead of the picture
    /// that will need it ([`Pool::ahead_bytes`]): made, and no picture's.
    ///
    /// ★The page made ahead counted (관제 2026-11-16 08:28 ①, card
    /// a-picture-lay-holds-the-raster-thread): the memory census reads this
    /// line, and the give-back weighs it (`gpu_engine_pictures_give_back`)
    /// — off it, the page would be a share of the GPU's memory no row names
    /// and no warning lets go.
    pub(crate) fn idle_bytes(&self) -> u64 {
        self.kept().pool.as_ref().map_or(0, |pool| pool.idle_bytes() + pool.ahead_bytes())
    }

    /// The bytes of the page made ahead ([`Pool::ahead_bytes`]), among the
    /// idle ones.
    #[cfg(test)]
    pub(crate) fn ahead_bytes(&self) -> u64 {
        self.kept().pool.as_ref().map_or(0, Pool::ahead_bytes)
    }
}

/// Where an ask of a rest's folds stands with its telling
/// ([`Pictures::folds_on`]): in hand, the books with it; returned, the
/// telling the next step's to hand over; or told while it was in hand.
struct FoldAsk;

impl FoldAsk {
    const ASKING: u8 = 0;
    const RETURNED: u8 = 1;
    const TOLD_IT_WORKED: u8 = 2;
    const TOLD_IT_FAILED: u8 = 3;
}

/// Whether `page` is made and nobody's: a page of tiles, every slot of
/// it free — one away is given back as its last slot is
/// ([`Pool::release`]), and is never this. A page of folded tiles no
/// tile lies on is given back where a fold is settled (`folded.rs`).
fn nobody_s(page: &Option<Page>) -> bool {
    matches!(page, Some(Page::Tiles(Slots { cel: None, .. })))
}

/// A page's buffer of `size` bytes — a page or a page given back's stand-in
/// —, or none where the device refuses it for want of memory. A stroke's
/// pages are made here too (dab/stroke.rs), its first in the launch that
/// waited 61 ms for a block of wgpu's ③; ⚠️what the driver hands over is
/// their bytes, which a stroke zeroes itself ([`platform::buffer_apart`]).
///
/// ⚠️No test reaches a driver's refusal: a 0% threshold opens no device,
/// wgpu's own zero buffer refused first
/// (wgpu-core-30.0.1/src/device/resource.rs:464), and wgpu makes no D3D12
/// buffer past 2 GiB (wgpu-hal-30.0.1/src/dx12/adapter.rs:916), too few
/// bytes for a driver to refuse.
///
/// ⚖️APART FROM wgpu's ALLOCATOR, WHEREVER IT IS ONE OF BLOCKS — D3D12's
/// and Vulkan's ([`platform::buffer_apart`] has the numbers); Metal makes
/// each buffer of its own (wgpu-hal metal/device.rs,
/// `newBufferWithLength`). For two reasons, each measured on one device:
/// ①the Surface's — wgpu makes a buffer within the one lock of its
/// allocator, held as long as a new block of the device's memory takes,
/// and a page made on the pages' thread so held each body of the engine's
/// thread that made a buffer meanwhile; ②a Galaxy Tab's (F-627) — a page
/// in one of the allocator's blocks holds the block whole till nothing
/// else lies in it, and the pages left standing as a heavy tab closed held
/// 768 MiB of them; ③the Surface's again (검증/서피스 2026-12-16) — a
/// stroke's first pages, made in the allocator at a launch's first
/// pen-down, made it take a block more, 64 to 128 MiB, and that screen
/// took 61 ms where every stroke after took 14 at most.
/// ↩️Till 2026-12-03 on Windows alone: whether Vulkan's allocator held the
/// bodies so was to be measured on Android — the old devices', the
/// weakest — and its pages made apart too where it did (관제 2026-11-16
/// 08:28, card a-picture-lay-holds-the-raster-thread). F-627's blocks made
/// them apart first; the lock stays unmeasured there.
///
/// What making it took is told as a part of the body that asked, by where
/// it was asked ([`Engine::part_ended`]) while the engine is timed: 🔬관제
/// 2026-12-17 (card the-first-stroke-after-launch-holds-one-screen-61-ms-
/// on-the-surface), a Galaxy Tab's first stroke took a 32 MB block more.
#[track_caller]
pub(crate) fn page_made(engine: &Engine, label: &str, size: u64) -> Option<wgpu::Buffer> {
    let making = engine.part_begun();
    let desc = wgpu::BufferDescriptor {
        label: Some(label),
        size,
        // Bound by the passes, copied to by the write path and copied
        // from where its bytes are read back (connection-round-checklist
        // B: saving, cooling, an undo record parked).
        usage: wgpu::BufferUsages::STORAGE | wgpu::BufferUsages::COPY_DST | wgpu::BufferUsages::COPY_SRC,
        mapped_at_creation: false,
    };
    let page = platform::buffer_apart(engine.device(), &desc);
    engine.part_ended(making, std::panic::Location::caller());
    page
}

/// A pool that makes no page past `most_bytes` (1a ③ — its store gives
/// the budget), each of `most_page_bytes` at most — which the app asks
/// past any page, leaving each as large as the pool makes one
/// ([`Pool::paged`]). Null on failure — a page that holds no tile is one;
/// see the last error.
///
/// 🔢브러시/렌더링's (2026-11-19, F-610), not the user's: the bound on a
/// page is here for the tests past the crate. A page with a slot free is
/// the pool's room, none of whose tiles is a fold's (`folded.rs`), so a
/// test of the folds fills a page — and one of 128 MiB is 2,048 tiles
/// stored, in each test that folds one.
///
/// 🚨★A POOL IS ITS CALLER'S ALONE: its books — which slot holds what, and
/// its pages — are read and written by its verbs with no lock: on the
/// calling thread (`gpu_engine_pool_store`, `gpu_engine_pool_release`),
/// and on the engine's while the caller stays in the call
/// (`gpu_engine_pool_read`). So one thread calls a pool's verbs, one at a
/// time: the isolate that has it (`GpuPool`, which nothing makes again
/// from its address). What a body leans on it for
/// (the-ui-thread-never-enters-the-driver, 2026-11-15): one that waits for
/// the GPU leaves the engine's thread to the bodies behind it
/// (`Engine::wait_within`), and comes back to books no body of another
/// caller wrote meanwhile — a cel's pixels counted, read and then put
/// (`CelPixels::passed`), a read of the pool itself. Each verb's
/// `# Safety` says it by "its caller's alone".
///
/// # Safety
/// `engine` is live; the pool is freed before it.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_pool_new(
    engine: *const Engine,
    most_page_bytes: u64,
    most_bytes: u64,
) -> *mut Pool {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    engine.on_thread(|| {
        // The cels' pool: its pages one size, its first the most it makes.
        Pool::paged(engine, most_page_bytes, most_page_bytes, most_bytes)
            .map_or(std::ptr::null_mut(), |pool| engine.hands(pool))
    })
}

/// A test's pool, as `gpu_engine_pool_new` makes it — and where it made
/// none, the failure it told, at once.
///
/// 🔬A null read through is no failure but the process's end, the
/// failures before it untold (the landing gate, 2026-12-18: 38 tests red,
/// then an abort in a pool's slots).
///
/// # Safety
/// As `gpu_engine_pool_new`.
#[cfg(test)]
#[track_caller]
pub(crate) unsafe fn a_pool(engine: *const Engine, most_page_bytes: u64, most_bytes: u64) -> *mut Pool {
    // SAFETY: the caller's, as `gpu_engine_pool_new`'s.
    let pool = unsafe { gpu_engine_pool_new(engine, most_page_bytes, most_bytes) };
    let (page, most) = (most_page_bytes, most_bytes);
    assert!(!pool.is_null(), "no pool of {page} bytes a page, {most} in all: {}", crate::testing::last_error());
    pool
}

/// # Safety
/// `pool` came from `gpu_engine_pool_new`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_pool_free(pool: *mut Pool) {
    // SAFETY: see the function's contract.
    unsafe { let_go(pool) };
}

/// The side of the tiles a pool stores, in texels: a tile is that square of
/// straight RGBA8.
#[unsafe(no_mangle)]
pub extern "C" fn gpu_engine_tile_side() -> u32 {
    TILE
}

/// A cel of its own, by the number the store names it with.
///
/// # Safety
/// `pool` is live and its caller's alone (`gpu_engine_pool_new`).
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_pool_cel(pool: *mut Pool) -> u32 {
    // SAFETY: see the function's contract.
    let pool = unsafe { &mut *pool };
    pool.cel().0
}

/// Gives the `count` tiles at `tiles` — straight RGBA8, a tile's bytes at
/// each — fresh slots of the cel `cel`, writes each one's place to `pages`
/// and `slots`, and hands their copy there to the engine's thread, waiting
/// for none of it ([`Pool::lands_unwaited`], which says how `told` is
/// called with `number`). Returns how many it gave a slot, the first of
/// them: all, or fewer where the pool is full at the next. The places of a
/// copy not written are told by [`gpu_engine_pool_unwritten`] too. Each
/// slot it gives has the next page made ahead where one is near
/// ([`Pool::fresh`]).
///
/// 🚨WHY UNWAITED (B1-b of the-ui-thread-never-enters-the-driver,
/// 2026-11-15): after the screen's compose and show were handed over, the
/// store was what the UI's thread waited on most — 395 calls and 630 ms of
/// S5_BA cut 352 filling its band, up to 30.6 ms one (k851); of its body,
/// the staging made, mapped and filled took 68%, the put and submit 22%
/// (k884). The books stay the caller's, so its slots are told at once, as
/// before. ⛔The bytes are not copied here first: that copy is the staging's
/// own, which the caller would then pay.
///
/// # Safety
/// `pool` and `engine` are live, the pool made on `engine` and its
/// caller's alone (`gpu_engine_pool_new`); `tiles` holds `count` pointers
/// to a tile's bytes each, alive till `told` is called — the engine's
/// thread reads them then; `pages` and `slots` hold `count` each; and
/// `told` is one any thread may call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_pool_store(
    pool: *mut Pool,
    engine: *const Engine,
    cel: u32,
    tiles: *const *const u8,
    count: usize,
    pages: *mut u16,
    slots: *mut u16,
    told: Listener,
    number: u64,
) -> usize {
    // SAFETY: see the function's contract.
    let (pool, engine) = unsafe { (&mut *pool, &*engine) };
    // SAFETY: `tiles` holds `count` pointers.
    let bytes: Vec<*const u8> = (0..count).map(|at| unsafe { *tiles.add(at) }).collect();
    let put = move |engine: &Engine, writing: &Writing| {
        let tiles: Vec<&[u8]> = bytes
            .iter()
            // SAFETY: a tile's bytes at each pointer, alive till `told` is
            // called (the function's contract).
            .map(|&at| unsafe { std::slice::from_raw_parts(at, TILE_BYTES as usize) })
            .collect();
        writing.write_or_say(engine, &tiles)
    };
    // SAFETY: each pointer's bytes are alive till `told` is called (the
    // function's contract); `told` is one any thread may call.
    let places = unsafe { pool.lands_unwaited(engine, (Cel(cel), count), (told, number), put) };
    for (at, place) in places.iter().enumerate() {
        // SAFETY: `pages` and `slots` hold `count` each, and no more are given.
        unsafe {
            *pages.add(at) = place.page;
            *slots.add(at) = place.slot;
        }
    }
    places.len()
}

/// Writes to `pages` and `slots` the places stores handed over unwaited
/// held and did not write since this was last asked — `capacity` at most,
/// the rest kept for the next ask — and returns how many it wrote: theirs
/// to let go, whose tiles are not there ([`gpu_engine_pool_store`]).
///
/// # Safety
/// `pool` is live and its caller's alone (`gpu_engine_pool_new`), and
/// `pages` and `slots` hold `capacity` each.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_pool_unwritten(
    pool: *mut Pool,
    pages: *mut u16,
    slots: *mut u16,
    capacity: usize,
) -> usize {
    // SAFETY: see the function's contract.
    let pool = unsafe { &mut *pool };
    let unwritten: Vec<TileAt> = {
        let mut held = pool.unwritten.held();
        let taken = held.len().min(capacity);
        held.drain(..taken).collect()
    };
    for (at, place) in unwritten.iter().enumerate() {
        // SAFETY: `pages` and `slots` hold `capacity` each, and no more are written.
        unsafe {
            *pages.add(at) = place.page;
            *slots.add(at) = place.slot;
        }
    }
    unwritten.len()
}

/// Hands the engine's thread a fold of the tiles of `pool` next to fold —
/// `most` of them at most ([`Pool::to_fold`]) — by the kernels `fold`,
/// waiting for none of it ([`Pool::folds_unwaited`], which says how
/// `told` is called with `number`, and why the kernels are handed in):
/// `gpu_engine_pool_settle` is its caller's once it is told.
/// Returns how many it handed over; none, and `told` is not called — no
/// tile of the pool's is left to fold as it stands
/// ([`Pool::folds_next_unwaited`]).
///
/// # Safety
/// `pool` and `engine` are live, the pool made on `engine` and its
/// caller's alone (`gpu_engine_pool_new`); `fold` came from
/// `gpu_engine_fold_new` on `engine` and is alive till `told` is called;
/// `told` is one any thread may call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_pool_fold(
    pool: *mut Pool,
    engine: *const Engine,
    fold: *const Fold,
    most: usize,
    told: Listener,
    number: u64,
) -> usize {
    // SAFETY: see the function's contract.
    let (pool, engine) = unsafe { (&mut *pool, &*engine) };
    // SAFETY: `fold` is alive till `told` is called, and `told` is one any
    // thread may call (the function's contract).
    unsafe { pool.folds_next_unwaited(engine, fold, most, told_by(told.now(), number)) }
}

/// Gives the tiles the folds told have folded their places, and hands
/// their copy there to the engine's thread, waiting for none of it
/// ([`Pool::settles_unwaited`]). Returns how many it settled.
///
/// # Safety
/// `pool` and `engine` are live, the pool made on `engine` and its
/// caller's alone (`gpu_engine_pool_new`).
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_pool_settle(pool: *mut Pool, engine: *const Engine) -> usize {
    // SAFETY: see the function's contract.
    let (pool, engine) = unsafe { (&mut *pool, &*engine) };
    pool.settles_unwaited(engine)
}

/// Lets the slot at (`page`, `slot`) go — the store let its tile go. False
/// where none holds it; see the last error.
///
/// # Safety
/// `pool` is live and its caller's alone (`gpu_engine_pool_new`).
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_pool_release(pool: *mut Pool, page: u16, slot: u16) -> bool {
    // SAFETY: see the function's contract.
    let pool = unsafe { &mut *pool };
    pool.release(TileAt { page, slot }).is_some()
}

/// Reads the `count` tiles `tiles` names — each a tile's word
/// ([`TileAt::word`]) — back into `into`, a tile's bytes each, in order
/// ([`Pool::read`]). False where one is not held; see the last error.
///
/// # Safety
/// `pool` and `engine` are live, the pool made on `engine` and its
/// caller's alone (`gpu_engine_pool_new`); `tiles` holds `count` words and
/// `into` the bytes of `count` tiles.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_pool_read(
    pool: *const Pool,
    engine: *const Engine,
    tiles: *const u32,
    count: usize,
    into: *mut u8,
) -> bool {
    // SAFETY: see the function's contract.
    let (pool, engine) = unsafe { (&*pool, &*engine) };
    engine.on_thread(|| {
        // SAFETY: `tiles` holds `count` words.
        let Some(places) = (unsafe { named(tiles, count) }) else {
            return false;
        };
        // SAFETY: `into` holds the bytes of `count` tiles.
        let into = unsafe { std::slice::from_raw_parts_mut(into, count * TILE_BYTES as usize) };
        pool.read(engine, &places, into).is_some()
    })
}

/// The `count` tiles `tiles` names — each a tile's word ([`TileAt::word`])
/// — on their way back ([`Pool::read_out_then`]): their bytes as their
/// slots hold them now, a tile's each, in order, gathered and mapped on the
/// engine's thread — its caller waiting for none of it, nor for that
/// thread's turn — and handed over as rows of a tile's bytes
/// (`gpu_engine_readout_rows`) once `then` is told, from that thread, with
/// `wait` and whether they were mapped. Null where one is not held or none
/// is asked — and `then` is not told; see the last error.
///
/// # Safety
/// `pool` and `engine` are live, the pool made on `engine` and its
/// caller's alone (`gpu_engine_pool_new`); `tiles` holds `count` words;
/// the readout is asked nothing, nor freed, till `then` is called, which
/// is one any thread may call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_pool_readout_then(
    pool: *const Pool,
    engine: *const Engine,
    tiles: *const u32,
    count: usize,
    then: Listener,
    wait: u64,
) -> *mut Readout {
    // SAFETY: see the function's contract.
    let (pool, engine) = unsafe { (&*pool, &*engine) };
    // SAFETY: `tiles` holds `count` words.
    let Some(places) = (unsafe { named(tiles, count) }) else {
        return std::ptr::null_mut();
    };
    let then = then.now();
    let (readout, waited) = readout_to_come(engine, count as u64 * TILE_BYTES);
    let told = move |ended: Result<wgpu::Buffer, String>| {
        let mapped = ended.is_ok();
        // SAFETY: the caller asks nothing of it till `then` (the contract).
        unsafe { waited.end(ended) };
        then.tell(wait, mapped);
    };
    if pool.read_out_then(engine, &places, told).is_none() {
        // SAFETY: made above, and handed to no one. Let go of as a freed
        // readout is (`gpu_engine_readout_free`): with no wait.
        unsafe { let_go_unwaited(readout) };
        return std::ptr::null_mut();
    }
    readout
}

/// The tiles the `count` words at `tiles` name, or nothing where one names
/// none; see the last error.
///
/// # Safety
/// `tiles` holds `count` words.
unsafe fn named(tiles: *const u32, count: usize) -> Option<Vec<TileAt>> {
    // SAFETY: see the function's contract.
    let words = unsafe { std::slice::from_raw_parts(tiles, count) };
    let places = words.iter().copied().map(TileAt::of_word).collect::<Option<Vec<_>>>();
    places.or_else(|| fail("a tile to read named by no tile's word"))
}

/// Makes no page more past `most_bytes` ([`Pool::set_most_bytes`]) — the
/// store's budget as the allowance moves, and past it for the tiles one of
/// its calls holds.
///
/// # Safety
/// `pool` is live and its caller's alone (`gpu_engine_pool_new`).
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_pool_most_bytes(pool: *mut Pool, most_bytes: u64) {
    // SAFETY: see the function's contract.
    let pool = unsafe { &mut *pool };
    pool.set_most_bytes(most_bytes);
}

/// Keeps to `bytes` in place of the budget the OS gives this process
/// ([`Pool::set_budget_instead`]); the OS's again where negative.
///
/// # Safety
/// `pool` is live and its caller's alone (`gpu_engine_pool_new`).
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_pool_budget_instead(pool: *mut Pool, bytes: i64) {
    // SAFETY: see the function's contract.
    let pool = unsafe { &mut *pool };
    pool.set_budget_instead(u64::try_from(bytes).ok());
}

/// Gives back the pages nobody holds till the pages hold `most_bytes`
/// ([`Pool::give_back`]).
///
/// # Safety
/// `pool` and `engine` are live, the pool made on `engine` and its
/// caller's alone (`gpu_engine_pool_new`).
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_pool_give_back(pool: *mut Pool, engine: *const Engine, most_bytes: u64) {
    // SAFETY: see the function's contract.
    let (pool, engine) = unsafe { (&mut *pool, &*engine) };
    pool.give_back(engine, most_bytes);
}

/// Has the pages' thread make `pool`'s next page ahead of the store that
/// needs it, where less than half a page is free — its first, where it has
/// none ([`Pool::make_a_page_ahead`]) —, waiting for none of it: the app
/// asks as a project opens.
///
/// # Safety
/// `pool` and `engine` are live, the pool made on `engine` and its
/// caller's alone (`gpu_engine_pool_new`).
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_pool_page_ahead(pool: *mut Pool, engine: *const Engine) {
    // SAFETY: see the function's contract.
    let (pool, engine) = unsafe { (&mut *pool, &*engine) };
    pool.make_a_page_ahead(engine);
}

/// The bytes of the pages a pool has made ([`Pool::bytes`]).
///
/// # Safety
/// `pool` is live and its caller's alone (`gpu_engine_pool_new`).
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_pool_bytes(pool: *const Pool) -> u64 {
    // SAFETY: see the function's contract.
    let pool = unsafe { &*pool };
    pool.bytes()
}

/// The bytes of the page a pool made ahead of the store that needs it
/// ([`Pool::ahead_bytes`]).
///
/// # Safety
/// `pool` is live and its caller's alone (`gpu_engine_pool_new`).
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_pool_ahead_bytes(pool: *const Pool) -> u64 {
    // SAFETY: see the function's contract.
    let pool = unsafe { &*pool };
    pool.ahead_bytes()
}

/// The bytes of a pool's pages of folded tiles ([`Pool::folded_bytes`]).
///
/// # Safety
/// `pool` is live and its caller's alone (`gpu_engine_pool_new`).
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_pool_folded_bytes(pool: *const Pool) -> u64 {
    // SAFETY: see the function's contract.
    let pool = unsafe { &*pool };
    pool.folded_bytes()
}
