//! What a frame of a stroke costs the GPU by how close its dabs lie (card
//! F-725, 2026-12-19): a measurement, no test — it asserts nothing, prints
//! what it timed, and no run of the suite takes it. By name, in release, on
//! the machine asked about:
//!
//! `cargo test --release -p gpu_engine --lib -- --ignored --nocapture what_a_frame_of_a_stroke_costs`
//!
//! A line drawn at two thousand pixels a second, a frame of it a pile, at
//! sixty frames a second and at a hundred and twenty: round tips as the
//! app's pens lay them, held at their edge, and a picture tip turned at
//! every dab. Each in dabs as far apart as the app lays them (`dabStrideFor`
//! — a tenth of the size, a quarter of a pixel to one, or 5% of it): one
//! stamp each, as it laid them till F-725, then sweeping the stretch between
//! them in the stamps the app asks for (`stampsLaidFor`: half of what the
//! tip's edge rises over apart, or a hundredth of the size), then in stamps
//! a quarter of a pixel apart — and last a dab a stamp, as close.

use std::collections::HashMap;

use super::blur::{Blurs, Cover};
use super::landing::{Asked, Laid};
use super::mix::{Step, met_by};
use super::stroke::{Mix, Stroke};
use super::tests::{radial, round, table};
use super::{Dab, EVENING_ENTRIES, Paper, Shape, Sweep, Texture, Turn};
use crate::kernels::blend::mode::{MULTIPLY, NORMAL};
use crate::kernels::composite::tests::{Rig, rig};
use crate::device::Encoding;
use crate::kernels::fold::cost::timed;
use crate::kernels::pool::Pool;

/// The pixels a frame of the line runs, at 60 a second and at 120.
const FRAMES: [f64; 2] = [33.3, 16.7];
const SIZES: [f64; 4] = [8.0, 48.0, 100.0, 300.0];
/// The frames of a line, then it starts over on a stroke cleared.
const LINE: usize = 48;

/// Where dab `at` of a line lies, its dabs `step` apart: across the canvas
/// and a little down, off the pixels' grid.
fn centre(at: usize, step: f64) -> [f64; 2] {
    let along = at as f64 * step;
    [400.3 + along * ALONG[0], 400.7 + along * ALONG[1]]
}

const ALONG: [f64; 2] = [0.96, 0.28];

