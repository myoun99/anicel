//! The row composite — 2단계's executor, round E1 (gpu-canonical-store):
//! a plan of rows, folders and clipping groups, composited on the GPU into
//! output tiles in the blend family's one integer formula. Every route that
//! composites rows — the editing screen, a frame's picture, a panel, an
//! export — is to run this one executor, so what is shown while working and
//! what comes out cannot differ.
//!
//! The plan is the composite tree flattened into steps, bottom to top
//! ([`Step`]); the tree itself stays the app's (composite_tree.dart). E1
//! takes the five node kinds that close per pixel: a row in any pose R1
//! takes (a whole-pixel move being its copy), a folder's buffer, a row over
//! its backdrop (its own mode), a clipping group and its base made opaque —
//! and a colour over a rectangle, the paper and a camera render's ground.
//! A row's colour keys run on its stored pixels, before R1 poses them; its
//! colour matrix — the app's colour effects folded into one — on what R1
//! lays, after (캔버스 베이스, gpu-canonical-store 11-06 07:48). A buffer
//! may close through one too — an adjustment's colour-only chain over its
//! scope.
//! A row or a buffer may carry an effect chain past colour — the blurs the
//! app's chain lays before its final paint (kernels/chain). The executor
//! runs each before it walks the steps, the innermost first, as the app
//! rasters a folder's rows before its chain runs on them
//! (`drawSubtreeAsImage`): a row's over its stored tiles in its own space,
//! before its pose; a buffer's over its rows composited alone on the
//! canvas, put as bytes as the app's raster is. What a chain puts is laid
//! as a row in its place — a buffer's at its close's opacity, mode and
//! matrix, which the app's final paint is (`layerCompositePaint`) — so the
//! walk meets no chain.
//!
//! The pages a pass can bind are few — `max_storage_buffers_per_shader_stage`
//! less the plan and the work buffer, 2 where GLES reports 4 — so a plan is
//! cut into passes, each binding the pages of its run of rows. A copied row
//! whose tiles lie on several pages becomes one step per page: a pixel
//! reads one tile of it, so exactly one of them lays it. Any other pose
//! reads around where a pixel lands, so an output tile's pages are never
//! parted: its row is one step binding every page it reaches or, reaching
//! more than a pass binds, a step for each group of output tiles whose
//! pages a pass does bind. An output tile whose pixels alone reach more
//! reads its row's tiles under it gathered first onto a page of their own,
//! as a row copied whole lays them — their stored bytes, so the gathering
//! changes no value (11-06 — it was the last plan refused: a row its pose
//! shrinks reads many tiles under one output tile, and on a device of two
//! pages a pass their pages are soon more). A pass holds a window of the
//! stack in its registers, [`DEPTH`] levels at most, so a tree nested
//! deeper is cut where it leaves the window. Between passes the stack is
//! kept on the 16-bit scale as it was, so the cuts change no value.
//!
//! A row is sampled only on the output tiles where its pose reads a stored
//! tile of it; on any other it would show nothing, so it is skipped there.
//!
//! A row may be laid under the plan's selection (R28 — a stroke landing on
//! its cel under one): its opacity under the mask's cover, by blend.wgsl's
//! `blend_cover`; a row under none takes 255 by the same multiply. The mask
//! is a plane in the row's own space, read as its pixels are — through its
//! map by R1, in its mode, nothing past the box — so a landing, whose map
//! moves nothing, reads the byte at each pixel, and a posed row on the
//! screen reads its selection in its own artwork, as the app does. A pass
//! is given the rows of the mask its masked steps' maps read over its
//! output tiles, copied into `work` on the GPU and not bound on their own,
//! as the cel pixel verbs are given theirs — so a pass's output tiles span
//! no more tile rows than it takes tiles.
//!
//! A run puts its pixels as output tiles — straight, nothing outside the
//! output's extent, a page a later run can lay as a row — or on a surface
//! Flutter shows, premultiplied, inside a rectangle of it
//! ([`Composite::show`]). The screen is the second with one row: the
//! canvas's composite tiles posed by the camera, at every scale
//! ([`screen`]). The canvas is composited on its own grid first, so a
//! magnified screen shows the canvas's pixels — the result's — and a pan
//! or a zoom runs the screen alone (gpu-canonical-store ④⑤). Screens
//! shown as a stack are the second with a row for each, mixed with the
//! buffers, quadrilaterals and cuts between them in the same walk.

#[cfg(test)]
mod a_step_tests;
pub(crate) mod abi;
mod asked_before;
#[cfg(test)]
mod asked_before_tests;
pub(crate) mod drawn;
#[cfg(test)]
mod drawn_cost;
#[cfg(test)]
mod first_run_cost;
mod step_cost;
#[cfg(test)]
mod drawn_tests;
#[cfg(test)]
mod chained_tests;
pub(crate) mod held;
pub(crate) mod kept;
pub(crate) mod line;
#[cfg(test)]
mod line_tests;
#[cfg(test)]
mod made_of_tests;
mod moved;
#[cfg(test)]
mod moved_tests;
mod parts;
#[cfg(test)]
mod parts_tests;
mod passes;
#[cfg(test)]
mod picture_cost;
pub(crate) mod screen;
pub(crate) mod sheet;
pub(crate) mod shown;
#[cfg(test)]
mod show_cost;
pub(crate) mod spares;
mod still;
#[cfg(test)]
mod spares_tests;
#[cfg(test)]
pub(crate) mod tests;

use std::borrow::Cow;
use std::hash::{DefaultHasher, Hash, Hasher};
use std::ops::Range;
use std::panic::{AssertUnwindSafe, Location, catch_unwind};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex, OnceLock, PoisonError};


use crate::device::{Encoding, Engine, GoesOnAtRest};
use crate::fail;
use crate::kernels::blend::BLEND_WGSL;
use crate::kernels::blend::mode::NORMAL;
use crate::kernels::chain::{Against, Chain, Chained, Op, Stored, laid_as, lays_against, live, tiles_of, with_drawn};
use crate::kernels::effects::blur::TileRect;
use crate::kernels::effects::{KEY_WGSL, MATRIX_WGSL, MATRIX_WORDS};
use crate::kernels::mask::{BYTE_WGSL, Mask};
use crate::kernels::plugin::Pace;
use crate::kernels::pool::{Lying, Stamps};
use crate::kernels::shared::{
    Copied, Encoded, ISQRT_WGSL, LUMA_WGSL, Own, PREMULTIPLY_WGSL, Pages, RESAMPLE_WGSL, ResampleMap, TILE_WGSL,
    ResampleModes, WIDE_WGSL, copied, encode_on, kept_or_made, le_bytes, page_table, pipeline_unzeroed,
    passes_on_the_plan, range, room, runs, storage_format, tiles_a_page, tiles_a_pass, whole,
};
use crate::platform::{self, stores};

use asked_before::AskedBefore;
use held::HeldChains;
use parts::Asked;
pub(crate) use spares::{Lent, Spared, Spares};
use passes::{Next, OnePerOutput, Passes};
use step_cost::CutShort;

/// What a quadrilateral and a cut to one read of an outline, the walk's
/// and the screen's draws' both (outline.wgsl, [`quad_step`]).
pub(crate) const OUTLINE_WGSL: &str = include_str!("outline.wgsl");
const STILL_WGSL: &str = include_str!("still.wgsl");

/// A pass compiled where the executor is made ([`Composite::showing`]),
/// with the cell it is kept in.
type Compiling<'a> = Box<dyn FnOnce() + Send + 'a>;

/// A tile's side in pixels (1a ①).
pub(crate) const TILE: u32 = 128;
/// A tile's pixels — and its words, one RGBA8 pixel to a word.
pub(crate) const TILE_TEXELS: u64 = (TILE * TILE) as u64;
/// A tile's bytes, straight RGBA8 — as the pool stores it and a pass puts
/// it.
pub(crate) const TILE_BYTES: u64 = TILE_TEXELS * 4;
/// The most stack levels a pass holds in its registers. Folders and clips
/// nest deeper by cutting passes where the walk leaves the levels a pass
/// holds; the rest wait in the work buffer. A pass is compiled to hold the
/// levels its plan's passes reach (composite.wgsl's DEPTH), these at most.
pub(crate) const DEPTH: usize = 8;
const STEP_WORDS: usize = 14;
/// The word that names no tile, where a tile's word ([`TileAt::word`])
/// names one.
pub(crate) const NO_TILE: u32 = u32::MAX;
/// A row's matrix place where it runs none (composite.wgsl's NO_MATRIX).
const NO_MATRIX: u32 = u32::MAX;
/// An output with no edge: every pixel of every output tile as it is.
pub(crate) const NO_EDGE: [i32; 4] = [i32::MIN, i32::MIN, i32::MAX, i32::MAX];
/// Whole, on the 16-bit scale of an opacity and a mix.
pub(crate) const WHOLE: u32 = 65535;
/// The plan and the work buffer: the storage buffers a pass binds besides
/// its pages — and its pass's words, a uniform one. A device that binds
/// sixteen pages past them binds them past one fewer as well, so no test
/// here tells a count one short; a device of 19 buffers a stage would
/// compile a pass binding twenty.
const OWN_BUFFERS: u32 = 2;
/// The pages a pass puts its output tiles on (to_tiles.wgsl's `onto_put`):
/// bound past the pages it reads, which leave it room. One — a picture's
/// tiles go to fresh slots, a page's worth at a time (kept.rs), and a
/// run's own out is bound a run at a time; a run whose places reach a
/// second page ends there ([`runs`]).
const ONTO_PAGES: usize = 1;

/// The bit of a slot's number that says its tile is kept folded
/// (stored.wgsl's STORED_FOLDED; `kernels/fold` folds one): the rest of
/// the number is then the granule of the page its words begin at
/// ([`GRANULE_BYTES`]), not its place among tiles as they are. No page of
/// tiles as they are has so many slots (`Pool::sized`).
pub(crate) const FOLDED: u16 = 0x8000;
/// A granule — what a folded tile's place on its page and its size are
/// counted in (stored.wgsl's FOLD_GRANULE) — in bytes.
pub(crate) const GRANULE_BYTES: u64 = 256 * 4;

/// Where a stored tile is: a page of the pool, a slot in it — or, kept
/// folded, a granule of it ([`FOLDED`]).
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub(crate) struct TileAt {
    pub(crate) page: u16,
    pub(crate) slot: u16,
}

impl TileAt {
    /// The one word this tile is named by — `page << 16 | slot` — wherever
    /// a tile set travels as words: from the app over the C ABI
    /// ([`Named::from_words`]) and to a pass in its plan (composite.wgsl).
    pub(crate) fn word(self) -> u32 {
        u32::from(self.page) << 16 | u32::from(self.slot)
    }

    /// The tile `word` names ([`Self::word`]) — none for [`NO_TILE`].
    pub(crate) fn of_word(word: u32) -> Option<Self> {
        (word != NO_TILE).then(|| Self { page: (word >> 16) as u16, slot: word as u16 })
    }

    /// Where on its page the tile's bytes begin, kept as it is — none for
    /// a folded one ([`FOLDED`]), whose words are no tile's bytes.
    ///
    /// ⏳The pool's gather and a picture's placing still spell a slot's
    /// first byte themselves: no book hands them a folded place yet. Theirs
    /// to take from here in the lane whose books do (F-610).
    pub(crate) fn as_it_is(self) -> Option<u64> {
        (self.slot & FOLDED == 0).then(|| u64::from(self.slot) * TILE_BYTES)
    }

    /// Where on its page the tile's words begin, kept folded — none for
    /// one kept as it is.
    pub(crate) fn folded(self) -> Option<u64> {
        (self.slot & FOLDED != 0).then(|| u64::from(self.slot ^ FOLDED) * GRANULE_BYTES)
    }

    /// Fails unless this is a tile's place on one of the pool's `pool`
    /// pages: its page one of them, and what is surely the tile's — its
    /// bytes as it is, a folded one's table — within the page.
    pub(crate) fn stored_on(self, pool: &[wgpu::Buffer]) -> Option<()> {
        let Some(page) = pool.get(usize::from(self.page)) else {
            return fail(format!("page {} of a pool of {}", self.page, pool.len()));
        };
        let ends = match self.folded() {
            Some(first) => first + GRANULE_BYTES,
            None => (u64::from(self.slot) + 1) * TILE_BYTES,
        };
        if ends > page.size() {
            let (slot, page, bytes) = (self.slot, self.page, page.size());
            return fail(format!("slot {slot:#x} past page {page}'s {bytes} bytes"));
        }
        Some(())
    }
}

/// A row's picture on the canvas's tile grid: the tiles of the rectangle
/// whose top-left tile is column `x0`, row `y0`, row by row. `None` is a
/// tile with nothing on it. Its copies share those tiles: what is laid is
/// written to no more, and a walk that adds sets of its own to a plan's
/// copies every one of them.
#[derive(Clone)]
pub(crate) struct TileSet {
    pub(crate) x0: i32,
    pub(crate) y0: i32,
    pub(crate) columns: u32,
    pub(crate) rows: u32,
    pub(crate) tiles: Arc<[Option<TileAt>]>,
}

/// A tile set as the app names it over the C ABI — a plan's tile sets, the
/// cel a verb walks and the row a landing lays alike —: each tile by the
/// slot it was handed out at, whatever it lies as (`pool/folded.rs`).
///
/// 🚨NOTHING IS LAID ON A NAME (F-610, 2026-11-19): the one way from here
/// to a set a pass binds is through where each tile lies
/// ([`Named::lying`]). ↩️Till then the app's words were read to a
/// [`TileSet`] at once, a tile's name and its place being one.
pub(crate) struct Named {
    names: TileSet,
    /// It as last laid, by the pool's books of the number kept with it
    /// ([`Lying::as_of`]), till the books say another: a set is laid at
    /// each run, show and compose of each plan that names it, and a tile
    /// moves once it is at rest.
    laid: Mutex<Option<(u64, TileSet)>>,
}

/// A set the app keeps ([`Named`]) — its row's, while the row's tiles are
/// the ones they were — and names to plan after plan: each holds it.
///
/// 🚨A STEP HANDS OVER WHAT IT CHANGED (card a-stroke-trails-three-times-
/// tvpaints, 관제 2026-12-24: 「바뀌지 않은 행의 타일 목록은 엔진이 들고,
/// 걸음은 바뀐 행만 넘긴다」). ↩️Every plan was handed every row's tiles
/// as words, read them to names and laid each where it lies — a cut of
/// sixty rows, at every step of a stroke.
pub(crate) type KeptSet = Arc<Named>;

impl Named {
    /// The set of `columns` × `rows` tiles whose top-left is column `x0`,
    /// row `y0`, named by `words` row by row — each a tile's
    /// [`TileAt::word`], or [`NO_TILE`].
    pub(crate) fn from_words(x0: i32, y0: i32, columns: u32, rows: u32, words: &[u32]) -> Self {
        let tiles = words.iter().copied().map(TileAt::of_word).collect();
        Self { names: TileSet { x0, y0, columns, rows, tiles }, laid: Mutex::default() }
    }

    /// The set a pass is laid on: each tile where it lies by `lying` — it
    /// as last laid, where the books say the number that was laid by.
    pub(crate) fn lying(&self, lying: &Lying) -> TileSet {
        let mut last = self.laid.lock().unwrap_or_else(PoisonError::into_inner);
        match &*last {
            Some((as_of, laid)) if *as_of == lying.as_of() => laid.clone(),
            _ => {
                let laid = Self::laid(&self.names, lying);
                *last = Some((lying.as_of(), laid.clone()));
                laid
            }
        }
    }

    /// [`Self::lying`] of `names` — a set whose tiles are each named by
    /// the slot it is held in, as a kept picture holds its own (kept.rs).
    pub(crate) fn laid(names: &TileSet, lying: &Lying) -> TileSet {
        let tiles = names.tiles.iter().map(|tile| tile.map(|at| lying.of(at))).collect();
        TileSet { tiles, ..*names }
    }
}

impl TileSet {
    /// The tiles a box `size` across and down from `at` meets, row after
    /// row, `per_page` to a page from page `first_page` on: a stamp's
    /// (dab/stamp.rs).
    pub(crate) fn paged(at: (i32, i32), size: (u32, u32), first_page: u16, per_page: usize) -> Option<Self> {
        let mut set = Self::unplaced(at, size)?;
        let tiles: Option<Arc<[Option<TileAt>]>> = (0..set.tiles.len())
            .map(|tile| {
                let page = u16::try_from(tile / per_page).ok()?.checked_add(first_page)?;
                let slot = u16::try_from(tile % per_page).ok()?;
                Some(Some(TileAt { page, slot }))
            })
            .collect();
        let Some(tiles) = tiles else {
            return fail("a box's pages are past what a plan names");
        };
        set.tiles = tiles;
        Some(set)
    }

    /// The grid of the tiles a box `size` across and down from `at` meets,
    /// none of them placed yet: a kept picture's, whose tiles the pool it
    /// is kept in places ([`TileSet::place`]; kept.rs).
    pub(crate) fn unplaced(at: (i32, i32), size: (u32, u32)) -> Option<Self> {
        let side = i64::from(TILE);
        let (left, top) = (i64::from(at.0), i64::from(at.1));
        let (width, height) = (i64::from(size.0), i64::from(size.1));
        // In tiles, ends excluded; an empty box meets none.
        let (x0, y0) = (left.div_euclid(side), top.div_euclid(side));
        let x1 = if width == 0 { x0 } else { (left + width - 1).div_euclid(side) + 1 };
        let y1 = if height == 0 { y0 } else { (top + height - 1).div_euclid(side) + 1 };
        let (Ok(x0), Ok(y0), Ok(columns), Ok(rows)) = (
            i32::try_from(x0),
            i32::try_from(y0),
            u32::try_from(x1 - x0),
            u32::try_from(y1 - y0),
        ) else {
            return fail("a box lies past the canvas's grid");
        };
        let count = columns as usize * rows as usize;
        Some(Self { x0, y0, columns, rows, tiles: vec![None; count].into() })
    }

    /// Every tile of the grid, placed or not, row after row, each row's
    /// from the left.
    fn grid(&self) -> Vec<(i32, i32)> {
        let (columns, rows) = (self.columns as i32, self.rows as i32);
        (self.y0..self.y0 + rows)
            .flat_map(|row| (self.x0..self.x0 + columns).map(move |column| (column, row)))
            .collect()
    }

    /// The grid's tile `tile` placed at `at`. Nothing for a
    /// tile past the grid.
    fn place(&mut self, tile: (i32, i32), at: TileAt) {
        if let Some(index) = self.index_of(tile) {
            Arc::make_mut(&mut self.tiles)[index] = Some(at);
        }
    }

    /// The grid's tile `tile` placed nowhere again. Nothing for
    /// a tile past the grid.
    fn unplace(&mut self, tile: (i32, i32)) {
        if let Some(index) = self.index_of(tile) {
            Arc::make_mut(&mut self.tiles)[index] = None;
        }
    }

    fn at(&self, column: i32, row: i32) -> Option<TileAt> {
        self.tiles[self.index_of((column, row))?]
    }

    /// Where in `tiles` the grid's tile at `column`, `row` is — none past
    /// the grid.
    fn index_of(&self, (column, row): (i32, i32)) -> Option<usize> {
        let (c, r) = (column - self.x0, row - self.y0);
        if c < 0 || r < 0 || c as u32 >= self.columns || r as u32 >= self.rows {
            return None;
        }
        Some((r as u32 * self.columns + c as u32) as usize)
    }

    /// The tiles of the set under the pixels `[left, top, right, bottom)`,
    /// or all of them for `None`, each at its column and row, row after row.
    fn placed_under(
        &self,
        pixels: Option<[i64; 4]>,
    ) -> impl Iterator<Item = ((i32, i32), TileAt)> + '_ {
        let grid = TileRect { x0: self.x0, y0: self.y0, columns: self.columns, rows: self.rows };
        let [left, top, right, bottom] = tiles_under(grid, pixels);
        (top..bottom)
            .flat_map(move |row| (left..right).map(move |column| (column as i32, row as i32)))
            .filter_map(|(column, row)| Some(((column, row), self.at(column, row)?)))
    }

    /// `placed_under`'s tiles a row of the set posed by `map` reads for the
    /// output tile at `column`, `row` — all of them where `map` lands no
    /// rectangle there ([`ResampleMap::reads`]): what the walk lays a row
    /// from ([`lay`]), and what a kept picture is made of
    /// ([`Plan::lays_on`]).
    fn read_for(
        &self,
        map: ResampleMap,
        (column, row): (i32, i32),
    ) -> impl Iterator<Item = ((i32, i32), TileAt)> + '_ {
        let side = i64::from(TILE);
        let (x0, y0) = (i64::from(column) * side, i64::from(row) * side);
        self.placed_under(map.reads(x0, y0, x0 + side, y0 + side))
    }
}

/// The tiles of the grid `grid` under the pixels `[left, top, right,
/// bottom)`, or all of them for `None` — [left, top, right, bottom) in
/// tiles, ends excluded, none where an end is not past its start: the tiles
/// a row of the grid is laid from ([`TileSet::read_for`]), and whether
/// what a chain put over the grid is laid on a tile at all
/// ([`Telling::put`]).
fn tiles_under(grid: TileRect, pixels: Option<[i64; 4]>) -> [i64; 4] {
    let side = i64::from(TILE);
    let first = (i64::from(grid.x0), i64::from(grid.y0));
    let end = (first.0 + i64::from(grid.columns), first.1 + i64::from(grid.rows));
    match pixels {
        None => [first.0, first.1, end.0, end.1],
        Some([l, t, r, b]) => [
            l.div_euclid(side).max(first.0),
            t.div_euclid(side).max(first.1),
            (r.saturating_sub(1).div_euclid(side) + 1).min(end.0),
            (b.saturating_sub(1).div_euclid(side) + 1).min(end.1),
        ],
    }
}

/// The tile set of `tiles` — row after row, each row's from the left — at
/// slot after slot of `page`.
fn placed_on(page: u16, tiles: &[(i32, i32)]) -> TileSet {
    let x0 = tiles.iter().map(|&(column, _)| column).min().unwrap_or(0);
    let x1 = tiles.iter().map(|&(column, _)| column).max().unwrap_or(x0 - 1);
    let y0 = tiles.first().map_or(0, |&(_, row)| row);
    let y1 = tiles.last().map_or(y0 - 1, |&(_, row)| row);
    let (columns, rows) = ((x1 - x0 + 1) as u32, (y1 - y0 + 1) as u32);
    let mut placed = vec![None; columns as usize * rows as usize];
    for (slot, &(column, row)) in tiles.iter().enumerate() {
        let at = (row - y0) as usize * columns as usize + (column - x0) as usize;
        placed[at] = Some(TileAt {
            page,
            slot: slot as u16,
        });
    }
    TileSet {
        x0,
        y0,
        columns,
        rows,
        tiles: placed.into(),
    }
}

/// A row's colour keys: its runs, `KeyRun::words` each, in the chain's
/// order. They are walked on the row's stored pixels before R1 poses them,
/// as the app keys a cel before it is placed (캔버스 베이스,
/// gpu-canonical-store 11-05 18:24), every run against the pixel's stored
/// alpha.
#[derive(Clone)]
pub(crate) struct KeyChain {
    pub(crate) runs: Vec<Vec<u32>>,
}

