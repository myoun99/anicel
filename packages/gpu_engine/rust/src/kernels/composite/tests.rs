//! The row composite on a real GPU, checked against the ledger, against
//! itself cut into passes every way the device allows, and against what
//! the formulas give by hand — never against a CPU copy of them
//! (`kernels/mod.rs` has why).

use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::{Arc, OnceLock};

use super::{
    Batch, Budget, Compiled, Composite, CutShort, DEPTH, KeyChain, Laid, NO_EDGE, Plan, Step,
    Passes, TILE, TILE_BYTES, TILE_TEXELS, TileAt, TileSet, UNTOLD_STEPS, WHOLE, check_depth,
    compile, compiles_apart, cut, tiles_a_submit,
};
use crate::device::{Encoding, Engine};
use crate::kernels::blend::mode::{
    DIFFERENCE, ERASE, LINEAR_BURN, MULTIPLY, NORMAL, OVERLAY, SCREEN,
};
use crate::kernels::chain::{Chained, Op};
use crate::kernels::dab::stamp::tests::{EVERYWHERE, stamps};
use crate::kernels::dab::stamp::{Paint, Source, Stamped};
use crate::kernels::effects::blur::TileRect;
use crate::kernels::effects::blur::colour::Colour;
use crate::kernels::effects::blur::Edge;
use crate::kernels::effects::blur::gaussian::{Blur, Way};
use crate::kernels::effects::matrix_tests::{Matrix, each, graded};
use crate::kernels::effects::{KeyRun, MATRIX_WORDS, matrix_words};
use crate::kernels::mask::tests::masked;
use crate::kernels::mask::{Mask, MaskBox};
use crate::kernels::plugin::{CHUNK_BUDGET, Pace};
use crate::kernels::pool::folded_tests::{numbered, told};
use crate::kernels::shared::tests::{Picture, premultiplied, window};
use crate::kernels::shared::{ResampleMap, ResampleMode, ResampleModes, words_buffer};
use crate::kernels::warp::Boxed;
use crate::testing::{an_engine_of_its_own, assert_pinned, first_engine, last_error, read_buffer};
use crate::told::Listener;

use super::abi::gpu_engine_pictures_rest;

pub(crate) struct Rig {
    pub(crate) engine: &'static Engine,
    pub(crate) composite: Composite,
}

impl Rig {
    pub(crate) fn new() -> Self {
        let engine = first_engine();
        let composite = Composite::new(engine).expect("compile the composite");
        Rig { engine, composite }
    }
}

/// One device and one compiled pass for every test here and the fill's
/// picture's (kernels/flood), as the app opens one device (blend's tests
/// have why).
pub(crate) fn rig() -> &'static Rig {
    RIG.get_or_init(Rig::new)
}

static RIG: OnceLock<Rig> = OnceLock::new();

/// Whether `composite` is the shared rig's ([`rig`]), whose passes no test
/// waits for ([`Composite::settle`]).
pub(super) fn is_shared(composite: &Composite) -> bool {
    RIG.get().is_some_and(|rig| std::ptr::eq(&rig.composite, composite))
}

/// A composite of its own, on the one device, for the tests that wait for
/// the passes it compiles apart: its thread then has only theirs to get
/// through, where the shared rig's has every other test's plans.
pub(super) fn apart() -> &'static Rig {
    static APART: OnceLock<Rig> = OnceLock::new();
    APART.get_or_init(Rig::new)
}

// ---- Rows to composite ----

/// A well-mixed u32 (lowbias32), for pictures no formula here can predict.
pub(crate) fn mix(mut h: u32) -> u32 {
    h ^= h >> 16;
    h = h.wrapping_mul(0x7feb_352d);
    h ^= h >> 15;
    h = h.wrapping_mul(0x846c_a68b);
    h ^ (h >> 16)
}

/// Row `seed`'s stored pixel at its own (x, y): a quarter nothing, a
/// quarter opaque, the rest any alpha — and no colour where no alpha, as a
/// stored pixel never holds (blend_pack8).
pub(crate) fn texel(seed: u32, x: i32, y: i32) -> u32 {
    let h = mix(seed.wrapping_mul(0x9e37_79b9) ^ mix(x as u32 ^ mix(y as u32)));
    let alpha = match h & 3 {
        0 => 0,
        1 => 255,
        _ => (h >> 24) | 1,
    };
    if alpha == 0 {
        return 0;
    }
    (mix(h) & 0x00ff_ffff) | (alpha << 24)
}

/// The pool a test fills: pages of whole tiles — the cel pixel pass's tests
/// (kernels/cel_pixel) fill theirs with it too.
#[derive(Default)]
pub(crate) struct Pool {
    pages: Vec<Vec<u32>>,
}

impl Pool {
    /// The tile at (`column`, `row`) of a row whose pixel at its own
    /// (x, y) is `pixel(x, y)`, stored on `page`.
    fn put(
        &mut self,
        page: u16,
        pixel: &impl Fn(i32, i32) -> u32,
        column: i32,
        row: i32,
    ) -> TileAt {
        while self.pages.len() <= usize::from(page) {
            self.pages.push(Vec::new());
        }
        let words = &mut self.pages[usize::from(page)];
        let slot = (words.len() as u64 / TILE_TEXELS) as u16;
        let side = TILE as i32;
        for y in 0..side {
            for x in 0..side {
                words.push(pixel(column * side + x, row * side + y));
            }
        }
        TileAt { page, slot }
    }

    /// Row `seed` ([`texel`]): the tiles of `columns` × `rows` from
    /// (`x0`, `y0`), each on the page `place` gives it, or none.
    fn set(
        &mut self,
        seed: u32,
        origin: (i32, i32),
        size: (u32, u32),
        place: impl Fn(i32, i32) -> Option<u16>,
    ) -> TileSet {
        self.drawn(move |x, y| texel(seed, x, y), origin, size, place)
    }

    /// [`Pool::set`] for a row whose pixels are `pixel`'s.
    pub(crate) fn drawn(
        &mut self,
        pixel: impl Fn(i32, i32) -> u32,
        (x0, y0): (i32, i32),
        (columns, rows): (u32, u32),
        place: impl Fn(i32, i32) -> Option<u16>,
    ) -> TileSet {
        let mut tiles = Vec::new();
        for row in y0..y0 + rows as i32 {
            for column in x0..x0 + columns as i32 {
                tiles.push(place(column, row).map(|page| self.put(page, &pixel, column, row)));
            }
        }
        TileSet {
            x0,
            y0,
            columns,
            rows,
            tiles: tiles.into(),
        }
    }

    /// The pages, as the store keeps them: read in a pass, written by the
    /// write path's copies (kernels/write) and read back.
    pub(crate) fn upload(&self, engine: &Engine) -> Vec<wgpu::Buffer> {
        self.pages
            .iter()
            .map(|words| {
                let bytes: Vec<u8> = words.iter().flat_map(|word| word.to_le_bytes()).collect();
                engine.filled(
                    "test page",
                    if bytes.is_empty() { &[0; 4] } else { &bytes },
                    wgpu::BufferUsages::STORAGE
                        | wgpu::BufferUsages::COPY_DST
                        | wgpu::BufferUsages::COPY_SRC,
                )
            })
            .collect()
    }
}

/// Tile set `set` moved by (`dx`, `dy`) whole pixels.
pub(crate) fn row(set: usize, (dx, dy): (i32, i32), opacity: u32, mode: u32) -> Step {
    with_map(set, ResampleMap::moved(dx, dy), opacity, mode)
}

pub(crate) fn with_map(set: usize, map: ResampleMap, opacity: u32, mode: u32) -> Step {
    Step::Row {
        set,
        keys: None,
        chain: None,
        map,
        matrix: None,
        opacity,
        mode,
        masked: false,
    }
}

/// `row` keyed by chain `chain`.
pub(crate) fn keyed(mut row: Step, chain: usize) -> Step {
    let Step::Row { keys, .. } = &mut row else {
        unreachable!("only a row is keyed");
    };
    *keys = Some(chain);
    row
}

/// `row` through matrix `matrix`.
pub(crate) fn matrixed(mut row: Step, at: usize) -> Step {
    let Step::Row { matrix, .. } = &mut row else {
        unreachable!("only a row runs a matrix");
    };
    *matrix = Some(at);
    row
}

/// `step` through effect chain `at`.
pub(crate) fn chained(mut step: Step, at: usize) -> Step {
    match &mut step {
        Step::Row { chain, .. } | Step::Close { chain, .. } => *chain = Some(at),
        _ => unreachable!("only a row or a close runs a chain"),
    }
    step
}


/// A plan, what it lays and where it is looked at.
struct Scene {
    pool: Pool,
    sets: Vec<TileSet>,
    keys: Vec<KeyChain>,
    matrices: Vec<[u32; MATRIX_WORDS]>,
    chains: Vec<Chained<'static>>,
    steps: Vec<Step>,
    tiles: Vec<(i32, i32)>,
}

impl Scene {
    /// The scene's plan over `pages`, its pool uploaded.
    fn plan<'a>(&'a self, pages: &'a [wgpu::Buffer]) -> Plan<'a> {
        Plan {
            pages,
            sets: &self.sets,
            keys: &self.keys,
            matrices: &self.matrices,
            chains: &self.chains,
            steps: &self.steps,
            mask: None,
            stamps: None,
            variant: 0,
        }
    }
}

/// Composites `scene` within `budget`; returns the output's bytes and how
/// many passes it took.
fn composite(scene: &Scene, budget: Budget) -> (Vec<u8>, usize) {
    composite_on(rig(), scene, budget)
}

fn composite_on(rig: &Rig, scene: &Scene, budget: Budget) -> (Vec<u8>, usize) {
    let Rig { engine, composite } = rig;
    let pages = scene.pool.upload(engine);
    let done = composite
        .run(engine, &scene.plan(&pages), &scene.tiles, NO_EDGE, budget)
        .expect("composite");
    (read_buffer(engine, &done.out), done.passes)
}

fn widest(scene: &Scene) -> Vec<u8> {
    widest_on(rig(), scene)
}

fn widest_on(rig: &Rig, scene: &Scene) -> Vec<u8> {
    composite_on(rig, scene, rig.composite.widest()).0
}

/// At most `pages` pages and `tiles` output tiles a pass.
fn within(pages: usize, tiles: usize) -> Budget {
    Budget {
        pages,
        tiles,
        levels: DEPTH,
        ..rig().composite.widest()
    }
}

/// The output pixel at canvas (x, y): `bytes` is `tiles`' pixels, tile
/// after tile, rows of 128 in each.
pub(crate) fn pixel_at(bytes: &[u8], tiles: &[(i32, i32)], x: i32, y: i32) -> [u8; 4] {
    let side = TILE as i32;
    let tile = tiles
        .iter()
        .position(|&at| at == (x.div_euclid(side), y.div_euclid(side)))
        .expect("a pixel of an output tile");
    let texel = tile * TILE_TEXELS as usize
        + (y.rem_euclid(side) * side + x.rem_euclid(side)) as usize;
    bytes[texel * 4..texel * 4 + 4].try_into().unwrap()
}

/// Fails `what` unless `got` is `want`, two pictures of the output
/// `tiles`, tile after tile — saying how many pixels part, and the first
/// of them: its place on the canvas and both its bytes. A composite
/// test that went red on the Surface alone, once in many runs, said no
/// more than its name (engine-pictures-keep-to-pool-pages, 11-14).
#[track_caller]
fn assert_same(got: &[u8], want: &[u8], tiles: &[(i32, i32)], what: impl std::fmt::Display) {
    let side = TILE as i32;
    let at = |texel: usize| {
        let (tile, within) = (texel / TILE_TEXELS as usize, (texel % TILE_TEXELS as usize) as i32);
        let (column, row) = tiles[tile];
        (column * side + within % side, row * side + within / side)
    };
    assert_same_at(got, want, at, what);
}

/// [`assert_same`] of two pictures whose pixels lie where `at` says —
/// a surface's, row after row: its texel's (x, y). A screen shown call
/// by call against the one in Rust said no more than its extent, red in
/// busy whole runs alone (card
/// gpu-engine-done-and-screen-tests-flicker-under-load, 2026-12-08).
#[track_caller]
pub(crate) fn assert_same_at(
    got: &[u8],
    want: &[u8],
    at: impl Fn(usize) -> (i32, i32),
    what: impl std::fmt::Display,
) {
    assert_eq!(got.len(), want.len(), "{what}: the bytes of the pictures");
    let pixel = |bytes: &[u8], texel: usize| -> [u8; 4] { bytes[texel * 4..texel * 4 + 4].try_into().unwrap() };
    let parted: Vec<usize> = (0..want.len() / 4).filter(|&texel| pixel(got, texel) != pixel(want, texel)).collect();
    let Some(&first) = parted.first() else {
        return;
    };
    let (x, y) = at(first);
    let (holds, should) = (pixel(got, first), pixel(want, first));
    panic!("{what}: {} pixels part, the first at ({x}, {y}): {holds:?}, not {should:?}", parted.len());
}

// ---- Keys ----

pub(crate) const KEY_RED: [u32; 3] = [200, 30, 40];
pub(crate) const KEY_GREEN: [u32; 3] = [20, 220, 60];

fn rgb(colour: [u32; 3]) -> u32 {
    colour[0] | (colour[1] << 8) | (colour[2] << 16)
}

/// Maps a key could be handed: an erase reads its map at the alpha, a
/// restore at what the chain took.
fn nothing(_: u32) -> u32 {
    0
}
pub(crate) fn half(alpha: u32) -> u32 {
    alpha.div_ceil(2)
}

/// One run of one key, naming exactly `colour`: it erases by `map` — or,
/// `restore`, gives back by it.
pub(crate) fn key_run(colour: [u32; 3], restore: bool, map: fn(u32) -> u32) -> Vec<u32> {
    let table = |byte: u32| {
        let mut table = [0u32; 256];
        table[byte as usize] = 1;
        table
    };
    let maps: Vec<u8> = (0..256).map(|alpha| map(alpha) as u8).collect();
    KeyRun {
        red: &table(colour[0]),
        green: &table(colour[1]),
        blue: &table(colour[2]),
        restores: u32::from(restore),
        maps: &maps,
    }
    .words()
}

/// Row `seed`'s pixel, or — a third of the time — [`KEY_RED`] or
/// [`KEY_GREEN`] at its alpha (whole where it has none).
pub(crate) fn spotted(seed: u32, x: i32, y: i32) -> u32 {
    let pixel = texel(seed, x, y);
    let colour = match mix(seed ^ mix(x as u32 ^ mix(!y as u32))) % 6 {
        0 => KEY_RED,
        1 => KEY_GREEN,
        _ => return pixel,
    };
    rgb(colour) | ((pixel >> 24).max(1) << 24)
}

/// `pixel` as one erasing key naming exactly `colour` leaves it: its alpha
/// a by `map(a)`, unless it has none.
pub(crate) fn keyed_by_hand(pixel: u32, colour: [u32; 3], map: fn(u32) -> u32) -> u32 {
    if pixel & 0x00ff_ffff != rgb(colour) || pixel >> 24 == 0 {
        return pixel;
    }
    (pixel & 0x00ff_ffff) | (map(pixel >> 24) << 24)
}

// ---- The ledger's scenes ----

/// Three rows moved by whole pixels — one by a negative tile and a bit —
/// in three modes, one with a hole, over five output tiles.
fn rows() -> Scene {
    let mut pool = Pool::default();
    let sets = vec![
        pool.set(1, (-1, 0), (3, 2), |_, _| Some(0)),
        pool.set(2, (0, 0), (2, 2), |c, r| ((c, r) != (1, 0)).then_some(1)),
        pool.set(3, (1, 1), (1, 1), |_, _| Some(2)),
    ];
    Scene {
        chains: Vec::new(),
        pool,
        sets,
        keys: Vec::new(),
        matrices: Vec::new(),
        steps: vec![
            row(0, (0, 0), WHOLE, NORMAL),
            row(1, (37, -50), 40000, MULTIPLY),
            row(2, (-129, 3), WHOLE, SCREEN),
        ],
        tiles: vec![(0, 0), (1, 0), (0, 1), (1, 1), (-1, 0)],
    }
}

/// A folder in a folder, each closed in a mode at a strength, a row whose
/// tiles lie on two pages, and a row after them.
fn folders() -> Scene {
    let mut pool = Pool::default();
    let sets = vec![
        pool.set(11, (0, 0), (2, 1), |_, _| Some(0)),
        pool.set(12, (0, 0), (2, 2), |c, _| Some(1 + c as u16)),
        pool.set(13, (0, 0), (1, 2), |_, _| Some(3)),
        pool.set(14, (1, 0), (1, 1), |_, _| Some(4)),
    ];
    Scene {
        chains: Vec::new(),
        pool,
        sets,
        keys: Vec::new(),
        matrices: Vec::new(),
        steps: vec![
            Step::Open,
            row(0, (0, 0), WHOLE, NORMAL),
            Step::Open,
            row(1, (5, 7), 50000, NORMAL),
            row(2, (64, 0), WHOLE, OVERLAY),
            Step::Close {
                opacity: 30000,
                mode: MULTIPLY,
                matrix: None,
                chain: None,
            },
            Step::Close {
                opacity: 50000,
                mode: NORMAL,
                matrix: None,
                chain: None,
            },
            row(3, (-3, 100), WHOLE, LINEAR_BURN),
        ],
        tiles: vec![(0, 0), (1, 0), (0, 1), (1, 1)],
    }
}

/// A row under two clipping groups: one whose scope reads its base made
/// opaque, laid in screen at a strength; one plain.
fn clips() -> Scene {
    let mut pool = Pool::default();
    let sets = vec![
        pool.set(21, (0, 0), (2, 2), |_, _| Some(0)),
        pool.set(22, (0, 0), (2, 1), |_, _| Some(1)),
        pool.set(23, (0, 0), (2, 2), |_, _| Some(2)),
        pool.set(24, (0, 0), (1, 1), |_, _| Some(3)),
        pool.set(25, (1, 1), (1, 1), |_, _| Some(1)),
        pool.set(26, (0, 1), (2, 1), |_, _| Some(2)),
    ];
    Scene {
        chains: Vec::new(),
        pool,
        sets,
        keys: Vec::new(),
        matrices: Vec::new(),
        steps: vec![
            row(0, (0, 0), WHOLE, NORMAL),
            Step::Open,
            row(1, (0, 0), WHOLE, NORMAL),
            Step::OpenOpaque,
            row(2, (10, 20), WHOLE, MULTIPLY),
            row(3, (0, 0), 50000, NORMAL),
            Step::CloseAtop,
            Step::Close {
                opacity: 45000,
                mode: SCREEN,
                matrix: None,
                chain: None,
            },
            Step::Open,
            row(4, (0, 0), WHOLE, NORMAL),
            Step::Open,
            row(5, (0, 0), 60000, NORMAL),
            Step::CloseAtop,
            Step::Close {
                opacity: WHOLE,
                mode: NORMAL,
                matrix: None,
                chain: None,
            },
        ],
        tiles: vec![(0, 0), (1, 0), (0, 1), (1, 1)],
    }
}

/// A row under two folders that pass their rows through at less than their
/// whole strength, one in the other: what they hold blends with all that
/// lies below, and each is mixed with that; and a row after them.
fn passing() -> Scene {
    let mut pool = Pool::default();
    let sets = vec![
        pool.set(31, (0, 0), (2, 2), |_, _| Some(0)),
        pool.set(32, (0, 0), (2, 1), |_, _| Some(1)),
        pool.set(33, (0, 0), (2, 2), |_, _| Some(2)),
        pool.set(34, (0, 0), (1, 2), |_, _| Some(3)),
        pool.set(35, (1, 0), (1, 1), |_, _| Some(4)),
    ];
    Scene {
        chains: Vec::new(),
        pool,
        sets,
        keys: Vec::new(),
        matrices: Vec::new(),
        steps: vec![
            row(0, (0, 0), WHOLE, NORMAL),
            Step::OpenCopy,
            row(1, (5, 7), 50000, MULTIPLY),
            Step::OpenCopy,
            row(2, (-9, 4), WHOLE, SCREEN),
            row(3, (64, 0), 60000, NORMAL),
            Step::CloseMixed { share: 20000 },
            row(3, (0, 0), WHOLE, OVERLAY),
            Step::CloseMixed { share: 45000 },
            row(4, (-3, 100), WHOLE, LINEAR_BURN),
        ],
        tiles: vec![(0, 0), (1, 0), (0, 1), (1, 1)],
    }
}

/// A folder over six pages and a row on a seventh — the plan a small
/// device must cut inside the folder (관제 13:2x: a folder that spans pages
/// is among the cases).
fn spanning() -> Scene {
    let modes = [NORMAL, MULTIPLY, SCREEN, OVERLAY, DIFFERENCE, LINEAR_BURN, NORMAL];
    let mut pool = Pool::default();
    let sets: Vec<TileSet> = (0..7u32)
        .map(|k| pool.set(31 + k, (0, 0), (2, 2), move |_, _| Some(k as u16)))
        .collect();
    let mut steps = vec![Step::Open];
    steps.extend((0..6usize).map(|k| {
        row(k, (13 * k as i32, -7 * k as i32), 65535 - 6000 * k as u32, modes[k])
    }));
    steps.push(Step::Close {
        opacity: 60000,
        mode: DIFFERENCE,
        matrix: None,
        chain: None,
    });
    steps.push(row(6, (3, 3), WHOLE, modes[6]));
    Scene {
        chains: Vec::new(),
        pool,
        sets,
        keys: Vec::new(),
        matrices: Vec::new(),
        steps,
        tiles: vec![(0, 0), (1, 0), (0, 1), (1, 1)],
    }
}

/// Poses R1 takes, canvas pixel to the row's own, over a canvas of two by
/// two tiles. No sin or cos: the spec's 대조 필요 ①.
pub(crate) fn pose(name: &str) -> ResampleMap {
    use ResampleMode::{Blend, Pick};
    let affine = |a, b, c, d, e, f| [a, b, c, d, e, f, 0.0, 0.0, 1.0];
    // 1.3 times larger, a 3-4-5 turn.
    let turn = affine(0.8 / 1.3, -0.6 / 1.3, 60.0, 0.6 / 1.3, 0.8 / 1.3, -20.0);
    // Twice smaller, the other turn.
    let shrink = affine(1.6, -1.2, 30.0, 1.2, 1.6, -90.0);
    let tilt = [1.1, -0.3, 14.0, 0.05, 1.2, 1.0, 0.002, -0.001, 1.0];
    // w from 1 to 2 and to a half: divided through by 2, g and h are whole
    // at Q.33.
    let held = [1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 1.0 / 256.0, -1.0 / 512.0, 1.0];
    let (inverse, floor, mode) = match name {
        "turn" => (turn, 1.0, Blend),
        "turn-pick" => (turn, 1.0, Pick),
        "shrink" => (shrink, 1.0, Blend),
        "shrink-pick" => (shrink, 1.0, Pick),
        // Axis-aligned: Pick's exact path.
        "squeeze" => (affine(1.7, 0.0, 3.3, 0.0, 1.7, -5.1), 1.0, Pick),
        "tilt" => (tilt, 1.0, Blend),
        "tilt-pick" => (tilt, 1.0, Pick),
        // A 16 px tent half a pixel up and left.
        "blur" => (affine(1.0, 0.0, -0.5, 0.0, 1.0, -0.5), 16.0, Blend),
        "held" => (held, 1.0, Blend),
        _ => unreachable!("{name}"),
    };
    let map = ResampleMap::new(inverse, floor, mode, 2 * TILE, 2 * TILE).expect("a map that lands");
    // Held three bits coarser with a shift of 3 taking them back, as a
    // steep homography's g and h are (resample.rs): the executor reads the
    // shift word as R1 does.
    if name == "held" { map.coarser(3).expect("g and h whole at Q.33") } else { map }
}

/// Every pose [`pose`] names.
const POSES: [&str; 9] = [
    "turn",
    "turn-pick",
    "shrink",
    "shrink-pick",
    "squeeze",
    "tilt",
    "tilt-pick",
    "blur",
    "held",
];

