//! A stroke as the app draws it (flip lane ⓒ): the pages its dabs pile on,
//! tiles taken on them as the dabs reach them, and the tiles it makes of a
//! cel.
//!
//! What it makes of a cel is one plan — the cel's tile, and over it the
//! stroke's view at the stroke's opacity, in its mode, under the selection —
//! which the executor lays and the write path puts in fresh slots of the
//! pool. The same call shows a stroke and finishes it: what is on screen
//! with the pen down is what lands when it lifts (유저 09-17).
//!
//! The stroke's pages are kept for the next stroke, cleared where it wrote:
//! a page takes a device tens of ms to make (11-08), a pause at each
//! pen-down were they made anew.
//!
//! 🔬THE FIRST PAGE IS MADE AHEAD, AND EVERY PAGE APART FROM wgpu's
//! ALLOCATOR (card the-first-stroke-after-launch-holds-one-screen-61-ms-on-
//! the-surface, 검증/서피스 2026-12-16): the first stroke of a launch held
//! one screen 61 ms on the Surface, each after it 14 ms at most — and it
//! was that stroke's pages, made in wgpu's allocator, that took a block of
//! the device's memory more (64 to 128 MiB, five blocks to six; the
//! census's 「strokes」 0 to 24 MB, the rest of it unmoved), the lock the
//! engine's thread made its buffers under held as long
//! (`platform::buffer_apart`). So a page is made as the pool makes its own
//! ([`pool::page_made`]), and the stroke the app compiles ahead makes its
//! first there too, off the engine's thread ([`Stroke::page_ahead`]).
//! ⚖️What it costs: a page of planes and one of the view, 24 MiB, held from
//! the launch where a launch draws nothing — the price 유저 2026-12-14 took
//! for the pool's first page (card the-start-of-every-stroke-stalls-on-the-
//! galaxy-tab: 「미리만들기 대가 24mb쓰는거정도는 문제없어보이는데」).
//!
//! Two strokes keep a PICTURE on the same pages in place of ink: the cel
//! where the stroke has been, each dab rewriting it; and what they make of
//! a cel is that picture finished under the stroke's cover. A blur's
//! (dab/blur.rs) has nothing to pile and no view. A mixing brush's runs its
//! steps before each pile (dab/mix.rs), the stroke keeping the book — what
//! the brush carries and what each step laid — till it is cleared, and its
//! view holds how much its dabs have laid (pile.wgsl).

#[cfg(test)]
#[path = "stroke_tests.rs"]
mod tests;

use std::collections::HashMap;
use std::collections::hash_map::Entry;
use std::ops::Range;
use std::sync::atomic::{AtomicU64, Ordering};

use super::blur::{Blurs, Cover, blurs_anything, window_of};
use super::landing::{self, Asked, Finished, Laid, Landed, Over, box_of, under_of};
use super::mix::{Book, MixRun, Mixes, Picture, Step, met_by};
use super::{Ahead, Dab, Dabs, KeptPlans, Paper, Second, StrokeTile, Written};
use crate::device::{Encoding, Engine};
use crate::fail;
use crate::kernels::composite::{Composite, TILE, TILE_BYTES, TILE_TEXELS, TileAt, TileSet};
use crate::kernels::pool::{self, Cel, Pool};
use crate::kernels::shared::{Copied, copied};
use crate::kernels::write::Write;

/// The tiles a page of the stroke's holds: its planes' 16 MiB, its view's 8
/// — well under what any device binds, and a pen stroke's dabs reach a page
/// or two. ⏳My number, not measured: settle it where a page's making shows
/// at pen-down on the Surface.
const TILES_A_PAGE: usize = 128;
/// A tile's bytes on the planes: two words a pixel.
const PLANE_TILE_BYTES: u64 = TILE_TEXELS * 8;
/// The kernels a stroke runs and the pages it has made, its tiles on them.
pub(crate) struct Stroke {
    dabs: Dabs,
    write: Write,
    planes: Vec<wgpu::Buffer>,
    view: Vec<wgpu::Buffer>,
    /// The second plane's — none till a stroke with a second tip comes.
    levels: Vec<wgpu::Buffer>,
    /// The pages made that no pass has run over yet, zeroed before one does
    /// ([`Stroke::zeroed`]): a page made apart from wgpu's allocator holds
    /// what the driver handed over (platform/vulkan.rs), where a pile adds
    /// to what its planes hold and a clear zeroes only what was written.
    unzeroed: Vec<wgpu::Buffer>,
    /// The bytes of the pages made, counted as each is ([`make_pages`]):
    /// what any thread may ask while the engine's works on the stroke
    /// ([`Stroke::bytes_at`]).
    counted: AtomicU64,
    /// Each tile reached, in the slot the count made it: the slots are taken
    /// in order, so the count says where each page's written ones end.
    tiles: HashMap<(i32, i32), TileAt>,
    mixes: Mixes,
    book: Book,
    /// Whether its planes are a mixing brush's picture
    /// ([`Stroke::pile_mixed`]): what [`Stroke::made_picture`] finishes it
    /// by.
    mixed: bool,
    /// Why a pile or a rub handed over unwaited failed, the first since the
    /// stroke was cleared: what reads the stroke next fails by it
    /// ([`Stroke::unrefused`]).
    refused: Option<String>,
    /// The tiles a pile wrote the view of whole ([`Written`]), and the view
    /// they were written under — the second tip's mode and density, none
    /// for a stroke with none.
    written: Written,
    written_under: Option<(u32, u64)>,
    /// Where the last pile showed dabs it did not keep ([`Ahead`]): walked
    /// again by the next, whatever that one lays.
    shown: Vec<[i32; 4]>,
    /// The picture as it was under the rubs, or a mixing brush's dabs, the
    /// last call showed and did not keep ([`Stroke::rub`],
    /// [`Stroke::put_by`]).
    aside: Aside,
}