/// What a copy is laid through ([`Composite::copied_through`]): a key
/// chain, a colour matrix, either or both.
#[derive(Clone, Copy, Default)]
pub(crate) struct Through<'a> {
    pub(crate) keys: Option<&'a KeyChain>,
    pub(crate) matrix: Option<&'a [u32; MATRIX_WORDS]>,
}

/// One step of a plan, bottom to top. An opacity is on the 16-bit scale
/// (65535 is whole); a mode is blend.wgsl's id, the eraser's and plus
/// among them.
#[derive(Clone, Copy, Debug)]
pub(crate) enum Step {
    /// Tile set `set`, keyed by chain `keys` if any or run through effect
    /// chain `chain` if any, posed by `map` — canvas pixel to the row's
    /// own —, through colour matrix `matrix` if any, laid at `opacity` in
    /// `mode`, under the plan's mask where `masked`. Keys and an effect
    /// chain are not both named: the chain's key runs are its ops.
    Row {
        set: usize,
        keys: Option<usize>,
        chain: Option<usize>,
        map: ResampleMap,
        matrix: Option<usize>,
        opacity: u32,
        mode: u32,
        masked: bool,
    },
    /// Opens a transparent buffer: a folder's, a clip's base or its scope.
    Open,
    /// Opens a buffer holding the one under it with its alpha made whole —
    /// a clip's scope whose rows blend with the base (CompositeOpaque).
    OpenOpaque,
    /// Opens a buffer holding the one under it as it is: a passing folder's
    /// ([`Step::CloseMixed`]), whose rows blend with what lies below it.
    OpenCopy,
    /// Closes a buffer onto the one under it at `opacity` in `mode`,
    /// through colour matrix `matrix` if any: an adjustment's scope, its
    /// mix folded into the matrix (`resolveAdjustmentScopePass`). The
    /// matrix runs on bytes, so the buffer is rounded to them first, as a
    /// stored pixel is — as the app's scope is, drawn to its layer's
    /// bytes before the filter runs. Through effect chain `chain` before
    /// the matrix, if one is named: a folder's or an adjustment's — its
    /// mix the chain's last op ([`Op::Mix`]) —, on a buffer opened on
    /// nothing ([`Step::Open`]).
    Close {
        opacity: u32,
        mode: u32,
        matrix: Option<usize>,
        chain: Option<usize>,
    },
    /// Closes a clip's scope onto its base by the base's alpha (srcATop).
    CloseAtop,
    /// Closes a matte's picture onto the buffer it cuts: that buffer stays,
    /// its alpha at each pixel thinned to the matte's own — or, with
    /// `luminance`, to how bright the matte is there, as bright as it is
    /// strong —, or, `inverted`, to what that leaves of whole (a track
    /// matte, fx-masks-and-mattes-Q1 · Q4, 유저 2026-12-19). What the matte
    /// draws goes nowhere else.
    CloseMatte { luminance: bool, inverted: bool },
    /// Closes a buffer in place of the one under it at `share` of 65535:
    /// what is left is (1 − share) of that and `share` of what closes —
    /// a folder that passes its rows through, at less than its whole
    /// strength. Its rows are laid over what lies below ([`Step::OpenCopy`]),
    /// each by its own blend, and the two are mixed: PDF 32000's non-isolated
    /// group in Normal, Photoshop's and Clip Studio's pass-through.
    CloseMixed { share: u32 },
    /// Closes a buffer opened on nothing ([`Step::Open`]) as the row it is
    /// the picture of: its steps, laid in the row's own space, drawn alone
    /// over the tiles `over` names there, and laid as that row is — posed
    /// by `map`, canvas pixel to the row's own, through colour matrix
    /// `matrix` if any, at `opacity` in `mode`. What a hand holds over a
    /// row (a lifted selection, a text being set) is drawn so: in the
    /// row's own pixels before its chain, as the canvas's walk draws it,
    /// and as it lies there once it lands (flip lane ⓐ-2). The walk makes
    /// a buffer of it and lays that — or, for a row that moves nothing,
    /// closes it where it is ([`Step::CloseInPlace`]).
    CloseRow {
        over: Over,
        map: ResampleMap,
        matrix: Option<usize>,
        opacity: u32,
        mode: u32,
    },
    /// [`Step::CloseRow`] over tiles of its own, for a row that stands
    /// where the canvas does ([`ResampleMap::stays`]), as the walk closes
    /// it ([`Composite::chained`]): where it is, in the walk it was opened
    /// in — the buffer on top rounded to the bytes a stored pixel holds,
    /// as its picture composited alone is, then laid onto the one under it
    /// through colour matrix `matrix` if any, at `opacity` in `mode`, on
    /// the output tiles `over` holds and on no other.
    ///
    /// 🚨NO BUFFER OF ITS OWN, AND NO WALK OF ITS OWN — 🗣️유저 2026-11-20
    /// 23:20 (the memo of a-transform-drag-over-folder-rows-draws-a-frame-
    /// in-a-third-of-a-second-Q1): 「들고있는게 너무 비효율적인거같은데.
    /// 첫프레임이멈추는걸 고치려면 이게아니라 근본적으로 안무겁게 작동하게
    /// 하는게 맞지않을까?」 ↩️Till then every row a hand held something
    /// over was composited alone into a spare first — a walk, a buffer and
    /// a submit each — and laid from it as a row is: 🔬a box over 29 rows
    /// of S5_BA cut 352 made 24 buffers, 360 MiB, at its first compose and
    /// submitted 25 times a compose for as long as it was dragged (the
    /// main PC, no window, 2026-11-21, master d865c4ded).
    ///
    /// The same bytes: a stored pixel is what that walk alone rounded its
    /// buffer to (composite.wgsl's last `put`), and a row that moves
    /// nothing lays that word as it is, where it holds a tile.
    ///
    /// ⚠️A row in a pose, or through a chain, keeps its buffer
    /// ([`Step::CloseRow`]): R1 reads around where a pixel lands, and a
    /// chain runs on a picture whole.
    CloseInPlace {
        over: TileRect,
        matrix: Option<usize>,
        opacity: u32,
        mode: u32,
    },
    /// Lays `colour` — straight RGBA8, A<<24|B<<16|G<<8|R, its alpha its
    /// strength — over the canvas pixels `rect`, [left, top, right,
    /// bottom), in normal, as a row of that colour there lays it: the paper
    /// under a cut's rows and a camera render's ground under them, each the
    /// bottom row of the root (`onUnderlay`) that a blend there reads
    /// (gpu-canonical-store 11-05 19:53 ⑦: the solid row's step, made for
    /// the bridge round).
    Solid { colour: u32, rect: [i32; 4] },
    /// The range a fill held down will cover, as the canvas marks it
    /// (fill_range_mark.dart, I-160-Q1 a): a checker of cells of 8 of the
    /// row's pixels, white where column + row is even and black where odd,
    /// each at half alpha, laid in normal under the plan's mask — the
    /// range, in the row's own space, `map` taking canvas pixels there as
    /// the row's does. Right after the row, so the rows above it hide it.
    /// `shift`, Q.16 of the row's pixels, pushes the cells the way the
    /// press moved (F-568-Q1 a). Past the mask's box the range is whole over
    /// `past`, [left, top, right, bottom) of the row's pixels — nothing
    /// where that holds none: what a fill nothing closes covers of a
    /// pasteboard past what is drawn on it, with no byte a pixel of it
    /// (F-747).
    Mark { map: ResampleMap, shift: [i32; 2], past: [i32; 4] },
    /// Lays `paint` over the convex quadrilateral `outline` of the plan's
    /// own pixels — a show's, its target's texels — in normal, at the
    /// coverage the outline leaves each pixel, as a row is laid at its
    /// cover: a cut's ground on a screen two cuts are shown on, and the
    /// checker of a plane that shows nothing.
    ///
    /// 🗣️유저 (card a-cut-change-remounts-every-timeline-row-Q2): 「한 화면에
    /// 섞어 그린다(근본)」 — inside a cut's O.L both cuts are mixed into one
    /// screen, each from its one kept picture, as an export shows each
    /// cut's picture and mixes them (export/lay.wgsl). ↩️Each cut was
    /// shown on a texture of its own, a panel's size: 🔬198 MB at 4608 ×
    /// 3584, opened as the playhead came into the O.L and freed as it left
    /// (the Surface).
    Quad { paint: Paint, outline: Outline },
    /// Cuts the buffer on top to the convex quadrilateral `outline`: each
    /// of its pixels at the coverage the outline leaves it, as a clip path
    /// cuts a layer — a cut's picture inside its box on a screen two cuts
    /// are shown on ([`Step::Quad`]).
    Within { outline: Outline },
    /// Lays what other steps of a plan laid once, on nothing, and left on
    /// the 16-bit scale ([`Target::Still`]): the tiles of set `set`, each
    /// two words a pixel (still.wgsl), where they lie, whole and in normal
    /// — what stands still of a picture while a part of it moves
    /// (still.rs, which alone lays it).
    Still { set: usize },
}

/// What a quadrilateral lays ([`Step::Quad`]): a colour — straight RGBA8,
/// A<<24|B<<16|G<<8|R, its alpha its strength, as a solid's — or a checker
/// of two: `dark` where the cell a pixel's centre falls in has an odd
/// column + row, `light` where even, its cells `cell` a side and their grid
/// through `origin`, both on Q.8 (1/256 of a pixel). The app shows a plane
/// that shows nothing by such a checker (paper_background.dart
/// `paintAbsentPlane`: cells of 8 logical pixels from the box's corner,
/// white, and 0xFFCCCCCC where row + column is odd).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum Paint {
    Colour(u32),
    Checker {
        light: u32,
        dark: u32,
        cell: i32,
        origin: [i32; 2],
    },
}

impl Paint {
    /// Its words where a quadrilateral's step keeps them
    /// (outline.wgsl's quad_colour): light, dark, the cell and the
    /// origin's two — a colour a checker of no cell.
    fn words(self) -> [u32; 5] {
        match self {
            Paint::Colour(colour) => [colour, colour, 0, 0, 0],
            Paint::Checker { light, dark, cell, origin: [x, y] } => {
                [light, dark, cell as u32, x as u32, y as u32]
            }
        }
    }
}

/// The step's words of a quadrilateral laying `paint` — a cut to one where
/// none — over `outline`, whose words start at `at` (outline.wgsl's
/// quad_colour and outline_cover): the kind, the paint's words, where the
/// outline is, and what its cover is turned over by — nothing, or all of a
/// byte where it is all but the outline ([`Outline::all_but`]). The walk's
/// plan and the screen's draws lay them alike.
pub(crate) fn quad_step(paint: Option<Paint>, outline: &Outline, at: u32) -> [u32; STEP_WORDS] {
    let turned = if outline.all_but { 255 } else { 0 };
    let Some(paint) = paint else {
        return [9, 0, 0, 0, 0, 0, at, turned, 0, 0, 0, 0, 0, 0];
    };
    let [light, dark, cell, x, y] = paint.words();
    [8, light, dark, cell, x, y, at, turned, 0, 0, 0, 0, 0, 0]
}

/// A convex quadrilateral of a plan's pixels: its four corners in order,
/// either way round, on Q.8 (1/256 of a pixel), none past [`Outline::REACH`]
/// — made by [`Outline::new`] alone, which refuses one that is not convex.
///
/// What it covers of a pixel is the least of what its four edges do, each
/// clamp(½ + d, 0, 1) of the distance d, in pixels, of the pixel's centre
/// inside the edge's line, as a byte (outline.wgsl's outline_cover) — an
/// edge function's anti-aliasing: an upright box of whole pixels covers its
/// pixels whole and none past them, as a solid's rect does. Two corners in
/// one place make no edge, and a quadrilateral of no area covers nothing.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) struct Outline {
    corners: [[i32; 2]; 4],
    /// Whether it is all but the quadrilateral ([`Self::all_but`]).
    all_but: bool,
    /// A test's: no pixel told covered whole ([`Outline::inner`]), every
    /// one summed — what the kernel lays without it.
    #[cfg(test)]
    summed_everywhere: bool,
}

/// The words an outline is read by (outline.wgsl's outline_cover): the
/// pixels it may cover, [left, top, right, bottom), then each edge's
/// anchor on Q.8 and its unit normal into the shape on Q.30, then the
/// pixels it covers whole ([`Outline::inner`]).
const OUTLINE_WORDS: usize = 4 + 4 * 4 + 4;

/// Where an outline's words name the pixels it covers whole.
const OUTLINE_INNER: usize = 4 + 4 * 4;

/// Half a pixel of an edge's sum, on Q.38 (composite.wgsl's
/// OUTLINE_HALF): a pixel's centre so far inside every edge is covered
/// whole.
const OUTLINE_HALF: i64 = 1 << 37;

/// A unit normal's whole on Q.30: a distance comes out on Q.38, a Q.8
/// offset times it — exact to 2^-23 of a pixel 2^23 pixels from its anchor.
const NORMAL_ONE: f64 = (1u32 << 30) as f64;

impl Outline {
    /// How far a corner lies from the origin at most, on Q.8: 2^22 pixels.
    /// A pixel's offset from it stays an i32 on Q.8 (composite.wgsl).
    pub(crate) const REACH: u32 = 1 << 30;

    /// The quadrilateral of `corners`, in order, either way round, on Q.8.
    /// None where a corner lies past [`Self::REACH`] or it is not convex,
    /// saying so.
    pub(crate) fn new(corners: [[i32; 2]; 4]) -> Option<Self> {
        if let Some(far) = corners.iter().flatten().find(|q| q.unsigned_abs() > Self::REACH) {
            return fail(format!("a quadrilateral's corner at {far}/256 px lies past 2^22 px"));
        }
        let outline = Self {
            corners,
            all_but: false,
            #[cfg(test)]
            summed_everywhere: false,
        };
        let turns: Vec<i128> = (0..4).map(|k| cross(outline.edge(k), outline.edge(k + 1))).collect();
        if turns.iter().any(|&turn| turn > 0) && turns.iter().any(|&turn| turn < 0) {
            return fail(format!("the quadrilateral {corners:?} is not convex"));
        }
        Some(outline)
    }

    /// All of the plan but the quadrilateral: of each pixel, what that
    /// leaves.
    pub(crate) fn all_but(self) -> Self {
        Self { all_but: true, ..self }
    }

    /// Edge `k` (of four, round again past the last): corner `k` to the
    /// next, on Q.8.
    fn edge(&self, k: usize) -> [i64; 2] {
        let [ax, ay] = self.corners[k % 4];
        let [bx, by] = self.corners[(k + 1) % 4];
        [i64::from(bx) - i64::from(ax), i64::from(by) - i64::from(ay)]
    }

    /// Twice its area, signed by which way round its corners go.
    fn area(&self) -> i128 {
        (0..4)
            .map(|k| {
                let [ax, ay] = self.corners[k].map(i128::from);
                let [bx, by] = self.corners[(k + 1) % 4].map(i128::from);
                ax * by - bx * ay
            })
            .sum()
    }

    /// Edge `k`'s unit normal into the shape — none for an edge of no
    /// length.
    fn normal(&self, k: usize) -> Option<[f64; 2]> {
        let [ex, ey] = self.edge(k).map(|q| q as f64);
        let length = (ex * ex + ey * ey).sqrt();
        let inward = self.area().signum() as f64;
        (length > 0.0).then(|| [-ey * inward / length, ex * inward / length])
    }

    /// The pixels it may cover, [left, top, right, bottom): all a plan has
    /// where it is all but its quadrilateral.
    fn reach(&self) -> [i32; 4] {
        if self.all_but {
            let far = (Self::REACH / 256) as i32;
            return [-far, -far, far, far];
        }
        self.shape_reach()
    }

    /// The pixels its quadrilateral may cover, [left, top, right, bottom):
    /// round the shape grown by half a pixel — where every edge's line moved
    /// half a pixel out meets the next, its corners' mitres too —, a pixel
    /// more each way for the normals' rounding. None where it has no area.
    fn shape_reach(&self) -> [i32; 4] {
        if self.area() == 0 {
            return [0; 4];
        }
        // Each edge of length: its first corner in pixels, and its normal.
        let lines: Vec<([f64; 2], [f64; 2])> = (0..4)
            .filter_map(|k| Some((self.corners[k].map(|q| f64::from(q) / 256.0), self.normal(k)?)))
            .collect();
        let [mut left, mut top, mut right, mut bottom] = [f64::MAX, f64::MAX, f64::MIN, f64::MIN];
        for (k, &([ax, ay], [nx, ny])) in lines.iter().enumerate() {
            let ([bx, by], [mx, my]) = lines[(k + 1) % lines.len()];
            let det = nx * my - ny * mx;
            // Edges along one line: their corner is no corner of the shape.
            if det.abs() < 1e-12 {
                continue;
            }
            let (c, d) = (nx * ax + ny * ay - 0.5, mx * bx + my * by - 0.5);
            let (x, y) = ((c * my - d * ny) / det, (nx * d - mx * c) / det);
            [left, top, right, bottom] = [left.min(x), top.min(y), right.max(x), bottom.max(y)];
        }
        // `as` holds a far mitre at an i32's ends.
        [left.floor() as i32 - 1, top.floor() as i32 - 1, right.ceil() as i32 + 1, bottom.ceil() as i32 + 1]
    }

    /// Its words ([`OUTLINE_WORDS`]). An edge of no length is one every
    /// pixel lies inside, and every edge of a quadrilateral of no area one
    /// none does: a line [`Self::REACH`] off, past every pixel a plan has.
    fn words(&self) -> [u32; OUTLINE_WORDS] {
        let (reach, one) = (Self::REACH as i32, NORMAL_ONE as i32);
        let area = self.area();
        let mut words = [0u32; OUTLINE_WORDS];
        words[..4].copy_from_slice(&self.shape_reach().map(|edge| edge as u32));
        for k in 0..4 {
            let [ax, ay] = self.corners[k];
            let edge = match (area, self.normal(k)) {
                (0, _) => [reach, 0, one, 0],
                (_, None) => [-reach, 0, one, 0],
                (_, Some(normal)) => {
                    let [nx, ny] = normal.map(|along| (along * NORMAL_ONE).round() as i32);
                    [ax, ay, nx, ny]
                }
            };
            words[4 + k * 4..8 + k * 4].copy_from_slice(&edge.map(|word| word as u32));
        }
        let inner = self.inner(&words).map(|edge| edge as u32);
        words[OUTLINE_INNER..].copy_from_slice(&inner);
        words
    }

    /// The pixels it covers whole, [left, top, right, bottom) — a box every
    /// pixel of which lies half a pixel or more inside each edge of
    /// `words`, by the kernel's own sums ([`edge_sum`]): the largest about
    /// its corners' middle scaled from their box that holds so at its four
    /// corners, which, the sums being linear and the box convex, holds it
    /// everywhere. None, [0; 4], where no such box holds a pixel.
    ///
    /// 🔬WHAT IT BUYS (card playback-over-green-frames-is-slow-on-the-tab,
    /// 2026-12-13): the kernel reads a pixel in it as covered whole and
    /// sums no edge there — each sum two products of 64 bits made of 32,
    /// as a tablet's GPU has no wider integer. On the Galaxy Tab S9 (an
    /// engine test binary over adb, a painted 4K canvas onto 3090 × 2041
    /// at × 1, one page): a playback's stack of a unit, its stage's apron
    /// cut to the board and to the frame, and its picture cut to the shot
    /// 39.6 → 29.3 ms; its four outlines' share 14.8 → 4.8 ms. No byte
    /// changes: what the kernel laid there was 255 by the same sums.
    fn inner(&self, words: &[u32; OUTLINE_WORDS]) -> [i32; 4] {
        #[cfg(test)]
        if self.summed_everywhere {
            return [0; 4];
        }
        let xs = self.corners.map(|[x, _]| f64::from(x) / 256.0);
        let ys = self.corners.map(|[_, y]| f64::from(y) / 256.0);
        let least = |of: [f64; 4]| of.into_iter().fold(f64::MAX, f64::min);
        let most = |of: [f64; 4]| of.into_iter().fold(f64::MIN, f64::max);
        let middle = [xs.iter().sum::<f64>() / 4.0, ys.iter().sum::<f64>() / 4.0];
        let half = [(most(xs) - least(xs)) / 2.0, (most(ys) - least(ys)) / 2.0];
        let scaled = |by: f64| {
            let from = |axis: usize| middle[axis] - half[axis] * by;
            let to = |axis: usize| middle[axis] + half[axis] * by;
            [from(0).ceil(), from(1).ceil(), to(0).floor(), to(1).floor()].map(|edge| edge as i32)
        };
        let inside = |x: i32, y: i32| {
            words[4..OUTLINE_INNER].chunks(4).all(|edge| edge_sum(edge, x, y) >= OUTLINE_HALF)
        };
        let whole = |[left, top, right, bottom]: [i32; 4]| {
            let (last_x, last_y) = (right - 1, bottom - 1);
            left < right
                && top < bottom
                && [(left, top), (last_x, top), (last_x, last_y), (left, last_y)]
                    .into_iter()
                    .all(|(x, y)| inside(x, y))
        };
        if whole(scaled(1.0)) {
            return scaled(1.0);
        }
        // The largest that holds: a box scaled less lies within one scaled
        // more, so whether it holds falls once along the scale.
        let (mut holds, mut fails) = (0.0, 1.0);
        for _ in 0..16 {
            let by = (holds + fails) / 2.0;
            if whole(scaled(by)) {
                holds = by;
            } else {
                fails = by;
            }
        }
        if whole(scaled(holds)) { scaled(holds) } else { [0; 4] }
    }

    /// It, every pixel summed by its edges: what the kernel lays of it
    /// telling none covered whole ([`Outline::inner`]).
    #[cfg(test)]
    pub(crate) fn summed_everywhere(self) -> Self {
        Self { summed_everywhere: true, ..self }
    }

    /// The pixels it covers whole, as its words tell the kernel.
    #[cfg(test)]
    pub(crate) fn covered_whole(&self) -> [i32; 4] {
        let words = self.words();
        [0, 1, 2, 3].map(|at| words[OUTLINE_INNER + at] as i32)
    }
}

/// Pixel (x, y)'s centre inside the edge of `edge` — its anchor on Q.8 and
/// its unit normal on Q.30 ([`Outline::words`]) — on Q.38, as the kernel
/// sums it (outline.wgsl's outline_cover): the offset on 32 bits as it
/// wraps there, each product on 64.
pub(crate) fn edge_sum(edge: &[u32], x: i32, y: i32) -> i64 {
    let [ax, ay, nx, ny] = [0, 1, 2, 3].map(|at| edge[at] as i32);
    let centre = [x.wrapping_mul(256).wrapping_add(128), y.wrapping_mul(256).wrapping_add(128)];
    let apart = [centre[0].wrapping_sub(ax), centre[1].wrapping_sub(ay)];
    i64::from(nx) * i64::from(apart[0]) + i64::from(ny) * i64::from(apart[1])
}

