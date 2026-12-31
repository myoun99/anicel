//! A row's or a folder's effect chain, as the app cuts it
//! (composite_effect_paint.dart `resolveCompositeEffectPlan`): its steps —
//! each a lead (a key run, a blur along a way or about a point, a camera
//! lens blur, a Gaussian repeating the paper's edge) and the painted effects
//! after it, colour folded into one matrix between the Gaussians — then the
//! final paint. Here they are ops run in turn over ONE rectangle of tiles,
//! each reading what the one before put, as every step of the app's chain
//! rasters at one rect ("ONE number for ONE buffer", `outsetPixels`).
//!
//! A colour matrix and a key run are the executor's own row laid over
//! nothing ([`Composite::copied_through`]) — a matrix a blur meets its own
//! pass, unrounded (`effects::blur::colour`, I-226 ①), as a colour change,
//! tables, a gradient and grain always are; a blur is its kernel's
//! (`effects::blur`). An effect of more ops than one — a glow's bright
//! part, its blur, the light laid with the picture; a shadow's cast, its
//! blur, the picture over it; a choker's blur, the matte that makes; what a
//! wipe leaves, its blur, the picture under it — lays
//! against what its first was handed ([`Against::Back`]). A plan names a
//! chain on a row or on a buffer's close
//! ([`Chained`]), and the executor runs it before it walks the steps,
//! laying what it puts as a row ([`laid_as`]): a row's chain runs in the
//! row's own space, before its pose, and a folder's on the canvas
//! (`withLayerPlacement`, layer_stack_paint_pass.dart). A plug-in's step is
//! the host's: a plan keeps its chain there on the device, with the rows it
//! reads ([`Op::Read`]), and the plan that has what the plug-in made —
//! landed in the pool — lays it ([`Op::Put`]); a camera lens blur's is run
//! apart so, and what it made is held on the device as it made it.
//!
//! A chain that is nothing but a key run is the row's own keys
//! (`Step::Row`'s `keys`), and a final paint of colour alone the row's own
//! matrix: a plan lays the row so and runs no chain. That is no second
//! way — the op is that row laid over nothing, the same code, and keys a
//! stored word as R1 then reads it (캔버스 베이스 패널,
//! connection-round-checklist 11-07 00:39).

#[cfg(test)]
mod band_tests;
#[cfg(test)]
mod beam_tests;
#[cfg(test)]
mod bevel_tests;
#[cfg(test)]
mod depth_tests;
#[cfg(test)]
mod disc_tests;
#[cfg(test)]
mod matte_tests;
#[cfg(test)]
mod cells_tests;
#[cfg(test)]
mod clouds_tests;
#[cfg(test)]
mod streaks_tests;
#[cfg(test)]
mod screened_tests;
#[cfg(test)]
mod cut_tests;
#[cfg(test)]
mod glow_tests;
#[cfg(test)]
mod gradient_tests;
#[cfg(test)]
mod lays_tests;
#[cfg(test)]
mod noise_tests;
pub(crate) mod part;
#[cfg(test)]
mod part_tests;
#[cfg(test)]
mod pattern_tests;
#[cfg(test)]
mod placed_tests;
#[cfg(test)]
mod polar_tests;
#[cfg(test)]
mod relief_tests;
#[cfg(test)]
mod rim_tests;
#[cfg(test)]
mod rough_tests;
#[cfg(test)]
mod rows_tests;
#[cfg(test)]
mod tiled_tests;
#[cfg(test)]
mod moved_tests;
#[cfg(test)]
mod told_tests;
#[cfg(test)]
mod round_tests;
#[cfg(test)]
mod shadow_tests;
#[cfg(test)]
pub(crate) mod tests;
#[cfg(test)]
mod solid_tests;
#[cfg(test)]
mod stirred_tests;
#[cfg(test)]
mod unmult_tests;
#[cfg(test)]
mod warped_tests;
#[cfg(test)]
mod wipe_tests;

use std::sync::{Arc, Mutex, PoisonError};

use crate::device::Engine;
use crate::fail;
use crate::kernels::composite::held::HeldChains;
use crate::kernels::plugin::GivenUp;
use crate::kernels::composite::{
    Composite, KeyChain, Lent, Step, TILE, TILE_TEXELS, TileAt, TileSet, Through, WHOLE,
};
use crate::kernels::effects::blur::colour::{Colour, ColourPass};
use crate::kernels::effects::blur::lays::{Lays, LaysPass};
use crate::kernels::effects::blur::mix::{Laying, MixPass};
use crate::kernels::effects::blur::boxed::{BoxBlur, Boxes};
use crate::kernels::effects::blur::extreme::{ExtremeBlur, Extremes};
use crate::kernels::effects::blur::gaussian::{Blur, Gaussian};
use crate::kernels::effects::blur::median::{Median, Medians};
use crate::kernels::effects::blur::mosaic::{Mosaic, Mosaics};
use crate::kernels::effects::blur::{Again, Edge, Hands, TileRect};
use crate::kernels::shared::room;
use crate::kernels::effects::blur::lens::{BlurMap, Lens, LensBlur, PutOver};
use crate::kernels::effects::blur::line::{LineBlur, LinePass};
use crate::kernels::effects::blur::told::{Told, ToldPass};

