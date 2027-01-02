//! The dab kernel — 3단계 (gpu-canonical-store ⑥, 1a (3/3 보탬)): a
//! stroke's dabs piled on its 16-bit plane on the GPU, and the plane's bytes
//! beside it. `dab.wgsl` has the arithmetic and `pile.wgsl` the walk; this file turns
//! the app's numbers into the integers it reads — the one place a float
//! becomes one (1a 보탬 「넘겨받기」). Rust never fuses a multiply and an
//! add, and each number here is one rounding of one product, so every
//! device makes the same integers.
//!
//! It lays a square dab, a round tip — its profile along the radius, or a
//! small circle's square tables, turned and squeezed where it is an
//! ellipse — and a bitmap tip, turned and squeezed the same way, read
//! between its texels or averaged over its step's box; the edge,
//! the ceiling, the paper, the share and the level a dab settles at, over
//! and erase; and a second tip, whose dabs pile on a plane of their own,
//! alpha alone, the stroke's bytes then the view of the two planes. The
//! blur brush's dab (`blur`) reads its coverage off the same records. A
//! stamp dab — pixels laid 1:1, a fill's, an erase's, a moved or warped
//! selection's (`stamp`) — piles nothing: it is a stroke row of its own.
//!
//! A texture — a tip's or the paper's — and a table — a round tip's, a
//! share's evening — go to the GPU once and stay on the plan while piles
//! read them: a pile sends only its own words. (Sent every frame, a
//! 256-texel tip cost three times the dabs it was laid by, 11-05.)
//!
//! A stroke's tiles are kept as the pool keeps a stored tile, a tile a slot
//! of a page (shared/pages.rs; 캔버스 베이스 11-06 04:18, (가)): its planes,
//! its view and its second plane each on a page of their own, at the same
//! page and slot. A binding holds 128 MB on some devices, and one dab of
//! 2000 reaches 1,089 tiles of 128 KB. A pass binds the pages of a run of
//! the tiles (shared `runs`).

// ⏳Nothing outside the tests calls it until the app's connection round,
// which 관제 opens (gpu-canonical-store 21:41).
#![cfg_attr(not(test), allow(dead_code))]

pub(crate) mod abi;
pub(crate) mod blur;
pub(crate) mod landing;
pub(crate) mod mix;
pub(crate) mod stamp;
pub(crate) mod stroke;
#[cfg(test)]
pub(crate) mod tests;
#[cfg(test)]
mod pile_cost;

use std::cell::Cell;
use std::collections::{HashMap, HashSet};
use std::panic::Location;
use std::sync::{Arc, Mutex, MutexGuard, PoisonError};
use std::sync::atomic::{AtomicU64, Ordering};

use crate::device::{Encoding, Engine};
use crate::fail;
use crate::kernels::blend::{BLEND_WGSL, mode};
use crate::kernels::composite::TileAt;
use mix::MixRun;
use crate::kernels::shared::{
    Encoded, ISQRT_WGSL, Own, Pages, TILE_WGSL, WIDE_WGSL, encode_on, passes_on_the_plan, pipeline,
    range, runs, sixteen_bit, whole,
};

/// A tile's side in pixels (1a ①).
const TILE: i32 = 128;
const HEAD_WORDS: usize = 10;
const TILE_WORDS: usize = 9;
const DAB_WORDS: usize = 42;
const SUMMED_WGSL: &str = include_str!("summed.wgsl");

#[cfg(test)]
thread_local! {
    /// The words of textures and tables written to a plan on this thread,
    /// for a test to tell one placed ahead, or kept from a pile before,
    /// from one its pile writes.
    pub(crate) static KEPT_WORDS: Cell<usize> = const { Cell::new(0) };
}

const NO_TABLE: u32 = u32::MAX;
/// The entries of a table of evening ([`Dab::evening`]), as dab.wgsl reads
/// one: 1025 over 0..=1, and the last again.
pub(crate) const EVENING_ENTRIES: usize = 1026;
/// pile.wgsl's: the plan, the run, then the pages — of the planes, of their
/// view and of the second plane, as many of each.
const PILE_PAGES_AT: u32 = 2;

// A dab's flags, as dab.wgsl reads them (the numbers were the C dab
// kernel's QA_DAB_FLAG_* and outlived it).
const ERASE: u32 = 1;
const ROUND: u32 = 2;
const THRESHOLD: u32 = 32;
const EDGE_HELD: u32 = 128;
const SECOND: u32 = 256;
const DARKEST: u32 = 512;
const OPENS: u32 = 1024;

/// How far a whole stamp of a mixing brush moves the ink it meets, at a flow
/// of 1 (dab.wgsl's `dab_moved` has the law, and the stroke's first dab's).
const MIXING_SHARE: f64 = 0.5;

/// A scale is kept under this, so a distance under 2^15 times it stays in
/// u32 (1a 보탬 기하).
const SCALE_BOUND: f64 = 131072.0;

/// A round tip's two tables and how they are read — `RoundTipProfile`'s
/// numbers as the app builds them.
pub(crate) struct RoundProfile<'a> {
    /// What a pixel lays, entry by entry.
    pub(crate) coverage: &'a Table,
    /// What of it piles, as many entries.
    pub(crate) pile: &'a Table,
    /// Entries per canvas pixel.
    pub(crate) scale: f64,
    /// Nothing at or past this distance — along each axis where the tables
    /// are square.
    pub(crate) reach: f64,
    /// At or within it a pixel lays 1, all of it piling; under 0 for none.
    pub(crate) inner: f64,
    /// Entries a row holds where the tables are square, or 0.
    pub(crate) row_length: u32,
    /// What a flat tip's tables cannot hold.
    pub(crate) ramp: Option<Ramp>,
}

/// The anti-alias step's ramp of a flat tip whose edge piles, over what its
/// tables lay (dab.wgsl `dab_ramp`): from where its major axis ends, `rim`,
/// `wide` pixels in along both its axes, in canvas pixels. A circle's lies along its radius, in its tables.
#[derive(Clone, Copy)]
pub(crate) struct Ramp {
    pub(crate) rim: f64,
    pub(crate) wide: f64,
}

impl Ramp {
    /// Its words of a record (`DAB_RIM`), at `unit` to the pixel, of a tip
    /// `roundness` as thick as it is long: where it ends along the major
    /// axis, and how far the ellipse it leaves whole reaches along the major
    /// and, stretched as the minor is, down it — nowhere on a nib thinner than
    /// the ramp is wide, which is whole along its middle row alone.
    fn words(&self, unit: f64, roundness: f64) -> [u32; 3] {
        [self.rim, self.rim - self.wide, self.rim - self.wide / roundness]
            .map(|reach| (reach.max(0.0) * unit).round() as u32)
    }
}

/// A bitmap the kernel reads — a tip's or the paper's: `sides` texels
/// across and down, row after row, on the 16-bit scale, a tip's as many
/// each way — or a tip's summed table
/// ([`Texture::summed`]). Made once; every pile that reads it after the
/// first finds it on the GPU.
///
/// Its words are shared, so a copy is a count: a pile handed over unwaited
/// holds the textures it reads past the app's free of them, which lets
/// them go where it is called (`gpu_engine_stroke_pile`).
#[derive(Clone)]
pub(crate) struct Texture {
    sides: [u32; 2],
    /// Whether its words are a tip's summed table, not its texels.
    summed: bool,
    kept: Kept,
}

/// Words a plan keeps from pile to pile — a texture's, a table's: placed
/// by the first pile that reads them, found there by every pile after,
/// which writes none of them ([`Plans::room`]).
#[derive(Clone)]
pub(crate) struct Kept {
    /// Which it is, for the plan to know it again: one count for textures
    /// and tables alike, so none is taken for another.
    id: u64,
    words: Words,
}

