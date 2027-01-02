//! A stroke's C ABI (flip lane ⓒ): the app piles its dabs on a stroke, and
//! asks it what it makes of the tiles of a cel.

#[cfg(test)]
#[path = "abi_tests.rs"]
mod tests;

#[cfg(test)]
#[path = "tiles_land_tests.rs"]
mod tiles_land_tests;

#[cfg(test)]
#[path = "on_its_way_tests.rs"]
mod on_its_way_tests;

#[cfg(test)]
#[path = "finished_tests.rs"]
mod finished_tests;

use std::collections::HashMap;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, OnceLock};

use super::blur::{Blurs, Cover};
use super::landing::{self, Asked, Finished, Laid, Landed, Over};
use super::mix::{Ground, Step, ground_of};
use super::stamp::{Gradient, Paint, Shape as GradientShape, Source, StampLanding};
use super::stroke::{Stroke, ground_of_rubs};
use super::{Dab, Edge, KeptPlans, Paper, Ramp, RoundProfile, Shape, Sweep, Table, Texture, Turn};
use crate::device::{
    Encoding, Engine, Sent, hands_bytes, let_go, let_go_bytes, let_go_unwaited, on_thread_of,
};
use crate::told::Listener;
use crate::{fail, take_last_error};
use crate::kernels::cel_pixel::ink::InkBox;
use crate::kernels::composite::abi::{MaskPlane, sampling};
use crate::kernels::composite::{Composite, NO_TILE, Named, TileAt};
use crate::kernels::mask::MaskBox;
use crate::kernels::mesh::MeshGrid;
use crate::kernels::pool::{Cel, Pool, Writing};
use crate::kernels::shared::{Counted, ResampleMap};
use crate::kernels::warp::{Boxed, Window};
use crate::kernels::write::Change;

// `DabSpec::flags`.
const THRESHOLD: u32 = 1;
const EDGE_HELD: u32 = 2;
const ERASE: u32 = 4;
const SECOND: u32 = 8;
const PAPER: u32 = 16;
const DARKEST: u32 = 32;

/// A dab as the app hands one over, field by field `Dab`'s: a round tip
/// where `coverage` is not null, a bitmap one where `texture` is not, else
/// square. Its texture and tables are the engine's, made by
/// `gpu_engine_dab_texture_new` and `gpu_engine_dab_table_new`, live for
/// the call.
#[repr(C)]
#[derive(Clone, Copy)]
pub struct DabSpec {
    centre: [f64; 2],
    opacity: f64,
    flow: f64,
    /// `Edge::Contrast`'s, where `THRESHOLD` is not set.
    contrast: f64,
    /// A bitmap tip's.
    radius: f64,
    cos: f64,
    sin: f64,
    roundness: f64,
    // A round tip's numbers (`RoundProfile`).
    scale: f64,
    reach: f64,
    inner: f64,
    /// Its `Ramp`, where `wide` is not 0.
    rim: f64,
    wide: f64,
    /// The paper's, where `PAPER` is set.
    density: f64,
    /// A bitmap tip's box (`Shape::Tip`): its width along the tip's rows
    /// and down its columns, in texels — 0 for none.
    across: f64,
    down: f64,
    // The stretch it sweeps (`Sweep`), where `stamps` is not 0.
    back: [f64; 2],
    start_size: f64,
    texture: *const Texture,
    coverage: *const Table,
    pile: *const Table,
    evening: *const Table,
    row_length: u32,
    flags: u32,
    region: [i32; 4],
    /// Red, green, blue, alpha, from the low byte.
    colour: u32,
    /// The mixing step whose colour it lays in place of `colour`
    /// (`Mixing`), [`NO_STEP`] for none.
    mix: u32,
    stamps: u32,
}

/// `DabSpec::mix` of a dab that lays its own colour.
const NO_STEP: u32 = u32::MAX;

/// A mixing brush's step as the app hands one over, field by field
/// `Step`'s.
#[repr(C)]
pub struct StepSpec {
    centre: [f64; 2],
    radius: f64,
    refill: f64,
    laid: f64,
    density: f64,
    take: f64,
    share: f64,
    pick: f64,
    /// Red, green, blue, alpha, from the low byte.
    colour: u32,
    /// 1 for a dry brush.
    dry: u32,
}

impl StepSpec {
    fn step(&self) -> Step {
        Step {
            centre: self.centre,
            radius: self.radius,
            colour: self.colour.to_le_bytes(),
            refill: self.refill,
            laid: self.laid,
            density: self.density,
            take: self.take,
            share: self.share,
            pick: self.pick,
            dry: self.dry != 0,
        }
    }
}

/// The profile `spec` names, if its tip is round.
///
/// # Safety
/// `coverage` and `pile` are live where `coverage` is not null.
unsafe fn profile_of(spec: &DabSpec) -> Option<RoundProfile<'_>> {
    if spec.coverage.is_null() {
        return None;
    }
    // SAFETY: see the function's contract.
    let (coverage, pile) = unsafe { (&*spec.coverage, &*spec.pile) };
    Some(RoundProfile {
        coverage,
        pile,
        scale: spec.scale,
        reach: spec.reach,
        inner: spec.inner,
        row_length: spec.row_length,
        ramp: (spec.wide > 0.0).then_some(Ramp { rim: spec.rim, wide: spec.wide }),
    })
}

/// `spec` as the kernel reads it, its round tip's tables `profile`.
///
/// # Safety
/// `texture` and `evening` are live where they are not null.
unsafe fn dab_of<'a>(spec: &'a DabSpec, profile: Option<&'a RoundProfile<'a>>) -> Dab<'a> {
    let shape = match (profile, spec.texture.is_null()) {
        (Some(profile), _) => Shape::Round(profile),
        (None, false) => Shape::Tip {
            // SAFETY: see the function's contract.
            texture: unsafe { &*spec.texture },
            radius: spec.radius,
            across: spec.across,
            down: spec.down,
        },
        (None, true) => Shape::Square,
    };
    let has = |flag| spec.flags & flag != 0;
    Dab {
        centre: spec.centre,
        region: spec.region,
        colour: spec.colour.to_le_bytes(),
        opacity: spec.opacity,
        flow: spec.flow,
        edge: if has(THRESHOLD) { Edge::Threshold } else { Edge::Contrast(spec.contrast) },
        edge_held: has(EDGE_HELD),
        erase: has(ERASE),
        second: has(SECOND),
        darkest: has(DARKEST),
        shape,
        turn: Turn { cos: spec.cos, sin: spec.sin, roundness: spec.roundness },
        // SAFETY: see the function's contract.
        evening: unsafe { spec.evening.as_ref() },
        density: has(PAPER).then_some(spec.density),
        sweep: (spec.stamps != 0).then_some(Sweep {
            back: spec.back,
            start_size: spec.start_size,
            stamps: spec.stamps,
        }),
    }
}

/// What `use_them` makes of `specs` as the kernel reads them.
///
/// # Safety
/// A spec's tables, texture and evening are as `DabSpec` says.
unsafe fn with_dabs<T>(specs: &[DabSpec], use_them: impl FnOnce(&[Dab]) -> T) -> T {
    // SAFETY: see the function's contract.
    let profiles: Vec<Option<RoundProfile>> =
        specs.iter().map(|spec| unsafe { profile_of(spec) }).collect();
    let dabs: Vec<Dab> = specs
        .iter()
        .zip(&profiles)
        // SAFETY: see the function's contract.
        .map(|(spec, profile)| unsafe { dab_of(spec, profile.as_ref()) })
        .collect();
    use_them(&dabs)
}

/// What `use_them` makes of `count` blur dabs, each with its box radius.
///
/// # Safety
/// `dabs` holds `count`, each as `DabSpec` says, and `radii` `count`.
unsafe fn with_rubs<T>(
    dabs: *const DabSpec,
    radii: *const u32,
    count: usize,
    use_them: impl FnOnce(&[(Dab, u32)]) -> T,
) -> T {
    // SAFETY: see the function's contract.
    let (specs, radii) =
        unsafe { (std::slice::from_raw_parts(dabs, count), std::slice::from_raw_parts(radii, count)) };
    // SAFETY: see the function's contract.
    unsafe {
        with_dabs(specs, |dabs| {
            let rubs: Vec<(Dab, u32)> = dabs.iter().copied().zip(radii.iter().copied()).collect();
            use_them(&rubs)
        })
    }
}

/// A bitmap a dab reads — a mask's alphas, `across` by `down`, row after row
/// ([`Texture::of_alphas`]) — kept for the piles that read it. Null where
/// the alphas don't make one; see the last error.
///
/// # Safety
/// `alphas` holds `across × down`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_dab_texture_new(alphas: *const u8, across: u32, down: u32) -> *mut Texture {
    // SAFETY: see the function's contract.
    let alphas = unsafe { std::slice::from_raw_parts(alphas, across as usize * down as usize) };
    Texture::of_alphas(alphas, [across, down]).map_or(std::ptr::null_mut(), hands_bytes)
}

/// A bitmap tip's alphas — `side` a side, row after row — as the summed
/// table its step's box reads (`Texture::summed`), kept for the piles that
/// read it and let go of as a texture is. Null where the alphas don't make
/// one; see the last error.
///
/// # Safety
/// `alphas` holds `side × side`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_dab_summed_tip_new(alphas: *const u8, side: u32) -> *mut Texture {
    // SAFETY: see the function's contract.
    let alphas = unsafe { std::slice::from_raw_parts(alphas, side as usize * side as usize) };
    Texture::summed(alphas, side).map_or(std::ptr::null_mut(), hands_bytes)
}

/// # Safety
/// `texture` came from `gpu_engine_dab_texture_new` or
/// `gpu_engine_dab_summed_tip_new`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_dab_texture_free(texture: *mut Texture) {
    // SAFETY: see the function's contract.
    unsafe { let_go_bytes(texture) };
}

/// A table a dab reads through — a round tip's coverage or pile, a share's
/// evening —, its `count` entries on 0..=1 ([`Table::of`]), kept for the
/// piles that read it as a texture is. Null where there are none; see the
/// last error.
///
/// # Safety
/// `entries` holds `count`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_dab_table_new(entries: *const f64, count: usize) -> *mut Table {
    let entries = match count {
        // None, at an address no slice may be made of where it is null.
        0 => &[][..],
        // SAFETY: see the function's contract.
        _ => unsafe { std::slice::from_raw_parts(entries, count) },
    };
    Table::of(entries).map_or(std::ptr::null_mut(), hands_bytes)
}

/// # Safety
/// `table` came from `gpu_engine_dab_table_new`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_dab_table_free(table: *mut Table) {
    // SAFETY: see the function's contract.
    unsafe { let_go_bytes(table) };
}

/// The `count` `textures` on `stroke`'s plan ahead of the piles that read
/// them ([`KeptPlans::place`]): a brush's paper and tips as the hand rests
/// from picking it, so its first dab writes none of them (card the-first-stroke-after-
/// launch-holds-one-screen-61-ms-on-the-surface). Handed to the engine's
/// thread, waiting for none of it, ahead of the piles handed after it,
/// which find it placed — the stroke read there too, behind what was handed
/// before: the clear that put it to rest may be on its way still
/// ([`gpu_engine_stroke_clear`]).
///
/// A placing that fails tells no one: the first pile that reads one of them
/// places it, as it did before any was placed ahead, and is told by
/// what reads the stroke next if it fails.
///
/// # Safety
/// `stroke` and `engine` are live, the stroke made on `engine` and let go of
/// after this (`gpu_engine_stroke_free`); `textures` holds `count` live
/// textures.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_stroke_place(
    stroke: *const Stroke,
    engine: *const Engine,
    textures: *const *const Texture,
    count: u32,
) {
    // SAFETY: see the function's contract.
    let (engine, textures) = unsafe { (&*engine, held(textures, count)) };
    let handed = Sent((engine.clone(), stroke, textures));
    engine.posted(move || {
        let (engine, stroke, textures) = handed.taken();
        // SAFETY: let go of on this thread, after this (the contract), and
        // changed on it alone.
        let plans = unsafe { &*stroke }.plans();
        placed_ahead(plans, &engine, textures)()
    });
}