/// A kind of the stroke's pages, and a tile's bytes on them.
type Kept<'a> = (&'a [wgpu::Buffer], u64);

/// The pages a mixing brush's dabs change: its picture's, how much they have
/// laid, and its second tip's where it has one.
fn kept_pages<'a>(planes: &'a [wgpu::Buffer], view: &'a [wgpu::Buffer], levels: &'a [wgpu::Buffer]) -> Vec<Kept<'a>> {
    let kinds = [(planes, PLANE_TILE_BYTES), (view, TILE_BYTES), (levels, TILE_BYTES)];
    kinds.into_iter().filter(|(pages, _)| !pages.is_empty()).collect()
}

/// Tiles of a stroke's picture put by: a rub rewrites the picture itself,
/// and so does a mixing brush's dab, so what shows one ahead takes it back
/// from here. ⚖️A copy a tile each way, these two's alone — any other pile
/// shows ahead in its view, and copies nothing ([`Ahead`]).
#[derive(Default)]
struct Aside {
    buffer: Option<wgpu::Buffer>,
    tiles: Vec<TileAt>,
}

impl Aside {
    /// Puts `tiles` of each of `kept` by, to be taken back by
    /// [`Aside::back`] of the same.
    fn put(&mut self, engine: &Engine, kept: &[Kept], tiles: Vec<TileAt>) {
        let bytes = tiles.len() as u64 * kept.iter().map(|(_, tile)| tile).sum::<u64>();
        if self.buffer.as_ref().is_none_or(|buffer| buffer.size() < bytes) {
            self.buffer = Some(engine.device().create_buffer(&wgpu::BufferDescriptor {
                label: Some("a stroke's picture put by"),
                size: 2 * bytes,
                usage: wgpu::BufferUsages::COPY_DST | wgpu::BufferUsages::COPY_SRC,
                mapped_at_creation: false,
            }));
        }
        self.tiles = tiles;
        self.copy(engine, kept, |kept, by, bytes| Copied { from: kept, into: by, bytes });
    }

    /// The tiles put by, back in `kept`; none is by any more.
    fn back(&mut self, engine: &Engine, kept: &[Kept]) {
        self.copy(engine, kept, |kept, by, bytes| Copied { from: by, into: kept, bytes });
        self.tiles.clear();
    }

    /// Copies each tile of each kind by one way or the other: `way` says
    /// which of its two places is read, and which written.
    fn copy<'a>(
        &'a self,
        engine: &Engine,
        kept: &[Kept<'a>],
        way: impl Fn((&'a wgpu::Buffer, u64), (&'a wgpu::Buffer, u64), u64) -> Copied<&'a wgpu::Buffer>,
    ) {
        let Some(by) = self.buffer.as_ref().filter(|_| !self.tiles.is_empty()) else {
            return;
        };
        let mut encoder =
            engine.device().create_command_encoder(&wgpu::CommandEncoderDescriptor::default());
        let mut from = 0;
        for &(pages, bytes) in kept {
            copied(
                &mut encoder,
                self.tiles.iter().enumerate().map(|(index, tile)| {
                    let kept = (&pages[usize::from(tile.page)], u64::from(tile.slot) * bytes);
                    way(kept, (by, from + index as u64 * bytes), bytes)
                }),
            );
            from += self.tiles.len() as u64 * bytes;
        }
        engine.queue.submit([encoder.finish()]);
    }
}

