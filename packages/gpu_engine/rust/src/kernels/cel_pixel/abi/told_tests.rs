//! 색 편집's pass asked with no wait ([`gpu_engine_cel_pixels_run_unwaited`],
//! card the-ui-isolate-still-waits-for-the-gpu-in-places W3) beside the
//! waited pass it is the unwaited road of ([`gpu_engine_cel_pixels_run`]),
//! through the C ABI — on a device of the test's own, whose thread a test
//! can make stand still.

use std::time::{Duration, Instant};

use super::*;
use crate::device::{gpu_engine_close, gpu_engine_open_first, gpu_engine_stand_still};
use crate::kernels::composite::abi::{gpu_engine_mask_free, gpu_engine_mask_new};
use crate::kernels::composite::{NO_TILE, TILE_TEXELS};
use crate::kernels::pool::folded_tests::{numbered, told, told_within};
use crate::kernels::pool::{gpu_engine_pool_cel, gpu_engine_pool_free, gpu_engine_pool_new, gpu_engine_pool_read};
use crate::testing::{DeviceTurn, a_device_of_its_own, last_error};

/// As long as a telling is waited for before its test fails.
const LONG: Duration = Duration::from_secs(120);

/// An engine of the test's own, under the tests' turn for one, and the
/// pool and kernels a pass runs with on it.
struct Own {
    engine: *mut Engine,
    pool: *mut Pool,
    cel: u32,
    kernels: *mut CelKernels,
    _turn: DeviceTurn,
}

fn open() -> Own {
    let turn = a_device_of_its_own();
    let engine = gpu_engine_open_first();
    assert!(!engine.is_null(), "{}", last_error());
    // SAFETY: the engine is live.
    unsafe {
        let pool = gpu_engine_pool_new(engine, u64::MAX, u64::MAX);
        let cel = gpu_engine_pool_cel(pool);
        let kernels = gpu_engine_cel_pixels_new(engine);
        assert!(!kernels.is_null(), "{}", last_error());
        Own { engine, pool, cel, kernels, _turn: turn }
    }
}

/// # Safety
/// `own` came from [`open`], and nothing names what it holds.
unsafe fn close(own: Own) {
    // SAFETY: see the function's contract.
    unsafe {
        gpu_engine_cel_pixels_free(own.kernels);
        gpu_engine_pool_free(own.pool);
        gpu_engine_close(own.engine);
    }
}

/// Tiles stored for the cel, each pixel of one its `rgba`, low byte red:
/// their words.
///
/// # Safety
/// `own` came from [`open`].
unsafe fn stored(own: &Own, colours: &[u32]) -> Vec<u32> {
    let tiles: Vec<Vec<u8>> = colours
        .iter()
        .map(|rgba| rgba.to_le_bytes().repeat(TILE_TEXELS as usize))
        .collect();
    let tiles: Vec<&[u8]> = tiles.iter().map(Vec::as_slice).collect();
    // SAFETY: see the function's contract.
    let (pool, engine) = unsafe { (&mut *own.pool, &*own.engine) };
    let at = pool.store(engine, Cel(own.cel), &tiles).expect("store");
    at.iter().map(|at| at.word()).collect()
}

/// 색 변환 to `value`: R, G and B of the pixels with ink.
fn recolour(value: &[u8; 3]) -> VerbSpec {
    VerbSpec {
        bytes: 3,
        base: 0,
        stride: 1,
        takes_empty: 0,
        threshold: 0,
        keeps_matches: 0,
        red: std::ptr::null(),
        green: std::ptr::null(),
        blue: std::ptr::null(),
        incoming: value.as_ptr(),
        length: 3,
        step: 0,
        undo: 0,
        count: 0,
        lengths: std::ptr::null(),
        runs: 0,
    }
}

/// The undo of a pass that took `count` pixels' R, G and B, `recipe` the
/// bytes they held, three a pixel.
fn restoring(recipe: &[u8], count: u64) -> VerbSpec {
    VerbSpec { incoming: recipe.as_ptr(), length: recipe.len(), step: 3, undo: 1, count, ..recolour(&[0; 3]) }
}

