//! fx Median on a real GPU, checked against the middle of each square's
//! pixels put in order.

use std::sync::OnceLock;
use std::time::Instant;

use super::super::pictures::{Blurred, LEDGER_TILES, ONE_TILE, pattern, tiles};
use super::super::{Hands, TileRect, words_buffer};
use super::{BYTES_REACH, COLUMNS_BYTES, FARTHEST, LINED_REACH, Median, Medians, NEAREST, Way};
use crate::kernels::composite::{Lent, TILE, TILE_TEXELS};
use crate::kernels::effects::tests::rgba;
use crate::kernels::plugin::Pace;
use crate::kernels::shared::room;
use crate::testing::{first_engine, read_buffer};

fn kernel() -> &'static Medians {
    static KERNEL: OnceLock<Medians> = OnceLock::new();
    KERNEL.get_or_init(|| Medians::new(first_engine()))
}

/// The tiles of `rect` holding `pixel`, as `median` makes them by counts, in
/// windows a binding of `room` bytes holds — `None` where it refused them.
fn middled_in(rect: TileRect, median: &Median, pixel: impl Fn(i32, i32) -> u32, room: u64) -> Option<Blurred> {
    let engine = first_engine();
    let out = kernel().run_in(engine, (&tiles(engine, rect, pixel), rect, [Hands::Tiles; 2]), median, room)?;
    Some(Blurred::read(engine, rect, &out))
}

/// [`middled_in`] whole — and in the one pass, to the same bits, where the
/// square is small enough for it.
fn middled(rect: TileRect, median: &Median, pixel: impl Fn(i32, i32) -> u32) -> Blurred {
    let engine = first_engine();
    let counted = middled_in(rect, median, &pixel, room(engine)).expect("laid");
    let source = tiles(engine, rect, pixel);
    let near = kernel().run(engine, (&source, rect, [Hands::Tiles; 2]), median).expect("laid");
    assert!(Blurred::read(engine, rect, &near).words == counted.words, "{median:?}: the two ways differ");
    if median.reach <= LINED_REACH {
        // However many of what its pixels ask for a workgroup goes over.
        for most_asked in [0, 2, 64] {
            let lined = kernel().run_lined(engine, (&source, rect, [Hands::Tiles; 2]), median, most_asked).expect("laid");
            assert!(Blurred::read(engine, rect, &lined).words == counted.words, "{median:?}, {most_asked}: by lines it differs");
        }
    }
    counted
}

fn channel(pixel: u32, of: u32) -> u32 {
    pixel >> (8 * of) & 255
}

/// The pixel at (`x`, `y`) by its square's pixels put in order — its colours
/// by those that have one: a clear pixel has none.
fn in_order(rect: TileRect, median: &Median, pixel: &impl Fn(i32, i32) -> u32, (x, y): (i32, i32)) -> u32 {
    let reach = median.reach as i32;
    let [left, top, right, bottom] = median.paper;
    let span = |at: i32, low: i32, high: i32| {
        if (low..high).contains(&at) {
            (at - reach).max(low)..(at + reach + 1).min(high)
        } else {
            at - reach..at + reach + 1
        }
    };
    let [x0, y0, x1, y1] = rect.pixels();
    let square: Vec<u32> = span(y, top, bottom)
        .flat_map(|v| span(x, left, right).map(move |u| (u, v)))
        .map(|(u, v)| if (x0..x1).contains(&u) && (y0..y1).contains(&v) { pixel(u, v) } else { 0 })
        .collect();
    let middle = |of: u32| {
        let counted = square.iter().filter(|&&pixel| of == 3 || channel(pixel, 3) > 0);
        let mut all: Vec<u32> = counted.map(|&pixel| channel(pixel, of)).collect();
        all.sort_unstable();
        all[all.len().max(1).div_ceil(2) - 1]
    };
    let alpha = if median.with_alpha { middle(3) } else { channel(pixel(x, y), 3) };
    if alpha == 0 {
        return 0;
    }
    rgba(middle(0), middle(1), middle(2), alpha)
}