/// A mixing brush's part of a pile ([`Stroke::pile_mixed`]): the `steps` to
/// run before it, `first` the first's place in the stroke's chain and `kept`
/// of them the chain's, the rest of dabs shown ahead; the dabs
/// `colours` names by their index, with the step each takes the colour of;
/// what the picture is made with — the blur's kernels, the executor and the
/// pool's pages —; and the cel's tile at each coordinate the pile meets
/// ([`met_by`]), none where it has none.
pub(crate) struct Mix<'a> {
    pub(crate) steps: &'a [Step],
    pub(crate) kept: usize,
    pub(crate) first: u32,
    pub(crate) colours: &'a [(usize, u32)],
    pub(crate) tools: (&'a Blurs, &'a Composite, &'a [wgpu::Buffer]),
    pub(crate) told: &'a HashMap<(i32, i32), Option<TileAt>>,
}

/// The steps one pile of a mixing brush's runs, as [`Mix`] tells them.
struct Run<'a> {
    steps: &'a [Step],
    first: u32,
    colours: &'a [(usize, u32)],
}

impl Stroke {
    /// A stroke of no tiles — or nothing, where the device binds too few
    /// storage buffers a stage for its kernels.
    pub(crate) fn new(engine: &Engine) -> Option<Self> {
        Some(Self {
            dabs: Dabs::new(engine)?,
            write: Write::new(engine)?,
            planes: Vec::new(),
            view: Vec::new(),
            levels: Vec::new(),
            unzeroed: Vec::new(),
            counted: AtomicU64::new(0),
            tiles: HashMap::new(),
            mixes: Mixes::new(engine)?,
            book: Book::default(),
            mixed: false,
            refused: None,
            written: Written::new(),
            written_under: None,
            shown: Vec::new(),
            aside: Aside::default(),
        })
    }

    /// Makes the first page of the planes and of the view, on the thread
    /// that calls — no body of the engine's thread waits for it, a page
    /// being made apart from wgpu's allocator: what the stroke the app
    /// compiles ahead makes there (`off.rs`), so the first pen-down of a
    /// launch makes none. Nothing where the device refuses one: the first
    /// pile makes it, and fails by that.
    ///
    /// Zeroed where they are made, so the first pile's frame zeroes none:
    /// 🔬검증/메인PC 12-16 (card the-first-stroke-after-launch-holds-one-
    /// screen-61-ms-on-the-surface) read the clear of its 24 MiB in the
    /// first stroke's frame.
    pub(crate) fn page_ahead(&mut self, engine: &Engine) -> Option<()> {
        let counted = &self.counted;
        make_pages(engine, (&mut self.planes, &mut self.unzeroed, counted), 1, PLANE_TILE_BYTES, "stroke planes")?;
        make_pages(engine, (&mut self.view, &mut self.unzeroed, counted), 1, TILE_BYTES, "stroke view")?;
        self.zeroed(engine);
        Some(())
    }

    /// Zeroes the pages made since a pass last ran ([`Stroke::unzeroed`]),
    /// submitted ahead of the pass that runs over them.
    fn zeroed(&mut self, engine: &Engine) {
        if self.unzeroed.is_empty() {
            return;
        }
        let mut encoder =
            engine.device().create_command_encoder(&wgpu::CommandEncoderDescriptor::default());
        for page in self.unzeroed.drain(..) {
            encoder.clear_buffer(&page, 0, None);
        }
        engine.queue.submit([encoder.finish()]);
    }

    /// Its dabs' plan, for a texture placed on it ahead of the piles that
    /// read it (`gpu_engine_stroke_place`).
    pub(crate) fn plans(&self) -> KeptPlans {
        self.dabs.plans.clone()
    }

    /// The bytes of the pages made.
    #[cfg(test)]
    pub(crate) fn bytes(&self) -> u64 {
        self.counted.load(Ordering::Relaxed)
    }

    /// The bytes of the pages `stroke` has made, on any thread: its count
    /// alone is read, whatever the engine's thread does with the rest of it
    /// meanwhile.
    ///
    /// # Safety
    /// `stroke` is live.
    pub(crate) unsafe fn bytes_at(stroke: *const Self) -> u64 {
        // SAFETY: see the function's contract; no reference is made to the
        // stroke, which a body of the engine's thread may be changing.
        unsafe { &*std::ptr::addr_of!((*stroke).counted) }.load(Ordering::Relaxed)
    }

    /// Piles `dabs`, in their order, over `paper`, with a second tip shown
    /// by `second` — its mode and density — where the stroke has one.
    /// Submits the work, the caller waits.
    pub(crate) fn pile(
        &mut self,
        engine: &Engine,
        dabs: &[Dab],
        paper: Option<&Paper>,
        second: Option<(u32, f64)>,
    ) -> Option<()> {
        self.pile_mixed(engine, (dabs, dabs.len()), paper, second, None)
    }

