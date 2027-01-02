//! The whole camera lens blur on a real GPU — its sums, its iris's table
//! and the gather — checked against what its mean gives by hand and against
//! the ledger, never against a CPU copy of it (`kernels/mod.rs` has why).
//! Most cases blur with a square iris 1.5 out, which covers the 3 × 3
//! pixels about a pixel (its half side 1.06), or 3 out: 5 × 5, its core
//! (2.4 out) 3 × 3.

use std::sync::OnceLock;
use std::sync::atomic::{AtomicU32, Ordering};
use std::time::{Duration, Instant};

use super::super::iris::{Focus, Iris};
use super::super::pictures::{Blurred, LEDGER_TILES, ONE_TILE, WHITE, mirrored, pattern, tiles, wrapped};
use super::super::{Edge, GROUP, Hands, Paper, TileRect};
use super::{BlurMap, By, EASILY_MADE, Lens, LensBlur, Light, MOST_FRINGE, MapChannel, ONLY, Passed, PutAgain, PutOver, bands, gather_share, lit_bytes, sums_bytes};
use crate::device::Engine;
use crate::kernels::effects::tests::rgba;
use crate::kernels::composite::Lent;
use crate::kernels::plugin::{Batches, CHUNK_BUDGET, Chunked, GivenUp, Pace, batched_then};
use crate::kernels::shared::{built_here, room};
use crate::testing::{
    an_engine_of_its_own, assert_pinned, first_engine, grown_past, one_pair_holds, read_buffer,
};

struct Rig {
    engine: &'static Engine,
    blur: LensBlur,
}

/// One device and one compiled pass for every test here (blend's tests
/// have why).
fn rig() -> &'static Rig {
    static RIG: OnceLock<Rig> = OnceLock::new();
    RIG.get_or_init(|| {
        let engine = first_engine();
        Rig {
            engine,
            blur: LensBlur::new(engine),
        }
    })
}

/// A square, standing square — its turns by square roots alone.
fn square() -> Iris {
    let half = 0.5f64.sqrt();
    Iris {
        sides: 4,
        roundness: 0.0,
        aspect: 1.0,
        turn: [1.0, 0.0],
        half_side: [half, half],
        side: [0.0, 1.0],
    }
}

fn lens(radius: f64) -> Lens {
    Lens {
        iris: square(),
        radius,
        fringe: 0.0,
        softness: 0.0,
        colours: [1.0; 3],
        light: Light::STORED,
        paper: None,
    }
}

/// The colours' circles of a rim of red past 0 and of blue below it, green's
/// between the two: at 1 the least three tenths smaller than the largest.
fn rim(by: f64) -> [f64; 3] {
    let less = by.abs() * 0.3;
    let [most, mid, least] = [1.0, 1.0 - less / 2.0, 1.0 - less];
    if by < 0.0 { [least, mid, most] } else { [most, mid, least] }
}

/// The paper `rect`, its edge pixels read again past it — AE's Repeat Edge
/// Pixels, the menu's Replicate.
fn repeating(rect: [i32; 4]) -> Paper {
    Paper { rect, edge: Edge::Repeat }
}

/// A blur map for `blurred`: its pixels, the channel read and its focus.
type Map<'a> = (&'a dyn Fn(i32, i32) -> u32, MapChannel, Focus);

/// `rect`'s tiles holding `pixel`, blurred by `lens` over `picture` — at
/// the levels `map` names, where given — or `None` where it refused them.
fn blurred(
    rect: TileRect,
    picture: [i32; 4],
    lens: &Lens,
    pixel: impl Fn(i32, i32) -> u32,
    map: Option<Map>,
) -> Option<Blurred> {
    blurred_in(rect, picture, (lens, map), pixel, (room(rig().engine), quick()))
}

/// `blurred`, its sums in bands a binding of `room` bytes holds and its
/// gather in the chunks `pace` cuts.
fn blurred_in(
    rect: TileRect,
    picture: [i32; 4],
    (lens, map): (&Lens, Option<Map>),
    pixel: impl Fn(i32, i32) -> u32,
    (room, pace): (u64, Pace),
) -> Option<Blurred> {
    let Rig { engine, blur } = rig();
    let map_tiles = map.map(|(pixel, _, _)| tiles(engine, rect, pixel));
    let map = map.zip(map_tiles.as_ref()).map(|((_, channel, focus), tiles)| BlurMap {
        tiles,
        channel,
        focus,
    });
    let tiles = tiles(engine, rect, pixel);
    let built = built_here();
    let by = |way| {
        ONLY.set(Some(way));
        let out = blur.run_in(engine, (&tiles, rect, [Hands::Tiles; 2]), picture, (lens, map), (room, pace));
        ONLY.set(None);
        Some(Blurred::read(engine, rect, &out?))
    };
    // 🚨Whichever way it goes: what a device is reckoned to do quicker is no
    // reason for another picture (유저: 플러그인은 모든 기기에서 같은 그림이 먼저).
    let out = by(By::Rows);
    let turned = by(By::Spectrum);
    assert_eq!(turned.is_some(), out.is_some(), "{lens:?}");
    if let Some((out, turned)) = out.as_ref().zip(turned) {
        assert!(turned.words == out.words, "{lens:?} by its spectrum");
    }
    // ↩️A lens that parted its colours had a kernel of its own made as it was
    // first run, and the canvas stood still for it (12-31).
    assert_eq!(built_here(), built, "{lens:?} runs on the kernels a lens is made with");
    out
}

/// `blurred_in` apart: its sums and gather a batch at a time, each told
/// back unwaited ([`LensBlur::run_then`]).
fn blurred_apart(
    rect: TileRect,
    picture: [i32; 4],
    (lens, map): (&Lens, Option<Map>),
    pixel: impl Fn(i32, i32) -> u32,
    (room, pace): (u64, Pace),
) -> Option<Blurred> {
    let Rig { engine, blur } = rig();
    let map_tiles = map.map(|(pixel, _, _)| tiles(engine, rect, pixel));
    let map = map.zip(map_tiles.as_ref()).map(|((_, channel, focus), tiles)| BlurMap {
        tiles,
        channel,
        focus,
    });
    let tiles = tiles(engine, rect, pixel);
    let handed = (&tiles, rect, [Hands::Tiles; 2]);
    let gathering = blur.gathering(engine, handed, picture, (lens, map), (room, pace), (None, &GivenUp::NEVER))?;
    let (tell, told) = std::sync::mpsc::channel();
    batched_then(engine, gathering, Batches::default(), GivenUp::NEVER, move |_, out| {
        let _ = tell.send(out);
    });
    let out = told.recv().expect("the blur told")?;
    Some(Blurred::read(engine, rect, &out))
}

/// A device so quick a band's gather is one chunk.
fn quick() -> Pace {
    Pace::new(0.0, 0.0)
}

/// A device whose pace cuts a gather by `lens` into chunks of `most`
/// workgroups, each invocation at its whole share: half a group more than
/// `most` take the budget, so the cut lands on it.
fn chunking(lens: &Lens, most: u64) -> Pace {
    let circles = if lens.colours == [1.0; 3] { 1 } else { 3 };
    let share = gather_share(lens.radius.floor() as u32, lens.fringe > 0.0, circles);
    let group = f64::from(GROUP * GROUP);
    Pace::new(0.0, CHUNK_BUDGET.as_secs_f64() / (f64::from(share) * group * (most as f64 + 0.5)))
}

/// `rect`'s whole tiles blurred.
fn whole(lens: &Lens, pixel: impl Fn(i32, i32) -> u32) -> Blurred {
    blurred(ONE_TILE, ONE_TILE.pixels(), lens, pixel, None).expect("blur")
}

/// White at `at` alone, on nothing.
fn one_white(at: (i32, i32)) -> impl Fn(i32, i32) -> u32 {
    move |x, y| if (x, y) == at { WHITE } else { 0 }
}

fn grey(byte: u32) -> u32 {
    rgba(byte, byte, byte, 255)
}

/// White everywhere: a pixel whose iris lies on the picture is white; at
/// its edge the iris covers less of it — 4 of 9 at a corner, 6 on a side —
/// and past it there is nothing, so the mean is that share of white:
/// 29127 and 43690, alphas 113 and 170.
#[test]
fn past_the_picture_there_is_nothing() {
    let blur = whole(&lens(1.5), |_, _| WHITE);
    assert_eq!(blur.at(64, 64), WHITE);
    assert_eq!(blur.at(0, 0), rgba(255, 255, 255, 113));
    assert_eq!(blur.at(127, 127), rgba(255, 255, 255, 113));
    assert_eq!(blur.at(5, 0), rgba(255, 255, 255, 170));
    assert_eq!(blur.at(0, 70), rgba(255, 255, 255, 170));
}

/// One white pixel spreads over the 9 about it: each holds 65535 / 9 →
/// 7282, alpha 28, of white; past them nothing.
#[test]
fn a_pixel_spreads_over_its_iris() {
    let blur = whole(&lens(1.5), one_white((64, 64)));
    let spread = rgba(255, 255, 255, 28);
    assert_eq!(blur.row(63, 62..67), [0, spread, spread, spread, 0]);
    assert_eq!(blur.row(64, 62..67), [0, spread, spread, spread, 0]);
    assert_eq!(blur.row(66, 62..67), [0; 5]);
}

