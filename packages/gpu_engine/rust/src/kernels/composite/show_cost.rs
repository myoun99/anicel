//! What a screen drawn whole under 100 % costs (card
//! the-galaxy-tab-canvas-went-slow-on-build-1095, 2026-11-23): a
//! measurement, no test — it asserts nothing, prints what it timed, and no
//! run of the suite takes it. By name, in release, on the machine asked
//! about:
//!
//! `cargo test --release -p gpu_engine --lib -- --ignored --nocapture what_a_screen_drawn_whole_costs`
//!
//! A Galaxy Tab's screen (3584 × 2560) drawn whole through a camera at
//! × 0.63 in Blend — what a frame of a zoom under 100 % draws
//! ([`Composite::show`](super::Composite::show)) —, over the paper alone,
//! under a row the camera finds no tile of, and under a row of each kind
//! of picture fold/cost.rs counted, every tile its own.
//!
//! 🔬What it said on the RTX 4080, the machine's measurement window open
//! (2026-11-23, three turns about, the middle of each): the paper alone
//! 0.5 ms, a row of no tile 0.5 — a step that has no tile on an output
//! tile is not walked —, a row of any kind 3.2–4.3 ms. A Galaxy Tab took
//! 43 ms for the frame of a zoom (its photographs), some twelve times the
//! 4080's for a row of one colour: what a frame under 100 % pays is a
//! row's taps themselves, some 21 a texel at × 0.63.
//!
//! 🔬An O.L as one show (2026-12-08, the RTX 4080, two turns each way):
//! two painted rows on one list of pages, buffered, cut to the panel and
//! laid at half, 8.4–8.8 ms against one painted row's 5.0–5.3 — the
//! second row's taps. Every scene of one row was as it had been before
//! the kernel took quadrilaterals and cuts, within the noise.
//!
//! ↩️TRIED AND NOT KEPT (2026-11-23): the composite's `resample_texel`
//! keeping the tile it found last between a texel's taps (a `var<private>`
//! — the plan read again only where a tap crosses into another tile).
//! Here it was within the noise: one colour +4 %, sixteen a block −11 %,
//! forty in a hundred −24 %, line art −13 %, painted +3 %. No byte
//! changed; what it saved did not pay for the state it added. Weigh it
//! again on a device whose reads of the plan cost more — by this test.

use std::sync::Arc;
use std::time::Instant;

use crate::device::gpu_engine_timed;
use crate::kernels::blend::mode::NORMAL;
use crate::kernels::composite::picture_cost::{gpu_of, took};
use crate::kernels::composite::tests::{Rig, rig, surface_on, with_map};
use crate::kernels::composite::{Budget, Compiled, Composite, Outline, Plan, Step, TILE, TileAt, TileSet, WHOLE};
use crate::kernels::fold::cost::{KINDS, timed};
use crate::kernels::fold::tests::tile_of;
use crate::kernels::shared::{ResampleMap, ResampleMode, ResampleModes, words_buffer};
use crate::testing::a_device_of_its_own;

/// The screen's sides: the Galaxy Tab's of the photographs (its panel and
/// the room to pan, rounded up a step — the app's `EngineScreenTexture`).
const SCREEN: (u32, u32) = (3584, 2560);
/// The zoom of the photographs' frames drawn whole.
const ZOOM: f64 = 0.63;
/// The tiles a page holds.
const PAGE_TILES: u32 = 256;
/// The shows the GPU's own clock is read over ([`what_pages_a_plan_reads_none_of_cost`]).
const SHOWS: usize = 15;
const PAPER: u32 = 0xffff_ffff;

/// The canvas's tiles the screen reads at [`ZOOM`], across and down.
fn canvas_tiles() -> (u32, u32) {
    let side = |screen: u32| (f64::from(screen) / ZOOM / f64::from(TILE)).ceil() as u32;
    (side(SCREEN.0), side(SCREEN.1))
}

/// A row of every one of the canvas's tiles, tile `at`'s words
/// `words(at)` — on pages of [`PAGE_TILES`]; none where `words` is None.
fn row_of(words: impl Fn(u32) -> Option<Vec<u32>>) -> (Vec<wgpu::Buffer>, TileSet) {
    row_over(canvas_tiles(), words)
}