/// Whether `put` holds what the squares of `pixel` say at one in `every`
/// both ways, and at those by the paper's corners and the tiles'.
fn assert_in_order(rect: TileRect, median: &Median, pixel: impl Fn(i32, i32) -> u32, put: &Blurred, every: usize) {
    let [x0, y0, x1, y1] = rect.pixels();
    let [left, top, right, bottom] = median.paper;
    let near = |edges: [i32; 3], first: i32, end: i32| {
        edges.into_iter().flat_map(|edge| [edge - 1, edge]).filter(move |at| (first..end).contains(at))
    };
    let across: Vec<i32> = (x0..x1).step_by(every).chain(near([left, right, 0], x0, x1)).collect();
    let down: Vec<i32> = (y0..y1).step_by(every).chain(near([top, bottom, 128], y0, y1)).collect();
    for &y in &down {
        for &x in &across {
            let want = in_order(rect, median, &pixel, (x, y));
            let is = put.at(x, y);
            // A colour under a low alpha is held no finer than it.
            let near = (0..4).all(|of| channel(want, of).abs_diff(channel(is, of)) <= u32::from(of < 3 && want >> 24 < 8));
            assert!(near, "({x}, {y}) of {median:?}: {is:08x}, in order {want:08x}");
        }
    }
}

const PAPER: [i32; 4] = [-70, 20, 230, 200];

/// Every channel the middle of its square, cut at the paper's edge for a
/// pixel on it: of squares smaller than a tile and larger.
#[test]
fn a_channel_is_the_middle_of_its_square() {
    for (reach, every) in [(1, 5), (2, 11), (NEAREST, 23), (9, 23), (12, 23), (20, 23), (LINED_REACH, 41), (140, 61), (FARTHEST, 97)] {
        for with_alpha in [false, true] {
            let median = Median { paper: PAPER, reach, with_alpha };
            let put = middled(LEDGER_TILES, &median, pattern);
            assert_in_order(LEDGER_TILES, &median, pattern, &put, every);
        }
    }
}

/// A tile that shows nothing is laid by the solid ones about it where the
/// alpha is a channel too, and what is off the tiles counts as clear however
/// solid the last of them is.
#[test]
fn a_clear_tile_is_laid_by_those_about_it() {
    let rect = TileRect { x0: 0, y0: 0, columns: 2, rows: 2 };
    let corner = |x: i32, y: i32| if x < 128 && y < 128 { 0 } else { rgba(200, 90, 30, 255) };
    for reach in [5, 40] {
        let median = Median { paper: [-60, -60, 316, 316], reach, with_alpha: true };
        let put = middled(rect, &median, corner);
        assert_eq!([put.at(127, 127), put.at(0, 0)], [rgba(200, 90, 30, 255), 0], "{reach}");
        assert_in_order(rect, &median, corner, &put, 51);
    }
}

/// Where a square's pixels are as many of one as of another, the lower: two
/// columns of the paper alone, half each.
#[test]
fn of_an_even_square_the_lower_middle() {
    let median = Median { paper: [10, 10, 12, 11], reach: 1, with_alpha: false };
    let put = middled(ONE_TILE, &median, |x, _| rgba(if x == 10 { 40 } else { 41 }, 9, 200, 255));
    assert_eq!([put.at(10, 10), put.at(11, 10)], [rgba(40, 9, 200, 255); 2]);
}

/// A clear pixel counts for no colour, whatever it is told to hold: beside
/// ink it is the ink's middle that is taken, however few its pixels are —
/// and for the alpha it counts as any other.
#[test]
fn a_clear_pixel_counts_for_no_colour() {
    let speck = |x: i32, y: i32| match (x, y) {
        (60, 60) => rgba(200, 90, 30, 255),
        (61, 60) => rgba(210, 80, 40, 255),
        (62, 60) => rgba(220, 70, 50, 255),
        (60, 61) => rgba(255, 255, 255, 0),
        _ => 0,
    };
    for reach in [2, 40] {
        let kept = Median { paper: ONE_TILE.pixels(), reach, with_alpha: false };
        let put = middled(ONE_TILE, &kept, speck);
        assert_eq!([60, 61, 62].map(|x| put.at(x, 60)), [rgba(210, 80, 40, 255); 3], "{reach}");
        assert_eq!(put.at(60, 61), 0, "{reach}");
        let made = middled(ONE_TILE, &Median { with_alpha: true, ..kept }, speck);
        assert_eq!(made.at(61, 60), 0, "{reach}: three opaque of many clear");
    }
}