#[test]
#[ignore = "a measurement: by name, in release, with --ignored --nocapture"]
fn what_a_frame_of_a_stroke_costs() {
    let Rig { engine, .. } = rig();
    let info = engine.adapter.get_info();
    println!("pile cost: {} ({:?})", info.name, info.backend);
    let evening = table(&(0..EVENING_ENTRIES).map(|at| (at as f64 / 1024.0).min(1.0) * 0.05).collect::<Vec<_>>());
    let alphas: Vec<u8> = (0..128 * 128u32).map(|at| (at.wrapping_mul(2_654_435_761) >> 24) as u8).collect();
    let picture = Texture::of_alphas(&alphas, [128; 2]).expect("a picture");
    for said in [false, true] {
        for size in SIZES {
            let entries = (size / 2.0 * 16.0) as usize + 32;
            let ramp = |softness: f64| {
                let edge = size / 2.0 + 0.5;
                table(&(0..entries).map(|at| ((edge - at as f64 / 16.0) / softness).clamp(0.0, 1.0)).collect::<Vec<_>>())
            };
            let (hard, soft, whole) = (ramp(1.0), ramp(size / 2.0), table(&vec![1.0; entries]));
            let inner = (size / 2.0 - 0.5).max(0.0);
            let tips = [
                ("hard", radial(&hard, &whole, size / 2.0 + 0.5, inner)),
                ("soft", radial(&soft, &soft, size / 2.0 + 0.5, -1.0)),
            ];
            let stride = (size / 10.0).clamp(0.25, 1.0).max(size * 0.05);
            let swept = |apart: f64| (stride, (stride / apart).ceil() as u32);
            for (tip, rise) in [("hard", 1.0), ("soft", size / 2.0), ("picture", (size / 128.0).max(1.0))] {
                let asked = swept((rise / 2.0).max(size / 100.0));
                for frame in FRAMES {
                    let ms = [(stride, 1), asked, swept(0.25), (0.25, 1)].map(|(step, stamps)| {
                        let a_frame = (frame / step).round() as usize;
                        let line: Vec<Vec<Dab>> = (0..LINE)
                            .map(|at| {
                                (0..a_frame)
                                    .map(|dab| {
                                        let dab = at * a_frame + dab;
                                        let centre = centre(dab, step);
                                        let base = match tips.iter().find(|(name, _)| *name == tip) {
                                            Some((_, profile)) => round(profile, centre),
                                            None => {
                                                let turn = dab as f64 * 2.4;
                                                Dab {
                                                    shape: Shape::Tip { texture: &picture, radius: size / 2.0, across: 0.0, down: 0.0 },
                                                    turn: Turn { cos: libm::cos(turn), sin: libm::sin(turn), roundness: 1.0 },
                                                    ..round(&tips[0].1, centre)
                                                }
                                            }
                                        };
                                        let [left, top, right, bottom] = base.region;
                                        let back = ALONG.map(|along| -along * step);
                                        let sweep = (stamps > 1).then_some(Sweep { back, start_size: 1.0, stamps });
                                        Dab {
                                            region: [left + back[0].floor() as i32, top + back[1].floor() as i32, right, bottom],
                                            edge_held: tip != "picture",
                                            evening: Some(&evening),
                                            flow: 0.6,
                                            sweep,
                                            ..base
                                        }
                                    })
                                    .collect()
                            })
                            .collect();
                        let mut stroke = Stroke::new(engine).expect("a stroke");
                        let mut at = 0;
                        let [ms] = timed([&mut || {
                            if at == LINE {
                                stroke.clear(engine);
                                at = 0;
                            }
                            stroke.pile(engine, &line[at], None, None).expect("a pile");
                            at += 1;
                        }]);
                        (a_frame, stamps, ms)
                    });
                    if said {
                        let [was, asked, quarter, apart] = ms.map(|(dabs, stamps, ms)| format!("{dabs:3}x{stamps:<2} {ms:6.2}"));
                        println!("pile cost: {size:>4} px {tip:<8} {frame:>4} px a frame, ms | one stamp {was} | swept as asked {asked} | by 1/4 {quarter} | dabs by 1/4 {apart}");
                    }
                }
            }
        }
    }
}

/// What a picture tip's own side costs (card a-big-tip-picture-is-kept-at-
/// 256-and-lays-blurred-at-its-own-size, 2026-12-27): its first pile, the
/// texture made from its alphas for it, and a pile after — a dab every
/// twentieth of the size, turned at each, a frame of a line of two thousand
/// pixels a second. Read as its texels, and through its summed table under a
/// box a canvas pixel wide.
///
/// `cargo test --release -p gpu_engine --lib -- --ignored --nocapture what_a_tips_side_costs`
#[test]
#[ignore = "a measurement: by name, in release, with --ignored --nocapture"]
fn what_a_tips_side_costs() {
    let Rig { engine, .. } = rig();
    println!("tip side: {}", engine.adapter.get_info().name);
    let evening = table(&(0..EVENING_ENTRIES).map(|at| (at as f64 / 1024.0).min(1.0) * 0.05).collect::<Vec<_>>());
    let whole = table(&[1.0; 32]);
    let plain = radial(&whole, &whole, 0.5, -1.0);
    for size in [30.0, 100.0, 300.0, 1000.0] {
        for side in [256u32, 512, 1024, 2048] {
            let alphas: Vec<u8> = (0..side * side).map(|at| (at.wrapping_mul(2_654_435_761) >> 24) as u8).collect();
            let said = [false, true].map(|boxed| {
                let made = || if boxed { Texture::summed(&alphas, side) } else { Texture::of_alphas(&alphas, [side; 2]) }.expect("a tip");
                let texels = if boxed { (f64::from(side) / size).max(1.0) } else { 0.0 };
                let step = size * 0.05;
                let a_frame = (FRAMES[0] / step).ceil() as usize;
                let laid = |tip: &Texture, stroke: &mut Stroke, at: usize| {
                    let line: Vec<Dab> = (at * a_frame..(at + 1) * a_frame)
                        .map(|dab| {
                            let turn = dab as f64 * 2.4;
                            let (centre, reach) = (centre(dab, step), size / 2.0 * std::f64::consts::SQRT_2 + 1.0);
                            Dab {
                                region: [centre[0] - reach, centre[1] - reach, centre[0] + reach, centre[1] + reach].map(|edge| edge.floor() as i32),
                                shape: Shape::Tip { texture: tip, radius: size / 2.0, across: texels, down: texels },
                                turn: Turn { cos: libm::cos(turn), sin: libm::sin(turn), roundness: 1.0 },
                                evening: Some(&evening),
                                flow: 0.6,
                                ..round(&plain, centre)
                            }
                        })
                        .collect();
                    stroke.pile(engine, &line, None, None).expect("a pile");
                };
                let (kept, mut stroke, mut at) = (made(), Stroke::new(engine).expect("a stroke"), 0);
                let mut fresh = Stroke::new(engine).expect("a stroke");
                timed([
                    &mut || {
                        fresh.clear(engine);
                        laid(&made(), &mut fresh, 0);
                    },
                    &mut || {
                        if at == LINE {
                            stroke.clear(engine);
                            at = 0;
                        }
                        laid(&kept, &mut stroke, at);
                        at += 1;
                    },
                ])
                .map(|ms| format!("{ms:6.2}"))
            });
            let [[first, after], [summed_first, summed_after]] = said;
            println!("tip side: {size:>4} px, tip {side:>4} a side, ms | texels: first {first} after {after} | summed: first {summed_first} after {summed_after}");
        }
    }
}

