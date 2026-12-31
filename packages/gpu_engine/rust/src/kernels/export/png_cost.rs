//! What a still's rows cost the GPU under a PNG's filters (card an-exports-
//! png-pass-reads-a-pixel-thirty-times, 2026-12-30): a measurement, no test
//! — it asserts nothing, prints what it timed, and no run of the suite takes
//! it. By name, in release, on the machine asked about:
//!
//! `cargo test --release -p gpu_engine --lib -- --ignored --nocapture what_a_pngs_rows_cost`
//!
//! At a film's size and at twice it: a picture see-through all over, whose
//! every pixel is made straight; one opaque all over, as a picture on paper
//! is, whose pixels are themselves; and the opaque one's three bytes a pixel,
//! as an export on paper hands them on. The pass alone, by the GPU's own
//! clock where the device has one: ⛔not with its reading back, which on the
//! Galaxy Tab takes longer than the pass and hides it.

use std::time::Instant;

use super::Picture;
use super::tests::{Rig, frame, rig};
use crate::device::GpuClock;

const SIZES: [Picture; 2] = [Picture { width: 1920, height: 1080 }, Picture { width: 3840, height: 2160 }];

/// Runs nobody times, then those told of.
const WARM: usize = 12;
const TIMES: usize = 25;

#[test]
#[ignore = "a measurement: by name, in release, with --ignored --nocapture"]
fn what_a_pngs_rows_cost() {
    let Rig { engine, png, over_ground, .. } = rig();
    let info = engine.adapter.get_info();
    println!("png cost: {} ({:?})", info.name, info.backend);
    for picture in SIZES {
        // Bands of flat colour and slow ramps, as a cel's fills and washes
        // lie.
        let drawn = |x: u32, y: u32| (x / 96 * 37 + y / 40 * 11) & 0x7f | (x + y) / 24 % 128 << 8 | (y / 9 % 128) << 16;
        let sheer = frame(picture.width, picture.height, move |x, y| drawn(x, y) | 0x80 + (x / 7 + y) % 0x7f << 24);
        let whole = frame(picture.width, picture.height, move |x, y| drawn(x, y) | 0xff << 24);
        let packed = over_ground.run(engine, &whole, picture, [255; 3], None).expect("three bytes a pixel");
        let mut runs: [(&str, Box<dyn Fn()>); 3] = [
            ("see-through", Box::new(|| drop(png.rgba(engine, &sheer, picture).expect("rows")))),
            ("opaque", Box::new(|| drop(png.rgba(engine, &whole, picture).expect("rows")))),
            ("opaque, three bytes", {
                let held = picture.pixels() * 3;
                Box::new(move || drop(png.packed(engine, (packed.buffer(), held), picture, 3).expect("rows")))
            }),
        ];
        let mut times = [(); 3].map(|()| Vec::with_capacity(TIMES));
        for at in 0..WARM + TIMES {
            for ((_, run), times) in runs.iter_mut().zip(&mut times) {
                let started = Instant::now();
                let clock = GpuClock::start(engine);
                run();
                engine.wait().expect("wait for the GPU");
                let whole = started.elapsed();
                let took = clock.and_then(|clock| clock.elapsed(engine)).unwrap_or(whole);
                if at >= WARM {
                    times.push(took.as_secs_f64() * 1e3);
                }
            }
        }
        for ((name, _), times) in runs.iter().zip(&mut times) {
            times.sort_by(f64::total_cmp);
            println!(
                "png cost: {} x {} {name:<20} {:6.2} ms, the least {:6.2}",
                picture.width,
                picture.height,
                times[TIMES / 2],
                times[0],
            );
        }
    }
}