/// What `spec` left of the cel `words` name — one row from (0, 0) —
/// under `mask`, waited for: null where it failed.
///
/// # Safety
/// `own` came from [`open`]; `mask` is null or live on its engine.
unsafe fn waited(own: &Own, words: &[u32], mask: *const MaskPlane, spec: &VerbSpec) -> *mut Passed {
    let columns = words.len() as u32;
    // SAFETY: see the function's contract.
    unsafe { gpu_engine_cel_pixels_run(own.kernels, own.engine, own.pool, 0, 0, columns, 1, words.as_ptr(), mask, spec) }
}

/// [`waited`]'s asking with no wait, of `kernels`, told by `number`: where
/// what it left is written.
///
/// # Safety
/// As [`waited`]'s, `kernels` live on its engine, and `spec` lives till it
/// is told.
unsafe fn asked_of(
    own: &Own,
    kernels: *const CelKernels,
    words: &[u32],
    mask: *const MaskPlane,
    spec: &VerbSpec,
    number: u64,
) -> Box<*mut Passed> {
    let mut out = Box::new(std::ptr::NonNull::dangling().as_ptr());
    let columns = words.len() as u32;
    // SAFETY: see the function's contract; `out` is live till it is told.
    unsafe {
        gpu_engine_cel_pixels_run_unwaited(
            kernels,
            own.engine,
            own.pool,
            0,
            0,
            columns,
            1,
            words.as_ptr(),
            mask,
            spec,
            &mut *out,
            told,
            number,
        );
    }
    out
}

/// [`asked_of`] the kernels of `own`.
///
/// # Safety
/// As [`asked_of`]'s.
unsafe fn asked(own: &Own, words: &[u32], mask: *const MaskPlane, spec: &VerbSpec, number: u64) -> Box<*mut Passed> {
    // SAFETY: see the function's contract.
    unsafe { asked_of(own, own.kernels, words, mask, spec, number) }
}

/// What a pass said: the tiles it walked, their places, its runs, and the
/// first pixel of each walked tile as it landed.
#[derive(Debug, PartialEq)]
struct Said {
    tiles: Vec<i32>,
    runs: Vec<u32>,
    landed: Vec<[u8; 4]>,
}

/// What `passed` said, landed in fresh slots of the cel; freed after.
///
/// # Safety
/// `own` came from [`open`]; `passed` is live on its engine, and named
/// nowhere after.
unsafe fn said(own: &Own, passed: *mut Passed) -> Said {
    assert!(!passed.is_null(), "{}", last_error());
    // SAFETY: see the function's contract.
    unsafe {
        let walked = gpu_engine_cel_passed_walked(passed);
        let mut tiles = vec![7; walked * 2];
        gpu_engine_cel_passed_tiles(passed, tiles.as_mut_ptr());
        let mut runs = vec![7; gpu_engine_cel_passed_run_count(passed) * 2];
        gpu_engine_cel_passed_runs(passed, runs.as_mut_ptr());
        let (mut places, mut changes, mut inks) = (vec![7; walked], vec![7; walked], vec![0; walked * 4]);
        let returned = gpu_engine_cel_passed_land(
            passed,
            own.engine,
            own.pool,
            own.cel,
            0,
            walked,
            places.as_mut_ptr(),
            changes.as_mut_ptr(),
            inks.as_mut_ptr(),
        );
        assert_eq!(returned, walked as isize, "{}", last_error());
        let landed = places.iter().map(|&word| first_pixel(own, word)).collect();
        gpu_engine_cel_passed_free(passed);
        Said { tiles, runs, landed }
    }
}

/// The first pixel of the tile `word` names; none where it names none.
///
/// # Safety
/// `own` came from [`open`].
unsafe fn first_pixel(own: &Own, word: u32) -> [u8; 4] {
    if word == NO_TILE {
        return [0; 4];
    }
    let mut bytes = vec![0u8; TILE_TEXELS as usize * 4];
    // SAFETY: see the function's contract; `bytes` holds the tile.
    let read = unsafe { gpu_engine_pool_read(own.pool, own.engine, [word].as_ptr(), 1, bytes.as_mut_ptr()) };
    assert!(read, "{}", last_error());
    [bytes[0], bytes[1], bytes[2], bytes[3]]
}