/// The cross product of two vectors on Q.8.
fn cross([ax, ay]: [i64; 2], [bx, by]: [i64; 2]) -> i128 {
    i128::from(ax) * i128::from(by) - i128::from(ay) * i128::from(bx)
}

/// What a step does to the buffers open: opens one over the one on top,
/// closes the one on top onto the one under it, or draws into it.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
enum Nesting {
    Opens,
    Closes,
    Draws,
}

impl Step {
    /// What the step does to the buffers open — the one place a step is
    /// told as opening or closing one, where six walks each told it.
    fn nesting(&self) -> Nesting {
        match self {
            Step::Open | Step::OpenOpaque | Step::OpenCopy => Nesting::Opens,
            Step::Close { .. }
            | Step::CloseAtop
            | Step::CloseMatte { .. }
            | Step::CloseMixed { .. }
            | Step::CloseRow { .. }
            | Step::CloseInPlace { .. } => Nesting::Closes,
            Step::Row { .. }
            | Step::Solid { .. }
            | Step::Mark { .. }
            | Step::Quad { .. }
            | Step::Within { .. }
            | Step::Still { .. } => Nesting::Draws,
        }
    }
}

/// What a buffer closed as a row ([`Step::CloseRow`]) is drawn over, in the
/// row's space: tiles of its own — those of them its output reads through
/// the row's pose —, or effect chain `Chain`'s, whose rectangle it runs on
/// whole as a row's chain runs on its picture.
#[derive(Clone, Copy, Debug)]
pub(crate) enum Over {
    Tiles(TileRect),
    Chain(usize),
}

/// What one pass may take: pages to bind, output tiles — as many as the
/// work buffer, stack and all, fits in one binding — and stack levels to
/// hold, 2 (a buffer and the one it closes onto) to [`DEPTH`]. And the
/// tiles a step run first is run over at once, no more than a page holds,
/// those all such steps may hold together, and those they are to hold where
/// it costs next to nothing ([`parts::within`]).
#[derive(Clone, Copy, Debug)]
pub(crate) struct Budget {
    pub(crate) pages: usize,
    pub(crate) tiles: usize,
    pub(crate) levels: usize,
    pub(crate) chained: usize,
    pub(crate) together: u64,
    pub(crate) light: u64,
    /// What is used of the device's memory and what may be, in place of
    /// what the OS says of it — none, and it is the OS's: a test's.
    pub(crate) memory_instead: Option<fn(&Engine) -> platform::VideoMemory>,
    /// The pass that lays it, made already or the full one, a plan's own
    /// neither asked for nor waited for: how a pass is timed (step_cost.rs).
    pub(crate) by: Option<Compiled>,
}

impl Budget {
    /// It for what is run while `tiles` are kept beside it.
    fn beside(self, tiles: u64) -> Self {
        Self { together: self.together.saturating_sub(tiles), ..self }
    }
}

/// The steps one submit lays, counted once for each output tile it lays
/// them over, where what a step costs is not known: the pace or the pass
/// that takes any plan not measured yet ([`Composite::paced`]).
///
/// 🚨SMALL TILL MEASURED (관제 2026-12-19, the card below: 「안 잰 동안에는
/// 작게 자른다」) — ↩️one submit then, however much it laid: the frames made
/// ahead start once the composite is compiled, the pace measured with the
/// chains' kernels after it, so an engine opened in place of a lost one was
/// handed whole pictures by its full pass in one submit each. 🔬The Galaxy
/// Tab S9 Ultra's full pass lays these in some 150 ms at its dearest: a
/// device ten times slower is still under the ~2 s a driver waits.
const UNTOLD_STEPS: usize = 512;

/// The output tiles one submit of a walk of `steps` steps holds at `pace`:
/// as many as the device finishes within the budget, every invocation of
/// their workgroups laying every step at `charges` — what one costs the
/// pass that lays it ([`Composite::a_submit`]) — one at least.
///
/// 🚨ONE LAW FOR WHAT ONE SUBMIT HOLDS (shared/dispatch.rs's `chunks`, 🗣️
/// an-endless-plugin-stalls-the-app-Q19, 유저 2026-11-10 「그리기를 덩어리로
/// 나눠 넘긴다」) — the plug-ins', a lens blur's gather's, and a walk's
/// (card the-galaxy-loses-its-gpu-under-every-onion-row-and-the-engine-
/// stays-dead, 관제 2026-12-18). ↩️A walk went in one submit till then,
/// however many tiles and steps: 🔬the Galaxy Tab, every row's onion
/// skin closed in place, a frame's picture kept one walk 1.46 s on the GPU
/// (공통 12-18 16:21, the engine timed — `composite/mod.rs`'s `run_onto`),
/// and the device was lost under such frames (12-17).
fn tiles_a_submit(pace: Pace, steps: usize, charges: u32) -> usize {
    let share = u32::try_from(steps).unwrap_or(u32::MAX).saturating_mul(charges);
    let side = TILE / 16;
    let groups = pace.chunk(share, 16 * 16) / u64::from(side * side);
    usize::try_from(groups).unwrap_or(usize::MAX).max(1)
}

/// What a run left: every output tile's pixels, straight RGBA8, tile after
/// tile in the order asked — a page a later run can lay as a row, as the
/// screen lays the canvas's — and how many passes it took.
pub(crate) struct Composited {
    pub(crate) out: wgpu::Buffer,
    // Only the tests count a run's passes; a show returns its own.
    #[cfg_attr(not(test), allow(dead_code))]
    pub(crate) passes: usize,
}

/// What a plan lays: the pool's pages, the rows' tile sets, key chains,
/// colour matrices (`effects::matrix_words`) and effect chains, the steps,
/// bottom to top, and the selection its masked steps are laid
/// under — one a plan: the stroke being drawn is the row there is one for
/// (R28, 11-06 06:51), and a range mark's range is on that row.
pub(crate) struct Plan<'a> {
    pub(crate) pages: &'a [wgpu::Buffer],
    pub(crate) sets: &'a [TileSet],
    pub(crate) keys: &'a [KeyChain],
    pub(crate) matrices: &'a [[u32; MATRIX_WORDS]],
    pub(crate) chains: &'a [Chained<'a>],
    pub(crate) steps: &'a [Step],
    pub(crate) mask: Option<&'a Mask<'a>>,
    /// What names the bytes of the tiles on `pages` ([`Stamps`]), taken
    /// with them — none where they are not a pool's as it stood, or nobody
    /// took them: a picture kept of such a plan is told by nothing
    /// ([`Plan::made_of`]), and every tile of it is made.
    pub(crate) stamps: Option<&'a Stamps>,
    /// 🔬The composite variant a picture of it is made under
    /// (kernels/pool's `Pictures::made_under`): 0 but for the debug window's
    /// measurement — composite.wgsl's `composite_variant`, its pixels
    /// wrong (but the float division's, and normal only's where every row
    /// is normal). The pass is chosen by it and every telling names it
    /// ([`Plan::made_of`]), read once a picture: a switch thrown as one is
    /// made is either's alone.
    pub(crate) variant: u32,
}

/// What a picture's tile is made of: every word the pass that makes it is
/// told by — the pool its rows' tiles are stored in, the part of the
/// picture's extent on the tile, and the steps laid on it in their order,
/// each row's with the stamp of every stored tile it reads there
/// ([`Stamps`]), each held chain's with the number what it put is kept
/// under ([`Telling::put`]). Two tiles made of the same are the same
/// bytes, so the pictures' pool keeps one of them (`pool::Pictures`;
/// F-610, 유저 2026-11-18 「같은 타일은 한 벌만」).
///
/// ⛔The words themselves, never a hash of them alone: two tellings taken
/// for one by chance would show one picture's pixels in another.
///
/// 🚨HASHED ONCE, AS IT IS TOLD (card
/// a-warm-picture-composites-six-times-slower-on-the-galaxy-tab,
/// 2026-11-26): the pictures' books look a telling up three or four times
/// a tile of a picture — whether one is kept, held, and as each is told
/// (`pool::Pictures`'s `keeps`, `held_as`, `kept_as`) —, and the map
/// hashed its words each time, and every key's again as it grew: 26 to 38
/// words a row laid on the tile ([`TOLD_A_ROW`]), seven rows a tile of
/// CSM 14 cut 346. 🔬Main PC, a picture of it: those three 0.31, 0.32 and
/// 1.55 ms of the engine's thread, beside 1.7 ms for telling its tiles.
/// The map hashes the hash taken here over them; two tellings it takes
/// for one are told apart by their words still.
#[derive(Clone, Debug)]
pub(crate) struct MadeOf {
    hash: u64,
    words: Arc<[u32]>,
}

impl MadeOf {
    fn of(words: Vec<u32>) -> Self {
        let mut hasher = DefaultHasher::new();
        words.hash(&mut hasher);
        Self { hash: hasher.finish(), words: words.into() }
    }
}

impl PartialEq for MadeOf {
    fn eq(&self, other: &Self) -> bool {
        self.hash == other.hash && self.words == other.words
    }
}

impl Eq for MadeOf {}

impl Hash for MadeOf {
    fn hash<H: Hasher>(&self, state: &mut H) {
        state.write_u64(self.hash);
    }
}

/// The word each step of a telling opens with ([`Telling::step`]) — a
/// step's words are as many as its own say, so no two tellings read alike.
const TOLD_ROW: u32 = 1;
const TOLD_SOLID: u32 = 2;
const TOLD_OPEN: u32 = 3;
const TOLD_OPEN_OPAQUE: u32 = 4;
const TOLD_CLOSE: u32 = 5;
const TOLD_CLOSE_ATOP: u32 = 6;
const TOLD_PUT: u32 = 9;
const TOLD_CLOSE_MATTE: u32 = 10;
const TOLD_OPEN_COPY: u32 = 11;
const TOLD_CLOSE_MIXED: u32 = 12;
/// The word a telling ends on ([`Telling::told`]): a tile a row is laid on
/// whose pose reads by where the tile lies is told with its own place after
/// it, and every other with none — solids, buffers and rows moved by whole
/// pixels alone ([`ResampleMap::is_copy`]): the same bytes wherever it
/// lies, a page's paper and a fill on it kept once for every tile of them.
///
/// ↩️Any row at all had the place told till 2026-12-26: a cel poured with
/// one colour is one slot (the app's ledger), and the frame's picture of it
/// was a slot a tile — 🔬저장, the Surface: 19,600 tiles poured, 128 MB of
/// the cel's and 1,246 of the picture's (card
/// a-frames-picture-of-one-colour-is-made-whole).
const TOLD_HERE: u32 = 7;
const TOLD_ANYWHERE: u32 = 8;

/// A telling under way ([`Plan::made_of`]): the words so far of what the
/// output tile at `tile` is made of, and whether a row laid on it reads by
/// where it lies ([`TOLD_HERE`]) — or, for no one tile, of what some steps
/// lay wherever they do ([`Plan::lays_of`]).
struct Telling<'a> {
    stamps: &'a Stamps,
    tile: Option<(i32, i32)>,
    words: Vec<u32>,
    /// The stored tiles the row told last reads ([`Self::read`]): one
    /// buffer for every row of the tile, not one a row.
    read: Vec<u32>,
    posed: bool,
}

/// The pixels of the tile at `column`, `row`, [left, top, right, bottom).
fn pixels_of((column, row): (i32, i32)) -> [i64; 4] {
    let side = i64::from(TILE);
    let (x, y) = (i64::from(column) * side, i64::from(row) * side);
    [x, y, x + side, y + side]
}

impl Telling<'_> {
    /// The part of `rect` — [left, top, right, bottom) — on the tile, from
    /// the tile's own corner: all a pass tells a pixel of it inside the
    /// rectangle by, wherever the tile lies. All of it for no one tile.
    fn on_tile(&self, rect: [i32; 4]) -> [u32; 4] {
        let Some(tile) = self.tile else {
            return rect.map(|edge| edge as u32);
        };
        let [x, y, ..] = pixels_of(tile);
        let [left, top, right, bottom] = rect.map(i64::from);
        [left - x, top - y, right - x, bottom - y].map(|edge| edge.clamp(0, i64::from(TILE)) as u32)
    }

    /// `step` of `plan` told, as much of it as lies on the tile — none
    /// where it reads past what a telling names: an effect chain no hold
    /// names ([`Self::put`]), the plan's mask, a buffer closed as a row
    /// over its own tiles, a range mark.
    fn step(&mut self, plan: &Plan, step: &Step) -> Option<()> {
        match *step {
            Step::Row { set, keys, chain: None, map, matrix, opacity, mode, masked: false } => {
                self.read(plan.sets.get(set)?, map)?;
                // A row that reads no stored tile here is laid nowhere on
                // the tile ([`Plan::lays_on`]; composite.wgsl's `rowed`).
                if self.read.is_empty() {
                    return Some(());
                }
                self.posed |= !map.is_copy();
                self.words.extend([TOLD_ROW, opacity, mode]);
                self.words.extend(map.words());
                self.matrix(plan, matrix)?;
                self.keys(plan, keys)?;
                self.words.push((self.read.len() / READ_WORDS) as u32);
                self.words.extend_from_slice(&self.read);
            }
            Step::Solid { colour, rect } => {
                if self.tile.is_none_or(|tile| meets(tile, rect)) {
                    self.words.extend([TOLD_SOLID, colour]);
                    self.words.extend(self.on_tile(rect));
                }
            }
            Step::Open => self.words.push(TOLD_OPEN),
            Step::OpenOpaque => self.words.push(TOLD_OPEN_OPAQUE),
            Step::OpenCopy => self.words.push(TOLD_OPEN_COPY),
            Step::CloseAtop => self.words.push(TOLD_CLOSE_ATOP),
            Step::CloseMatte { luminance, inverted } => {
                self.words.extend([TOLD_CLOSE_MATTE, u32::from(luminance), u32::from(inverted)]);
            }
            Step::CloseMixed { share } => self.words.extend([TOLD_CLOSE_MIXED, share]),
            Step::Close { opacity, mode, matrix, chain: None } => {
                self.words.extend([TOLD_CLOSE, opacity, mode]);
                self.matrix(plan, matrix)?;
            }
            // A show's own (screen.rs's `show_screens`), whose plan no
            // picture keeps: told by nothing, a tile of it is made.
            Step::Quad { .. } | Step::Within { .. } => return None,
            _ => self.put(plan, step)?,
        }
        Some(())
    }

    /// `step` of `plan` that names an effect chain, told as the walk lays
    /// it once the chain has put ([`unchained`]): a row of what the chain
    /// put — as much of it as lies on the tile, none where its pose reads
    /// none of the chain's tiles there. What the chain put is told by
    /// what holds it: the hold, the number it is kept under there, and the
    /// rectangle it runs over. None where the step names no chain, its
    /// chain no hold — it runs each time, on what nothing names —, or the
    /// row is laid under the plan's mask.
    ///
    /// THE APP'S NUMBER IS THE PICTURE (held.rs, 관제 2026-11-08 22:14: 「a
    /// number is one picture of a folder or a row — its signature, compared
    /// whole」): the walk lays what the hold keeps under it and runs nothing
    /// — a buffer's own steps not walked ([`Plan::made_of`]) —, or runs
    /// the chain once to the same picture where the hold let it go. So the
    /// number names the chain's pixels as a stamp names a stored tile's,
    /// and neither the chain's ops nor what they read is told beside it.
    /// ⛔Not what the hold keeps now — a buffer's name, say: a tile is held
    /// for a picture told the same after the hold let the put go, and one
    /// told by what was kept would be made again each time it was.
    ///
    /// 🔬Why it is told at all (2026-11-19, S5_BA as its file shows it,
    /// the playhead on cut 352: the band's 58 pictures, 40 of them the next
    /// cut's, where one folder under an effect is the same picture in every
    /// frame): of the 14,742 tiles they made, 14,025 were told by nothing
    /// for that close alone, 83% of all of them the bytes of another
    /// (921 MB held, 155 MB of them apart). Told, the same 58 pictures made
    /// 3,010 tiles, 188 MB.
    fn put(&mut self, plan: &Plan, step: &Step) -> Option<()> {
        let (rect, held, number) = named_hold(plan, step)?;
        let Step::Row { keys, map, matrix, opacity, mode, masked: false, .. } = unchained(*step, 0) else {
            return None;
        };
        if let Some(tile) = self.tile {
            let [x, y, to_x, to_y] = pixels_of(tile);
            let [left, top, right, bottom] = tiles_under(rect, map.reads(x, y, to_x, to_y));
            if left >= right || top >= bottom {
                return Some(());
            }
        }
        self.posed = true;
        self.words.extend([TOLD_PUT, opacity, mode]);
        self.words.extend(map.words());
        self.matrix(plan, matrix)?;
        self.keys(plan, keys)?;
        let (id, TileRect { x0, y0, columns, rows }) = (held.id(), rect);
        self.words.extend([id as u32, (id >> 32) as u32, number, x0 as u32, y0 as u32, columns, rows]);
        Some(())
    }

    /// The stored tiles a row of `set` posed by `map` reads for the tile,
    /// [`READ_WORDS`] each: its place in the row and its stamp. None where
    /// the pose bounds no rectangle — a homography's row reads every tile
    /// of its set ([`ResampleMap::reads`]), a telling of thousands of
    /// stamps a tile — or a tile it reads has no stamp. Read into
    /// [`Self::read`]'s buffer, what the row before it read let go. Every
    /// tile of the set for no one tile, whatever the pose.
    ///
    /// Moved by whole pixels, a row's are named by where they lie from the
    /// tile: all the copy tells them by, wherever it lies ([`TOLD_HERE`]).
    fn read(&mut self, set: &TileSet, map: ResampleMap) -> Option<()> {
        let (from_column, from_row) = self.tile.filter(|_| map.is_copy()).unwrap_or((0, 0));
        let under = match self.tile {
            Some(tile) => {
                let [x, y, to_x, to_y] = pixels_of(tile);
                Some(map.reads(x, y, to_x, to_y)?)
            }
            None => None,
        };
        self.read.clear();
        for ((column, row), at) in set.placed_under(under) {
            let stamp = self.stamps.of(at)?;
            let (column, row) = ((column - from_column) as u32, (row - from_row) as u32);
            self.read.extend([column, row, stamp as u32, (stamp >> 32) as u32]);
        }
        Some(())
    }

    /// Colour matrix `matrix` of `plan` told, or that a step runs none.
    fn matrix(&mut self, plan: &Plan, matrix: Option<usize>) -> Option<()> {
        let Some(matrix) = matrix else {
            self.words.push(0);
            return Some(());
        };
        self.words.push(1);
        self.words.extend(plan.matrices.get(matrix)?);
        Some(())
    }

    /// Key chain `keys` of `plan` told, run after run, or that a row is
    /// keyed by none.
    fn keys(&mut self, plan: &Plan, keys: Option<usize>) -> Option<()> {
        let Some(keys) = keys else {
            self.words.push(0);
            return Some(());
        };
        let runs = &plan.keys.get(keys)?.runs;
        self.words.push(1 + runs.len() as u32);
        for run in runs {
            self.words.push(run.len() as u32);
            self.words.extend(run);
        }
        Some(())
    }

    /// The telling whole ([`TOLD_HERE`]).
    fn told(mut self) -> MadeOf {
        match self.tile.filter(|_| self.posed) {
            Some((column, row)) => self.words.extend([TOLD_HERE, column as u32, row as u32]),
            None => self.words.push(TOLD_ANYWHERE),
        }
        MadeOf::of(self.words)
    }
}

/// The words a telling names a stored tile a row reads by
/// ([`Telling::read`]): its column and row, in the row's grid or from the
/// tile, and its stamp's two.
const READ_WORDS: usize = 4;

/// The words a row is told by ([`Telling::step`]) where it reads four
/// stored tiles — the most a row moved by part of a tile reads —, keyed
/// and coloured by none: its opening, opacity and mode, its pose, the
/// words that say no matrix and no keys, and the count of what it reads.
/// The room a telling starts with for each step of its plan.
const TOLD_A_ROW: usize = 6 + ResampleMap::WORDS + 4 * READ_WORDS;

impl Plan<'_> {
    /// Whether the walk runs any of its steps before it lays it
    /// ([`runs_first`]).
    fn runs_any_first(&self) -> bool {
        self.steps.iter().any(runs_first)
    }

    /// Whether the plan may lay anything on the output tile at `tile`: a
    /// row where its pose reads a stored tile for it — the walk lays it
    /// nowhere else ([`lay`]) —, a solid where its rectangle meets it, a
    /// buffer's open and its plain close nowhere of their own; and, for
    /// want of telling where, everywhere a step may put what it read
    /// elsewhere or nothing at all: a chain, a buffer closed as a row or
    /// through a matrix, a buffer opened on the one under it made whole, a
    /// range mark. A quadrilateral lays where its outline may cover, and a
    /// cut to one nowhere of its own. A tile it lays nothing on composites
    /// to nothing.
    pub(crate) fn lays_on(&self, tile: (i32, i32)) -> bool {
        self.steps.iter().any(|step| match *step {
            Step::Row {
                set, chain: None, map, ..
            } => self.sets.get(set).is_none_or(|set| set.read_for(map, tile).next().is_some()),
            Step::Solid { rect, .. } => meets(tile, rect),
            Step::Quad { outline, .. } => meets(tile, outline.reach()),
            Step::Within { .. }
            | Step::Open
            | Step::OpenCopy
            | Step::CloseAtop
            | Step::CloseMatte { .. }
            | Step::CloseMixed { .. }
            | Step::Close {
                matrix: None,
                chain: None,
                ..
            } => false,
            _ => true,
        })
    }

    /// What the output tile at `tile` of a picture over the pixels
    /// `extent`, [left, top, right, bottom), is made of ([`MadeOf`]) —
    /// none where the plan cannot tell: its tiles' stamps not handed with
    /// it ([`Plan::stamps`]), or a step that reads past what a telling
    /// names ([`Telling::step`]). Such a tile is made, whatever is kept.
    ///
    /// A buffer closed through a chain a hold names is told by its close
    /// alone, none of the steps from its open on: the walk lays what the
    /// hold keeps and walks none of them ([`Composite::chained`]) — a row
    /// in it that no telling names is no word of the tile's.
    pub(crate) fn made_of(&self, tile: (i32, i32), extent: [i32; 4]) -> Option<MadeOf> {
        let stamps = self.stamps?;
        let pool = stamps.pool();
        let mut words = Vec::with_capacity(TOLD_A_ROW * (self.steps.len() + 1));
        words.extend([pool as u32, (pool >> 32) as u32, self.variant]);
        let mut telling = Telling { stamps, tile: Some(tile), words, read: Vec::new(), posed: false };
        let inside = telling.on_tile(extent);
        telling.words.extend(inside);
        self.told_into(&mut telling)?;
        Some(telling.told())
    }

    /// What its steps lay, wherever they do: two plans of one telling lay
    /// the same on every tile. None where the plan cannot tell
    /// ([`Plan::made_of`]).
    pub(crate) fn lays_of(&self) -> Option<MadeOf> {
        let stamps = self.stamps?;
        let pool = stamps.pool();
        let words = vec![pool as u32, (pool >> 32) as u32, self.variant];
        let mut telling = Telling { stamps, tile: None, words, read: Vec::new(), posed: false };
        self.told_into(&mut telling)?;
        Some(telling.told())
    }

    /// Every step told, in order — but those of a buffer closed through a
    /// chain a hold names ([`Plan::made_of`]).
    fn told_into(&self, telling: &mut Telling) -> Option<()> {
        // The closes are asked for only where a chain of the plan is held:
        // a pen's step tells a tile or two a hundred times a second.
        let held = self.chains.iter().any(|chain| chain.held.is_some());
        let closes = if held { closes_of(self.steps) } else { Vec::new() };
        let mut index = 0;
        while let Some(step) = self.steps.get(index) {
            let close = closes.get(index).copied().flatten();
            let held = close.filter(|&close| matches!(step, Step::Open) && named_hold(self, &self.steps[close]).is_some());
            index = match held {
                Some(close) => close,
                None => {
                    telling.step(self, step)?;
                    index + 1
                }
            };
        }
        Some(())
    }
}