/// [`gpu_engine_stroke_place`] on the blur brush's plan.
///
/// # Safety
/// `blurs` and `engine` are live, the blurs made on `engine`, and no rub of
/// them is on its way; `textures` holds `count` live textures.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_blurs_place(
    blurs: *const Blurs,
    engine: *const Engine,
    textures: *const *const Texture,
    count: u32,
) {
    // SAFETY: see the function's contract.
    let (plans, engine, textures) = unsafe { ((*blurs).plans(), &*engine, held(textures, count)) };
    engine.posted(placed_ahead(plans, engine, textures));
}

/// The `count` `textures`, each held on its own past a free of the app's.
///
/// # Safety
/// `textures` holds `count` live textures.
unsafe fn held(textures: *const *const Texture, count: u32) -> Vec<Texture> {
    // SAFETY: see the function's contract.
    let textures = unsafe { std::slice::from_raw_parts(textures, count as usize) };
    // SAFETY: see the function's contract.
    textures.iter().map(|&texture| unsafe { &*texture }.clone()).collect()
}

/// Test seam: whether `paper` is on `stroke`'s plan, asked on the engine's
/// thread behind what was handed there before ([`gpu_engine_stroke_place`]).
///
/// # Safety
/// `stroke`, `engine` and `paper` are live, the stroke made on `engine`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_stroke_holds(stroke: *const Stroke, engine: *const Engine, paper: *const Texture) -> bool {
    // SAFETY: see the function's contract.
    let (engine, paper) = unsafe { (&*engine, &*paper) };
    // SAFETY: see the function's contract; changed on this thread alone.
    engine.on_thread(|| unsafe { &*stroke }.plans().holds(paper))
}

/// Test seam: [`gpu_engine_stroke_holds`] of the blur brush's plan.
///
/// # Safety
/// `blurs`, `engine` and `paper` are live, the blurs made on `engine`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_blurs_holds(blurs: *const Blurs, engine: *const Engine, paper: *const Texture) -> bool {
    // SAFETY: see the function's contract.
    let (plans, engine, paper) = unsafe { ((*blurs).plans(), &*engine, &*paper) };
    engine.on_thread(|| plans.holds(paper))
}

/// The body that places `textures` on `plans`, for the engine's thread — each
/// verb hands it there itself (`Engine::posted`), where the device law reads
/// it (`shared::every_verb`): the plan held by the body till it runs, past
/// a free of its kernel ([`KeptPlans`]).
fn placed_ahead(
    plans: KeptPlans,
    engine: &Engine,
    textures: Vec<Texture>,
) -> impl FnOnce() -> Option<()> + Send + 'static {
    let handed = Sent((engine.clone(), plans, textures));
    move || {
        let (engine, plans, textures) = handed.taken();
        let _ = plans.place(&engine, &textures.iter().collect::<Vec<_>>());
        Some(())
    }
}

/// A stroke of no tiles, its kernels compiled. Null on failure; see the last
/// error.
///
/// # Safety
/// `engine` is live; the stroke is freed before it.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_stroke_new(engine: *const Engine) -> *mut Stroke {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    engine.on_thread(|| {
        Stroke::new(engine).map_or(std::ptr::null_mut(), |stroke| engine.hands(stroke))
    })
}

/// [`gpu_engine_stroke_new`], its first page made ahead on the calling
/// thread ([`Stroke::page_ahead`]) — the stroke the app compiles ahead,
/// made off its isolates (`off.rs`). A page refused fails nothing here: the
/// first pile makes it, and fails by that.
///
/// # Safety
/// As [`gpu_engine_stroke_new`]'s.
pub(crate) unsafe fn stroke_with_a_page_ahead(engine: *const Engine) -> *mut Stroke {
    // SAFETY: see the function's contract.
    let stroke = unsafe { gpu_engine_stroke_new(engine) };
    // SAFETY: just made, and handed to nobody yet; `engine` is live.
    if let Some(made) = unsafe { stroke.as_mut() } {
        let _ = made.page_ahead(unsafe { &*engine });
    }
    stroke
}

/// # Safety
/// `stroke` came from `gpu_engine_stroke_new`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_stroke_free(stroke: *mut Stroke) {
    // SAFETY: see the function's contract.
    unsafe { let_go(stroke) };
}

/// The bytes of `stroke`'s pages, as they are counted where they are made
/// ([`Stroke::bytes_at`]): asked on any thread, waiting for no turn of the
/// engine's — a pile on its way may be making one.
///
/// ↩️Till 2026-12-19 the pages themselves were read where it was called,
/// which was safe of a stroke at rest alone, its clear waiting for every
/// pile handed over before.
///
/// # Safety
/// `stroke` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_stroke_bytes(stroke: *const Stroke) -> u64 {
    // SAFETY: see the function's contract.
    unsafe { Stroke::bytes_at(stroke) }
}

/// Clears what `stroke` wrote and lets its tiles go; the pages stay.
/// Handed to the engine's thread, its caller waiting for none of it
/// ([`Engine::posted`]): what was handed there before — its piles, its
/// landings on their way — reads it as it was, and what is handed after
/// finds it cleared.
///
/// 🚨WHY UNWAITED (card the-ui-isolate-still-waits-for-the-gpu-in-places
/// ②d, 2026-12-19): every pen-up puts its stroke away, and the UI's thread
/// waited there for all the engine's had before it.
///
/// # Safety
/// `stroke` and `engine` are live, the stroke made on it and let go of
/// after this (`gpu_engine_stroke_free`).
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_stroke_clear(stroke: *mut Stroke, engine: *const Engine) {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    let handed = Sent((engine.clone(), stroke));
    engine.posted(move || {
        let (engine, stroke) = handed.taken();
        // SAFETY: let go of on this thread, after this (the contract), and
        // changed on it alone.
        unsafe { &mut *stroke }.clear(&engine);
        Some(())
    });
}

/// Writes the column and row of each ground tile a mixing brush's `steps`,
/// `count` of them, read ([`ground_of`]) to `coordinates`, and gives how
/// many: the tiles the pile that runs them is told the cel's tile under
/// (`gpu_engine_stroke_pile`). Reckoned of the steps alone, where it is
/// called — no engine's turn is waited for.
///
/// # Safety
/// `steps` holds `count`; `coordinates` has room for 128 × `count` — a step
/// reads 64 tiles at most.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_mix_ground(
    steps: *const StepSpec,
    count: usize,
    coordinates: *mut i32,
) -> usize {
    // SAFETY: see the function's contract.
    let specs = unsafe { std::slice::from_raw_parts(steps, count) };
    let steps: Vec<Step> = specs.iter().map(StepSpec::step).collect();
    let ground = ground_of(&steps);
    // SAFETY: see the function's contract.
    unsafe { written(&ground, coordinates) };
    ground.len()
}

/// Writes the column and row of each tile the blur of `dabs` reads, each at
/// its box radius of `radii`, `count` of them ([`ground_of_rubs`]), to
/// `coordinates` where it has room for them — `room` tiles — and gives how
/// many there are: the tiles a rub is told the cel's tile under
/// (`gpu_engine_stroke_rub`). -1 where a radius is none; see the last
/// error. Reckoned of the dabs alone, where it is called — no engine's turn
/// is waited for.
///
/// # Safety
/// `dabs` holds `count`, each as `DabSpec` says, and `radii` `count`;
/// `coordinates` has room for 2 × `room`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_rub_ground(
    dabs: *const DabSpec,
    radii: *const u32,
    count: usize,
    coordinates: *mut i32,
    room: usize,
) -> isize {
    // SAFETY: see the function's contract.
    let ground = unsafe { with_rubs(dabs, radii, count, ground_of_rubs) };
    let Some(ground) = ground else {
        return -1;
    };
    if ground.len() <= room {
        // SAFETY: see the function's contract.
        unsafe { written(&ground, coordinates) };
    }
    ground.len() as isize
}

/// Writes `tiles`, column then row each, to `coordinates`.
///
/// # Safety
/// `coordinates` has room for 2 × `tiles.len()`.
unsafe fn written(tiles: &[(i32, i32)], coordinates: *mut i32) {
    // SAFETY: see the function's contract.
    let out = unsafe { std::slice::from_raw_parts_mut(coordinates, 2 * tiles.len()) };
    for (&(column, row), at) in tiles.iter().zip(out.chunks_exact_mut(2)) {
        at.copy_from_slice(&[column, row]);
    }
}

/// The cel's tile under each of the `count` coordinates the app told of —
/// `coordinates` their column and row, `under` the cel's tile at each as a
/// tile set names one — by coordinate, each where it lies on `pool` as it
/// stands here (`Lying::of_word`): what a mixing step or a rub reads the
/// cel by, on the engine's thread, after its caller has gone on.
///
/// # Safety
/// `coordinates` holds 2 × `count`, and `under` `count`.
unsafe fn told_of(
    coordinates: *const i32,
    under: *const u32,
    count: usize,
    pool: &Pool,
) -> HashMap<(i32, i32), Option<TileAt>> {
    let lying = pool.lying();
    // SAFETY: see the function's contract.
    let (coordinates, under) = unsafe {
        (std::slice::from_raw_parts(coordinates, 2 * count), std::slice::from_raw_parts(under, count))
    };
    coordinates
        .chunks_exact(2)
        .zip(under)
        .map(|(at, &word)| ((at[0], at[1]), lying.of_word(word)))
        .collect()
}

/// Piles `dabs`, `count` of them, in their order, over the paper — `paper`,
/// null for none, at `paper_scale` px a texel, met by `paper_mode`, once by
/// the whole stroke where `paper_over` is how much of it that takes and not
/// -1 ([`Paper::over`]) — with a second tip shown by `second_mode` at `second_density` where that
/// is not -1. Where `under` is not null the pile is a mixing brush's: its
/// `steps`, `step_count` of them, `first` the first's place in the stroke's
/// chain, are handed to the stroke (`Stroke::hand_steps`) and run first —
/// over the cel's tile under each ground tile they read, which `ground`
/// coordinates tell of (`coordinates` their column and row, `under` the
/// cel's tile at each as a tile set names one, the app reckoning them by
/// `gpu_engine_mix_ground`), on `pool`'s pages copied by `composite` — and
/// colour each dab whose `mix` names one: `Stroke::pile_mixed`. The first
/// `kept` of the dabs stay, and the first `kept_steps` of the steps; the rest
/// are shown till the next pile (`super::Ahead`). Handed to
/// the engine's thread, its caller waiting for none of it
/// ([`Engine::posted`]) — the dabs, their tables and textures, the paper,
/// the steps and the ground copied here first ([`Piled`]). A pile that
/// fails is told by what reads the stroke next (`Stroke::refuse`).
///
/// 🚨WHY UNWAITED (card a-stroke-step-waits-for-the-engines-turn,
/// 2026-11-18): a pile is a stroke's step, and the UI's thread waited for
/// each — 🔬41 piles of a stroke on S5_BA cut 352, 31–99 ms all told, 57 of
/// the 99 in line behind the band's fill on the engine's thread (the
/// lent-wait probe, k1305): what grows as the engine is busy is the wait
/// for the turn, not the pile. ↩️A mixing brush's steps were handed by a
/// call of their own that answered the tiles they read, and each step of
/// its stroke waited for the engine's turn there — 🔬41 of a stroke, 3–54
/// ms all told, 2 of them running (k1377).
///
/// # Safety
/// `stroke` and `engine` are live, the stroke made on it and let go of
/// after this (`gpu_engine_stroke_free`); `dabs` holds `count`, each as
/// `DabSpec` says; `paper` is live or null; where `under` is not null it
/// and `coordinates` hold `ground` (`coordinates` two words each),
/// `steps` holds `step_count`, and `composite` and `pool` are live, on
/// `engine`, and let go of after this.
#[unsafe(no_mangle)]
#[allow(clippy::too_many_arguments)]
pub unsafe extern "C" fn gpu_engine_stroke_pile(
    stroke: *mut Stroke,
    engine: *const Engine,
    dabs: *const DabSpec,
    count: usize,
    kept: usize,
    paper: *const Texture,
    paper_scale: f64,
    paper_mode: u32,
    paper_over: f64,
    second_mode: i32,
    second_density: f64,
    steps: *const StepSpec,
    step_count: usize,
    kept_steps: usize,
    first: u32,
    composite: *const Composite,
    pool: *const Pool,
    coordinates: *const i32,
    under: *const u32,
    ground: usize,
) {
    // SAFETY: see the function's contract.
    let (engine, specs) = unsafe { (&*engine, std::slice::from_raw_parts(dabs, count)) };
    // SAFETY: see the function's contract.
    let piled = unsafe { piled(specs) };
    // SAFETY: see the function's contract.
    let paper = (!paper.is_null()).then(|| unsafe { &*paper }.clone());
    let paper_over = (paper_over != -1.0).then_some(paper_over);
    let second = (second_mode != -1).then_some((second_mode as u32, second_density));
    let colours: Vec<(usize, u32)> = specs
        .iter()
        .enumerate()
        .filter(|(_, spec)| spec.mix != NO_STEP)
        .map(|(index, spec)| (index, spec.mix))
        .collect();
    // The steps, the cel's tiles under the ground they read, and the pool's
    // pages as they stand here — the pool is its caller's, who goes on
    // (`Pool::lands_unwaited`).
    // SAFETY: see the function's contract.
    let mixing = (!under.is_null()).then(|| unsafe {
        let steps: Vec<Step> =
            std::slice::from_raw_parts(steps, step_count).iter().map(StepSpec::step).collect();
        (steps, told_of(coordinates, under, ground, &*pool), (*pool).pages().to_vec())
    });
    let handed = Sent((engine.clone(), stroke, piled, paper, mixing, composite));
    engine.posted(move || {
        let (engine, stroke, piled, paper, mixing, composite) = handed.taken();
        // SAFETY: let go of on this thread, after this (the contract); and
        // nothing elsewhere reads more of it than its count, which any
        // thread may (`Stroke::bytes_at`).
        let stroke = unsafe { &mut *stroke };
        let paper = paper.as_ref().map(|texture| {
            Paper { texture, scale: paper_scale, mode: paper_mode, over: paper_over }
        });
        let ground = match &mixing {
            None => None,
            Some((steps, told, pages)) => match under_steps(stroke, (steps, kept_steps), first, told) {
                Some(under) => Some((under, pages)),
                None => {
                    stroke.refuse(take_last_error());
                    return Some(());
                }
            },
        };
        let mixed = ground.as_ref().map(|(under, pages)| {
            // SAFETY: let go of on this thread, after this (the contract).
            let executor = unsafe { &*composite };
            (Ground { executor, pages, under }, colours.as_slice())
        });
        // SAFETY: the specs point at what `piled` holds.
        let piled = unsafe {
            with_dabs(&piled.specs, |dabs| {
                stroke.pile_mixed(&engine, (dabs, kept), paper.as_ref(), second, mixed)
            })
        };
        if piled.is_none() {
            stroke.refuse(take_last_error());
        }
        Some(())
    });
}

