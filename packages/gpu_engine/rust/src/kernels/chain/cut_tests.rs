//! A chain's passes cut into submits by the device's pace (`effects::blur`'s
//! `submits`) on a real GPU: what they put in one, to the byte — and what a
//! pixel of each costs a device.

use std::sync::Arc;

use super::noise_tests::noise;
use super::part_tests::{PAPER, RECT, chains, gaussian, moved, tiles_on};
use super::placed_tests::smaller;
use super::rows_tests::crossed;
use super::tests::lens;
use super::tiled_tests::covering;
use super::warped_tests::turned_over;
use super::{Against, Chain, Chained, Colour, MapTiles, Op, Stored};
use crate::device::{Engine, Sent};
use crate::kernels::composite::tests::{contrast, texel};
use crate::kernels::composite::{Composite, Lent, TILE_BYTES};
use crate::kernels::effects::blur::boxed::BoxWay;
use crate::kernels::effects::blur::extreme::ExtremeWay;
use crate::kernels::effects::blur::gaussian::Way;
use crate::kernels::effects::blur::line::LinePass;
use crate::kernels::effects::blur::median::Median;
use crate::kernels::effects::blur::told::Told;
use crate::kernels::effects::blur::ways::Blur;
use crate::kernels::effects::blur::{Edge, SUBMIT_BUDGET, TileRect};
use crate::kernels::effects::matrix_words;
use crate::kernels::plugin::{Pace, seconds_of};
use crate::testing::{an_engine_of_its_own, read_buffer};

/// A device of the test's own, and what a chain runs by on it.
struct Rig {
    engine: Engine,
    composite: Composite,
    chain: Chain,
}

fn rig() -> Rig {
    let engine = an_engine_of_its_own();
    let (composite, chain) = (Composite::new(&engine).expect("its executor"), Chain::new(&engine));
    Rig { engine, composite, chain }
}

impl Rig {
    /// What `ops` put of `handed` over `rect`.
    fn run(&self, ops: &[Op], handed: Lent, rect: TileRect) -> Lent {
        let stored = Stored { pages: &[], sets: &[] };
        let out = self.chain.run(&self.engine, &self.composite, stored, Some(handed), (rect, rect), ops);
        out.expect("the chain")
    }

    /// How many submits it was handed, ever.
    fn submitted(&self) -> u64 {
        self.engine.queue.submits.kept_now().last().map_or(0, |submit| submit.number)
    }

    /// How many submits `ops` go in over `handed`, and what they put —
    /// as a body no hand waits for ([`Engine::posted_behind`]).
    fn ran_behind(self: &Arc<Self>, ops: Vec<Op<'static>>, handed: Lent, rect: TileRect) -> (u64, Lent) {
        let (tell, told) = std::sync::mpsc::channel();
        let (says, said) = std::sync::mpsc::channel();
        let (rig, handed) = (self.clone(), Sent(handed));
        let body = move |_: &Engine| {
            let before = rig.submitted();
            let out = rig.run(&ops, handed.taken(), rect);
            says.send(Sent((rig.submitted() - before, out))).ok()
        };
        self.engine.posted_behind(body, move |went| tell.send(went.map(drop)).expect("heard"));
        assert_eq!(told.recv().expect("told"), Ok(()));
        said.recv().expect("ran").taken()
    }
}

/// What is handed blurred as far as `row` is bright, by a Gaussian of 11
/// pixels at the most: halved three times on its way.
fn blurred_by(row: &Lent) -> Op<'_> {
    let [left, top, right, bottom] = PAPER.map(|side| side as u32);
    let told = Told::named(3, &[left, top, right, bottom, 11 << 16, 0, 87]).expect("a law");
    Op::Told { told, row: Some(MapTiles::Laid(row)) }
}

/// What the op before it made, mixed with what that was handed by `row`.
fn mixed_by(row: &Lent) -> Op<'_> {
    Op::Mix { mix: 30000, against: Against::Back(1), by: Some(MapTiles::Laid(row)) }
}

/// An op told by a row's tiles.
type ByARow = for<'a> fn(&'a Lent) -> Op<'a>;

