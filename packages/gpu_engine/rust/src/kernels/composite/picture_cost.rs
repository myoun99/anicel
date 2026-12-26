//! What a frame's picture made at the canvas costs (card
//! a-warm-picture-composites-six-times-slower-on-the-galaxy-tab,
//! 2026-11-26): a measurement, no test — it asserts nothing, prints what it
//! timed, and no run of the suite takes it. By name, in release, on the
//! machine asked about:
//!
//! `cargo test --release -p gpu_engine --lib -- --ignored --nocapture what_a_picture_made_at_the_canvas_costs`
//!
//! A picture of cut 346's canvas (4904 × 2796, 39 × 22 tiles) made as
//! playback's warming makes one ([`Composite::run_onto`] over every tile
//! the plan lays on, onto fresh slots of pages made once):
//! over the paper alone, under one row, under the five rows of the cut
//! that draw (판 B, 타임라인 11-26 00:4x), and under those with one posed
//! as its BG is (Nearest, as a canvas-resolution row samples), each row's
//! tiles on pages of their own as a cel's are and every tile painted
//! (fold/cost.rs's kinds). And the last in the two walks a picture of it
//! takes, 512 tiles a walk (kept.rs, a pictures' page of 32 MiB). And cut
//! 346's picture as the app plans it (dumped from a scratch copy of the
//! CSM file, 2026-11-26 03:0x): the paper, then seven rows — the BG and
//! its double moved 471 × 529 px up and left, three canvas-wide in all,
//! four of a few tiles — at their opacities, over the world the frame
//! holds past the page (its rows' content, 유저 2026-08-15 「페이스트보드도
//! 룰러할때 보이게」), by 512 tiles a walk; and the same with the BG moved
//! by part of a pixel, Nearest, as the frames of its key between take it.
//! And a cut of many rows of a few tiles each (card a-transform-drag-over-
//! folder-rows-draws-a-frame-in-a-third-of-a-second, 2026-12-01): 68 rows,
//! each a box of a sixth of the canvas's tiles — 🔬the fullest cels of
//! S5_BA cut 352's 68 rows hold 2,651 tiles of the 16,320 that 68 rows over
//! its canvas's 240 are —, as they are, and with three of them under a hand:
//! each in a buffer with a float of four tiles over it, closed where it is
//! ([`Step::CloseInPlace`]) — 🗣️유저 (the card): 「변형한다해도 행 두세개정도」.
//! And three of them again under each composite variant ([`VARIANTS`]).
//!
//! What it says of a picture: the median of its walks and the GPU's work
//! after them (wall), the time they took to return (their CPU — planning
//! and encoding), and the GPU's own clock over their submits where the
//! device has one (`gpu_engine_took`), the mean of a picture.

use std::time::{Duration, Instant};

use crate::device::{Engine, gpu_engine_timed, gpu_engine_took};
use crate::last_error;
use crate::kernels::blend::mode::NORMAL;
use crate::kernels::composite::kept::Kept;
use crate::kernels::composite::still::MOST;
use crate::kernels::composite::tests::{Rig, apart, rig, row, texel, with_map};
use crate::kernels::composite::{
    Compiled, Composite, DEPTH, Placed, Plan, Step, TILE, TILE_BYTES, TILE_TEXELS, TileAt, TileSet, WHOLE,
};
use crate::kernels::effects::blur::TileRect;
use crate::kernels::effects::{MATRIX_WORDS, matrix_words};
use crate::kernels::fold::cost::KINDS;
use crate::kernels::fold::tests::tile_of;
use crate::kernels::plugin::Pace;
use crate::kernels::pool::Pictures;
use crate::kernels::shared::{ResampleMap, ResampleMode, ResampleModes, tiles_a_page, words_buffer};
use crate::testing::stored;

