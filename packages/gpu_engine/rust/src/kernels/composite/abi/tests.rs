//! The executor's C ABI on a real GPU: a plan built call by call composites
//! as the same plan built in Rust, shown onto a surface it lays the pixels a
//! run puts, a screen composes and shows as one built in Rust does, as a
//! range's mark under the mask the app keeps does, a row or a mark whose
//! pose lands nothing is left out, and what is refused says why.

use super::*;
use crate::device::gpu_engine_compiles;
use crate::kernels::blend::mode::{MULTIPLY, NORMAL, SCREEN};
use crate::kernels::composite::tests::{assert_same_at, mix, pixel_at, rig, surface, surface_on};
use crate::kernels::composite::kept::tests::A_REST_S_FOLDS;
use crate::kernels::composite::screen::show_screens;
use crate::kernels::composite::{Compiled, NO_TILE, TILE, TILE_TEXELS, TileAt};
use crate::kernels::effects::change_tests::{change as change_of, named, oklab_table, srgb_light};
use crate::kernels::effects::{
    BRIGHT_NAMED, GLOW_NAMED, Tables, bright_words, change_words, glow_words, gradient_words, in_lab_words,
};
use crate::kernels::fold::Fold;
use crate::kernels::mask::tests::masked;
use crate::kernels::pool::folded_tests::{self, scrubbed, settled};
use crate::kernels::pool::{Pool, gpu_engine_pool_release, gpu_engine_pool_store};
use crate::kernels::shared::le_bytes;
use crate::platform::{gpu_engine_surface_free, gpu_engine_surface_new};
use crate::testing::{an_engine_of_its_own, done_here, first_engine, last_error, read_buffer, stored};

const IDENTITY: [f64; 9] = [1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0];
/// Moved left by 37.25 px and down by 9.5: a pose R1 samples, not copies.
const POSED: [f64; 9] = [1.0, 0.0, 37.25, 0.0, 1.0, -9.5, 0.0, 0.0, 1.0];
/// Moved right by 200 px, over the base of tile 3, and up by half a pixel:
/// every pixel's preimage split between two rows, which Pick breaks to the
/// one above and nearest to the one below.
const OVER: [f64; 9] = [1.0, 0.0, -200.0, 0.0, 1.0, 0.5, 0.0, 0.0, 1.0];
const NO_EDGE: [i32; 4] = [i32::MIN, i32::MIN, i32::MAX, i32::MAX];
const OUTPUT: [(i32, i32); 3] = [(0, 0), (1, 0), (2, 0)];
const BLEND: u32 = 0;
const PICK: u32 = 1;
const NEAREST: u32 = 3;

/// A plan of no steps, the tests' engine's to let go of.
fn planned() -> *mut Planned {
    // SAFETY: the engine is live.
    unsafe { gpu_engine_plan_new(first_engine()) }
}

/// A set of `words` on the box — its first column and row, how many of
/// each — named to `plan` as the app names one, and the app's own hold on
/// it let go of there: the plan keeps one.
pub(crate) fn set_on(plan: *mut Planned, (x0, y0, columns, rows): (i32, i32, u32, u32), words: &[u32]) -> u32 {
    assert_eq!(words.len(), (columns * rows) as usize);
    // SAFETY: `plan` is live, and `words` holds a word a tile of the box.
    unsafe {
        let set = gpu_engine_tile_set_new(x0, y0, columns, rows, words.as_ptr());
        let at = gpu_engine_plan_set(plan, set);
        gpu_engine_tile_set_free(set);
        at
    }
}

/// A tile of words of its own, `n`, opaque where `opaque` — else a pixel
/// of no alpha all 0, as a pass lays one.
fn tile(n: u32, opaque: bool) -> Vec<u8> {
    let word = |i| match mix(n.wrapping_mul(7919) ^ i) {
        word if opaque => word | 0xff00_0000,
        word if word >> 24 == 0 => 0,
        word => word,
    };
    le_bytes(&(0..TILE_TEXELS as u32).map(word).collect::<Vec<_>>())
}

fn map(inverse: [f64; 9], mode: ResampleMode) -> ResampleMap {
    ResampleMap::new(inverse, 1.0, mode, 3 * TILE, TILE).expect("a pose that lands")
}

/// `plan` run by the C ABI over [`OUTPUT`]: what it put, null where it
/// was refused.
fn run_out(pool: &Pool, plan: *const Planned, extent: [i32; 4]) -> *mut Composited {
    let (engine, composite) = (rig().engine, &rig().composite);
    let tiles: Vec<i32> = OUTPUT.iter().flat_map(|&(column, row)| [column, row]).collect();
    // SAFETY: every pointer is live, `tiles` holds two words a tile.
    unsafe { gpu_engine_composite_run(composite, engine, pool, plan, tiles.as_ptr(), OUTPUT.len(), extent.as_ptr()) }
}

/// `plan` run by the C ABI over [`OUTPUT`], read back.
fn ran(pool: &Pool, plan: *const Planned, extent: [i32; 4]) -> Option<Vec<u8>> {
    let engine = rig().engine;
    let out = run_out(pool, plan, extent);
    if out.is_null() {
        return None;
    }
    let mut bytes = vec![0; gpu_engine_composited_bytes(OUTPUT.len()) as usize];
    // SAFETY: `out` is live and `bytes` holds its capacity.
    let read = unsafe { gpu_engine_composited_read(engine, out, bytes.as_mut_ptr(), bytes.len()) };
    // SAFETY: `out` came from the run.
    unsafe { gpu_engine_composited_free(out) };
    read.then_some(bytes)
}

/// `plan` run in Rust over [`OUTPUT`], read back.
fn ran_in_rust(
    pool: &Pool,
    sets: &[TileSet],
    keys: &[KeyChain],
    matrices: &[[u32; MATRIX_WORDS]],
    chains: &[Chained],
    steps: &[Step],
    mask: Option<&Mask>,
) -> Vec<u8> {
    let (engine, composite) = (rig().engine, &rig().composite);
    let plan = Plan { pages: pool.pages(), sets, keys, matrices, chains, steps, mask, stamps: None, variant: 0 };
    let out = composite.run(engine, &plan, &OUTPUT, [0, 0, 300, 120], composite.widest()).expect("run");
    read_buffer(engine, &out.out)
}

// Every call names a field of its step: a field put in another's place, or
// a set or matrix named by another index, composites other bytes — each
// sampling, both opens and both matrices among them.
#[test]
fn a_plan_built_call_by_call_composites_as_one_built_in_rust() {
    let tiles = [tile(1, false), tile(2, false), tile(3, true)];
    let (pool, at) = stored(&tiles);
    let contrast: [f64; MATRIX_WORDS] = [
        1.4, 0.0, 0.0, 0.0, -20.0, 0.0, 1.2, 0.1, 0.0, 5.0, 0.0, 0.0, 0.8, 0.0, 30.0, 0.0, 0.0, 0.0, 1.0, 0.0,
    ];
    let warm: [f64; MATRIX_WORDS] = [
        1.0, 0.0, 0.0, 0.0, 25.0, 0.0, 0.9, 0.0, 0.0, 0.0, 0.0, 0.0, 0.7, 0.0, -10.0, 0.0, 0.0, 0.0, 1.0, 0.0,
    ];
    let plan = planned();
    // SAFETY: `plan` is live; each array holds what its call reads.
    unsafe {
        assert_eq!(set_on(plan, (0, 0, 2, 1), &[at[0].word(), at[1].word()]), 0);
        assert_eq!(set_on(plan, (1, 0, 2, 1), &[NO_TILE, at[2].word()]), 1);
        assert_eq!(gpu_engine_plan_matrix(plan, contrast.as_ptr()), 0);
        assert_eq!(gpu_engine_plan_matrix(plan, warm.as_ptr()), 1);
        gpu_engine_plan_solid(plan, 0xc0_33_66_99, 10, 4, 290, 100);
        gpu_engine_plan_open(plan, false);
        assert_eq!(gpu_engine_plan_row(plan, 0, -1, -1, -1, IDENTITY.as_ptr(), 1.0, BLEND, 3 * TILE, TILE, 65535, NORMAL), 1);
        assert_eq!(gpu_engine_plan_row(plan, 1, 0, -1, -1, POSED.as_ptr(), 2.0, PICK, 3 * TILE, TILE, 41000, SCREEN), 1);
        gpu_engine_plan_close(plan, 40000, MULTIPLY, -1, -1);
        gpu_engine_plan_open(plan, false);
        assert_eq!(gpu_engine_plan_row(plan, 1, -1, -1, -1, IDENTITY.as_ptr(), 1.0, BLEND, 3 * TILE, TILE, 65535, NORMAL), 1);
        gpu_engine_plan_open(plan, true);
        assert_eq!(gpu_engine_plan_row(plan, 0, -1, -1, -1, OVER.as_ptr(), 1.0, NEAREST, 3 * TILE, TILE, 30000, MULTIPLY), 1);
        gpu_engine_plan_close_atop(plan);
        gpu_engine_plan_open(plan, false);
        assert_eq!(gpu_engine_plan_row(plan, 1, -1, -1, -1, OVER.as_ptr(), 1.0, NEAREST, 3 * TILE, TILE, 65535, NORMAL), 1);
        gpu_engine_plan_close_matte(plan, true, false);
        gpu_engine_plan_close(plan, 50000, NORMAL, 1, -1);
        gpu_engine_plan_open_copy(plan);
        assert_eq!(gpu_engine_plan_row(plan, 0, -1, -1, -1, OVER.as_ptr(), 1.0, NEAREST, 3 * TILE, TILE, 65535, MULTIPLY), 1);
        gpu_engine_plan_close_mixed(plan, 25000);
    }
    let sets = [
        TileSet { x0: 0, y0: 0, columns: 2, rows: 1, tiles: vec![Some(at[0]), Some(at[1])].into() },
        TileSet { x0: 1, y0: 0, columns: 2, rows: 1, tiles: vec![None, Some(at[2])].into() },
    ];
    let row = |set, map, matrix, opacity, mode| Step::Row {
        set,
        keys: None,
        chain: None,
        map,
        matrix,
        opacity,
        mode,
        masked: false,
    };
    let posed = ResampleMap::new(POSED, 2.0, ResampleMode::Pick, 3 * TILE, TILE).expect("lands");
    let steps = [
        Step::Solid { colour: 0xc0_33_66_99, rect: [10, 4, 290, 100] },
        Step::Open,
        row(0, map(IDENTITY, ResampleMode::Blend), None, 65535, NORMAL),
        row(1, posed, Some(0), 41000, SCREEN),
        Step::Close { opacity: 40000, mode: MULTIPLY, matrix: None, chain: None },
        Step::Open,
        row(1, map(IDENTITY, ResampleMode::Blend), None, 65535, NORMAL),
        Step::OpenOpaque,
        row(0, map(OVER, ResampleMode::Nearest), None, 30000, MULTIPLY),
        Step::CloseAtop,
        Step::Open,
        row(1, map(OVER, ResampleMode::Nearest), None, 65535, NORMAL),
        Step::CloseMatte { luminance: true, inverted: false },
        Step::Close { opacity: 50000, mode: NORMAL, matrix: Some(1), chain: None },
        Step::OpenCopy,
        row(0, map(OVER, ResampleMode::Nearest), None, 65535, MULTIPLY),
        Step::CloseMixed { share: 25000 },
    ];
    let matrices = [matrix_words(&contrast).expect("held"), matrix_words(&warm).expect("held")];
    let built = ran(&pool, plan, [0, 0, 300, 120]).expect("run");
    // SAFETY: `plan` came from `gpu_engine_plan_new`.
    unsafe { gpu_engine_plan_free(plan) };
    assert_eq!(built, ran_in_rust(&pool, &sets, &[], &matrices, &[], &steps, None));
}

// A row copied over nothing lays its stored bytes, tile for tile in the
// order asked — what the app reads a cel's tiles back by.
#[test]
fn a_row_copied_over_nothing_lays_the_bytes_stored() {
    let tiles = [tile(4, false), tile(5, false), tile(6, false)];
    let (pool, at) = stored(&tiles);
    let plan = planned();
    // SAFETY: `plan` is live; each array holds what its call reads.
    unsafe {
        set_on(plan, (0, 0, 3, 1), &at.iter().map(|&at| at.word()).collect::<Vec<_>>());
        gpu_engine_plan_row(plan, 0, -1, -1, -1, IDENTITY.as_ptr(), 1.0, BLEND, 3 * TILE, TILE, 65535, NORMAL);
    }
    let read = ran(&pool, plan, NO_EDGE).expect("run");
    // SAFETY: `plan` came from `gpu_engine_plan_new`.
    unsafe { gpu_engine_plan_free(plan) };
    assert_eq!(read, tiles.concat());
}

// Shown onto a surface, a plan lays inside the rectangle the pixels a run
// puts — premultiplied, which opaque pixels are already.
#[test]
fn a_plan_shown_onto_a_surface_lays_the_pixels_a_run_puts() {
    let tiles = [tile(7, true), tile(8, true)];
    let (pool, at) = stored(&tiles);
    let engine = rig().engine;
    let plan = planned();
    // SAFETY: `plan` is live; each array holds what its call reads.
    unsafe {
        set_on(plan, (0, 0, 2, 1), &[at[0].word(), at[1].word()]);
        gpu_engine_plan_row(plan, 0, -1, -1, -1, POSED.as_ptr(), 1.0, BLEND, 3 * TILE, TILE, 65535, NORMAL);
    }
    // Where the pose's tent reads stored pixels alone, so what it lays is
    // opaque: source y = y − 9 ± 1 inside the tiles from y = 10, source x =
    // x + 37.75 ± 1 inside them to x = 217.
    let rect = [5u32, 10, 217, 120];
    let extent = rect.map(|edge| edge as i32);
    let put = ran(&pool, plan, extent).expect("run");
    // The surface as the platform makes the ones it shows: RGBA where it
    // can, else BGRA — Apple's make BGRA alone (platform/apple.rs), Linux's
    // RGBA alone.
    let (surface, bgra) = [false, true]
        .into_iter()
        // SAFETY: `engine` is live.
        .map(|bgra| (unsafe { gpu_engine_surface_new(engine, 3 * TILE, TILE, bgra, true) }, bgra))
        .find(|(surface, _)| !surface.is_null())
        .unwrap_or_else(|| panic!("{}", last_error()));
    // SAFETY: every pointer is live and made on `engine`.
    let passes =
        unsafe { gpu_engine_composite_show(&rig().composite, engine, &pool, plan, &(*surface).texture, rect.as_ptr()) };
    assert!(passes >= 1, "{}", last_error());
    // SAFETY: `surface` is live.
    let shown = engine.read_texture(unsafe { &(*surface).texture }).expect("read the surface");
    for y in rect[1] as i32..rect[3] as i32 {
        for x in rect[0] as i32..rect[2] as i32 {
            let texel = (y as usize * 3 * TILE as usize + x as usize) * 4;
            let [r, g, b, a] = pixel_at(&put, &OUTPUT, x, y);
            let want = if bgra { [b, g, r, a] } else { [r, g, b, a] };
            assert_eq!(shown[texel..texel + 4], want, "({x}, {y})");
        }
    }
    // SAFETY: neither is used again.
    unsafe {
        gpu_engine_surface_free(surface);
        gpu_engine_plan_free(plan);
    }
}

