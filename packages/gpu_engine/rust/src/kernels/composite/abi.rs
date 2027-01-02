//! The executor's C ABI (screen-on-the-engine 2a, 2b): the app builds a
//! plan call by call — each tile set, key chain, colour matrix, effect
//! chain and its ops, blur map and step one call, so the plan's layout is
//! written here alone and nowhere in Dart — and runs it over output tiles,
//! shows it onto a surface, or composites it onto a canvas's screen
//! (screen.rs) that the camera shows (screen-on-the-engine c6). The plan
//! is checked where it runs
//! ([`Composite`]'s walk), as one built in Rust is; a call checks only the
//! indices it adds to — a chain's or a key chain's —, which no plan holds.
//!
//! The fill range's mark is laid under a mask the app keeps on the GPU
//! ([`MaskPlane`]) — made once, for as long as the range lasts, and named
//! by each plan that marks it (flip lane ⓐ-3). ⏳A row laid under the
//! plan's mask (R28's `masked`) has no call yet.

#[cfg(test)]
pub(crate) mod tests;

use std::sync::atomic::{AtomicI64, AtomicU64, AtomicUsize, Ordering};
use std::sync::{Arc, Mutex, PoisonError, RwLock, RwLockReadGuard, Weak};

use crate::device::{Engine, Sent, hands_bytes, let_go, let_go_bytes, let_go_unwaited, posted_of};
use crate::fail;
use crate::kernels::chain::{Against, ChainRead, Chained, LensSince, MapTiles, Op, Put};
use crate::kernels::effects::blur::{Hands, TileRect};
use crate::kernels::effects::blur::{Edge, Paper};
use crate::kernels::effects::blur::boxed::BoxWay;
use crate::kernels::effects::blur::extreme::ExtremeWay;
use crate::kernels::effects::blur::gaussian::Way;
use crate::kernels::effects::blur::median::Median;
use crate::kernels::effects::blur::mosaic::Mosaic;
use crate::kernels::effects::blur::ways::Blur;
use crate::kernels::effects::blur::colour::Colour;
use crate::kernels::effects::blur::lays::Lays;
use crate::kernels::effects::blur::iris::{Focus, Iris};
use crate::kernels::effects::blur::lens::{BlurMap, Lens, Light, MapChannel};
use crate::kernels::effects::blur::line::LinePass;
use crate::kernels::effects::blur::told::Told;
use crate::kernels::effects::{KEYS_PER_RUN, KeyRun, MATRIX_WORDS, matrix_words};
use crate::kernels::mask::{Mask, MaskBox};
use crate::kernels::dab::abi::told_body;
use crate::kernels::plugin::{GivenUp, PluginMade};
use crate::kernels::pool::{Lying, Pool, Stamps, Taken, Weighs, told_by};
use crate::kernels::shared::{Counted, ResampleMap, ResampleMode, words_buffer};
use crate::platform::surface_format;
use crate::told::Listener;

use super::held::{HeldChains, held_bytes};
use super::kept::Kept;
use super::line::{Dashes, Lines, Part};
use super::screen::{Camera, Screen, ShowStep};
use super::shown::{Shown, walked};
use super::{
    Composite, Composited, KeptSet, KeyChain, Lent, Named, Nesting, Outline, Over, Paint, Plan, Step,
    TILE_BYTES, TileSet, WHOLE,
};

/// A plan as the app builds it: what [`Plan`] borrows, owned. It names
/// the pool's slots and holds none of them: build it, and run it before
/// the pool lets those slots go (캔버스 베이스 패널, 11-07 22:30).
#[derive(Default)]
pub(crate) struct Planned {
    sets: Vec<KeptSet>,
    body: Arc<Body>,
    weighed: Weighed,
}

/// How a plan lays its tile sets: every part of it but them — one, for the
/// plans that are one plan over other sets ([`gpu_engine_plan_again`]).
#[derive(Default)]
struct Body {
    keys: Vec<KeyChain>,
    matrices: Vec<[u32; MATRIX_WORDS]>,
    chains: Vec<PlannedChain>,
    maps: Vec<PlannedMap>,
    steps: Vec<Step>,
    mask: Option<MaskPlane>,
}

/// The tiles a picture of a plan was weighed as ([`gpu_engine_plan_weigh`]):
/// written on the engine's thread, read on its caller's once that body has
/// told it ([`gpu_engine_plan_weighed`]) — -1 before any, and where it
/// could not be weighed.
struct Weighed(AtomicI64);

impl Default for Weighed {
    fn default() -> Self {
        Self(AtomicI64::new(-1))
    }
}

/// A mask the app keeps on the GPU: a plane of bytes (mask.wgsl's layout)
/// over the box `size` whose top-left pixel is `at` — the fill range's, in
/// the space of the row it lies on (fill_range_mark.dart).
#[derive(Clone)]
pub(crate) struct MaskPlane {
    plane: wgpu::Buffer,
    at: (i32, i32),
    size: MaskBox,
}

impl MaskPlane {
    /// `plane` — bytes over `size` whose top-left pixel is `at`, of
    /// `engine` — kept for the app, counted among its masks until it lets
    /// it go ([`gpu_engine_mask_free`]).
    pub(crate) fn kept(engine: &Engine, plane: wgpu::Buffer, at: (i32, i32), size: MaskBox) -> *mut MaskPlane {
        engine.hands_counted(MaskPlane { plane, at, size }, Counted::among(&MASK_BYTES, size.bytes()))
    }

    /// `bytes` — a byte a pixel, row after row, the app's `Uint8List` as it
    /// is — over `size` whose top-left pixel is `at`, laid on `engine`'s
    /// thread.
    pub(crate) fn of(engine: &Engine, bytes: &[u8], at: (i32, i32), size: MaskBox) -> Self {
        let usage = wgpu::BufferUsages::STORAGE | wgpu::BufferUsages::COPY_SRC;
        Self { plane: words_buffer(engine, "mask", &size.words_of(bytes), usage), at, size }
    }

    pub(crate) fn mask(&self) -> Mask<'_> {
        Mask { plane: &self.plane, at: self.at, size: self.size }
    }
}

/// An effect chain as the app builds it: its ops, a lens blur's with its
/// map's index of the plan's, the rectangle they run over and the hold
/// that keeps what it puts, under the number the app gives it, if any.
struct PlannedChain {
    ops: Vec<(Op<'static>, Option<usize>)>,
    rect: TileRect,
    held: Option<(HeldChains, u32)>,
}

/// A blur map as the app names it ([`BlurMap`]), what it is read from
/// owned.
struct PlannedMap {
    tiles: MapFrom,
    channel: MapChannel,
    focus: Focus,
}

/// What a blur map is read from: the tiles a run put, or the steps it is
/// drawn from.
enum MapFrom {
    Laid(Lent),
    Drawn(Vec<Step>),
}

impl Planned {
    /// How it lays, to be added to — which one laid again no longer is
    /// ([`gpu_engine_plan_again`]).
    fn adds(&mut self) -> &mut Body {
        Arc::get_mut(&mut self.body).expect("a plan laid again is added to no more")
    }

    /// It as the plan a run walks — `pool`'s pages, its chains and its
    /// mask named — handed to `run`: what `run` makes of it. ⛔ONE LAYING:
    /// the run, the show and the screen's two composes each spelled it,
    /// and the fill's picture came as a fifth (11-12).
    pub(crate) fn laid<T>(&self, pool: &Pool, run: impl FnOnce(&Plan) -> T) -> T {
        self.laid_on((pool.pages(), &pool.lying(), None), run)
    }

    /// [`Self::laid`] on a pool as it was taken ([`Pool::taken`]) — its
    /// stamps with it, by which a picture kept of the plan is told by what
    /// it is made of ([`Plan::stamps`]): what a body handed over unwaited
    /// lays it on, the pool's books its caller's to keep meanwhile
    /// ([`gpu_engine_screen_compose`]).
    fn laid_as_taken<T>(&self, pool: &Taken, run: impl FnOnce(&Plan) -> T) -> T {
        self.laid_on((&pool.pages, &pool.lying, Some(&pool.stamps)), run)
    }

    /// It laid on `pages`, each tile its sets name where it lies by
    /// `lying` ([`Named::lying`]).
    fn laid_on<T>(
        &self,
        (pages, lying, stamps): (&[wgpu::Buffer], &Lying, Option<&Stamps>),
        run: impl FnOnce(&Plan) -> T,
    ) -> T {
        let (chains, mask) = (self.chained(), self.masked());
        let sets: Vec<TileSet> = self.sets.iter().map(|set| set.lying(lying)).collect();
        let plan = Plan {
            pages,
            sets: &sets,
            keys: &self.body.keys,
            matrices: &self.body.matrices,
            chains: &chains,
            steps: &self.body.steps,
            mask: mask.as_ref(),
            stamps,
            variant: 0,
        };
        run(&plan)
    }

    /// The mask its masked steps are laid under, if it names one.
    fn masked(&self) -> Option<Mask<'_>> {
        self.body.mask.as_ref().map(MaskPlane::mask)
    }

    /// The effect chains as a plan names them, each lens blur reading its
    /// map.
    fn chained(&self) -> Vec<Chained<'_>> {
        self.body
            .chains
            .iter()
            .map(|chain| Chained {
                ops: chain.ops.iter().map(|(op, map)| self.mapped(op, *map)).collect(),
                rect: chain.rect,
                held: chain.held.as_ref().map(|(held, id)| (held, *id)),
            })
            .collect()
    }

    /// `op`, reading map `map` of the plan's where it names one: a lens's,
    /// or a read's for a lens run apart — or the picture a mix goes by.
    fn mapped(&self, op: &Op<'static>, map: Option<usize>) -> Op<'_> {
        let Some(at) = map else {
            return op.clone();
        };
        let PlannedMap { tiles, channel, focus } = &self.body.maps[at];
        let tiles = match tiles {
            MapFrom::Laid(tiles) => MapTiles::Laid(tiles),
            MapFrom::Drawn(steps) => MapTiles::Drawn(steps),
        };
        let mut op: Op<'_> = op.clone();
        match &mut op {
            Op::Lens { map, .. } | Op::Read { map, .. } => {
                *map = Some(BlurMap { tiles, channel: *channel, focus: *focus });
            }
            // As its law reads it — a mix its alpha —, whatever channel the
            // map names.
            Op::Told { row: by, .. } | Op::Mix { by, .. } => *by = Some(tiles),
            _ => {}
        }
        op
    }

    /// Adds `op` to effect chain `chain`, reading map `map` if any: 0, or
    /// -1 where the plan has no such chain or map (see the last error).
    fn op(&mut self, chain: u32, op: Op<'static>, map: Option<usize>) -> i32 {
        if let Some(at) = map.filter(|&at| at >= self.body.maps.len()) {
            fail::<()>(format!("no blur map {at}"));
            return -1;
        }
        let Some(planned) = self.adds().chains.get_mut(chain as usize) else {
            fail::<()>(format!("no effect chain {chain}"));
            return -1;
        };
        planned.ops.push((op, map));
        0
    }

    /// Whether the plan has every tile set of `sets` — false, the last
    /// error, where it has not.
    fn names_sets(&self, sets: &[u32]) -> bool {
        match sets.iter().find(|&&set| set as usize >= self.sets.len()) {
            Some(set) => fail::<()>(format!("no tile set {set} of {}", self.sets.len())).is_some(),
            None => true,
        }
    }

    /// Adds the map of `tiles` read through `channel` at `focus` and
    /// returns its index.
    fn map(&mut self, tiles: MapFrom, channel: MapChannel, focus: Focus) -> i32 {
        self.adds().maps.push(PlannedMap { tiles, channel, focus });
        self.body.maps.len() as i32 - 1
    }

    /// Where the buffer open on top was opened among the steps, if one is.
    fn open_buffer(&self) -> Option<usize> {
        let mut closed = 0usize;
        for (at, step) in self.body.steps.iter().enumerate().rev() {
            match step.nesting() {
                Nesting::Opens if closed == 0 => return Some(at),
                Nesting::Opens => closed -= 1,
                Nesting::Closes => closed += 1,
                Nesting::Draws => {}
            }
        }
        None
    }
}

/// The channel the app names a blur map's by: [`MapChannel`]'s own.
fn map_channel(id: u32) -> Option<MapChannel> {
    match id {
        0 => Some(MapChannel::Red),
        1 => Some(MapChannel::Green),
        2 => Some(MapChannel::Blue),
        3 => Some(MapChannel::Alpha),
        4 => Some(MapChannel::Luminance),
        _ => fail(format!("no map channel has id {id}")),
    }
}

/// The rectangle at `rect`, or none for null.
///
/// # Safety
/// `rect` is null or holds four words.
unsafe fn rect_or_none(rect: *const i32) -> Option<[i32; 4]> {
    // SAFETY: see the function's contract.
    (!rect.is_null()).then(|| unsafe { *rect.cast::<[i32; 4]>() })
}

/// The sampling id the app names a row's by: R1's mode's own.
pub(crate) fn sampling(id: u32) -> Option<ResampleMode> {
    match id {
        0 => Some(ResampleMode::Blend),
        1 => Some(ResampleMode::Pick),
        3 => Some(ResampleMode::Nearest),
        4 => Some(ResampleMode::Bilinear),
        _ => fail(format!("no sampling has id {id}")),
    }
}

/// An index the app names, or none for -1.
fn named(index: i32) -> Option<usize> {
    usize::try_from(index).ok()
}

/// A plan of no steps, `engine`'s to let go of.
///
/// # Safety
/// `engine` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_plan_new(engine: *const Engine) -> *mut Planned {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    engine.hands(Planned::default())
}

/// `plan` over `sets` — a tile set in place of each of its own, in their
/// order, `count` of them — laying them as it lays its own: `engine`'s to
/// let go of. Null where they are not as many; see the last error.
///
/// 🚨WHAT A STROKE'S STEP LAYS IS WHAT THE STEP BEFORE LAID, over the drawn
/// row's tiles as they are now (card a-stroke-trails-three-times-tvpaints,
/// 2026-12-24): the rest of the plan is one, however many steps go.
///
/// # Safety
/// `engine` is live and `plan` its own, `sets` holds `count` pointers, each
/// live. Nothing adds to `plan` from here on, nor to what this hands out.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_plan_again(
    engine: *const Engine,
    plan: *const Planned,
    sets: *const *const KeptSet,
    count: u32,
) -> *mut Planned {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    // SAFETY: see the function's contract.
    let (plan, sets) = unsafe { (&*plan, std::slice::from_raw_parts(sets, count as usize)) };
    if sets.len() != plan.sets.len() {
        fail::<()>(format!("a plan of {} tile sets laid again over {count}", plan.sets.len()));
        return std::ptr::null_mut();
    }
    engine.hands(Planned {
        // SAFETY: see the function's contract.
        sets: sets.iter().map(|&set| unsafe { &*set }.clone()).collect(),
        body: plan.body.clone(),
        weighed: Weighed::default(),
    })
}