/// Blocks of a tile, and of some, put what one of them all does.
#[test]
fn a_block_puts_what_the_whole_does() {
    for reach in [3, 130] {
        let median = Median { paper: PAPER, reach, with_alpha: true };
        let whole = middled(LEDGER_TILES, &median, pattern);
        for tiles in [1, 2, 3] {
            let room = COLUMNS_BYTES * u64::from(tiles + 2 * median.margin());
            assert!(median.blocks(LEDGER_TILES, room).expect("fits").len() > 1);
            let put = middled_in(LEDGER_TILES, &median, pattern, room).expect("laid");
            assert!(put.words == whole.words, "{tiles} tiles a block, {reach} either way");
        }
        let short = COLUMNS_BYTES * u64::from(2 * median.margin());
        assert!(middled_in(LEDGER_TILES, &median, pattern, short).is_none());
    }
}

/// The blocks a rectangle is cut in are its tiles, each once.
#[test]
fn blocks_are_a_rectangles_tiles_each_once() {
    let rect = TileRect { x0: -3, y0: 2, columns: 7, rows: 5 };
    let median = Median { paper: PAPER, reach: 9, with_alpha: false };
    for tiles in [3, 4, 7, 9, 18, 45, 400] {
        let blocks = median.blocks(rect, COLUMNS_BYTES * tiles).expect("fits");
        let mut seen: Vec<(i32, i32)> = blocks
            .iter()
            .flat_map(|block| {
                let TileRect { x0, y0, columns, rows } = *block;
                assert!(u64::from((columns + 2) * rows) <= tiles, "{block:?} of {tiles}");
                assert!(columns <= blocks[0].columns && rows <= blocks[0].rows, "{block:?} past the first");
                (0..rows as i32).flat_map(move |down| (0..columns as i32).map(move |across| (y0 + down, x0 + across)))
            })
            .collect();
        seen.sort_unstable();
        let every: Vec<(i32, i32)> = (2..7).flat_map(|y| (-3..4).map(move |x| (y, x))).collect();
        assert_eq!(seen, every, "{tiles}");
    }
}

/// What a median by counts holds between its passes goes by its block, and
/// not by the picture: as much of a row of a thousand tiles as of one of a
/// hundred. The one pass holds nothing, and those by lines two bytes and a
/// bit for each of three channels of a pixel, or of four.
#[test]
fn it_holds_a_blocks_however_large_the_picture() {
    let holds = |reach: u32, columns: u32| {
        Median { paper: PAPER, reach, with_alpha: false }.holds(TileRect { x0: 0, y0: 0, columns, rows: 1 })
    };
    assert_eq!(holds(NEAREST, 100), 0);
    assert_eq!([holds(NEAREST + 1, 1), holds(NEAREST + 1, 64), holds(LINED_REACH, 640)], [2, 98, 980]);
    let with_alpha = Median { paper: PAPER, reach: LINED_REACH, with_alpha: true };
    assert_eq!(with_alpha.holds(TileRect { x0: 0, y0: 0, columns: 64, rows: 1 }), 130);
    assert_eq!(holds(LINED_REACH + 1, 100), holds(LINED_REACH + 1, 1000));
    assert!(holds(LINED_REACH + 1, 10) < holds(LINED_REACH + 1, 100));
}

/// A pass by counts is charged for all of a line's window: a larger one, for
/// what it has more of at least.
#[test]
fn a_wider_window_is_charged_for() {
    let charged = |reach: u32| Median { paper: PAPER, reach, with_alpha: false }.spends().charges;
    assert!(charged(FARTHEST) - charged(LINED_REACH + 1) >= 40 * 2 * u64::from(FARTHEST - LINED_REACH - 1));
}

/// The way a square is found goes by how far it reaches alone, but where no
/// binding holds the picture's lines: a byte a channel of a tile's pixels, two
/// of a plane's.
#[test]
fn a_square_is_found_the_way_that_is_quickest_there() {
    let median = |reach: u32| Median { paper: PAPER, reach, with_alpha: false };
    let way = |reach: u32, from: Hands, room: u64| median(reach).way(ONE_TILE, from, room);
    let ways = [0, 1, NEAREST, NEAREST + 1, LINED_REACH, LINED_REACH + 1, FARTHEST, FARTHEST + 1];
    let [near, lined, counted] = [Way::Near, Way::Lined, Way::Counted].map(Some);
    assert_eq!(
        ways.map(|reach| way(reach, Hands::Tiles, u64::MAX)),
        [None, near, near, lined, lined, counted, counted, None],
    );
    let bytes = 3 * TILE_TEXELS;
    for (from, holds) in [(Hands::Tiles, bytes), (Hands::Plane, 2 * bytes)] {
        assert_eq!([holds, holds - 1].map(|room| way(LINED_REACH, from, room)), [lined, counted], "{from:?}");
        assert_eq!(way(NEAREST, from, 0), near);
    }
}

