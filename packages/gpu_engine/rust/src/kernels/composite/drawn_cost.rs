//! What a screen drawn from its sheet costs against the walk's show of the
//! same screen (card the-galaxy-tab-canvas-went-slow-on-build-1095-Q18):
//! a measurement, no test — it asserts nothing, prints what it timed, and
//! no run of the suite takes it. By name, in release, on the machine asked
//! about:
//!
//! `cargo test --release -p gpu_engine --lib -- --ignored --nocapture what_a_screen_drawn_from_its_sheet_costs`
//!
//! A canvas of 3840 × 2176, every tile painted (fold/cost.rs's kind),
//! kept by a screen and by a sheet; a Galaxy Tab's screen (3584 × 2560)
//! over paper at each of the display law's filters — the walk's show
//! (screen.rs `show_screens`) and the draws (drawn.rs) alternated —, an
//! O.L of two cut and laid at half, and what the sheet costs to lay
//! whole and to lay again over one tile — and a pen's show: one tile
//! changed, its pixels on the screen shown again, by the walk over them
//! against the sheet laid again over the tile and drawn over them.

use std::cell::{Cell, RefCell};
use std::collections::BTreeSet;
use std::time::{Duration, Instant};

use super::drawn::DrawStep;
use super::kept::tests::{moved, rested_on};
use super::screen::tests::laid;
use super::screen::{Camera, Screen, ShowStep, show_screens};
use super::sheet::{Sheet, SheetRow};
use super::shown::Shown;
use super::show_cost::row_over;
use super::tests::{Rig, rig};
use super::{Outline, Paint, TileAt, WHOLE};
use crate::device::{Encoding, Engine, gpu_engine_timed};
use crate::kernels::fold::cost::{KINDS, timed};
use crate::kernels::fold::tests::tile_of;
use crate::kernels::shared::ResampleMode;
use crate::platform::SURFACE_USES;

const SCREEN: (u32, u32) = (3584, 2560);
const CANVAS_TILES: (u32, u32) = (30, 17);
const PAPER: u32 = 0xffff_ffff;

/// A Galaxy Tab's screen to show on, [`SCREEN`] a side.
fn galaxy_screen(engine: &Engine) -> wgpu::Texture {
    engine.device().create_texture(&wgpu::TextureDescriptor {
        label: Some("a Galaxy Tab's screen"),
        size: wgpu::Extent3d { width: SCREEN.0, height: SCREEN.1, depth_or_array_layers: 1 },
        mip_level_count: 1,
        sample_count: 1,
        dimension: wgpu::TextureDimension::D2,
        format: wgpu::TextureFormat::Rgba8Unorm,
        usage: SURFACE_USES,
        view_formats: &[],
    })
}