    /// `why` a pile or a rub handed over unwaited failed, kept where it is
    /// the first since the stroke was cleared.
    ///
    /// 🚨THE STROKE'S, NOT THE ENGINE'S: a body that fails is noted for its
    /// caller's next done (`Engine::posted`) — the screen's present, which a
    /// pile's failure is no word on. So a pile's is kept here, and what reads
    /// the stroke after it fails by it: what a pile that waited threw, a
    /// step later (card a-stroke-step-waits-for-the-engines-turn).
    pub(crate) fn refuse(&mut self, why: String) {
        self.refused.get_or_insert(why);
    }

    /// Fails by why a pile or a rub handed over unwaited failed, where one
    /// did since the stroke was cleared.
    fn unrefused(&self) -> Option<()> {
        match &self.refused {
            Some(why) => fail(format!("a step handed over unwaited failed: {why}")),
            None => Some(()),
        }
    }

    /// The colour each of the stroke's first `count` mixing steps laid,
    /// ARGB — read back, the caller waits.
    pub(crate) fn mixed(&self, engine: &Engine, count: usize) -> Option<Vec<u32>> {
        self.unrefused()?;
        self.book.read(engine, count)
    }

    /// [`Stroke::pile`], a mixing brush's where `mixed` is: its planes the
    /// stroke's picture, made of the cel on each tile its steps read or its
    /// dabs move first ([`Stroke::filled`]), which the dabs move toward
    /// their colour — its steps run first, over it, and colouring the dabs
    /// they name. A stroke is a mixing brush's from its first pile on.
    ///
    /// The first `kept` of the dabs stay; the rest are shown till the next
    /// pile ([`Ahead`]) — a mixing brush's, whose dabs rewrite the picture
    /// itself, by a pile of their own over what is put by first and taken
    /// back before the next ([`Aside`]).
    pub(crate) fn pile_mixed(
        &mut self,
        engine: &Engine,
        (dabs, kept): (&[Dab], usize),
        paper: Option<&Paper>,
        second: Option<(u32, f64)>,
        mixed: Option<Mix>,
    ) -> Option<()> {
        self.mixed = mixed.is_some();
        let Some(mix) = mixed else {
            self.made_room(engine, dabs, second)?;
            let shown = std::mem::take(&mut self.shown);
            self.piled(engine, (dabs, Ahead { kept, shown: &shown }), paper, second, None)?;
            self.shown.extend(dabs.iter().skip(kept).map(|dab| dab.region));
            return Some(());
        };
        self.taken_back(engine);
        let met: Vec<StrokeTile> = met_by(mix.steps, dabs.iter().map(|dab| dab.region))
            .into_iter()
            .filter_map(|coordinate| self.given(coordinate))
            .collect();
        self.made_room(engine, dabs, second)?;
        self.filled(engine, mix.tools, mix.told, &met)?;
        // Nothing laid there yet: the view is this stroke's from its first
        // pile, which reads it.
        self.view_let_go(engine, self.tiles.len() - met.len());
        let (stay, ahead) = dabs.split_at(kept.min(dabs.len()));
        let (steps, steps_ahead) = mix.steps.split_at(mix.kept.min(mix.steps.len()));
        let (colours, rest): (Vec<_>, Vec<_>) = mix.colours.iter().copied().partition(|&(dab, _)| dab < stay.len());
        let run = Run { steps, first: mix.first, colours: &colours };
        self.piled(engine, (stay, Ahead::NONE), paper, second, Some(run))?;
        if ahead.is_empty() && steps_ahead.is_empty() {
            return Some(());
        }
        self.put_by(engine, ahead);
        let colours: Vec<_> = rest.into_iter().map(|(dab, step)| (dab - stay.len(), step)).collect();
        let run = Run { steps: steps_ahead, first: mix.first + steps.len() as u32, colours: &colours };
        self.piled(engine, (ahead, Ahead::NONE), paper, second, Some(run))
    }

    /// Tiles for what `dabs` reach, on pages made and zeroed — the second
    /// plane's among them where the stroke has a `second` tip.
    fn made_room(&mut self, engine: &Engine, dabs: &[Dab], second: Option<(u32, f64)>) -> Option<()> {
        self.reach(engine, dabs)?;
        if second.is_some() {
            let levels = (&mut self.levels, &mut self.unzeroed, &self.counted);
            make_pages(engine, levels, self.planes.len(), TILE_BYTES, "stroke levels")?;
        }
        self.zeroed(engine);
        Some(())
    }