/// Rows posed every way R1 takes among moved ones: in a folder, a turn in
/// multiply and an exact Pick in screen; in a clip whose base is moved, a
/// tilt in overlay over the base made opaque. Each posed row's tiles are
/// on one page, so it composites at one page a pass.
fn posed() -> Scene {
    let mut pool = Pool::default();
    let sets = vec![
        pool.set(61, (0, 0), (2, 2), |_, _| Some(0)),
        pool.set(62, (0, 0), (2, 2), |_, _| Some(1)),
        pool.set(63, (-1, 0), (3, 2), |_, _| Some(2)),
        pool.set(64, (0, 0), (2, 1), |_, _| Some(3)),
        pool.set(65, (0, 0), (2, 2), |_, _| Some(1)),
    ];
    Scene {
        chains: Vec::new(),
        pool,
        sets,
        keys: Vec::new(),
        matrices: Vec::new(),
        steps: vec![
            row(0, (3, -2), WHOLE, NORMAL),
            Step::Open,
            pose_row(1, "turn", 50000, MULTIPLY),
            pose_row(2, "squeeze", WHOLE, SCREEN),
            Step::Close {
                opacity: 45000,
                mode: NORMAL,
                matrix: None,
                chain: None,
            },
            Step::Open,
            row(3, (0, 10), WHOLE, NORMAL),
            Step::OpenOpaque,
            pose_row(4, "tilt", 60000, OVERLAY),
            Step::CloseAtop,
            Step::Close {
                opacity: WHOLE,
                mode: NORMAL,
                matrix: None,
                chain: None,
            },
        ],
        tiles: vec![(0, 0), (1, 0), (0, 1), (1, 1)],
    }
}

fn pose_row(set: usize, name: &str, opacity: u32, mode: u32) -> Step {
    with_map(set, pose(name), opacity, mode)
}

/// Rows keyed before they are posed, over one with no keys: in a folder, a
/// moved row and a turn by one chain, and an exact Pick by a chain of two
/// runs — the first erases, the second gives back half of it. Each row's
/// tiles are on one page.
fn keyed_rows() -> Scene {
    let mut pool = Pool::default();
    let sets = vec![
        pool.drawn(|x, y| spotted(71, x, y), (0, 0), (2, 2), |_, _| Some(0)),
        pool.drawn(|x, y| spotted(72, x, y), (0, 0), (2, 2), |_, _| Some(1)),
        pool.drawn(|x, y| spotted(73, x, y), (-1, 0), (3, 2), |_, _| Some(2)),
    ];
    let keys = vec![
        KeyChain {
            runs: vec![key_run(KEY_RED, false, half)],
        },
        KeyChain {
            runs: vec![key_run(KEY_GREEN, false, nothing), key_run(KEY_GREEN, true, half)],
        },
    ];
    Scene {
        chains: Vec::new(),
        pool,
        sets,
        keys,
        matrices: Vec::new(),
        steps: vec![
            row(0, (4, -6), WHOLE, NORMAL),
            Step::Open,
            keyed(row(0, (-9, 3), 50000, MULTIPLY), 0),
            keyed(pose_row(1, "turn", WHOLE, SCREEN), 0),
            keyed(pose_row(2, "squeeze", 60000, NORMAL), 1),
            Step::Close {
                opacity: 45000,
                mode: NORMAL,
                matrix: None,
                chain: None,
            },
        ],
        tiles: vec![(0, 0), (1, 0), (0, 1), (1, 1)],
    }
}

/// A contrast of 2 about the middle, which clamps — so what it makes of a
/// mix is not the mix of what it makes.
pub(crate) fn contrast() -> Matrix {
    graded(2.0, -128.0)
}

/// Rows through colour matrices, over one through none: two rows share a
/// contrast; in a folder, a keyed turn through a tint — its key before
/// its pose, its matrix after — and a Blend shrink through the contrast;
/// the folder closes through the contrast too, an adjustment's scope.
fn matrixed_rows() -> Scene {
    let mut pool = Pool::default();
    let sets = vec![
        pool.drawn(|x, y| spotted(81, x, y), (0, 0), (2, 2), |_, _| Some(0)),
        pool.drawn(|x, y| texel(82, x, y), (0, 0), (2, 2), |_, _| Some(1)),
        pool.drawn(|x, y| spotted(83, x, y), (-1, 0), (3, 2), |_, _| Some(2)),
    ];
    let mut tint = [0.0; MATRIX_WORDS];
    tint[4] = 200.0;
    tint[9] = 60.0;
    tint[14] = 30.0;
    tint[18] = 0.5;
    let words = |matrix: &Matrix| matrix_words(matrix).expect("a matrix in range");
    Scene {
        chains: Vec::new(),
        pool,
        sets,
        keys: vec![KeyChain {
            runs: vec![key_run(KEY_RED, false, half)],
        }],
        matrices: vec![words(&contrast()), words(&tint)],
        steps: vec![
            row(0, (4, -6), WHOLE, NORMAL),
            matrixed(row(1, (-3, 2), 50000, MULTIPLY), 0),
            Step::Open,
            matrixed(keyed(pose_row(2, "turn", WHOLE, SCREEN), 0), 1),
            matrixed(pose_row(1, "shrink", 60000, NORMAL), 0),
            Step::Close {
                opacity: 45000,
                mode: NORMAL,
                matrix: Some(0),
                chain: None,
            },
        ],
        tiles: vec![(0, 0), (1, 0), (0, 1), (1, 1)],
    }
}

/// Buffers nested twelve deep, past what a pass holds: going in, a row at
/// every depth in its own mode, every third buffer a clip's scope over the
/// one it opens on; a posed row at the bottom; coming out, each closed at
/// its own strength and mode, and rows laid on the way out too.
fn deep() -> Scene {
    let modes = [NORMAL, MULTIPLY, SCREEN, OVERLAY, DIFFERENCE, LINEAR_BURN];
    let mut pool = Pool::default();
    let sets: Vec<TileSet> = (0..6u32)
        .map(|n| pool.set(91 + n, (0, 0), (2, 2), |_, _| Some((n % 3) as u16)))
        .collect();
    let mut steps = Vec::new();
    let mut opened = Vec::new();
    for d in 0..12usize {
        let shift = (d as i32 * 7 - 30, 11 - d as i32 * 5);
        steps.push(row(d % 6, shift, 30000 + d as u32 * 3000, modes[d % 6]));
        let clip = d % 3 == 2;
        steps.push(if clip { Step::OpenOpaque } else { Step::Open });
        opened.push(clip);
    }
    steps.push(pose_row(5, "turn", WHOLE, NORMAL));
    for d in (0..12usize).rev() {
        steps.push(if opened[d] {
            Step::CloseAtop
        } else {
            Step::Close {
                opacity: 65535 - d as u32 * 2500,
                mode: modes[(d + 3) % 6],
                matrix: None,
                chain: None,
            }
        });
        if d % 4 == 1 {
            steps.push(row((d + 2) % 6, (d as i32 - 6, d as i32 * 3), 50000, modes[(d + 1) % 6]));
        }
    }
    Scene {
        chains: Vec::new(),
        pool,
        sets,
        keys: Vec::new(),
        matrices: Vec::new(),
        steps,
        tiles: vec![(0, 0), (1, 0), (0, 1), (1, 1)],
    }
}

/// Effect chains among the rows, over a rectangle wider than the output
/// and left of it: a row blurred, then in a folder two rows closed through
/// a blur down the columns and a matrix. A chain reads past the output
/// tiles a pass takes, so a pass that takes fewer lays what the whole
/// rectangle puts (관제, connection-round-checklist 2026-11-08 00:28 ①).
fn chained_rows() -> Scene {
    let mut pool = Pool::default();
    let sets = (0..3u32)
        .map(|n| pool.set(71 + n, (-1, 0), (3, 2), |_, _| Some(n as u16)))
        .collect();
    let rect = TileRect {
        x0: -1,
        y0: 0,
        columns: 3,
        rows: 2,
    };
    let blur = |sigmas: (f64, f64), reaches: (u32, u32)| {
        Op::Gaussian(Blur {
            across: Way { sigma: sigmas.0, reach: reaches.0 },
            down: Way { sigma: sigmas.1, reach: reaches.1 },
            picture: rect.pixels(),
            edge: Edge::Nothing,
            puts: rect.pixels(),
        })
    };
    let contrast = matrix_words(&contrast()).expect("a matrix in range");
    let closing = Step::Close {
        opacity: 45000,
        mode: OVERLAY,
        matrix: None,
        chain: None,
    };
    Scene {
        pool,
        sets,
        keys: Vec::new(),
        matrices: Vec::new(),
        chains: vec![
            Chained {
                ops: vec![blur((1.0, 0.7), (3, 2))],
                rect,
                held: None,
            },
            Chained {
                ops: vec![blur((0.0, 1.3), (0, 4)), Op::Colour(Colour::Matrix(contrast))],
                rect,
                held: None,
            },
        ],
        steps: vec![
            row(0, (0, 0), WHOLE, NORMAL),
            chained(row(1, (5, -3), 50000, MULTIPLY), 0),
            Step::Open,
            row(2, (-7, 2), 40000, SCREEN),
            row(0, (3, 9), 30000, NORMAL),
            chained(closing, 1),
        ],
        tiles: vec![(0, 0), (1, 0), (0, 1), (1, 1)],
    }
}

