//! The Gaussian on a real GPU, checked against the ledger and against what
//! its weights give by hand — never against a CPU copy of the pass
//! (`kernels/mod.rs` has why). Every hand case is worked on the 16-bit
//! premultiplied scale: a pass's pixel its weights' sum rounded half up
//! once, then stored — alpha (a + 128) / 257, a colour over it.

use std::ops::Range;
use std::sync::OnceLock;

use super::super::pictures::{
    Blurred, LEDGER_TILES, ONE_TILE, WHITE, mirrored, pattern, tiles, white, wrapped,
};
use super::super::{Dispatch, Edge, Hands, Held, TileRect, bands, plane_turns};
use super::{Blur, Gaussian, MOST_REACH, Taps, Way, integers, stride_of, taps_of, ways, weights};
use crate::device::Engine;
use crate::kernels::composite::TILE_TEXELS;
use crate::kernels::effects::tests::rgba;
use crate::kernels::shared::room;
use crate::testing::{assert_pinned, first_engine};

struct Rig {
    engine: &'static Engine,
    blur: Gaussian,
}

/// One device and one compiled pass for every test here (blend's tests
/// have why).
fn rig() -> &'static Rig {
    static RIG: OnceLock<Rig> = OnceLock::new();
    RIG.get_or_init(|| {
        let engine = first_engine();
        Rig {
            engine,
            blur: Gaussian::new(engine),
        }
    })
}

/// The tiles of `rect` holding `pixel`, through `blur` in bands a binding
/// of `room` bytes holds — `None` where the blur refused them.
fn blur_in(
    rect: TileRect,
    blur: &Blur,
    pixel: impl Fn(i32, i32) -> u32,
    room: u64,
) -> Option<Blurred> {
    let Rig { engine, blur: gaussian } = rig();
    let out = gaussian.run_in(engine, (&tiles(engine, rect, pixel), rect, [Hands::Tiles; 2]), blur, room)?;
    Some(Blurred::read(engine, rect, &out))
}

/// `blur_in`, on a binding of the device's.
fn blurred(rect: TileRect, blur: &Blur, pixel: impl Fn(i32, i32) -> u32) -> Option<Blurred> {
    blur_in(rect, blur, pixel, room(rig().engine))
}

/// The bytes the largest plane holds for `band` of `blur`.
fn planes(blur: &Blur, band: [i32; 2]) -> u64 {
    super::planes(blur, &ways(blur), band)
}

/// A way of sigma 1 reaching 3: weights 26152 · 15862 · 3539 · 291 from
/// its middle (`the_weights_are_the_gaussian_s_in_integers`).
const ONE: Way = Way { sigma: 1.0, reach: 3 };
const NONE: Way = Way { sigma: 0.0, reach: 0 };

/// `across` and `down` over the whole of `rect`, nothing past it.
fn whole(rect: TileRect, across: Way, down: Way) -> Blur {
    Blur {
        across,
        down,
        picture: rect.pixels(),
        edge: Edge::Nothing,
        puts: rect.pixels(),
    }
}

/// 65535 at a pixel: its own weight and those either side, rounded — so
/// bytes 1 · 14 · 62 · 102 · 62 · 14 · 1 (26152 → 26152, (26152 + 128) /
/// 257 = 102).
const SPIKE: [u32; 7] = [1, 14, 62, 102, 62, 14, 1];

/// Sigma 1 reaching 3: e^(−i²/2) at 0 to 3 — 1, 0.6065, 0.1353, 0.0111 —
/// over their sum both sides, 2.50595, are 26152.16 · 15862.09 · 3539.31 ·
/// 290.52 of 65536. The floors sum to 65534 both sides: the pair of the
/// largest remainder, 0.52, takes the two left. Sigma ½ reaching 2:
/// 51548.70 · 6976.36 · 17.29, the floors 65534, 6976's pair the two.
/// Sigma 2 reaching 6: 13085.94 · 11548.30 · 7937.03 · 4248.38 · 1770.99 ·
/// 574.96 · 145.37, the floors 65529: the pairs of the largest remainders
/// — 0.99, 0.96, 0.38 — take six, and the middle the one left.
#[test]
fn the_weights_are_the_gaussian_s_in_integers() {
    assert_eq!(weights(1.0, 3), vec![26152, 15862, 3539, 291]);
    assert_eq!(weights(0.5, 2), vec![51548, 6977, 17]);
    assert_eq!(weights(2.0, 6), vec![13086, 11548, 7937, 4249, 1771, 575, 145]);
    // A sigma no pixel beside the middle holds a share of.
    assert_eq!(weights(0.05, 2), vec![65536, 0, 0]);
}

