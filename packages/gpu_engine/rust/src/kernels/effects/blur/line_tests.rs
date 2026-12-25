//! The blur along a way on a real GPU, checked against the ledger and
//! against what its taps give by hand — never against a CPU copy of them
//! (`kernels/mod.rs` has why). A tap at a pixel's edge falls half on each
//! side; every hand case is worked on the 16-bit premultiplied scale, the
//! taps' sum over taps · 2^16 rounded half up, then stored.

use std::sync::OnceLock;

use super::super::pictures::{
    Blurred, LEDGER_TILES, ONE_TILE, WHITE, mirrored, pattern, tiles, white, wrapped,
};
use super::super::{Edge, Hands, TileRect, bands};
use super::{IDENTITY, LineBlur, LinePass, MOST_TAPS, planes, puts};
use crate::device::Engine;
use crate::kernels::composite::TILE_TEXELS;
use crate::kernels::effects::tests::rgba;
use crate::testing::{assert_pinned, first_engine};

struct Rig {
    engine: &'static Engine,
    blur: LineBlur,
}

/// One device and one compiled pass for every test here (blend's tests
/// have why).
fn rig() -> &'static Rig {
    static RIG: OnceLock<Rig> = OnceLock::new();
    RIG.get_or_init(|| {
        let engine = first_engine();
        Rig {
            engine,
            blur: LineBlur::new(engine),
        }
    })
}

/// The tiles of `rect` holding `pixel`, blurred by `passes` over `plate` —
/// `None` where the blur refused them.
fn blur(
    rect: TileRect,
    plate: [i32; 4],
    passes: &[LinePass],
    pixel: impl Fn(i32, i32) -> u32,
) -> Option<Blurred> {
    blur_past(rect, (plate, Edge::Nothing), passes, pixel)
}

/// `blur`, reading past the plate as its edge has it.
fn blur_past(
    rect: TileRect,
    plate: ([i32; 4], Edge),
    passes: &[LinePass],
    pixel: impl Fn(i32, i32) -> u32,
) -> Option<Blurred> {
    let Rig { engine, blur } = rig();
    let out = blur.run(engine, (&tiles(engine, rect, pixel), rect, [Hands::Tiles; 2]), plate, passes)?;
    Some(Blurred::read(engine, rect, &out))
}

const WHOLE_TILE: [i32; 4] = [0, 0, 128, 128];
/// Pixel (60, 60)'s centre.
const MIDDLE: [f64; 2] = [60.5, 60.5];
/// x goes where y was, y where x was less: a quarter turn.
const QUARTER_TURN: [f64; 4] = [0.0, 1.0, -1.0, 0.0];

fn only(at: (i32, i32), colour: u32) -> impl Fn(i32, i32) -> u32 {
    move |x, y| if (x, y) == at { colour } else { 0 }
}

/// A pass of `taps` taps turned and scaled about `centre` alone.
fn about(centre: [f64; 2], first: [f64; 4], each: [f64; 4], taps: u32) -> LinePass {
    LinePass {
        taps,
        step: [0.0, 0.0],
        centre,
        first,
        each,
    }
}

/// Two taps a pixel apart sit on its left and right edges, each half on
/// the pixel and half on its neighbour: ¼ · ½ · ¼ — 16384 · 32768 · 16384.
#[test]
fn two_taps_a_pixel_apart_fall_half_on_each_side() {
    let pass = LinePass::along([1.0, 0.0], 2);
    let blurred = blur(ONE_TILE, WHOLE_TILE, &[pass], only((60, 60), WHITE)).expect("blur");
    assert_eq!(blurred.row(60, 58..63), white(&[0, 64, 128, 64, 0]));
    assert_eq!(blurred.row(59, 58..63), vec![0; 5]);
    assert_eq!(blurred.row(61, 58..63), vec![0; 5]);
}

/// The second pass blurs what the first left: taps two pixels apart read
/// one pixel each side, 16384 · 32768 · 16384 to 8192 · 16384 · 16384 ·
/// 16384 · 8192.
#[test]
fn a_second_pass_blurs_what_the_first_left() {
    let passes = [LinePass::along([1.0, 0.0], 2), LinePass::along([2.0, 0.0], 2)];
    let blurred = blur(ONE_TILE, WHOLE_TILE, &passes, only((60, 60), WHITE)).expect("blur");
    assert_eq!(blurred.row(60, 57..64), white(&[0, 32, 64, 64, 64, 32, 0]));
}

