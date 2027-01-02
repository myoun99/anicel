//! What stands still of a picture, laid once (still.rs), on a real GPU: a
//! picture made again step after step, as a drag makes it, is the one its
//! plan makes whole, whatever moves in it and whatever lies over that.

use super::{MOST, WORTH};
use crate::device::Engine;
use crate::kernels::blend::mode::{MULTIPLY, NORMAL, SCREEN};
use crate::kernels::composite::kept::Kept;
use crate::kernels::composite::kept::tests::{kept_bytes_on, rested_on};
use crate::kernels::composite::tests::{Rig, row, texel, with_map};
use crate::kernels::composite::{Plan, Step, TILE, TILE_BYTES, TILE_TEXELS, TileAt, TileSet, WHOLE};
use crate::kernels::effects::blur::TileRect;
use crate::kernels::pool::{Pictures, Pool, Stamps};
use crate::kernels::shared::{ResampleMap, ResampleMode, le_bytes};
use crate::testing::an_engine_of_its_own;

/// The page: 8 × 8 tiles.
const SIDE: i32 = 8;
const PAGE: [i32; 4] = [0, 0, SIDE * TILE as i32, SIDE * TILE as i32];
const PAPER: Step = Step::Solid { colour: 0xffff_ffff, rect: PAGE };
/// The rows stacked over the paper, and the stored tiles they are made of:
/// more than the page has places, and a prime, so that a row lays no two
/// places alike — those a picture keeps as one tile of it, wherever they lie.
const ROWS: usize = 10;
const STORED: usize = 67;

/// The rows of a page, every one over all of it: row k's tile at each place
/// one of the pool's, its own way round, so rows differ and one changes by
/// another seed.
struct Stack {
    pool: Pool,
    at: Vec<TileAt>,
    stamps: Stamps,
}

impl Stack {
    /// On `engine`: the shared one, or a test's own.
    fn on(engine: &Engine) -> Self {
        let side = TILE as i32;
        let tile = |seed: u32| {
            let words: Vec<u32> = (0..TILE_TEXELS as i32).map(|at| texel(seed, at % side, at / side)).collect();
            le_bytes(&words)
        };
        let tiles: Vec<Vec<u8>> = (1..=STORED as u32).map(tile).collect();
        let mut pool = Pool::new(engine, u64::MAX).expect("pool");
        let cel = pool.cel();
        let bytes: Vec<&[u8]> = tiles.iter().map(Vec::as_slice).collect();
        let at = pool.store(engine, cel, &bytes).expect("store");
        let stamps = pool.stamps();
        Self { pool, at, stamps }
    }

    /// The rows' tiles, row k seeded `seeds[k]`.
    fn sets(&self, seeds: &[usize]) -> Vec<TileSet> {
        let of = |seed: usize| TileSet {
            x0: 0,
            y0: 0,
            columns: SIDE as u32,
            rows: SIDE as u32,
            tiles: (0..(SIDE * SIDE) as usize).map(|at| Some(self.at[(at * (seed + 1) + seed) % STORED])).collect(),
        };
        seeds.iter().map(|&seed| of(seed)).collect()
    }

    fn plan<'a>(&'a self, sets: &'a [TileSet], steps: &'a [Step]) -> Plan<'a> {
        Plan {
            pages: self.pool.pages(),
            sets,
            keys: &[],
            matrices: &[],
            chains: &[],
            steps,
            mask: None,
            stamps: Some(&self.stamps),
            variant: 0,
        }
    }
}

fn plain() -> Vec<usize> {
    (0..ROWS).collect()
}

/// The paper and every row over it, whole and in normal.
fn rows() -> Vec<Step> {
    std::iter::once(PAPER).chain((0..ROWS).map(|set| row(set, (0, 0), WHOLE, NORMAL))).collect()
}

/// Row `set` as step `k` of a drag poses it: turned, sized and moved.
fn dragged(set: usize, k: i32, mode: u32) -> Step {
    let at = f64::from(k);
    let turned = [0.98, 0.05, 3.25 * at - 9.5, -0.05, 0.98, 2.0 * at + 4.75, 0.0, 0.0, 1.0];
    let side = SIDE as u32 * TILE;
    let map = ResampleMap::new(turned, 1.0, ResampleMode::Nearest, side, side).expect("a pose lands");
    with_map(set, map, 50000, mode)
}