/// Pairs of equal remainders: the nearer takes the two first. 65520 ·
/// 4.5 · 3.5 floor to 65534 both sides — one pair's two short, and both
/// pairs' remainders ½. No sigma we know of gives two equal remainders,
/// so the shares are given by hand.
#[test]
fn among_equal_remainders_the_nearer_pair_takes_the_two() {
    assert_eq!(integers(&[65520.0, 4.5, 3.5]), vec![65520, 5, 3]);
}

/// However far a way reaches, its weights sum to 65536 both sides and fall
/// away from the middle.
#[test]
fn every_way_s_weights_sum_whole_and_fall_from_the_middle() {
    for sigma in [0.3, 0.7, 1.3, 2.9, 7.5, 16.7, 50.0, 166.7] {
        for reach in [1, (3.0 * sigma) as u32, (3.0 * sigma) as u32 + 1] {
            let reach = reach.max(1);
            let weights = weights(sigma, reach);
            assert_eq!(weights.len(), reach as usize + 1, "{sigma} {reach}");
            let sum: u32 = weights[0] + 2 * weights[1..].iter().sum::<u32>();
            assert_eq!(sum, 65536, "{sigma} {reach}");
            assert!(weights.windows(2).all(|pair| pair[0] >= pair[1]), "{sigma} {reach}");
        }
    }
}

/// A way to three sigma, as the app lays every one.
fn to_three_sigma(reach: u32) -> Way {
    Way { sigma: f64::from(reach) / 3.0, reach }
}

/// How far apart the splines lie: the most of 2, 4, 8 … that goes into the
/// reach 25 times — into three sigma, where the way reaches on past them —,
/// and a way under fifty goes pixel by pixel.
#[test]
fn a_far_way_goes_strides_a_25th_of_its_reach_or_less() {
    let strides = [(3, 1), (49, 1), (50, 2), (99, 2), (100, 4), (200, 8), (399, 8), (400, 16), (500, 16)];
    for (reach, stride) in strides {
        assert_eq!(stride_of(to_three_sigma(reach)), stride, "{reach}");
    }
    assert_eq!(stride_of(Way { sigma: 2.0, reach: 500 }), 1);
    assert!(taps_of(NONE).is_empty());
    assert_eq!(taps_of(ONE), vec![Taps { stride: 1, weights: weights(1.0, 3) }]);
    let taps: Vec<(u32, u32)> =
        taps_of(to_three_sigma(500)).iter().map(|taps| (taps.stride, taps.each_side())).collect();
    assert_eq!(taps, vec![(1, 31), (16, 29)], "63 taps and 59 for 1001");
}

/// A way in two is the Gaussian's one sum to within half of one in 255
/// wherever a step of white begins, reaches no farther, and weighs a whole.
#[test]
fn a_way_in_two_is_the_one_sum_to_under_half_a_byte() {
    let mut most = 0.0f64;
    for reach in (50..=500).chain([799, 800, 1500]) {
        let way = to_three_sigma(reach);
        let [spline, places] = &taps_of(way)[..] else { panic!("{reach} goes in two") };
        assert!(spline.reach() + places.reach() <= reach, "{reach}");
        let r = reach as i32;
        let mut both = vec![0.0; 2 * reach as usize + 1];
        let of = |taps: &Taps, d: i32| f64::from(taps.weights[d.unsigned_abs() as usize]) / 65536.0;
        let (near, far) = (spline.each_side() as i32, places.each_side() as i32);
        for k in -far..=far {
            for d in -near..=near {
                both[(r + k * places.stride as i32 + d) as usize] += of(places, k) * of(spline, d);
            }
        }
        assert!((both.iter().sum::<f64>() - 1.0).abs() < 1e-9, "{reach}");
        let one = weights(way.sigma, reach);
        let (mut off, mut worst) = (0.0f64, 0.0f64);
        for (at, two) in both.iter().enumerate() {
            let d = (at as i32 - r).unsigned_abs() as usize;
            off += two - f64::from(one[d]) / 65536.0;
            worst = worst.max(off.abs());
        }
        most = most.max(worst * 255.0);
    }
    assert!(most < 0.5, "{most} of 255");
    println!("{most} of 255 at the most");
}