/// White on the plate, red all round it. A tap's pixel past the plate is
/// nothing — never the red: taps a pixel apart give the first and last
/// column ¾ (49151). And a tap past the plate still falls on it as far as
/// it does: taps a pixel and a half apart give 5/8 there (40959), as they
/// would were the plate wider and clear. ↩️½: a tap past the plate was
/// nothing whole, as the Flutter chain's decal had it, so where a plate
/// ended showed in what it held. Past the plate nothing is put.
#[test]
fn past_the_plate_is_nothing() {
    let plate = [60, 50, 70, 70];
    let picture = |x: i32, y: i32| {
        if (60..70).contains(&x) && (50..70).contains(&y) {
            WHITE
        } else {
            rgba(255, 0, 0, 255)
        }
    };
    let pixel_apart = blur(ONE_TILE, plate, &[LinePass::along([1.0, 0.0], 2)], picture)
        .expect("blur");
    let mut row = vec![0, 191];
    row.extend([255; 8]);
    row.extend([191, 0]);
    assert_eq!(pixel_apart.row(60, 59..71), white(&row));
    let half_more = blur(ONE_TILE, plate, &[LinePass::along([1.5, 0.0], 2)], picture)
        .expect("blur");
    let mut row = vec![0, 159];
    row.extend([255; 8]);
    row.extend([159, 0]);
    assert_eq!(half_more.row(60, 59..71), white(&row));
    for (x, y) in [(65, 49), (65, 70), (0, 0), (127, 127)] {
        assert_eq!(half_more.at(x, y), 0, "({x}, {y})");
    }
}

/// A tap past the plate by more than a word holds is past it still: five
/// times as far from a centre 16384 pixels off is 65536 pixels off the
/// plate, which 32 bits of Q.16 bring back onto it.
#[test]
fn a_tap_past_its_words_is_past_the_plate() {
    let far = 16384.0;
    let across = [5.0, 0.0, 0.0, 1.0];
    let down = [1.0, 0.0, 0.0, 5.0];
    for (centre, first) in [
        ([-far, 60.5], across),
        ([far, 60.5], across),
        ([60.5, -far], down),
        ([60.5, far], down),
    ] {
        let pass = about(centre, first, IDENTITY, 1);
        let blurred = blur(ONE_TILE, WHOLE_TILE, &[pass], |_, _| WHITE).expect("blur");
        for row in 0..128 {
            assert_eq!(blurred.row(row, 0..128), vec![0; 128], "row {row} about {centre:?}");
        }
    }
}

/// `pass` put a tap at a time, as one that turns or scales is: its first
/// map a hair off standing still, which its word rounds away.
fn tap_by_tap(pass: LinePass) -> LinePass {
    LinePass { first: [1.0 + 1e-9, 0.0, 0.0, 1.0], ..pass }
}

/// Taps that all only shift are one list of the pixels they fall on, each
/// once, by rows, weighed by every tap's share of it: two a pixel apart ½ ·
/// 1 · ½ of a tap's 2^16; two a pixel and a half apart along and half a
/// pixel down, a quarter in from the pixels' own places. A pass that turns
/// or scales has none.
#[test]
fn a_straight_pass_lists_the_pixels_its_taps_fall_on() {
    let at = |x: i32, y: i32, weight: u32| [x as u32, y as u32, weight];
    assert_eq!(
        LinePass::along([1.0, 0.0], 2).texels(),
        Some(vec![at(-1, 0, 32768), at(0, 0, 65536), at(1, 0, 32768)]),
    );
    assert_eq!(
        LinePass::along([1.5, 0.5], 2).texels(),
        Some(vec![
            at(-1, -1, 192 * 64),
            at(0, -1, 64 * 64),
            at(-1, 0, 192 * 192),
            at(0, 0, 2 * 64 * 192),
            at(1, 0, 192 * 192),
            at(0, 1, 64 * 64),
            at(1, 1, 192 * 64),
        ]),
    );
    for turned in [
        tap_by_tap(LinePass::along([1.0, 0.0], 2)),
        about(MIDDLE, IDENTITY, QUARTER_TURN, 2),
        about(MIDDLE, QUARTER_TURN, IDENTITY, 2),
    ] {
        assert_eq!(turned.texels(), None, "{turned:?}");
    }
}

