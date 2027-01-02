//! A lens blur by its spectrum against the gather's own, on a real GPU.

use std::time::Instant;

use super::super::super::pictures::{Blurred, pattern, tiles};
use super::*;
use crate::kernels::plugin::GivenUp;
use crate::testing::first_engine;

/// A hexagon with its corners rounded, turned a little.
fn an_iris() -> Iris {
    let r3 = 3f64.sqrt() / 2.0;
    Iris { sides: 6, roundness: 0.4, aspect: 1.3, turn: [0.8, 0.6], half_side: [r3, 0.5], side: [0.5, r3] }
}

fn a_lens(radius: f64) -> Lens {
    Lens {
        iris: an_iris(),
        radius,
        fringe: 0.0,
        softness: 0.0,
        colours: [1.0; 3],
        light: Light::STORED,
        paper: None,
    }
}

fn over(width: u32, height: u32) -> (TileRect, [i32; 4]) {
    let tile = crate::kernels::composite::TILE;
    let rect = TileRect { x0: 0, y0: 0, columns: width.div_ceil(tile), rows: height.div_ceil(tile) };
    (rect, [0, 0, width as i32, height as i32])
}

#[test]
fn it_puts_what_the_gather_puts() {
    let engine = first_engine();
    let blur = LensBlur::new(engine);
    let (rect, picture) = over(700, 500);
    let tiles = tiles(engine, rect, pattern);
    let boosted = Light { gain: 30.0, threshold: 0.4, saturation: 0.5, linear: true, preserves: 0.5 };
    let own = [10, 20, 640, 470];
    for (name, lens) in [
        ("plain", a_lens(40.0)),
        ("small", a_lens(1.0)),
        ("pushed", Lens { fringe: 300.0, ..a_lens(33.0) }),
        ("lit", Lens { light: boosted, fringe: 500.0, ..a_lens(60.0) }),
        ("parted", Lens { colours: [1.0, 0.9, 0.8], ..a_lens(25.0) }),
        ("soft", Lens { softness: 0.4, light: boosted, ..a_lens(50.0) }),
        ("repeats", Lens { paper: Some(Paper { rect: own, edge: Edge::Repeat }), ..a_lens(30.0) }),
        ("mirrors", Lens { paper: Some(Paper { rect: own, edge: Edge::Reflect }), ..a_lens(30.0) }),
        ("wraps", Lens { paper: Some(Paper { rect: own, edge: Edge::Wrap }), softness: 0.3, ..a_lens(30.0) }),
    ] {
        let by = |way| {
            ONLY.set(Some(way));
            let out = blur.run(engine, (&tiles, rect, [Hands::Tiles; 2]), picture, &lens, None);
            Blurred::read(engine, rect, &out.expect("blur"))
        };
        let (want, got) = (by(By::Rows), by(By::Spectrum));
        let off = want.words.iter().zip(&got.words).filter(|(a, b)| a != b).count();
        let first = want.words.iter().zip(&got.words).position(|(a, b)| a != b);
        let told = first.map(|at| (at, format!("{:08x} {:08x}", want.words[at], got.words[at])));
        assert!(want.words.iter().any(|&word| word != 0));
        assert_eq!(off, 0, "{name}: {told:?}");
    }
}

/// A block of every side, across and down, puts the same: each length of a
/// line has steps of its own.
#[test]
fn blocks_of_every_side_put_the_same() {
    let engine = first_engine();
    let blur = LensBlur::new(engine);
    let lens = a_lens(90.0);
    let laid = blur.table.run(engine, (an_iris(), &[1.0]), lens.radius, None);
    let far = laid.expect("table").reach as i32;
    let [narrow, middling, wide] = SIDES.map(|side| side as i32 - 2 * far);
    for (width, height) in [(narrow, narrow), (middling, narrow), (narrow, middling), (wide, narrow), (narrow, wide)] {
        let sides = [width, height].map(|side| (side + 2 * far) as u32);
        let laid = Blocks::over([0, 0, width, height], far, 1).expect("blocks");
        assert_eq!(laid.0.iter().map(|(sides, _)| *sides).collect::<Vec<_>>(), [sides], "⛔premise");
        let (rect, picture) = over(width as u32, height as u32);
        let tiles = tiles(engine, rect, pattern);
        let by = |way| {
            ONLY.set(Some(way));
            let out = blur.run(engine, (&tiles, rect, [Hands::Tiles; 2]), picture, &lens, None);
            Blurred::read(engine, rect, &out.expect("blur"))
        };
        assert!(by(By::Rows).words == by(By::Spectrum).words, "{sides:?}");
    }
}