fn scenes() -> [(&'static str, Scene); 10] {
    [
        ("rows", rows()),
        ("folders", folders()),
        ("clips", clips()),
        ("passing", passing()),
        ("spanning", spanning()),
        ("posed", posed()),
        ("keyed", keyed_rows()),
        ("deep", deep()),
        ("matrices", matrixed_rows()),
        ("chained", chained_rows()),
    ]
}

#[test]
fn every_device_composites_the_pinned_scenes() {
    for (name, scene) in scenes() {
        assert_pinned(&format!("composite/{name}"), &widest(&scene));
    }
}

// 관제 (gpu-canonical-store 13:2x): cut into passes any way the device's
// pages allow, a plan composites to the bytes it does in one — the stack
// between passes is kept as it was, 16 bits a channel. So it does held a
// few levels at a time, down to the two a close needs.
#[test]
fn a_plan_cut_into_passes_composites_as_in_one() {
    let most = rig().composite.widest().pages;
    for (name, scene) in scenes() {
        let (whole, passes) = composite(&scene, rig().composite.widest());
        if name == "deep" {
            assert!(passes > 1, "a tree past what a pass holds was never cut");
        }
        for pages in 1..most {
            let (cut, passes) = composite(&scene, within(pages, usize::MAX));
            assert_same(&cut, &whole, &scene.tiles, format_args!("{name} at {pages} pages a pass"));
            if name == "spanning" && pages == 1 {
                assert!(passes > 1, "the folder was never cut");
            }
        }
        for levels in 2..DEPTH {
            for pages in [1, most] {
                let budget = Budget {
                    levels,
                    ..within(pages, usize::MAX)
                };
                let (cut, _) = composite(&scene, budget);
                let what = format_args!("{name} at {levels} levels and {pages} pages a pass");
                assert_same(&cut, &whole, &scene.tiles, what);
            }
        }
    }
}

// The same where a binding holds fewer output tiles than the scene has:
// each run of tiles composites by itself, the last one short, and lands in
// its place among the others — with the stack kept between passes or not.
#[test]
fn output_tiles_taken_a_few_at_a_time_composite_as_all_at_once() {
    let most = rig().composite.widest().pages;
    for (name, scene) in scenes() {
        let whole = widest(&scene);
        for (pages, tiles) in [(most, 1), (most, 3), (1, 1), (1, 3)] {
            let (cut, passes) = composite(&scene, within(pages, tiles));
            let what = format_args!("{name} at {pages} pages and {tiles} tiles a pass");
            assert_same(&cut, &whole, &scene.tiles, what);
            let runs = scene.tiles.len().div_ceil(tiles);
            assert!(passes >= runs, "{name}: {passes} passes for {runs} runs of tiles");
        }
    }
}

/// The workgroups of each submit a walk of `scene` went in, as the engine
/// noted them (submits.rs) — its pixels the same as a walk's in one.
fn submits_of_a_walk(engine: &Engine, composite: &Composite, scene: &Scene) -> Vec<u64> {
    let pages = scene.pool.upload(engine);
    let before = engine.queue.submits.kept_now().last().map_or(0, |submit| submit.number);
    let done = composite
        .run(engine, &scene.plan(&pages), &scene.tiles, NO_EDGE, composite.widest())
        .expect("composite");
    let kept = engine.queue.submits.kept_now();
    let walks = kept
        .iter()
        .filter(|submit| submit.number > before && submit.dispatches > 0)
        .filter(|submit| submit.by.file().replace('\\', "/").ends_with("composite/mod.rs"));
    let groups = walks.map(|submit| submit.groups).collect();
    assert_same(&read_buffer(engine, &done.out), &widest(scene), &scene.tiles, "a walk in submits");
    groups
}

// 🚨A walk goes in submits its device's pace holds (`tiles_a_submit`), a
// step at what it was measured to cost the pass that lays it: by the pass
// that takes any plan, which stands in while the plan's own compiles, at
// what that one costs — and by its own at the same till its own is measured,
// which no number stands in for, then at that. Counted on an engine of the
// test's own, so no other test's submits are among them and the pace is the
// test's.
#[test]
fn a_walk_goes_in_submits_its_pace_holds_by_the_pass_that_lays_it() {
    let scene = rows();
    let (dearer, own) = (4000, 1000);
    let share = scene.steps.len() as f64 * f64::from(dearer);
    let a_tile = f64::from((TILE / 16) * (TILE / 16) * 16 * 16);
    // Two tiles' and a half take the budget by the full pass: the cut lands
    // on two.
    let pace = Pace::new(0.0, CHUNK_BUDGET.as_secs_f64() / (share * a_tile * 2.5));
    let holds = |charges| tiles_a_submit(pace, scene.steps.len(), charges);
    assert_eq!(holds(dearer), 2, "⛔premise: two tiles a submit by the full pass");
    assert!(holds(own) >= scene.tiles.len(), "⛔premise: one submit by its own");
    let engine = an_engine_of_its_own();
    engine.plugin_pace.set(pace).expect("a fresh engine's pace");
    let composite = Composite::new(&engine).expect("compile the composite");
    composite.passes.cost(Compiled::full(None, composite.pages.per_pass()), Some(dearer));
    engine.apart.hold();
    let stood = submits_of_a_walk(&engine, &composite, &scene);
    engine.apart.let_go();
    let tiles = scene.tiles.len() as u64;
    let all: u64 = stood.iter().sum();
    let a_tiles_groups = all / tiles;
    assert_eq!(all, a_tiles_groups * tiles, "every tile's passes alike: {stood:?}");
    assert_eq!(stood.len(), scene.tiles.len().div_ceil(2), "{stood:?}");
    assert!(stood.iter().all(|&groups| groups <= 2 * a_tiles_groups), "{stood:?}");
    composite.settle();
    assert_eq!(submits_of_a_walk(&engine, &composite, &scene), stood, "its own, not measured: at the full one's");
    let [lays] = composite.passes.asked_by_plans()[..] else {
        panic!("one pass asked for by the plan");
    };
    composite.passes.cost(lays, Some(own));
    assert_eq!(submits_of_a_walk(&engine, &composite, &scene), [all], "measured, its own takes the walk whole");
}

// 🚨Where what a step costs is not known — the device's pace not measured,
// or the pass that takes any plan not — a walk goes in small submits
// (`UNTOLD_STEPS`), never all in one: an engine opened in place of a lost
// one is handed pictures before it is measured.
#[test]
fn a_walk_whose_steps_cost_is_not_known_goes_in_small_submits() {
    let mut scene = rows();
    // Two tiles' steps are past what one submit holds; one's are not.
    let times = UNTOLD_STEPS / scene.steps.len() / 2 + 1;
    scene.steps = scene.steps.repeat(times);
    assert_eq!(UNTOLD_STEPS / scene.steps.len(), 1, "⛔premise: a tile a submit");
    let engine = an_engine_of_its_own();
    let composite = Composite::new(&engine).expect("compile the composite");
    engine.apart.hold();
    let tiles = scene.tiles.len();
    assert_eq!(submits_of_a_walk(&engine, &composite, &scene).len(), tiles, "nothing measured");
    // A pace that takes the whole walk at any pass's cost.
    engine.plugin_pace.set(Pace::new(0.0, 1e-30)).expect("a fresh engine's pace");
    assert_eq!(submits_of_a_walk(&engine, &composite, &scene).len(), tiles, "the full pass not measured");
    composite.passes.cost(Compiled::full(None, composite.pages.per_pass()), Some(1));
    assert_eq!(submits_of_a_walk(&engine, &composite, &scene).len(), 1, "measured");
    engine.apart.let_go();
}

// ---- By hand ----

fn bytes_of(texel: u32) -> [u8; 4] {
    texel.to_le_bytes()
}

// Over nothing a row lands its own colour at its own alpha — the weights
// sum to the alpha out — so a row alone, whole and normal, is its stored
// pixels moved, holes and all.
#[test]
fn a_row_alone_is_its_own_pixels_moved() {
    let mut pool = Pool::default();
    let sets = vec![pool.set(41, (-1, -1), (3, 3), |c, r| {
        ((c, r) != (0, 0)).then_some((c + 1) as u16 % 2)
    })];
    let (dx, dy) = (45, -77);
    let scene = Scene {
        chains: Vec::new(),
        pool,
        sets,
        keys: Vec::new(),
        matrices: Vec::new(),
        steps: vec![row(0, (dx, dy), WHOLE, NORMAL)],
        tiles: vec![(0, 0), (1, 0), (0, 1), (-1, -1)],
    };
    let out = widest(&scene);
    let side = TILE as i32;
    for &(column, tile_row) in &scene.tiles {
        for y in tile_row * side..(tile_row + 1) * side {
            for x in column * side..(column + 1) * side {
                let (sx, sy) = (x - dx, y - dy);
                let tile = scene.sets[0].at(sx.div_euclid(side), sy.div_euclid(side));
                let want = tile.map_or(0, |_| texel(41, sx, sy));
                assert_eq!(pixel_at(&out, &scene.tiles, x, y), bytes_of(want), "({x}, {y})");
            }
        }
    }
}

// ---- Solids ----

/// A thinned paper, straight: alpha 128.
const PAPER: u32 = 0x80_30_c0_f0;
/// Where it lies — its edges on no tile's.
const PAPER_RECT: [i32; 4] = [-30, 20, 200, 140];
/// A camera render's ground, opaque.
const GROUND: u32 = 0xff_10_60_a0;

fn on_the_paper(x: i32, y: i32) -> bool {
    let [left, top, right, bottom] = PAPER_RECT;
    x >= left && x < right && y >= top && y < bottom
}

// Over nothing a solid lands its own colour at its own alpha on the pixels
// of its rect, and nothing past them.
#[test]
fn a_solid_over_nothing_is_its_colour_on_its_rect() {
    let scene = Scene {
        chains: Vec::new(),
        pool: Pool::default(),
        sets: Vec::new(),
        keys: Vec::new(),
        matrices: Vec::new(),
        steps: vec![Step::Solid { colour: PAPER, rect: PAPER_RECT }],
        tiles: vec![(-1, 0), (0, 0), (1, 0), (0, 1), (1, 1)],
    };
    let out = widest(&scene);
    let side = TILE as i32;
    for &(column, tile_row) in &scene.tiles {
        for y in tile_row * side..(tile_row + 1) * side {
            for x in column * side..(column + 1) * side {
                let want = if on_the_paper(x, y) { PAPER } else { 0 };
                assert_eq!(pixel_at(&out, &scene.tiles, x, y), bytes_of(want), "({x}, {y})");
            }
        }
    }
}

/// `paper` over a camera render's ground and under a multiply row and a
/// folder of a screen row closed in multiply at a strength — the paper a
/// solid, or the row of its colour that set 0 holds, on two pages.
fn papered(paper: Step) -> Scene {
    let mut pool = Pool::default();
    let sets = vec![
        pool.drawn(
            |x, y| if on_the_paper(x, y) { PAPER } else { 0 },
            (-1, 0),
            (3, 2),
            |column, _| Some((column + 1) as u16 % 2),
        ),
        pool.set(5, (-1, 0), (3, 2), |_, _| Some(0)),
        pool.set(6, (0, 0), (2, 2), |_, _| Some(1)),
    ];
    Scene {
        chains: Vec::new(),
        pool,
        sets,
        keys: Vec::new(),
        matrices: Vec::new(),
        steps: vec![
            Step::Solid {
                colour: GROUND,
                rect: [-128, 0, 256, 256],
            },
            paper,
            row(1, (3, -5), 50000, MULTIPLY),
            Step::Open,
            row(2, (-7, 2), WHOLE, SCREEN),
            Step::Close {
                opacity: 40000,
                mode: MULTIPLY,
                matrix: None,
                chain: None,
            },
        ],
        tiles: vec![(-1, 0), (0, 0), (1, 0), (-1, 1), (0, 1), (1, 1)],
    }
}

// What lies over a solid reads it as it reads a row of its colour there —
// in one pass or cut into many.
#[test]
fn a_solid_lays_as_a_row_of_its_colour_does() {
    let solid = papered(Step::Solid { colour: PAPER, rect: PAPER_RECT });
    let whole = widest(&papered(row(0, (0, 0), WHOLE, NORMAL)));
    assert!(widest(&solid) == whole);
    for budget in [within(1, usize::MAX), within(1, 1), Budget { levels: 2, ..within(1, 1) }] {
        assert!(composite(&solid, budget).0 == whole, "{budget:?}");
    }
}

// A row at no strength lays nothing, in any mode.
#[test]
fn a_row_at_no_strength_lays_nothing() {
    for mode in [NORMAL, MULTIPLY, SCREEN] {
        let mut pool = Pool::default();
        let sets = vec![pool.set(42, (0, 0), (1, 1), |_, _| Some(0))];
        let scene = Scene {
            chains: Vec::new(),
            pool,
            sets,
            keys: Vec::new(),
            matrices: Vec::new(),
            steps: vec![row(0, (0, 0), 0, mode)],
            tiles: vec![(0, 0)],
        };
        assert!(widest(&scene).iter().all(|&byte| byte == 0), "mode {mode}");
    }
}

// A folder of one row, closed whole and normal, is that row.
#[test]
fn a_folder_of_one_row_is_that_row() {
    let scene = |steps: Vec<Step>| {
        let mut pool = Pool::default();
        let sets = vec![pool.set(43, (0, 0), (2, 1), |_, _| Some(0))];
        Scene {
            chains: Vec::new(),
            pool,
            sets,
            keys: Vec::new(),
            matrices: Vec::new(),
            steps,
            tiles: vec![(0, 0), (1, 0)],
        }
    };
    let alone = widest(&scene(vec![row(0, (9, 9), 40000, NORMAL)]));
    let folded = widest(&scene(vec![
        Step::Open,
        row(0, (9, 9), 40000, NORMAL),
        Step::Close {
            opacity: WHOLE,
            mode: NORMAL,
            matrix: None,
            chain: None,
        },
    ]));
    assert!(alone == folded);
}

// Twelve folders around one row, each closed whole and normal, are that
// row — however few stack levels a pass holds.
#[test]
fn folders_nested_past_what_a_pass_holds_are_their_row() {
    let scene = |steps: Vec<Step>| {
        let mut pool = Pool::default();
        let sets = vec![pool.set(44, (0, 0), (2, 1), |_, _| Some(0))];
        Scene {
            chains: Vec::new(),
            pool,
            sets,
            keys: Vec::new(),
            matrices: Vec::new(),
            steps,
            tiles: vec![(0, 0), (1, 0)],
        }
    };
    let a_row = row(0, (9, 9), 40000, NORMAL);
    let close = Step::Close {
        opacity: WHOLE,
        mode: NORMAL,
        matrix: None,
        chain: None,
    };
    let alone = widest(&scene(vec![a_row]));
    let nested: Vec<Step> = (0..12)
        .map(|_| Step::Open)
        .chain([a_row])
        .chain((0..12).map(|_| close))
        .collect();
    for levels in [2, 3, DEPTH] {
        let budget = Budget {
            levels,
            ..rig().composite.widest()
        };
        assert!(composite(&scene(nested.clone()), budget).0 == alone, "{levels} levels");
    }
}

/// A base: nothing on the left half of every tile, a grey of byte 128 at
/// `alpha` on the right.
fn half_base(alpha: u32) -> impl Fn(i32, i32) -> u32 {
    move |x, _| {
        if x.rem_euclid(TILE as i32) < 64 {
            0
        } else {
            (alpha << 24) | 0x0080_8080
        }
    }
}

/// A clipping group of `clipped` (opaque, everywhere) on [`half_base`],
/// its scope opened by `open`.
fn clip(base_alpha: u32, clipped: u32, mode: u32, open: Step) -> Vec<u8> {
    let mut pool = Pool::default();
    let sets = vec![
        pool.drawn(half_base(base_alpha), (0, 0), (1, 1), |_, _| Some(0)),
        pool.drawn(move |_, _| clipped, (0, 0), (1, 1), |_, _| Some(1)),
    ];
    widest(&Scene {
        chains: Vec::new(),
        pool,
        sets,
        keys: Vec::new(),
        matrices: Vec::new(),
        steps: vec![
            Step::Open,
            row(0, (0, 0), WHOLE, NORMAL),
            open,
            row(1, (0, 0), WHOLE, mode),
            Step::CloseAtop,
            Step::Close {
                opacity: WHOLE,
                mode: NORMAL,
                matrix: None,
                chain: None,
            },
        ],
        tiles: vec![(0, 0)],
    })
}

// What clips to a base shows only where the base is, at the base's alpha:
// opaque red on the opaque half, nothing on the empty one.
#[test]
fn a_clip_shows_its_rows_only_where_its_base_is() {
    let out = clip(255, 0xff00_00ff, NORMAL, Step::Open);
    assert_eq!(pixel_at(&out, &[(0, 0)], 10, 50), [0, 0, 0, 0]);
    assert_eq!(pixel_at(&out, &[(0, 0)], 100, 50), [255, 0, 0, 255]);
}

// White multiplied onto a half-there grey base: over the base made opaque
// it multiplies the grey (B = 32896), and srcATop gives it the base's
// alpha; opened plainly it multiplies nothing and lands white. Where the
// base is not, both are nothing.
#[test]
fn a_clipped_multiply_reads_the_base_made_opaque() {
    let read = clip(128, 0xffff_ffff, MULTIPLY, Step::OpenOpaque);
    let plain = clip(128, 0xffff_ffff, MULTIPLY, Step::Open);
    assert_eq!(pixel_at(&read, &[(0, 0)], 100, 1), [128, 128, 128, 128]);
    assert_eq!(pixel_at(&plain, &[(0, 0)], 100, 1), [255, 255, 255, 128]);
    assert_eq!(pixel_at(&read, &[(0, 0)], 1, 1), [0, 0, 0, 0]);
    assert_eq!(pixel_at(&plain, &[(0, 0)], 1, 1), [0, 0, 0, 0]);
}

/// `held` in multiply over `below`, each everywhere, in a folder that passes
/// it through at `share` of its whole strength.
fn passed(below: u32, held: u32, share: u32) -> Scene {
    let mut pool = Pool::default();
    let sets = vec![
        pool.drawn(move |_, _| below, (0, 0), (1, 1), |_, _| Some(0)),
        pool.drawn(move |x, _| if x < TILE as i32 / 2 { 0 } else { held }, (0, 0), (1, 1), |_, _| Some(1)),
    ];
    let steps = vec![
        row(0, (0, 0), WHOLE, NORMAL),
        Step::OpenCopy,
        row(1, (0, 0), WHOLE, MULTIPLY),
        Step::CloseMixed { share },
    ];
    Scene { chains: Vec::new(), pool, sets, keys: Vec::new(), matrices: Vec::new(), steps, tiles: vec![(0, 0)] }
}

// What a passing folder holds blends with what lies below it at any
// strength, and that is mixed with what lay there: a blue of 60 · 60 · 255 in
// multiply over a grey of 180 is 42 · 42 · 180 whole, and by hand
// 180 − share · (180 − 42.35): 63 at 85 of 100 and 111 at half, the blue 180
// throughout. Clip Studio's own at the three (검증/서피스, 2026-12-31): 42,
// 62 and 111. ↩️One picture first, it was laid in normal: 78 · 78 · 244 and
// 120 · 120 · 218.
#[test]
fn a_passing_folder_mixes_what_it_holds_with_what_lies_below() {
    let at = |percent: u32| {
        let out = widest(&passed(0xffb4_b4b4, 0xffff_3c3c, percent * WHOLE / 100));
        [10, 100].map(|x| pixel_at(&out, &[(0, 0)], x, 50))
    };
    let grey = [180, 180, 180, 255];
    for (percent, left) in [(100, 42), (99, 44), (85, 63), (50, 111), (0, 180)] {
        assert_eq!(at(percent), [grey, [left, left, 180, 255]], "{percent} of 100");
    }
}

// Mixed, not laid over: what is half there stays half there where the
// folder holds nothing, its colour to the byte; a row whole over nothing
// comes out as strong as the folder is; and over a grey half there it is by
// its own part of the two, premultiplied — at half, alpha (128 + 255) / 2,
// and of that 64 the grey's 200 and 127.5 the red's.
#[test]
fn a_mixed_folder_fades_nothing_that_lies_below_it() {
    let at = |below, held, share| {
        let out = widest(&passed(below, held, share));
        [10, 100].map(|x| pixel_at(&out, &[(0, 0)], x, 50))
    };
    for share in [1, 20000, 32768, 65534] {
        assert_eq!(at(0x80c8_5a11, 0, share), [[0x11, 0x5a, 0xc8, 0x80]; 2], "{share}");
    }
    assert_eq!(at(0, 0xff00_00ff, 32768), [[0; 4], [255, 0, 0, 128]]);
    // A red in multiply over that grey, where the grey is not: the red's own,
    // and where it is, 200 · 1 and none — by their halves.
    let [_, mixed] = at(0x80c8_c8c8, 0xff00_00ff, 32768);
    assert_eq!(mixed, [218, 67, 67, 192]);
}

/// Colour `cut` everywhere, cut by the matte [`half_base`] at `alpha`
/// draws — nothing on the left half, the grey on the right —, read so.
fn matted(cut: u32, alpha: u32, luminance: bool, inverted: bool) -> Scene {
    let mut pool = Pool::default();
    let sets = vec![
        pool.drawn(move |_, _| cut, (0, 0), (1, 1), |_, _| Some(0)),
        pool.drawn(half_base(alpha), (0, 0), (1, 1), |_, _| Some(1)),
    ];
    Scene {
        chains: Vec::new(),
        pool,
        sets,
        keys: Vec::new(),
        matrices: Vec::new(),
        steps: vec![
            Step::Open,
            row(0, (0, 0), WHOLE, NORMAL),
            Step::Open,
            row(1, (0, 0), WHOLE, NORMAL),
            Step::CloseMatte { luminance, inverted },
            Step::Close { opacity: WHOLE, mode: NORMAL, matrix: None, chain: None },
        ],
        tiles: vec![(0, 0)],
    }
}

// What a matte cuts keeps its colour and as much of its alpha as the matte
// leaves it. By hand, the matte a grey of 128 at alpha 128 over half the
// tile: by its alpha 128 of 255; by how bright it is, 128 at 128, 64
// (64.25); inverted, 127 and 191 (190.7) — and where the matte draws
// nothing, nothing, or all of it. What is cut at alpha 128 itself keeps
// half of that: 64 and 32 (32.3), 64 (63.7) and 96 (95.7), and 128.
#[test]
fn a_matte_leaves_what_it_cuts_where_its_own_picture_is() {
    let cut_by = |cut: u32, luminance, inverted| {
        let out = widest(&matted(cut, 128, luminance, inverted));
        [10, 100].map(|x| pixel_at(&out, &[(0, 0)], x, 50))
    };
    let orange = |alpha: u8| if alpha == 0 { [0; 4] } else { [240, 144, 48, alpha] };
    let whole = [(false, false, [0, 128]), (true, false, [0, 64]), (false, true, [255, 127]), (true, true, [255, 191])];
    for (luminance, inverted, left) in whole {
        assert_eq!(cut_by(0xff30_90f0, luminance, inverted), left.map(orange), "{luminance} {inverted}");
    }
    let thin = [(false, false, [0, 64]), (true, false, [0, 32]), (false, true, [128, 64]), (true, true, [128, 96])];
    for (luminance, inverted, left) in thin {
        assert_eq!(cut_by(0x8030_90f0, luminance, inverted), left.map(orange), "thin {luminance} {inverted}");
    }
}

// How bright a matte is tells its colours apart: 0.2126, 0.7152 and 0.0722
// of 255 — 54.2, 182.4 and 18.4.
#[test]
fn a_matte_is_as_bright_as_its_colour() {
    let mut scene = matted(0xff00_00ff, 255, true, false);
    for (colour, left) in [(0xff00_00ff, 54), (0xff00_ff00, 182), (0xffff_0000, 18), (0xffff_ffff, 255)] {
        scene.sets[1] = scene.pool.drawn(move |_, _| colour, (0, 0), (1, 1), |_, _| Some(1));
        assert_eq!(pixel_at(&widest(&scene), &[(0, 0)], 50, 50), [255, 0, 0, left], "{colour:08x}");
    }
}

// A plan with a matte takes a pass compiled for one, the same bytes as the
// full one's; a plan with none takes a pass without (composite.wgsl's
// `composite_with_mattes`), and put through it a matte cuts nothing.
#[test]
fn a_plan_with_a_matte_alone_takes_a_pass_with_one() {
    let rig = Rig::new();
    let scene = matted(0xff30_90f0, 128, true, true);
    let by_the_full = widest_on(&rig, &scene);
    rig.composite.settle();
    let asked = rig.composite.passes.asked_by_plans();
    let [own] = asked[..] else { panic!("one pass asked for: {asked:?}") };
    assert!(own.matted, "{own:?}");
    assert!(widest_on(&rig, &scene) == by_the_full, "the same bytes by its own pass");
    let _ = widest_on(&rig, &folders());
    rig.composite.settle();
    let asked = rig.composite.passes.asked_by_plans();
    assert_eq!(asked.iter().filter(|each| !each.matted).count(), 1, "{asked:?}");
    let composite = &rig.composite;
    let without = Compiled { matted: false, ..own };
    composite.passes.put(own, compile(rig.engine, (&composite.pages, &composite.onto), without));
    assert!(widest_on(&rig, &scene) != by_the_full, "what no plan with a matte is put through");
}

// So does a plan with a folder mixed with what it was opened on.
#[test]
fn a_plan_with_a_mixed_folder_takes_a_pass_with_one() {
    let rig = Rig::new();
    let scene = passed(0xffb4_b4b4, 0xffff_3c3c, WHOLE / 2);
    let by_the_full = widest_on(&rig, &scene);
    rig.composite.settle();
    let asked = rig.composite.passes.asked_by_plans();
    let [own] = asked[..] else { panic!("one pass asked for: {asked:?}") };
    assert!(own.matted, "{own:?}");
    assert!(widest_on(&rig, &scene) == by_the_full, "the same bytes by its own pass");
}

/// `pixel` over `size` from canvas (0, 0), as R1's own harness takes a
/// source: nothing past it, as nothing is past a tile set.
pub(crate) fn picture_of(pixel: impl Fn(i32, i32) -> u32, (width, height): (u32, u32)) -> Picture {
    let mut picture = Picture::filled(width, height, 0);
    for y in 0..height {
        for x in 0..width {
            picture.put(x, y, pixel(x as i32, y as i32));
        }
    }
    picture
}

/// What R1's harness resamples over output `tiles`, as the executor lays
/// them out — what a row alone, whole and normal, must lay.
fn resampled(map: &ResampleMap, picture: &Picture, tiles: &[(i32, i32)]) -> Vec<u8> {
    let side = TILE as i32;
    tiles
        .iter()
        .flat_map(|&(column, row)| window(map, picture, (TILE, TILE), (column * side, row * side)))
        .flat_map(u32::to_le_bytes)
        .collect()
}

/// Row 51 alone on tiles (0, 0) to (1, 1), each on a page of its own, in
/// pose `name`, whole and normal — out to output tiles it does not reach.
fn posed_alone(name: &str) -> Scene {
    let mut pool = Pool::default();
    let sets = vec![pool.set(51, (0, 0), (2, 2), |c, r| Some((r * 2 + c) as u16))];
    Scene {
        chains: Vec::new(),
        pool,
        sets,
        keys: Vec::new(),
        matrices: Vec::new(),
        steps: vec![pose_row(0, name, WHOLE, NORMAL)],
        tiles: vec![(0, 0), (1, 0), (0, 1), (1, 1), (-1, 0), (2, 1)],
    }
}

// A row in any pose lays what R1 resamples: the executor's one sample is
// R1's own, reading the row through its tile map.
#[test]
fn a_posed_row_lays_what_r1_resamples() {
    let picture = picture_of(|x, y| texel(51, x, y), (2 * TILE, 2 * TILE));
    for name in POSES {
        let scene = posed_alone(name);
        let want = resampled(&pose(name), &picture, &scene.tiles);
        assert_same(&widest(&scene), &want, &scene.tiles, name);
    }
}

// A row binds the pages its pixels can read and no more. Four tiles in a
// strip, each on a page of its own, under the first output tile:
// - moved left two tiles, it shows the third — one page;
// - under a 16 px tent half a pixel left, the second is read up to 15 px in,
//   past where the output tile's corners land, the rest not at all — two
//   pages, which a pass of one takes gathered onto one;
// - ten times larger from x = 100 with the same tent, the corners land by
//   112.8 and the tent reaches 128, one pixel into the second.
#[test]
fn a_row_binds_the_pages_its_pixels_read() {
    let picture = picture_of(|x, y| texel(52, x, y), (4 * TILE, TILE));
    let strip = |map: ResampleMap| {
        let mut pool = Pool::default();
        let sets = vec![pool.set(52, (0, 0), (4, 1), |c, _| Some(c as u16))];
        Scene {
            chains: Vec::new(),
            pool,
            sets,
            keys: Vec::new(),
            matrices: Vec::new(),
            steps: vec![with_map(0, map, WHOLE, NORMAL)],
            tiles: vec![(0, 0)],
        }
    };
    let magnify = [0.1, 0.0, 100.0, 0.0, 0.1, 50.0, 0.0, 0.0, 1.0];
    let cases = [
        (ResampleMap::moved(-2 * TILE as i32, 0), 1),
        (pose("blur"), 2),
        (ResampleMap::new(magnify, 16.0, ResampleMode::Blend, TILE, TILE).unwrap(), 2),
    ];
    for (n, (map, pages)) in cases.into_iter().enumerate() {
        let scene = strip(map);
        let laid = super::lay(&scene.steps, &scene.sets, &scene.tiles, 4, 4).expect("lay");
        let bound: Vec<usize> = laid.iter().map(|each| each.pages.len()).collect();
        assert_eq!(bound, [pages], "{n}");
        let (out, passes) = composite(&scene, within(pages, usize::MAX));
        assert!(out == resampled(&map, &picture, &scene.tiles), "{n}");
        assert_eq!(passes, 1, "{n}");
        let (fewer, _) = composite(&scene, within(pages.max(2) - 1, usize::MAX));
        assert!(fewer == out, "{n}");
    }
}

// A row's keys run on its stored pixels, before R1 poses them (캔버스
// 베이스, gpu-canonical-store 11-05 18:24): in any pose, a keyed row lays
// what R1 resamples from the picture keyed by hand.
#[test]
fn a_row_is_keyed_before_its_pose() {
    let picture = picture_of(|x, y| spotted(53, x, y), (2 * TILE, 2 * TILE));
    let keyed_picture = Picture {
        pixels: picture
            .pixels
            .iter()
            .map(|&pixel| keyed_by_hand(pixel, KEY_RED, half))
            .collect(),
        ..picture
    };
    for name in KEYED_POSES {
        let (map, scene) = keyed_in(name);
        assert!(widest(&scene) == resampled(&map, &keyed_picture, &scene.tiles), "{name}");
    }
}

/// The poses a keyed row is laid in.
const KEYED_POSES: [&str; 7] = ["move", "turn", "turn-pick", "shrink", "squeeze", "tilt", "blur"];

/// The map of the pose `name`, and the spotted picture's row under a red
/// key in it, over its two tiles by two.
fn keyed_in(name: &str) -> (ResampleMap, Scene) {
    let map = match name {
        "move" => ResampleMap::moved(17, -5),
        _ => pose(name),
    };
    let mut pool = Pool::default();
    let sets = vec![pool.drawn(|x, y| spotted(53, x, y), (0, 0), (2, 2), |c, r| {
        Some((r * 2 + c) as u16)
    })];
    let scene = Scene {
        chains: Vec::new(),
        pool,
        sets,
        keys: vec![KeyChain {
            runs: vec![key_run(KEY_RED, false, half)],
        }],
        matrices: Vec::new(),
        steps: vec![keyed(with_map(0, map, WHOLE, NORMAL), 0)],
        tiles: vec![(0, 0), (1, 0), (0, 1), (1, 1)],
    };
    (map, scene)
}

// A row's colour matrix runs on what R1 lays — the app's paint filter runs
// on what is drawn (캔버스 베이스, gpu-canonical-store 11-06 07:48) —, so
// in a pose that mixes pixels a matrix that clamps lays what it makes of
// the mix: R1's window through the matrix, and nothing where that leaves
// no alpha.
#[test]
fn a_row_s_matrix_runs_on_what_r1_lays() {
    let picture = picture_of(|x, y| texel(57, x, y), (2 * TILE, 2 * TILE));
    let tiles = vec![(0, 0), (1, 0), (0, 1), (1, 1)];
    for name in ["move", "turn", "turn-pick", "shrink", "squeeze", "tilt", "blur"] {
        let map = match name {
            "move" => ResampleMap::moved(17, -5),
            _ => pose(name),
        };
        let mut pool = Pool::default();
        let sets = vec![pool.drawn(|x, y| texel(57, x, y), (0, 0), (2, 2), |c, r| {
            Some((r * 2 + c) as u16)
        })];
        let scene = Scene {
            chains: Vec::new(),
            pool,
            sets,
            keys: Vec::new(),
            matrices: vec![matrix_words(&contrast()).expect("a matrix in range")],
            steps: vec![matrixed(with_map(0, map, WHOLE, NORMAL), 0)],
            tiles: tiles.clone(),
        };
        let side = TILE as i32;
        let posed: Vec<u32> = tiles
            .iter()
            .flat_map(|&(c, r)| window(&map, &picture, (TILE, TILE), (c * side, r * side)))
            .collect();
        let want: Vec<u8> = each(contrast(), &posed)
            .into_iter()
            .map(|word| if word >> 24 == 0 { 0 } else { word })
            .flat_map(u32::to_le_bytes)
            .collect();
        assert_same(&widest(&scene), &want, &scene.tiles, name);
    }
}

// A buffer closing through a matrix runs it on what its rows made of each
// other, rounded to the bytes a stored pixel holds (Step::Close), and then
// closes — an adjustment's scope, whose filter runs on what the scope drew.
// So over a base it lays as a row of the buffer's bytes through the matrix
// lays, the matrix not run on what it makes of the base.
#[test]
fn a_buffer_closing_through_a_matrix_lays_its_bytes_through_it() {
    let tiles = vec![(0, 0), (1, 0)];
    // A base, two rows for the buffer and, if given, a row of `bytes`.
    let scene = |bytes: Option<&[u8]>, steps: Vec<Step>| {
        let mut pool = Pool::default();
        let mut sets: Vec<TileSet> = (0..3u32)
            .map(|n| pool.set(61 + n, (0, 0), (2, 1), |_, _| Some(n as u16)))
            .collect();
        if let Some(bytes) = bytes {
            let pixel = |x, y| u32::from_le_bytes(pixel_at(bytes, &tiles, x, y));
            sets.push(pool.drawn(pixel, (0, 0), (2, 1), |_, _| Some(3)));
        }
        Scene {
            chains: Vec::new(),
            pool,
            sets,
            keys: Vec::new(),
            matrices: vec![matrix_words(&contrast()).expect("a matrix in range")],
            steps,
            tiles: tiles.clone(),
        }
    };
    let buffer = |opacity, mode, matrix| {
        vec![
            Step::Open,
            row(1, (3, -2), 50000, NORMAL),
            row(2, (-5, 4), 40000, MULTIPLY),
            Step::Close {
                opacity,
                mode,
                matrix,
                chain: None,
            },
        ]
    };
    let drew = widest(&scene(None, buffer(WHOLE, NORMAL, None)));
    let words: Vec<u32> = drew
        .chunks(4)
        .map(|bytes| u32::from_le_bytes(bytes.try_into().unwrap()))
        .collect();
    let through: Vec<u8> = each(contrast(), &words)
        .into_iter()
        .map(|word| if word >> 24 == 0 { 0 } else { word })
        .flat_map(u32::to_le_bytes)
        .collect();
    let base = row(0, (2, 3), WHOLE, NORMAL);
    let laid = |steps: Vec<Step>| widest(&scene(Some(&through), [vec![base], steps].concat()));
    let want = laid(vec![row(3, (0, 0), 45000, SCREEN)]);
    assert_same(&laid(buffer(45000, SCREEN, Some(0))), &want, &tiles, "the buffer through its matrix");
    assert!(laid(buffer(45000, SCREEN, None)) != want);
}

// Each run of a chain goes in its order, against the alpha the row stored,
// not what the runs before it left: erased to nothing and given back whole
// is the stored alpha; given back first, there is nothing yet to give, so
// the erase after it stands.
#[test]
fn every_run_of_a_chain_keys_against_the_stored_alpha() {
    let stored = rgb(KEY_RED) | (200 << 24);
    let chains = [
        (vec![key_run(KEY_RED, false, nothing), key_run(KEY_RED, true, nothing)], 200),
        (vec![key_run(KEY_RED, false, half), key_run(KEY_RED, true, half)], 150),
        (vec![key_run(KEY_RED, true, nothing), key_run(KEY_RED, false, half)], 100),
        (vec![key_run(KEY_RED, false, half), key_run(KEY_RED, false, half)], 50),
    ];
    for (n, (runs, alpha)) in chains.into_iter().enumerate() {
        let mut pool = Pool::default();
        let sets = vec![pool.drawn(move |_, _| stored, (0, 0), (1, 1), |_, _| Some(0))];
        let scene = Scene {
            chains: Vec::new(),
            pool,
            sets,
            keys: vec![KeyChain { runs }],
            matrices: Vec::new(),
            steps: vec![keyed(row(0, (0, 0), WHOLE, NORMAL), 0)],
            tiles: vec![(0, 0)],
        };
        let want = rgb(KEY_RED) | (alpha << 24);
        assert_eq!(pixel_at(&widest(&scene), &[(0, 0)], 7, 9), bytes_of(want), "chain {n}");
    }
}

// Each row reads its own chain, and a row with none is not keyed: three
// rows of the same two colours side by side, one erasing red, one green,
// one neither.
#[test]
fn each_row_is_keyed_by_its_own_chain() {
    let red = rgb(KEY_RED) | (0xff << 24);
    let green = rgb(KEY_GREEN) | (0xff << 24);
    let mut pool = Pool::default();
    let pixel = move |x: i32, _: i32| if x.rem_euclid(2) == 0 { red } else { green };
    let sets = vec![pool.drawn(pixel, (0, 0), (1, 1), |_, _| Some(0))];
    let erase = |colour| KeyChain {
        runs: vec![key_run(colour, false, nothing)],
    };
    let side = TILE as i32;
    let scene = Scene {
        chains: Vec::new(),
        pool,
        sets,
        keys: vec![erase(KEY_GREEN), erase(KEY_RED)],
        matrices: Vec::new(),
        steps: vec![
            keyed(row(0, (0, 0), WHOLE, NORMAL), 1),
            keyed(row(0, (side, 0), WHOLE, NORMAL), 0),
            row(0, (2 * side, 0), WHOLE, NORMAL),
        ],
        tiles: vec![(0, 0), (1, 0), (2, 0)],
    };
    let out = widest(&scene);
    let at = |column: i32, x: i32| pixel_at(&out, &scene.tiles, column * side + x, 3);
    let none = [0, 0, 0, 0];
    assert_eq!([at(0, 0), at(0, 1)], [none, bytes_of(green)]);
    assert_eq!([at(1, 0), at(1, 1)], [bytes_of(red), none]);
    assert_eq!([at(2, 0), at(2, 1)], [bytes_of(red), bytes_of(green)]);
}

// ---- The plan ----

#[test]
fn a_plan_must_close_what_it_opens_and_name_its_rows() {
    let close = Step::Close {
        opacity: WHOLE,
        mode: NORMAL,
        matrix: None,
        chain: None,
    };
    assert!(check_depth(&[Step::Open, row(0, (0, 0), WHOLE, NORMAL), close], 1, 0, 0, 0).is_some());
    assert!(check_depth(&[Step::Open], 1, 0, 0, 0).is_none());
    assert!(check_depth(&[close], 1, 0, 0, 0).is_none());
    assert!(check_depth(&[Step::CloseAtop], 1, 0, 0, 0).is_none());
    let matte = Step::CloseMatte { luminance: false, inverted: false };
    assert!(check_depth(&[matte], 1, 0, 0, 0).is_none());
    assert!(check_depth(&[row(1, (0, 0), WHOLE, NORMAL)], 1, 0, 0, 0).is_none());
    let keyed_by_the_second = keyed(row(0, (0, 0), WHOLE, NORMAL), 1);
    assert!(check_depth(&[keyed_by_the_second], 1, 2, 0, 0).is_some());
    assert!(check_depth(&[keyed_by_the_second], 1, 1, 0, 0).is_none());
    let through_the_second = matrixed(row(0, (0, 0), WHOLE, NORMAL), 1);
    assert!(check_depth(&[through_the_second], 1, 0, 2, 0).is_some());
    assert!(check_depth(&[through_the_second], 1, 0, 1, 0).is_none());
    let closed_through_the_second = Step::Close {
        opacity: WHOLE,
        mode: NORMAL,
        matrix: Some(1),
        chain: None,
    };
    let scope = [Step::Open, closed_through_the_second];
    assert!(check_depth(&scope, 1, 0, 2, 0).is_some());
    assert!(check_depth(&scope, 1, 0, 1, 0).is_none());
    // Past what a pass holds is a plan like any other: it is cut there.
    let deeper: Vec<Step> = (0..DEPTH)
        .map(|_| Step::OpenOpaque)
        .chain((0..DEPTH).map(|_| close))
        .collect();
    assert!(check_depth(&deeper, 0, 0, 0, 0).is_some());
}

// Pages 0, 1 | 2, 0 | 3 at two a pass: a pass ends where a third page would
// be bound, and starts at the depth the last one left.
#[test]
fn a_plan_is_cut_where_a_pass_runs_out_of_pages() {
    let laid = |pages: &[u16], step: Step| Laid {
        step,
        pages: pages.to_vec(),
        live: Vec::new(),
    };
    let a_row = row(0, (0, 0), WHOLE, NORMAL);
    let close = Step::Close {
        opacity: WHOLE,
        mode: NORMAL,
        matrix: None,
        chain: None,
    };
    let plan = [
        laid(&[0], a_row),
        laid(&[], Step::Open),
        laid(&[1], a_row),
        laid(&[2], a_row),
        laid(&[], close),
        laid(&[0], a_row),
        laid(&[3], a_row),
    ];
    let shape = |batch: &Batch| {
        (
            batch.begin,
            batch.end,
            batch.depth_in,
            batch.depth_out,
            batch.pages.clone(),
        )
    };
    let batches: Vec<_> = cut(&plan, 2, DEPTH).expect("a cut").iter().map(shape).collect();
    assert_eq!(
        batches,
        [
            (0, 3, 0, 1, vec![0, 1]),
            (3, 6, 1, 0, vec![2, 0]),
            (6, 7, 0, 0, vec![3]),
        ]
    );
}

// Three buffers deep around a row: a pass ends where a step would open past
// the levels it holds or close onto one under its base, and the next holds
// the levels around the depth there. At three levels a pass the inside runs
// from level 1 and the last close from 0 again; at two, nearly every open
// and close takes a pass of its own.
#[test]
fn a_plan_is_cut_where_it_leaves_the_levels_a_pass_holds() {
    let laid = |step: Step| Laid {
        step,
        pages: Vec::new(),
        live: Vec::new(),
    };
    let close = Step::Close {
        opacity: WHOLE,
        mode: NORMAL,
        matrix: None,
        chain: None,
    };
    let plan = [
        laid(Step::Open),
        laid(Step::Open),
        laid(Step::OpenOpaque),
        laid(row(0, (0, 0), WHOLE, NORMAL)),
        laid(Step::CloseAtop),
        laid(close),
        laid(close),
    ];
    let shape = |batch: &Batch| (batch.begin, batch.end, batch.base, batch.depth_in, batch.depth_out);
    let at = |levels| -> Vec<_> { cut(&plan, 1, levels).expect("a cut").iter().map(shape).collect() };
    assert_eq!(at(3), [(0, 2, 0, 0, 2), (2, 6, 1, 2, 1), (6, 7, 0, 1, 0)]);
    assert_eq!(
        at(2),
        [
            (0, 1, 0, 0, 1),
            (1, 2, 1, 1, 2),
            (2, 5, 2, 2, 2),
            (5, 6, 1, 2, 1),
            (6, 7, 0, 1, 0),
        ]
    );
    assert_eq!(at(DEPTH), [(0, 7, 0, 0, 0)]);
}

// Up seven at four levels a pass, a pass per level past the third; down to
// two, back up to five, and down to nothing. Where closing leaves a pass,
// the next holds half its levels under the depth (2 to 5 at depth 4), so
// the walk back up to five stays in it — held from the bottom (1 to 4), it
// would take one pass more.
#[test]
fn a_pass_closing_out_of_its_levels_holds_the_depth_in_the_middle() {
    let close = Step::Close {
        opacity: WHOLE,
        mode: NORMAL,
        matrix: None,
        chain: None,
    };
    let a_row = row(0, (0, 0), WHOLE, NORMAL);
    let steps: Vec<Step> = (0..7)
        .map(|_| Step::Open)
        .chain([a_row])
        .chain((0..5).map(|_| close))
        .chain((0..3).map(|_| Step::Open))
        .chain([a_row])
        .chain((0..5).map(|_| close))
        .collect();
    let plan: Vec<Laid> = steps
        .into_iter()
        .map(|step| Laid {
            step,
            pages: Vec::new(),
            live: Vec::new(),
        })
        .collect();
    let shape = |batch: &Batch| (batch.begin, batch.end, batch.base, batch.depth_in, batch.depth_out);
    let batches: Vec<_> = cut(&plan, 1, 4).expect("a cut").iter().map(shape).collect();
    assert_eq!(
        batches,
        [
            (0, 3, 0, 0, 3),
            (3, 4, 1, 3, 4),
            (4, 5, 2, 4, 5),
            (5, 6, 3, 5, 6),
            (6, 11, 4, 6, 4),
            (11, 20, 2, 4, 2),
            (20, 22, 0, 2, 0),
        ]
    );
}

// A pass holds two levels at least — a buffer and the one it closes onto —
// and no more than its registers.
#[test]
fn a_pass_holds_two_levels_to_depth() {
    let Rig { engine, composite } = rig();
    let mut pool = Pool::default();
    let sets = vec![pool.set(45, (0, 0), (1, 1), |_, _| Some(0))];
    let pages = pool.upload(engine);
    let steps = [row(0, (0, 0), WHOLE, NORMAL)];
    let plan = Plan {
        pages: &pages,
        sets: &sets,
        keys: &[],
        matrices: &[],
        chains: &[],
        steps: &steps,
        mask: None,
        stamps: None,
        variant: 0,
    };
    let run = |levels| {
        let budget = Budget {
            levels,
            ..composite.widest()
        };
        composite.run(engine, &plan, &[(0, 0)], NO_EDGE, budget).is_some()
    };
    assert_eq!([run(1), run(2), run(DEPTH), run(DEPTH + 1)], [false, true, true, false]);
}

// ---- The screen ----

/// The screen's canvas: 200 × 150 on a grid of 2 × 2 tiles, so its right
/// and bottom edges fall inside a tile, with rows drawn past them.
const CANVAS: [i32; 4] = [0, 0, 200, 150];
const SCREEN_SIZE: (u32, u32) = (300, 200);
const NO_TURN: (f64, f64) = (1.0, 0.0);

/// The canvas's plan: a row of noise under one at most strengths, moved
/// across and multiplied, both drawn on every pixel of every tile.
fn canvas_scene() -> Scene {
    let mut pool = Pool::default();
    let sets = vec![
        pool.set(61, (0, 0), (2, 2), |_, _| Some(0)),
        pool.set(62, (0, 0), (2, 2), |c, r| Some(1 + ((r * 2 + c) % 2) as u16)),
    ];
    Scene {
        chains: Vec::new(),
        pool,
        sets,
        keys: Vec::new(),
        matrices: Vec::new(),
        steps: vec![row(0, (0, 0), WHOLE, NORMAL), row(1, (-30, 20), 40000, MULTIPLY)],
        tiles: vec![(0, 0), (1, 0), (0, 1), (1, 1)],
    }
}

/// The canvas composited, ending at its edge: the page it left, and its
/// pixels as R1's harness takes a source.
fn composited_canvas() -> (wgpu::Buffer, Picture) {
    let Rig { engine, composite } = rig();
    let scene = canvas_scene();
    let pages = scene.pool.upload(engine);
    let plan = scene.plan(&pages);
    let done = composite
        .run(engine, &plan, &scene.tiles, CANVAS, composite.widest())
        .expect("composite the canvas");
    let bytes = read_buffer(engine, &done.out);
    let word = |x, y| u32::from_le_bytes(pixel_at(&bytes, &scene.tiles, x, y));
    (done.out, picture_of(word, (2 * TILE, 2 * TILE)))
}

/// The canvas's composite as the screen's one tile set: slot i of its page
/// is its output tile i, row by row.
fn canvas_set() -> TileSet {
    TileSet {
        x0: 0,
        y0: 0,
        columns: 2,
        rows: 2,
        tiles: (0..4).map(|slot| Some(TileAt { page: 0, slot })).collect(),
    }
}

/// The camera's map, screen pixel to canvas pixel: the canvas `zoom` times
/// larger, turned by (cos, sin) — none, or a 3-4-5 or 5-12-13 turn, whose
/// entries IEEE alone rounds — mirrored left to right if `mirror`, its
/// origin at `pan` on the screen.
fn camera(
    zoom: f64,
    (cos, sin): (f64, f64),
    mirror: bool,
    (x, y): (f64, f64),
    mode: ResampleMode,
) -> ResampleMap {
    let flip = if mirror { -1.0 } else { 1.0 };
    let (a, b) = (flip * cos / zoom, flip * sin / zoom);
    let (d, e) = (-sin / zoom, cos / zoom);
    let inverse = [a, b, -(a * x + b * y), d, e, -(d * x + e * y), 0.0, 0.0, 1.0];
    ResampleMap::new(inverse, 1.0, mode, SCREEN_SIZE.0, SCREEN_SIZE.1).expect("a camera lands")
}

/// The screen tests' cameras, by ④ as canvas base set it (11-05 21:39):
/// Nearest at 100% and over — moved, turned twice as large, mirrored half
/// again as large — and Blend under it — halved off the pixel grid, turned
/// at under a third.
fn cameras() -> [(&'static str, ResampleMap); 5] {
    use ResampleMode::{Blend, Nearest};
    [
        ("moved", camera(1.0, NO_TURN, false, (37.0, -12.0), Nearest)),
        ("turned", camera(2.0, (0.8, 0.6), false, (150.0, 20.0), Nearest)),
        ("mirrored", camera(1.5, NO_TURN, true, (290.0, 10.0), Nearest)),
        ("halved", camera(0.5, NO_TURN, false, (100.25, 60.5), Blend)),
        ("spun", camera(0.3, (12.0 / 13.0, 5.0 / 13.0), false, (150.0, 30.0), Blend)),
    ]
}

/// A surface a test can fill first and read back.
pub(crate) fn surface(size: (u32, u32), format: wgpu::TextureFormat) -> wgpu::Texture {
    surface_on(rig().engine, size, format)
}

/// [`surface`] on `engine`.
pub(crate) fn surface_on(engine: &Engine, (width, height): (u32, u32), format: wgpu::TextureFormat) -> wgpu::Texture {
    engine.device().create_texture(&wgpu::TextureDescriptor {
        label: Some("test surface"),
        size: wgpu::Extent3d {
            width,
            height,
            depth_or_array_layers: 1,
        },
        mip_level_count: 1,
        sample_count: 1,
        dimension: wgpu::TextureDimension::D2,
        format,
        usage: wgpu::TextureUsages::STORAGE_BINDING
            | wgpu::TextureUsages::COPY_SRC
            | wgpu::TextureUsages::COPY_DST,
        view_formats: &[],
    })
}

/// The canvas's composite `page` shown through `map` on `texture`, inside
/// `rect`; the whole texture read back, row after row.
fn shown(
    page: &wgpu::Buffer,
    map: ResampleMap,
    texture: &wgpu::Texture,
    rect: [u32; 4],
) -> Vec<u8> {
    shown_on(rig(), page, map, texture, rect)
}

fn shown_on(
    rig: &Rig,
    page: &wgpu::Buffer,
    map: ResampleMap,
    texture: &wgpu::Texture,
    rect: [u32; 4],
) -> Vec<u8> {
    let Rig { engine, composite } = rig;
    let sets = [canvas_set()];
    let steps = [with_map(0, map, WHOLE, NORMAL)];
    let plan = Plan {
        pages: std::slice::from_ref(page),
        sets: &sets,
        keys: &[],
        matrices: &[],
        chains: &[],
        steps: &steps,
        mask: None,
        stamps: None,
        variant: 0,
    };
    composite.show(engine, &plan, texture, rect, composite.widest()).expect("show");
    engine.read_texture(texture).expect("read the surface back")
}

fn whole_screen() -> [u32; 4] {
    [0, 0, SCREEN_SIZE.0, SCREEN_SIZE.1]
}

/// What the screen must hold through `map`: R1's harness over the canvas's
/// pixels, premultiplied by the GPU's one premultiply.
fn screen_by_r1(map: &ResampleMap, canvas: &Picture) -> Vec<u8> {
    let straight = window(map, canvas, SCREEN_SIZE, (0, 0));
    premultiplied(&straight).into_iter().flat_map(bytes_of).collect()
}

/// The places of the walk's own submits in what a timed `engine` tells of
/// the GPU, drained as it is read (`gpu_engine_took`): `gpu <place> …`,
/// each line's place.
fn walks_told(engine: &Engine) -> Vec<String> {
    let mut buffer = [0u8; 4096];
    // SAFETY: a live engine, and the buffer's room.
    let length =
        unsafe { crate::device::gpu_engine_took(std::ptr::from_ref(engine), buffer.as_mut_ptr(), buffer.len()) };
    let told = std::str::from_utf8(&buffer[..length]).expect("UTF-8");
    let walk = format!("gpu {}:", file!().replace("tests.rs", "mod.rs"));
    told.lines()
        .filter(|line| line.starts_with(&walk))
        .map(|line| line.split(' ').nth(1).expect("a place").to_owned())
        .collect()
}

// 🔬While the engine is timed (took.rs), what the GPU took of a walk's one
// submit is told of the door that asked for the walk: a canvas composited
// and the screen drawn are two stages of a frame — what the frame
// statistics' stages part (H66, 2026-11-23) —, and the submit's own line
// told them as one. A chained plan walks again once its chains ran, and
// that walk's submit is the same door's. On a device of its own: what is
// told is the engine's, every test's on the shared one. Told once the GPU
// has written the submit's stamps (clock.rs) — and on a device with no
// clock, of no walk at all.
#[test]
fn a_timed_walk_s_submit_is_told_of_the_door_that_asked() {
    let engine = an_engine_of_its_own();
    let composite = Composite::new(&engine).expect("compile the composite");
    let (scene, chained) = (canvas_scene(), chained_rows());
    let (pages, chained_pages) = (scene.pool.upload(&engine), chained.pool.upload(&engine));
    // SAFETY: a live engine.
    unsafe { crate::device::gpu_engine_timed(&raw const engine, true) };
    let told = |engine: &Engine| {
        crate::testing::done_here(engine).expect("the GPU done");
        walks_told(engine)
    };

    let done = composite
        .run(&engine, &scene.plan(&pages), &scene.tiles, CANVAS, composite.widest())
        .expect("composite the canvas");
    let ran = told(&engine);
    if engine.queue.clock.is_none() {
        assert!(ran.is_empty(), "a device with no clock tells no walk's GPU time: {ran:?}");
        return;
    }
    assert_eq!(ran.len(), 1, "a run is one submit: {ran:?}");

    let sets = [canvas_set()];
    let steps = [with_map(0, cameras()[0].1, WHOLE, NORMAL)];
    let plan = Plan {
        pages: std::slice::from_ref(&done.out),
        sets: &sets,
        keys: &[],
        matrices: &[],
        chains: &[],
        steps: &steps,
        mask: None,
        stamps: None,
        variant: 0,
    };
    let texture = surface_on(&engine, SCREEN_SIZE, wgpu::TextureFormat::Rgba8Unorm);
    composite.show(&engine, &plan, &texture, whole_screen(), composite.widest()).expect("show");
    let shown = told(&engine);
    assert_eq!(shown.len(), 1, "a show is one submit: {shown:?}");
    assert_ne!(ran, shown, "⛔a run and a show are told at one place");

    composite
        .run(&engine, &chained.plan(&chained_pages), &chained.tiles, NO_EDGE, composite.widest())
        .expect("composite the chained rows");
    let walked_again = told(&engine);
    assert!(walked_again.contains(&ran[0]), "⛔the walk after its chains is not the door's: {walked_again:?}");
}

// The screen shows what R1 resamples of the canvas's composite, as the
// app's one premultiply leaves it: the executor's one row sample, reading
// the composite's own tiles as a page, put on a surface — at 100% as a
// whole-pixel copy, magnified turned and mirrored (Nearest), reduced (Blend);
// past the canvas's edges inside its tiles, nothing.
#[test]
fn the_screen_shows_what_r1_resamples_of_the_canvas() {
    let (page, canvas) = composited_canvas();
    assert!(cameras()[0].1.is_copy(), "100% moved is R1's copy");
    for (name, map) in cameras() {
        let texture = surface(SCREEN_SIZE, wgpu::TextureFormat::Rgba8Unorm);
        let screen = shown(&page, map, &texture, whole_screen());
        assert!(screen == screen_by_r1(&map, &canvas), "{name}");
    }
}

#[test]
fn every_device_shows_the_pinned_screens() {
    let (page, _) = composited_canvas();
    let screens: Vec<u8> = cameras()
        .into_iter()
        .flat_map(|(_, map)| {
            let texture = surface(SCREEN_SIZE, wgpu::TextureFormat::Rgba8Unorm);
            shown(&page, map, &texture, whole_screen())
        })
        .collect();
    assert_pinned("composite/screen", &screens);
}

// A canvas's picture ends at the canvas though its tiles reach on: past the
// extent its output tiles hold nothing, and inside, what they hold with no
// edge — on all four sides, the canvas set in from the top left too.
#[test]
fn an_output_holds_nothing_past_its_extent() {
    let Rig { engine, composite } = rig();
    let scene = canvas_scene();
    let pages = scene.pool.upload(engine);
    let plan = scene.plan(&pages);
    let run = |extent| {
        let done = composite.run(engine, &plan, &scene.tiles, extent, composite.widest());
        read_buffer(engine, &done.expect("composite").out)
    };
    let whole = run(NO_EDGE);
    let ended = run([3, 5, 200, 150]);
    for y in 0..2 * TILE as i32 {
        for x in 0..2 * TILE as i32 {
            let inside = (3..200).contains(&x) && (5..150).contains(&y);
            let want = if inside { pixel_at(&whole, &scene.tiles, x, y) } else { [0; 4] };
            assert_eq!(pixel_at(&ended, &scene.tiles, x, y), want, "({x}, {y})");
        }
    }
}

// A surface is written inside the rectangle shown and nowhere else — an
// atlas's other panels stay as they were — and inside, as the surface
// shown whole holds it there. The rectangle crosses a tile's edge.
#[test]
fn a_surface_is_written_inside_its_rectangle_only() {
    let (page, _) = composited_canvas();
    let (width, height) = SCREEN_SIZE;
    let (_, turned) = cameras()[1];
    let rgba = wgpu::TextureFormat::Rgba8Unorm;
    let whole = shown(&page, turned, &surface(SCREEN_SIZE, rgba), whole_screen());
    let marked = surface(SCREEN_SIZE, rgba);
    let marker = [9u8, 99, 199, 249];
    rig().engine.queue.write_texture(
        marked.as_image_copy(),
        &marker.repeat((width * height) as usize),
        wgpu::TexelCopyBufferLayout {
            offset: 0,
            bytes_per_row: Some(width * 4),
            rows_per_image: Some(height),
        },
        marked.size(),
    );
    let rect = [37, 21, 167, 161];
    let part = shown(&page, turned, &marked, rect);
    for y in 0..height {
        for x in 0..width {
            let at = ((y * width + x) * 4) as usize;
            let inside = (rect[0]..rect[2]).contains(&x) && (rect[1]..rect[3]).contains(&y);
            let want = if inside { &whole[at..at + 4] } else { &marker[..] };
            assert_eq!(&part[at..at + 4], want, "({x}, {y})");
        }
    }
}

// Windows' surface is BGRA: the same pixels, red and blue swapped, byte for
// byte. A device that cannot store BGRA makes no BGRA surface either
// (platform::Surface), so there is nothing to show on it.
#[test]
fn a_bgra_surface_holds_the_rgba_pixels_red_and_blue_swapped() {
    if !rig().engine.device().features().contains(wgpu::Features::BGRA8UNORM_STORAGE) {
        return;
    }
    let (page, _) = composited_canvas();
    let on = |map, format| shown(&page, map, &surface(SCREEN_SIZE, format), whole_screen());
    for (name, map) in cameras() {
        let rgba = on(map, wgpu::TextureFormat::Rgba8Unorm);
        let bgra = on(map, wgpu::TextureFormat::Bgra8Unorm);
        let swapped: Vec<u8> =
            rgba.chunks_exact(4).flat_map(|p| [p[2], p[1], p[0], p[3]]).collect();
        assert!(bgra == swapped, "{name}");
    }
}

// Where the canvas is half clear the screen holds it premultiplied, as the
// app's own upload does: (200, 100, 50) at 128 is (100, 50, 25) — moved
// ten pixels in, its 100 × 100 and nothing round it.
#[test]
fn the_screen_holds_the_canvas_premultiplied() {
    let Rig { engine, composite } = rig();
    let mut pool = Pool::default();
    let sets = vec![pool.drawn(|_, _| 0x8032_64c8, (0, 0), (1, 1), |_, _| Some(0))];
    let scene = Scene {
        chains: Vec::new(),
        pool,
        sets,
        keys: Vec::new(),
        matrices: Vec::new(),
        steps: vec![row(0, (0, 0), WHOLE, NORMAL)],
        tiles: vec![(0, 0)],
    };
    let pages = scene.pool.upload(engine);
    let plan = scene.plan(&pages);
    let canvas = composite.run(engine, &plan, &scene.tiles, [0, 0, 100, 100], composite.widest());
    let canvas = canvas.expect("composite the canvas");
    let sets = [TileSet {
        x0: 0,
        y0: 0,
        columns: 1,
        rows: 1,
        tiles: vec![Some(TileAt { page: 0, slot: 0 })].into(),
    }];
    let steps = [row(0, (10, 10), WHOLE, NORMAL)];
    let screen = Plan {
        pages: std::slice::from_ref(&canvas.out),
        sets: &sets,
        keys: &[],
        matrices: &[],
        chains: &[],
        steps: &steps,
        mask: None,
        stamps: None,
        variant: 0,
    };
    let texture = surface((TILE, TILE), wgpu::TextureFormat::Rgba8Unorm);
    let whole = [0, 0, TILE, TILE];
    composite.show(engine, &screen, &texture, whole, composite.widest()).expect("show");
    let read = engine.read_texture(&texture).expect("read the surface back");
    let at = |x: u32, y: u32| -> [u8; 4] {
        read[((y * TILE + x) * 4) as usize..][..4].try_into().unwrap()
    };
    for (x, y) in [(10, 10), (109, 10), (10, 109), (109, 109)] {
        assert_eq!(at(x, y), [100, 50, 25, 128], "({x}, {y})");
    }
    for (x, y) in [(9, 50), (110, 50), (50, 9), (50, 110)] {
        assert_eq!(at(x, y), [0; 4], "({x}, {y})");
    }
}

// A rectangle is shown only where it is one, on the surface; a surface only
// in a format a pass stores to.
#[test]
fn a_surface_is_shown_only_inside_it_and_in_its_formats() {
    let Rig { engine, composite } = rig();
    let (page, _) = composited_canvas();
    let sets = [canvas_set()];
    let steps = [row(0, (0, 0), WHOLE, NORMAL)];
    let plan = Plan {
        pages: std::slice::from_ref(&page),
        sets: &sets,
        keys: &[],
        matrices: &[],
        chains: &[],
        steps: &steps,
        mask: None,
        stamps: None,
        variant: 0,
    };
    let texture = surface(SCREEN_SIZE, wgpu::TextureFormat::Rgba8Unorm);
    let show = |texture: &wgpu::Texture, rect| {
        composite.show(engine, &plan, texture, rect, composite.widest()).is_some()
    };
    let (width, height) = SCREEN_SIZE;
    assert!(show(&texture, [0, 0, width, height]));
    assert!(!show(&texture, [0, 0, width + 1, height]));
    assert!(!show(&texture, [0, 0, width, height + 1]));
    assert!(!show(&texture, [5, 0, 5, height]));
    assert!(!show(&texture, [0, 7, width, 7]));
    let wide = surface(SCREEN_SIZE, wgpu::TextureFormat::Rgba16Float);
    assert!(!show(&wide, [0, 0, width, height]));
}

// A plan's own pass binds the most pages a pass of it binds, by the step
// they come to and no more (`Compiled::by_steps`): the folders' rows lie on
// five pages, every one of them a pass where the device binds as many, two a
// pass where the budget says two. Its own, once made, lays the bytes the full
// one does.
#[test]
fn a_plan_s_own_pass_binds_the_step_of_the_most_pages_a_pass_of_it_binds() {
    let rig = Rig::new();
    let scene = folders();
    let by_the_full = widest_on(&rig, &scene);
    let (by_two, _) = composite_on(&rig, &scene, within(2, usize::MAX));
    rig.composite.settle();
    let asked: Vec<usize> = rig.composite.passes.asked_for().iter().map(|each| each.pages).collect();
    let step = rig.composite.widest().pages.min(7);
    assert!(asked.contains(&step) && asked.contains(&3), "{asked:?}");
    assert!(!asked.contains(&5) || step == 5, "{asked:?}: none by the count itself");
    assert!(widest_on(&rig, &scene) == by_the_full, "its own lays the full one's bytes");
    assert!(composite_on(&rig, &scene, within(2, usize::MAX)).0 == by_two);
}

// 🚨A picture that grows a page at a time asks for a new pass at each step
// alone, 1, 3, 7, 15 and so on to the widest — never at each page: each took
// the user's app seconds of a CPU as they drew (card a-new-builds-first-day-
// makes-each-shader-under-the-hand). Each it is given takes its plan, and
// each step's is the one the step before had readied.
#[test]
fn a_picture_that_grows_asks_for_a_pass_at_each_step_of_pages_alone() {
    let engine = an_engine_of_its_own();
    let composite = Composite::new(&engine).expect("compile the composite");
    let widest = composite.pages.per_pass();
    assert!(widest >= 4, "⛔premise: a pass binds four pages ({widest})");
    let of = |pages| Compiled {
        surface: None,
        modes: ResampleModes::default(),
        levels: 1,
        masked: false,
        windowed: false,
        normal: true,
        outlined: false,
        matted: false,
        still: false,
        pages,
        variant: 0,
    };
    engine.apart.hold();
    let mut steps = Vec::new();
    for pages in 1..=widest {
        if pages > 1 {
            assert!(composite.passes.asked_for().contains(&of(pages).by_steps(widest)), "{pages}: readied");
        }
        let _ = composite.pass(&engine, of(pages), ResampleModes::default());
        let asked = composite.passes.asked_by_plans();
        let last = asked.last().expect("asked for").pages;
        assert!((pages..=2 * pages).contains(&last), "{pages}: {last}");
        if steps.last() != Some(&last) {
            steps.push(last);
        }
        assert_eq!(asked.len(), steps.len(), "{pages}: {asked:?}");
    }
    let below = [1, 3, 7, 15, 31, 63, 127].into_iter().filter(|&step| step < widest);
    assert_eq!(steps, below.chain([widest]).collect::<Vec<usize>>());
    engine.apart.let_go();
    composite.settle();
}

// A pass is compiled the first time a plan needs its output, modes and
// levels, and kept: a screen shows every frame, and a compile is far
// dearer than a frame. Shown again while its own is compiling, a screen
// takes the full pass — one, too — and starts no second compile; once its
// own is made, that is the one it takes.
#[test]
fn a_pass_is_compiled_once_for_its_output_and_modes() {
    let (page, _) = composited_canvas();
    let (_, turned) = cameras()[1];
    for _ in 0..2 {
        let texture = surface(SCREEN_SIZE, wgpu::TextureFormat::Rgba8Unorm);
        shown_on(apart(), &page, turned, &texture, whole_screen());
    }
    apart().composite.settle();
    // A screen is one row: one level.
    let own = Compiled {
        surface: Some("rgba8unorm"),
        modes: ResampleModes::default().with(&turned.words()),
        levels: 1,
        masked: false,
        windowed: false,
        // A screen's one row, laid in normal.
        normal: true,
        outlined: false,
        matted: false,
        still: false,
        pages: 1,
        variant: 0,
    };
    let composite = &apart().composite;
    let (taken, lays) = composite.pass(apart().engine, own, ResampleModes::default());
    assert_eq!(composite.passes.asked_for().iter().filter(|asked| **asked == own).count(), 1);
    assert_eq!(composite.fulls.outputs().iter().filter(|of| **of == own.surface).count(), 1);
    assert!(composite.fulls.cell(own.surface).get().is_some());
    assert_eq!(composite.passes.made(own), Some(taken));
    assert_eq!(lays, own, "its own, binding the one page its plan reads");
}

// 🚨A pass of a plan's own is not compiled while what is compiled apart is
// held — the app compiles ahead what a hand waits for meanwhile — and comes
// once it is let go (`Apart`, in device.rs; gpu-canonical-store ④). On a
// device of its own: a hold stops every composite's passes on its engine.
#[test]
fn a_pass_asked_for_while_what_is_compiled_apart_is_held_comes_once_it_is_let_go() {
    let engine = an_engine_of_its_own();
    let composite = Composite::new(&engine).expect("compile the composite");
    let own = Compiled {
        surface: None,
        modes: ResampleModes::default(),
        levels: 1,
        masked: false,
        windowed: false,
        normal: false,
        outlined: false,
        matted: false,
        still: false,
        pages: 1,
        variant: 0,
    };
    let made = || composite.passes.made(own);
    engine.apart.hold();
    let (any, _) = composite.pass(&engine, own, ResampleModes::default());
    let deadline = std::time::Instant::now() + std::time::Duration::from_secs(20);
    while engine.apart.waiting() == 0 {
        assert!(std::time::Instant::now() < deadline, "the pass did not wait for the hold");
        std::thread::sleep(std::time::Duration::from_millis(1));
    }
    assert!(made().is_none(), "⛔not compiled while it is held");
    let given = composite.pass(&engine, own, ResampleModes::default());
    let full = Compiled::full(None, composite.pages.per_pass());
    assert!(given == (any.clone(), full), "the pass that takes any serves meanwhile");
    engine.apart.let_go();
    composite.settle();
    assert!(made().is_some_and(|its_own| its_own != any));
}

// 🚨A compile apart that panics ends its thread and says so: a wait for
// it fails at once saying what the panic said, and the next pass asked
// for starts another thread, which makes the passes those before could not.
// Till 2026-12-15 the thread was said to run for ever: each wait stood its
// 600 s and failed saying nothing (card the-engine-lib-tests-crashed-once-
// with-an-access-violation — three land gates on the main PC stood so).
//
// What a panic says is heard in both its shapes: a literal's (`&str`) and
// a formatted one's (`String`) — wgpu's and the drivers' are formatted. A
// pin with the literal alone stayed green with the `String` unread (🔬검증/
// 메인PC 12-15, same card: 「실제 드라이버 패닉에서 「왜」가 빠진다」).
#[test]
fn a_compile_apart_that_panics_says_why_and_the_next_pass_asked_is_compiled() {
    let engine = an_engine_of_its_own();
    let composite = Composite::new(&engine).expect("compile the composite");
    let own = |pages| Compiled {
        surface: None,
        modes: ResampleModes::default(),
        levels: 1,
        masked: false,
        windowed: false,
        normal: false,
        outlined: false,
        matted: false,
        still: false,
        pages,
        variant: 0,
    };
    let heard = |what: &str| {
        let deadline = std::time::Instant::now() + std::time::Duration::from_secs(20);
        while composite.passes.compiling() {
            assert!(std::time::Instant::now() < deadline, "the thread is still said to run");
            std::thread::sleep(std::time::Duration::from_millis(1));
        }
        let said = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| composite.settle()))
            .expect_err("the wait heard the panic");
        let said = said.downcast_ref::<String>().cloned().unwrap_or_default();
        assert!(said.contains(what), "{said}");
    };
    let (_, begins) = composite.passes.asked(own(1));
    assert!(begins, "⛔premise: the first pass asked starts the thread");
    compiles_apart(&engine, Arc::clone(&composite.passes), |_, _| panic!("the driver said no"), |_, _, _| Ok(None));
    heard("the driver said no");

    let (_, begins) = composite.passes.asked(own(2));
    assert!(begins, "another thread starts");
    let how = String::from("in words it formatted");
    compiles_apart(&engine, Arc::clone(&composite.passes), move |_, _| panic!("the driver said no {how}"), |_, _, _| Ok(None));
    heard("the driver said no in words it formatted");

    let (_, begins) = composite.passes.asked(own(3));
    assert!(begins, "another thread starts");
    composite.apart.begin(&engine);
    composite.settle();
    assert!(composite.passes.made(own(3)).is_some(), "the pass asked next");
    for pages in [1, 2] {
        assert!(composite.passes.made(own(pages)).is_some(), "a pass those before could not make: {pages}");
    }
}