/// What a kept's words are made of where a plan places them.
#[derive(Clone, PartialEq, Debug)]
enum Words {
    /// Themselves, written as they are.
    Written(Arc<[u32]>),
    /// A tip's alphas, `side` a side, row after row, that the plan sums
    /// into the table and picture [`Texture::summed`] says, on the GPU
    /// (summed.wgsl).
    Summed { alphas: Arc<[u8]>, side: u32 },
}

impl Kept {
    fn made(words: Words) -> Kept {
        static MADE: AtomicU64 = AtomicU64::new(0);
        Kept { id: MADE.fetch_add(1, Ordering::Relaxed), words }
    }

    /// The words it takes on a plan.
    fn len(&self) -> usize {
        match &self.words {
            Words::Written(words) => words.len(),
            Words::Summed { side, .. } => {
                let (width, wide) = (*side as usize + 1, *side as usize + 5);
                width * width + picture_words(wide)
            }
        }
    }
}

/// The words of a summed tip's picture `wide` bytes a side
/// ([`Texture::summed`]): four bytes a word and a word more.
fn picture_words(wide: usize) -> usize {
    (wide * wide).div_ceil(4) + 1
}

/// A table a dab reads through — a round tip's coverage or pile, a
/// share's evening ([`Dab::evening`]) — on the 16-bit scale, made once and
/// kept on the plan as a texture is ([`Kept`]). Its words are shared, so
/// a copy is a count, as a texture's.
///
/// ↩️Till 2026-12-17 a pile was handed each table's entries — copied for
/// the call, copied again for a pile handed over unwaited, and made 16-bit
/// and written onto the plan each time: a vector line the clip importer
/// lays read 50–130 a pile, 1–2 ms of its 4.2–4.5 (card
/// a-pile-sends-a-table-for-every-pace-again), and a round tip of 1000 px
/// two of 4,096 entries every step.
#[derive(Clone)]
pub(crate) struct Table(Kept);

impl Table {
    /// `entries` on 0..=1, each one word of the 16-bit scale — or nothing,
    /// where there are none.
    pub(crate) fn of(entries: &[f64]) -> Option<Table> {
        if entries.is_empty() {
            return fail("a table of no entries");
        }
        Some(Table(Kept::made(Words::Written(entries.iter().map(|&entry| sixteen_bit(entry)).collect()))))
    }

    fn entries(&self) -> usize {
        self.0.len()
    }
}

impl Texture {
    /// A mask's `alphas`, row after row, each on 0..=1 as its byte over
    /// 255 (the app's `alphaByteOnUnit`) — or nothing, where the alphas
    /// don't fill the sides, across and down, or a side is past what the
    /// integers hold: a tip's t = 2(u + R)·side and the paper's 2^16 parts
    /// a texel stay in u32 to a side of 16384 (1a 보탬). The paper wraps
    /// by each of its sides; a tip has one.
    /// ↩️So had the paper till 2026-12-28, and one that was not square was
    /// tiled with what had made it so: a bare band between its grains (card
    /// an-imported-paper-that-is-not-square-is-tiled-with-bare-bands).
    ///
    /// ↩️Till 2026-12-16 the app handed each texel over on 0..=1, eight
    /// bytes to its alpha's one, made on the thread its frames are built on
    /// and copied again to be handed: 8 MiB twice for a paper of 1024 a
    /// side, at the brush's first dab (card the-first-stroke-after-launch-
    /// holds-one-screen-61-ms-on-the-surface).
    pub(crate) fn of_alphas(alphas: &[u8], sides: [u32; 2]) -> Option<Texture> {
        let on_unit: [u32; 256] = std::array::from_fn(|alpha| sixteen_bit(alpha as f64 / 255.0));
        Texture::filling(sides, alphas.len())?;
        Some(Texture::made(sides, alphas.iter().map(|&alpha| on_unit[usize::from(alpha)]).collect()))
    }

    /// `texels` on 0..=1, row after row, as [`Texture::of_alphas`] takes
    /// its alphas: the tests' own texels, which no byte over 255 makes.
    #[cfg(test)]
    pub(crate) fn new(texels: &[f64], sides: [u32; 2]) -> Option<Texture> {
        Texture::filling(sides, texels.len())?;
        Some(Texture::made(sides, texels.iter().map(|&texel| sixteen_bit(texel)).collect()))
    }

    /// Whether `count` texels fill sides the integers hold.
    fn filling([across, down]: [u32; 2], count: usize) -> Option<()> {
        let held = 1..=16384;
        if !held.contains(&across) || !held.contains(&down) || count != across as usize * down as usize {
            return fail(format!("a texture of {across} × {down} and {count} texels"));
        }
        Some(())
    }

    /// A tip's alphas, row after row, as the table its step's box reads
    /// (dab.wgsl `dab_tip_boxed`): (side + 1)² words, the one at (column,
    /// row) the sum of the alphas above and left of it — a row and a column
    /// of 0 before the first. A box's sum is four of its words, wrapped in
    /// u32 as the kernel's are: a tip of 4096 texels a side holds less than
    /// 2^32 (255 · 4096² < 2^32), so the wrapped difference is the sum. The
    /// app's tips are 256 at most (`maxBrushTipMaskSide`).
    ///
    /// After the table, the picture itself for a box under two texels
    /// (`dab_near_sum`): side + 5 bytes a row and as many rows — the tip two
    /// texels on each way, two 0s before it and three after for the texels
    /// such a box reaches past it —, four bytes a word, the first in its low
    /// byte, and one word more for a row's four bytes read as two words.
    ///
    /// It holds the alphas alone: the plan that places it sums them there,
    /// on the GPU (summed.wgsl, [`Plans::room`]).
    /// ↩️Till 2026-12-18 the table was made here, on the CPU — on the
    /// thread the app's frames are built on, at a tip's first boxed dab —
    /// and its words kept and written to the plan: for a tip 256 a side
    /// 332 KB of them, five times its alphas (card the-summed-tip-table-is-
    /// made-on-the-gpu).
    pub(crate) fn summed(alphas: &[u8], side: u32) -> Option<Texture> {
        if side == 0 || side > 4096 || alphas.len() != side as usize * side as usize {
            return fail(format!("a summed tip of side {side} and {} alphas", alphas.len()));
        }
        let words = Words::Summed { alphas: alphas.into(), side };
        Some(Texture { sides: [side; 2], summed: true, kept: Kept::made(words) })
    }

    fn made(sides: [u32; 2], words: Arc<[u32]>) -> Texture {
        Texture { sides, summed: false, kept: Kept::made(Words::Written(words)) }
    }
}

/// What a dab covers before its edge.
#[derive(Clone, Copy)]
pub(crate) enum Shape<'a> {
    /// All of its region.
    Square,
    Round(&'a RoundProfile<'a>),
    /// A bitmap over [-radius, radius] each way of the tip's own frame:
    /// read between its texels where `across` and `down` are 0, and else
    /// averaged over a box that many texels wide along its rows and down its
    /// columns about each pixel — its step's smoothing (H60, the app's
    /// `brushTipGeometry`) —, the texture then a summed one.
    Tip { texture: &'a Texture, radius: f64, across: f64, down: f64 },
}

