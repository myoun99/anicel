//! fx Compound Blur on a real GPU, against the Gaussian each pixel is told,
//! worked out here in f64 over the picture itself.

use std::sync::OnceLock;
use std::time::Instant;

use super::super::pictures::{Blurred, pattern, tiles};
use super::super::{Hands, TileRect};
use super::{COMPOUND_WORDS, CompoundPass, EACH_SIDE, LEVELS, Level, WIDEST, holds, level_of, levels, may_run, reads};
use crate::kernels::effects::tests::rgba;
use crate::kernels::plugin::Pace;
use crate::testing::{assert_pinned, first_engine};

const RECT: TileRect = TileRect { x0: -1, y0: 0, columns: 3, rows: 2 };
/// On none of the tiles' edges, nor on an even pixel.
const PAPER: [i32; 4] = [-61, 21, 190, 230];

fn parts(sigma: f64) -> u32 {
    (sigma * 65536.0).round() as u32
}

/// As the app names it (`BlurredByARow`).
fn law(sigma: f64, inverts: bool) -> [u32; COMPOUND_WORDS] {
    let [left, top, right, bottom] = PAPER.map(|side| side as u32);
    let reach = 7.5 * ((12.0 * sigma * sigma + 4.0) / 11.0).sqrt();
    [left, top, right, bottom, parts(sigma), u32::from(inverts), reach.ceil() as u32]
}

fn kernel() -> &'static CompoundPass {
    static KERNEL: OnceLock<CompoundPass> = OnceLock::new();
    KERNEL.get_or_init(|| CompoundPass::new(first_engine()))
}

fn put(words: &[u32; COMPOUND_WORDS], picture: impl Fn(i32, i32) -> u32, row: impl Fn(i32, i32) -> u32) -> Blurred {
    let engine = first_engine();
    let (handed, row) = (tiles(engine, RECT, picture), tiles(engine, RECT, row));
    let out = kernel().run(engine, (&handed, RECT, [Hands::Tiles; 2]), words, &row).expect("blur");
    Blurred::read(engine, RECT, &out)
}

/// A pixel premultiplied, 0…255.
fn light(word: u32) -> [f64; 4] {
    let alpha = f64::from(word >> 24);
    let [r, g, b] = [0, 8, 16].map(|at| f64::from(word >> at & 255) * alpha / 255.0);
    [r, g, b, alpha]
}

/// `picture` at (x, y) under a Gaussian of `sigma` pixels, of all of it there
/// is, its pixels' weights one between them.
fn gaussian(picture: &dyn Fn(i32, i32) -> u32, [x, y]: [i32; 2], sigma: f64) -> [f64; 4] {
    let [left, top, right, bottom] = RECT.pixels();
    let weight = |far: i32| (-f64::from(far * far) / (2.0 * sigma * sigma)).exp();
    let ends = (6.0 * sigma).ceil() as i32 + 1;
    let whole: f64 = (-ends..=ends).map(weight).sum();
    let mut sum = [0.0; 4];
    for down in top.max(y - ends)..bottom.min(y + ends + 1) {
        for across in left.max(x - ends)..right.min(x + ends + 1) {
            let by = weight(across - x) * weight(down - y) / (whole * whole);
            let pixel = light(picture(across, down));
            sum.iter_mut().zip(pixel).for_each(|(sum, channel)| *sum += channel * by);
        }
    }
    sum
}

/// Lines and blots with clear between them, half-clear among them.
fn drawn(x: i32, y: i32) -> u32 {
    let alpha = [255, 0, 0, 128, 255, 40][((x / 9 + y / 7).rem_euclid(6)) as usize];
    if alpha == 0 { 0 } else { pattern(x, y) & 0xffffff | alpha << 24 }
}

/// Everywhere some three pixels apart either way.
fn places() -> impl Iterator<Item = [i32; 2]> {
    let [left, top, right, bottom] = RECT.pixels();
    (top..bottom).step_by(3).flat_map(move |y| (left + y.rem_euclid(5)..right).step_by(5).map(move |x| [x, y]))
}