#[test]
fn one_pixel_spreads_along_its_row_by_the_weights() {
    let blur = whole(ONE_TILE, ONE, NONE);
    let blurred = blurred(ONE_TILE, &blur, |x, y| if (x, y) == (60, 60) { WHITE } else { 0 })
        .expect("blur");
    assert_eq!(blurred.row(60, 57..64), white(&SPIKE));
    assert_eq!(blurred.row(60, 56..57), vec![0]);
    // A way of no reach is left as it is.
    assert_eq!(blurred.row(59, 56..65), vec![0; 9]);
    assert_eq!(blurred.row(61, 56..65), vec![0; 9]);
}

#[test]
fn one_pixel_spreads_down_its_column_by_the_same_weights() {
    let blur = whole(ONE_TILE, NONE, ONE);
    let blurred = blurred(ONE_TILE, &blur, |x, y| if (x, y) == (60, 60) { WHITE } else { 0 })
        .expect("blur");
    assert_eq!(blurred.column(60, 57..64), white(&SPIKE));
    assert_eq!(blurred.column(59, 57..64), vec![0; 7]);
}

/// Both ways: the columns weigh the rows' 16-bit pixels, not their bytes —
/// 26152 at the middle goes to 26152 · 26152 / 65536 = 10436, byte 41; one
/// row off, 15862 · 26152 / 65536 = 6330, byte 25.
#[test]
fn the_columns_weigh_what_the_rows_left() {
    let blur = whole(ONE_TILE, ONE, ONE);
    let blurred = blurred(ONE_TILE, &blur, |x, y| if (x, y) == (60, 60) { WHITE } else { 0 })
        .expect("blur");
    let middle = white(&[0, 5, 25, 41, 25, 5, 0]);
    assert_eq!(blurred.column(60, 57..64), middle);
    assert_eq!(blurred.row(60, 57..64), middle);
    // One row off and along it, 6330 · 3839 · 857 · 70: bytes 25 · 15 · 3 · 0.
    assert_eq!(blurred.row(61, 57..64), white(&[0, 3, 15, 25, 15, 3, 0]));
}

/// Half-clear red over nothing: premultiplied, the nothing beside it
/// carries no colour, so what spreads stays red — only its alpha falls
/// (32896 to 13127 · 7962 · 1776 · 146, bytes 51 · 31 · 7 · 1).
#[test]
fn a_clear_neighbour_lends_no_colour() {
    let blur = whole(ONE_TILE, ONE, NONE);
    let blurred = blurred(ONE_TILE, &blur, |x, y| {
        if (x, y) == (60, 60) { rgba(255, 0, 0, 128) } else { 0 }
    })
    .expect("blur");
    let red: Vec<u32> = [1, 7, 31, 51, 31, 7, 1].iter().map(|&a| rgba(255, 0, 0, a)).collect();
    assert_eq!(blurred.row(60, 57..64), red);
}

/// White from x = 64 on, past the picture's left edge too — but the
/// picture starts there, and past it the blur reads nothing: x = 64 keeps
/// 26152 + 15862 + 3539 + 291 = 45844 of 65536 (45843, byte 178), 63 the
/// 19692 reaching in (77), 62 3830 (15), 61 291 (1), 60 none. The blur
/// puts from 60, and nothing left of it.
#[test]
fn past_its_picture_a_blur_reads_nothing_and_puts_past_it_as_far_as_asked() {
    let blur = Blur {
        across: ONE,
        down: NONE,
        picture: [64, 0, 128, 128],
        edge: Edge::Nothing,
        puts: [60, 0, 128, 128],
    };
    let blurred = blurred(ONE_TILE, &blur, |_, _| WHITE).expect("blur");
    assert_eq!(blurred.row(9, 58..68), white(&[0, 0, 0, 1, 15, 77, 178, 240, 254, 255]));
}

/// Across too: a blur along the rows alone reads the lines past its
/// picture as nothing, and puts none of them but those asked.
#[test]
fn past_its_picture_across_a_blur_reads_nothing_either() {
    let blur = Blur {
        across: ONE,
        down: NONE,
        picture: [0, 64, 128, 128],
        edge: Edge::Nothing,
        puts: [0, 60, 128, 128],
    };
    let blurred = blurred(ONE_TILE, &blur, |_, _| WHITE).expect("blur");
    for y in [60, 63] {
        assert_eq!(blurred.row(y, 30..34), vec![0; 4], "{y}");
    }
    assert_eq!(blurred.row(64, 30..34), white(&[255; 4]));
}