/// The paper a stroke is drawn on (`BrushDab.texture*`): its texture,
/// tiled from the canvas's origin at `scale` px a texel, and how a dab
/// meets it, by its mode's id (dab.wgsl `dab_papered`) — a blend mode's, or
/// one of [`paper_mode`]'s.
///
/// 🚨MET ONCE BY THE WHOLE STROKE where `over` says how much of it that takes
/// (`BrushDab.textureOnStroke`): Clip Studio's own way, whose grain stands as
/// deep however many dabs piled there (card an-imported-brushs-paper-lies-
/// on-the-whole-stroke). None, each dab meets it at its own density, and the
/// dabs over it fill the grain.
pub(crate) struct Paper<'a> {
    pub(crate) texture: &'a Texture,
    pub(crate) scale: f64,
    pub(crate) mode: u32,
    pub(crate) over: Option<f64>,
}

/// The ways a dab meets its paper that are no blend mode, as dab.wgsl names
/// them (`PAPER_*`) — the ones Rust names, all but two in tests alone.
#[cfg_attr(not(test), allow(dead_code))]
pub(crate) mod paper_mode {
    pub(crate) const NORMAL: u32 = 32;
    pub(crate) const OUTLINE: u32 = 33;
    pub(crate) const HARD_MIX: u32 = 34;
    pub(crate) const CLIP_HEIGHT: u32 = 35;
    pub(crate) const HEIGHT: u32 = 36;
    pub(crate) const PS_SUBTRACT: u32 = 37;
    pub(crate) const PS_OVERLAY: u32 = 38;
    pub(crate) const PS_DODGE: u32 = 39;
    pub(crate) const PS_BURN: u32 = 40;
    pub(crate) const PS_HARD_MIX: u32 = 41;
    pub(crate) const PS_HEIGHT: u32 = 42;
    pub(crate) const PS_LINEAR_HEIGHT: u32 = 43;
}

/// Whether a dab meets a paper by `id`: any other would be laid as a blend
/// nobody asked for.
fn meets_a_paper(id: u32) -> bool {
    matches!(
        id,
        mode::DARKEN
            | mode::MULTIPLY
            | mode::COLOR_BURN
            | mode::COLOR_DODGE
            | mode::OVERLAY
            | mode::LINEAR_BURN
            | paper_mode::NORMAL..=paper_mode::PS_LINEAR_HEIGHT
    )
}

/// A stroke's second tip (`BrushSecondStroke`, `dualViewAlpha`): the
/// plane its dabs pile on — alpha alone, a word a pixel, on pages as the
/// planes, a tile at its page and slot —, and the view the stroke shows of
/// the two: the second's
/// level over the first's alpha by `mode`, the C engine's stroke blend id
/// (one that blends a channel alone), at `density` (`BrushDualView`).
pub(crate) struct Second<'a> {
    pub(crate) plane: &'a [wgpu::Buffer],
    pub(crate) mode: u32,
    pub(crate) density: f64,
}

/// The modes blend.wgsl's `blend_channel` reads as themselves: not behind,
/// nor the six that mix the three channels, which a level alone has none
/// of.
fn blends_a_channel(id: u32) -> bool {
    id <= mode::NORMAL && !matches!(id, mode::BEHIND | mode::DARKER_COLOR..=mode::LUMINOSITY)
}

/// How a round or bitmap tip turns and squeezes (`BrushDabTipGeometry`):
/// its frame's cosine and sine, and its minor axis over its major.
#[derive(Clone, Copy)]
pub(crate) struct Turn {
    pub(crate) cos: f64,
    pub(crate) sin: f64,
    pub(crate) roundness: f64,
}

impl Turn {
    /// A tip that does not turn or squeeze — a circle's.
    pub(crate) const STRAIGHT: Turn = Turn { cos: 1.0, sin: 0.0, roundness: 1.0 };
}

/// The brush's edge (`brushDabEdgeLaw`).
#[derive(Clone, Copy)]
pub(crate) enum Edge {
    /// 없음: a cut at half.
    Threshold,
    /// A contrast about half; 1 leaves the coverage as it is.
    Contrast(f64),
}

/// The stretch of the stroke a dab sweeps (`BrushDab.sweep` — dab.wgsl's
/// `dab_source` has the law).
#[derive(Clone, Copy)]
pub(crate) struct Sweep {
    /// Where it starts, from the dab's centre.
    pub(crate) back: [f64; 2],
    /// The size it starts at, as a share of the dab's: over 0, two at most.
    pub(crate) start_size: f64,
    /// How many stamps are laid along it, as far apart as the first is from
    /// where it starts, the last at the centre.
    pub(crate) stamps: u32,
}

impl Sweep {
    /// Its words of a record, from `DAB_STAMPS` on (dab.wgsl) — or nothing,
    /// for one of no stamps, or of a size past the kernel's.
    fn words(&self) -> Option<[u32; 5]> {
        let Sweep { back, start_size, stamps } = *self;
        if stamps == 0 {
            return fail("a sweep of no stamps");
        }
        if !(start_size > 0.0 && start_size <= 2.0) {
            return fail(format!("a sweep from {start_size} of its dab's size"));
        }
        let apart = (f64::from(1u32 << 23) / f64::from(stamps)).round() as u32;
        let [x, y] = back.map(|back| (back * 256.0).round() as i32 as u32);
        let size = (start_size * 32768.0).round().max(1.0) as u32;
        Some([stamps, x, y, apart, size])
    }

    /// The most a distance in the tip's own frame changes from one of its
    /// stamps to the next, `unit`s a pixel there, its minor axis stretched
    /// by what `roundness` squeezed it and its major reaching `major`
    /// (dab.wgsl's `DAB_MOVES`): how far a stamp lies from the next, how much
    /// its edge grows, and what the kernel's rounding takes of either — the
    /// place's and the turn's, each on the scale of the smallest stamp.
    fn moves(&self, unit: f64, roundness: f64, major: u32) -> u32 {
        let stamps = f64::from(self.stamps);
        let step = libm::hypot(self.back[0], self.back[1]) / stamps * unit;
        let grown = (1.0 - self.start_size).abs() / stamps * f64::from(major);
        const ROUNDED: f64 = 8.0;
        (((step + ROUNDED) / roundness + grown) / self.start_size.min(1.0)).ceil() as u32
    }
}

/// A dab as the app has it (`BrushDabPlan`).
#[derive(Clone, Copy)]
pub(crate) struct Dab<'a> {
    pub(crate) centre: [f64; 2],
    /// The pixels it may touch, [left, top, right, bottom).
    pub(crate) region: [i32; 4],
    /// Red, green, blue, and the colour's own alpha.
    pub(crate) colour: [u8; 4],
    pub(crate) opacity: f64,
    pub(crate) flow: f64,
    pub(crate) edge: Edge,
    /// Whether the tip holds an edge that does not pile (`tipHoldsAnEdge`).
    pub(crate) edge_held: bool,
    pub(crate) erase: bool,
    /// Whether it is the second tip's (`BrushDab.second`): it piles on the
    /// second plane, and never erases.
    pub(crate) second: bool,
    /// Whether the stroke keeps the darkest of such dabs at a pixel, none
    /// piling on another (`BrushDab.keepsDarkest`).
    pub(crate) darkest: bool,
    /// Whether it is a mixing stroke's first (`BrushDab.opens`, dab.wgsl's
    /// `dab_moved`).
    pub(crate) opens: bool,
    pub(crate) shape: Shape<'a>,
    pub(crate) turn: Turn,
    /// The table it lays its share through, [`EVENING_ENTRIES`] entries, or
    /// none.
    pub(crate) evening: Option<&'a Table>,
    /// How much of the paper it takes (`textureDensity`), where the stroke
    /// has paper — or none, a dab with no texture: a second tip's
    /// (`BrushSecondStroke` gives it none).
    pub(crate) density: Option<f64>,
    /// The stretch it sweeps, or none: it stands where it is.
    pub(crate) sweep: Option<Sweep>,
}