/// The fringe pushes the core's light out to the edge. At 3 out the
/// outline covers 25 and the core 9: at the most fringe the core weighs
/// nothing, so white is white still, and one white pixel shows only on the
/// ring the core does not reach — 65535 / 16 → 4096, alpha 16. At half the
/// fringe the core weighs half: the weight is 25 · 2^16 − 9 · 2^15, and
/// the pixel itself keeps half — 1598, alpha 6 — and the ring 3197, 12.
#[test]
fn the_fringe_pushes_the_core_light_to_the_edge() {
    let at = |fringe: f64| Lens {
        fringe,
        ..lens(3.0)
    };
    let most = at(MOST_FRINGE);
    assert_eq!(whole(&most, |_, _| WHITE).at(64, 64), WHITE);
    let ring = whole(&most, one_white((64, 64)));
    let edge = rgba(255, 255, 255, 16);
    assert_eq!(ring.row(64, 61..68), [0, edge, 0, 0, 0, edge, 0]);
    assert_eq!(ring.at(62, 62), edge);
    let half = whole(&at(MOST_FRINGE / 2.0), one_white((64, 64)));
    let (centre, edge) = (rgba(255, 255, 255, 6), rgba(255, 255, 255, 12));
    assert_eq!(half.row(64, 61..68), [0, edge, centre, centre, centre, edge, 0]);
}

/// Where the outline and the core cover the same pixels there is nowhere
/// to push the light to, so even the most fringe blurs as none: at half a
/// pixel out each covers the pixel alone, every pixel as it was; at 2 out
/// the same 3 × 3 (half sides 1.41 and 1.13), one white pixel spread over
/// it — alpha 28.
#[test]
fn a_fringe_with_nowhere_to_go_keeps_the_light() {
    let opaque = |x, y| pattern(x, y) | 0xff00_0000;
    let blur = whole(&Lens { fringe: MOST_FRINGE, ..lens(0.5) }, opaque);
    for (x, y) in [(0, 0), (17, 40), (64, 64), (127, 3)] {
        assert_eq!(blur.at(x, y), opaque(x, y), "({x}, {y})");
    }
    let spread = rgba(255, 255, 255, 28);
    let blur = whole(&Lens { fringe: MOST_FRINGE, ..lens(2.0) }, one_white((64, 64)));
    assert_eq!(blur.row(64, 62..67), [0, spread, spread, spread, 0]);
}

/// A blur map names each pixel's level: the radius times how far its value
/// lies from the focal distance, over 255. At 382.5 out a level one off the
/// focus is 1.5 out — 3 × 3 — and the focus itself the pixel alone. Each
/// channel names its own byte of the map's pixel, premultiplied (red 200 at
/// half alpha is 100), and its luma Rec. 709's by the app's weights (74 of
/// 40, 80, 120; 16 of 0, 5, 179 — 16.4998 — where weights summing to 2^16
/// made 17).
#[test]
fn a_blur_map_names_each_pixel_level() {
    let spread = rgba(255, 255, 255, 28);
    let cases = [
        (MapChannel::Red, rgba(40, 80, 120, 255), 40.0),
        (MapChannel::Green, rgba(40, 80, 120, 255), 80.0),
        (MapChannel::Blue, rgba(40, 80, 120, 255), 120.0),
        (MapChannel::Alpha, rgba(40, 80, 120, 255), 255.0),
        (MapChannel::Luminance, rgba(40, 80, 120, 255), 74.0),
        (MapChannel::Luminance, rgba(0, 5, 179, 255), 16.0),
        (MapChannel::Red, rgba(200, 0, 0, 128), 100.0),
    ];
    for (channel, word, level) in cases {
        let at = |focal: f64, inverts: bool| {
            let focus = Focus { focal, inverts };
            let map: Map = (&move |_, _| word, channel, focus);
            let picture = ONE_TILE.pixels();
            let white = one_white((64, 64));
            let blur = blurred(ONE_TILE, picture, &lens(382.5), white, Some(map));
            blur.expect("blur").at(65, 64)
        };
        let reason = format!("{channel:?} of {word:#x}");
        assert_eq!(at(level, false), 0, "{reason}");
        assert_eq!(at(level - 1.0, false), spread, "{reason}");
        if level < 255.0 {
            assert_eq!(at(level + 1.0, false), spread, "{reason}");
        }
        assert_eq!(at(255.0 - level, true), 0, "{reason}, inverted");
    }
}

/// Where the map is in focus each pixel is itself, its neighbours blurred
/// by theirs: the white pixel and those left of it in focus, the rest at
/// the most radius.
#[test]
fn a_pixel_in_focus_is_itself() {
    let edge: &dyn Fn(i32, i32) -> u32 = &|x, _| if x <= 64 { 0 } else { WHITE };
    let focus = Focus {
        focal: 0.0,
        inverts: false,
    };
    let map: Map = (edge, MapChannel::Red, focus);
    let blur = blurred(ONE_TILE, ONE_TILE.pixels(), &lens(1.5), one_white((64, 64)), Some(map));
    let spread = rgba(255, 255, 255, 28);
    assert_eq!(blur.expect("blur").row(64, 62..67), [0, 0, WHITE, spread, 0]);
}

/// AE's Repeat Edge Pixels: past the paper its edge pixels are read again —
/// never what lies outside it — and nothing is drawn off it. On black
/// paper a white corner covers 4 of a corner pixel's 9 (113 grey) and 1 of
/// its neighbour's across (28).
#[test]
fn past_the_paper_its_edge_repeats() {
    let paper = [10, 10, 20, 20];
    let pixel = |x: i32, y: i32| match (x, y) {
        (10, 10) | (19, 19) => WHITE,
        _ if (10..20).contains(&x) && (10..20).contains(&y) => grey(0),
        _ => rgba(255, 0, 0, 255),
    };
    let blur = whole(&Lens { paper: Some(repeating(paper)), ..lens(1.5) }, pixel);
    assert_eq!(blur.at(10, 10), grey(113));
    assert_eq!(blur.at(11, 11), grey(28));
    assert_eq!(blur.at(19, 19), grey(113));
    assert_eq!(blur.at(18, 18), grey(28));
    assert_eq!(blur.at(15, 10), grey(0));
    for (x, y) in [(9, 9), (9, 15), (20, 15), (15, 20), (64, 64)] {
        assert_eq!(blur.at(x, y), 0, "({x}, {y}) off the paper");
    }
}

/// 🗣️I-226-Q4 A (유저 2026-12-16): the menu's Replicate, Reflect and Wrap
/// Around read past the paper as if it went on, its edge pixels again,
/// mirrored or wrapped round, however far the iris reaches — what a lens
/// keeping to no paper puts on a picture laid out so by hand, on the
/// paper, and nothing off it — and one that keeps to its picture on one
/// laid out with nothing. A paper four wide is reached past its far side;
/// in bands of six rows the sums hold the rows past the paper, each as the
/// edge reads it; and so they do past a picture that is the paper. A soft
/// lens's first circle lights what its second takes past it so too, an iris
/// lying on its side, its colours parted, at a blur map's levels — in focus
/// where the map holds nothing, as every third of its pixels does.
#[test]
fn past_the_paper_it_reads_as_its_edge_has_it() {
    let paper = [10, 20, 14, 40];
    let [left, top, right, bottom] = paper;
    let edges: [(Edge, fn(i32, [i32; 2]) -> i32); 4] = [
        (Edge::Nothing, |p, _| p),
        (Edge::Repeat, |p, [first, end]| p.clamp(first, end - 1)),
        (Edge::Reflect, mirrored),
        (Edge::Wrap, wrapped),
    ];
    let turned = Lens { iris: turned(3, 0.0, 1.5, [0.6, 0.8]), fringe: 200.0, ..lens(5.5) };
    let soft = Lens { softness: 0.8, ..turned };
    let parted = Lens { softness: 0.6, colours: rim(1.0), ..turned };
    let far = Lens { radius: 9.0, softness: 1.0, ..turned };
    let mapped = Some((MapChannel::Luminance, Focus { focal: 0.0, inverts: false }));
    let picture = ONE_TILE.pixels();
    // Twenty rows of sums: the tile's bytes, bands of six rows or so.
    let bands = sums_bytes([0, 0, 128, 20])[0];
    let ways = [("whole", picture, room(rig().engine)), ("bands", picture, bands), ("flush", paper, bands)];
    let is_on = |x: i32, y: i32| (left..right).contains(&x) && (top..bottom).contains(&y);
    let lenses = [(lens(5.5), None), (turned, None), (soft, None), (parted, None), (far, mapped)];
    for ((edge, lands), (lens, map)) in edges.iter().flat_map(|edge| lenses.iter().map(move |lens| (*edge, *lens))) {
        let laid = |of: &dyn Fn(i32, i32) -> u32, x: i32, y: i32| {
            let (x, y) = (lands(x, [left, right]), lands(y, [top, bottom]));
            if is_on(x, y) { of(x, y) } else { 0 }
        };
        let names = |x: i32, y: i32| if (x + y) % 3 == 0 { 0 } else { pattern(y, x) };
        let (names_laid, flat) = (|x, y| laid(&names, x, y), |x, y| laid(&pattern, x, y));
        let by_hand = map.map(|(channel, focus)| (&names_laid as &dyn Fn(i32, i32) -> u32, channel, focus));
        let by_hand = blurred(ONE_TILE, picture, &lens, flat, by_hand).expect("by hand");
        let keeps = (edge != Edge::Nothing).then_some(Paper { rect: paper, edge });
        let lens = Lens { paper: keeps, ..lens };
        // Keeping to its picture, that is the paper.
        for (how, picture, room) in ways.into_iter().filter(|way| keeps.is_some() || way.0 == "flush") {
            let map = map.map(|(channel, focus)| (&names as &dyn Fn(i32, i32) -> u32, channel, focus));
            let got = blurred_in(ONE_TILE, picture, (&lens, map), pattern, (room, quick()));
            let got = got.unwrap_or_else(|| panic!("{lens:?} {how}: {}", crate::last_error()));
            for (x, y) in (0..128).flat_map(|y| (0..128).map(move |x| (x, y))) {
                let want = if is_on(x, y) { by_hand.at(x, y) } else { 0 };
                assert_eq!(got.at(x, y), want, "{lens:?} {how} ({x}, {y})");
            }
        }
        assert!((top..bottom).any(|y| by_hand.at(left, y) != 0), "⛔premise: the paper shows");
    }
}