/// What it puts is a Gaussian as wide as the row is bright there, to a byte
/// and what a colour over a low alpha rounds — by a row of every brightness,
/// half-clear ones as dark as they are clear, narrow and wide, and the other
/// way round.
#[test]
fn a_pixel_is_laid_by_a_gaussian_as_wide_as_the_row_is_bright() {
    let row = |x: i32, y: i32| {
        let level = (x * 2 + y).rem_euclid(256) as u32;
        rgba(level, 255 - level, level / 2, if (x / 16) % 5 == 0 { 100 } else { 255 })
    };
    for (sigma, inverts) in [(0.4, false), (1.0, true), (1.3, false), (3.0, false), (13.0, false), (100.0, true)] {
        let out = put(&law(sigma, inverts), drawn, row);
        let mut most = [0.0f64; 4];
        for [x, y] in places() {
            let [r, g, b, _] = light(row(x, y));
            let bright = (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255.0;
            let own = sigma * if inverts { 1.0 - bright } else { bright };
            let (got, want) = (light(out.at(x, y)), gaussian(&drawn, [x, y], own.max(1e-3)));
            most = [0, 1, 2, 3].map(|at| most[at].max((got[at] - want[at]).abs()));
        }
        assert!(most.iter().zip([1.8, 1.8, 1.8, 1.4]).all(|(apart, most)| *apart <= most), "{sigma}: {most:?}");
    }
}

/// As wide everywhere as a white row tells it, whatever level it is laid
/// over and wherever in a texel a pixel lies: a line's own Gaussian, by its
/// height and by how far it spreads.
#[test]
fn a_line_under_a_white_row_is_the_gaussian_it_tells() {
    let line = |x: i32, _: i32| if x == 40 { u32::MAX } else { 0 };
    for sigma in [0.6, 1.2, 1.82, 1.83, 2.5, 3.77, 3.8, 5.0, 7.63, 7.67, 9.0, 15.2, 15.4, 20.0] {
        let out = put(&law(sigma, false), line, |_, _| u32::MAX);
        let mut most = 0.0f64;
        for x in -60..125 {
            let [.., got] = light(out.at(x, 64));
            // Of all the lines over and under it, what of them the tiles hold.
            let [.., want] = gaussian(&line, [x, 64], sigma);
            most = most.max((got - want).abs());
        }
        assert!(most < 1.7, "{sigma}: {most}");
    }
}

/// Where the row is dark — or bright, the other way round — every pixel is
/// what it was, its colour under a low alpha too.
#[test]
fn a_pixel_is_what_it_was_where_the_row_is_dark() {
    let faint = |x: i32, y: i32| pattern(x, y) & 0xffffff | 3 << 24;
    for (inverts, row) in [(false, rgba(0, 0, 0, 255)), (false, 0), (true, u32::MAX)] {
        let out = put(&law(17.0, inverts), faint, |_, _| row);
        let still = put(&law(17.0, inverts), drawn, |_, _| row);
        let [left, top, right, bottom] = RECT.pixels();
        for (x, y) in (top..bottom).flat_map(|y| (left..right).map(move |x| (x, y))) {
            assert_eq!(light(still.at(x, y)).map(f64::round), light(drawn(x, y)).map(f64::round), "({x}, {y})");
            assert_eq!(out.at(x, y) >> 24, 3, "({x}, {y}) by {row:x}");
        }
    }
}

/// One colour all over stays that one, to the bit, however wide: what a pixel
/// weighs is one between its texels.
#[test]
fn one_colour_all_over_stays_it() {
    let all = |_: i32, _: i32| 0xff64_c81eu32;
    let out = put(&law(2.0, false), all, |x, y| 0xff00_0000 | (x + y).rem_euclid(256) as u32 * 0x01_0101);
    for y in 16..112 {
        for x in -48..112 {
            assert_eq!(out.at(x, y), all(x, y), "({x}, {y})");
        }
    }
}

/// The level a Gaussian is laid over: the picture itself till seven twelfths
/// of a texel's square are left to lay over its first half, at a sigma of the
/// square root of ten thirds, and one more each time it is some twice as wide.
#[test]
fn a_gaussian_twice_as_wide_is_laid_over_the_next_level() {
    let from = |level: i32| (11.0 * 4f64.powi(level) / 12.0 - 1.0 / 3.0).sqrt();
    for level in 1..=10 {
        let apart = |by: f64| level_of(parts(from(level) * by));
        assert_eq!((apart(0.9999), apart(1.0001)), (level as u32 - 1, level as u32), "{level}");
    }
    assert_eq!([1, parts(1.0), WIDEST].map(level_of), [0, 0, LEVELS as u32]);
}

/// How far it reads, by which texels of a level a pixel's lies among and which
/// pixels those are of: no pixel farther than its words say, and where it is
/// first laid over a level one of them as far.
#[test]
fn a_blur_reads_no_farther_than_its_words_say() {
    let from = |level: i32| (11.0 * 4f64.powi(level) / 12.0 - 1.0 / 3.0).sqrt() * 1.0001;
    let first = (1..=10).map(|level| (from(level), true));
    for (sigma, first) in [0.01, 0.5, 1.5, 1.9, 3.9, 20.0, 200.0, 1333.0].map(|sigma| (sigma, false)).into_iter().chain(first) {
        let level = level_of(parts(sigma));
        let mut farthest = [0, 0];
        for at in 0..1 << level {
            // The pixels a run of its texels is of, a level up at a time.
            let nearest = (f64::from(at) / f64::from(1 << level) + 0.5).floor() as i32;
            let mut texels = [nearest - EACH_SIDE, nearest + EACH_SIDE];
            for _ in 0..level {
                texels = [2 * texels[0] - 2, 2 * texels[1] + 2];
            }
            farthest = [farthest[0].max(at - texels[0]), farthest[1].max(texels[1] - at)];
        }
        let said = law(sigma, false)[6] as i32;
        let farthest = farthest[0].max(farthest[1]);
        assert!(farthest <= said, "{sigma}: {farthest} past {said}");
        assert!(!first || farthest + 3 >= said, "{sigma}: {farthest} of {said}");
    }
    assert_eq!(reads(&[0, 0, 9, 9, 1, 0, 13], [20, 30, 40, 50]), [7, 17, 53, 63]);
}

/// Every level holds the texels its pixels lie nearest and five more a way, counted
/// from the paper's corner, one after the other; what they take is a fourth of
/// the picture's pixels for the first of them, twice a tile's bytes a pixel,
/// and a third however wide it blurs.
#[test]
fn levels_lie_one_after_another() {
    let one = TileRect { x0: 0, y0: 0, columns: 1, rows: 1 };
    // From 3 left of and 5 over the tile: 3 to 130, and 5 to 132.
    let at = levels(one, [-3, -5], parts(3.9));
    let first = Level { first: [-3, -2], size: [74, 74], base: 0 };
    assert_eq!(at, [first, Level { first: [-4, -4], size: [43, 43], base: 2 * 74 * 74 }]);
    let many = TileRect { x0: -3, y0: -2, columns: 9, rows: 7 };
    let held = [0.5, 1.9, 30.0, 1333.0].map(|sigma| holds(&law(sigma, false), many));
    assert_eq!((many.tiles(), held), (63, [1, 33, 45, 45]));
}

#[test]
fn every_device_lays_the_pinned_compound_blur() {
    let row = |x: i32, y: i32| rgba((x * 3) as u32 & 255, (x + y) as u32 & 255, (y * 5) as u32 & 255, 255);
    let out = put(&law(13.0, false), drawn, row);
    let [left, top, right, bottom] = RECT.pixels();
    let pixels = (top..bottom).flat_map(|y| (left..right).map(move |x| (x, y)));
    let bytes: Vec<u8> = pixels.flat_map(|(x, y)| out.at(x, y).to_le_bytes()).collect();
    assert_pinned("effects/a-compound-blur", &bytes);
}

/// 🔬What a compound blur costs this device over a canvas of 2340 × 1654, the
/// quickest of twelve, under a row of noise and one painted, by the widest a
/// pixel's is — run by hand: `cargo test --release -p gpu_engine --lib --
/// --ignored --nocapture what_a_compound_blur_costs`.
#[test]
#[ignore = "measures the device: run by hand"]
fn what_a_compound_blur_costs() {
    let engine = first_engine();
    Pace::of(engine).expect("the pace");
    let rect = TileRect { x0: 0, y0: 0, columns: 19, rows: 13 };
    let noise = |x: i32, y: i32| {
        let mut h = (y * 4096 + x) as u32;
        h = (h ^ (h >> 15)).wrapping_mul(0x2c1b_3c6d);
        h = (h ^ (h >> 12)).wrapping_mul(0x297a_2d39);
        h ^ (h >> 15) | 0xff00_0000
    };
    let painted = |x: i32, _: i32| rgba((x / 9 % 256) as u32, (x / 9 % 256) as u32, (x / 9 % 256) as u32, 255);
    let picture = tiles(engine, rect, drawn);
    for (name, row) in [("noise", tiles(engine, rect, noise)), ("painted", tiles(engine, rect, painted))] {
        for blurriness in [6.0, 30.0, 300.0] {
            let sigma = (blurriness / 3.0 * 65536.0) as u32;
            let words = [0, 0, 2340, 1654, sigma, 0, 0];
            let timed = || {
                let begun = Instant::now();
                drop(kernel().run(engine, (&picture, rect, [Hands::Tiles; 2]), &words, &row).expect("laid"));
                engine.wait().expect("done");
                begun.elapsed().as_secs_f64() * 1e3
            };
            let took = (0..12).map(|_| timed()).fold(f64::MAX, f64::min);
            println!("{name}, {blurriness}: {took:.1} ms");
        }
    }
}

#[test]
fn what_it_may_not_run_by_is_refused() {
    let own = |sigma, inverts, reach| [0, 0, 9, 9, sigma, inverts, reach];
    assert!([own(1, 0, 0), own(WIDEST, 1, (1 << 20) - 1)].iter().all(may_run));
    assert!(![own(0, 0, 9), own(WIDEST + 1, 0, 9), own(9, 2, 9), own(9, 1, 1 << 20)].iter().any(may_run));
}