// A row whose pose lands nothing lays nothing, so it is left out of the
// plan, not refused.
#[test]
fn a_row_whose_pose_lands_nothing_is_left_out() {
    let nowhere = [1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0];
    let plan = planned();
    // SAFETY: `plan` is live and `nowhere` holds nine.
    let added = unsafe { gpu_engine_plan_row(plan, 0, -1, -1, -1, nowhere.as_ptr(), 1.0, BLEND, TILE, TILE, 65535, NORMAL) };
    assert_eq!(added, 0);
    // SAFETY: `plan` is live.
    assert!(unsafe { &*plan }.body.steps.is_empty());
    // SAFETY: `plan` came from `gpu_engine_plan_new`.
    unsafe { gpu_engine_plan_free(plan) };
}

// What the ABI cannot add it refuses with a reason, and a plan the walk
// refuses runs to null with the walk's.
#[test]
fn what_is_refused_says_why() {
    let (pool, _) = stored(&[tile(9, false)]);
    let plan = planned();
    let past = [1e12; MATRIX_WORDS];
    // SAFETY: `plan` is live; each array holds what its call reads.
    unsafe {
        assert_eq!(gpu_engine_plan_row(plan, 0, -1, -1, -1, IDENTITY.as_ptr(), 1.0, 2, TILE, TILE, 65535, NORMAL), -1);
        assert!(last_error().contains("sampling"), "{}", last_error());
        assert_eq!(gpu_engine_plan_matrix(plan, past.as_ptr()), -1);
        assert!(last_error().contains("matrix"), "{}", last_error());
        assert!((&*plan).body.steps.is_empty() && (&*plan).body.matrices.is_empty());
        gpu_engine_plan_row(plan, 5, -1, -1, -1, IDENTITY.as_ptr(), 1.0, BLEND, TILE, TILE, 65535, NORMAL);
    }
    assert!(ran(&pool, plan, NO_EDGE).is_none());
    assert!(last_error().contains("tile set 5"), "{}", last_error());
    // SAFETY: `plan` came from `gpu_engine_plan_new`.
    unsafe { gpu_engine_plan_free(plan) };
}

// The executor the app makes is the one the tests run: made and freed.
#[test]
fn a_shows_lines_are_told_by_their_look_and_how_many_turns_each_has() {
    let look = Dashes { half: 1.0, period: 8.0, on: 3.0, from: 2.0, light: 0xff01_0203, dark: 0xff04_0506 };
    let turns = vec![[0.0, 1.0, 2.0, 3.0, 4.0], [5.0; 5], [6.0; 5]];
    let Dashes { half, period, on, from, light, dark } = look;
    let [half, period, on, from] = [half, period, on, from].map(f32::to_bits);
    let words = [light, dark, half, period, on, from, 1, 2];
    assert_eq!(lines(&words, turns.clone()), Some(Lines::new(look, turns.clone(), vec![1, 2])));
    assert_eq!(lines(&[], Vec::new()), Some(None));
    assert_eq!(lines(&words[..5], turns), None);
    assert!(last_error().contains("cut short"), "{}", last_error());
}

#[test]
fn the_c_abi_makes_an_executor_and_frees_it() {
    // SAFETY: the engine is live; the executor is freed before it.
    let composite = unsafe { gpu_engine_composite_new(rig().engine) };
    assert!(!composite.is_null(), "{}", last_error());
    // SAFETY: `composite` came from `gpu_engine_composite_new`.
    unsafe { gpu_engine_composite_free(composite) };
    assert_eq!(gpu_engine_composited_bytes(3), 3 * TILE_BYTES);
}

/// An iris of six sides turned by 20°, a little round and drawn out: its
/// sides, then its roundness, aspect and three turns as `lens` names them.
fn hexagon() -> (u32, [f64; 8]) {
    let (turn, half, side) = (20f64.to_radians(), 30f64.to_radians(), 60f64.to_radians());
    (6, [0.25, 1.25, turn.cos(), turn.sin(), half.cos(), half.sin(), side.cos(), side.sin()])
}

/// [`hexagon`]'s iris and then `rest` — the radius, the fringe, the light's
/// gain, threshold and saturation, and an edge as soft, colours as far apart
/// and as much of them kept as each lens here has: the eighteen
/// `gpu_engine_plan_chain_lens` reads.
fn lens_words(rest: [f64; 5]) -> [f64; 18] {
    let (_, iris) = hexagon();
    let last = [0.75, 0.85, 0.925, 1.0, 0.25];
    std::array::from_fn(|at| match at {
        0..8 => iris[at],
        8..13 => rest[at - 8],
        _ => last[at - 13],
    })
}

/// The lens of `l`, as `gpu_engine_plan_chain_lens` reads it.
fn lens_of(l: &[f64; 18], linear: bool, paper: Option<Paper>) -> Lens {
    let (sides, _) = hexagon();
    Lens {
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
    }
}

/// A run of one key's tables: red under 128, any green, blue over 127 — a
/// quarter of a tile's colours —, its alpha map a third of what it reads.
fn quarter_run() -> ([[u32; 256]; 3], Vec<u8>) {
    let table = |inside: fn(usize) -> bool| std::array::from_fn(|byte| u32::from(inside(byte)));
    let tables = [table(|byte| byte < 128), table(|_| true), table(|byte| byte > 127)];
    (tables, (0..256).map(|alpha| (alpha / 3) as u8).collect())
}

/// A row of tile set `set`, keyed by `keys` or chained by `chain` if any,
/// posed by `map`, laid at `opacity` in `mode`.
fn row(set: usize, keys: Option<usize>, chain: Option<usize>, map: ResampleMap, opacity: u32, mode: u32) -> Step {
    Step::Row { set, keys, chain, map, matrix: None, opacity, mode, masked: false }
}

/// The laws of one pixel's colour as the C ABI numbers them.
const CHANGE: u32 = 0;
const TABLES: u32 = 1;
const BRIGHT: u32 = 2;
const GRADIENT: u32 = 3;
const NOISE: u32 = 4;
const CAST: u32 = 5;
const HLS: u32 = 6;
const STEPS: u32 = 7;
const SHIFT: u32 = 8;
const GREYS: u32 = 9;
const GLASS: u32 = 10;
const VIBRANCE: u32 = 11;
const SHARPEN: u32 = 12;
const EDGES: u32 = 13;
const HEIGHT: u32 = 14;
const MOVED: u32 = 15;
const WIPE: u32 = 16;
const BAND: u32 = 17;
const UNMULT: u32 = 18;
const PATTERN: u32 = 19;
const FOUR: u32 = 20;
const PLACED: u32 = 21;
const TILED: u32 = 22;
const POLAR: u32 = 23;
const ROWS: u32 = 24;
const DISC: u32 = 25;
const RIM: u32 = 26;
const LAB: u32 = 27;
const BEAM: u32 = 28;
const SOLID: u32 = 29;
const SELECTIVE: u32 = 30;
const CLOUDS: u32 = 31;
const STIRRED: u32 = 32;
const DEPTH: u32 = 33;
const COVERED: u32 = 34;
const WARPED: u32 = 35;
const CELLS: u32 = 36;
const STREAKS: u32 = 37;
const SCREENED: u32 = 38;

/// A law of one pixel's colour added to chain `chain` of `plan`.
///
/// # Safety
/// `plan` is live.
unsafe fn coloured(plan: *mut Planned, chain: u32, law: u32, words: &[u32]) -> i32 {
    // SAFETY: see the function's contract; `words` holds its own count.
    unsafe { gpu_engine_plan_chain_colour(plan, chain, law, words.as_ptr(), words.len() as u32) }
}

/// A law that lays added to chain `chain` of `plan`, with what the op
/// `back` before was handed.
///
/// # Safety
/// `plan` is live.
unsafe fn laid(plan: *mut Planned, chain: u32, law: u32, words: &[u32], back: u32) -> i32 {
    // SAFETY: see the function's contract; `words` holds its own count.
    unsafe { gpu_engine_plan_chain_lays(plan, chain, law, words.as_ptr(), words.len() as u32, back) }
}

/// The laws that lay, by number (`Lays::named`).
const GLOW: u32 = 0;
const MATTE: u32 = 1;
const APART: u32 = 2;
const TAKEN: u32 = 3;
const PICTURE_OVER: u32 = 4;
const BEVEL: u32 = 5;
const RELIEF: u32 = 6;
const ROUGH: u32 = 7;