/// A square of none either way, or of more than a column's window counts,
/// is refused.
#[test]
fn a_reach_past_what_a_window_counts_is_refused() {
    let engine = first_engine();
    for reach in [0, FARTHEST + 1] {
        let median = Median { paper: PAPER, reach, with_alpha: false };
        let over = (&tiles(engine, ONE_TILE, pattern), ONE_TILE, [Hands::Tiles; 2]);
        assert!(kernel().run(engine, over, &median).is_none(), "{reach}");
    }
}

/// Handed a plane, a median holds what no byte does: one colour comes
/// through as it is, and a middle that shares its byte with others is their
/// mean.
#[test]
fn a_plane_goes_through_unrounded() {
    let engine = first_engine();
    let side = TILE as i32;
    let by = |reach: u32, with_alpha: bool, value: fn(i32, i32) -> u32| -> Vec<u32> {
        let words: Vec<u32> = (0..side)
            .flat_map(|y| (0..side).map(move |x| (x, y)))
            .flat_map(|(x, y)| match value(x, y) {
                0 => [0, 0],
                // Red alone, as opaque as it says 16 bits up.
                faint if faint >> 16 != 0 => [faint & 0xffff, faint >> 16 << 16],
                red => [red | 0x1234 << 16, 0xfffe | 0xffff << 16],
            })
            .collect();
        let plane = words_buffer(engine, "median plane", &words, wgpu::BufferUsages::STORAGE);
        let median = Median { paper: [0, 0, side, side], reach, with_alpha };
        let over = (&plane, ONE_TILE, [Hands::Plane; 2]);
        let ways = [
            kernel().run_in(engine, over, &median, room(engine)),
            kernel().run(engine, over, &median),
            kernel().run_lined(engine, over, &median, 2),
        ];
        let [counted, near, lined] = ways.map(|put: Option<Lent>| -> Vec<u32> {
            read_buffer(engine, put.expect("laid").buffer())
                .chunks_exact(4)
                .take(2 * TILE_TEXELS as usize)
                .map(|word| u32::from_le_bytes(word.try_into().unwrap()))
                .collect()
        });
        assert!(counted == near, "the two ways differ at {reach}");
        assert!(counted == lined, "by lines it differs at {reach}");
        counted
    };
    let through = |value| by(1, false, value);
    let at = |words: &[u32], x: i32, y: i32| words[(y * side + x) as usize * 2..][..2].to_vec();
    let one = through(|_, _| 0xabcd);
    for (x, y) in [(0, 0), (64, 64), (127, 127)] {
        assert_eq!(at(&one, x, y), [0xabcd | 0x1234 << 16, 0xfffe | 0xffff << 16]);
    }
    // Three columns of one byte, 0x5500, 0x5510 and 0x55ff, three of each:
    // 0x10f over three is 0x5a and a third. Beside a brighter one, two of
    // them: 0x87 and a half, rounded up.
    let mixed = through(|x, _| [0x5500, 0x5510, 0x55ff, 0xf000].get(x as usize).copied().unwrap_or(0xf000));
    assert_eq!(at(&mixed, 1, 9)[0] & 0xffff, 0x555a);
    assert_eq!(at(&mixed, 2, 9)[0] & 0xffff, 0x5588);
    // A brightest one beside clear ones: a clear one has no part in it.
    let alone = through(|x, _| if x == 0 { 0xff14 } else { 0 });
    assert_eq!(at(&alone, 0, 9)[0] & 0xffff, 0xff14);
    // Nine bytes between them all, of any end, and one in five clear.
    fn scattered(x: i32, y: i32) -> u32 {
        let mixed = ((x * 977 + y * 5381) as u32).wrapping_mul(0x9e37_79b1) >> 8;
        if mixed % 5 == 0 { 0 } else { 0x7a00 + (mixed >> 4) % 0x900 }
    }
    // As faint as a clear one is by a byte, which counts for its alpha alone.
    let faint = |x: i32, y: i32| match scattered(x, y) {
        0 => 0,
        red => (0x21 + red % 0xc0) << 16 | 0x20,
    };
    for reach in [3, 8, NEAREST, LINED_REACH] {
        for with_alpha in [false, true] {
            by(reach, with_alpha, scattered);
            by(reach, with_alpha, faint);
        }
    }
}