/// A tile of the stroke: its column and row on the canvas's grid, and where
/// it is kept — a page of the stroke's planes, a slot in it, as the pool
/// keeps a stored tile (캔버스 베이스 11-06 03:36). Its view, and its
/// second plane where the stroke has one, are at the same page and slot.
#[derive(Clone, Copy)]
pub(crate) struct StrokeTile {
    pub(crate) column: i32,
    pub(crate) row: i32,
    pub(crate) at: TileAt,
}

/// The tiles of a stroke, by column and row, whose view a pile wrote whole
/// under the view the stroke shows now: a pile walks such a tile only
/// where its dabs reach, the rest of it standing as the walk wrote it
/// (pile.wgsl's walk). It walks every other tile it reaches whole — one a
/// stroke reaches first, or under a view not shown before.
pub(crate) type Written = HashSet<(i32, i32)>;

/// What a pile shows and does not keep.
///
/// 🚨A STROKE'S LINE IS SHOWN TO THE PEN BEFORE ITS WAY THERE IS KNOWN (card
/// a-joined-stroke-is-clip-studios-own, 유저 2026-12-31: 「빠른곡선은 클튜와
/// 같은 식으로 바꾸고 1.0.2에 기본켬으로 넣도록」): the last of it is laid
/// straight, and curved once the next point tells. So a pile's dabs from
/// `kept` on go into the view alone, over what the planes hold — a step later
/// the view is walked again where they were (`shown`), and nothing of them is
/// left: no plane is copied to take them back, and none is rounded twice.
#[derive(Clone, Copy)]
pub(crate) struct Ahead<'a> {
    /// How many of the pile's dabs stay, the first.
    pub(crate) kept: usize,
    /// Where the pile before showed dabs that did not.
    pub(crate) shown: &'a [[i32; 4]],
}

impl Ahead<'_> {
    /// Every dab stays, and the pile before showed none that did not.
    pub(crate) const NONE: Ahead<'static> = Ahead { kept: usize::MAX, shown: &[] };
}

/// The pixels a side of a workgroup of pile.wgsl's walk takes.
const WALK_GROUP: i32 = 8;

/// The dab kernel: its walk, compiled for the pages a pass binds, and the
/// plan the walk reads.
pub(crate) struct Dabs {
    /// The walk binding one page of each a pass, as a run of tiles on one
    /// goes — nearly every pile —, and binding as many as the device lets.
    /// The second of two such choices — the other is the blur brush's dab
    /// (blur.rs's `Blurs::one`): they stay apart until a third comes (rule
    /// of three, CLAUDE.md absolute rule 1).
    one: Piles,
    widest: Piles,
    plans: KeptPlans,
}

/// The walk, compiled for the pages a pass of it binds: of the planes, of
/// their view and of the second plane, a page of each at the same k.
struct Piles {
    planes: Pages,
    view: Pages,
    levels: Pages,
    pipeline: wgpu::ComputePipeline,
}

impl Piles {
    /// Binding no more than `most` pages of each a pass — or nothing, where
    /// the device leaves it none: past the plan and the run's words, a
    /// third of what a stage binds goes to each. Each set counts the stage's
    /// other buffers as well, which a third leaves room for already, so no
    /// test tells its uniform from none (mutant c05, 11-06).
    fn new(engine: &Engine, most: usize) -> Option<Self> {
        let paged = |set: u32, each: usize, name| {
            let own = Own { storage: 1 + 2 * each as u32, uniform: 1 };
            let first = PILE_PAGES_AT + set * each as u32;
            Some(Pages::writable(engine, own, first, each)?.named(name))
        };
        let widest = Pages::room(engine, Own { storage: 1, uniform: 1 }) / 3;
        let planes = paged(0, widest.min(most), "planes")?;
        let each = planes.per_pass();
        let (view, levels) = (paged(1, each, "view")?, paged(2, each, "levels")?);
        let paged = [planes.source(), view.source(), levels.source()];
        let mut sources = vec![ISQRT_WGSL, WIDE_WGSL, BLEND_WGSL, TILE_WGSL, include_str!("dab.wgsl")];
        sources.extend(paged.iter().map(String::as_str));
        sources.push(include_str!("pile.wgsl"));
        Some(Self { pipeline: pipeline(engine, &sources, "walk"), planes, view, levels })
    }
}

/// A plan kept from use to use: its head and the last use's own words from
/// its start, and the textures on it at its top, each placed under the one
/// before. A plan made anew lays what a kept one lays, so no test here tells
/// keeping from starting over sooner or from placing again (mutants o07,
/// o08, 11-06): keeping is for the writes it saves (`write`).
struct Plans {
    buffer: Option<wgpu::Buffer>,
    /// The words it holds.
    capacity: usize,
    /// Each texture and table on it, by id, at its place.
    placed: HashMap<u64, u32>,
    /// Where the textures and tables on it begin.
    floor: usize,
    /// What sums a tip's table on it where it places one: along its rows,
    /// then down its columns (summed.wgsl).
    summing: [wgpu::ComputePipeline; 2],
}

impl Plans {
    fn new(summing: [wgpu::ComputePipeline; 2]) -> Self {
        // No room under a floor of 0: the first use makes the buffer.
        Self { buffer: None, capacity: 0, placed: HashMap::new(), floor: 0, summing }
    }

    /// Writes the plan of `dabs` on `tiles` — of them, those `written` a
    /// pile walks where the dabs reach alone ([`Written`]) — over `paper`,
    /// with the stroke's `second` tip where it has one, a mixing brush's
    /// where `mixed` ([`planned`]), and after it the words `more` makes of
    /// it; gives the buffer that holds it.
    fn write(
        &mut self,
        encoding: &mut Encoding,
        (tiles, written): (&[StrokeTile], &Written),
        (dabs, ahead, mixed): (&[Dab], Ahead, bool),
        paper: Option<&Paper>,
        second: Option<&Second>,
        more: impl Fn(&Plan) -> Option<Vec<u32>>,
    ) -> Option<&wgpu::Buffer> {
        let planned_with_more = |placed: &HashMap<u64, u32>| {
            let of = (dabs, ahead, mixed);
            let mut plan = planned((tiles, written), of, (paper, second), HEAD_WORDS, placed)?;
            let words = more(&plan)?;
            plan.frame.extend(words);
            Some(plan)
        };
        let kept = kept_of(dabs, paper);
        let (buffer, plan) =
            self.room(encoding, &kept, planned_with_more, |plan| HEAD_WORDS + plan.frame.len())?;
        // The head and the use's own words go from the plan's start: one
        // copy brings both.
        let mut words = plan.head.to_vec();
        words.extend(&plan.frame);
        encoding.puts(buffer, 0, &bytes(&words));
        Some(buffer)
    }

    /// Places `textures` on it ahead of the piles that read them, which
    /// then write none of them ([`Plans::room`]): a brush's paper and tips,
    /// before its first dab (`gpu_engine_stroke_place`). 🚨All a brush reads
    /// in the one call: where one does not fit beside what is on it, the
    /// plan starts over with the call's own alone.
    fn place(&mut self, engine: &Engine, textures: &[&Texture]) -> Option<()> {
        let kept: Vec<&Kept> = textures.iter().map(|texture| &texture.kept).collect();
        let mut encoding = Encoding::new(engine);
        self.room(&mut encoding, &kept, |_| Some(()), |()| HEAD_WORDS).map(drop)
    }

