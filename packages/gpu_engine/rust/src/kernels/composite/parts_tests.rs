//! What of each step a walk runs before it lays a plan ([`parts_of`]): what
//! its tiles ask of it, worked back through poses, chains and buffers — the
//! same bytes on every tile as where all of it is asked, on a real GPU.

use std::ops::Range;

use super::chained_tests::{
    Laying, RECT, TILES, across, across_over, at_a_mix, blurred, blurred_over, close, closed_as_a_row, gaussian,
};
use super::held::HeldChains;
use super::kept::Kept;
use super::kept::tests::{kept_bytes, kept_bytes_on};
use super::parts::{Asked, TOGETHER, in_halves, parts_of, within};
use super::tests::{Rig, apart, chained, pose, rig, row, surface, with_map};
use super::{Budget, Composite, NO_EDGE, Over, Step, TILE, TILE_BYTES, WHOLE, runs_of};
use crate::device::{Engine, gpu_engine_waits_here};
use crate::kernels::blend::mode::{MULTIPLY, NORMAL, SCREEN};
use crate::kernels::chain::tests::lens;
use crate::kernels::chain::{Against, ChainRead, Chained, MapTiles, Op};
use crate::kernels::effects::blur::line::LinePass;
use crate::kernels::effects::blur::{Edge, TileRect};
use crate::kernels::pool::Pictures;
use crate::kernels::shared::{ResampleMap, tiles_a_page};
use crate::platform::VideoMemory;
use crate::testing::{an_engine_of_its_own, last_error, read_buffer};

/// `ops` over [`RECT`], kept by no hold.
fn unheld<'a>(ops: Vec<Op<'a>>) -> Chained<'a> {
    Chained { ops, rect: RECT, held: None }
}

/// The rows the scenes here lay: the base, a row's own tiles, one past them
/// all round and a float's.
fn laying() -> Laying {
    Laying::new(&[((0, 0), (2, 2)), ((0, 0), (2, 1)), ((-1, -1), (4, 4)), ((0, 0), (1, 1))])
}

/// Folders in folders, each with what the walk runs first: chained rows
/// posed every way, in a chained folder in a chained folder at a mix; a
/// float over a row, closed as the row it is through its chain and through
/// none; a grade inside masks drawn from rows of their own.
fn scenes() -> Vec<(&'static str, Vec<Step>)> {
    let base = row(0, (0, 0), WHOLE, NORMAL);
    let float = [row(2, (0, 0), WHOLE, NORMAL), row(3, (37, 21), 50000, MULTIPLY)];
    let folder = |rows: &[Step], close: Step| [&[Step::Open][..], rows, &[close]].concat();
    let mut scenes = vec![(
        "a folder in a folder",
        [
            vec![base, Step::Open, chained(row(1, (3, -2), 50000, NORMAL), 0)],
            folder(
                &[chained(with_map(1, pose("turn"), WHOLE, NORMAL), 1), row(2, (5, 9), 20000, SCREEN)],
                chained(close(40000, MULTIPLY, None), 0),
            ),
            folder(&[chained(row(2, (0, 0), WHOLE, NORMAL), 1)], close(30000, SCREEN, None)),
            vec![chained(close(50000, NORMAL, Some(0)), 2)],
        ]
        .concat(),
    )];
    for name in ["turn", "shrink-pick", "tilt", "blur"] {
        let posed = chained(with_map(1, pose(name), 50000, MULTIPLY), 0);
        scenes.push((name, vec![base, posed]));
        let through = |over| closed_as_a_row(over, pose(name));
        let in_a_folder = [folder(&float, through(Over::Chain(1))), folder(&float, through(Over::Tiles(RECT)))].concat();
        scenes.push((name, [vec![base], folder(&in_a_folder, chained(close(WHOLE, NORMAL, None), 0))].concat()));
    }
    let graded = folder(&[row(1, (3, -2), WHOLE, NORMAL)], chained(close(WHOLE, NORMAL, None), 3));
    scenes.push(("a grade inside masks", [vec![base], graded].concat()));
    scenes
}

// On each output tile alone, on two apart and on all of them at once, a
// plan lays the same bytes: what each runs of its chains is what it asks of
// them, and it is the whole's there.
#[test]
fn a_tile_laid_alone_is_the_tile_laid_with_the_rest() {
    let laying = laying();
    // The masks a grade goes by: a row through a chain of its own.
    let masks = [chained(row(2, (4, -3), 50000, NORMAL), 0)];
    let by = Op::Mix { mix: 40000, against: Against::Head, by: Some(MapTiles::Drawn(&masks)) };
    let chains = [
        unheld(blurred()),
        unheld(across()),
        unheld(at_a_mix(blurred(), 20000)),
        unheld([blurred(), vec![by]].concat()),
    ];
    let widest = rig().composite.widest();
    for (name, steps) in scenes() {
        let all = laying.over(&TILES, (&chains, &steps), None, widest).expect("composite");
        let tile = |at: usize| &all[at * TILE_BYTES as usize..][..TILE_BYTES as usize];
        let over = |tiles: &[(i32, i32)]| laying.over(tiles, (&chains, &steps), None, widest).expect("composite");
        for (at, &alone) in TILES.iter().enumerate() {
            assert!(over(&[alone]) == tile(at), "{name}: tile {alone:?} alone");
        }
        assert!(over(&[TILES[3], TILES[0]]) == [tile(3), tile(0)].concat(), "{name}: two apart");
    }
}

/// A budget that runs no chain over more than `chained` tiles at once.
fn at_once(chained: usize) -> Budget {
    holding_at_most(chained, TOGETHER)
}

/// A budget that has no run over more than `chained` tiles, nor cut for
/// less than it holds past `together`.
fn holding_at_most(chained: usize, together: u64) -> Budget {
    Budget { chained, together, light: together, ..rig().composite.widest() }
}