/// Cut 346's canvas (CSM 14 sk).
const CANVAS: (u32, u32) = (4904, 2796);
/// The rows of it that draw (판 B: two of its three pictures, its three
/// animation rows).
const ROWS: usize = 5;
/// The tiles a picture's walk takes at most: a pictures' page of 32 MiB.
const A_WALK: usize = 512;
const PAPER: u32 = 0xffff_ffff;
const TIMES: usize = 15;
/// Runs nobody times first: the device's clock comes up over its first
/// seconds of work (show_cost.rs).
const WARM: Duration = Duration::from_millis(1500);
/// 🔬The composite variants ([`BY_VARIANT`]'s scenes are made under each
/// too — composite.wgsl's `composite_variant`, their pixels wrong): what a
/// GPU takes its time on is what leaving a part out gives back. Card
/// a-transform-drag-over-folder-rows-draws-a-frame-in-a-third-of-a-second,
/// 2026-12-05: the Surface's Arc 140V took 12–14 times the RTX 4080's over
/// the same rows, each row a canvas's 3.6 ms there and 0.13 here.
const VARIANTS: [(u32, &str); 6] = [
    (1, "no blend"),
    (2, "one row"),
    (3, "no read"),
    (4, "stored word"),
    (5, "normal only"),
    (6, "float division"),
];
const BY_VARIANT: [&str; 3] = ["five rows as they are", "cut 346 as planned, one walk", "68 rows of a sixth each"];

fn canvas_tiles() -> (u32, u32) {
    (CANVAS.0.div_ceil(TILE), CANVAS.1.div_ceil(TILE))
}

/// Row `seed`'s every tile, painted, on pages of its own of as many tiles
/// as a page of the device's takes.
fn row_of(engine: &Engine, seed: u32, first_page: u16) -> (Vec<wgpu::Buffer>, TileSet) {
    let (columns, rows) = canvas_tiles();
    let a_page = tiles_a_page(engine).expect("a page's tiles") as u32;
    let painted = KINDS.iter().find(|kind| kind.name == "painted").expect("the painted kind");
    let mut pages: Vec<Vec<u32>> = Vec::new();
    let tiles = (0..columns * rows)
        .map(|at| {
            let seed = seed * 100_003 + at;
            let words = tile_of(seed, |block| painted.count(seed, block));
            let (page, slot) = (at / a_page, at % a_page);
            if pages.len() <= page as usize {
                pages.push(Vec::new());
            }
            pages[page as usize].extend(words);
            Some(TileAt { page: first_page + page as u16, slot: slot as u16 })
        })
        .collect();
    let usage = wgpu::BufferUsages::STORAGE;
    let pages = pages.iter().map(|words| words_buffer(engine, "a row's page", words, usage)).collect();
    (pages, TileSet { x0: 0, y0: 0, columns, rows, tiles })
}

/// The tiles of the sets `shapes` — columns, rows, first column, first
/// row, how many of them hold a tile, row by row from the first — each
/// one painted, one after another on pages of as many tiles as a page of
/// the device's takes.
fn sets_of(engine: &Engine, shapes: &[(u32, u32, i32, i32, u32)]) -> (Vec<wgpu::Buffer>, Vec<TileSet>) {
    let a_page = tiles_a_page(engine).expect("a page's tiles") as u32;
    let painted = KINDS.iter().find(|kind| kind.name == "painted").expect("the painted kind");
    let (mut pages, mut sets, mut made) = (Vec::<Vec<u32>>::new(), Vec::new(), 0u32);
    for (seed, &(columns, rows, x0, y0, present)) in shapes.iter().enumerate() {
        let tiles = (0..columns * rows)
            .map(|at| {
                if at >= present {
                    return None;
                }
                let seed = (seed as u32 + 1) * 100_003 + at;
                let words = tile_of(seed, |block| painted.count(seed, block));
                let (page, slot) = (made / a_page, made % a_page);
                made += 1;
                if pages.len() <= page as usize {
                    pages.push(Vec::new());
                }
                pages[page as usize].extend(words);
                Some(TileAt { page: page as u16, slot: slot as u16 })
            })
            .collect();
        sets.push(TileSet { x0, y0, columns, rows, tiles });
    }
    let usage = wgpu::BufferUsages::STORAGE;
    let pages = pages.iter().map(|words| words_buffer(engine, "a set's page", words, usage)).collect();
    (pages, sets)
}

/// A row moved by `(dx, dy)` px, sampled Nearest as the app hands a
/// row at the canvas's resolution.
fn nearest_moved(set: usize, (dx, dy): (f64, f64), opacity: u32) -> Step {
    let (width, height) = CANVAS;
    let inverse = [1.0, 0.0, -dx, 0.0, 1.0, -dy, 0.0, 0.0, 1.0];
    let map = ResampleMap::new(inverse, 1.0, ResampleMode::Nearest, width, height).expect("a move that lands");
    with_map(set, map, opacity, NORMAL)
}