// 🚨A pass a plan asked for is measured once the hand rests, whatever it was
// compiled for, on the thread that made it, the device's pace first where it
// was not — none while a hand is at work, and none of one asked behind,
// which lays no plan yet, till a plan asks for it.
#[test]
fn a_plans_own_pass_is_timed_once_the_hand_rests() {
    let engine = an_engine_of_its_own();
    let composite = Composite::new(&engine).expect("compile the composite");
    assert_eq!(engine.plugin_pace.get(), None, "⛔premise: a fresh engine's is unmeasured");
    let copies = Compiled {
        surface: None,
        modes: ResampleModes::default(),
        levels: 1,
        masked: false,
        windowed: false,
        normal: true,
        outlined: false,
        matted: false,
        still: false,
        pages: 1,
        variant: 0,
    };
    // On every page a pass binds: none wider is compiled behind these.
    let read = Compiled { modes: ResampleModes::ALL, pages: composite.pages.per_pass(), ..copies };
    let of_all = Compiled { levels: DEPTH, masked: true, windowed: true, normal: false, outlined: true, matted: true, variant: 3, ..read };
    let shown = ["rgba8unorm", "bgra8unorm"].map(|token| Compiled { surface: Some(token), ..read });
    let outputs = shown.into_iter().filter(|shown| {
        shown.surface != Some("bgra8unorm") || crate::platform::stores(&engine, wgpu::TextureFormat::Bgra8Unorm)
    });
    for own in [copies, read, of_all].into_iter().chain(outputs) {
        let asked = || composite.pass(&engine, own, ResampleModes::default());
        let _ = asked();
        composite.settle();
        assert!(composite.passes.made(own).is_some(), "⛔premise: made");
        assert_eq!(composite.passes.charges(own), None, "{own:?}: a hand at work");
        engine.apart.rests(&engine);
        composite.settle();
        let charges = composite.passes.charges(own);
        assert!(charges.is_some_and(|charges| charges > 0), "{own:?}: {charges:?} {}", last_error());
    }
    let behind = Compiled { pages: 3, ..copies };
    assert!(composite.passes.made(behind).is_some(), "⛔premise: made behind its first");
    assert_eq!(composite.passes.charges(behind), None, "no plan's yet");
    let _ = composite.pass(&engine, behind, ResampleModes::default());
    engine.apart.rests(&engine);
    composite.settle();
    assert!(composite.passes.charges(behind).is_some(), "a plan's now");
}

