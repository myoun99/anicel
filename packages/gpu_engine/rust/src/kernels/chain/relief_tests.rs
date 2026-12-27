//! A picture lit as a surface that stands as high as it is opaque and
//! bright — fx Emboss and Color Emboss — on a real GPU, checked against the
//! heads of height.wgsl and relief.wgsl worked in doubles, never against a
//! CPU copy of them (`kernels/mod.rs` has why).

use super::tests::{AS_IT_IS, blur, chained, held, pixels, tiles};
use super::{Against, Colour, Op};
use crate::kernels::effects::blur::Edge;
use crate::kernels::effects::blur::gaussian::Blur;
use crate::kernels::effects::blur::lays::Lays;
use crate::kernels::effects::tests::rgba;
use crate::kernels::effects::{RELIEF_WORDS, relief_words};
use crate::testing::assert_pinned;

/// A paper well inside the tiles, on none of their edges.
const PAPER: [i32; 4] = [10, 20, 60, 50];

/// All a height may be.
const WHOLE: f64 = 65535.0;

/// How far along the paper the light comes from: thirty degrees up.
const FAR: f64 = 4096.0 * 0.866_025_403_784_438_6;

fn height() -> Op<'static> {
    Op::Colour(Colour::Height(PAPER.map(|side| side as u32)))
}

/// A surface of forty-five degrees where its height rises by `steep` between
/// a pixel's two neighbours, lit from `degrees`, up at 0 and clockwise.
fn lit(steep: f64, degrees: f64, own: bool, back: usize) -> Op<'static> {
    let (across, down) = degrees.to_radians().sin_cos();
    let mut words = vec![steep.round() as u32, (across * FAR).round() as i32 as u32, (-down * FAR).round() as i32 as u32];
    words.push(u32::from(own));
    words.extend(PAPER.map(|side| side as u32));
    let words = relief_words(words.try_into().expect("eight words")).expect("a relief");
    Op::Laid { lays: Lays::Relief(words), against: Against::Back(back) }
}

/// How high `ink` stands, of [`WHOLE`]: half by how opaque, half by how
/// bright.
fn stands(ink: u32) -> f64 {
    let of = |shift: u32| f64::from(ink >> shift & 255) / 255.0;
    let alpha = of(24);
    WHOLE * alpha * (1.0 + 0.2126 * of(0) + 0.7152 * of(8) + 0.0722 * of(16)) / 2.0
}

/// How many times as bright `picture` is lit at (x, y): the light's height is
/// a half, so what lies flat is once.
fn times(picture: &impl Fn(i32, i32) -> u32, (x, y): (i32, i32), steep: f64, degrees: f64) -> f64 {
    let [left, top, right, bottom] = PAPER;
    let on_paper = (left..right).contains(&x) && (top..bottom).contains(&y);
    let at = |x: i32, y: i32| match on_paper {
        true => stands(picture(x.clamp(left, right - 1), y.clamp(top, bottom - 1))),
        false if (-128..256).contains(&x) && (0..256).contains(&y) => stands(picture(x, y)),
        false => 0.0,
    };
    let (rises, falls) = ((at(x + 1, y) - at(x - 1, y)) / steep, (at(x, y + 1) - at(x, y - 1)) / steep);
    let (across, down) = degrees.to_radians().sin_cos();
    let high = 3.0f64.sqrt() / 2.0;
    let faces = (0.5 - rises * across * high + falls * down * high) / (1.0 + rises * rises + falls * falls).sqrt();
    2.0 * faces.max(0.0)
}

/// Ink of every alpha and colour, in blocks and slopes.
fn ink(x: i32, y: i32) -> u32 {
    let alpha = [255, 255, 128, 0, 200, 255, 17][((x.div_euclid(6) + y.div_euclid(5)).rem_euclid(7)) as usize];
    if alpha == 0 { 0 } else { rgba((x * 5 & 127) as u32, (y * 3 & 127) as u32, ((x + y) & 63) as u32, alpha) }
}

/// Each pixel, a middle grey or its own colour, by how squarely the surface
/// there faces the light, and as opaque as it was — on the paper by the
/// paper alone, past it by all that lies there; handed tiles, or a plane.
#[test]
fn a_picture_is_lit_as_a_surface() {
    for (steep, degrees, own) in [
        (WHOLE / 2.0, 45.0, true),
        (WHOLE / 2.0, 200.0, false),
        (9000.0, 0.0, true),
        (500.0, 270.0, false),
        // Turned by nothing the bytes tell.
        (2_147_483_647.0, 30.0, true),
    ] {
        let ops = [height(), lit(steep, degrees, own, 1)];
        let of_tiles = held(&chained(tiles(ink), &ops).expect("chain"));
        let of_a_plane = held(&chained(tiles(ink), &[&[AS_IT_IS], &ops[..]].concat()).expect("chain"));
        for (at, (x, y)) in pixels().enumerate() {
            let was = ink(x, y);
            let by = times(&ink, (x, y), steep, degrees);
            let surface = [0, 8, 16].map(|shift| if own { f64::from(was >> shift & 255) } else { 127.5 });
            for got in [of_tiles[at], of_a_plane[at]] {
                assert_eq!(got >> 24, was >> 24, "({x}, {y})");
                for (channel, colour) in surface.into_iter().enumerate() {
                    let want = if was == 0 { 0.0 } else { (colour * by).min(255.0) };
                    let got = f64::from(got >> (8 * channel) & 255);
                    // How finely what is put holds a colour as clear as this,
                    // and a height to one: of a rise so steep a part.
                    let near = if was >> 24 == 17 { 1.6 } else { 0.7 } + 200.0 / steep;
                    assert!((got - want).abs() < near, "({x}, {y}) from {degrees}, {steep}: {got} for {want}");
                }
            }
        }
    }
}