/// Summed pixel by pixel, a line puts what it puts tap by tap, byte for
/// byte: short and long, at any slant, the most taps there are, one after
/// another, past every edge.
#[test]
fn a_line_puts_the_same_by_its_pixels_as_by_its_taps() {
    let along = LinePass::along;
    let lines = [
        vec![along([1.5, -0.5], 7)],
        vec![along([0.0, 0.93], MOST_TAPS)],
        vec![along([0.31, 0.77], 9), along([2.79, 6.93], 9)],
        vec![along([-0.6, 0.35], 6), along([-3.6, 2.1], 6), along([-21.6, 12.6], 6)],
    ];
    let inside = [-100, 10, 250, 200];
    for passes in lines {
        let taps: Vec<LinePass> = passes.iter().copied().map(tap_by_tap).collect();
        for edge in [Edge::Nothing, Edge::Repeat, Edge::Reflect, Edge::Wrap] {
            let put = |passes: &[LinePass]| {
                blur_past(LEDGER_TILES, (inside, edge), passes, pattern).expect("blur").words
            };
            assert!(put(&passes) == put(&taps), "{passes:?} {edge:?}");
        }
    }
}

/// Where a plate ends does not show in what it holds: a picture is blurred
/// alike over a plate as large as it is and over one wider, clear past it —
/// a line and a pass that turns.
#[test]
fn a_plate_wider_than_its_picture_blurs_it_alike() {
    let picture = [-60, 30, 140, 200];
    let [left, top, right, bottom] = picture;
    let on = |x: i32, y: i32| (left..right).contains(&x) && (top..bottom).contains(&y);
    let line = LinePass::along([1.4, -0.7], 5);
    let turned = about([20.5, 90.5], [0.995, 0.0998, -0.0998, 0.995], IDENTITY, 3);
    for pass in [line, tap_by_tap(line), turned] {
        let shown = |x, y| if on(x, y) { pattern(x, y) } else { 0 };
        let tight = blur(LEDGER_TILES, picture, &[pass], pattern).expect("tight");
        let wide = blur(LEDGER_TILES, LEDGER_TILES.pixels(), &[pass], shown).expect("wide");
        for (x, y) in (top..bottom).flat_map(|y| (left..right).map(move |x| (x, y))) {
            assert_eq!(tight.at(x, y), wide.at(x, y), "{pass:?} at ({x}, {y})");
        }
    }
}

/// 🔬What a line costs over a new project's canvas (2340 × 1654), each the
/// quickest of nine — by its pixels and tap by tap, the two in turn. Run by
/// hand: `cargo test --release what_a_line_costs -- --ignored --nocapture`.
#[test]
#[ignore = "a measurement: by name, in release, with --ignored --nocapture"]
fn what_a_line_costs() {
    let Rig { engine, blur: line } = rig();
    let rect = TileRect { x0: 0, y0: 0, columns: 19, rows: 13 };
    let plate = [0, 0, 2340, 1654];
    let tiles = tiles(engine, rect, pattern);
    let took = |passes: &[LinePass]| {
        let started = std::time::Instant::now();
        let out = line
            .run(engine, (&tiles, rect, [Hands::Tiles; 2]), (plate, Edge::Nothing), passes)
            .expect("blur");
        crate::testing::done_here(engine).expect("done");
        drop(out);
        started.elapsed().as_secs_f64() * 1000.0
    };
    // The app's own plan of a length (`lineBoxPlan`): its passes, its taps.
    for (length, passes, taps) in [(5, 1, 5), (20, 1, 20), (60, 2, 8), (300, 2, 18), (1000, 2, 32)] {
        for (dx, dy) in [(1.0, 0.0), (0.5, -0.866_025_4), (0.0, 1.0)] {
            let apart = f64::from(length) / f64::from(taps).powi(passes);
            let lines: Vec<LinePass> = (0..passes)
                .map(|pass| {
                    let step = apart * f64::from(taps).powi(pass);
                    LinePass::along([dx * step, dy * step], taps as u32)
                })
                .collect();
            let by_tap: Vec<LinePass> = lines.iter().copied().map(tap_by_tap).collect();
            let mut least = [f64::MAX; 2];
            for _ in 0..9 {
                for (least, passes) in least.iter_mut().zip([&lines, &by_tap]) {
                    *least = least.min(took(passes));
                }
            }
            let [pixels, taps] = least;
            println!("{length:>5} long along ({dx}, {dy}): {pixels:.2} ms, tap by tap {taps:.2}");
        }
    }
}

