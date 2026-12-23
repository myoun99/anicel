//! The box blur on a real GPU, checked against the ledger and against what
//! its boxes give by hand — never against a CPU copy of the pass
//! (`kernels/mod.rs` has why). Every hand case is worked on the 16-bit
//! premultiplied scale: a pass's pixel the mean of its box rounded half up,
//! then stored — alpha (a + 128) / 257, white over it.

use std::sync::OnceLock;

use super::super::pictures::{Blurred, LEDGER_TILES, ONE_TILE, WHITE, pattern, tiles, white};
use super::super::{Edge, Hands, TileRect};
use super::{BoxBlur, BoxWay, Boxes, MOST_RADIUS, PARTS};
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
}

/// 🔬What a box blur costs by how wide its box is, over a new project's
/// canvas (2340 × 1654) both ways, three boxes a way, each the quickest of
/// five — run by hand, as `what_a_blur_costs_by_its_reach` is.
#[test]
#[ignore = "a measurement: by name, in release, with --ignored --nocapture"]
fn what_a_box_costs_by_its_radius() {
    let engine = first_engine();
    let kernel = BoxBlur::new(engine);
    let picture = [0, 0, 2340, 1654];
    let tile = crate::kernels::composite::TILE as i32;
    let of = |end: i32| (end + tile - 1).div_euclid(tile) as u32;
    let rect = TileRect { x0: 0, y0: 0, columns: of(2340), rows: of(1654) };
    let tiles = tiles(engine, rect, pattern);
    for parts in [64, 320, 340, 1280, 3200, 6400, 16000, 32000] {
        let way = boxes(parts, 3);
        let blur = Boxes { across: way, down: way, picture, edge: Edge::Nothing, puts: picture };
        let took = (0..5)
            .map(|_| {
                let started = std::time::Instant::now();
                let out = kernel.run(engine, (&tiles, rect, [Hands::Tiles; 2]), &blur).expect("blur");
                crate::testing::done_here(engine).expect("done");
                drop(out);
                started.elapsed().as_secs_f64() * 1000.0
            })
            .fold(f64::MAX, f64::min);
        println!("radius {:>7.2}: {took:.2} ms", f64::from(parts) / f64::from(PARTS));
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