// Every call names a field of its op: a row keyed and a row chained, a
// chain of every op — a lens blur among them reading a map drawn from
// rows —, and a folder's close chained at a mix composite as the same
// plan built in Rust.
#[test]
fn a_keyed_and_chained_plan_built_call_by_call_composites_as_one_built_in_rust() {
    let tiles = [tile(4, true), tile(5, true), tile(6, false)];
    let (pool, at) = stored(&tiles);
    let (sides, _) = hexagon();
    let lens = lens_words([4.5, 80.0, 1.5, 0.7, 0.4]);
    let ([red, green, blue], maps) = quarter_run();
    let contrast: [f64; MATRIX_WORDS] = [
        1.4, 0.0, 0.0, 0.0, -20.0, 0.0, 1.2, 0.1, 0.0, 5.0, 0.0, 0.0, 0.8, 0.0, 30.0, 0.0, 0.0, 0.0, 1.0, 0.0,
    ];
    let paper = [0, 0, 250, 128];
    let repeat = [4, 6, 200, 120];
    let wide = [0, 0, 3 * TILE as i32, TILE as i32];
    let (sigmas, reaches) = ([1.0, 0.7], [3u32, 2]);
    let plate = [6, 0, 250, 128];
    let taps = [5u32, 3];
    let passes: [f64; 24] = [
        1.5, 0.5, 100.0, 60.0, 1.0, 0.0, 0.0, 1.0, 0.99, 0.01, -0.01, 0.99, //
        0.0, 2.0, 120.0, 40.0, 1.0, 0.05, 0.0, 1.0, 1.0, 0.0, 0.0, 1.02,
    ];
    let picture = [0, 0, 2 * TILE as i32, TILE as i32];
    let bright: [u32; BRIGHT_NAMED] = [&[0, 9000, 40000], &srgb_light()[..]].concat().try_into().expect("its words");
    let glow = [6, 1, 2, 777, 2, 700, 0x2345, 0x3000, 150_000, 30_000, 20_000, 140_000, 0, -9000i32 as u32];
    let glow: [u32; GLOW_NAMED] = [&glow, &oklab_table()[..]].concat().try_into().expect("its words");
    let cast = [0x204060, 50000, 7200, -5000i32 as u32, 2000];
    let bevel = [500, 2000, -3000i32 as u32, 50000, 20000, 9000];
    let relief = [500, 2000, -2900i32 as u32, 1, 3, 4, 200, 90];
    let rim = [3, -2, 200, 90, 9000, 9000, -3000, 0, 5000, 100, -20000].map(|word: i32| word as u32);
    let gradient = [2560, -300i32 as u32, 9000, 70000, 0x3c1ef0, 0x10ff80, 1, 30000, 700, 256];
    let displaced = [0, 0, 250, 128, 1, 7 * 65537, 2, (-5 * 65537i32) as u32, 1, 8, 6];
    let matted = [0, 0, 250, 128, 4, 1, 1, 6000, 40000, 0, 1];
    // A tenth lighter all over; the red's table turned over, on a paper.
    let change = named(change_of(0, [0; 4], [65535, 0, 0, 0, 0], [58982, 0, 0, 0, 0, 0, 58982, 26214]));
    let turned = |at: u32| if at < 256 { 65535 - at * 257 } else { at % 256 * 257 };
    let tables: Vec<u32> = (0..512u32)
        .map(|word| turned(word * 2) | turned(word * 2 + 1) << 16)
        .chain([3, -2i32 as u32, 200, 90, 1])
        .collect();
    let plan = planned();
    // SAFETY: `plan` is live; each array holds what its call reads.
    unsafe {
        assert_eq!(set_on(plan, (0, 0, 2, 1), &[at[0].word(), at[1].word()]), 0);
        assert_eq!(set_on(plan, (1, 0, 1, 1), &[at[2].word()]), 1);
        assert_eq!(gpu_engine_plan_keys(plan), 0);
        for restores in [0, 1] {
            let added = gpu_engine_plan_key_run(plan, 0, red.as_ptr(), green.as_ptr(), blue.as_ptr(), restores, maps.as_ptr(), 1);
            assert_eq!(added, 1);
        }
        assert_eq!(gpu_engine_plan_row(plan, 1, -1, -1, -1, IDENTITY.as_ptr(), 1.0, BLEND, 3 * TILE, TILE, 65535, NORMAL), 1);
        assert_eq!(gpu_engine_plan_map_drawn(plan, 0, 4, 140.0, true), 0);
        assert_eq!(gpu_engine_plan_steps(plan), 0);
        assert_eq!(gpu_engine_plan_chain(plan, 0, 0, 2, 1), 0);
        assert_eq!(gpu_engine_plan_chain_matrix(plan, 0, contrast.as_ptr()), 0);
        assert_eq!(gpu_engine_plan_chain_keys(plan, 0, 0), 0);
        let blurred = gpu_engine_plan_chain_gaussian(plan, 0, sigmas.as_ptr(), reaches.as_ptr(), repeat.as_ptr(), 1, repeat.as_ptr());
        assert_eq!(blurred, 0);
        let refused = gpu_engine_plan_chain_line(plan, 0, plate.as_ptr(), 4, taps.as_ptr(), passes.as_ptr(), 2);
        assert_eq!(refused, -1, "an edge of 4");
        assert_eq!(gpu_engine_plan_chain_line(plan, 0, plate.as_ptr(), 3, taps.as_ptr(), passes.as_ptr(), 2), 0);
        for (on, edge) in [(paper.as_ptr(), 0), (std::ptr::null(), 2), (paper.as_ptr(), 4)] {
            let refused = gpu_engine_plan_chain_lens(plan, 0, picture.as_ptr(), sides, lens.as_ptr(), true, on, edge, 0);
            assert_eq!(refused, -1, "an edge of {edge}, a paper or none");
        }
        let lensed = gpu_engine_plan_chain_lens(plan, 0, picture.as_ptr(), sides, lens.as_ptr(), true, paper.as_ptr(), 2, 0);
        assert_eq!(lensed, 0);
        assert_eq!(gpu_engine_plan_chain_mix(plan, 0, 30000, 1, -1), 0);
        assert_eq!(gpu_engine_plan_chain(plan, 0, 0, 3, 1), 1);
        let past = gpu_engine_plan_chain_gaussian(plan, 1, [0.7, 0.0].as_ptr(), [2u32, 0].as_ptr(), wide.as_ptr(), 4, wide.as_ptr());
        assert_eq!(past, -1, "an edge past the menu's four");
        let across = gpu_engine_plan_chain_gaussian(plan, 1, [0.7, 0.0].as_ptr(), [2u32, 0].as_ptr(), wide.as_ptr(), 3, wide.as_ptr());
        assert_eq!(across, 0);
        let past = gpu_engine_plan_chain_boxes(plan, 1, [100, 230].as_ptr(), 2, repeat.as_ptr(), 4, wide.as_ptr());
        assert_eq!(past, -1, "an edge past the menu's four");
        assert_eq!(gpu_engine_plan_chain_boxes(plan, 1, [100, 230].as_ptr(), 2, repeat.as_ptr(), 1, wide.as_ptr()), 0);
        let past = gpu_engine_plan_chain_extremes(plan, 1, [3, 0].as_ptr(), 31, repeat.as_ptr(), 4, wide.as_ptr());
        assert_eq!(past, -1, "an edge past the menu's four");
        assert_eq!(gpu_engine_plan_chain_extremes(plan, 1, [3, 0].as_ptr(), 22, repeat.as_ptr(), 1, wide.as_ptr()), 0);
        assert_eq!(gpu_engine_plan_chain_mosaic(plan, 1, repeat.as_ptr(), [70, 9].as_ptr(), 0), 0);
        assert_eq!(gpu_engine_plan_chain_mosaic(plan, 1, wide.as_ptr(), [90, 60].as_ptr(), 1), 0);
        assert_eq!(gpu_engine_plan_chain_median(plan, 1, repeat.as_ptr(), 4, 0), 0);
        assert_eq!(gpu_engine_plan_chain_median(plan, 1, wide.as_ptr(), 7, 1), 0);
        assert_eq!(coloured(plan, 1, BRIGHT, &bright), 0);
        assert_eq!(laid(plan, 1, GLOW, &glow, 2), 0);
        assert_eq!(coloured(plan, 1, GRADIENT, &gradient), 0);
        assert_eq!(coloured(plan, 1, NOISE, &[90, 20000, 1]), 0);
        assert_eq!(coloured(plan, 1, LAB, &oklab_table()), 0);
        assert_eq!(coloured(plan, 1, HEIGHT, &[3, 4, 200, 90]), 0);
        assert_eq!(laid(plan, 1, RELIEF, &relief, 3), 0);
        assert_eq!(coloured(plan, 1, CAST, &cast), 0);
        assert_eq!(coloured(plan, 1, CHANGE, &change), 0);
        assert_eq!(coloured(plan, 1, TABLES, &tables), 0);
        assert_eq!(laid(plan, 1, PICTURE_OVER, &[], 1), 0);
        assert_eq!(laid(plan, 1, MATTE, &[1], 4), 0);
        assert_eq!(laid(plan, 1, APART, &[2, 32768, 1500], 3), 0);
        assert_eq!(laid(plan, 1, TAKEN, &[5, 3, -2i32 as u32, 200, 90], 1), 0);
        assert_eq!(laid(plan, 1, BEVEL, &bevel, 2), 0);
        assert_eq!(coloured(plan, 1, RIM, &rim), 0);
        let told = |law, words: &[u32], row| gpu_engine_plan_chain_told(plan, 1, law, words.as_ptr(), words.len() as u32, row);
        assert_eq!(told(0, &displaced, 0), 0);
        assert_eq!(told(1, &matted, 0), 0);
        assert_eq!(told(1, &matted, 7), -1, "a row the plan has not");
        assert_eq!(told(2, &matted, 0), -1, "no law a row tells");
        assert_eq!(gpu_engine_plan_chain_mix(plan, 1, 40000, 0, 0), 0);
        assert_eq!(gpu_engine_plan_chain_mix(plan, 1, 40000, 0, 7), -1, "a map the plan has not");
        assert_eq!(gpu_engine_plan_chain_mix(plan, 1, 65536, 0, 0), -1, "a mix past whole");
        gpu_engine_plan_open(plan, false);
        assert_eq!(gpu_engine_plan_row(plan, 0, -1, 0, -1, POSED.as_ptr(), 1.0, BLEND, 3 * TILE, TILE, 60000, MULTIPLY), 1);
        assert_eq!(gpu_engine_plan_row(plan, 0, -1, -1, 0, IDENTITY.as_ptr(), 1.0, BLEND, 3 * TILE, TILE, 50000, SCREEN), 1);
        gpu_engine_plan_close(plan, 45000, NORMAL, -1, 1);
    }
    let sets = [
        TileSet { x0: 0, y0: 0, columns: 2, rows: 1, tiles: vec![Some(at[0]), Some(at[1])].into() },
        TileSet { x0: 1, y0: 0, columns: 1, rows: 1, tiles: vec![Some(at[2])].into() },
    ];
    let key_run = |restores| KeyRun { red: &red, green: &green, blue: &blue, restores, maps: &maps }.words();
    let keys = [KeyChain { runs: vec![key_run(0), key_run(1)] }];
    let map_rows = [row(1, None, None, map(IDENTITY, ResampleMode::Blend), 65535, NORMAL)];
    let line = |at: usize| {
        let m = &passes[12 * at..];
        LinePass {
            taps: taps[at],
            step: [m[0], m[1]],
            centre: [m[2], m[3]],
            first: [m[4], m[5], m[6], m[7]],
            each: [m[8], m[9], m[10], m[11]],
        }
    };
    let drawn = BlurMap {
        tiles: MapTiles::Drawn(&map_rows),
        channel: MapChannel::Luminance,
        focus: Focus { focal: 140.0, inverts: true },
    };
    let chains = [
        Chained {
            ops: vec![
                Op::Colour(Colour::Matrix(matrix_words(&contrast).expect("held"))),
                Op::Keys(keys[0].clone()),
                Op::Gaussian(Blur {
                    across: Way { sigma: sigmas[0], reach: reaches[0] },
                    down: Way { sigma: sigmas[1], reach: reaches[1] },
                    picture: repeat,
                    edge: Edge::Repeat,
                    puts: repeat,
                }),
                Op::Line { plate, edge: Edge::Wrap, passes: vec![line(0), line(1)] },
                Op::Lens {
                    picture,
                    lens: lens_of(&lens, true, Some(Paper { rect: paper, edge: Edge::Reflect })),
                    map: Some(drawn),
                },
                Op::Mix { mix: 30000, against: Against::Back(1), by: None },
            ],
            rect: TileRect { x0: 0, y0: 0, columns: 2, rows: 1 },
            held: None,
        },
        Chained {
            ops: vec![Op::Gaussian(Blur {
                across: Way { sigma: 0.7, reach: 2 },
                down: Way { sigma: 0.0, reach: 0 },
                picture: wide,
                edge: Edge::Wrap,
                puts: wide,
            }),
            Op::Boxes(Blur {
                across: BoxWay { radius: 100, times: 2 },
                down: BoxWay { radius: 230, times: 2 },
                picture: repeat,
                edge: Edge::Repeat,
                puts: wide,
            }),
            Op::Extremes(Blur {
                across: ExtremeWay { reach: 3, what: 22 },
                down: ExtremeWay { reach: 0, what: 22 },
                picture: repeat,
                edge: Edge::Repeat,
                puts: wide,
            }),
            Op::Mosaic(Mosaic { paper: repeat, blocks: [70, 9], alone: false }),
            Op::Mosaic(Mosaic { paper: wide, blocks: [90, 60], alone: true }),
            Op::Median(Median { paper: repeat, reach: 4, with_alpha: false }),
            Op::Median(Median { paper: wide, reach: 7, with_alpha: true }),
            Op::Colour(Colour::Bright(bright_words(bright).expect("a threshold"))),
            Op::Laid { lays: Lays::Glow(glow_words(glow).expect("a glow")), against: Against::Back(2) },
            Op::Colour(Colour::Gradient(gradient_words(gradient).expect("a gradient"))),
            Op::Colour(Colour::Noise([90, 20000, 1])),
            Op::Colour(Colour::Lab(in_lab_words(oklab_table()).expect("OKLab's table"))),
            Op::Colour(Colour::Height([3, 4, 200, 90])),
            Op::Laid { lays: Lays::Relief(relief), against: Against::Back(3) },
            Op::Colour(Colour::Cast(cast)), Op::Colour(Colour::Change(change_words(change).expect("a change"))),
            Op::Colour(Colour::Tables(Tables {
                words: tables[..512].to_vec().try_into().expect("four tables"),
                paper: [3, -2, 200, 90],
                whole: true,
            })),
            Op::Laid { lays: Lays::Over([]), against: Against::Back(1) },
            Op::Laid { lays: Lays::Matte([1]), against: Against::Back(4) },
            Op::Laid { lays: Lays::Apart([2, 32768, 1500]), against: Against::Back(3) },
            Op::Laid { lays: Lays::Taken([5, 3, -2i32 as u32, 200, 90]), against: Against::Back(1) },
            Op::Laid { lays: Lays::Bevel(bevel), against: Against::Back(2) },
            Op::Colour(Colour::Rim(rim)),
            Op::Told { told: Told::Displaced(displaced), row: Some(MapTiles::Drawn(&map_rows)) },
            Op::Told { told: Told::Matted(matted), row: Some(MapTiles::Drawn(&map_rows)) },
            Op::Mix { mix: 40000, against: Against::Head, by: Some(MapTiles::Drawn(&map_rows)) }],
            rect: TileRect { x0: 0, y0: 0, columns: 3, rows: 1 },
            held: None,
        },
    ];
    let steps = [
        Step::Open,
        row(0, Some(0), None, map(POSED, ResampleMode::Blend), 60000, MULTIPLY),
        row(0, None, Some(0), map(IDENTITY, ResampleMode::Blend), 50000, SCREEN),
        Step::Close { opacity: 45000, mode: NORMAL, matrix: None, chain: Some(1) },
    ];
    let built = ran(&pool, plan, [0, 0, 300, 120]).unwrap_or_else(|| panic!("{}", last_error()));
    // SAFETY: `plan` came from `gpu_engine_plan_new`.
    unsafe { gpu_engine_plan_free(plan) };
    assert_eq!(built, ran_in_rust(&pool, &sets, &keys, &[], &chains, &steps, None));
}

// A map laid from what a run put is read as the tiles it holds, and the
// plan keeps them past the run's own free.
#[test]
fn a_map_laid_from_a_run_is_read_as_its_tiles() {
    let tiles = [tile(7, true), tile(8, true), tile(9, true)];
    let (pool, at) = stored(&tiles);
    let (sides, _) = hexagon();
    let lens = lens_words([5.0, 0.0, 0.0, 1.0, 0.0]);
    let picture = [0, 0, 3 * TILE as i32, TILE as i32];
    let words = [at[0].word(), at[1].word(), at[2].word()];
    let laid = planned();
    let plan = planned();
    // SAFETY: the plans are live; each array holds what its call reads.
    let out = unsafe {
        set_on(laid, (0, 0, 3, 1), &words);
        gpu_engine_plan_row(laid, 0, -1, -1, -1, POSED.as_ptr(), 1.0, BLEND, 3 * TILE, TILE, 65535, NORMAL);
        let out = run_out(&pool, laid, NO_EDGE);
        // Failed, the run hands back none — which the map would read.
        assert!(!out.is_null(), "{}", last_error());
        set_on(plan, (0, 0, 3, 1), &words);
        assert_eq!(gpu_engine_plan_map_laid(plan, out, 2, 90.0, false), 0);
        gpu_engine_plan_chain(plan, 0, 0, 3, 1);
        gpu_engine_plan_chain_lens(plan, 0, picture.as_ptr(), sides, lens.as_ptr(), false, std::ptr::null(), 0, 0);
        gpu_engine_plan_row(plan, 0, -1, -1, 0, IDENTITY.as_ptr(), 1.0, BLEND, 3 * TILE, TILE, 65535, NORMAL);
        out
    };
    // SAFETY: `out` came from a run.
    let map_tiles = Lent::alone(unsafe { &*out }.out.clone());
    // SAFETY: each came from its maker.
    unsafe {
        gpu_engine_composited_free(out);
        gpu_engine_plan_free(laid);
    }
    let built = ran(&pool, plan, [0, 0, 300, 120]).unwrap_or_else(|| panic!("{}", last_error()));
    // SAFETY: `plan` came from `gpu_engine_plan_new`.
    unsafe { gpu_engine_plan_free(plan) };
    let sets = [TileSet { x0: 0, y0: 0, columns: 3, rows: 1, tiles: at.iter().copied().map(Some).collect() }];
    let read = BlurMap {
        tiles: MapTiles::Laid(&map_tiles),
        channel: MapChannel::Blue,
        focus: Focus { focal: 90.0, inverts: false },
    };
    let chains = [Chained {
        ops: vec![Op::Lens { picture, lens: lens_of(&lens, false, None), map: Some(read) }],
        rect: TileRect { x0: 0, y0: 0, columns: 3, rows: 1 },
        held: None,
    }];
    let steps = [row(0, None, Some(0), map(IDENTITY, ResampleMode::Blend), 65535, NORMAL)];
    assert_eq!(built, ran_in_rust(&pool, &sets, &[], &[], &chains, &steps, None));
}