#[test]
#[ignore = "a measurement: by name, in release, with --ignored --nocapture"]
fn what_a_screen_drawn_from_its_sheet_costs() {
    let Rig { engine, composite } = rig();
    // As the app's is before it shows anything (picture_cost.rs).
    composite.paced(engine).expect("the pace");
    let budget = composite.widest();
    let info = engine.adapter.get_info();
    println!("drawn cost: {} ({:?}), {} × {}", info.name, info.backend, SCREEN.0, SCREEN.1);
    let painted = KINDS.iter().find(|kind| kind.name == "painted").expect("the painted kind");
    let (pages, set) = row_over(CANVAS_TILES, |at| Some(tile_of(at, |block| painted.count(at, block))));
    let world = [0, 0, (CANVAS_TILES.0 * 128) as i32, (CANVAS_TILES.1 * 128) as i32];
    let mut screen = Screen::new(world, 1.0).expect("screen");
    screen.compose(engine, composite, &laid(&pages, &set), world, budget).expect("compose");
    let rows = [SheetRow { screen: 0, opacity: WHOLE }];
    let (other_pages, other_set) =
        row_over(CANVAS_TILES, |at| Some(tile_of(at, |block| (painted.count(at, block) / 2).max(1))));
    let pen_screen = RefCell::new(Screen::new(world, 1.0).expect("screen"));
    pen_screen.borrow_mut().compose(engine, composite, &laid(&pages, &set), world, budget).expect("compose");
    let pen_shown = RefCell::new(Shown::default());
    let sheet = Sheet::new(engine, world, wgpu::TextureFormat::Rgba8Unorm).expect("sheet");
    sheet.laid(engine, composite, &[&screen], &rows, world, budget).expect("lay");
    let target = galaxy_screen(engine);
    let whole = [0, 0, SCREEN.0, SCREEN.1];
    let boxed = |[left, top, right, bottom]: [i32; 4]| {
        let [left, top, right, bottom] = [left, top, right, bottom].map(|edge| edge * 256);
        Outline::new([[left, top], [right, top], [right, bottom], [left, bottom]]).expect("a box")
    };
    let ground = boxed([0, 0, SCREEN.0 as i32, SCREEN.1 as i32]);
    let panel = boxed([256, 128, SCREEN.0 as i32 - 256, SCREEN.1 as i32 - 128]);
    let paint = Paint::Colour(PAPER);
    let scales = [
        (1.25, ResampleMode::Nearest),
        (0.8, ResampleMode::Bilinear),
        (0.63, ResampleMode::Bilinear),
        (0.4, ResampleMode::Blend),
        (0.25, ResampleMode::Blend),
    ];
    // Every scene once before anything is said: the device's clock comes up
    // over its first seconds of work (show_cost.rs has what it was).
    let tile = [1024, 1024, 1152, 1152];
    for said in [false, true] {
        let [laid_whole, laid_a_tile] = timed([
            &mut || sheet.laid(engine, composite, &[&screen], &rows, world, budget).expect("lay"),
            &mut || sheet.laid(engine, composite, &[&screen], &rows, tile, budget).expect("lay"),
        ]);
        if said {
            println!("drawn cost: the sheet laid whole {laid_whole:6.2} ms · over a tile {laid_a_tile:6.2} ms");
        }
        for (zoom, mode) in scales {
            let camera = Camera { inverse: [1.0 / zoom, 0.0, 0.0, 0.0, 1.0 / zoom, 0.0], mode };
            let walk = [
                ShowStep::Quad { paint, outline: ground },
                ShowStep::Screen { screen: 0, camera, opacity: WHOLE },
            ];
            let draw = [
                DrawStep::Quad { paint, outline: ground },
                DrawStep::Sheet { sheet: 0, camera, floor: 1.0, opacity: WHOLE },
            ];
            let walk_ol = [
                walk[0],
                walk[1],
                ShowStep::Open,
                ShowStep::Screen { screen: 1, camera, opacity: WHOLE },
                ShowStep::Within { outline: panel },
                ShowStep::Close { opacity: WHOLE / 2 },
            ];
            let draw_ol = [
                draw[0],
                draw[1],
                DrawStep::Open,
                DrawStep::Sheet { sheet: 1, camera, floor: 1.0, opacity: WHOLE },
                DrawStep::Within { outline: panel },
                DrawStep::Close { opacity: WHOLE / 2 },
            ];
            let [walked, drawn, walked_ol, drawn_ol] = timed([
                &mut || {
                    show_screens(&[&screen], &walk, engine, composite, &target, whole, budget).expect("show");
                },
                &mut || composite.drawn.draw(engine, &[&sheet], &draw, &target, whole).expect("draw"),
                &mut || {
                    let screens = [&screen, &screen];
                    show_screens(&screens, &walk_ol, engine, composite, &target, whole, budget).expect("show");
                },
                &mut || composite.drawn.draw(engine, &[&sheet, &sheet], &draw_ol, &target, whole).expect("draw"),
            ]);
            let on_screen = |edge: i32, round: fn(f64) -> f64| (round(f64::from(edge) * zoom) as u32).min(SCREEN.0);
            let pen = [
                on_screen(tile[0], f64::floor).saturating_sub(2),
                on_screen(tile[1], f64::floor).saturating_sub(2),
                on_screen(tile[2], f64::ceil) + 2,
                on_screen(tile[3], f64::ceil) + 2,
            ];
            // A pen's compose: the tile made again of one plan and the other
            // by turns, the screen and the sheet each showing it after.
            let turn = Cell::new(0);
            let pen_show = |shown: Option<&mut Shown>| {
                turn.set(turn.get() + 1);
                let mut screen = pen_screen.borrow_mut();
                let plan = if turn.get() % 2 == 0 { laid(&pages, &set) } else { laid(&other_pages, &other_set) };
                screen.compose(engine, composite, &plan, tile, budget).expect("compose");
                match shown {
                    Some(shown) => shown.show(engine, composite, &[&screen], &walk, &target, &pen.into(), budget),
                    None => show_screens(&[&screen], &walk, engine, composite, &target, pen, budget).map(drop),
                }
                .expect("show");
            };
            let [pen_walked, pen_drawn] = timed([&mut || pen_show(None), &mut || {
                pen_show(Some(&mut pen_shown.borrow_mut()));
            }]);
            if said {
                println!(
                    "drawn cost: × {zoom:<4} {mode:<9?} walk {walked:6.2} · drawn {drawn:6.2} ms | \
                     O.L walk {walked_ol:6.2} · drawn {drawn_ol:6.2} ms | \
                     pen walk {pen_walked:6.2} · laid and drawn {pen_drawn:6.2} ms"
                );
            }
        }
    }
}