/// In linear light the mean is of light, not of its stored bytes: one
/// white among 9 black is 7282 of linear light, which sRGB's curve stores
/// as 94 — where as stored it is 28. A pixel alone comes back as itself,
/// every byte.
#[test]
fn in_linear_light_the_mean_is_of_light() {
    let linear = Light {
        linear: true,
        ..Light::STORED
    };
    let on_black = |x, y| if (x, y) == (64, 64) { WHITE } else { grey(0) };
    let blur = whole(&Lens { light: linear, ..lens(1.5) }, on_black);
    assert_eq!(blur.at(65, 65), grey(94));
    assert_eq!(whole(&lens(1.5), on_black).at(65, 65), grey(28));
    // The byte sRGB's curve rounds the light to is stored, as the app's
    // render target rounds it: black among eight grey 38 is 1129 of light,
    // the least that stores as 36 (35.507), and among grey 17 it is 326, one
    // under the least that stores as 16 (15.494) — so 15.
    for (shade, byte) in [(38, 36), (17, 15)] {
        let block = move |x, y| if (x, y) == (64, 64) { grey(0) } else { grey(shade) };
        let blur = whole(&Lens { light: linear, ..lens(1.5) }, block);
        assert_eq!(blur.at(64, 64), grey(byte), "among grey {shade}");
    }
    // A lone grey 42 lends a neighbour 169 (8.496): 8 — where the byte of
    // the nearest light was 9, 169 being 8's and 9's midpoint (159, 179).
    let lone = |x, y| if (x, y) == (64, 64) { grey(42) } else { grey(0) };
    assert_eq!(whole(&Lens { light: linear, ..lens(1.5) }, lone).at(65, 65), grey(8));
    let every = |x: i32, y: i32| {
        let (x, y) = (x as u32, y as u32);
        rgba(x & 255, 255 - (y & 255), (x + y) & 255, 255)
    };
    let alone = whole(&Lens { light: linear, ..lens(0.5) }, every);
    for y in [0, 50, 127] {
        for x in 0..128 {
            assert_eq!(alone.at(x, y), every(x, y), "({x}, {y})");
        }
    }
    // Spread under a byte's alpha it is clear: alpha 1 over 9 is 29 of 65535.
    let faint = one_white((64, 64));
    let faint = move |x, y| faint(x, y) & rgba(255, 255, 255, 1);
    assert_eq!(whole(&Lens { light: linear, ..lens(1.5) }, faint).at(65, 65), 0);
}

/// A row's sums run past 32 bits where boosted light lies along it: 649
/// white pixels at gain 100, 6619035 a channel each, pass 2^32 by the last.
/// 21 past it a square 30 out (43 × 43) covers that last alone, read across
/// the pass — 6619035 / 1849 → 3580, grey 14 — and 20 past it the last two.
#[test]
fn a_row_summed_past_32_bits_reads_whole() {
    let rect = TileRect {
        columns: 8,
        ..ONE_TILE
    };
    let lamp = Light {
        gain: 100.0,
        threshold: 0.0,
        ..Light::STORED
    };
    let row = |x, y| if y == 64 && x < 649 { WHITE } else { grey(0) };
    let blur = blurred(rect, rect.pixels(), &Lens { light: lamp, ..lens(30.0) }, row, None);
    assert_eq!(blur.expect("blur").row(64, 668..671), [grey(28), grey(14), grey(0)]);
}

/// The lightest there is, 6619035 a channel, passes a word at 649 pixels: one
/// row of it, read whole by a square as wide — a corner 459 out — is a grey of
/// 6619035 / 649, 40. By its low word alone it is black. One 647 wide reads as
/// much of a word as it holds.
///
/// Parted, each channel reads by a square of its own, 649 wide, 551 and 455:
/// where one's run is past a word's the others' are not.
#[test]
fn a_run_past_what_a_word_holds_reads_both() {
    let rect = TileRect { columns: 8, rows: 8, ..ONE_TILE };
    let light = Light { gain: 100.0, threshold: 0.0, ..Light::STORED };
    let row = |_, y| if y == 512 { WHITE } else { grey(0) };
    for (radius, aberration, read) in [
        (362.0, 0.0, [511, 511, 511]),
        (363.0, 0.0, [513, 513, 513]),
        (458.0, 0.0, [647, 647, 647]),
        (459.0, 0.0, [649, 649, 649]),
        (459.0, 1.0, [649, 551, 455]),
        (459.0, -1.0, [455, 551, 649]),
    ] {
        let lens = Lens { light, colours: rim(aberration), ..lens(radius) };
        let blur = blurred(rect, rect.pixels(), &lens, row, None).expect("blur");
        let [r, g, b] = read.map(|wide| (6619035.0 / f64::from(wide) / 257.0).round() as u32);
        assert_eq!(blur.at(512, 512), rgba(r, g, b, 255), "radius {radius}, parted {aberration}");
    }
}

/// A boosted light spread over what is clear covers it (🗣️I-132-Q20 a): a
/// white lamp at gain 1 is 131070 a channel, a ninth of it 14563 — past the
/// ninth of its alpha, 7282 — so its bokeh is stored at alpha 57, not 28.
/// Past white it is white: at gain 9 the lamp alone is 655350, in either
/// light.
#[test]
fn light_past_its_alpha_covers() {
    let gain = |gain: f64, linear: bool| Light {
        gain,
        threshold: 0.0,
        linear,
        ..Light::STORED
    };
    let blur = whole(&Lens { light: gain(1.0, false), ..lens(1.5) }, one_white((64, 64)));
    assert_eq!(blur.at(65, 64), rgba(255, 255, 255, 57));
    for linear in [false, true] {
        let lamp = Lens { light: gain(9.0, linear), ..lens(0.5) };
        assert_eq!(whole(&lamp, one_white((64, 64))).at(64, 64), WHITE, "linear {linear}");
    }
}

/// 🗣️a-tamaboke-is-made-with-the-lens-blur-Q1 a (유저 2026-12-30): an edge
/// as soft as asked. At 4 out and three quarters soft it is gathered 2.5 out
/// and then 1.5 — 3 × 3 pixels, twice — so one white pixel is a slope of
/// 1, 2, 3, 2, 1 ninths across and down of a ninth of it: 7282, 4855 and
/// 2427 along its row, alphas 28, 19 and 9 — and at a corner a ninth of
/// that, 3. A hard one 4 out is as large: 5 × 5.
#[test]
fn a_soft_circle_slopes_to_where_a_hard_one_ends() {
    let soft = whole(&Lens { softness: 0.75, ..lens(4.0) }, one_white((64, 64)));
    let of = |alpha: u32| if alpha == 0 { 0 } else { rgba(255, 255, 255, alpha) };
    assert_eq!(soft.row(64, 61..68), [0, 9, 19, 28, 19, 9, 0].map(of));
    assert_eq!(soft.row(62, 61..68), [0, 3, 6, 9, 6, 3, 0].map(of));
    assert_eq!(soft.row(61, 61..68), [0; 7]);
    let hard = whole(&lens(4.0), one_white((64, 64)));
    let ends = |blur: &Blurred| (0..128).filter(|&x| blur.at(x, 64) != 0).collect::<Vec<_>>();
    assert_eq!(ends(&soft), ends(&hard));
}

/// A second circle under a pixel covers its own pixel alone, and is not
/// gathered: two fifths soft at 4 out is the hard one 3.2 out, to the byte.
#[test]
fn an_edge_softer_by_less_than_a_pixel_is_the_smaller_circle() {
    let soft = Lens { softness: 0.4, ..lens(4.0) };
    assert_eq!(soft.circles(), [3.2]);
    assert!(whole(&soft, pattern).words == whole(&lens(3.2), pattern).words);
    assert_eq!(lens(4.0).circles(), [4.0]);
    assert_eq!(Lens { softness: 1.0, ..lens(4.0) }.circles(), [2.0, 2.0]);
}

/// The first circle reads the farthest round a band, whichever is gathered
/// last: what a band binds at once is told by all of them.
#[test]
fn a_band_is_as_wide_as_its_first_circle_reads() {
    let passed = Passed { across: [0, 100], paper: [-500, -500, 1000, 1000], edge: Edge::Nothing, reaches: vec![40, 3], by: vec![By::Rows; 2] };
    let puts = passed.puts([0, 8]);
    let sums = [0, 1].map(|at| sums_bytes(passed.sums(&puts, at))[0]);
    assert!(sums[0] > 2 * sums[1].max(lit_bytes(puts[0])), "⛔premise");
    assert_eq!(passed.bound([0, 8]), sums[0]);
}