/// How two pictures part: the pixels that do, and the most a channel does.
fn parts(got: &[u8], want: &[u8]) -> (usize, u8) {
    assert_eq!(got.len(), want.len(), "the bytes of the pictures");
    let apart = |(a, b): (&[u8], &[u8])| a.iter().zip(b).map(|(a, b)| a.abs_diff(*b)).max().unwrap_or(0);
    let pixels = got.chunks(4).zip(want.chunks(4)).map(apart);
    pixels.fold((0, 0), |(count, most), by| (count + usize::from(by > 0), most.max(by)))
}

/// A picture kept step after step, and the engine and composite it is.
struct Drag<'a> {
    stack: Stack,
    rig: &'a Rig,
    pictures: Pictures,
    kept: Option<Kept>,
}

impl<'a> Drag<'a> {
    fn on(rig: &'a Rig) -> Self {
        Self { stack: Stack::on(rig.engine), rig, pictures: Pictures::sized(128).expect("a pool"), kept: None }
    }

    /// `steps` made whole, told by nothing.
    fn whole(&self, seeds: &[usize], steps: &[Step]) -> Vec<u8> {
        let Rig { engine, composite } = self.rig;
        let sets = self.stack.sets(seeds);
        let plan = Plan { stamps: None, ..self.stack.plan(&sets, steps) };
        let pictures = Pictures::sized(128).expect("a pool");
        let kept = Kept::made_in(engine, composite, &plan, PAGE, None, &pictures, composite.widest()).expect("made");
        kept_bytes_on(engine, &kept)
    }

    /// The picture made again of `steps` over the tiles `stale` names — made
    /// first, where it was not yet — once every pass the last one asked for
    /// is made: how it parts from `steps` made whole, and the tiles laid by
    /// what stands still.
    fn step(&mut self, seeds: &[usize], steps: &[Step], stale: impl Fn((i32, i32)) -> bool) -> ((usize, u8), usize) {
        let Rig { engine, composite } = self.rig;
        composite.settle();
        let sets = self.stack.sets(seeds);
        let plan = self.stack.plan(&sets, steps);
        let budget = composite.widest();
        let before = self.kept.as_mut().map_or(0, |kept| kept.still().laid);
        match &mut self.kept {
            Some(kept) => kept.made_again(engine, composite, &plan, stale, budget).expect("made again"),
            None => {
                let made = Kept::made_in(engine, composite, &plan, PAGE, None, &self.pictures, budget);
                self.kept = Some(made.expect("made"));
            }
        }
        let want = self.whole(seeds, steps);
        let kept = self.kept.as_mut().expect("made above");
        (parts(&kept_bytes_on(engine, kept), &want), kept.still().laid - before)
    }

    fn still(&mut self) -> &mut super::Still {
        self.kept.as_mut().expect("a picture").still()
    }

    /// The tiles kept of what stands still.
    fn held(&mut self) -> usize {
        self.still().kept.as_ref().map_or(0, |kept| kept.held())
    }
}

/// Every tile of the page.
fn all(_: (i32, i32)) -> bool {
    true
}

const EVERY: usize = (SIDE * SIDE) as usize;

// The top row dragged over nine that stand still and the paper: from the
// third step on — the first two say what moves — every tile is laid by what
// stands still, and the picture is its plan's to the byte: what is under is
// the stack as it was, nothing of it rounded.
#[test]
fn a_row_dragged_over_rows_that_stand_still_is_the_picture_made_whole() {
    let rig = Rig::new();
    let mut drag = Drag::on(&rig);
    let mut by_parts = Vec::new();
    for k in 0..6 {
        let mut steps = rows();
        steps[ROWS] = dragged(ROWS - 1, k, NORMAL);
        let (apart, laid) = drag.step(&plain(), &steps, all);
        assert_eq!(apart, (0, 0), "step {k}");
        by_parts.push(laid);
    }
    // Made; made again with no plan to hold it against; the first to find
    // what moves, before any pass of that plan was asked for; then by parts.
    assert_eq!(by_parts, [0, 0, 0, EVERY, EVERY, EVERY]);
    assert!(drag.held() > 0 && drag.held() <= EVERY, "what is under alone, a tile each at most");
}