    /// One pile of `dabs` on the tiles they reach, each given already, and
    /// those the pile before showed ahead on; the steps of `run` before it,
    /// where the stroke is a mixing brush's.
    fn piled(
        &mut self,
        engine: &Engine,
        (dabs, ahead): (&[Dab], Ahead),
        paper: Option<&Paper>,
        second: Option<(u32, f64)>,
        run: Option<Run>,
    ) -> Option<()> {
        let regions = dabs.iter().map(|dab| dab.region);
        let tiles = reached_by(&self.tiles, regions.chain(ahead.shown.iter().copied()));
        // A view not shown before is written whole on every tile.
        let under = second.map(|(mode, density)| (mode, density.to_bits()));
        if under != self.written_under {
            self.written.clear();
            self.written_under = under;
        }
        let plane = self.levels.as_slice();
        let second = second.map(|(mode, density)| Second { plane, mode, density });
        let pages = (self.planes.as_slice(), self.view.as_slice());
        let mixes = &self.mixes;
        let mix = run.map(|run| MixRun {
            mixes,
            book: &mut self.book,
            steps: (run.steps, run.first),
            picture: Picture { planes: &self.planes, view: &self.view, tiles: &self.tiles },
            colours: run.colours,
        });
        let reached = (tiles.as_slice(), &self.written);
        self.dabs.pile(engine, reached, (dabs, ahead), paper, second.as_ref(), pages, mix)?;
        self.written.extend(tiles.iter().map(|tile| (tile.column, tile.row)));
        Some(())
    }

    /// Puts by what `dabs` of a mixing brush, shown ahead, are about to
    /// change: the picture, what was laid there and what the brush carries.
    fn put_by(&mut self, engine: &Engine, dabs: &[Dab]) {
        let tiles = reached_by(&self.tiles, dabs.iter().map(|dab| dab.region));
        let kept = kept_pages(&self.planes, &self.view, &self.levels);
        self.aside.put(engine, &kept, tiles.iter().map(|tile| tile.at).collect());
        self.book.put_by(engine);
    }

    /// What [`Stroke::put_by`] put by, back; nothing where nothing is by.
    fn taken_back(&mut self, engine: &Engine) {
        let kept = kept_pages(&self.planes, &self.view, &self.levels);
        self.aside.back(engine, &kept);
        self.book.back(engine);
    }

    /// Makes the stroke's picture on the tiles `met` — new to it, their pages
    /// made — of the cel's, which `told` tells of: `Blurs::fill`. One it was
    /// told nothing of refuses it. Submits the work.
    fn filled(
        &self,
        engine: &Engine,
        (blurs, composite, pages): (&Blurs, &Composite, &[wgpu::Buffer]),
        told: &HashMap<(i32, i32), Option<TileAt>>,
        met: &[StrokeTile],
    ) -> Option<()> {
        if met.is_empty() {
            return Some(());
        }
        let asked: Vec<Asked> = met
            .iter()
            .map(|tile| {
                let under = told.get(&(tile.column, tile.row)).copied();
                under.map(|under| Asked { column: tile.column, row: tile.row, under })
            })
            .collect::<Option<_>>()
            .or_else(|| fail("a stroke's picture met a tile it was told nothing of"))?;
        blurs.fill(engine, composite, (pages, &under_of(&asked)?), met, &self.planes)
    }

    /// Zeroes the view of the stroke's tiles from its `from`-th on, in the
    /// order they were given. Submits the work.
    fn view_let_go(&self, engine: &Engine, from: usize) {
        if from == self.tiles.len() {
            return;
        }
        let mut encoder =
            engine.device().create_command_encoder(&wgpu::CommandEncoderDescriptor::default());
        clear_written(&mut encoder, &self.view, from..self.tiles.len(), TILE_BYTES);
        engine.queue.submit([encoder.finish()]);
    }

    /// Gives a tile to every coordinate `dabs` reach that has none, making
    /// the pages they take — nothing where the device refuses one.
    fn reach(&mut self, engine: &Engine, dabs: &[Dab]) -> Option<()> {
        for dab in dabs {
            for coordinate in tiles_of(dab.region) {
                self.given(coordinate);
            }
        }
        let pages = self.tiles.len().div_ceil(TILES_A_PAGE);
        let counted = &self.counted;
        make_pages(engine, (&mut self.planes, &mut self.unzeroed, counted), pages, PLANE_TILE_BYTES, "stroke planes")?;
        make_pages(engine, (&mut self.view, &mut self.unzeroed, counted), pages, TILE_BYTES, "stroke view")
    }

    /// The next slot given to `coordinate` — or nothing, where it has one:
    /// the slots are taken in order (`tiles`).
    fn given(&mut self, (column, row): (i32, i32)) -> Option<StrokeTile> {
        let next = self.tiles.len();
        let Entry::Vacant(vacant) = self.tiles.entry((column, row)) else {
            return None;
        };
        let at = TileAt { page: (next / TILES_A_PAGE) as u16, slot: (next % TILES_A_PAGE) as u16 };
        vacant.insert(at);
        Some(StrokeTile { column, row, at })
    }