/// 🔬What a blur costs by how far it reaches, over a new project's canvas
/// (2340 × 1654) grown by its reach, both ways, each the quickest of five —
/// run by hand: `cargo test --release what_a_blur_costs -- --ignored
/// --nocapture`.
#[test]
#[ignore = "a measurement: by name, in release, with --ignored --nocapture"]
fn what_a_blur_costs_by_its_reach() {
    let Rig { engine, blur: gaussian } = rig();
    let tile = crate::kernels::composite::TILE as i32;
    for reach in [30, 49, 50, 75, 100, 150, 250, 350, 500] {
        let puts = [-reach, -reach, 2340 + reach, 1654 + reach];
        let [x0, y0, x1, y1] = puts.map(|at: i32| at.div_euclid(tile));
        let rect = TileRect { x0, y0, columns: (x1 + 1 - x0) as u32, rows: (y1 + 1 - y0) as u32 };
        let way = to_three_sigma(reach as u32);
        let blur = Blur { across: way, down: way, picture: [0, 0, 2340, 1654], edge: Edge::Nothing, puts };
        let tiles = tiles(engine, rect, pattern);
        let took = (0..5)
            .map(|_| {
                let started = std::time::Instant::now();
                let out = gaussian.run(engine, (&tiles, rect, [Hands::Tiles; 2]), &blur).expect("blur");
                crate::testing::done_here(engine).expect("done");
                drop(out);
                started.elapsed().as_secs_f64() * 1000.0
            })
            .fold(f64::MAX, f64::min);
        println!("reach {reach:>4} stride {:>2}: {took:.2} ms", stride_of(way));
    }
}

/// Either way alone reads the lines past its picture across as it reads
/// past it along: a blur along the rows puts the rows next above and below
/// its picture — and one down the columns the columns either side — from
/// nothing, or repeating, from the nearest line inside: never from the red
/// the tiles hold there.
#[test]
fn a_way_alone_reads_the_lines_past_its_picture_as_past_it() {
    let inside = [20, 20, 40, 40];
    let pixel = |x, y| {
        if (20..40).contains(&x) && (20..40).contains(&y) { WHITE } else { rgba(255, 0, 0, 255) }
    };
    for (across, down) in [(ONE, NONE), (NONE, ONE)] {
        let blur = |edge| Blur { across, down, picture: inside, edge, puts: [16, 16, 44, 44] };
        let nothing = blurred(ONE_TILE, &blur(Edge::Nothing), pixel).expect("blur");
        let repeated = blurred(ONE_TILE, &blur(Edge::Repeat), pixel).expect("blur");
        for past in [19, 40] {
            let (x, y) = if down == NONE { (30, past) } else { (past, 30) };
            assert_eq!(nothing.at(x, y), 0, "{across:?} ({x}, {y})");
            assert_eq!(repeated.at(x, y), WHITE, "{across:?} ({x}, {y})");
        }
    }
}

/// Repeat Edge Pixels: black then white across a 4 × 2 rectangle, red all
/// round it. Read past the rectangle, a pixel is the nearest inside —
/// never the red — so along the rows black reaches 3 past the middle and
/// white 3 past it either way; the columns, a pixel the same all the way
/// down, keep them; outside, nothing. 12's taps are white at 0 · 1 · 2 · 3
/// past it and black at 1 · 2 · 3 short: 26152 + 15862 + 3539 + 291 of
/// white, byte 178 — and 11 its mirror, 77.
#[test]
fn repeat_reads_the_nearest_pixel_inside_and_puts_nothing_outside() {
    let inside = [10, 20, 14, 22];
    let blur = Blur {
        across: ONE,
        down: ONE,
        picture: inside,
        edge: Edge::Repeat,
        puts: inside,
    };
    let blurred = blurred(ONE_TILE, &blur, |x, y| {
        if (10..14).contains(&x) && (20..22).contains(&y) {
            if x < 12 { rgba(0, 0, 0, 255) } else { WHITE }
        } else {
            rgba(255, 0, 0, 255)
        }
    })
    .expect("blur");
    let grey: Vec<u32> = [15, 77, 178, 240].iter().map(|&c| rgba(c, c, c, 255)).collect();
    assert_eq!(blurred.row(20, 10..14), grey);
    assert_eq!(blurred.row(21, 10..14), grey);
    for (x, y) in [(9, 20), (14, 21), (10, 19), (13, 22), (0, 0), (127, 127)] {
        assert_eq!(blurred.at(x, y), 0, "({x}, {y})");
    }
}