/// 🚨A lens works in no more memory than it needs at a time: a new project's
/// canvas, its sums 124 MB in one, goes in bands of 32 at the most. An iris
/// that reaches far past a band keeps it as tall as what it reads: shorter,
/// it would sum the same rows over and over.
#[test]
fn a_lens_takes_as_little_memory_at_a_time_as_costs_it_little() {
    let canvas = [0, 0, 2340, 1654];
    let passed = |reach| Passed {
        across: [0, 2340],
        paper: canvas,
        edge: Edge::Nothing,
        reaches: vec![reach],
        by: vec![By::Rows],
    };
    let cut = |reach, room| bands([0, 1654], |band| passed(reach).holds(band, room)).map(|cut| cut.len());
    assert!(passed(20).bound([0, 1654]) > 3 * EASILY_MADE, "⛔premise: far more in one");
    assert_eq!(cut(20, u64::MAX), Some(8));
    assert!((0..8).all(|at| passed(20).bound([at * 206, at * 206 + 207]) <= EASILY_MADE));
    assert_eq!(cut(300, u64::MAX), Some(2), "no shorter than the rows read past it");
    assert_eq!(cut(300, EASILY_MADE), None, "what a binding refuses is refused still");
    assert_eq!(cut(0, u64::MAX), Some(4));
}

/// A circle turned binds its means, and no sums: a band by one is as wide
/// as those let it be, though it hands no light on.
#[test]
fn a_band_turned_is_as_wide_as_its_means() {
    let passed = Passed { across: [0, 100], paper: [-500, -500, 1000, 1000], edge: Edge::Nothing, reaches: vec![40], by: vec![By::Spectrum] };
    let means = lit_bytes(passed.puts([0, 8])[0]);
    assert!(means > 0, "⛔premise");
    assert_eq!(passed.bound([0, 8]), means);
}

/// What the first circle gathers is handed the second as bright as it is,
/// past white too: a white lamp at gain 9 is 655350, a ninth of it 72817,
/// and a pixel aside of the lamp has two thirds of that — 48545, 189. Cut to
/// white between the two it would be 43690, 170.
#[test]
fn light_past_white_goes_from_one_circle_to_the_next() {
    let lamp = Light { gain: 9.0, threshold: 0.0, ..Light::STORED };
    let on_black = |x, y| if (x, y) == (64, 64) { WHITE } else { grey(0) };
    let soft = whole(&Lens { softness: 0.75, light: lamp, ..lens(4.0) }, on_black);
    assert_eq!(soft.row(64, 64..68), [WHITE, grey(189), grey(94), grey(0)]);
}

/// The same answer's rim of colour: each colour a circle of its own, the
/// red's the largest past 0 and the blue's below it, the green's between. At
/// 6 out a square is 9 × 9 pixels, 0.85 as big 7 × 7 and 0.7 as big 5 × 5:
/// a white lamp of 655350 is 8091, 13374 and 26214 of each, on black — so
/// its rim is red, then yellow, and within them all three. On nothing the
/// rim covers what it shines on, though the alpha's circle is the green's.
#[test]
fn a_lens_that_parts_the_colours_gives_a_circle_a_rim() {
    let lamp = Light { gain: 9.0, threshold: 0.0, ..Light::STORED };
    let on_black = |x, y| if (x, y) == (64, 64) { WHITE } else { grey(0) };
    let parted = |aberration: f64| Lens { colours: rim(aberration), light: lamp, ..lens(6.0) };
    for (aberration, turned) in [(1.0, false), (-1.0, true)] {
        let of = |[r, g, b]: [u32; 3]| if turned { rgba(b, g, r, 255) } else { rgba(r, g, b, 255) };
        let want = [[31, 52, 102], [31, 52, 102], [31, 52, 0], [31, 0, 0], [0, 0, 0]].map(of);
        let blur = whole(&parted(aberration), on_black);
        assert_eq!(blur.row(64, 65..70), want, "{aberration}");
        let down: Vec<_> = (65..70).map(|y| blur.at(64, y)).collect();
        assert_eq!(down, want, "{aberration}, down");
    }
    // Whichever is the largest: green's, and all but green's.
    for (colours, want) in [([0.7, 1.0, 0.7], [0, 31, 0]), ([1.0, 0.7, 1.0], [31, 0, 31])] {
        let blur = whole(&Lens { colours, light: lamp, ..lens(6.0) }, on_black);
        let [r, g, b] = want;
        assert_eq!(blur.row(64, 67..69), [rgba(r, g, b, 255); 2], "{colours:?}");
    }
    let alone = whole(&Lens { colours: rim(1.0), ..lens(6.0) }, one_white((64, 64)));
    assert_eq!(alone.at(68, 64), rgba(255, 0, 0, 3), "the red alone");
}

/// Each colour is what the lens as big as its circle puts of it alone: the
/// green's as big as the lens, the blue's 0.85 and the red's 0.7 of it —
/// whatever its shape, its fringe, and what it reads past the paper.
#[test]
fn a_colour_parted_is_the_lens_as_big_as_its_circle() {
    let opaque = |x, y| pattern(x, y) | 0xff00_0000;
    let iris = turned(6, 0.3, 1.6, [0.6, 0.8]);
    for (edge, fringe) in [Edge::Repeat, Edge::Reflect, Edge::Wrap].into_iter().flat_map(|edge| [(edge, 0.0), (edge, 300.0)]) {
        let paper = Some(Paper { rect: [30, 8, 45, 120], edge });
        let of = |radius, colours| whole(&Lens { iris, fringe, colours, paper, ..lens(radius) }, opaque);
        let sizes = [0.7, 1.0, 0.85];
        let (parted, alone) = (of(9.25, sizes), sizes.map(|big| of(9.25 * big, [1.0; 3])));
        for (x, y) in (8..120).flat_map(|y| (30..45).map(move |x| (x, y))) {
            let [r, g, b] = [0, 1, 2].map(|c| alone[c].at(x, y) >> (8 * c) & 0xff);
            assert_eq!(parted.at(x, y), rgba(r, g, b, 255), "{edge:?} {fringe} ({x}, {y})");
        }
        assert!(alone[0].words != alone[1].words && alone[1].words != alone[2].words, "⛔premise: the circles differ");
    }
}

/// The fringe is each colour's own: its core is the circle's drawn smaller,
/// whichever circle — so flat colour stays as it is, however far it is
/// pushed and parted.
#[test]
fn flat_colour_parted_and_pushed_is_as_it_was() {
    let flat = rgba(200, 90, 30, 255);
    for fringe in [0.0, MOST_FRINGE] {
        let blur = whole(&Lens { fringe, colours: rim(-0.6), softness: 0.5, ..lens(12.0) }, |_, _| flat);
        assert_eq!(blur.at(64, 64), flat, "fringe {fringe}");
    }
}

/// The same answer's colour kept: an orange lamp of its own colour at gain 9
/// is past white in red and in green, and shows yellow; all of its colour
/// kept it is orange, and a quarter of it a quarter of the way. What is
/// under white is as it was, whatever is kept.
#[test]
fn a_light_past_white_keeps_as_much_of_its_colour_as_asked() {
    let kept = |preserves: f64, linear: bool| Lens {
        light: Light { gain: 9.0, threshold: 0.0, saturation: 1.0, linear, preserves },
        ..lens(0.5)
    };
    let orange = rgba(255, 128, 0, 255);
    let at = |preserves, linear| whole(&kept(preserves, linear), move |_, _| orange).at(64, 64);
    assert_eq!(at(0.0, false), rgba(255, 255, 0, 255));
    assert_eq!(at(1.0, false), orange);
    assert_eq!(at(0.25, false), rgba(255, 223, 0, 255));
    // Read in linear light its green is a quarter of the red's, and at that
    // gain still under white: 0.929 of it.
    assert_eq!((at(0.0, true), at(1.0, true)), (rgba(255, 247, 0, 255), orange));
    // Spread over nothing it covers what it lights, white its brightest there
    // too, however little of the lamp's own alpha there is.
    let brighter = Light { gain: 50.0, ..kept(1.0, false).light };
    let alone = whole(&Lens { light: brighter, ..lens(1.5) }, |x, y| if (x, y) == (64, 64) { orange } else { 0 });
    assert_eq!(alone.row(64, 62..67), [0, orange, orange, orange, 0]);
    let under = Lens { light: Light { preserves: 1.0, ..Light::STORED }, ..lens(3.0) };
    assert!(whole(&under, pattern).words == whole(&lens(3.0), pattern).words);
}

/// A gather that reads a circle a colour, and its core beside each, is taken
/// to spend as much more: what a chunk of it holds is cut by it.
#[test]
fn a_gather_of_more_circles_goes_in_smaller_chunks() {
    let one = gather_share(3, false, 1);
    assert_eq!((gather_share(3, true, 1), gather_share(3, true, 3)), (2 * one, 6 * one));
}