/// The corner of what is white and all there rises by all there is, across
/// and down at once: more than a word holds of the two squared.
#[test]
fn a_corner_as_steep_as_there_is_is_lit_as_any() {
    let white = |x: i32, y: i32| if x >= 30 && y >= 30 { u32::MAX } else { 0 };
    let at = pixels().position(|pixel| pixel == (30, 30)).expect("a pixel");
    for degrees in [0.0, 100.0, 270.0, 315.0, 340.0] {
        let out = held(&chained(tiles(white), &[height(), lit(300.0, degrees, false, 1)]).expect("chain"));
        let told = (127.5 * times(&white, (30, 30), 300.0, degrees)).min(255.0);
        assert!((f64::from(out[at] & 255) - told).abs() < 1.0, "from {degrees}: {:08x} for {told}", out[at]);
    }
}

/// The side towards the light is the bright one, the other the dark one: a
/// white dot is a hill, and black ink one too where there was nothing.
#[test]
fn what_stands_up_is_bright_towards_the_light() {
    let at = |out: &[u32], asked: (i32, i32)| out[pixels().position(|pixel| pixel == asked).expect("a pixel")] & 255;
    let hill = |x: i32, y: i32| if (30..40).contains(&x) && (30..40).contains(&y) { 255 } else { 0 };
    let paper = |x: i32, y: i32| rgba(hill(x, y), hill(x, y), hill(x, y), 255);
    let drawn = |x: i32, y: i32| hill(x, y) << 24;
    for (degrees, bright, dark) in
        [(90.0, (39, 35), (30, 35)), (270.0, (30, 35), (39, 35)), (0.0, (35, 30), (35, 39)), (180.0, (35, 39), (35, 30))]
    {
        let of = |picture: &dyn Fn(i32, i32) -> u32| {
            held(&chained(tiles(picture), &[height(), lit(WHOLE / 2.0, degrees, false, 1)]).expect("chain"))
        };
        for out in [of(&paper), of(&drawn)] {
            // Forty-five degrees towards one thirty high, and as far from it.
            assert_eq!((at(&out, bright), at(&out, dark)), (246, 0), "from {degrees}");
            assert_eq!(at(&out, (35, 35)), 128, "from {degrees}");
        }
    }
}

/// What fills the paper ends in no slope at its edge, softened or not, and
/// what lies past it none the less in one.
#[test]
fn a_surface_holds_the_papers_edge() {
    let [left, top, right, bottom] = PAPER;
    let filled = |x: i32, y: i32| match (left..right).contains(&x) && (top..bottom).contains(&y) {
        true => rgba(90, 120, 40, 255),
        false => 0,
    };
    let softened = Op::Gaussian(Blur { picture: [-128, 0, 256, 256], puts: [-128, 0, 256, 256], ..blur(1.2, 0.8, Edge::Nothing) });
    for ops in [vec![height(), lit(900.0, 45.0, true, 1)], vec![height(), softened, lit(900.0, 45.0, true, 2)]] {
        let out = held(&chained(tiles(filled), &ops).expect("chain"));
        assert!(out == pixels().map(|(x, y)| filled(x, y)).collect::<Vec<_>>());
    }
    let wider = |x: i32, y: i32| if (left - 5..right + 5).contains(&x) && (top - 5..bottom + 5).contains(&y) { 0xff00_0000 } else { 0 };
    let out = held(&chained(tiles(wider), &[height(), lit(WHOLE / 2.0, 90.0, false, 1)]).expect("chain"));
    let at = |x: i32| out[pixels().position(|pixel| pixel == (x, 30)).expect("a pixel")] & 255;
    assert_eq!([left - 5, left, right - 1, right + 4].map(at), [0, 128, 128, 246]);
}

#[test]
fn a_relief_past_what_its_sums_hold_is_refused() {
    let most: [u32; RELIEF_WORDS] = [i32::MAX as u32, 2508, -2508i32 as u32, 1, 9, 9, u32::MAX, u32::MAX];
    assert_eq!(relief_words(most), Some(most));
    for (at, past) in [(0, 0), (0, 1 << 31), (1, 3600), (2, -3600i32 as u32), (1, i32::MIN as u32), (3, 2)] {
        let mut words = most;
        words[at] = past;
        assert_eq!(relief_words(words), None, "word {at} of {past}");
    }
}

#[test]
fn every_device_lights_the_pinned_relief() {
    let ops = [height(), Op::Gaussian(blur(1.3, 0.9, Edge::Nothing)), lit(7000.0, 135.0, true, 2)];
    let out = held(&chained(tiles(ink), &ops).expect("chain"));
    let bytes: Vec<u8> = out.iter().flat_map(|word| word.to_le_bytes()).collect();
    assert_pinned("effects/a-relief", &bytes);
}