/// The cel's tile under each ground tile a mixing brush's `steps` read —
/// `first` the first's place in the stroke's chain — as `told` tells of
/// it, the steps handed to `stroke` to run with its pile
/// (`Stroke::hand_steps`). None where they are refused, or read a tile it
/// was told nothing of.
fn under_steps(
    stroke: &mut Stroke,
    (steps, kept): (&[Step], usize),
    first: u32,
    told: &HashMap<(i32, i32), Option<TileAt>>,
) -> Option<Vec<Option<TileAt>>> {
    if steps.is_empty() {
        return Some(Vec::new());
    }
    let read = stroke.hand_steps(steps, first, kept)?;
    read.iter()
        .map(|at| told.get(at).copied())
        .collect::<Option<_>>()
        .or_else(|| fail("a mixing step read a tile it was told nothing of"))
}

/// What a pile is handed, its own: the dabs as specs, each texture and
/// table they name copied once — one two dabs share comes at one address
/// — and the specs pointing at the copies. A pile handed over unwaited may
/// run after the app has freed one (a copy is a count: [`Texture`],
/// [`Table`]).
struct Piled {
    specs: Vec<DabSpec>,
    _textures: Vec<Box<Texture>>,
    _tables: Vec<Box<Table>>,
}

/// `specs` as [`Piled`] holds them.
///
/// # Safety
/// A spec's texture and tables are as `DabSpec` says.
unsafe fn piled(specs: &[DabSpec]) -> Piled {
    let mut specs = specs.to_vec();
    let (mut textures, mut tables) = (HashMap::new(), HashMap::new());
    for spec in &mut specs {
        // SAFETY: each is live (the function's contract).
        unsafe {
            spec.texture = owned(&mut textures, spec.texture);
            spec.coverage = owned(&mut tables, spec.coverage);
            spec.pile = owned(&mut tables, spec.pile);
            spec.evening = owned(&mut tables, spec.evening);
        }
    }
    Piled { specs, _textures: textures.into_values().collect(), _tables: tables.into_values().collect() }
}

/// `at` as a copy `copies` holds — one for every spec that names it —, or
/// null where it is.
///
/// # Safety
/// `at` is live where it is not null.
unsafe fn owned<T: Clone>(copies: &mut HashMap<*const T, Box<T>>, at: *const T) -> *const T {
    // SAFETY: see the function's contract.
    let Some(live) = (unsafe { at.as_ref() }) else {
        return at;
    };
    std::ptr::from_ref(&**copies.entry(at).or_insert_with(|| Box::new(live.clone())))
}

/// Writes the colour each of `stroke`'s first `count` mixing steps laid,
/// ARGB, to `out`: `Stroke::mixed`, read back. False on failure; see the
/// last error.
///
/// # Safety
/// `stroke` and `engine` are live, the stroke made on it; `out` has room
/// for `count`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_stroke_mixed(
    stroke: *const Stroke,
    engine: *const Engine,
    out: *mut u32,
    count: usize,
) -> bool {
    // SAFETY: see the function's contract.
    let (stroke, engine) = unsafe { (&*stroke, &*engine) };
    engine.on_thread(|| {
        let Some(colours) = stroke.mixed(engine, count) else {
            return false;
        };
        // SAFETY: see the function's contract.
        unsafe { std::slice::from_raw_parts_mut(out, count) }.copy_from_slice(&colours);
        true
    })
}

/// The blur brush's kernels, compiled — on any thread. Null on failure; see
/// the last error.
///
/// # Safety
/// `engine` is live; the kernels are freed before it.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_blurs_new(engine: *const Engine) -> *mut Blurs {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    engine.on_thread(|| {
        Blurs::new(engine).map_or(std::ptr::null_mut(), |blurs| engine.hands(blurs))
    })
}

/// Compiles the blur brush's strips' kernels, the engine's to keep
/// (`Blurs::compile_strips`) — on any thread. False on failure; see the
/// last error.
///
/// # Safety
/// `engine` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_blurs_compile_strips(engine: *const Engine) -> bool {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    engine.on_thread(|| Blurs::compile_strips(engine).is_some())
}

/// Whether a stroke of `blurs` goes by strips: the engine has their
/// kernels (`Blurs::by_strips`).
///
/// # Safety
/// `blurs` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_blurs_by_strips(blurs: *const Blurs) -> bool {
    // SAFETY: see the function's contract.
    unsafe { &*blurs }.by_strips()
}

/// # Safety
/// `blurs` came from `gpu_engine_blurs_new`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_blurs_free(blurs: *mut Blurs) {
    // SAFETY: see the function's contract.
    unsafe { let_go(blurs) };
}

/// The bytes `blurs` keeps between its strokes ([`Blurs::bytes_at`]):
/// asked on any thread, waiting for no turn of the engine's — a rub on its
/// way may be making them.
///
/// ↩️Till 2026-12-19 the buffers themselves were read where it was called,
/// which was safe between strokes alone, pen-up waiting for every rub.
///
/// # Safety
/// `blurs` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_blurs_bytes(blurs: *const Blurs) -> u64 {
    // SAFETY: see the function's contract.
    unsafe { Blurs::bytes_at(blurs) }
}

/// Lets go of what `blurs` keeps between its strokes — buffers, so on
/// its engine's thread ([`on_thread_of`]).
///
/// # Safety
/// `blurs` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_blurs_let_go(blurs: *mut Blurs) {
    // SAFETY: see the function's contract.
    unsafe { on_thread_of(blurs, || (*blurs).let_go()) };
}

/// Rubs `dabs`, `count` of them, each at its box radius of `radii`, into
/// `stroke`'s picture, over the paper — `paper`, null for none, at
/// `paper_scale` px a texel, met by `paper_mode` —: each tile their
/// blur reads that the stroke has not read yet made first of the cel's,
/// which `ground` coordinates tell of (`coordinates` their column and row,
/// `under` the cel's tile at each as a tile set names one, the app
/// reckoning them by `gpu_engine_rub_ground`), on `pool`'s pages copied by
/// `composite`: `Stroke::rub`. Handed to the engine's thread, its caller
/// waiting for none of it ([`Engine::posted`]) — the dabs, their tables and
/// textures, the radii, the paper and the ground copied here first
/// ([`Piled`]). The first `kept` of the dabs stay; the rest are shown till
/// the next rub. A rub that fails is told by what reads the stroke next
/// (`Stroke::refuse`), as a pile's is.
///
/// ↩️Till 2026-11-18 a reach answered the tiles it met
/// (`gpu_engine_stroke_reach_blur`, `gpu_engine_stroke_met`), and the rub
/// that was handed the cel's tiles under them waited (`Stroke::rub` has
/// why it does not).
///
/// # Safety
/// `stroke` and `engine` are live, the stroke made on it and let go of
/// after this (`gpu_engine_stroke_free`); `blurs`, `composite` and `pool`
/// are live, on `engine`, and let go of after this; `coordinates` holds 2 ×
/// `ground` and `under` `ground`; `dabs` holds `count`, each as `DabSpec`
/// says, and `radii` `count`; `paper` is live or null.
#[unsafe(no_mangle)]
#[allow(clippy::too_many_arguments)]
pub unsafe extern "C" fn gpu_engine_stroke_rub(
    stroke: *mut Stroke,
    engine: *const Engine,
    blurs: *mut Blurs,
    composite: *const Composite,
    pool: *const Pool,
    coordinates: *const i32,
    under: *const u32,
    ground: usize,
    dabs: *const DabSpec,
    radii: *const u32,
    count: usize,
    kept: usize,
    paper: *const Texture,
    paper_scale: f64,
    paper_mode: u32,
) {
    // SAFETY: see the function's contract.
    let (engine, specs, radii) = unsafe {
        (&*engine, std::slice::from_raw_parts(dabs, count), std::slice::from_raw_parts(radii, count).to_vec())
    };
    // SAFETY: see the function's contract.
    let piled = unsafe { piled(specs) };
    // SAFETY: see the function's contract.
    let paper = (!paper.is_null()).then(|| unsafe { &*paper }.clone());
    // SAFETY: see the function's contract.
    let told = unsafe { told_of(coordinates, under, ground, &*pool) };
    // The pool's pages as they stand here: the pool is its caller's, who
    // goes on (`Pool::lands_unwaited`).
    // SAFETY: see the function's contract.
    let pages = unsafe { (*pool).pages() }.to_vec();
    let handed = Sent((engine.clone(), stroke, blurs, composite, piled, radii, paper, told, pages));
    engine.posted(move || {
        let (engine, stroke, blurs, composite, piled, radii, paper, told, pages) = handed.taken();
        // SAFETY: each is let go of on this thread, after this (the
        // contract); and nothing elsewhere reads more of the stroke than its
        // count, which any thread may (`Stroke::bytes_at`).
        let (stroke, blurs, composite) = unsafe { (&mut *stroke, &mut *blurs, &*composite) };
        let paper = paper.as_ref().map(|texture| {
            Paper { texture, scale: paper_scale, mode: paper_mode, over: None }
        });
        let tools = (blurs, composite, pages.as_slice());
        // SAFETY: the specs point at what `piled` holds.
        let rubbed = unsafe {
            with_dabs(&piled.specs, |dabs| {
                let rubs: Vec<(Dab, u32)> = dabs.iter().copied().zip(radii.iter().copied()).collect();
                stroke.rub(&engine, tools, &told, (&rubs, kept), paper.as_ref())
            })
        };
        if rubbed.is_none() {
            stroke.refuse(take_last_error());
        }
        Some(())
    });
}