/// The most tiles a step of `steps` runs over for the output `tiles`, no
/// hold keeping any.
fn most_of(laying: &Laying, chains: &[Chained], steps: &[Step], tiles: &[(i32, i32)]) -> usize {
    let parts = parts_of(&laying.plan(chains, steps, None), tiles, holding_at_most(0, 0));
    parts.iter().flatten().map(|part| part.rect().tiles() as usize).max().unwrap_or(0)
}

// 🚨Where its tiles would run a chain over more than a page holds, an output
// is laid a run of them at a time, and lays the same bytes: down to where
// its runs would ask too much over again — and by name where one tile of it
// alone runs one over more.
#[test]
fn an_output_whose_chains_a_page_does_not_hold_is_laid_a_run_at_a_time() {
    let laying = laying();
    let wide = TileRect { x0: -2, y0: -2, columns: 7, rows: 7 };
    let masks = [chained(row(2, (4, -3), 50000, NORMAL), 0)];
    let by = Op::Mix { mix: 40000, against: Against::Head, by: Some(MapTiles::Drawn(&masks)) };
    let blurs = || blurred_over(wide);
    let chains = [blurs(), across_over(wide), at_a_mix(blurs(), 20000), [blurs(), vec![by]].concat()]
        .map(|ops| Chained { ops, rect: wide, held: None });
    let output: Vec<(i32, i32)> = (-1..4).flat_map(|row| (-1..4).map(move |column| (column, row))).collect();
    for (name, steps) in scenes() {
        let drawn = (&chains[..], &steps[..]);
        let whole = laying.over(&output, drawn, None, at_once(usize::MAX)).expect("composite");
        let least = output.iter().map(|&tile| most_of(&laying, &chains, &steps, &[tile])).max().expect("a tile");
        let all = most_of(&laying, &chains, &steps, &output);
        let laid = |most| laying.over(&output, drawn, None, at_once(most));
        let few = (least..=all).find(|&most| laid(most).is_some()).expect("all at once");
        // One of a homography is asked for all of it by every tile.
        assert!(name == "tilt" || few < all * 2 / 3, "⛔premise: {name} is cut, {few} of {all}");
        for most in [few, (few + all) / 2, all] {
            assert!(laid(most).as_ref() == Some(&whole), "{name}: {most} of {all}");
        }
        assert!(laid(least - 1).is_none(), "{name}: under {least}");
        let said = format!("runs on {least} tiles; a page holds {}", least - 1);
        assert!(last_error().contains(&said), "{name}: {} is not {said}", last_error());
    }
}

// And through every door a plan is laid by: put in the places a picture is
// kept at, on a surface, and left unrounded for the plans that go on over it
// — from where that begins.
#[test]
fn a_run_at_a_time_lands_where_all_at_once_does() {
    let laying = laying();
    let Rig { engine, composite } = apart();
    let chains = [unheld(across())];
    let steps = [row(0, (0, 0), WHOLE, NORMAL), chained(row(1, (0, 0), 50000, MULTIPLY), 0)];
    let plan = laying.plan(&chains, &steps, None);
    let budgets = [at_once(usize::MAX), at_once(3)];
    let runs = within(&plan, &TILES, at_once(3)).expect("in runs").len();
    assert!(runs > 1, "⛔premise: cut");
    let passes = budgets.map(|budget| composite.run(engine, &plan, &TILES, NO_EDGE, budget).expect("run").passes);
    assert_eq!(passes, [1, runs], "a pass a run");
    let side = 2 * TILE as i32;
    let [kept, in_runs] = budgets.map(|budget| {
        let pictures = Pictures::sized(3).expect("a pool");
        let kept = Kept::made_in(engine, composite, &plan, [0, 0, side, side], None, &pictures, budget);
        kept_bytes(&kept.expect("kept"))
    });
    assert!(kept == in_runs, "a kept picture");
    let [shown, in_runs] = budgets.map(|budget| {
        let screen = surface((side as u32, side as u32), wgpu::TextureFormat::Rgba8Unorm);
        composite.show(engine, &plan, &screen, [5, 9, 250, 240], budget).expect("show");
        engine.read_texture(&screen).expect("read back")
    });
    assert!(shown == in_runs, "a surface");
    let usage = wgpu::BufferUsages::COPY_DST | wgpu::BufferUsages::COPY_SRC;
    let unrounded = |budget| {
        let onto = engine.device().create_buffer(&wgpu::BufferDescriptor {
            label: Some("what stands still"),
            size: 6 * 2 * TILE_BYTES,
            usage,
            mapped_at_creation: false,
        });
        // The full pass lays none of it: asked again once its own is made.
        while composite.run_still(engine, &plan, &TILES, (&onto, 1), budget).is_none() {
            composite.settle();
        }
        read_buffer(engine, &onto)
    };
    let [still, in_runs] = budgets.map(unrounded);
    assert!(still.iter().any(|&byte| byte != 0), "⛔premise: it lays something");
    assert!(still == in_runs, "what stands still");
}

// Halved, and halved again, only where it has to be: in the output's order,
// each run with what it asks. A tile that asks more than is run at once is
// told before any is run.
#[test]
fn an_output_is_cut_in_as_few_runs_as_halving_makes() {
    let laying = laying();
    let wide = TileRect { x0: 0, y0: 0, columns: 8, rows: 1 };
    let chains = [Chained { ops: vec![], rect: wide, held: None }, unheld(across())];
    let steps = [row(0, (0, 0), WHOLE, NORMAL), chained(row(1, (0, 0), WHOLE, NORMAL), 0)];
    let tiles: Vec<(i32, i32)> = (0..7).map(|column| (column, 0)).collect();
    let runs = |steps: &[Step], most| {
        let within = within(&laying.plan(&chains, steps, None), &tiles, at_once(most))?;
        Some(within.into_iter().map(|run| {
            let asked: Vec<_> = run.parts.iter().map(|part| part.as_ref().map(|part| part.rect().columns)).collect();
            (run.tiles, asked)
        }).collect::<Vec<_>>())
    };
    let of = |columns| vec![None, Some(columns)];
    assert_eq!(runs(&steps, 7), Some(vec![(0..7, of(7))]));
    assert_eq!(runs(&steps, 6), Some(vec![(3..7, of(4)), (0..3, of(3))]));
    assert_eq!(runs(&steps, 3), Some(vec![(0..3, of(3)), (3..5, of(2)), (5..7, of(2))]));
    assert_eq!(runs(&steps, 1).map(|runs| runs.len()), Some(7));
    assert_eq!(runs(&steps, 0), None);
    let none = within(&laying.plan(&chains, &steps, None), &[], at_once(7)).expect("nothing asked");
    assert!(matches!(&none[..], [run] if run.tiles.is_empty() && run.parts.iter().all(Option::is_none)));
}

