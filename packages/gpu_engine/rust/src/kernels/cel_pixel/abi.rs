//! The cel pixel kernels' C ABI. The verbs' (flip lane ⓒ): the app states
//! one over tiles named as a plan's tile set is, reads what it took the
//! pixels from, and has its tiles put in fresh slots. The lift's: what a
//! selection takes off the same tiles, kept on the GPU as a stamp's picture.
//!
//! The ink scan's (connection round 2, 잉크 상자 ㉢): the app hands
//! the tiles of a cel that owe a box — on the pool, named as a plan's tile
//! set is ([`Named::from_words`]) — and takes each walked tile's box,
//! as it takes C's `qa_alpha_bounds_tiles` answer today.
//!
//! The scan is no step of a plan: it reads the pool's pages and nothing
//! the executor composites, so a plan's shape (keys, chains, the mask) is
//! nothing to it.

#[cfg(test)]
mod tests;
#[cfg(test)]
mod told_tests;

use std::sync::Arc;

use crate::device::{Engine, let_go, let_go_unwaited};
use crate::fail;
use crate::kernels::composite::abi::MaskPlane;
use crate::kernels::composite::{Named, TileSet};
use crate::kernels::dab::abi::{StampPicture, kept, kept_unlaid, picture_bytes, reported, told_body};
use crate::kernels::effects::KeyRun;
use crate::kernels::mask::Mask;
use crate::kernels::pool::{Cel, Pool};
use crate::told::Listener;

use super::ink::{Ink, InkBox, TileInk};
use super::lift::Lift;
use super::{CelPixels, Channel, Held, Incoming, Passed, Selector, Told, Verb, run_then};

/// The words a walked tile's answer takes: its column and row, then its
/// box's left, top, right and bottom — tile-local, the far two past the
/// last column and row with ink (the app's `TileInkBounds`). A tile with
/// no ink is a box of four 0s, which is empty as the app reads one
/// (`rightExclusive <= left`); a box with ink always ends past its start.
pub(crate) const TILE_INK_WORDS: usize = 6;

/// A verb as the app states it (`GpuCelPixels.run`), field by field: its
/// channel; 2치화's cut; whether it keeps what its selector names; the
/// selector's tables, 256 words each, null for none; what the pixels taking
/// part take, `length` bytes — the value, or, where `undo` is not 0, the
/// recipe of `count` pixels `step` apart; or, where `lengths` is not
/// null too, its `runs` runs: each one's channel bytes one after another
/// in `incoming`, and how many pixels each covers in `lengths`.
#[repr(C)]
pub struct VerbSpec {
    bytes: u32,
    base: u32,
    stride: u32,
    takes_empty: u32,
    threshold: u32,
    keeps_matches: u32,
    red: *const u32,
    green: *const u32,
    blue: *const u32,
    incoming: *const u8,
    length: usize,
    step: u32,
    undo: u32,
    count: u64,
    lengths: *const u32,
    runs: usize,
}

/// The verb `spec` states.
///
/// # Safety
/// `spec`'s tables are null or hold 256 words each, its `incoming`
/// holds `length` bytes — a null one none —, and its `lengths`, where
/// not null, `runs` words.
unsafe fn verb_of(spec: &VerbSpec) -> Verb<'_> {
    let table = |words: *const u32| {
        // SAFETY: see the function's contract.
        unsafe { &*words.cast::<[u32; 256]>() }
    };
    let selector = (!spec.red.is_null()).then(|| Selector {
        // The verb reads what a key names: its restores and maps say what a
        // key does to the alpha of a row it runs on.
        key: KeyRun {
            red: table(spec.red),
            green: table(spec.green),
            blue: table(spec.blue),
            restores: 0,
            maps: &[],
        },
        keeps_matches: spec.keeps_matches != 0,
    });
    let bytes = match spec.incoming.is_null() {
        true => &[][..],
        // SAFETY: see the function's contract.
        false => unsafe { std::slice::from_raw_parts(spec.incoming, spec.length) },
    };
    Verb {
        channel: Channel {
            bytes: spec.bytes,
            base: spec.base,
            stride: spec.stride,
            takes_empty: spec.takes_empty != 0,
        },
        selector,
        threshold: spec.threshold,
        incoming: match (spec.undo != 0, spec.lengths.is_null()) {
            (false, _) => Incoming::Value(bytes),
            (true, true) => Incoming::Recipe { bytes, step: spec.step, count: spec.count },
            // SAFETY: see the function's contract.
            (true, false) => Incoming::Runs {
                values: bytes,
                lengths: unsafe { std::slice::from_raw_parts(spec.lengths, spec.runs) },
            },
        },
    }
}