/// Finishes `stroke`'s picture on the `count` tiles asked — `asks` their
/// column and row, `under` the cel's tile at each as a tile set names one —
/// by `opacity` under `mask` if not null, each result in a fresh slot of
/// `cel`: `Stroke::land_blur`. Reports as `gpu_engine_stroke_land` does.
///
/// # Safety
/// As `gpu_engine_stroke_land`.
#[unsafe(no_mangle)]
#[allow(clippy::too_many_arguments)]
pub unsafe extern "C" fn gpu_engine_stroke_land_blur(
    stroke: *const Stroke,
    engine: *const Engine,
    blurs: *const Blurs,
    composite: *const Composite,
    pool: *mut Pool,
    cel: u32,
    asks: *const i32,
    under: *const u32,
    count: usize,
    opacity: u32,
    mask: *const MaskPlane,
    compared: bool,
    places: *mut u32,
    changes: *mut u8,
    inks: *mut i32,
) -> isize {
    // SAFETY: see the function's contract.
    let (stroke, engine, blurs, composite, pool) =
        unsafe { (&*stroke, &*engine, &*blurs, &*composite, &mut *pool) };
    engine.on_thread(|| {
        // SAFETY: see the function's contract.
        let asked = unsafe { asked_of(asks, under, count, &*pool) };
        // SAFETY: see the function's contract.
        let mask = unsafe { mask.as_ref() }.map(MaskPlane::mask);
        let cover = Cover { opacity, mask: mask.as_ref() };
        let kit = (blurs, composite, pool, Cel(cel));
        let landed = stroke.land_blur(engine, kit, &asked, cover, compared);
        // SAFETY: see the function's contract.
        unsafe { reported(landed, places, changes, inks) }
    })
}

/// [`gpu_engine_stroke_land_blur`] uncompared — each result inked, in a
/// fresh slot — with no wait for the engine's turn: the places are booked
/// here and the picture finished in them on the engine's thread, behind the
/// rubs handed before it (`Stroke::made_blur`, `Pool::lands_unwaited`).
/// `told` is called from that thread with `number` and whether it put
/// them. Reports as [`gpu_engine_stroke_land`] does; the places given
/// a slot, the first of them.
///
/// 🚨WHY UNWAITED (card a-stroke-step-waits-for-the-engines-turn,
/// 2026-11-18): each step of a blur stroke lands what it shows — 🔬42
/// landings of a stroke on S5_BA cut 352, 24–41 ms of the UI's thread all
/// told (k1376); and once its rub is handed over, a landing that waits
/// waits for that rub too.
///
/// # Safety
/// As [`gpu_engine_stroke_land_blur`]'s, `stroke`, `blurs`, `composite` and
/// `mask` let go of after this; `told` is one any thread may call.
#[unsafe(no_mangle)]
#[allow(clippy::too_many_arguments)]
pub unsafe extern "C" fn gpu_engine_stroke_land_blur_unwaited(
    stroke: *const Stroke,
    engine: *const Engine,
    blurs: *const Blurs,
    composite: *const Composite,
    pool: *mut Pool,
    cel: u32,
    asks: *const i32,
    under: *const u32,
    count: usize,
    opacity: u32,
    mask: *const MaskPlane,
    places: *mut u32,
    changes: *mut u8,
    inks: *mut i32,
    told: Listener,
    number: u64,
) -> isize {
    // SAFETY: see the function's contract.
    let asked = unsafe { asked_of(asks, under, count, &*pool) };
    // SAFETY: see the function's contract.
    let (engine, pool) = unsafe { (&*engine, &mut *pool) };
    let put = move |engine: &Engine, writing: &Writing| {
        // SAFETY: each is let go of on this thread, after this (the
        // function's contract).
        let (stroke, blurs, composite, mask) = unsafe { (&*stroke, &*blurs, &*composite, mask.as_ref()) };
        let mask = mask.map(MaskPlane::mask);
        let cover = Cover { opacity, mask: mask.as_ref() };
        let out = stroke.made_blur(engine, (blurs, composite, writing.pages()), &asked, cover)?;
        writing.put_from(engine, &out, 0..asked.len())
    };
    // SAFETY: what `put` holds is let go of on the engine's thread, after
    // it; `told` is one any thread may call (the function's contract).
    let given = unsafe { pool.lands_unwaited(engine, (Cel(cel), count), (told, number), put) };
    // SAFETY: see the function's contract.
    unsafe { reported_on_their_way(given, places, changes, inks) }
}

/// Lays `stroke` on the `count` tiles asked — `asks` their column and row,
/// `under` the cel's tile at each as a tile set names one — at `opacity` in
/// `mode`, under `mask` if not null, each result in a fresh slot of `cel`:
/// `Stroke::land`. Writes each one's `places` (a tile set's word) and
/// `changes` (0 the same, 1 inked, 2 cleared) and returns how many landed,
/// the first of them; -1 on failure, see the last error.
///
/// # Safety
/// Every pointer but `mask` is live, on `engine`; `asks` holds `2 × count`
/// and each of `under`, `places` and `changes` `count`.
#[unsafe(no_mangle)]
#[allow(clippy::too_many_arguments)]
pub unsafe extern "C" fn gpu_engine_stroke_land(
    stroke: *const Stroke,
    engine: *const Engine,
    composite: *const Composite,
    pool: *mut Pool,
    cel: u32,
    asks: *const i32,
    under: *const u32,
    count: usize,
    opacity: u32,
    mode: u32,
    mask: *const MaskPlane,
    compared: bool,
    places: *mut u32,
    changes: *mut u8,
    inks: *mut i32,
) -> isize {
    // SAFETY: see the function's contract.
    let (stroke, engine, composite, pool) =
        unsafe { (&*stroke, &*engine, &*composite, &mut *pool) };
    engine.on_thread(|| {
        // SAFETY: see the function's contract.
        let asked = unsafe { asked_of(asks, under, count, &*pool) };
        // SAFETY: see the function's contract.
        let mask = unsafe { mask.as_ref() }.map(MaskPlane::mask);
        let laid = Laid { opacity, mode, mask: mask.as_ref() };
        let landed = stroke.land(engine, (composite, pool, Cel(cel)), &asked, &laid, compared);
        // SAFETY: see the function's contract.
        unsafe { reported(landed, places, changes, inks) }
    })
}

/// [`gpu_engine_stroke_land`] unasked whether a result is the tile under
/// it — a stroke on its way, its frame waiting for nothing — with no wait
/// for its caller: the places are booked here, and the stroke's picture
/// over them made and put on the engine's thread ([`Pool::lands_unwaited`],
/// which says how `told` is called with `number`). Writes each one's
/// `places` and `changes` — inked, every one — and returns how many it gave
/// a slot, the first of them.
///
/// 🚨WHY UNWAITED (card a-stroke-step-waits-for-the-engines-turn,
/// 2026-11-18): each step of a stroke lands what it shows — 🔬42 landings
/// of a stroke on S5_BA cut 352, 20–34 ms all told (k1305); and once its
/// pile is handed over, a landing that waits waits for that pile too.
///
/// # Safety
/// As [`gpu_engine_stroke_land`]'s, `stroke`, `composite` and `mask` let go
/// of after this; `told` is one any thread may call.
#[unsafe(no_mangle)]
#[allow(clippy::too_many_arguments)]
pub unsafe extern "C" fn gpu_engine_stroke_land_unwaited(
    stroke: *const Stroke,
    engine: *const Engine,
    composite: *const Composite,
    pool: *mut Pool,
    cel: u32,
    asks: *const i32,
    under: *const u32,
    count: usize,
    opacity: u32,
    mode: u32,
    mask: *const MaskPlane,
    places: *mut u32,
    changes: *mut u8,
    inks: *mut i32,
    told: Listener,
    number: u64,
) -> isize {
    // SAFETY: see the function's contract.
    let asked = unsafe { asked_of(asks, under, count, &*pool) };
    // SAFETY: see the function's contract.
    let (engine, pool) = unsafe { (&*engine, &mut *pool) };
    let put = move |engine: &Engine, writing: &Writing| {
        // SAFETY: each is let go of on this thread, after this (the
        // function's contract).
        let (stroke, composite, mask) = unsafe { (&*stroke, &*composite, mask.as_ref()) };
        let mask = mask.map(MaskPlane::mask);
        let laid = Laid { opacity, mode, mask: mask.as_ref() };
        let mut encoding = Encoding::new(engine);
        let out = stroke.made_on(&mut encoding, engine, (composite, writing.pages()), &asked, &laid)?;
        let put = writing.put_from_on(&mut encoding, engine, &out, 0..asked.len());
        encoding.submit();
        put
    };
    // SAFETY: what `put` holds is let go of on the engine's thread, after
    // it; `told` is one any thread may call (the function's contract).
    let given = unsafe { pool.lands_unwaited(engine, (Cel(cel), count), (told, number), put) };
    // SAFETY: see the function's contract.
    unsafe { reported_on_their_way(given, places, changes, inks) }
}

/// What each of the `count` tiles a stroke's landings put — `tiles`, each
/// as a tile set names one — is beside the cel's tile under it (`asks`
/// their column and row, `under` the cel's tile at each), asked with no
/// wait for its caller and no slot taken: their bytes copied side by side
/// on the engine's thread, behind every put handed over before this, and
/// asked what a finished landing's are (`Stroke::told_then`). `told` is
/// called with `number` from a thread of the engine's once the GPU has
/// said, `out` written first: what it finished — its changes read
/// ([`gpu_engine_finished_changes`]), it freed, and its tiles landed by
/// none —, or null, and `told` false, where a tile names none or lies
/// folded, none is asked or the test failed.
///
/// 🚨WHY (card the-start-of-every-stroke-stalls-on-the-galaxy-tab, 관제
/// 2026-11-24): pen-up hands the cel the tiles the stroke's last steps put
/// on their way, as they were shown (유저 09-17) — where the commit laid
/// the stroke again, compared, and waited for the GPU on the UI's thread
/// for what each tile is. What each is is told.
///
/// # Safety
/// `stroke`, `engine` and `pool` are live, on `engine`, and `stroke`
/// let go of after this; `tiles`, `under` hold `count` and `asks`
/// `2 × count`; `out` is live till `told` is called, and `told` is one
/// any thread may call.
#[unsafe(no_mangle)]
#[allow(clippy::too_many_arguments)]
pub unsafe extern "C" fn gpu_engine_stroke_tiles_told_unwaited(
    stroke: *const Stroke,
    engine: *const Engine,
    pool: *const Pool,
    tiles: *const u32,
    asks: *const i32,
    under: *const u32,
    count: usize,
    out: *mut *mut Finished,
    told: Listener,
    number: u64,
) {
    // SAFETY: see the function's contract.
    let (engine, pool) = unsafe { (&*engine, &*pool) };
    // SAFETY: see the function's contract.
    let asked = unsafe { asked_of(asks, under, count, pool) };
    let lying = pool.lying();
    // SAFETY: see the function's contract.
    let words = unsafe { std::slice::from_raw_parts(tiles, count) };
    let places: Option<Vec<TileAt>> = words.iter().map(|&word| lying.of_word(word)).collect();
    let finish = move |engine: &Engine, pages: &[wgpu::Buffer], then: Then| {
        let Some(places) = places else {
            return then(None);
        };
        // SAFETY: let go of on this thread, after this (the function's
        // contract).
        let stroke = unsafe { &*stroke };
        stroke.told_then(engine, pages, &places, &asked, then);
    };
    // SAFETY: what `finish` holds is let go of on the engine's thread,
    // after it; `out` and `told` are the function's contract.
    engine.posted(unsafe { told_body(engine, pool.pages(), (told, number), finish, handed_to(out)) });
}