#[test]
fn a_lens_past_its_range_is_refused() {
    let picture = ONE_TILE.pixels();
    let refused = [
        Lens { fringe: -1.0, ..lens(1.5) },
        Lens { fringe: MOST_FRINGE + 0.5, ..lens(1.5) },
        Lens { fringe: f64::NAN, ..lens(1.5) },
        Lens { paper: Some(repeating([10, 10, 10, 20])), ..lens(1.5) },
        Lens { paper: Some(repeating([10, 20, 20, 10])), ..lens(1.5) },
        Lens { paper: Some(repeating([-1, 0, 20, 20])), ..lens(1.5) },
        Lens { paper: Some(repeating([0, 0, 129, 20])), ..lens(1.5) },
        Lens { radius: -1.0, ..lens(1.5) },
        Lens { light: Light { gain: -1.0, ..Light::STORED }, ..lens(1.5) },
        Lens { light: Light { preserves: 1.5, ..Light::STORED }, ..lens(1.5) },
        Lens { softness: -0.1, ..lens(1.5) },
        Lens { softness: 1.1, ..lens(1.5) },
        Lens { softness: f64::NAN, ..lens(1.5) },
        Lens { colours: [1.01, 1.0, 1.0], ..lens(1.5) },
        Lens { colours: [1.0, 1.0, 0.0], ..lens(1.5) },
        Lens { colours: [1.0, f64::NAN, 1.0], ..lens(1.5) },
    ];
    for lens in refused {
        assert!(blurred(ONE_TILE, picture, &lens, |_, _| WHITE, None).is_none(), "{lens:?}");
    }
}

/// A map's tiles short of the blur's rectangle are refused before a word
/// is read.
#[test]
fn a_map_short_of_its_rectangle_is_refused() {
    let Rig { engine, blur } = rig();
    let two = TileRect {
        columns: 2,
        ..ONE_TILE
    };
    let map = BlurMap {
        tiles: &tiles(engine, ONE_TILE, |_, _| WHITE),
        channel: MapChannel::Red,
        focus: Focus {
            focal: 0.0,
            inverts: false,
        },
    };
    let picture = two.pixels();
    let white = tiles(engine, two, |_, _| WHITE);
    assert!(blur.run(engine, (&white, two, [Hands::Tiles; 2]), picture, &lens(1.5), Some(map)).is_none());
}

// ---- The ledger ----

/// A hexagon, a triangle and a pentagon whose turns are worked out by square
/// roots alone, the same on every machine.
fn turned(sides: u32, roundness: f64, aspect: f64, turn: [f64; 2]) -> Iris {
    let (r3, r5) = (3f64.sqrt() / 2.0, 5f64.sqrt());
    let (half_side, side) = match sides {
        6 => ([r3, 0.5], [0.5, r3]),
        3 => ([0.5, r3], [-0.5, r3]),
        _ => (
            [(1.0 + r5) / 4.0, (10.0 - 2.0 * r5).sqrt() / 4.0],
            [(r5 - 1.0) / 4.0, (10.0 + 2.0 * r5).sqrt() / 4.0],
        ),
    };
    Iris {
        sides,
        roundness,
        aspect,
        turn,
        half_side,
        side,
    }
}

/// A square on the whole tiles; a rounded hexagon, fringed, in boosted
/// linear light on a paper it repeats; a pentagon at each of a blur map's
/// levels, its luma.
fn scenes() -> Vec<([i32; 4], Lens, Option<(MapChannel, Focus)>)> {
    let boosted = Light {
        gain: 2.0,
        threshold: 0.5,
        saturation: 0.6,
        linear: true,
        ..Light::STORED
    };
    let hexagon = Lens {
        iris: turned(6, 0.3, 1.6, [0.6, 0.8]),
        radius: 7.25,
        fringe: 250.0,
        light: boosted,
        paper: Some(repeating([-90, 20, 240, 190])),
        ..lens(0.0)
    };
    let pentagon = Lens {
        iris: turned(5, 0.5, 0.4, [-0.8, 0.6]),
        radius: 12.0,
        ..lens(0.0)
    };
    let focus = Focus {
        focal: 100.5,
        inverts: true,
    };
    // I-226-Q4 A: the menu's two edges past the walk's, the paper narrower
    // than the iris across.
    let paper = |edge| Lens {
        paper: Some(Paper { rect: [-60, 30, -52, 220], edge }),
        ..lens(9.5)
    };
    vec![
        (LEDGER_TILES.pixels(), lens(3.0), None),
        ([-100, 10, 250, 200], hexagon, None),
        ([-128, 3, 129, 256], pentagon, Some((MapChannel::Luminance, focus))),
        ([-100, 10, 250, 240], paper(Edge::Reflect), None),
        ([-100, 10, 250, 240], paper(Edge::Wrap), None),
    ]
}

/// A lamp's circle softened, parted and its colour kept: [`scenes`]'s
/// hexagon, fringed, in boosted linear light on a paper it repeats; its
/// pentagon at each of a blur map's levels; and the menu's two edges past
/// the walk's, a paper narrower than the iris across.
fn soft_scenes() -> Vec<([i32; 4], Lens, Option<(MapChannel, Focus)>)> {
    let softer = |lens: Lens, softness, aberration, preserves| Lens {
        softness,
        colours: rim(aberration),
        light: Light { preserves, ..lens.light },
        ..lens
    };
    let values = [None, Some((0.6, 0.8, 0.5)), Some((1.0, -1.0, 0.0)), Some((0.5, 0.0, 0.0)), Some((0.5, 1.0, 0.0))];
    let turned = scenes().into_iter().zip(values).filter_map(|((picture, lens, map), values)| {
        let (softness, aberration, preserves) = values?;
        Some((picture, softer(lens, softness, aberration, preserves), map))
    });
    turned.collect()
}

fn pinned(scenes: Vec<([i32; 4], Lens, Option<(MapChannel, Focus)>)>) -> Vec<u8> {
    let read: &dyn Fn(i32, i32) -> u32 = &|x, y| pattern(y, x);
    let words = scenes.into_iter().flat_map(|(picture, lens, map)| {
        let map = map.map(|(channel, focus)| (read, channel, focus));
        blurred(LEDGER_TILES, picture, &lens, pattern, map).expect("blur").words
    });
    words.flat_map(|word| word.to_le_bytes()).collect()
}

#[test]
fn every_device_blurs_the_pinned_picture() {
    assert_pinned("effects/lens-blur", &pinned(scenes()));
}

#[test]
fn every_device_softens_and_parts_the_pinned_picture() {
    assert_pinned("effects/lens-circles", &pinned(soft_scenes()));
}

// ---- Bands ----

/// The ledger's pictures blurred in bands, a binding holding a third of
/// their sums — so two bands at least —, are the pictures blurred whole,
/// byte for byte (connection-round-checklist ④): the rows past a band its
/// iris reaches are summed again as the whole sums them, on the picture
/// and on a paper whose edge repeats, at a blur map's levels too.
#[test]
fn a_picture_in_bands_is_blurred_as_it_is_whole() {
    let read: &dyn Fn(i32, i32) -> u32 = &|x, y| pattern(y, x);
    for (picture, lens, map) in scenes().into_iter().chain(soft_scenes()) {
        let map = map.map(|(channel, focus)| (read, channel, focus));
        let whole = blurred(LEDGER_TILES, picture, &lens, pattern, map).expect("whole");
        let room = sums_bytes(picture)[0] / 3;
        let banded = blurred_in(LEDGER_TILES, picture, (&lens, map), pattern, (room, quick()));
        assert!(
            banded.expect("bands").words == whole.words,
            "{picture:?}: the bands put the whole's bytes"
        );
    }
}

/// A blur map is bound whole, as the tiles are: a map larger than its
/// blur's tiles goes on a binding that holds it, the sums cut into bands to
/// fit, and is refused on one a byte short of it.
#[test]
fn a_map_past_a_binding_is_refused() {
    let Rig { engine, blur } = rig();
    let picture_tiles = tiles(engine, ONE_TILE, pattern);
    let map_tiles = tiles(engine, LEDGER_TILES, pattern);
    let map = BlurMap {
        tiles: &map_tiles,
        channel: MapChannel::Alpha,
        focus: Focus {
            focal: 100.5,
            inverts: false,
        },
    };
    let bytes = map_tiles.size();
    for (room, kept) in [(bytes, true), (bytes - 1, false)] {
        let lens = (&lens(1.5), Some(map));
        let handed = (&picture_tiles, ONE_TILE, [Hands::Tiles; 2]);
        let out = blur.run_in(engine, handed, ONE_TILE.pixels(), lens, (room, quick()));
        assert_eq!(out.is_some(), kept, "a binding of {room}");
    }
}

/// A binding that holds no band of one row's sums refuses the blur.
#[test]
fn a_picture_no_band_of_one_row_fits_is_refused() {
    let picture = ONE_TILE.pixels();
    assert!(blurred_in(ONE_TILE, picture, (&lens(1.5), None), pattern, (0, quick())).is_none());
}

// ---- Chunks ----

/// The ledger's pictures blurred a chunk of the gather at a time — rows of
/// groups where a chunk holds a row, runs along a row where it does not —
/// are the pictures blurred in one, byte for byte
/// (lens-blur-sends-every-band-in-one-submit): a chunk puts its own
/// groups' pixels, from its first column and row, and no other's.
#[test]
fn a_gather_in_chunks_puts_what_it_puts_in_one() {
    let read: &dyn Fn(i32, i32) -> u32 = &|x, y| pattern(y, x);
    for (picture, lens, map) in scenes().into_iter().chain(soft_scenes()) {
        let map = map.map(|(channel, focus)| (read, channel, focus));
        let one = blurred(LEDGER_TILES, picture, &lens, pattern, map).expect("one");
        let across = u64::from(((picture[2] - picture[0]) as u32).div_ceil(GROUP));
        for most in [across * 5, across - 7] {
            let room = room(rig().engine);
            let chunked = blurred_in(LEDGER_TILES, picture, (&lens, map), pattern, (room, chunking(&lens, most)));
            assert!(
                chunked.expect("chunks").words == one.words,
                "{picture:?} in chunks of {most} groups, {across} a row: the chunks put the one's bytes"
            );
        }
    }
}