/// `budget` with the queue holding one of the runs it lays `tiles` in and no
/// more: what the first holds, the most any does.
fn one_in_the_queue(plan: &super::Plan, tiles: &[(i32, i32)], budget: Budget) -> Budget {
    let most = within(plan, tiles, budget).expect("in runs")[0].holds;
    Budget { together: most, light: most, ..budget }
}

/// The runs an output of `count` tiles side by side is laid in, and the
/// tiles each holds: under `rows` rows over all of them, each blurred by
/// one pass so far as `reach` tiles to either side.
fn holding(count: u32, of: (usize, u32), (most, together): (usize, u64)) -> Option<Vec<(Range<usize>, u64)>> {
    held_by(count, of, holding_at_most(most, together))
}

/// [`holding`], in runs of `budget`.
fn held_by(count: u32, (rows, reach): (usize, u32), budget: Budget) -> Option<Vec<(Range<usize>, u64)>> {
    let laying = laying();
    let wide = TileRect { x0: 0, y0: 0, columns: count, rows: 1 };
    let passes = vec![LinePass::along([f64::from(reach * TILE - 8), 0.0], 3)];
    let blur = Op::Line { plate: wide.pixels(), edge: Edge::Nothing, passes };
    let chains = [Chained { ops: vec![blur], rect: wide, held: None }];
    let steps = vec![chained(row(1, (0, 0), WHOLE, NORMAL), 0); rows];
    let tiles: Vec<(i32, i32)> = (0..count as i32).map(|column| (column, 0)).collect();
    let runs = within(&laying.plan(&chains, &steps, None), &tiles, budget)?;
    Some(runs.into_iter().map(|run| (run.tiles, run.holds)).collect())
}

// 🚨What a run's chains hold together is what they put and what the widest
// runs on: past as much as runs are cut to, it is halved — where its halves
// hold a quarter less, and not where a chain reads so far that they do not.
// The run that holds the most is first.
#[test]
fn a_run_that_holds_much_is_halved_where_that_leaves_each_half_less() {
    let near = |together| holding(8, (1, 1), (8, together)).expect("in runs");
    assert_eq!(near(16), [(0..8, 16)]);
    assert_eq!(near(15), [(0..4, 10), (4..8, 10)]);
    // Two tiles at a side read one more, two in the middle one either way:
    // as much as three quarters of what four hold, and no more.
    let nearer = holding(16, (1, 1), (16, 11)).expect("in runs");
    assert_eq!(nearer, [(0..4, 10), (12..16, 10), (4..6, 8), (6..8, 8), (8..10, 8), (10..12, 8)]);
    let far = holding(8, (1, 4), (8, 1)).expect("whole");
    assert_eq!(far, [(0..8, 16)], "its halves would hold as much each");
    let quarter = holding(4, (1, 1), (4, 1)).expect("in runs");
    assert_eq!(quarter, [(0..2, 6), (2..4, 6)], "each a quarter less, and no more");
    assert_eq!(holding(1, (1, 1), (1, 1)), Some(vec![(0..1, 2)]), "a tile has no halves, whatever it holds");
    let uneven = holding(3, (1, 1), (3, 1)).expect("whole");
    assert_eq!(uneven, [(0..3, 6)], "the half of two would hold as much, that of one less");
    assert_eq!(holding(8, (3, 1), (8, 32)), Some(vec![(0..8, 32)]), "three rows hold what each puts");
    assert_eq!(holding(8, (3, 1), (8, 31)).map(|runs| runs.len()), Some(2));
    // Past a page it is cut, whatever its halves hold.
    assert_eq!(holding(8, (1, 4), (7, 16)).map(|runs| runs.len()), None);
}

// 🚨A run that holds much is halved on where its halves ask no more than an
// eighth over it — each less than it by a quarter, as ever —, and laid whole
// where a chain reads farther than that. What is laid so refuses no plan.
#[test]
fn a_run_is_cut_light_where_that_costs_next_to_nothing() {
    let light = |count, of, light| held_by(count, of, Budget { light, ..at_once(400) }).expect("in runs");
    assert_eq!(light(16, (1, 1), 32), [(0..16, 32)], "no more than light");
    assert_eq!(light(16, (1, 1), 31), [(0..8, 18), (8..16, 18)], "an eighth over it, and no more");
    assert_eq!(light(15, (1, 1), 1), [(0..15, 30)], "more than an eighth over it");
    // The inner of the halves' halves read on both sides.
    assert_eq!(light(32, (1, 1), 33), [(8..16, 20), (16..24, 20), (0..8, 18), (24..32, 18)]);
    assert_eq!(light(200, (1, 90), 1), [(0..200, 400)], "a chain that reads far");
    assert_eq!(light(1, (1, 1), 1), [(0..1, 2)], "a tile has no halves");
    // One half asks all the chain holds, the other none of it.
    let laying = laying();
    let at = TileRect { x0: 0, y0: 0, columns: 4, rows: 1 };
    let chains = [Chained { ops: across_over(at), rect: at, held: None }];
    let steps = [chained(row(1, (0, 0), WHOLE, NORMAL), 0)];
    let tiles: Vec<(i32, i32)> = (0..8).map(|column| (column, 0)).collect();
    let one = within(&laying.plan(&chains, &steps, None), &tiles, Budget { light: 1, ..at_once(400) });
    assert_eq!(one.expect("whole").len(), 1);
}