    /// Room for `kept` — textures, tables — and, from the start, a use's
    /// own words — `own` makes them of where the kept are placed, `length`
    /// says how many with the head. The kept not on it go under the ones
    /// that are; where they would meet the use's words, the plan starts
    /// over with this use's own, at twice what it takes. Writes the kept it
    /// placed; gives the buffer and the use's words, for the use to write
    /// from its start.
    ///
    /// The kept it writes are told as a part of the body that asked
    /// ([`Engine::part_ended`]), by where it was asked — ahead of a pile
    /// ([`Self::place`]) or by one ([`Self::write`]) — while the engine is
    /// timed.
    #[track_caller]
    fn room<T>(
        &mut self,
        encoding: &mut Encoding,
        kept: &[&Kept],
        own: impl Fn(&HashMap<u64, u32>) -> Option<T>,
        length: impl Fn(&T) -> usize,
    ) -> Option<(&wgpu::Buffer, T)> {
        let engine = encoding.engine();
        let mut placed = self.placed.clone();
        let mut floor = self.floor;
        let fits = match placing(kept, &mut placed, &mut floor) {
            Some(fresh) => {
                let words = own(&placed)?;
                (length(&words) <= floor).then_some((fresh, words))
            }
            _ => None,
        };
        let (fresh, words) = match fits {
            Some(fits) => fits,
            None => {
                // The kept alone at the start, only to learn what the use's
                // own words take.
                let mut ids = HashSet::new();
                let held: usize =
                    kept.iter().filter(|kept| ids.insert(kept.id)).map(|kept| kept.len()).sum();
                (placed, floor) = (HashMap::new(), held);
                placing(kept, &mut placed, &mut floor)?;
                let words = length(&own(&placed)?) + held;
                let most = engine.device().limits().max_storage_buffer_binding_size as usize / 4;
                if words > most {
                    return fail(format!("a plan of {words} words exceeds a binding's {most}"));
                }
                self.capacity = (2 * words).min(most);
                self.buffer = Some(engine.device().create_buffer(&wgpu::BufferDescriptor {
                    label: Some("dab plan"),
                    size: self.capacity as u64 * 4,
                    // A uniform too: a pile's passes' own words are on it.
                    // Read back by its tests alone: what a tip's table is
                    // summed into there (boxed_tests.rs).
                    usage: wgpu::BufferUsages::STORAGE
                        | wgpu::BufferUsages::UNIFORM
                        | wgpu::BufferUsages::COPY_DST
                        | wgpu::BufferUsages::COPY_SRC,
                    mapped_at_creation: false,
                }));
                (placed, floor) = (HashMap::new(), self.capacity);
                let fresh = placing(kept, &mut placed, &mut floor)?;
                (fresh, own(&placed)?)
            }
        };
        let buffer = self.buffer.as_ref()?;
        let (writing, wrote) = (engine.part_begun(), !fresh.is_empty());
        for kept in fresh {
            laid(encoding, &self.summing, buffer, placed[&kept.id], kept);
            #[cfg(test)]
            KEPT_WORDS.set(KEPT_WORDS.get() + kept.len());
        }
        if wrote {
            engine.part_ended(writing, Location::caller());
        }
        self.placed = placed;
        self.floor = floor;
        Some((buffer, words))
    }
}

/// A kernel's plan, shared with what places a texture on it ahead of a
/// pile ([`KeptPlans::place`]): held by that till its body has run on the
/// engine's thread — past a free of the kernel, which waits for none
/// (`gpu_engine_stroke_free`).
#[derive(Clone)]
pub(crate) struct KeptPlans(Arc<Mutex<Plans>>);

impl KeptPlans {
    /// A plan of none yet, its kernel that sums a tip's table compiled
    /// with the kernel's own: no pile waits for it.
    fn new(engine: &Engine) -> Self {
        let summing = ["summed_rows", "summed_columns"].map(|entry| pipeline(engine, &[SUMMED_WGSL], entry));
        Self(Arc::new(Mutex::new(Plans::new(summing))))
    }

    fn held(&self) -> MutexGuard<'_, Plans> {
        self.0.lock().unwrap_or_else(PoisonError::into_inner)
    }

    /// `textures` on the plan ahead of the piles that read them
    /// ([`Plans::place`]).
    pub(crate) fn place(&self, engine: &Engine, textures: &[&Texture]) -> Option<()> {
        self.held().place(engine, textures)
    }

    /// Whether `texture` is on the plan.
    pub(crate) fn holds(&self, texture: &Texture) -> bool {
        self.held().placed.contains_key(&texture.kept.id)
    }
}

impl Dabs {
    /// The kernel — or nothing, where the device binds too few storage
    /// buffers a stage for a page of each.
    pub(crate) fn new(engine: &Engine) -> Option<Self> {
        Some(Self {
            one: Piles::new(engine, 1)?,
            widest: Piles::new(engine, usize::MAX)?,
            plans: KeptPlans::new(engine),
        })
    }

    /// Piles `dabs`, in their order, on the stroke `tiles` over `paper`, with
    /// the stroke's `second` tip where it has one, and writes each tile's
    /// bytes: `planes` two words a pixel and `view` one, a tile at its page
    /// and slot of each — those `written` only where the dabs reach
    /// ([`Written`]). Submits the work, the caller waits. A dab's pixels on
    /// a tile not among `tiles` are the caller's to have given.
    ///
    /// Where `mix` is, the stroke is a mixing brush's: its `planes` hold
    /// the canvas its dabs move, its steps run first and colour the records
    /// of the dabs it names ([`mix::Mixes::run`]) — run where no dab
    /// reaches a tile as well: what a brush carries is a chain.
    ///
    /// `ahead` has which of them are shown and not kept ([`Ahead`]): of a
    /// mixing brush's pile none, its stroke laying what it shows ahead by a
    /// pile of its own (`Stroke::pile_mixed`).
    pub(crate) fn pile(
        &mut self,
        engine: &Engine,
        tiles: (&[StrokeTile], &Written),
        dabs: (&[Dab], Ahead),
        paper: Option<&Paper>,
        second: Option<&Second>,
        (planes, view): (&[wgpu::Buffer], &[wgpu::Buffer]),
        mix: Option<MixRun>,
    ) -> Option<()> {
        let pages_per_pass = self.widest.planes.per_pass();
        let (pages, papers) = ((planes, view), (paper, second));
        self.pile_by(engine, tiles, dabs, papers, pages, pages_per_pass, mix)
    }