// A row dragged under eight: what lies over it is laid in one step where it
// was laid in eight, each of them clear, whole or between at every pixel —
// a channel comes out one byte off at most, at few pixels.
#[test]
fn a_row_dragged_under_rows_that_stand_still_is_a_byte_off_the_picture_at_most() {
    let rig = Rig::new();
    let mut drag = Drag::on(&rig);
    let mut laid_by_parts = 0;
    for k in 0..5 {
        let mut steps = rows();
        steps[2] = dragged(1, k, NORMAL);
        let ((pixels, most), laid) = drag.step(&plain(), &steps, all);
        assert!(most <= 1, "step {k}: a channel {most} off");
        assert!(pixels * 50 < EVERY * TILE_TEXELS as usize, "step {k}: {pixels} pixels part");
        assert!(laid > 0 || pixels == 0, "step {k}: walked whole, it is the picture");
        laid_by_parts += laid;
    }
    assert_eq!(laid_by_parts, 2 * EVERY);
}

/// The row dragged, at the bottom, under what `over` lays over it: at each
/// step the picture is its plan's, a byte off at most, and the last one laid
/// by what stands still.
#[track_caller]
fn dragged_under(over: &[Step], what: &str) {
    let rig = Rig::new();
    let mut drag = Drag::on(&rig);
    let mut last = 0;
    for k in 0..5 {
        let steps: Vec<Step> = [PAPER, dragged(0, k, NORMAL)].iter().chain(over).copied().collect();
        let ((_, most), laid) = drag.step(&plain(), &steps, all);
        assert!(most <= 1, "{what}, step {k}: a channel {most} off");
        last = laid;
    }
    assert_eq!(last, EVERY, "{what}: the last laid by what stands still");
}

/// Rows `sets` whole and in normal.
fn normal(sets: std::ops::Range<usize>) -> Vec<Step> {
    sets.map(|set| row(set, (0, 0), WHOLE, NORMAL)).collect()
}

// What reads the pixels under it is not laid as one with what is over it:
// a row in multiply, a buffer closed in screen, a clip's scope opened on
// the one under it, whatever closes it, a matte that cuts what moves. A
// folder closed in normal is, whatever blends in it and whatever a matte
// cuts in it, and a row closed where it is — and a folder mixed with what
// lies below where every part of it is, and is not where one blends in it.
#[test]
fn what_reads_what_is_under_it_is_walked_over_what_moves() {
    let folder = |mode| {
        let close = Step::Close { opacity: 40000, mode, matrix: None, chain: None };
        [vec![Step::Open], normal(2..4), vec![row(4, (0, 0), WHOLE, MULTIPLY), close]].concat()
    };
    let multiplied = vec![row(1, (0, 0), 30000, MULTIPLY)];
    dragged_under(&[normal(2..4), multiplied, normal(4..10)].concat(), "a row in multiply");
    dragged_under(&[folder(SCREEN), normal(5..10)].concat(), "a folder closed in screen");
    dragged_under(&[folder(NORMAL), normal(5..10)].concat(), "a folder closed in normal");
    let over = TileRect { x0: 0, y0: 0, columns: SIDE as u32, rows: SIDE as u32 };
    let in_place = Step::CloseInPlace { over, matrix: None, opacity: 45000, mode: NORMAL };
    dragged_under(&[vec![Step::Open], normal(1..3), vec![in_place], normal(3..10)].concat(), "a row closed in place");
    let clip = [vec![Step::OpenOpaque], normal(1..3), vec![Step::CloseAtop]].concat();
    dragged_under(&[clip, normal(3..10)].concat(), "a clip on what moves");
    let close = Step::Close { opacity: 40000, mode: NORMAL, matrix: None, chain: None };
    let copied = [vec![Step::OpenOpaque], normal(1..3), vec![close]].concat();
    dragged_under(&[copied, normal(3..10)].concat(), "what is under it, closed in normal");
    let matte = [vec![Step::Open, row(2, (0, 0), 40000, NORMAL)], vec![Step::CloseMatte { luminance: true, inverted: false }]].concat();
    let cut = [vec![Step::Open], normal(1..2), matte.clone(), vec![close]].concat();
    dragged_under(&[cut, normal(3..10)].concat(), "a row a matte cuts");
    dragged_under(&[matte, normal(3..10)].concat(), "a matte that cuts what moves");
    let mixed = |held: Vec<Step>| [vec![Step::OpenCopy], held, vec![Step::CloseMixed { share: 40000 }]].concat();
    dragged_under(&mixed(normal(1..10)), "a passing folder of rows in normal, and it alone");
    dragged_under(&[mixed([normal(1..2), folder(NORMAL)].concat()), normal(5..10)].concat(), "one of a folder in normal");
    dragged_under(&[mixed([normal(1..2), folder(SCREEN)].concat()), normal(5..10)].concat(), "one of a folder in screen");
    dragged_under(&[mixed(vec![row(1, (0, 0), 30000, MULTIPLY)]), normal(2..10)].concat(), "one of a row in multiply");
}