/// Whether the tile at `column`, `row` holds a pixel of `rect`, [left, top,
/// right, bottom) — none for an empty one.
pub(crate) fn meets((column, row): (i32, i32), rect: [i32; 4]) -> bool {
    let side = i64::from(TILE);
    let (x, y) = (i64::from(column) * side, i64::from(row) * side);
    let [left, top, right, bottom] = rect.map(i64::from);
    left < right && top < bottom && left < x + side && x < right && top < y + side && y < bottom
}

/// Where a run's last pass puts its pixels.
enum Target<'a> {
    /// Tile after tile from `first` on.
    Tiles { onto: &'a wgpu::Buffer, first: usize },
    Placed(Placed<'a>),
    Surface(wgpu::TextureView),
    /// The 16-bit scale's pixels as the stack holds them between passes, no
    /// byte rounded: a plan's steps laid once for the plans that go on
    /// laying them ([`Step::Still`]) — two words a pixel, tile after tile
    /// from `first` on (still.wgsl).
    Still { onto: &'a wgpu::Buffer, first: usize },
}

impl<'a> Target<'a> {
    /// It for the `run` of a walk's output tiles alone, walked as if they
    /// were all.
    fn of(&self, run: &Range<usize>) -> Target<'a> {
        match self {
            Target::Tiles { onto, first } => Target::Tiles { onto, first: first + run.start },
            Target::Placed(Placed { pages, at }) => Target::Placed(Placed { pages, at: &at[run.clone()] }),
            // Its pixels lie where its tiles do.
            Target::Surface(view) => Target::Surface(view.clone()),
            Target::Still { onto, first } => Target::Still { onto, first: first + run.start },
        }
    }
}

/// Where a run puts each of its output tiles, in the order asked: a place
/// on `pages` each — fresh slots of the pool a picture is kept in
/// ([`Composite::run_onto`]).
#[derive(Clone, Copy)]
pub(crate) struct Placed<'a> {
    pub(crate) pages: &'a [wgpu::Buffer],
    pub(crate) at: &'a [TileAt],
}

impl Placed<'_> {
    /// Whether `plan` lays rows from a page a place is on.
    ///
    /// 🚨BY THE PAGES ITS PLACES ARE ON, the ones bound to put on — not
    /// every page the pictures' pool has (card
    /// a-warm-picture-composites-six-times-slower-on-the-galaxy-tab,
    /// 관제 2026-11-26 14:06): a page given back is the engine's stand-in
    /// in both pools' pages (`Engine::no_page`), so a picture of a cel
    /// pool that had given one back, put on a pictures' pool that had
    /// too, was taken for one — S5_BA cut 352 on build 13baeeeb6, refused
    /// then, the canvas stopped there.
    fn is_read_by(&self, plan: &Plan) -> bool {
        self.at.iter().any(|at| plan.pages.contains(&self.pages[usize::from(at.page)]))
    }
}

/// The composite's work buffer, kept from one run to the next on its
/// engine: a run takes the one the last left where it holds what the run
/// needs, else makes one that does and leaves that.
///
/// A pass reads of it only what its own run put there — the mask's rows a
/// run copies in, the stack levels a pass saves for the next, the output
/// tiles the last pass puts whole, nothing where a pixel lies outside
/// (to_tiles.wgsl) — so what an earlier run left is nothing to the next.
/// And a run is walked on the engine's thread, encoded on one encoder
/// after what its body holds there and ahead of what it holds after
/// ([`Composite::walk`], [`Encoding`]), so two runs' uses of it never
/// cross.
///
/// The frame grid's pass and the wave's keep one each of their own, a
/// batch's words and streams on it (`GridTile::encode`): a batch writes
/// it on the queue ahead of its one submit, so it cannot share the
/// composite's, which a run's submit between would see written over.
///
/// ↩️Made for each run and dropped with it till 2026-11-13: 15 to 22 MiB a
/// picture of S5_BA cut 352, each through the device's allocator (🔬캔버스
/// 베이스, H57 — what [`crate::kernels::pool::Pictures`] says of the stops).
#[derive(Clone, Default)]
pub(crate) struct Work(Arc<Mutex<Option<wgpu::Buffer>>>);

impl Work {
    /// A work buffer of `size` bytes at least.
    pub(crate) fn of(&self, engine: &Engine, size: u64) -> wgpu::Buffer {
        let usage = wgpu::BufferUsages::STORAGE | wgpu::BufferUsages::COPY_SRC | wgpu::BufferUsages::COPY_DST;
        self.holding(engine, ("work", size, usage))
    }

    /// The buffer kept, where it holds `size` bytes, or one made and kept
    /// in its place.
    fn holding(
        &self,
        engine: &Engine,
        (label, size, usage): (&str, u64, wgpu::BufferUsages),
    ) -> wgpu::Buffer {
        let mut kept = self.0.lock().unwrap_or_else(PoisonError::into_inner);
        if let Some(work) = kept.as_ref().filter(|work| work.size() >= size) {
            return work.clone();
        }
        let work = engine.device().create_buffer(&wgpu::BufferDescriptor {
            label: Some(label),
            size,
            usage,
            mapped_at_creation: false,
        });
        *kept = Some(work.clone());
        work
    }

    /// The buffer that holds `words` for what `encoding` encodes next, past
    /// them whatever an earlier use left: put there in its turn
    /// ([`Encoding::puts`]), so what it encoded before reads what it put
    /// before.
    ///
    /// ↩️A buffer made filled at each walk and each show till 2026-12-24
    /// (`uploads.rs` has what one costs).
    pub(crate) fn of_words(&self, encoding: &mut Encoding, words: &[u8]) -> wgpu::Buffer {
        let size = (words.len() as u64).next_power_of_two();
        let usage = wgpu::BufferUsages::STORAGE | wgpu::BufferUsages::UNIFORM | wgpu::BufferUsages::COPY_DST;
        let plan = self.holding(encoding.engine(), ("plan", size, usage));
        encoding.puts(&plan, 0, words);
        plan
    }

    /// The buffer kept, let go: the next run makes its own.
    pub(crate) fn let_go(&self) {
        *self.0.lock().unwrap_or_else(PoisonError::into_inner) = None;
    }

    /// The bytes of the buffer kept.
    pub(crate) fn bytes(&self) -> u64 {
        let kept = self.0.lock().unwrap_or_else(PoisonError::into_inner);
        kept.as_ref().map_or(0, wgpu::Buffer::size)
    }
}

/// A step as the GPU reads it, the pages it lays a row from — one for a
/// copied row's step, every one its output tiles reach for any other
/// pose's — and, output
/// tile by output tile, whether the tile's pixels walk it: a row only where
/// it reads a stored tile on its pages ([`lay`]), any other step everywhere
/// but the steps of a buffer closed where it is, on the tiles it lays
/// nothing on ([`spared`]).
#[derive(Clone)]
struct Laid {
    step: Step,
    pages: Vec<u16>,
    live: Vec<bool>,
}

/// A run of steps one pass takes: the pages it binds, in binding order,
/// the lowest stack level it holds, the depth it starts at, and the highest
/// level it reaches.
struct Batch {
    begin: usize,
    end: usize,
    base: usize,
    depth_in: usize,
    depth_out: usize,
    high: usize,
    pages: Vec<u16>,
}

impl Batch {
    /// The stack levels its pass holds, from its base to the highest.
    fn levels(&self) -> usize {
        self.high + 1 - self.base
    }
}

/// The composite pass, compiled for as many pages as the device lets a pass
/// bind, once for each output and set of R1 modes ([`Compiled`]).
pub(crate) struct Composite {
    /// The pass that takes any plan, one to an output.
    fulls: OnePerOutput,
    /// The pass that moves a surface's texels, one to a surface's format
    /// ([`Composite::moved`]).
    moves: OnePerOutput,
    /// A plan's own passes — shared with the thread that compiles them
    /// apart.
    passes: Arc<Passes>,
    /// What compiles them apart ([`CompilesApart`]).
    apart: Arc<CompilesApart>,
    /// The pages of the pool a pass binds, past the plan and the work.
    pages: Pages,
    /// The pages a pass puts its output tiles on, past those
    /// ([`ONTO_PAGES`]).
    onto: Pages,
    /// The screen's draws from sheets ([`drawn::Drawn::draw`]).
    pub(crate) drawn: drawn::Drawn,
    /// The effect chains' blurs: seven kernels, compiled for a chain of any
    /// ops, a row's colour keys alone too. Not where the engine starts —
    /// the project an app starts on names no chain — and not under the plan
    /// that first names one, on the thread the frames are built on: the app
    /// compiles them off it and lays no plan that names a chain before they
    /// stand ([`Composite::chains`]; 🗣️관제 2026-11-10 18:14,
    /// gpu-canonical-store ⑦: 「UI 스레드가 직접 하는 커널 컴파일 0개」 —
    /// 🔬the seven were 6.5 s of a stopped UI where S5 opened on the
    /// Surface Pro 11). ↩️Until then it was compiled where a plan first
    /// named a chain (11-07), and a plan run before they stand still
    /// compiles them where it runs, as this crate's tests do.
    chain: OnceLock<Chain>,
    /// Whether its passes read what a workgroup's tent taps reach of a row
    /// once, into a window the workgroup shares (composite.wgsl's
    /// `stage_row`) — off till [`Composite::window`] says otherwise.
    ///
    /// 🗣️유저 2026-11-25 (card the-galaxy-tab-canvas-went-slow-on-build-1095
    /// Q15, 「넣되 디버그 창의 스위치로 켜고 끄게 — 기본은 끔」): the window
    /// changes no byte, and whether it is faster is the GPU's — the RTX
    /// 4080's answer was −3% and −12% on two runs of the engine's bench
    /// (`show_cost.rs`, 11-25), a Galaxy Tab's is to be read off the debug
    /// window with it thrown. Off, a pass is the one before the window,
    /// 3.80 ms against 3.86 there.
    windowed: AtomicBool,
}

/// The app compiles the chains on one thread while its frames run plans on
/// another (`gpu_engine_composite_chains`): that an executor may be shared
/// so is checked here, for the field that comes next.
const _: fn() = || {
    fn shared<T: Sync>() {}
    shared::<Composite>();
};

impl Composite {
    pub(crate) fn new(engine: &Engine) -> Option<Self> {
        Self::showing(engine, None)
    }

    /// [`Composite::new`], and with it the full pass that stores to a
    /// surface of `format`, so that the first [`Composite::show`] onto one
    /// compiles nothing: the app asks where it makes the executor, off the
    /// thread its frames are built on (gpu-canonical-store ⑦, as
    /// [`Composite::chains`]). None where this adapter stores to no such
    /// surface: none is made there (`platform::Surface`).
    ///
    /// The tiles' full pass is compiled here, where the engine starts, not
    /// under a canvas's first composite — as before passes came apart. Only
    /// when the compile is paid changes; no test sees it.
    ///
    /// 🗣️유저 2026-11-13 (the-wait-window-stands-seven-seconds-on-the-surface-Q1,
    /// 「나란히 컴파일」): the two at once, each on a thread of the engine's
    /// for compiling (`CompilerTurn`). 🔬One after the other they were the
    /// app's wait window's last 3.2 s on the Surface Pro 11 with no shader
    /// kept (1.76 s and 1.40 s, 11-13), all else in it through 2.5 s before.
    /// ↩️The surface's was a call of its own after this one till then.
    ///
    /// The surface's move ([`Composite::moved`]) is compiled with them, a
    /// third beside the two: a pan's first frame past its screen's margin
    /// compiles nothing.
    pub(crate) fn showing(engine: &Engine, format: Option<wgpu::TextureFormat>) -> Option<Self> {
        let own = Own { storage: OWN_BUFFERS + ONTO_PAGES as u32, uniform: 1 };
        let pages = Pages::new(engine, own, OWN_BUFFERS + 1)?;
        let beside = Own { storage: OWN_BUFFERS + pages.per_pass() as u32, uniform: 1 };
        let onto = Pages::writable(engine, beside, pages.end(), ONTO_PAGES)?.named("onto");
        let apart = Arc::new(CompilesApart { passes: Arc::default(), pages, onto });
        let woken: std::sync::Weak<CompilesApart> = Arc::downgrade(&apart);
        engine.apart.wakes_at_rest(woken);
        let composite = Self::of(&apart);
        let shown = format.filter(|&format| stores(engine, format)).and_then(storage_format);
        // The tiles' output, and the surface's where there is one.
        let outputs = [Some(None), shown.map(Some)];
        let (pages, onto, widest) = (&composite.pages, &composite.onto, composite.pages.per_pass());
        let fulls = outputs.into_iter().flatten().map(|output| {
            let cell = composite.fulls.cell(output);
            let full = Compiled::full(output, widest);
            Box::new(move || drop(cell.set(compile(engine, (pages, onto), full)))) as Compiling<'_>
        });
        let moves = shown.map(|token| {
            let cell = composite.moves.cell(Some(token));
            Box::new(move || drop(cell.set(moved::compile(engine, token)))) as Compiling<'_>
        });
        // And the draws from a view's sheets onto the surface and onto a
        // group's buffer (shown.rs): a view's first show compiles nothing
        // either.
        let drawn = &composite.drawn;
        let draws = format.filter(|_| shown.is_some()).into_iter().flat_map(|format| {
            [format, drawn::BUFFER].map(|onto| Box::new(move || drawn.ready(engine, onto)) as Compiling<'_>)
        });
        engine.side_by_side(fulls.chain(moves).chain(draws));
        if let Some(folder) = crate::platform::passes_remembered_in() {
            composite.remembers_in(&folder, engine, shown);
        }
        Some(composite)
    }

    /// Keeps in `folder` which passes plans ask for, and makes at the hand's
    /// rest those the runs before asked for that are made of other shaders
    /// now (asked_before.rs). `shown`: what the app's screens are stored as.
    fn remembers_in(&self, folder: &std::path::Path, engine: &Engine, shown: Option<&'static str>) {
        let info = engine.adapter.get_info();
        let made_of = made_of(&self.pages, &self.onto, &[&info.name, &info.driver, &info.driver_info]);
        let file = folder.join("composite-passes.txt");
        self.passes.remember(AskedBefore::kept_in(file, made_of, shown, self.pages.per_pass()));
    }

    /// The composite of the passes `apart` makes, nothing else of it made:
    /// the executor's, and the one its passes are timed by where they are
    /// made ([`CompilesApart::begin`]).
    fn of(apart: &Arc<CompilesApart>) -> Self {
        Self {
            fulls: OnePerOutput::default(),
            moves: OnePerOutput::default(),
            drawn: drawn::Drawn::new(),
            passes: Arc::clone(&apart.passes),
            apart: Arc::clone(apart),
            pages: apart.pages.clone(),
            onto: apart.onto.clone(),
            chain: OnceLock::new(),
            windowed: AtomicBool::new(false),
        }
    }

    /// The effect chains' blurs, compiled where the caller is if they are
    /// not — or waited for, where another thread is at it.
    pub(crate) fn chains(&self, engine: &Engine) -> &Chain {
        kept_or_made(&self.chain, || Chain::new(engine))
    }

    /// Its passes from here on read through a workgroup's window, or no
    /// longer ([`Composite::windowed`]'s why): a plan's pass with it is
    /// compiled apart the first time one is asked for, a pass made that
    /// takes the plan standing in meanwhile, as for any plan's own — its
    /// own without the window where that is made, the window changing no
    /// byte ([`Self::pass`]). Asks nothing of the device.
    pub(crate) fn window(&self, windowed: bool) {
        self.windowed.store(windowed, Ordering::Relaxed);
    }

    /// All this device lets a pass take.
    pub(crate) fn widest(&self) -> Budget {
        Budget {
            pages: self.pages.per_pass(),
            tiles: usize::MAX,
            levels: DEPTH,
            chained: usize::MAX,
            together: parts::TOGETHER,
            light: parts::LIGHT,
            memory_instead: None,
            by: None,
        }
    }

    /// Composites `plan` over the output `tiles` (canvas tile columns and
    /// rows), with nothing outside `extent` — the output's pixels, [left,
    /// top, right, bottom): a canvas's picture ends at the canvas — and
    /// submits the work; the caller waits. A `budget` under
    /// [`Composite::widest`] cuts the run where a smaller device would.
    pub(crate) fn run(
        &self,
        engine: &Engine,
        plan: &Plan,
        tiles: &[(i32, i32)],
        extent: [i32; 4],
        budget: Budget,
    ) -> Option<Composited> {
        let out = spares::out_of(engine, tiles.len());
        let target = Target::Tiles { onto: &out, first: 0 };
        let passes = self.walk(engine, plan, tiles, extent, None, &target, budget)?;
        Some(Composited { out, passes })
    }

    /// [`Composite::run`] encoded on `encoding` after what it holds, and
    /// submitted with it: a part of a verb's body on the engine's thread
    /// that encodes more after it (`landing::made_on`).
    pub(crate) fn run_on(
        &self,
        encoding: &mut Encoding,
        engine: &Engine,
        plan: &Plan,
        tiles: &[(i32, i32)],
        extent: [i32; 4],
        budget: Budget,
    ) -> Option<Composited> {
        let out = spares::out_of(engine, tiles.len());
        let target = Target::Tiles { onto: &out, first: 0 };
        let passes = self.walk_here(encoding, engine, plan, tiles, extent, None, &target, budget)?;
        Some(Composited { out, passes })
    }

    /// [`Composite::run`] for a walk's own use, with no edge — what a
    /// chained step's tiles, or its buffer's steps, are composited into
    /// ([`Composite::made`]): the output one of the engine's spares, its
    /// holders' till the last lets go ([`spares`]).
    fn run_spare(
        &self,
        engine: &Engine,
        plan: &Plan,
        tiles: &[(i32, i32)],
        budget: Budget,
    ) -> Option<Lent> {
        let out = engine.spares.out(engine, tiles.len());
        let target = Target::Tiles { onto: out.buffer(), first: 0 };
        self.walk(engine, plan, tiles, NO_EDGE, None, &target, budget)?;
        Some(out)
    }

    /// [`Composite::run`], each output tile's pixels put at its place in
    /// `onto` — one a tile, in the order asked — and no buffer of the run's
    /// own made for them: how a picture is kept in the pictures' pool
    /// (kept.rs, `Kept`). Submits the work; returns how many passes it
    /// took.
    ///
    /// ⚠️A place is a FRESH slot, put on by the run's last pass itself
    /// (to_tiles.wgsl), so the page a place is on is bound to be put on.
    /// Where its plan lays rows from one, the run's tiles are made apart and
    /// copied onto their places after it: a binding read and one put on are
    /// one buffer, which the device refuses in one pass. A screen composed
    /// of what others show is such a plan, and no other
    /// (`Screen::compose_shown`): its rows are kept pictures, in the pool
    /// it is kept in. The other pages `onto` names are bound by
    /// none of its passes. ↩️Till 2026-11-26 every run's tiles were copied
    /// so. 🔬The copies were most of a picture's CPU and
    /// a quarter of its GPU: CSM 14 cut 346's as the app plans it, ~1100
    /// tiles, 6.4 → 2.8 ms of the CPU and 1.90 → 1.44 of the GPU without
    /// them (RTX 4080, 2026-11-26, card a-warm-picture-composites-six-
    /// times-slower-on-the-galaxy-tab).
    pub(crate) fn run_onto(
        &self,
        engine: &Engine,
        plan: &Plan,
        tiles: &[(i32, i32)],
        extent: [i32; 4],
        onto: Placed,
        budget: Budget,
    ) -> Option<usize> {
        if onto.at.len() != tiles.len() {
            return fail(format!("{} places for {} output tiles", onto.at.len(), tiles.len()));
        }
        if onto.is_read_by(plan) {
            return self.run_apart_onto(engine, plan, tiles, extent, onto, budget);
        }
        self.walk(engine, plan, tiles, extent, None, &Target::Placed(onto), budget)
    }

    /// [`Composite::run_onto`] where the plan lays rows from a page a place
    /// is on.
    fn run_apart_onto(
        &self,
        engine: &Engine,
        plan: &Plan,
        tiles: &[(i32, i32)],
        extent: [i32; 4],
        onto: Placed,
        budget: Budget,
    ) -> Option<usize> {
        engine.on_thread(|| {
            let out = engine.spares.out(engine, tiles.len());
            let made = out.buffer();
            let mut encoding = Encoding::new(engine);
            let target = Target::Tiles { onto: made, first: 0 };
            let passes = self.walk_here(&mut encoding, engine, plan, tiles, extent, None, &target, budget)?;
            copied(
                encoding.encoder(),
                (0..).step_by(TILE_BYTES as usize).zip(onto.at).map(|(from, at)| Copied {
                    from: (made, from),
                    into: (&onto.pages[usize::from(at.page)], u64::from(at.slot) * TILE_BYTES),
                    bytes: TILE_BYTES,
                }),
            );
            encoding.submit();
            Some(passes)
        })
    }

    /// What `plan` lays on nothing over the output `tiles`, with no edge,
    /// left on `onto` on the 16-bit scale from its tile `first` on
    /// ([`Target::Still`]) — for plans that lay it as a step
    /// ([`Step::Still`]). Submits the work. Nothing, and nothing said, where
    /// the full pass alone would lay it ([`Composite::walk_laid`]).
    fn run_still(
        &self,
        engine: &Engine,
        plan: &Plan,
        tiles: &[(i32, i32)],
        (onto, first): (&wgpu::Buffer, usize),
        budget: Budget,
    ) -> Option<usize> {
        self.walk(engine, plan, tiles, NO_EDGE, None, &Target::Still { onto, first }, budget)
    }

    /// `plan`'s chains run as a compose of a picture over the pixels
    /// `extent` — [left, top, right, bottom) — runs them first
    /// ([`Composite::chained`]), and nothing composited of what they put:
    /// what a chain reads for the host is kept (`Op::Read`), and a hold
    /// keeps what its chain put. Submits the work.
    ///
    /// 🚨A ROUND RECORDED AGAIN COMPOSITES NOTHING (card the-first-stroke-
    /// on-a-frame-come-to-runs-its-plugins-once, 관제 2026-11-25): a
    /// plug-in's step still to run draws there as if off, and no one shows
    /// what such a round makes — it is for what its chains read. ↩️It was
    /// composited onto a screen of its own and let go of till then, every
    /// tile of the canvas made fresh: 🔬main PC, S5_BA cut 352, a write
    /// on a row a plug-in wears, 154 writes (k2426) — a write's two
    /// composites' walks 6.6–7.7 ms of the GPU, ahead of the plug-in's
    /// told read in the queue at 128–197 of its 250–265 reads.
    pub(crate) fn run_chains(
        &self,
        engine: &Engine,
        plan: &Plan,
        extent: [i32; 4],
        budget: Budget,
    ) -> Option<()> {
        let tiles = kept::laid_on(plan, extent)?;
        engine.on_thread(|| {
            let _composing = engine.spares.composing();
            self.checked(plan, budget)?;
            if plan.runs_any_first() {
                for run in runs_of(engine, plan, &tiles, budget)? {
                    if run.waits {
                        engine.wait()?;
                    }
                    drop(self.chained(engine, plan, &run.parts, budget)?);
                }
            }
            Some(())
        })
    }

    /// The first chain of `plan` its hold keeps nothing of yet, run as
    /// [`Composite::run_chains`] runs them all — and no other: with it what it
    /// is drawn on, and nothing before that. What it puts is the hold's from
    /// here on, so a compose of `plan` lays it and the next of these runs the
    /// one after it. Nothing, where none is left: one held by none is the
    /// compose's own.
    ///
    /// 🚨A PICTURE MADE AHEAD GOES A CHAIN AT A TIME (card on-the-tablet-a-
    /// stroke-soon-after-another-waits-behind-a-blurred-cuts-frames,
    /// 2026-12-29): what the GPU was handed it runs to its end, whoever comes
    /// — and a frame with two blurred rows is 143–243 ms of the Galaxy Tab's.
    /// Handed whole, a pen that came down waited for what was left of it.
    /// Between two of these the app asks whether a hand came
    /// (`EngineStackScreen.composeByParts`).
    pub(crate) fn run_a_chain(
        &self,
        engine: &Engine,
        plan: &Plan,
        extent: [i32; 4],
        budget: Budget,
    ) -> Option<()> {
        let tiles = kept::laid_on(plan, extent)?;
        engine.on_thread(|| {
            let _composing = engine.spares.composing();
            self.checked(plan, budget)?;
            if !plan.runs_any_first() {
                return Some(());
            }
            let closes = closes_of(plan.steps);
            for run in runs_of(engine, plan, &tiles, budget)? {
                let Some(at) = first_left(plan, &run.parts, &closes) else { continue };
                // A row alone, a buffer from where it was opened.
                let from = closes.iter().position(|&close| close == Some(at)).unwrap_or(at);
                let alone = Plan { steps: &plan.steps[from..=at], ..*plan };
                drop(self.chained(engine, &alone, &run.parts[from..=at], budget)?);
                break;
            }
            Some(())
        })
    }

    /// `tiles` of `set` — its tiles on `pages` — as a row copied whole over
    /// nothing lays them: their stored bytes, tile after tile in `tiles`'
    /// order, nothing for a tile the set has none of, and no edge — a
    /// stroke reaches past the canvas onto the pasteboard
    /// (the stroke's wall), where a cel has tiles too. The blur
    /// brush's picture is made of it (dab/blur.rs), and a row whose pages
    /// under one output tile a pass cannot bind is read from it
    /// ([`Composite::gathered`]). Submits the work; the caller waits.
    pub(crate) fn copied(
        &self,
        engine: &Engine,
        pages: &[wgpu::Buffer],
        set: &TileSet,
        tiles: &[(i32, i32)],
        budget: Budget,
    ) -> Option<Composited> {
        self.copied_through(engine, pages, set, tiles, Through::default(), budget)
    }

    /// [`Composite::copied`], keyed by `through.keys` and through
    /// `through.matrix` as a row is — an effect chain's colour steps
    /// (kernels/chain).
    pub(crate) fn copied_through(
        &self,
        engine: &Engine,
        pages: &[wgpu::Buffer],
        set: &TileSet,
        tiles: &[(i32, i32)],
        through: Through,
        budget: Budget,
    ) -> Option<Composited> {
        copied_as(pages, set, through, |plan| self.run(engine, plan, tiles, NO_EDGE, budget))
    }

    /// [`Composite::copied_through`] for a walk's own use — a chained
    /// row's tiles as they are stored, a chain's colour steps and the rows
    /// it reads beside its tiles (kernels/chain): the output one of the
    /// engine's spares ([`Composite::run_spare`]).
    pub(crate) fn copied_spare(
        &self,
        engine: &Engine,
        pages: &[wgpu::Buffer],
        set: &TileSet,
        tiles: &[(i32, i32)],
        through: Through,
        budget: Budget,
    ) -> Option<Lent> {
        copied_as(pages, set, through, |plan| self.run_spare(engine, plan, tiles, budget))
    }
}

/// What `run` makes of the plan [`Composite::copied_through`] runs: `set`'s
/// tiles on `pages` as a row copied whole over nothing, keyed and through
/// `through`.
fn copied_as<T>(pages: &[wgpu::Buffer], set: &TileSet, through: Through, run: impl FnOnce(&Plan) -> T) -> T {
    let steps = [Step::Row {
        set: 0,
        keys: through.keys.map(|_| 0),
        chain: None,
        map: ResampleMap::moved(0, 0),
        matrix: through.matrix.map(|_| 0),
        // Whole. 65534 copies the same bytes — a stored byte's step is 257
        // on this scale — so no test tells the two apart (mutant r04, 11-06).
        opacity: 65535,
        mode: NORMAL,
        masked: false,
    }];
    let plan = Plan {
        pages,
        sets: std::slice::from_ref(set),
        keys: through.keys.map_or(&[], std::slice::from_ref),
        matrices: through.matrix.map_or(&[], std::slice::from_ref),
        chains: &[],
        steps: &steps,
        mask: None,
        stamps: None,
        variant: 0,
    };
    run(&plan)
}

/// The tiles of the output the pixels `rect` of `surface` meet, the
/// format it is stored in and its first level as a walk's target
/// ([`Composite::show`]); none, saying why, for a rect not in it or a
/// format the composite stores none of.
fn shown_over(surface: &wgpu::Texture, rect: [u32; 4]) -> Option<(Vec<(i32, i32)>, &'static str, Target<'static>)> {
    let [left, top, right, bottom] = rect;
    if left >= right || top >= bottom || right > surface.width() || bottom > surface.height() {
        return fail(format!("{rect:?} is no rectangle of a {} × {} surface", surface.width(), surface.height()));
    }
    let Some(token) = storage_format(surface.format()) else {
        return fail(format!("the composite cannot store to {:?}", surface.format()));
    };
    let tiles: Vec<(i32, i32)> = (top / TILE..bottom.div_ceil(TILE))
        .flat_map(|row| (left / TILE..right.div_ceil(TILE)).map(move |column| (column as i32, row as i32)))
        .collect();
    // Its first level: a surface's one, a sheet's whole pixels, which its
    // halvings are made from (sheet.rs).
    let first = wgpu::TextureViewDescriptor { mip_level_count: Some(1), ..Default::default() };
    Some((tiles, token, Target::Surface(surface.create_view(&first))))
}

impl Composite {