    /// Rubs `dabs`, in their order, into the picture, over `paper`:
    /// `Blurs`. Each tile their blur reads that the stroke has not read yet
    /// is given a slot of the picture — its pages made — and made first of
    /// the cel's, which `told` tells of: the cel's tile at each coordinate
    /// the blur may read ([`ground_of_rubs`]), none where it has none. A
    /// coordinate it met and was told nothing of refuses the rub. Submits
    /// the work; the coordinates it met, in their order. The first `kept` of
    /// the dabs stay; the rest are shown till the next rub, which takes them
    /// back first ([`Aside`]).
    ///
    /// 🚨ONE CALL, NOT A REACH AND A RUB (card
    /// a-stroke-step-waits-for-the-engines-turn, 2026-11-18): the app was
    /// told which tiles a reach met and then handed the cel's under them,
    /// so each step of a blur stroke waited for the engine's turn twice —
    /// 🔬41 rubs of a stroke on S5_BA cut 352, 86–118 ms of the UI's thread
    /// all told, and 3–42 ms for their reaches (k1376). What the blur reads
    /// is reckoned of the dabs alone, so the app reckons it first and tells
    /// of the cel there, and the rub goes to the engine's thread unwaited.
    pub(crate) fn rub(
        &mut self,
        engine: &Engine,
        (blurs, composite, pages): (&mut Blurs, &Composite, &[wgpu::Buffer]),
        told: &HashMap<(i32, i32), Option<TileAt>>,
        (dabs, kept): (&[(Dab, u32)], usize),
        paper: Option<&Paper>,
    ) -> Option<Vec<(i32, i32)>> {
        let windows = windows_of(dabs)?;
        self.aside.back(engine, &[(&self.planes, PLANE_TILE_BYTES)]);
        // A rub writes the planes and not the view.
        self.written.clear();
        let mut met = Vec::new();
        for &window in &windows {
            met.extend(tiles_of(window).filter_map(|coordinate| self.given(coordinate)));
        }
        let pages_made = self.tiles.len().div_ceil(TILES_A_PAGE);
        let planes = (&mut self.planes, &mut self.unzeroed, &self.counted);
        make_pages(engine, planes, pages_made, PLANE_TILE_BYTES, "stroke planes")?;
        self.zeroed(engine);
        self.filled(engine, (&*blurs, composite, pages), told, &met)?;
        let (stay, ahead) = dabs.split_at(kept.min(dabs.len()));
        for (dabs, stays) in [(stay, true), (ahead, false)] {
            if dabs.is_empty() {
                continue;
            }
            if !stays {
                let written = dabs.iter().map(|(dab, _)| dab.region);
                let tiles = written.flat_map(tiles_of).collect::<std::collections::HashSet<_>>();
                let tiles = tiles.iter().filter_map(|tile| self.tiles.get(tile).copied()).collect();
                self.aside.put(engine, &[(&self.planes, PLANE_TILE_BYTES)], tiles);
            }
            let tiles = reached_by(&self.tiles, windows_of(dabs)?.into_iter());
            blurs.blur(engine, &tiles, dabs, paper, &self.planes)?;
        }
        Some(met.iter().map(|tile| (tile.column, tile.row)).collect())
    }

    /// The picture finished on the tiles `asked`, each result in a fresh
    /// slot of `cel`: [`Stroke::made_picture`], `landing::put`.
    pub(crate) fn land_picture(
        &self,
        engine: &Engine,
        (blurs, composite, pool, cel): (&Blurs, &Composite, &mut Pool, Cel),
        asked: &[Asked],
        cover: Cover,
        mode: u32,
        compared: bool,
    ) -> Option<Vec<Landed>> {
        self.unrefused()?;
        if asked.is_empty() {
            return Some(Vec::new());
        }
        let out = self.made_picture(engine, (blurs, composite, pool.pages()), asked, cover, mode)?;
        landing::put(engine, (pool, cel), &out, asked, compared.then_some(&self.write))
    }

    /// The picture finished on the tiles `asked` over the cel, tile after
    /// tile in their order, as [`Stroke::land_picture`] makes it before it
    /// puts it — `pages` the pool's as they stood when the places were
    /// booked: one on its way, put on the engine's thread with no wait
    /// (`gpu_engine_stroke_land_picture_unwaited`). A blur's whole
    /// (`Blurs::finish`), a mixing brush's by what its dabs have laid there,
    /// in `mode` (`Blurs::finish_mixed`).
    pub(crate) fn made_picture(
        &self,
        engine: &Engine,
        (blurs, composite, pages): (&Blurs, &Composite, &[wgpu::Buffer]),
        asked: &[Asked],
        cover: Cover,
        mode: u32,
    ) -> Option<wgpu::Buffer> {
        self.unrefused()?;
        let tiles: Vec<StrokeTile> = asked
            .iter()
            .map(|ask| {
                let at = self.tiles.get(&(ask.column, ask.row)).copied();
                at.map(|at| StrokeTile { column: ask.column, row: ask.row, at })
            })
            .collect::<Option<_>>()
            .or_else(|| fail("a picture asked for a tile it never met"))?;
        let cel_tiles = under_of(asked)?;
        let cel = (pages, &cel_tiles);
        if self.mixed {
            let picture = (self.planes.as_slice(), self.view.as_slice());
            return blurs.finish_mixed(engine, composite, cel, (&tiles, picture), cover, mode);
        }
        blurs.finish(engine, composite, cel, (&tiles, &self.planes), cover)
    }