// What a chain's call cannot add says why.
#[test]
fn what_a_chain_s_call_refuses_says_why() {
    let ([red, green, blue], maps) = quarter_run();
    let many = vec![0u8; 256 * 33];
    let matrix = [0.0; MATRIX_WORDS];
    let picture = [0, 0, 1, 1];
    let (sides, _) = hexagon();
    let lens = lens_words([2.0, 0.0, 0.0, 1.0, 0.0]);
    let plan = planned();
    // SAFETY: `plan` is live; each array holds what its call reads.
    unsafe {
        let run = |maps: &[u8], count| {
            gpu_engine_plan_key_run(plan, 0, red.as_ptr(), green.as_ptr(), blue.as_ptr(), 0, maps.as_ptr(), count)
        };
        assert_eq!(run(&maps, 1), -1);
        assert!(last_error().contains("no key chain 0"), "{}", last_error());
        gpu_engine_plan_keys(plan);
        assert_eq!(run(&many, 33), -1);
        assert!(last_error().contains("33 keys"), "{}", last_error());
        assert_eq!(gpu_engine_plan_chain_matrix(plan, 0, matrix.as_ptr()), -1);
        assert!(last_error().contains("no effect chain 0"), "{}", last_error());
        assert_eq!(coloured(plan, 0, CHANGE, &named(change_of(0, [0; 4], [0; 5], [0; 8]))), -1);
        assert!(last_error().contains("no effect chain 0"), "{}", last_error());
        assert_eq!(gpu_engine_plan_chain_keys(plan, 0, 1), -1);
        assert!(last_error().contains("no key chain 1"), "{}", last_error());
        gpu_engine_plan_chain(plan, 0, 0, 1, 1);
        let no_change = named(change_of(1 << 9, [0; 4], [0; 5], [0; 8]));
        for (law, words, said) in [
            (CHANGE, &no_change[..], "a colour change of 532 words"),
            (CHANGE, &[0; 11], "a colour change of 11 words"),
            (TABLES, &[0; 516], "tables of 516 words"),
            (TABLES, &[2; 517], "tables of 517 words"),
            (BRIGHT, &[4, 0, 1], "a threshold of 3 words"),
            (GRADIENT, &[0, 0, 0, 0, 0, 0, 2, 0, 0, 0], "a gradient of 10 words"),
            (NOISE, &[0, 65536, 0], "a grain of 3 words"),
            (CAST, &[1 << 24, 0, 0, 0], "a cast of 4 words"),
            (HLS, &[8, 0], "a turn in HLS of 2 words"),
            (STEPS, &[1, 1], "a cut to steps of 2 words"),
            (SHIFT, &[0, 1, 2, 10, 0, 0, 1, 1], "a shift of channels of 8 words"),
            (GREYS, &[0; 528], "a grey of 528 words"),
            (GLASS, &[0; 261], "a glass of 261 words"),
            (VIBRANCE, &[0; 516], "a vibrance of 516 words"),
            (SHARPEN, &[64 * 4096 + 1], "a sharpening of 1 words"),
            (EDGES, &[0, 0, 1, 1, 2, 0], "an edge finder of 6 words"),
            (HEIGHT, &[0; 5], "a height of 5 words"),
            (MOVED, &[0; 18], "a move of 18 words"),
            (WIPE, &[0; 173], "a wipe of 173 words"),
            (BAND, &[0; 9], "a band of light of 9 words"),
            (UNMULT, &[2, 0, 1, 0], "a lift off a background of 4 words"),
            (PATTERN, &[0; 17], "a pattern of 17 words"),
            (FOUR, &[0; 12], "four colours of 12 words"),
            (PLACED, &[0; 36], "a picture laid elsewhere of 36 words"),
            (TILED, &[0; 9], "a wall of tiles of 9 words"),
            (POLAR, &[0; 9], "a turn round a middle of 9 words"),
            (ROWS, &[0; 9], "a picture laid by its rows of 9 words"),
            (DISC, &[1, 0, 65535], "a disc of 3 words"),
            (RIM, &[0; 12], "a rim of 12 words"),
            (LAB, &[0; 514], "a picture in OKLab of 514 words"),
            (BEAM, &[0; 18], "a beam of 18 words"),
            (SOLID, &[0; 8], "a solid of 8 words"),
            (SELECTIVE, &[0; 28], "a move of inks of 28 words"),
            (CLOUDS, &[0; 289], "a sky of 289 words"),
            (STIRRED, &[0; 155], "a stir of 155 words"),
            (DEPTH, &[70, 0, 1, 0], "a depth of 4 words"),
            (COVERED, &[65536], "a covering of 1 words"),
            (WARPED, &[0; 74], "a warp of 74 words"),
            (CELLS, &[0; 24], "a wall of cells of 24 words"),
            (STREAKS, &[0; 31], "speed lines of 31 words"),
            (SCREENED, &[0; 302], "a halftone of 302 words"),
            (SCREENED + 1, &[0; 4], "no colour law 39"),
        ] {
            assert_eq!(coloured(plan, 0, law, words), -1, "{said}");
            assert!(last_error().contains(said), "{}", last_error());
        }
        assert_eq!(coloured(plan, 0, CHANGE, &named(change_of(0, [0; 4], [0; 5], [0; 8]))), 0);
        for (chain, law, words, back, said) in [
            (0, PICTURE_OVER, &[][..], 0, "no op's picture"),
            (1, PICTURE_OVER, &[], 1, "no effect chain 1"),
            (0, GLOW, &[0; GLOW_NAMED], 1, "a glow of 528 words"),
            (0, GLOW, &[1; 10], 1, "a glow of 10 words"),
            (0, PICTURE_OVER, &[0], 1, "a picture over it of 1 words"),
            (0, MATTE, &[2], 1, "a matte of 1 words"),
            (0, MATTE, &[0, 1], 1, "a matte of 2 words"),
            (0, APART, &[256, 0, 0], 1, "a carrying on of 3 words"),
            (0, TAKEN, &[0; 5], 1, "a taking of colours of 5 words"),
            (0, BEVEL, &[0, 4097, 0, 0, 0, 0], 1, "a bevel of 6 words"),
            (0, RELIEF, &[0; 8], 1, "a relief of 8 words"),
            (0, ROUGH, &[0; 296], 1, "a rough edge of 296 words"),
            (0, ROUGH + 1, &[], 1, "no law 8 that lays"),
        ] {
            assert_eq!(laid(plan, chain, law, words, back), -1, "{said}");
            assert!(last_error().contains(said), "{}", last_error());
        }
        let lensed = gpu_engine_plan_chain_lens(plan, 0, picture.as_ptr(), sides, lens.as_ptr(), false, std::ptr::null(), 0, 0);
        assert_eq!(lensed, -1);
        assert!(last_error().contains("no blur map 0"), "{}", last_error());
        assert_eq!(gpu_engine_plan_map_drawn(plan, 1, 0, 0.0, false), -1);
        assert!(last_error().contains("step 1 of 0"), "{}", last_error());
        assert_eq!(gpu_engine_plan_map_drawn(plan, 0, 5, 0.0, false), -1);
        assert!(last_error().contains("channel"), "{}", last_error());
        gpu_engine_plan_free(plan);
    }
}

// A chain held call by call is laid from its hold while that keeps what it
// put: a plan over other tiles naming the same number lays it, until the
// hold lets it go. The bytes it keeps are counted; holding a chain the plan
// has not says why, and the hold frees.
#[test]
fn a_chain_held_call_by_call_lays_what_its_hold_keeps() {
    let tiles = [tile(7, true), tile(8, true), tile(9, true), tile(4, true), tile(5, true), tile(6, true)];
    let (pool, at) = stored(&tiles);
    let contrast: [f64; MATRIX_WORDS] = [
        1.4, 0.0, 0.0, 0.0, -20.0, 0.0, 1.2, 0.1, 0.0, 5.0, 0.0, 0.0, 0.8, 0.0, 30.0, 0.0, 0.0, 0.0, 1.0, 0.0,
    ];
    // SAFETY: the engine is live.
    let held = unsafe { gpu_engine_held_new(first_engine()) };
    let ran_from = |first: usize| {
        let words = [at[first].word(), at[first + 1].word(), at[first + 2].word()];
        let plan = planned();
        // SAFETY: `plan` and `held` are live; each array holds what its call
        // reads.
        unsafe {
            set_on(plan, (0, 0, 3, 1), &words);
            gpu_engine_plan_chain(plan, 0, 0, 3, 1);
            assert_eq!(gpu_engine_plan_chain_matrix(plan, 0, contrast.as_ptr()), 0);
            assert_eq!(gpu_engine_plan_chain_held(plan, 0, held, 11), 0);
            gpu_engine_plan_row(plan, 0, -1, -1, 0, IDENTITY.as_ptr(), 1.0, BLEND, 3 * TILE, TILE, 65535, NORMAL);
        }
        let ran = ran(&pool, plan, NO_EDGE).unwrap_or_else(|| panic!("{}", last_error()));
        // SAFETY: `plan` came from `gpu_engine_plan_new`.
        unsafe { gpu_engine_plan_free(plan) };
        ran
    };
    let first = ran_from(0);
    // What the chain put is one of the engine's spares: of its three
    // tiles, or of more where another test here left one.
    // SAFETY: `held` is live.
    let kept = unsafe { gpu_engine_held_bytes_of(held, 11) };
    assert!(kept >= 3 * TILE_BYTES);
    assert!(gpu_engine_held_bytes() >= kept);
    assert_eq!(ran_from(3), first, "what it put laid");
    // 🚨Let go of on the engine's thread in turn, its caller waiting for
    // none of it (`device::posted_of` has why): still kept while a body
    // ahead has that thread, and gone once the thread has come to it.
    let (lets, released) = std::sync::mpsc::channel::<()>();
    let (began, begun) = std::sync::mpsc::channel();
    std::thread::scope(|scope| {
        scope.spawn(move || {
            first_engine().on_thread(|| {
                let _ = began.send(());
                let _ = released.recv_timeout(std::time::Duration::from_secs(20));
            })
        });
        begun.recv().expect("the body ahead began");
        // SAFETY: `held` is live.
        unsafe { gpu_engine_held_let_go(held, 11) };
        // SAFETY: `held` is live.
        let so_far = unsafe { gpu_engine_held_bytes_of(held, 11) };
        let _ = lets.send(());
        assert_eq!(so_far, kept, "waited for, or let go of ahead of its turn");
    });
    assert_eq!(done_here(first_engine()), Ok(()));
    // SAFETY: `held` is live.
    assert_eq!(unsafe { gpu_engine_held_bytes_of(held, 11) }, 0);
    assert_ne!(ran_from(3), first, "let go, it runs");
    let plan = planned();
    // SAFETY: `plan` and `held` are live, each freed once.
    unsafe {
        assert_eq!(gpu_engine_plan_chain_held(plan, 0, held, 11), -1);
        assert!(last_error().contains("no effect chain 0"), "{}", last_error());
        gpu_engine_plan_free(plan);
        gpu_engine_held_free(held);
    }
}

/// `screen` alone through `camera`, Nearest, onto the pixels `rect` of
/// `target` by the stack's call: the steps `under` first, then its row.
///
/// # Safety
/// `screen` is live and made on `engine`.
unsafe fn shown_alone(
    screen: *const Arc<ScreenAndBytes>,
    composite: &Composite,
    engine: &Engine,
    camera: &[f64; 6],
    under: &[u32],
    target: &wgpu::Texture,
    rect: [u32; 4],
) {
    let words = [under, &[0, 0, NEAREST, 65535]].concat();
    // SAFETY: every pointer is live; each array holds its count of what it
    // holds.
    unsafe {
        gpu_engine_screen_show_stack(
            &screen,
            1,
            composite,
            engine,
            words.as_ptr(),
            words.len(),
            camera.as_ptr(),
            1,
            target,
            rect.as_ptr(),
            1,
            std::ptr::null(),
            std::ptr::null(),
            0,
            std::ptr::null(),
            0,
        );
    }
}

// A screen composed and shown call by call is the screen built in Rust over
// the same plan: a posed row laid on the canvas at its own pixels over an
// extent the camera's view cuts, then the camera magnifying it 2× and
// turned past a quarter pixel — and so again after another plan composed
// where it changed — and the screen frees.
#[test]
fn a_screen_composed_and_shown_call_by_call_is_the_screen_in_rust() {
    let tiles = [tile(11, true), tile(12, false)];
    let (pool, at) = stored(&tiles);
    let (engine, composite) = (rig().engine, &rig().composite);
    let (plan, again) = (planned(), planned());
    // SAFETY: both plans are live; each array holds what its call reads.
    unsafe {
        set_on(plan, (0, 0, 2, 1), &[at[0].word(), at[1].word()]);
        set_on(again, (0, 0, 2, 1), &[at[1].word(), at[0].word()]);
        for laid in [plan, again] {
            gpu_engine_plan_row(laid, 0, -1, -1, -1, POSED.as_ptr(), 1.0, BLEND, 2 * TILE, TILE, 65535, NORMAL);
        }
    }
    // The camera reads about x 22 to 58 and y 13 to 48: it sees where these
    // end.
    let (extent, changed) = ([25, 15, 50, 45], [30, 20, 40, 30]);
    let camera = [0.4, 0.3, 20.25, -0.3, 0.4, 30.5];
    let (size, rect) = ((64, 48), [3u32, 2, 60, 47]);
    // SAFETY: the engine is live, and the extent holds four words.
    let screen = unsafe { gpu_engine_screen_new(first_engine(), extent.as_ptr(), 1.0) };
    assert!(!screen.is_null(), "{}", last_error());
    let mut in_rust = Screen::new(extent, 1.0).expect("screen");
    let in_rust_camera = Camera { inverse: camera, mode: ResampleMode::Nearest };
    let shown = surface(size, wgpu::TextureFormat::Rgba8Unorm);
    // A read that fails says why, apart from pixels that part.
    let read = |texture: &wgpu::Texture| {
        engine.read_texture(texture).unwrap_or_else(|| panic!("read back: {}", last_error()))
    };
    let (width, _) = size;
    let row_after_row = |texel: usize| ((texel % width as usize) as i32, (texel / width as usize) as i32);
    let mut screens = Vec::new();
    for (laid, over) in [(plan, extent), (again, changed)] {
        // SAFETY: every pointer is live and made on `engine`; each array
        // holds what its call reads.
        unsafe {
            gpu_engine_screen_compose(screen, composite, engine, &pool, laid, over.as_ptr());
            shown_alone(screen, composite, engine, &camera, &[], &shown, rect);
        }
        done_here(engine).expect("composed and shown");
        // SAFETY: `laid` is live.
        let planned = unsafe { &*laid };
        planned
            .laid(&pool, |laid| in_rust.compose(engine, composite, laid, over, composite.widest()))
            .expect("compose");
        let want = surface(size, wgpu::TextureFormat::Rgba8Unorm);
        in_rust.show(engine, composite, in_rust_camera, &want, rect, composite.widest()).expect("show");
        let (got, wanted) = (read(&shown), read(&want));
        // A red says whether the screen read was empty and whether it was
        // read too soon — read again once another done is told (card
        // gpu-engine-done-and-screen-tests-flicker-under-load, 12-09: 「over
        // [25, 15, 50, 45]: 2182 pixels part, the first at (10, 2): [0, 0,
        // 0, 0], not [141, 212, 107, 255]」).
        let said = match got == wanted {
            true => String::new(),
            false => {
                done_here(engine).expect("waited again");
                let clear = |bytes: &[u8]| bytes.chunks(4).filter(|pixel| pixel[3] == 0).count();
                let again = if read(&shown) == wanted { "as wanted" } else { "apart still" };
                format!(" — clear {} of the screen's, {} of Rust's; read again: {again}", clear(&got), clear(&wanted))
            }
        };
        assert_same_at(&got, &wanted, row_after_row, format_args!("over {over:?}{said}"));
        screens.push(got);
    }
    assert!(screens[0] != screens[1], "the plan composed again shows a canvas of its own");
    // Over a ground — a quadrilateral of a colour over the rect —, call by
    // call as in Rust.
    let ground = 0xff40_80c0;
    let [left, top, right, bottom] = rect.map(|edge| edge as i32 * 256);
    let box_corners = [[left, top], [right, top], [right, bottom], [left, bottom]];
    let mut under = vec![4, ground];
    under.extend(box_corners.iter().flatten().map(|&q| q as u32));
    // SAFETY: as above.
    unsafe { shown_alone(screen, composite, engine, &camera, &under, &shown, rect) };
    done_here(engine).expect("shown over a ground");
    let want = surface(size, wgpu::TextureFormat::Rgba8Unorm);
    let outline = Outline::new(box_corners).expect("convex");
    let steps = [
        ShowStep::Quad { paint: Paint::Colour(ground), outline },
        ShowStep::Screen { screen: 0, camera: in_rust_camera, opacity: WHOLE },
    ];
    show_screens(&[&in_rust], &steps, engine, composite, &want, rect, composite.widest()).expect("show");
    assert_same_at(&read(&shown), &read(&want), row_after_row, "over a ground");
    assert!(read(&shown) != screens[1], "the ground is on it");
    // Composed on a screen of its own, a pixel a texel, that show is what a
    // camera that stands still shows of it — and of itself a screen is
    // composed by no call, nor of one named twice.
    let whole = [0, 0, width as i32, size.1 as i32];
    let still = [1.0, 0.0, 0.0, 0.0, 1.0, 0.0];
    under.extend([0, 0, NEAREST, 65535]);
    // SAFETY: the engine is live, and the extent holds four words.
    let made = unsafe { gpu_engine_screen_new(first_engine(), whole.as_ptr(), 1.0) };
    let compose = |of: &[*const Arc<ScreenAndBytes>]| {
        // SAFETY: every pointer is live; each array holds its count of what
        // it holds.
        unsafe {
            gpu_engine_screen_compose_shown(
                made,
                of.as_ptr(),
                of.len(),
                composite,
                engine,
                under.as_ptr(),
                under.len(),
                camera.as_ptr(),
                1,
                whole.as_ptr(),
            );
        }
        done_here(engine)
    };
    compose(&[screen]).expect("composed of the show");
    let of_it = surface(size, wgpu::TextureFormat::Rgba8Unorm);
    // SAFETY: as above.
    unsafe { shown_alone(made, composite, engine, &still, &[], &of_it, rect) };
    done_here(engine).expect("shown");
    assert_same_at(&read(&of_it), &read(&shown), row_after_row, "composed of the show");
    let of_itself = compose(&[made]).expect_err("of itself");
    assert!(of_itself.contains("shows itself"), "{of_itself}");
    let twice = compose(&[screen, screen]).expect_err("twice");
    assert!(twice.contains("names screen 1 before"), "{twice}");
    // SAFETY: none is used again.
    unsafe {
        gpu_engine_screen_free(made);
        gpu_engine_screen_free(screen);
        gpu_engine_plan_free(plan);
        gpu_engine_plan_free(again);
    }
}