/// The verbs' pass and the lift, compiled together: what the app compiles
/// once, off its isolate.
pub struct CelKernels {
    /// Shared with a pass on its way ([`HeldRun`]): the app may free the
    /// kernels before it is told.
    verbs: Arc<CelPixels>,
    lift: Lift,
}

/// The cel's kernels, compiled. Null on failure; see the last error.
///
/// # Safety
/// `engine` is live; the kernels are freed before it.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_cel_pixels_new(engine: *const Engine) -> *mut CelKernels {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    engine.on_thread(|| {
        CelPixels::new(engine)
            .zip(Lift::new(engine))
            .map_or(std::ptr::null_mut(), |(verbs, lift)| engine.hands(CelKernels { verbs: Arc::new(verbs), lift }))
    })
}

/// # Safety
/// `kernels` came from `gpu_engine_cel_pixels_new`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_cel_pixels_free(kernels: *mut CelKernels) {
    // SAFETY: see the function's contract.
    unsafe { let_go(kernels) };
}

/// What `mask` takes off the cel of `columns` × `rows` tiles whose top-left
/// is column `x0`, row `y0` — named as `gpu_engine_cel_pixels_run`'s are —
/// kept where the kernel wrote it: a stamp's picture of its box at `out`,
/// straight RGBA8, a pixel it covers at all whole where `whole`, its bytes
/// never read back. `Lift::run`. Waits for the GPU to say whether it took
/// any: 1 where it did, 0 where it took nothing (`out` as it was), -1 on
/// failure — see the last error.
///
/// ↩️The box was read back into the app's bytes, and handed up again as
/// the float's picture, at every lift — 🔬with the UI thread's GC the big
/// buffers fed, a share of the 359–422 ms of the transform box's first
/// press (S5_BA cut 352 · 62 rows × 36 frames, main PC, board
/// `lifting-a-cel-goes-gpu-cpu-gpu-and-zero-fills`). 🔬Kept on the
/// engine, that press went 353 → 298 ms on a Surface Pro 11 (medians of
/// five, the same 62 rows); 28 → 26 ms with six rows.
///
/// # Safety
/// Every pointer is live, the pool, the mask and the kernels made on
/// `engine`; `tiles` holds `columns × rows` words.
#[unsafe(no_mangle)]
#[allow(clippy::too_many_arguments)]
pub unsafe extern "C" fn gpu_engine_cel_pixels_lift_picture(
    kernels: *const CelKernels,
    engine: *const Engine,
    pool: *const Pool,
    x0: i32,
    y0: i32,
    columns: u32,
    rows: u32,
    tiles: *const u32,
    mask: *const MaskPlane,
    whole: bool,
    out: *mut *mut StampPicture,
) -> i32 {
    // SAFETY: see the function's contract.
    let (kernels, engine, pool, mask) = unsafe { (&*kernels, &*engine, &*pool, (*mask).mask()) };
    engine.on_thread(|| {
        // SAFETY: see the function's contract.
        let cel = unsafe { cel_of(pool, (x0, y0, columns, rows), tiles) };
        let Some(lifted) = kernels.lift.run(engine, pool.pages(), &cel, &mask, whole) else {
            return -1;
        };
        if !lifted.anything {
            return 0;
        }
        let picture = kept(engine, Some(lifted.rgba), (mask.size.width, mask.size.height));
        if picture.is_null() {
            return -1;
        }
        // SAFETY: see the function's contract.
        unsafe { *out = picture };
        1
    })
}