/// Lays the pool's tile set of `columns` × `rows` canvas tiles whose
/// top-left is column `x0`, row `y0` — `tiles` row by row, as
/// `gpu_engine_plan_set` takes them — on the `count` tiles asked as
/// [`gpu_engine_stroke_land`] says, at `opacity` in `mode`, under `mask` if
/// not null, each result in a fresh slot of `cel`, inked: a picture the
/// engine drew landed as a cel's own, with no wait for the GPU
/// (`landing::put` unasked). Returns as [`gpu_engine_stroke_land`] does.
///
/// 🚨A .CLIP VECTOR LAYER'S PICTURE IS NOT READ BACK (card
/// a-clip-vector-layer-is-read-back-to-be-tiled-again, 관제 2026-11-15:
/// 「리드백은 그때까지 쌓인 GPU 일 전부를 기다린다」 — 351–425 ms on the
/// Surface Pro 11, 5–7 on the main PC): its strokes' tiles go through the
/// layer's alpha and mask here, where they lie. ↩️Till 2026-11-16 they were
/// read back whole, cut into a canvas of RGBA on a worker, masked there and
/// cut into tiles again to be stored.
///
/// # Safety
/// As [`gpu_engine_stroke_land`]'s; `tiles` holds `columns × rows` words,
/// each naming a slot of `pool`'s or none.
#[unsafe(no_mangle)]
#[allow(clippy::too_many_arguments)]
pub unsafe extern "C" fn gpu_engine_tiles_land(
    engine: *const Engine,
    composite: *const Composite,
    pool: *mut Pool,
    cel: u32,
    x0: i32,
    y0: i32,
    columns: u32,
    rows: u32,
    tiles: *const u32,
    asks: *const i32,
    under: *const u32,
    count: usize,
    opacity: u32,
    mode: u32,
    mask: *const MaskPlane,
    places: *mut u32,
    changes: *mut u8,
    inks: *mut i32,
) -> isize {
    // SAFETY: see the function's contract.
    let (engine, composite, pool, words) = unsafe {
        let words = std::slice::from_raw_parts(tiles, columns as usize * rows as usize);
        (&*engine, &*composite, &mut *pool, words)
    };
    engine.on_thread(|| {
        // SAFETY: see the function's contract.
        let asked = unsafe { asked_of(asks, under, count, &*pool) };
        // SAFETY: see the function's contract.
        let mask = unsafe { mask.as_ref() }.map(MaskPlane::mask);
        let laid = Laid { opacity, mode, mask: mask.as_ref() };
        // The set names the pool's own slots: the plan's pages are the
        // pool's, and none come after them.
        let set = Named::from_words(x0, y0, columns, rows, words).lying(&pool.lying());
        let over = Over { pages: &[], set };
        let landed = if asked.is_empty() {
            Some(Vec::new())
        } else {
            landing::land(engine, (composite, pool, Cel(cel)), over, &asked, &laid, None)
        };
        // SAFETY: see the function's contract.
        unsafe { reported(landed, places, changes, inks) }
    })
}

/// [`gpu_engine_tiles_land`] with no wait for its caller: the places are
/// booked here, and the picture laid in them on the engine's thread
/// ([`Pool::lands_unwaited`], which says how `told` is called with
/// `number`) — its tiles read as they lie now, whatever their slots are
/// given to after. Its mask is made there too, of the bytes at `mask` — a
/// byte a pixel of the box `mask_width` × `mask_height` from (`mask_x`,
/// `mask_y`), as [`gpu_engine_mask_new`] takes them, copied here; null for
/// none. Writes and returns as [`gpu_engine_stroke_land_unwaited`] does.
///
/// [`gpu_engine_mask_new`]: crate::kernels::composite::abi::gpu_engine_mask_new
///
/// 🚨WHY UNWAITED (card opening-a-clip-stalls-the-ui-at-its-two-ends,
/// 저장 2026-12-29): a layer's landing asked the GPU nothing and still
/// waited for the engine's thread to come to it — behind the strokes of
/// every layer drawn beside it. 🔬The Surface Pro 11 busy with the tests, a
/// .clip of 194 vector layers: 50 of the 170 samples its screen's thread
/// was found waiting in the engine. And a mask made before it waited the
/// same turn.
///
/// # Safety
/// As [`gpu_engine_tiles_land`]'s, `composite` let go of after this; `mask`
/// holds the box's bytes, or is null; `told` is one any thread may call.
#[unsafe(no_mangle)]
#[allow(clippy::too_many_arguments)]
pub unsafe extern "C" fn gpu_engine_tiles_land_unwaited(
    engine: *const Engine,
    composite: *const Composite,
    pool: *mut Pool,
    cel: u32,
    x0: i32,
    y0: i32,
    columns: u32,
    rows: u32,
    tiles: *const u32,
    asks: *const i32,
    under: *const u32,
    count: usize,
    opacity: u32,
    mode: u32,
    mask: *const u8,
    mask_x: i32,
    mask_y: i32,
    mask_width: u32,
    mask_height: u32,
    places: *mut u32,
    changes: *mut u8,
    inks: *mut i32,
    told: Listener,
    number: u64,
) -> isize {
    // SAFETY: see the function's contract.
    let (engine, pool, words) = unsafe {
        let words = std::slice::from_raw_parts(tiles, columns as usize * rows as usize);
        (&*engine, &mut *pool, words)
    };
    let size = MaskBox { width: mask_width, height: mask_height };
    let mask = (!mask.is_null()).then(|| {
        // SAFETY: see the function's contract.
        unsafe { std::slice::from_raw_parts(mask, mask_width as usize * mask_height as usize) }.to_vec()
    });
    // SAFETY: see the function's contract.
    let asked = unsafe { asked_of(asks, under, count, pool) };
    let set = Named::from_words(x0, y0, columns, rows, words).lying(&pool.lying());
    let put = move |engine: &Engine, writing: &Writing| {
        // SAFETY: let go of on this thread, after this (the function's
        // contract).
        let composite = unsafe { &*composite };
        let plane = mask.map(|bytes| MaskPlane::of(engine, &bytes, (mask_x, mask_y), size));
        let mask = plane.as_ref().map(MaskPlane::mask);
        let laid = Laid { opacity, mode, mask: mask.as_ref() };
        let over = Over { pages: &[], set };
        let mut encoding = Encoding::new(engine);
        let made = landing::made_on(&mut encoding, engine, composite, writing.pages(), over, &asked, &laid)?;
        let put = writing.put_from_on(&mut encoding, engine, &made.out, 0..asked.len());
        encoding.submit();
        put
    };
    // SAFETY: what `put` holds is let go of on the engine's thread, after
    // it; `told` is one any thread may call (the function's contract).
    let given = unsafe { pool.lands_unwaited(engine, (Cel(cel), count), (told, number), put) };
    // SAFETY: see the function's contract.
    unsafe { reported_on_their_way(given, places, changes, inks) }
}

/// The tiles a landing is asked: `asks` their column and row, `under` the
/// cel's tile at each as a tile set names one — read to where it lies on
/// `pool` (`Lying::of_word`).
///
/// # Safety
/// `asks` holds `2 × count` and `under` `count`.
unsafe fn asked_of(asks: *const i32, under: *const u32, count: usize, pool: &Pool) -> Vec<Asked> {
    let lying = pool.lying();
    // SAFETY: see the function's contract.
    let (asks, under) = unsafe {
        (std::slice::from_raw_parts(asks, 2 * count), std::slice::from_raw_parts(under, count))
    };
    asks.chunks_exact(2)
        .zip(under)
        .map(|(tile, &word)| Asked { column: tile[0], row: tile[1], under: lying.of_word(word) })
        .collect()
}

/// Writes each landed tile's `places`, `changes` and `inks` — four words
/// a tile, as [`InkBox::words`] gives them —, and returns how many landed;
/// -1 where the landing failed.
///
/// # Safety
/// `places` and `changes` hold as many as were asked, `inks` four times
/// as many, and no more land.
pub(crate) unsafe fn reported(
    landed: Option<Vec<Landed>>,
    places: *mut u32,
    changes: *mut u8,
    inks: *mut i32,
) -> isize {
    let Some(landed) = landed else {
        return -1;
    };
    for (at, (change, place, ink)) in landed.iter().enumerate() {
        // SAFETY: see the function's contract.
        unsafe {
            *places.add(at) = place.map_or(NO_TILE, TileAt::word);
            *changes.add(at) = byte_of(*change);
            std::ptr::copy_nonoverlapping(InkBox::words(*ink).as_ptr(), inks.add(4 * at), 4);
        }
    }
    landed.len() as isize
}

/// [`reported`] of the places a landing with no wait was given
/// ([`Pool::lands_unwaited`]): each inked, and where its ink lies not said
/// — nothing has asked the GPU.
///
/// 🚨ONE TAIL (rule of three, 공통 2026-12-19): a stroke's step, a blur's
/// and the letters' plate each spelled it, and a stamp's came.
///
/// # Safety
/// As [`reported`]'s.
pub(crate) unsafe fn reported_on_their_way(
    given: Vec<TileAt>,
    places: *mut u32,
    changes: *mut u8,
    inks: *mut i32,
) -> isize {
    let landed = given.into_iter().map(|at| (Change::Inked, Some(at), None)).collect();
    // SAFETY: see the function's contract.
    unsafe { reported(Some(landed), places, changes, inks) }
}

/// A change as the app reads one: 0 the same, 1 inked, 2 cleared.
fn byte_of(change: Change) -> u8 {
    match change {
        Change::Same => 0,
        Change::Inked => 1,
        Change::Cleared => 2,
    }
}

/// A stamp's picture kept on the GPU: a selection moved lands the same one
/// at each step of the drag, its upload once.
pub struct StampPicture {
    /// Its pixels: laid as it is made — or, a picture a lift or a warp
    /// hands out before its body has run ([`kept_unlaid`]), by that body on
    /// the engine's thread, before any body handed there after it reads
    /// them. Why not, laid where that body failed.
    pixels: PictureSlot,
    size: (u32, u32),
}

/// Where a stamp's picture's pixels lie, once they are laid: what a lift or
/// a warp that waits for nothing hands its caller before its body lays them
/// ([`kept_unlaid`]).
///
/// 🗣️the-first-stretch-of-a-box-waits-for-the-lift-to-answer (브러시/렌더링
/// 2026-11-26 ①): ONE field — laid and lifted, laid and failed, or not laid
/// yet, which is no answer but a broken order ([`StampPicture::boxed`]). A
/// body runs on whichever of the engine's threads has the turn, so the slot
/// is one that thread lays and the next reads.
///
/// A failure is laid with why (H108, 2026-11-30): a warp's body fails by
/// the device as its waited door did — a window past what a binding holds
/// — and what reads it is told that, not only that it failed.
pub(crate) type PictureSlot = Arc<OnceLock<Result<wgpu::Buffer, String>>>;

impl StampPicture {
    /// Its pixels in their box — what every body that reads it reads them
    /// by. A failure where the body that was to lay them failed, by its
    /// why; a louder one where they are read before its body ran: the
    /// engine runs a body handed it with no wait before every one handed
    /// after it (device.rs `EngineThread::stands_aside` — a posted body
    /// keeps its turn), so that is the order broken, not a body that
    /// failed.
    fn boxed(&self) -> Option<Boxed<'_>> {
        match self.pixels.get() {
            Some(Ok(pixels)) => Some(Boxed { pixels, size: self.size }),
            Some(Err(why)) => fail(why.clone()),
            None => {
                debug_assert!(false, "a picture read before the body that lays it ran");
                fail("a picture was read before the body that lays it ran: the engine's order broke")
            }
        }
    }
}

/// The bytes of every stamp's picture the app keeps, counted where they are
/// made and let go, for the memory census.
static STAMP_PICTURE_BYTES: AtomicU64 = AtomicU64::new(0);

/// A picture of `width` × `height` straight RGBA8 pixels at `rgba`, row
/// after row. Null where it holds no pixel; see the last error.
///
/// 🚨WAITS FOR NOTHING (card the-ui-isolate-still-waits-for-the-gpu-in-
/// places, ②a — the lift's law and the warp's, [`warped_unwaited`]): the
/// picture is handed out at once ([`kept_unlaid`]), its pixels copied
/// here and laid by a body handed the engine's thread now, before any body
/// handed there after this one reads it. ↩️Till 12-18 the caller stood in
/// the engine's turn for it — behind a walk of the strip, up to a cut of
/// the device's pace (100 ms on the Galaxy Tab, 관제 12-18) — to make a
/// buffer of bytes it already had.
///
/// # Safety
/// `engine` is live and `rgba` holds `width × height × 4`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_stamp_picture_new(
    engine: *const Engine,
    rgba: *const u8,
    width: u32,
    height: u32,
) -> *mut StampPicture {
    if width == 0 || height == 0 {
        fail::<()>(format!("a picture of {width}x{height} holds no pixel"));
        return std::ptr::null_mut();
    }
    let size = (width, height);
    let bytes = u64::from(width) * u64::from(height) * 4;
    // SAFETY: see the function's contract — read here, while the caller
    // holds them: the body that lays them runs after it has let go.
    let (engine, rgba) = unsafe { (&*engine, std::slice::from_raw_parts(rgba, bytes as usize).to_vec()) };
    let (made, slot) = kept_unlaid(engine, size, picture_bytes(size));
    let handed = Sent((engine.clone(), rgba));
    engine.posted(move || {
        let (engine, rgba) = handed.taken();
        let pixels = engine.filled(
            "stamp picture",
            &rgba,
            wgpu::BufferUsages::STORAGE | wgpu::BufferUsages::COPY_SRC,
        );
        let _ = slot.set(Ok(pixels));
        Some(())
    });
    made
}