/// A device so slow that a submit holds a few workgroups of a pass — fewer
/// than lie side by side across [`RECT`], so a row of them is cut too —
/// puts what one that runs each pass in a submit does: each kernel is told
/// where in its pass a submit begins.
#[test]
fn a_chain_cut_into_submits_puts_what_it_puts_in_one() {
    let (slow, quick) = (rig(), rig());
    let (few, a_group) = (12.0, 64.0 * 5000.0);
    let budget = SUBMIT_BUDGET.as_secs_f64();
    slow.engine.plugin_pace.set(Pace::new(0.0, budget / (few * a_group))).expect("none known before");
    let decal = || gaussian((2.5, 7), PAPER, Edge::Nothing, PAPER);
    let mixed = vec![decal(), Op::Mix { mix: 30000, against: Against::Back(1), by: None }];
    let ran = |rig: &Rig, last: Option<ByARow>, ops: &[Op]| {
        let row = Lent::alone(tiles_on(&rig.engine, RECT, |x, y| texel(9, x, y)));
        let ops: Vec<Op> = ops.iter().cloned().chain(last.map(|last| last(&row))).collect();
        let handed = Lent::alone(tiles_on(&rig.engine, RECT, |x, y| texel(7, x, y)));
        let before = rig.submitted();
        let out = rig.run(&ops, handed, RECT);
        (rig.submitted() - before, read_buffer(&rig.engine, out.buffer()))
    };
    let more = [
        ("a mix".into(), mixed, None),
        ("a mix by a picture".into(), vec![decal()], Some(mixed_by as ByARow)),
        ("a compound blur".into(), vec![], Some(blurred_by as ByARow)),
    ];
    // By one edge each: where a pass begins has nothing to do with it.
    let chains = chains().into_iter().filter(|(name, _)| !["Repeat", "Reflect"].iter().any(|edge| name.ends_with(edge)));
    for (name, ops, last) in chains.map(|(name, ops)| (name, ops, None)).chain(more) {
        let ((many, cut), (few, whole)) = (ran(&slow, last, &ops), ran(&quick, last, &ops));
        // A median by counts lays, makes each channel and puts in submits
        // of their own, whatever the device's pace.
        let counts = ops.iter().filter(|op| matches!(op, Op::Median(median) if median.reach > 8)).count() as u64;
        assert!(many > 60 && few <= ops.len() as u64 + 1 + 13 * counts, "⛔premise: {name}: {many} submits, and {few}");
        let put = (RECT.tiles() * TILE_BYTES) as usize;
        assert!(cut[..put] == whole[..put], "{name}: {many} submits");
    }
}

/// A law that reads more to put a pixel goes in more submits: the mean of
/// up to 256 places, a wall of 64 pixels, a threshold's one — and the rows a
/// picture is laid by, whole and halved thrice, on either side of them.
#[test]
fn a_law_that_reads_more_goes_in_more_submits() {
    let slow = rig();
    let budget = SUBMIT_BUDGET.as_secs_f64();
    slow.engine.plugin_pace.set(Pace::new(0.0, budget / (20.0 * 64.0 * 5000.0))).expect("none known before");
    let submits = |law: Colour| {
        let handed = Lent::alone(tiles_on(&slow.engine, RECT, |x, y| texel(7, x, y)));
        let before = slow.submitted();
        drop(slow.run(&[Op::Colour(law)], handed, RECT));
        slow.submitted() - before
    };
    let grain = noise(0, 20000, 1);
    let many = [crossed(0), grain, covering(20.0), smaller(7.0), crossed(3)].map(submits);
    assert!(many.is_sorted_by(|less, more| less < more), "{many:?}");
}

/// A blur of a whole canvas goes to the slowest tablet met in one submit,
/// near or far: cut in parts that each took it some ten milliseconds, its
/// GPU's clock stayed low and the blur took twice as long
/// ([`SUBMIT_BUDGET`] has the measurements). By the pace the Galaxy Tab S9
/// Ultra measured of itself (검증/메인PC 2026-12-25).
#[test]
fn a_blur_of_a_canvas_goes_to_the_tablet_in_one_submit() {
    let rig = rig();
    rig.engine.plugin_pace.set(Pace::new(4.07e-8, 5.07e-12)).expect("none known before");
    let (rect, picture) = (TileRect { x0: -4, y0: -4, columns: 27, rows: 21 }, [0, 0, 2340, 1654]);
    let clear = vec![0; (rect.tiles() * TILE_BYTES) as usize];
    let source = Lent::alone(rig.engine.filled("a canvas", &clear, wgpu::BufferUsages::STORAGE));
    let [near, middling, far] = [30, 100, 500].map(|reach: i32| {
        let way = Way { sigma: f64::from(reach) / 3.0, reach: reach as u32 };
        let puts = [-reach, -reach, 2340 + reach, 1654 + reach];
        Op::Gaussian(Blur { across: way, down: way, picture, edge: Edge::Nothing, puts })
    });
    let boxed = BoxWay { radius: 20 * 64, times: 1 };
    let puts = [-20, -20, 2360, 1674];
    let boxed = Op::Boxes(Blur { across: boxed, down: boxed, picture, edge: Edge::Nothing, puts });
    for (name, op) in [("30", near), ("100", middling), ("500", far), ("a box", boxed), ("a move", Op::Colour(moved()))] {
        let handed = source.clone();
        let before = rig.submitted();
        drop(rig.run(&[op], handed, rect));
        assert_eq!(rig.submitted() - before, 1, "{name}");
    }
}