// What stands still changes — a row over what moves, then one under it, is
// another —, and the picture is its plan's at each step: what is kept is let
// go of where it no longer stands, and the drag goes on by what does.
#[test]
fn what_stood_still_and_changed_is_laid_anew() {
    let rig = Rig::new();
    let mut drag = Drag::on(&rig);
    let changes: [(&str, usize, usize); 3] = [("as it is", 0, 0), ("over", 8, 3), ("under", 1, 4)];
    let mut seeds = plain();
    let mut k = 0;
    for (what, set, seed) in changes {
        seeds[set] = seed;
        for turn in 0..4 {
            let mut steps = rows();
            steps[5] = dragged(4, k, NORMAL);
            let ((_, most), laid) = drag.step(&seeds, &steps, all);
            assert!(most <= 1, "{what}, turn {turn}: a channel {most} off");
            if turn == 3 {
                assert_eq!(laid, EVERY, "{what}: by what stands still again");
            }
            k += 1;
        }
    }
}

// The tiles a step meets wander with what moves: those first met are laid
// as the others were, and what is kept grows by them alone.
#[test]
fn tiles_first_met_on_the_way_are_laid_with_the_rest() {
    let rig = Rig::new();
    let mut drag = Drag::on(&rig);
    let mut held = Vec::new();
    for k in 0..6 {
        let mut steps = rows();
        steps[ROWS] = dragged(ROWS - 1, 0, NORMAL);
        // Six columns of the eight, one further on each step, then back.
        let from = [0, 0, 0, 0, 1, 2][k];
        if let Step::Row { opacity, .. } = &mut steps[ROWS] {
            *opacity = 50000;
        }
        // What moves differs on the stale columns alone: elsewhere the
        // picture stays what it was, as a drag's does.
        let tiles = vec![Some(drag.stack.at[k % STORED]); 48].into();
        let set = TileSet { x0: from, y0: 0, columns: 6, rows: SIDE as u32, tiles };
        let mut sets = drag.stack.sets(&plain());
        sets[ROWS - 1] = set;
        steps[ROWS] = row(ROWS - 1, (0, 0), 50000, NORMAL);
        let plan = drag.stack.plan(&sets, &steps);
        rig.composite.settle();
        let budget = rig.composite.widest();
        match &mut drag.kept {
            None => {
                let made = Kept::made_in(rig.engine, &rig.composite, &plan, PAGE, None, &drag.pictures, budget);
                drag.kept = Some(made.expect("made"));
            }
            Some(kept) => {
                // Its old columns and its new.
                let stale = |(column, _): (i32, i32)| (from - 1..from + 6).contains(&column);
                kept.made_again(rig.engine, &rig.composite, &plan, stale, budget).expect("made again");
            }
        }
        let want = {
            let plan = Plan { stamps: None, ..plan };
            let pictures = Pictures::sized(128).expect("a pool");
            let made = Kept::made_in(rig.engine, &rig.composite, &plan, PAGE, None, &pictures, budget);
            kept_bytes_on(rig.engine, &made.expect("made"))
        };
        let kept = drag.kept.as_ref().expect("made above");
        assert_eq!(parts(&kept_bytes_on(rig.engine, kept), &want), (0, 0), "step {k}");
        held.push(drag.held());
    }
    assert!(held[3] > 0 && held[4] > held[3] && held[5] > held[4], "{held:?}");
}