/// [`gpu_engine_cel_pixels_lift_picture`] with no wait for its caller: the
/// cel's tiles read where `pool` holds them now, the lift handed to the
/// engine's thread — which waits for no GPU either (`Lift::lifted_then`) —
/// and its picture written to `out` here, at once, its caller's to free:
/// the pixels the lift takes, laid by its body before any body handed the
/// engine after this one reads them — all clear where it takes nothing.
/// `told` is called with `number` from a thread of the engine's once the
/// GPU has said whether it took any, `took` written first: true where the
/// lift ran — `took` whether it took any —, false where it failed, and the
/// picture fails what reads it ([`StampPicture`]).
///
/// 🚨WHY UNWAITED: `gpu_engine_stamp_finish_unwaited` has it — a box at
/// rest cuts its cels ahead of the press, and waits for nothing.
///
/// 🗣️the-first-stretch-of-a-box-waits-for-the-lift-to-answer (브러시/렌더링
/// 2026-11-25 · 캔버스 베이스 11-26): AND THE PICTURE GOES WITH IT. ↩️It went
/// with `told`, after the GPU's word — and the first step of the box that
/// warped it, asked before then, lifted the cel again and waited for that
/// word on the UI's thread (🔬S5_BA cut 352 · 62 rows, the box's first read
/// 914–923 ms, 11-26 01:13).
///
/// # Safety
/// As [`gpu_engine_cel_pixels_lift_picture`]'s, `kernels` and `mask` let
/// go of after this; `took` is live till `told` is called, and `told` is
/// one any thread may call.
#[unsafe(no_mangle)]
#[allow(clippy::too_many_arguments)]
pub unsafe extern "C" fn gpu_engine_cel_pixels_lift_picture_unwaited(
    kernels: *const CelKernels,
    engine: *const Engine,
    pool: *const Pool,
    x0: i32,
    y0: i32,
    columns: u32,
    rows: u32,
    tiles: *const u32,
    mask: *const MaskPlane,
    whole: bool,
    out: *mut *mut StampPicture,
    took: *mut bool,
    told: Listener,
    number: u64,
) {
    // SAFETY: see the function's contract.
    let (engine, pool, size) = unsafe { (&*engine, &*pool, (*mask).mask().size) };
    // SAFETY: see the function's contract.
    let cel = unsafe { cel_of(pool, (x0, y0, columns, rows), tiles) };
    let bytes = picture_bytes((size.width, size.height));
    let (picture, slot) = kept_unlaid(engine, (size.width, size.height), bytes);
    let lift = move |engine: &Engine, pages: &[wgpu::Buffer], then: Box<dyn FnOnce(Option<bool>) + Send>| {
        // SAFETY: each is let go of on this thread, after this (the
        // function's contract).
        let (kernels, mask) = unsafe { (&*kernels, (*mask).mask()) };
        let laid = |pixels: Option<wgpu::Buffer>| {
            // 🗣️브러시/렌더링 2026-11-26 ③: the picture is counted as the
            // bytes of its box where it is handed out — so the buffer laid
            // holds just those, or the census goes astray by the padding.
            debug_assert!(
                pixels.as_ref().is_none_or(|pixels| pixels.size() == bytes),
                "the lift laid a buffer of other bytes than its picture is counted at",
            );
            let _ = slot.set(pixels.ok_or_else(|| "the lift that was to make this picture failed".to_owned()));
        };
        kernels.lift.lifted_then(engine, pages, &cel, &mask, whole, laid, then);
    };
    let answer = move |_: &Engine, anything: Option<bool>| {
        // SAFETY: live till `told` is called (the function's contract).
        unsafe { *took = anything == Some(true) };
        anything.is_some()
    };
    // SAFETY: see the function's contract.
    unsafe { *out = picture };
    // SAFETY: what `lift` holds is let go of on the engine's thread, after
    // it; `took` and `told` are the function's contract.
    engine.posted(unsafe { told_body(engine, pool.pages(), (told, number), lift, answer) });
}