/// [`row_of`] over a canvas of `columns` × `rows` tiles.
pub(crate) fn row_over(canvas: (u32, u32), words: impl Fn(u32) -> Option<Vec<u32>>) -> (Vec<wgpu::Buffer>, TileSet) {
    row_on(canvas, PAGE_TILES, words)
}

/// [`row_over`] on pages of `a_page` tiles.
fn row_on(
    (columns, rows): (u32, u32),
    a_page: u32,
    words: impl Fn(u32) -> Option<Vec<u32>>,
) -> (Vec<wgpu::Buffer>, TileSet) {
    let engine = rig().engine;
    let mut pages: Vec<Vec<u32>> = Vec::new();
    let tiles = (0..columns * rows)
        .map(|at| {
            let words = words(at)?;
            let (page, slot) = (at / a_page, at % a_page);
            if pages.len() <= page as usize {
                pages.push(Vec::new());
            }
            pages[page as usize].extend(words);
            Some(TileAt { page: page as u16, slot: slot as u16 })
        })
        .collect();
    let usage = wgpu::BufferUsages::STORAGE;
    let pages = pages.iter().map(|words| words_buffer(engine, "a row's page", words, usage)).collect();
    (pages, TileSet { x0: 0, y0: 0, columns, rows, tiles })
}

#[test]
#[ignore = "a measurement: by name, in release, with --ignored --nocapture"]
fn what_a_screen_drawn_whole_costs() {
    let Rig { engine, composite } = rig();
    // As the app's is before it shows anything (picture_cost.rs).
    composite.paced(engine).expect("the pace");
    let info = engine.adapter.get_info();
    let (width, height) = SCREEN;
    println!("screen cost: {} ({:?}), {width} × {height} at × {ZOOM}, Blend", info.name, info.backend);
    let scale = 1.0 / ZOOM;
    let camera = ResampleMap::new([scale, 0.0, 0.0, 0.0, scale, 0.0, 0.0, 0.0, 1.0], 1.0, ResampleMode::Blend, width, height)
        .expect("a camera lands");
    let surface = surface_on(engine, SCREEN, wgpu::TextureFormat::Rgba8Unorm);
    let whole = [0, 0, width, height];
    let paper = Step::Solid { colour: PAPER, rect: [0, 0, width as i32, height as i32] };
    let over = [paper, with_map(0, camera, WHOLE, NORMAL)];
    // An O.L as screen.rs's `show_screens` lays one (card
    // a-cut-change-remounts-every-timeline-row-Q2): the cut coming in over
    // the one going out, buffered, cut to the panel — the screen less its
    // room to pan — and laid at half.
    let [left, top, right, bottom] = [256, 128, width as i32 - 256, height as i32 - 128].map(|edge| edge * 256);
    let panel = Outline::new([[left, top], [right, top], [right, bottom], [left, bottom]]).expect("a box");
    let close = Step::Close { opacity: WHOLE / 2, mode: NORMAL, matrix: None, chain: None };
    let ol = [over[0], over[1], Step::Open, with_map(1, camera, WHOLE, NORMAL), Step::Within { outline: panel }, close];
    // Every scene once before anything is said: the device's clock comes up
    // over its first seconds of work, past what a scene's own warming is —
    // the paper alone, first, took 15.5 ms so and 3.4 once the rest had run
    // (2026-11-23, this device).
    for said in [false, true] {
        let shown = |name: &str, pages: &[wgpu::Buffer], sets: &[TileSet], steps: &[Step]| {
            let plan = Plan { pages, sets, keys: &[], matrices: &[], chains: &[], steps, mask: None, stamps: None, variant: 0 };
            let [ms] = timed([&mut || {
                composite.show(engine, &plan, &surface, whole, composite.widest()).expect("show");
            }]);
            if said {
                println!("screen cost: {name:<24} {ms:6.2} ms");
            }
        };
        shown("the paper alone", &[], &[], std::slice::from_ref(&paper));
        let (pages, set) = row_of(|_| None);
        shown("a row of no tile", &pages, &[set], &over);
        for kind in &KINDS {
            let (pages, set) = row_of(|at| Some(tile_of(at, |block| kind.count(at, block))));
            shown(kind.name, &pages, &[set], &over);
        }
        let (pages, sets) = two_painted();
        shown("an O.L of two painted", &pages, &sets, &ol);
    }
}