// What a hold keeps is run whole for whichever run asks it first, and is the
// hold's from there on: no run's, and none is cut for it.
#[test]
fn what_a_hold_keeps_is_no_part_of_what_a_run_holds() {
    let laying = laying();
    let holds = HeldChains::default();
    let over = |columns: u32, held: bool, together| {
        let wide = TileRect { x0: 0, y0: 0, columns, rows: 1 };
        let chains = [Chained { ops: across_over(wide), rect: wide, held: held.then_some((&holds, 3)) }];
        let tiles: Vec<(i32, i32)> = (0..columns as i32).map(|column| (column, 0)).collect();
        let steps = [chained(row(1, (0, 0), WHOLE, NORMAL), 0)];
        let runs = within(&laying.plan(&chains, &steps, None), &tiles, holding_at_most(8, together)).expect("in runs");
        runs.into_iter().map(|run| (run.tiles, run.holds)).collect::<Vec<_>>()
    };
    let runs = |held, together| over(8, held, together);
    assert_eq!(runs(false, 16), [(0..8, 16)]);
    assert_eq!(runs(true, 16), [(0..8, 0)]);
    // Nor is one that holds more as it runs, which is run in runs of its
    // own — but where one of them, a tile's and what it reads, would hold
    // more than is left beside the eight kept: it is kept by none.
    assert_eq!(runs(false, 15).len(), 2, "⛔premise: past what is held together");
    assert_eq!([15, 14].map(|together| runs(true, together)), [[(0..8, 0)], [(0..8, 0)]]);
    assert_eq!(runs(true, 13), runs(false, 13));
    // Of seven, the first three hold eight and halve to no less, where the
    // six left beside the seven take each of the rest.
    assert_eq!(over(7, true, 13), over(7, false, 13));
    assert!(over(7, false, 13).iter().any(|(_, holds)| *holds > 0), "⛔premise: kept by none");
}

// 🚨Two hundred tiles that each read nine to either side, twenty-four at
// once and no more, would be read over more than four times over: refused,
// by name, and none run. A page that holds a run of twice as many lays them
// so.
#[test]
fn an_output_read_over_and_over_a_run_at_a_time_is_refused() {
    assert_eq!(holding(200, (1, 9), (24, TOGETHER)), None);
    assert!(last_error().contains("over 4 times the 400 tiles all at once do; a page holds"), "{}", last_error());
    let runs = holding(200, (1, 9), (31, TOGETHER)).expect("in runs");
    assert_eq!(runs.len(), 16);
}

// 🚨A picture's tiles are halved the longer way they lie, not along their
// rows: 24 by 24 that each read two round them are run a square of six at a
// time by a page of a hundred — which holds no row of them with what it
// reads, so in rows they are read over more than four times over.
#[test]
fn a_picture_is_cut_into_squares() {
    let laying = laying();
    let wide = TileRect { x0: 0, y0: 0, columns: 24, rows: 24 };
    let reach = 2 * TILE;
    let sigma = f64::from(reach) / 3.0;
    let chains = [Chained { ops: vec![gaussian(wide, (sigma, sigma), (reach, reach))], rect: wide, held: None }];
    let steps = [chained(row(1, (0, 0), WHOLE, NORMAL), 0)];
    let plan = laying.plan(&chains, &steps, None);
    let rows: Vec<(i32, i32)> = (0..24).flat_map(|row| (0..24).map(move |column| (column, row))).collect();
    let mut halved = rows.clone();
    in_halves(&mut halved, |&tile| tile);
    let runs = within(&plan, &halved, at_once(100)).expect("in runs");
    assert_eq!(runs.len(), 16);
    for run in &runs {
        let of = &halved[run.tiles.clone()];
        let [columns, rows] = [|(column, _)| column, |(_, row)| row].map(|way: fn((i32, i32)) -> i32| {
            of.iter().map(|&tile| way(tile)).min().zip(of.iter().map(|&tile| way(tile)).max())
        });
        let side = |span: Option<(i32, i32)>| span.map(|(first, last)| (first % 6, last - first));
        assert_eq!((side(columns), side(rows), of.len()), (Some((0, 5)), Some((0, 5)), 36));
    }
    assert!(within(&plan, &rows, at_once(100)).is_none(), "⛔premise: in rows they are not");
    halved.sort_unstable_by_key(|&(column, row)| (row, column));
    assert_eq!(halved, rows, "each of them, once");
    // One, or none, is in order.
    in_halves(&mut halved[..1], |&tile| tile);
    in_halves::<(i32, i32)>(&mut [], |&tile| tile);
}

// 🚨The queue holds no more than runs are cut to: a run that would be past
// it waits for all before it, one that holds as much as is left does not,
// and the first waits for none (검증/서피스 2026-12-25: sixty runs handed over
// at once, and the device gone for want of memory).
#[test]
fn a_run_waits_where_the_queue_would_hold_too_much() {
    let laying = laying();
    let wide = TileRect { x0: 0, y0: 0, columns: 12, rows: 1 };
    let chains = [Chained { ops: across_over(wide), rect: wide, held: None }];
    let steps = [chained(row(1, (0, 0), WHOLE, NORMAL), 0)];
    let tiles: Vec<(i32, i32)> = (0..12).map(|column| (column, 0)).collect();
    let runs = |chained, together| {
        let runs = within(&laying.plan(&chains, &steps, None), &tiles, holding_at_most(chained, together));
        runs.expect("in runs").into_iter().map(|run| (run.holds, run.waits)).collect::<Vec<_>>()
    };
    assert_eq!(runs(12, 24), [(24, false)]);
    assert_eq!(runs(12, 1)[0], (8, false), "though it holds more itself");
    assert_eq!(runs(5, TOGETHER), [(10, false), (10, false), (8, false), (8, false)]);
    assert_eq!(runs(5, 27), [(10, false), (10, false), (8, true), (8, false)]);
    assert_eq!(runs(5, 28), [(10, false), (10, false), (8, false), (8, true)], "as much as is left");
    assert_eq!(runs(5, 17), [(10, false), (10, true), (8, true), (8, false)]);
    assert_eq!(runs(5, 15), [(10, false), (10, true), (8, true), (8, true)]);
}