/// What a circle puts is cut into blocks that put each pixel of it once, none
/// read past its block, by the fewest points.
#[test]
fn a_circle_is_cut_into_the_fewest_points() {
    for (put, far) in [
        ([0, 0, 2340, 1654], 151),
        ([0, 0, 2340, 1654], 21),
        ([-30, 7, 400, 300], 40),
        ([0, 0, 7680, 4320], 501),
        ([5, 5, 6, 6], 1),
    ] {
        let laid = Blocks::over(put, far, 1).expect("blocks");
        let blocks: Vec<([u32; 2], Block)> =
            laid.0.iter().flat_map(|(sides, blocks)| blocks.iter().map(|&block| (*sides, block))).collect();
        assert_eq!(blocks.iter().map(|(_, block)| pixels_of(block.puts)).sum::<u64>(), pixels_of(put));
        for &(sides, Block { first, puts }) in &blocks {
            assert_eq!(inside(puts, put), puts);
            for axis in [0, 1] {
                assert_eq!(first[axis], puts[axis] - far);
                assert!(puts[axis + 2] + far <= first[axis] + sides[axis] as i32, "{put:?} {far}");
            }
            for &(_, other) in blocks.iter().filter(|(_, other)| other.puts != puts) {
                let both = inside(puts, other.puts);
                assert!(both[0] >= both[2] || both[1] >= both[3], "{puts:?} and {:?}", other.puts);
            }
        }
    }
    let canvas = |far| {
        let laid = Blocks::over([0, 0, 2340, 1654], far, 1).expect("blocks");
        laid.0.iter().map(|(sides, blocks)| (*sides, blocks.len())).collect::<Vec<_>>()
    };
    assert_eq!(canvas(21), [([512, 512], 20)]);
    // A block and a sliver across: the sliver by the least of them that takes it.
    assert_eq!(canvas(151), [([2048, 2048], 1), ([1024, 2048], 1)]);
    assert_eq!(Blocks::over([0, 0, 10, 10], 1024, 1), None, "no block is as large");
}

/// 🚨A LARGE CIRCLE GOES BY ITS SPECTRUM AND A SMALL ONE BY ITS ROWS, one a
/// blur map names by its rows, and one whose points no binding holds.
#[test]
fn the_way_that_costs_the_least_is_gone() {
    let engine = first_engine();
    let blur = LensBlur::new(engine);
    let goes = |radius: f64, colours: u32, mapped: bool, room: u64| {
        let laid = blur.table.run(engine, (an_iris(), &[1.0, 0.9, 0.8][..colours as usize]), radius, None);
        let circle = Circle { laid: laid.expect("table"), fringe: 0 };
        blur.goes_by(&circle, [0, 0, 2340, 1654], (colours, mapped), room)
    };
    assert_eq!(goes(10.0, 1, false, u64::MAX), By::Rows);
    assert_eq!(goes(150.0, 1, false, u64::MAX), By::Spectrum);
    assert_eq!(goes(30.0, 3, false, u64::MAX), By::Spectrum, "three circles' rows");
    assert_eq!(goes(150.0, 1, true, u64::MAX), By::Rows);
    assert_eq!(goes(150.0, 1, false, 1 << 20), By::Rows);
}

/// What either way costs, all of it: an iris turned for each colour it is
/// cut of, and the sums a gather reads, made first.
#[test]
fn what_a_way_costs_is_all_it_does() {
    let put = [0, 0, 600, 400];
    let one = Turning::of(put, 24, 1).expect("a block as large");
    let three = Turning { colours: 3, ..one.clone() };
    assert!(three.charges() > one.charges());
    let rows_alone = 600 * 400 * 700;
    assert!(one.gathered(700) > rows_alone);
}

/// A device slower than a chunk's budget a block is handed its lines a part
/// at a time, and puts the same.
#[test]
fn a_slow_device_turns_a_block_a_part_at_a_time() {
    let engine = first_engine();
    let blur = LensBlur::new(engine);
    let (rect, picture) = over(700, 500);
    let tiles = tiles(engine, rect, pattern);
    let lens = a_lens(40.0);
    let handed = (&tiles, rect, [Hands::Tiles; 2]);
    ONLY.set(Some(By::Spectrum));
    let taken = |pace: Pace| {
        let laid = blur.gathering(engine, handed, picture, (&lens, None), (room(engine), pace), (None, &GivenUp::NEVER));
        laid.expect("laid").pieces.len()
    };
    let pace = Pace::new(0.0, CHUNK_BUDGET.as_secs_f64() / 5e8);
    assert_eq!(taken(Pace::new(0.0, 0.0)), 1);
    assert!(taken(pace) > 20, "{}", taken(pace));
    let run = |pace| Blurred::read(engine, rect, &blur.run_in(engine, handed, picture, (&lens, None), (room(engine), pace)).expect("blur"));
    assert!(run(pace).words == run(Pace::new(0.0, 0.0)).words);
}