/// Lets go of `plan` on the engine's thread, its caller waiting for none of
/// it: a plan is let go of as a compose handed over unwaited is through
/// with it — behind it in turn (`gpu_engine_screen_compose`) — and a plan
/// counts nothing to read as its free returns (`device::let_go_unwaited`
/// has which do). 🚨Waited for, the UI's thread stood behind the compose
/// it had just handed over, every frame.
///
/// # Safety
/// `plan` came from `gpu_engine_plan_new`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_plan_free(plan: *mut Planned) {
    // SAFETY: see the function's contract.
    unsafe { let_go_unwaited(plan) };
}

/// The tile set of `columns` × `rows` canvas tiles whose top-left is column
/// `x0`, row `y0` — `tiles` row by row, each `page << 16 | slot` of the
/// pool, or `u32::MAX` for a tile with nothing on it —, the app's to name
/// to plan after plan ([`gpu_engine_plan_set`]) while those slots are its
/// tiles', and to let go of.
///
/// # Safety
/// `tiles` holds `columns × rows` words.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_tile_set_new(
    x0: i32,
    y0: i32,
    columns: u32,
    rows: u32,
    tiles: *const u32,
) -> *mut KeptSet {
    // SAFETY: see the function's contract.
    let words = unsafe { std::slice::from_raw_parts(tiles, columns as usize * rows as usize) };
    hands_bytes(Arc::new(Named::from_words(x0, y0, columns, rows, words)))
}

/// Lets go of `set` — a plan that names it keeps its own hold.
///
/// # Safety
/// `set` came from `gpu_engine_tile_set_new`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_tile_set_free(set: *mut KeptSet) {
    // SAFETY: see the function's contract.
    unsafe { let_go_bytes(set) };
}

/// Adds `set` to `plan`, which holds it from here on, and returns the
/// index a row lays it by.
///
/// # Safety
/// `plan` and `set` are live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_plan_set(plan: *mut Planned, set: *const KeptSet) -> u32 {
    // SAFETY: see the function's contract.
    let (plan, set) = unsafe { (&mut *plan, &*set) };
    plan.sets.push(set.clone());
    plan.sets.len() as u32 - 1
}

/// Adds the colour matrix of `matrix` — `ColorFilter.matrix`'s twenty — and
/// returns its index; -1 where one of them is past what the matrix holds
/// (`effects::matrix_words`), see the last error.
///
/// # Safety
/// `plan` is live and `matrix` holds twenty doubles.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_plan_matrix(plan: *mut Planned, matrix: *const f64) -> i32 {
    // SAFETY: see the function's contract.
    let (plan, matrix) = unsafe { (&mut *plan, &*matrix.cast::<[f64; MATRIX_WORDS]>()) };
    let Some(words) = matrix_words(matrix) else {
        fail::<()>("a colour matrix entry past what the matrix holds");
        return -1;
    };
    plan.adds().matrices.push(words);
    plan.body.matrices.len() as i32 - 1
}

/// Adds a row: tile set `set`, keyed by key chain `keys` or run through
/// effect chain `chain` where one is not -1 (not both: a chain's keys are
/// its ops), posed by `inverse` — canvas pixel to the row's own,
/// row-major, the homogeneous row last, over an output of `columns` ×
/// `rows` pixels, sampled by `sampling` (0 blend, 1 pick, 3 nearest, 4
/// bilinear) with the tent's radius at least `radius_floor` — through
/// colour matrix `matrix` if not -1, laid at `opacity` (65535 whole) in
/// blend mode `mode` (blend.wgsl's id).
///
/// Returns 1 where the row was added, 0 where its pose lands nothing and
/// so it lays nothing — not added ([`ResampleMap::new`]) — and -1 for a
/// sampling no mode has; see the last error.
///
/// # Safety
/// `plan` is live and `inverse` holds nine doubles.
#[unsafe(no_mangle)]
#[allow(clippy::too_many_arguments)]
pub unsafe extern "C" fn gpu_engine_plan_row(
    plan: *mut Planned,
    set: u32,
    matrix: i32,
    keys: i32,
    chain: i32,
    inverse: *const f64,
    radius_floor: f64,
    sampling_id: u32,
    columns: u32,
    rows: u32,
    opacity: u32,
    mode: u32,
) -> i32 {
    // SAFETY: see the function's contract.
    let (plan, inverse) = unsafe { (&mut *plan, *inverse.cast::<[f64; 9]>()) };
    let Some(sampled) = sampling(sampling_id) else {
        return -1;
    };
    let Some(map) = ResampleMap::new(inverse, radius_floor, sampled, columns, rows) else {
        return 0;
    };
    plan.adds().steps.push(Step::Row {
        set: set as usize,
        keys: named(keys),
        chain: named(chain),
        map,
        matrix: named(matrix),
        opacity,
        mode,
        masked: false,
    });
    1
}

/// Opens a transparent buffer — a folder's, a clip's base or its scope —
/// or, where `opaque`, one holding the buffer under it with its alpha made
/// whole: a clip's scope whose rows blend with the base.
///
/// # Safety
/// `plan` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_plan_open(plan: *mut Planned, opaque: bool) {
    // SAFETY: see the function's contract.
    let plan = unsafe { &mut *plan };
    plan.adds().steps.push(if opaque { Step::OpenOpaque } else { Step::Open });
}

/// Opens a buffer holding the one under it as it is ([`Step::OpenCopy`]): a
/// passing folder's, closed by [`gpu_engine_plan_close_mixed`].
///
/// # Safety
/// `plan` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_plan_open_copy(plan: *mut Planned) {
    // SAFETY: see the function's contract.
    let plan = unsafe { &mut *plan };
    plan.adds().steps.push(Step::OpenCopy);
}

/// Closes the open buffer onto the one under it at `opacity` in `mode`,
/// through effect chain `chain` if not -1 — an adjustment's mix its last
/// op ([`gpu_engine_plan_chain_mix`]) — then colour matrix `matrix` if not
/// -1.
///
/// # Safety
/// `plan` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_plan_close(plan: *mut Planned, opacity: u32, mode: u32, matrix: i32, chain: i32) {
    // SAFETY: see the function's contract.
    let plan = unsafe { &mut *plan };
    let step = Step::Close { opacity, mode, matrix: named(matrix), chain: named(chain) };
    plan.adds().steps.push(step);
}

/// Closes the open buffer — opened on nothing, its steps laid in a row's
/// own space — as that row: drawn over effect chain `chain`'s tiles if not
/// -1, through it, else over the row's tiles `tiles` (x0, y0, columns,
/// rows), and laid as [`gpu_engine_plan_row`] lays a row, posed by
/// `inverse` and the rest.
///
/// Returns 1 where it was closed, 0 where its pose lands nothing and so it
/// lays nothing — the buffer and its steps taken out —, and -1 for a
/// sampling no mode has, a chain and tiles both named or neither, or no
/// buffer open; see the last error.
///
/// # Safety
/// `plan` is live, `inverse` holds nine doubles and `tiles` is null or
/// holds four words.
#[unsafe(no_mangle)]
#[allow(clippy::too_many_arguments)]
pub unsafe extern "C" fn gpu_engine_plan_close_row(
    plan: *mut Planned,
    chain: i32,
    tiles: *const i32,
    matrix: i32,
    inverse: *const f64,
    radius_floor: f64,
    sampling_id: u32,
    columns: u32,
    rows: u32,
    opacity: u32,
    mode: u32,
) -> i32 {
    // SAFETY: see the function's contract.
    let (plan, inverse, tiles) =
        unsafe { (&mut *plan, *inverse.cast::<[f64; 9]>(), rect_or_none(tiles)) };
    let over = match (named(chain), tiles) {
        (Some(chain), None) => Over::Chain(chain),
        (None, Some([x0, y0, columns, rows])) => {
            let (Ok(columns), Ok(rows)) = (u32::try_from(columns), u32::try_from(rows)) else {
                fail::<()>(format!("{columns} × {rows} tiles"));
                return -1;
            };
            Over::Tiles(TileRect { x0, y0, columns, rows })
        }
        _ => {
            fail::<()>("a row's buffer is drawn over its chain's tiles or its own, one");
            return -1;
        }
    };
    let Some(sampled) = sampling(sampling_id) else {
        return -1;
    };
    let Some(open) = plan.open_buffer() else {
        fail::<()>("no buffer is open to close as a row");
        return -1;
    };
    let Some(map) = ResampleMap::new(inverse, radius_floor, sampled, columns, rows) else {
        plan.adds().steps.truncate(open);
        return 0;
    };
    plan.adds().steps.push(Step::CloseRow { over, map, matrix: named(matrix), opacity, mode });
    1
}

/// Closes a clip's scope onto its base by the base's alpha.
///
/// # Safety
/// `plan` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_plan_close_atop(plan: *mut Planned) {
    // SAFETY: see the function's contract.
    let plan = unsafe { &mut *plan };
    plan.adds().steps.push(Step::CloseAtop);
}

/// Closes a matte's picture onto the buffer it cuts ([`Step::CloseMatte`]):
/// by how bright it is where `luminance`, else by its alpha; and where
/// `inverted`, by what that leaves of whole.
///
/// # Safety
/// `plan` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_plan_close_matte(
    plan: *mut Planned,
    luminance: bool,
    inverted: bool,
) {
    // SAFETY: see the function's contract.
    let plan = unsafe { &mut *plan };
    plan.adds().steps.push(Step::CloseMatte { luminance, inverted });
}

/// Closes the open buffer in place of the one under it at `share` of 65535
/// ([`Step::CloseMixed`]).
///
/// # Safety
/// `plan` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_plan_close_mixed(plan: *mut Planned, share: u32) {
    // SAFETY: see the function's contract.
    let plan = unsafe { &mut *plan };
    plan.adds().steps.push(Step::CloseMixed { share });
}

/// Lays `colour` — straight RGBA8, A<<24|B<<16|G<<8|R — over the canvas
/// pixels [`left`, `top`, `right`, `bottom`) in normal.
///
/// # Safety
/// `plan` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_plan_solid(
    plan: *mut Planned,
    colour: u32,
    left: i32,
    top: i32,
    right: i32,
    bottom: i32,
) {
    // SAFETY: see the function's contract.
    let plan = unsafe { &mut *plan };
    plan.adds().steps.push(Step::Solid { colour, rect: [left, top, right, bottom] });
}

/// The bytes of every mask the app keeps — made ([`gpu_engine_mask_new`])
/// and not yet freed —, counted where they are made and let go: what the
/// memory census is to read of them ([`gpu_engine_mask_bytes`]; ⏳once the
/// screen is the engine's, flip lane ⓑ).
static MASK_BYTES: AtomicU64 = AtomicU64::new(0);

/// A mask of `width` × `height` bytes at `bytes` — a byte a pixel, row
/// after row, the app's `Uint8List` as it is — whose top-left pixel is
/// (`x`, `y`), kept on the GPU for the plans that name it
/// ([`gpu_engine_plan_mask`]). Null where it holds no pixel; see the last
/// error.
///
/// # Safety
/// `engine` is live and `bytes` holds `width × height`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_mask_new(
    engine: *const Engine,
    bytes: *const u8,
    x: i32,
    y: i32,
    width: u32,
    height: u32,
) -> *mut MaskPlane {
    let size = MaskBox { width, height };
    if width == 0 || height == 0 {
        fail::<()>(format!("{size:?} holds no pixel"));
        return std::ptr::null_mut();
    }
    // SAFETY: see the function's contract.
    let (engine, bytes) =
        unsafe { (&*engine, std::slice::from_raw_parts(bytes, width as usize * height as usize)) };
    engine.on_thread(|| {
        let MaskPlane { plane, at, size } = MaskPlane::of(engine, bytes, (x, y), size);
        MaskPlane::kept(engine, plane, at, size)
    })
}

/// # Safety
/// `mask` came from `gpu_engine_mask_new` or
/// `gpu_engine_selection_mask_new`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_mask_free(mask: *mut MaskPlane) {
    // SAFETY: see the function's contract.
    unsafe { let_go_unwaited(mask) };
}

/// Copies `mask`'s bytes — a byte a pixel, row after row, the app's
/// `Uint8List` as it is: as many as its box's width × height — into
/// `bytes` once the GPU is done. False where `capacity` is not that many,
/// or on failure; see the last error.
///
/// # Safety
/// `engine` and `mask` are live, `mask` made on `engine`, and `bytes`
/// holds `capacity`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_mask_read(
    engine: *const Engine,
    mask: *const MaskPlane,
    bytes: *mut u8,
    capacity: usize,
) -> bool {
    // SAFETY: see the function's contract.
    let (engine, MaskPlane { plane, size, .. }) = unsafe { (&*engine, &*mask) };
    engine.on_thread(|| {
        // SAFETY: `bytes` holds `capacity`.
        let into = unsafe { std::slice::from_raw_parts_mut(bytes, capacity) };
        size.read_into(engine, plane, into)
    })
}

/// The bytes of every mask the app keeps, made and not yet freed.
#[unsafe(no_mangle)]
pub extern "C" fn gpu_engine_mask_bytes() -> u64 {
    MASK_BYTES.load(Ordering::Relaxed)
}

/// Lays the plan's masked steps under `mask`: 0, or -1 where it names one
/// already — a plan has one ([`Plan::mask`]); see the last error.
///
/// # Safety
/// `plan` and `mask` are live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_plan_mask(plan: *mut Planned, mask: *const MaskPlane) -> i32 {
    // SAFETY: see the function's contract.
    let (plan, mask) = unsafe { (&mut *plan, &*mask) };
    if plan.body.mask.is_some() {
        fail::<()>("a plan lays its masked steps under one mask");
        return -1;
    }
    plan.adds().mask = Some(mask.clone());
    0
}