/// What a pass asked with no wait leaves is what a waited one leaves:
/// going forward and undone, over every pixel and under a mask.
#[test]
fn a_colour_pass_asked_with_no_wait_leaves_what_a_waited_one_leaves() {
    // SAFETY: every pointer is let go of after its last use, and what is
    // asked is live till it is told.
    unsafe {
        let own = open();
        let words = stored(&own, &[0xff30_2010, 0x8040_5060]);
        let words = [words[0], NO_TILE, words[1]];
        let ink = [1, 2, 3];
        let forward = recolour(&ink);
        let mut recipe = Vec::new();
        for held in [[0x10, 0x20, 0x30], [0x60, 0x50, 0x40]] {
            recipe.extend(held.repeat(TILE_TEXELS as usize));
        }
        let back = restoring(&recipe, 2 * TILE_TEXELS);
        let covered = vec![255u8; 256 * 64];
        let mask = gpu_engine_mask_new(own.engine, covered.as_ptr(), 64, 32, 256, 64);
        assert!(!mask.is_null(), "{}", last_error());
        for (what, spec, mask) in [
            ("forward", &forward, std::ptr::null()),
            ("undone", &back, std::ptr::null()),
            ("under a mask", &forward, mask.cast_const()),
        ] {
            let theirs = said(&own, waited(&own, &words, mask, spec));
            let number = numbered();
            let out = asked(&own, &words, mask, spec, number);
            assert_eq!(told_within(number, LONG), Some(true), "{what}: {}", last_error());
            let ours = said(&own, *out);
            assert_eq!(ours, theirs, "{what}: what a waited pass leaves");
        }
        // ⛔premise: each leaves what it should — not two that agree on none.
        let theirs = said(&own, waited(&own, &words, std::ptr::null(), &forward));
        let texels = TILE_TEXELS as u32;
        assert_eq!(theirs.runs, [0x30_2010, texels, 0x40_5060, texels]);
        assert_eq!(theirs.landed, [[1, 2, 3, 0xff], [1, 2, 3, 0x80]]);
        gpu_engine_mask_free(mask);
        close(own);
    }
}

/// A pass the kernel refuses is told false, and null is written.
#[test]
fn a_colour_pass_refused_is_told_false() {
    // SAFETY: as the first test's.
    unsafe {
        let own = open();
        let words = stored(&own, &[0xff30_2010]);
        let spec = VerbSpec { bytes: 4, ..recolour(&[0; 3]) };
        let number = numbered();
        let out = asked(&own, &words, std::ptr::null(), &spec, number);
        assert_eq!(told_within(number, LONG), Some(false));
        assert!(out.is_null(), "null written where it failed");
        close(own);
    }
}

/// A pass asked with no wait waits for no turn of the engine's thread: it
/// returns while the thread stands still, not told; once it goes on, it is
/// — the kernels and the mask it was asked with freed meanwhile, as the
/// app may: it holds its own of each.
#[test]
fn a_colour_pass_asked_with_no_wait_waits_for_no_turn_of_the_engine_s_thread() {
    // SAFETY: as the first test's.
    unsafe {
        let own = open();
        let words = stored(&own, &[0xff30_2010]);
        let spec = recolour(&[1, 2, 3]);
        let covered = vec![255u8; 64 * 64];
        let mask = gpu_engine_mask_new(own.engine, covered.as_ptr(), 0, 0, 64, 64);
        assert!(!mask.is_null(), "{}", last_error());
        let kernels = gpu_engine_cel_pixels_new(own.engine);
        assert!(!kernels.is_null(), "{}", last_error());
        // ⛔premise: the pass's pipelines compiled and the pool's page made
        // — the engine's thread's work, which stands still below.
        let theirs = said(&own, waited(&own, &words, mask, &spec));
        gpu_engine_stand_still(own.engine, 2_000);
        let (started, number) = (Instant::now(), numbered());
        let out = asked_of(&own, kernels, &words, mask, &spec, number);
        let took = started.elapsed();
        gpu_engine_mask_free(mask);
        gpu_engine_cel_pixels_free(kernels);
        assert!(took < Duration::from_millis(1_000), "waited {took:?} for the engine's thread");
        assert_eq!(told_within(number, Duration::ZERO), None, "not told while the thread stands");
        assert_eq!(told_within(number, LONG), Some(true), "{}", last_error());
        assert_eq!(said(&own, *out), theirs);
        close(own);
    }
}