// A walk told which pass lays it (`Budget::by`) is laid by that one — and by
// none where it is not made, or lays less than the plan asks: timed by
// another, it would be another's cost.
#[test]
fn a_walk_is_laid_by_the_pass_it_is_told_or_not_at_all() {
    let engine = an_engine_of_its_own();
    let composite = Composite::new(&engine).expect("compile the composite");
    let normal = Compiled {
        surface: None,
        modes: ResampleModes::default(),
        levels: 1,
        masked: false,
        windowed: false,
        normal: true,
        outlined: false,
        matted: false,
        still: false,
        pages: composite.pages.per_pass(),
        variant: 0,
    };
    let laid = |mode: u32| {
        let mut pool = Pool::default();
        let sets = vec![pool.set(41, (0, 0), (2, 2), |_, _| Some(0))];
        let scene = Scene {
            chains: Vec::new(),
            pool,
            sets,
            keys: Vec::new(),
            matrices: Vec::new(),
            steps: vec![row(0, (3, 5), WHOLE, mode)],
            tiles: vec![(0, 0), (1, 0), (0, 1), (1, 1)],
        };
        let pages = scene.pool.upload(&engine);
        let budget = Budget { by: Some(normal), ..composite.widest() };
        let done = composite.run(&engine, &scene.plan(&pages), &scene.tiles, NO_EDGE, budget)?;
        Some((read_buffer(&engine, &done.out), widest(&scene), scene.tiles))
    };
    assert!(laid(NORMAL).is_none(), "not made");
    let _ = composite.pass(&engine, normal, ResampleModes::default());
    composite.settle();
    let (got, want, tiles) = laid(NORMAL).expect("laid by it");
    assert_same(&got, &want, &tiles, "by the pass told");
    assert!(laid(MULTIPLY).is_none(), "it lays in normal alone");
}

// A pass being timed asks ahead of each run whether it goes on, and says it
// was cut short where it does not — no run past the one under way.
#[test]
fn a_pass_being_timed_stops_where_it_goes_on_no_longer() {
    let engine = an_engine_of_its_own();
    let composite = Composite::new(&engine).expect("compile the composite");
    let full = Compiled::full(None, composite.pages.per_pass());
    composite.paced(&engine).expect("the pace");
    let asked = AtomicUsize::new(0);
    let submitted = || engine.queue.submits.kept_now().last().map_or(0, |submit| submit.number);
    let before = submitted();
    let cut = composite.charges(&engine, full, &|| asked.fetch_add(1, Ordering::SeqCst) < 2);
    assert!(matches!(cut, Err(CutShort)), "cut short");
    assert_eq!(asked.load(Ordering::SeqCst), 3, "asked ahead of each run, the last not made");
    assert_eq!(submitted() - before, 2, "the two before it were");
}

// A pass is timed in the dearest way it reads a map in: a tent before a
// pixel picked.
#[test]
fn a_pass_is_timed_in_the_dearest_mode_it_reads() {
    use ResampleMode::{Bilinear, Blend, Nearest, Pick};
    let smaller = [0.96, 0.0, 3.5, 0.0, 0.96, 2.5, 0.0, 0.0, 1.0];
    let mut modes = ResampleModes::default();
    assert_eq!(modes.dearest().map(|mode| mode as u32), None, "copies alone");
    for mode in [Pick, Nearest, Bilinear, Blend] {
        modes = modes.once_moved(&ResampleMap::new(smaller, 1.0, mode, TILE, TILE).expect("a map"));
        assert_eq!(modes.dearest().map(|mode| mode as u32), Some(mode as u32), "the dearest so far");
    }
}

// A hand that comes back cuts a pass's timing short, and the next rest times
// it; one the device would not time while the hand rested is never asked of
// it again — a walk it lays is cut by what the full one costs.
#[test]
fn a_timing_a_hand_cuts_short_is_the_next_rests() {
    let engine = an_engine_of_its_own();
    let composite = Composite::new(&engine).expect("compile the composite");
    let made = composite.full(&engine, None);
    let own = Compiled { levels: 1, pages: 1, ..Compiled::full(None, composite.pages.per_pass()) };
    let (passes, timings) = (Arc::<Passes>::default(), Arc::new(AtomicUsize::new(0)));
    // The thread a pass asked, or a rest, starts, run to its end: how often
    // it timed a pass, where the hand comes back meanwhile or does not.
    let through = |comes_back: bool| {
        let (made, counted) = (made.clone(), Arc::clone(&timings));
        let timed = move |engine: &Engine, _, goes_on: &dyn Fn() -> bool| {
            counted.fetch_add(1, Ordering::SeqCst);
            if comes_back {
                engine.apart.works();
            }
            if goes_on() { Ok(None) } else { Err(CutShort) }
        };
        compiles_apart(&engine, Arc::clone(&passes), move |_, _| made.clone(), timed);
        let deadline = std::time::Instant::now() + std::time::Duration::from_secs(20);
        while passes.compiling() {
            assert!(std::time::Instant::now() < deadline, "the thread is still said to run");
            std::thread::sleep(std::time::Duration::from_millis(1));
        }
        timings.swap(0, Ordering::SeqCst)
    };
    let (_, begins) = passes.asked(own);
    assert!(begins, "⛔premise: the pass asked starts the thread");
    assert_eq!(through(false), 0, "made with a hand at work, and not timed");
    assert!(passes.made(own).is_some(), "⛔premise: made");
    engine.apart.rests(&engine);
    assert!(passes.begins_at_rest(), "the rest starts it for the timing");
    assert_eq!(through(true), 1, "cut short");
    engine.apart.rests(&engine);
    assert!(passes.begins_at_rest(), "the next rest's");
    assert_eq!(through(false), 1, "refused");
    assert_eq!(passes.charges(own), None);
    assert!(!passes.begins_at_rest(), "and not asked again");
}

// What the compiler made, and each pass that ran on the pass that takes
// any plan while its own was still to come, is counted where the frame
// statistics read it (`gpu_engine_compiles`): the pipeline compiled apart
// is one more made, with its time, and its pass counts as standing in no
// more (🗣️유저 2026-11-24, card the-galaxy-tab-canvas-went-slow-on-
// build-1095: 「앱 키고 초기에 스트로크 초기렉」 — the readout said none).
#[test]
fn a_pass_that_stands_in_for_its_own_is_counted_and_its_own_compile_too() {
    let engine = an_engine_of_its_own();
    let composite = Composite::new(&engine).expect("compile the composite");
    let own = Compiled {
        surface: None,
        modes: ResampleModes::default(),
        levels: 1,
        masked: false,
        windowed: false,
        normal: false,
        outlined: false,
        matted: false,
        still: false,
        pages: 1,
        variant: 0,
    };
    // Its pace known: the kernels of the probe that measures it at a rest,
    // before a pass is timed, are none of these.
    engine.plugin_pace.set(Pace::new(0.0, 1e-12)).expect("a fresh engine's pace");
    let compiles = || {
        let mut into = [0u64; 6];
        // SAFETY: `engine` is live and `into` holds six words.
        unsafe { crate::device::gpu_engine_compiles(&engine, into.as_mut_ptr()) };
        into
    };
    let [opened, micros, longest, under_way, stood_in, _] = compiles();
    assert!(opened > 0 && micros > 0 && longest > 0, "the full passes, made as it opened, are counted");
    assert!(longest <= micros);
    assert_eq!((under_way, stood_in), (0, 0));
    engine.apart.hold();
    let _ = composite.pass(&engine, own, ResampleModes::default());
    let _ = composite.pass(&engine, own, ResampleModes::default());
    assert_eq!(compiles()[4], 2, "each pass on the one that takes any, its own to come");
    engine.apart.let_go();
    composite.settle();
    let _ = composite.pass(&engine, own, ResampleModes::default());
    let [made, micros_after, _, under_way, stood_in, _] = compiles();
    assert_eq!(made, opened + 1, "its own pass made — the one behind it waits for the hand to rest");
    assert!(micros_after > micros, "with the time it took");
    assert_eq!((under_way, stood_in), (0, 2), "its own runs now, nothing compiling");
    engine.apart.rests(&engine);
    composite.settle();
    assert_eq!(compiles()[0], opened + 3, "at the rest, the one binding a page more and the one laying what stands still");
}

/// How many passes ran on the full one while their own was to come
/// (`gpu_engine_compiles`).
fn stood_in(engine: &Engine) -> u64 {
    let mut into = [0u64; 6];
    // SAFETY: `engine` is live and `into` holds six words.
    unsafe { crate::device::gpu_engine_compiles(engine, into.as_mut_ptr()) };
    into[4]
}

// A pass takes a plan whose own it holds as much as or more of — modes,
// levels, the mask, outlines, pages — and the window and normal alone only
// where the plan's own does, of the same output and variant
// (`Compiled::takes`): as the full pass takes every plan.
#[test]
fn a_pass_takes_the_plans_it_holds_as_much_as_or_more_of() {
    let own = Compiled {
        surface: None,
        modes: ResampleModes::default().with(&pose("turn").words()),
        levels: 2,
        masked: false,
        windowed: true,
        normal: true,
        outlined: true,
        matted: true,
        still: false,
        pages: 2,
        variant: 0,
    };
    let takes = |pass: Compiled| pass.takes(&own);
    assert!(takes(own));
    assert!(takes(Compiled::full(None, 2)));
    let more = Compiled { modes: ResampleModes::ALL, levels: 3, masked: true, pages: 3, ..own };
    assert!(takes(more));
    assert!(takes(Compiled { windowed: false, normal: false, ..own }));
    assert!(own.takes(&Compiled { outlined: false, ..own }), "outlines, for a plan of none");
    assert!(own.takes(&Compiled { matted: false, ..own }), "mattes, for a plan of none");
    let not = [
        ("fewer modes", Compiled { modes: ResampleModes::default(), ..own }),
        ("fewer levels", Compiled { levels: 1, ..own }),
        ("no outlines", Compiled { outlined: false, ..own }),
        ("no mattes", Compiled { matted: false, ..own }),
        ("fewer pages", Compiled { pages: 1, ..own }),
        ("another output", Compiled { surface: Some("rgba8unorm"), ..own }),
        ("another variant", Compiled { variant: 1, ..own }),
    ];
    for (what, pass) in not {
        assert!(!takes(pass), "{what}");
    }
    let still = Compiled { still: true, ..own };
    assert!(takes(still), "more than the plan asks");
    assert!(!own.takes(&still), "none that lays what stands still");
    let plain = Compiled { masked: true, windowed: false, normal: false, ..own };
    assert!(!own.takes(&plain), "no mask, a window, normal alone: none of the plain plan's");
    assert!(!Compiled { masked: true, normal: false, ..own }.takes(&plain), "a window");
    assert!(!Compiled { masked: true, windowed: false, ..own }.takes(&plain), "normal alone");
}