/// Adds a fill range's mark ([`Step::Mark`]) under the plan's mask, posed
/// as [`gpu_engine_plan_row`] poses a row — the mark's row's pose — its
/// cells pushed (`shift_x`, `shift_y`), Q.16 of the row's pixels. Past the
/// mask's box it lies whole over the four of `past` — left, top, right,
/// bottom, of the row's pixels —, and nowhere where that is null.
///
/// Returns 1 where it was added, 0 where its pose lands nothing and so it
/// lays nothing — not added —, and -1 for a sampling no mode has; see the
/// last error.
///
/// # Safety
/// `plan` is live, `inverse` holds nine doubles and `past` four words, or
/// is null.
#[unsafe(no_mangle)]
#[allow(clippy::too_many_arguments)]
pub unsafe extern "C" fn gpu_engine_plan_mark(
    plan: *mut Planned,
    inverse: *const f64,
    radius_floor: f64,
    sampling_id: u32,
    columns: u32,
    rows: u32,
    shift_x: i32,
    shift_y: i32,
    past: *const i32,
) -> i32 {
    // SAFETY: see the function's contract.
    let (plan, inverse) = unsafe { (&mut *plan, *inverse.cast::<[f64; 9]>()) };
    // SAFETY: see the function's contract.
    let past = unsafe { past.cast::<[i32; 4]>().as_ref() }.copied().unwrap_or_default();
    let Some(sampled) = sampling(sampling_id) else {
        return -1;
    };
    let Some(map) = ResampleMap::new(inverse, radius_floor, sampled, columns, rows) else {
        return 0;
    };
    plan.adds().steps.push(Step::Mark { map, shift: [shift_x, shift_y], past });
    1
}

/// Adds a key chain of no runs and returns the index a row or a chain's
/// op keys by.
///
/// # Safety
/// `plan` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_plan_keys(plan: *mut Planned) -> u32 {
    // SAFETY: see the function's contract.
    let plan = unsafe { &mut *plan };
    plan.adds().keys.push(KeyChain { runs: Vec::new() });
    plan.body.keys.len() as u32 - 1
}

/// Weighs the picture a screen makes of `plan` laid afresh over the pixels
/// `extent` — [left, top, right, bottom) —: of the tiles it lays anything
/// on, each the engine's pictures keep none for yet
/// ([`Kept::tiles_made`]). On the engine's thread, its caller waiting for
/// none of it ([`Engine::posted`]); `told` is called there with `number`
/// once it is weighed — false where `extent` lies past the grid — and
/// what it weighs is read from then on ([`gpu_engine_plan_weighed`]). The
/// pool's pages and its stamps are taken as it is called, as the compose
/// that makes the picture takes them ([`gpu_engine_screen_compose`]);
/// `plan` is read as it runs.
///
/// ⛔Not a failure of its caller's next done, as a body's is: that done
/// is a screen's, asked for the frame it puts up, and the weigh has its
/// own word.
///
/// 🚨ON THE ENGINE'S THREAD, IN ITS TURN (F-610, 2026-11-19) — not on its
/// caller's, where a plan was weighed till then, by the tiles it lays on
/// alone: the pictures' books are held while a page of their pool is made
/// (`Pictures::fresh`), and the UI's thread asking them stood behind
/// that; and behind the composes handed over before it, a picture is
/// weighed against those as kept — a cut's second against its first, which
/// is still on its way when the second is asked for.
///
/// # Safety
/// Every pointer is live, the pool made on `engine`; `extent` holds four
/// words. Nothing adds to `plan` from here on, and it is let go of on the
/// engine's thread ([`let_go`]), behind this in turn. `told` is one any
/// thread may call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_plan_weigh(
    plan: *const Planned,
    engine: *const Engine,
    pool: *const Pool,
    extent: *const i32,
    told: Listener,
    number: u64,
) {
    // SAFETY: see the function's contract.
    let (extent, pool) = unsafe { (*extent.cast::<[i32; 4]>(), (*pool).taken()) };
    let told = told.now();
    let handed = Sent((plan, engine));
    // SAFETY: see the function's contract.
    unsafe { &*engine }.posted(move || {
        let (plan, engine) = handed.taken();
        // SAFETY: live till let go of, behind this (the function's
        // contract).
        let (plan, engine) = unsafe { (&*plan, &*engine) };
        let tiles = plan.laid_as_taken(&pool, |laid| Kept::tiles_made(laid, extent, &engine.pictures));
        let weighed = tiles.map_or(-1, |tiles| i64::try_from(tiles).unwrap_or(i64::MAX));
        plan.weighed.0.store(weighed, Ordering::Relaxed);
        told.tell(number, tiles.is_some());
        Some(())
    });
}

/// The tiles `plan`'s picture was weighed as, by the last weigh of it that
/// has told ([`gpu_engine_plan_weigh`]) — -1 before any, and where that
/// one could not weigh it.
///
/// # Safety
/// `plan` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_plan_weighed(plan: *const Planned) -> i64 {
    // SAFETY: see the function's contract.
    unsafe { &*plan }.weighed.0.load(Ordering::Relaxed)
}

/// Adds to key chain `keys` a run of `count` colour keys, as the app's
/// tables give one: for each channel's byte — `red`, `green`, `blue`, 256
/// words each — which keys are within their tolerance of it, bit k for key
/// k; `restores`, the keys that give back instead of erasing; and `maps`,
/// each key's 256-byte alpha map. -1 where `keys` names no chain or
/// `count` is past a run's, see the last error.
///
/// # Safety
/// `plan` is live, the tables hold 256 words each and `maps` 256 × `count`
/// bytes.
#[unsafe(no_mangle)]
#[allow(clippy::too_many_arguments)]
pub unsafe extern "C" fn gpu_engine_plan_key_run(
    plan: *mut Planned,
    keys: u32,
    red: *const u32,
    green: *const u32,
    blue: *const u32,
    restores: u32,
    maps: *const u8,
    count: u32,
) -> i32 {
    // SAFETY: see the function's contract.
    let plan = unsafe { &mut *plan };
    if count as usize > KEYS_PER_RUN {
        fail::<()>(format!("a run of {count} keys; one holds {KEYS_PER_RUN}"));
        return -1;
    }
    let Some(chain) = plan.adds().keys.get_mut(keys as usize) else {
        fail::<()>(format!("no key chain {keys}"));
        return -1;
    };
    // SAFETY: see the function's contract.
    let run = unsafe {
        KeyRun {
            red: &*red.cast::<[u32; 256]>(),
            green: &*green.cast::<[u32; 256]>(),
            blue: &*blue.cast::<[u32; 256]>(),
            restores,
            maps: std::slice::from_raw_parts(maps, 256 * count as usize),
        }
    };
    chain.runs.push(run.words());
    1
}

/// Adds an effect chain of no ops over the canvas tiles of `columns` ×
/// `rows` whose top-left is column `x0`, row `y0` — a row's in its own
/// space, a folder's on the canvas — and returns the index a row or a
/// close runs it by.
///
/// # Safety
/// `plan` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_plan_chain(plan: *mut Planned, x0: i32, y0: i32, columns: u32, rows: u32) -> u32 {
    // SAFETY: see the function's contract.
    let plan = unsafe { &mut *plan };
    let rect = TileRect { x0, y0, columns, rows };
    plan.adds().chains.push(PlannedChain { ops: Vec::new(), rect, held: None });
    plan.body.chains.len() as u32 - 1
}

/// Holds what effect chain `chain` puts in `held` under `id`, the number
/// the app gives what it shows: a run whose hold under `id` keeps what it
/// put over the chain's rectangle lays that, and does not run it
/// ([`HeldChains`]). 0, or -1 where the plan has no such chain; see the
/// last error.
///
/// # Safety
/// `plan` and `held` are live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_plan_chain_held(
    plan: *mut Planned,
    chain: u32,
    held: *const HeldChains,
    id: u32,
) -> i32 {
    // SAFETY: see the function's contract.
    let (plan, held) = unsafe { (&mut *plan, &*held) };
    let Some(planned) = plan.adds().chains.get_mut(chain as usize) else {
        fail::<()>(format!("no effect chain {chain}"));
        return -1;
    };
    planned.held = Some((held.clone(), id));
    0
}

/// Adds to effect chain `chain` a read of what the ops before it put
/// ([`Op::Read`]), kept on the device for a step run apart to run over:
/// a plug-in's, with `rows` — `count` of the plan's tile sets, the rows
/// its layer values name by slot — kept as they are stored over the
/// chain's rectangle; a lens blur's, `unrounded`, through blur map `map`
/// where not -1, kept as the lens in the chain would read it. 0, or -1
/// where the plan has no such chain, set or map; see the last error.
///
/// # Safety
/// `plan` and `read` are live, and `rows` holds `count` words.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_plan_chain_read(
    plan: *mut Planned,
    chain: u32,
    read: *const ChainRead,
    rows: *const u32,
    count: usize,
    map: i32,
    unrounded: bool,
) -> i32 {
    // SAFETY: see the function's contract.
    let (plan, read) = unsafe { (&mut *plan, &*read) };
    let rows = match count {
        0 => Vec::new(),
        // SAFETY: see the function's contract.
        _ => unsafe { std::slice::from_raw_parts(rows, count) }.to_vec(),
    };
    if !plan.names_sets(&rows) {
        return -1;
    }
    plan.op(chain, Op::Read { read: read.clone(), rows, map: None, unrounded }, named(map))
}

/// Adds to effect chain `chain` what a plug-in made ([`Op::Put`]): the
/// plan's tile set `set`, its tiles as the plug-in's run landed them in the
/// pool, laid over the chain's rectangle in place of what the ops before it
/// put. 0, or -1 where the plan has no such chain or set; see the last
/// error.
///
/// 🚨★A KEPT STEP IS PUT BY EVERY PLAN (ink-trails-further-on-intel-since-
/// the-screen-waits-for-the-gpu, 관제 2026-11-13 「한 번 만들고 계획마다
/// 이름만」): a frame is planned again at each write a pen makes, and the
/// plug-in's picture kept past its recording came as bytes each time —
/// copied twice a plan. 🔬Surface Pro 11, 11-13: 25–40 ms of a write's 33
/// planned, 29.7–44.5 MB of 2–3 pictures, while what the pen changed was
/// some 50 × 43 pixels. Its tiles stay in the pool: a plan names them.
///
/// # Safety
/// `plan` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_plan_chain_put(plan: *mut Planned, chain: u32, set: u32) -> i32 {
    // SAFETY: see the function's contract.
    let plan = unsafe { &mut *plan };
    if !plan.names_sets(&[set]) {
        return -1;
    }
    plan.op(chain, Op::Put(Put::Landed(set)), None)
}

/// Adds to effect chain `chain` what a lens blur run apart made, as it
/// made it ([`Put::Made`]): `made`, held by the plan from here on — the
/// app's to free as it will —, laid over the chain's rectangle in place of
/// what the ops before it put, unrounded to the op after it where that
/// takes a plane. 0, or -1 where the plan has no such chain; see the last
/// error.
///
/// A kept step is put by every plan so ([`gpu_engine_plan_chain_put`]):
/// the plan names what is held, and copies none of it.
///
/// # Safety
/// `plan` and `made` are live, `made` from
/// `gpu_engine_lens_render_read_unwaited` on the engine the plan is run
/// on.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_plan_chain_made(plan: *mut Planned, chain: u32, made: *const PluginMade) -> i32 {
    // SAFETY: see the function's contract.
    let (plan, made) = unsafe { (&mut *plan, &*made) };
    let put = Put::Made { tiles: made.tiles.clone(), rect: made.rect, hands: made.hands };
    plan.op(chain, Op::Put(put), None)
}

/// Adds to effect chain `chain` a step run apart — a plug-in's, a lens
/// blur's — that the hold the chain is named by keeps the picture of
/// ([`Op::Held`]): the plan lays what the hold keeps, and runs none of the
/// chain; one that does, its hold keeping nothing, fails. 0, or -1 where
/// the plan has no such chain; see the last error.
///
/// 🚨★A HELD PICTURE MEETS NONE OF ITS STEPS (lens-blur-sends-every-band-
/// in-one-submit, 캔버스 베이스 2026-12-18): the app meets a step only to
/// run it, and a step met in a chain the engine will not run is a run for
/// no one — a folder's lens blur run again at every recording under the
/// hold of its picture (🔬Surface Pro 11, profile, S5_BA cut 353, one
/// folder under a lens: the bar's 114 frames made ahead in 29.9–30.8 s
/// with the folder's chain run at each, 8.0–8.5 s held — the app's
/// `FramePictures.aheadNodes`).
///
/// # Safety
/// `plan` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_plan_chain_step_held(plan: *mut Planned, chain: u32) -> i32 {
    // SAFETY: see the function's contract.
    let plan = unsafe { &mut *plan };
    plan.op(chain, Op::Held, None)
}

/// A read of a chain's picture for the host ([`ChainRead`]), empty,
/// `engine`'s to let go of.
///
/// # Safety
/// `engine` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_chain_read_new(engine: *const Engine) -> *mut ChainRead {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    engine.hands(ChainRead::default())
}

/// Lets go of what `read` keeps that no plan names — the caller waiting
/// for none of it: it goes on the engine's thread, after every body handed
/// there before.
///
/// 🚨WAITS FOR NOTHING (card the-ui-isolate-still-waits-for-the-gpu-in-
/// places): it is freed once the step it was read for has run, the next
/// step's work ahead of it on that thread. 🔬검증/메인PC 12-19 02:5x, the
/// Galaxy Tab, a camera-lens blur under the pen: the UI stood 22 ms here,
/// the longest wait left of the scene. It counts nothing.
///
/// # Safety
/// `read` came from `gpu_engine_chain_read_new`, and is let go of once.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_chain_read_free(read: *mut ChainRead) {
    // SAFETY: see the function's contract.
    unsafe { let_go_unwaited(read) };
}

/// Reads into `out`, `length` bytes, what `read` kept of the rectangle its
/// four edges `picture` name — of its chain, or of its row `row` where that is
/// not negative. False where no plan ran through it, it keeps no such row,
/// or the device failed; see the last error. ⚠️Waits for the GPU: a test's
/// read, and a test's stand-in plug-in's (`ChainRead::pixels`).
///
/// # Safety
/// `engine` and `read` are live, `picture` holds four edges and `out` holds
/// `length` writable bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_chain_read_pixels(
    engine: *const Engine,
    read: *const ChainRead,
    picture: *const i32,
    row: i32,
    out: *mut u8,
    length: usize,
) -> bool {
    // SAFETY: see the function's contract.
    let (engine, read, picture) = unsafe { (&*engine, &*read, *picture.cast::<[i32; 4]>()) };
    let row = usize::try_from(row).ok();
    engine.on_thread(|| {
        let Some(bytes) = read.pixels(engine, picture, row) else {
            return false;
        };
        if bytes.len() != length {
            return fail::<()>(format!("{} bytes read into {length}", bytes.len())).is_some();
        }
        // SAFETY: `out` holds `length` writable bytes, and `bytes` as many.
        unsafe { std::ptr::copy_nonoverlapping(bytes.as_ptr(), out, length) };
        true
    })
}