/// Runs the verb `spec` states over the cel of `columns` × `rows` tiles
/// whose top-left is column `x0`, row `y0` — `tiles` row by row, each
/// `page << 16 | slot` of `pool`, or `u32::MAX` for a tile not walked —,
/// under `mask` if not null: `CelPixels::run`. Waits for the GPU.
///
/// What it left, to be freed; null on failure — see the last error.
///
/// # Safety
/// Every pointer but `mask` is live, the pool and the pass were made on
/// `engine`; `tiles` holds `columns × rows` words, and `spec` is as
/// [`verb_of`] says.
#[unsafe(no_mangle)]
#[allow(clippy::too_many_arguments)]
pub unsafe extern "C" fn gpu_engine_cel_pixels_run(
    kernels: *const CelKernels,
    engine: *const Engine,
    pool: *const Pool,
    x0: i32,
    y0: i32,
    columns: u32,
    rows: u32,
    tiles: *const u32,
    mask: *const MaskPlane,
    spec: *const VerbSpec,
) -> *mut Passed {
    // SAFETY: see the function's contract.
    let (kernels, engine, pool, spec) = unsafe { (&*kernels, &*engine, &*pool, &*spec) };
    engine.on_thread(|| {
        // SAFETY: see the function's contract.
        let cel = unsafe { cel_of(pool, (x0, y0, columns, rows), tiles) };
        // SAFETY: see the function's contract.
        let mask = unsafe { mask.as_ref() }.map(MaskPlane::mask);
        // SAFETY: see the function's contract.
        let verb = unsafe { verb_of(spec) };
        kernels
            .verbs
            .run(engine, pool.pages(), &cel, mask.as_ref(), &verb)
            .map_or(std::ptr::null_mut(), |passed| engine.hands(passed))
    })
}

/// [`gpu_engine_cel_pixels_run`] with no wait for its caller, nor for the
/// GPU on the engine's thread (`super::run_then`): the cel's tiles read
/// where `pool` holds them now, and `told` called with `number` from a
/// thread of the engine's once the GPU has said, `out` written first —
/// what the pass left, its caller's to free, or null, and `told` false,
/// where it failed.
///
/// 🚨WHY UNWAITED (card the-ui-isolate-still-waits-for-the-gpu-in-places
/// W3, 2026-11-25): 색 편집's work ahead ran a cel's pass a turn of the
/// UI's thread, and each stood for the GPU twice — for the counts, and for
/// the runs. Told, the turn waits for none of it.
///
/// # Safety
/// As [`gpu_engine_cel_pixels_run`]'s, and `spec` — what its tables and
/// incoming bytes point at with it — lives till `told` is called, not only
/// through this call: the pass reads it on the engine's thread at each of
/// its steps. The kernels and the mask it holds its own of, and may be
/// freed after this. `out` is live till `told` is called, and `told` is
/// one any thread may call.
#[unsafe(no_mangle)]
#[allow(clippy::too_many_arguments)]
pub unsafe extern "C" fn gpu_engine_cel_pixels_run_unwaited(
    kernels: *const CelKernels,
    engine: *const Engine,
    pool: *const Pool,
    x0: i32,
    y0: i32,
    columns: u32,
    rows: u32,
    tiles: *const u32,
    mask: *const MaskPlane,
    spec: *const VerbSpec,
    out: *mut *mut Passed,
    told: Listener,
    number: u64,
) {
    // SAFETY: see the function's contract.
    let (kernels, engine, pool, mask) = unsafe { (&*kernels, &*engine, &*pool, mask.as_ref().cloned()) };
    // SAFETY: see the function's contract.
    let cel = unsafe { cel_of(pool, (x0, y0, columns, rows), tiles) };
    let held = HeldRun { pass: Arc::clone(&kernels.verbs), mask, spec };
    let run = move |engine: &Engine, pages: &[wgpu::Buffer], then: Told| {
        // SAFETY: what it holds lives till `then` is told (the function's
        // contract).
        unsafe { run_then(engine, pages, &cel, held, then) };
    };
    let answer = move |engine: &Engine, passed: Option<Passed>| {
        let passed = passed.map(|passed| engine.hands(passed));
        // SAFETY: live till `told` is called (the function's contract).
        unsafe { *out = passed.unwrap_or(std::ptr::null_mut()) };
        passed.is_some()
    };
    // SAFETY: what `run` holds lives till `told` is called; `out` and
    // `told` are the function's contract.
    engine.posted(unsafe { told_body(engine, pool.pages(), (told, number), run, answer) });
}