/// One no hand waits for goes in pieces, so what a hand asks for goes between
/// them (`device::behind`) — the farther it reaches, the more —, and puts what
/// one in turn does.
#[test]
fn a_blur_no_hand_waits_for_goes_to_the_tablet_in_pieces() {
    let rig = Arc::new(rig());
    rig.engine.plugin_pace.set(Pace::new(4.07e-8, 5.07e-12)).expect("none known before");
    let rect = TileRect { x0: 0, y0: 0, columns: 15, rows: 9 };
    let (picture, edge) = (rect.pixels(), Edge::Nothing);
    let source = Lent::alone(tiles_on(&rig.engine, rect, |x, y| texel(93, x, y)));
    let [near, far] = [30u32, 500].map(|reach| {
        let way = Way { sigma: f64::from(reach) / 3.0, reach };
        let blur = || Op::Gaussian(Blur { across: way, down: way, picture, edge, puts: picture });
        let before = rig.submitted();
        let whole = rig.run(&[blur()], source.clone(), rect);
        assert_eq!(rig.submitted() - before, 1, "in turn");
        let (pieces, out) = rig.ran_behind(vec![blur()], source.clone(), rect);
        let put = (rect.tiles() * TILE_BYTES) as usize;
        let [whole, cut] = [&whole, &out].map(|lent| read_buffer(&rig.engine, lent.buffer()));
        assert!(cut[..put] == whole[..put], "{reach}: {pieces} pieces");
        pieces
    });
    assert!((2..far).contains(&near), "{near} and {far} pieces");
}

/// What a chain is said to hold at once as it runs ([`Chained::holds`]) is no
/// less than what its buffers take, the tiles it was handed among them — but
/// for a twentieth: a plane between two passes takes in what the second
/// reads past what it puts. What an output is cut into runs by, and the
/// device asked for its bytes (composite/parts.rs).
#[test]
fn a_chain_holds_no_more_than_it_is_said_to() {
    let rig = rig();
    let mut said = Vec::new();
    let lens = Op::Lens { picture: PAPER, lens: lens(), map: None };
    let median = Median { paper: PAPER, reach: 140, with_alpha: false };
    let row = Lent::alone(tiles_on(&rig.engine, RECT, |x, y| texel(9, x, y)));
    let more = [
        ("one median after another".into(), vec![Op::Median(median), Op::Median(median)]),
        ("a compound blur".into(), vec![blurred_by(&row)]),
        ("a lens".into(), vec![lens]),
    ];
    for (name, ops) in chains().into_iter().chain(more) {
        let holds = Chained { ops: ops.clone(), rect: RECT, held: None }.holds();
        rig.engine.spares.let_go();
        rig.engine.wait().expect("idle");
        let handed = Lent::alone(tiles_on(&rig.engine, RECT, |x, y| texel(7, x, y)));
        drop(rig.run(&ops, handed, RECT));
        let took = rig.engine.spares.bytes() + RECT.tiles() * TILE_BYTES;
        assert!(took * 20 <= holds * TILE_BYTES * 21, "{name}: {took} bytes, said to hold {holds} tiles");
        said.push(holds / RECT.tiles());
    }
    let each = [4, 6, 7, 4, 6, 6, 6, 9, 2, 74, 5, 7, 7, 7, 5, 7, 7, 7, 7, 7, 8, 9, 6, 6];
    assert_eq!(said[..24], each, "for each tile, by chain");
    assert_eq!(said.last(), Some(&10), "a lens");
    let one = Chained { ops: vec![Op::Colour(Colour::Matrix([0; 20]))], rect: RECT, held: None };
    assert_eq!(one.holds(), 2 * RECT.tiles(), "what it takes, and what it puts");
    let of = |medians: usize| Chained { ops: vec![Op::Median(median); medians], rect: RECT, held: None }.holds();
    assert!(of(2) < of(1) + median.holds(RECT), "one median's own at once, and not both's");
}