/// A hold for what the chains of the plans that name it put
/// ([`gpu_engine_plan_chain_held`]), empty, `engine`'s to let go of.
///
/// # Safety
/// `engine` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_held_new(engine: *const Engine) -> *mut HeldChains {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    engine.hands(HeldChains::default())
}

/// Lets go of everything `held` keeps that no plan names; what one does is
/// let go with the plan.
///
/// # Safety
/// `held` came from `gpu_engine_held_new`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_held_free(held: *mut HeldChains) {
    // SAFETY: see the function's contract.
    unsafe { let_go(held) };
}

/// Lets go of what `held` keeps under `id`, if anything — buffers, so on
/// its engine's thread: in turn behind the bodies handed there before
/// it, its caller waiting for none of it ([`posted_of`] has why, and
/// when the bytes read gone). What is handed over is the same hold
/// ([`HeldChains`] — a clone is), so it outlives a free asked behind it.
///
/// # Safety
/// `held` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_held_let_go(held: *const HeldChains, id: u32) {
    // SAFETY: see the function's contract.
    let chains = unsafe { &*held }.clone();
    // SAFETY: see the function's contract.
    unsafe { posted_of(held, move || chains.let_go(id)) };
}

/// The bytes `held` keeps under `id` — none where it keeps nothing.
///
/// # Safety
/// `held` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_held_bytes_of(held: *const HeldChains, id: u32) -> u64 {
    // SAFETY: see the function's contract.
    unsafe { &*held }.bytes_of(id)
}

/// The bytes every hold keeps, kept and not yet let go.
#[unsafe(no_mangle)]
pub extern "C" fn gpu_engine_held_bytes() -> u64 {
    held_bytes()
}

/// Adds to effect chain `chain` the colour matrix of `matrix` —
/// `ColorFilter.matrix`'s twenty. 0, or -1 where the plan has no such chain
/// or an entry is past what the matrix holds; see the last error.
///
/// # Safety
/// `plan` is live and `matrix` holds twenty doubles.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_plan_chain_matrix(plan: *mut Planned, chain: u32, matrix: *const f64) -> i32 {
    // SAFETY: see the function's contract.
    let (plan, matrix) = unsafe { (&mut *plan, &*matrix.cast::<[f64; MATRIX_WORDS]>()) };
    let Some(words) = matrix_words(matrix) else {
        fail::<()>("a colour matrix entry past what the matrix holds");
        return -1;
    };
    plan.op(chain, Op::Colour(Colour::Matrix(words)), None)
}

/// Adds to effect chain `chain` a law of one pixel's colour: the one
/// numbered `law`, by its `count` `words` (`Colour::named`). 0, or -1 where
/// the plan has no such chain, it is no law's number or its words are not
/// its own; see the last error.
///
/// # Safety
/// `plan` is live and `words` holds `count` words.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_plan_chain_colour(
    plan: *mut Planned,
    chain: u32,
    law: u32,
    words: *const u32,
    count: u32,
) -> i32 {
    // SAFETY: see the function's contract.
    let (plan, words) = unsafe { (&mut *plan, std::slice::from_raw_parts(words, count as usize)) };
    match Colour::named(law, words) {
        Some(colour) => plan.op(chain, Op::Colour(colour), None),
        None => -1,
    }
}

/// Adds to effect chain `chain` what the op before it put, laid with what
/// the op `back` before this one was handed by the law numbered `law` and
/// its `count` `words` (`Lays::named`). 0, or -1 where the plan has no such
/// chain, it is no law's number, its words are not its own or `back` is
/// none; see the last error.
///
/// # Safety
/// `plan` is live and `words` holds `count` words.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_plan_chain_lays(
    plan: *mut Planned,
    chain: u32,
    law: u32,
    words: *const u32,
    count: u32,
    back: u32,
) -> i32 {
    // SAFETY: see the function's contract.
    let (plan, words) = unsafe { (&mut *plan, std::slice::from_raw_parts(words, count as usize)) };
    if back == 0 {
        fail::<()>("an op that lays, with no op's picture");
        return -1;
    }
    match Lays::named(law, words) {
        Some(lays) => plan.op(chain, Op::Laid { lays, against: against(back) }, None),
        None => -1,
    }
}

/// Adds to effect chain `chain` what the plan's map `row` — another row of
/// the cut's, drawn over the chain's rectangle — tells of each pixel: the
/// law numbered `law`, by its `count` `words` (`Told::named`). 0, or -1 where
/// the plan has no such chain or map, it is no law's number or its words are
/// not its own; see the last error.
///
/// # Safety
/// `plan` is live and `words` holds `count` words.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_plan_chain_told(
    plan: *mut Planned,
    chain: u32,
    law: u32,
    words: *const u32,
    count: u32,
    row: u32,
) -> i32 {
    // SAFETY: see the function's contract.
    let (plan, words) = unsafe { (&mut *plan, std::slice::from_raw_parts(words, count as usize)) };
    match Told::named(law, words) {
        Some(told) => plan.op(chain, Op::Told { told, row: None }, Some(row as usize)),
        None => -1,
    }
}

/// What an op that lays lays against, as the C ABI says it: what the op
/// `back` before it was handed, one the op right before — or, by none, what
/// the chain was.
fn against(back: u32) -> Against {
    match back {
        0 => Against::Head,
        back => Against::Back(back as usize),
    }
}

/// Adds to effect chain `chain` its mix: what the op before put laid
/// against what the op `back` before this one was handed, one the op right
/// before, as many as its effect has — or, where it is 0, what the chain
/// was: an adjustment's — at `mix` of 65535 (I-226 ②), at each pixel as
/// much of it as the plan's map `by` covers it, its alpha, where not -1 —
/// an adjustment layer's masks. 0, or -1 where the plan has no such chain
/// or map or the mix is past whole; see the last error.
///
/// # Safety
/// `plan` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_plan_chain_mix(
    plan: *mut Planned,
    chain: u32,
    mix: u32,
    back: u32,
    by: i32,
) -> i32 {
    // SAFETY: see the function's contract.
    let plan = unsafe { &mut *plan };
    if mix > WHOLE {
        fail::<()>(format!("a mix of {mix}, past whole"));
        return -1;
    }
    plan.op(chain, Op::Mix { mix, against: against(back), by: None }, named(by))
}

/// Adds to effect chain `chain` the runs of key chain `keys`, every key
/// against the alpha of what the op reads. 0, or -1 where the plan has no
/// such chain; see the last error.
///
/// # Safety
/// `plan` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_plan_chain_keys(plan: *mut Planned, chain: u32, keys: u32) -> i32 {
    // SAFETY: see the function's contract.
    let plan = unsafe { &mut *plan };
    let Some(keyed) = plan.body.keys.get(keys as usize).cloned() else {
        fail::<()>(format!("no key chain {keys}"));
        return -1;
    };
    plan.op(chain, Op::Keys(keyed), None)
}

/// Adds to effect chain `chain` fx Gaussian Blur: across by sigma
/// `sigmas[0]` reaching `reaches[0]` pixels either side, down by
/// `sigmas[1]` reaching `reaches[1]` — a way of no reach not blurred —,
/// reading `picture` — past it as `edge` has it, the app's menu word:
/// 0 nothing, 1 its nearest pixel, 2 its pixels mirrored, 3 its far side
/// (`Edge::of_menu`) — and putting `puts`, nothing outside it: [left, top,
/// right, bottom) each, inside the chain's tiles. 0, or -1 where the plan
/// has no such chain or the edge is none of the four; see the last error.
///
/// # Safety
/// `plan` is live, `sigmas` and `reaches` hold two words each, `picture`
/// and `puts` four.
#[allow(clippy::too_many_arguments)]
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_plan_chain_gaussian(
    plan: *mut Planned,
    chain: u32,
    sigmas: *const f64,
    reaches: *const u32,
    picture: *const i32,
    edge: u32,
    puts: *const i32,
) -> i32 {
    // SAFETY: see the function's contract.
    let (plan, sigmas, reaches, over) = unsafe {
        let (sigmas, reaches) = (*sigmas.cast::<[f64; 2]>(), *reaches.cast::<[u32; 2]>());
        (&mut *plan, sigmas, reaches, blur_over(picture, edge, puts))
    };
    let Some(over) = over else {
        return -1;
    };
    let way = |at: usize| Way { sigma: sigmas[at], reach: reaches[at] };
    plan.op(chain, Op::Gaussian(over([way(0), way(1)])), None)
}

/// Adds to effect chain `chain` fx Fast Box Blur: `times` boxes across, each
/// of `radii[0]` 64ths of a pixel either side, then as many down of
/// `radii[1]` — a way of no radius not blurred —, what it reads and puts as
/// `gpu_engine_plan_chain_gaussian`'s. 0, or -1 as that does.
///
/// # Safety
/// `plan` is live, `radii` holds two words, `picture` and `puts` four.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_plan_chain_boxes(
    plan: *mut Planned,
    chain: u32,
    radii: *const u32,
    times: u32,
    picture: *const i32,
    edge: u32,
    puts: *const i32,
) -> i32 {
    // SAFETY: see the function's contract.
    let (plan, radii, over) = unsafe { (&mut *plan, *radii.cast::<[u32; 2]>(), blur_over(picture, edge, puts)) };
    let Some(over) = over else {
        return -1;
    };
    plan.op(chain, Op::Boxes(over(radii.map(|radius| BoxWay { radius, times }))), None)
}

/// Adds to effect chain `chain` fx Minimax: each pixel the most — or the
/// least — of the `reaches[0]` pixels either side of it across and the
/// `reaches[1]` down, `what` of them (`ExtremeWay`'s: bit 0 the most, bits 1
/// to 4 red's to alpha's, bit 5 that the other follows it), what it reads
/// and puts as `gpu_engine_plan_chain_gaussian`'s. 0, or -1 as that does.
///
/// # Safety
/// `plan` is live, `reaches` holds two words, `picture` and `puts` four.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_plan_chain_extremes(
    plan: *mut Planned,
    chain: u32,
    reaches: *const u32,
    what: u32,
    picture: *const i32,
    edge: u32,
    puts: *const i32,
) -> i32 {
    // SAFETY: see the function's contract.
    let (plan, reaches, over) = unsafe { (&mut *plan, *reaches.cast::<[u32; 2]>(), blur_over(picture, edge, puts)) };
    let Some(over) = over else {
        return -1;
    };
    plan.op(chain, Op::Extremes(over(reaches.map(|reach| ExtremeWay { reach, what }))), None)
}

/// Adds to effect chain `chain` fx Mosaic: `blocks[0]` across `paper` —
/// [left, top, right, bottom) — and `blocks[1]` down it, on past it as they
/// go, each the mean of its pixels or, where `alone` is not 0, the last
/// pixel it touches. 0, or -1 — see `gpu_engine_plan_chain_matrix`.
///
/// # Safety
/// `plan` is live, `paper` holds four words, `blocks` two.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_plan_chain_mosaic(
    plan: *mut Planned,
    chain: u32,
    paper: *const i32,
    blocks: *const u32,
    alone: u32,
) -> i32 {
    // SAFETY: see the function's contract.
    let (plan, paper, blocks) = unsafe { (&mut *plan, *paper.cast::<[i32; 4]>(), *blocks.cast::<[u32; 2]>()) };
    plan.op(chain, Op::Mosaic(Mosaic { paper, blocks, alone: alone != 0 }), None)
}

/// Adds to effect chain `chain` fx Median: each channel the middle of the
/// square `reach` pixels either way — one on `paper`, [left, top, right,
/// bottom), counting none past it —, the alpha kept or, where `with_alpha`
/// is not 0, made as the colours are. 0, or -1 — see
/// `gpu_engine_plan_chain_matrix`.
///
/// # Safety
/// `plan` is live, `paper` holds four words.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_plan_chain_median(
    plan: *mut Planned,
    chain: u32,
    paper: *const i32,
    reach: u32,
    with_alpha: u32,
) -> i32 {
    // SAFETY: see the function's contract.
    let (plan, paper) = unsafe { (&mut *plan, *paper.cast::<[i32; 4]>()) };
    plan.op(chain, Op::Median(Median { paper, reach, with_alpha: with_alpha != 0 }), None)
}

/// A blur of two ways, across and down, over the `picture` it reads, past it
/// as `edge` has it, and what it `puts` — none where the edge is none of the
/// menu's four; see the last error.
///
/// # Safety
/// `picture` and `puts` hold four words each.
unsafe fn blur_over<W>(
    picture: *const i32,
    edge: u32,
    puts: *const i32,
) -> Option<impl FnOnce([W; 2]) -> Blur<W>> {
    let Some(edge) = Edge::of_menu(edge) else {
        return fail(format!("an edge of {edge}, none of the menu's four"));
    };
    // SAFETY: see the function's contract.
    let (picture, puts) = unsafe { (*picture.cast::<[i32; 4]>(), *puts.cast::<[i32; 4]>()) };
    Some(move |[across, down]: [W; 2]| Blur { across, down, picture, edge, puts })
}

/// Adds to effect chain `chain` fx Directional or Radial Blur's `count`
/// passes over `plate`, [left, top, right, bottom) — past it read as
/// `edge` has it, the app's menu word (`Edge::of_menu`) —: pass i of
/// `taps[i]` taps and twelve of `maps` — its step, centre, first and each,
/// as [`LinePass`] has them. 0, or -1 where the plan has no such chain or
/// the edge is none of the menu's; see the last error.
///
/// # Safety
/// `plan` is live, `plate` holds four words, `taps` `count` and `maps`
/// twelve doubles a pass.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_plan_chain_line(
    plan: *mut Planned,
    chain: u32,
    plate: *const i32,
    edge: u32,
    taps: *const u32,
    maps: *const f64,
    count: usize,
) -> i32 {
    let Some(edge) = Edge::of_menu(edge) else {
        fail::<()>(format!("an edge of {edge}, none of the menu's four"));
        return -1;
    };
    // SAFETY: see the function's contract.
    let (plan, plate, taps, maps) = unsafe {
        (
            &mut *plan,
            *plate.cast::<[i32; 4]>(),
            std::slice::from_raw_parts(taps, count),
            std::slice::from_raw_parts(maps, 12 * count),
        )
    };
    let pass = |(&taps, m): (&u32, &[f64])| LinePass {
        taps,
        step: [m[0], m[1]],
        centre: [m[2], m[3]],
        first: [m[4], m[5], m[6], m[7]],
        each: [m[8], m[9], m[10], m[11]],
    };
    let passes = taps.iter().zip(maps.chunks_exact(12)).map(pass).collect();
    plan.op(chain, Op::Line { plate, edge, passes }, None)
}