/// `picture` carried through `inverse` — an output's point to `picture`'s,
/// row-major with the homogeneous row last, a pixel spanning x..x+1 (the
/// app's `ResampleTransform`) — over an output `columns` × `rows`, by R1
/// with `radius_floor`, sampled as `sampling_id` names ([`sampling`]): a
/// new picture of the output's `width` × `height` from (`left`, `top`) —
/// the whole of it, or what of it shows — which lands as any other does
/// (`StampLanding::carried`). A window keeps the whole's map, so what it
/// holds is the whole's pixels there. Nothing of it where the map lands
/// nothing ([`ResampleMap::new`]). Waits for nothing ([`warped_unwaited`]):
/// the picture is handed out at once, its warp laid by a body handed the
/// engine's thread. Null where the window lies past the output or no mode
/// has the id; see the last error. Where the device makes no such picture,
/// what reads it fails, and says why.
///
/// # Safety
/// `landing`, `engine` and `picture` are live — `landing` and `picture`
/// let go of after this — and `inverse` holds nine doubles.
#[unsafe(no_mangle)]
#[allow(clippy::too_many_arguments)]
pub unsafe extern "C" fn gpu_engine_stamp_picture_carried(
    landing: *const StampLanding,
    engine: *const Engine,
    picture: *const StampPicture,
    inverse: *const f64,
    radius_floor: f64,
    sampling_id: u32,
    columns: u32,
    rows: u32,
    left: u32,
    top: u32,
    width: u32,
    height: u32,
) -> *mut StampPicture {
    // SAFETY: see the function's contract.
    let (engine, inverse) = unsafe { (&*engine, *inverse.cast::<[f64; 9]>()) };
    let Some(sampled) = sampling(sampling_id) else {
        return std::ptr::null_mut();
    };
    if u64::from(left) + u64::from(width) > u64::from(columns)
        || u64::from(top) + u64::from(height) > u64::from(rows)
    {
        let past = format!("a window of {width}x{height} at ({left}, {top}) past an output of {columns}x{rows}");
        fail::<()>(past);
        return std::ptr::null_mut();
    }
    let map = ResampleMap::new(inverse, radius_floor, sampled, columns, rows);
    let window = Window { at: (left as i32, top as i32), size: (width, height) };
    // SAFETY: see the function's contract.
    unsafe {
        warped_unwaited(engine, (landing, picture), (width, height), move |engine, landing, boxed| {
            landing.carried(engine, boxed, map.as_ref(), window)
        })
    }
}

/// `picture`, its top-left pixel at (`source_left`, `source_top`) on the
/// canvas, through a mesh of `columns` × `rows` cells whose corners rest at
/// `source` and were dragged to `destination` — `(columns + 1) · (rows +
/// 1)` points each, row after row, an x and a y apiece in canvas pixels —
/// by R1 with `radius_floor`, sampled as `sampling_id` names: a new picture
/// of the canvas's `width` × `height` from (`left`, `top`), each pixel by
/// the map of the triangle that paints it and nothing where none does
/// (`StampLanding::meshed`, R3). Waits for nothing, as
/// [`gpu_engine_stamp_picture_carried`] does. Null where no mode has the
/// id; see the last error. Where a point or the window is past R3's reach,
/// or the device makes no such picture, what reads it fails, and says why.
///
/// # Safety
/// `landing`, `engine` and `picture` are live — `landing` and `picture`
/// let go of after this — and `source` and `destination` hold
/// `2 · (columns + 1) · (rows + 1)` doubles each.
#[unsafe(no_mangle)]
#[allow(clippy::too_many_arguments)]
pub unsafe extern "C" fn gpu_engine_stamp_picture_meshed(
    landing: *const StampLanding,
    engine: *const Engine,
    picture: *const StampPicture,
    source_left: f64,
    source_top: f64,
    columns: u32,
    rows: u32,
    source: *const f64,
    destination: *const f64,
    radius_floor: f64,
    sampling_id: u32,
    left: i32,
    top: i32,
    width: u32,
    height: u32,
) -> *mut StampPicture {
    let points = (columns as usize + 1) * (rows as usize + 1);
    // SAFETY: see the function's contract.
    let (engine, source, destination) = unsafe {
        (
            &*engine,
            std::slice::from_raw_parts(source.cast::<[f64; 2]>(), points),
            std::slice::from_raw_parts(destination.cast::<[f64; 2]>(), points),
        )
    };
    let Some(sampled) = sampling(sampling_id) else {
        return std::ptr::null_mut();
    };
    let mesh = MeshGrid { columns, rows, source: source.to_vec(), destination: destination.to_vec() };
    let window = Window { at: (left, top), size: (width, height) };
    let at = (source_left, source_top);
    // SAFETY: see the function's contract.
    unsafe {
        warped_unwaited(engine, (landing, picture), (width, height), move |engine, landing, boxed| {
            landing.meshed(engine, &mesh, (boxed, at), window, (radius_floor, sampled))
        })
    }
}

/// `picture` warped as `warp` warps it, on the engine's thread: a picture
/// of `size` handed out here, at once ([`kept_unlaid`]) — what `warp`
/// makes laid in it by a body handed the engine's thread now, before any
/// body handed there after this one reads it; why not, where it makes
/// none — `picture` itself unmade, or the device refusing.
///
/// 🚨WHY UNWAITED (H108, card a-big-transform-freezes-and-the-canvas-
/// stops-following, 2026-11-30) — the lift's law
/// (cel_pixel/abi.rs, `gpu_engine_cel_pixels_lift_picture_unwaited`),
/// and the landing's ([`gpu_engine_stamp_finish_unwaited`]): a box over a
/// frame range warps one float a row at each step of the hand, each asked
/// in the one turn of the UI's thread after the frame, and each stood
/// behind the landing the float before it had handed the engine's thread.
/// 🔬Surface Pro 11, profile, S5_BA cut 352: 3.1–3.3 ms a float (p50) and
/// up to 61 ms with seven floats, 0.7 and 2.4 with one — the UI's loop
/// stopped up to 94–119 ms a step, and 9 with one.
///
/// # Safety
/// `landing` and `picture` are live, let go of after this.
#[track_caller]
unsafe fn warped_unwaited(
    engine: &Engine,
    (landing, picture): (*const StampLanding, *const StampPicture),
    size: (u32, u32),
    warp: impl FnOnce(&Engine, &StampLanding, &Boxed<'_>) -> Option<wgpu::Buffer> + 'static,
) -> *mut StampPicture {
    let bytes = picture_bytes(size);
    let (made, slot) = kept_unlaid(engine, size, bytes);
    let handed = Sent((engine.clone(), landing, picture, warp));
    engine.posted(move || {
        let (engine, landing, picture, warp) = handed.taken();
        // SAFETY: each is let go of on this thread, after this (the
        // function's contract).
        let (landing, picture) = unsafe { (&*landing, &*picture) };
        let warped = picture.boxed().and_then(|boxed| warp(&engine, landing, &boxed));
        debug_assert!(
            warped.as_ref().is_none_or(|pixels| pixels.size() == bytes),
            "a warp laid a buffer of other bytes than its picture is counted at",
        );
        // Told by what reads it, as a lift's failure is: a failure posted
        // would fail the next done of its caller's thread — a screen's.
        let _ = slot.set(warped.ok_or_else(take_last_error));
        Some(())
    });
    made
}

/// A picture of `pixels`, `size` across and down and of `engine`, counted
/// — or null where none was made.
pub(crate) fn kept(engine: &Engine, pixels: Option<wgpu::Buffer>, size: (u32, u32)) -> *mut StampPicture {
    let Some(pixels) = pixels else {
        return std::ptr::null_mut();
    };
    let counted = Counted::among(&STAMP_PICTURE_BYTES, pixels.size());
    engine.hands_counted(StampPicture { pixels: Arc::new(OnceLock::from(Ok(pixels))), size }, counted)
}

/// A picture of `size` whose pixels are not made yet: handed out where its
/// caller is, with no turn of the engine's thread — what lays them, a body
/// handed there next (cel_pixel/abi.rs,
/// `gpu_engine_cel_pixels_lift_picture_unwaited`; [`warped_unwaited`]),
/// lays them in the slot beside it. Counted as `bytes` — what a picture of
/// `size` holds ([`picture_bytes`]), which the body asserts the buffer it
/// lays holds.
pub(crate) fn kept_unlaid(engine: &Engine, size: (u32, u32), bytes: u64) -> (*mut StampPicture, PictureSlot) {
    let pixels = PictureSlot::default();
    let counted = Counted::among(&STAMP_PICTURE_BYTES, bytes);
    (engine.hands_counted(StampPicture { pixels: pixels.clone(), size }, counted), pixels)
}

/// The bytes a picture of `size` holds, straight RGBA8 row after row — and
/// never none, as a binding holds something (lift.rs).
pub(crate) fn picture_bytes((width, height): (u32, u32)) -> u64 {
    (u64::from(width) * u64::from(height) * 4).max(4)
}

/// `picture`'s pixels at `into`, row after row, once the GPU has made them:
/// what the app asks of a picture whose bytes it never held (a carried
/// one's). False on failure; see the last error.
///
/// # Safety
/// `engine` and `picture` are live, and `into` holds the picture's
/// `width × height × 4`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_stamp_picture_read(
    engine: *const Engine,
    picture: *const StampPicture,
    into: *mut u8,
) -> bool {
    // SAFETY: see the function's contract.
    let (engine, picture) = unsafe { (&*engine, &*picture) };
    engine.on_thread(|| {
        let Some(boxed) = picture.boxed() else {
            return false;
        };
        let Some(read) = engine.read_buffer(boxed.pixels) else {
            return false;
        };
        // SAFETY: see the function's contract; a picture's buffer is its box.
        unsafe { std::ptr::copy_nonoverlapping(read.as_ptr(), into, read.len()) };
        true
    })
}

/// [`gpu_engine_stamp_picture_read`] with no wait for its caller: the
/// pixels read on the engine's thread, which waits for none of it either
/// ([`Engine::read_buffer_then`]), written to `into`, and `told` called
/// with `number` from a thread of the engine's — false where the read
/// failed, its failure the last error there.
///
/// 🚨WHY UNWAITED (card whole-canvas-pixel-verbs-are-slow-on-a-5000-canvas
/// ③, 브러시/렌더링 2026-12-10): 픽셀 복사 read the piece it holds back on
/// the UI's thread — 🔬68–192 ms of a copy's 105–244 on the desktop's VM —
/// for bytes nothing reads but the next engine.
///
/// # Safety
/// `engine` and `picture` are live till `told` is called, and `into` holds
/// the picture's `width × height × 4` till then; `told` is one any thread
/// may call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_stamp_picture_read_unwaited(
    engine: *const Engine,
    picture: *const StampPicture,
    into: *mut u8,
    told: Listener,
    number: u64,
) {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    let (picture, into) = (Sent(picture), Sent(into));
    let read = move |engine: &Engine, _: &[wgpu::Buffer], then: Box<dyn FnOnce(Option<()>) + Send>| {
        // SAFETY: live till `told` is called (the function's contract).
        let picture = unsafe { &*picture.taken() };
        let Some(boxed) = picture.boxed() else {
            return then(None);
        };
        engine.read_buffer_then(boxed.pixels, move |read| {
            let Some(read) = read else {
                return then(None);
            };
            // SAFETY: as above; a picture's buffer is its box.
            unsafe { std::ptr::copy_nonoverlapping(read.as_ptr(), into.taken(), read.len()) };
            then(Some(()));
        });
    };
    // SAFETY: what `read` holds is the function's contract's.
    engine.posted(unsafe { told_body(engine, &[], (told, number), read, |_, read| read.is_some()) });
}