// 🚨A run's buffers are the next's: cut into more runs an output makes no
// buffer more than its largest run does, and waits for the GPU where a run
// is to ([`a_run_waits_where_the_queue_would_hold_too_much`]).
#[test]
fn runs_are_laid_on_the_buffers_of_the_first() {
    let engine = an_engine_of_its_own();
    let composite = Composite::new(&engine).expect("compile the composite");
    let wide = TileRect { x0: 0, y0: 0, columns: 12, rows: 1 };
    let laying = Laying::on(&engine, &[((0, 0), (12, 1))]);
    let chains = [Chained { ops: across_over(wide), rect: wide, held: None }];
    let steps = [chained(row(0, (0, 0), WHOLE, NORMAL), 0)];
    let plan = laying.plan(&chains, &steps, None);
    let tiles: Vec<(i32, i32)> = (0..12).map(|column| (column, 0)).collect();
    let waits = || engine.on_thread(|| gpu_engine_waits_here());
    let laid = |budget: Budget| {
        engine.spares.let_go();
        let (made, waited) = (engine.spares.made(), waits());
        let done = composite.run(&engine, &plan, &tiles, NO_EDGE, budget).expect("composite");
        let took = (engine.spares.made() - made, waits() - waited, engine.spares.bytes());
        (read_buffer(&engine, &done.out), took)
    };
    let (whole, (made, waited, bytes)) = laid(at_once(12));
    assert_eq!((made, waited), (2, 0), "⛔premise: what it ran on and what it put");
    for (budget, runs, waiting) in [
        (at_once(7), 2, 0),
        (at_once(4), 6, 0),
        (at_once(3), 11, 0),
        (holding_at_most(5, 27), 4, 1),
        (holding_at_most(5, 15), 4, 3),
    ] {
        assert_eq!(within(&plan, &tiles, budget).map(|cut| cut.len()), Some(runs), "⛔premise");
        let (cut, (made, waited, held)) = laid(budget);
        assert!(cut == whole, "{runs} runs");
        assert_eq!((made, waited), (2, waiting), "{runs} runs");
        assert!(held < bytes, "{runs} runs held {held} of {bytes}");
    }
}

// A run that holds more than runs are cut to asks the OS for its bytes
// first: refused where it gives fewer, the spares kept let go of before
// that, and run where it gives as many. One that holds no more asks no one.
#[test]
fn a_run_past_what_the_device_has_left_is_refused() {
    let engine = an_engine_of_its_own();
    let composite = Composite::new(&engine).expect("compile the composite");
    let laying = Laying::on(&engine, &[((0, 0), (2, 2)), ((0, 0), (2, 1))]);
    let chains = [unheld(across())];
    let steps = [chained(row(1, (0, 0), WHOLE, NORMAL), 0)];
    let plan = laying.plan(&chains, &steps, None);
    let laid = |together, has: fn(&Engine) -> VideoMemory| {
        let budget = Budget { together, memory_instead: Some(has), ..composite.widest() };
        composite.run(&engine, &plan, &TILES[..1], NO_EDGE, budget).is_some()
    };
    // One tile reads three: what it runs on, and what it puts.
    assert!(laid(6, |_| left(0)), "it holds no more than runs are cut to");
    assert!(engine.spares.bytes() > 0, "⛔premise: spares are kept");
    assert!(!laid(5, |_| left(6 * TILE_BYTES - 1)));
    assert!(last_error().contains("6 tiles at once are past what the device has left"), "{}", last_error());
    assert_eq!(engine.spares.bytes(), 0, "let go of before it is refused");
    assert!(laid(5, |_| left(6 * TILE_BYTES)));
    assert!(engine.spares.bytes() > 0, "⛔premise: spares are kept");
    let six = |engine: &Engine| VideoMemory { used: engine.spares.bytes(), ..left(6 * TILE_BYTES) };
    assert!(laid(5, six), "its six fit once the spares are let go of");
}

/// A device's memory, `bytes` of it to be had and none used.
fn left(bytes: u64) -> VideoMemory {
    VideoMemory { used: 0, budget: Some(bytes), in_system: None, total: None }
}

// 🚨A page is what a binding of the device holds, whatever runs are cut to:
// a tile that asks a chain for more is refused by name, ⛔not handed over.
#[test]
fn a_run_is_over_no_more_than_a_page_of_the_device() {
    let engine = rig().engine;
    let laying = laying();
    let page = tiles_a_page(engine).expect("a page");
    let past = TileRect { x0: 0, y0: 0, columns: page as u32 + 1, rows: 1 };
    let budget = Budget { memory_instead: Some(|_| left(u64::MAX)), ..rig().composite.widest() };
    let steps = [chained(row(1, (0, 0), WHOLE, NORMAL), 0)];
    let ran = |rect: TileRect| {
        let lens = Op::Lens { picture: rect.pixels(), lens: lens(), map: None };
        let chains = [Chained { ops: vec![lens], rect, held: None }];
        runs_of(engine, &laying.plan(&chains, &steps, None), &TILES[..1], budget).map(|runs| runs.len())
    };
    assert_eq!(ran(TileRect { columns: page as u32, ..past }), Some(1));
    assert_eq!(ran(past), None);
    assert!(last_error().contains(&format!("runs on {} tiles; a page holds {page}", page + 1)), "{}", last_error());
}