// Laid by what stands still, a tile is told by nothing: a picture made of
// the same plan makes its own.
#[test]
fn a_tile_laid_by_what_stands_still_is_held_by_no_other_picture() {
    let rig = Rig::new();
    let mut drag = Drag::on(&rig);
    let steps_of = |k| {
        let mut steps = rows();
        steps[2] = dragged(1, k, NORMAL);
        steps
    };
    for k in 0..5 {
        drag.step(&plain(), &steps_of(k), all);
    }
    let (sets, steps) = (drag.stack.sets(&plain()), steps_of(4));
    let plan = drag.stack.plan(&sets, &steps);
    let budget = rig.composite.widest();
    let other = Kept::made_in(rig.engine, &rig.composite, &plan, PAGE, None, &drag.pictures, budget).expect("made");
    assert_eq!(other.bytes(), EVERY as u64 * TILE_BYTES, "every tile its own");
    assert!(kept_bytes_on(rig.engine, &other) == drag.whole(&plain(), &steps), "and its plan's to the byte");
}

// Tiles that hold the same — the paper, where no row but the one in hand
// lies — are one tile of what is kept, those first met at a later step too,
// and a tile with nothing over what moves is none.
#[test]
fn tiles_that_hold_the_same_are_kept_once() {
    let rig = Rig::new();
    let mut drag = Drag::on(&rig);
    let budget = rig.composite.widest();
    for k in 0..6 {
        // The page's last row of tiles from the fifth step on.
        let stale = |(_, row): (i32, i32)| k > 3 || row < SIDE - 1;
        let mut sets = drag.stack.sets(&plain());
        for (set, tiles) in sets.iter_mut().enumerate().filter(|&(set, _)| set != 4) {
            // Two columns of the page, each row but the one in hand.
            let own = (0..2 * SIDE as usize).map(|at| Some(drag.stack.at[(at + set) % STORED])).collect();
            *tiles = TileSet { x0: 0, y0: 0, columns: 2, rows: SIDE as u32, tiles: own };
        }
        let mut steps = rows();
        steps[5] = dragged(4, k, NORMAL);
        let plan = drag.stack.plan(&sets, &steps);
        rig.composite.settle();
        match &mut drag.kept {
            Some(kept) => kept.made_again(rig.engine, &rig.composite, &plan, stale, budget).expect("made again"),
            None => {
                let made = Kept::made_in(rig.engine, &rig.composite, &plan, PAGE, None, &drag.pictures, budget);
                drag.kept = Some(made.expect("made"));
            }
        }
        if k == 3 {
            assert_eq!(drag.held(), 2 * 2 * (SIDE as usize - 1) + 1, "⛔premise: all but the last row of tiles");
        }
    }
    assert!(drag.still().laid > 0, "premise: laid by what stands still");
    assert_eq!(drag.held(), 2 * 2 * SIDE as usize + 1, "the rows' tiles under and over, and the paper once");
}

// What is kept is kept for a hand at work: a rest lets go of it.
#[test]
fn a_rest_lets_go_of_what_stands_still() {
    let rig = Rig::new();
    let mut drag = Drag::on(&rig);
    for k in 0..4 {
        let mut steps = rows();
        steps[ROWS] = dragged(ROWS - 1, k, NORMAL);
        drag.step(&plain(), &steps, all);
    }
    assert!(drag.held() > 0, "premise: something is kept");
    rested_on(rig.engine, &drag.pictures);
    drag.kept.as_mut().expect("a picture").weighed_again();
    assert_eq!(drag.held(), 0);
}