    /// `pile`, a pass binding no more than `pages_per_pass` pages of each —
    /// a test's fewer than the device's, to see the runs a smaller device
    /// cuts.
    fn pile_by(
        &mut self,
        engine: &Engine,
        (tiles, written): (&[StrokeTile], &Written),
        (dabs, ahead): (&[Dab], Ahead),
        (paper, second): (Option<&Paper>, Option<&Second>),
        (planes, view): (&[wgpu::Buffer], &[wgpu::Buffer]),
        pages_per_pass: usize,
        mix: Option<MixRun>,
    ) -> Option<()> {
        let colours = || mix.iter().flat_map(|mix| mix.colours);
        if let Some(&(dab, _)) = colours().find(|(dab, _)| *dab >= dabs.len()) {
            return fail(format!("a mixing step colours dab {dab} of {}", dabs.len()));
        }
        // A mixing brush's steps read the plan whether a dab reaches a tile
        // or not.
        if tiles.is_empty() && mix.is_none() {
            return Some(());
        }
        on_pages(tiles, planes)?;
        on_pages(tiles, view)?;
        if let Some(second) = second {
            if !blends_a_channel(second.mode) {
                return fail(format!("a second tip shown by mode {}", second.mode));
            }
            on_pages(tiles, second.plane)?;
        }
        // A pass a run of the tiles, in their order: on no more pages than it
        // binds, and no more tiles than a dispatch reaches.
        let most = engine.device().limits().max_compute_workgroups_per_dimension as usize;
        let runs = runs(tiles.iter().map(|tile| Some(tile.at.page)), None, pages_per_pass, most);
        // Each tile's k: its page's binding among its run's.
        let ks: Option<Vec<u32>> = runs
            .iter()
            .flat_map(|(run, pages)| {
                let k = |tile: &StrokeTile| pages.iter().position(|&page| page == tile.at.page);
                tiles[run.clone()].iter().map(move |tile| k(tile).map(|k| k as u32))
            })
            .collect();
        let ks = ks?;
        // Each pass's own words — where its run starts, and where the ks are
        // — on the plan past the ks ([`passes_on_the_plan`]): on a buffer
        // of their own they cost a pile 5 to 7 µs more made anew, and 3 to
        // 8 kept; on the plan, 3 to 5 over a pile that binds one page
        // whole, of 106 to 121 (11-06, the main PC, by turns).
        let runs_at = Cell::new(Vec::new());
        let records: Cell<Vec<u32>> = Cell::new(Vec::new());
        let walks = Cell::new(Vec::new());
        let mut encoding = Encoding::new(engine);
        let mut plans = self.plans.held();
        let of = (dabs, ahead, mix.is_some());
        let plan = plans.write(&mut encoding, (tiles, written), of, paper, second, |plan| {
            records.set((0..dabs.len()).map(|dab| plan.record_at(dab)).collect());
            walks.set(plan.walks.clone());
            let ks_at = plan.end();
            let mut words = ks.clone();
            let passes = runs.iter().map(|(run, _)| [run.start as u32, ks_at as u32]);
            runs_at.set(passes_on_the_plan(engine, ks_at, &mut words, passes));
            Some(words)
        })?;
        let (runs_at, walks) = (runs_at.take(), walks.take());
        if let Some(mix) = mix {
            // Its steps go in a submit of their own, and write on the plan.
            encoding.submit();
            let laid = mix::laid(dabs, &records.take(), mix.colours);
            let paper = match paper {
                Some(paper) => Some((paper_step(paper)?, paper.texture.sides)),
                None => None,
            };
            mix.mixes.run(engine, mix.book, mix.steps, mix.picture, (plan, &laid, paper))?;
        }
        let dispatches: Vec<Encoded> = runs
            .iter()
            .enumerate()
            .filter_map(|(index, (run, pages))| {
                // The most workgroups across and down a tile of the run
                // walks (pile.wgsl): none, where its dabs reach none.
                let most = |side: fn(&[u32; 2]) -> u32| walks[run.clone()].iter().map(side).max();
                let (across, down) = (most(|walk| walk[0])?, most(|walk| walk[1])?);
                if across == 0 || down == 0 {
                    return None;
                }
                // A run on one page goes by the walk that binds one. The
                // widest binds it too, so no test tells the two apart — only
                // the time.
                let way = if pages.len() == 1 { &self.one } else { &self.widest };
                let mut bound = whole(&[(0, plan)]);
                let at = (runs_at[index] * 4) as u64;
                bound.push(wgpu::BindGroupEntry { binding: 1, resource: range(plan, at..at + 16) });
                bound.extend(way.planes.entries(of_pages(planes, pages)));
                bound.extend(way.view.entries(of_pages(view, pages)));
                let levels = second.into_iter().flat_map(|second| of_pages(second.plane, pages));
                bound.extend(way.levels.entries(levels));
                let groups = (across, down, run.len() as u32);
                Some(Encoded { pipeline: &way.pipeline, bound, groups })
            })
            .collect();
        encode_on(engine, encoding.encoder(), &dispatches);
        Some(())
    }
}

/// Whether every one of `tiles` is on one of `pages`.
fn on_pages(tiles: &[StrokeTile], pages: &[wgpu::Buffer]) -> Option<()> {
    match tiles.iter().find(|tile| usize::from(tile.at.page) >= pages.len()) {
        Some(tile) => fail(format!(
            "tile ({}, {}) is on page {}; there are {}",
            tile.column,
            tile.row,
            tile.at.page,
            pages.len()
        )),
        None => Some(()),
    }
}

/// The buffers of `pages` among `buffers`, in their order — what a pass
/// binds of them.
fn of_pages<'a>(
    buffers: &'a [wgpu::Buffer],
    pages: &'a [u16],
) -> impl Iterator<Item = &'a wgpu::Buffer> + 'a {
    pages.iter().map(|&page| &buffers[usize::from(page)])
}

/// The textures and tables a pile reads.
fn kept_of<'a>(dabs: &[Dab<'a>], paper: Option<&Paper<'a>>) -> Vec<&'a Kept> {
    let mut kept = Vec::new();
    for dab in dabs {
        match dab.shape {
            Shape::Tip { texture, .. } => kept.push(&texture.kept),
            Shape::Round(profile) => kept.extend([&profile.coverage.0, &profile.pile.0]),
            Shape::Square => {}
        }
        kept.extend(dab.evening.map(|table| &table.0));
    }
    kept.extend(paper.map(|paper| &paper.texture.kept));
    kept
}

/// Places each of `kept` not yet `placed` under `floor`, moving `floor` to
/// it; gives the ones it placed, or nothing where one would go under the
/// plan's start. A floor stopped at 0 does as well: the use's own words,
/// checked next, never fit under it (mutant o02, 11-06).
fn placing<'a>(kept: &[&'a Kept], placed: &mut HashMap<u64, u32>, floor: &mut usize) -> Option<Vec<&'a Kept>> {
    let mut fresh = Vec::new();
    for &kept in kept {
        if !placed.contains_key(&kept.id) {
            *floor = floor.checked_sub(kept.len())?;
            placed.insert(kept.id, *floor as u32);
            fresh.push(kept);
        }
    }
    Some(fresh)
}

fn bytes(words: &[u32]) -> Vec<u8> {
    words.iter().flat_map(|word| word.to_le_bytes()).collect()
}

/// `kept` on the plan `buffer` from its word `at`: its words written there,
/// or a tip's table and picture summed there from its alphas by `summing`
/// (summed.wgsl): along the rows — a workgroup a row, and the picture's
/// words 256 a workgroup past them —, then down the columns, a workgroup a
/// column. Encoded ahead of the pile that reads them.
fn laid(encoding: &mut Encoding, summing: &[wgpu::ComputePipeline; 2], buffer: &wgpu::Buffer, at: u32, kept: &Kept) {
    match &kept.words {
        Words::Written(words) => encoding.puts(buffer, u64::from(at) * 4, &bytes(words)),
        Words::Summed { alphas, side } => {
            let picture = picture_words(*side as usize + 5) as u32;
            let mut tip = bytes(&[at, *side, picture, 0]);
            tip.extend_from_slice(alphas);
            let engine = encoding.engine();
            let tip = engine.filled("summed tip", &tip, wgpu::BufferUsages::STORAGE);
            let [rows, columns] = summing;
            let along = side + 1 + picture.div_ceil(256);
            encode_on(engine, encoding.encoder(), &[
                Encoded { pipeline: rows, bound: whole(&[(0, buffer), (1, &tip)]), groups: (along, 1, 1) },
                Encoded { pipeline: columns, bound: whole(&[(0, buffer), (1, &tip)]), groups: (*side, 1, 1) },
            ]);
        }
    }
}