/// 🗣️I-226-Q4 A (유저 2026-12-16): the menu's Reflect and Wrap Around read
/// past the paper as if the paper went on mirrored or wrapped round, and
/// put nothing outside it — what a blur reading nothing past a picture
/// laid out so by hand puts on the paper, byte for byte. On a paper four
/// wide the way across reaches past its far side; on one most of the
/// ledger's tiles, a band whose plane a binding of the tiles holds reads
/// the lines past the paper, and the whole of it the paper's own.
#[test]
fn reflect_and_wrap_read_the_paper_mirrored_and_wrapped_round() {
    assert_eq!([9, 7, 4, 14, 17].map(|p| mirrored(p, [10, 14])), [10, 12, 12, 13, 10]);
    assert_eq!([9, 6, 2, 14, 19].map(|p| wrapped(p, [10, 14])), [13, 10, 10, 10, 11]);
    let (across, down) = (Way { sigma: 2.0, reach: 6 }, Way { sigma: 1.3, reach: 4 });
    let edges: [(Edge, fn(i32, [i32; 2]) -> i32); 2] =
        [(Edge::Reflect, mirrored), (Edge::Wrap, wrapped)];
    for (edge, lands) in edges {
        for (rect, paper) in [(ONE_TILE, [10, 20, 14, 40]), (LEDGER_TILES, [-118, 10, 246, 246])] {
            let [left, top, right, bottom] = paper;
            let laid = |x: i32, y: i32| pattern(lands(x, [left, right]), lands(y, [top, bottom]));
            let by_hand = Blur { across, down, picture: rect.pixels(), edge: Edge::Nothing, puts: paper };
            let want = blurred(rect, &by_hand, laid).expect("by hand");
            assert!(want.words.iter().any(|&word| word != 0), "⛔premise: the paper shows");
            let blur = Blur { across, down, picture: paper, edge, puts: paper };
            let room = (rect.tiles() * TILE_TEXELS * 4).max(planes(&blur, [top, top + 1]));
            let cut = bands([top, bottom], |band| planes(&blur, band) <= room).map_or(0, |cut| cut.len());
            assert_eq!(cut > 1, rect == LEDGER_TILES, "⛔premise: {edge:?} on {rect:?} in {cut} bands");
            for (got, how) in [(blurred(rect, &blur, pattern), "whole"), (blur_in(rect, &blur, pattern, room), "bands")] {
                assert!(got.expect("blur").words == want.words, "{edge:?} on {rect:?}, {how}");
            }
        }
    }
}

/// Each edge, read by ways that go in two, is the same blur of the picture
/// laid out past it by hand with nothing past that — byte for byte, whole
/// and in bands: each of its passes finds the picture past its edge as the
/// pass before left it, and the lines a band's plane holds past it — a wrap
/// holds them, where a band is near the picture's side — where they lie.
#[test]
fn a_far_blur_reads_past_every_edge_as_one_laid_out_by_hand() {
    let (across, down) = (to_three_sigma(52), to_three_sigma(100));
    assert_eq!([across, down].map(stride_of), [2, 4], "⛔premise: both go in two");
    let near = TileRect { x0: -1, y0: -1, columns: 3, rows: 3 };
    let tall = TileRect { x0: -1, y0: -1, columns: 4, rows: 8 };
    type Lands = fn(i32, [i32; 2]) -> Option<i32>;
    let edges: [(Edge, Lands); 4] = [
        (Edge::Nothing, |p, [first, end]| (first..end).contains(&p).then_some(p)),
        (Edge::Repeat, |p, [first, end]| Some(p.clamp(first, end - 1))),
        (Edge::Reflect, |p, at| Some(mirrored(p, at))),
        (Edge::Wrap, |p, at| Some(wrapped(p, at))),
    ];
    // One the ways reach past the far side of, and one its bands do not.
    for (rect, paper) in [(near, [-20, 30, 60, 90]), (tall, [-72, -20, 328, 780])] {
        for (edge, lands) in edges {
            let [left, top, right, bottom] = paper;
            let laid = |x: i32, y: i32| match (lands(x, [left, right]), lands(y, [top, bottom])) {
                (Some(x), Some(y)) => pattern(x, y),
                _ => 0,
            };
            // What the taps of a pixel of the paper reach is on the tiles.
            let puts = [left, top, right, bottom];
            let by_hand = Blur { across, down, picture: rect.pixels(), edge: Edge::Nothing, puts };
            let want = blurred(rect, &by_hand, laid).expect("by hand");
            assert!(want.words.iter().any(|&word| word != 0), "⛔premise: the paper shows");
            let blur = Blur { across, down, picture: paper, edge, puts };
            let room = (rect.tiles() * TILE_TEXELS * 4).max(planes(&blur, [top, top + 8]));
            let cut = bands([top, bottom], |band| planes(&blur, band) <= room).map_or(0, |cut| cut.len());
            assert_eq!(cut > 1, rect == tall, "⛔premise: {edge:?} on {rect:?} in {cut} bands");
            for (got, how) in [(blurred(rect, &blur, pattern), "whole"), (blur_in(rect, &blur, pattern, room), "bands")] {
                assert!(got.expect("blur").words == want.words, "{edge:?} of {paper:?}, {how}");
            }
        }
    }
}