/// Adds to effect chain `chain` fx Camera Lens Blur over `picture`, [left,
/// top, right, bottom): an iris of `sides` and `lens`'s eighteen — the
/// iris's roundness and aspect, its rotation's, half a side's and a whole
/// side's turns as cosine and sine; the radius and the fringe; the light's
/// gain, threshold and saturation; how soft its circle's edge is, how big
/// red's, green's and blue's circles are of it, and how much of its colour
/// what is brighter than white keeps —, the light linear where `linear`,
/// keeping to the paper `paper` where not null and reading past it as
/// `edge` has it, the menu's word (`Edge::of_menu`) — 0 for none, where
/// there is no paper —, through blur map `map` where not -1. 0, or -1 where
/// the plan has no such chain or map, or the edge is none of the menu's or
/// not the paper's; see the last error.
///
/// # Safety
/// `plan` is live, `picture` holds four words, `lens` eighteen doubles and
/// `paper` is null or holds four words.
#[unsafe(no_mangle)]
#[allow(clippy::too_many_arguments)]
pub unsafe extern "C" fn gpu_engine_plan_chain_lens(
    plan: *mut Planned,
    chain: u32,
    picture: *const i32,
    sides: u32,
    lens: *const f64,
    linear: bool,
    paper: *const i32,
    edge: u32,
    map: i32,
) -> i32 {
    // SAFETY: see the function's contract.
    let (plan, picture, l, paper) =
        unsafe { (&mut *plan, *picture.cast::<[i32; 4]>(), &*lens.cast::<[f64; 18]>(), rect_or_none(paper)) };
    let Some(lens) = lens_of(sides, l, linear, (paper, edge)) else {
        return -1;
    };
    plan.op(chain, Op::Lens { picture, lens, map: None }, named(map))
}

/// The lens of an iris of `sides` and `l`'s eighteen, its light linear
/// where `linear`, keeping to `paper` and reading past it as `edge` has it
/// — as [`gpu_engine_plan_chain_lens`] takes them; none where the edge is
/// none of the menu's or not the paper's (the last error says).
fn lens_of(sides: u32, l: &[f64; 18], linear: bool, (paper, edge): (Option<[i32; 4]>, u32)) -> Option<Lens> {
    let paper = match (paper, Edge::of_menu(edge)) {
        (None, Some(Edge::Nothing)) => None,
        (Some(rect), Some(edge)) if edge != Edge::Nothing => Some(Paper { rect, edge }),
        _ => return fail(format!("an edge of {edge} for a paper of {paper:?}")),
    };
    Some(Lens {
        iris: Iris {
            sides,
            roundness: l[0],
            aspect: l[1],
            turn: [l[2], l[3]],
            half_side: [l[4], l[5]],
            side: [l[6], l[7]],
        },
        radius: l[8],
        fringe: l[9],
        softness: l[13],
        colours: [l[14], l[15], l[16]],
        light: Light { gain: l[10], threshold: l[11], saturation: l[12], linear, preserves: l[17] },
        paper,
    })
}

/// Runs fx Camera Lens Blur apart over what `read` kept of a chain — the
/// picture, unrounded where a blur put it, and its blur map, as the lens
/// in the chain reads them ([`Op::Read`]) —, the lens as
/// [`gpu_engine_plan_chain_lens`] takes it, on `composite`'s blurs, laid
/// against what it read at `mix` of 65535, its effect's own mix
/// ([`Chain::lens_apart`]): handed over with no wait. Its sums and gather
/// go to the device a batch at a time ([`LensBlur::run_then`]), and `told`
/// is called with `number` once it has put its picture over the chain's
/// rectangle — unrounded where a binding holds it, as the lens in the
/// chain hands it on —, the rectangle written to `rect` (column, row,
/// columns, rows) and the picture handed to `out` for the plans to put as
/// it is ([`gpu_engine_plan_chain_made`]) — or failed, `out` null; true
/// then.
/// False where the lens is refused as it is asked, or the mix is past
/// whole (the last error says): nothing is handed over, and `told` is not
/// called.
/// Where `since` is what a run of the same lens over the same picture made
/// — handed to the app, and its still — and `changed` the tiles changed
/// under it since (column, row, columns, rows), it puts again only what
/// its iris reaches from them, over what that made ([`LensSince`]). Once
/// `given_up` is 1 no more of it goes to the device, and `told` hears it
/// failed; 2, nobody waits for it yet, and it goes in parts no longer than a
/// screen's picture ([`GivenUp`]).
///
/// 🗣️lens-blur-sends-every-band-in-one-submit-Q1 a (유저 2026-12-18):
/// 「렌즈도 플러그인처럼 따로 돈다(항상)」 — 🔬Galaxy Tab, a lens of radius
/// 497.7 over a canvas: 16 s of the GPU's in one body, past 30 with a
/// fringe; the UI's read of a pool waited behind it into an ANR, and the
/// device was dropped (검증/메인PC 12-18). -Q2 a (the same day):
/// 「16비트로 넘긴다(법 그대로 · 메모리 2배)」 — ↩️its tiles landed in the
/// pool as a plug-in's till then, rounded at the lens's boundary.
///
/// [`Chain::lens_apart`]: crate::kernels::chain::Chain::lens_apart
/// [`LensBlur::run_then`]: crate::kernels::effects::blur::lens::LensBlur::run_then
///
/// # Safety
/// `composite`, `engine` and `read` are live, `composite` made on `engine`,
/// and `composite` and `read` live till `told` is called; `picture` holds
/// four words, `lens` eighteen doubles and `paper` is null or holds four
/// words; `since` is null or a picture handed to the app, held through the
/// call, and `changed` holds four words where it is not null; `given_up` is
/// null or a word live till `told` is called; `rect` four
/// writable words and `out` one, each live till `told` is called; and
/// `told` is one any thread may call.
#[unsafe(no_mangle)]
#[allow(clippy::too_many_arguments)]
pub unsafe extern "C" fn gpu_engine_lens_render_read_unwaited(
    composite: *const Composite,
    engine: *const Engine,
    read: *const ChainRead,
    picture: *const i32,
    sides: u32,
    lens: *const f64,
    linear: bool,
    paper: *const i32,
    edge: u32,
    mix: u32,
    since: *const PluginMade,
    changed: *const i32,
    given_up: *const u32,
    rect: *mut i32,
    out: *mut *mut PluginMade,
    told: Listener,
    number: u64,
) -> bool {
    // SAFETY: see the function's contract.
    let (engine, picture, l, paper) =
        unsafe { (&*engine, *picture.cast::<[i32; 4]>(), &*lens.cast::<[f64; 18]>(), rect_or_none(paper)) };
    let Some(lens) = lens_of(sides, l, linear, (paper, edge)) else {
        return false;
    };
    if mix > WHOLE {
        fail::<()>(format!("a mix of {mix}, past whole"));
        return false;
    }
    // Taken as the call is made: the app may let go of it after.
    // SAFETY: see the function's contract.
    let since = unsafe { (since.as_ref(), rect_or_none(changed)) };
    let since = match since {
        (Some(made), Some([x0, y0, columns, rows])) => Some(LensSince {
            made: made.tiles.clone(),
            rect: made.rect,
            changed: TileRect { x0, y0, columns: columns.max(0) as u32, rows: rows.max(0) as u32 },
        }),
        _ => None,
    };
    // SAFETY: live till `told` is called (the function's contract).
    let given_up = unsafe { GivenUp::told_by(given_up) };
    let run = move |engine: &Engine, _: &[wgpu::Buffer], then: Box<dyn FnOnce(Option<PluginMade>) + Send>| {
        // SAFETY: each lives till `told` is called (the function's
        // contract).
        let (composite, read) = unsafe { (&*composite, &*read) };
        let Some(kept) = read.kept() else {
            return then(None);
        };
        let rect = kept.rect;
        let made = move |(tiles, hands)| PluginMade { rect, tiles, far: 0, hands };
        let put = move |_: &Engine, out: Option<(Lent, Hands)>| then(out.map(made));
        composite.chains(engine).lens_apart(engine, kept, picture, (&lens, mix), (since, given_up), put);
    };
    let answer = move |engine: &Engine, made: Option<PluginMade>| {
        let Some(made) = made else {
            // SAFETY: live till `told` is called (the function's contract).
            unsafe { *out = std::ptr::null_mut() };
            return false;
        };
        let TileRect { x0, y0, columns, rows } = made.rect;
        // SAFETY: live till `told` is called (the function's contract).
        unsafe {
            *rect.cast::<[i32; 4]>() = [x0, y0, columns as i32, rows as i32];
            *out = made.handed(engine);
        }
        true
    };
    // SAFETY: what `run` holds lives till `told` is called; `out`, `rect`
    // and `told` are the function's contract.
    engine.posted(unsafe { told_body(engine, &[], (told, number), run, answer) });
    true
}


/// Adds a blur map read from the tiles `composited` holds — over the blur's
/// own rectangle, as a run over its tiles put them — through channel
/// `channel` (0 red, 1 green, 2 blue, 3 alpha, 4 luminance), in focus at
/// `focal` (0 to 255) and inverted where `inverts`; returns the index a
/// lens blur reads it by, or -1 for no such channel (see the last error).
///
/// # Safety
/// `plan` and `composited` are live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_plan_map_laid(
    plan: *mut Planned,
    composited: *const Composited,
    channel: u32,
    focal: f64,
    inverts: bool,
) -> i32 {
    // SAFETY: see the function's contract.
    let (plan, composited) = unsafe { (&mut *plan, &*composited) };
    let Some(channel) = map_channel(channel) else {
        return -1;
    };
    plan.map(MapFrom::Laid(Lent::alone(composited.out.clone())), channel, Focus { focal, inverts })
}

/// How many steps the plan has: where the steps a blur map is drawn from
/// begin ([`gpu_engine_plan_map_drawn`]).
///
/// # Safety
/// `plan` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_plan_steps(plan: *const Planned) -> u32 {
    // SAFETY: see the function's contract.
    unsafe { &*plan }.body.steps.len() as u32
}

/// Takes the plan's steps from step `first` on as the steps a blur map is
/// drawn from — drawn alone over the blur's rectangle, as they show by
/// themselves —, read through `channel`, in focus at `focal` and inverted
/// where `inverts` as [`gpu_engine_plan_map_laid`]'s; returns the index a
/// lens blur reads it by, or -1 where the plan has fewer steps or no such
/// channel (see the last error).
///
/// # Safety
/// `plan` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_plan_map_drawn(
    plan: *mut Planned,
    first: u32,
    channel: u32,
    focal: f64,
    inverts: bool,
) -> i32 {
    // SAFETY: see the function's contract.
    let plan = unsafe { &mut *plan };
    let first = first as usize;
    if first > plan.body.steps.len() {
        fail::<()>(format!("a map drawn from step {first} of {}", plan.body.steps.len()));
        return -1;
    }
    let Some(channel) = map_channel(channel) else {
        return -1;
    };
    let steps = plan.adds().steps.split_off(first);
    plan.map(MapFrom::Drawn(steps), channel, Focus { focal, inverts })
}

/// The executor, its full pass compiled. Null on failure; see the last
/// error.
///
/// # Safety
/// `engine` is live; the executor is freed before it.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_composite_new(engine: *const Engine) -> *mut Composite {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    engine.on_thread(|| {
        Composite::new(engine).map_or(std::ptr::null_mut(), |composite| engine.hands(composite))
    })
}

/// The executor, its full pass compiled and with it the one that stores to
/// a surface of BGRA or RGBA 8-bit unorm texels — as
/// `gpu_engine_surface_new` makes for the same `bgra`, and a window is
/// RGBA — the two at once ([`Composite::showing`]): an app asks where it
/// makes the executor, off the thread its frames are built on, and its
/// first show compiles nothing there. Null on failure; see the last error.
///
/// # Safety
/// `engine` is live; the executor is freed before it.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_composite_showing(engine: *const Engine, bgra: bool) -> *mut Composite {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    engine.on_thread(|| {
        Composite::showing(engine, Some(surface_format(bgra)))
            .map_or(std::ptr::null_mut(), |composite| engine.hands(composite))
    })
}

/// Makes the effect chains ready for their first run, on the calling
/// thread: their blurs compiled if they are not — waited for where another
/// thread is at it ([`Composite::chains`]) — and the engine's pace, which
/// their lens blur, plug-ins and a walk cut their work by, measured if it
/// is not, with what a step costs the pass that takes any plan
/// ([`Composite::paced`]). An app asks off the thread its frames are built
/// on, and runs no plan that names a chain before this has returned.
///
/// 🚨THE PACE IS MEASURED HERE, NOT UNDER A CHAIN'S FIRST RUN (브러시/렌더링
/// 2026-12-09, card a-frame-picture-compose-holds-the-engine-thread-300-ms):
/// its probe waits for the GPU some thirty times, and a body handed over
/// unwaited keeps the engine's thread through a wait, every body behind it
/// waiting (`EngineThread::stands_aside`) — this one stands aside.
/// 🔬Surface Pro 11, 12-09: a frame picture's compose held the engine's
/// thread 230–524 ms at a session's first lens blur, 139–355 ms of it the
/// probe's 32–40 waits, where a lens blur's own run took 35 ms. ⚠️The app's
/// wait window stands as much longer: what a first use would pay is paid
/// behind it (🗣️유저 2026-11-25, the-galaxy-tab-canvas-went-slow-on-build-
/// 1095-Q17 「전부 끝낸 뒤 연다」).
///
/// # Safety
/// `composite` and `engine` are live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_composite_chains(composite: *const Composite, engine: *const Engine) {
    // SAFETY: see the function's contract.
    let (composite, engine) = unsafe { (&*composite, &*engine) };
    engine.on_thread(|| {
        composite.chains(engine);
        // None where the device refused a probe: a chain's run asks again
        // and says why, as it compiles what was left uncompiled, and a walk
        // goes in small submits (`Composite::a_submit`).
        let _ = composite.paced(engine);
    })
}