    /// The stroke's tiles at the coordinates `asked`, in their box, on a
    /// plan's pages from `first` on.
    fn view_of(&self, asked: &[Asked], first: u16) -> Option<TileSet> {
        let (x0, y0, columns, rows) = box_of(asked)?;
        let mut tiles = vec![None; columns as usize * rows as usize];
        for ask in asked {
            let at = (ask.row - y0) as usize * columns as usize + (ask.column - x0) as usize;
            tiles[at] = self.tiles.get(&(ask.column, ask.row)).map(|&TileAt { page, slot }| {
                TileAt { page: first + page, slot }
            });
        }
        Some(TileSet { x0, y0, columns, rows, tiles: tiles.into() })
    }

    /// Lays the stroke on the tiles `asked`, each result in a fresh slot of
    /// `cel`: `landing::land`.
    pub(crate) fn land(
        &self,
        engine: &Engine,
        (composite, pool, cel): (&Composite, &mut Pool, Cel),
        asked: &[Asked],
        laid: &Laid,
        compared: bool,
    ) -> Option<Vec<Landed>> {
        self.unrefused()?;
        if asked.is_empty() {
            return Some(Vec::new());
        }
        let set = self.view_of(asked, pool.pages().len() as u16)?;
        let over = Over { pages: &self.view, set };
        let compared = compared.then_some(&self.write);
        landing::land(engine, (composite, pool, cel), over, asked, laid, compared)
    }

    /// What the stroke makes of the tiles `asked` over the cel, tile after
    /// tile in their order, as [`Stroke::land`] lays them before it puts
    /// them — `pages` the pool's as they stood when the places were booked:
    /// a landing on its way, put on the engine's thread with no wait
    /// (`gpu_engine_stroke_land_unwaited`). Encoded on `encoding`, on the
    /// engine's thread, so what puts it is submitted with it
    /// ([`landing::made_on`]).
    pub(crate) fn made_on(
        &self,
        encoding: &mut Encoding,
        engine: &Engine,
        (composite, pages): (&Composite, &[wgpu::Buffer]),
        asked: &[Asked],
        laid: &Laid,
    ) -> Option<wgpu::Buffer> {
        self.unrefused()?;
        let set = self.view_of(asked, pages.len() as u16)?;
        let over = Over { pages: &self.view, set };
        landing::made_on(encoding, engine, composite, pages, over, asked, laid).map(|made| made.out)
    }

    /// What each of `tiles` — tiles this stroke's landings put, lying on
    /// `pool`'s pages — is beside the cel's tile under it, `asked` in
    /// their order: their bytes asked as a finished landing's are
    /// ([`landing::finished_then`]), with no wait and no slot taken.
    /// `then` is told it finished — its tiles the copies asked of, landed
    /// by none — or nothing, where one lies folded or the test failed.
    pub(crate) fn told_then(
        &self,
        engine: &Engine,
        pool: &[wgpu::Buffer],
        tiles: &[TileAt],
        asked: &[Asked],
        then: impl FnOnce(Option<Finished>) + Send + 'static,
    ) {
        let out = landing::put_already(engine, pool, tiles);
        landing::finished_then(engine, pool, out, asked, &self.write, then);
    }

    /// Clears what the stroke wrote and lets its tiles go; the pages stay
    /// for the next. Submits the work. Its view needs none: a pile writes
    /// the whole of it on every tile it reaches first after this, before
    /// anything reads it ([`Written`]).
    pub(crate) fn clear(&mut self, engine: &Engine) {
        let mut encoder =
            engine.device().create_command_encoder(&wgpu::CommandEncoderDescriptor::default());
        clear_written(&mut encoder, &self.planes, 0..self.tiles.len(), PLANE_TILE_BYTES);
        clear_written(&mut encoder, &self.levels, 0..self.tiles.len(), TILE_BYTES);
        self.book.clear(&mut encoder);
        engine.queue.submit([encoder.finish()]);
        self.tiles.clear();
        self.written.clear();
        self.shown.clear();
        self.aside.tiles.clear();
        self.mixed = false;
        self.refused = None;
    }
}