/// White stays white however far a way reaches: 65535 under weights of
/// 65536 is 65535 · 65536 — what a u32 holds with the half beside it.
#[test]
fn white_stays_white_however_far_a_way_reaches() {
    let far = Way { sigma: 16.7, reach: 50 };
    let blur = Blur {
        across: far,
        down: far,
        picture: ONE_TILE.pixels(),
        edge: Edge::Repeat,
        puts: ONE_TILE.pixels(),
    };
    let blurred = blurred(ONE_TILE, &blur, |_, _| WHITE).expect("blur");
    assert!(blurred.words.iter().all(|&word| word == WHITE));
}

/// What a step of white from `edge` to `last` puts at each of `places`
/// along a way: by each of its passes ([`taps_of`]), the weights reaching
/// what the pass before left, rounded half up once — then, stored, to a
/// byte, (v + 128) / 257.
fn step(way: Way, [edge, last]: [i32; 2], places: Range<i32>) -> Vec<u32> {
    let far = way.reach as i32;
    let held = places.start - far..places.end + far;
    let mut line: Vec<u64> = held.clone().map(|p| if (edge..=last).contains(&p) { 65535 } else { 0 }).collect();
    for taps in taps_of(way) {
        let at = |p: i32| line.get(usize::try_from(p - held.start).ok()?).copied();
        line = held
            .clone()
            .map(|p| {
                let sum: u64 = (-(taps.each_side() as i32)..=taps.each_side() as i32)
                    .filter_map(|k| Some(u64::from(taps.weights[k.unsigned_abs() as usize]) * at(p + k * taps.stride as i32)?))
                    .sum();
                (sum + 32768) >> 16
            })
            .collect();
    }
    places.map(|p| (line[(p - held.start) as usize] as u32 + 128) / 257).collect()
}

/// A reach past what a workgroup's window holds at once — 2048 pixels of
/// the rows' one line, 256 of each of the columns' eight (gaussian.wgsl) —
/// sums over the stretches it takes as over one: a step of white spreads by
/// the weights reaching it, every pixel along. The ways reach on past what
/// is more than nothing of their Gaussian, which goes pixel by pixel
/// ([`stride_of`]): the rows' two stretches, the columns' three.
#[test]
fn a_reach_past_the_window_spreads_a_step_by_the_weights_it_reaches() {
    let first_off = |got: Vec<u32>, want: Vec<u32>| got.iter().zip(&want).position(|(g, w)| g != w);

    let rows = TileRect { x0: 0, y0: 0, columns: 24, rows: 1 };
    let across = Way { sigma: 16.0, reach: 1100 };
    assert_eq!(stride_of(across), 1, "⛔premise");
    let blur = whole(rows, across, NONE);
    let along = blurred(rows, &blur, |x, _| if x >= 1536 { WHITE } else { 0 }).expect("blur");
    let want = white(&step(across, [1536, 3071], 0..3072));
    assert_eq!(first_off(along.row(100, 0..3072), want), None, "along the rows");

    let columns = TileRect { x0: 0, y0: 0, columns: 1, rows: 12 };
    let down = Way { sigma: 16.0, reach: 300 };
    let blur = whole(columns, NONE, down);
    let downward = blurred(columns, &blur, |_, y| if y >= 768 { WHITE } else { 0 }).expect("blur");
    let want = white(&step(down, [768, 1535], 0..1536));
    assert_eq!(first_off(downward.column(100, 0..1536), want), None, "down the columns");
}