/// What a pile sends: the plan's head, and its own words from `frame_at`.
struct Plan {
    head: [u32; HEAD_WORDS],
    frame: Vec<u32>,
    /// Where the dabs' records begin, a record a dab in their order.
    records_at: usize,
    /// The workgroups across and down a pile walks on each tile, in their
    /// order (pile.wgsl).
    walks: Vec<[u32; 2]>,
}

impl Plan {
    /// The place of the tile record of the `index`-th of the plan's tiles.
    fn tile_at(&self, index: usize) -> u32 {
        (self.head[0] as usize + index * TILE_WORDS) as u32
    }

    /// The place of the `index`-th dab's record.
    fn record_at(&self, index: usize) -> u32 {
        (self.records_at + index * DAB_WORDS) as u32
    }

    /// Where the words past the plan's own go.
    fn end(&self) -> usize {
        self.head[0] as usize + self.frame.len()
    }
}

/// The plan dab.wgsl reads past the textures and tables, each `placed` on
/// it: the tiles, each tile's list, the records. Every place is a word of
/// the whole plan. A tile `written` is walked where its dabs reach alone
/// ([`walked`]) — and where what the pile before showed ahead was
/// ([`Ahead`]), whether a dab does or not. A `mixed` stroke's dabs move its
/// picture toward their colour as thick as that is (dab.wgsl `dab_moved`):
/// their alpha goes beside it, and none of it into how much they lay.
fn planned(
    (tiles, written): (&[StrokeTile], &Written),
    (dabs, ahead, mixed): (&[Dab], Ahead, bool),
    (paper, second): (Option<&Paper>, Option<&Second>),
    frame_at: usize,
    placed: &HashMap<u64, u32>,
) -> Option<Plan> {
    let at: HashMap<(i32, i32), usize> = tiles
        .iter()
        .enumerate()
        .map(|(index, tile)| ((tile.column, tile.row), index))
        .collect();
    // A dab's tiles are looked for within the stroke's, however far its
    // region runs.
    let columns = tiles.iter().map(|tile| tile.column);
    let rows = tiles.iter().map(|tile| tile.row);
    let (first_column, last_column) = (columns.clone().min().unwrap_or(0), columns.max().unwrap_or(-1));
    let (first_row, last_row) = (rows.clone().min().unwrap_or(0), rows.max().unwrap_or(-1));
    let mut lists = vec![Vec::new(); tiles.len()];
    for (index, dab) in dabs.iter().enumerate() {
        let [left, top, right, bottom] = dab.region;
        if right <= left || bottom <= top {
            continue;
        }
        let down = top.div_euclid(TILE).max(first_row)
            ..=(bottom - 1).div_euclid(TILE).min(last_row);
        for row in down {
            let across = left.div_euclid(TILE).max(first_column)
                ..=(right - 1).div_euclid(TILE).min(last_column);
            for column in across {
                if let Some(&tile) = at.get(&(column, row)) {
                    lists[tile].push(index);
                }
            }
        }
    }
    let paper = match paper {
        None => None,
        Some(paper) if paper.texture.summed => return fail("a summed table as the paper"),
        Some(paper) if !meets_a_paper(paper.mode) => {
            return fail(format!("a paper met by {}, which is no way to", paper.mode));
        }
        Some(paper) => Some((paper, paper_step(paper)?)),
    };
    let mut head = [frame_at as u32, NO_TABLE, 0, 0, 0, 0, NO_TABLE, 0, NO_TABLE, u32::from(mixed)];
    if let Some((paper, step)) = paper {
        let [across, down] = paper.texture.sides;
        let at = placed[&paper.texture.kept.id];
        head[1..6].copy_from_slice(&[at, across, down, step, paper.mode]);
        head[8] = paper.over.map_or(NO_TABLE, sixteen_bit);
    }
    if let Some(second) = second {
        head[6..8].copy_from_slice(&[second.mode, sixteen_bit(second.density)]);
    }
    let listed: usize = lists.iter().map(Vec::len).sum();
    let records_at = frame_at + tiles.len() * TILE_WORDS + listed;
    let mut words = Vec::with_capacity(records_at + dabs.len() * DAB_WORDS - frame_at);
    let mut first = frame_at + tiles.len() * TILE_WORDS;
    let mut walks = Vec::with_capacity(tiles.len());
    for (tile, list) in tiles.iter().zip(&lists) {
        let (column, row) = (tile.column as u32, tile.row as u32);
        let (across, down) = match paper {
            None => (0, 0),
            Some((paper, step)) => {
                let [across, down] = paper.texture.sides;
                (paper_at(tile.column * TILE, step, across), paper_at(tile.row * TILE, step, down))
            }
        };
        let slot = u32::from(tile.at.slot);
        let kept = list.partition_point(|&dab| dab < ahead.kept) as u32;
        let shown = ahead.shown.iter().copied().filter(|region| reaches(tile, region));
        let regions = list.iter().map(|&dab| dabs[dab].region).chain(shown);
        let [x0, y0, x1, y1] = walked(tile, written.contains(&(tile.column, tile.row)), regions);
        walks.push([x1 - x0, y1 - y0]);
        let walk = x0 | y0 << 8 | x1 << 16 | y1 << 24;
        words.extend([column, row, slot, first as u32, list.len() as u32, across, down, walk, kept]);
        first += list.len();
    }
    for list in &lists {
        words.extend(list.iter().map(|&dab| (records_at + dab * DAB_WORDS) as u32));
    }
    for dab in dabs {
        let mut record = record(dab, placed)?;
        if mixed {
            record[7] |= u32::from(dab.colour[3]) << 24;
            record[8] = 65535;
            if !dab.opens {
                record[10] = sixteen_bit(dab.flow * MIXING_SHARE);
            }
        }
        words.extend(record);
    }
    Some(Plan { head, frame: words, records_at, walks })
}

/// Whether `region` has a pixel on `tile`.
fn reaches(tile: &StrokeTile, &[left, top, right, bottom]: &[i32; 4]) -> bool {
    let (x0, y0) = (tile.column * TILE, tile.row * TILE);
    left.max(x0) < right.min(x0 + TILE) && top.max(y0) < bottom.min(y0 + TILE)
}

/// The workgroups a pile walks on `tile` — the first across and down, and
/// the end of each — reached by dabs over `regions`: where they reach on
/// it, a tile `written` ([`Written`]); every one of it, any other.
fn walked(tile: &StrokeTile, written: bool, regions: impl Iterator<Item = [i32; 4]>) -> [u32; 4] {
    let groups = TILE / WALK_GROUP;
    if !written {
        return [0, 0, groups as u32, groups as u32];
    }
    let (x0, y0) = (tile.column * TILE, tile.row * TILE);
    // Each region on the tile, in workgroups: the first it reaches, and
    // past the last.
    let on = |from: i32, to: i32, origin: i32| {
        ((from - origin).max(0) / WALK_GROUP, ((to - origin).min(TILE) + WALK_GROUP - 1) / WALK_GROUP)
    };
    let reach = regions.fold(None, |reach: Option<[i32; 4]>, [left, top, right, bottom]| {
        let ((across, to_right), (down, to_bottom)) = (on(left, right, x0), on(top, bottom, y0));
        Some(match reach {
            None => [across, down, to_right, to_bottom],
            Some([a, d, r, b]) => [a.min(across), d.min(down), r.max(to_right), b.max(to_bottom)],
        })
    });
    reach.map_or([0; 4], |reach| reach.map(|group| group as u32))
}

/// The paper's step, a pixel's worth of it in 1/65536 texel — or nothing,
/// for a scale whose step is no whole part or leaves u32.
fn paper_step(paper: &Paper) -> Option<u32> {
    let step = (65536.0 / paper.scale).round();
    if !(1.0..=f64::from(u32::MAX)).contains(&step) {
        return fail(format!("a paper at a scale of {}", paper.scale));
    }
    Some(step as u32)
}