// 🚨A picture's tiles are walked together, however many of the pool's pages
// they go to: a chain no hold keeps is run once for them all, not once a
// page over what each page's tiles read.
#[test]
fn a_picture_on_many_pages_runs_its_chain_once() {
    let engine = an_engine_of_its_own();
    let composite = Composite::new(&engine).expect("compile the composite");
    let laying = Laying::on(&engine, &[((0, 0), (2, 2)), ((0, 0), (2, 2))]);
    let square = TileRect { x0: 0, y0: 0, columns: 2, rows: 2 };
    let chains = [Chained { ops: across_over(square), rect: square, held: None }];
    let steps = [row(0, (0, 0), WHOLE, NORMAL), chained(row(1, (0, 0), 50000, MULTIPLY), 0)];
    let plan = laying.plan(&chains, &steps, None);
    let side = 2 * TILE as i32;
    let made = |a_page| {
        let pictures = Pictures::sized(a_page).expect("a pool");
        let before = engine.queue.submits.kept_now().last().map_or(0, |submit| submit.number);
        let kept = Kept::made_in(&engine, &composite, &plan, [0, 0, side, side], None, &pictures, composite.widest());
        let after = engine.queue.submits.kept_now();
        let blurs = after.iter().filter(|submit| submit.number > before && submit.by.file().contains("blur"));
        (blurs.count(), kept_bytes_on(&engine, &kept.expect("kept")))
    };
    let on_one = made(4);
    assert_eq!(on_one.0, 1);
    assert!(made(1) == on_one, "a page a tile");
}

// 🚨A picture's tiles are run in the order their halves lie, ⛔not in rows:
// in as few runs as squares of them make. Refused, it keeps none of the
// slots they were to go to.
#[test]
fn a_picture_is_run_in_squares_and_refused_keeps_nothing() {
    const SIDE: u32 = 12;
    let engine = an_engine_of_its_own();
    let composite = Composite::new(&engine).expect("compile the composite");
    let laying = Laying::on(&engine, &[((0, 0), (1, 1)), ((0, 0), (SIDE, SIDE))]);
    let wide = TileRect { x0: 0, y0: 0, columns: SIDE, rows: SIDE };
    let ops = vec![gaussian(wide, (40.0, 40.0), (TILE, TILE))];
    let chains = [Chained { ops, rect: wide, held: None }];
    let steps = [chained(row(1, (0, 0), WHOLE, NORMAL), 0)];
    let plan = laying.plan(&chains, &steps, None);
    let side = SIDE as i32;
    let rows: Vec<(i32, i32)> = (0..side).flat_map(|row| (0..side).map(move |column| (column, row))).collect();
    let mut halved = rows.clone();
    in_halves(&mut halved, |&tile| tile);
    let runs = |tiles: &[(i32, i32)]| within(&plan, tiles, at_once(25)).map(|runs| runs.len() as u64);
    assert_eq!(runs(&halved), Some(16));
    assert_ne!(runs(&rows), Some(16), "⛔premise: in rows they are more");
    let pictures = Pictures::sized(512).expect("a pool");
    let waits = || engine.on_thread(|| gpu_engine_waits_here());
    let made = |budget| {
        let waited = waits();
        let kept = Kept::made_in(&engine, &composite, &plan, wide.pixels(), None, &pictures, budget)?;
        Some((waits() - waited, kept))
    };
    assert!(made(at_once(8)).is_none(), "a tile asks nine");
    assert_eq!(pictures.held_bytes(), 0, "none held of one refused");
    let (waited, kept) = made(one_in_the_queue(&plan, &halved, at_once(25))).expect("made");
    assert_eq!(waited, 15, "a wait between each two of its runs");
    assert_eq!(pictures.held_bytes(), u64::from(SIDE * SIDE) * TILE_BYTES);
    drop(kept);
}

// A hold keeps no picture a page does not hold: its chain is run in part, a
// run at a time, and nothing is kept under its number; one a page does hold
// is run whole and kept, though the output is cut for another's.
#[test]
fn a_hold_keeps_no_picture_a_page_does_not_hold() {
    let laying = laying();
    let holds = HeldChains::default();
    let narrow = TileRect { x0: 0, y0: 0, columns: 2, rows: 1 };
    let chains = [
        Chained { held: Some((&holds, 5)), ..unheld(across()) },
        Chained { held: Some((&holds, 6)), rect: narrow, ops: vec![unheld(blurred()).ops.remove(1)] },
    ];
    let steps = [
        row(0, (0, 0), WHOLE, NORMAL),
        chained(row(1, (0, 0), 50000, NORMAL), 1),
        chained(row(1, (0, 0), 50000, SCREEN), 0),
    ];
    let bare = [unheld(chains[0].ops.clone()), Chained { held: None, rect: narrow, ops: chains[1].ops.clone() }];
    let whole = laying.widest(&bare, &steps, None);
    assert_eq!(RECT.tiles(), 6, "⛔premise");
    for _ in 0..2 {
        assert!(laying.over(&TILES, (&chains, &steps), None, at_once(4)).as_ref() == Some(&whole));
        assert_eq!([5, 6].map(|id| holds.bytes_of(id) > 0), [false, true]);
    }
    assert!(laying.over(&TILES, (&chains, &steps), None, at_once(6)).as_ref() == Some(&whole));
    assert!(holds.bytes_of(5) > 0);
}