/// An opaque picture handed in a plane is what its tiles are: the ways a
/// column's window is kept count the same — up to the farthest a byte tells
/// a line's count, and past it, where the line is of one colour.
#[test]
fn a_window_kept_by_its_counts_is_one_kept_with_its_sums() {
    let engine = first_engine();
    let rect = TileRect { x0: -1, y0: 0, columns: 3, rows: 3 };
    let opaque = |x: i32, y: i32| match (x / 8) % 3 {
        0 => pattern(x, y) | 0xff00_0000,
        _ => rgba(200, 90, 30, 255),
    };
    let [x0, y0, x1, y1] = rect.pixels();
    let words: Vec<u32> = (y0..y1)
        .flat_map(|y| (x0..x1).map(move |x| opaque(x, y)))
        .flat_map(|pixel| {
            let of = |at: u32| channel(pixel, at) * 257;
            [of(0) | of(1) << 16, of(2) | of(3) << 16]
        })
        .collect();
    let plane = words_buffer(engine, "median plane", &words, wgpu::BufferUsages::STORAGE);
    let tiles = tiles(engine, rect, opaque);
    for reach in [2, 60, BYTES_REACH, BYTES_REACH + 1] {
        let median = Median { paper: [x0 + 20, y0, x1, y1 - 30], reach, with_alpha: false };
        // To the bit of a plane: a tile would round what they are off by.
        let [counts, sums] = [(&tiles, Hands::Tiles), (&plane, Hands::Plane)].map(|(of, hands)| {
            let out = kernel().run_in(engine, (of, rect, [hands, Hands::Plane]), &median, room(engine)).expect("laid");
            read_buffer(engine, out.buffer())[..words.len() * 4].to_vec()
        });
        assert!(sums == counts, "{reach} either way");
    }
}

/// 🔬What a median costs this device, over 2048 pixels square of noise and
/// of flat fields under lines, as it is run and by counts, the quickest of
/// four — run by hand:
/// `cargo test --release -p gpu_engine --lib -- --ignored --nocapture
/// what_a_median_costs`.
#[test]
#[ignore = "measures the device: run by hand"]
fn what_a_median_costs() {
    let engine = first_engine();
    Pace::of(engine).expect("the pace");
    let rect = TileRect { x0: 0, y0: 0, columns: 16, rows: 16 };
    let noise = |x: i32, y: i32| {
        let mut h = (y * 4096 + x) as u32;
        h = (h ^ (h >> 15)).wrapping_mul(0x2c1b_3c6d);
        h = (h ^ (h >> 12)).wrapping_mul(0x297a_2d39);
        h ^ (h >> 15) | 0xff00_0000
    };
    let flat = |x: i32, y: i32| {
        let shade = if (x / 200 + y / 170) % 3 == 0 { rgba(230, 180, 160, 255) } else { rgba(90, 120, 200, 255) };
        if (x + y) % 97 < 3 { rgba(20, 20, 30, 255) } else { shade }
    };
    for (name, source) in [("noise", tiles(engine, rect, noise)), ("flat", tiles(engine, rect, flat))] {
        for reach in [1, 2, 4, 6, NEAREST, 9, 10, 12, 14, 20, 40, 100, FARTHEST] {
            let median = Median { paper: rect.pixels(), reach, with_alpha: false };
            let over = (&source, rect, [Hands::Tiles; 2]);
            let took = |run: &dyn Fn() -> Option<Lent>| {
                let timed = || {
                    let begun = Instant::now();
                    drop(run().expect("laid"));
                    engine.wait().expect("done");
                    begun.elapsed().as_secs_f64() * 1e3
                };
                (0..4).map(|_| timed()).fold(f64::MAX, f64::min)
            };
            let run = took(&|| kernel().run(engine, over, &median));
            let counted = took(&|| kernel().run_in(engine, over, &median, room(engine)));
            let lined = [0, 2, 4, 8, 64].map(|most_asked| match reach {
                ..=LINED_REACH => took(&|| kernel().run_lined(engine, over, &median, most_asked)),
                _ => 0.0,
            });
            println!("{name}, {reach}: {run:.1} ms, by counts {counted:.1}, by lines {lined:.1?}");
        }
    }
}