// A buffer closed as a row call by call — over its own tiles through a
// matrix, and over a chain's through it — composites as the same plan
// built in Rust: each field in its place, its pose sampled as a row's is,
// Blend's radius among them.
#[test]
fn a_buffer_closed_as_a_row_call_by_call_composites_as_one_built_in_rust() {
    let tiles = [tile(1, false), tile(2, false), tile(3, true)];
    let (pool, at) = stored(&tiles);
    let contrast: [f64; MATRIX_WORDS] = [
        1.4, 0.0, 0.0, 0.0, -20.0, 0.0, 1.2, 0.1, 0.0, 5.0, 0.0, 0.0, 0.8, 0.0, 30.0, 0.0, 0.0, 0.0, 1.0, 0.0,
    ];
    let warm: [f64; MATRIX_WORDS] = [
        1.0, 0.0, 0.0, 0.0, 25.0, 0.0, 0.9, 0.0, 0.0, 0.0, 0.0, 0.0, 0.7, 0.0, -10.0, 0.0, 0.0, 0.0, 1.0, 0.0,
    ];
    let own = [0, 0, 2, 1];
    let plan = planned();
    // SAFETY: `plan` is live; each array holds what its call reads.
    unsafe {
        assert_eq!(set_on(plan, (0, 0, 2, 1), &[at[0].word(), at[1].word()]), 0);
        assert_eq!(set_on(plan, (1, 0, 1, 1), &[at[2].word()]), 1);
        assert_eq!(gpu_engine_plan_matrix(plan, warm.as_ptr()), 0);
        assert_eq!(gpu_engine_plan_chain(plan, 0, 0, 3, 1), 0);
        assert_eq!(gpu_engine_plan_chain_matrix(plan, 0, contrast.as_ptr()), 0);
        assert_eq!(gpu_engine_plan_row(plan, 0, -1, -1, -1, IDENTITY.as_ptr(), 1.0, BLEND, 3 * TILE, TILE, 65535, NORMAL), 1);
        gpu_engine_plan_open(plan, false);
        assert_eq!(gpu_engine_plan_row(plan, 0, -1, -1, -1, IDENTITY.as_ptr(), 1.0, BLEND, 3 * TILE, TILE, 65535, NORMAL), 1);
        assert_eq!(gpu_engine_plan_row(plan, 1, -1, -1, -1, OVER.as_ptr(), 1.0, NEAREST, 3 * TILE, TILE, 30000, MULTIPLY), 1);
        let closed = gpu_engine_plan_close_row(plan, -1, own.as_ptr(), 0, POSED.as_ptr(), 2.0, BLEND, 3 * TILE, TILE, 41000, SCREEN);
        assert_eq!(closed, 1);
        gpu_engine_plan_open(plan, false);
        assert_eq!(gpu_engine_plan_row(plan, 1, -1, -1, -1, IDENTITY.as_ptr(), 1.0, BLEND, 3 * TILE, TILE, 65535, NORMAL), 1);
        let closed = gpu_engine_plan_close_row(plan, 0, std::ptr::null(), -1, OVER.as_ptr(), 1.0, NEAREST, 3 * TILE, TILE, 50000, MULTIPLY);
        assert_eq!(closed, 1);
    }
    let sets = [
        TileSet { x0: 0, y0: 0, columns: 2, rows: 1, tiles: vec![Some(at[0]), Some(at[1])].into() },
        TileSet { x0: 1, y0: 0, columns: 1, rows: 1, tiles: vec![Some(at[2])].into() },
    ];
    let identity = map(IDENTITY, ResampleMode::Blend);
    let posed = ResampleMap::new(POSED, 2.0, ResampleMode::Blend, 3 * TILE, TILE).expect("lands");
    let steps = [
        row(0, None, None, identity, 65535, NORMAL),
        Step::Open,
        row(0, None, None, identity, 65535, NORMAL),
        row(1, None, None, map(OVER, ResampleMode::Nearest), 30000, MULTIPLY),
        Step::CloseRow {
            over: Over::Tiles(TileRect { x0: 0, y0: 0, columns: 2, rows: 1 }),
            map: posed,
            matrix: Some(0),
            opacity: 41000,
            mode: SCREEN,
        },
        Step::Open,
        row(1, None, None, identity, 65535, NORMAL),
        Step::CloseRow {
            over: Over::Chain(0),
            map: map(OVER, ResampleMode::Nearest),
            matrix: None,
            opacity: 50000,
            mode: MULTIPLY,
        },
    ];
    let chains = [Chained {
        ops: vec![Op::Colour(Colour::Matrix(matrix_words(&contrast).expect("held")))],
        rect: TileRect { x0: 0, y0: 0, columns: 3, rows: 1 },
        held: None,
    }];
    let matrices = [matrix_words(&warm).expect("held")];
    let built = ran(&pool, plan, [0, 0, 300, 120]).unwrap_or_else(|| panic!("{}", last_error()));
    // SAFETY: `plan` came from `gpu_engine_plan_new`.
    unsafe { gpu_engine_plan_free(plan) };
    assert_eq!(built, ran_in_rust(&pool, &sets, &[], &matrices, &chains, &steps, None));
}

// A buffer closed as a row whose pose lands nothing lays nothing, as such
// a row is left out: it is taken out with its steps — a buffer closed in it
// among them — and what came before it stays.
#[test]
fn a_buffer_closed_as_a_row_whose_pose_lands_nothing_is_taken_out() {
    let nowhere = [1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0];
    let own = [0, 0, 1, 1];
    let plan = planned();
    // SAFETY: `plan` is live; each array holds what its call reads.
    unsafe {
        gpu_engine_plan_solid(plan, 0xff00_00ff, 0, 0, 10, 10);
        gpu_engine_plan_open(plan, false);
        gpu_engine_plan_open(plan, false);
        gpu_engine_plan_row(plan, 0, -1, -1, -1, IDENTITY.as_ptr(), 1.0, BLEND, TILE, TILE, 65535, NORMAL);
        gpu_engine_plan_close(plan, 65535, NORMAL, -1, -1);
        gpu_engine_plan_row(plan, 0, -1, -1, -1, IDENTITY.as_ptr(), 1.0, BLEND, TILE, TILE, 65535, NORMAL);
        let closed = gpu_engine_plan_close_row(plan, -1, own.as_ptr(), -1, nowhere.as_ptr(), 1.0, BLEND, TILE, TILE, 65535, NORMAL);
        assert_eq!(closed, 0);
        assert!(matches!((&(&*plan).body.steps)[..], [Step::Solid { .. }]), "{:?}", &(&*plan).body.steps);
        gpu_engine_plan_free(plan);
    }
}

// What a row's close cannot add it refuses with a reason, adding nothing:
// a chain and tiles both or neither, tiles of no size there is, a sampling
// no mode has, no buffer open.
#[test]
fn what_a_row_s_close_refuses_says_why() {
    let (own, negative) = ([0, 0, 1, 1], [0, 0, -1, 1]);
    let plan = planned();
    let close = |chain, tiles: *const i32, sampling| {
        // SAFETY: `plan` is live; `tiles` is null or holds four words.
        unsafe {
            gpu_engine_plan_close_row(plan, chain, tiles, -1, IDENTITY.as_ptr(), 1.0, sampling, TILE, TILE, 65535, NORMAL)
        }
    };
    assert_eq!(close(-1, own.as_ptr(), BLEND), -1);
    assert!(last_error().contains("no buffer"), "{}", last_error());
    // SAFETY: `plan` is live.
    unsafe { gpu_engine_plan_open(plan, false) };
    assert_eq!(close(0, own.as_ptr(), BLEND), -1);
    assert!(last_error().contains("one"), "{}", last_error());
    assert_eq!(close(-1, std::ptr::null(), BLEND), -1);
    assert!(last_error().contains("one"), "{}", last_error());
    assert_eq!(close(-1, negative.as_ptr(), BLEND), -1);
    assert!(last_error().contains("-1 × 1"), "{}", last_error());
    assert_eq!(close(-1, own.as_ptr(), 2), -1);
    assert!(last_error().contains("sampling"), "{}", last_error());
    // SAFETY: `plan` is live, then freed.
    unsafe {
        assert!(matches!((&(&*plan).body.steps)[..], [Step::Open]));
        gpu_engine_plan_free(plan);
    }
}

/// A range's cover at the canvas pixel (x, y): soft, each byte its own,
/// with a hole.
fn cover(x: i32, y: i32) -> u8 {
    match (x - 60).abs() < 9 && y < 20 {
        true => 0,
        false => (x * 37 + y * 11).rem_euclid(256) as u8 | 1,
    }
}

// A range's mark built call by call — its mask made of the bytes the app
// holds, a byte a pixel row after row, a row of 203 of them padded to
// whole words — over a row, posed and pushed, composites as the same plan
// built in Rust under the same mask: each byte in its place, Blend's
// radius among the pose's fields.
#[test]
fn a_mark_built_call_by_call_composites_as_one_built_in_rust() {
    let (pool, at) = stored(&[tile(4, true), tile(5, true)]);
    let (left, top, width, height) = (5, 3, 203, 70);
    let bytes: Vec<u8> =
        (0..height).flat_map(|y| (0..width).map(move |x| cover(left + x, top + y))).collect();
    let shift = [3 << 16 | 0x8000, -(2 << 16)];
    let plan = planned();
    // SAFETY: the engine is live and `bytes` holds `width × height`.
    let mask = unsafe { gpu_engine_mask_new(rig().engine, bytes.as_ptr(), left, top, width as u32, height as u32) };
    assert!(!mask.is_null(), "{}", last_error());
    // SAFETY: `plan` and `mask` are live; each array holds what its call
    // reads.
    unsafe {
        set_on(plan, (0, 0, 2, 1), &[at[0].word(), at[1].word()]);
        gpu_engine_plan_row(plan, 0, -1, -1, -1, POSED.as_ptr(), 1.0, BLEND, 3 * TILE, TILE, 65535, NORMAL);
        let past = [0, 0, 260, 90];
        assert_eq!(
            gpu_engine_plan_mark(plan, POSED.as_ptr(), 2.0, BLEND, 3 * TILE, TILE, shift[0], shift[1], past.as_ptr()),
            1
        );
        assert_eq!(gpu_engine_plan_mask(plan, mask), 0);
    }
    let built = ran(&pool, plan, [0, 0, 300, 120]).unwrap_or_else(|| panic!("{}", last_error()));
    // SAFETY: neither is used again.
    unsafe {
        gpu_engine_plan_free(plan);
        gpu_engine_mask_free(mask);
    }
    let sets = [TileSet { x0: 0, y0: 0, columns: 2, rows: 1, tiles: vec![Some(at[0]), Some(at[1])].into() }];
    let posed = ResampleMap::new(POSED, 2.0, ResampleMode::Blend, 3 * TILE, TILE).expect("lands");
    let steps = [
        row(0, None, None, map(POSED, ResampleMode::Blend), 65535, NORMAL),
        Step::Mark { map: posed, shift, past: [0, 0, 260, 90] },
    ];
    let range = masked((left, top), (width as u32, height as u32), cover);
    let want = ran_in_rust(&pool, &sets, &[], &[], &[], &steps, Some(&range.mask()));
    assert_eq!(built, want);
    // Not evidence — that the mark lays something over the row at all.
    assert_ne!(want, ran_in_rust(&pool, &sets, &[], &[], &[], &steps[..1], None));
}

// A mark whose pose lands nothing lays nothing, as such a row: it is left
// out.
#[test]
fn a_mark_whose_pose_lands_nothing_is_left_out() {
    let nowhere = [1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0];
    let plan = planned();
    // SAFETY: `plan` is live and `nowhere` holds nine; then it is freed.
    unsafe {
        assert_eq!(gpu_engine_plan_mark(plan, nowhere.as_ptr(), 1.0, BLEND, TILE, TILE, 0, 0, std::ptr::null()), 0);
        assert!((&*plan).body.steps.is_empty());
        gpu_engine_plan_free(plan);
    }
}

// What a mark's calls cannot do they refuse with a reason: a mask of no
// pixel, a second mask for one plan — the first kept —, a sampling no mode
// has.
#[test]
fn what_a_mark_refuses_says_why() {
    let bytes = [255u8; 4];
    // SAFETY: the engine is live and `bytes` holds what each call reads.
    let none = unsafe { gpu_engine_mask_new(rig().engine, bytes.as_ptr(), 0, 0, 0, 4) };
    assert!(none.is_null());
    assert!(last_error().contains("no pixel"), "{}", last_error());
    // SAFETY: as above.
    let (mask, other) = unsafe {
        (
            gpu_engine_mask_new(rig().engine, bytes.as_ptr(), 0, 0, 2, 2),
            gpu_engine_mask_new(rig().engine, bytes.as_ptr(), 9, 9, 4, 1),
        )
    };
    assert!(!mask.is_null() && !other.is_null(), "{}", last_error());
    let plan = planned();
    // SAFETY: every pointer is live and `IDENTITY` holds nine; then each is
    // freed.
    unsafe {
        assert_eq!(gpu_engine_plan_mask(plan, mask), 0);
        assert_eq!(gpu_engine_plan_mask(plan, other), -1);
        assert!(last_error().contains("one mask"), "{}", last_error());
        assert_eq!((&*plan).body.mask.as_ref().map(|kept| kept.at), Some((0, 0)));
        assert_eq!(gpu_engine_plan_mark(plan, IDENTITY.as_ptr(), 1.0, 2, TILE, TILE, 0, 0, std::ptr::null()), -1);
        assert!(last_error().contains("sampling"), "{}", last_error());
        assert!((&*plan).body.steps.is_empty());
        gpu_engine_plan_free(plan);
        gpu_engine_mask_free(mask);
        gpu_engine_mask_free(other);
    }
}