// 🚨A hold keeps what holds more as it runs than is held together at once
// too: its chain is run a run of its tiles at a time, to the bytes it puts
// all at once, and by the first alone that lays it — a row's, a folder's
// whose rows are chained and masked themselves, and a float's.
#[test]
fn a_hold_keeps_what_is_put_a_run_at_a_time() {
    let engine = an_engine_of_its_own();
    let composite = Composite::new(&engine).expect("compile the composite");
    let laying = Laying::on(&engine, &[((-1, -7), (4, 16)), ((0, 0), (2, 1)), ((-1, -1), (4, 4))]);
    let wide = TileRect { x0: -1, y0: -7, columns: 4, rows: 16 };
    let masks = [chained(row(2, (4, -3), 50000, NORMAL), 1)];
    let by = Op::Mix { mix: 40000, against: Against::Head, by: Some(MapTiles::Drawn(&masks)) };
    let holds = HeldChains::default();
    let chains = |held: Option<u32>| {
        let held = held.map(|id| (&holds, id));
        [Chained { ops: [blurred_over(wide), vec![by.clone()]].concat(), rect: wide, held }, unheld(across())]
    };
    let (base, inside) = (row(1, (0, 0), WHOLE, NORMAL), [row(0, (0, 0), WHOLE, NORMAL), chained(row(2, (3, -2), 50000, MULTIPLY), 1)]);
    let folder = |close: Step| [&[base, Step::Open][..], &inside, &[close]].concat();
    let scenes = [
        ("a row's", vec![base, chained(row(0, (0, 0), 50000, SCREEN), 0)]),
        ("a folder's", folder(chained(close(40000, MULTIPLY, None), 0))),
        ("a float's", folder(closed_as_a_row(Over::Chain(0), pose("turn")))),
    ];
    let holds_at_once = chains(None)[0].holds();
    for ((name, steps), id) in scenes.into_iter().zip([0, 5, 10]) {
        let laid_by = |held, (together, light)| {
            let (chains, budget) = (chains(held), Budget { together, light, ..composite.widest() });
            let mut out = None;
            let waited = engine.on_thread(|| {
                let waited = gpu_engine_waits_here();
                out = composite.run(&engine, &laying.plan(&chains, &steps, None), &TILES, NO_EDGE, budget);
                gpu_engine_waits_here() - waited
            });
            (waited, read_buffer(&engine, &out.expect("run").out))
        };
        let laid = |held, together| laid_by(held, (together, together));
        let whole = laid(None, u64::MAX);
        assert_eq!(whole.0, 0, "⛔premise: {name} is run at once");
        let first = laid(Some(id), holds_at_once - 1);
        assert!(first.0 > 0 && first.1 == whole.1, "{name}: {} waits", first.0);
        assert!(holds.bytes_of(id) >= wide.tiles() * TILE_BYTES, "{name}");
        assert!(laid(Some(id), holds_at_once - 1) == whole, "{name}: what is kept is laid, and nothing run");
        // A half of it, nine of its sixteen rows with what they read, holds
        // no more than this alone, and more than it leaves beside what is
        // kept.
        let beside = laid(Some(id + 3), holds_at_once * 9 / 16 + wide.tiles() - 1);
        assert!(beside.0 > first.0 && beside.1 == whole.1, "{name}: {} waits and {}", beside.0, first.0);
        assert!(holds.bytes_of(id + 3) > 0, "{name}");
        // At once where it holds no more, and kept by none where its runs
        // would hold more than is left beside what is kept.
        assert!(laid(Some(id + 1), holds_at_once) == whole && holds.bytes_of(id + 1) > 0, "{name}");
        assert!(laid(Some(id + 2), wide.tiles() + 20).1 == whole.1 && holds.bytes_of(id + 2) == 0, "{name}");
        // And in runs where it holds more than is light, though not too
        // much: its halves ask an eighth over it.
        let light = laid_by(Some(id + 4), (holds_at_once, holds_at_once - 1));
        assert!(light.0 > 0 && light.1 == whole.1 && holds.bytes_of(id + 4) > 0, "{name}: {} waits", light.0);
    }
}

// A round run for what its chains read is run so too: a run at a time, each
// chain of it kept as where all of it is run at once.
#[test]
fn a_round_for_its_chains_alone_is_run_a_run_at_a_time() {
    let engine = an_engine_of_its_own();
    let composite = Composite::new(&engine).expect("compile the composite");
    let laying = Laying::on(&engine, &[((0, 0), (1, 1)), ((0, 0), (1, 1)), ((-1, -1), (4, 4))]);
    let holds = HeldChains::default();
    let narrow = TileRect { x0: 0, y0: 0, columns: 2, rows: 1 };
    // The last tile's alone, which no run before the last asks of.
    let last = TileRect { x0: 1, y0: 1, columns: 1, rows: 1 };
    let held = |id, rect| Chained { held: Some((&holds, id)), rect, ops: across_over(rect) };
    let chains = [unheld(across()), held(6, narrow), held(7, last)];
    let steps = [0, 1, 2].map(|chain| chained(row(2, (0, 0), WHOLE, NORMAL), chain));
    let side = 2 * TILE as i32;
    let plan = laying.plan(&chains, &steps, None);
    let waits = || engine.on_thread(|| gpu_engine_waits_here());
    let ran = |budget| {
        let waited = waits();
        composite.run_chains(&engine, &plan, [0, 0, side, side], budget).map(|()| waits() - waited)
    };
    assert!(ran(at_once(2)).is_none() && [6, 7].map(|id| holds.bytes_of(id)) == [0; 2], "a tile asks three of the first");
    let runs = within(&plan, &TILES, at_once(3)).expect("in runs").len() as u64;
    assert!(runs > 1, "⛔premise: cut");
    assert_eq!(ran(one_in_the_queue(&plan, &TILES, at_once(3))), Some(runs - 1), "a wait between each two");
    assert_eq!([6, 7].map(|id| holds.bytes_of(id) > 0), [true; 2]);
}

/// The tiles run of each step of `steps` for the output `tiles`: (column,
/// row, columns, rows).
fn run_of(chains: &[Chained], steps: &[Step], tiles: &[(i32, i32)]) -> Vec<Option<(i32, i32, u32, u32)>> {
    let laying = laying();
    let parts = parts_of(&laying.plan(chains, steps, None), tiles, holding_at_most(usize::MAX, u64::MAX));
    let rect = |part: &Asked| {
        let TileRect { x0, y0, columns, rows } = part.rect();
        (x0, y0, columns, rows)
    };
    parts.iter().map(|part| part.as_ref().map(rect)).collect()
}