/// Where the centre of pixel `x` lies on paper of `side` texels that way taken
/// `step` parts of 1/65536 texel a pixel: c(x) = ((2x + 1)·step >> 1)
/// mod side·2^16 — the law dab.wgsl carries on pixel by pixel from here.
fn paper_at(x: i32, step: u32, side: u32) -> u32 {
    let doubled = (2 * i128::from(x) + 1) * i128::from(step);
    doubled.div_euclid(2).rem_euclid(i128::from(side) << 16) as u32
}

/// Half a box `width` texels wide, in 2^-15 texel (dab.wgsl `dab_axis`):
/// no less than 32 — a box of 2^-9 texel smooths nothing a pixel shows,
/// and the kernel drops 32 bits of a narrower one's sum — and no more than
/// 2^29, which keeps the box's ends in i32: a box 2^15 texels wide lays
/// under 1/64 of a level from the app's tips, 256 texels a side at most.
fn box_half(width: f64) -> u32 {
    (width * 16384.0).round().clamp(32.0, f64::from(1u32 << 29)) as u32
}

/// A scale as `per_unit` × 2^point in an integer under [`SCALE_BOUND`],
/// the point as far as it goes.
fn fixed(per_unit: f64) -> (u32, u32) {
    let mut point = 0;
    while point < 31 && (per_unit * f64::from(1u32 << (point + 1))).round() < SCALE_BOUND {
        point += 1;
    }
    ((per_unit * f64::from(1u32 << point)).round() as u32, point)
}

/// `dab`'s record, its textures and tables `placed` on the plan.
fn record(dab: &Dab, placed: &HashMap<u64, u32>) -> Option<[u32; DAB_WORDS]> {
    let table = |table: &Table| placed[&table.0.id];
    let evening = match dab.evening {
        None => NO_TABLE,
        Some(evening) if evening.entries() == EVENING_ENTRIES => table(evening),
        Some(evening) => return fail(format!("an evening of {} entries", evening.entries())),
    };
    let [left, top, right, bottom] = dab.region;
    let [red, green, blue, alpha] = dab.colour.map(u32::from);
    let (threshold, contrast) = match dab.edge {
        Edge::Threshold => (THRESHOLD, 256),
        Edge::Contrast(contrast) => (0, (contrast * 256.0).round() as u32),
    };
    let flags = threshold
        | if dab.erase { ERASE } else { 0 }
        | if dab.edge_held { EDGE_HELD } else { 0 }
        | if dab.second { SECOND } else { 0 }
        | if dab.darkest { DARKEST } else { 0 }
        | if dab.opens { OPENS } else { 0 }
        | if matches!(dab.shape, Shape::Round(_)) { ROUND } else { 0 };
    let mut words = [0u32; DAB_WORDS];
    words[..13].copy_from_slice(&[
        (dab.centre[0] * 256.0).round() as i32 as u32,
        (dab.centre[1] * 256.0).round() as i32 as u32,
        left as u32,
        top as u32,
        right as u32,
        bottom as u32,
        flags,
        red | green << 8 | blue << 16,
        alpha * 257,
        sixteen_bit(dab.opacity),
        sixteen_bit(dab.flow),
        contrast,
        evening,
    ]);
    words[26] = NO_TABLE;
    words[28] = dab.density.map_or(NO_TABLE, sixteen_bit);
    words[33..38].copy_from_slice(&match dab.sweep {
        None => [1, 0, 0, 0, 32768],
        Some(_) if matches!(dab.shape, Shape::Square) => return fail("a square dab swept"),
        Some(sweep) => sweep.words()?,
    });
    // How far from the centre anything is laid, and the major axis's reach.
    let (extent, major) = match dab.shape {
        Shape::Square => return Some(words),
        Shape::Round(profile) => (profile.reach, profile.reach),
        Shape::Tip { radius, .. } => (radius * (1.0 + dab.turn.roundness), radius),
    };
    // 1a 보탬 기하: distances are taken shifted s bits off 1/256 px, s the
    // least that keeps one under 2^15 within the extent.
    let reach8 = (extent * 256.0).ceil() as u32 + 256;
    let shift = (32 - reach8.leading_zeros()).saturating_sub(15);
    let unit = 256.0 / f64::from(1u32 << shift);
    // A round tip lays nothing at its reach; a bitmap's texels reach its
    // radius itself.
    let (major, guard) = match dab.shape {
        Shape::Round(_) => ((major * unit).ceil() as u32, (major * unit).ceil() as u32),
        _ => ((major * unit).round() as u32, (extent * unit).floor() as u32 + 1),
    };
    // The minor axis is held to its reach before the stretch — past it the
    // stretch is past the major anyway; that keeps the product in u32.
    let minor = (f64::from(major) * dab.turn.roundness).ceil() as u32;
    let inverse = (65536.0 / dab.turn.roundness).round() as u32;
    if u64::from(minor) * u64::from(inverse) + 32768 > u64::from(u32::MAX) {
        return fail(format!("a roundness of {} stretches past u32", dab.turn.roundness));
    }
    words[13..20].copy_from_slice(&[
        shift,
        guard,
        (dab.turn.cos * 32768.0).round() as i32 as u32,
        (dab.turn.sin * 32768.0).round() as i32 as u32,
        inverse,
        major,
        minor,
    ]);
    words[38] = dab.sweep.map_or(1, |sweep| sweep.moves(unit, dab.turn.roundness, major));
    if let Shape::Tip { texture, radius, across, down } = dab.shape {
        if major == 0 {
            return fail(format!("a tip of radius {radius} reaches no unit"));
        }
        let boxed = across > 0.0 || down > 0.0;
        if !(across >= 0.0 && down >= 0.0) || boxed != texture.summed {
            let kind = if texture.summed { "summed" } else { "plain" };
            return fail(format!("a box of {across} × {down} texels over a {kind} tip"));
        }
        let [side, tall] = texture.sides;
        if side != tall {
            return fail(format!("a tip of {side} × {tall} texels"));
        }
        words[26] = placed[&texture.kept.id];
        words[27] = side;
        if boxed {
            let [half_across, half_down] = [across, down].map(box_half);
            let area = 4 * u64::from(half_across) * u64::from(half_down);
            words[29..33].copy_from_slice(&[half_across, half_down, area as u32, (area >> 32) as u32]);
        }
    }
    if let Shape::Round(profile) = dab.shape {
        if profile.pile.entries() != profile.coverage.entries() {
            let (coverage, pile) = (profile.coverage.entries(), profile.pile.entries());
            return fail(format!("a round tip of {coverage} entries laid and {pile} piling"));
        }
        let (scale, point) = fixed(profile.scale / unit);
        if point < 15 {
            // A unit of distance over four entries: no tip the app draws,
            // whose tables hold 16 entries a pixel at most and whose unit
            // is 1/32 px or finer to its size of 2000.
            return fail(format!("a tip of {} entries a pixel at shift {shift}", profile.scale));
        }
        let mut inner = (profile.inner * unit).floor() as i32;
        if let Some(ramp) = profile.ramp {
            let reaches = ramp.words(unit, dab.turn.roundness);
            // A circle within the ellipse the ramp leaves whole.
            inner = inner.min(reaches[2] as i32 - 1);
            words[39..42].copy_from_slice(&reaches);
        }
        words[20..26].copy_from_slice(&[
            inner as u32,
            scale,
            point,
            profile.row_length,
            table(profile.coverage),
            table(profile.pile),
        ]);
    }
    Some(words)
}