// A plug-in's step names the plan's tile sets: the rows its read keeps,
// by slot, and what its put lays — a set the plan has not is refused, by
// its number, and adds no op.
#[test]
fn a_read_and_a_put_name_the_plans_tile_sets() {
    let plan = planned();
    // SAFETY: `plan` and `read` are live; each slice holds what its count
    // says.
    unsafe {
        let set = set_on(plan, (0, 0, 1, 1), &[NO_TILE]);
        let chain = gpu_engine_plan_chain(plan, 0, 0, 1, 1);
        let read = gpu_engine_chain_read_new(first_engine());
        assert_eq!(gpu_engine_plan_chain_read(plan, chain, read, [set, set].as_ptr(), 2, -1, false), 0);
        assert_eq!(gpu_engine_plan_chain_put(plan, chain, set), 0);
        assert_eq!(gpu_engine_plan_chain_put(plan, chain, set + 1), -1);
        assert_eq!(last_error(), "no tile set 1 of 1");
        assert_eq!(gpu_engine_plan_chain_read(plan, chain, read, [set, set + 1].as_ptr(), 2, -1, false), -1);
        assert_eq!(last_error(), "no tile set 1 of 1");
        match &(&(&*plan).body.chains)[0].ops[..] {
            [(Op::Read { rows, .. }, None), (Op::Put(Put::Landed(put)), None)] => {
                assert_eq!(rows, &[set, set]);
                assert_eq!(*put, set);
            }
            _ => panic!("chain 0 holds other than its read and its put"),
        }
        gpu_engine_chain_read_free(read);
        gpu_engine_plan_free(plan);
    }
}

// A lens's read names the plan's blur map as the lens would, and reads it
// as the plan lays its chains; a map the plan has not is refused, by its
// number, and adds no op.
#[test]
fn a_lens_s_read_reads_the_plans_blur_map() {
    let plan = planned();
    // SAFETY: `plan` and `read` are live; no slice is read.
    unsafe {
        let chain = gpu_engine_plan_chain(plan, 0, 0, 1, 1);
        let map = gpu_engine_plan_map_drawn(plan, 0, 2, 90.0, true);
        let read = gpu_engine_chain_read_new(first_engine());
        assert_eq!(gpu_engine_plan_chain_read(plan, chain, read, std::ptr::null(), 0, map + 1, true), -1);
        assert_eq!(last_error(), "no blur map 1");
        assert_eq!(gpu_engine_plan_chain_read(plan, chain, read, std::ptr::null(), 0, map, true), 0);
        match &(*plan).chained()[0].ops[..] {
            [Op::Read {
                map: Some(BlurMap { tiles: MapTiles::Drawn([]), channel: MapChannel::Blue, focus }),
                unrounded: true,
                ..
            }] => assert_eq!((focus.focal, focus.inverts), (90.0, true)),
            _ => panic!("chain 0 holds other than its lens's read of map 0"),
        }
        gpu_engine_chain_read_free(read);
        gpu_engine_plan_free(plan);
    }
}

/// A plan of one row laying the tiles at `at` side by side, whole and
/// unposed, on `engine`, and the pixels they cover.
///
/// # Safety
/// `engine` is live; the plan is let go of once.
unsafe fn side_by_side(engine: &Engine, at: &[TileAt]) -> (*mut Planned, [i32; 4]) {
    let (words, count) = (at.iter().map(|at| at.word()).collect::<Vec<_>>(), at.len() as u32);
    // SAFETY: the engine is live, and each array holds what its call reads.
    unsafe {
        let plan = gpu_engine_plan_new(engine);
        set_on(plan, (0, 0, count, 1), &words);
        gpu_engine_plan_row(plan, 0, -1, -1, -1, IDENTITY.as_ptr(), 1.0, BLEND, count * TILE, TILE, 65535, NORMAL);
        (plan, [0, 0, (count * TILE) as i32, TILE as i32])
    }
}

/// `screen` shown whole, a canvas pixel a pixel, by the C ABI — and, for
/// `in_rust`, a screen composed of `plan` in Rust shown so: told by
/// nothing, every tile of it made.
struct Shown<'a> {
    engine: &'a Engine,
    composite: &'a Composite,
    extent: [i32; 4],
}

impl Shown<'_> {
    const CAMERA: [f64; 6] = [1.0, 0.0, 0.0, 0.0, 1.0, 0.0];

    fn rect(&self) -> [u32; 4] {
        [0, 0, self.extent[2] as u32, self.extent[3] as u32]
    }

    fn surface(&self) -> wgpu::Texture {
        surface_on(self.engine, (self.extent[2] as u32, self.extent[3] as u32), wgpu::TextureFormat::Rgba8Unorm)
    }

    /// # Safety
    /// `screen` is live, made on the engine.
    unsafe fn by_the_abi(&self, screen: *const Arc<ScreenAndBytes>) -> Vec<u8> {
        let (texture, rect) = (self.surface(), self.rect());
        // SAFETY: `screen` is live, made on the engine.
        unsafe { shown_alone(screen, self.composite, self.engine, &Self::CAMERA, &[], &texture, rect) };
        done_here(self.engine).expect("shown");
        self.engine.read_texture(&texture).expect("read the surface back")
    }

    fn in_rust(&self, pool: &Pool, plan: &Planned) -> Vec<u8> {
        let widest = self.composite.widest();
        let mut screen = Screen::new(self.extent, 1.0).expect("screen");
        plan.laid(pool, |laid| screen.compose(self.engine, self.composite, laid, self.extent, widest)).expect("compose");
        let texture = self.surface();
        let camera = Camera { inverse: Self::CAMERA, mode: ResampleMode::Nearest };
        screen.show(self.engine, self.composite, camera, &texture, self.rect(), widest).expect("show");
        self.engine.read_texture(&texture).expect("read the surface back")
    }
}

// Two screens composed call by call of one plan hold one tile for the same
// input (F-610): the second weighs nothing, and shows what a screen of the
// plan made whole in Rust shows — as does a third composed over the first
// as its film, every tile of it fresh; the first let go, its tiles are
// counted as nobody's own for as long as another holds them. On an engine
// of its own: the tests' one keeps every test's pictures.
#[test]
fn screens_composed_of_the_same_hold_one_tile_weighed_once() {
    let engine = an_engine_of_its_own();
    let composite = Composite::new(&engine).expect("its executor");
    let mut pool = Pool::new(&engine, u64::MAX).expect("pool");
    let cel = pool.cel();
    let at = pool.store(&engine, cel, &[&tile(21, true), &tile(22, false)]).expect("store");
    // SAFETY: the engine is live through every call, and what is made on
    // it is let go of once.
    unsafe {
        let (plan, extent) = side_by_side(&engine, &at);
        let shown = Shown { engine: &engine, composite: &composite, extent };
        let screens = [(); 2].map(|()| gpu_engine_screen_new(&engine, extent.as_ptr(), 1.0));
        for screen in screens {
            gpu_engine_screen_compose(screen, &composite, &engine, &pool, plan, extent.as_ptr());
        }
        done_here(&engine).expect("composed");
        let weighed = || {
            let unowned = gpu_engine_pictures_unowned_bytes(&engine);
            [gpu_engine_screen_bytes(screens[0]), gpu_engine_screen_bytes(screens[1]), unowned].map(|bytes| bytes / TILE_BYTES)
        };
        assert_eq!(weighed(), [2, 0, 0], "the second holds the first's two, and weighs none");
        assert!(shown.by_the_abi(screens[1]) == shown.in_rust(&pool, &*plan), "against it made whole");
        let over = gpu_engine_screen_new(&engine, extent.as_ptr(), 1.0);
        gpu_engine_screen_compose_over(over, screens[0], &composite, &engine, &pool, plan, extent.as_ptr());
        done_here(&engine).expect("composed over");
        assert_eq!(gpu_engine_screen_bytes(over), 0, "over a film, a fresh tile made of the same is held as well");
        assert!(shown.by_the_abi(over) == shown.in_rust(&pool, &*plan), "against it made whole");
        gpu_engine_screen_free(over);
        gpu_engine_screen_free(screens[0]);
        done_here(&engine).expect("let go");
        // ⚠️The second alone, and not [weighed]: that asks the first too,
        // freed — a read of freed memory, which Windows read on and Linux
        // faulted on (card release-2026-11-24).
        let held = (gpu_engine_screen_bytes(screens[1]), gpu_engine_pictures_unowned_bytes(&engine));
        assert_eq!(
            (held.0 / TILE_BYTES, held.1 / TILE_BYTES),
            (0, 2),
            "the first let go: its two are nobody's own, held still"
        );
        gpu_engine_screen_free(screens[1]);
        done_here(&engine).expect("let go");
        assert_eq!(gpu_engine_pictures_unowned_bytes(&engine), 0, "nobody holds them");
        gpu_engine_plan_free(plan);
    }
}

// The effect chains made ready measure the engine's pace too, and what a
// step costs the pass that takes any plan — by that pass, no plan's own
// asked for: a chain's first lens blur, in a body handed over unwaited,
// waits for no probe of either (`gpu_engine_composite_chains`). On an engine of its own: the tests'
// one is measured by whichever test asks first.
#[test]
fn the_chains_made_ready_measure_the_engines_pace() {
    let engine = an_engine_of_its_own();
    let composite = Composite::new(&engine).expect("its executor");
    assert_eq!(engine.plugin_pace.get(), None, "a fresh engine's is unmeasured");
    // SAFETY: both are live through the call.
    unsafe { gpu_engine_composite_chains(&composite, &engine) };
    assert!(engine.plugin_pace.get().is_some(), "{}", last_error());
    let full = Compiled::full(None, composite.pages.per_pass());
    assert!(composite.passes.charges(full).is_some_and(|charges| charges > 0), "{}", last_error());
    assert!(composite.passes.asked_for().is_empty(), "{:?}", composite.passes.asked_for());
}

// A bake's engine makes every kernel the app's makes ready with its chains,
// the probe's among them, and runs none to time it: a kernel it left out
// would be compiled as the app launches, and on a build machine with no GPU
// what is timed ended the process (card the-arm64-bake-ends-before-its-
// test-does, 2026-12-22).
#[test]
fn the_chains_a_bake_makes_ready_are_the_apps_and_time_nothing() {
    let made = |bakes: bool| {
        let mut engine = an_engine_of_its_own();
        engine.bakes = bakes;
        let composite = Composite::new(&engine).expect("its executor");
        // SAFETY: both are live through the call.
        unsafe { gpu_engine_composite_chains(&composite, &engine) };
        let full = Compiled::full(None, composite.pages.per_pass());
        let timed = (engine.plugin_pace.get().is_some(), composite.passes.charges(full).is_some());
        let mut compiles = [0; 6];
        // SAFETY: live, and six words.
        unsafe { gpu_engine_compiles(&engine, compiles.as_mut_ptr()) };
        (compiles[0], timed)
    };
    let ((baked, bake_timed), (apps, app_timed)) = (made(true), made(false));
    assert_eq!((bake_timed, app_timed), ((false, false), (true, true)), "{}", last_error());
    assert_eq!(baked, apps, "a kernel of the app's the bake does not make");
}

// A plan's chains run alone keep what a plug-in's read of them keeps as a
// screen composed of the plan keeps it, and composite nothing: no picture
// is made of them. On an engine of its own: the tests' one keeps every
// test's pictures.
#[test]
fn chains_run_alone_read_as_a_compose_reads_and_make_no_picture() {
    let engine = an_engine_of_its_own();
    let composite = Composite::new(&engine).expect("its executor");
    let mut pool = Pool::new(&engine, u64::MAX).expect("pool");
    let cel = pool.cel();
    let at = pool.store(&engine, cel, &[&tile(21, true), &tile(22, false)]).expect("store");
    let words: Vec<u32> = at.iter().map(|at| at.word()).collect();
    let extent = [0, 0, 2 * TILE as i32, TILE as i32];
    // SAFETY: the engine is live through every call, each array holds what
    // its call reads, and what is made on the engine is let go of once.
    unsafe {
        // The two tiles side by side as a row, through a chain that reads.
        let reading = |read| {
            let plan = gpu_engine_plan_new(&engine);
            set_on(plan, (0, 0, 2, 1), &words);
            let chain = gpu_engine_plan_chain(plan, 0, 0, 2, 1);
            assert_eq!(gpu_engine_plan_chain_read(plan, chain, read, std::ptr::null(), 0, -1, false), 0);
            let (inverse, size) = (IDENTITY.as_ptr(), (2 * TILE, TILE));
            gpu_engine_plan_row(plan, 0, -1, -1, chain as i32, inverse, 1.0, BLEND, size.0, size.1, 65535, NORMAL);
            plan
        };
        let pixels = |read: *const ChainRead| {
            let mut out = vec![0u8; 2 * TILE_BYTES as usize];
            let read = gpu_engine_chain_read_pixels(&engine, read, extent.as_ptr(), -1, out.as_mut_ptr(), out.len());
            assert!(read, "{}", last_error());
            out
        };
        let alone = gpu_engine_chain_read_new(&engine);
        let ran = reading(alone);
        gpu_engine_composite_run_chains(&composite, &engine, &pool, ran, extent.as_ptr());
        done_here(&engine).expect("run");
        assert_eq!(gpu_engine_pictures_bytes(&engine), 0, "no picture made");
        let composed = gpu_engine_chain_read_new(&engine);
        let laid = reading(composed);
        let screen = gpu_engine_screen_new(&engine, extent.as_ptr(), 1.0);
        gpu_engine_screen_compose(screen, &composite, &engine, &pool, laid, extent.as_ptr());
        done_here(&engine).expect("composed");
        assert_eq!(gpu_engine_screen_bytes(screen), 2 * TILE_BYTES, "the premise: a compose makes one");
        assert_ne!(gpu_engine_pictures_bytes(&engine), 0, "on the pictures' pages");
        let kept = pixels(alone);
        assert!(kept.iter().any(|&byte| byte != 0), "the premise: the row's pixels");
        assert!(kept == pixels(composed), "as the compose's read keeps them");
        gpu_engine_screen_free(screen);
        for plan in [ran, laid] {
            gpu_engine_plan_free(plan);
        }
        for read in [alone, composed] {
            gpu_engine_chain_read_free(read);
        }
        done_here(&engine).expect("let go");
    }
}

// A plan run for its chains alone is checked as a walk of it is: one that
// names a chain it has not is refused by why, and nothing is run of it.
#[test]
fn chains_run_alone_of_a_plan_that_names_no_such_chain_are_refused_by_why() {
    let (engine, composite) = (rig().engine, &rig().composite);
    let pool = Pool::new(engine, u64::MAX).expect("pool");
    let extent = [0, 0, TILE as i32, TILE as i32];
    // SAFETY: the engine is live, each array holds what its call reads, and
    // the plan is let go of once.
    unsafe {
        let plan = gpu_engine_plan_new(engine);
        set_on(plan, (0, 0, 1, 1), &[NO_TILE]);
        gpu_engine_plan_row(plan, 0, -1, -1, 3, IDENTITY.as_ptr(), 1.0, BLEND, TILE, TILE, 65535, NORMAL);
        gpu_engine_composite_run_chains(composite, engine, &pool, plan, extent.as_ptr());
        let refused = done_here(engine).expect_err("refused");
        assert!(refused.contains("step 0 runs effect chain 3 of 0"), "{refused}");
        gpu_engine_plan_free(plan);
    }
}