// 🚨The pass that takes any plan lays nothing of it (step_cost.rs): while it
// alone is made, each step is walked whole, nothing is kept, and the picture
// is right; once its plan's own is made, what stands still is laid.
#[test]
fn while_the_full_pass_stands_in_a_picture_is_walked_whole() {
    let engine: &'static Engine = Box::leak(Box::new(an_engine_of_its_own()));
    let composite = super::Composite::new(engine).expect("compile the composite");
    let rig = Rig { engine, composite };
    let stack = Stack::on(engine);
    let sets = stack.sets(&plain());
    let pictures = Pictures::sized(128).expect("a pool");
    let budget = rig.composite.widest();
    let made = |k| {
        let mut steps = rows();
        steps[ROWS] = dragged(ROWS - 1, k, NORMAL);
        steps
    };
    let whole = |steps: &[Step]| {
        let plan = Plan { stamps: None, ..stack.plan(&sets, steps) };
        let pictures = Pictures::sized(128).expect("a pool");
        kept_bytes_on(engine, &Kept::made_in(engine, &rig.composite, &plan, PAGE, None, &pictures, budget).expect("made"))
    };
    engine.apart.hold();
    let steps = made(0);
    let mut kept =
        Kept::made_in(engine, &rig.composite, &stack.plan(&sets, &steps), PAGE, None, &pictures, budget).expect("made");
    for k in 1..4 {
        let steps = made(k);
        kept.made_again(engine, &rig.composite, &stack.plan(&sets, &steps), all, budget).expect("made again");
        assert!(kept_bytes_on(engine, &kept) == whole(&steps), "step {k}, by the full pass");
    }
    let still = kept.still();
    assert_eq!((still.laid, still.kept.as_ref().map_or(0, |kept| kept.held())), (0, 0), "nothing laid or kept by it");
    assert_eq!(still.waits, Some(rig.composite.passes.count()), "nor asked for till another is made");
    engine.apart.let_go();
    // One step asks for each pass it finds not made.
    for k in 4..8 {
        rig.composite.settle();
        let steps = made(k);
        kept.made_again(engine, &rig.composite, &stack.plan(&sets, &steps), all, budget).expect("made again");
        assert!(kept_bytes_on(engine, &kept) == whole(&steps), "step {k}");
    }
    assert!(kept.still().laid >= EVERY, "once they are made");
}

// 🚨The first drag after a rest finds its pass made: the one that lays what
// stands still of a picture's plan is asked for as the picture is made, and
// made while the hand rests — so a step lays by it as soon as it finds what
// moves, with no compile between.
#[test]
fn the_first_drag_after_a_rest_waits_for_no_pass() {
    let engine: &'static Engine = Box::leak(Box::new(an_engine_of_its_own()));
    let composite = super::Composite::new(engine).expect("compile the composite");
    let rig = Rig { engine, composite };
    let stack = Stack::on(engine);
    let sets = stack.sets(&plain());
    let pictures = Pictures::sized(128).expect("a pool");
    let budget = rig.composite.widest();
    let posed = |k| {
        let mut steps = rows();
        steps[5] = dragged(4, k, NORMAL);
        steps
    };
    let steps = posed(0);
    let mut kept =
        Kept::made_in(engine, &rig.composite, &stack.plan(&sets, &steps), PAGE, None, &pictures, budget).expect("made");
    rig.composite.settle();
    engine.apart.rests(engine);
    rig.composite.settle();
    // Nothing is compiled from here on.
    engine.apart.hold();
    for k in 1..4 {
        let steps = posed(k);
        kept.made_again(engine, &rig.composite, &stack.plan(&sets, &steps), all, budget).expect("made again");
    }
    let laid = kept.still().laid;
    engine.apart.let_go();
    assert_eq!(laid, 2 * EVERY, "both steps that had one before them");
}

// What moves wanders over tiles a few at a time: what is kept stays on one
// page, grown — a page more would be another pass —, and the tiles it left
// are let go of once they leave no room for those it comes to.
#[test]
fn what_is_kept_lies_on_one_page_and_makes_room_as_it_wanders() {
    const MET: usize = 2 * SIDE as usize;
    let rig = Rig::new();
    let mut drag = Drag::on(&rig);
    let budget = rig.composite.widest();
    let steps: Vec<Step> = rows().into_iter().chain((0..6).flat_map(|_| normal(5..ROWS))).collect();
    assert!(MET * steps.len() >= WORTH, "premise: worth keeping");
    let (mut held, mut emptied) = (0, 0);
    for k in 0..20_i32 {
        // The row in hand is one column of tiles, the next at each step: the
        // step meets it and the column it left.
        let [left, from] = [k - 1, k].map(|column| column.rem_euclid(SIDE));
        let own = vec![Some(drag.stack.at[k as usize % STORED]); SIDE as usize];
        let mut sets = drag.stack.sets(&plain());
        sets[4] = TileSet { x0: from, y0: 0, columns: 1, rows: SIDE as u32, tiles: own.into() };
        let plan = drag.stack.plan(&sets, &steps);
        let whole = {
            let plan = Plan { stamps: None, ..plan };
            let pictures = Pictures::sized(128).expect("a pool");
            let made = Kept::made_in(rig.engine, &rig.composite, &plan, PAGE, None, &pictures, budget);
            kept_bytes_on(rig.engine, &made.expect("made"))
        };
        rig.composite.settle();
        match &mut drag.kept {
            Some(kept) => {
                let met = |(column, _): (i32, i32)| [left, from].contains(&column);
                kept.made_again(rig.engine, &rig.composite, &plan, met, budget).expect("made again");
            }
            None => {
                let made = Kept::made_in(rig.engine, &rig.composite, &plan, PAGE, None, &drag.pictures, budget);
                let kept = drag.kept.insert(made.expect("made"));
                kept.still().room.most = 4 * MET;
            }
        }
        let has = drag.held();
        assert!(has <= 4 * MET, "step {k}: {has} kept");
        emptied += usize::from(has < held);
        held = has;
        let pages = drag.still().kept.as_ref().map_or(0, |kept| kept.pages.len());
        assert!(pages <= 1, "step {k}: on {pages} pages");
        let kept = drag.kept.as_ref().expect("made above");
        let (_, apart) = parts(&kept_bytes_on(rig.engine, kept), &whole);
        assert!(apart <= 1, "step {k}: a channel {apart} off");
    }
    assert!(emptied >= 2, "room made {emptied} times");
    assert!(drag.still().laid >= 14 * MET, "and laid by it all the while: {}", drag.still().laid);
}