/// Every submit of a gather holds no more groups than the device finishes
/// within the budget at their whole share — the plug-ins' law
/// (`Pace::chunk`) —, and the chunks put every group of the picture once:
/// counted from what the engine noted of its submits (submits.rs), on a
/// device of the test's own so no other test's are among them. No fringe:
/// what a chunk holds is cut by the same law with one (`gather_share`),
/// and 관제 kept new fringed runs off this machine's GPU during the user's
/// trip (lens-blur-sends-every-band-in-one-submit, 2026-11-22).
#[test]
fn a_gather_goes_in_submits_the_budget_holds() {
    let engine = an_engine_of_its_own();
    let blur = LensBlur::new(&engine);
    let lens = lens(3.0);
    let picture = LEDGER_TILES.pixels();
    let pace = chunking(&lens, 500);
    let most = pace.chunk(gather_share(3, false, 1), GROUP * GROUP);
    let tiles = tiles(&engine, LEDGER_TILES, pattern);
    let before = engine.queue.submits.kept_now().last().map_or(0, |submit| submit.number);
    let handed = (&tiles, LEDGER_TILES, [Hands::Tiles; 2]);
    let out = blur.run_in(&engine, handed, picture, (&lens, None), (room(&engine), pace));
    assert!(out.is_some(), "the blur ran");
    let gathers: Vec<u64> = engine
        .queue
        .submits
        .kept_now()
        .iter()
        .filter(|submit| submit.number > before && submit.dispatches == 1)
        // Whichever machine built it wrote the path: one built on Windows
        // for a tablet has it with `\`, which is no parting there.
        .filter(|submit| submit.by.file().rsplit(['/', '\\']).next() == Some("lens.rs"))
        .map(|submit| submit.groups)
        .collect();
    let groups = |edge: i32| u64::from((edge as u32).div_ceil(GROUP));
    let all = groups(picture[2] - picture[0]) * groups(picture[3] - picture[1]);
    assert_eq!(most, 500, "⛔전제: the pace cuts chunks of 500");
    assert!(gathers.len() > 1, "a gather of {all} groups in chunks of {most}: {gathers:?}");
    assert!(gathers.iter().all(|&groups| groups <= most), "{gathers:?}");
    assert_eq!(gathers.iter().sum::<u64>(), all, "{gathers:?}");
}

// ---- Apart ----

/// The ledger's pictures blurred apart — in bands, in chunks, a batch at a
/// time each told back unwaited — are the pictures blurred at once, byte
/// for byte (lens-blur-sends-every-band-in-one-submit-Q1 a): the batches
/// cut nothing but when the next goes.
#[test]
fn a_blur_apart_puts_what_it_puts_at_once() {
    let read: &dyn Fn(i32, i32) -> u32 = &|x, y| pattern(y, x);
    for (picture, lens, map) in scenes().into_iter().chain(soft_scenes()) {
        let map = map.map(|(channel, focus)| (read, channel, focus));
        let one = blurred(LEDGER_TILES, picture, &lens, pattern, map).expect("one");
        let across = u64::from(((picture[2] - picture[0]) as u32).div_ceil(GROUP));
        let cuts = [
            (room(rig().engine), quick()),
            (sums_bytes(picture)[0] / 3, quick()),
            (room(rig().engine), chunking(&lens, across - 7)),
        ];
        for (room, pace) in cuts {
            let apart = blurred_apart(LEDGER_TILES, picture, (&lens, map), pattern, (room, pace));
            assert!(apart.expect("apart").words == one.words, "{picture:?}: apart, the one's bytes");
        }
    }
}

/// A blur run apart at the engine's own pace and room puts what its run
/// at once puts ([`LensBlur::run_then`], [`LensBlur::run`]).
#[test]
fn a_blur_run_apart_puts_what_its_run_puts() {
    let Rig { engine, blur } = rig();
    let (picture, lens, _) = scenes().swap_remove(1);
    let tiles = tiles(engine, LEDGER_TILES, pattern);
    let handed = (&tiles, LEDGER_TILES, [Hands::Tiles; 2]);
    let one = blur.run(engine, handed, picture, &lens, None).expect("at once");
    let one = Blurred::read(engine, LEDGER_TILES, &one);
    let (tell, told) = std::sync::mpsc::channel();
    blur.run_then(engine, handed, picture, (&lens, None), (None, GivenUp::NEVER), move |_, out| {
        let _ = tell.send(out);
    });
    let apart = told.recv().expect("the blur told").expect("apart");
    assert!(Blurred::read(engine, LEDGER_TILES, &apart).words == one.words, "apart, the one's bytes");
}

/// 🚨THE ANR OF THE CARD (lens-blur-sends-every-band-in-one-submit, 🔬Galaxy
/// Tab 12-18: a large lens blur's whole gather went in one body — 16 s of
/// the GPU's, 30 past with a fringe — and the UI's read of a pool, waiting
/// for all the GPU was handed, waited for all of it): a wait for the GPU
/// beside a blur apart waits for a batch of it, not the blur — in one pair
/// of many at the least ([`one_pair_holds`]), the blur at once and the wait
/// beside it read back to back. ↩️Read once, the blur at once the moment its
/// size was found: red in a landing's crate run 2026-12-19, 2.90 s beside a
/// blur of 1.10.
#[test]
fn a_wait_beside_a_blur_apart_waits_for_a_batch_not_the_blur() {
    let engine = an_engine_of_its_own();
    let blur = LensBlur::new(&engine);
    Pace::of(&engine).expect("the device's pace, measured before the blur is timed");
    // A read beside waits for a batch, held to a chunk's budget at first:
    // the blur at once takes twice the four of them the check allows.
    let (rect, lens) = a_blur_of_a_while(&engine, &blur, CHUNK_BUDGET * 8).expect("⛔premise");
    let picture = rect.pixels();
    let tiles = tiles(&engine, rect, pattern);
    let handed = (&tiles, rect, [Hands::Tiles; 2]);
    let small = crate::kernels::shared::words_buffer(&engine, "read beside", &[1; 4], wgpu::BufferUsages::COPY_SRC);
    let beside = || {
        let (tell, told) = std::sync::mpsc::channel();
        blur.run_then(&engine, handed, picture, (&lens, None), (None, GivenUp::NEVER), move |_, out| {
            let _ = tell.send(out.is_some());
        });
        let beside = Instant::now();
        engine.read_buffer(&small).expect("the read beside");
        let waited = beside.elapsed();
        assert!(told.recv().expect("the blur told"), "the blur apart ran");
        waited
    };
    let held = one_pair_holds(
        || (took_at_once(&engine, &blur, (rect, &lens)).expect("the blur at once"), beside()),
        |(whole, waited)| waited * 4 < whole,
    );
    assert!(held.is_ok(), "the blur at once and a read beside it apart, read in pairs: {held:?}");
}

#[test]
fn a_small_blur_apart_has_all_gone_before_any_of_it_is_told() {
    let engine = an_engine_of_its_own();
    let blur = LensBlur::new(&engine);
    let pace = Pace::of(&engine).expect("the device's pace");
    let (tiles, lens) = (tiles(&engine, ONE_TILE, pattern), lens(2.0));
    let (handed, picture) = ((&tiles, ONE_TILE, [Hands::Tiles; 2]), ONE_TILE.pixels());
    let laid = blur.gathering(&engine, handed, picture, (&lens, None), (room(&engine), pace), (None, &GivenUp::NEVER)).expect("laid");
    assert_eq!((laid.batches().size(), laid.pieces.len()), (2, 2), "⛔premise: small for this device");
    drop(laid);
    fn gone(engine: &Engine) -> u64 {
        engine.queue.submits.kept_now().last().map_or(0, |submit| submit.number)
    }
    let (tell, told) = std::sync::mpsc::channel();
    // On the engine's thread, where a batch is told: none is, meanwhile.
    let before = gone(&engine);
    let by_then = engine.on_thread(|| {
        blur.run_then(&engine, handed, picture, (&lens, None), (None, GivenUp::NEVER), move |engine, out| {
            let _ = tell.send(out.is_some().then(|| gone(engine)));
        });
        gone(&engine)
    });
    let last = told.recv().expect("the blur told").expect("the blur apart ran");
    assert!(by_then >= before + 2, "its sums and its gather: {before} → {by_then}");
    assert_eq!(by_then, last, "none of it went once some was told");
}