// A screen no body comes to after a rest weighs its picture as it lies
// all the same (F-610): of two composed of the same, the one that made
// the tiles tells what the pool keeps made for them once the rest's folds
// are through — by the C ABI alone, as the app's budgets read it —, and
// let go, they are nobody's own as they lie. On an engine of its own, its
// pictures on pages of two tiles: the picture fills a page, and a rest
// folds every tile of it.
#[test]
fn a_screen_is_weighed_as_its_tiles_lie_once_a_rest_s_folds_are_through() {
    let engine = an_engine_of_its_own();
    engine.pictures.paged_by(2);
    let composite = Composite::new(&engine).expect("its executor");
    let mut pool = Pool::new(&engine, u64::MAX).expect("pool");
    let cel = pool.cel();
    let (a, b) = (folded_tests::tile(21, 1), folded_tests::tile(22, 2));
    let at = pool.store(&engine, cel, &[&a, &b]).expect("store");
    engine.on_thread(|| Fold::new(&engine)).expect("the fold's kernels");
    // SAFETY: the engine is live through every call, and what is made on
    // it is let go of once.
    unsafe {
        let (plan, extent) = side_by_side(&engine, &at);
        let screens = [(); 2].map(|()| gpu_engine_screen_new(&engine, extent.as_ptr(), 1.0));
        for screen in screens {
            gpu_engine_screen_compose(screen, &composite, &engine, &pool, plan, extent.as_ptr());
        }
        done_here(&engine).expect("composed");
        let weighed = || screens.map(|screen| gpu_engine_screen_bytes(screen));
        assert_eq!(weighed(), [2 * TILE_BYTES, 0], "the premise: as they were made");
        let rest = folded_tests::numbered();
        gpu_engine_pictures_rest(&engine, Listener::of(folded_tests::told), rest);
        let told = folded_tests::told_within(rest, A_REST_S_FOLDS);
        assert_eq!(told, Some(true), "the rest tells its caller the pictures were weighed again");
        let folded = engine.pictures.held_bytes();
        assert!(folded < TILE_BYTES, "the premise: both fold small, their page away — {folded}");
        assert_eq!(weighed(), [folded, 0], "told by the rest, no body come to it");
        gpu_engine_screen_free(screens[0]);
        done_here(&engine).expect("let go");
        let nobody_s = gpu_engine_pictures_unowned_bytes(&engine);
        assert_eq!((gpu_engine_screen_bytes(screens[1]), nobody_s), (0, folded), "nobody's own, as they lie");
        gpu_engine_screen_free(screens[1]);
        gpu_engine_plan_free(plan);
        done_here(&engine).expect("let go");
    }
}

// A plan is weighed call by call as the tiles a screen composed of it then
// comes to weigh (F-610), on the engine's thread in its turn: nothing is
// weighed as the call returns; with nothing kept, every tile of it; behind
// a compose of the same handed over before it — still on its way as the
// weigh is called —, none, that picture kept by the time it is weighed;
// and the screen let go, every tile again. On an engine of its own: the
// tests' one keeps every test's pictures.
#[test]
fn a_plan_is_weighed_on_the_engines_thread_behind_what_was_composed_before_it() {
    let engine = an_engine_of_its_own();
    let composite = Composite::new(&engine).expect("its executor");
    let mut pool = Pool::new(&engine, u64::MAX).expect("pool");
    let cel = pool.cel();
    let at = pool.store(&engine, cel, &[&tile(21, true), &tile(22, false)]).expect("store");
    // What is handed over from here waits behind this, in its order, till
    // what it returns is sent to.
    let held = |engine: &Engine| {
        let (open, shut) = std::sync::mpsc::channel::<()>();
        engine.posted(move || shut.recv().ok());
        open
    };
    // SAFETY: the engine is live through every call, and what is made on
    // it is let go of once.
    unsafe {
        let (plan, extent) = side_by_side(&engine, &at);
        let told = || std::mem::take(&mut *WEIGHS_TOLD.lock().unwrap_or_else(PoisonError::into_inner));
        assert_eq!(gpu_engine_plan_weighed(plan), -1, "before any weigh");
        let open = held(&engine);
        gpu_engine_plan_weigh(plan, &engine, &pool, extent.as_ptr(), Listener::of(told_a_weigh), 7);
        assert_eq!((gpu_engine_plan_weighed(plan), told()), (-1, vec![]), "nothing is weighed on its caller's thread");
        open.send(()).expect("the engine's thread waits");
        done_here(&engine).expect("weighed");
        assert_eq!((gpu_engine_plan_weighed(plan), told()), (2, vec![(7, true)]), "nothing kept: its two tiles");
        let screen = gpu_engine_screen_new(&engine, extent.as_ptr(), 1.0);
        let open = held(&engine);
        gpu_engine_screen_compose(screen, &composite, &engine, &pool, plan, extent.as_ptr());
        gpu_engine_plan_weigh(plan, &engine, &pool, extent.as_ptr(), Listener::of(told_a_weigh), 8);
        assert_eq!(gpu_engine_screen_bytes(screen), 0, "premise: the compose is on its way still");
        open.send(()).expect("the engine's thread waits");
        done_here(&engine).expect("composed and weighed");
        assert_eq!(gpu_engine_screen_bytes(screen), 2 * TILE_BYTES, "premise: the picture is kept");
        assert_eq!(
            (gpu_engine_plan_weighed(plan), told()),
            (0, vec![(8, true)]),
            "behind the compose: its picture's tiles are held"
        );
        gpu_engine_screen_free(screen);
        gpu_engine_plan_weigh(plan, &engine, &pool, extent.as_ptr(), Listener::of(told_a_weigh), 9);
        done_here(&engine).expect("let go and weighed");
        assert_eq!((gpu_engine_plan_weighed(plan), told()), (2, vec![(9, true)]), "its picture let go: made again");
        gpu_engine_plan_free(plan);
        done_here(&engine).expect("let go");
    }
}

extern "C" fn told_nothing(_: u64, _: bool) {}

/// The weighs told, each by its number and whether it weighed: what the
/// engine's thread calls ([`gpu_engine_plan_weigh`]).
static WEIGHS_TOLD: Mutex<Vec<(u64, bool)>> = Mutex::new(Vec::new());

extern "C" fn told_a_weigh(number: u64, weighed: bool) {
    WEIGHS_TOLD.lock().unwrap_or_else(PoisonError::into_inner).push((number, weighed));
}

// A compose is told by the pool's stamps as they stood when it was called
// (🚨 on `gpu_engine_screen_compose`): a slot it names, let go and stored
// into again before it runs — the store's put handed over behind it, as
// the app's is —, is read as it was. The compose called after the store,
// of the same plan, is told apart from it and shows the tile stored: told
// by the stamps as they stand when each runs, both would be the one tile.
#[test]
fn a_compose_is_told_by_the_stamps_as_it_was_called() {
    let engine = an_engine_of_its_own();
    let composite = Composite::new(&engine).expect("its executor");
    let mut pool = Pool::new(&engine, u64::MAX).expect("pool");
    let cel = pool.cel();
    let at = pool.store(&engine, cel, &[&tile(31, true)]).expect("store");
    let next = tile(32, true);
    // SAFETY: the engine is live through every call, what is made on it is
    // let go of once, and `next` outlives the store's put.
    unsafe {
        let (plan, extent) = side_by_side(&engine, &at);
        let shown = Shown { engine: &engine, composite: &composite, extent };
        let screens = [(); 2].map(|()| gpu_engine_screen_new(&engine, extent.as_ptr(), 1.0));
        let before = shown.in_rust(&pool, &*plan);
        // The engine's thread held: what is handed over from here waits
        // behind this, in its order.
        let (open, shut) = std::sync::mpsc::channel::<()>();
        engine.posted(move || shut.recv().ok());
        gpu_engine_screen_compose(screens[0], &composite, &engine, &pool, plan, extent.as_ptr());
        assert!(gpu_engine_pool_release(&mut pool, at[0].page, at[0].slot));
        let (mut page, mut slot) = (u16::MAX, u16::MAX);
        let tiles = [next.as_ptr()];
        let stored = gpu_engine_pool_store(&mut pool, &engine, cel.0, tiles.as_ptr(), 1, &mut page, &mut slot, Listener::of(told_nothing), 0);
        assert_eq!((stored, page, slot), (1, at[0].page, at[0].slot), "premise: the slot let go is handed out again");
        gpu_engine_screen_compose(screens[1], &composite, &engine, &pool, plan, extent.as_ptr());
        open.send(()).expect("the engine's thread waits");
        done_here(&engine).expect("composed");
        let after = shown.in_rust(&pool, &*plan);
        assert!(before != after, "premise: the two tiles differ");
        assert!(shown.by_the_abi(screens[0]) == before, "the first: the tile as it was when it was called");
        assert!(shown.by_the_abi(screens[1]) == after, "the second: the tile stored since");
        assert_eq!(screens.map(|screen| gpu_engine_screen_bytes(screen)), [TILE_BYTES; 2], "each its own tile");
        for screen in screens {
            gpu_engine_screen_free(screen);
        }
        gpu_engine_plan_free(plan);
        done_here(&engine).expect("let go");
    }
}

/// What [`gpu_engine_screens_apart`] tells of `screen` against `other`:
/// the box written, none where it is false.
fn apart(
    screen: *const Arc<ScreenAndBytes>,
    other: *const Arc<ScreenAndBytes>,
) -> Option<[i32; 4]> {
    let mut told = [7; 4];
    // SAFETY: both are live screens of the tests', and `told` holds four
    // words.
    unsafe { gpu_engine_screens_apart(screen, other, told.as_mut_ptr()) }.then_some(told)
}

// Two screens are told apart where they hold a tile at other slots: the
// same plan composed on each is held at the same slots (F-610), and a tile
// of another cel at another — the box round it, within their pixels. Not
// told while a compose of either is handed over and not yet through, nor
// while one is in a lay's hands — the show that asks waits for neither —,
// nor of screens over other pixels or one nothing is composed on; told
// beside a show, which only reads them.
#[test]
fn two_screens_are_told_apart_by_the_slots_they_hold_their_tiles_at() {
    let engine = an_engine_of_its_own();
    let composite = Composite::new(&engine).expect("its executor");
    let mut pool = Pool::new(&engine, u64::MAX).expect("pool");
    let cel = pool.cel();
    let cels = [tile(41, true), tile(42, true), tile(43, true)];
    let at = pool.store(&engine, cel, &[&cels[0], &cels[1], &cels[2]]).expect("store");
    let side = TILE as i32;
    // The middle tile, of a row of three.
    let middle = [side, 0, 2 * side, side];
    // SAFETY: the engine is live through every call, what is made on it is
    // let go of once, and each array holds what its call reads.
    unsafe {
        let (one, extent) = side_by_side(&engine, &[at[0], at[1], at[0]]);
        let (other, _) = side_by_side(&engine, &[at[0], at[2], at[0]]);
        // Of the same row, over pixels a part of a tile in from each edge.
        let inset = [5, 3, 3 * side - 7, side - 1];
        let screens = [extent, extent, extent, inset, inset]
            .map(|over| gpu_engine_screen_new(&engine, over.as_ptr(), 1.0));
        assert_eq!(apart(screens[0], screens[1]), None, "nothing composed on either");
        for (screen, plan) in screens.into_iter().zip([one, other, one, one, other]) {
            let over = if screen == screens[3] || screen == screens[4] { inset } else { extent };
            gpu_engine_screen_compose(screen, &composite, &engine, &pool, plan, over.as_ptr());
        }
        done_here(&engine).expect("composed");
        let none = Some([0; 4]);
        assert_eq!(apart(screens[0], screens[2]), none, "the same plan: every tile at its slot");
        assert_eq!(apart(screens[0], screens[0]), none, "itself");
        assert_eq!(apart(screens[0], screens[1]), Some(middle), "the tile of another cel");
        assert_eq!(apart(screens[1], screens[0]), Some(middle), "either way round");
        let within = [side, 3, 2 * side, side - 1];
        assert_eq!(apart(screens[3], screens[4]), Some(within), "within its pixels");
        assert_eq!(apart(screens[0], screens[3]), None, "over other pixels");

        // The engine's thread held: what is handed over from here waits
        // behind this, in its order.
        let (open, shut) = std::sync::mpsc::channel::<()>();
        engine.posted(move || shut.recv().ok());
        gpu_engine_screen_compose(screens[2], &composite, &engine, &pool, other, extent.as_ptr());
        assert_eq!(apart(screens[0], screens[2]), None, "a compose of it handed over");
        assert_eq!(apart(screens[2], screens[0]), None, "either way round");
        assert_eq!(apart(screens[0], screens[1]), Some(middle), "two neither is laid on");
        open.send(()).expect("the engine's thread waits");
        done_here(&engine).expect("composed");
        assert_eq!(apart(screens[0], screens[2]), Some(middle), "through: of the plan laid last");

        (*screens[1]).with(|_| {
            assert_eq!(apart(screens[0], screens[1]), None, "in a lay's hands");
        });
        assert_eq!(apart(screens[0], screens[1]), Some(middle), "let go of");
        let shown = (*screens[1]).kept();
        assert_eq!(apart(screens[0], screens[1]), Some(middle), "read beside a show");
        drop(shown);

        for screen in screens {
            gpu_engine_screen_free(screen);
        }
        gpu_engine_plan_free(one);
        gpu_engine_plan_free(other);
        done_here(&engine).expect("let go");
    }
}

/// A plan of one set — `words`, three tiles in a row — laid as it is.
fn a_row_of_three(words: &[u32]) -> *mut Planned {
    let plan = planned();
    // SAFETY: `plan` is live; each array holds what its call reads.
    unsafe {
        set_on(plan, (0, 0, 3, 1), words);
        gpu_engine_plan_row(plan, 0, -1, -1, -1, IDENTITY.as_ptr(), 1.0, BLEND, 3 * TILE, TILE, 65535, NORMAL);
    }
    plan
}

/// `plan` composed unwaited on a screen of its own over `extent`, as the
/// camera that sees all of it shows it.
fn composed_and_shown(pool: &Pool, plan: *const Planned, extent: [i32; 4]) -> Vec<u8> {
    let (engine, composite) = (rig().engine, &rig().composite);
    let camera = [6.0, 0.0, 0.0, 0.0, 2.5, 0.0];
    let (size, rect) = ((64, 48), [0u32, 0, 64, 48]);
    let shown = surface(size, wgpu::TextureFormat::Rgba8Unorm);
    // SAFETY: every pointer is live and made on `engine`; each array holds
    // what its call reads; the screen is used by nothing after.
    unsafe {
        let screen = gpu_engine_screen_new(first_engine(), extent.as_ptr(), 1.0);
        assert!(!screen.is_null(), "{}", last_error());
        gpu_engine_screen_compose(screen, composite, engine, pool, plan, extent.as_ptr());
        shown_alone(screen, composite, engine, &camera, &[], &shown, rect);
        done_here(engine).expect("composed and shown");
        gpu_engine_screen_free(screen);
    }
    engine.read_texture(&shown).expect("the screen shown")
}