/// The windows of those of `dabs` that blur anything, in their order.
fn windows_of(dabs: &[(Dab, u32)]) -> Option<Vec<[i32; 4]>> {
    dabs.iter()
        .filter(|(dab, _)| blurs_anything(dab))
        .map(|(dab, radius)| window_of(dab.region, *radius))
        .collect::<Option<_>>()
        .or_else(|| fail("a blur of no radius changes no pixel"))
}

/// The tiles the blur of `dabs` reads — each dab's window at its box
/// radius — each once, in the order its windows walk: what the app tells
/// of the cel under before a rub ([`Stroke::rub`]). Nothing where a radius
/// is none.
pub(crate) fn ground_of_rubs(dabs: &[(Dab, u32)]) -> Option<Vec<(i32, i32)>> {
    let mut read = Vec::new();
    for window in windows_of(dabs)? {
        for tile in tiles_of(window) {
            if !read.contains(&tile) {
                read.push(tile);
            }
        }
    }
    Some(read)
}

#[cfg(test)]
thread_local! {
    /// What a page a stroke makes holds before anything is written to it,
    /// where a test says: what a Vulkan driver may hand over
    /// (platform/vulkan.rs) — 0, as D3D12 and wgpu's own buffers give it,
    /// where none says. Every page a stroke makes is zeroed before a pass
    /// runs over it whatever the backend, and only a Vulkan device would
    /// show one that is not (🔬검증/메인PC 12-16: a stroke's growing pages
    /// left unzeroed passed every test here, on D3D12).
    pub(crate) static DRIVER_HANDS: std::cell::Cell<Option<u8>> = const { std::cell::Cell::new(None) };
}

/// Makes `pages` of `tile_bytes` tiles, those not made yet, each as the
/// pool makes its own ([`pool::page_made`]) and among `unzeroed` till a pass
/// runs ([`Stroke::zeroed`]), its bytes `counted` — nothing where the
/// device refuses one. Each is told as made where it was asked
/// ([`pool::page_made`]).
#[track_caller]
fn make_pages(
    engine: &Engine,
    (made, unzeroed, counted): (&mut Vec<wgpu::Buffer>, &mut Vec<wgpu::Buffer>, &AtomicU64),
    pages: usize,
    tile_bytes: u64,
    label: &str,
) -> Option<()> {
    while made.len() < pages {
        let Some(page) = pool::page_made(engine, label, TILES_A_PAGE as u64 * tile_bytes) else {
            return fail(format!("the device refused a page of a stroke's ({label})"));
        };
        #[cfg(test)]
        if let Some(byte) = DRIVER_HANDS.get() {
            engine.queue.write_buffer(&page, 0, &vec![byte; page.size() as usize]);
        }
        counted.fetch_add(page.size(), Ordering::Relaxed);
        unzeroed.push(page.clone());
        made.push(page);
    }
    Some(())
}

/// Zeroes the first `tiles` tiles of `pages`, in slot order; a page not made
/// has none.
fn clear_written(
    encoder: &mut wgpu::CommandEncoder,
    pages: &[wgpu::Buffer],
    tiles: Range<usize>,
    tile_bytes: u64,
) {
    for (page, buffer) in pages.iter().enumerate() {
        let on = |tile: usize| tile.saturating_sub(page * TILES_A_PAGE).min(TILES_A_PAGE) as u64;
        let (from, to) = (on(tiles.start), on(tiles.end));
        if to > from {
            encoder.clear_buffer(buffer, from * tile_bytes, Some((to - from) * tile_bytes));
        }
    }
}

/// The tiles `region`'s pixels are on, [left, top, right, bottom); none for
/// an empty one.
pub(super) fn tiles_of([left, top, right, bottom]: [i32; 4]) -> impl Iterator<Item = (i32, i32)> {
    let side = TILE as i32;
    let empty = right <= left || bottom <= top;
    let rows = if empty { 0..0 } else { top.div_euclid(side)..(bottom - 1).div_euclid(side) + 1 };
    let columns = left.div_euclid(side)..(right - 1).div_euclid(side) + 1;
    rows.flat_map(move |row| columns.clone().map(move |column| (column, row)))
}

/// The stroke's tiles `regions` reach, each once, in the order of their
/// places: a run of them on a page is what a pass binds (`shared::runs`).
fn reached_by(
    tiles: &HashMap<(i32, i32), TileAt>,
    regions: impl Iterator<Item = [i32; 4]>,
) -> Vec<StrokeTile> {
    let reached: std::collections::HashSet<(i32, i32)> = regions.flat_map(tiles_of).collect();
    let mut made: Vec<StrokeTile> = reached
        .into_iter()
        .map(|(column, row)| StrokeTile { column, row, at: tiles[&(column, row)] })
        .collect();
    made.sort_by_key(|tile| (tile.at.page, tile.at.slot));
    made
}
