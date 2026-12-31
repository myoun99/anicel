//! A lens blur by its spectrum against the gather's own, on a real GPU.

use std::time::Instant;

use super::super::super::pictures::{Blurred, pattern, tiles};
use super::*;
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
    let (gather, spectrum) = (LensBlur::new(engine), Spectrum::new(engine, false));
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
        let handed = (&tiles, rect, [Hands::Tiles; 2]);
        let want = Blurred::read(engine, rect, &gather.run(engine, handed, picture, &lens, None).expect("gather"));
        let got = Blurred::read(engine, rect, &spectrum.run(engine, handed, picture, &lens).expect("spectrum"));
        let off = want.words.iter().zip(&got.words).filter(|(a, b)| a != b).count();
        let first = want.words.iter().zip(&got.words).position(|(a, b)| a != b);
        let told = first.map(|at| (at, format!("{:08x} {:08x}", want.words[at], got.words[at])));
        assert!(want.words.iter().any(|&word| word != 0));
        assert_eq!(off, 0, "{name}: {told:?}");
    }
}

/// 🔬Each radius's gather and spectrum over a new project's canvas, the
/// middle of five.
#[test]
#[ignore = "measures the device: run by hand"]
fn what_a_radius_takes_either_way() {
    let engine = first_engine();
    let (gather, spectrum) = (LensBlur::new(engine), Spectrum::new(engine, false));
    let own_tables = Spectrum::new(engine, true);
    let (rect, picture) = over(2340, 1654);
    let tiles = tiles(engine, rect, pattern);
    let handed = (&tiles, rect, [Hands::Tiles; 2]);
    let middle = |run: &dyn Fn()| {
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
    for radius in [20.0, 50.0, 100.0, 150.0, 300.0, 500.0] {
        let lens = a_lens(radius);
        // SAFETY: the engine is live through the calls, and the buffer holds
        // what it is said to.
        let clocked = |run: &dyn Fn()| unsafe {
            crate::device::gpu_engine_timed(engine, true);
            run();
            crate::testing::done_here(engine).expect("done");
            let mut told = vec![0u8; 1 << 16];
            let length = crate::device::gpu_engine_took(engine, told.as_mut_ptr(), told.len());
            crate::device::gpu_engine_timed(engine, false);
            for line in String::from_utf8_lossy(&told[..length.min(told.len())]).lines() {
                if line.starts_with("gpu ") {
                    println!("SPECTRUM {radius} {}", line.rsplit(['/', '\\']).next().unwrap_or(line));
                }
            }
        };
        let by_rows = middle(&|| drop(gather.run(engine, handed, picture, &lens, None).expect("gather")));
        let by_spectrum = middle(&|| drop(spectrum.run(engine, handed, picture, &lens).expect("spectrum")));
        println!("SPECTRUM radius {radius} · gather {by_rows:.1} ms · spectrum {by_spectrum:.1} ms");
        clocked(&|| drop(gather.run(engine, handed, picture, &lens, None).expect("gather")));
        clocked(&|| drop(spectrum.run(engine, handed, picture, &lens).expect("spectrum")));
        if radius == 150.0 {
            println!("SPECTRUM {radius}, its tables each invocation's own");
            clocked(&|| drop(own_tables.run(engine, handed, picture, &lens).expect("spectrum")));
        }
    }
}