/// Whether `composite`'s passes read what a workgroup's tent taps reach of
/// a row once, into a window the workgroup shares, from here on
/// ([`Composite::window`]) — off till this says otherwise: the debug
/// window's switch. Asks nothing of the engine's thread or the device.
///
/// # Safety
/// `composite` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_composite_windowed(composite: *const Composite, windowed: bool) {
    // SAFETY: see the function's contract.
    let composite = unsafe { &*composite };
    composite.window(windowed);
}

/// The composite variant `engine`'s pictures are made under from here on
/// (kernels/pool's `Pictures::made_under`) — 0, as their plans lay them, till this says
/// otherwise: the debug window's switch, each other its pixels wrong.
/// Asks nothing of the engine's thread or the device.
///
/// # Safety
/// `engine` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_pictures_variant(engine: *const Engine, variant: u32) {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    engine.pictures.made_under(variant);
}

/// # Safety
/// `composite` came from `gpu_engine_composite_new`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_composite_free(composite: *mut Composite) {
    // SAFETY: see the function's contract.
    unsafe { let_go(composite) };
}

/// Composites `plan` over the `count` output tiles at `tiles` — a canvas
/// tile column then row each — with nothing outside the pixels `extent`,
/// [left, top, right, bottom), and submits the work. Null on failure; see
/// the last error.
///
/// # Safety
/// Every pointer is live, the pool and the executor were made on `engine`;
/// `tiles` holds `2 × count` words and `extent` four.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_composite_run(
    composite: *const Composite,
    engine: *const Engine,
    pool: *const Pool,
    plan: *const Planned,
    tiles: *const i32,
    count: usize,
    extent: *const i32,
) -> *mut Composited {
    // SAFETY: see the function's contract.
    let (composite, engine, pool, plan) = unsafe { (&*composite, &*engine, &*pool, &*plan) };
    engine.on_thread(|| {
        // SAFETY: see the function's contract.
        let (words, extent) = unsafe { (std::slice::from_raw_parts(tiles, 2 * count), *extent.cast::<[i32; 4]>()) };
        let tiles: Vec<(i32, i32)> = words.chunks_exact(2).map(|tile| (tile[0], tile[1])).collect();
        let widest = composite.widest();
        let ran = plan.laid(pool, |laid| composite.run(engine, laid, &tiles, extent, widest));
        ran.map_or(std::ptr::null_mut(), |composited| engine.hands(composited))
    })
}

/// Copies `composited`'s pixels — straight RGBA8, tile after tile in the
/// order asked — into `bytes` once the GPU is done, `capacity` of them at
/// most. False on failure; see the last error.
///
/// # Safety
/// `engine` and `composited` are live and `bytes` holds `capacity`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_composited_read(
    engine: *const Engine,
    composited: *const Composited,
    bytes: *mut u8,
    capacity: usize,
) -> bool {
    // SAFETY: see the function's contract.
    let (engine, composited) = unsafe { (&*engine, &*composited) };
    engine.on_thread(|| {
        let Some(read) = engine.read_buffer(&composited.out) else {
            return false;
        };
        let count = read.len().min(capacity);
        // SAFETY: `bytes` holds `capacity`, and `count` is no more.
        unsafe { std::ptr::copy_nonoverlapping(read.as_ptr(), bytes, count) };
        true
    })
}

/// The bytes a run over `count` output tiles puts.
#[unsafe(no_mangle)]
pub extern "C" fn gpu_engine_composited_bytes(count: usize) -> u64 {
    count as u64 * TILE_BYTES
}

/// # Safety
/// `composited` came from `gpu_engine_composite_run`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_composited_free(composited: *mut Composited) {
    // SAFETY: see the function's contract.
    unsafe { let_go(composited) };
}

/// Composites `plan` onto the pixels `rect` of `target` — [left, top,
/// right, bottom) — leaving the rest of it as it was, and waits for the GPU;
/// returns how many passes it took, -1 on failure (see the last error).
/// `target` is what the screen shows: a surface's texture
/// (`gpu_engine_surface_texture`).
///
/// # Safety
/// Every pointer is live, made on `engine`; `rect` holds four words.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_composite_show(
    composite: *const Composite,
    engine: *const Engine,
    pool: *const Pool,
    plan: *const Planned,
    target: *const wgpu::Texture,
    rect: *const u32,
) -> isize {
    // SAFETY: see the function's contract.
    let (composite, engine, pool, plan, target) = unsafe { (&*composite, &*engine, &*pool, &*plan, &*target) };
    engine.on_thread(|| {
        // SAFETY: see the function's contract.
        let rect = unsafe { *rect.cast::<[u32; 4]>() };
        let widest = composite.widest();
        let shown = plan.laid(pool, |laid| composite.show(engine, laid, target, rect, widest));
        shown.map_or(-1, |passes| passes as isize)
    })
}

/// The screen of a canvas's composite over the pixels `extent` — [left,
/// top, right, bottom): the page and what lies past it — shown on Blend's
/// radius `floor` at least, nothing composed on it yet. Null on failure;
/// see the last error.
///
/// # Safety
/// `engine` is live, and `extent` holds four words.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_screen_new(
    engine: *const Engine,
    extent: *const i32,
    floor: f64,
) -> *mut Arc<ScreenAndBytes> {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    // SAFETY: see the function's contract.
    let extent = unsafe { *extent.cast::<[i32; 4]>() };
    Screen::new(extent, floor).map_or(std::ptr::null_mut(), |screen| {
        let screen = Arc::new(ScreenAndBytes::new(screen));
        // Its canvas is kept in the engine's pictures (`Kept::made`),
        // whose rest tells it to weigh again ([`Weighs`]) — written among
        // those told on the engine's thread, in turn before any body that
        // comes to the screen: a making that takes a hand on the engine
        // besides handing its thing out is a body for that thread
        // (`shared/every_verb.rs`, `hands_out_alone`).
        let weighs: Weak<ScreenAndBytes> = Arc::downgrade(&screen);
        let handed = Sent((engine.pictures.clone(), weighs));
        engine.posted(move || {
            let (pictures, weighs) = handed.taken();
            pictures.weighed_by(weighs);
            Some(())
        });
        engine.hands(screen)
    })
}

/// Lets go of `screen` on the engine's thread, its caller waiting for none
/// of it — behind the bodies handed over ahead, which read it as they
/// run —, its part of [`KEPT_BYTES`] counted off here first
/// ([`ScreenAndBytes::counted_off`]; `device::let_go_unwaited` has why a
/// free that counts does so). 🚨Waited for, the UI stood behind every
/// compose handed over ahead of it: 44.2 ms as a row's onion came on, 80.4
/// and 36.0 ms with every one on (🔬캔버스 베이스 패널, the Surface, profile,
/// 2026-11-15 18:17 — the-ui-thread-never-enters-the-driver, 「다음 문」).
/// ⏳브러시/렌더링 2026-11-16; the user's to overturn.
///
/// # Safety
/// `screen` came from `gpu_engine_screen_new`, and is let go of once.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_screen_free(screen: *mut Arc<ScreenAndBytes>) {
    // SAFETY: see the function's contract.
    if let Some(kept) = unsafe { screen.as_ref() } {
        kept.counted_off();
    }
    // SAFETY: see the function's contract.
    unsafe { let_go_unwaited(screen) };
}

/// The bytes `screen` keeps — its canvas's tiles: what the budgets and
/// the memory census weigh it by, as its last body handed
/// over left them, and as the last rest's folds, through, left them
/// since ([`ScreenAndBytes`]).
///
/// # Safety
/// `screen` came from `gpu_engine_screen_new`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_screen_bytes(screen: *const Arc<ScreenAndBytes>) -> u64 {
    // SAFETY: see the function's contract.
    unsafe { &*screen }.bytes.load(Ordering::Relaxed)
}

/// A view's sheets between its shows ([`Shown`]), and what they keep as
/// its last show left them — what the memory census weighs them by.
#[derive(Default)]
pub struct ShownSheets {
    shown: Mutex<Shown>,
    bytes: AtomicU64,
}

/// A view's sheets, none yet: what a view that shows screens again and
/// again hands each show (`gpu_engine_screen_show_stack`), from its first
/// to its last.
///
/// # Safety
/// `engine` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_shown_new(engine: *const Engine) -> *mut ShownSheets {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    engine.hands(ShownSheets::default())
}

/// Lets go of `shown` on the engine's thread, behind every show handed
/// it, its caller waiting for none of it.
///
/// # Safety
/// `shown` came from `gpu_engine_shown_new`, and is not used after.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_shown_free(shown: *mut ShownSheets) {
    // SAFETY: see the function's contract.
    unsafe { let_go_unwaited(shown) };
}

/// What `shown`'s sheets keep, as the last show handed it left them.
///
/// # Safety
/// `shown` came from `gpu_engine_shown_new`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_shown_bytes(shown: *const ShownSheets) -> u64 {
    // SAFETY: see the function's contract.
    unsafe { &*shown }.bytes.load(Ordering::Relaxed)
}

/// Writes to `apart` the box round the pixels — [left, top, right,
/// bottom) — where `screen` shows otherwise than `other` as a show handed
/// over now reads them: the tiles each holds at another slot
/// ([`Screen::apart`]), an empty box where none. False, nothing written,
/// where that is not told at once — a body that lays one of the two
/// handed over and not yet through, one of them laid this moment,
/// nothing composed on one, or the two over other pixels. Waits
/// for nothing: a show asks it on the UI's thread, of the screen its
/// target holds and the one it shows (card
/// playback-over-green-frames-is-slow-on-the-tab).
///
/// # Safety
/// `screen` and `other` came from `gpu_engine_screen_new`, and are handed
/// bodies by this caller alone; `apart` holds four words.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_screens_apart(
    screen: *const Arc<ScreenAndBytes>,
    other: *const Arc<ScreenAndBytes>,
    apart: *mut i32,
) -> bool {
    // SAFETY: see the function's contract.
    let (screen, other) = unsafe { (&*screen, &*other) };
    let Some(told) = screen.apart(other) else {
        return false;
    };
    // SAFETY: `apart` holds four words (the function's contract).
    unsafe { apart.cast::<[i32; 4]>().write(told) };
    true
}

/// A screen as the ABI hands it out: the screen, in the hands of its
/// verbs' bodies alone — each handed to the engine's thread unwaited
/// ([`Engine::posted`]) — and the bytes it keeps, told there as they
/// change: what the budgets and the census read on their own thread
/// ([`gpu_engine_screen_bytes`]) while such a body is under way, and its
/// part of [`KEPT_BYTES`] till its free.
///
/// Handed out in an `Arc`: the pictures' pool keeps a hand on it too,
/// weak, to tell it to weigh again once a rest's folds are through
/// ([`Weighs`]) — a picture no body comes to after the rest, a
/// playback's, would tell what it weighed before the folds for good.
pub(crate) struct ScreenAndBytes {
    /// Written by a body that lays it ([`ScreenAndBytes::with`]), read by
    /// one that shows it or lays another over it
    /// ([`ScreenAndBytes::kept`]) — and, beside a show's, by two screens
    /// told apart on the UI's thread ([`ScreenAndBytes::apart`]). ↩️A
    /// mutex till 2026-12-13: the show of the frame before still held the
    /// screen it showed as the next frame's asked it, and that was told
    /// nothing.
    screen: RwLock<Screen>,
    bytes: AtomicU64,
    /// Whether [`KEPT_BYTES`] holds `bytes` still: till its free counts
    /// them off ([`ScreenAndBytes::counted_off`]) on its caller's thread,
    /// as a body handed over ahead may still run and tell. Told and
    /// counted off under it alone: a body's tail holds it for two words,
    /// and never the free for the body.
    counted: Mutex<bool>,
    /// How many bodies that lay its canvas are handed over and not yet
    /// through ([`ScreenAndBytes::laying`]): while any is, what its canvas
    /// holds is not what a show handed over now reads
    /// ([`gpu_engine_screens_apart`]).
    laid: AtomicUsize,
}

impl ScreenAndBytes {
    fn new(screen: Screen) -> Self {
        let bytes = screen.bytes();
        KEPT_BYTES.fetch_add(bytes, Ordering::Relaxed);
        let (screen, bytes) = (RwLock::new(screen), AtomicU64::new(bytes));
        Self { screen, bytes, counted: Mutex::new(true), laid: AtomicUsize::new(0) }
    }

    /// One more body that lays its canvas, handed over now: the body holds
    /// what this returns, which counts it through as it ends, run or not
    /// ([`Laying`]).
    fn laying(self: &Arc<Self>) -> Laying {
        self.laid.fetch_add(1, Ordering::AcqRel);
        Laying(Arc::clone(self))
    }

    /// The box round the pixels its canvas shows otherwise than `other`'s
    /// ([`Screen::apart`]), each as a show handed over now reads it — none
    /// where that is not told here at once: a body that lays one of the
    /// two handed over and not yet through, or one of them laid this
    /// moment. Read beside a show, which reads them too. Waits for nothing.
    fn apart(&self, other: &Self) -> Option<[i32; 4]> {
        if std::ptr::eq(self, other) {
            return Some([0; 4]);
        }
        if self.laid.load(Ordering::Acquire) > 0 || other.laid.load(Ordering::Acquire) > 0 {
            return None;
        }
        let (mine, theirs) = (self.screen.try_read().ok()?, other.screen.try_read().ok()?);
        mine.apart(&theirs)
    }

    /// The screen as a body reads it — a show, a film a compose lays over.
    fn kept(&self) -> RwLockReadGuard<'_, Screen> {
        self.screen.read().unwrap_or_else(PoisonError::into_inner)
    }

    /// What `work` makes of the screen, in its hands — and the bytes it
    /// keeps told after.
    fn with<T>(&self, work: impl FnOnce(&mut Screen) -> T) -> T {
        let mut screen = self.screen.write().unwrap_or_else(PoisonError::into_inner);
        let worked = work(&mut screen);
        self.told(screen.bytes());
        worked
    }

    /// `bytes` told as what it keeps, and its part of [`KEPT_BYTES`] moved
    /// by as many in one step — till its free has counted it off.
    fn told(&self, bytes: u64) {
        let counted = self.counted.lock().unwrap_or_else(PoisonError::into_inner);
        let had = self.bytes.swap(bytes, Ordering::Relaxed);
        if *counted {
            // Up or down in one step: the difference, wrapped, takes where
            // the bytes are fewer, as `fetch_add` wraps too.
            KEPT_BYTES.fetch_add(bytes.wrapping_sub(had), Ordering::Relaxed);
        }
    }

    /// Its part of [`KEPT_BYTES`] counted off, by its free's caller: the
    /// bodies handed over ahead of the free may still run, and what they
    /// tell from here counts nowhere.
    fn counted_off(&self) {
        let mut counted = self.counted.lock().unwrap_or_else(PoisonError::into_inner);
        *counted = false;
        KEPT_BYTES.fetch_sub(self.bytes.load(Ordering::Relaxed), Ordering::Relaxed);
    }
}