#[test]
#[ignore = "a measurement: by name, in release, with --ignored --nocapture"]
fn what_a_render_pass_costs_on_its_own() {
    let Rig { engine, .. } = rig();
    let target = galaxy_screen(engine);
    let view = target.create_view(&wgpu::TextureViewDescriptor::default());
    let pass = |load: wgpu::LoadOp<wgpu::Color>| {
        let mut encoder = engine.device().create_command_encoder(&wgpu::CommandEncoderDescriptor::default());
        drop(encoder.begin_render_pass(&wgpu::RenderPassDescriptor {
            color_attachments: &[Some(wgpu::RenderPassColorAttachment {
                view: &view,
                resolve_target: None,
                depth_slice: None,
                ops: wgpu::Operations { load, store: wgpu::StoreOp::Store },
            })],
            ..Default::default()
        }));
        engine.queue.submit([encoder.finish()]);
    };
    let [empty, loaded, cleared] = timed([
        &mut || {
            let encoder = engine.device().create_command_encoder(&wgpu::CommandEncoderDescriptor::default());
            engine.queue.submit([encoder.finish()]);
        },
        &mut || pass(wgpu::LoadOp::Load),
        &mut || pass(wgpu::LoadOp::Clear(wgpu::Color::TRANSPARENT)),
    ]);
    println!("drawn cost: a submit of nothing {empty:6.2} · a pass loaded {loaded:6.2} · cleared {cleared:6.2} ms");
}

/// The rounds [`what_a_played_frame_holds_the_engine_s_thread_for`] says
/// the middle of, after as many it says nothing of.
const ROUNDS: usize = 15;

fn millis(took: Duration) -> f64 {
    took.as_secs_f64() * 1e3
}