/// One op of a chain, its kernel's own parameters.
#[derive(Clone)]
pub(crate) enum Op<'a> {
    /// Each pixel's colour made another by a law of one pixel ([`Colour`]).
    ///
    /// ↩️An op a law — six, each with a C call and a Dart call of its own
    /// that said the same thing — till 2026-12-23: a law more was nine places
    /// to write.
    Colour(Colour),
    /// What the op before it put, laid by a law of the two with what the op
    /// `against` names was handed: its own effect's picture ([`Lays`]).
    Laid { lays: Lays, against: Against },
    /// Each pixel by what the picture of `row`, another row of the cut's,
    /// tells of it ([`Told`]) — its tiles laid, or drawn from the rows it
    /// reads ([`MapTiles`]); none till the plan names it.
    Told { told: Told, row: Option<MapTiles<'a>> },
    /// A run of colour keys, keyed as a row's are (`KeyChain`): every key
    /// against the alpha of what the op reads, a run longer than
    /// `KEYS_PER_RUN` in the executor's runs of it — a key right after a key
    /// joins its run, and a run after anything else reads what that put (the
    /// app's `KeyRun`).
    Keys(KeyChain),
    /// fx Gaussian Blur, the Gaussian itself a way a pass.
    Gaussian(Blur),
    /// fx Fast Box Blur, a box a pass, or a way's in one
    /// ([`Boxes::in_one_sum`]).
    Boxes(Boxes),
    /// fx Minimax, once: the most or the least about each pixel.
    Extremes(Extremes),
    /// fx Mosaic, its blocks counted from its paper.
    Mosaic(Mosaic),
    /// fx Median, its square cut at its paper's edge.
    Median(Median),
    /// fx Directional or Radial Blur's passes over `plate`, reading past it
    /// as `edge` has it.
    Line { plate: [i32; 4], edge: Edge, passes: Vec<LinePass> },
    /// fx Camera Lens Blur over `picture`, through the blur map where one
    /// is named — its tiles laid, or drawn from the rows it reads
    /// ([`MapTiles`]).
    Lens {
        picture: [i32; 4],
        lens: Lens,
        map: Option<BlurMap<MapTiles<'a>>>,
    },
    /// What the op before it put, handed on as it is and kept on the device
    /// for a step run apart to run over — a plug-in's, a lens blur's — with
    /// `rows`, the plan's tile sets of the rows its plug-in's layer values
    /// name, by slot, each kept as it is stored over the chain's rectangle
    /// ([`Stored::copied`]), and the lens's blur map where it names one,
    /// drawn as the lens in the chain reads it ([`MapTiles`]). Kept as
    /// the step reads it: unrounded where `unrounded`, a lens's, else as
    /// tiles, a plug-in's ([`Op::holds_planes`]).
    Read { read: ChainRead, rows: Vec<u32>, map: Option<BlurMap<MapTiles<'a>>>, unrounded: bool },
    /// What a step run apart made, in place of what the op before it put
    /// ([`Put`]).
    Put(Put),
    /// A step run apart — a plug-in's, a lens blur's — in a chain under a
    /// hold that keeps what the chain put with it ([`HeldChains`]): the
    /// plan lays that and runs none of the chain, so the step is met by
    /// none. A chain run with it fails: its hold let go of what it kept,
    /// and no picture the step is missing from is laid, or kept.
    Held,
    /// What the op before it put, laid against what its effect was handed
    /// — or what the chain was ([`Against::Head`]) — at `mix` of 65535
    /// ([`MixPass`]): AE's Effect Opacity, an adjustment's mix (I-226 ②) —
    /// at each pixel as much of it as the picture `by` covers it, where one
    /// is named: an adjustment layer's masks (card fx-masks-and-mattes).
    Mix { mix: u32, against: Against, by: Option<MapTiles<'a>> },
}

/// What a step run apart made, as a plan puts it in a chain ([`Op::Put`]).
#[derive(Clone)]
pub(crate) enum Put {
    /// A plug-in's — landed in the pool, named by the plan's tile set of
    /// that number —, as it is stored over the chain's rectangle
    /// ([`Stored::copied`]): nothing past its tiles.
    Landed(u32),
    /// A lens blur's, held on the device as it made it over `rect`, the
    /// chain's, laid out as `hands` says (`PluginMade`): its pixels
    /// unrounded where a binding held them, rounded to tiles only where
    /// the op after it takes tiles, as the lens in the chain hands them
    /// ([`hands_on`]).
    ///
    /// 🗣️lens-blur-sends-every-band-in-one-submit-Q2 a (유저 2026-12-18):
    /// 「16비트로 넘긴다(법 그대로 · 메모리 2배)」. ↩️Landed in the pool as a
    /// plug-in's till then: rounded at the lens's boundary, by up to 1/255
    /// a channel where a blur or a colour met it.
    Made { tiles: Lent, rect: TileRect, hands: Hands },
}

/// What an op that lays lays what the op before it put against
/// ([`Op::against`]).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum Against {
    /// What the op so many before it was handed, one the op right before:
    /// its own effect's, as many back as the effect has ops.
    Back(usize),
    /// What the chain was handed: an adjustment's, over all of it.
    Head,
}

/// What a plan stores beside its chains that an op reads ([`Op::Read`],
/// [`Op::Put`]): its pool's pages and its tile sets.
#[derive(Clone, Copy)]
pub(crate) struct Stored<'a> {
    pub(crate) pages: &'a [wgpu::Buffer],
    pub(crate) sets: &'a [TileSet],
}