/// A body that lays a screen's canvas, handed over
/// ([`ScreenAndBytes::laying`]): counted through as it is dropped — as its
/// body ends, past the screen's lock, or with the body where it never runs.
struct Laying(Arc<ScreenAndBytes>);

impl Drop for Laying {
    fn drop(&mut self) {
        self.0.laid.fetch_sub(1, Ordering::AcqRel);
    }
}

impl Weighs for ScreenAndBytes {
    fn weighs_again(&self) {
        self.with(Screen::weighed_again);
    }
}

/// The bytes every screen keeps — its canvas's ([`Screen::bytes`]) —,
/// each as its last body told them, till its free:
/// what [`gpu_engine_kept_bytes`] reads, for the leak pins.
///
/// ↩️Counted where a picture's tiles were made and dropped (kept.rs's
/// `Kept`) till 2026-11-16, when a screen's free came to wait for none of
/// the bodies ahead of it ([`gpu_engine_screen_free`]): counted off where
/// it is dropped, it would read late; counted off ahead, by what its last
/// body told, a body still under way would count the tiles it made and
/// dropped past it — off twice, or below nothing. Counted where the screen
/// tells its bytes, a screen's part moves in one step, and its free takes
/// it whole.
static KEPT_BYTES: AtomicU64 = AtomicU64::new(0);

/// The bytes of every picture the engine keeps — every screen's canvas
/// ([`KEPT_BYTES`]).
#[unsafe(no_mangle)]
pub extern "C" fn gpu_engine_kept_bytes() -> u64 {
    KEPT_BYTES.load(Ordering::Relaxed)
}

/// The bytes `engine` keeps for pictures that are no picture's: the slots
/// nobody holds on the pages of their pool (kernels/pool's `Pictures`) —
/// they stay made for the next picture — the composite's work buffer and
/// the one its walks and shows read their words from
/// ([`super::Work`]) and the buffers its composes run in and its shows
/// are drawn through, kept from one to the next while a hand is at work
/// and none at rest ([`super::Spares`]). For the memory census, which weighs each picture
/// by its own tiles (`gpu_engine_screen_bytes`).
///
/// # Safety
/// `engine` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_pictures_idle_bytes(engine: *const Engine) -> u64 {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    engine.pictures.idle_bytes() + work_bytes(engine) + spares_bytes(engine)
}

/// The bytes of the buffers `engine`'s walks and shows run in and read
/// their words from, kept from one to the next ([`super::Work`]).
pub(super) fn work_bytes(engine: &Engine) -> u64 {
    engine.work.bytes() + engine.plans.bytes()
}

/// `engine`'s spares that are buffers ([`super::Spares`]): a walk's, and
/// what an export makes its frames in and reads them back through.
fn buffer_spares(engine: &Engine) -> [&super::Spares; 3] {
    [&engine.spares, &engine.exported, &engine.read_back]
}

/// `engine`'s spares that are textures: what a show is drawn through, and
/// what a shot is shown on.
fn texture_spares(engine: &Engine) -> [&super::Spares<wgpu::Texture>; 2] {
    [&engine.drawn_spares, &engine.shots]
}

/// The bytes `engine`'s spares keep, of every kind.
fn spares_bytes(engine: &Engine) -> u64 {
    let buffers = buffer_spares(engine).map(super::Spares::bytes);
    let textures = texture_spares(engine).map(super::Spares::bytes);
    buffers.iter().chain(&textures).sum()
}

/// The bytes of the pages `engine`'s pictures have their tiles on, made
/// (kernels/pool's `Pictures::bytes`) — a page whole, its free slots too:
/// the frame statistics' MEMORY line, beside what the OS says the app
/// holds (card the-galaxy-tab-canvas-went-slow-on-build-1095, 2026-11-24:
/// 520 → 1372 MB at a pen's first touch, none of it the screens').
///
/// # Safety
/// `engine` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_pictures_bytes(engine: *const Engine) -> u64 {
    // SAFETY: see the function's contract.
    unsafe { &*engine }.pictures.bytes()
}

/// The bytes of the tiles `engine`'s pictures hold that none of them
/// weighs: made by a picture let go since, and held by others made of the
/// same (kernels/pool's `Told`; F-610 — a tile is weighed once, by the
/// picture that made it, `gpu_engine_screen_bytes`). What the playback's
/// budget and the memory census weigh beside the pictures' own, as the
/// last picture let go left them.
///
/// # Safety
/// `engine` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_pictures_unowned_bytes(engine: *const Engine) -> u64 {
    // SAFETY: see the function's contract.
    unsafe { &*engine }.pictures.unowned_bytes()
}

/// Gives back what `engine` keeps for pictures nobody holds
/// (`gpu_engine_pictures_idle_bytes`) till it is `most_idle` bytes: the
/// pages of their pool with every slot free, the last first
/// (`Pictures::give_back`), then the buffers the last walk made for
/// itself, the last show was drawn through and the last frame exported was
/// made in ([`super::Spares`]) and
/// then the composite's work buffer and the one of its words
/// ([`super::Work`]), each where what is left is still past it. All of it at a
/// memory warning; where a budget moved, what lies past the room the
/// budget has left — as the cels' pool keeps within its own
/// (`gpu_engine_pool_give_back`).
///
/// # Safety
/// `engine` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_pictures_give_back(engine: *const Engine, most_idle: u64) {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    engine.on_thread(|| {
        engine.pictures.give_back(engine, most_idle);
        let kept = || engine.pictures.idle_bytes() + work_bytes(engine) + spares_bytes(engine);
        if kept() > most_idle {
            buffer_spares(engine).iter().for_each(|spares| spares.let_go());
            texture_spares(engine).iter().for_each(|spares| spares.let_go());
        }
        if kept() > most_idle {
            engine.work.let_go();
            engine.plans.let_go();
        }
    })
}

/// The hand rests: lets go of every buffer `engine`'s composes ran in, its
/// shows were drawn through and its exports made their frames in, kept for
/// the next ([`super::Spares`]), and keeps none that comes home from then
/// till one is taken again (`Spares::rest`); and folds
/// the tiles of the pictures it keeps, till a picture is made again
/// (`Pictures::rests`); and wakes what is compiled apart for no plan now
/// (`Apart::rests`) — on the engine's thread, in turn behind what was handed to it before
/// ([`Engine::posted`]), its caller waiting for none of it. ⛔Not ahead of
/// that turn: a compose handed over and not yet run takes a spare as it
/// runs, a hand at work by the engine's books, and what it brought home
/// would lie there through the rest. The driver's letting go is the
/// thread for pages' (`Spares::dropping_on`).
///
/// 🗣️유저 2026-11-20 23:20 (a-transform-drag-over-folder-rows-draws-a-
/// frame-in-a-third-of-a-second-Q1 = b): 「손을 떼면 바로 놓는다」 — the
/// law and its words are at the head of spares.rs. When a hand rests is
/// its caller's to say (`GpuEngine.restsAfter`).
///
/// `told` is called with `number` once the folds of this rest are
/// through, on the engine's thread: true where the pictures were weighed
/// again as they lie — a screen's bytes read lighter from then
/// ([`gpu_engine_screen_bytes`]), and what keeps pictures within a line
/// has more room than it had —, false where they were not
/// (`Pictures::rests`).
///
/// # Safety
/// `engine` is live, and till what is handed here has run — as what a
/// compose is handed is ([`gpu_engine_screen_compose`]). `told` is one any
/// thread may call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_pictures_rest(
    engine: *const Engine,
    told: Listener,
    number: u64,
) {
    let told = told.now();
    let handed = Sent(engine);
    // SAFETY: see the function's contract.
    unsafe { &*engine }.posted(move || {
        // SAFETY: live till this has run (the function's contract).
        let engine = unsafe { &*handed.taken() };
        buffer_spares(engine).iter().for_each(|spares| spares.rest());
        texture_spares(engine).iter().for_each(|spares| spares.rest());
        engine.apart.rests(engine);
        engine.pictures.rests(engine, told_by(told, number));
        Some(())
    });
}

/// Composites `plan` onto `screen`'s canvas over its tiles that meet the
/// pixels `changed` — [left, top, right, bottom); the whole canvas the
/// first time — and submits the work: on the engine's thread, its caller
/// waiting for none of it ([`Engine::posted`]). Its failure is the calling
/// thread's next done's (`gpu_engine_done_then`). `changed`, the pool's
/// pages and its stamps are taken as it is called; `plan` is read as it
/// runs.
///
/// 🚨THE STAMPS WITH THE PAGES, HERE (F-610): the pool's books are its
/// caller's, and a slot the plan names may be let go and handed out again
/// before this runs — its stamp then another tile's, and a picture told by
/// it taken for one made of that tile.
///
/// # Safety
/// Every pointer is live, the pool and the executor were made on `engine`;
/// `changed` holds four words. Nothing adds to `plan` from here on, and
/// what is handed is let go of on the engine's thread ([`let_go`]), behind
/// this in turn.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_screen_compose(
    screen: *const Arc<ScreenAndBytes>,
    composite: *const Composite,
    engine: *const Engine,
    pool: *const Pool,
    plan: *const Planned,
    changed: *const i32,
) {
    // SAFETY: see the function's contract.
    let (changed, pool, laying) =
        unsafe { (*changed.cast::<[i32; 4]>(), (*pool).taken(), (*screen).laying()) };
    let handed = Sent((screen, composite, engine, plan));
    // SAFETY: see the function's contract.
    unsafe { &*engine }.posted(move || {
        let _laying = laying;
        let (screen, composite, engine, plan) = handed.taken();
        // SAFETY: live till let go of, behind this (the function's
        // contract).
        let (screen, composite, engine, plan) = unsafe { (&*screen, &*composite, &*engine, &*plan) };
        plan.laid_as_taken(&pool, |plan| {
            screen.with(|screen| screen.compose(engine, composite, plan, changed, composite.widest()))
        })
    });
}

/// Runs `plan`'s chains as a compose over the pixels `extent` — [left,
/// top, right, bottom) — runs them first, composited onto nothing
/// ([`Composite::run_chains`]): what they read for the host kept. Submits
/// the work as [`gpu_engine_screen_compose`] does.
///
/// # Safety
/// As [`gpu_engine_screen_compose`]'s, with no screen; `extent` holds four
/// words.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_composite_run_chains(
    composite: *const Composite,
    engine: *const Engine,
    pool: *const Pool,
    plan: *const Planned,
    extent: *const i32,
) {
    // SAFETY: see the function's contract.
    let (extent, pool) = unsafe { (*extent.cast::<[i32; 4]>(), (*pool).taken()) };
    let handed = Sent((composite, engine, plan));
    // SAFETY: see the function's contract.
    unsafe { &*engine }.posted(move || {
        let (composite, engine, plan) = handed.taken();
        // SAFETY: live till let go of, behind this (the function's
        // contract).
        let (composite, engine, plan) = unsafe { (&*composite, &*engine, &*plan) };
        plan.laid_as_taken(&pool, |plan| composite.run_chains(engine, plan, extent, composite.widest()))
    });
}

/// Runs the first chain of `plan` its hold keeps nothing of yet, and no
/// other ([`Composite::run_a_chain`]) — nothing where none is left. No
/// hand waits for it: it goes behind what one does ([`Engine::posted_behind`]), and
/// `then` is told with `wait` once the GPU is through with it, as
/// `gpu_engine_done_then`'s is.
///
/// # Safety
/// As [`gpu_engine_composite_run_chains`]'s — but that what it reads is
/// written by none till `then` is told, which a body handed over after it
/// is not behind. `then` is one any thread may call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_composite_run_a_chain(
    composite: *const Composite,
    engine: *const Engine,
    pool: *const Pool,
    plan: *const Planned,
    extent: *const i32,
    then: Listener,
    wait: u64,
) {
    // SAFETY: see the function's contract.
    let (engine, extent, pool) = unsafe { (&*engine, *extent.cast::<[i32; 4]>(), (*pool).taken()) };
    let handed = Sent((composite, plan));
    let body = move |engine: &Engine| {
        let (composite, plan) = handed.taken();
        // SAFETY: live till let go of, which waits for this
        // (`EngineThread::drops`).
        let (composite, plan) = unsafe { (&*composite, &*plan) };
        plan.laid_as_taken(&pool, |plan| composite.run_a_chain(engine, plan, extent, composite.widest()))
    };
    engine.posted_behind(body, engine.tells_its_caller(then, wait));
}

/// Composites `plan` onto `screen`'s canvas, nothing composed on it yet,
/// over its tiles that meet the pixels `fresh` — [left, top, right,
/// bottom) — and copies every other tile `film`'s canvas keeps from it as
/// it is; submits the work, as [`gpu_engine_screen_compose`] does.
///
/// # Safety
/// As [`gpu_engine_screen_compose`]'s, and `film` is not `screen`; `fresh`
/// holds four words.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_screen_compose_over(
    screen: *const Arc<ScreenAndBytes>,
    film: *const Arc<ScreenAndBytes>,
    composite: *const Composite,
    engine: *const Engine,
    pool: *const Pool,
    plan: *const Planned,
    fresh: *const i32,
) {
    // SAFETY: see the function's contract.
    let (fresh, pool, laying) =
        unsafe { (*fresh.cast::<[i32; 4]>(), (*pool).taken(), (*screen).laying()) };
    let handed = Sent((screen, film, composite, engine, plan));
    // SAFETY: see the function's contract.
    unsafe { &*engine }.posted(move || {
        let _laying = laying;
        let (screen, film, composite, engine, plan) = handed.taken();
        // SAFETY: live till let go of, behind this (the function's
        // contract).
        let (screen, film, composite, engine, plan) =
            unsafe { (&*screen, &*film, &*composite, &*engine, &*plan) };
        let film = film.kept();
        plan.laid_as_taken(&pool, |plan| {
            screen.with(|screen| screen.compose_over(engine, composite, plan, &film, fresh, composite.widest()))
        })
    });
}