/// Two rows of the painted kind on one list of pages, the second's after
/// the first's: an O.L's two cuts, each its own set of the one pool.
fn two_painted() -> (Vec<wgpu::Buffer>, Vec<TileSet>) {
    let painted = KINDS.iter().find(|kind| kind.name == "painted").expect("the painted kind");
    let row = || row_of(|at| Some(tile_of(at, |block| painted.count(at, block))));
    let ((mut pages, first), (more, mut second)) = (row(), row());
    let after = pages.len() as u16;
    Arc::make_mut(&mut second.tiles).iter_mut().flatten().for_each(|tile| tile.page += after);
    pages.extend(more);
    (pages, vec![first, second])
}

/// 🔬What binding more pages than a plan reads costs (`Compiled::by_steps`)
/// — by name, in release, on the machine asked about:
///
/// `cargo test --release -p gpu_engine --lib -- --ignored --nocapture what_pages_a_plan_reads_none_of_cost`
///
/// The screen drawn whole off one painted row, its tiles on 3, 5 and 9
/// pages, by a pass that binds as many, by the step's and by the widest —
/// read bilinear at × 0.8, a tent at [`ZOOM`], and as it is at × 1; the
/// tent's, which reads a pixel off the most texels, by each count between
/// them too, for where on the way it comes to cost. The
/// GPU's own clock over a show, where the device has one, beside the wall's.
#[test]
#[ignore = "a measurement: by name, in release, with --ignored --nocapture"]
fn what_pages_a_plan_reads_none_of_cost() {
    let engine = rig().engine;
    let composite = Composite::new(engine).expect("compile the composite");
    composite.paced(engine).expect("the pace");
    let info = engine.adapter.get_info();
    let (width, height) = SCREEN;
    println!("pages cost: {} ({:?}), {width} × {height}", info.name, info.backend);
    let camera = |zoom: f64, mode| {
        let inverse = [1.0 / zoom, 0.0, 0.0, 0.0, 1.0 / zoom, 0.0, 0.0, 0.0, 1.0];
        ResampleMap::new(inverse, 1.0, mode, width, height).expect("a camera lands")
    };
    let ways = [
        ("bilinear at × 0.8", camera(0.8, ResampleMode::Bilinear)),
        ("the tent at × 0.63", camera(ZOOM, ResampleMode::Blend)),
        ("as it is", camera(1.0, ResampleMode::Bilinear)),
    ];
    let surface = surface_on(engine, SCREEN, wgpu::TextureFormat::Rgba8Unorm);
    let paper = Step::Solid { colour: PAPER, rect: [0, 0, width as i32, height as i32] };
    let painted = KINDS.iter().find(|kind| kind.name == "painted").expect("the painted kind");
    let widest = composite.pages.per_pass();
    // SAFETY: the engine is live.
    unsafe { gpu_engine_timed(engine, true) };
    // The first round lets the device's clock come up and is not said.
    for said in [false, true] {
        for on in [3, 5, 9].into_iter().filter(|&on| on <= widest) {
            let (columns, rows) = canvas_tiles();
            let a_page = (columns * rows).div_ceil(on as u32);
            let row = |at| Some(tile_of(at, |block| painted.count(at, block)));
            let (pages, set) = row_on((columns, rows), a_page, row);
            assert_eq!(pages.len(), on, "⛔premise");
            let sets = [set];
            for (way, map) in ways {
                let steps = [paper, with_map(0, map, WHOLE, NORMAL)];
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
                let show = |by: Compiled| {
                    let budget = Budget { by: Some(by), ..composite.widest() };
                    composite.show(engine, &plan, &surface, [0, 0, width, height], budget).expect("show");
                };
                // Said, not read off what was asked for last: the widest is
                // the step's own past half of it, asked for already.
                let its_own = Compiled {
                    modes: ResampleModes::default().once_moved(&map),
                    levels: 1,
                    masked: false,
                    normal: true,
                    outlined: false,
                    matted: false,
                    pages: on,
                    ..Compiled::full(Some("rgba8unorm"), widest)
                }
                .by_steps(widest);
                let mut binds = if way.starts_with("the tent") {
                    (on..=widest).collect()
                } else {
                    vec![on, its_own.pages, widest]
                };
                binds.dedup();
                for pages in binds {
                    let by = Compiled { pages, ..its_own };
                    if composite.passes.asked(by).1 {
                        composite.apart.begin(engine);
                    }
                    composite.settle();
                    let [wall] = timed([&mut || show(by)]);
                    let _ = took(engine);
                    for _ in 0..SHOWS {
                        show(by);
                        engine.wait().expect("wait for the GPU");
                    }
                    let gpu = gpu_of(&took(engine)).0 / SHOWS as f64;
                    if said {
                        let pass = format!("{way:<20} on {on} pages, a pass of {pages:>2}");
                        println!("pages cost: {pass}: gpu {gpu:6.2} ms · wall {wall:6.2} ms");
                    }
                }
            }
        }
    }
    // SAFETY: as above.
    unsafe { gpu_engine_timed(engine, false) };
}