/// What a pass with no wait for its caller holds till it is told
/// ([`gpu_engine_cel_pixels_run_unwaited`]): its own of the kernels and of
/// the mask's plane, and the app's verb.
struct HeldRun {
    pass: Arc<CelPixels>,
    mask: Option<MaskPlane>,
    spec: *const VerbSpec,
}

// SAFETY: the app hands what `spec` points at to the engine's thread, and
// touches none of it, till the pass is told
// (`gpu_engine_cel_pixels_run_unwaited`).
unsafe impl Send for HeldRun {}

impl Held for HeldRun {
    unsafe fn held(&self) -> (&CelPixels, Option<Mask<'_>>, Verb<'_>) {
        // SAFETY: see the trait's contract.
        (&self.pass, self.mask.as_ref().map(MaskPlane::mask), unsafe { verb_of(&*self.spec) })
    }
}

/// Lets `passed` go, the caller waiting for none of it, as
/// `gpu_engine_chain_read_free` lets go of what a step read: it is freed
/// once its tiles are landed, a cel at a time of a verb over many, and
/// counts nothing.
///
/// # Safety
/// `passed` came from `gpu_engine_cel_pixels_run`, and is let go of once.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_cel_passed_free(passed: *mut Passed) {
    // SAFETY: see the function's contract.
    unsafe { let_go_unwaited(passed) };
}

/// How many tiles the pass walked.
///
/// # Safety
/// `passed` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_cel_passed_walked(passed: *const Passed) -> usize {
    // SAFETY: see the function's contract.
    unsafe { &*passed }.tiles.len()
}

/// Writes each walked tile's column and row, in the walk's order.
///
/// # Safety
/// `passed` is live and `out` holds two words a walked tile.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_cel_passed_tiles(passed: *const Passed, out: *mut i32) {
    // SAFETY: see the function's contract.
    let tiles = &unsafe { &*passed }.tiles;
    for (at, &(column, row)) in tiles.iter().enumerate() {
        // SAFETY: see the function's contract.
        unsafe { out.add(2 * at).write(column) };
        // SAFETY: see the function's contract.
        unsafe { out.add(2 * at + 1).write(row) };
    }
}

/// How many runs of what the pixels held the pass kept, every tile's.
///
/// # Safety
/// `passed` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_cel_passed_run_count(passed: *const Passed) -> usize {
    // SAFETY: see the function's contract.
    unsafe { &*passed }.runs.iter().map(Vec::len).sum()
}

/// Writes every run — its value (the channel's byte i in bits 8i) and its
/// length —, in the walk's order.
///
/// # Safety
/// `passed` is live and `out` holds two words a run.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_cel_passed_runs(passed: *const Passed, out: *mut u32) {
    // SAFETY: see the function's contract.
    let runs = unsafe { &*passed }.runs.iter().flatten();
    for (at, &(value, length)) in runs.enumerate() {
        // SAFETY: see the function's contract.
        unsafe { out.add(2 * at).write(value) };
        // SAFETY: see the function's contract.
        unsafe { out.add(2 * at + 1).write(length) };
    }
}