/// # Safety
/// `picture` came from `gpu_engine_stamp_picture_new`,
/// `gpu_engine_stamp_picture_carried` or `gpu_engine_stamp_picture_meshed`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_stamp_picture_free(picture: *mut StampPicture) {
    // SAFETY: see the function's contract.
    unsafe { let_go_unwaited(picture) };
}

/// The bytes of every stamp's picture the app keeps.
#[unsafe(no_mangle)]
pub extern "C" fn gpu_engine_stamp_picture_bytes() -> u64 {
    STAMP_PICTURE_BYTES.load(Ordering::Relaxed)
}

/// What lands a stamp on a cel, its kernels compiled. Null on failure; see
/// the last error.
///
/// # Safety
/// `engine` is live; the landing is freed before it.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_stamp_landing_new(engine: *const Engine) -> *mut StampLanding {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    engine.on_thread(|| {
        StampLanding::new(engine).map_or(std::ptr::null_mut(), |landing| engine.hands(landing))
    })
}

/// # Safety
/// `landing` came from `gpu_engine_stamp_landing_new`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_stamp_landing_free(landing: *mut StampLanding) {
    // SAFETY: see the function's contract.
    unsafe { let_go(landing) };
}

/// Lays `picture`, its top-left pixel at (`left`, `top`), what of it lies
/// `within` the canvas's [left, top, right, bottom), on the `count` tiles
/// asked as [`gpu_engine_stroke_land`] says, compared: at `opacity` in
/// `mode`, under `mask` if not null. Returns as it does.
///
/// # Safety
/// As [`gpu_engine_stroke_land`]'s, `picture` live on `engine` and `within`
/// holding four.
#[unsafe(no_mangle)]
#[allow(clippy::too_many_arguments)]
pub unsafe extern "C" fn gpu_engine_stamp_land(
    landing: *const StampLanding,
    engine: *const Engine,
    composite: *const Composite,
    pool: *mut Pool,
    cel: u32,
    picture: *const StampPicture,
    left: i32,
    top: i32,
    within: *const i32,
    asks: *const i32,
    under: *const u32,
    count: usize,
    opacity: u32,
    mode: u32,
    mask: *const MaskPlane,
    places: *mut u32,
    changes: *mut u8,
    inks: *mut i32,
) -> isize {
    // SAFETY: see the function's contract.
    let (landing, engine, composite, pool, picture, within) = unsafe {
        (&*landing, &*engine, &*composite, &mut *pool, &*picture, *within.cast::<[i32; 4]>())
    };
    engine.on_thread(|| {
        // SAFETY: see the function's contract.
        let asked = unsafe { asked_of(asks, under, count, &*pool) };
        // SAFETY: see the function's contract.
        let mask = unsafe { mask.as_ref() }.map(MaskPlane::mask);
        let laid = Laid { opacity, mode, mask: mask.as_ref() };
        let Some(boxed) = picture.boxed() else {
            return -1;
        };
        let source = Source::Picture { picture: &boxed, at: (left, top), within };
        let landed = landing.land(engine, (composite, pool, Cel(cel)), &source, &asked, &laid);
        // SAFETY: see the function's contract.
        unsafe { reported(landed, places, changes, inks) }
    })
}

/// [`gpu_engine_stamp_land`] unasked whether a result is the tile under it,
/// with no wait for its caller, as [`gpu_engine_stroke_land_unwaited`] lands
/// a stroke's step: the places are booked here, and the picture over them
/// made and put on the engine's thread ([`Pool::lands_unwaited`], which says
/// how `told` is called with `number`). Writes each one's `places` and
/// `changes` — inked, every one — and returns how many it gave a slot, the
/// first of them.
///
/// 🚨WHY UNWAITED (card the-ui-isolate-still-waits-for-the-gpu-in-places,
/// 2026-12-19): a cel's texts are laid over it as it is drawn — under the
/// pen a tile at a time, and again at the first build after each commit —,
/// and each plate waited for the GPU there. The finish told of later
/// ([`gpu_engine_stamp_finish_unwaited`]) answers no build: it has no tile
/// to show till the GPU has said.
///
/// # Safety
/// As [`gpu_engine_stamp_land`]'s, `landing`, `composite`, `picture` and
/// `mask` let go of after this; `told` is one any thread may call.
#[unsafe(no_mangle)]
#[allow(clippy::too_many_arguments)]
pub unsafe extern "C" fn gpu_engine_stamp_land_unwaited(
    landing: *const StampLanding,
    engine: *const Engine,
    composite: *const Composite,
    pool: *mut Pool,
    cel: u32,
    picture: *const StampPicture,
    left: i32,
    top: i32,
    within: *const i32,
    asks: *const i32,
    under: *const u32,
    count: usize,
    opacity: u32,
    mode: u32,
    mask: *const MaskPlane,
    places: *mut u32,
    changes: *mut u8,
    inks: *mut i32,
    told: Listener,
    number: u64,
) -> isize {
    // SAFETY: see the function's contract.
    let asked = unsafe { asked_of(asks, under, count, &*pool) };
    // SAFETY: see the function's contract.
    let (engine, pool, within) = unsafe { (&*engine, &mut *pool, *within.cast::<[i32; 4]>()) };
    let put = move |engine: &Engine, writing: &Writing| {
        // SAFETY: each is let go of on this thread, after this (the
        // function's contract).
        let (landing, composite, picture, mask) = unsafe { (&*landing, &*composite, &*picture, mask.as_ref()) };
        let mask = mask.map(MaskPlane::mask);
        let laid = Laid { opacity, mode, mask: mask.as_ref() };
        let boxed = picture.boxed()?;
        let source = Source::Picture { picture: &boxed, at: (left, top), within };
        let mut encoding = Encoding::new(engine);
        let out = landing.made_on(&mut encoding, engine, (composite, writing.pages()), &source, &asked, &laid)?;
        let put = writing.put_from_on(&mut encoding, engine, &out, 0..asked.len());
        encoding.submit();
        put
    };
    // SAFETY: what `put` holds is let go of on the engine's thread, after
    // it; `told` is one any thread may call (the function's contract).
    let given = unsafe { pool.lands_unwaited(engine, (Cel(cel), count), (told, number), put) };
    // SAFETY: see the function's contract.
    unsafe { reported_on_their_way(given, places, changes, inks) }
}

/// What a finish is told by: its landing finished, or nothing.
type Then = Box<dyn FnOnce(Option<Finished>) + Send>;

/// The body a verb with no wait for its caller hands the engine's thread:
/// `work` run there on `pages` — a pool's as they stand now, where the
/// cel's tiles lay as it was asked, whatever a store or a fold makes of the
/// pool meanwhile; none for a verb of no pool's, a flood's or a plug-in's
/// run's —, and what it is told `answer`ed on the thread of the
/// engine's that tells it — put where its caller reads it, saying whether
/// there is one —, then `told` called with `number` and that.
///
/// 🚨ONE BODY (rule of three, 공통 2026-11-24, card
/// the-ui-isolate-still-waits-for-the-gpu-in-places W3 — 관제: 「합칠 때
/// 두 기존 문도 그 한 문으로 옮겨 사본을 남기지 말 것」): a finish's
/// (`gpu_engine_stamp_finish_unwaited`), a lift's
/// (`gpu_engine_cel_pixels_lift_picture_unwaited`) and an ink scan's
/// (`gpu_engine_ink_run_unwaited`) each spelled it — the third came.
///
/// ⛔Not a body that failed, whatever it made: its caller's next done
/// would fail by it (`Engine::posted`) — a screen's frame, for a cut
/// ahead that landed nothing. `told` says it.
///
/// # Safety
/// What `work` and `answer` hold is alive, and in no other thread's
/// hands, till each has run; `told` is one any thread may call.
pub(crate) unsafe fn told_body<Made, Work, Answer>(
    engine: &Engine,
    pages: &[wgpu::Buffer],
    (told, number): (Listener, u64),
    work: Work,
    answer: Answer,
) -> impl FnOnce() -> Option<()> + Send + 'static + use<Made, Work, Answer>
where
    Made: 'static,
    Work: FnOnce(&Engine, &[wgpu::Buffer], Box<dyn FnOnce(Option<Made>) + Send>) + 'static,
    Answer: FnOnce(&Engine, Option<Made>) -> bool + 'static,
{
    let told = told.now();
    let handed = Sent((engine.clone(), pages.to_vec(), work, answer));
    move || {
        let (engine, pages, work, answer) = handed.taken();
        let (hands, answer) = (engine.clone(), Sent(answer));
        let then = move |made: Option<Made>| told.tell(number, answer.taken()(&hands, made));
        work(&engine, &pages, Box::new(then));
        Some(())
    }
}

/// What puts a finish where its caller reads it ([`told_body`]): handed
/// out by the engine to `out`, or null where there is none.
///
/// # Safety
/// `out` is live till the answer is given.
unsafe fn handed_to(out: *mut *mut Finished) -> impl FnOnce(&Engine, Option<Finished>) -> bool {
    move |engine, finished| {
        let finished = finished.map(|finished| engine.hands(finished));
        // SAFETY: see the function's contract.
        unsafe { *out = finished.unwrap_or(std::ptr::null_mut()) };
        finished.is_some()
    }
}

/// [`gpu_engine_stamp_land`] as far as it asks the GPU, with no wait for
/// its caller and no slot taken: `picture` laid on the `count` tiles asked
/// over the cel's as `pool` holds them now, and what each result is beside
/// the tile under it asked on the engine's thread, which waits for none of
/// it either (`StampLanding::finished_then`). `told` is called with
/// `number` from a thread of the engine's once the GPU has said, `out`
/// written first: the landing finished — its caller's to land
/// ([`gpu_engine_finished_land_unwaited`]) and to free — or null, and
/// `told` false, where it failed or no tile was asked.
///
/// 🚨WHY UNWAITED (card opening-a-transform-box-holds-the-ui-over-half-a-
/// second, 2026-11-20): a box at rest cuts the cels it frames ahead of the
/// press, a cel a turn of the UI's thread — and each turn stood for the
/// GPU: the lift's word, the hole's compare and the float's, 🔬4 to 18 ms
/// a turn and 31 to 63 with the GPU's queue full (공통, S5_BA cut 352,
/// 메인 PC 테스트 VM). A cut ahead waits for nothing: it is told.
///
/// # Safety
/// As [`gpu_engine_stamp_land`]'s, `landing`, `composite`, `picture` and
/// `mask` let go of after this; `out` is live till `told` is called, and
/// `told` is one any thread may call.
#[unsafe(no_mangle)]
#[allow(clippy::too_many_arguments)]
pub unsafe extern "C" fn gpu_engine_stamp_finish_unwaited(
    landing: *const StampLanding,
    engine: *const Engine,
    composite: *const Composite,
    pool: *const Pool,
    picture: *const StampPicture,
    left: i32,
    top: i32,
    within: *const i32,
    asks: *const i32,
    under: *const u32,
    count: usize,
    opacity: u32,
    mode: u32,
    mask: *const MaskPlane,
    out: *mut *mut Finished,
    told: Listener,
    number: u64,
) {
    // SAFETY: see the function's contract.
    let (engine, pool, within) = unsafe { (&*engine, &*pool, *within.cast::<[i32; 4]>()) };
    // SAFETY: see the function's contract.
    let asked = unsafe { asked_of(asks, under, count, pool) };
    let finish = move |engine: &Engine, pages: &[wgpu::Buffer], then: Then| {
        // SAFETY: each is let go of on this thread, after this (the
        // function's contract).
        let (landing, composite, picture, mask) = unsafe { (&*landing, &*composite, &*picture, mask.as_ref()) };
        let mask = mask.map(MaskPlane::mask);
        let laid = Laid { opacity, mode, mask: mask.as_ref() };
        let Some(boxed) = picture.boxed() else {
            return then(None);
        };
        let source = Source::Picture { picture: &boxed, at: (left, top), within };
        landing.finished_then(engine, (composite, pages), &source, &asked, &laid, then);
    };
    // SAFETY: what `finish` holds is let go of on the engine's thread,
    // after it; `out` and `told` are the function's contract.
    engine.posted(unsafe { told_body(engine, pool.pages(), (told, number), finish, handed_to(out)) });
}