/// What a paper costs a step of a stroke, by how long the stroke is (card
/// an-imported-brushs-paper-lies-on-the-whole-stroke, 2026-12-31): none, one
/// each dab meets, and one the whole stroke takes once — a step of a stroke
/// begun anew every twelve, and of one that has gone over the same line
/// since it began.
///
/// `cargo test --release -p gpu_engine --lib -- --ignored --nocapture what_a_paper_over_a_stroke_costs`
#[test]
#[ignore = "a measurement: by name, in release, with --ignored --nocapture"]
fn what_a_paper_over_a_stroke_costs() {
    let Rig { engine, .. } = rig();
    println!("paper over: {}", engine.adapter.get_info().name);
    let alphas: Vec<u8> = (0..256 * 256u32).map(|at| (at.wrapping_mul(2_654_435_761) >> 24) as u8).collect();
    let grain = Texture::of_alphas(&alphas, [256; 2]).expect("a paper");
    for size in [10.0, 48.0, 300.0] {
        let entries = (size / 2.0 * 16.0) as usize + 32;
        let edge = size / 2.0 + 0.5;
        let ramp: Vec<f64> = (0..entries).map(|at| (edge - at as f64 / 16.0).clamp(0.0, 1.0)).collect();
        let (hard, whole) = (table(&ramp), table(&vec![1.0; entries]));
        let tip = radial(&hard, &whole, edge, (size / 2.0 - 0.5).max(0.0));
        let step = (size * 0.05).max(1.0);
        let a_frame = (FRAMES[1] / step).ceil() as usize;
        for (paper, over) in [("none", None), ("each dab", Some(None)), ("once", Some(Some(1.0)))] {
            let paper_of = over.map(|over| Paper { texture: &grain, scale: 1.0, mode: MULTIPLY, over });
            let density = matches!(over, Some(None)).then_some(1.0);
            let line: Vec<Vec<Dab>> = (0..LINE)
                .map(|at| {
                    (0..a_frame).map(|dab| Dab { flow: 0.1, density, ..round(&tip, centre(at * a_frame + dab, step)) }).collect()
                })
                .collect();
            let (mut young, mut old) = (Stroke::new(engine).expect("a stroke"), Stroke::new(engine).expect("a stroke"));
            let (mut at, mut on) = (0, 0);
            let [anew, gone_on] = timed([
                &mut || {
                    if at % 12 == 0 {
                        young.clear(engine);
                    }
                    young.pile(engine, &line[at % LINE], paper_of.as_ref(), None).expect("a pile");
                    at += 1;
                },
                &mut || {
                    old.pile(engine, &line[on % LINE], paper_of.as_ref(), None).expect("a pile");
                    on += 1;
                },
            ]);
            println!("paper over: {size:>4} px, {paper:<9} ms a step | begun anew {anew:5.3} | {on:>6} steps long {gone_on:5.3}");
        }
    }
}