/// A zoom about pixel (60, 60): the second tap reads twice as far out, so
/// the white at (62, 60) lands at (61, 60) by it, and on itself by the
/// first.
#[test]
fn a_scale_reads_further_from_the_centre() {
    let zoom = about(MIDDLE, IDENTITY, [2.0, 0.0, 0.0, 2.0], 2);
    let blurred = blur(ONE_TILE, WHOLE_TILE, &[zoom], only((62, 60), WHITE)).expect("blur");
    assert_eq!(blurred.row(60, 59..64), white(&[0, 0, 128, 128, 0]));
}

/// A map is its columns, where x goes then where y goes: turned a quarter,
/// a pixel one right of the centre reads the one below it.
#[test]
fn a_map_says_where_x_goes_then_where_y_goes() {
    let turn = about(MIDDLE, QUARTER_TURN, IDENTITY, 1);
    let blurred = blur(ONE_TILE, WHOLE_TILE, &[turn], only((60, 61), WHITE)).expect("blur");
    assert_eq!(blurred.at(61, 60), WHITE);
    for (x, y) in [(59, 60), (60, 59), (60, 61), (60, 60)] {
        assert_eq!(blurred.at(x, y), 0, "({x}, {y})");
    }
}

/// Each tap's map is `each` after the last one's: x stretched twice, then
/// turned — (2·dx, dy) for the first tap, (−dy, 2·dx) for the second. The
/// white two below the centre lands below it by the first and one right
/// of it by the second; stretched after the turn, it would land two right.
#[test]
fn each_tap_maps_after_the_last_tap_mapped() {
    let pass = about(MIDDLE, [2.0, 0.0, 0.0, 1.0], QUARTER_TURN, 2);
    let blurred = blur(ONE_TILE, WHOLE_TILE, &[pass], only((60, 62), WHITE)).expect("blur");
    let half = rgba(255, 255, 255, 128);
    assert_eq!(blurred.at(60, 62), half);
    assert_eq!(blurred.at(61, 60), half);
    assert_eq!(blurred.at(62, 60), 0);
}

#[test]
fn a_pass_of_no_tap_or_too_many_is_refused() {
    for taps in [0, MOST_TAPS + 1] {
        let pass = LinePass::along([1.0, 0.0], taps);
        assert!(blur(ONE_TILE, WHOLE_TILE, &[pass], |_, _| WHITE).is_none(), "{taps}");
    }
}

#[test]
fn a_blur_of_no_pass_is_refused() {
    assert!(blur(ONE_TILE, WHOLE_TILE, &[], |_, _| WHITE).is_none());
}

#[test]
fn a_plate_reaching_past_the_tiles_or_holding_nothing_is_refused() {
    let pass = LinePass::along([1.0, 0.0], 2);
    for plate in [[-1, 0, 10, 10], [0, 0, 129, 10], [5, 5, 5, 10], [5, 9, 9, 8]] {
        assert!(blur(ONE_TILE, plate, &[pass], |_, _| WHITE).is_none(), "{plate:?}");
    }
}

/// A plate's edges are under 2^15 pixels each way, so a tap on it, Q.16,
/// stays an i32.
#[test]
fn a_plate_past_its_words_is_refused() {
    let pass = LinePass::along([1.0, 0.0], 2);
    let right = TileRect {
        x0: 255,
        y0: 0,
        columns: 1,
        rows: 1,
    };
    assert!(blur(right, [32640, 0, 32767, 10], &[pass], |_, _| WHITE).is_some());
    assert!(blur(right, [32640, 0, 32768, 10], &[pass], |_, _| WHITE).is_none());
    let left = TileRect { x0: -256, ..right };
    assert!(blur(left, [-32767, 0, -32700, 10], &[pass], |_, _| WHITE).is_some());
    assert!(blur(left, [-32768, 0, -32700, 10], &[pass], |_, _| WHITE).is_none());
}