/// What a frame of playback holds the engine's thread for (card
/// playback-over-green-frames-is-slow-on-the-tab — 🔬the Galaxy Tab on
/// build 1110, 12-14: a frame's show 32.8–33.5 ms of the engine's thread
/// and 17.7–20.1 of the GPU, 18.5 frames a second): two screens of the
/// canvas, no tile of one the other's — a frame and the next —, shown by
/// turns through one view's sheets at × 1 nearest over the 3090 × 2041 the
/// Galaxy Tab drew, as a cut played over green frames shows them, and by
/// the walk's show to set beside it. Each says how long the call held its
/// thread and how long till the GPU was through as well; then the parts
/// of the show by its sheets, each on its own: the sheet laid whole —
/// encoded, then submitted, then through on the GPU —, the sheet drawn —
/// the same —, and the frame's tiles held and let go of. Last, frames shown
/// back to back with no wait between, as a played cut hands them over: how
/// long each held its thread while the GPU was still at the ones before —
/// and so again where the two frames' worlds are not one (the app's frame
/// holds the page and every row's content, `StackedFrame.extent`): one a
/// tile wider than the other —, again with the engine timed, as the
/// debug window times it while it is open (`gpu_engine_timed`), and last
/// with the frames folded, as a rest folds green frames: how many of their
/// tiles lie off their slots, over how many pages against those a pass
/// binds —, and each frame's GPU through asked for as the app's screen asks
/// it before it puts the frame up (`Engine::done_then`): the thread for
/// polls in the driver, waiting, while the next frame is shown.
#[test]
#[ignore = "a measurement: by name, in release, with --ignored --nocapture"]
fn what_a_played_frame_holds_the_engine_s_thread_for() {
    let Rig { engine, composite } = rig();
    // As the app's is before it shows anything (picture_cost.rs).
    composite.paced(engine).expect("the pace");
    let budget = composite.widest();
    let info = engine.adapter.get_info();
    println!("played cost: {} ({:?})", info.name, info.backend);
    let painted = KINDS.iter().find(|kind| kind.name == "painted").expect("the painted kind");
    let world = [0, 0, (CANVAS_TILES.0 * 128) as i32, (CANVAS_TILES.1 * 128) as i32];
    let frame = |shift: u32, world: [i32; 4]| {
        let count = |at, block| (painted.count(at, block) >> shift).max(1);
        let (pages, set) = row_over(CANVAS_TILES, |at| Some(tile_of(at, |block| count(at, block))));
        let mut screen = Screen::new(world, 1.0).expect("screen");
        screen.compose(engine, composite, &laid(&pages, &set), world, budget).expect("compose");
        screen
    };
    let frames = [frame(0, world), frame(1, world)];
    let wider = [world[0], world[1], world[2] + 128, world[3]];
    let worlds_apart = [frame(0, world), frame(1, wider)];
    let target = galaxy_screen(engine);
    let rect = [0, 0, 3090, 2041];
    let [right, bottom] = [rect[2], rect[3]].map(|edge| edge as i32 * 256);
    let ground = Outline::new([[0, 0], [right, 0], [right, bottom], [0, bottom]]).expect("a box");
    let paint = Paint::Colour(PAPER);
    let camera = Camera { inverse: [1.0, 0.0, 0.0, 0.0, 1.0, 0.0], mode: ResampleMode::Nearest };
    let steps = [
        ShowStep::Quad { paint, outline: ground },
        ShowStep::Screen { screen: 0, camera, opacity: WHOLE },
    ];
    let draw = [
        DrawStep::Quad { paint, outline: ground },
        DrawStep::Sheet { sheet: 0, camera, floor: 1.0, opacity: WHOLE },
    ];
    let rows = [SheetRow { screen: 0, opacity: WHOLE }];
    let sheet = Sheet::new(engine, world, wgpu::TextureFormat::Rgba8Unorm).expect("sheet");
    let mut shown = Shown::default();
    // Held, then through: the call back, then the GPU done too.
    let timed_through = |show: &mut dyn FnMut()| {
        let started = Instant::now();
        show();
        let held = started.elapsed();
        engine.wait().expect("wait for the GPU");
        [millis(held), millis(started.elapsed())]
    };
    // A part encoded, then submitted, on the engine's thread — then the
    // GPU through.
    let parted = |encode: &dyn Fn(&mut Encoding) -> Option<()>| {
        let started = Instant::now();
        let [encoded, submitted] = engine
            .on_thread(|| {
                let mut encoding = Encoding::new(engine);
                let started = Instant::now();
                encode(&mut encoding)?;
                let encoded = started.elapsed();
                encoding.submit();
                Some([encoded, started.elapsed() - encoded])
            })
            .expect("a part");
        engine.wait().expect("wait for the GPU");
        [millis(encoded), millis(submitted), millis(started.elapsed())]
    };
    let held_and_let_go = |screen: &Screen| {
        engine
            .on_thread(|| {
                let (pictures, set) = screen.canvas()?.held();
                let places: Vec<TileAt> = set.tiles.iter().flatten().copied().collect();
                let started = Instant::now();
                pictures.hold(engine, &places)?;
                pictures.release(places.iter().copied(), std::iter::empty());
                Some(millis(started.elapsed()))
            })
            .expect("held")
    };
    let mut said: Vec<[f64; 11]> = Vec::new();
    for round in 0..2 * ROUNDS {
        let screen = &frames[round % 2];
        let [by_sheets, through_sheets] = timed_through(&mut || {
            shown.show(engine, composite, &[screen], &steps, &target, &rect.into(), budget).expect("show");
        });
        let [walked, through_walk] = timed_through(&mut || {
            show_screens(&[screen], &steps, engine, composite, &target, rect, budget).expect("show");
        });
        let [lay_encoded, lay_submitted, lay_through] =
            parted(&|encoding| sheet.lay(encoding, engine, composite, &[screen], &rows, world, budget));
        let [draw_encoded, draw_submitted, draw_through] =
            parted(&|encoding| composite.drawn.draw_on(encoding, engine, &[&sheet], &draw, &target, &rect.into()));
        let holds = held_and_let_go(screen);
        if round >= ROUNDS {
            said.push([
                by_sheets,
                through_sheets,
                walked,
                through_walk,
                lay_encoded,
                lay_submitted,
                lay_through,
                draw_encoded,
                draw_submitted,
                draw_through,
                holds,
            ]);
        }
    }
    // Shown back to back: how long each held its thread, the middle and
    // the most, and the GPU's through for each, all of them shown.
    let mut back_to_back = |frames: &[Screen; 2], told: bool| {
        let mut held: Vec<f64> = Vec::new();
        let all_shown = Instant::now();
        for round in 0..4 * ROUNDS {
            let started = Instant::now();
            let screen = &frames[round % 2];
            shown.show(engine, composite, &[screen], &steps, &target, &rect.into(), budget).expect("show");
            held.push(millis(started.elapsed()));
            if told {
                engine.done_then(|_| ());
            }
        }
        engine.wait().expect("wait for the GPU");
        let a_frame = millis(all_shown.elapsed()) / held.len() as f64;
        held.sort_by(f64::total_cmp);
        [held[held.len() / 2], held[held.len() - 1], a_frame]
    };
    let [held_middle, held_most, a_frame] = back_to_back(&frames, false);
    let [told_middle, told_most, told_frame] = back_to_back(&frames, true);
    let [apart_middle, apart_most, apart_frame] = back_to_back(&worlds_apart, false);
    // SAFETY: the rig's engine lives as long as the tests.
    unsafe { gpu_engine_timed(*engine, true) };
    let [timed_middle, timed_most, timed_frame] = back_to_back(&frames, false);
    // SAFETY: as above.
    unsafe { gpu_engine_timed(*engine, false) };
    let (pictures, _) = frames[0].canvas().expect("a frame").held();
    let names: Vec<TileAt> = frames
        .iter()
        .flat_map(|frame| frame.canvas().expect("a frame").held().1.tiles.iter().flatten().copied())
        .collect();
    let pages = || names.iter().map(|&at| pictures.lies(at).page).collect::<BTreeSet<u16>>().len();
    let laid_on = pages();
    rested_on(engine, pictures);
    let (folded, folded_on) = (moved(pictures, &names), pages());
    let [folded_middle, folded_most, folded_frame] = back_to_back(&frames, false);
    let middle: [f64; 11] = std::array::from_fn(|at| {
        let mut times: Vec<f64> = said.iter().map(|each| each[at]).collect();
        times.sort_by(f64::total_cmp);
        times[times.len() / 2]
    });
    let [
        by_sheets,
        through_sheets,
        walked,
        through_walk,
        lay_encoded,
        lay_submitted,
        lay_through,
        draw_encoded,
        draw_submitted,
        draw_through,
        holds,
    ] = middle;
    println!(
        "played cost: by its sheets — held {by_sheets:6.2} · through {through_sheets:6.2} ms | \
         the walk's show — held {walked:6.2} · through {through_walk:6.2} ms"
    );
    println!(
        "played cost: the sheet laid whole — encoded {lay_encoded:6.2} · submitted {lay_submitted:6.2} · \
         through {lay_through:6.2} ms | drawn — encoded {draw_encoded:6.2} · submitted {draw_submitted:6.2} · \
         through {draw_through:6.2} ms | its tiles held and let go {holds:6.2} ms"
    );
    println!(
        "played cost: back to back — held {held_middle:6.2} · at most {held_most:6.2} ms · \
         a frame through {a_frame:6.2} ms | worlds apart — held {apart_middle:6.2} · \
         at most {apart_most:6.2} ms · a frame through {apart_frame:6.2} ms"
    );
    println!(
        "played cost: back to back, each told through — held {told_middle:6.2} · at most {told_most:6.2} ms · \
         a frame through {told_frame:6.2} ms"
    );
    println!(
        "played cost: back to back, timed — held {timed_middle:6.2} · at most {timed_most:6.2} ms · \
         a frame through {timed_frame:6.2} ms"
    );
    println!(
        "played cost: folded — {folded} of the two frames' {} tiles off their slots, on {laid_on} → \
         {folded_on} pages, a pass binding {} | back to back — held {folded_middle:6.2} · \
         at most {folded_most:6.2} ms · a frame through {folded_frame:6.2} ms",
        names.len(),
        budget.pages,
    );
}