    /// Composites `plan` onto the pixels `rect` of `surface` — [left, top,
    /// right, bottom), the output's pixels being the surface's own — and
    /// leaves the rest of it as it was, the other panels of an atlas;
    /// submits the work and returns how many passes it took. The screen is
    /// this with one row: the canvas's composite posed by the camera
    /// (gpu-canonical-store ④⑤); screens shown as a stack are this with a
    /// row for each, cut into passes under the one `budget`.
    ///
    /// 🚨IT DOES NOT WAIT — what hands the surface to Flutter does, off the
    /// thread that asked ([`Engine::done_then`], the app's screen texture):
    /// Flutter shows a surface without waiting on the engine's work — on
    /// Windows nothing tells either side the other is done
    /// (gpu-engine-feasibility ⑤), on Apple's Flutter waits on no GPU work
    /// of ours (the Apple bridge's ①), on Android it waits on an image's
    /// fence from API 33 only — so a surface handed over before the GPU is
    /// done shows what it held. What reads the surface back waits as a read
    /// does. ↩️It waited here, as the fill, the grid and the wave do, until
    /// a screen's frame was put up as the GPU finished it (🗣️유저
    /// 2026-11-12, a-float-in-hand-draws-the-frame-as-it-stands-Q2): 🔬on the
    /// Surface Pro 11 the UI thread waited here ≈19 ms of a frame's 22, a
    /// float dragged over the whole of S5 cut 352.
    pub(crate) fn show(
        &self,
        engine: &Engine,
        plan: &Plan,
        surface: &wgpu::Texture,
        rect: [u32; 4],
        budget: Budget,
    ) -> Option<usize> {
        let (tiles, token, target) = shown_over(surface, rect)?;
        self.walk(engine, plan, &tiles, rect.map(|edge| edge as i32), Some(token), &target, budget)
    }

    /// [`Composite::show`] encoded on `encoding` after what it holds, on
    /// the engine's thread: a show that is a part of one submit — a sheet
    /// laid and drawn (shown.rs).
    pub(crate) fn show_on(
        &self,
        encoding: &mut Encoding,
        engine: &Engine,
        plan: &Plan,
        surface: &wgpu::Texture,
        rect: [u32; 4],
        budget: Budget,
    ) -> Option<usize> {
        let (tiles, token, target) = shown_over(surface, rect)?;
        let extent = rect.map(|edge| edge as i32);
        self.walk_here(encoding, engine, plan, &tiles, extent, Some(token), &target, budget)
    }

    /// The surface's binding: past the plan, the work buffer and the pages
    /// — those it reads and those it puts on, which a surface's pass binds
    /// none of.
    fn surface_binding(&self) -> u32 {
        self.onto.end()
    }

    /// The pass for `wanted`'s output that reads maps of `wanted`'s modes,
    /// holds `wanted`'s levels and binds `wanted`'s pages: the one compiled
    /// for those — as many as [`Compiled::by_steps`] has of them — once a
    /// thread has made it, and until then one made that
    /// takes its plans ([`Passes::taking`]), or failing one the full one,
    /// for every mode and level, binding as many pages as the device lets
    /// — each the same bytes, slower — with how many pages the one it gives
    /// binds. A compile takes seconds where a frame takes milliseconds (1.7
    /// s to 6 s cold on this PC, 11-06), so no plan waits on one but an
    /// output's first: the full one ([`Self::full`]), as before passes came
    /// apart.
    ///
    /// 🔬NOT THE FULL ONE WHERE A PASS MADE TAKES THE PLAN (card
    /// the-galaxy-tab-canvas-went-slow-on-build-1095, 2026-12-11): the
    /// Galaxy Tab S9's GPU took 133 · 130 · 167 ms on the full pass where
    /// the pass of the plan's own took 10.9 · 36.2 · 64.0 (a screen read
    /// nearest at ×1.25, bilinear at ×0.8, the tent at ×0.63 off one page,
    /// `show_cost.rs`), and the full one stood in through each of its
    /// compiles, up to 510 ms there — at every plan binding another count
    /// of pages, each count its own pass then. ↩️The full one stood in
    /// for every pass not yet made.
    ///
    /// A pass a surface is shown by asks too, behind every pass asked for,
    /// for the one like it that reads in every mode a camera does
    /// ([`ResampleModes::CAMERA`]): a pinch that takes the camera past
    /// 100% or 50% asks for a pass of another mode, and finds that one
    /// made to stand in. 🗣️유저 2026-12-11 on a Galaxy Tab (the card
    /// above): 「터치로 줌 조작이 아이패드보다 1초늦게 따라오는듯」 — a
    /// session's first pinch into a mode found no pass made that reads it,
    /// and the full one stood in, 130 to 167 ms a frame there, through its
    /// own pass's compile.
    ///
    /// 🚨A PASS ASKS TOO, BEHIND EVERY PASS ASKED FOR, FOR THE ONE LIKE IT
    /// THAT TAKES ITS PLAN BINDING ONE PAGE MORE — the day the plan's
    /// ink first lies on another page: the next step's, where the plan
    /// binds all its own pass does. 🔬Card the-first-stroke-after-launch-
    /// holds-one-screen-61-ms-on-the-surface (브러시/렌더링 · 검증/서피스
    /// 12-15): a fresh launch's first stroke began a compile there — the
    /// debug window's 「full pass」 2 → 3, one or two kernels of 0.6–1.8 s —
    /// and its first frame held the screen 57–70 ms, the engine's thread
    /// 11–29 ms in a move and 11–20 in a show that take 2–4 ms where no
    /// compile runs; 90 s of rest before it changed none of it. In the test
    /// VM the plan of a second stroke asked for the tiles' pass binding two
    /// pages where all before bound one: another pass
    /// (`Compiled::pages`), and one binding a page more costs the Galaxy Tab
    /// next to nothing (36.2 → 36.6 ms, one page to two).
    ///
    /// 🚨A PASS ASKS TOO, BEHIND EVERY PASS ASKED FOR, FOR THE ONE LIKE IT
    /// THAT READS IN EVERY MODE ITS ROWS' MAPS READ IN ONCE THEY MOVE OFF
    /// WHOLE PIXELS (`once_moved`, [`ResampleModes::once_moved`]) — the
    /// pass its plan asks the day a copy first moves so. 🔬Card
    /// the-first-stretch-of-a-box-waits-for-the-lift-to-answer (검증/서피스 ·
    /// 캔버스 베이스 12-15): a box's first stretch after launch moved its
    /// picture 0.28 s later than the second (the press to the first move
    /// +394 ms against +119 on the Surface, S5_BA cut 352) — the held row's
    /// map, a copy as the box opened, read in the canvas's mode from that
    /// step on: a plan no pass made took, the debug window's 「made」 +3 and
    /// 「full pass」 +13 there. The app asks every row in the canvas's one
    /// mode (composite_tree_plan.dart's `sampling`), so the pass asked so is
    /// the stretch's own.
    ///
    /// 🚨A PICTURE'S PASS ASKS TOO, BEHIND EVERY PASS ASKED FOR, FOR THE ONE
    /// LIKE IT THAT LAYS WHAT STANDS STILL: what moves is a part of its plan
    /// — as many levels or fewer, reading in its modes or those they move
    /// into, off as many pages or fewer and the one of what stands still —,
    /// so it takes every step of a drag over the plan ([`Step::Still`]),
    /// which is walked whole till a pass does (still.rs): 0.6 to 1.8 s of a
    /// drag on the Galaxy Tab, its first.
    ///
    /// What is asked behind is compiled while the hand rests alone
    /// ([`CompilesApart::begin`]): a pass asked is a hand at work.
    fn pass(
        &self,
        engine: &Engine,
        wanted: Compiled,
        once_moved: ResampleModes,
    ) -> (wgpu::ComputePipeline, Compiled) {
        engine.apart.works();
        let widest = self.pages.per_pass();
        // One page more than the plan binds now, not than its pass does.
        let grown = Compiled { pages: wanted.pages + 1, ..wanted }.by_steps(widest);
        let wanted = wanted.by_steps(widest);
        let full = Compiled::full(wanted.surface, widest);
        if wanted == full {
            return (self.full(engine, wanted.surface), full);
        }
        let (made, begins) = self.passes.asked(wanted);
        let camera = Compiled { modes: wanted.modes.and(ResampleModes::CAMERA), ..wanted };
        if wanted.surface.is_some() && camera != full {
            self.passes.asked_behind(camera);
        }
        if grown != full {
            self.passes.asked_behind(grown);
        }
        let moved = Compiled { modes: wanted.modes.and(once_moved), ..wanted };
        if moved != full {
            self.passes.asked_behind(moved);
        }
        if wanted.surface.is_none() && !wanted.still {
            self.passes.asked_behind(Compiled { still: true, pages: grown.pages, ..moved });
        }
        if begins {
            self.apart.begin(engine);
        }
        if let Some(made) = made {
            return (made, wanted);
        }
        if let Some((taking, made)) = self.passes.taking(wanted) {
            return (made, taking);
        }
        engine.compiles.stood_in();
        (self.full(engine, wanted.surface), full)
    }

    /// The pass for `surface`'s output that takes any plan
    /// ([`Compiled::full`]), compiled where it is first asked for: the
    /// tiles' where the executor is made, and a surface's with it where
    /// the app has said what its screens are ([`Self::showing`]) — here,
    /// for an output it was not made with. ⛔Under no lock (`passes.rs`
    /// has why): made, then put in its output's cell.
    fn full(&self, engine: &Engine, surface: Option<&'static str>) -> wgpu::ComputePipeline {
        let (cell, full) = (self.fulls.cell(surface), Compiled::full(surface, self.pages.per_pass()));
        kept_or_made(&cell, || compile(engine, (&self.pages, &self.onto), full)).clone()
    }

    /// Waits for the thread compiling passes apart to end — and fails
    /// saying what it said, where it ended under a panic
    /// ([`Passes::broke`]).
    ///
    /// 🚨NEVER THE SHARED RIG'S: its thread ends once no test's plan has a
    /// pass to come, the latest asked made first, and a test that waited
    /// for it in the crate's whole run went red after its 600 s (관제
    /// 2026-12-25, in release alone: card a-tall-wave-warp-is-refused-by-
    /// the-engine-and-blanks-the-canvas). 🔬Surface Pro 11: compiling for
    /// 131 s of the 147 the composite's tests took. Told here at once.
    #[cfg(test)]
    pub(crate) fn settle(&self) {
        assert!(!tests::is_shared(self), "every test asks the shared rig for passes: wait on `apart()`");
        // Only a thread that never ends should fail here, never a slow one.
        let deadline = std::time::Instant::now() + std::time::Duration::from_secs(600);
        while self.passes.compiling() {
            assert!(std::time::Instant::now() < deadline, "a pass compiled apart never came");
            std::thread::sleep(std::time::Duration::from_millis(1));
        }
        if let Some(said) = self.passes.broken() {
            panic!("the thread compiling passes apart panicked: {said}");
        }
    }

    /// Walks `plan` over the output `tiles` in passes whose last puts each
    /// pixel to `target` — the output tiles, or a surface of the format
    /// `surface` names —, inside `extent` as it is and outside nothing or
    /// nowhere, and submits the work; returns how many passes it took.
    ///
    /// 🚨ON THE ENGINE'S THREAD, WHOEVER ASKS — as every run of the app's
    /// already is (abi.rs: each verb's body). The crate's tests asked on
    /// theirs, many at once on one device, and composites came out empty or
    /// in another test's colours, on the Surface alone and only so (🔬저장,
    /// engine-pictures-keep-to-pool-pages 2026-11-15 09:22: master 2/6 red,
    /// one test thread 2/2 green, a work buffer of each run's own still 1/4
    /// red). Walked here, 6/6 green under the same load (09:49). ⏳Why the
    /// device parts them is not known — wgpu's or the driver's — and not
    /// the app's to know while nothing of it records on two threads at once.
    ///
    /// ⚠️The red went on after this (posed-row-composite-tests-flicker-in-full-runs,
    /// 2026-11-16): what it keeps to is a device of a test's own at work
    /// beside the shared one — `testing::a_device_of_its_own` has the
    /// numbers —, and 6/6 at the rate it kept is what chance gives about one
    /// time in eleven. The walk stays here: the app's is.
    ///
    /// ITS ONE SUBMIT IS THE DOOR'S (H66, 2026-11-23): noted, and told of
    /// while the engine is timed, where the door asked for the walk —
    /// `run`, `run_onto`, `show`, each at its own line (`Queue::submit_by`,
    /// device.rs). A canvas composited and the screen drawn are two stages
    /// of a frame (took.rs), and the submit's own line told them as one.
    /// A walk on a body's encoding ([`Composite::run_on`]) is that body's
    /// submit's, told at the line that opened it (2026-12-02).
    #[track_caller]
    fn walk(
        &self,
        engine: &Engine,
        plan: &Plan,
        tiles: &[(i32, i32)],
        extent: [i32; 4],
        surface: Option<&'static str>,
        target: &Target,
        budget: Budget,
    ) -> Option<usize> {
        let by = Location::caller();
        engine.on_thread(|| {
            let mut encoding = Encoding::by(engine, by);
            let walked = self.walk_here(&mut encoding, engine, plan, tiles, extent, surface, target, budget);
            encoding.submit();
            walked
        })
    }

    /// `plan` walked within `budget` on this device, or refused by why not.
    fn checked(&self, plan: &Plan, budget: Budget) -> Option<()> {
        let pages_per_pass = budget.pages;
        if pages_per_pass == 0 || pages_per_pass > self.pages.per_pass() {
            return fail(format!(
                "{pages_per_pass} pages a pass; this device binds 1 to {}",
                self.pages.per_pass()
            ));
        }
        if !(2..=DEPTH).contains(&budget.levels) {
            return fail(format!("{} stack levels a pass; one holds 2 to {DEPTH}", budget.levels));
        }
        check_depth(
            plan.steps,
            plan.sets.len(),
            plan.keys.len(),
            plan.matrices.len(),
            plan.chains.len(),
        )?;
        check_mask(plan)
    }

    /// [`Composite::walk`] on the engine's thread, encoded on `encoding`
    /// after what it holds. A walk whose rows run first, or are gathered
    /// first, has them run by walks of their own: what `encoding` holds
    /// is submitted ahead of them, so they read what it encoded.
    ///
    /// 🚨WHERE ALL ITS TILES WOULD RUN ONE OVER MORE THAN A PAGE HOLDS, IT IS
    /// WALKED A RUN OF THEM AT A TIME ([`parts::within`]), each with the
    /// chains it asks (캔버스 베이스 2026-12-24, card
    /// a-tall-wave-warp-is-refused-by-the-engine-and-blanks-the-canvas).
    /// ↩️It was refused till then: a page holds 2048 tiles where a binding
    /// holds 128 MiB, and ink all over a pasteboard of three papers each way
    /// lies on more of them than that — any chain on it, a blur's too.
    ///
    /// 🚨A RUN THAT WOULD HAVE THE QUEUE HOLD TOO MUCH WAITS FOR THOSE BEFORE
    /// IT ([`parts::Run::waits`]).
    fn walk_here(
        &self,
        encoding: &mut Encoding,
        engine: &Engine,
        plan: &Plan,
        tiles: &[(i32, i32)],
        extent: [i32; 4],
        surface: Option<&'static str>,
        target: &Target,
        budget: Budget,
    ) -> Option<usize> {
        debug_assert!(engine.is_its_thread(), "a walk off the engine's thread");
        // A walk in no picture's making is a compose of its own ([`spares`]).
        let _composing = engine.spares.composing();
        self.checked(plan, budget)?;
        let pages_per_pass = budget.pages;
        if plan.runs_any_first() {
            let mut passes = 0;
            for run in runs_of(engine, plan, tiles, budget)? {
                encoding.submit();
                let parts::Run { tiles: run, parts, waits, .. } = run;
                if waits {
                    engine.wait()?;
                }
                let (pages, sets, steps, lent) = self.chained(engine, plan, &parts, budget)?;
                let plan = Plan {
                    pages: &pages,
                    sets: &sets,
                    chains: &[],
                    steps: &steps,
                    ..*plan
                };
                // The same door's still: its chains ran, and this is its walk.
                let (target, tiles) = (target.of(&run), &tiles[run]);
                passes += self.walk_here(encoding, engine, &plan, tiles, extent, surface, &target, budget)?;
                // Held till the walk that reads them is through: a buffer is
                // no spare while a walk has yet to read it ([`spares`]).
                // ⚠️No test tells this from letting go before that walk —
                // nothing takes one between the two; what the tests see is
                // `chained` holding each while the steps after it run.
                drop(lent);
            }
            return Some(passes);
        }
        let laid = lay(plan.steps, plan.sets, tiles, plan.pages.len(), pages_per_pass)?;
        if laid.iter().all(|each| each.pages.len() <= pages_per_pass) {
            return self.walk_laid(encoding, engine, plan, &laid, tiles, extent, surface, target, budget);
        }
        encoding.submit();
        let (pages, sets, laid) = self.gathered(engine, plan, laid, tiles, budget)?;
        let plan = Plan {
            pages: &pages,
            sets: &sets,
            ..*plan
        };
        self.walk_laid(encoding, engine, &plan, &laid, tiles, extent, surface, target, budget)
    }