/// Puts the `count` walked tiles from `first` on, each a pixel of took part
/// in, in a fresh slot of `cel`: `Passed::land`. Writes each one's `places`
/// and `changes` as `gpu_engine_stroke_land` does and returns how many
/// landed, the first of them; -1 on failure, see the last error.
///
/// # Safety
/// Every pointer is live, on `engine`; each of `places` and `changes` holds
/// `count`.
#[unsafe(no_mangle)]
#[allow(clippy::too_many_arguments)]
pub unsafe extern "C" fn gpu_engine_cel_passed_land(
    passed: *const Passed,
    engine: *const Engine,
    pool: *mut Pool,
    cel: u32,
    first: usize,
    count: usize,
    places: *mut u32,
    changes: *mut u8,
    inks: *mut i32,
) -> isize {
    // SAFETY: see the function's contract.
    let (passed, engine, pool) = unsafe { (&*passed, &*engine, &mut *pool) };
    engine.on_thread(|| {
        let landed = passed.land(engine, (pool, Cel(cel)), first..first + count);
        // SAFETY: see the function's contract.
        unsafe { reported(landed, places, changes, inks) }
    })
}

/// The scan, compiled. Null on failure; see the last error.
///
/// # Safety
/// `engine` is live; the scan is freed before it.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_ink_new(engine: *const Engine) -> *mut Ink {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    engine.on_thread(|| {
        Ink::new(engine).map_or(std::ptr::null_mut(), |ink| engine.hands(ink))
    })
}

/// # Safety
/// `ink` came from `gpu_engine_ink_new`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_ink_free(ink: *mut Ink) {
    // SAFETY: see the function's contract.
    unsafe { let_go(ink) };
}

/// Scans the cel of `columns` × `rows` tiles whose top-left is column `x0`,
/// row `y0` — `tiles` row by row, each `page << 16 | slot` of `pool`, or
/// `u32::MAX` for a tile it has none of — and puts each walked tile's
/// [`TILE_INK_WORDS`] into `out`, in the walk's order: row by row, the
/// tiles it has none of left out. Waits for the GPU.
///
/// Returns how many tiles it walked; -1 where `out`'s `capacity` words
/// hold fewer than a walked tile's words each, or the scan fails — see the
/// last error.
///
/// # Safety
/// Every pointer is live, the pool and the scan were made on `engine`;
/// `tiles` holds `columns × rows` words and `out` holds `capacity` — a
/// null `out` holds none, which a cel the walk finds no tile of needs.
#[unsafe(no_mangle)]
#[allow(clippy::too_many_arguments)]
pub unsafe extern "C" fn gpu_engine_ink_run(
    ink: *const Ink,
    engine: *const Engine,
    pool: *const Pool,
    x0: i32,
    y0: i32,
    columns: u32,
    rows: u32,
    tiles: *const u32,
    out: *mut i32,
    capacity: usize,
) -> isize {
    // SAFETY: see the function's contract.
    let (ink, engine, pool) = unsafe { (&*ink, &*engine, &*pool) };
    engine.on_thread(|| {
        // SAFETY: see the function's contract.
        let cel = unsafe { cel_of(pool, (x0, y0, columns, rows), tiles) };
        if !room_for(&cel, capacity) {
            return -1;
        }
        let Some(inks) = ink.run(engine, pool.pages(), &cel) else {
            return -1;
        };
        // SAFETY: `out` holds `capacity` words, which the walk's fit.
        unsafe { put_inks(&inks, out) }
    })
}

