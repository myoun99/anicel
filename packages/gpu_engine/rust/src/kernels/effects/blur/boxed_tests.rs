//! The box blur on a real GPU, checked against the ledger and against what
//! its boxes give by hand — never against a CPU copy of the pass
//! (`kernels/mod.rs` has why). Every hand case is worked on the 16-bit
//! premultiplied scale: a pass's pixel the mean of its box rounded half up,
//! then stored — alpha (a + 128) / 257, white over it.

use std::sync::OnceLock;

use super::super::pictures::{Blurred, LEDGER_TILES, ONE_TILE, WHITE, pattern, tiles, white};
use super::super::{Edge, Hands, TileRect};
use super::super::gaussian::Gaussian;
use super::{Blur, BoxBlur, BoxWay, Boxes, MOST_RADIUS, PARTS, Summed, weights};
use crate::kernels::composite::Lent;
use crate::testing::{assert_pinned, first_engine};

/// The tiles of `rect` holding `pixel`, through `blur` — `None` where it
/// refused them.
fn blurred(rect: TileRect, blur: &Boxes, pixel: impl Fn(i32, i32) -> u32) -> Option<Blurred> {
    static KERNEL: OnceLock<BoxBlur> = OnceLock::new();
    let engine = first_engine();
    let kernel = KERNEL.get_or_init(|| BoxBlur::new(engine));
    let out = kernel.run(engine, (&tiles(engine, rect, pixel), rect, [Hands::Tiles; 2]), blur)?;
    Some(Blurred::read(engine, rect, &out))
}

const NONE: BoxWay = BoxWay { radius: 0, times: 3 };

/// `times` boxes of `parts` 64ths of a pixel either side.
const fn boxes(parts: u32, times: u32) -> BoxWay {
    BoxWay { radius: parts, times }
}

/// `across` and `down` over the whole of `rect`, nothing past it.
fn whole(rect: TileRect, across: BoxWay, down: BoxWay) -> Boxes {
    Boxes { across, down, picture: rect.pixels(), edge: Edge::Nothing, puts: rect.pixels() }
}

/// What one white pixel at 60 spreads to, 9 either side of it, across and
/// down alike.
fn spike(way: BoxWay) -> Vec<u32> {
    let lit = |x: i32, y: i32| if (x, y) == (60, 60) { WHITE } else { 0 };
    let along = blurred(ONE_TILE, &whole(ONE_TILE, way, NONE), lit).expect("blur");
    let down = blurred(ONE_TILE, &whole(ONE_TILE, NONE, way), lit).expect("blur");
    assert_eq!(along.row(60, 51..70), down.column(60, 51..70), "{way:?}");
    assert_eq!((along.row(59, 51..70), down.column(59, 51..70)), (vec![0; 19], vec![0; 19]));
    along.row(60, 51..70)
}

/// Sixteen a side of nothing, `alphas` in the middle.
fn between(alphas: &[u32]) -> Vec<u32> {
    let past = vec![0; (19 - alphas.len()) / 2];
    white(&[&past[..], alphas, &past[..]].concat())
}

/// A pixel in a box of three is 21845 of 65535, a byte's 85; one in a box
/// of 2.5 either side, 64 of its 384 parts — 10922.5, half up — and the two
/// at its ends 32 of them.
#[test]
fn a_pixel_spreads_over_its_box() {
    assert_eq!(spike(boxes(PARTS, 1)), between(&[85; 3]));
    assert_eq!(spike(boxes(PARTS * 5 / 2, 1)), between(&[21, 43, 43, 43, 43, 43, 21]));
    assert_eq!(spike(boxes(16, 1)), between(&[43, 170, 43]), "less than a pixel");
}

/// 1 · 2 · 3 · 2 · 1 and 1 · 3 · 6 · 7 · 6 · 3 · 1 of the ninths and of the
/// twenty-sevenths, each pass rounded: 2427 · 7282 · 14563 · 16990.
#[test]
fn a_box_laid_again_is_laid_over_what_it_put() {
    assert_eq!(spike(boxes(PARTS, 2)), between(&[28, 57, 85, 57, 28]));
    assert_eq!(spike(boxes(PARTS, 3)), between(&[9, 28, 57, 66, 57, 28, 9]));
}

