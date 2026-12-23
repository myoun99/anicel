//! What of each step a walk runs before it lays a plan ([`parts_of`]): what
//! its tiles ask of it, worked back through poses, chains and buffers — the
//! same bytes on every tile as where all of it is asked, on a real GPU.

use super::chained_tests::{Laying, RECT, TILES, across, at_a_mix, blurred, close, closed_as_a_row};
use super::held::HeldChains;
use super::parts::{Asked, parts_of};
use super::tests::{chained, pose, rig, row, with_map};
use super::{Over, Step, TILE_BYTES, WHOLE};
use crate::kernels::blend::mode::{MULTIPLY, NORMAL, SCREEN};
use crate::kernels::chain::{Against, ChainRead, Chained, MapTiles, Op};
use crate::kernels::effects::blur::TileRect;
use crate::kernels::shared::ResampleMap;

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

/// The tiles run of each step of `steps` for the output `tiles`: (column,
/// row, columns, rows).
fn run_of(chains: &[Chained], steps: &[Step], tiles: &[(i32, i32)]) -> Vec<Option<(i32, i32, u32, u32)>> {
    let laying = laying();
    let parts = parts_of(&laying.plan(chains, steps, None), tiles);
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