// While a plan's own pass is to come, a pass made that takes it stands in
// — the one binding the fewest pages —, not the full one, and counts as
// none standing in; a plan no pass made takes has the full one. On a
// device of its own: a hold stops every composite's passes on its engine.
#[test]
fn a_pass_made_that_takes_a_plan_stands_in_for_its_own_while_it_compiles() {
    let engine = an_engine_of_its_own();
    let composite = Composite::new(&engine).expect("compile the composite");
    let most = composite.pages.per_pass();
    assert!(most >= 7, "⛔premise: a pass binds seven pages ({most})");
    let own = Compiled {
        surface: None,
        modes: ResampleModes::default(),
        levels: 1,
        masked: false,
        windowed: false,
        normal: false,
        outlined: false,
        matted: false,
        still: false,
        pages: 1,
        variant: 0,
    };
    let three = Compiled { levels: 2, pages: 3, ..own };
    let seven = Compiled { pages: 7, ..own };
    let _ = composite.pass(&engine, seven, ResampleModes::default());
    let _ = composite.pass(&engine, three, ResampleModes::default());
    composite.settle();
    let made = |compiled| composite.passes.made(compiled).expect("made");
    let before = stood_in(&engine);
    engine.apart.hold();
    let given = composite.pass(&engine, own, ResampleModes::default());
    assert!(given == (made(three), three), "the one binding the fewest pages");
    assert_eq!(stood_in(&engine), before, "none stands in");
    let every_mode = Compiled { modes: ResampleModes::ALL, ..own };
    let full = (composite.full(&engine, None), Compiled::full(None, most));
    assert!(composite.pass(&engine, every_mode, ResampleModes::default()) == full, "no pass made takes it");
    assert_eq!(stood_in(&engine), before + 1);
    engine.apart.let_go();
    composite.settle();
    assert!(composite.pass(&engine, own, ResampleModes::default()) == (made(own), own), "its own once made");
}

// A pass a surface is shown by asks, behind it, for the one like it that
// reads in every camera mode, which stands in for a plan of another mode
// while that plan's own compiles; a pass of the tiles asks for none. Made
// at the hand's rest — on an engine of its own, where no other test's hand
// is at work.
#[test]
fn a_shown_pass_readies_the_one_that_reads_every_camera_mode() {
    let engine = &an_engine_of_its_own();
    let composite = Composite::new(engine).expect("compile the composite");
    let turned = |mode| {
        let inverse = [0.8, -0.6, 3.0, 0.6, 0.8, 1.0, 0.0, 0.0, 1.0];
        let map = ResampleMap::new(inverse, 1.0, mode, 10, 10).expect("a map");
        ResampleModes::default().with(&map.words())
    };
    let shown = Compiled {
        surface: Some("rgba8unorm"),
        modes: turned(ResampleMode::Nearest),
        levels: 1,
        masked: false,
        windowed: false,
        normal: true,
        outlined: false,
        matted: false,
        still: false,
        pages: 1,
        variant: 0,
    };
    let _ = composite.pass(engine, shown, ResampleModes::default());
    composite.settle();
    engine.apart.rests(engine);
    composite.settle();
    let camera = Compiled { modes: ResampleModes::CAMERA, ..shown };
    let wider = Compiled { pages: 3, ..shown };
    assert_eq!(composite.passes.asked_for(), [wider, camera, shown], "behind it");
    let made = composite.passes.made(camera).expect("made");
    let bilinear = Compiled { modes: turned(ResampleMode::Bilinear), ..shown };
    assert!(composite.pass(engine, bilinear, ResampleModes::default()) == (made, camera), "it stands in");
    let tiles = Compiled { surface: None, ..shown };
    let _ = composite.pass(engine, tiles, ResampleModes::default());
    composite.settle();
    assert!(!composite.passes.asked_for().contains(&Compiled { surface: None, ..camera }));
}

// 🚨A pass asks, behind it, for the one like it that binds a page more —
// of the tiles and of a surface alike —, which takes the plan once its
// ink lies on another page: no compile then, nor the full one standing in
// (the-first-stroke-after-launch-holds-one-screen-61-ms-on-the-surface).
// None past the pages a pass may bind. Made while the hand rests alone, none
// while a hand is at work (device.rs, `Apart`). On a device of its own: the
// stand-ins are counted on the engine.
#[test]
fn a_pass_readies_the_one_that_binds_a_page_more() {
    let engine = an_engine_of_its_own();
    let composite = Composite::new(&engine).expect("compile the composite");
    let widest = composite.pages.per_pass();
    assert!(widest > 4, "⛔premise: a pass binds more than four pages ({widest})");
    for surface in [None, Some("rgba8unorm")] {
        let own = Compiled {
            surface,
            modes: ResampleModes::default(),
            levels: 1,
            masked: false,
            windowed: false,
            normal: true,
            outlined: false,
            matted: false,
            still: false,
            pages: 1,
            variant: 0,
        };
        let _ = composite.pass(&engine, own, ResampleModes::default());
        composite.settle();
        let grown = Compiled { pages: 3, ..own };
        assert!(composite.passes.made(grown).is_none(), "{surface:?}: a hand at work, none till it rests");
        // What lays what stands still binds its page beside the plan's.
        let still = |pages| Compiled { still: true, pages, ..own };
        let asked = composite.passes.asked_for();
        assert_eq!((asked.contains(&still(3)), asked.contains(&still(1))), (surface.is_none(), false), "{surface:?}");
        engine.apart.rests(&engine);
        composite.settle();
        let made = composite.passes.made(grown).expect("made behind it at the rest");
        let before = stood_in(&engine);
        engine.apart.hold();
        assert!(composite.pass(&engine, grown, ResampleModes::default()) == (made, grown), "{surface:?}: its own, made");
        assert_eq!(stood_in(&engine), before, "{surface:?}: none stands in");
        engine.apart.let_go();
        composite.settle();
        // The top step too: the one below the widest readies the widest,
        // for a plan that binds all it does and none that binds fewer.
        let below = Compiled { pages: (widest + 1).next_power_of_two() / 2 - 1, ..own };
        let last = Compiled { pages: widest, ..own };
        let fewer = Compiled { pages: below.pages - 1, ..own };
        let _ = composite.pass(&engine, fewer, ResampleModes::default());
        assert!(!composite.passes.asked_for().contains(&last), "{surface:?}: a page more is the same step's");
        let _ = composite.pass(&engine, below, ResampleModes::default());
        engine.apart.rests(&engine);
        composite.settle();
        assert!(composite.passes.made(last).is_some(), "{surface:?}: the widest, made behind the one below");
        let _ = composite.pass(&engine, last, ResampleModes::default());
        composite.settle();
        let past = Compiled { pages: widest + 1, ..own };
        assert!(!composite.passes.asked_for().contains(&past), "{surface:?}: none past the widest");
        // The one that takes any plan is made already, and by no ask of these.
        let full = Compiled::full(surface, widest);
        let _ = composite.pass(&engine, Compiled { pages: below.pages, ..full }, ResampleModes::default());
        composite.settle();
        assert!(!composite.passes.asked_for().contains(&full), "{surface:?}: the full one, made with the executor");
    }
}

// 🚨A pass asks, behind it, for the one like it that reads in every mode
// its rows' maps read in once they move off whole pixels — the copies' too
// —: the plan's own the day a copy first moves so. A box's first stretch
// finds it made at the rest before: nothing compiles then, nor does the
// full one stand in (the-first-stretch-of-a-box-waits-for-the-lift-to-
// answer). Every row in the canvas's one mode, as the app asks them
// (composite_tree_plan.dart). On an engine of its own: the stand-ins are
// counted on the engine.
#[test]
fn a_pass_readies_the_one_its_copies_read_in_once_they_move() {
    let engine: &'static Engine = Box::leak(Box::new(an_engine_of_its_own()));
    let rig = Rig { engine, composite: Composite::new(engine).expect("compile the composite") };
    let canvas = |inverse| {
        ResampleMap::new(inverse, 1.0, ResampleMode::Bilinear, 2 * TILE, 2 * TILE).expect("a map")
    };
    let moved = |dx: f64, dy: f64| canvas([1.0, 0.0, -dx, 0.0, 1.0, -dy, 0.0, 0.0, 1.0]);
    let held = |map| {
        let mut scene = rows();
        scene.steps = vec![
            with_map(0, moved(0.0, 0.0), WHOLE, NORMAL),
            with_map(1, map, 40000, MULTIPLY),
            with_map(2, moved(-129.0, 3.0), WHOLE, SCREEN),
        ];
        scene
    };
    let lifted = moved(37.0, -50.0);
    // Half again as wide, from where it was lifted to.
    let stretched = canvas([1.0 / 1.5, 0.0, 0.0, 0.0, 1.0, 50.0, 0.0, 0.0, 1.0]);
    assert!(lifted.is_copy() && !stretched.is_copy(), "⛔premise: a copy, then not");
    let _ = widest_on(&rig, &held(lifted));
    rig.composite.settle();
    let own = *rig.composite.passes.asked_for().last().expect("the lifted plan's own");
    assert_eq!(own.modes, ResampleModes::default(), "⛔premise: every row a copy, read in none");
    let its_own = Compiled { modes: ResampleModes::default().with(&stretched.words()), ..own };
    assert!(rig.composite.passes.made(its_own).is_none(), "a hand at work, none till it rests");
    engine.apart.rests(engine);
    rig.composite.settle();
    assert!(rig.composite.passes.made(its_own).is_some(), "made behind it at the rest");
    let before = stood_in(engine);
    engine.apart.hold();
    let picture = widest_on(&rig, &held(stretched));
    assert_eq!(stood_in(engine), before, "none stands in");
    assert!(!rig.composite.passes.compiling(), "none compiles for it");
    engine.apart.let_go();
    rig.composite.settle();
    assert!(picture == widest(&held(stretched)), "the stretched rows' picture");
}

// 🚨The app's rest is the rest the passes asked behind wait for: told
// the hand rests (`gpu_engine_pictures_rest`, the app's
// `GpuEngine._rests`), the engine makes them — the one call out of the
// tests that says a hand rests. 🔬검증/메인PC 12-15 (card the-first-stroke-
// after-launch-holds-one-screen-61-ms-on-the-surface): with that call's
// rest gone every test stayed green, the tests each saying it themselves,
// and in the app no pass asked behind would ever be made.
#[test]
fn the_app_s_rest_makes_the_passes_asked_behind() {
    let engine = an_engine_of_its_own();
    let composite = Composite::new(&engine).expect("compile the composite");
    let own = Compiled {
        surface: None,
        modes: ResampleModes::default(),
        levels: 1,
        masked: false,
        windowed: false,
        normal: true,
        outlined: false,
        matted: false,
        still: false,
        pages: 1,
        variant: 0,
    };
    let _ = composite.pass(&engine, own, ResampleModes::default());
    composite.settle();
    let grown = Compiled { pages: 3, ..own };
    assert!(composite.passes.made(grown).is_none(), "⛔premise: asked behind, a hand at work");
    // SAFETY: the engine is live through the call, and till what it hands
    // over has run — waited for on its thread below.
    unsafe { gpu_engine_pictures_rest(&engine, Listener::of(told), numbered()) };
    engine.on_thread(|| ());
    composite.settle();
    assert!(composite.passes.made(grown).is_some(), "made at the app's rest");
}

// A pass made at a rest that a plan then asks for is the plan's from then
// on, counted with the plans' — it came back made and kept the mark of one
// asked behind (🔬검증/메인PC 12-16, card
// the-first-stretch-of-a-box-waits-for-the-lift-to-answer).
#[test]
fn a_pass_made_at_a_rest_then_asked_by_a_plan_is_the_plans() {
    let engine = an_engine_of_its_own();
    let composite = Composite::new(&engine).expect("compile the composite");
    let own = Compiled {
        surface: None,
        modes: ResampleModes::default(),
        levels: 1,
        masked: false,
        windowed: false,
        normal: true,
        outlined: false,
        matted: false,
        still: false,
        pages: 1,
        variant: 0,
    };
    let _ = composite.pass(&engine, own, ResampleModes::default());
    composite.settle();
    let grown = Compiled { pages: 3, ..own };
    // SAFETY: the engine is live through the call, and till what it hands
    // over has run — waited for on its thread below.
    unsafe { gpu_engine_pictures_rest(&engine, Listener::of(told), numbered()) };
    engine.on_thread(|| ());
    composite.settle();
    assert!(composite.passes.made(grown).is_some(), "⛔premise: made at the rest");
    assert!(!composite.passes.asked_by_plans().contains(&grown), "⛔premise: asked behind");
    let _ = composite.pass(&engine, grown, ResampleModes::default());
    assert!(composite.passes.asked_by_plans().contains(&grown), "a plan's from here on");
}

// A pass asked behind that a plan then asks for is the plan's: compiled
// apart as any plan's own is, the hand at work or at rest.
#[test]
fn a_pass_asked_behind_then_by_a_plan_comes_with_no_rest() {
    let engine = an_engine_of_its_own();
    let composite = Composite::new(&engine).expect("compile the composite");
    let own = Compiled {
        surface: None,
        modes: ResampleModes::default(),
        levels: 1,
        masked: false,
        windowed: false,
        normal: true,
        outlined: false,
        matted: false,
        still: false,
        pages: 1,
        variant: 0,
    };
    let _ = composite.pass(&engine, own, ResampleModes::default());
    composite.settle();
    let grown = Compiled { pages: 3, ..own };
    assert!(composite.passes.made(grown).is_none(), "⛔premise: asked behind, a hand at work");
    let _ = composite.pass(&engine, grown, ResampleModes::default());
    composite.settle();
    assert!(composite.passes.made(grown).is_some(), "a plan's own now");
}

// A plan composited on a pass made that takes it, its own still to come,
// is the picture its own pass makes once made — the rows scene's, pinned.
#[test]
fn a_plan_on_a_pass_that_takes_it_is_the_picture_of_its_own() {
    let engine: &'static Engine = Box::leak(Box::new(an_engine_of_its_own()));
    let rig = Rig { engine, composite: Composite::new(engine).expect("compile the composite") };
    let own = Compiled {
        surface: None,
        modes: ResampleModes::default(),
        levels: 1,
        masked: false,
        windowed: false,
        normal: false,
        outlined: false,
        matted: false,
        still: false,
        pages: 3,
        variant: 0,
    };
    let wider = Compiled { levels: 2, pages: rig.composite.pages.per_pass(), ..own };
    let _ = rig.composite.pass(engine, wider, ResampleModes::default());
    rig.composite.settle();
    let before = stood_in(engine);
    engine.apart.hold();
    let on_the_wider = widest_on(&rig, &rows());
    assert!(rig.composite.passes.asked_for().contains(&own), "⛔premise: the rows' plan's own");
    assert!(rig.composite.passes.made(own).is_none(), "⛔premise: still to come");
    assert_eq!(stood_in(engine), before, "⛔premise: not on the full one");
    assert_pinned("composite/rows", &on_the_wider);
    engine.apart.let_go();
    rig.composite.settle();
    assert!(rig.composite.passes.made(own).is_some());
    assert!(widest_on(&rig, &rows()) == on_the_wider);
}

// The executor an app opens has the tiles' full pass and the surface's,
// both made as it is (`Composite::showing`): its first show compiles
// nothing, and nothing is left to compile apart. Where the adapter stores
// to no such surface it has the tiles' alone.
#[test]
fn an_executor_opened_to_show_has_both_full_passes() {
    let engine = first_engine();
    for format in [wgpu::TextureFormat::Rgba8Unorm, wgpu::TextureFormat::Bgra8Unorm] {
        let composite = Composite::showing(engine, Some(format)).expect("the executor");
        let made = |output| composite.fulls.cell(output).get().is_some();
        assert!(made(None), "the tiles' ({format:?})");
        let shown = super::storage_format(format).filter(|_| crate::platform::stores(engine, format));
        assert!(made(shown), "the surface's ({format:?})");
        assert_eq!(composite.fulls.outputs().len(), 1 + usize::from(shown.is_some()), "no other ({format:?})");
        assert!(composite.passes.asked_for().is_empty(), "nor a plan's own ({format:?})");
        assert!(!composite.passes.compiling(), "nothing compiled apart ({format:?})");
    }
}

// A plan's pass compiled for its own R1 modes, stack levels and masked
// steps, on a thread, composites what the full one does, which serves
// until it is made: once made, every pinned scene and screen comes out the
// same from it, and a turned row under a mask.
#[test]
fn a_pass_compiled_for_a_plan_composites_as_the_full_one() {
    let scenes = scenes();
    let (page, _) = composited_canvas();
    let screens = || -> Vec<u8> {
        let shown_by = |(_, map)| {
            let texture = surface(SCREEN_SIZE, wgpu::TextureFormat::Rgba8Unorm);
            shown_on(apart(), &page, map, &texture, whole_screen())
        };
        cameras().into_iter().flat_map(shown_by).collect()
    };
    let mask = masked(SPOTTED_AT, SPOTTED_SIZE, spotted_byte);
    let white = over_blue(|_, _| 0xffff_ffff, masked_row(pose_row(1, "turn", WHOLE, NORMAL)));
    let under_the_mask = || under_on(apart(), &white, Some(&mask.mask()), apart().composite.widest());
    scenes.iter().for_each(|(_, scene)| drop(widest_on(apart(), scene)));
    drop(screens());
    let by_the_full = under_the_mask();
    apart().composite.settle();
    for (name, scene) in &scenes {
        assert_pinned(&format!("composite/{name}"), &widest_on(apart(), scene));
    }
    assert_pinned("composite/screen", &screens());
    assert!(under_the_mask() == by_the_full);
    // The rows scene's maps are all copies and it opens no group and lays
    // nothing under a mask: a pass compiled for no mode, holding one level,
    // with no mask, every blend (a multiply and a screen row), binding the
    // the three its rows read, a step. The masked turn is one level, Blend's,
    // with the mask, laid in normal alone, binding its one page.
    let copies = Compiled {
        surface: None,
        modes: ResampleModes::default(),
        levels: 1,
        masked: false,
        windowed: false,
        normal: false,
        outlined: false,
        matted: false,
        still: false,
        pages: 3,
        variant: 0,
    };
    let turned = ResampleModes::default().with(&pose("turn").words());
    let masked_turn = Compiled { modes: turned, masked: true, normal: true, pages: 1, ..copies };
    let passes = &apart().composite.passes;
    assert!(passes.made(copies).is_some());
    assert!(passes.made(masked_turn).is_some());
}

// A plan whose every step lays in normal — a folder opened, its rows and its
// close — takes a pass compiled for normal alone, the same bytes as the pass
// of every mode; one with a step in another mode takes the pass of every
// mode (card a-transform-drag-over-folder-rows-draws-a-frame-in-a-third-of-
// a-second, 2026-12-09: 🔬the Surface's GPU took 42–44% less over the same
// rows with the modes left out). The pass compiled so lays every step in
// normal, whatever its mode: a plan of other modes put through it comes out
// as the plan of normal ones. On a composite asked for nothing yet, the
// first plan is the full pass's.
#[test]
fn a_plan_laid_in_normal_alone_takes_a_pass_without_the_modes() {
    let rig = Rig::new();
    let in_normal = |step: Step| match step {
        Step::Row { set, keys, chain, map, matrix, opacity, mode: _, masked } => {
            Step::Row { set, keys, chain, map, matrix, opacity, mode: NORMAL, masked }
        }
        Step::Close { opacity, mode: _, matrix, chain } => Step::Close { opacity, mode: NORMAL, matrix, chain },
        other => other,
    };
    let mut normal = folders();
    normal.steps = normal.steps.into_iter().map(in_normal).collect();
    let by_the_full = widest_on(&rig, &normal);
    rig.composite.settle();
    let asked = rig.composite.passes.asked_by_plans();
    let [own] = asked[..] else { panic!("one pass asked for: {asked:?}") };
    assert!(own.normal, "a folder of normal rows closed in normal asks for normal alone: {own:?}");
    assert!(widest_on(&rig, &normal) == by_the_full, "the same bytes by its own pass");
    let _ = widest_on(&rig, &folders());
    rig.composite.settle();
    let asked = rig.composite.passes.asked_by_plans();
    let every_mode = asked.iter().copied().find(|each| !each.normal);
    assert!(
        every_mode.is_some_and(|each| Compiled { normal: true, ..each } == own),
        "an overlay row and a multiply close ask for every mode: {asked:?}",
    );
    assert_pinned("composite/folders", &widest_on(&rig, &folders()));
    let every_mode = every_mode.expect("asked for above");
    let composite = &rig.composite;
    let normal_alone = Compiled { normal: true, ..every_mode };
    composite.passes.put(every_mode, compile(rig.engine, (&composite.pages, &composite.onto), normal_alone));
    assert!(widest_on(&rig, &folders()) == by_the_full, "the pass for normal alone lays every mode in normal");
}

// A keyed row in every pose comes out the same from the full pass and from
// its plan's own once made. On a composite asked for nothing yet, the first
// plan of each pass is the full pass's — blur's of Blend, turn-pick's of
// Pick, move's of the copies.
// 🔬The keyed blur went red on the Surface alone, in the whole crate's run
// and never in the composite's tests five times over (캔버스 베이스,
// 11-14/15): there the one thread that compiles plans' passes has every
// test's, so which pass the shared rig's run took was the run's timing.
// The main PC's two passes laid the same bytes in every pose (11-15).
#[test]
fn a_keyed_row_composites_as_the_full_pass_through_its_plans_own() {
    let rig = Rig::new();
    assert!(rig.composite.passes.asked_for().is_empty());
    let first_of_each = ["blur", "turn-pick", "move"];
    let rest = KEYED_POSES.into_iter().filter(|name| !first_of_each.contains(name));
    let by_the_full: Vec<(&str, Vec<u8>)> = first_of_each
        .into_iter()
        .chain(rest)
        .map(|name| (name, widest_on(&rig, &keyed_in(name).1)))
        .collect();
    rig.composite.settle();
    for (name, by_the_full) in &by_the_full {
        let (_, scene) = keyed_in(name);
        assert_same(&widest_on(&rig, &scene), by_the_full, &scene.tiles, format_args!("keyed {name}"));
    }
}

// ---- Where a row is live ----

/// The output tiles the liveness tests look at: three along the strip, one
/// far past it, one under it.
const LOOKED_AT: [(i32, i32); 5] = [(0, 0), (1, 0), (2, 0), (5, 0), (0, 1)];

/// The output tiles along a strip of four.
const STRIP: [(i32, i32); 4] = [(0, 0), (1, 0), (2, 0), (3, 0)];

/// Moved half a pixel, a pose other than a copy: a row reads its box
/// widened by 16 px.
fn half_a_pixel() -> ResampleMap {
    let half = [1.0, 0.0, 0.5, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0];
    ResampleMap::new(half, 1.0, ResampleMode::Blend, TILE, TILE).unwrap()
}

// A row is live on the output tiles where it reads a stored tile on its
// pages. A strip of four tiles, each on the page of its column:
// - moved two tiles left, a copy, it is a step a page: page 2 lays output
//   tile 0 alone, page 3 tile 1 alone, and nothing reaches tile 2 or past;
// - moved half a pixel, any other pose, it reads its box widened by 16 px:
//   every tile along the strip, the one under it by its top 16 px, and not
//   the one far past it.
#[test]
fn a_row_is_live_where_it_reads_a_stored_tile() {
    let mut pool = Pool::default();
    let sets = vec![pool.set(53, (0, 0), (4, 1), |c, _| Some(c as u16))];
    let live = |map: ResampleMap| {
        let steps = [with_map(0, map, WHOLE, NORMAL)];
        let laid = super::lay(&steps, &sets, &LOOKED_AT, 4, 4).expect("lay");
        laid.into_iter().map(|each| (each.pages, each.live)).collect::<Vec<_>>()
    };
    assert_eq!(
        live(ResampleMap::moved(-2 * TILE as i32, 0)),
        [
            (vec![2], vec![true, false, false, false, false]),
            (vec![3], vec![false, true, false, false, false]),
        ]
    );
    assert_eq!(live(half_a_pixel()), [(vec![0, 1, 2, 3], vec![true, true, true, false, true])]);
}