/// A map of 16 or a shift of 2^15 pixels passes what the words hold.
#[test]
fn a_pass_past_its_words_is_refused() {
    let passes = [
        about(MIDDLE, [16.0, 0.0, 0.0, 1.0], IDENTITY, 1),
        about(MIDDLE, IDENTITY, [4.0, 0.0, 0.0, 4.0], 3),
        LinePass::along([65536.0, 0.0], 2),
        about([32768.0, 0.0], IDENTITY, IDENTITY, 1),
    ];
    for pass in passes {
        assert!(blur(ONE_TILE, WHOLE_TILE, &[pass], |_, _| WHITE).is_none(), "{pass:?}");
    }
}

// ---- The ledger ----

/// A line, two lines one after the other, a zoom and a spin with a shift,
/// on plates inside the tiles and on all of them, nothing read past them;
/// then the spin, the zoom and the two lines on a plate inside the tiles
/// read past as each edge but Black has it. Every map is a sum of
/// products, the same double on every device.
fn scenes() -> Vec<(([i32; 4], Edge), Vec<LinePass>)> {
    let whole = LEDGER_TILES.pixels();
    let spin = LinePass {
        taps: 9,
        step: [0.5, 0.25],
        centre: [10.25, 120.75],
        first: [0.6, 0.8, -0.8, 0.6],
        each: [0.96, -0.28, 0.28, 0.96],
    };
    let zoom = about([100.25, 130.5], IDENTITY, [1.0625, 0.0, 0.0, 1.0625], 8);
    let lines = vec![LinePass::along([3.0, 0.0], 5), LinePass::along([0.0, 2.25], 3)];
    let inside = [-100, 10, 250, 200];
    vec![
        ((whole, Edge::Nothing), vec![LinePass::along([1.5, -0.5], 7)]),
        ((inside, Edge::Nothing), lines.clone()),
        ((whole, Edge::Nothing), vec![zoom]),
        // Inside the tiles on every side, so each side's pixels past the
        // plate are there to be wrongly read.
        (([-120, 6, 200, 250], Edge::Nothing), vec![spin]),
        ((inside, Edge::Repeat), vec![spin]),
        ((inside, Edge::Reflect), vec![zoom]),
        ((inside, Edge::Wrap), lines),
    ]
}

#[test]
fn every_device_blurs_the_pinned_picture() {
    let bytes: Vec<u8> = scenes()
        .into_iter()
        .flat_map(|(plate, passes)| {
            blur_past(LEDGER_TILES, plate, &passes, pattern).expect("blur").words
        })
        .flat_map(|word| word.to_le_bytes())
        .collect();
    assert_pinned("effects/line-blur", &bytes);
}

// ---- Bands ----

/// `blur_past` of the ledger's pattern, its planes in bands a binding of
/// `room` bytes holds.
fn blur_in(
    plate: ([i32; 4], Edge),
    passes: &[LinePass],
    room: u64,
) -> Option<Blurred> {
    let Rig { engine, blur } = rig();
    let tiles = tiles(engine, LEDGER_TILES, pattern);
    let out = blur.run_in(engine, (&tiles, LEDGER_TILES, [Hands::Tiles; 2]), plate, passes, room)?;
    Some(Blurred::read(engine, LEDGER_TILES, &out))
}

/// A pass reads from the row above its highest tap to the row below its
/// lowest, two more each side, inside the plate: three taps 2.25 rows apart
/// putting rows 10 to 19 land from 8.25 to 21.75 — rows 7 to 22. A quarter
/// turn reads the rows where the columns were: on a plate of columns 40 to
/// 49, rows 40 to 50.
#[test]
fn a_pass_reads_the_rows_its_taps_land_on() {
    let down = LinePass::along([0.0, 2.25], 3);
    assert_eq!(down.reads((WHOLE_TILE, Edge::Nothing), [10, 20]), [5, 25]);
    assert_eq!(down.reads((WHOLE_TILE, Edge::Nothing), [0, 4]), [0, 9]);
    assert_eq!(down.reads((WHOLE_TILE, Edge::Nothing), [124, 128]), [119, 128]);
    assert_eq!(down.reads((WHOLE_TILE, Edge::Nothing), [7, 7]), [7, 7]);
    let turn = about(MIDDLE, QUARTER_TURN, IDENTITY, 1);
    assert_eq!(turn.reads((WHOLE_TILE, Edge::Nothing), [10, 12]), [0, 128]);
    assert_eq!(turn.reads(([40, 0, 50, 128], Edge::Nothing), [10, 12]), [38, 53]);
}

