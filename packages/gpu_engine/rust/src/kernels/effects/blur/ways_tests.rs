//! What every blur laid a way at a time holds to, whatever it sums by, on a
//! real GPU.

use super::super::boxed::{BoxBlur, BoxWay, PARTS};
use super::super::extreme::{ExtremeBlur, ExtremeWay};
use super::super::gaussian::{Gaussian, Way};
use super::super::pictures::{Blurred, mirrored, pattern, tiles, wrapped};
use super::super::{Edge, Hands, TileRect, bands};
use super::{Blur, Spread, WayBlur, planes};
use crate::kernels::composite::TILE_TEXELS;
use crate::kernels::shared::room;
use crate::testing::first_engine;

type Lands = fn(i32, [i32; 2]) -> Option<i32>;

const EDGES: [(Edge, Lands); 4] = [
    (Edge::Nothing, |p, [first, end]| (first..end).contains(&p).then_some(p)),
    (Edge::Repeat, |p, [first, end]| Some(p.clamp(first, end - 1))),
    (Edge::Reflect, |p, at| Some(mirrored(p, at))),
    (Edge::Wrap, |p, at| Some(wrapped(p, at))),
];

/// Each edge, read by a way of several passes, is the same blur of the
/// picture laid out past it by hand with nothing past that — byte for byte,
/// whole and in bands: each of its passes finds the picture past its edge as
/// the pass before left it, and the lines a band's plane holds past it — a
/// wrap holds them, where a band is near the picture's side — where they
/// lie. By `across` and `down`, reaching 52 and 100.
fn reads_past_every_edge_as_one_laid_out_by_hand<W: Spread>(kernel: &WayBlur<W::By>, across: W, down: W) {
    let engine = first_engine();
    assert_eq!([across, down].map(|way| way.reach()), [52, 100], "⛔premise");
    let passes = |way: W| way.reads(false, &mut Vec::new()).len();
    assert!(passes(across) > 1 && passes(down) > 1, "⛔premise: both go in several");
    let blur_in = |rect: TileRect, blur: &Blur<W>, pixel: &dyn Fn(i32, i32) -> u32, room: u64| {
        let handed = tiles(engine, rect, pixel);
        let out = kernel.run_in(engine, (&handed, rect, [Hands::Tiles; 2]), blur, room).expect("blur");
        Blurred::read(engine, rect, &out).words
    };
    let near = TileRect { x0: -1, y0: -1, columns: 3, rows: 3 };
    let tall = TileRect { x0: -1, y0: -1, columns: 4, rows: 8 };
    // One the ways reach past the far side of, and one its bands do not.
    for (rect, paper) in [(near, [-20, 30, 60, 90]), (tall, [-72, -20, 328, 780])] {
        for (edge, lands) in EDGES {
            let [left, top, right, bottom] = paper;
            let laid = |x: i32, y: i32| match (lands(x, [left, right]), lands(y, [top, bottom])) {
                (Some(x), Some(y)) => pattern(x, y),
                _ => 0,
            };
            // What the taps of a pixel of the paper reach is on the tiles.
            let by_hand = Blur { across, down, picture: rect.pixels(), edge: Edge::Nothing, puts: paper };
            let want = blur_in(rect, &by_hand, &laid, room(engine));
            assert!(want.iter().any(|&word| word != 0), "⛔premise: the paper shows");
            let blur = Blur { across, down, picture: paper, edge, puts: paper };
            let holds = |band| planes(&blur, &blur.reads().0, band);
            let narrow = (rect.tiles() * TILE_TEXELS * 4).max(holds([top, top + 8]));
            let cut = bands([top, bottom], |band| holds(band) <= narrow).map_or(0, |cut| cut.len());
            assert_eq!(cut > 1, rect == tall, "⛔premise: {edge:?} on {rect:?} in {cut} bands");
            for (room, how) in [(room(engine), "whole"), (narrow, "bands")] {
                assert!(blur_in(rect, &blur, &pattern, room) == want, "{edge:?} of {paper:?}, {how}");
            }
        }
    }
}

#[test]
fn a_far_blur_reads_past_every_edge_as_one_laid_out_by_hand() {
    let way = |reach: u32| Way { sigma: f64::from(reach) / 3.0, reach };
    reads_past_every_edge_as_one_laid_out_by_hand(&Gaussian::new(first_engine()), way(52), way(100));
}

#[test]
fn the_most_is_read_past_every_edge_as_one_laid_out_by_hand() {
    let way = |reach| ExtremeWay { reach, what: 27 };
    reads_past_every_edge_as_one_laid_out_by_hand(&ExtremeBlur::new(first_engine()), way(52), way(100));
}

#[test]
fn boxes_read_past_every_edge_as_ones_laid_out_by_hand() {
    // 12.2 pixels four times, and 49.5 twice.
    let (across, down) = (BoxWay { radius: 12 * PARTS + 13, times: 4 }, BoxWay { radius: 49 * PARTS + 32, times: 2 });
    reads_past_every_edge_as_one_laid_out_by_hand(&BoxBlur::new(first_engine()), across, down);
}

/// In one sum they are one pass a way, whose taps every edge is read past
/// by as a near Gaussian's are: as laid out by hand all the same.
#[test]
fn boxes_in_one_sum_read_past_every_edge_as_ones_laid_out_by_hand() {
    let engine = first_engine();
    let (kernel, rect) = (Gaussian::new(engine), TileRect { x0: -1, y0: -1, columns: 3, rows: 3 });
    let paper @ [left, top, right, bottom] = [-20, 30, 60, 90];
    let way = |radius, times| BoxWay { radius, times };
    let boxes = Blur { across: way(12 * PARTS + 13, 3), down: way(5 * PARTS, 1), picture: paper, edge: Edge::Nothing, puts: paper };
    let put = |blur: Blur<BoxWay>, pixel: &dyn Fn(i32, i32) -> u32| {
        let summed = blur.in_one_sum().expect("⛔premise: less in one sum");
        let handed = tiles(engine, rect, pixel);
        let out = kernel.run(engine, (&handed, rect, [Hands::Tiles; 2]), &summed).expect("blur");
        Blurred::read(engine, rect, &out).words
    };
    for (edge, lands) in EDGES {
        let laid = |x: i32, y: i32| match (lands(x, [left, right]), lands(y, [top, bottom])) {
            (Some(x), Some(y)) => pattern(x, y),
            _ => 0,
        };
        let want = put(Blur { picture: rect.pixels(), ..boxes }, &laid);
        assert!(put(Blur { edge, ..boxes }, &pattern) == want, "{edge:?}");
    }
}

/// Whether a tap reads anything is selected by, not branched on: the tests
/// above and the boxes' and the most's own go red only on an Adreno
/// (way.wgsl's `way_reads`), which no CI runs, so the sources are read for
/// the branch that lost pixels there.
#[test]
fn what_lies_past_the_edge_is_set_aside_with_no_branch() {
    let body = |source: &'static str, name: &str| {
        let from = &source[source.find(&format!("fn {name}(")).expect("the function")..];
        &from[..from.find("\n}").expect("its end")]
    };
    let way = include_str!("way.wgsl");
    for (source, name) in [(way, "way_reads"), (way, "way_tap"), (include_str!("extreme.wgsl"), "extreme_tap")] {
        let body = body(source, name);
        assert!(body.contains("way_reads(line"), "⛔premise: {name} asks what is read:\n{body}");
        for branch in ["&&", "||", "if (!", "if (way_reads"] {
            assert!(!body.contains(branch), "{name} branches by {branch}:\n{body}");
        }
    }
}
