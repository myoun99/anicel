//! A step of a stroke as the app hands it over: its pile, the compose of the
//! screen it is on and that screen's show, each a body behind the last, none
//! waited for.

use std::sync::{Arc, Mutex};

use super::screen::{Camera, Screen, ShowStep};
use super::shown::Shown;
use super::tests::row;
use super::{Composite, Outline, Paint, Plan, Step, TILE, TILE_BYTES, TileAt, TileSet, WHOLE};
use crate::device::{Encoding, Engine, Sent, storage_texture};
use crate::kernels::blend::mode::NORMAL;
use crate::kernels::dab::stroke::Stroke;
use crate::kernels::dab::tests::{radial, round, table};
use crate::kernels::shared::{ResampleMode, words_buffer};
use crate::testing::a_device_of_its_own;

const SIDE: i32 = 2 * TILE as i32;
const EXTENT: [i32; 4] = [0, 0, SIDE, SIDE];

/// A canvas of two tiles a side, a row on it, and what a step goes through.
struct Scene {
    engine: Engine,
    composite: Composite,
    stroke: Mutex<Stroke>,
    screen: Mutex<Screen>,
    shown: Mutex<Shown>,
    pages: Vec<wgpu::Buffer>,
    sets: Vec<TileSet>,
    target: wgpu::Texture,
    up: wgpu::Texture,
}

impl Scene {
    fn new(engine: &Engine) -> Self {
        let words = vec![0xff20_4060; 4 * (TILE_BYTES / 4) as usize];
        let tiles = (0..4).map(|slot| Some(TileAt { page: 0, slot })).collect();
        let texture = || storage_texture(&engine.device(), SIDE as u32, SIDE as u32, wgpu::TextureFormat::Rgba8Unorm);
        Self {
            engine: engine.clone(),
            composite: Composite::new(engine).expect("a composite"),
            stroke: Mutex::new(Stroke::new(engine).expect("a stroke")),
            screen: Mutex::new(Screen::new(EXTENT, 1.0).expect("a screen")),
            shown: Mutex::default(),
            pages: vec![words_buffer(engine, "a row's page", &words, wgpu::BufferUsages::STORAGE)],
            sets: vec![TileSet { x0: 0, y0: 0, columns: 2, rows: 2, tiles }],
            target: texture(),
            up: texture(),
        }
    }

    /// Hands over the bodies of a step whose dab is at `x`.
    fn step(self: &Arc<Self>, x: f64) {
        self.posts(move |scene| {
            let ramp = table(&(0..200).map(|at| (5.5 - f64::from(at) / 16.0).clamp(0.0, 1.0)).collect::<Vec<_>>());
            let whole = table(&[1.0; 200]);
            let profile = radial(&ramp, &whole, 5.5, 4.5);
            scene.stroke.lock().expect("the stroke").pile(&scene.engine, &[round(&profile, [x, 40.0])], None, None)
        });
        self.posts(|scene| {
            let extent = Step::Solid { colour: 0xffff_ffff, rect: EXTENT };
            let steps = [extent, row(0, (0, 0), WHOLE, NORMAL)];
            let plan = Plan {
                pages: &scene.pages,
                sets: &scene.sets,
                keys: &[],
                matrices: &[],
                chains: &[],
                steps: &steps,
                mask: None,
                stamps: None,
                variant: 0,
            };
            let budget = scene.composite.widest();
            scene.screen.lock().expect("the screen").compose(&scene.engine, &scene.composite, &plan, EXTENT, budget)
        });
        self.posts(|scene| {
            let side = SIDE * 256;
            let ground = Outline::new([[0, 0], [side, 0], [side, side], [0, side]])?;
            let camera = Camera { inverse: [1.0, 0.0, 0.0, 0.0, 1.0, 0.0], mode: ResampleMode::Nearest };
            let steps = [
                ShowStep::Quad { paint: Paint::Colour(0xffff_ffff), outline: ground },
                ShowStep::Screen { screen: 0, camera, opacity: WHOLE },
            ];
            let (screen, budget) = (scene.screen.lock().expect("the screen"), scene.composite.widest());
            let rect = [0, 0, SIDE as u32, SIDE as u32];
            let mut shown = scene.shown.lock().expect("what is shown");
            shown.show(&scene.engine, &scene.composite, &[&screen], &steps, &scene.target, rect, budget)
        });
        // As the screen beneath the window takes it (platform/under.rs).
        self.posts(|scene| {
            let (from, onto) = (scene.target.as_image_copy(), scene.up.as_image_copy());
            Encoding::new(&scene.engine).encoder().copy_texture_to_texture(from, onto, scene.up.size());
            Some(())
        });
    }

    fn posts(self: &Arc<Self>, body: impl FnOnce(&Self) -> Option<()> + Send + 'static) {
        let its = Sent(self.clone());
        self.engine.posted(move || body(&its.taken()));
    }

    /// Its GPU done and every body heard to have worked.
    fn through(&self) {
        let (tell, told) = std::sync::mpsc::channel();
        self.engine.done_then(move |done| tell.send(done).expect("heard"));
        told.recv().expect("done").expect("each body worked");
    }
}

// 🚨A STEP GOES TO THE GPU IN ONE SUBMIT (card a-stroke-trails-three-times-
// tvpaints, 2026-12-24) — a submit and an encoder's finish are the engine's
// thread's whatever they hold, and a busy machine takes several times as
// long over each. ↩️The pile wrote its plan by the queue, which goes ahead of
// all a submit holds: it went in one of its own.
#[test]
fn a_stroke_s_step_goes_to_the_gpu_in_one_submit() {
    let turn = a_device_of_its_own();
    let engine = &turn.engine();
    let scene = Arc::new(Scene::new(engine));
    let submitted = || engine.queue.submits.kept_now().last().map_or(0, |submit| submit.number);
    // The first makes the pages, the canvas's tiles and its sheet.
    for x in [20.0, 24.0] {
        scene.step(x);
        scene.through();
    }
    scene.composite.settle();
    let before = submitted();
    // Behind a body that holds the thread till all are handed over.
    let (go, wait) = std::sync::mpsc::channel::<()>();
    engine.posted(move || wait.recv().ok());
    scene.step(28.0);
    go.send(()).expect("the hold waits");
    scene.through();
    assert_eq!(submitted() - before, 1);
}