/// The last pass puts the band, each before it what the next reads; the
/// planes hold every column of the most rows but the last's — none for a
/// pass alone.
#[test]
fn the_passes_before_the_last_put_what_the_next_reads() {
    let down = LinePass::along([0.0, 2.25], 3);
    let across = LinePass::along([3.0, 0.0], 5);
    let passes = [across, down, down];
    assert_eq!(puts(&passes, (WHOLE_TILE, Edge::Nothing), [10, 20]), vec![[0, 30], [5, 25], [10, 20]]);
    assert_eq!(planes(&passes, (WHOLE_TILE, Edge::Nothing), [10, 20]), 128 * 30 * 8);
    assert_eq!(puts(&[down], (WHOLE_TILE, Edge::Nothing), [10, 20]), vec![[10, 20]]);
    assert_eq!(planes(&[down], (WHOLE_TILE, Edge::Nothing), [10, 20]), 0);
}

/// Pictures of more than one pass blurred in bands, a binding holding the
/// tiles and no more than the planes of a quarter of the plate's rows above
/// its middle — two bands or four —, are the pictures blurred whole, byte
/// for byte (connection-round-checklist
/// ④): two lines, a line, a zoom and a line, and a line and a small spin —
/// what a band's taps read past it, and what those read in turn, are worked
/// out again as the whole works them out —, read past the plate as nothing,
/// its nearest pixel and its pixels mirrored. Wrapped, a band at either
/// side reads the far one: its planes hold the whole plate, so the whole
/// goes as one.
#[test]
fn a_picture_in_bands_is_blurred_as_it_is_whole() {
    let zoom = about([100.25, 130.5], IDENTITY, [1.02, 0.0, 0.0, 1.02], 4);
    let spin = LinePass {
        taps: 5,
        step: [0.0, 0.0],
        centre: [10.25, 120.75],
        first: IDENTITY,
        each: [0.999, 0.0447, -0.0447, 0.999],
    };
    let along = LinePass::along;
    let scenes = [
        ([-100, 10, 250, 200], vec![along([3.0, 0.0], 5), along([0.0, 2.25], 3)]),
        (LEDGER_TILES.pixels(), vec![along([0.0, 1.5], 7), zoom, along([2.0, 0.5], 3)]),
        ([-120, 6, 200, 250], vec![along([0.0, 3.0], 4), spin]),
    ];
    for (plate, passes) in scenes {
        let [_, top, _, bottom] = plate;
        for edge in [Edge::Nothing, Edge::Repeat, Edge::Reflect] {
            let middle = top + (bottom - top) / 2;
            let quarter = planes(&passes, (plate, edge), [middle - (bottom - top + 3) / 4, middle]);
            let room = quarter.max(LEDGER_TILES.tiles() * TILE_TEXELS * 4);
            let cut = bands([top, bottom], |band| planes(&passes, (plate, edge), band) <= room);
            let count = cut.map_or(0, |cut| cut.len());
            assert!(count >= 2, "{plate:?} {edge:?}: {count} bands");
            let whole = blur_past(LEDGER_TILES, (plate, edge), &passes, pattern).expect("whole");
            let banded = blur_in((plate, edge), &passes, room).expect("bands");
            assert!(banded.words == whole.words, "{plate:?} {edge:?}: the bands put the whole's bytes");
        }
        let wrapped = |band| planes(&passes, (plate, Edge::Wrap), band);
        assert_eq!(wrapped([top, top + 1]), wrapped([top, bottom]), "{plate:?}");
    }
}

/// The tiles are bound whole, a pass alone's too: a binding a byte short of
/// them refuses the blur.
#[test]
fn tiles_past_a_binding_are_refused() {
    let Rig { engine, blur } = rig();
    let tiles = tiles(engine, LEDGER_TILES, pattern);
    let (plate, one) = (LEDGER_TILES.pixels(), [LinePass::along([1.5, -0.5], 7)]);
    let bytes = tiles.size();
    assert!(blur.run_in(engine, (&tiles, LEDGER_TILES, [Hands::Tiles; 2]), (plate, Edge::Nothing), &one, bytes).is_some());
    assert!(blur.run_in(engine, (&tiles, LEDGER_TILES, [Hands::Tiles; 2]), (plate, Edge::Nothing), &one, bytes - 1).is_none());
}

