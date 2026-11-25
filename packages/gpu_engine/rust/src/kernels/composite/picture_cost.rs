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
//! takes, 512 tiles a walk (kept.rs, a pictures' page of 32 MiB).
//!
//! What it says: the median of a run and the GPU's work after it (wall),
//! the time the run took to return (its CPU — planning and encoding), and
//! the GPU's own clock over the walk's submit where the device has one
//! (`gpu_engine_took`).

use std::time::{Duration, Instant};

use crate::device::{Engine, gpu_engine_timed, gpu_engine_took};
use crate::kernels::blend::mode::NORMAL;
use crate::kernels::composite::tests::{Rig, rig, row, with_map};
use crate::kernels::composite::{Placed, Plan, Step, TILE, TILE_BYTES, TileAt, TileSet, WHOLE};
use crate::kernels::fold::cost::KINDS;
use crate::kernels::fold::tests::tile_of;
use crate::kernels::shared::{ResampleMap, ResampleMode, tiles_a_page, words_buffer};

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

/// The BG's pose: a little larger about the canvas's middle, sampled
/// Nearest as a row at the canvas's resolution is.
fn posed() -> ResampleMap {
    let (width, height) = CANVAS;
    let (s, cx, cy) = (1.0 / 1.04, f64::from(width) / 2.0, f64::from(height) / 2.0);
    let inverse = [s, 0.0, cx - s * cx + 3.5, 0.0, s, cy - s * cy - 2.5, 0.0, 0.0, 1.0];
    ResampleMap::new(inverse, 1.0, ResampleMode::Nearest, width, height).expect("a pose that lands")
}

/// The median of `times`.
fn middle(mut times: Vec<f64>) -> f64 {
    times.sort_by(f64::total_cmp);
    times[times.len() / 2]
}

/// The GPU's microseconds a submit over `told`'s lines of the composite's
/// walk, and how many there were.
fn gpu_of(told: &str) -> (f64, u64) {
    let (mut micros, mut times) = (0u64, 0u64);
    for line in told.lines().filter(|line| line.starts_with("gpu ")) {
        let field = |name: &str| {
            line.split_whitespace()
                .find_map(|word| word.strip_prefix(name))
                .and_then(|n| n.parse::<u64>().ok())
                .unwrap_or(0)
        };
        micros += field("micros=");
        times += field("times=");
    }
    (micros as f64 / times.max(1) as f64 / 1e3, times)
}

fn took(engine: &Engine) -> String {
    let mut buffer = vec![0u8; 1 << 16];
    // SAFETY: the engine is live and the buffer holds its capacity.
    let length = unsafe { gpu_engine_took(engine, buffer.as_mut_ptr(), buffer.len()) };
    buffer.truncate(length.min(buffer.len()));
    String::from_utf8_lossy(&buffer).into_owned()
}

#[test]
#[ignore = "a measurement: by name, in release, with --ignored --nocapture"]
fn what_a_picture_made_at_the_canvas_costs() {
    let Rig { engine, composite } = rig();
    let info = engine.adapter.get_info();
    let (columns, rows) = canvas_tiles();
    let tiles: Vec<(i32, i32)> =
        (0..rows as i32).flat_map(|row| (0..columns as i32).map(move |column| (column, row))).collect();
    println!(
        "picture cost: {} ({:?}), {} × {} — {} tiles, {} a page",
        info.name,
        info.backend,
        CANVAS.0,
        CANVAS.1,
        tiles.len(),
        tiles_a_page(engine).unwrap_or(0),
    );
    let extent = [0, 0, CANVAS.0 as i32, CANVAS.1 as i32];
    let (mut pages, mut sets) = (Vec::new(), Vec::new());
    for seed in 0..ROWS as u32 {
        let (more, set) = row_of(engine, seed + 1, pages.len() as u16);
        pages.extend(more);
        sets.push(set);
    }
    // Where the picture's tiles go: a pictures' page of [`A_WALK`] slots
    // after another, made once.
    let pages_out = tiles.len().div_ceil(A_WALK);
    let onto_pages: Vec<wgpu::Buffer> = (0..pages_out)
        .map(|_| {
            engine.device().create_buffer(&wgpu::BufferDescriptor {
                label: Some("a picture's page"),
                size: A_WALK as u64 * TILE_BYTES,
                usage: wgpu::BufferUsages::STORAGE | wgpu::BufferUsages::COPY_DST,
                mapped_at_creation: false,
            })
        })
        .collect();
    let places: Vec<TileAt> = (0..tiles.len())
        .map(|at| TileAt { page: (at / A_WALK) as u16, slot: (at % A_WALK) as u16 })
        .collect();
    let paper = Step::Solid { colour: PAPER, rect: extent };
    let rows_as_they_are: Vec<Step> = (0..ROWS).map(|set| row(set, (0, 0), WHOLE, NORMAL)).collect();
    let mut one_posed = rows_as_they_are.clone();
    one_posed[0] = with_map(0, posed(), WHOLE, NORMAL);
    let scene = |rows: &[Step]| [std::slice::from_ref(&paper), rows].concat();
    let scenes: [(&str, Vec<Step>, usize); 5] = [
        ("the paper alone", scene(&[]), tiles.len()),
        ("one row as it is", scene(&rows_as_they_are[..1]), tiles.len()),
        ("five rows as they are", scene(&rows_as_they_are), tiles.len()),
        ("five, the BG posed", scene(&one_posed), tiles.len()),
        ("five, the BG posed, by 512", scene(&one_posed), A_WALK),
    ];
    // SAFETY: the engine is live.
    unsafe { gpu_engine_timed(*engine, true) };
    for said in [false, true] {
        for (name, steps, a_walk) in &scenes {
            let plan = Plan {
                pages: &pages,
                sets: &sets,
                keys: &[],
                matrices: &[],
                chains: &[],
                steps,
                mask: None,
                stamps: None,
            };
            let once = || {
                let started = Instant::now();
                for (walk, at) in tiles.chunks(*a_walk).zip(places.chunks(*a_walk)) {
                    let onto = Placed { pages: &onto_pages, at };
                    composite.run_onto(engine, &plan, walk, extent, onto, composite.widest()).expect("run");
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
            if said {
                println!(
                    "picture cost: {name:<28} wall {:7.2} ms · cpu {:6.2} ms · gpu {gpu:7.2} ms a submit ({submits} submits)",
                    middle(walls),
                    middle(cpus),
                );
            }
        }
    }
    // SAFETY: the engine is live.
    unsafe { gpu_engine_timed(*engine, false) };
}