    /// `laid` with each step reading more pages than a pass binds — a row
    /// under an output tile reaching them alone, a group of its own
    /// ([`grouped`]) — reading instead its row's tiles under that tile,
    /// gathered by [`Composite::copied`] onto a page past `plan`'s: the
    /// pages, the tile sets and the steps to walk. Nothing where a tile
    /// reaches more tiles than a page holds.
    fn gathered(
        &self,
        engine: &Engine,
        plan: &Plan,
        laid: Vec<Laid>,
        tiles: &[(i32, i32)],
        budget: Budget,
    ) -> Option<(Vec<wgpu::Buffer>, Vec<TileSet>, Vec<Laid>)> {
        let held = tiles_a_page(engine)?;
        let (mut pages, mut sets) = (plan.pages.to_vec(), plan.sets.to_vec());
        let mut gathered = Vec::with_capacity(laid.len());
        for mut each in laid {
            if each.pages.len() <= budget.pages {
                gathered.push(each);
                continue;
            }
            let Step::Row { set, map, .. } = &mut each.step else {
                return fail("only a row reads pages");
            };
            let mut live = each.live.iter().zip(tiles).filter(|(live, _)| **live);
            let (Some((_, &(column, row))), None) = (live.next(), live.next()) else {
                return fail("a step past a pass's pages is one output tile's");
            };
            let under = plan.sets[*set].read_for(*map, (column, row));
            // Row after row, as the set they make holds them.
            let read: Vec<(i32, i32)> = under.map(|(place, _)| place).collect();
            // ⚠️No test reaches this refusal (관제 11-06 21:18 asked why): a
            // page holds 2048 tiles at WebGPU's least binding, 128 MiB, more
            // where a device binds more, and no seam gives a pass a smaller
            // one. Past it, one output tile reads that many stored tiles — a
            // reduction past 1/45 a side over as much ink, 128 MiB of pages
            // to make in a test. It stands so such a row is refused, not
            // bound past what a binding holds.
            if read.len() > held {
                let reads = read.len();
                return fail(format!("a row reads {reads} tiles at once; a page holds {held}"));
            }
            let Ok(page) = u16::try_from(pages.len()) else {
                return fail("a gathered page is past what a plan names");
            };
            let copied = self.copied(engine, plan.pages, &plan.sets[*set], &read, budget)?;
            pages.push(copied.out);
            sets.push(placed_on(page, &read));
            *set = sets.len() - 1;
            each.pages = vec![page];
            gathered.push(each);
        }
        Some((pages, sets, gathered))
    }

    /// `plan`'s steps with every effect chain run, the innermost first, each
    /// the part of it in `parts` ([`parts::parts_of`]) — a step nothing is
    /// asked of left out —, and the pages and tile sets the steps then
    /// lay. A chained row's tiles over its
    /// chain's rectangle, as they are stored ([`Composite::copied`]), go
    /// through the chain and are laid as a set of their own. A chained
    /// buffer's steps — from its open to its close, their own chains run —
    /// are composited alone over its chain's rectangle, through the chain,
    /// and laid as one row in their place, unposed, at the close's opacity,
    /// mode and matrix — an adjustment's mix laid by its chain, against
    /// what it ran on ([`Op::Mix`]). ↩️A mix under whole was the walk's: a
    /// buffer of its own, the steps' tiles at the rest of the mix and what
    /// the chain put added by plus at the mix, each rounded to bytes —
    /// one mix law kept in two places, the chain's ops having none (I-226
    /// ②, 캔버스 베이스 2026-12-16). Alone with no edge: the walk holds a buffer
    /// whole and cuts only what a run puts to its extent. A lens blur's map
    /// drawn from the rows it reads (`MapTiles::Drawn`) is those rows drawn
    /// so over the chain's rectangle first, as they show by themselves.
    ///
    /// A buffer closed as a row ([`Step::CloseRow`]) is one so too, over
    /// its chain's rectangle, or over its own tiles where it names no
    /// chain — and is laid posed.
    /// But one over its own tiles whose row stands where the canvas does
    /// is none: its steps stay in the walk, closed there
    /// ([`Step::CloseInPlace`]).
    ///
    /// A chain whose hold keeps what it put over its rectangle is not run:
    /// that is laid, and a buffer's steps are not walked ([`held::HeldChains`]).
    /// A chain run under a hold is kept by it.
    fn chained(
        &self,
        engine: &Engine,
        plan: &Plan,
        parts: &[Option<Asked>],
        budget: Budget,
    ) -> Option<(Vec<wgpu::Buffer>, Vec<TileSet>, Vec<Step>, Vec<Lent>)> {
        let (mut pages, mut sets) = (plan.pages.to_vec(), plan.sets.to_vec());
        // What holds each buffer laid on `pages` below for the walk that
        // reads it ([`Lent`]): a page is the bare buffer. 🚨Each is held
        // from where it is made: let go of there, the next step run
        // would take it and write its own tiles over it.
        let mut lent: Vec<Lent> = Vec::new();
        let mut steps: Vec<Step> = Vec::with_capacity(plan.steps.len());
        // Where in `steps` each buffer open there was opened, and whether
        // on nothing.
        let mut opens: Vec<(usize, bool)> = Vec::new();
        let closes = closes_of(plan.steps);
        // A buffer whose chain's hold keeps what it put: its close, and that.
        let mut kept: Option<(usize, Lent)> = None;
        for (index, step) in plan.steps.iter().enumerate() {
            if kept.as_ref().is_some_and(|&(close, _)| index < close) {
                continue;
            }
            if let (Step::Open, Some(close)) = (step, closes[index])
                && parts[close].is_some()
                && let Some(made) = held_over(plan, &plan.steps[close])
            {
                kept = Some((close, made));
                continue;
            }
            match *step {
                // Closed where it is, its steps left in the walk
                // ([`Step::CloseInPlace`]) — but for one opened on the
                // buffer under it, which `made` refuses below.
                Step::CloseRow {
                    over: Over::Tiles(over),
                    map,
                    matrix,
                    opacity,
                    mode,
                } if map.stays() && matches!(opens.last(), Some(&(_, true))) => {
                    opens.pop();
                    steps.push(Step::CloseInPlace { over, matrix, opacity, mode });
                    continue;
                }
                _ if runs_first(step) => {}
                _ => {
                    match step.nesting() {
                        Nesting::Opens => opens.push((steps.len(), matches!(step, Step::Open))),
                        Nesting::Closes => {
                            opens.pop();
                        }
                        Nesting::Draws => {}
                    }
                    steps.push(*step);
                    continue;
                }
            }
            // Nothing of it is asked: it is left out, and with it the steps
            // of the buffer it closes.
            let Some(part) = &parts[index] else {
                if let Nesting::Closes = step.nesting()
                    && let Some((open, _)) = opens.pop()
                {
                    steps.truncate(open);
                }
                continue;
            };
            let (rect, chained) = (part.rect(), part.chain().map(|(chained, _)| chained));
            let found = match step {
                Step::Row { .. } => held_over(plan, step),
                _ => kept.take().map(|(_, made)| made),
            };
            let made = match found {
                Some(made) => made,
                None => {
                    // A step under a hold that keeps none of this chain
                    // ([`Op::Held`]): what the hold keeps under its number
                    // is let go of, so the app weighs nothing held there
                    // and meets the steps the next time.
                    if let Some(Chained { ops, held, .. }) = chained
                        && ops.iter().any(|op| matches!(op, Op::Held))
                    {
                        if let Some((held, id)) = held {
                            held.let_go(*id);
                        }
                        return fail("a step under a hold is run, and the hold keeps none of its chain");
                    }
                    let now = Plan { pages: &pages, sets: &sets, ..*plan };
                    let laying = (&mut opens, &mut steps);
                    let made = self.made(engine, &now, (index, step), part, laying, budget)?;
                    if let Some((held, id)) = chained.and_then(|chained| chained.held) {
                        held.keep(id, rect, made.clone());
                    }
                    made
                }
            };
            let put = laid_on(&mut pages, &mut sets, made.buffer().clone(), rect)?;
            lent.push(made);
            steps.push(unchained(*step, put));
        }
        Some((pages, sets, steps, lent))
    }

    /// What step `index`, `step`, of `plan` puts of the `part` asked of it,
    /// run ([`Composite::chained`]): a row's tiles as they are stored, or the
    /// steps of the buffer it closes — taken off the steps laid so far where
    /// the opens say it opened — composited alone, through its chain where
    /// it names one.
    fn made(
        &self,
        engine: &Engine,
        plan: &Plan,
        (index, step): (usize, &Step),
        part: &Asked,
        (opens, steps): (&mut Vec<(usize, bool)>, &mut Vec<Step>),
        budget: Budget,
    ) -> Option<Lent> {
        let read = tiles_of(part.rect());
        let chained = part.chain();
        // What it runs on is made where its chain reads it — one that puts
        // first reads none ([`live`]), but where it mixes against it.
        let reads_under = chained.is_none_or(|(chained, _)| {
            let live = live(&chained.ops);
            !matches!(live, [Op::Put(_), ..]) || lays_against(live, Against::Head)
        });
        // Kept by its hold, and more than is run at once: run as its own
        // output, a run of its tiles at a time.
        let in_runs = chained.is_some_and(|(chained, _)| parts::put_in_runs(plan, step, chained, budget));
        let under = match *step {
            Step::Row { .. } if in_runs => return self.in_runs(engine, plan, (step, &[]), &read, budget),
            Step::Row { set, .. } if reads_under => {
                let (set, stored) = (&plan.sets[set], Through::default());
                Some(self.copied_spare(engine, plan.pages, set, &read, stored, budget)?)
            }
            Step::Row { .. } => None,
            _ => {
                // A buffer opened on the one under it holds what is under
                // it, which its steps alone do not lay.
                let Some((open, true)) = opens.pop() else {
                    return fail(format!("step {index} runs a buffer opened on another"));
                };
                let alone = steps.split_off(open + 1);
                steps.truncate(open);
                if in_runs {
                    return self.in_runs(engine, plan, (step, &alone), &read, budget);
                }
                let plan = Plan {
                    chains: &[],
                    steps: &alone,
                    ..*plan
                };
                if reads_under { Some(self.run_spare(engine, &plan, &read, budget)?) } else { None }
            }
        };
        match chained {
            Some(chained) => self.through(engine, plan, chained, under, &read, budget),
            None => under,
        }
    }

    /// What the chain `step` names puts over all its rectangle, `read` — a
    /// buffer's of the steps `drawn` —, a run of those tiles at a time, each
    /// holding what is left of `budget.together` beside them all
    /// ([`Composite::walk_here`]).
    fn in_runs(
        &self,
        engine: &Engine,
        plan: &Plan,
        (step, drawn): (&Step, &[Step]),
        read: &[(i32, i32)],
        budget: Budget,
    ) -> Option<Lent> {
        let (chains, steps) = parts::alone(plan.chains, step, drawn);
        let plan = Plan { chains: &chains, steps: &steps, ..*plan };
        self.run_spare(engine, &plan, read, budget.beside(read.len() as u64))
    }

    /// `under` — tiles over `chained`'s rectangle, `read` — through its ops:
    /// the tiles the last put. Each map a lens blur reads from rows is
    /// those rows drawn alone over the rectangle first, as they show by
    /// themselves — their own chains run. `whole` is the rectangle of the
    /// chain it is a part of (`Part::whole`).
    fn through(
        &self,
        engine: &Engine,
        plan: &Plan,
        (chained, whole): (&Chained, TileRect),
        under: Option<Lent>,
        read: &[(i32, i32)],
        budget: Budget,
    ) -> Option<Lent> {
        let live = live(&chained.ops);
        let mut drawn = Vec::with_capacity(live.len());
        for op in live {
            let Some(rows) = op.map_rows() else {
                drawn.push(None);
                continue;
            };
            if reads_drawn_maps(rows, plan.chains) {
                return fail("a chain reads a map whose rows read a map");
            }
            let plan = Plan { steps: rows, ..*plan };
            drawn.push(Some(self.run_spare(engine, &plan, read, budget)?));
        }
        let ops = with_drawn(live, &drawn);
        // A chain reads its tiles and puts others: what it read stays.
        let stored = Stored { pages: plan.pages, sets: plan.sets };
        self.chains(engine).run(engine, self, stored, under, (chained.rect, whole), &ops)
    }

    /// The output tiles one submit holds of a walk of `steps` steps that
    /// `lays` lays ([`tiles_a_submit`]): a step at what it was measured to
    /// cost that pass (step_cost.rs), or the full one till it is, which no
    /// pass is dearer than — or [`UNTOLD_STEPS`]' worth where neither is
    /// known.
    ///
    /// ↩️Every pass's step at the main PC's dearest, 361 charges, till
    /// 2026-12-19: submits meant to keep the device 100 ms kept the Galaxy
    /// Tab 423 and 751 by the full one (공통 12-18), and would have twice
    /// what they were meant to by one compiled for every way a map is read.
    fn a_submit(&self, engine: &Engine, lays: Compiled, steps: usize) -> usize {
        let full = Compiled::full(None, self.pages.per_pass());
        let charges = self.passes.charges(lays).or_else(|| self.passes.charges(full));
        match (Pace::known(engine), charges) {
            (Some(pace), Some(charges)) => tiles_a_submit(pace, steps, charges),
            _ => (UNTOLD_STEPS / steps.max(1)).max(1),
        }
    }

    /// [`Composite::walk`] from the steps as `lay` laid them.
    fn walk_laid(
        &self,
        encoding: &mut Encoding,
        engine: &Engine,
        plan: &Plan,
        laid: &[Laid],
        tiles: &[(i32, i32)],
        extent: [i32; 4],
        surface: Option<&'static str>,
        target: &Target,
        budget: Budget,
    ) -> Option<usize> {
        let page_count = plan.pages.len();
        let batches = cut(laid, budget.pages, budget.levels)?;
        let laid = &spared(laid, &batches, tiles);
        let mut written =
            plan_words(laid, &batches, plan.sets, plan.keys, plan.matrices, tiles, page_count);
        // One level at least: a walk starts on one.
        let levels = batches.iter().fold(1, |most, batch| most.max(batch.levels()));
        let masked = laid.iter().any(|each| masked_map(&each.step).is_some());
        let windowed = self.windowed.load(Ordering::Relaxed);
        let normal = laid.iter().all(|each| laid_in_normal(&each.step));
        let outlined = laid.iter().any(|each| outlined(&each.step));
        let matted = laid.iter().any(|each| matches!(each.step, Step::CloseMatte { .. } | Step::CloseMixed { .. }));
        // One page at least: a walk binds the pages of one batch or more.
        let pages = batches.iter().fold(1, |most, batch| most.max(batch.pages.len()));
        let variant = plan.variant;
        let modes = written.modes;
        let still = laid.iter().any(|each| matches!(each.step, Step::Still { .. }));
        let wanted =
            Compiled { surface, modes, levels, masked, windowed, normal, outlined, matted, still, pages, variant };
        let (pipeline, lays) = match budget.by {
            Some(by) if by == Compiled::full(surface, self.pages.per_pass()) => (self.full(engine, surface), by),
            Some(by) => match self.passes.made(by) {
                Some(made) if by.takes(&wanted) => (made, by),
                _ => return fail(format!("{by:?}, not made or not one that takes {wanted:?}")),
            },
            None => self.pass(engine, wanted, written.once_moved),
        };
        let pipeline = &pipeline;
        let onto_still = matches!(target, Target::Still { .. });
        // ⛔NOT BY THE FULL PASS, which compiles the read of what stands still
        // out — and where it would lay that, laying it costs more than it
        // ever saves (step_cost.rs): the caller walks its plan whole, till a
        // pass that takes this one is made ([`still::Still::lay`]).
        if (still || onto_still) && lays == Compiled::full(surface, self.pages.per_pass()) {
            return None;
        }
        // The stack is kept between passes only; one pass keeps none — but
        // where what stands still is the stack's bottom level, kept.
        let between = batches.len() - usize::from(!onto_still);
        let kept = batches[..between]
            .iter()
            .map(|batch| batch.depth_out as u64 + 1)
            .max()
            .unwrap_or(0);
        // The last pass puts its output where it goes itself — each tile
        // on its place, a surface's pixels on the surface —, so `work`
        // holds the stack between passes and the mask's rows alone.
        let held = kept * 2 * TILE_TEXELS * 4;
        let band = plan.mask.map_or(0, Mask::per_tile);
        let mut chunk =
            tiles_a_pass(engine, held + band, 0)?.min(budget.tiles).min(tiles.len().max(1));
        // A run's own out is bound a run's part at a time: no more of its
        // tiles than a binding holds.
        if let Target::Tiles { .. } = target {
            chunk = chunk.min(tiles_a_page(engine)?);
        }
        // A run no more than one submit holds.
        let a_submit = self.a_submit(engine, lays, laid.len());
        chunk = chunk.min(a_submit);
        if chunk == 0 {
            return fail("a budget of no tiles a pass");
        }
        let rows: Option<Vec<i32>> =
            plan.mask.map(|_| tiles.iter().map(|&(_, row)| row).collect());
        // An output tile binds the page it is put on: a picture's, at its
        // place; a run's own out is none of the pool's.
        let onto_page = |tile: usize| match target {
            Target::Placed(onto) => Some(onto.at[tile].page),
            Target::Tiles { .. } | Target::Surface(_) | Target::Still { .. } => None,
        };
        let per_pass = self.onto.per_pass();
        let runs = runs((0..tiles.len()).map(onto_page), rows.as_deref(), per_pass, chunk);
        // The output tiles' places, past the plan's words.
        let places_at = (written.words.len() / 4) as u32;
        if !matches!(target, Target::Surface(_)) {
            written.words.extend(le_bytes(&places_of(target, &runs)));
        }
        // The mask's rows each run reads through the maps of the steps laid
        // under it: the rows its tiles span where those maps move nothing —
        // what each tile's share above reserves — and more or fewer under a
        // pose.
        let maps: Vec<ResampleMap> =
            laid.iter().filter_map(|each| masked_map(&each.step)).collect();
        let bands: Vec<Range<u32>> = runs
            .iter()
            .map(|(run, _)| {
                plan.mask.map_or(0..0, |mask| read_band(mask, &maps, &tiles[run.clone()]))
            })
            .collect();
        let banded = plan.mask.map_or(0, |mask| {
            let row_bytes = u64::from(mask.size.stride()) * 4;
            bands.iter().map(|rows| u64::from(rows.end - rows.start) * row_bytes).max().unwrap_or(0)
        });
        let size = chunk as u64 * held + banded;
        // ⚠️No test reaches this: a pose would have to read more of its mask
        // than a binding holds past the stack — a 128 MiB binding is a mask
        // of 128 MiB of rows.
        if size > room(engine) {
            return fail(format!("a pass's masked steps read {banded} bytes of their mask"));
        }
        let [left, top, right, bottom] = extent.map(|edge| edge as u32);
        // Where a run's mask rows lie in `work`, past the stack its tiles
        // keep between passes.
        let mask_at = |tiles: usize| kept * 2 * TILE_TEXELS * tiles as u64;
        // Each pass's own words — a batch's over a run — on the plan
        // ([`passes_on_the_plan`]), one buffer for the walk.
        let pass_words: Vec<Vec<u32>> = runs
            .iter()
            .zip(&bands)
            .flat_map(|((run, _), rows)| {
                let batches = &batches;
                let shape = plan.mask.map_or([0; 6], |mask| {
                    [
                        mask_at(run.len()) as u32,
                        mask.size.width,
                        rows.len() as u32,
                        mask.size.stride(),
                        mask.at.0 as u32,
                        (mask.at.1 + rows.start as i32) as u32,
                    ]
                });
                batches.iter().enumerate().map(move |(index, batch)| {
                    let mut words = vec![
                        (batch.begin) as u32,
                        batch.end as u32,
                        batch.depth_in as u32,
                        u32::from(index == 0),
                        u32::from(index == batches.len() - 1 && !onto_still),
                        written.tiles_at + written.tile_words * run.start as u32,
                        written.tile_words,
                        run.len() as u32,
                        places_at + run.start as u32,
                        written.tables_at + (index * page_count) as u32,
                        batch.base as u32,
                        left,
                        top,
                        right,
                        bottom,
                    ];
                    words.extend(shape);
                    words
                })
            })
            .collect();
        let mut on_the_plan = Vec::new();
        let starts = passes_on_the_plan(engine, written.words.len() / 4, &mut on_the_plan, &pass_words);
        written.words.extend(le_bytes(&on_the_plan));
        let steps = engine.plans.of_words(encoding, &written.words);
        let mut passes_words = starts.into_iter().zip(&pass_words);
        // A binding holds something, even where nothing waits.
        let work = engine.work.of(engine, size.max(16));
        let mut passes = 0;
        // The output tiles encoded since the walk's last submit.
        let mut in_submit = 0;
        for ((run, bound_onto), rows) in runs.into_iter().zip(bands) {
            let (first_tile, chunk_tiles) = (run.start, run.len());
            if in_submit > 0 && in_submit + chunk_tiles > a_submit {
                encoding.submit_now();
                in_submit = 0;
            }
            in_submit += chunk_tiles;
            let encoder = encoding.encoder();
            if let Some(mask) = plan.mask {
                let (plane, bytes) = mask.rows(&rows);
                if !bytes.is_empty() {
                    let length = bytes.end - bytes.start;
                    encoder.copy_buffer_to_buffer(plane, bytes.start, &work, mask_at(chunk_tiles) * 4, length);
                }
            }
            let dispatches: Vec<Encoded> = batches
                .iter()
                .zip(passes_words.by_ref())
                .map(|(batch, (at, words))| {
                    let at = at as u64 * 4;
                    let own = range(&steps, at..at + words.len() as u64 * 4);
                    let mut bound = whole(&[(1, &steps), (2, &work)]);
                    bound.push(wgpu::BindGroupEntry { binding: 0, resource: own });
                    let pages = batch.pages.iter().map(|&page| &plan.pages[usize::from(page)]);
                    bound.extend(self.pages.entries(pages).into_iter().take(lays.pages));
                    match target {
                        Target::Placed(onto) => {
                            let on = bound_onto.iter().map(|&page| &onto.pages[usize::from(page)]);
                            bound.extend(self.onto.entries(on));
                        }
                        Target::Tiles { onto, first } => {
                            let part = [first + first_tile, first + run.end].map(|tile| tile as u64 * TILE_BYTES);
                            bound.extend(self.onto.resources([range(onto, part[0]..part[1])]));
                        }
                        // Puts on no page: its pixels stay in `work`.
                        Target::Still { .. } => bound.extend(self.onto.resources([])),
                        Target::Surface(view) => bound.push(wgpu::BindGroupEntry {
                            binding: self.surface_binding(),
                            resource: wgpu::BindingResource::TextureView(view),
                        }),
                    }
                    let groups = (TILE / 16, TILE / 16, chunk_tiles as u32);
                    Encoded { pipeline, bound, groups }
                })
                .collect();
            encode_on(engine, encoder, &dispatches);
            passes += dispatches.len();
            if let Target::Still { onto, first } = target {
                let a_tile = 2 * TILE_BYTES;
                let (at, length) = ((first + first_tile) as u64 * a_tile, chunk_tiles as u64 * a_tile);
                encoder.copy_buffer_to_buffer(&work, 0, onto, at, length);
            }
        }
        Some(passes)
    }
}

/// Where each output tile of `runs` is put (to_tiles.wgsl's `put`), a word
/// a tile in their order: the k of the page it goes on among those its run
/// binds, over the slot it takes there — a picture's place in the pool
/// (`Target::Placed`), or its own in its run's part of the out
/// (`Target::Tiles`). `runs` binds the page of every tile it holds.
fn places_of(target: &Target, runs: &[(Range<usize>, Vec<u16>)]) -> Vec<u32> {
    let place = |run: &Range<usize>, bound: &[u16], tile: usize| match target {
        Target::Placed(onto) => {
            let at = onto.at[tile];
            let k = bound.iter().position(|&page| page == at.page).unwrap_or_default();
            (k as u32) << 16 | u32::from(at.slot)
        }
        Target::Tiles { .. } | Target::Surface(_) | Target::Still { .. } => (tile - run.start) as u32,
    };
    runs.iter().flat_map(|(run, bound)| run.clone().map(move |tile| place(run, bound, tile))).collect()
}

/// What compiles a composite's passes apart: the passes asked for, and the
/// pages a pass binds — what its thread takes with it, and what a rest
/// wakes for the passes asked behind ([`GoesOnAtRest`]).
struct CompilesApart {
    passes: Arc<Passes>,
    pages: Pages,
    onto: Pages,
}

impl CompilesApart {
    /// Compiles the passes asked for and not made, the latest asked first,
    /// on a thread of its own that ends once none is left. One thread, one
    /// pass at a time: it takes one core from the frames, whatever a session
    /// asks for at once — a tablet has few. The latest first, as the plan on
    /// screen now is the one likeliest to be asked again; which goes first
    /// changes only when each is made, and no test sees it.
    ///
    /// Each waits its turn behind what the app compiles ahead for a hand
    /// (`Apart`, in `device.rs`): no one waits for a pass of a plan's own.
    /// Those asked behind, for no plan now, wait for the hand to rest — the
    /// law and its card are at `Apart`'s head —, and so does what a step
    /// costs those made ([`Composite::charges`]).
    fn begin(self: &Arc<Self>, engine: &Engine) {
        let (making, timed) = (Arc::clone(self), Composite::of(self));
        let make = move |engine: &Engine, wanted| compile(engine, (&making.pages, &making.onto), wanted);
        compiles_apart(engine, Arc::clone(&self.passes), make, move |engine, made, goes_on| {
            timed.window(made.windowed);
            timed.charges(engine, made, goes_on)
        });
    }
}

impl GoesOnAtRest for CompilesApart {
    fn rests(self: Arc<Self>, engine: &Engine) {
        if self.passes.begins_at_rest() {
            self.begin(engine);
        }
    }
}

/// What a composite pass is compiled for: where it puts its pixels — the
/// output tiles, or a surface of the format `surface` names —, the R1
/// modes its plan's maps hold, the rest compiled out (resample.wgsl), the
/// stack levels its plan's passes reach, whether it lays a step under the
/// plan's mask (composite.wgsl's `composite_with_mask`), whether its
/// tents read through a workgroup's window (`composite_with_window`,
/// [`Composite::window`]), whether every step it lays lays in normal
/// (`composite_normal_only`, [`laid_in_normal`]), whether it lays a step
/// over or cut to an outline (`composite_with_outlines`, [`outlined`]),
/// whether it cuts one by a matte or mixes one with what it was opened on
/// (`composite_with_mattes`), whether it lays what stands still
/// (`composite_with_still`, [`Step::Still`]), the most pages a pass of its
/// plan binds ([`Pages::fewer`]), and the variant it is made under
/// (`composite_variant`, [`Plan::variant`]).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) struct Compiled {
    surface: Option<&'static str>,
    modes: ResampleModes,
    levels: usize,
    masked: bool,
    windowed: bool,
    normal: bool,
    /// 🔬AN OUTLINE'S COVER IS COMPILED IN WHERE A STEP OF ITS PLAN READS ONE
    /// (card playback-over-green-frames-is-slow-on-the-tab, 2026-12-13): the
    /// Galaxy Tab S9 took a plan of a row and its paper, no outline in it,
    /// 11.7–11.9 ms of its GPU before an outline told the pixels it covers
    /// whole ([`Outline::inner`]) and 12.3–12.4 after, the cover's code
    /// grown in a pass that never ran it (a painted 4K canvas onto 3090 ×
    /// 2041 at × 1, three turns of each about).
    outlined: bool,
    matted: bool,
    still: bool,
    /// 🔬THE PAGES A PASS BINDS ARE COMPILED IN (card
    /// the-galaxy-tab-canvas-went-slow-on-build-1095, 2026-12-11): each is
    /// a case of every word the pass reads, and the Galaxy Tab S9's Adreno
    /// 740 pays for the cases, not for the pages — a screen read bilinear
    /// at ×0.8 off a row on one page or on two took 36.2 and 36.6 ms of its
    /// GPU compiled for one and for two, 50.0 compiled for the 16 it binds;
    /// the tent at ×0.63 64.2 and 64.0 against 89.2 (`show_cost.rs`'s
    /// scenes, the picture over the whole screen). ↩️Every pass bound as
    /// many as the device lets. ⚠️Not the dab's one page or the widest
    /// (dab/mod.rs's `Dabs`): those are compiled before a stroke runs on
    /// them, these apart with the full one standing in, as the levels are.
    /// By steps, though, and not each count its own ([`Compiled::by_steps`]).
    pages: usize,
    /// Its plan's composite variant ([`Plan::variant`]).
    variant: u32,
}