// Past the most tiles kept, a picture is walked whole and right.
#[test]
fn past_the_most_tiles_kept_a_picture_is_walked_whole() {
    let rig = Rig::new();
    let mut drag = Drag::on(&rig);
    for k in 0..6 {
        let mut steps = rows();
        steps[ROWS] = dragged(ROWS - 1, k, NORMAL);
        let (apart, laid) = drag.step(&plain(), &steps, all);
        assert_eq!(apart, (0, 0), "step {k}");
        assert_eq!(laid, 0, "step {k}");
        assert!(drag.held() <= 3, "step {k}");
        drag.still().room.most = 3;
    }
    assert!(MOST >= 2 * EVERY, "premise: the app's holds this page");
}

// Where there is room for what stands still of some, the first of them that
// have it are laid by it and the rest walked whole, each where it goes —
// ⛔those too that would take a tile more, past some that took more.
#[test]
fn the_first_there_is_room_for_are_laid_by_what_stands_still() {
    const A_PAGE: usize = 4;
    let rig = Rig::new();
    let mut drag = Drag::on(&rig);
    let budget = rig.composite.widest();
    let pictures = Pictures::sized(A_PAGE).expect("a pool");
    for k in 0..6 {
        // Under the row in hand, eight tiles of rows along the top of the
        // page and nothing but the paper from there: two pages of the pool
        // take four tiles kept each, and those after them one between them.
        let mut sets = drag.stack.sets(&plain());
        for set in &mut sets[..ROWS - 1] {
            set.rows = 1;
            set.tiles = set.tiles[..SIDE as usize].into();
        }
        let mut steps = rows();
        steps[ROWS] = dragged(ROWS - 1, k, NORMAL);
        let plan = drag.stack.plan(&sets, &steps);
        rig.composite.settle();
        let before = drag.kept.as_mut().map_or(0, |kept| kept.still().laid);
        let made = |plan: &Plan| {
            Kept::made_in(rig.engine, &rig.composite, plan, PAGE, None, &pictures, budget).expect("made")
        };
        match &mut drag.kept {
            Some(kept) => kept.made_again(rig.engine, &rig.composite, &plan, all, budget).expect("made again"),
            None => drag.kept.insert(made(&plan)).still().room.most = A_PAGE + 1,
        }
        let whole = made(&Plan { stamps: None, ..plan });
        let kept = drag.kept.as_mut().expect("made above");
        assert!(kept_bytes_on(rig.engine, kept) == kept_bytes_on(rig.engine, &whole), "step {k}");
        assert_eq!(kept.still().laid - before, if k < 3 { 0 } else { A_PAGE }, "step {k}");
    }
}