/// 🚨A RUN NOBODY WAITS FOR ANY MORE GOES NO FURTHER (card
/// a-tamabokes-radius-dragged-shows-its-last-picture-seconds-late): given up,
/// what is on its way of it is all of it, and it is told there with nothing
/// made — and one given up before it began sends nothing.
#[test]
fn a_blur_given_up_sends_no_more_than_is_on_its_way() {
    let engine = an_engine_of_its_own();
    let blur = LensBlur::new(&engine);
    let lens = lens(9.0);
    let tiles = tiles(&engine, ONE_TILE, pattern);
    let (handed, picture) = ((&tiles, ONE_TILE, [Hands::Tiles; 2]), ONE_TILE.pixels());
    // Of its own words, each told apart.
    let run = |word: &'static AtomicU32, meanwhile: &dyn Fn()| {
        let laid = blur.gathering(&engine, handed, picture, (&lens, None), (room(&engine), chunking(&lens, 1)), (None, &GivenUp::NEVER));
        let gathering = laid.expect("laid");
        let pieces = gathering.pieces.len() as u64;
        assert!(pieces > 20, "⛔premise: many, {pieces}");
        let sent = || engine.queue.submits.kept_now().last().map_or(0, |submit| submit.number);
        let (tell, told) = std::sync::mpsc::channel();
        // SAFETY: `word` lives for good.
        let given_up = unsafe { GivenUp::told_by(word.as_ptr()) };
        // On the engine's thread, where a batch is told: none is, meanwhile.
        let before = engine.on_thread(|| {
            let before = sent();
            batched_then(&engine, gathering, Batches::default(), given_up, move |_, out| {
                let _ = tell.send(out.is_some());
            });
            meanwhile();
            before
        });
        (told.recv().expect("the blur told"), engine.on_thread(sent) - before, pieces)
    };
    static WAITED: AtomicU32 = AtomicU32::new(0);
    let (made, went, pieces) = run(&WAITED, &|| ());
    assert!(made && went >= pieces, "⛔premise: waited for, all of it: {went} of {pieces}");
    static BEGUN: AtomicU32 = AtomicU32::new(0);
    let (made, went, _) = run(&BEGUN, &|| BEGUN.store(1, Ordering::Relaxed));
    assert_eq!((made, went), (false, 1), "its first batch alone");
    static BEFORE: AtomicU32 = AtomicU32::new(GivenUp::SO);
    // SAFETY: `BEFORE` lives for good.
    let given_up = unsafe { GivenUp::told_by(BEFORE.as_ptr()) };
    // None kept of the runs above: one would be taken again, and not counted.
    engine.on_thread(|| engine.spares.rest());
    let (made, (tell, told)) = (engine.spares.made(), std::sync::mpsc::channel());
    blur.run_then(&engine, handed, picture, (&lens, None), (None, given_up), move |_, out| {
        let _ = tell.send(out.is_some());
    });
    assert!(!told.recv().expect("the blur told"), "given up before it was laid");
    assert_eq!(engine.spares.made(), made, "and no memory made for it");
    assert_eq!(run(&BEFORE, &|| ()).0, false, "given up before it began");
    assert_eq!(run(&BEFORE, &|| ()).1, 0, "and none of it went");
}

/// 🚨WHAT NOBODY ASKED FOR KEEPS THE DEVICE NO LONGER THAN A SCREEN'S
/// PICTURE: a blur run before the pen is down goes in many more submits than
/// one waited for, and puts the same.
#[test]
fn a_blur_nobody_waits_for_yet_goes_in_parts_of_a_screens_picture() {
    let engine = an_engine_of_its_own();
    let blur = LensBlur::new(&engine);
    let lens = lens(9.0);
    // Its gather in some ten chunks, of a tile's 256 groups.
    engine.plugin_pace.set(chunking(&lens, 24)).expect("a fresh engine's pace");
    let tiles = tiles(&engine, ONE_TILE, pattern);
    let (handed, picture) = ((&tiles, ONE_TILE, [Hands::Tiles; 2]), ONE_TILE.pixels());
    let run = |given_up: GivenUp| {
        let sent = || engine.queue.submits.kept_now().last().map_or(0, |submit| submit.number);
        let (tell, told) = std::sync::mpsc::channel();
        let before = engine.on_thread(|| {
            let before = sent();
            blur.run_then(&engine, handed, picture, (&lens, None), (None, given_up), move |_, out| {
                let _ = tell.send(out);
            });
            before
        });
        let out = told.recv().expect("the blur told").expect("it ran");
        let went = engine.on_thread(sent) - before;
        (Blurred::read(&engine, ONE_TILE, &out).words, went)
    };
    static AHEAD: AtomicU32 = AtomicU32::new(GivenUp::AHEAD);
    // SAFETY: the word lives for good.
    let (ahead, parts) = run(unsafe { GivenUp::told_by(AHEAD.as_ptr()) });
    let (waited, whole) = run(GivenUp::NEVER);
    assert!(parts >= 3 * whole, "{parts} submits ahead, {whole} waited for");
    assert!(ahead == waited, "the same bytes");
}

/// What `blur` by `lens` over `rect` takes at once, waited for.
fn took_at_once(engine: &Engine, blur: &LensBlur, (rect, lens): (TileRect, &Lens)) -> Option<Duration> {
    let tiles = tiles(engine, rect, pattern);
    let at_once = Instant::now();
    let out = blur.run(engine, (&tiles, rect, [Hands::Tiles; 2]), rect.pixels(), lens, None)?;
    engine.wait()?;
    drop(out);
    Some(at_once.elapsed())
}

/// A blur that holds `engine`'s device `past` at once, however quick it
/// is ([`grown_past`]): 12 columns of tiles at a radius
/// of 150, their rows twice as many each time to 96 — a binding holds them
/// —, then the radius. ↩️12 × 12 tiles at 150, fixed, till 관제 12-19
/// 00:2x: 24.9 ms on the main PC. ↩️Four radii at the most, to 1200, till
/// 관제 12-22: 776 ms there where 800 were asked.
fn a_blur_of_a_while(engine: &Engine, blur: &LensBlur, past: Duration) -> Option<(TileRect, Lens)> {
    let scene = |size: u32| {
        let rows = 12 << size.min(3);
        let rect = TileRect { x0: 0, y0: 0, columns: 12, rows };
        (rect, lens(150.0 * f64::from(1 << size.saturating_sub(3))))
    };
    let took = |size| {
        let (rect, lens) = scene(size);
        took_at_once(engine, blur, (rect, &lens))
    };
    grown_past(past, 0..=8, took).map(|(size, _)| scene(size))
}

/// 🔬What a row of the iris costs a gather on this device, in its pace's
/// charges ([`super::ROW_CHARGES`]) — run by hand:
/// `cargo test a_row_of_the_iris_charges -- --ignored --nocapture`. A new
/// project's canvas (2340 × 1654, the app's brush_canvas_defaults.dart) at
/// radii 75 and 150, each the quickest of three, its gather in one: what
/// the 150 rows more cost over its pixels, against the pace. ⛔No more
/// radius and no fringe on this machine's GPU during the user's trip
/// (관제 2026-11-22, lens-blur-sends-every-band-in-one-submit: a radius it
/// has drawn).
#[test]
#[ignore = "measures the device: run by hand"]
fn a_row_of_the_iris_charges() {
    let Rig { engine, blur } = rig();
    let pace = Pace::of(engine).expect("the pace");
    let picture = [0, 0, 2340, 1654];
    let tile = crate::kernels::composite::TILE;
    let rect = TileRect {
        x0: 0,
        y0: 0,
        columns: 2340u32.div_ceil(tile),
        rows: 1654u32.div_ceil(tile),
    };
    let tiles = tiles(engine, rect, pattern);
    let took = |radius: f64, aberration: f64| {
        let run = || {
            let started = std::time::Instant::now();
            let lens = (&Lens { colours: rim(aberration), ..lens(radius) }, None);
            let handed = (&tiles, rect, [Hands::Tiles; 2]);
            let out = blur.run_in(engine, handed, picture, lens, (room(engine), quick()));
            let out = out.expect("blur");
            crate::testing::done_here(engine).expect("done");
            drop(out);
            started.elapsed().as_secs_f64()
        };
        (0..3).map(|_| run()).fold(f64::MAX, f64::min)
    };
    for (circles, aberration) in [("a circle", 0.0), ("a circle a colour", 1.0)] {
        let (near, far) = (took(75.0, aberration), took(150.0, aberration));
        let per_row = (far - near) / (2340.0 * 1654.0 * 150.0);
        println!(
            "{circles} · pace {pace:?} · radius 75 {near:.4} s · 150 {far:.4} s · a row {per_row:e} s a pixel · {:.2} charges",
            per_row / pace.pixel()
        );
    }
}

/// The app's 玉ボケ (its app_fx_preset.dart's `bokeh`) over the paper `rect`.
fn tamaboke(rect: [i32; 4]) -> Lens {
    Lens {
        fringe: 150.0,
        softness: 0.1,
        colours: rim(0.3),
        light: Light { gain: 25.0, threshold: 110.0 / 255.0, saturation: 1.0, linear: true, preserves: 0.5 },
        paper: Some(repeating(rect)),
        ..lens(50.0)
    }
}