/// What a mixing brush's steps add to a frame of its line (card
/// a-mixing-brush-mixes-as-clip-studio-does, 2027-01-01): the same dabs
/// piled as they are, and each coloured by a step that reads the canvas
/// under it and moves that — over a cel that has a tile everywhere —, and
/// each frame's tiles landed after it.
///
/// `cargo test --release -p gpu_engine --lib -- --ignored --nocapture what_a_mixing_brush_costs`
#[test]
#[ignore = "a measurement: by name, in release, with --ignored --nocapture"]
fn what_a_mixing_brush_costs() {
    let Rig { engine, composite } = rig();
    println!("mixing: {}", engine.adapter.get_info().name);
    let mut pool = Pool::new(engine, u64::MAX).expect("a pool");
    let cel = pool.cel();
    let under = pool.store(engine, cel, &[&[200, 40, 30, 255].repeat(128 * 128)]).expect("a tile")[0];
    let blurs = Blurs::new(engine).expect("the blurs");
    // The tiles a frame's dabs reach, each over the cel's.
    let asked = |dabs: &[Dab]| -> Vec<Asked> {
        let met = met_by(&[], dabs.iter().map(|dab| dab.region));
        met.into_iter().map(|(column, row)| Asked { column, row, under: Some(under) }).collect()
    };
    for size in SIZES {
        let entries = (size / 2.0 * 16.0) as usize + 32;
        let edge = size / 2.0 + 0.5;
        let ramp: Vec<f64> = (0..entries).map(|at| (edge - at as f64 / 16.0).clamp(0.0, 1.0)).collect();
        let (hard, whole) = (table(&ramp), table(&vec![1.0; entries]));
        let tip = radial(&hard, &whole, edge, (size / 2.0 - 0.5).max(0.0));
        for (name, step) in [("a tenth", size * 0.1), ("a hundredth", (size * 0.01).max(0.25))] {
            for frame in FRAMES {
                let a_frame = (frame / step).ceil() as usize;
                let line: Vec<Vec<(Dab, Step)>> = (0..LINE)
                    .map(|at| {
                        (0..a_frame)
                            .map(|dab| {
                                let centre = centre(at * a_frame + dab, step);
                                let colour = [20, 60, 220, 255];
                                let (paint, pull, density) = (0.3, 0.3, 1.0);
                                let step = Step { centre, radius: size / 2.0, colour, paint, pull, density };
                                (Dab { flow: 0.3, ..round(&tip, centre) }, step)
                            })
                            .collect()
                    })
                    .collect();
                let (mut plain, mut mixing) = (Stroke::new(engine).expect("a stroke"), Stroke::new(engine).expect("a stroke"));
                let (mut at, mut on) = (0, 0);
                let ms = timed([
                    &mut || {
                        if at % LINE == 0 {
                            plain.clear(engine);
                        }
                        let dabs: Vec<Dab> = line[at % LINE].iter().map(|&(dab, _)| dab).collect();
                        plain.pile(engine, &dabs, None, None).expect("a pile");
                        let laid = Laid { opacity: 65535, mode: NORMAL, mask: None };
                        let mut encoding = Encoding::new(engine);
                        plain.made_on(&mut encoding, engine, (composite, pool.pages()), &asked(&dabs), &laid).expect("a landing");
                        encoding.submit();
                        at += 1;
                    },
                    &mut || {
                        if on % LINE == 0 {
                            mixing.clear(engine);
                        }
                        let (dabs, steps): (Vec<Dab>, Vec<Step>) = line[on % LINE].iter().copied().unzip();
                        let first = (on % LINE * a_frame) as u32;
                        let met = met_by(&steps, dabs.iter().map(|dab| dab.region));
                        let told: HashMap<_, _> = met.into_iter().map(|tile| (tile, Some(under))).collect();
                        let colours: Vec<(usize, u32)> = (0..a_frame).map(|dab| (dab, first + dab as u32)).collect();
                        let tools = (&blurs, composite, pool.pages());
                        let mix = Mix { steps: &steps, kept: steps.len(), first, colours: &colours, tools, told: &told };
                        mixing.pile_mixed(engine, (&dabs, dabs.len()), None, None, Some(mix)).expect("a pile");
                        let cover = Cover { opacity: 65535, mask: None };
                        mixing.made_picture(engine, tools, &asked(&dabs), cover, NORMAL).expect("a landing");
                        on += 1;
                    },
                ]);
                let [plain, mixed] = ms.map(|ms| format!("{ms:6.2}"));
                println!("mixing: {size:>4} px, dabs {name:<11} apart, {a_frame:>3} a frame, ms | as they are {plain} | mixing {mixed}");
            }
        }
    }
}