/// `count` items at `items`, copied — none for a count of none, wherever
/// `items` points.
///
/// # Safety
/// `items` holds `count` items where `count` is not 0.
unsafe fn copied<T: Copy>(items: *const T, count: usize) -> Vec<T> {
    match count {
        0 => Vec::new(),
        // SAFETY: see the function's contract.
        _ => unsafe { std::slice::from_raw_parts(items, count) }.to_vec(),
    }
}

/// What `work` makes of `screens`, each read till it is done. None, saying
/// so, where one is named twice: each is locked once, and would wait on
/// itself.
///
/// # Safety
/// Every one is live till this returns.
unsafe fn with_screens<T>(
    screens: &[*const Arc<ScreenAndBytes>],
    work: impl FnOnce(&[&Screen]) -> Option<T>,
) -> Option<T> {
    if let Some(twice) = (1..screens.len()).find(|&k| screens[..k].contains(&screens[k])) {
        return fail(format!("the show names screen {twice} before"));
    }
    // SAFETY: see the function's contract.
    let held: Vec<RwLockReadGuard<'_, Screen>> = screens.iter().map(|&screen| unsafe { &*screen }.kept()).collect();
    work(&held.iter().map(|screen| &**screen).collect::<Vec<&Screen>>())
}

/// Composites onto `screen`'s canvas, over its tiles that meet the pixels
/// `changed` — [left, top, right, bottom); the whole canvas the first time —,
/// what a show of the `screen_count` screens at `screens` by the
/// `word_count` words at `steps` and the `camera_count` cameras at
/// `cameras` shows ([`gpu_engine_screen_show_stack`] has how they are
/// spelt): a texel there, a pixel here ([`Screen::compose_shown`]). Submits
/// the work, and tells why it did not, as [`gpu_engine_screen_compose`] does.
///
/// # Safety
/// As [`gpu_engine_screen_show_stack`]'s, of what it names too, and
/// `screen` is none of `screens`; `changed` holds four words.
#[unsafe(no_mangle)]
#[allow(clippy::too_many_arguments)]
pub unsafe extern "C" fn gpu_engine_screen_compose_shown(
    screen: *const Arc<ScreenAndBytes>,
    screens: *const *const Arc<ScreenAndBytes>,
    screen_count: usize,
    composite: *const Composite,
    engine: *const Engine,
    steps: *const u32,
    word_count: usize,
    cameras: *const f64,
    camera_count: usize,
    changed: *const i32,
) {
    // SAFETY: see the function's contract.
    let (screens, words, cameras) = unsafe {
        let cameras = copied(cameras.cast::<[f64; 6]>(), camera_count);
        (copied(screens, screen_count), copied(steps, word_count), cameras)
    };
    // SAFETY: as above.
    let (changed, laying) = unsafe { (*changed.cast::<[i32; 4]>(), (*screen).laying()) };
    let handed = Sent((screen, screens, composite, engine));
    // SAFETY: see the function's contract.
    unsafe { &*engine }.posted(move || {
        let _laying = laying;
        let (screen, screens, composite, engine) = handed.taken();
        let steps = show_steps(&words, &cameras)?;
        if screens.contains(&screen) {
            return fail("a screen is composed of what it shows itself");
        }
        // SAFETY: live till let go of, behind this (the function's
        // contract).
        let (screen, composite, engine) = unsafe { (&*screen, &*composite, &*engine) };
        let budget = composite.widest();
        // SAFETY: as above.
        unsafe {
            with_screens(&screens, |laid| {
                screen.with(|screen| screen.compose_shown(engine, composite, (laid, &steps), changed, budget))
            })
        }
    });
}

/// The words of each show step's kind ([`gpu_engine_screen_show_stack`]),
/// its kind's own among them; none for a word of no kind.
///
/// ↩️3 was a solid — a colour over an upright box of whole texels — till
/// 2026-12-09: nothing laid one once a screen was shown over no ground,
/// and a quadrilateral of that box lays its bytes (4).
fn show_step_words(kind: u32) -> Option<usize> {
    match kind {
        0 => Some(4),
        1 => Some(1),
        2 => Some(2),
        4 => Some(10),
        5 => Some(14),
        6 => Some(9),
        7 => Some(10),
        8 => Some(8),
        _ => None,
    }
}

/// The show steps `words` spell ([`gpu_engine_screen_show_stack`]), each
/// screen's row through the next of `cameras`. None where a step is of no
/// kind or cut short, lays past whole, names a sampling there is none of or
/// a quadrilateral that is not convex, or a camera is wanting or left over,
/// saying so.
fn show_steps(words: &[u32], cameras: &[[f64; 6]]) -> Option<Vec<ShowStep>> {
    let (mut steps, mut at, mut rows) = (Vec::new(), 0, 0);
    while let Some(&kind) = words.get(at) {
        let Some(length) = show_step_words(kind) else {
            return fail(format!("the show's word {at} is step kind {kind}, of none"));
        };
        let Some(step) = words.get(at..at + length) else {
            return fail(format!("the show's step at word {at} is cut short"));
        };
        let opacity = |opacity: u32| match opacity {
            0..=WHOLE => Some(opacity),
            _ => fail(format!("the show's step at word {at} lays at {opacity}, past whole")),
        };
        let outline = |corners: &[u32]| {
            let corner = |k: usize| [corners[2 * k] as i32, corners[2 * k + 1] as i32];
            Outline::new([corner(0), corner(1), corner(2), corner(3)])
        };
        steps.push(match *step {
            [0 | 8, screen, sampling_id, alpha, ref piece @ ..] => {
                let Some(&inverse) = cameras.get(rows) else {
                    return fail(format!("{} cameras for the show's screens' rows", cameras.len()));
                };
                rows += 1;
                let camera = Camera { inverse, mode: sampling(sampling_id)? };
                let (screen, opacity) = (screen as usize, opacity(alpha)?);
                match *piece {
                    [left, top, right, bottom] => {
                        let piece = [left, top, right, bottom].map(|edge| edge as i32);
                        if piece[0] >= piece[2] || piece[1] >= piece[3] {
                            return fail(format!("the show's step at word {at} shows {piece:?} of a screen, nothing"));
                        }
                        ShowStep::Piece { screen, camera, opacity, piece }
                    }
                    _ => ShowStep::Screen { screen, camera, opacity },
                }
            }
            [1] => ShowStep::Open,
            [2, alpha] => ShowStep::Close { opacity: opacity(alpha)? },
            [4, colour, ref corners @ ..] => {
                ShowStep::Quad { paint: Paint::Colour(colour), outline: outline(corners)? }
            }
            [5, light, dark, cell, x, y, ref corners @ ..] => {
                let paint = Paint::Checker { light, dark, cell: cell as i32, origin: [x as i32, y as i32] };
                ShowStep::Quad { paint, outline: outline(corners)? }
            }
            [6, ref corners @ ..] => ShowStep::Within { outline: outline(corners)? },
            [7, colour, ref corners @ ..] => {
                ShowStep::Quad { paint: Paint::Colour(colour), outline: outline(corners)?.all_but() }
            }
            _ => unreachable!("a step is its kind's words long (show_step_words)"),
        });
        at += length;
    }
    if rows != cameras.len() {
        return fail(format!("{} cameras for the show's {rows} screens' rows", cameras.len()));
    }
    Some(steps)
}

/// The lines `words` and their `turns` spell
/// ([`gpu_engine_screen_show_stack`]) — none of no words. None, saying so,
/// where they are cut short or are none ([`Lines::new`]).
fn lines(words: &[u32], turns: Vec<[f32; 5]>) -> Option<Option<Lines>> {
    let &[light, dark, half, period, on, from, ref each @ ..] = words else {
        return if words.is_empty() { Some(None) } else { fail("the show's lines are cut short") };
    };
    let [half, period, on, from] = [half, period, on, from].map(f32::from_bits);
    Lines::new(Dashes { half, period, on, from, light, dark }, turns, each.to_vec()).map(Some)
}

/// Shows the canvases of the `screen_count` screens at `screens` onto the
/// `rect_count` boxes at `rects` of `target`'s pixels — [left, top, right,
/// bottom) each, NONE OVER ANOTHER — by the show
/// steps the `word_count` words at `steps` spell, bottom to top, as one
/// plan ([`show_screens`]), leaving the rest of it as it was; submits the
/// work, as [`gpu_engine_screen_compose`] does. Its failure is the calling
/// thread's next done's, by name: a step malformed, a screen named twice
/// or not at all, or one nothing is composed on.
///
/// [`show_screens`]: super::screen::show_screens
///
/// Each step is its kind's word and its own — an opacity on the 16-bit
/// scale, a colour straight RGBA8, A<<24|B<<16|G<<8|R, a quadrilateral four
/// corners (x, y) in order, either way round, and a checker's cell and
/// origin, all three on Q.8 of the target's texels, as i32s ([`Outline`],
/// [`Paint`]):
/// 0 a screen's row — screen (its place in `screens`), sampling (0 blend,
/// 1 pick, 3 nearest, 4 bilinear), opacity —, 1 open, 2 close — opacity —,
/// 4 a quadrilateral of a colour — colour, corners —, 5 of a checker —
/// light, dark, cell, origin x, y, corners —, 6 a cut to a quadrilateral —
/// corners —, 7 a colour over all but a quadrilateral — colour, corners —,
/// 8 a screen's row as 0, of a piece of its canvas alone
/// ([`ShowStep::Piece`]) — 0's own, then the piece's pixels: left, top,
/// right, bottom, as i32s.
/// `cameras` holds
/// `camera_count` cameras of six doubles, one for each screen's row in
/// order: a texel to the canvas's pixel, the affine `[a, b, c, d, e, f]`.
///
/// Drawn from `shown`'s sheets where a view hands its own ([`Shown::show`]
/// — card the-galaxy-tab-canvas-went-slow-on-build-1095-Q18), laid again
/// first where its screens changed; by the walk itself where it is null:
/// a show of one frame keeps nothing for the next.
///
/// Over all of it, lines of one look ([`Lines`]): the `line_word_count` words
/// at `line_words` — its light and its dark, straight RGBA8, and as floats
/// half its width, its dashes' period, how much of that a dash is and how far
/// into it the line starts, all in pixels; then how many turns each line has
/// — and the `turn_count` turns at `turns`, five floats each. None of no
/// words.
///
/// # Safety
/// Every pointer is live, made on `engine`; `screens` holds `screen_count`
/// screens, `steps` `word_count` words, `cameras` `camera_count` × 6
/// doubles, `rects` `rect_count` × 4 words, `line_words` `line_word_count`
/// words and `turns` `turn_count` × 5 floats
/// — none read for a count of none —, and
/// `shown` null or from `gpu_engine_shown_new`, handed no other engine's
/// show. What is handed is let go of on the engine's thread ([`let_go`]),
/// behind this in turn.
#[unsafe(no_mangle)]
#[allow(clippy::too_many_arguments)]
pub unsafe extern "C" fn gpu_engine_screen_show_stack(
    screens: *const *const Arc<ScreenAndBytes>,
    screen_count: usize,
    composite: *const Composite,
    engine: *const Engine,
    steps: *const u32,
    word_count: usize,
    cameras: *const f64,
    camera_count: usize,
    target: *const wgpu::Texture,
    rects: *const u32,
    rect_count: usize,
    shown: *const ShownSheets,
    line_words: *const u32,
    line_word_count: usize,
    turns: *const f32,
    turn_count: usize,
) {
    // SAFETY: see the function's contract.
    let (screens, words, cameras) = unsafe {
        let cameras = copied(cameras.cast::<[f64; 6]>(), camera_count);
        (copied(screens, screen_count), copied(steps, word_count), cameras)
    };
    // SAFETY: as above.
    let (rects, line_words, turns) = unsafe {
        let turns = copied(turns.cast::<[f32; 5]>(), turn_count);
        (copied(rects.cast::<[u32; 4]>(), rect_count), copied(line_words, line_word_count), turns)
    };
    let handed = Sent((screens, composite, engine, target, shown));
    // SAFETY: see the function's contract.
    unsafe { &*engine }.posted(move || {
        let (screens, composite, engine, target, shown) = handed.taken();
        let steps = show_steps(&words, &cameras)?;
        let part = Part { rects, over: lines(&line_words, turns)? };
        // SAFETY: live till let go of, behind this (the function's
        // contract).
        let (composite, engine, target) = unsafe { (&*composite, &*engine, &*target) };
        let budget = composite.widest();
        // SAFETY: as above.
        let sheets = unsafe { shown.as_ref() };
        let show = |laid: &[&Screen]| {
            let Some(sheets) = sheets else {
                return walked(engine, composite, laid, &steps, target, &part, budget);
            };
            let mut kept = sheets.shown.lock().unwrap_or_else(PoisonError::into_inner);
            let drawn = kept.show(engine, composite, laid, &steps, target, &part, budget);
            sheets.bytes.store(kept.bytes(), Ordering::Relaxed);
            drawn
        };
        // SAFETY: as above.
        unsafe { with_screens(&screens, show) }
    });
}

/// Stores the texels of `from` onto `target` moved by (`dx`, `dy`) — the
/// one at (x, y) at (x + dx, y + dy) — leaving those of `target` the move
/// does not reach as they were, and submits the work
/// ([`Composite::moved`]): what a screen panned by whole pixels still
/// holds of its frame, before [`gpu_engine_screen_show_stack`] draws the
/// rest.
/// `from` is `target` itself, or the texture the frame before was drawn
/// on, as large and stored alike. Each is a surface's texture or the one
/// a window is drawn on, as that verb's is.
///
/// # Safety
/// Every pointer is live, made on `engine`. What is handed is let go of on
/// the engine's thread ([`let_go`]), behind this in turn.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_composite_move(
    composite: *const Composite,
    engine: *const Engine,
    from: *const wgpu::Texture,
    target: *const wgpu::Texture,
    dx: i32,
    dy: i32,
) {
    let handed = Sent((composite, engine, from, target));
    // SAFETY: see the function's contract.
    unsafe { &*engine }.posted(move || {
        let (composite, engine, from, target) = handed.taken();
        // SAFETY: live till let go of, behind this (the function's
        // contract).
        let (composite, engine, from, target) = unsafe { (&*composite, &*engine, &*from, &*target) };
        composite.moved(engine, from, target, (dx, dy))
    });
}