impl Compiled {
    /// The pass for `surface`'s output that takes any plan: every mode,
    /// every level, masked steps, every blend, outlines, mattes, no window, the
    /// `widest` pages the device lets a pass bind — what stands in for a
    /// plan's own while it compiles, the window's too. ⛔Any but one that
    /// lays what stands still ([`Composite::walk_laid`] has why).
    fn full(surface: Option<&'static str>, widest: usize) -> Self {
        Self {
            surface,
            modes: ResampleModes::ALL,
            levels: DEPTH,
            masked: true,
            windowed: false,
            normal: false,
            outlined: true,
            matted: true,
            still: false,
            pages: widest,
            variant: 0,
        }
    }

    /// It binding the next of 1, 3, 7, 15 and so on, one less than a power of
    /// two of pages, or the `widest`: what is asked for in place of a pass
    /// for each count.
    ///
    /// 🔬EACH COUNT WAS ITS OWN, AND A PICTURE THAT GROWS CAME TO THEM ALL
    /// (card a-new-builds-first-day-makes-each-shader-under-the-hand,
    /// 2026-12-26): in an evening of drawing the user's app made forty-four
    /// passes it had not met, up to 8.8 s of a CPU each, and of the 64 it had
    /// asked for most were told apart by this alone — the canvas's own on the
    /// screen for thirteen counts from 1 to 15. By steps those 64 are 34.
    ///
    /// 🔬ONE LESS THAN A POWER OF TWO, FOR THE COST LEAPS AT 8 AND AT 16
    /// (검증/메인PC 2026-12-29, the Galaxy Tab S9's Adreno 740, `show_cost.rs`):
    /// the tent at × 0.63 off five pages took 109 ms of its GPU by a pass of
    /// 5, 6 or 7, 127–129 by one of 8 to 15 and 146 by one of 16; bilinear at
    /// × 0.8 leaps between 8 and 9 alone. By the powers of two a plan of five
    /// pages paid for the leap past it, and those 64 were 39.
    fn by_steps(self, widest: usize) -> Self {
        Self { pages: ((self.pages + 1).next_power_of_two() - 1).min(widest), ..self }
    }

    /// Whether this pass composites `wanted`'s plans, the same bytes as
    /// their own pass does, as the full one does any plan's: of the same
    /// output and variant, reading every mode `wanted` reads, holding as
    /// many levels or more, laying under the mask where `wanted` does or
    /// more, through a window only where `wanted` does, in normal alone
    /// only where `wanted` does, reading outlines, cutting by mattes and
    /// reading what stands still
    /// where `wanted` does or more, binding as many pages or more.
    fn takes(&self, wanted: &Self) -> bool {
        self.surface == wanted.surface
            && self.variant == wanted.variant
            && self.modes.reads(wanted.modes)
            && self.levels >= wanted.levels
            && (self.masked || !wanted.masked)
            && (!self.windowed || wanted.windowed)
            && (!self.normal || wanted.normal)
            && (self.outlined || !wanted.outlined)
            && (self.matted || !wanted.matted)
            && (self.still || !wanted.still)
            && self.pages >= wanted.pages
    }
}

/// The thread [`CompilesApart::begin`] starts: each pass `passes` has
/// asked for and not made — those asked behind while the hand rests
/// ([`Passes::next`]) —, made by `make`, and what a step costs each of a
/// plan's `timed` at a rest, till none is left — or till one of the two
/// panics, which ends it as no pass left does and says what it said
/// ([`Passes::broke`]): a panic is not left to end the thread unheard.
/// `timed` goes on while the hand rests: one cut short is timed at the next
/// rest, and one the device would not time, never again.
fn compiles_apart(
    engine: &Engine,
    passes: Arc<Passes>,
    make: impl Fn(&Engine, Compiled) -> wgpu::ComputePipeline + Send + 'static,
    timed: impl Fn(&Engine, Compiled, &dyn Fn() -> bool) -> Result<Option<u32>, CutShort> + Send + 'static,
) {
    let engine = engine.clone();
    std::thread::spawn(move || loop {
        engine.apart.wait();
        let Some(next) = passes.next(|| engine.apart.resting()) else {
            return;
        };
        let done = catch_unwind(AssertUnwindSafe(|| match next {
            Next::Make(wanted) => passes.put(wanted, make(&engine, wanted)),
            Next::Recall(file) => passes.recalled(&asked_before::read(&file)),
            Next::Remember(file, said) => asked_before::write(&file, &said),
            Next::Time(made) => {
                if let Ok(charges) = timed(&engine, made, &|| engine.apart.resting()) {
                    passes.cost(made, charges);
                }
            }
        }));
        if let Err(panic) = done {
            return passes.broke(&*panic);
        }
    });
}

/// What the composite's own passes are made of, as one number: their WGSL,
/// what the crate is built with (Cargo.lock: naga and wgpu-hal write what
/// DXC and the driver are handed), and `by`, whose they are — so that a run
/// whose number is another finds none of its passes in the folder that keeps
/// them (`platform::keep_shaders`), or not all.
///
/// ⚠️Not DXC's own version, which only a run on Windows could ask: one that
/// comes alone, with nothing else changed, is made under the hand as before.
fn made_of(reads: &Pages, onto: &Pages, by: &[&str]) -> u64 {
    let mut hash = FNV_START;
    for surface in [None, Some("bgra8unorm")] {
        for source in sources(reads, onto, Compiled::full(surface, reads.per_pass())) {
            hash = fnv1a(hash, source.as_bytes());
        }
    }
    by.iter().fold(fnv1a(hash, &BUILT_WITH.to_le_bytes()), |hash, whose| fnv1a(hash, whose.as_bytes()))
}

const BUILT_WITH: u64 = fnv1a(FNV_START, include_bytes!("../../../Cargo.lock"));

const FNV_START: u64 = 0xcbf2_9ce4_8422_2325;

/// FNV-1a, 64 bits: the same on every machine and every Rust, so a number
/// one build keeps is another's to compare.
const fn fnv1a(mut hash: u64, bytes: &[u8]) -> u64 {
    let mut at = 0;
    while at < bytes.len() {
        hash = (hash ^ bytes[at] as u64).wrapping_mul(0x0100_0000_01b3);
        at += 1;
    }
    hash
}

/// The composite pass binding `compiled`'s count of the pages it reads
/// ([`Pages::fewer`]) and the pages it puts on, reading maps of
/// `compiled`'s modes alone, holding its levels and putting each pixel by
/// its output's `put`: to_tiles.wgsl's, or to_surface.wgsl's for its
/// surface's format, the surface bound past the pages it puts on.
fn compile(engine: &Engine, (reads, onto): (&Pages, &Pages), compiled: Compiled) -> wgpu::ComputePipeline {
    let sources = sources(reads, onto, compiled);
    let sources: Vec<&str> = sources.iter().map(|source| &**source).collect();
    let [blend, pick, nearest, bilinear] = compiled.modes.constants();
    let masked = ("composite_with_mask", f64::from(u8::from(compiled.masked)));
    let windowed = ("composite_with_window", f64::from(u8::from(compiled.windowed)));
    let normal = ("composite_normal_only", f64::from(u8::from(compiled.normal)));
    let outlined = ("composite_with_outlines", f64::from(u8::from(compiled.outlined)));
    let matted = ("composite_with_mattes", f64::from(u8::from(compiled.matted)));
    let still = ("composite_with_still", f64::from(u8::from(compiled.still)));
    let variant = ("composite_variant", f64::from(compiled.variant));
    // The float division is the blend's switch, which the composite's
    // variant 6 throws (composite.wgsl's VARIANT_FLOAT_DIVISION).
    let by_float = ("blend_divides_by_float", f64::from(u8::from(compiled.variant == FLOAT_DIVISION)));
    // Its window is written before it is read (composite.wgsl's
    // stage_row).
    let constants =
        [blend, pick, nearest, bilinear, masked, windowed, normal, outlined, matted, still, variant, by_float];
    pipeline_unzeroed(engine, &sources, "composite", &constants)
}

/// The WGSL [`compile`] compiles `compiled`'s pass of.
fn sources(reads: &Pages, onto: &Pages, compiled: Compiled) -> [Cow<'static, str>; 14] {
    let output = match compiled.surface {
        None => include_str!("to_tiles.wgsl").to_string(),
        Some(token) => include_str!("to_surface.wgsl")
            .replace("__BINDING__", &onto.end().to_string())
            .replace("__FORMAT__", token),
    };
    let pages = reads.fewer(compiled.pages).stored() + "\n" + &onto.source();
    let body = include_str!("composite.wgsl")
        .replace("//__OUTPUT__", &output)
        // Time, not bytes: a walk never reaches past the levels its batches
        // do, so no test sees this; GPU timestamps do (a 1080p composite of
        // one copied row, 11-06: 132 µs of GPU holding 8 levels, 79 one).
        .replace("__DEPTH__", &compiled.levels.to_string());
    [
        ISQRT_WGSL.into(),
        BLEND_WGSL.into(),
        WIDE_WGSL.into(),
        RESAMPLE_WGSL.into(),
        TILE_WGSL.into(),
        KEY_WGSL.into(),
        MATRIX_WGSL.into(),
        PREMULTIPLY_WGSL.into(),
        LUMA_WGSL.into(),
        BYTE_WGSL.into(),
        OUTLINE_WGSL.into(),
        STILL_WGSL.into(),
        pages.into(),
        body.into(),
    ]
}

/// Whether `step` reads an outline's cover (composite.wgsl's
/// `composite_with_outlines`): a quadrilateral, or a cut to one.
fn outlined(step: &Step) -> bool {
    matches!(step, Step::Quad { .. } | Step::Within { .. })
}

/// Whether `step` lays in no mode but normal (composite.wgsl's
/// `composite_normal_only`): a row, a close and a close in place laid in
/// normal, and every step that lays in no mode of its own — the eraser's
/// and plus are modes as any other.
fn laid_in_normal(step: &Step) -> bool {
    match *step {
        Step::Row { mode, .. }
        | Step::Close { mode, .. }
        | Step::CloseRow { mode, .. }
        | Step::CloseInPlace { mode, .. } => mode == NORMAL,
        _ => true,
    }
}

/// composite.wgsl's VARIANT_FLOAT_DIVISION: the variant that takes the
/// blend's divisions through the float unit, its pixels right.
const FLOAT_DIVISION: u32 = 6;

/// Fails where a step is masked and the plan has no mask, or where the
/// mask's plane holds less than its box.
fn check_mask(plan: &Plan) -> Option<()> {
    let masked = plan.steps.iter().position(|step| masked_map(step).is_some());
    match (plan.mask, masked) {
        (Some(mask), _) => mask.checked(),
        (None, Some(index)) => fail(format!("step {index} is masked and the plan has no mask")),
        (None, None) => Some(()),
    }
}

/// The effect chain a step names: a row's, or a buffer's close's.
fn chain_of(step: &Step) -> Option<usize> {
    match *step {
        Step::Row { chain, .. } => chain,
        Step::Close { chain, .. } => chain,
        Step::CloseRow { over: Over::Chain(chain), .. } => Some(chain),
        _ => None,
    }
}

/// The runs the output `tiles` of `plan` are laid in ([`parts::within`]).
///
/// 🚨WHERE ONE HOLDS MORE THAN RUNS ARE CUT TO, THE OS IS ASKED FOR ITS
/// BYTES FIRST, and the plan refused where it does not give them: a device
/// that makes buffers past its budget goes, and every picture on it with it
/// (card a-tall-wave-warp-is-refused-by-the-engine-and-blanks-the-canvas,
/// 관제 2026-12-25). The spares kept count among what is used, so before it
/// is refused they are let go of and asked once more. The first run holds
/// the most, and those after it are laid on what it let go of.
fn runs_of<'a>(
    engine: &Engine,
    plan: &Plan<'a>,
    tiles: &[(i32, i32)],
    budget: Budget,
) -> Option<Vec<parts::Run<'a>>> {
    let a_page = tiles_a_page(engine)?;
    let runs = parts::within(plan, tiles, Budget { chained: budget.chained.min(a_page), ..budget })?;
    let holds = runs.first().map_or(0, |run| run.holds);
    let takes = || {
        let told = match budget.memory_instead {
            Some(instead) => Some(instead(engine)),
            None => platform::video_memory(&engine.adapter),
        };
        told.is_none_or(|memory| platform::within_budget(memory.used, memory.budget, holds * TILE_BYTES))
    };
    if holds <= budget.together || takes() {
        return Some(runs);
    }
    engine.spares.let_go();
    engine.wait()?;
    if takes() { Some(runs) } else { fail(format!("{holds} tiles at once are past what the device has left")) }
}

/// Whether the walk runs `step` before it lays the plan
/// ([`Composite::chained`]): one naming an effect chain, or a buffer
/// closed as a row.
fn runs_first(step: &Step) -> bool {
    chain_of(step).is_some() || matches!(step, Step::CloseRow { .. })
}

/// What names what the chain `step` names puts: the rectangle it runs
/// over, its hold, and the number it is kept under there — none where the
/// step names no chain of the plan, or its chain no hold.
fn named_hold<'a>(plan: &Plan<'a>, step: &Step) -> Option<(TileRect, &'a HeldChains, u32)> {
    let chained = plan.chains.get(chain_of(step)?)?;
    let (held, number) = chained.held?;
    Some((chained.rect, held, number))
}

/// What the hold of the chain `step` names keeps of it, over the chain's
/// rectangle; none where it names no chain or none held.
fn held_over(plan: &Plan, step: &Step) -> Option<Lent> {
    let (rect, held, number) = named_hold(plan, step)?;
    held.over(number, rect)
}

/// For each step that opens a buffer, the step that closes it, if one does.
fn closes_of(steps: &[Step]) -> Vec<Option<usize>> {
    let mut closes = vec![None; steps.len()];
    let mut opens = Vec::new();
    for (index, step) in steps.iter().enumerate() {
        match step.nesting() {
            Nesting::Opens => opens.push(index),
            Nesting::Closes => {
                if let Some(open) = opens.pop() {
                    closes[open] = Some(index);
                }
            }
            Nesting::Draws => {}
        }
    }
    closes
}

/// The first step of `plan` whose chain a hold is named for and keeps
/// nothing of yet ([`Composite::run_a_chain`]), of those `parts` ask — none
/// in a buffer whose own hold keeps what it put: nothing walks that one's
/// steps ([`Composite::chained`]).
fn first_left(plan: &Plan, parts: &[Option<Asked>], closes: &[Option<usize>]) -> Option<usize> {
    let mut at = 0;
    while let Some(step) = plan.steps.get(at) {
        let is_held = |at: usize| held_over(plan, &plan.steps[at]).is_some();
        if let Some(close) = closes[at].filter(|&close| parts[close].is_some() && is_held(close)) {
            at = close;
        } else if parts[at].is_some() && named_hold(plan, step).is_some() && !is_held(at) {
            return Some(at);
        }
        at += 1;
    }
    None
}

/// Whether `steps` name a chain whose lens blur reads a map drawn from
/// rows ([`Op::reads_rows`]) — what a map's rows never do: a map's own blur map is not read
/// (🗣️I-132-Q22 a; the app's `namingNoRow` takes it off the rows it
/// draws), and one that were would be drawn again under it, without end
/// where it read its own reader.
fn reads_drawn_maps(steps: &[Step], chains: &[Chained]) -> bool {
    let reads = |chained: &Chained| chained.ops.iter().any(Op::reads_rows);
    steps.iter().filter_map(chain_of).filter_map(|at| chains.get(at)).any(reads)
}

/// `put` — tiles over `rect` — on a page past `pages`, laid as a tile set
/// past `sets`: that set. Nothing where the page is past what a plan names.
fn laid_on(
    pages: &mut Vec<wgpu::Buffer>,
    sets: &mut Vec<TileSet>,
    put: wgpu::Buffer,
    rect: TileRect,
) -> Option<usize> {
    let Ok(page) = u16::try_from(pages.len()) else {
        return fail("a chain's page is past what a plan names");
    };
    pages.push(put);
    sets.push(laid_as(rect, page));
    Some(sets.len() - 1)
}