impl Stored<'_> {
    /// Tile set `set`'s tiles over `rect`, as they are stored — the bytes a
    /// chain's head reads of its row ([`Composite::copied`]): nothing for a
    /// tile the set has none of, and no colour taken through anything. A
    /// low alpha's colour is not rounded on the way, as a walk over nothing
    /// would round it.
    fn copied(&self, engine: &Engine, composite: &Composite, set: u32, rect: TileRect) -> Option<Lent> {
        let Some(set) = self.sets.get(set as usize) else {
            return fail(format!("no tile set {set} of {}", self.sets.len()));
        };
        let (read, stored) = (tiles_of(rect), Through::default());
        composite.copied_spare(engine, self.pages, set, &read, stored, composite.widest())
    }
}

/// What [`Op::Read`] kept for the host, once the plan has run through it:
/// the chain's tiles over its rectangle, and each row's.
#[derive(Clone, Default)]
pub(crate) struct ChainRead {
    kept: Arc<Mutex<Option<Kept>>>,
}

/// The tiles [`ChainRead`] keeps.
///
/// 🚨ITS TILES ARE HELD ([`Lent`]), AND EACH ROW'S: what a chain had come
/// to is the buffer a walk ran it on or an op of it put, one of the
/// engine's spares as a row's is, and the host's plug-in reads them
/// after that walk is through — kept as a bare buffer, the next walk
/// would take it and write its own tiles over what the plug-in is yet
/// to read (브러시/렌더링 2026-11-20, found reading, before the spares
/// landed).
///
/// What the op before the read put is kept as it was handed it: tiles, or
/// the pixels unrounded where both hold them ([`Hands`], `hands`).
#[derive(Clone)]
pub(crate) struct Kept {
    pub(crate) tiles: Lent,
    pub(crate) hands: Hands,
    pub(crate) rect: TileRect,
    pub(crate) rows: Vec<Lent>,
    pub(crate) map: Option<BlurMap<Lent>>,
}

/// What a lens blur run apart is run since ([`Chain::lens_apart`]): what
/// the run before it `made`, over its `rect` — laid out as one over the
/// same rectangle lays it ([`plane_fits`]) —, and the tiles of the chain's
/// grid that `changed` under it since: the plug-ins'
/// [`Since`](crate::kernels::plugin::Since)'s.
pub(crate) struct LensSince {
    pub(crate) made: Lent,
    pub(crate) rect: TileRect,
    pub(crate) changed: TileRect,
}

impl ChainRead {
    fn keep(&self, kept: Kept) {
        *self.kept.lock().unwrap_or_else(PoisonError::into_inner) = Some(kept);
    }

    /// A read as a plan that ran through it keeps `kept`: what a test runs
    /// a plug-in over without a plan (plugin/abi_tests.rs).
    #[cfg(test)]
    pub(crate) fn kept_as(kept: Kept) -> Self {
        let read = Self::default();
        read.keep(kept);
        read
    }

    /// What it keeps; none where no plan ran through it — a chain that does
    /// not meet the tiles asked is not run.
    pub(crate) fn kept(&self) -> Option<Kept> {
        let kept = self.kept.lock().unwrap_or_else(PoisonError::into_inner).clone();
        if kept.is_none() {
            return fail("no plan ran through this read");
        }
        kept
    }

    /// The pixels of `picture` the chain had come to — or, of `row`, that
    /// row's —, straight RGBA8 row after row, clear outside its tiles; none
    /// where no plan ran through it or it keeps no such row, or the chain
    /// unrounded — a lens's, read on the device alone. ⚠️Waits for the
    /// GPU: a test's reading, and a test's stand-in plug-in's — the app's
    /// run reads the tiles where they are.
    pub(crate) fn pixels(&self, engine: &Engine, picture: [i32; 4], row: Option<usize>) -> Option<Vec<u8>> {
        let Kept { tiles, hands, rect, rows, .. } = self.kept()?;
        let tiles = match row {
            None if hands != Hands::Tiles => return fail("a read kept unrounded is a lens's"),
            None => tiles,
            Some(row) => match rows.get(row) {
                Some(tiles) => tiles.clone(),
                None => return fail(format!("no row {row} of {}", rows.len())),
            },
        };
        let bytes = engine.read_buffer(tiles.buffer())?;
        let mut out = vec![0u8; picture_bytes(picture)];
        each_pixel(picture, rect, |at, tile| {
            out[at..at + 4].copy_from_slice(&bytes[tile..tile + 4]);
        });
        Some(out)
    }
}

/// The bytes of `picture`, RGBA8.
pub(crate) fn picture_bytes([left, top, right, bottom]: [i32; 4]) -> usize {
    (right - left).max(0) as usize * (bottom - top).max(0) as usize * 4
}