/// 🔬What a pass takes to make, and its first run after it (card the-
/// composite-takes-longer-than-thirty-seconds-on-linuxs-software-gpu) — by
/// name, in release, on the machine asked about:
///
/// `cargo test --release -p gpu_engine --lib -- --ignored --nocapture what_a_pass_takes_to_make_and_to_run_first`
///
/// The executor as the app opens it, which makes the passes that take any
/// plan, then one painted row over its paper through a tent by one of those
/// and by its own, binding each step of pages: the wall's clock over the
/// making, and over the first show and the two after it. ⚠️A driver that
/// keeps what it made answers for a pass it knows, and a software GPU makes
/// most of one as it first runs.
#[test]
#[ignore = "a measurement: by name, in release, with --ignored --nocapture"]
fn what_a_pass_takes_to_make_and_to_run_first() {
    const SIDE: u32 = 768;
    let turn = a_device_of_its_own();
    let engine = &turn.engine();
    let info = engine.adapter.get_info();
    let ms = |since: Instant| since.elapsed().as_secs_f64() * 1000.0;
    let begun = Instant::now();
    let composite = Composite::showing(engine, Some(wgpu::TextureFormat::Rgba8Unorm)).expect("the executor");
    println!("pass cost: {} ({:?}): the executor made in {:.0} ms", info.name, info.backend, ms(begun));
    let surface = surface_on(engine, (SIDE, SIDE), wgpu::TextureFormat::Rgba8Unorm);
    let paper = Step::Solid { colour: PAPER, rect: [0, 0, SIDE as i32, SIDE as i32] };
    let painted = KINDS.iter().find(|kind| kind.name == "painted").expect("the painted kind");
    let (pages, set) = row_over((5, 5), |at| Some(tile_of(at, |block| painted.count(at, block))));
    let sets = [set];
    let inverse = [1.0 / ZOOM, 0.0, 0.0, 0.0, 1.0 / ZOOM, 0.0, 0.0, 0.0, 1.0];
    let map = ResampleMap::new(inverse, 1.0, ResampleMode::Blend, SIDE, SIDE).expect("a camera lands");
    let steps = [paper, with_map(0, map, WHOLE, NORMAL)];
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
    let shown = |by: Compiled| {
        let begun = Instant::now();
        let budget = Budget { by: Some(by), ..composite.widest() };
        composite.show(engine, &plan, &surface, [0, 0, SIDE, SIDE], budget).expect("show");
        engine.wait().expect("the GPU done");
        ms(begun)
    };
    let widest = composite.pages.per_pass();
    let full = Compiled::full(Some("rgba8unorm"), widest);
    let own = Compiled {
        modes: ResampleModes::default().once_moved(&map),
        levels: 1,
        masked: false,
        normal: true,
        outlined: false,
        matted: false,
        ..full
    };
    println!("pass cost: any plan's: first show {:8.1} ms · then {:.1} · {:.1}", shown(full), shown(full), shown(full));
    for pages in [1, 3, 7, 15, 16].into_iter().filter(|&pages| pages <= widest) {
        let by = Compiled { pages, ..own };
        let begun = Instant::now();
        if composite.passes.asked(by).1 {
            composite.apart.begin(engine);
        }
        composite.settle();
        let made = ms(begun);
        let [first, second, third] = [shown(by), shown(by), shown(by)];
        println!(
            "pass cost: its own of {pages:>2} pages: made in {made:8.1} ms, first show {first:8.1} · then {second:.1} · {third:.1}"
        );
    }
}