/// A way in two spreads a step as its two passes' weights do, every pixel
/// along and at every place among the strides: at strides a workgroup's
/// pixels side by side fill and at ones they do not.
#[test]
fn a_far_way_spreads_a_step_by_both_its_passes() {
    let first_off = |got: Vec<u32>, want: Vec<u32>| got.iter().zip(&want).position(|(g, w)| g != w);
    let rows = TileRect { x0: 0, y0: 0, columns: 12, rows: 1 };
    let columns = TileRect { x0: 0, y0: 0, columns: 1, rows: 12 };
    for (reach, stride) in [(50, 2), (100, 4), (250, 8), (500, 16), (800, 32)] {
        let way = to_three_sigma(reach);
        assert_eq!(stride_of(way), stride, "⛔premise");
        let want = white(&step(way, [701, 1535], 0..1536));
        let lit = |p: i32| if p >= 701 { WHITE } else { 0 };
        let along = blurred(rows, &whole(rows, way, NONE), |x, _| lit(x)).expect("blur");
        assert_eq!(first_off(along.row(100, 0..1536), want.clone()), None, "{reach} along the rows");
        let downward = blurred(columns, &whole(columns, NONE, way), |_, y| lit(y)).expect("blur");
        assert_eq!(first_off(downward.column(99, 0..1536), want), None, "{reach} down the columns");
    }
}

#[test]
fn a_blur_of_no_reach_is_refused() {
    assert!(blurred(ONE_TILE, &whole(ONE_TILE, NONE, NONE), |_, _| WHITE).is_none());
}

#[test]
fn a_reach_past_the_farthest_is_refused() {
    let far = Way { sigma: 1.0, reach: MOST_REACH + 1 };
    for blur in [whole(ONE_TILE, far, NONE), whole(ONE_TILE, NONE, far)] {
        assert!(blurred(ONE_TILE, &blur, |_, _| WHITE).is_none(), "{blur:?}");
    }
}

#[test]
fn a_way_that_reaches_by_no_sigma_is_refused() {
    for sigma in [0.0, -1.0, f64::NAN, f64::INFINITY] {
        let blur = whole(ONE_TILE, Way { sigma, reach: 2 }, NONE);
        assert!(blurred(ONE_TILE, &blur, |_, _| WHITE).is_none(), "{sigma}");
    }
    let unreached = Way { sigma: f64::NAN, reach: 0 };
    assert!(blurred(ONE_TILE, &whole(ONE_TILE, ONE, unreached), |_, _| WHITE).is_none());
}

#[test]
fn a_picture_or_a_rectangle_put_past_the_tiles_or_holding_nothing_is_refused() {
    for inside in [[-1, 0, 10, 10], [0, 0, 129, 10], [5, 5, 5, 10], [5, 9, 9, 8]] {
        let mut blur = whole(ONE_TILE, ONE, ONE);
        blur.picture = inside;
        assert!(blurred(ONE_TILE, &blur, |_, _| WHITE).is_none(), "picture {inside:?}");
        let mut blur = whole(ONE_TILE, ONE, ONE);
        blur.puts = inside;
        assert!(blurred(ONE_TILE, &blur, |_, _| WHITE).is_none(), "puts {inside:?}");
    }
}

// ---- The ledger ----

/// Each way alone and both, both edges, a picture inside the tiles and a
/// rectangle put past it, and reaches past a workgroup's pixels.
fn scenes() -> Vec<Blur> {
    let tiles = LEDGER_TILES.pixels();
    let inside = [-100, 10, 90, 200];
    vec![
        whole(LEDGER_TILES, Way { sigma: 1.0, reach: 3 }, Way { sigma: 1.7, reach: 5 }),
        whole(LEDGER_TILES, Way { sigma: 0.7, reach: 2 }, NONE),
        Blur {
            across: NONE,
            down: Way { sigma: 1.3, reach: 4 },
            picture: inside,
            edge: Edge::Repeat,
            puts: inside,
        },
        Blur {
            across: Way { sigma: 23.3, reach: 70 },
            down: Way { sigma: 0.7, reach: 2 },
            picture: inside,
            edge: Edge::Nothing,
            puts: tiles,
        },
        whole(LEDGER_TILES, Way { sigma: 0.3, reach: 1 }, Way { sigma: 11.0, reach: 33 }),
        // I-226-Q4 A: the menu's two edges past the walk's.
        Blur {
            across: Way { sigma: 2.0, reach: 6 },
            down: Way { sigma: 1.3, reach: 4 },
            picture: tiles,
            edge: Edge::Reflect,
            puts: tiles,
        },
        Blur {
            across: Way { sigma: 1.0, reach: 3 },
            down: Way { sigma: 2.0, reach: 6 },
            picture: tiles,
            edge: Edge::Wrap,
            puts: tiles,
        },
        // a-big-blur-lays-one-picture-a-second-while-dragged: both ways in
        // two.
        Blur {
            across: to_three_sigma(120),
            down: to_three_sigma(50),
            picture: inside,
            edge: Edge::Nothing,
            puts: tiles,
        },
    ]
}