/// For each pixel of `picture` in `rect`'s tiles: its byte in `picture`
/// row after row, and in the tiles laid over `rect` ([`laid_as`]).
pub(crate) fn each_pixel([left, top, right, bottom]: [i32; 4], rect: TileRect, mut pixel: impl FnMut(usize, usize)) {
    let side = TILE as i32;
    let width = (right - left).max(0) as usize;
    for y in top..bottom {
        for x in left..right {
            let (column, row) = (x.div_euclid(side) - rect.x0, y.div_euclid(side) - rect.y0);
            if column < 0 || row < 0 || column >= rect.columns as i32 || row >= rect.rows as i32 {
                continue;
            }
            let at = ((y - top) as usize * width + (x - left) as usize) * 4;
            let slot = row as usize * rect.columns as usize + column as usize;
            let inside = (y.rem_euclid(side) * side + x.rem_euclid(side)) as usize;
            pixel(at, (slot * TILE_TEXELS as usize + inside) * 4);
        }
    }
}

/// What a lens blur's map, the row that tells of a pixel ([`Op::Told`]), or
/// the picture a mix goes by, is read from:
/// tiles laid over the chain's rectangle, or the steps that draw the rows
/// the effect names — a mix's, the masks it goes by —, which the
/// executor draws alone over that rectangle, where they show by
/// themselves, before the chain runs (`CompositeReadsRows`) — a plug-in's
/// rows are kept as they are stored instead ([`Op::Read`]). No steps is a
/// row that draws nothing at this frame: a map with nothing on it.
///
/// The tiles laid are held ([`Lent`]): a lens run apart reads them after
/// the walk that drew them is through ([`Op::Read`]).
#[derive(Clone, Copy)]
pub(crate) enum MapTiles<'a> {
    Laid(&'a Lent),
    Drawn(&'a [Step]),
}

impl<'a> MapTiles<'a> {
    /// Whether it is tiles laid over the chain's rectangle already.
    fn is_laid(self) -> bool {
        matches!(self, MapTiles::Laid(_))
    }

    /// Its tiles, where they are laid; a failure where they are still to be
    /// drawn: the executor's to draw first ([`with_drawn`]).
    fn laid(self) -> Option<&'a Lent> {
        match self {
            MapTiles::Laid(tiles) => Some(tiles),
            MapTiles::Drawn(_) => fail("a map drawn from rows is the executor's to draw first"),
        }
    }
}

impl<'a> Op<'a> {
    /// Whether it takes its pixels unrounded from the op before it and
    /// hands them on so to the op after it, where that one does too
    /// ([`Hands::Plane`]): fx Gaussian Blur, Fast Box Blur, Minimax, Mosaic,
    /// Median, Directional or Radial Blur and Camera Lens Blur, whose passes read
    /// and put through held.wgsl, a
    /// colour, whose pass does ([`ColourPass`]) — a matrix's where it meets
    /// such an op —, and one another row tells, a mix and every other that
    /// lays, which read what was put as it lies ([`Laying`]),
    /// a read for a lens run apart, which keeps what it is handed for the
    /// lens and hands it on as it is, and what that lens made, where it is
    /// held so ([`Put::Made`]) — it is handed nothing.
    ///
    /// 🗣️I-226-Q1 (유저 2026-12-16): 「fx 사이 16bit 이상」 — a lens run
    /// apart reads the blur before it as the lens in the chain does
    /// (-Q1 a of lens-blur-sends-every-band-in-one-submit, 2026-12-18), and
    /// hands the op after it what that lens would (-Q2 a). A plug-in's read
    /// keeps tiles, and what it made is tiles: its SDK reads and draws
    /// RGBA8.
    fn holds_planes(&self) -> bool {
        matches!(
            self,
            Op::Gaussian(_)
                | Op::Boxes(_)
                | Op::Extremes(_)
                | Op::Mosaic(_)
                | Op::Median(_)
                | Op::Line { .. }
                | Op::Lens { .. }
                | Op::Colour(_)
                | Op::Told { .. }
                | Op::Laid { .. }
                | Op::Mix { .. }
                | Op::Read { unrounded: true, .. }
                | Op::Put(Put::Made { hands: Hands::Plane, .. })
        )
    }

    /// What it lays what the op before it put against, where it lays.
    fn against(&self) -> Option<Against> {
        match *self {
            Op::Laid { against, .. } | Op::Mix { against, .. } => Some(against),
            _ => None,
        }
    }

    /// The steps this op's map is drawn from, where it names a map drawn
    /// so: a lens's, or a read's for a lens run apart — those of the row
    /// that tells it, and those of the picture a mix goes by.
    pub(crate) fn map_rows(&self) -> Option<&'a [Step]> {
        match self {
            Op::Lens { map: Some(BlurMap { tiles, .. }), .. }
            | Op::Read { map: Some(BlurMap { tiles, .. }), .. }
            | Op::Told { row: Some(tiles), .. }
            | Op::Mix { by: Some(tiles), .. } => match tiles {
                MapTiles::Drawn(rows) => Some(rows),
                MapTiles::Laid(_) => None,
            },
            _ => None,
        }
    }

    /// Whether it reads a map drawn from rows of the cut — what a map's own
    /// rows never do (`composite`'s `reads_drawn_maps`). The
    /// masks a mix goes by are no row's, and read none.
    pub(crate) fn reads_rows(&self) -> bool {
        !matches!(self, Op::Mix { .. }) && self.map_rows().is_some()
    }
}