/// A step of white at `edge` under one box, by how many of the box's parts
/// lie on it: whole pixels 64 each, the one at either end what the radius
/// runs on. Past a run of 64 pixels, the next thread's sum goes on.
#[test]
fn a_step_under_a_wide_box_is_a_slope() {
    let rows = TileRect { x0: 0, y0: 0, columns: 6, rows: 1 };
    for parts in [3 * PARTS, 100 * PARTS, 100 * PARTS + 16, 255 * PARTS + 63] {
        let (radius, part) = ((parts / PARTS) as i32, u64::from(parts % PARTS));
        let edge = 301;
        let lit = |p: i32| {
            let inside = (p + radius + 1 - edge).clamp(0, 2 * radius + 1) as u64;
            let ends = u64::from(p + radius + 1 >= edge) + u64::from(p - radius > edge);
            inside * u64::from(PARTS) + ends * part
        };
        let count = (2 * radius as u64 + 1) * u64::from(PARTS) + 2 * part;
        let want: Vec<u32> = (0..512)
            .map(|p| ((lit(p) * 65535 * 2 + count) / (2 * count)) as u32)
            .map(|wide| (wide + 128) / 257)
            .collect();
        let step = |x: i32, _| if x >= edge { WHITE } else { 0 };
        let put = blurred(rows, &whole(rows, boxes(parts, 1), NONE), step).expect("blur");
        assert_eq!(put.row(77, 0..512), white(&want), "{parts} parts");
    }
}

/// White stays white under the widest box there is: 65535 under each of its
/// parts is what a u32 holds.
#[test]
fn white_stays_white_under_the_widest_box() {
    let widest = boxes(MOST_RADIUS, 1);
    let blur = Boxes { edge: Edge::Repeat, ..whole(ONE_TILE, widest, widest) };
    let blurred = blurred(ONE_TILE, &blur, |_, _| WHITE).expect("blur");
    assert!(blurred.words.iter().all(|&word| word == WHITE));
}

#[test]
fn a_box_too_wide_or_of_nothing_is_refused() {
    for way in [boxes(MOST_RADIUS + 1, 1), boxes(MOST_RADIUS, 65), NONE, boxes(PARTS, 0)] {
        assert!(blurred(ONE_TILE, &whole(ONE_TILE, way, way), |_, _| WHITE).is_none(), "{way:?}");
    }
    // In one sum too, where the other way's boxes make that the less.
    let mixed = whole(ONE_TILE, boxes(PARTS / 4, 50), boxes(MOST_RADIUS + 1, 1));
    let summed = mixed.in_one_sum().expect("⛔premise: less in one sum");
    let engine = first_engine();
    let handed = tiles(engine, ONE_TILE, |_, _| WHITE);
    assert!(sums().run(engine, (&handed, ONE_TILE, [Hands::Tiles; 2]), &summed).is_none());
}

/// The kernel boxes in one sum go by.
fn sums() -> &'static Gaussian {
    static SUMS: OnceLock<Gaussian> = OnceLock::new();
    SUMS.get_or_init(|| Gaussian::new(first_engine()))
}

/// Three boxes of three pixels lie 1 3 6 7 6 3 1 of 27 thick; two of 2.5
/// either side — half a pixel at an end — 1 4 8 12 16 20 22 20 … 1 of 144,
/// in quarters; the odd parts of 65536 go to the largest remainders.
#[test]
fn boxes_over_each_other_weigh_a_pixel_by_how_many_take_it_in() {
    assert_eq!(weights(boxes(PARTS, 1)), [21846, 21845]);
    assert_eq!(weights(boxes(PARTS, 3)), [16990, 14564, 7282, 2427]);
    // Of 65536: 22 is 10012.4, 20 9102.2, 16 7281.8, 12 5461.3, 8 3640.9,
    // 4 1820.4, 1 455.1.
    assert_eq!(weights(boxes(PARTS * 5 / 2, 2)), [10012, 9102, 7282, 5461, 3641, 1821, 455]);
}

/// The same blur either way, its alpha to a level and its light to a level
/// of the colour and one of the alpha it is under: by a thin box and a wide
/// one, a part of a pixel at their ends or none, once and many times over, a
/// way alone and both, past every edge.
#[test]
fn boxes_in_one_sum_put_what_they_put_slid() {
    let engine = first_engine();
    let inside = [-100, 10, 90, 200];
    let light = |word: u32| [0, 8, 16].map(|at| (word >> at & 255) * (word >> 24));
    for (across, down) in [
        (boxes(16, 1), boxes(16, 1)),
        (boxes(140, 3), boxes(140, 3)),
        (boxes(13 * PARTS, 3), NONE),
        (NONE, boxes(5 * PARTS + 1, 1)),
        (boxes(9 * PARTS + 63, 2), boxes(3 * PARTS, 10)),
    ] {
        for edge in [Edge::Nothing, Edge::Repeat, Edge::Reflect, Edge::Wrap] {
            let blur = Boxes { across, down, picture: inside, edge, puts: inside };
            let summed = blur.in_one_sum().expect("⛔premise: less in one sum");
            let handed = tiles(engine, LEDGER_TILES, pattern);
            let out = sums().run(engine, (&handed, LEDGER_TILES, [Hands::Tiles; 2]), &summed).expect("blur");
            let got = Blurred::read(engine, LEDGER_TILES, &out);
            let want = blurred(LEDGER_TILES, &blur, pattern).expect("blur");
            for (at, (&got, &want)) in got.words.iter().zip(&want.words).enumerate() {
                let apart = light(got).into_iter().zip(light(want)).map(|(a, b)| a.abs_diff(b)).max();
                let same = (got >> 24).abs_diff(want >> 24) <= 1 && apart <= Some(2 * 255);
                assert!(same, "{across:?} {down:?} {edge:?}, {at}: {got:x} and {want:x}");
            }
        }
    }
}