/// 🔬What a softened edge and a rim of colour cost beside the blur without
/// them, on this device: a new project's canvas at the radius the app's 玉ボケ
/// blurs at and at three times it, each the middle of five — and that 玉ボケ
/// whole, at once and apart as the app runs it: what is between the two is
/// waited. Run by hand, as [`a_row_of_the_iris_charges`].
#[test]
#[ignore = "measures the device: run by hand"]
fn what_a_rim_and_a_soft_edge_take() {
    let Rig { engine, blur } = rig();
    let tile = crate::kernels::composite::TILE;
    let picture = [0, 0, 2340, 1654];
    let rect = TileRect { x0: 0, y0: 0, columns: 2340u32.div_ceil(tile), rows: 1654u32.div_ceil(tile) };
    let tiles = tiles(engine, rect, pattern);
    let took = |lens: &Lens| {
        let mut took: Vec<f64> = (0..5)
            .map(|_| {
                let started = Instant::now();
                let out = blur.run(engine, (&tiles, rect, [Hands::Tiles; 2]), picture, lens, None).expect("blur");
                crate::testing::done_here(engine).expect("done");
                drop(out);
                started.elapsed().as_secs_f64() * 1000.0
            })
            .collect();
        took.sort_by(f64::total_cmp);
        took[2]
    };
    for radius in [50.0, 150.0] {
        let plain = lens(radius);
        let ways = [("as it was", 0.0, 0.0), ("soft", 0.2, 0.0), ("parted", 0.0, 0.5), ("both", 0.2, 0.5)];
        for (name, softness, aberration) in ways {
            let lens = Lens { softness, colours: rim(aberration), ..plain };
            // Compiled, its spares made.
            took(&lens);
            println!("RIM radius {radius} · {name} · {:.1} ms", took(&lens));
        }
    }
    let whole = tamaboke(picture);
    took(&whole);
    println!("RIM the app's · at once · {:.1} ms", took(&whole));
    let mut apart: Vec<f64> = (0..5)
        .map(|_| {
            let (tell, told) = std::sync::mpsc::channel();
            let started = Instant::now();
            blur.run_then(engine, (&tiles, rect, [Hands::Tiles; 2]), picture, (&whole, None), (None, GivenUp::NEVER), move |_, out| {
                let _ = tell.send(out.is_some());
            });
            assert!(told.recv().expect("told"), "the blur apart ran");
            started.elapsed().as_secs_f64() * 1000.0
        })
        .collect();
    apart.sort_by(f64::total_cmp);
    println!("RIM the app's · apart · {:.1} ms", apart[2]);
}

// ---- Since a run before ----

/// Six tiles across and four down: a change one tile in from a side is
/// put again apart from the far side at the radii here.
const SINCE_TILES: TileRect = TileRect { x0: -1, y0: -1, columns: 6, rows: 4 };

/// `pattern`, but the tiles `changed` hold another of it.
fn changed_in(changed: TileRect) -> impl Fn(i32, i32) -> u32 {
    let [left, top, right, bottom] = changed.pixels();
    move |x, y| {
        let inside = (left..right).contains(&x) && (top..bottom).contains(&y);
        if inside { pattern(y + 5, x + 9) } else { pattern(x, y) }
    }
}

/// What a blur of `lens` over `picture` puts over [`SINCE_TILES`] of
/// `pixel`, laid out as `put` — whole, or the pixels `again` says over what
/// it says lies under them —, its sums in bands a binding of `room` bytes
/// holds: as many bytes as it lays.
fn put_over(
    picture: [i32; 4],
    lens: &Lens,
    pixel: impl Fn(i32, i32) -> u32,
    (put, room): (Hands, u64),
    again: Option<PutOver<'_>>,
) -> Option<(Lent, Vec<u8>)> {
    let Rig { engine, blur } = rig();
    let tiles = tiles(engine, SINCE_TILES, pixel);
    let handed = (&tiles, SINCE_TILES, [Hands::Tiles, put]);
    let mut gathering = blur.gathering(engine, handed, picture, (lens, None), (room, quick()), (again, &GivenUp::NEVER))?;
    while gathering.goes_on() {
        gathering.submit_next(engine);
    }
    let mut bytes = read_buffer(engine, gathering.out.buffer());
    bytes.truncate(put.bytes(SINCE_TILES) as usize);
    Some((gathering.out, bytes))
}

/// 🚨A BLUR PUT AGAIN SINCE ANOTHER IS THE BLUR WHOLE (관제 2026-12-19,
/// a-stroke-under-a-lens-blurs-the-whole-row-again 「시험의 기준은 화소」):
/// what changed in a tile blurred again over what the blur before it put
/// ([`LensBlur::put_again`]) is it blurred whole, byte for byte — tiles or
/// a plane, in bands or whole —, on the picture and on a paper whose edge
/// repeats, mirrors or wraps round, a change at the middle, beside the
/// paper's right side and at a corner; and past a tile's reach, round.
#[test]
fn a_blur_put_again_since_another_is_the_blur_whole() {
    let Rig { engine, .. } = rig();
    let boosted = Light { gain: 2.0, threshold: 0.5, saturation: 0.6, linear: true, ..Light::STORED };
    let hexagon = Lens {
        iris: turned(6, 0.3, 1.6, [0.6, 0.8]),
        radius: 7.25,
        fringe: 250.0,
        light: boosted,
        paper: Some(repeating([-90, -60, 500, 300])),
        ..lens(0.0)
    };
    let round = Lens { iris: turned(6, 1.0, 1.0, [1.0, 0.0]), ..lens(200.0) };
    let paper = |edge| Lens { paper: Some(Paper { rect: [-60, -30, 400, 220], edge }), ..lens(9.5) };
    let (grid, picture) = (SINCE_TILES.pixels(), [-100, -80, 520, 320]);
    let scenes = [
        (grid, lens(3.0)),
        (grid, round),
        (picture, hexagon),
        (picture, paper(Edge::Reflect)),
        (picture, paper(Edge::Wrap)),
        // Two circles, one after another, and a circle a colour.
        (grid, Lens { softness: 0.4, colours: rim(0.5), ..round }),
        (picture, Lens { softness: 0.8, colours: rim(-1.0), ..hexagon }),
        (picture, Lens { softness: 0.5, ..paper(Edge::Reflect) }),
        (picture, Lens { softness: 1.0, colours: rim(1.0), ..paper(Edge::Wrap) }),
    ];
    let one = |x0, y0| TileRect { x0, y0, columns: 1, rows: 1 };
    for (picture, lens) in scenes {
        for changed in [one(2, 1), one(3, 0), one(-1, -1)] {
            let Some(again) = LensBlur::put_again(SINCE_TILES, picture, &lens, changed) else {
                // A corner's change wrapped round both ways: read past
                // every side, it is run whole.
                let wraps = matches!(lens.paper, Some(Paper { edge: Edge::Wrap, .. }));
                assert!(wraps && changed == one(-1, -1), "⛔premise: {lens:?} at {changed:?} is put again apart");
                continue;
            };
            for put in [Hands::Tiles, Hands::Plane] {
                let whole = (put, room(engine));
                let (before, _) = put_over(picture, &lens, pattern, whole, None).expect("before");
                let (_, want) = put_over(picture, &lens, changed_in(changed), whole, None).expect("whole");
                // A third of its sums — or a band of eight rows and its
                // reach, or what it puts, where either is more.
                let [left, _, right, _] = picture;
                let eight = sums_bytes([left, 0, right, 2 * lens.radius as i32 + 8])[0];
                let banded = (sums_bytes(picture)[0] / 3).max(eight).max(put.bytes(SINCE_TILES));
                for room in [room(engine), banded] {
                    let again = PutOver { pixels: again.pixels, under: Some(before.buffer()) };
                    let got = put_over(picture, &lens, changed_in(changed), (put, room), Some(again));
                    let (_, got) = got.unwrap_or_else(|| panic!("put again: {}", crate::testing::last_error()));
                    assert!(got == want, "{lens:?} at {changed:?} as {put:?}, room {room}: the whole's bytes");
                }
            }
        }
    }
}

/// 🚨WHAT IS PUT AGAIN IS WHAT THE IRIS REACHES, not the tiles it lies in
/// (card a-stroke-under-a-lens-blur-lags-the-pen, 2026-12-31): a stroke's
/// write waits for its lens.
#[test]
fn what_is_put_again_is_what_the_iris_reaches() {
    let changed = TileRect { x0: 2, y0: 1, columns: 1, rows: 1 };
    let again = LensBlur::put_again(SINCE_TILES, SINCE_TILES.pixels(), &lens(9.5), changed);
    let tiles = TileRect { x0: 1, y0: 0, columns: 3, rows: 3 };
    let pixels = [256 - 10, 128 - 10, 384 + 10, 256 + 10];
    assert_eq!(again, Some(PutAgain { tiles, pixels }));
}

/// 🚨A BLUR RECKONED TO BE BACK WITHIN HALF A BUDGET WAITS ONCE: its sums
/// and gathers go to the device in one batch, a soft circle's second with
/// them — one reckoned to take longer waits for its first sums, as every
/// blur had.
#[test]
fn a_small_blurs_sums_and_gathers_go_in_one_batch() {
    let Rig { engine, blur } = rig();
    let handed = tiles(engine, SINCE_TILES, pattern);
    let handed = (&handed, SINCE_TILES, [Hands::Tiles; 2]);
    let batch = |lens: &Lens, pace| {
        let laid = blur.gathering(engine, handed, SINCE_TILES.pixels(), (lens, None), (room(engine), pace), (None, &GivenUp::NEVER));
        let laid = laid.expect("laid");
        (laid.batches().size(), laid.pieces.len())
    };
    let hard = lens(9.5);
    let [left, top, right, bottom] = SINCE_TILES.pixels();
    let groups = u64::from(GROUP).pow(2);
    let groups = (right - left) as u64 * (bottom - top) as u64 / groups;
    assert_eq!(batch(&hard, chunking(&hard, groups * 2)), (2, 2), "half a budget: both at once");
    assert_eq!(batch(&hard, chunking(&hard, groups * 2 - 1)), (1, 2), "past half a budget: the sums first");
    let soft = Lens { softness: 0.8, ..hard };
    assert_eq!(batch(&soft, quick()), (4, 4), "two circles, quick: all four at once");
    // Either alone would be back within half of it.
    assert_eq!(batch(&soft, chunking(&hard, groups * 6 / 5)), (1, 4), "their gathers reckoned together");
}
