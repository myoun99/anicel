//! A step of a stroke as the app hands it over: its pile, the landing of the
//! tiles it reaches, the compose of the screen it is on and that screen's
//! show, each a body behind the last, none waited for.

use std::sync::{Arc, Mutex};

use super::screen::{Camera, Screen, ShowStep};
use super::shown::Shown;
use super::tests::row;
use super::{Composite, Outline, Paint, Plan, Step, TILE, TILE_BYTES, TileAt, TileSet, WHOLE};
use crate::device::{
    Encoding, Engine, Sent, WAIT_LIMIT, gpu_engine_done_within, gpu_engine_left_open, gpu_engine_unfinished, storage_texture,
};
use crate::kernels::blend::mode::NORMAL;
use crate::kernels::dab::landing::{Asked, Laid};
use crate::kernels::dab::stroke::Stroke;
use crate::kernels::dab::tests::{radial, round, table};
use crate::kernels::shared::{Encoded, PASSES, ResampleMode, pipeline, whole, words_buffer};
use crate::testing::{a_device_of_its_own, read_buffer};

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
    /// The tiles the last landing made.
    landed: Mutex<Option<wgpu::Buffer>>,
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
            landed: Mutex::default(),
        }
    }

    /// Hands over the bodies of a step whose dab is at `x`.
    fn step(self: &Arc<Self>, x: f64) {
        self.steps(x, || {});
    }

    /// [`Self::step`], `between` run behind each body handed over but the
    /// last.
    fn steps(self: &Arc<Self>, x: f64, between: impl Fn()) {
        self.posts(move |scene| {
            let ramp = table(&(0..200).map(|at| (5.5 - f64::from(at) / 16.0).clamp(0.0, 1.0)).collect::<Vec<_>>());
            let whole = table(&[1.0; 200]);
            let profile = radial(&ramp, &whole, 5.5, 4.5);
            scene.stroke.lock().expect("the stroke").pile(&scene.engine, &[round(&profile, [x, 40.0])], None, None)
        });
        between();
        self.posts(|scene| {
            let asked = [Asked { column: 0, row: 0, under: Some(TileAt { page: 0, slot: 0 }) }];
            let laid = Laid { opacity: WHOLE, mode: NORMAL, mask: None };
            let mut encoding = Encoding::new(&scene.engine);
            let stroke = scene.stroke.lock().expect("the stroke");
            let made = stroke.made_on(&mut encoding, &scene.engine, (&scene.composite, &scene.pages), &asked, &laid)?;
            *scene.landed.lock().expect("what landed") = Some(made);
            Some(())
        });
        between();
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
        between();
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
        between();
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
        self.done().recv().expect("done").expect("each body worked");
    }

    /// Told once the GPU is through with what was handed over by now.
    fn done(&self) -> std::sync::mpsc::Receiver<Result<(), String>> {
        let (tell, told) = std::sync::mpsc::channel();
        self.engine.done_then(move |done| tell.send(done).expect("heard"));
        told
    }

    /// The submits made so far, once every body handed over has run.
    fn submitted(&self) -> u64 {
        self.engine.on_thread(|| self.engine.queue.submits.kept_now().last().map_or(0, |submit| submit.number))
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

// 🚨AND ALL IT COMPUTES IN ONE PASS (card the-line-stands-within-ten-ms-of-
// the-pen, 2026-12-29): the pile's, the landing's and the screen's went in one
// each, the words each reads between them (`kernels::shared::Held`) — and it
// shows what a step does whose bodies go one by one.
#[test]
fn a_stroke_s_step_computes_in_one_pass() {
    let turn = a_device_of_its_own();
    let engine = &turn.engine();
    let passes = || engine.on_thread(|| PASSES.get());
    let drawn = |together: bool| {
        let scene = Arc::new(Scene::new(engine));
        let mut went = Vec::new();
        for x in [20.0, 24.0, 28.0, 32.0] {
            let before = passes();
            engine.together(together);
            scene.steps(x, || {
                if !together {
                    engine.on_thread(|| ());
                }
            });
            engine.together(false);
            scene.through();
            went.push(passes() - before);
        }
        let landed = scene.landed.lock().expect("what landed").take().expect("landed");
        (went, engine.read_texture(&scene.up).expect("what is up"), read_buffer(engine, &landed))
    };
    let ((one, shown, landed), (apart, shown_apart, landed_apart)) = (drawn(true), drawn(false));
    assert!(apart[2..].iter().all(|&went| went >= 3), "LIVENESS: {apart:?}");
    assert_eq!(one[2..], [1, 1], "{one:?}");
    assert!((shown, &landed) == (shown_apart, &landed_apart));
    assert!(landed.chunks_exact(4).any(|pixel| pixel != &landed[..4]), "LIVENESS: something is drawn");
}

// The words of walks held in one pass lie on a buffer each, as many as are
// kept; past them a walk's go behind the ones before it.
#[test]
fn as_many_walks_words_go_ahead_of_a_pass_as_buffers_are_kept() {
    let turn = a_device_of_its_own();
    let engine = &turn.engine();
    let plans = super::WordPlans::default();
    let add = "@group(0) @binding(0) var<storage, read> words: array<u32>;
@group(0) @binding(1) var<storage, read_write> onto: array<u32>;
@compute @workgroup_size(1) fn add() { onto[0] = onto[0] * 10u + words[0]; }";
    let add = pipeline(engine, &[add], "add");
    let onto = words_buffer(engine, "onto", &[0], wgpu::BufferUsages::STORAGE | wgpu::BufferUsages::COPY_SRC);
    let before = PASSES.get();
    let mut encoding = Encoding::new(engine);
    for said in 1u32..7 {
        let words = plans.of_words(&mut encoding, &said.to_le_bytes());
        encoding.computes(&[Encoded { pipeline: &add, bound: whole(&[(0, &words), (1, &onto)]), groups: (1, 1, 1) }]);
    }
    drop(encoding);
    assert_eq!(read_buffer(engine, &onto), 123_456u32.to_le_bytes());
    assert_eq!((PASSES.get() - before, plans.bytes()), (2, 16), "four, then two");
    // Longer words take the place of the one kept longest.
    drop(plans.of_words(&mut Encoding::new(engine), &[0; 64]));
    assert_eq!(plans.bytes(), 12 + 64);
    plans.let_go();
    assert_eq!(plans.bytes(), 0);
}

// 🚨AND SO IT DOES WHERE THE ENGINE IS THROUGH WITH EACH BODY BEFORE THE NEXT
// IS HANDED OVER, its compose asking to be told when it is done (card
// the-line-stands-within-ten-ms-of-the-pen, 2026-12-25: three submits a step
// in the app, where the test above counts one). What is asked in the middle
// is told of the one submit, and what comes after goes as it did.
#[test]
fn a_step_said_to_be_one_goes_in_one_submit_however_late_its_bodies_come() {
    let turn = a_device_of_its_own();
    let engine = &turn.engine();
    let scene = Arc::new(Scene::new(engine));
    for x in [20.0, 24.0] {
        scene.step(x);
        scene.through();
    }
    scene.composite.settle();
    // The engine through with all that is handed over by now.
    let behind = || engine.on_thread(|| ());

    // Unsaid, each body goes by itself as its thread finds none behind it.
    let before = scene.submitted();
    scene.steps(26.0, behind);
    assert_eq!(scene.submitted() - before, 5, "LIVENESS: a body at a time");

    let before = scene.submitted();
    let asked = std::cell::RefCell::new(Vec::new());
    engine.together(true);
    scene.steps(28.0, || {
        behind();
        asked.borrow_mut().push(scene.done());
        behind();
    });
    assert_eq!(scene.submitted() - before, 0, "none goes before the last");
    for told in asked.borrow().iter() {
        assert!(told.try_recv().is_err(), "told before what it was asked of has gone");
    }
    engine.together(false);
    assert_eq!(scene.submitted() - before, 1);
    for told in asked.into_inner() {
        told.recv().expect("told").expect("each body worked");
    }

    // Through with it, a body goes as it did — and so does one said to be of
    // two steps once both are.
    let before = scene.submitted();
    scene.steps(30.0, behind);
    assert_eq!(scene.submitted() - before, 5);
    let before = scene.submitted();
    engine.together(true);
    engine.together(true);
    scene.steps(32.0, behind);
    engine.together(false);
    assert_eq!(scene.submitted() - before, 0, "one of the two is on");
    engine.together(false);
    assert_eq!(scene.submitted() - before, 1);
    scene.through();
}

/// `meanwhile` handed over, and run, while a body stands aside for a compile
/// — begun before it, and with its turn back behind it: on two of the
/// engine's threads.
fn while_a_body_stands_aside(engine: &Engine, meanwhile: impl FnOnce()) {
    let (aside, stood) = std::sync::mpsc::channel();
    let (compiled, compile_ends) = std::sync::mpsc::channel::<()>();
    std::thread::scope(|scope| {
        let stands = scope.spawn(move || {
            engine.on_thread(|| {
                engine.compiling(move |_| {
                    let _ = aside.send(());
                    let _ = compile_ends.recv_timeout(2 * WAIT_LIMIT);
                });
                Some(std::thread::current().id())
            })
        });
        stood.recv_timeout(WAIT_LIMIT).expect("the body stood aside for its compile");
        meanwhile();
        let mut beside = None;
        engine.on_thread(|| beside = Some(std::thread::current().id()));
        let _ = compiled.send(());
        assert_ne!(stands.join().expect("it had its turn back"), beside, "LIVENESS: on two threads");
    });
}

// 🚨★★★…WHICHEVER OF THE ENGINE'S THREADS HEARS THE TWO WORDS (card the-
// playhead-stands-still-in-a-fast-scrub-and-takes-the-ruler-no-more, 2026-12-26):
// a body that stands aside between them leaves its turn to another. ↩️Each
// thread counted for itself: the first had the beginning for good, and once it
// had its turn back nothing handed over after went to the GPU, nor was told.
#[test]
fn a_step_said_across_a_body_that_stands_aside_ends_where_it_is_said_to() {
    let turn = a_device_of_its_own();
    let engine = &turn.engine();
    let scene = Arc::new(Scene::new(engine));
    for x in [20.0, 24.0] {
        scene.step(x);
        scene.through();
    }
    scene.composite.settle();
    let behind = || engine.on_thread(|| ());
    let steps = |x| {
        let before = scene.submitted();
        scene.steps(x, behind);
        scene.submitted() - before
    };
    let told = || scene.done().recv_timeout(WAIT_LIMIT).is_ok();

    // Begun before it, ended while it stands aside.
    engine.together(true);
    while_a_body_stands_aside(engine, || engine.together(false));
    assert_eq!(steps(28.0), 5, "ended: a body at a time");
    assert!(told(), "what was asked behind them");

    // Begun while it stands aside, ended with its turn back.
    while_a_body_stands_aside(engine, || engine.together(true));
    assert_eq!(steps(32.0), 0, "begun: none goes before the end");
    engine.together(false);
    while_a_body_stands_aside(engine, || {
        assert_eq!(steps(36.0), 5, "ended, on the thread it began on too");
        assert!(told(), "what was asked behind them there");
    });
}

// 🗣️관제 2026-12-26: what stands unsubmitted says so itself — how long, and
// what keeps it.
#[test]
fn what_is_left_open_says_how_long_it_stands_and_what_keeps_it() {
    let turn = a_device_of_its_own();
    let engine = &turn.engine();
    let scene = Arc::new(Scene::new(engine));
    scene.step(20.0);
    scene.through();
    let told = || {
        let mut buffer = vec![0u8; 16384];
        // SAFETY: a live engine, and the buffer's room.
        let length = unsafe { gpu_engine_unfinished(std::ptr::from_ref(engine), buffer.as_mut_ptr(), buffer.len()) };
        let told = std::str::from_utf8(&buffer[..length]).expect("UTF-8");
        told.lines().next().unwrap_or_default().to_owned()
    };
    // SAFETY: the engine is live through the call.
    let stood = || unsafe { gpu_engine_left_open(std::ptr::from_ref(engine)) };
    assert_eq!(stood(), 0, "nothing is open");
    assert!(told().starts_with("submit #"), "{}", told());

    engine.together(true);
    scene.steps(24.0, || engine.on_thread(|| ()));
    let done = scene.done();
    engine.on_thread(|| ());
    std::thread::sleep(std::time::Duration::from_millis(5));
    assert!(stood() >= 5_000, "since the first of its bodies: {}", stood());
    let line = told();
    assert!(line.starts_with("left open +") && line.ends_with(" as-one=1 behind=0 asked=1"), "{line}");

    engine.together(false);
    done.recv().expect("told").expect("each body worked");
    assert_eq!(stood(), 0, "gone");
}

// 🚨AND IT GOES AS ITS LAST BODY IS THROUGH, whatever was handed over behind
// it by then: a cel made ahead, a fold — the pen does not wait for those.
#[test]
fn a_step_through_goes_ahead_of_what_is_handed_over_behind_it() {
    let turn = a_device_of_its_own();
    let engine = &turn.engine();
    let scene = Arc::new(Scene::new(engine));
    for x in [20.0, 24.0] {
        scene.step(x);
        scene.through();
    }
    scene.composite.settle();
    // A body that stands till it is let go, telling as it begins.
    let stands = || {
        let ((go, wait), (tell, begun)) = (std::sync::mpsc::channel::<()>(), std::sync::mpsc::channel::<()>());
        engine.posted(move || {
            let _ = tell.send(());
            wait.recv().ok()
        });
        (go, begun)
    };
    let before = scene.submitted();
    engine.together(true);
    scene.step(28.0);
    let (ahead, _) = stands();
    engine.together(false);
    let (behind, begun) = stands();
    ahead.send(()).expect("it stands ahead of the end");
    begun.recv().expect("begun behind the end");
    let now = engine.queue.submits.kept_now().last().map_or(0, |submit| submit.number);
    behind.send(()).expect("it stands behind the end");
    assert_eq!(now - before, 1);
    scene.through();
}

// 🚨WHO STANDS FOR A DONE IS TOLD OF WHAT IS THERE, said to go together or not:
// it hands over nothing while it stands, so nothing else would send it.
#[test]
fn a_done_stood_for_among_bodies_of_one_submit_sends_what_is_there() {
    let turn = a_device_of_its_own();
    let engine = &turn.engine();
    let scene = Arc::new(Scene::new(engine));
    scene.step(20.0);
    scene.through();
    engine.together(true);
    scene.step(24.0);
    let within = WAIT_LIMIT.as_micros() as u64;
    // SAFETY: the engine is live through the call.
    assert!(unsafe { gpu_engine_done_within(std::ptr::from_ref(engine), within) });
    engine.together(false);
    scene.through();
}
