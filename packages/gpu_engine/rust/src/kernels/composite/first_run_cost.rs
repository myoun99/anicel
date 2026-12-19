//! What a pass costs the first time it runs in a process, compiled ahead
//! of it (card the-first-stroke-after-launch-holds-one-screen-61-ms-on-the-
//! surface): a measurement, no test — it asserts nothing, prints what it
//! timed, and no run of the suite takes it. A process a scene, by name, in
//! release, on the machine asked about:
//!
//! `cargo test --release -p gpu_engine --lib -- --ignored --nocapture first_run_cost::a_first_run_cold`
//! `cargo test --release -p gpu_engine --lib -- --ignored --nocapture first_run_cost::a_first_run_warmed`
//!
//! On a device of its own, its passes compiled ahead as the app's are
//! (`Composite::showing`): a surface's move (moved.rs), a compose by the
//! full pass, and — after the app's rest has made the plan's own pass
//! behind (passes.rs) — a compose by that pass, each its first time and
//! the two after, to its submit on the CPU and through the GPU. Warmed,
//! each of the first two runs once on 8 × 8 first.
//!
//! 🔬The main PC (RTX 4080, release, 12-16): cold, the move 6.2–8.6 ms
//! to its submit the first time and 1.0–1.3 after — its band's spare a
//! block of 16 MiB made too —, the full pass's compose 8.8–14.3 and
//! 1.0–1.6 after; warmed, the compose 0.9–1.2 the first time, the move
//! 4.7–5.2 (the block still made). 검증/서피스 (12-15): the app's first
//! stroke held its body of the move 33 ms once and the composite's +31,
//! its second stroke neither.
//!
//! 🔬Again 12-17, the move from another surface one copy (moved.rs's
//! 🚨FROM ANOTHER SURFACE), two runs each: cold, its first 0.77–1.02 ms
//! to the submit and 0.38–0.59 after, warmed 0.64 and 0.35–0.45 — no
//! block made, where the bands' spare made one of 16 MiB at every first
//! (cold 5.86–8.22 / warmed 4.61–6.04 ms to the submit, 0.68–1.44 after,
//! master 6e432af94 the same day).

use std::time::{Duration, Instant};

use super::abi::gpu_engine_pictures_rest;
use super::screen::Screen;
use super::screen::tests::{CANVAS, composite_on, laid, noise};
use super::Composite;
use crate::device::{Engine, storage_texture};
use crate::kernels::fill::Fill;
use crate::kernels::pool::folded_tests::{numbered, told};
use crate::testing::a_device_of_its_own;
use crate::told::Listener;

/// What `run` took to its submit on the CPU, and through the GPU.
fn timed(engine: &Engine, run: impl FnOnce()) -> (Duration, Duration) {
    let begun = Instant::now();
    run();
    let submitted = begun.elapsed();
    engine.wait().expect("the GPU done");
    (submitted, begun.elapsed())
}

/// `run` three times, said as `scene`'s — and the blocks of the device's
/// memory its allocator held before the first and after it: a block made
/// is a wait of its own (`device.rs` `BLOCKS`).
fn three(engine: &Engine, scene: &str, mut run: impl FnMut()) {
    let before = blocks(engine);
    let times: Vec<String> = (0..3)
        .map(|_| {
            let (submitted, through) = timed(engine, &mut run);
            format!("{:6.2} / {:6.2}", ms(submitted), ms(through))
        })
        .collect();
    let (first, then) = (&times[0], times[1..].join(" · "));
    println!("first run cost: {scene:<40} submitted / through ms — first {first} · then {then}");
    println!("first run cost: {:<40} blocks {before} → {}", "", blocks(engine));
}

/// The blocks the device's allocator holds, by MiB — none said where it
/// tells none.
fn blocks(engine: &Engine) -> String {
    engine.device().generate_allocator_report().map_or_else(String::new, |report| {
        let sizes: Vec<u64> = report.blocks.iter().map(|block| block.size >> 20).collect();
        format!("{sizes:?} MiB")
    })
}

fn ms(of: Duration) -> f64 {
    of.as_secs_f64() * 1000.0
}

/// Two surfaces of `side` × `side` as the app's, every texel written.
fn surfaces(engine: &Engine, side: u32, format: wgpu::TextureFormat) -> [wgpu::Texture; 2] {
    let mut fill = Fill::new(engine);
    [3, 5].map(|seed| {
        let surface = storage_texture(engine.device(), side, side, format);
        fill.run(engine, &surface, seed).expect("fill");
        surface
    })
}

fn a_first_run(warmed: bool) {
    let turn = a_device_of_its_own();
    let engine = turn.engine();
    let info = engine.adapter.get_info();
    println!("first run cost: {} ({:?}), warmed {warmed}", info.name, info.backend);
    let format = wgpu::TextureFormat::Rgba8Unorm;
    let composite = Composite::showing(&engine, Some(format)).expect("the executor");
    let budget = composite.widest();
    let [from, onto] = surfaces(&engine, 768, format);
    let (pages, set, _) = composite_on(&engine, noise(3), CANVAS);
    let world = [0, 0, CANVAS.0 as i32, CANVAS.1 as i32];
    engine.wait().expect("the GPU done");
    if warmed {
        let [small_from, small_onto] = surfaces(&engine, 8, format);
        composite.moved(&engine, &small_from, &small_onto, (0, 0)).expect("the move");
        let (small_pages, small_set, _) = composite_on(&engine, noise(5), (8, 8));
        let mut small = Screen::new([0, 0, 8, 8], 1.0).expect("screen");
        small.compose(&engine, &composite, &laid(&small_pages, &small_set), [0, 0, 8, 8], budget).expect("compose");
        engine.wait().expect("the GPU done");
    }
    three(&engine, "a 768 × 768 move", || {
        composite.moved(&engine, &from, &onto, (0, 0)).expect("the move");
    });
    three(&engine, "a compose by the full pass", || {
        let mut screen = Screen::new(world, 1.0).expect("screen");
        screen.compose(&engine, &composite, &laid(&pages, &set), world, budget).expect("compose");
    });
    // SAFETY: the engine is live through the call, and till what it hands
    // over has run — waited for on its thread below.
    unsafe { gpu_engine_pictures_rest(&engine, Listener::of(told), numbered()) };
    engine.on_thread(|| ());
    composite.settle();
    three(&engine, "a compose by its own pass, made at rest", || {
        let mut screen = Screen::new(world, 1.0).expect("screen");
        screen.compose(&engine, &composite, &laid(&pages, &set), world, budget).expect("compose");
    });
}

#[test]
#[ignore = "a measurement: by name, in release, with --ignored --nocapture"]
fn a_first_run_cold() {
    a_first_run(false);
}

#[test]
#[ignore = "a measurement: by name, in release, with --ignored --nocapture"]
fn a_first_run_warmed() {
    a_first_run(true);
}