/// `ops` with each map drawn from steps ([`Op::map_rows`]) laid as the
/// tiles `drawn` holds at that op's place.
pub(crate) fn with_drawn<'b>(ops: &[Op<'b>], drawn: &'b [Option<Lent>]) -> Vec<Op<'b>> {
    let laid = |(op, drawn): (&Op<'b>, &'b Option<Lent>)| {
        let mut op = op.clone();
        match (&mut op, drawn) {
            (Op::Lens { map: Some(map), .. } | Op::Read { map: Some(map), .. }, Some(tiles)) => {
                map.tiles = MapTiles::Laid(tiles);
            }
            (Op::Told { row: Some(by), .. } | Op::Mix { by: Some(by), .. }, Some(tiles)) => {
                *by = MapTiles::Laid(tiles);
            }
            _ => {}
        }
        op
    };
    ops.iter().zip(drawn).map(laid).collect()
}

/// A chain as a plan names it (`Plan`'s `chains`): its ops, in the order
/// the app runs its steps, the ONE rectangle of tiles they all run over
/// — a row's in its own space, a folder's on the canvas — and the hold
/// that keeps what it puts under the number the app gives it, if any
/// ([`HeldChains`]). A walk runs as much of it as its tiles ask
/// ([`Chained::asked`]).
#[derive(Clone)]
pub(crate) struct Chained<'a> {
    pub(crate) ops: Vec<Op<'a>>,
    pub(crate) rect: TileRect,
    pub(crate) held: Option<(&'a HeldChains, u32)>,
}

/// The chain's blurs and its colour's pass, compiled once; its colour runs
/// on the executor's where no blur meets it.
pub(crate) struct Chain {
    gaussian: Gaussian,
    boxes: BoxBlur,
    extremes: ExtremeBlur,
    mosaics: Mosaics,
    medians: Medians,
    line: LineBlur,
    lens: LensBlur,
    colour: ColourPass,
    told: ToldPass,
    lays: LaysPass,
    mix: MixPass,
}

impl Chain {
    /// Its passes, compiled side by side (🗣️유저 2026-11-13, 「나란히
    /// 컴파일」): the app compiles them behind its wait window, which stands
    /// till they are (`compileAppKernelsAhead`).
    ///
    /// ↩️One after another till 2026-12-23 (관제 22:03, card
    /// a-glow-joins-the-fx-list): an effect more was its compile more of
    /// that window. 🔬The Surface Pro 11, release, no shader kept, the 27 of
    /// them: 7.1–10.3 s one after another, 2.5–3.4 s so — the lens's gather
    /// alone is most of it (2.4 s, and 1.1 since 12-31: gather.wgsl) —, the
    /// process's memory 90 MB more at its peak.
    pub(crate) fn new(engine: &Engine) -> Self {
        engine.at_once(|at_once| {
            let gaussian = at_once.begins(|| Gaussian::new(engine));
            let boxes = at_once.begins(|| BoxBlur::new(engine));
            let extremes = at_once.begins(|| ExtremeBlur::new(engine));
            let mosaics = at_once.begins(|| Mosaics::new(engine));
            let medians = at_once.begins(|| Medians::new(engine));
            let line = at_once.begins(|| LineBlur::new(engine));
            let lens = at_once.begins(|| LensBlur::new(engine));
            let colour = at_once.begins(|| ColourPass::new(engine));
            let told = at_once.begins(|| ToldPass::new(engine));
            let lays = at_once.begins(|| LaysPass::new(engine));
            let mix = at_once.begins(|| MixPass::new(engine));
            Self {
                gaussian: gaussian.made(),
                boxes: boxes.made(),
                extremes: extremes.made(),
                mosaics: mosaics.made(),
                medians: medians.made(),
                line: line.made(),
                lens: lens.made(),
                colour: colour.made(),
                told: told.made(),
                lays: lays.made(),
                mix: mix.made(),
            }
        })
    }