/// The ledger's blurs in bands, a binding holding the tiles and no more
/// than the plane of a quarter of the rows above the middle, are the
/// blurs whole, byte for byte (connection-round-checklist ④): the lines
/// past a band its columns read are worked out again as the whole works
/// them out — in bands where both ways go, a way alone holding no plane.
#[test]
fn a_picture_in_bands_is_blurred_as_it_is_whole() {
    for blur in scenes() {
        let [_, first, _, end] = blur.puts;
        let middle = first + (end - first) / 2;
        let quarter = (end - first + 3) / 4;
        let tiles = LEDGER_TILES.tiles() * TILE_TEXELS * 4;
        let room = planes(&blur, [middle - quarter, middle]).max(tiles);
        let cut = bands([first, end], |band| planes(&blur, band) <= room);
        let count = cut.map_or(0, |cut| cut.len());
        let both = blur.across.reach > 0 && blur.down.reach > 0;
        assert_eq!(count > 1, both, "{blur:?}: {count} bands");
        let whole = blurred(LEDGER_TILES, &blur, pattern).expect("whole");
        let banded = blur_in(LEDGER_TILES, &blur, pattern, room).expect("bands");
        assert!(banded.words == whole.words, "{blur:?}: the bands put the whole's bytes");
    }
}

/// A pass reads the plane the pass before put and puts the other, so no
/// pass puts the plane the pass before read (mod.rs `plane_turns`): bands
/// of a rows' pass and a columns' each take the planes in turn, and three
/// passes go from one plane to the other.
#[test]
fn no_pass_puts_the_plane_the_pass_before_read() {
    let plane = Held::Plane { x0: 0, y0: 0, width: 1 };
    let pass = |from, to| Dispatch { from, to, words: Vec::new(), groups: (1, 1) };
    let bands: Vec<Dispatch> =
        (0..3).flat_map(|_| [pass(Held::Tiles, plane), pass(plane, Held::Tiles)]).collect();
    let turns = |passes: &[Dispatch]| plane_turns(passes);
    assert_eq!(
        turns(&bands),
        [[None, Some(0)], [Some(0), None], [None, Some(1)], [Some(1), None], [None, Some(0)], [Some(0), None]]
    );
    let three = [pass(Held::Tiles, plane), pass(plane, plane), pass(plane, Held::Tiles)];
    assert_eq!(turns(&three), [[None, Some(0)], [Some(0), Some(1)], [Some(1), None]]);
    assert_eq!(turns(&[pass(Held::Tiles, Held::Tiles)]), [[None, None]]);
}

/// The cut halves until every band fits, its bands one after another, as
/// even as whole rows go — down to bands of one row, and none past them.
#[test]
fn the_rows_halve_until_each_band_fits() {
    let rows = |band: [i32; 2]| band[1] - band[0];
    assert_eq!(bands([0, 10], |band| rows(band) <= 10), Some(vec![[0, 10]]));
    assert_eq!(
        bands([0, 10], |band| rows(band) <= 3),
        Some(vec![[0, 2], [2, 5], [5, 7], [7, 10]])
    );
    assert_eq!(bands([4, 7], |band| rows(band) <= 1), Some(vec![[4, 5], [5, 6], [6, 7]]));
    assert_eq!(bands([0, 10], |_| false), None);
}

/// A binding that holds no band of one row refuses the blur.
#[test]
fn a_picture_no_band_of_one_row_fits_is_refused() {
    assert!(blur_in(ONE_TILE, &whole(ONE_TILE, ONE, ONE), pattern, 0).is_none());
}

#[test]
fn every_device_blurs_the_pinned_picture() {
    let bytes: Vec<u8> = scenes()
        .iter()
        .flat_map(|blur| blurred(LEDGER_TILES, blur, pattern).expect("blur").words)
        .flat_map(|word| word.to_le_bytes())
        .collect();
    assert_pinned("effects/blur", &bytes);
}