// A row in a pose other than a copy, reaching more pages than a pass binds,
// is laid a group of output tiles at a time, a tile's pages never parted.
// Moved half a pixel over the strip, output tile c reads the tiles either
// side of it: 0 and 1, 0 to 2, 1 to 3, 2 and 3. At three pages a pass the
// first two output tiles are one group and the last two another; at four,
// all are one.
#[test]
fn a_row_s_output_tiles_are_grouped_by_the_pages_a_pass_binds() {
    let mut pool = Pool::default();
    let sets = vec![pool.set(53, (0, 0), (4, 1), |c, _| Some(c as u16))];
    let steps = [with_map(0, half_a_pixel(), WHOLE, NORMAL)];
    let groups = |pages_per_pass| {
        let laid = super::lay(&steps, &sets, &STRIP, 4, pages_per_pass).expect("lay");
        laid.into_iter().map(|each| (each.pages, each.live)).collect::<Vec<_>>()
    };
    assert_eq!(
        groups(3),
        [
            (vec![0, 1, 2], vec![true, true, false, false]),
            (vec![1, 2, 3], vec![false, false, true, true]),
        ]
    );
    assert_eq!(groups(4), [(vec![0, 1, 2, 3], vec![true; 4])]);
}

// Laid a group of output tiles at a time, a row lays what R1 resamples, a
// pass a group; over a row under it, it composites as when one pass binds
// every page, the stack kept between the groups.
#[test]
fn a_row_laid_a_group_at_a_time_composites_as_in_one() {
    let picture = picture_of(|x, y| texel(57, x, y), (4 * TILE, TILE));
    let strip = |steps: Vec<Step>| {
        let mut pool = Pool::default();
        let sets = vec![
            pool.set(57, (0, 0), (4, 1), |c, _| Some(c as u16)),
            pool.set(58, (0, 0), (4, 1), |_, _| Some(4)),
        ];
        Scene {
            chains: Vec::new(),
            pool,
            sets,
            keys: Vec::new(),
            matrices: Vec::new(),
            steps,
            tiles: STRIP.to_vec(),
        }
    };
    let alone = strip(vec![with_map(0, half_a_pixel(), WHOLE, NORMAL)]);
    let (out, passes) = composite(&alone, within(3, usize::MAX));
    assert!(out == resampled(&half_a_pixel(), &picture, &STRIP));
    assert_eq!(passes, 2);
    let over = strip(vec![
        row(1, (0, 0), WHOLE, NORMAL),
        with_map(0, half_a_pixel(), 50000, MULTIPLY),
    ]);
    let (out, passes) = composite(&over, within(3, usize::MAX));
    assert!(out == widest(&over));
    assert_eq!(passes, 3);
}

// An output tile reading more pages than a pass binds reads its row's
// tiles under it gathered onto a page of their own, their stored bytes: a
// grid of three by two tiles, each on its own page, moved half a pixel
// each way — an output tile reads the tiles about it, up to six pages —
// composites at two pages a pass, and at one, as when one pass binds them
// all: alone, R1's resample, and over a row under it.
#[test]
fn an_output_tile_reading_past_a_pass_s_pages_reads_them_gathered() {
    let both = [1.0, 0.0, 0.5, 0.0, 1.0, 0.5, 0.0, 0.0, 1.0];
    let half = ResampleMap::new(both, 1.0, ResampleMode::Blend, TILE, TILE).unwrap();
    let picture = picture_of(|x, y| texel(61, x, y), (3 * TILE, 2 * TILE));
    let tiles = [(0, 0), (1, 0), (2, 0), (0, 1), (1, 1), (2, 1)];
    let grid = |steps: Vec<Step>| {
        let mut pool = Pool::default();
        let sets = vec![
            pool.set(61, (0, 0), (3, 2), |c, r| Some((r * 3 + c) as u16)),
            pool.set(62, (0, 0), (3, 2), |_, _| Some(6)),
        ];
        Scene {
            chains: Vec::new(),
            pool,
            sets,
            keys: Vec::new(),
            matrices: Vec::new(),
            steps,
            tiles: tiles.to_vec(),
        }
    };
    let alone = grid(vec![with_map(0, half, WHOLE, NORMAL)]);
    let over = grid(vec![row(1, (0, 0), WHOLE, NORMAL), with_map(0, half, 50000, MULTIPLY)]);
    let (whole, under) = (widest(&alone), widest(&over));
    assert!(whole == resampled(&half, &picture, &tiles));
    for pages in [1, 2] {
        assert!(composite(&alone, within(pages, usize::MAX)).0 == whole, "{pages} alone");
        assert!(composite(&over, within(pages, usize::MAX)).0 == under, "{pages} over");
    }
}

// The kernel samples a row only where it is live: a row over two output
// tiles, made dead on the second, lays its pixels on the first as a whole
// run does, and nothing on the second.
#[test]
fn a_row_lays_nothing_where_it_is_not_live() {
    let Rig { engine, composite } = rig();
    let mut pool = Pool::default();
    let sets = vec![pool.set(54, (0, 0), (2, 1), |_, _| Some(0))];
    let pages = pool.upload(engine);
    let steps = [row(0, (0, 0), WHOLE, NORMAL)];
    let plan = Plan {
        pages: &pages,
        sets: &sets,
        keys: &[],
        matrices: &[],
        chains: &[],
        steps: &steps,
        mask: None,
        stamps: None,
        variant: 0,
    };
    let tiles = [(0, 0), (1, 0)];
    let whole = composite.run(engine, &plan, &tiles, NO_EDGE, composite.widest());
    let whole = read_buffer(engine, &whole.expect("composite").out);
    let mut laid = super::lay(&steps, &sets, &tiles, 1, 1).expect("lay");
    laid[0].live[1] = false;
    let out = super::spares::out_of(engine, tiles.len());
    let mut encoding = Encoding::new(engine);
    composite
        .walk_laid(
            &mut encoding,
            engine,
            &plan,
            &laid,
            &tiles,
            NO_EDGE,
            None,
            &super::Target::Tiles { onto: &out, first: 0 },
            composite.widest(),
        )
        .expect("walk");
    encoding.submit();
    let culled = read_buffer(engine, &out);
    let half = (TILE_TEXELS * 4) as usize;
    assert!(culled[..half] == whole[..half], "the live tile");
    assert!(whole[half..].iter().any(|&byte| byte != 0), "the row reaches the second tile");
    assert!(culled[half..].iter().all(|&byte| byte == 0), "the dead tile");
}

// 🚨A picture's tiles are put by the run's last pass itself, on a page it
// binds to put on (to_tiles.wgsl), and the device refuses one buffer read
// and put in one pass: onto a page its plan lays rows from, they are made
// apart and copied there, each to its place and nothing beside it. ↩️Such a
// run was refused till 2027-01-01, when a screen came to be composed of what
// another shows (`Screen::compose_shown`): it failed by chance, where the two
// lay on one page of the pictures' pool.
#[test]
fn a_picture_is_put_on_a_page_its_plan_reads() {
    let Rig { engine, composite } = rig();
    let mut pool = Pool::default();
    let sets = vec![pool.set(54, (0, 0), (2, 1), |_, _| Some(0))];
    let read = pool.upload(engine);
    let bytes = read[0].size();
    let page = engine.device().create_buffer(&wgpu::BufferDescriptor {
        label: Some("a page of rows and of pictures"),
        size: bytes + 3 * TILE_BYTES,
        usage: wgpu::BufferUsages::STORAGE | wgpu::BufferUsages::COPY_DST | wgpu::BufferUsages::COPY_SRC,
        mapped_at_creation: false,
    });
    engine.queue.write_buffer(&page, 0, &read_buffer(engine, &read[0]));
    let pages = [page];
    let steps = [row(0, (0, 0), WHOLE, NORMAL)];
    let plan = Plan {
        pages: &pages,
        sets: &sets,
        keys: &[],
        matrices: &[],
        chains: &[],
        steps: &steps,
        mask: None,
        stamps: None,
        variant: 0,
    };
    let (tiles, rows) = ([(0, 0), (1, 0)], (bytes / TILE_BYTES) as u16);
    let places = [rows + 2, rows].map(|slot| TileAt { page: 0, slot });
    // Its edge crosses both.
    let edge = [0, 0, 2 * TILE as i32, TILE as i32 / 2];
    let of = |edge| {
        let ran = composite.run(engine, &plan, &tiles, edge, composite.widest()).expect("run");
        read_buffer(engine, &ran.out)
    };
    let (ran, whole) = (of(edge), of(NO_EDGE));
    let (tile, rows) = (TILE_BYTES as usize, bytes as usize);
    assert!(ran[..tile] != ran[tile..] && ran != whole, "the premise");

    let onto = super::Placed { pages: &pages, at: &places };
    composite.run_onto(engine, &plan, &tiles, edge, onto, composite.widest()).expect("put");
    let put = read_buffer(engine, &pages[0]);
    assert!(put[..rows] == read_buffer(engine, &read[0])[..], "the rows it reads stay");
    assert!(put[rows..rows + tile] == ran[tile..], "the second's place");
    assert!(put[rows + tile..rows + 2 * tile].iter().all(|&byte| byte == 0), "and nothing between");
    assert!(put[rows + 2 * tile..] == ran[..tile], "the first's place");
}

// A page given back is the engine's stand-in in a pool's pages
// (`Engine::no_page`): a picture put onto a pool that names it, of a plan
// whose own pool names it too, is put — on the page its place is on, the
// one it binds to put on —, the run's tile at its place and nothing beside
// it (관제 2026-11-26 14:06: S5_BA cut 352 was refused so on build
// 13baeeeb6, and the canvas stopped there).
#[test]
fn a_picture_is_put_where_both_pools_name_the_stand_in_for_a_page_given_back() {
    let Rig { engine, composite } = rig();
    let mut pool = Pool::default();
    let sets = vec![pool.set(55, (0, 0), (1, 1), |_, _| Some(0))];
    let mut pages = pool.upload(engine);
    pages.push(engine.no_page());
    let steps = [row(0, (0, 0), WHOLE, NORMAL)];
    let plan = Plan {
        pages: &pages,
        sets: &sets,
        keys: &[],
        matrices: &[],
        chains: &[],
        steps: &steps,
        mask: None,
        stamps: None,
        variant: 0,
    };
    let page = engine.device().create_buffer(&wgpu::BufferDescriptor {
        label: Some("a picture's page"),
        size: 2 * TILE_BYTES,
        usage: wgpu::BufferUsages::STORAGE | wgpu::BufferUsages::COPY_SRC,
        mapped_at_creation: false,
    });
    let onto_pages = [engine.no_page(), page.clone()];
    let onto = super::Placed { pages: &onto_pages, at: &[TileAt { page: 1, slot: 1 }] };
    composite.run_onto(engine, &plan, &[(0, 0)], NO_EDGE, onto, composite.widest()).expect("put");
    let ran = composite.run(engine, &plan, &[(0, 0)], NO_EDGE, composite.widest()).expect("run");
    let (put, tile) = (read_buffer(engine, &page), TILE_BYTES as usize);
    let ran = read_buffer(engine, &ran.out);
    assert!(ran.iter().any(|&byte| byte != 0), "premise: the row lays something");
    assert!(put[tile..] == ran[..], "its place: the run's tile");
    assert!(put[..tile].iter().all(|&byte| byte == 0), "and nothing beside it");
}

// A step's bit is its own past the first word of steps: forty rows, two on
// output tile 0 alone (steps 16 and 33, each where another word's or
// another bit's step is dead there) and the rest on tile 1 alone. Tile 0
// is the two rows by themselves, tile 1 the rest by themselves.
#[test]
fn a_row_s_bit_is_its_own_past_a_word_of_steps() {
    let Rig { engine, composite } = rig();
    let mut pool = Pool::default();
    let on_first = pool.set(55, (0, 0), (1, 1), |_, _| Some(0));
    let on_second = pool.set(56, (1, 0), (1, 1), |_, _| Some(0));
    let sets = vec![on_first, on_second];
    let pages = pool.upload(engine);
    let first = [16, 33];
    let lays = |steps: &[Step]| {
        let plan = Plan {
            pages: &pages,
            sets: &sets,
            keys: &[],
            matrices: &[],
            chains: &[],
            steps,
            mask: None,
            stamps: None,
            variant: 0,
        };
        let done = composite.run(engine, &plan, &[(0, 0), (1, 0)], NO_EDGE, composite.widest());
        read_buffer(engine, &done.expect("composite").out)
    };
    let step = |k: usize| {
        let set = usize::from(!first.contains(&k));
        row(set, (0, 0), 20000 + 1000 * k as u32, [NORMAL, MULTIPLY, SCREEN][k % 3])
    };
    let all: Vec<Step> = (0..40).map(step).collect();
    let alone: Vec<Step> = first.iter().map(|&k| step(k)).collect();
    let rest: Vec<Step> = (0..40).filter(|k| !first.contains(k)).map(step).collect();
    let half = (TILE_TEXELS * 4) as usize;
    let (together, by_first, by_rest) = (lays(&all), lays(&alone), lays(&rest));
    assert!(together[..half] == by_first[..half], "tile 0");
    assert!(together[half..] == by_rest[half..], "tile 1");
}

// ---- Under a selection (R28) ----

/// `row` laid under the plan's mask.
pub(crate) fn masked_row(mut row: Step) -> Step {
    let Step::Row { masked, .. } = &mut row else {
        unreachable!("only a row is masked");
    };
    *masked = true;
    row
}

/// Composites `scene` under `mask` within `budget`: the output's bytes, or
/// none where the plan is refused.
fn under(scene: &Scene, mask: Option<&Mask>, budget: Budget) -> Option<Vec<u8>> {
    under_on(rig(), scene, mask, budget)
}

fn under_on(rig: &Rig, scene: &Scene, mask: Option<&Mask>, budget: Budget) -> Option<Vec<u8>> {
    let Rig { engine, composite } = rig;
    let pages = scene.pool.upload(engine);
    let plan = Plan {
        mask,
        ..scene.plan(&pages)
    };
    let done = composite.run(engine, &plan, &scene.tiles, NO_EDGE, budget)?;
    Some(read_buffer(engine, &done.out))
}

const BLUE: u32 = 30 | 90 << 8 | 220 << 16 | 255 << 24;
const RED: u32 = 200 | 100 << 8 | 50 << 16 | 255 << 24;

/// Opaque blue on tile (0, 0) under red laid whole, normal, under the
/// plan's mask.
fn red_over_blue() -> Scene {
    let mut pool = Pool::default();
    let sets = vec![
        pool.drawn(|_, _| BLUE, (0, 0), (1, 1), |_, _| Some(0)),
        pool.drawn(|_, _| RED, (0, 0), (1, 1), |_, _| Some(0)),
    ];
    Scene {
        chains: Vec::new(),
        pool,
        sets,
        keys: Vec::new(),
        matrices: Vec::new(),
        steps: vec![row(0, (0, 0), WHOLE, NORMAL), masked_row(row(1, (0, 0), WHOLE, NORMAL))],
        tiles: vec![(0, 0)],
    }
}

// A masked row is laid at its opacity under the mask's byte at its pixel,
// here the output's: red whole under 128 lands on opaque blue as red at 128 does —
// (200·32896 + 30·32639)/65535, 115, and the like (a stroke at 128 lands
// the same, dab/tests.rs) — whole under 255, and not at all under 0 or
// past the box, [1, 6) each way, though the plane holds 255 past its
// width.
#[test]
fn a_masked_row_is_laid_under_the_mask_s_byte() {
    let mask = masked((1, 1), (5, 5), |x, y| match (x, y) {
        (1, 1) => 128,
        (2, 2) => 0,
        _ => 255,
    });
    let scene = red_over_blue();
    let out = under(&scene, Some(&mask.mask()), rig().composite.widest()).expect("composite");
    let at = |x, y| pixel_at(&out, &scene.tiles, x, y);
    let (red, blue) = (bytes_of(RED), bytes_of(BLUE));
    assert_eq!(at(1, 1), [115, 95, 135, 255]);
    assert_eq!([at(3, 3), at(5, 5)], [red; 2]);
    assert_eq!([at(2, 2), at(0, 0), at(6, 5), at(5, 6), at(100, 3)], [blue; 5]);
}

// A masked row reads its mask in its own space, where its map takes the
// pixel: moved by (2, 1), red under the mask's 128 at (1, 1) lands at
// (3, 2), and the mask's 0 at (2, 2) keeps blue at (4, 3).
#[test]
fn a_moved_masked_row_reads_its_mask_where_it_moves() {
    let mask = masked((1, 1), (5, 5), |x, y| match (x, y) {
        (1, 1) => 128,
        (2, 2) => 0,
        _ => 255,
    });
    let mut scene = red_over_blue();
    scene.steps[1] = masked_row(row(1, (2, 1), WHOLE, NORMAL));
    let out = under(&scene, Some(&mask.mask()), rig().composite.widest()).expect("composite");
    let at = |x, y| pixel_at(&out, &scene.tiles, x, y);
    let (red, blue) = (bytes_of(RED), bytes_of(BLUE));
    assert_eq!(at(3, 2), [115, 95, 135, 255]);
    assert_eq!([at(5, 4), at(7, 6)], [red; 2]);
    assert_eq!([at(4, 3), at(1, 1), at(2, 1), at(8, 6), at(7, 7)], [blue; 5]);
}

// A plan's mask no step is laid under changes nothing: no pass reads a row
// of it.
#[test]
fn a_mask_no_step_lies_under_changes_nothing() {
    let mut scene = red_over_blue();
    scene.steps[1] = row(1, (0, 0), WHOLE, NORMAL);
    let mask = masked((1, 1), (5, 5), |_, _| 0);
    let got = under(&scene, Some(&mask.mask()), rig().composite.widest()).expect("composite");
    assert_same(&got, &widest(&scene), &scene.tiles, "under the mask");
}

/// A mask's box, off the tile grid, and its bytes there, each its own.
const SPOTTED_AT: (i32, i32) = (-40, 20);
const SPOTTED_SIZE: (u32, u32) = (250, 200);

fn spotted_byte(x: i32, y: i32) -> u8 {
    (mix(x as u32 ^ mix(y as u32)) & 0xff) as u8
}

/// Opaque blue on tiles (0, 0) to (1, 1) under `posed`, of set 1: `pixel`'s
/// over the tiles from (-1, -1) to (3, 3).
fn over_blue(pixel: impl Fn(i32, i32) -> u32, posed: Step) -> Scene {
    let mut pool = Pool::default();
    let sets = vec![
        pool.drawn(|_, _| BLUE, (0, 0), (2, 2), |_, _| Some(0)),
        pool.drawn(pixel, (-1, -1), (5, 5), |_, _| Some(0)),
    ];
    Scene {
        chains: Vec::new(),
        pool,
        sets,
        keys: Vec::new(),
        matrices: Vec::new(),
        steps: vec![row(0, (0, 0), WHOLE, NORMAL), posed],
        tiles: vec![(0, 0), (1, 0), (0, 1), (1, 1)],
    }
}

// A masked row's mask is read as its pixels are, through its map by R1 in
// its mode: opaque white under a mask lays as a row of white whose alpha is
// the mask's byte, posed the same — in every pose R1 takes, and however few
// output tiles a pass takes, each reading the rows of the mask its map
// reads there. The white reaches past the box further than any tent, so
// only the mask's edge is resampled; its row holds nothing where the mask
// does, so Pick votes for one word where the mask's vote is for its 0.
#[test]
fn a_posed_row_reads_its_mask_as_it_reads_its_pixels() {
    let ((x0, y0), (width, height)) = (SPOTTED_AT, SPOTTED_SIZE);
    let mask = masked(SPOTTED_AT, SPOTTED_SIZE, spotted_byte);
    let inside = move |x, y| {
        (x0..x0 + width as i32).contains(&x) && (y0..y0 + height as i32).contains(&y)
    };
    let alpha = move |x, y| match (inside(x, y), spotted_byte(x, y)) {
        (true, byte @ 1..) => 0x00ff_ffff | u32::from(byte) << 24,
        _ => 0,
    };
    for name in POSES {
        let white = over_blue(|_, _| 0xffff_ffff, masked_row(pose_row(1, name, WHOLE, NORMAL)));
        let want = widest(&over_blue(alpha, pose_row(1, name, WHOLE, NORMAL)));
        for budget in [rig().composite.widest(), within(1, 1), within(1, 3)] {
            let got = under(&white, Some(&mask.mask()), budget).expect("composite");
            assert_same(&got, &want, &white.tiles, format_args!("{name} at {budget:?}"));
        }
    }
}

// ---- The range mark (F-568) ----

const MARK_WHITE: [u8; 4] = [255, 255, 255, 128];
const MARK_BLACK: [u8; 4] = [0, 0, 0, 128];

/// What a mark lays inside its range where a pixel's centre lies at
/// (`u`, `v`) of the row, Q.16, the press moved by `shift`, Q.16: its
/// cell's colour, the cell floor((p − shift) / 8) each way.
fn checker((u, v): (i64, i64), [sx, sy]: [i32; 2]) -> [u8; 4] {
    let cell = |p: i64, shift: i32| (p - i64::from(shift)).div_euclid(8 << 16);
    match (cell(u, sx) + cell(v, sy)).rem_euclid(2) {
        0 => MARK_WHITE,
        _ => MARK_BLACK,
    }
}

/// Pixel `x`'s centre, Q.16.
fn centre(x: i32) -> i64 {
    (i64::from(x) << 16) + (1 << 15)
}

/// A range off the tile grid, with a hole out of it.
fn in_range(x: i32, y: i32) -> bool {
    (3..203).contains(&x) && (2..102).contains(&y) && !((x - 40).abs() < 9 && y < 30)
}

fn range() -> crate::kernels::mask::tests::Masked {
    masked((3, 2), (200, 100), |x, y| if in_range(x, y) { 255 } else { 0 })
}

/// Presses moved by nothing, by (3.5, -2), by (-13, 3.5) and by (-2.25,
/// 0.75) — past a half, so a cell's rest borrows.
const PRESSES: [[i32; 2]; 4] = [
    [0, 0],
    [3 << 16 | 0x8000, -(2 << 16)],
    [-(13 << 16), 7 << 15],
    [-(2 << 16) - 0x4000, 0xc000],
];

/// A mark whose range is its mask's box and no more.
const NO_FARTHER: [i32; 4] = [0; 4];

/// `steps` under `range` over tiles (0, 0) and (1, 0).
fn marked(steps: Vec<Step>, range: &Mask) -> (Vec<u8>, Vec<(i32, i32)>) {
    let scene = Scene {
        chains: Vec::new(),
        pool: Pool::default(),
        sets: Vec::new(),
        keys: Vec::new(),
        matrices: Vec::new(),
        steps,
        tiles: vec![(0, 0), (1, 0)],
    };
    let out = under(&scene, Some(range), rig().composite.widest()).expect("composite");
    (out, scene.tiles)
}

// Over nothing, a mark lays its cells of eight — white where column + row
// is even, black where odd, each at half alpha — wherever its range is,
// pushed the way the press moved, and nothing past the range.
#[test]
fn a_mark_lays_its_checker_where_its_range_is() {
    let range = range();
    for shift in PRESSES {
        let mark = Step::Mark { map: ResampleMap::moved(0, 0), shift, past: NO_FARTHER };
        let (out, tiles) = marked(vec![mark], &range.mask());
        for y in 0..TILE as i32 {
            for x in 0..2 * TILE as i32 {
                let want = match in_range(x, y) {
                    true => checker((centre(x), centre(y)), shift),
                    false => [0; 4],
                };
                assert_eq!(pixel_at(&out, &tiles, x, y), want, "{shift:?} ({x}, {y})");
            }
        }
    }
}