    /// fx Camera Lens Blur by `lens` over `picture`, run apart over what a
    /// read for it `kept` ([`Op::Read`]), its blur map with it — a batch of
    /// its submits at a time ([`LensBlur::run_then`]) — and laid against
    /// what it read at `mix` of 65535 where that is less, its effect's own
    /// mix ([`Op::Mix`] against the op): `then` told there what the two
    /// put over the kept rectangle, laid out as the hands it is told with
    /// say — a plane where a binding holds one, as the lens in the chain
    /// hands a blur or a colour after it, for a plan to put as it is
    /// ([`Put::Made`]) —, none where either failed. What it read is held
    /// till then: a spare let go of meanwhile is the next walk's to write
    /// over.
    ///
    /// 🚨ITS MIX IS ITS OWN (캔버스 베이스, 2026-12-18): what it made is put
    /// in the chain's place ([`Op::Put`]), and no op before a put is run
    /// ([`live`]) — a mix after the put has nothing it was handed.
    ///
    /// 🚨SINCE THE RUN BEFORE IT, AS A PLUG-IN IS (관제 2026-12-19, a-stroke-
    /// under-a-lens-blurs-the-whole-row-again 「since 법은 플러그인과 하나로」):
    /// where it is run `since` one over the same rectangle laid out the same,
    /// it puts again only what its iris reaches from the tiles that changed
    /// ([`LensBlur::put_again`]) — its pixels gathered over what that one
    /// made, or their tiles mixed over it —, and hands on what that made where none; whole where they are
    /// every one, or it reads a map, whose rows are read anew each run.
    /// ↩️Every stroke under a lens blurred the whole of its row again till
    /// then: 🔬on the Surface, a new project's canvas, 35 ms at a radius of
    /// 20 for a stroke's 2.4, 184 at 150 for its 20.
    pub(crate) fn lens_apart(
        &self,
        engine: &Engine,
        kept: Kept,
        picture: [i32; 4],
        (lens, mix): (&Lens, u32),
        (since, given_up): (Option<LensSince>, GivenUp),
        then: impl FnOnce(&Engine, Option<(Lent, Hands)>) + Send + 'static,
    ) {
        let (tiles, rect, hands) = (kept.tiles.buffer().clone(), kept.rect, kept.hands);
        let made_so = if plane_fits(engine, rect) { Hands::Plane } else { Hands::Tiles };
        let map_tiles = kept.map.as_ref().map(|map| (map.tiles.buffer().clone(), map.channel, map.focus));
        let map = map_tiles.as_ref().map(|(tiles, channel, focus)| BlurMap { tiles, channel: *channel, focus: *focus });
        let again = since
            .filter(|since| since.rect == rect && map.is_none())
            .and_then(|since| Some((LensBlur::put_again(rect, picture, lens, since.changed)?, since.made)));
        if let Some((_, made)) = again.as_ref().filter(|(again, _)| again.tiles.columns == 0 || again.tiles.rows == 0) {
            drop(kept);
            return then(engine, Some((made.clone(), made_so)));
        }
        let mixing = (mix < WHOLE).then(|| self.mix.clone());
        // Gathered over what that made — but where it is mixed after, over
        // nothing: what it made is mixed, a tile at a time, and the mix lies
        // over it.
        let gathered_over = again.as_ref().map(|(again, made)| match mixing {
            None => (again.pixels, Some(made.buffer().clone())),
            Some(_) => (again.tiles.pixels(), None),
        });
        let put = move |engine: &Engine, put: Option<Lent>| {
            let put = match (put, mixing) {
                (Some(put), Some(mixing)) => {
                    let (handed, put) = ((kept.tiles.buffer(), hands), (put.buffer(), made_so));
                    let over = again.as_ref().map(|(again, made)| Again { tiles: again.tiles, under: Some(made.buffer()) });
                    mixing.run(engine, Laying { handed, put, rect, to: made_so }, (mix, None), over)
                }
                (put, _) => put,
            };
            drop(kept);
            then(engine, put.map(|put| (put, made_so)));
        };
        let gathered = gathered_over.as_ref().map(|(pixels, under)| PutOver { pixels: *pixels, under: under.as_ref() });
        self.lens.run_then(engine, (&tiles, rect, [hands, made_so]), picture, (lens, map), (gathered, given_up), put);
    }

    /// `tiles` — straight RGBA8 over `rect`, tile after tile row by row —
    /// through `ops` in turn, what they read beside them of `stored`: the
    /// tiles the last put over the same rectangle. Submits the work; the
    /// caller waits. The tiles are held as they pass ([`Lent`]): what an
    /// op puts is one of the engine's spares, its holders' till the last
    /// lets go (`composite/spares.rs`), and what an op hands on as it is,
    /// is the buffer it was handed, its holders' still. The ops run are its
    /// [`live`] ones: where the first is a put, `tiles` are read by none,
    /// and none need be handed.
    ///
    /// From one blur to the next, and between a blur and a colour matrix,
    /// what is handed on is no tiles but the pixels unrounded
    /// ([`Hands::Plane`], [`Op::holds_planes`]) — where a binding holds the
    /// plane, twice the tiles' bytes. ⚠️Past that the two hand tiles, as
    /// every op did before (I-226 ①, 캔버스 베이스 2026-12-16: the device's
    /// binding is what holds a chain's rectangle at all). Which of the two
    /// is `whole`'s to say, the rectangle of the chain that `rect` is a part
    /// of — itself where it is no part ([`part`]).
    pub(crate) fn run(
        &self,
        engine: &Engine,
        composite: &Composite,
        stored: Stored,
        tiles: Option<Lent>,
        (rect, whole): (TileRect, TileRect),
        ops: &[Op],
    ) -> Option<Lent> {
        let live = live(ops);
        let (mut put, ops) = match (live, tiles.clone()) {
            ([], _) => return fail("a chain of no op changes no pixel — a plan leaves it out"),
            ([Op::Put(Put::Landed(set)), rest @ ..], _) => (stored.copied(engine, composite, *set, rect)?, rest),
            // Run as the first op: it hands on what it holds as the op
            // after it takes it.
            ([Op::Put(Put::Made { tiles, .. }), ..], _) => (tiles.clone(), live),
            (ops, Some(tiles)) => (tiles, ops),
            (_, None) => return fail("a chain that reads what it runs on was handed nothing"),
        };
        // What the chain was handed is held on only where an op lays
        // against it, and what an op was till the last that does has run.
        let head = tiles.filter(|_| lays_against(live, Against::Head));
        let hands = hands_on(ops, plane_fits(engine, whole));
        let mut handed: Vec<Option<(Lent, Hands)>> = vec![None; ops.len()];
        let mut taken = Hands::Tiles;
        for (at, (op, &next)) in ops.iter().zip(&hands).enumerate() {
            if last_against(ops, at).is_some() {
                handed[at] = Some((put.clone(), taken));
            }
            put = match op.against() {
                Some(against) => {
                    let laid_against = match against {
                        Against::Back(back) => at.checked_sub(back).and_then(|op| handed[op].clone()),
                        Against::Head => head.clone().map(|head| (head, Hands::Tiles)),
                    };
                    let Some((against, handed_as)) = laid_against else {
                        return fail("an op that lays has nothing handed to lay what was put against");
                    };
                    let (handed, put) = ((against.buffer(), handed_as), (put.buffer(), taken));
                    self.laid(engine, Laying { handed, put, rect, to: next }, op)?
                }
                None => self.ran(engine, composite, stored, (&put, [taken, next]), rect, op)?,
            };
            for (of, handed) in handed.iter_mut().enumerate().take(at) {
                if last_against(ops, of) == Some(at) {
                    *handed = None;
                }
            }
            taken = next;
        }
        Some(put)
    }