/// 🔬What a pixel of each pass costs this device, in its pace's charges
/// (`effects::blur`'s `Spends`, each kind's own numbers no less): each over
/// 2048 pixels square, the quickest of five — run by hand:
/// `cargo test --release -p gpu_engine --lib -- --ignored --nocapture
/// what_a_pixel_of_a_pass_charges`.
#[test]
#[ignore = "measures the device: run by hand"]
fn what_a_pixel_of_a_pass_charges() {
    let rig = rig();
    let pace = Pace::of(&rig.engine).expect("the pace");
    let rect = TileRect { x0: 0, y0: 0, columns: 16, rows: 16 };
    let (picture, edge) = (rect.pixels(), Edge::Nothing);
    let source = Lent::alone(tiles_on(&rig.engine, rect, |x, y| texel(93, x, y)));
    let gaussian = |reach: u32| {
        let way = Way { sigma: f64::from(reach) / 3.0 + 0.1, reach };
        Op::Gaussian(Blur { across: way, down: way, picture, edge, puts: picture })
    };
    let boxed = |radius| {
        let way = BoxWay { radius, times: 1 };
        Op::Boxes(Blur { across: way, down: way, picture, edge, puts: picture })
    };
    let extreme = |reach| {
        let way = ExtremeWay { reach, what: 30 };
        Op::Extremes(Blur { across: way, down: way, picture, edge, puts: picture })
    };
    let line = |taps, step| Op::Line { plate: picture, edge, passes: vec![LinePass::along(step, taps)] };
    let ops = [
        ("a matrix", 1.0, Op::Colour(Colour::Matrix(matrix_words(&contrast()).expect("a matrix")))),
        ("a picture as large", 1.0, Op::Colour(smaller(1.0))),
        ("a picture a seventh as large", 1.0, Op::Colour(smaller(7.0))),
        ("a picture bent", 1.0, Op::Colour(turned_over(picture, 1.0))),
        ("a picture bent, a seventh as large", 1.0, Op::Colour(turned_over(picture, 1.0 / 7.0))),
        ("a wall of whole pixels", 1.0, Op::Colour(covering(1.0))),
        ("a wall of 20 pixels each", 1.0, Op::Colour(covering(20.0))),
        ("a picture by its rows", 1.0, Op::Colour(crossed(0))),
        ("by its rows, halved thrice", 1.0, Op::Colour(crossed(3))),
        ("a move", 1.0, Op::Colour(moved())),
        ("a Gaussian of 5", 2.0, gaussian(2)),
        ("a Gaussian of 61", 2.0, gaussian(30)),
        ("a Gaussian of 99", 2.0, gaussian(49)),
        ("a Gaussian of 15 and 57", 4.0, gaussian(120)),
        ("a Gaussian of 63 and 59", 4.0, gaussian(500)),
        ("a Gaussian of 255 and 59", 4.0, gaussian(2000)),
        ("a Gaussian of 2047 and 33", 4.0, gaussian(12800)),
        ("a box of 5", 2.0, boxed(2 * 64)),
        ("a box of 21", 2.0, boxed(10 * 64)),
        ("a box of 201", 2.0, boxed(100 * 64)),
        ("a box of 1001", 2.0, boxed(500 * 64)),
        ("the most of 3", 2.0, extreme(1)),
        ("the most of 17", 2.0, extreme(8)),
        ("the most of 201", 6.0, extreme(100)),
        ("the most of 2001", 6.0, extreme(1000)),
        ("a line of 8", 1.0, line(8, [1.5, 0.5])),
        ("a line of 32", 1.0, line(32, [60.0, 40.0])),
        ("a line of 32 down", 1.0, line(32, [0.0, 60.0])),
    ];
    for (name, passes, op) in ops {
        let run = || {
            let ran = || {
                drop(rig.run(std::slice::from_ref(&op), source.clone(), rect));
                rig.engine.wait()
            };
            rig.engine.on_thread(|| seconds_of(&rig.engine, ran)).expect("timed").1
        };
        let took = (0..5).map(|_| run()).fold(f64::MAX, f64::min);
        let a_pixel = took / passes / (2048.0 * 2048.0) / pace.pixel();
        println!("{name}: {:.2} ms, {a_pixel:.0} charges a pixel of a pass", took * 1e3);
    }
}