// Only what the output's tiles ask is run: a chained row the tiles its blur
// reads round them, a row in a folder those its folder's blur reads besides
// — through the row's own shift —, and one the output reads none of nothing;
// a step that is not run first is asked nothing here.
#[test]
fn a_step_is_run_over_the_tiles_its_output_asks() {
    let chains = [unheld(across())];
    let alone = chained(row(1, (0, 0), WHOLE, NORMAL), 0);
    assert_eq!(run_of(&chains, &[alone], &[(1, 1)]), [Some((0, 1, 2, 1))]);
    let shifted = |by| chained(row(1, by, WHOLE, NORMAL), 0);
    // Tile (1, 1)'s first pixel is (128, 128); the blur reads 5 to its left.
    assert_eq!(run_of(&chains, &[shifted((-5, 0))], &[(1, 1)]), [Some((1, 1, 1, 1))]);
    assert_eq!(run_of(&chains, &[shifted((-4, 1))], &[(1, 1)]), [Some((0, 0, 2, 2))]);
    let folder = [Step::Open, shifted((-9, 0)), alone, chained(close(WHOLE, NORMAL, None), 0)];
    let asked = run_of(&chains, &folder, &[(1, 1)]);
    assert_eq!(asked, [None, Some((0, 1, 2, 1)), Some((0, 1, 2, 1)), Some((0, 1, 2, 1))]);
    let nearer = [Step::Open, shifted((-10, 0)), close(WHOLE, NORMAL, None)];
    assert_eq!(run_of(&chains, &nearer, &[(1, 1)]), [None, Some((1, 1, 1, 1)), None]);
    assert_eq!(run_of(&chains, &[shifted((900, 0)), alone], &[(1, 1)]), [None, Some((0, 1, 2, 1))]);
    assert_eq!(run_of(&chains, &[alone], &[]), [None]);
}

// A folder a hold keeps, with nothing of it asked, is left out alone: the
// folder it lies in is laid as without it.
#[test]
fn a_kept_folder_nothing_is_asked_of_leaves_the_one_round_it() {
    let laying = laying();
    let held = HeldChains::default();
    let chains = [Chained { held: Some((&held, 3)), ..unheld(across()) }];
    let base = row(0, (0, 0), WHOLE, NORMAL);
    // Its own rows past the kept one's rectangle, on tile (2, 0).
    let beyond = row(1, (256, 0), WHOLE, NORMAL);
    let kept = [Step::Open, row(2, (0, 0), WHOLE, NORMAL), chained(close(WHOLE, NORMAL, None), 0)];
    let folder = |inside: &[Step]| [&[base, Step::Open, beyond][..], inside, &[close(40000, SCREEN, None)]].concat();
    let on = |tile, steps: &[Step]| {
        laying.over(&[tile], (&chains, steps), None, rig().composite.widest()).expect("composite")
    };
    let bare = on((2, 0), &[base]);
    let without = on((2, 0), &folder(&[]));
    assert!(without != bare, "⛔premise: the folder shows there");
    on((0, 0), &folder(&kept));
    assert!(held.bytes_of(3) > 0, "⛔premise: the folder in it is kept");
    assert!(on((2, 0), &folder(&kept)) == without);
}

// A buffer closed as a row draws of its own tiles those its output reads
// through its pose, and what lies in it is asked for those alone; one
// closed as a row of a homography, which bounds no read, all of them.
#[test]
fn a_buffer_closed_as_a_row_asks_its_rows_for_what_its_output_reads() {
    let chains = [unheld(across())];
    let wide = TileRect { x0: -4, y0: -4, columns: 9, rows: 9 };
    let within = |map, tile| {
        let posed = closed_as_a_row(Over::Tiles(wide), map);
        run_of(&chains, &[Step::Open, chained(row(1, (0, 0), WHOLE, NORMAL), 0), posed], &[tile])
    };
    // Moved four pixels left, it is read from the fourth on, and the blur of
    // what lies in it five before that.
    let one = Some((1, 1, 2, 1));
    assert_eq!(within(ResampleMap::moved(-4, 0), (1, 1)), [None, Some((0, 1, 2, 1)), one]);
    assert_eq!(within(ResampleMap::moved(-5, 0), (1, 1)), [None, Some((1, 1, 1, 1)), one]);
    // The turn reads x 0 to 139 and y −20 to 118 for the output's first
    // tile, and a tent's reach round them.
    assert_eq!(within(pose("turn"), (0, 0))[2], Some((-1, -1, 3, 3)));
    let whole = |rect: TileRect| Some((rect.x0, rect.y0, rect.columns, rect.rows));
    assert_eq!(within(pose("tilt"), (0, 0)), [None, whole(RECT), whole(wide)]);
}

// A step nothing is asked of is left out with what lies in it: a chain that
// would fail — a step under a hold that keeps none — runs for no one, and a
// hold is given nothing to keep. A read a step run apart waits for is run
// all the same, in a folder nothing is asked of too.
#[test]
fn a_step_nothing_is_asked_of_is_left_out_but_for_a_read_the_host_waits_for() {
    let laying = laying();
    let (held, read) = (HeldChains::default(), ChainRead::default());
    let reading = Op::Read { read: read.clone(), rows: vec![], map: None, unrounded: false };
    let chains = [
        unheld([across(), vec![Op::Held]].concat()),
        Chained { held: Some((&held, 3)), ..unheld(across()) },
        unheld(vec![reading]),
    ];
    let base = row(0, (0, 0), WHOLE, NORMAL);
    let off = |chain| chained(row(1, (900, 0), WHOLE, NORMAL), chain);
    let buffer = [Step::Open, off(2), off(0), chained(close(WHOLE, NORMAL, None), 0)];
    let steps = [&[base, off(0), off(1)][..], &[Step::Open, off(2), close(WHOLE, NORMAL, None)]].concat();
    let bare = laying.widest(&[], &[base], None);
    assert!(laying.widest(&chains, &steps, None) == bare, "nothing of them shows");
    assert_eq!(held.bytes_of(3), 0, "the hold was given nothing");
    assert!(read.kept().is_some(), "the read is kept");
    let shown = [&[base][..], &[Step::Open, row(1, (0, 0), WHOLE, NORMAL), chained(close(WHOLE, NORMAL, None), 1)]].concat();
    assert!(laying.widest(&chains, &shown, None) != bare && held.bytes_of(3) > 0, "⛔premise: asked, it is kept");
    // The folder's own chain fails where it is asked, and is over tiles
    // none of the output's are of.
    let elsewhere = laying.over(&[(40, 40)], (&chains, &[&[base][..], &buffer].concat()), None, rig().composite.widest());
    assert!(elsewhere.is_some_and(|bytes| bytes.iter().take(TILE_BYTES as usize).all(|&byte| byte == 0)));
}