    /// What `op`, which lays, makes of the two pictures of `laying`.
    fn laid(&self, engine: &Engine, laying: Laying<'_>, op: &Op) -> Option<Lent> {
        match *op {
            Op::Laid { ref lays, .. } => self.lays.run(engine, laying, lays),
            Op::Mix { mix, by, .. } => {
                let by = by.map_or(Some(None), |by| by.laid().map(Some))?;
                self.mix.run(engine, laying, (mix, by.map(Lent::buffer)), None)
            }
            _ => fail("an op that lays nothing is not laid"),
        }
    }

    fn ran(
        &self,
        engine: &Engine,
        composite: &Composite,
        stored: Stored,
        (held, hands): (&Lent, [Hands; 2]),
        rect: TileRect,
        op: &Op,
    ) -> Option<Lent> {
        let tiles = held.buffer();
        if !op.holds_planes() && hands != [Hands::Tiles; 2] {
            return fail("only a blur or a colour is handed a plane, or hands one on");
        }
        let coloured = |through: Through| {
            let (set, pages) = (laid_as(rect, 0), std::slice::from_ref(tiles));
            let budget = composite.widest();
            composite.copied_spare(engine, pages, &set, &tiles_of(rect), through, budget)
        };
        match op {
            // Between tiles the row laid over nothing, the walk's bytes (the
            // head's law); where a blur meets it, the same matrix
            // (matrix.wgsl's matrix_sums) unrounded — no row shows that.
            Op::Colour(Colour::Matrix(matrix)) if hands == [Hands::Tiles; 2] => {
                coloured(Through { keys: None, matrix: Some(matrix) })
            }
            Op::Colour(colour) => self.colour.run(engine, (tiles, rect, hands), colour),
            Op::Told { told, row } => {
                let Some(row) = row else {
                    return fail("an op another row tells is told by none");
                };
                self.told.run(engine, (tiles, rect, hands), told, row.laid()?.buffer())
            }
            Op::Keys(keys) => coloured(Through { keys: Some(keys), matrix: None }),
            Op::Gaussian(blur) => self.gaussian.run(engine, (tiles, rect, hands), blur),
            Op::Boxes(blur) => match blur.in_one_sum() {
                Some(summed) => self.gaussian.run(engine, (tiles, rect, hands), &summed),
                None => self.boxes.run(engine, (tiles, rect, hands), blur),
            },
            Op::Extremes(blur) => self.extremes.run(engine, (tiles, rect, hands), blur),
            Op::Mosaic(mosaic) => self.mosaics.run(engine, (tiles, rect, hands), mosaic),
            Op::Median(median) => self.medians.run(engine, (tiles, rect, hands), median),
            Op::Line { plate, edge, passes } => {
                self.line.run(engine, (tiles, rect, hands), (*plate, *edge), passes)
            }
            Op::Lens { picture, lens, map } => {
                let map = laid(map, Lent::buffer)?;
                self.lens.run(engine, (tiles, rect, hands), *picture, lens, map)
            }
            Op::Read { read, rows, map, .. } => {
                let rows = rows
                    .iter()
                    .map(|&set| stored.copied(engine, composite, set, rect))
                    .collect::<Option<Vec<_>>>()?;
                let map = laid(map, Lent::clone)?;
                read.keep(Kept { tiles: held.clone(), hands: hands[0], rect, rows, map });
                match hands {
                    [taken, next] if taken == next => Some(held.clone()),
                    // Kept unrounded for a lens, and the op after it takes
                    // tiles — or the other way about.
                    _ => self.colour.run(engine, (tiles, rect, hands), &UNCHANGED),
                }
            }
            Op::Put(Put::Landed(set)) => stored.copied(engine, composite, *set, rect),
            Op::Put(Put::Made { rect: over, .. }) if *over != rect => {
                fail(format!("what a step made over {over:?} is put in a chain over {rect:?}"))
            }
            Op::Put(Put::Made { tiles: made, hands: as_made, .. }) => match [*as_made, hands[1]] {
                [made_so, next] if made_so == next => Some(made.clone()),
                as_taken => self.colour.run(engine, (made.buffer(), rect, as_taken), &UNCHANGED),
            },
            Op::Held => fail("a step under a hold is run, and the hold keeps none of its chain"),
            Op::Laid { .. } | Op::Mix { .. } => {
                fail("an op that lays is the chain's to run, after what it lays")
            }
        }
    }
}