/// [`gpu_engine_stamp_finish_unwaited`] of `coverage` under `paint`, as
/// [`gpu_engine_stamp_land_mask`] lays one: a selection's erase, its own
/// mask laid by the eraser. False where the paint is none the host knows
/// (the last error says): nothing is handed over, and `told` is not
/// called.
///
/// # Safety
/// As [`gpu_engine_stamp_land_mask`]'s, `landing`, `composite`, `coverage`
/// and `mask` let go of after this; `out` is live till `told` is called,
/// and `told` is one any thread may call.
#[unsafe(no_mangle)]
#[allow(clippy::too_many_arguments)]
pub unsafe extern "C" fn gpu_engine_stamp_finish_mask_unwaited(
    landing: *const StampLanding,
    engine: *const Engine,
    composite: *const Composite,
    pool: *const Pool,
    coverage: *const MaskPlane,
    paint: *const f64,
    whole: bool,
    asks: *const i32,
    under: *const u32,
    count: usize,
    opacity: u32,
    mode: u32,
    mask: *const MaskPlane,
    out: *mut *mut Finished,
    told: Listener,
    number: u64,
) -> bool {
    // SAFETY: see the function's contract.
    let (engine, pool) = unsafe { (&*engine, &*pool) };
    // SAFETY: see the function's contract.
    let Some(painted) = (unsafe { PaintOf::read(paint) }) else {
        return false;
    };
    // SAFETY: see the function's contract.
    let asked = unsafe { asked_of(asks, under, count, pool) };
    let finish = move |engine: &Engine, pages: &[wgpu::Buffer], then: Then| {
        // SAFETY: each is let go of on this thread, after this (the
        // function's contract).
        let (landing, composite, coverage, mask) = unsafe { (&*landing, &*composite, &*coverage, mask.as_ref()) };
        let coverage = coverage.mask();
        let mask = mask.map(MaskPlane::mask);
        let laid = Laid { opacity, mode, mask: mask.as_ref() };
        let paint = painted.paint();
        let source = Source::Mask { mask: &coverage, paint: &paint, whole };
        landing.finished_then(engine, (composite, pages), &source, &asked, &laid, then);
    };
    // SAFETY: what `finish` holds is let go of on the engine's thread,
    // after it; `out` and `told` are the function's contract.
    engine.posted(unsafe { told_body(engine, pool.pages(), (told, number), finish, handed_to(out)) });
    true
}

/// Writes what each tile of `finished` is to `changes` — a byte each, in
/// the order they were asked ([`byte_of`]) — and returns how many.
///
/// # Safety
/// `finished` is live, and `changes` holds as many as were asked; a null
/// `changes` holds none, which a caller that only counts hands.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_finished_changes(finished: *const Finished, changes: *mut u8) -> usize {
    // SAFETY: see the function's contract.
    let said = unsafe { &*finished }.changes();
    if !changes.is_null() {
        for (at, &change) in said.iter().enumerate() {
            // SAFETY: see the function's contract.
            unsafe { *changes.add(at) = byte_of(change) };
        }
    }
    said.len()
}

/// Writes the box each tile of `finished`'s ink fills to `inks` — four
/// words each, its left, top, right and bottom ([`InkBox::words`]: four 0s
/// where it holds none), in the order they were asked — and returns how
/// many tiles.
///
/// 🗣️유저 2026-11-24 (card the-ui-isolate-still-waits-for-the-gpu-in-places-
/// Q1 「A 를 커널 안에서 — 비교 커널이 상자도 같이 쓴다」): the box a stroke's
/// tile frames is told with what it is, so the move tool's box asks no scan.
///
/// # Safety
/// `finished` is live, and `inks` holds four words for each tile asked.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_finished_inks(finished: *const Finished, inks: *mut i32) -> usize {
    // SAFETY: see the function's contract.
    let said = unsafe { &*finished }.inks();
    // SAFETY: see the function's contract.
    let out = unsafe { std::slice::from_raw_parts_mut(inks, said.len() * 4) };
    for (&ink, words) in said.iter().zip(out.chunks_exact_mut(4)) {
        words.copy_from_slice(&InkBox::words(ink));
    }
    said.len()
}

/// Gives each inked tile of `finished` from its `first` on — the inked
/// alone take a slot, as a landing compared gives one to no other
/// (`landing::placed`) — a fresh slot of `cel`, writes each one's place to
/// `places`, and hands their putting there to the engine's thread, its
/// caller waiting for none of it ([`Pool::lands_unwaited`], which says how
/// `told` is called with `number`). Returns how many it gave a slot, the
/// first of them: all, or fewer where the pool is full at the next — the
/// rest landed by a call from where this one ended.
///
/// # Safety
/// Every pointer is live, on `engine`, and the pool its caller's alone;
/// `places` holds as many as `finished` has inked past `first`, and `told`
/// is one any thread may call.
#[unsafe(no_mangle)]
#[allow(clippy::too_many_arguments)]
pub unsafe extern "C" fn gpu_engine_finished_land_unwaited(
    finished: *const Finished,
    engine: *const Engine,
    pool: *mut Pool,
    cel: u32,
    first: usize,
    places: *mut u32,
    told: Listener,
    number: u64,
) -> usize {
    // SAFETY: see the function's contract.
    let (finished, engine, pool) = unsafe { (&*finished, &*engine, &mut *pool) };
    let inked: Vec<usize> = finished.inked().skip(first).collect();
    let (out, count) = (finished.out().clone(), inked.len());
    let put = move |engine: &Engine, writing: &Writing| writing.put_from(engine, &out, inked);
    // SAFETY: `put` holds what is its own; `told` is one any thread may
    // call (the function's contract).
    let given = unsafe { pool.lands_unwaited(engine, (Cel(cel), count), (told, number), put) };
    for (at, place) in given.iter().enumerate() {
        // SAFETY: see the function's contract.
        unsafe { *places.add(at) = place.word() };
    }
    given.len()
}

/// # Safety
/// `finished` came from a finish told ([`gpu_engine_stamp_finish_unwaited`],
/// [`gpu_engine_stamp_finish_mask_unwaited`]).
///
/// 🚨WAITS FOR NOTHING, THOUGH NO FINALIZER CALLS IT (2026-11-20): the
/// turn that is told frees it right behind the put it handed over
/// ([`gpu_engine_finished_land_unwaited`]), and waiting here would stand
/// that turn behind the put and every body ahead of it — the wait this
/// road is there to take off the caller's thread. It counts nothing, and
/// the put holds the tiles made as its own. The app's scan names it
/// (test/architecture/a_free_the_gc_calls_waits_for_nothing_test.dart).
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_finished_free(finished: *mut Finished) {
    // SAFETY: see the function's contract.
    unsafe { let_go_unwaited(finished) };
}

/// What a mask is laid under, as the app hands it: a run of numbers whose
/// first is its tag, which says how many follow and what each is.
/// [`COLOUR`]: one, the colour — a pixel's word, red in its low byte, its
/// alpha unread. [`GRADIENT`]: seven — its shape ([`LINE`] or [`CIRCLE`]),
/// `from`'s x and y, `to`'s x and y (canvas pixels), and its start's and
/// its end's colours, a straight pixel's word each ([`Gradient`]).
enum PaintOf {
    Colour([u8; 3]),
    Gradient(Gradient),
}

/// [`PaintOf`]'s tags.
const COLOUR: f64 = 0.0;
const GRADIENT: f64 = 1.0;
/// A gradient's shapes.
const LINE: f64 = 0.0;
const CIRCLE: f64 = 1.0;

impl PaintOf {
    /// The paint at `paint`, or none where its tag or a number is none the
    /// host knows (the last error says which).
    ///
    /// # Safety
    /// `paint` holds its tag and the numbers that tag reads.
    unsafe fn read(paint: *const f64) -> Option<Self> {
        // SAFETY: see the function's contract — a tag first.
        let tag = unsafe { *paint };
        let word = |x: f64| {
            let whole = x.fract() == 0.0 && (0.0..=f64::from(u32::MAX)).contains(&x);
            if whole { Some((x as u32).to_le_bytes()) } else { fail(format!("{x} is no pixel's word")) }
        };
        if tag == COLOUR {
            // SAFETY: see the function's contract — the colour after its tag.
            let [red, green, blue, _] = word(unsafe { *paint.add(1) })?;
            return Some(PaintOf::Colour([red, green, blue]));
        }
        if tag != GRADIENT {
            return fail(format!("a paint tagged {tag}, none the host knows"));
        }
        // SAFETY: see the function's contract — a gradient's seven after its tag.
        let [shape, from_x, from_y, to_x, to_y, start, end] = unsafe { *paint.add(1).cast::<[f64; 7]>() };
        let shape = if shape == LINE {
            GradientShape::Line
        } else if shape == CIRCLE {
            GradientShape::Circle
        } else {
            return fail(format!("a gradient of shape {shape}, none the host knows"));
        };
        Some(PaintOf::Gradient(Gradient {
            shape,
            from: (from_x, from_y),
            to: (to_x, to_y),
            start: word(start)?,
            end: word(end)?,
        }))
    }

    fn paint(&self) -> Paint<'_> {
        match self {
            PaintOf::Colour(colour) => Paint::Colour(*colour),
            PaintOf::Gradient(gradient) => Paint::Gradient(gradient),
        }
    }
}

/// Lays `coverage` under `paint` ([`PaintOf`]) on the `count` tiles asked
/// as [`gpu_engine_stroke_land`] says, compared: a pixel it covers at all
/// wholly where `whole`, else its byte for an alpha, at `opacity` in
/// `mode`, under `mask` if not null — null where the paint is none the
/// host knows (the last error says). A fill's pieces in their colour or
/// under their gradient (the app's `FillRange`), and a selection's erase
/// (`selectionEraseDab`): the selection's own mask, laid by the eraser,
/// its colour never read. Returns as it does.
///
/// 🗣️브러시/렌더링 2026-11-15 08:30 (a-gradient-fill-preview-paints-its-
/// range-on-the-cpu-every-frame): ONE entry, the paint one argument that
/// mirrors [`Paint`] — its tag says which numbers follow. ⛔No sibling
/// entry (the mask, the asks and the report a second time) and no
/// gradient's places held empty under a colour.
///
/// # Safety
/// As [`gpu_engine_stroke_land`]'s, `coverage` live on `engine`; `paint`
/// holds its tag and the numbers that tag reads.
#[unsafe(no_mangle)]
#[allow(clippy::too_many_arguments)]
pub unsafe extern "C" fn gpu_engine_stamp_land_mask(
    landing: *const StampLanding,
    engine: *const Engine,
    composite: *const Composite,
    pool: *mut Pool,
    cel: u32,
    coverage: *const MaskPlane,
    paint: *const f64,
    whole: bool,
    asks: *const i32,
    under: *const u32,
    count: usize,
    opacity: u32,
    mode: u32,
    mask: *const MaskPlane,
    places: *mut u32,
    changes: *mut u8,
    inks: *mut i32,
) -> isize {
    // SAFETY: see the function's contract.
    let (landing, engine, composite, pool, coverage) =
        unsafe { (&*landing, &*engine, &*composite, &mut *pool, &*coverage) };
    // SAFETY: see the function's contract.
    let Some(painted) = (unsafe { PaintOf::read(paint) }) else {
        return -1;
    };
    engine.on_thread(|| {
        let coverage = coverage.mask();
        // SAFETY: see the function's contract.
        let asked = unsafe { asked_of(asks, under, count, &*pool) };
        // SAFETY: see the function's contract.
        let mask = unsafe { mask.as_ref() }.map(MaskPlane::mask);
        let laid = Laid { opacity, mode, mask: mask.as_ref() };
        let paint = painted.paint();
        let source = Source::Mask { mask: &coverage, paint: &paint, whole };
        let landed = landing.land(engine, (composite, pool, Cel(cel)), &source, &asked, &laid);
        // SAFETY: see the function's contract.
        unsafe { reported(landed, places, changes, inks) }
    })
}