/// Cut 346's rows as the app plans its frame 0 (the dump's walk), the BG
/// and its double moved by `bg`.
fn cut_346(bg: (f64, f64)) -> Vec<Step> {
    let (width, height) = CANVAS;
    vec![
        Step::Solid { colour: PAPER, rect: [0, 0, width as i32, height as i32] },
        nearest_moved(0, bg, 36700),
        nearest_moved(1, bg, 14418),
        nearest_moved(2, (0.0, 0.0), 11141),
        nearest_moved(3, (0.0, 0.0), WHOLE),
        nearest_moved(4, (-1575.0, -778.0), WHOLE),
        nearest_moved(5, (0.0, 0.0), WHOLE),
        nearest_moved(6, (0.0, 0.0), WHOLE),
    ]
}

/// The sets of cut 346's rows (the dump's): three canvas-wide, four of a
/// few tiles.
const CUT_346_SETS: [(u32, u32, i32, i32, u32); 7] = [
    (39, 22, 0, 0, 858),
    (39, 22, 0, 0, 858),
    (39, 22, 0, 0, 858),
    (12, 9, 3, 2, 30),
    (15, 10, 12, 6, 60),
    (17, 14, 0, 0, 192),
    (18, 14, 0, 0, 202),
];

/// The world cut 346's frame 0 holds: its page and its rows' content.
const CUT_346_WORLD: [i32; 4] = [-471, -529, 4992, 2816];

/// The BG's pose: a little larger about the canvas's middle, sampled
/// Nearest as a row at the canvas's resolution is.
fn posed() -> ResampleMap {
    let (width, height) = CANVAS;
    let (s, cx, cy) = (1.0 / 1.04, f64::from(width) / 2.0, f64::from(height) / 2.0);
    let inverse = [s, 0.0, cx - s * cx + 3.5, 0.0, s, cy - s * cy - 2.5, 0.0, 0.0, 1.0];
    ResampleMap::new(inverse, 1.0, ResampleMode::Nearest, width, height).expect("a pose that lands")
}

/// The rows of the cut of many (S5_BA cut 352's).
const MANY: usize = 68;
/// A row's box of tiles there, across and down: a sixth of the canvas's.
const A_BOX: (u32, u32) = (13, 11);
/// One row in this many is under a hand, the eleventh of each: apart, as
/// the rows a hand holds are among a cut's.
const A_HAND_IN: usize = 23;

/// [`MANY`] rows, each a box of [`A_BOX`] painted tiles somewhere on the
/// canvas — the same tiles, a box's worth read by every row: what a walk
/// pays is by its steps, whoever's words they read — and after them, for
/// each row a hand may hold, a float of four tiles two in from its corner.
fn many_rows(engine: &Engine) -> (Vec<wgpu::Buffer>, Vec<TileSet>) {
    let (across, down) = A_BOX;
    let (pages, boxed) = sets_of(engine, &[(across, down, 0, 0, across * down)]);
    let (columns, rows) = canvas_tiles();
    let tiles = &boxed[0].tiles;
    let mut sets: Vec<TileSet> = (0..MANY as u32)
        .map(|row| TileSet {
            x0: ((row * 7) % (columns - across + 1)) as i32,
            y0: ((row * 5) % (rows - down + 1)) as i32,
            columns: across,
            rows: down,
            tiles: tiles.clone(),
        })
        .collect();
    for held in (0..MANY).filter(|row| row % A_HAND_IN == 11) {
        let float = TileSet {
            x0: sets[held].x0 + 2,
            y0: sets[held].y0 + 2,
            columns: 2,
            rows: 2,
            tiles: tiles[..4].into(),
        };
        sets.push(float);
    }
    (pages, sets)
}

/// The paper and the rows of [`many_rows`]' `sets`, the first `hands` of
/// those a hand may hold in a buffer each, under its float, closed where
/// it is over the row's own tiles.
fn many_steps(sets: &[TileSet], hands: usize) -> Vec<Step> {
    let (width, height) = CANVAS;
    let mut steps = vec![Step::Solid { colour: PAPER, rect: [0, 0, width as i32, height as i32] }];
    for at in 0..MANY {
        let drawn = row(at, (0, 0), WHOLE, NORMAL);
        if at % A_HAND_IN != 11 || at / A_HAND_IN >= hands {
            steps.push(drawn);
            continue;
        }
        let own = &sets[at];
        let over = TileRect { x0: own.x0, y0: own.y0, columns: own.columns, rows: own.rows };
        let float = row(MANY + at / A_HAND_IN, (0, 0), WHOLE, NORMAL);
        let closed = Step::CloseInPlace { over, matrix: None, opacity: WHOLE, mode: NORMAL };
        steps.extend([Step::Open, drawn, float, closed]);
    }
    steps
}