/// Boxes that reach no further than a sum of so many pixels is worth go in
/// one, and wide ones a box after another: the more there are the wider,
/// both ways alike or a way alone.
#[test]
fn narrow_boxes_go_in_one_sum_and_wide_ones_slide() {
    let goes = |across, down| {
        let blur = whole(ONE_TILE, across, down);
        (blur.in_one_sum().is_some(), blur.passes())
    };
    for (times, narrow, wide) in [(1, 6, 7), (2, 11, 12), (3, 13, 14)] {
        let [narrow, wide] = [narrow, wide].map(|pixels| boxes(pixels * PARTS, times));
        let passes = times as usize;
        assert_eq!((goes(narrow, narrow), goes(narrow, NONE)), ((true, 2), (true, 1)), "{narrow:?}");
        assert_eq!((goes(wide, wide), goes(NONE, wide)), ((false, 2 * passes), (false, passes)), "{wide:?}");
    }
}

/// 🔬What a box blur costs by how wide its box is, over a new project's
/// canvas (2340 × 1654) both ways, one box a way and three, slid and in one
/// sum, each the quickest of five — run by hand, as
/// `what_a_blur_costs_by_its_reach` is.
#[test]
#[ignore = "a measurement: by name, in release, with --ignored --nocapture"]
fn what_a_box_costs_by_its_radius() {
    let engine = first_engine();
    let slid = BoxBlur::new(engine);
    let picture = [0, 0, 2340, 1654];
    let tile = crate::kernels::composite::TILE as i32;
    let of = |end: i32| (end + tile - 1).div_euclid(tile) as u32;
    let rect = TileRect { x0: 0, y0: 0, columns: of(2340), rows: of(1654) };
    let tiles = tiles(engine, rect, pattern);
    let handed = (&tiles, rect, [Hands::Tiles; 2]);
    let took = |run: &dyn Fn() -> Option<Lent>| {
        let once = || {
            let started = std::time::Instant::now();
            let out = run().expect("blur");
            crate::testing::done_here(engine).expect("done");
            drop(out);
            started.elapsed().as_secs_f64() * 1000.0
        };
        (0..5).map(|_| once()).fold(f64::MAX, f64::min)
    };
    for (parts, times) in [64, 320, 640, 960, 1280, 1600, 2560, 6400, 32000].into_iter().flat_map(|parts| [(parts, 1), (parts, 3)]) {
        let way = boxes(parts, times);
        let blur = Boxes { across: way, down: way, picture, edge: Edge::Nothing, puts: picture };
        let summed = Blur { across: Summed(way), down: Summed(way), picture, edge: Edge::Nothing, puts: picture };
        let (one_by_one, at_once) =
            (took(&|| slid.run(engine, handed, &blur)), took(&|| sums().run(engine, handed, &summed)));
        let goes = if blur.in_one_sum().is_some() { "in one sum" } else { "slid" };
        let radius = f64::from(parts) / f64::from(PARTS);
        println!("{times} of {radius:>5}: slid {one_by_one:.1} ms, in one sum {at_once:.1} — goes {goes}");
    }
}

#[test]
fn every_device_lays_the_pinned_boxes() {
    let inside = [-100, 10, 90, 200];
    let scenes = [
        whole(LEDGER_TILES, boxes(5 * PARTS, 1), boxes(2 * PARTS + 11, 3)),
        Boxes { picture: inside, ..whole(LEDGER_TILES, boxes(70 * PARTS + 40, 2), NONE) },
        Boxes {
            across: boxes(3, 2),
            down: boxes(20 * PARTS, 2),
            picture: inside,
            edge: Edge::Reflect,
            puts: inside,
        },
    ];
    let bytes: Vec<u8> = scenes
        .iter()
        .flat_map(|blur| blurred(LEDGER_TILES, blur, pattern).expect("blur").words)
        .flat_map(|word| word.to_le_bytes())
        .collect();
    assert_pinned("effects/boxes", &bytes);
}