/// What chained `step` lays once its chain has put tile set `set`: a row
/// from that set, as it was posed; a buffer's close a row of it, unposed,
/// at the close's opacity, mode and matrix; a buffer closed as a row that
/// row, posed.
fn unchained(step: Step, set: usize) -> Step {
    match step {
        Step::Row {
            keys,
            map,
            matrix,
            opacity,
            mode,
            masked,
            ..
        } => Step::Row {
            set,
            keys,
            chain: None,
            map,
            matrix,
            opacity,
            mode,
            masked,
        },
        Step::Close {
            opacity,
            mode,
            matrix,
            ..
        } => Step::Row {
            set,
            keys: None,
            chain: None,
            map: ResampleMap::moved(0, 0),
            matrix,
            opacity,
            mode,
            masked: false,
        },
        Step::CloseRow {
            map,
            matrix,
            opacity,
            mode,
            ..
        } => Step::Row {
            set,
            keys: None,
            chain: None,
            map,
            matrix,
            opacity,
            mode,
            masked: false,
        },
        other => other,
    }
}

/// The map of a step laid under the plan's mask — a masked row's, or a
/// range mark's — which takes canvas pixels to where it reads the mask.
fn masked_map(step: &Step) -> Option<ResampleMap> {
    match *step {
        Step::Row { map, masked: true, .. } | Step::Mark { map, .. } => Some(map),
        _ => None,
    }
}

/// The rows of `mask`'s box that `maps` read over the output `tiles`: where
/// each lands those tiles' pixels — in its step's own space, as the app
/// reads a selection on a posed row in the row's artwork (piece_landing.dart
/// `regionInArtworkSpace`, 09-25 a-marquee-on-a-posed-row) — or every row
/// where one lands them by a homography. A copy reads the rows it moves to,
/// so a landing, whose maps take nothing anywhere, reads its tiles' own.
fn read_band(mask: &Mask, maps: &[ResampleMap], tiles: &[(i32, i32)]) -> Range<u32> {
    let side = i64::from(TILE);
    let [mut x0, mut y0, mut x1, mut y1] = [i64::MAX, i64::MAX, i64::MIN, i64::MIN];
    for &(column, row) in tiles {
        let (x, y) = (i64::from(column) * side, i64::from(row) * side);
        [x0, y0, x1, y1] = [x0.min(x), y0.min(y), x1.max(x + side), y1.max(y + side)];
    }
    let (mut top, mut bottom) = (i64::MAX, i64::MIN);
    for map in maps {
        let Some([_, from, _, to]) = map.reads(x0, y0, x1, y1) else {
            return 0..mask.size.height;
        };
        (top, bottom) = (top.min(from), bottom.max(to));
    }
    let row = |y: i64| (y - i64::from(mask.at.1)).clamp(0, i64::from(mask.size.height)) as u32;
    if top >= bottom {
        return 0..0;
    }
    row(top)..row(bottom)
}

/// Fails unless every buffer the steps open is closed, none is closed that
/// was not opened, every step names a tile set, a key chain, a matrix and an
/// effect chain there are, no row names both keys and an effect chain, no
/// buffer mixes its chain past whole, and every checker has cells and a
/// grid within an outline's reach ([`Outline::REACH`]).
fn check_depth(
    steps: &[Step],
    sets: usize,
    keys: usize,
    matrices: usize,
    chains: usize,
) -> Option<()> {
    let mut depth = 0usize;
    for (index, step) in steps.iter().enumerate() {
        match *step {
            Step::Row { set, .. } | Step::Still { set } if set >= sets => {
                return fail(format!("step {index} lays tile set {set} of {sets}"));
            }
            Step::Row {
                keys: Some(chain), ..
            } if chain >= keys => {
                return fail(format!("step {index} keys by chain {chain} of {keys}"));
            }
            Step::Row {
                matrix: Some(matrix), ..
            }
            | Step::Close {
                matrix: Some(matrix), ..
            }
            | Step::CloseRow {
                matrix: Some(matrix), ..
            }
            | Step::CloseInPlace {
                matrix: Some(matrix), ..
            } if matrix >= matrices => {
                return fail(format!("step {index} runs matrix {matrix} of {matrices}"));
            }
            Step::Row {
                chain: Some(chain), ..
            }
            | Step::Close {
                chain: Some(chain), ..
            }
            | Step::CloseRow {
                over: Over::Chain(chain),
                ..
            } if chain >= chains => {
                return fail(format!("step {index} runs effect chain {chain} of {chains}"));
            }
            Step::Quad {
                paint: Paint::Checker { cell, origin, .. },
                ..
            } if cell <= 0 || origin.iter().any(|q| q.unsigned_abs() > Outline::REACH) => {
                return fail(format!("step {index} lays a checker of cells {cell}/256 px from {origin:?}"));
            }
            // Both run on the stored pixels before the pose, so neither
            // order would be the plan's: a chain's key runs are its ops.
            Step::Row {
                keys: Some(_),
                chain: Some(_),
                ..
            } => {
                return fail(format!("step {index} names keys and an effect chain"));
            }
            _ => {}
        }
        match step.nesting() {
            Nesting::Opens => depth += 1,
            Nesting::Closes if depth == 0 => {
                return fail(format!("step {index} closes a buffer that is not open"));
            }
            Nesting::Closes => depth -= 1,
            Nesting::Draws => {}
        }
    }
    if depth != 0 {
        return fail(format!("{depth} buffers are left open"));
    }
    Some(())
}

/// `steps` as the GPU takes them: a row with the pages of the tiles its
/// pose reads for the output tiles — a copied row once for each page, any
/// other pose once for each group of them ([`grouped`]) — and not at all
/// where it reads none; each live on the output tiles where it reads a
/// stored tile on its pages.
fn lay(
    steps: &[Step],
    sets: &[TileSet],
    tiles: &[(i32, i32)],
    page_count: usize,
    pages_per_pass: usize,
) -> Option<Vec<Laid>> {
    let mut laid = Vec::new();
    let mut reads = Reads::default();
    for step in steps {
        let read = match *step {
            Step::Row { set, map, .. } => Some((set, map)),
            Step::Still { set } => Some((set, ResampleMap::moved(0, 0))),
            _ => None,
        };
        let Some((set, map)) = read else {
            // Any other step is live on every tile, till the walk takes a
            // buffer closed where it is off the tiles it lays nothing on
            // ([`spared`]): the tiles its close lays its row on are in the
            // step's own words ([`plan_words`]).
            laid.push(Laid {
                step: *step,
                pages: Vec::new(),
                live: vec![true; tiles.len()],
            });
            continue;
        };
        // The pages each output tile reads.
        reads.clear();
        for &tile in tiles {
            let start = reads.pages.len();
            for (_, at) in sets[set].read_for(map, tile) {
                if usize::from(at.page) >= page_count {
                    return fail(format!("tile set {set} names page {}", at.page));
                }
                if !reads.pages[start..].contains(&at.page) {
                    reads.pages.push(at.page);
                }
            }
            reads.ends.push(reads.pages.len());
        }
        if map.is_copy() {
            let mut pages: Vec<u16> = reads.pages.clone();
            pages.sort_unstable();
            pages.dedup();
            laid.extend(pages.into_iter().map(|page| Laid {
                step: *step,
                pages: vec![page],
                live: (0..reads.tiles()).map(|tile| reads.of(tile).contains(&page)).collect(),
            }));
        } else {
            laid.extend(grouped(*step, &reads, pages_per_pass));
        }
    }
    Some(laid)
}

/// Whether the tile at `column`, `row` is one of `rect`'s.
fn holds(rect: TileRect, (column, row): (i32, i32)) -> bool {
    let across = i64::from(column) - i64::from(rect.x0);
    let down = i64::from(row) - i64::from(rect.y0);
    (0..i64::from(rect.columns)).contains(&across) && (0..i64::from(rect.rows)).contains(&down)
}

/// `laid` with the steps of each buffer closed where it is
/// ([`Step::CloseInPlace`]), from its open to its close, live on no output
/// tile where the close lays nothing: a tile its row does not hold, or one
/// where nothing in it makes a pixel — every row in it dead there
/// ([`lay`]), and no step in it that makes one of none: a solid, a mark, a
/// quadrilateral, a clip's base, a close through a colour matrix, its own
/// too. A buffer opened on nothing is nothing still through any other step
/// (an open, a close with no matrix, an atop, a mix: blend.wgsl lays nothing
/// of nothing on nothing; a cut to an outline), and a close where it is lays
/// what shows something (composite.wgsl). The tile's pixels then walk none
/// of it (composite.wgsl's next_walked).
///
/// 🚨WHAT A TILE DOES NOT HOLD ITS PIXELS DO NOT WALK (card
/// a-transform-drag-over-folder-rows-draws-a-frame-in-a-third-of-a-second,
/// 2026-11-30): a row a hand holds something over opens and closes a
/// buffer on every output tile of its picture — the canvas's, all of them
/// — while its cel holds a few. ↩️The close's bit was the tiles its row
/// holds and its open was live everywhere, so every pixel opened, walked
/// and closed every such buffer.
///
/// A buffer one of `batches` opens and another closes stays live on every
/// tile: a pass holds the levels its steps say ([`cut`]), walked or not —
/// its close asks which tiles its row holds itself (composite.wgsl's
/// step_holds).
fn spared(laid: &[Laid], batches: &[Batch], tiles: &[(i32, i32)]) -> Vec<Laid> {
    let mut laid = laid.to_vec();
    let mut open: Vec<usize> = Vec::new();
    for close in 0..laid.len() {
        match laid[close].step.nesting() {
            Nesting::Opens => open.push(close),
            Nesting::Draws => {}
            Nesting::Closes => {
                // A plan's buffers are closed in order ([`Composite::checked`]).
                let Some(opened) = open.pop() else { continue };
                let Step::CloseInPlace { over, matrix, .. } = laid[close].step else { continue };
                if !batches.iter().any(|batch| batch.begin <= opened && close < batch.end) {
                    continue;
                }
                // Whether nothing stays nothing through every step in it
                // but a row.
                let still = matrix.is_none()
                    && laid[opened + 1..close].iter().all(|each| match each.step {
                        Step::Row { .. }
                        | Step::Open
                        | Step::OpenCopy
                        | Step::CloseAtop
                        | Step::CloseMixed { .. }
                        | Step::Within { .. } => true,
                        Step::Close { matrix, .. } => matrix.is_none(),
                        _ => false,
                    });
                for (tile, &at) in tiles.iter().enumerate() {
                    let drawn = |each: &Laid| matches!(each.step, Step::Row { .. }) && each.live[tile];
                    let made = !still || laid[opened + 1..close].iter().any(drawn);
                    if !(holds(over, at) && made) {
                        for each in &mut laid[opened..=close] {
                            each.live[tile] = false;
                        }
                    }
                }
            }
        }
    }
    laid
}

/// The pages each output tile of a walk reads under one row's pose
/// ([`lay`]), every tile's after the one before it in one list — the
/// tile's own `pages[ends[tile - 1]..ends[tile]]` ([`Reads::of`]) — kept
/// for every row of the walk.
///
/// 🔬A LIST FOR EACH TILE WAS A WALK'S LAYING (브러시/렌더링 2026-12-02):
/// one made for each output tile at each row, a compose's laying took 105
/// µs a walk — 0.4 ms of each step of a drag over S5_BA cut 352, BG-1 ·
/// Conte · TAP turned, on the main PC in a quiet window. Laid in one list,
/// and the passes' words on the plan ([`passes_on_the_plan`]), the compose
/// door took 59 to 108 ms over the drag's 60 steps (median 86) against 72
/// to 127 (median 97) — nine runs of each, in turn, in one window.
#[derive(Default)]
struct Reads {
    pages: Vec<u16>,
    ends: Vec<usize>,
}

impl Reads {
    /// None read yet, by any tile — what each list keeps of its room.
    fn clear(&mut self) {
        self.pages.clear();
        self.ends.clear();
    }

    /// How many output tiles it reads for.
    fn tiles(&self) -> usize {
        self.ends.len()
    }

    /// The pages output tile `tile` reads.
    fn of(&self, tile: usize) -> &[u16] {
        let start = tile.checked_sub(1).map_or(0, |before| self.ends[before]);
        &self.pages[start..self.ends[tile]]
    }
}

/// A row in a pose other than a copy, laid once for each group of the
/// output tiles that read it, `reads` being the pages each reads: a tile
/// joins the first group whose pages and its own a pass of `pages_per_pass`
/// binds, or starts one. A pixel reads around where it lands, so a tile's
/// pages are never parted; one tile reading more than a pass binds is a
/// group of its own, which the walk reads gathered ([`Composite::gathered`]).
fn grouped(step: Step, reads: &Reads, pages_per_pass: usize) -> Vec<Laid> {
    let mut groups: Vec<Laid> = Vec::new();
    for tile in 0..reads.tiles() {
        let read = reads.of(tile);
        if read.is_empty() {
            continue;
        }
        let joins = groups.iter().position(|group| {
            let fresh = read.iter().filter(|page| !group.pages.contains(page)).count();
            group.pages.len() + fresh <= pages_per_pass
        });
        let k = joins.unwrap_or_else(|| {
            groups.push(Laid {
                step,
                pages: Vec::new(),
                live: vec![false; reads.tiles()],
            });
            groups.len() - 1
        });
        let group = &mut groups[k];
        for &page in read {
            if !group.pages.contains(&page) {
                group.pages.push(page);
            }
        }
        group.live[tile] = true;
    }
    groups
}

/// `laid` cut into passes, in order. A pass ends where the next step would
/// bind more than `pages_per_pass` pages, or reach outside the `levels`
/// stack levels it holds — opening past the top, or closing onto a level
/// under its base. The next pass then holds the levels around the depth
/// there. None where one step reads more pages than a pass binds.
fn cut(laid: &[Laid], pages_per_pass: usize, levels: usize) -> Option<Vec<Batch>> {
    let mut batches = Vec::new();
    let mut batch = Batch {
        begin: 0,
        end: 0,
        base: 0,
        depth_in: 0,
        depth_out: 0,
        high: 0,
        pages: Vec::new(),
    };
    let mut depth = 0usize;
    for (index, each) in laid.iter().enumerate() {
        if each.pages.len() > pages_per_pass {
            return fail(format!(
                "a row reads {} pages at once; a pass binds {pages_per_pass}",
                each.pages.len()
            ));
        }
        let fresh = each.pages.iter().filter(|page| !batch.pages.contains(page)).count();
        // The levels the step reads and writes, lowest and highest.
        let (low, high) = match each.step.nesting() {
            Nesting::Opens => (depth, depth + 1),
            Nesting::Closes => (depth - 1, depth),
            Nesting::Draws => (depth, depth),
        };
        let outside = low < batch.base || high >= batch.base + levels;
        if batch.pages.len() + fresh > pages_per_pass || outside {
            // Half the levels under the depth, but never so low that `high`
            // is past the top. Half is at least one, so `low` is held too.
            let base = if outside {
                depth
                    .saturating_sub(levels / 2)
                    .max((high + 1).saturating_sub(levels))
            } else {
                batch.base
            };
            batch.end = index;
            batch.depth_out = depth;
            let next = Batch {
                begin: index,
                end: index,
                base,
                depth_in: depth,
                depth_out: depth,
                // Its first step reaches this high at least.
                high: depth,
                pages: Vec::new(),
            };
            batches.push(std::mem::replace(&mut batch, next));
        }
        batch.high = batch.high.max(high);
        for &page in &each.pages {
            if !batch.pages.contains(&page) {
                batch.pages.push(page);
            }
        }
        match each.step.nesting() {
            Nesting::Opens => depth += 1,
            Nesting::Closes => depth -= 1,
            Nesting::Draws => {}
        }
    }
    batch.end = laid.len();
    batch.depth_out = depth;
    batches.push(batch);
    Some(batches)
}

/// The plan buffer's words, where its output tiles start and how many words
/// each takes, where its passes' tables of pages start, one after another,
/// the R1 modes its rows' maps hold and those they read in once they move
/// off whole pixels ([`Poses`]).
struct PlanWords {
    words: Vec<u8>,
    tiles_at: u32,
    tile_words: u32,
    tables_at: u32,
    modes: ResampleModes,
    once_moved: ResampleModes,
}

/// What the steps read past their own words, put after the colour matrices
/// from the plan's word `at` on — each row's and range mark's R1 map, each
/// quadrilateral's outline — the R1 modes the maps hold, and those they
/// read in once they move off whole pixels, the copies' too.
struct Poses {
    at: u32,
    words: Vec<u32>,
    modes: ResampleModes,
    once_moved: ResampleModes,
}

impl Poses {
    /// `words` put among the poses: where they start in the plan.
    fn put(&mut self, words: &[u32]) -> u32 {
        let at = self.at + self.words.len() as u32;
        self.words.extend_from_slice(words);
        at
    }

    /// A step's map put among the poses, the modes it holds kept.
    fn posed(&mut self, map: &ResampleMap) -> u32 {
        let pose = map.words();
        self.modes = self.modes.with(&pose);
        self.once_moved = self.once_moved.once_moved(map);
        self.put(&pose)
    }
}

/// The steps, then each tile set's map, the key chains — an empty list,
/// then each chain's list (how many runs, where each is) and its runs —
/// the colour matrices, each step's pose ([`Poses`]), each pass's table of
/// pages — for every page of the pool the binding holding it, or NO_PAGE —
/// and the output tiles: each its column and row, then a bit a step, step k
/// bit k % 32 of word k / 32, set where the step is live there.
fn plan_words(
    laid: &[Laid],
    batches: &[Batch],
    sets: &[TileSet],
    keys: &[KeyChain],
    matrices: &[[u32; MATRIX_WORDS]],
    tiles: &[(i32, i32)],
    page_count: usize,
) -> PlanWords {
    let mut words: Vec<u32> = Vec::with_capacity(laid.len() * STEP_WORDS);
    let maps_at = (laid.len() * STEP_WORDS) as u32;
    let mut map_at = Vec::with_capacity(sets.len());
    let mut maps: Vec<u32> = Vec::new();
    for set in sets {
        map_at.push(maps_at + maps.len() as u32);
        maps.extend(set.tiles.iter().map(|tile| tile.map_or(NO_TILE, TileAt::word)));
    }
    let chains_at = maps_at + maps.len() as u32;
    // The empty list also keeps the plan from being empty, as a storage
    // binding must hold something.
    let mut chains: Vec<u32> = vec![0];
    let mut chain_at = Vec::with_capacity(keys.len());
    for chain in keys {
        let list_at = chains_at + chains.len() as u32;
        chain_at.push(list_at);
        chains.push(chain.runs.len() as u32);
        let mut run_at = list_at + 1 + chain.runs.len() as u32;
        for run in &chain.runs {
            chains.push(run_at);
            run_at += run.len() as u32;
        }
        for run in &chain.runs {
            chains.extend(run);
        }
    }
    let matrices_at = chains_at + chains.len() as u32;
    let poses_at = matrices_at + (matrices.len() * MATRIX_WORDS) as u32;
    let matrix_at = |matrix: Option<usize>| {
        matrix.map_or(NO_MATRIX, |at| matrices_at + (at * MATRIX_WORDS) as u32)
    };
    let none = ResampleModes::default();
    let mut poses = Poses { at: poses_at, words: Vec::new(), modes: none, once_moved: none };
    for each in laid {
        let step = match each.step {
            Step::Row {
                set,
                keys,
                // Run before the walk ([`Composite::chained`]): none is left.
                chain: _,
                map,
                matrix,
                opacity,
                mode,
                masked,
            } => {
                let pose_at = poses.posed(&map);
                let pages = || each.pages.iter().copied().map(u32::from);
                let tiles = &sets[set];
                [
                    0,
                    mode,
                    opacity,
                    pages().min().expect("a laid row has its pages"),
                    pages().max().expect("a laid row has its pages"),
                    map_at[set],
                    tiles.x0 as u32,
                    tiles.y0 as u32,
                    tiles.columns,
                    tiles.rows,
                    pose_at,
                    keys.map_or(chains_at, |chain| chain_at[chain]),
                    u32::from(masked),
                    matrix_at(matrix),
                ]
            }
            Step::Open => [1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
            Step::OpenOpaque => [2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
            Step::OpenCopy => [12, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
            Step::CloseMixed { share } => [13, 0, share, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
            Step::Close {
                opacity,
                mode,
                matrix,
                chain: _,
            } => [3, mode, opacity, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, matrix_at(matrix)],
            Step::CloseAtop => [4, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
            Step::CloseMatte { luminance, inverted } => {
                [10, u32::from(luminance), u32::from(inverted), 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
            }
            Step::CloseRow { .. } => {
                unreachable!("run before the walk ([`Composite::chained`]): none is left")
            }
            // The tiles it lays its row on (composite.wgsl's step_holds).
            Step::CloseInPlace {
                over,
                matrix,
                opacity,
                mode,
            } => {
                let (x0, y0) = (over.x0 as u32, over.y0 as u32);
                let matrix = matrix_at(matrix);
                [7, mode, opacity, x0, y0, over.columns, over.rows, 0, 0, 0, 0, 0, 0, matrix]
            }
            Step::Solid {
                colour,
                rect: [left, top, right, bottom],
            } => {
                let [left, top, right, bottom] = [left, top, right, bottom].map(|edge| edge as u32);
                [5, colour, left, top, right, bottom, 0, 0, 0, 0, 0, 0, 0, 0]
            }
            // Its map and its mask where a row keeps them (composite.wgsl's
            // mark_colour and step_sampled read both), and how far it lies
            // whole past that (stored_texel).
            Step::Mark { map, shift: [x, y], past } => {
                let [left, top, right, bottom] = past.map(|edge| edge as u32);
                [6, x as u32, y as u32, left, top, right, bottom, 0, 0, 0, poses.posed(&map), 0, 1, 0]
            }
            // Its paint, then where its outline is among the poses.
            Step::Quad { paint, outline } => quad_step(Some(paint), &outline, poses.put(&outline.words())),
            Step::Within { outline } => quad_step(None, &outline, poses.put(&outline.words())),
            // Its tiles, as a row's (composite.wgsl's tile_entry).
            Step::Still { set } => {
                let pages = || each.pages.iter().copied().map(u32::from);
                let (first, last) = (pages().min(), pages().max());
                let TileSet { x0, y0, columns, rows, .. } = sets[set];
                [
                    11,
                    0,
                    0,
                    first.expect("what is laid has its pages"),
                    last.expect("what is laid has its pages"),
                    map_at[set],
                    x0 as u32,
                    y0 as u32,
                    columns,
                    rows,
                    0,
                    0,
                    0,
                    NO_MATRIX,
                ]
            }
        };
        words.extend(step);
    }
    words.extend(maps);
    words.extend(chains);
    words.extend(matrices.iter().flatten());
    words.extend(poses.words);
    let tables_at = words.len() as u32;
    for batch in batches {
        words.extend(page_table(&batch.pages, page_count));
    }
    let tiles_at = words.len() as u32;
    let masks = laid.len().div_ceil(32);
    for (tile, &(column, row)) in tiles.iter().enumerate() {
        words.extend([column as u32, row as u32]);
        let mut mask = vec![0u32; masks];
        for (k, each) in laid.iter().enumerate() {
            mask[k / 32] |= u32::from(each.live[tile]) << (k % 32);
        }
        words.extend(mask);
    }
    PlanWords {
        words: le_bytes(&words),
        tiles_at,
        tile_words: 2 + masks as u32,
        tables_at,
        modes: poses.modes,
        once_moved: poses.once_moved,
    }
}