// A mark lies in its row's space: moved by (5, -3), its cells and its range
// move with it; moved a quarter of a pixel right and half a pixel up under
// R1's tent, its cells move as much, and wherever the tent reads one cell
// it lays what a row of its cells lays under its range posed so — the
// range's edge resampled as a masked row's is.
#[test]
fn a_mark_lies_in_its_row_s_space() {
    let range = range();
    let moved = Step::Mark { map: ResampleMap::moved(5, -3), shift: [0, 0], past: NO_FARTHER };
    let (moved, tiles) = marked(vec![moved], &range.mask());
    for y in 0..TILE as i32 {
        for x in 0..2 * TILE as i32 {
            let want = match in_range(x - 5, y + 3) {
                true => checker((centre(x - 5), centre(y + 3)), [0, 0]),
                false => [0; 4],
            };
            assert_eq!(pixel_at(&moved, &tiles, x, y), want, "moved ({x}, {y})");
        }
    }
    let quarter = [1.0, 0.0, 0.25, 0.0, 1.0, -0.5, 0.0, 0.0, 1.0];
    let map = ResampleMap::new(quarter, 1.0, ResampleMode::Blend, 2 * TILE, 2 * TILE)
        .expect("a map that lands");
    let (posed, _) = marked(vec![Step::Mark { map, shift: [0, 0], past: NO_FARTHER }], &range.mask());
    let cell = |u, v| checker((centre(u), centre(v)), [0, 0]);
    let mut pool = Pool::default();
    let sets = vec![pool.drawn(|u, v| u32::from_le_bytes(cell(u, v)), (0, 0), (2, 1), |_, _| {
        Some(0)
    })];
    let cells = Scene {
        chains: Vec::new(),
        pool,
        sets,
        keys: Vec::new(),
        matrices: Vec::new(),
        steps: vec![masked_row(with_map(0, map, WHOLE, NORMAL))],
        tiles: tiles.clone(),
    };
    let want = under(&cells, Some(&range.mask()), rig().composite.widest()).expect("composite");
    let mut edges = 0;
    for y in 0..TILE as i32 {
        for x in 0..2 * TILE as i32 {
            // The centre lands at (x + 3/4, y): the tent reads pixels x and
            // x + 1 across, y - 1 and y down.
            let at = checker(((i64::from(x) << 16) + (3 << 14), i64::from(y) << 16), [0, 0]);
            let read = [(x, y - 1), (x + 1, y - 1), (x, y), (x + 1, y)];
            let got = pixel_at(&posed, &tiles, x, y);
            // Inside the range its cover is whole, on a cell's edge too.
            if read.iter().all(|&(u, v)| in_range(u, v)) {
                assert_eq!(got, at, "inside a quarter ({x}, {y})");
            }
            if read.iter().all(|&(u, v)| cell(u, v) == at) {
                assert_eq!(got, pixel_at(&want, &tiles, x, y), "a quarter ({x}, {y})");
                edges += usize::from((1..128).contains(&got[3]));
            }
        }
    }
    // Not evidence — that the comparison reaches the range's edge at all.
    assert!(edges > 0);
}

// Past its mask's box a mark lies whole as far as it is told, and is what
// the mask says inside it (F-747): byte for byte what it lays under a mask
// that holds all of that itself, in place and posed under R1's tent — no
// seam where the box ends. The range starts on row 2, and one of 120 rows
// down from row 8 leaves tile rows with none of the mask's. Moved by
// (40, 20) it starts inside the picture.
#[test]
fn a_mark_lies_whole_past_its_mask_s_box() {
    let past = [-20, -7, 250, 125];
    let [left, top, right, bottom] = past;
    let quarter = [1.0, 0.0, 0.25, 0.0, 1.0, -0.5, 0.0, 0.0, 1.0];
    let blend = ResampleMap::new(quarter, 1.0, ResampleMode::Blend, 2 * TILE, 2 * TILE);
    let moved = [(0, 0), (5, -3), (40, 20)].map(|(dx, dy)| ResampleMap::moved(dx, dy));
    let maps = [moved[0], moved[1], moved[2], blend.expect("lands")];
    for (at, size) in [((3, 2), (200, 100)), ((3, 8), (200, 20)), ((-20, 40), (30, 85))] {
        let (width, height) = (size.0 as i32, size.1 as i32);
        let in_box = move |x: i32, y: i32| (at.0..at.0 + width).contains(&x) && (at.1..at.1 + height).contains(&y);
        let small = masked(at, size, |x, y| if in_range(x, y) { 255 } else { 0 });
        let whole = masked((left, top), ((right - left) as u32, (bottom - top) as u32), move |x, y| {
            if !in_box(x, y) || in_range(x, y) { 255 } else { 0 }
        });
        for map in maps {
            let mark = |past| vec![Step::Mark { map, shift: [0, 0], past }];
            let (got, _) = marked(mark(past), &small.mask());
            let (want, _) = marked(mark(NO_FARTHER), &whole.mask());
            assert!(got == want, "a mask at {at:?} of {size:?}, posed by {map:?}");
            // Not evidence — that the range past the box shows at all.
            let (alone, _) = marked(mark(NO_FARTHER), &small.mask());
            assert!(got != alone);
        }
    }
}

// A masked row is no mark: nothing of it lies past its mask's box, however
// far down a plan it stands. Its set starts at column 3 and its map's words
// past the 384th of the plan, so its own words, read for how far a mark
// goes, would lay its first three rows.
#[test]
fn a_masked_row_is_nothing_past_its_mask_s_box() {
    let quarter = [1.0, 0.0, 0.25, 0.0, 1.0, -0.5, 0.0, 0.0, 1.0];
    let map = ResampleMap::new(quarter, 1.0, ResampleMode::Blend, 5 * TILE, TILE)
        .expect("a map that lands");
    let mut pool = Pool::default();
    let sets = vec![pool.drawn(|_, _| BLUE, (3, 0), (2, 1), |_, _| Some(0))];
    let scene = Scene {
        chains: Vec::new(),
        pool,
        sets,
        keys: Vec::new(),
        matrices: Vec::new(),
        steps: vec![masked_row(with_map(0, map, WHOLE, NORMAL)); 40],
        tiles: vec![(3, 0), (4, 0)],
    };
    let mask = masked((0, 8), (5 * TILE, 20), |_, _| 255);
    let out = under(&scene, Some(&mask.mask()), rig().composite.widest()).expect("composite");
    for x in 3 * TILE as i32 + 2..5 * TILE as i32 - 2 {
        for y in 0..TILE as i32 {
            let got = pixel_at(&out, &scene.tiles, x, y);
            // The tent reads rows y - 1 and y.
            assert_eq!(got != [0; 4], (8..29).contains(&y), "({x}, {y})");
        }
    }
}

// A mark lays its colours in normal over what is under it, as a row of
// them does.
#[test]
fn a_mark_lays_as_a_row_of_its_colours() {
    let range = range();
    for shift in PRESSES {
        let colour = move |x, y| match in_range(x, y) {
            true => u32::from_le_bytes(checker((centre(x), centre(y)), shift)),
            false => 0,
        };
        let mut pool = Pool::default();
        let sets = vec![
            pool.drawn(|_, _| BLUE, (0, 0), (2, 1), |_, _| Some(0)),
            pool.drawn(colour, (0, 0), (2, 1), |_, _| Some(0)),
        ];
        let mut scene = Scene {
            chains: Vec::new(),
            pool,
            sets,
            keys: Vec::new(),
            matrices: Vec::new(),
            steps: vec![row(0, (0, 0), WHOLE, NORMAL), row(1, (0, 0), WHOLE, NORMAL)],
            tiles: vec![(0, 0), (1, 0)],
        };
        let want = widest(&scene);
        scene.steps[1] = Step::Mark { map: ResampleMap::moved(0, 0), shift, past: NO_FARTHER };
        let got = under(&scene, Some(&range.mask()), rig().composite.widest()).expect("composite");
        assert_same(&got, &want, &scene.tiles, format_args!("{shift:?}"));
    }
}

// A mark is a masked step: a plan with no mask is refused.
#[test]
fn a_mark_needs_its_range() {
    let mark = Step::Mark { map: ResampleMap::moved(0, 0), shift: [0, 0], past: NO_FARTHER };
    let scene = Scene { steps: vec![mark], ..red_over_blue() };
    assert!(under(&scene, None, rig().composite.widest()).is_none());
}

/// `source`'s stamp laid by itself, whole, in `mode` on opaque blue over
/// tiles (0, 0) and (1, 0): the output, and its tiles.
fn stamped_on_blue(source: &Source, mode: u32) -> (Vec<u8>, [(i32, i32); 2]) {
    let Rig { engine, composite } = rig();
    let mut pool = Pool::default();
    let blue_set = pool.drawn(|_, _| BLUE, (0, 0), (2, 1), |_, _| Some(0));
    let mut pages = pool.upload(engine);
    let stamped = stamps().stamp(engine, source, pages.len() as u16);
    let Stamped { pages: stamp_pages, set } = stamped.expect("stamp");
    pages.extend(stamp_pages);
    let sets = [blue_set, set];
    let steps = [row(0, (0, 0), WHOLE, NORMAL), row(1, (0, 0), WHOLE, mode)];
    let plan = Plan {
        pages: &pages,
        sets: &sets,
        keys: &[],
        matrices: &[],
        chains: &[],
        steps: &steps,
        mask: None,
        stamps: None,
        variant: 0,
    };
    let tiles = [(0, 0), (1, 0)];
    let budget = composite.widest();
    let done = composite.run(engine, &plan, &tiles, NO_EDGE, budget).expect("composite");
    (read_buffer(engine, &done.out), tiles)
}

// A fill's colour stamp (dab::stamp) laid whole lands as its colour laid
// under its mask: the stamp's alpha is the mask's byte, and R10's
// mul(a·257, opacity) is blend_cover's one multiply — red's stamp of the
// mask above on opaque blue is the masked red's bytes, 115 and all.
#[test]
fn a_fill_s_stamp_lands_as_its_colour_under_its_mask() {
    let mask = masked((1, 1), (5, 5), |x, y| match (x, y) {
        (1, 1) => 128,
        (2, 2) => 0,
        _ => 255,
    });
    let [r, g, b, _] = bytes_of(RED);
    let mask = mask.mask();
    let source = Source::Mask { mask: &mask, paint: &Paint::Colour([r, g, b]), whole: false };
    let (out, tiles) = stamped_on_blue(&source, NORMAL);
    let at = |x, y| pixel_at(&out, &tiles, x, y);
    let blue = bytes_of(BLUE);
    assert_eq!(at(1, 1), [115, 95, 135, 255]);
    assert_eq!([at(3, 3), at(5, 5)], [bytes_of(RED); 2]);
    assert_eq!([at(2, 2), at(0, 0), at(6, 5), at(5, 6), at(100, 3)], [blue; 5]);
}

// A selection's erase (`selectionEraseDab`) laid by the eraser takes off
// what its mask covers, across the tiles' edge: under 255 all of a pixel;
// under 128 opaque blue's alpha falls to mul(65535, 65535 − 32896) =
// 32639, 127, its colour staying; under 1 to 254. Covering whole, any
// byte but 0 takes the pixel off wholly, as the lift took it whole. The
// app's `blendSpanInPlace` makes the same three (255·(1 − 128/255) = 127,
// 255 − 1).
#[test]
fn a_selection_s_erase_takes_off_what_its_mask_covers() {
    let bytes = [255, 128, 1, 0];
    let mask = masked((126, 0), (4, 1), |x, _| bytes[(x - 126) as usize]);
    let mask = mask.mask();
    let [r, g, b, _] = bytes_of(BLUE);
    for (whole, kept) in [(false, [0, 127, 254, 255]), (true, [0, 0, 0, 255])] {
        let erase = Source::Mask { mask: &mask, paint: &Paint::Colour([0; 3]), whole };
        let (out, tiles) = stamped_on_blue(&erase, ERASE);
        let at = |x, y| pixel_at(&out, &tiles, x, y);
        let want = kept.map(|a| if a == 0 { [0; 4] } else { [r, g, b, a] });
        assert_eq!([at(126, 0), at(127, 0), at(128, 0), at(129, 0)], want, "whole {whole}");
        assert_eq!([at(125, 0), at(130, 0), at(127, 1)], [bytes_of(BLUE); 3]);
    }
}

// A picture — a lift landing where it moved, or a warp's window — laid
// whole lands as its words do: opaque red as red, red at 128 as the masked
// red's 115 and all, and a clear word as nothing, across the tiles' edge;
// past its box the cel stays.
#[test]
fn a_picture_s_stamp_lands_as_its_words() {
    let words = [RED, RED & 0x00ff_ffff | 128 << 24, 0x00ff_ffff];
    let pixels = words_buffer(rig().engine, "picture", &words, wgpu::BufferUsages::STORAGE);
    let boxed = Boxed { pixels: &pixels, size: (3, 1) };
    let source = Source::Picture { picture: &boxed, at: (127, 5), within: EVERYWHERE };
    let (out, tiles) = stamped_on_blue(&source, NORMAL);
    let at = |x, y| pixel_at(&out, &tiles, x, y);
    let blue = bytes_of(BLUE);
    assert_eq!([at(127, 5), at(128, 5), at(129, 5)], [bytes_of(RED), [115, 95, 135, 255], blue]);
    assert_eq!([at(126, 5), at(130, 5), at(127, 4), at(128, 6)], [blue; 4]);
}

/// `scene` with each of its rows laid under the plan's mask.
fn all_masked(mut scene: Scene) -> Scene {
    scene.steps = scene
        .steps
        .into_iter()
        .map(|step| match step {
            Step::Row { .. } => masked_row(step),
            other => other,
        })
        .collect();
    scene
}

// 「선택이 있든 없든 같은 코드」: under a mask of 255 a row is laid as under
// none — in every mode, at every opacity and in every pose R1 takes: 255
// leaves the opacity as it is, and a masked row is sampled as any row is.
#[test]
fn a_row_under_a_whole_mask_lays_as_under_none() {
    let mask = masked((-256, -256), (768, 768), |_, _| 255);
    let scenes = [rows(), posed()].into_iter().chain(POSES.map(posed_alone));
    for (index, scene) in scenes.enumerate() {
        let (want, tiles) = (widest(&scene), scene.tiles.clone());
        let got = under(&all_masked(scene), Some(&mask.mask()), rig().composite.widest());
        assert_same(&got.expect("composite"), &want, &tiles, format_args!("scene {index}"));
    }
}

// A mask's byte and a row's opacity are one cover: under 128, a row at
// 32768 lays as one at round(32768·32896/65535) = 16448 under none.
#[test]
fn a_mask_s_byte_and_a_row_s_opacity_are_one_cover() {
    let mask = masked((-128, 0), (384, 256), |_, _| 128);
    for mode in [NORMAL, MULTIPLY, SCREEN, DIFFERENCE] {
        let topped = |opacity, laid: fn(Step) -> Step| {
            let mut scene = rows();
            scene.steps[2] = laid(row(2, (-129, 3), opacity, mode));
            scene
        };
        let budget = rig().composite.widest();
        let by_mask = under(&topped(32768, masked_row), Some(&mask.mask()), budget);
        assert!(by_mask == Some(widest(&topped(16448, |row| row))), "mode {mode}");
    }
}

/// Tiles of three tile rows, in no order, of a row laid whole, normal, and
/// `top` over it.
fn three_rows(top: Option<Step>) -> Scene {
    let mut pool = Pool::default();
    let sets = vec![
        pool.set(61, (-1, 0), (3, 3), |_, _| Some(0)),
        pool.set(62, (-1, 0), (3, 3), |c, r| Some((c + r).rem_euclid(2) as u16)),
    ];
    Scene {
        chains: Vec::new(),
        pool,
        sets,
        keys: Vec::new(),
        matrices: Vec::new(),
        steps: [Some(row(0, (0, 0), WHOLE, NORMAL)), top].into_iter().flatten().collect(),
        tiles: vec![(1, 2), (-1, 0), (0, 2), (0, 0), (1, 1), (-1, 2)],
    }
}

// Under a mask of 0 and 255 alone, each output pixel is the plan's with
// the masked row or without it — where the box starts and ends inside a
// tile, whatever order the output tiles come in, and however few a pass
// takes: each pass reads the mask's rows its own tiles lie on.
#[test]
fn each_pass_reads_the_mask_s_rows_its_tiles_lie_on() {
    let coverage = |x: i32, y: i32| [0, 255][(mix(x as u32 ^ mix(y as u32)) & 1) as usize];
    let mask = masked((-60, 70), (300, 300), coverage);
    let top = row(1, (0, 0), WHOLE, SCREEN);
    let (with, without) = (widest(&three_rows(Some(top))), widest(&three_rows(None)));
    let scene = three_rows(Some(masked_row(top)));
    let most = rig().composite.widest().pages;
    let side = TILE as i32;
    for budget in [rig().composite.widest(), within(most, 1), within(most, 2), within(1, 4)] {
        let out = under(&scene, Some(&mask.mask()), budget).expect("composite");
        for &(column, tile_row) in &scene.tiles {
            for y in tile_row * side..(tile_row + 1) * side {
                for x in column * side..(column + 1) * side {
                    let inside = (-60..240).contains(&x) && (70..370).contains(&y);
                    let want = if inside && coverage(x, y) == 255 { &with } else { &without };
                    let got = pixel_at(&out, &scene.tiles, x, y);
                    assert_eq!(got, pixel_at(want, &scene.tiles, x, y), "({x}, {y}) at {budget:?}");
                }
            }
        }
    }
}

// A masked row needs the plan's mask, and the mask a plane that holds its
// box: 12 bytes for a box of 24 is refused.
#[test]
fn a_masked_row_needs_a_mask_that_holds_its_box() {
    let scene = red_over_blue();
    let budget = rig().composite.widest();
    assert!(under(&scene, None, budget).is_none());
    let mask = masked((0, 0), (4, 3), |_, _| 255);
    let short = Mask {
        size: MaskBox { width: 5, height: 3 },
        ..mask.mask()
    };
    assert!(under(&scene, Some(&short), budget).is_none());
    assert!(under(&scene, Some(&mask.mask()), budget).is_some());
}

/// A tile's word is its page over its slot, each whole, and a set read
/// from words holds each tile where its word names it, none where it
/// names none — the app's sets over the C ABI, a plan's and the ink
/// scan's alike.
#[test]
fn a_tile_set_read_from_words_holds_each_tile_its_word_names() {
    let far = TileAt { page: 0xfffe, slot: 0xfffd };
    let near = TileAt { page: 0, slot: 1 };
    assert_eq!(far.word(), 0xfffe_fffd);
    let named = super::Named::from_words(-3, 4, 3, 1, &[far.word(), super::NO_TILE, near.word()]);
    let set = named.lying(&crate::kernels::pool::Lying::default());
    assert_eq!((set.x0, set.y0, set.columns, set.rows), (-3, 4, 3, 1));
    assert_eq!(*set.tiles, [Some(far), None, Some(near)]);
}

/// `source`'s code, its comments left out: each line's, trimmed, the empty
/// ones dropped — what a pin that reads a shader for what no pixel shows
/// reads.
fn code_of(source: &str) -> String {
    source
        .lines()
        .map(|line| line.split("//").next().unwrap_or_default().trim())
        .filter(|line| !line.is_empty())
        .collect::<Vec<_>>()
        .join("\n")
}

/// The pass calls R1 once and blend_laid once (composite.wgsl's ⚠️ above
/// `step_sampled`): the shader compiler writes each call out whole, and
/// the pass every plan takes held R1 three times and the blend four, which
/// DXC took twice as long over on a Surface Pro 11 (2026-11-13). The calls
/// are counted in the code, its comments left out — and so is the one of
/// an outline's coverage, which a quadrilateral and a cut to one read.
#[test]
fn the_pass_calls_r1_once_and_the_blend_once() {
    let code = code_of(include_str!("composite.wgsl"));
    let calls = |name: &str| code.matches(name).count();
    assert_eq!(calls("resample("), 1);
    assert_eq!(calls("blend_laid("), 1);
    assert_eq!(calls("outline_cover(") - calls("fn outline_cover("), 1);
}

/// 🚨THE WINDOW IS BEHIND A BARRIER BOTH WAYS (composite.wgsl's
/// `stage_row`): every word of a row is in before a tap reads one, and
/// every tap of the last row is read before the next row's words go in.
/// A race either way is one no pin of what is laid can be sure to open —
/// the second did not on the RTX 4080 in any scene here (2026-11-24) —,
/// and a Mali or an Adreno, what the window was made for (card
/// the-galaxy-tab-canvas-went-slow-on-build-1095), may run a workgroup's
/// threads further apart (관제 11-24 22:3x). So the code is read for
/// them, its comments left out.
#[test]
fn the_window_is_behind_a_barrier_both_ways() {
    let code = code_of(include_str!("composite.wgsl"));
    assert!(
        code.contains("if (stage_at != NO_STAGE) {\nworkgroupBarrier();\nstage_at = NO_STAGE;"),
        "the last row's taps are read before its window is let go of",
    );
    assert!(
        code.contains("}\nworkgroupBarrier();\nstage_box = box;\nstage_at = at;"),
        "a row's words are all in before its window is read",
    );
}

/// The mask's bit is turned off a step by `^` (composite.wgsl's 🚨 in
/// `stored_texel`): `a_mark_lies_whole_past_its_mask_s_box` goes red by the
/// other way only on an Adreno, which no CI runs, so the source is read for
/// it.
#[test]
fn the_masks_bit_is_turned_off_by_xor() {
    let code = code_of(include_str!("composite.wgsl"));
    assert!(!code.contains("~MASK_SOURCE"), "an Adreno finds no mark at the step");
    assert!(code.contains("mark_past(at ^ MASK_SOURCE, x, y)"), "the step a mark is asked of");
}

// The composite's switch (🗣️유저 2026-11-25, card
// the-galaxy-tab-canvas-went-slow-on-build-1095 Q15 — the debug window's):
// off, a plan's own pass is asked for with no window; thrown, its pass with
// the window is — the same plan's but for it —, its own without the window
// standing in meanwhile (a pass made that takes the plan, 12-11); and the
// screen is R1's either way.
#[test]
fn a_composite_switched_to_its_window_asks_for_its_pass_with_it() {
    let engine = rig().engine;
    let own = Rig { engine, composite: Composite::new(engine).expect("compile the composite") };
    let (page, canvas) = composited_canvas();
    let (_, halved) = cameras()[3];
    let texture = surface(SCREEN_SIZE, wgpu::TextureFormat::Rgba8Unorm);
    let show = || shown_on(&own, &page, halved, &texture, whole_screen());
    let off = show();
    own.composite.settle();
    let asked = || own.composite.passes.asked_by_plans();
    let first = asked();
    let [without] = first[..] else { panic!("its own: {first:?}") };
    let camera = Compiled { modes: ResampleModes::CAMERA, ..without };
    assert!(own.composite.passes.asked_for().contains(&camera), "behind it, the one that reads every camera mode");
    assert!(!without.windowed, "off: its pass has no window");
    // 「기본은 끔」 is the pass that stands in too: what runs while its own
    // compiles, switch off or on, reads no window.
    assert!(!Compiled::full(without.surface, 1).windowed, "the full one stands in with no window");
    own.composite.window(true);
    let with = Compiled { windowed: true, ..without };
    // Its first ask begins its compile, so nothing of it is made yet: the
    // pass that runs is its own without the window — reading the fewest
    // modes of the two made that take it —, not the full one.
    let made_without = own.composite.passes.made(without).expect("its own without the window");
    let given = own.composite.pass(engine, with, ResampleModes::default());
    assert!(given == (made_without, without), "its own without it stands in");
    let _asks = show();
    own.composite.settle();
    let on = show();
    assert_eq!(asked().iter().filter(|each| **each == with).count(), 1, "{:?}", asked());
    assert!(own.composite.passes.made(with).is_some_and(|made| Some(made) != own.composite.passes.made(without)));
    assert!(off == on, "the window changes no byte");
    assert!(on == screen_by_r1(&halved, &canvas));
}

/// 🚨THE WINDOW TAKES EVERY ROW THE TENT SAMPLES (composite.wgsl's
/// `stage_row`, resample.wgsl's `resample_tented`): Bilinear is the
/// screen's over 50% and under 100% (유저 2026-11-25 Q16), where the window
/// was made for, and a window that left a tent out would read it as
/// before, slower — no pin of what is laid sees that. So the one question
/// both ask is read for in the code, its comments left out. And the window
/// is read only where the composite's switch is thrown (유저 2026-11-25
/// Q15, 「기본은 끔」): a pass that read it unasked lays the same bytes, so
/// that is read for in the code too.
#[test]
fn the_window_takes_every_row_the_tent_samples() {
    let composite = code_of(include_str!("composite.wgsl"));
    let resample = code_of(crate::kernels::shared::RESAMPLE_WGSL);
    assert!(composite.contains("if (!resample_tented(map) || !resample_affine(map)) {"), "the window's rows");
    assert!(resample.contains("if (resample_with_blend && resample_tented(map)) {"), "the tent's");
    assert!(
        composite.contains("if (!rowed || !resample_with_blend || !composite_with_window) {"),
        "the switch's"
    );
}