/// Of more lines than one, no dispatch costs more than a chunk may: the
/// screen waits for the whole of one a device is handed.
#[test]
fn a_dispatch_of_many_lines_is_within_a_chunk() {
    let put = [0, 0, 700, 500];
    let block = Turning::of(put, 40, 3).expect("a block as large");
    let pixel = CHUNK_BUDGET.as_secs_f64() / 2e7;
    let whole = block.turns(Pace::new(0.0, 0.0), Some(put));
    let cut = block.turns(Pace::new(0.0, pixel), Some(put));
    assert!(cut.len() > whole.len());
    for turn in &cut {
        let within = turn.charges() as f64 * pixel <= CHUNK_BUDGET.as_secs_f64();
        assert!(within || turn.groups.0 * turn.groups.1 == 1 || (turn.pass == Pass::Stored && turn.groups.1 == 1));
    }
}

/// 🔬Each radius's gather and spectrum over a new project's canvas, the
/// middle of five, what the device's clock says of each dispatch, and which
/// is gone by.
#[test]
#[ignore = "measures the device: run by hand"]
fn what_a_radius_takes_either_way() {
    let engine = first_engine();
    let blur = LensBlur::new(engine);
    let (rect, picture) = over(2340, 1654);
    let tiles = tiles(engine, rect, pattern);
    let pace = Pace::of(engine).expect("pace");
    println!("SPECTRUM {pace:?}");
    let began = Instant::now();
    drop(Spectrum::new(engine));
    println!("SPECTRUM its kernels made again in {} ms", began.elapsed().as_millis());
    for (width, height) in [(2340, 1654), (3840, 2160), (7680, 4320)] {
        let (rect, picture) = over(width, height);
        let tiles = engine.spares.of(engine, Hands::Tiles.bytes(rect));
        for radius in [20.0, 50.0, 150.0, 500.0] {
            for way in [By::Rows, By::Spectrum] {
                ONLY.set(Some(way));
                let handed = (tiles.buffer(), rect, [Hands::Tiles; 2]);
                let lens = a_lens(radius);
                let laid = blur.gathering(engine, handed, picture, (&lens, None), (room(engine), pace), (None, &GivenUp::NEVER));
                let Some(laid) = laid else {
                    println!("SPECTRUM {width}x{height} {radius} {way:?}: not laid");
                    continue;
                };
                let kept = laid.planes.iter().chain(laid._between.iter().flatten());
                let bytes: u64 = kept.map(|lent| lent.buffer().size()).sum();
                println!(
                    "SPECTRUM {width}x{height} {radius} {way:?}: {} MB beside the picture's, {} submits, {} budgets",
                    bytes >> 20,
                    laid.pieces.len(),
                    laid.share
                );
            }
        }
    }
    ONLY.set(None);
    for radius in [20.0, 30.0, 40.0, 50.0, 100.0, 150.0, 300.0, 500.0] {
        let lens = a_lens(radius);
        let run = || drop(blur.run(engine, (&tiles, rect, [Hands::Tiles; 2]), picture, &lens, None).expect("blur"));
        let middle = || {
            run();
            let mut took: Vec<f64> = (0..5)
                .map(|_| {
                    let started = Instant::now();
                    run();
                    crate::testing::done_here(engine).expect("done");
                    started.elapsed().as_secs_f64() * 1000.0
                })
                .collect();
            took.sort_by(f64::total_cmp);
            took[2]
        };
        // SAFETY: the engine is live through the calls, and the buffer holds
        // what it is said to.
        let clocked = || unsafe {
            crate::device::gpu_engine_timed(engine, true);
            run();
            crate::testing::done_here(engine).expect("done");
            let mut told = vec![0u8; 1 << 16];
            let length = crate::device::gpu_engine_took(engine, told.as_mut_ptr(), told.len());
            crate::device::gpu_engine_timed(engine, false);
            let told = String::from_utf8_lossy(&told[..length.min(told.len())]).into_owned();
            let micros = |line: &str| line.split("micros=").nth(1)?.split(' ').next()?.parse::<u64>().ok();
            told.lines().filter(|line| line.starts_with("gpu ")).filter_map(micros).sum::<u64>()
        };
        let recorded = || {
            let once = || {
                let handed = (&tiles, rect, [Hands::Tiles; 2]);
                let began = Instant::now();
                let laid = blur.gathering(engine, handed, picture, (&lens, None), (room(engine), pace), (None, &GivenUp::NEVER));
                let mut laid = laid.expect("laid");
                while laid.goes_on() {
                    laid.submit_next(engine);
                }
                let took = began.elapsed().as_secs_f64() * 1000.0;
                crate::testing::done_here(engine).expect("done");
                took
            };
            (0..9).map(|_| once()).fold(f64::INFINITY, f64::min)
        };
        let mut say = format!("SPECTRUM radius {radius}");
        for (name, way) in [("rows", Some(By::Rows)), ("spectrum", Some(By::Spectrum)), ("reckoned", None)] {
            ONLY.set(way);
            say += &format!(" · {name} {:.1} ms, {:.2} to record, gpu {} us", middle(), recorded(), clocked());
        }
        println!("{say}");
    }
}