/// A pass alone reads the tiles and puts them, and holds no plane: it goes
/// whole on a binding that holds the tiles and no more. A quarter turn
/// after it reads every row for a band of one, a plane twice the tiles:
/// refused there.
#[test]
fn a_pass_alone_needs_no_plane() {
    let plate = LEDGER_TILES.pixels();
    let one = [LinePass::along([1.5, -0.5], 7)];
    let room = LEDGER_TILES.tiles() * TILE_TEXELS * 4;
    let whole = blur(LEDGER_TILES, plate, &one, pattern).expect("whole");
    let alone = blur_in((plate, Edge::Nothing), &one, room).expect("a pass alone");
    assert!(alone.words == whole.words);
    let turned = [one[0], about([64.5, 128.5], QUARTER_TURN, IDENTITY, 1)];
    assert_eq!(planes(&turned, (plate, Edge::Nothing), [0, 1]), room * 2);
    assert!(blur_in((plate, Edge::Nothing), &turned, room).is_none());
}

// ---- Past the plate ----

/// Where `edge` reads `p` of the plate's `[first, end)`, by hand.
fn read_at(edge: Edge, p: i32, span: [i32; 2]) -> i32 {
    match edge {
        Edge::Nothing => p,
        Edge::Repeat => p.clamp(span[0], span[1] - 1),
        Edge::Reflect => mirrored(p, span),
        Edge::Wrap => wrapped(p, span),
    }
}

/// The ledger's pattern laid past `plate` as `edge` reads it there.
fn laid_past(plate: [i32; 4], edge: Edge) -> impl Fn(i32, i32) -> u32 {
    let [left, top, right, bottom] = plate;
    move |x, y| pattern(read_at(edge, x, [left, right]), read_at(edge, y, [top, bottom]))
}

/// A read past the plate's lines takes one run of them, first to last:
/// held to the plate where nothing is read past it; its nearest line where
/// it repeats; the lines it mirrors to, over a fold the first or the last
/// too; the far side's where it wraps — and the whole plate once a run
/// would break in two.
#[test]
fn a_read_past_the_plate_takes_one_run_of_its_lines() {
    let plate = [10, 20];
    let cases = [
        (Edge::Nothing, [5, 15], [10, 15]),
        (Edge::Nothing, [22, 30], [20, 20]),
        (Edge::Repeat, [5, 15], [10, 15]),
        (Edge::Repeat, [22, 30], [19, 20]),
        (Edge::Repeat, [0, 5], [10, 11]),
        (Edge::Reflect, [12, 14], [12, 14]),
        (Edge::Reflect, [-5, 0], [15, 20]),
        (Edge::Reflect, [5, 15], [10, 15]),
        (Edge::Reflect, [15, 25], [15, 20]),
        (Edge::Reflect, [0, 12], [10, 20]),
        (Edge::Reflect, [5, 25], [10, 20]),
        (Edge::Wrap, [22, 25], [12, 15]),
        (Edge::Wrap, [-8, -2], [12, 18]),
        (Edge::Wrap, [5, 15], [10, 20]),
    ];
    for (edge, span, run) in cases {
        assert_eq!(edge.hull(span, plate), run, "{edge:?} over {span:?}");
    }
}