/// The median of `times`.
fn middle(mut times: Vec<f64>) -> f64 {
    times.sort_by(f64::total_cmp);
    times[times.len() / 2]
}

/// The GPU's milliseconds over `told`'s lines of the composite's walks,
/// and how many submits they were.
pub(super) fn gpu_of(told: &str) -> (f64, u64) {
    let (mut micros, mut times) = (0u64, 0u64);
    for line in told.lines().filter(|line| line.starts_with("gpu ")) {
        micros += field(line, "micros=");
        times += field(line, "times=");
    }
    (micros as f64 / 1e3, times)
}

/// The number `line` gives after `name`.
fn field(line: &str, name: &str) -> u64 {
    line.split_whitespace()
        .find_map(|word| word.strip_prefix(name))
        .and_then(|n| n.parse().ok())
        .unwrap_or(0)
}

pub(super) fn took(engine: &Engine) -> String {
    let mut buffer = vec![0u8; 1 << 16];
    // SAFETY: the engine is live and the buffer holds its capacity.
    let length = unsafe { gpu_engine_took(engine, buffer.as_mut_ptr(), buffer.len()) };
    buffer.truncate(length.min(buffer.len()));
    String::from_utf8_lossy(&buffer).into_owned()
}

/// A scene: its name, the pages and sets its rows read, its steps, the
/// world it is made over, and how many tiles a walk takes.
struct Scene<'a> {
    name: &'a str,
    pages: &'a [wgpu::Buffer],
    sets: &'a [TileSet],
    steps: Vec<Step>,
    extent: [i32; 4],
    a_walk: usize,
}