/// `map`'s tiles as `tiles` takes them, where they are laid
/// ([`MapTiles::laid`]); none where it names no map.
fn laid<'m, T>(map: &Option<BlurMap<MapTiles<'m>>>, tiles: impl FnOnce(&'m Lent) -> T) -> Option<Option<BlurMap<T>>> {
    let Some(BlurMap { tiles: of, channel, focus }) = *map else {
        return Some(None);
    };
    Some(Some(BlurMap { tiles: tiles(of.laid()?), channel, focus }))
}

/// The colour matrix that changes no pixel (`effects::matrix_words` of the
/// identity, each one q(1, 16)): what a read hands on through where it
/// keeps what it is handed another way than the op after it takes it
/// ([`Op::Read`]), and what a step's picture held so is put through
/// ([`Put::Made`]) — the colour pass rounding a plane to tiles as a blur's
/// own last pass does, or widening tiles as a blur reads them
/// (a_colour_a_blur_meets_is_handed_unrounded).
const UNCHANGED: Colour = Colour::Matrix([
    1 << 16, 0, 0, 0, 0, //
    0, 1 << 16, 0, 0, 0, //
    0, 0, 1 << 16, 0, 0, //
    0, 0, 0, 1 << 16, 0,
]);

/// Whether an op of `ops` lays what was put against what `against` names.
pub(crate) fn lays_against(ops: &[Op], against: Against) -> bool {
    ops.iter().any(|op| op.against() == Some(against))
}

/// The last of `ops` that lays against what op `handed` was handed, if any.
fn last_against(ops: &[Op], handed: usize) -> Option<usize> {
    let lays = |(at, op): (usize, &Op)| {
        matches!(op.against(), Some(Against::Back(back)) if at.checked_sub(back) == Some(handed))
    };
    ops.iter().enumerate().rposition(lays)
}

/// Whether a binding holds a plane over `rect` ([`Hands::Plane`]): past
/// that, ops hand tiles.
fn plane_fits(engine: &Engine, rect: TileRect) -> bool {
    Hands::Plane.bytes(rect) <= room(engine)
}

/// What each of `ops` hands the op after it: a plane where both hold one
/// ([`Op::holds_planes`]) and a binding holds it ([`plane_fits`]), else
/// tiles.
///
/// ↩️An op a mix followed handed what the mix did, and a mix a plane only
/// where the op it mixed put one — the mix read what was put as it put its
/// own —, so a blur mixed at a chain's end was rounded to a byte first
/// (till 2026-12-23, [`Laying`]).
fn hands_on(ops: &[Op], plane_fits: bool) -> Vec<Hands> {
    let hands = |(at, op): (usize, &Op)| {
        let both = op.holds_planes() && ops.get(at + 1).is_some_and(Op::holds_planes);
        if plane_fits && both { Hands::Plane } else { Hands::Tiles }
    };
    ops.iter().enumerate().map(hands).collect()
}

/// The ops a chain's picture comes of: from its last put on ([`Op::Put`]),
/// every one where it puts none.
///
/// 🚨A PUT LAYS WHAT A PLUG-IN MADE OVER THE WHOLE RECTANGLE (card the-
/// first-stroke-on-a-frame-come-to-runs-its-plugins-once, 관제 2026-11-25):
/// what the ops before it put, and the tiles the chain runs on, are read
/// by none. ↩️Run all the same till then — the row's tiles copied over
/// the chain's rectangle, each op before the put run over it, and all of
/// it thrown away: at every write on a row a plug-in wears, in the round
/// that lays what the plug-in made.
pub(crate) fn live<'o, 'a>(ops: &'o [Op<'a>]) -> &'o [Op<'a>] {
    let from = ops.iter().rposition(|op| matches!(op, Op::Put(_))).unwrap_or(0);
    &ops[from..]
}

/// `rect`'s tiles, row by row: the order a chain's tiles lie in.
pub(crate) fn tiles_of(rect: TileRect) -> Vec<(i32, i32)> {
    let (columns, rows) = (rect.columns as i32, rect.rows as i32);
    (0..rows)
        .flat_map(|row| (0..columns).map(move |column| (rect.x0 + column, rect.y0 + row)))
        .collect()
}

/// The tile set of a chain's tiles over `rect` on `page`: tile k at slot k.
pub(crate) fn laid_as(rect: TileRect, page: u16) -> TileSet {
    let count = rect.columns * rect.rows;
    TileSet {
        x0: rect.x0,
        y0: rect.y0,
        columns: rect.columns,
        rows: rect.rows,
        tiles: (0..count).map(|slot| Some(TileAt { page, slot: slot as u16 })).collect(),
    }
}