/// [`gpu_engine_ink_run`] with no wait for its caller: the cel's tiles
/// read where `pool` holds them now, the scan handed to the engine's
/// thread — which waits for no GPU either (`Ink::scanned_then`) — and
/// `told` called with `number` from a thread of the engine's once the GPU
/// has written the boxes, `out` and `walked` written first: how many tiles
/// it walked, or -1 — `told` false — where the scan failed or `out` holds
/// too few words.
///
/// 🗣️관제 2026-11-12 (the UI never waits for the GPU) — card
/// the-ui-isolate-still-waits-for-the-gpu-in-places.
///
/// # Safety
/// As [`gpu_engine_ink_run`]'s, `ink` let go of after this; `out` and
/// `walked` are live till `told` is called, and `told` is one any thread
/// may call.
#[unsafe(no_mangle)]
#[allow(clippy::too_many_arguments)]
pub unsafe extern "C" fn gpu_engine_ink_run_unwaited(
    ink: *const Ink,
    engine: *const Engine,
    pool: *const Pool,
    x0: i32,
    y0: i32,
    columns: u32,
    rows: u32,
    tiles: *const u32,
    out: *mut i32,
    capacity: usize,
    walked: *mut isize,
    told: Listener,
    number: u64,
) {
    // SAFETY: see the function's contract.
    let (engine, pool) = unsafe { (&*engine, &*pool) };
    // SAFETY: see the function's contract.
    let cel = unsafe { cel_of(pool, (x0, y0, columns, rows), tiles) };
    let scan = move |engine: &Engine, pages: &[wgpu::Buffer], then: Box<dyn FnOnce(Option<_>) + Send>| {
        if !room_for(&cel, capacity) {
            return then(None);
        }
        // SAFETY: let go of on this thread, after this (the contract).
        let ink = unsafe { &*ink };
        ink.scanned_then(engine, pages, &cel, then);
    };
    let answer = move |_: &Engine, inks: Option<Vec<TileInk>>| {
        // SAFETY: live till `told` is called, `out` holding `capacity`
        // words the walk's fit (the function's contract).
        let put = inks.map_or(-1, |inks| unsafe { put_inks(&inks, out) });
        // SAFETY: as above.
        unsafe { *walked = put };
        put >= 0
    };
    // SAFETY: what `scan` holds is let go of on the engine's thread, after
    // it; `out`, `walked` and `told` are the function's contract.
    engine.posted(unsafe { told_body(engine, pool.pages(), (told, number), scan, answer) });
}

/// Whether `capacity` words hold the [`TILE_INK_WORDS`] of each tile
/// `cel`'s walk takes — and the last error says why not where they do not.
fn room_for(cel: &TileSet, capacity: usize) -> bool {
    let walked = cel.tiles.iter().flatten().count();
    if walked * TILE_INK_WORDS <= capacity {
        return true;
    }
    fail::<()>(format!(
        "room for {capacity} words; the {walked} tiles walked put {}",
        walked * TILE_INK_WORDS
    ));
    false
}

/// Puts each of `inks`' [`TILE_INK_WORDS`] into `out`, in order: how many
/// it put.
///
/// # Safety
/// `out` holds as many words as `inks` take — none where it is null.
unsafe fn put_inks(inks: &[TileInk], out: *mut i32) -> isize {
    if inks.is_empty() {
        return 0;
    }
    // SAFETY: see the function's contract.
    let out = unsafe { std::slice::from_raw_parts_mut(out, inks.len() * TILE_INK_WORDS) };
    for (tile, words) in inks.iter().zip(out.chunks_exact_mut(TILE_INK_WORDS)) {
        let [left, top, right, bottom] = InkBox::words(tile.ink);
        words.copy_from_slice(&[tile.column, tile.row, left, top, right, bottom]);
    }
    inks.len() as isize
}

/// The cel as the app names it — `tiles` row by row, `columns` × `rows`
/// from column `x0`, row `y0` —, each tile where it lies on `pool`
/// ([`Named::lying`]). ⛔ONE: the lift, the verb and the ink scan each
/// spelled its reading.
///
/// # Safety
/// `tiles` holds `columns × rows` words.
unsafe fn cel_of(pool: &Pool, (x0, y0, columns, rows): (i32, i32, u32, u32), tiles: *const u32) -> TileSet {
    // SAFETY: see the function's contract.
    let words = unsafe { std::slice::from_raw_parts(tiles, columns as usize * rows as usize) };
    Named::from_words(x0, y0, columns, rows, words).lying(&pool.lying())
}