// A plan laid again over other sets is the one built over them — its rows,
// its matrix and its chain as they are —, and the one it was laid from is
// what it was, whichever of the two goes first.
#[test]
fn a_plan_laid_again_is_the_one_built_over_its_sets() {
    let engine = rig().engine;
    let tiles = [tile(1, true), tile(2, false), tile(3, false), tile(4, true)];
    let (pool, at) = stored(&tiles);
    let words: Vec<u32> = at.iter().map(|&at| at.word()).collect();
    let extent = [0, 0, 3 * TILE as i32, TILE as i32];
    let turned: [f64; 20] = std::array::from_fn(|at| if matches!(at, 1 | 5 | 12 | 18) { 1.0 } else { 0.0 });
    // A row under one seen through, which goes by a chain and a matrix.
    let over = |under: &[u32], seen: &[u32]| {
        let plan = planned();
        // SAFETY: `plan` is live; each array holds what its call reads.
        unsafe {
            set_on(plan, (0, 0, 3, 1), under);
            set_on(plan, (1, 0, 2, 1), seen);
            assert_eq!(gpu_engine_plan_matrix(plan, turned.as_ptr()), 0);
            assert_eq!(gpu_engine_plan_chain(plan, 0, 0, 3, 1), 0);
            assert_eq!(gpu_engine_plan_chain_matrix(plan, 0, turned.as_ptr()), 0);
            for (set, chain, opacity) in [(0, -1, 65535), (1, 0, 40000)] {
                let (matrix, map) = (set as i32 - 1, IDENTITY.as_ptr());
                gpu_engine_plan_row(plan, set, matrix, -1, chain, map, 1.0, BLEND, 3 * TILE, TILE, opacity, NORMAL);
            }
        }
        plan
    };
    let first = over(&words[..3], &words[1..3]);
    let built = over(&[NO_TILE, words[3], words[0]], &words[1..3]);
    let (before, want) = (ran(&pool, first, extent).expect("run"), ran(&pool, built, extent).expect("run"));
    assert!(before != want, "the premise: the sets tell");
    // SAFETY: every pointer is live till its free; nothing adds to a plan
    // laid again.
    unsafe {
        let sets = [
            gpu_engine_tile_set_new(0, 0, 3, 1, [NO_TILE, words[3], words[0]].as_ptr()),
            gpu_engine_tile_set_new(1, 0, 2, 1, words[1..3].as_ptr()),
        ];
        let named = sets.map(|set| set.cast_const());
        assert!(gpu_engine_plan_again(first_engine(), first, named.as_ptr(), 1).is_null());
        assert!(last_error().contains("2 tile sets"), "{}", last_error());
        let again = gpu_engine_plan_again(first_engine(), first, named.as_ptr(), 2);
        let after = gpu_engine_plan_again(first_engine(), again, named.as_ptr(), 2);
        for set in sets {
            gpu_engine_tile_set_free(set);
        }
        assert!(ran(&pool, again, extent).as_ref() == Some(&want), "laid again");
        assert!(ran(&pool, first, extent).as_ref() == Some(&before), "what it was laid from");
        gpu_engine_plan_free(first);
        gpu_engine_plan_free(again);
        done_here(engine).expect("let go");
        assert!(ran(&pool, after, extent).as_ref() == Some(&want), "laid again from that, both gone");
        gpu_engine_plan_free(after);
        gpu_engine_plan_free(built);
    }
}

// A set the app keeps is laid by every plan it is named to, though the app
// lets go of it with the last on its way: as a set of its own words is, and
// where its tiles lie once they have moved between two plans.
#[test]
fn a_set_the_app_keeps_is_laid_by_plan_after_plan() {
    let engine = rig().engine;
    let tiles = [folded_tests::tile(1, 2), folded_tests::tile(2, 16), tile(3, true)];
    let (mut pool, at) = stored(&tiles);
    let words: Vec<u32> = at.iter().map(|&at| at.word()).collect();
    let extent = [0, 0, 3 * TILE as i32, TILE as i32];
    let of_its_words = a_row_of_three(&words);
    let want = ran(&pool, of_its_words, extent).expect("run");
    // SAFETY: `words` holds a word a tile.
    let set = unsafe { gpu_engine_tile_set_new(0, 0, 3, 1, words.as_ptr()) };
    let plans = [planned(), planned()];
    for plan in plans {
        // SAFETY: `plan` and `set` are live; the pose holds nine numbers.
        unsafe {
            assert_eq!(gpu_engine_plan_set(plan, set), 0);
            gpu_engine_plan_row(plan, 0, -1, -1, -1, IDENTITY.as_ptr(), 1.0, BLEND, 3 * TILE, TILE, 65535, NORMAL);
        }
    }
    assert!(ran(&pool, plans[0], extent).as_ref() == Some(&want), "the first plan");
    // SAFETY: neither is used by the app again.
    unsafe {
        gpu_engine_plan_free(plans[0]);
        gpu_engine_tile_set_free(set);
    }
    assert_eq!(settled(&mut pool, &at), 3);
    scrubbed(engine, &pool, &at);
    assert!(ran(&pool, plans[1], extent).as_ref() == Some(&want), "the next, its tiles moved");
    // SAFETY: neither is used again.
    unsafe {
        gpu_engine_plan_free(plans[1]);
        gpu_engine_plan_free(of_its_words);
    }
}

// A plan names its tiles by their slots and is laid on where each lies as
// the pool's books stand, taken anew once a tile has moved: one folded
// after the plan was first laid is read folded, and one moved whole
// where it lies, their slots' bytes written
// over — run over the C ABI, and composed unwaited on the pool as it was
// taken, where it shows what a pool whose tiles lie as they are does —; a
// slot let go and handed out again is the tile now in it; and a set added
// to a plan laid already is laid with the rest.
#[test]
fn a_plan_is_laid_on_where_each_of_its_tiles_lies() {
    let engine = rig().engine;
    let tiles = [folded_tests::tile(1, 2), folded_tests::tile(2, 16), tile(3, true)];
    let (mut pool, at) = stored(&tiles);
    let words: Vec<u32> = at.iter().map(|&at| at.word()).collect();
    let (plan, extent) = (a_row_of_three(&words), [0, 0, 3 * TILE as i32, TILE as i32]);
    let as_stored = ran(&pool, plan, extent).expect("run");
    // The third, a pixel a colour, folds to more than a folded tile takes:
    // it lies whole on the page of the two folded.
    assert_eq!(settled(&mut pool, &at), 3);
    let (folded, whole) = (pool.lies(at[0]), pool.lies(at[2]));
    assert!(folded.folded().is_some() && whole.as_it_is().is_some());
    assert_eq!(whole.page, folded.page);
    scrubbed(rig().engine, &pool, &at);
    assert!(ran(&pool, plan, extent).as_ref() == Some(&as_stored), "run over the C ABI");
    // Laid once for the books as they stand: a frame lays its plan at each
    // run, show and compose.
    // SAFETY: `plan` is live.
    let set = unsafe { &(&(*plan).sets)[0] };
    assert!(Arc::ptr_eq(&set.lying(&pool.lying()).tiles, &set.lying(&pool.lying()).tiles));
    // Another pool's tiles are told apart, so neither screen is the
    // other's picture kept.
    let (as_they_are, places) = stored(&tiles);
    let plain = a_row_of_three(&places.iter().map(|&at| at.word()).collect::<Vec<_>>());
    let shown = composed_and_shown(&pool, plan, extent);
    assert!(shown == composed_and_shown(&as_they_are, plain, extent), "composed unwaited");
    assert!(shown.iter().any(|&byte| byte != 0));

    let again = folded_tests::tile(7, 4);
    pool.release(at[0]).expect("release");
    let cel = pool.cel();
    assert_eq!(pool.store(engine, cel, &[&again[..]]).expect("store"), [at[0]]);
    let other = a_row_of_three(&words);
    let now = ran(&pool, other, extent).expect("run");
    assert!(now != as_stored);
    assert!(ran(&pool, plan, extent).as_ref() == Some(&now), "the tile now in the slot");

    for laid in [plan, other] {
        // SAFETY: `laid` is live; each array holds what its call reads.
        unsafe {
            assert_eq!(set_on(laid, (1, 0, 1, 1), &[at[1].word()]), 1);
            gpu_engine_plan_row(laid, 1, -1, -1, -1, POSED.as_ptr(), 1.0, BLEND, 3 * TILE, TILE, 30000, MULTIPLY);
        }
    }
    let with_more = ran(&pool, plan, extent).expect("a set added after a laying");
    assert!(with_more != now);
    // SAFETY: none is used again.
    unsafe {
        gpu_engine_plan_free(plan);
        gpu_engine_plan_free(plain);
        gpu_engine_plan_free(other);
    }
}

// Screens shown as a stack call by call are the stack shown in Rust: two
// screens composed by the C ABI and two in Rust over the same plans, shown
// with a checker under them, the second cut to a box and mixed over the
// first at a strength, each through its own camera — every word in its
// place. And each malformed list is refused by name, the done after it
// saying why: a kind of none, a step cut short, a strength past whole, a
// camera wanting or left over, a quadrilateral that is not convex, a
// screen named twice or past those handed.
#[test]
fn screens_shown_as_a_stack_call_by_call_are_the_stack_shown_in_rust() {
    let tiles = [tile(21, false), tile(22, false)];
    let (pool, at) = stored(&tiles);
    let (engine, composite) = (rig().engine, &rig().composite);
    let extent = [0, 0, TILE as i32, TILE as i32];
    let (size, rect) = ((64, 48), [3u32, 2, 60, 47]);
    let plans = [planned(), planned()];
    let screens = plans.map(|_| {
        // SAFETY: the engine is live, and the extent holds four words.
        let screen = unsafe { gpu_engine_screen_new(engine, extent.as_ptr(), 1.0) };
        assert!(!screen.is_null(), "{}", last_error());
        screen
    });
    let mut in_rust = Vec::new();
    for (k, (&plan, &screen)) in plans.iter().zip(&screens).enumerate() {
        // SAFETY: every pointer is live and made on `engine`; each array
        // holds what its call reads.
        unsafe {
            set_on(plan, (0, 0, 1, 1), &[at[k].word()]);
            gpu_engine_plan_row(plan, 0, -1, -1, -1, IDENTITY.as_ptr(), 1.0, NEAREST, TILE, TILE, 65535, NORMAL);
            gpu_engine_screen_compose(screen, composite, engine, &pool, plan, extent.as_ptr());
        }
        let mut screen = Screen::new(extent, 1.0).expect("screen");
        // SAFETY: `plan` is live.
        let planned = unsafe { &*plan };
        planned.laid(&pool, |laid| screen.compose(engine, composite, laid, extent, composite.widest())).expect("compose");
        in_rust.push(screen);
    }
    done_here(engine).expect("composed");
    let cameras = [[1.0, 0.0, 20.0, 0.0, 1.0, 30.0], [0.4, 0.3, 20.25, -0.3, 0.4, 30.5]];
    let corners = [[4, 3], [50, 6], [47, 40], [6, 44]].map(|corner: [i32; 2]| corner.map(|px| px * 256 + 64));
    let corner_words: Vec<u32> = corners.iter().flatten().map(|&q| q as u32).collect();
    let checker: [u32; 6] = [5, 0xffff_ffff, 0xffcc_cccc, 8 * 256 + 128, 3 * 256, 2 * 256];
    let rows_open_and_cut = [0, 0, NEAREST, 65535, 1, 0, 1, BLEND, 65535, 6];
    let words: Vec<u32> = [&checker[..], &corner_words[..], &rows_open_and_cut[..], &corner_words[..], &[2, 0x9000][..]]
        .concat();
    let words = [&words[..], &[7, 0x8010_2030][..], &corner_words[..]].concat();
    let flat_cameras: Vec<f64> = cameras.iter().flatten().copied().collect();
    let pointers = screens.map(|screen| screen.cast_const());
    let shown = surface(size, wgpu::TextureFormat::Rgba8Unorm);
    let show = |words: &[u32], cameras: &[f64], screens: &[*const Arc<ScreenAndBytes>]| {
        let (screen_count, camera_count) = (screens.len(), cameras.len() / 6);
        // SAFETY: every pointer is live and made on `engine`; each array
        // holds its count of what it holds.
        unsafe {
            gpu_engine_screen_show_stack(
                screens.as_ptr(),
                screen_count,
                composite,
                engine,
                words.as_ptr(),
                words.len(),
                cameras.as_ptr(),
                camera_count,
                &shown,
                rect.as_ptr(),
                1,
                std::ptr::null(),
                std::ptr::null(),
                0,
                std::ptr::null(),
                0,
            );
        }
        done_here(engine)
    };
    show(&words, &flat_cameras, &pointers).expect("shown as a stack");
    let outline = Outline::new(corners).expect("convex");
    let paint = Paint::Checker { light: 0xffff_ffff, dark: 0xffcc_cccc, cell: 8 * 256 + 128, origin: [3 * 256, 2 * 256] };
    let camera = |k: usize, mode| Camera { inverse: cameras[k], mode };
    let steps = [
        ShowStep::Quad { paint, outline },
        ShowStep::Screen { screen: 0, camera: camera(0, ResampleMode::Nearest), opacity: WHOLE },
        ShowStep::Open,
        ShowStep::Screen { screen: 1, camera: camera(1, ResampleMode::Blend), opacity: WHOLE },
        ShowStep::Within { outline },
        ShowStep::Close { opacity: 0x9000 },
        ShowStep::Quad { paint: Paint::Colour(0x8010_2030), outline: outline.all_but() },
    ];
    let want = surface(size, wgpu::TextureFormat::Rgba8Unorm);
    let both = [&in_rust[0], &in_rust[1]];
    show_screens(&both, &steps, engine, composite, &want, rect, composite.widest()).expect("show");
    let read = |texture: &wgpu::Texture| engine.read_texture(texture).expect("read back");
    let (width, _) = size;
    let row_after_row = |texel: usize| ((texel % width as usize) as i32, (texel / width as usize) as i32);
    assert_same_at(&read(&shown), &read(&want), row_after_row, "a stack");
    let refused = |words: &[u32], cameras: &[f64], screens: &[*const Arc<ScreenAndBytes>]| {
        show(words, cameras, screens).expect_err("refused").replace("a body handed over unwaited failed: ", "")
    };
    let one = &flat_cameras[..6];
    assert_eq!(refused(&[1, 9], &[], &pointers), "the show's word 1 is step kind 9, of none");
    assert_eq!(refused(&[1, 2], &[], &pointers), "the show's step at word 1 is cut short");
    assert_eq!(refused(&[2, 65536], &[], &pointers), "the show's step at word 0 lays at 65536, past whole");
    assert_eq!(refused(&[0, 0, NEAREST, 65535], &[], &pointers), "0 cameras for the show's screens' rows");
    assert_eq!(refused(&[1, 2, 65535], one, &pointers), "1 cameras for the show's 0 screens' rows");
    let nothing = [8, 0, NEAREST, 65535, 5, 5, 5, 9];
    assert_eq!(refused(&nothing, one, &pointers), "the show's step at word 0 shows [5, 5, 5, 9] of a screen, nothing");
    let bent = [6, 0, 0, 20 * 256, 0, 5 * 256, 5 * 256, 0, 20 * 256];
    assert!(refused(&bent, &[], &pointers).ends_with("is not convex"), "{}", last_error());
    let twice = [pointers[0], pointers[1], pointers[0]];
    assert_eq!(refused(&[0, 0, NEAREST, 65535], one, &twice), "the show names screen 2 before");
    assert_eq!(refused(&[0, 2, NEAREST, 65535], one, &pointers), "a show lays screen 2 of 2");
    assert_eq!(refused(&[0, 0, 2, 65535], one, &pointers), "no sampling has id 2");
    // SAFETY: none is used again.
    unsafe {
        for (plan, screen) in plans.into_iter().zip(screens) {
            gpu_engine_screen_free(screen);
            gpu_engine_plan_free(plan);
        }
    }
}