#[test]
#[ignore = "a measurement: by name, in release, with --ignored --nocapture"]
fn what_a_picture_made_at_the_canvas_costs() {
    let Rig { engine, composite } = apart();
    // As the app's is before it shows anything: not measured, a walk goes in
    // small submits (mod.rs's `Composite::a_submit`).
    composite.paced(engine).unwrap_or_else(|| panic!("the pace: {}", last_error()));
    let info = engine.adapter.get_info();
    println!(
        "picture cost: {} ({:?}), {} × {}, {} tiles a page",
        info.name,
        info.backend,
        CANVAS.0,
        CANVAS.1,
        tiles_a_page(engine).unwrap_or(0),
    );
    let canvas = [0, 0, CANVAS.0 as i32, CANVAS.1 as i32];
    let (mut pages, mut sets) = (Vec::new(), Vec::new());
    for seed in 0..ROWS as u32 {
        let (more, set) = row_of(engine, seed + 1, pages.len() as u16);
        pages.extend(more);
        sets.push(set);
    }
    let (cut_pages, cut_sets) = sets_of(engine, &CUT_346_SETS);
    let (many_pages, many_sets) = many_rows(engine);
    let many = |name, hands| Scene {
        name,
        pages: &many_pages,
        sets: &many_sets,
        steps: many_steps(&many_sets, hands),
        extent: canvas,
        a_walk: usize::MAX,
    };
    let paper = Step::Solid { colour: PAPER, rect: canvas };
    let rows_as_they_are: Vec<Step> = (0..ROWS).map(|set| row(set, (0, 0), WHOLE, NORMAL)).collect();
    let mut one_posed = rows_as_they_are.clone();
    one_posed[0] = with_map(0, posed(), WHOLE, NORMAL);
    let scene = |rows: &[Step]| [std::slice::from_ref(&paper), rows].concat();
    let made = |name, steps, a_walk| Scene { name, pages: &pages, sets: &sets, steps, extent: canvas, a_walk };
    let cut = |name, steps| Scene {
        name,
        pages: &cut_pages,
        sets: &cut_sets,
        steps,
        extent: CUT_346_WORLD,
        a_walk: A_WALK,
    };
    let scenes = [
        made("the paper alone", scene(&[]), usize::MAX),
        made("one row as it is", scene(&rows_as_they_are[..1]), usize::MAX),
        made("five rows as they are", scene(&rows_as_they_are), usize::MAX),
        made("five, the BG posed", scene(&one_posed), usize::MAX),
        made("five, the BG posed, by 512", scene(&one_posed), A_WALK),
        cut("cut 346 as planned, by 512", cut_346((-471.0, -529.0))),
        cut("cut 346, BG by a part px", cut_346((-458.9, -520.6))),
        Scene { a_walk: usize::MAX, ..cut("cut 346 as planned, one walk", cut_346((-471.0, -529.0))) },
        many("68 rows of a sixth each", 0),
        many("68 of a sixth, 3 in a hand", 3),
    ];
    // Where a picture's tiles go: a pictures' page of [`A_WALK`] slots
    // after another, made once — as many as the widest world takes.
    let most = tiles_over(CUT_346_WORLD).len().max(tiles_over(canvas).len());
    let onto_pages: Vec<wgpu::Buffer> = (0..most.div_ceil(A_WALK))
        .map(|_| {
            engine.device().create_buffer(&wgpu::BufferDescriptor {
                label: Some("a picture's page"),
                size: A_WALK as u64 * TILE_BYTES,
                usage: wgpu::BufferUsages::STORAGE | wgpu::BufferUsages::COPY_DST,
                mapped_at_creation: false,
            })
        })
        .collect();
    let places: Vec<TileAt> =
        (0..most).map(|at| TileAt { page: (at / A_WALK) as u16, slot: (at % A_WALK) as u16 }).collect();
    let by_variant = VARIANTS.iter().flat_map(|&(variant, part)| {
        scenes
            .iter()
            .filter(|scene| BY_VARIANT.contains(&scene.name))
            .map(move |scene| (scene, variant, format!("{}, {part}", scene.name)))
    });
    let runs: Vec<(&Scene<'_>, u32, String)> =
        scenes.iter().map(|scene| (scene, 0, scene.name.to_owned())).chain(by_variant).collect();
    // SAFETY: the engine is live.
    unsafe { gpu_engine_timed(*engine, true) };
    for said in [false, true] {
        // 🚨EACH SCENE BY ITS OWN PASS: the first round asked for each, and
        // the full pass stood in till it was made (mod.rs's
        // `Composite::pass`) — a scene of 68 rows timed 2.8 ms one run and
        // 6.3 the next on an RTX 4080 (12-17), as its own was made or not.
        if said {
            composite.settle();
        }
        for (scene, variant, name) in &runs {
            let plan = Plan {
                pages: scene.pages,
                sets: scene.sets,
                keys: &[],
                matrices: &[],
                chains: &[],
                steps: &scene.steps,
                mask: None,
                stamps: None,
                variant: *variant,
            };
            // The tiles the plan lays on in its world, as a picture's are
            // (kept.rs, `Kept::made_in`).
            let tiles: Vec<(i32, i32)> =
                tiles_over(scene.extent).into_iter().filter(|&tile| plan.lays_on(tile)).collect();
            let a_walk = scene.a_walk.min(tiles.len());
            let once = || {
                let started = Instant::now();
                for (walk, at) in tiles.chunks(a_walk).zip(places[..tiles.len()].chunks(a_walk)) {
                    let onto = Placed { pages: &onto_pages, at };
                    composite
                        .run_onto(engine, &plan, walk, scene.extent, onto, composite.widest())
                        .unwrap_or_else(|| panic!("{name}: {}", last_error()));
                }
                let cpu = started.elapsed().as_secs_f64() * 1e3;
                engine.wait().expect("wait for the GPU");
                (cpu, started.elapsed().as_secs_f64() * 1e3)
            };
            let warming = Instant::now();
            while warming.elapsed() < WARM {
                once();
            }
            engine.wait().expect("wait for the GPU");
            let _ = took(engine);
            let (mut cpus, mut walls) = (Vec::new(), Vec::new());
            for _ in 0..TIMES {
                let (cpu, wall) = once();
                cpus.push(cpu);
                walls.push(wall);
            }
            engine.wait().expect("wait for the GPU");
            let (gpu, submits) = gpu_of(&took(engine));
            let gpu = gpu / TIMES as f64;
            if said {
                println!(
                    "picture cost: {name:<28} {:4} tiles · wall {:7.2} ms · cpu {:6.2} ms · gpu {gpu:7.2} ms ({submits} submits)",
                    tiles.len(),
                    middle(walls),
                    middle(cpus),
                );
            }
        }
    }
    // SAFETY: the engine is live.
    unsafe { gpu_engine_timed(*engine, false) };
}

/// The rows a step of a drag is made of ([`what_a_step_of_a_drag_costs`]),
/// as many as cut 346 shows on the Galaxy Tab with every row visible, and
/// the tiles each is stored in: its own, over and over across the canvas.
const DRAG_ROWS: usize = 12;
const DRAG_TILES: usize = 64;
/// The steps nobody times first: the passes they ask for are made after each.
const DRAG_WARMS: usize = 8;

/// 🔬What a step of a drag costs a canvas of [`DRAG_ROWS`] rows, each over
/// all of it, one of them posed anew at each step — as it was, every row
/// walked, and by what stands still, laid once (still.rs; card
/// a-rotated-transform-drags-slower-than-an-unrotated-one). By name, in
/// release, on the machine asked about:
///
/// `cargo test --release -p gpu_engine --lib -- --ignored --nocapture what_a_step_of_a_drag_costs`
#[test]
#[ignore = "a measurement: by name, in release, with --ignored --nocapture"]
fn what_a_step_of_a_drag_costs() {
    let Rig { engine, composite } = apart();
    composite.paced(engine).unwrap_or_else(|| panic!("the pace: {}", last_error()));
    let info = engine.adapter.get_info();
    println!("drag cost: {} ({:?}), {} × {}, {DRAG_ROWS} rows", info.name, info.backend, CANVAS.0, CANVAS.1);
    let side = TILE as i32;
    let tile = |seed: u32| -> Vec<u8> {
        (0..TILE_TEXELS as i32).flat_map(|at| texel(seed, at % side, at / side).to_le_bytes()).collect()
    };
    let tiles: Vec<Vec<u8>> = (1..=(DRAG_ROWS * DRAG_TILES) as u32).map(tile).collect();
    let (pool, at) = stored(&tiles);
    let stamps = pool.stamps();
    let extent = [0, 0, CANVAS.0 as i32, CANVAS.1 as i32];
    let (columns, rows) = canvas_tiles();
    let count = (columns * rows) as usize;
    let sets: Vec<TileSet> = (0..DRAG_ROWS)
        .map(|set| {
            let tiles = (0..count).map(|tile| Some(at[set * DRAG_TILES + tile * 7 % DRAG_TILES])).collect();
            TileSet { x0: 0, y0: 0, columns, rows, tiles }
        })
        .collect();
    let steps = |moving: usize, turn: f64| -> Vec<Step> {
        let turned = [0.98, 0.05, 3.0 * turn - 40.0, -0.05, 0.98, 2.0 * turn + 60.0, 0.0, 0.0, 1.0];
        let map = ResampleMap::new(turned, 1.0, ResampleMode::Nearest, CANVAS.0, CANVAS.1).expect("a pose lands");
        let rows = (0..DRAG_ROWS).map(|set| match set == moving {
            true => with_map(set, map, WHOLE, NORMAL),
            false => row(set, (0, 0), WHOLE, NORMAL),
        });
        std::iter::once(Step::Solid { colour: PAPER, rect: extent }).chain(rows).collect()
    };
    // SAFETY: the engine is live.
    unsafe { gpu_engine_timed(*engine, true) };
    for moving in [0, DRAG_ROWS / 2, DRAG_ROWS - 1] {
        for (most, how) in [(0, "every row walked"), (MOST, "what stands still laid once")] {
            let pictures = Pictures::sized(A_WALK).expect("a pool");
            let mut kept: Option<Kept> = None;
            let (mut cpus, mut walls, mut before) = (Vec::new(), Vec::new(), 0);
            for turn in 0..DRAG_WARMS + TIMES {
                let steps = steps(moving, turn as f64);
                let plan = Plan {
                    pages: pool.pages(),
                    sets: &sets,
                    keys: &[],
                    matrices: &[],
                    chains: &[],
                    steps: &steps,
                    mask: None,
                    stamps: Some(&stamps),
                    variant: 0,
                };
                let budget = composite.widest();
                let started = Instant::now();
                match &mut kept {
                    Some(kept) => {
                        kept.still().most(most);
                        kept.made_again(engine, composite, &plan, |_| true, budget).expect("made again");
                    }
                    None => {
                        let made = Kept::made_in(engine, composite, &plan, extent, None, &pictures, budget);
                        kept = Some(made.expect("made"));
                    }
                }
                let cpu = started.elapsed().as_secs_f64() * 1e3;
                engine.wait().expect("wait for the GPU");
                cpus.push(cpu);
                walls.push(started.elapsed().as_secs_f64() * 1e3);
                // Each pass the steps ask for made, and the first steps'
                // submits said by no one.
                if turn < DRAG_WARMS {
                    composite.settle();
                    let _ = took(engine);
                    before = kept.as_mut().map_or(0, |kept| kept.still().laid());
                }
            }
            let (gpu, submits) = gpu_of(&took(engine));
            let laid = kept.as_mut().map_or(0, |kept| kept.still().laid()) - before;
            println!(
                "drag cost: row {moving:>2} moves, {how:<28} wall {:7.2} ms · cpu {:6.2} ms · gpu {:7.2} ms ({} submits) · {} tiles laid by it",
                middle(walls.split_off(DRAG_WARMS)),
                middle(cpus.split_off(DRAG_WARMS)),
                gpu / TIMES as f64,
                submits / TIMES as u64,
                laid / TIMES,
            );
        }
    }
    // SAFETY: the engine is live.
    unsafe { gpu_engine_timed(*engine, false) };
}

/// The rows [`what_a_laid_step_charges`] lays: enough that what they add
/// is past what the GPU's clock wanders by — 🔬five added nothing it could
/// tell on an RTX 4080 (12-18: 1.15 ms with them, 1.23 without).
const LAID: usize = 40;

/// The output tiles it lays them over: few enough that the pass that takes
/// any plan is through them in a moment on the slowest device asked.
const LAID_OVER: usize = 128;

/// 🔬What a step of a walk costs an invocation, in the charges a device's
/// pace is measured in (step_cost.rs, what a walk's submits are cut by) —
/// by name, in release, on the machine asked about:
///
/// `cargo test --release -p gpu_engine --lib -- --ignored --nocapture what_a_laid_step_charges`
///
/// The GPU's clock over [`LAID_OVER`] tiles of a picture under the paper
/// and [`LAID`] rows — [`ROWS`] rows' tiles, read again and again — three
/// ways — as they are, posed as the BG is ([`posed`]), and each closed
/// where it is through a tint as an onion skin is (an open, the row, a
/// close in place: three steps a row) —: what each adds over the paper
/// alone, a step's share of it over a pixel, against the pace
/// (`Pace::of`). Each by its plan's own pass, by one that holds more than
/// the plan asks in one thing alone, and by the one that takes any plan:
/// what stands in is one of these ([`Composite::pass`]).
#[test]
#[ignore = "a measurement: by name, in release, with --ignored --nocapture"]
fn what_a_laid_step_charges() {
    let Rig { engine, .. } = rig();
    let pace = Pace::of(engine).unwrap_or_else(|| panic!("the pace: {}", last_error()));
    let info = engine.adapter.get_info();
    println!("step charges: {} ({:?}), {pace:?}", info.name, info.backend);
    let canvas = [0, 0, CANVAS.0 as i32, CANVAS.1 as i32];
    let (mut pages, mut sets) = (Vec::new(), Vec::new());
    for seed in 0..ROWS as u32 {
        let (more, set) = row_of(engine, seed + 1, pages.len() as u16);
        pages.extend(more);
        sets.push(set);
    }
    let (columns, rows) = canvas_tiles();
    let mut tint = [0.0; MATRIX_WORDS];
    tint[4] = 200.0;
    tint[9] = 60.0;
    tint[14] = 30.0;
    tint[18] = 0.5;
    let matrices = [matrix_words(&tint).expect("a tint in range")];
    let paper = Step::Solid { colour: PAPER, rect: canvas };
    let over = TileRect { x0: 0, y0: 0, columns, rows };
    let in_place = |set| {
        let closed = Step::CloseInPlace { over, matrix: Some(0), opacity: WHOLE, mode: NORMAL };
        [Step::Open, row(set, (0, 0), WHOLE, NORMAL), closed]
    };
    let laid = || (0..LAID).map(|at| at % ROWS);
    let ways: [(&str, usize, Vec<Step>); 4] = [
        ("the paper alone", 0, Vec::new()),
        ("rows as they are", 1, laid().map(|set| row(set, (0, 0), WHOLE, NORMAL)).collect()),
        ("rows posed", 1, laid().map(|set| with_map(set, posed(), WHOLE, NORMAL)).collect()),
        ("rows closed in place, tinted", 3, laid().flat_map(in_place).collect()),
    ];
    let tiles: Vec<(i32, i32)> = tiles_over(canvas).into_iter().take(LAID_OVER).collect();
    let pixels = (tiles.len() as u64 * u64::from(TILE * TILE)) as f64;
    let onto_pages = [engine.device().create_buffer(&wgpu::BufferDescriptor {
        label: Some("a picture's page"),
        size: LAID_OVER as u64 * TILE_BYTES,
        usage: wgpu::BufferUsages::STORAGE | wgpu::BufferUsages::COPY_DST,
        mapped_at_creation: false,
    })];
    let at: Vec<TileAt> = (0..tiles.len()).map(|slot| TileAt { page: 0, slot: slot as u16 }).collect();
    type Holds = fn(Compiled, usize) -> Compiled;
    let passes: [(&str, Holds); 9] = [
        ("its own", |own, _| own),
        ("every page", |own, widest| Compiled { pages: widest, ..own }),
        ("every level", |own, _| Compiled { levels: DEPTH, ..own }),
        ("every mode", |own, _| Compiled { modes: ResampleModes::ALL, ..own }),
        ("the mask", |own, _| Compiled { masked: true, ..own }),
        ("every blend", |own, _| Compiled { normal: false, ..own }),
        ("outlines", |own, _| Compiled { outlined: true, ..own }),
        ("mattes", |own, _| Compiled { matted: true, ..own }),
        ("the full one", |own, widest| Compiled::full(own.surface, widest)),
    ];
    // SAFETY: the engine is live.
    unsafe { gpu_engine_timed(*engine, true) };
    for (by, holds) in passes {
        let mut paper_alone = 0.0;
        for (name, steps_a_row, rows) in &ways {
            let steps = [std::slice::from_ref(&paper), rows].concat();
            let plan = Plan {
                pages: &pages,
                sets: &sets,
                keys: &[],
                matrices: &matrices,
                chains: &[],
                steps: &steps,
                mask: None,
                stamps: None,
                variant: 0,
            };
            let once = |composite: &Composite| {
                let onto = Placed { pages: &onto_pages, at: &at };
                composite
                    .run_onto(engine, &plan, &tiles, canvas, onto, composite.widest())
                    .unwrap_or_else(|| panic!("{name} by {by}: {}", last_error()));
                engine.wait().unwrap_or_else(|| panic!("{name} by {by}: {}", last_error()));
            };
            // What the plan asks for, asked of a composite of its own.
            let asked = Composite::new(engine).expect("compile the composite");
            once(&asked);
            let own = *asked.passes.asked_by_plans().last().expect("a pass asked for");
            asked.settle();
            // The pass timed is the one pass made that takes the plan: the
            // plan's own is held back from being compiled.
            let composite = Composite::new(engine).expect("compile the composite");
            let held = holds(own, composite.pages.per_pass());
            let _ = composite.pass(engine, held, ResampleModes::default());
            composite.settle();
            engine.apart.hold();
            // Measured as the app does, and the walk cut by it.
            let timing = Instant::now();
            let measured = composite.charges(engine, held, &|| true).ok().flatten();
            let timing = timing.elapsed().as_secs_f64() * 1e3;
            composite.passes.cost(held, measured);
            let warming = Instant::now();
            while warming.elapsed() < WARM {
                once(&composite);
            }
            let _ = took(engine);
            for _ in 0..TIMES {
                once(&composite);
            }
            let told = took(engine);
            let (gpu, submits) = (gpu_of(&told).0 / TIMES as f64, gpu_of(&told).1 / TIMES as u64);
            let longest = told.lines().filter(|line| line.starts_with("gpu ")).map(|line| field(line, "longest=")).max();
            println!(
                "step charges: {by:<13} {name:<30} measured as the app does {:>5} in {timing:6.1} ms · cut by it in {submits} submits, the longest {:.2} ms",
                measured.map_or("none".into(), |charges| charges.to_string()),
                longest.unwrap_or(0) as f64 / 1e3,
            );
            engine.apart.let_go();
            composite.settle();
            if *steps_a_row == 0 {
                paper_alone = gpu;
                continue;
            }
            let a_step = (gpu - paper_alone) / 1e3 / (LAID * steps_a_row) as f64 / pixels;
            println!(
                "step charges: {by:<13} {name:<30} gpu {gpu:8.2} ms (paper {paper_alone:6.2}) · a step {a_step:e} s a pixel · {:.0} charges",
                a_step / pace.pixel(),
            );
        }
    }
    // SAFETY: the engine is live.
    unsafe { gpu_engine_timed(*engine, false) };
}

/// Every tile the pixels `extent`, [left, top, right, bottom), meet, row
/// by row.
fn tiles_over([left, top, right, bottom]: [i32; 4]) -> Vec<(i32, i32)> {
    let side = TILE as i32;
    let columns = left.div_euclid(side)..=(right - 1).div_euclid(side);
    let rows = top.div_euclid(side)..=(bottom - 1).div_euclid(side);
    rows.flat_map(|row| columns.clone().map(move |column| (column, row))).collect()
}