/// Past its plate a pass reads the picture as the edge has it, and puts
/// nothing: a line, a zoom and a spin, each edge but Black, are the same
/// passes over the pattern the hand laid so past the plate, read by a
/// plate wider than they reach. Two lines are too, mirrored and wrapped:
/// what the first put, read past the plate as the edge has it, is what it
/// puts out there over the pattern laid so.
#[test]
fn past_the_plate_a_pass_reads_as_its_edge_has_it() {
    let plate = [-60, 30, 140, 200];
    let spin = LinePass {
        taps: 5,
        step: [0.5, 0.25],
        centre: [10.25, 120.75],
        first: [0.995, 0.0998, -0.0998, 0.995],
        each: [0.9988, -0.0499, 0.0499, 0.9988],
    };
    let zoom = about([100.25, 130.5], [0.97, 0.0, 0.0, 0.97], [1.02, 0.0, 0.0, 1.02], 3);
    let along = LinePass::along;
    let lines = [along([3.0, 0.0], 5), along([0.0, 2.25], 3)];
    let mut cases: Vec<(Edge, Vec<LinePass>)> = Vec::new();
    for edge in [Edge::Repeat, Edge::Reflect, Edge::Wrap] {
        cases.extend([(edge, vec![along([1.5, -0.5], 7)]), (edge, vec![zoom]), (edge, vec![spin])]);
    }
    cases.extend([(Edge::Reflect, lines.to_vec()), (Edge::Wrap, lines.to_vec())]);
    let [left, top, right, bottom] = plate;
    for (edge, passes) in cases {
        let past = blur_past(LEDGER_TILES, (plate, edge), &passes, pattern).expect("past");
        let laid = blur(LEDGER_TILES, LEDGER_TILES.pixels(), &passes, laid_past(plate, edge))
            .expect("laid");
        let [x0, y0, x1, y1] = LEDGER_TILES.pixels();
        for (x, y) in (y0..y1).flat_map(|y| (x0..x1).map(move |x| (x, y))) {
            let on = (left..right).contains(&x) && (top..bottom).contains(&y);
            let want = if on { laid.at(x, y) } else { 0 };
            assert_eq!(past.at(x, y), want, "{edge:?} {passes:?} at ({x}, {y})");
        }
    }
}

/// Each pass reads past the plate what the pass before it put, as the edge
/// has it: two remaps, every pixel's centre to a pixel's centre — a
/// quarter turn, then twice as far out, both reading far past the plate —
/// are each pass alone over what the one before put, whole and in bands.
#[test]
fn each_pass_reads_past_the_plate_what_the_one_before_put() {
    let plate = [-60, 30, 140, 200];
    let passes = [
        about([20.5, 90.5], QUARTER_TURN, IDENTITY, 1),
        about([100.5, 60.5], [2.0, 0.0, 0.0, 2.0], IDENTITY, 1),
    ];
    let room = LEDGER_TILES.tiles() * TILE_TEXELS * 4;
    for edge in [Edge::Repeat, Edge::Reflect, Edge::Wrap] {
        let first = blur_past(LEDGER_TILES, (plate, edge), &passes[..1], pattern).expect("first");
        let then = blur_past(LEDGER_TILES, (plate, edge), &passes[1..], |x, y| first.at(x, y))
            .expect("then");
        let both = blur_past(LEDGER_TILES, (plate, edge), &passes, pattern).expect("both");
        assert!(both.words == then.words, "{edge:?}: whole");
        let banded = blur_in((plate, edge), &passes, room).expect("bands");
        assert!(banded.words == then.words, "{edge:?}: in bands");
    }
}

/// However far past the plate a tap lands, it is read as the edge has it: a
/// zoom thrice as far out about a centre 30000 pixels off puts pixel x's at
/// 3x + 60002, past what an i32 holds in Q.16. ↩️Refused, where a tap's
/// place was one word.
#[test]
fn a_tap_read_far_past_the_plate_is_read_as_its_edge_has_it() {
    let far = about([-30000.5, 64.5], [3.0, 0.0, 0.0, 3.0], IDENTITY, 1);
    let opaque = |x: i32, y: i32| pattern(x, y) | 255 << 24;
    for edge in [Edge::Repeat, Edge::Reflect, Edge::Wrap] {
        let blurred = blur_past(ONE_TILE, (WHOLE_TILE, edge), &[far], opaque).expect("blur");
        for (x, y) in (0..128).flat_map(|y| (0..128).map(move |x| (x, y))) {
            let at = |p: i32| read_at(edge, p, [0, 128]);
            let want = opaque(at(3 * x + 60002), at(3 * y - 128));
            assert_eq!(blurred.at(x, y), want, "{edge:?} at ({x}, {y})");
        }
    }
    let nothing = blur(ONE_TILE, WHOLE_TILE, &[far], opaque).expect("blur");
    assert_eq!(nothing.row(60, 0..128), vec![0; 128]);
}