// Told that no pass takes it, a picture is walked whole till one more is
// made, without asking.
#[test]
fn what_stands_still_is_not_asked_for_till_another_pass_is_made() {
    let rig = Rig::new();
    let mut drag = Drag::on(&rig);
    let mut step = |k, waits: Option<usize>| {
        let mut steps = rows();
        steps[ROWS] = dragged(ROWS - 1, k, NORMAL);
        if waits.is_some() {
            drag.still().waits = waits;
        }
        let (apart, laid) = drag.step(&plain(), &steps, all);
        assert_eq!(apart, (0, 0), "step {k}");
        laid
    };
    let first = [0, 1, 2, 3].map(|k| step(k, None));
    assert_eq!(first, [0, 0, 0, EVERY]);
    let made = rig.composite.passes.count();
    assert_eq!(step(4, Some(made)), 0);
    assert_eq!(step(5, Some(made - 1)), EVERY);
}

// Kept seven tiles a page, what stands still is the same picture: a page is
// never more than a binding holds, whatever the tiles a step meets.
#[test]
fn what_stands_still_lies_on_as_many_pages_as_it_takes() {
    let rig = Rig::new();
    let mut drag = Drag::on(&rig);
    let mut last = 0;
    for k in 0..5 {
        let mut steps = rows();
        steps[ROWS] = dragged(ROWS - 1, k, NORMAL);
        let (apart, laid) = drag.step(&plain(), &steps, all);
        assert_eq!(apart, (0, 0), "step {k}");
        last = laid;
        drag.still().room.a_page = 7;
    }
    assert_eq!(last, EVERY, "by what stands still");
    let pages = drag.still().kept.as_ref().map_or(0, |kept| kept.pages.len());
    assert_eq!(pages, drag.held().div_ceil(7));
}

// A plan whose rows nothing names — its pool's tiles told by no stamp — has
// no part like another's: rows that changed under and over what moves are
// the ones laid.
#[test]
fn a_plan_nothing_tells_is_walked_whole() {
    let rig = Rig::new();
    let Rig { engine, composite } = &rig;
    let drag = Drag::on(&rig);
    let budget = composite.widest();
    let mut kept: Option<Kept> = None;
    for k in 0..5 {
        let mut seeds = plain();
        (seeds[0], seeds[8]) = (k, k + 1);
        let mut steps = rows();
        steps[5] = dragged(4, k as i32, NORMAL);
        let sets = drag.stack.sets(&seeds);
        let plan = Plan { stamps: None, ..drag.stack.plan(&sets, &steps) };
        composite.settle();
        match &mut kept {
            Some(kept) => kept.made_again(engine, composite, &plan, all, budget).expect("made again"),
            None => {
                let made = Kept::made_in(engine, composite, &plan, PAGE, None, &drag.pictures, budget);
                kept = Some(made.expect("made"));
            }
        }
        let kept = kept.as_mut().expect("made above");
        assert!(kept_bytes_on(engine, kept) == drag.whole(&seeds, &steps), "step {k}");
        assert_eq!(kept.still().laid, 0, "step {k}");
    }
}

// A step over few tiles — a pen's — is walked whole, and no plan is told
// for it.
#[test]
fn a_step_over_few_tiles_is_walked_whole() {
    let rig = Rig::new();
    let mut drag = Drag::on(&rig);
    let few = |(column, row): (i32, i32)| column < 4 && row < 4;
    assert!(16 * (ROWS + 1) < WORTH, "premise: fewer steps than it is worth");
    for k in 0..5 {
        let mut steps = rows();
        let tiles = vec![Some(drag.stack.at[k % STORED]); 16].into();
        let set = TileSet { x0: 0, y0: 0, columns: 4, rows: 4, tiles };
        let mut sets = drag.stack.sets(&plain());
        sets[ROWS - 1] = set;
        steps[ROWS] = row(ROWS - 1, (0, 0), WHOLE, NORMAL);
        let plan = drag.stack.plan(&sets, &steps);
        let budget = rig.composite.widest();
        match &mut drag.kept {
            Some(kept) => kept.made_again(rig.engine, &rig.composite, &plan, few, budget).expect("made again"),
            None => {
                let made = Kept::made_in(rig.engine, &rig.composite, &plan, PAGE, None, &drag.pictures, budget);
                drag.kept = Some(made.expect("made"));
            }
        }
        rig.composite.settle();
    }
    assert!(drag.still().last.is_none(), "no plan told");
    assert_eq!((drag.still().laid, drag.held()), (0, 0));
}
