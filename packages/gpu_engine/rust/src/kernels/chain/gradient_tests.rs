//! fx Gradient Ramp's op on a real GPU, checked against what is worked out
//! by hand from gradient.wgsl's head, never against a CPU copy of it
//! (`kernels/mod.rs` has why).

use super::{Colour, Op};
use super::tests::{blur, chained, held, pixels, tiles};
use crate::kernels::effects::blur::Edge;
use crate::kernels::effects::tests::rgba;
use crate::kernels::effects::{CHANGE_WORDS, GRADIENT_NAMED, gradient_words};

const WHOLE: u32 = 65535;
const WHITE: u32 = 0xffffff;

/// A colour change that chooses no colour: the picture as it is, handed on
/// as a plane where the op after it takes one.
const AS_IT_IS: Op = Op::Colour(Colour::Change([0; CHANGE_WORDS]));

/// How far along the way each pixel lies, of 255: from black to white
/// between two places in 256ths of a pixel, over ink of another colour.
fn along(start: (i32, i32), end: (i32, i32), round: bool) -> impl Fn(i32, i32) -> u32 {
    let gradient = gradient([start.0, start.1, end.0, end.1], [0, WHITE], round, WHOLE);
    let out = held(&chained(tiles(|_, _| rgba(9, 200, 77, 255)), &[gradient]).expect("chain"));
    let grid: Vec<_> = pixels().collect();
    move |x, y| {
        let pixel = out[grid.iter().position(|&at| at == (x, y)).expect("a pixel")];
        let grey = pixel & 255;
        assert_eq!(pixel, rgba(grey, grey, grey, 255), "({x}, {y}) is a grey");
        grey
    }
}

fn gradient(places: [i32; 4], colours: [u32; 2], round: bool, share: u32) -> Op<'static> {
    thrown(places, colours, round, (share, 0))
}

/// The same, each pixel's colour read as far off as `throw` says.
fn thrown(places: [i32; 4], [starts, ends]: [u32; 2], round: bool, (share, throw): (u32, u32)) -> Op<'static> {
    let [from_x, from_y, to_x, to_y] = places.map(|place| place as u32);
    let named = [from_x, from_y, to_x, to_y, starts, ends, u32::from(round), share, throw];
    Op::Colour(Colour::Gradient(gradient_words(named).expect("a gradient")))
}

/// Straight along its way, whatever lies across it, each pixel where its top
/// left corner is; past either end, that end's colour.
#[test]
fn a_straight_gradient_goes_along_its_way() {
    let across = along((0, 9 << 8), (100 << 8, 9 << 8), false);
    let shown = [(-128, 0), (-1, 0), (0, 0), (1, 3), (2, 5), (50, 128), (99, 252), (100, 255), (255, 255)];
    for (x, grey) in shown {
        assert_eq!((across(x, 0), across(x, 255)), (grey, grey), "{x} of 100 across");
    }
    // 30 across and 40 down: 50 long. 8 across and 6 up is across its way.
    let slanted = along((10 << 8, 20 << 8), (40 << 8, 60 << 8), false);
    let shown = [(0, 0), (1, 26), (2, 51), (5, 128), (9, 230), (10, 255), (12, 255)];
    for (tenths, grey) in shown {
        let (x, y) = (10 + 3 * tenths, 20 + 4 * tenths);
        assert_eq!((slanted(x, y), slanted(x + 8, y - 6)), (grey, grey), "{tenths} of ten");
    }
}

/// Round its start, by how far a pixel is from it whichever way.
#[test]
fn a_round_gradient_goes_out_from_its_start() {
    let round = along((100 << 8, 100 << 8), (100 << 8, 150 << 8), true);
    for (x, y, grey) in [(0, 0, 0), (3, 4, 26), (6, 8, 51), (24, 7, 128), (30, 40, 255), (50, 0, 255), (60, 60, 255)] {
        for (x, y) in [(x, y), (-x, y), (x, -y), (-y, x)] {
            assert_eq!(round(100 + x, 100 + y), grey, "{x}, {y} from its start");
        }
    }
}

/// A place lies between two pixels as well as on one: 64 of 256 past a
/// pixel, and a way a pixel long.
#[test]
fn a_gradient_starts_between_two_pixels() {
    let across = along((10 * 256 + 64, 0), (11 * 256 + 64, 0), false);
    assert_eq!([across(10, 0), across(11, 0), across(12, 0)], [0, 191, 255]);
    let round = along((10 * 256 + 64, 0), (11 * 256 + 64, 0), true);
    assert_eq!([round(9, 0), round(10, 0), round(11, 0), round(12, 0)], [255, 64, 191, 255]);
}

/// Rounded to the nearest, as every colour of the engine's: a way a byte
/// high has its byte from its middle on.
#[test]
fn a_gradient_is_rounded_to_the_nearest() {
    let out = held(&chained(tiles(|_, _| WHITE | 255 << 24), &[
        gradient([0, 0, 100 << 8, 0], [0, 0x010101], false, WHOLE),
    ]).expect("chain"));
    let at = |x: i32| out[pixels().position(|at| at == (x, 0)).expect("a pixel")] & 255;
    assert_eq!([at(0), at(49), at(50), at(100)], [0, 0, 1, 1]);
}

/// Its ends as far away as it holds them, whose squares pass a word far.
#[test]
fn a_gradient_s_ends_lie_far_away() {
    let far = (1 << 28) - 256;
    let across = along((-far, -far), (far, far), false);
    assert_eq!((across(0, 0), across(-128, 0), across(255, 255)), (128, 127, 128));
    let round = along((-far, -far), (far, far), true);
    assert_eq!((round(0, 0), round(0, 255)), (128, 128));
}

/// Where both ends are one place, it never leaves its start, as a fill's
/// gradient does not (I-160-Q5).
#[test]
fn a_gradient_of_no_length_is_the_colour_it_starts_at() {
    for round in [false, true] {
        let one = along((7 << 8, 7 << 8), (7 << 8, 7 << 8), round);
        assert_eq!((one(7, 7), one(6, 6), one(255, 0)), (0, 0, 0), "round: {round}");
    }
}

/// Between two colours, each channel its own way; the pixel's alpha is kept
/// and what is clear stays clear; and it lies over the pixel's own colour as
/// much as its share says.
#[test]
fn a_gradient_recolours_what_lies_there() {
    let ink = |x: i32, y: i32| match (x, y) {
        (50, 0) => rgba(100, 100, 100, 255),
        (50, 1) => rgba(100, 100, 100, 128),
        (50, 2) => rgba(255, 0, 0, 255),
        _ => 0,
    };
    let places = [0, 0, 100 << 8, 0];
    // R 200 to 0, G 0 to 100, B 60 to 60.
    let colours = [200 | 60 << 16, 100 << 8 | 60 << 16];
    let shown = |share, over: Option<Op<'static>>| {
        let ops: Vec<_> = over.into_iter().chain([gradient(places, colours, false, share)]).collect();
        let out = held(&chained(tiles(ink), &ops).expect("chain"));
        move |at| pixels().position(|pixel| pixel == at).map(|at| out[at]).expect("a pixel")
    };
    for before in [None, Some(AS_IT_IS)] {
        let all = shown(WHOLE, before);
        assert_eq!(all((50, 0)), rgba(100, 50, 60, 255));
        assert_eq!(all((50, 1)), rgba(100, 50, 60, 128));
        assert_eq!((all((50, 3)), all((49, 0))), (0, 0), "clear stays clear");
    }
    let fifth = shown(WHOLE / 5, None);
    assert_eq!(fifth((50, 0)), rgba(100, 90, 92, 255));
    assert_eq!(fifth((50, 2)), rgba(224, 10, 12, 255));
    assert_eq!(shown(0, None)((50, 2)), rgba(255, 0, 0, 255), "none of it");
}

/// A gradient goes to the blur after it unrounded (I-226-Q1 「fx 사이 16bit
/// 이상」): run apart, a byte rounded between them shows.
#[test]
fn a_gradient_hands_its_pixels_on_unrounded() {
    let ink = |_, _| rgba(9, 200, 77, 255);
    let faint = gradient([0, 0, 250 << 8, 90 << 8], [0x0a0b0c, 0x0c0b0a], true, WHOLE);
    let blurred = Op::Gaussian(blur(1.0, 0.7, Edge::Nothing));
    let whole = held(&chained(tiles(ink), &[faint.clone(), blurred.clone()]).expect("chain"));
    let rounded = chained(tiles(ink), &[faint]).expect("chain");
    let apart = held(&chained(rounded.buffer().clone(), &[blurred]).expect("chain"));
    assert_ne!(whole, apart);
}

/// Thrown, a pixel shows what lies some whole pixels off, as far as a bell
/// says: by 181 deviations to the pixel's 65536, 2 of them at 724 — as
/// often one way as the other, and across by another number than down.
#[test]
fn a_gradient_s_pixels_are_thrown_as_a_bell_does() {
    const THROW: u32 = 724;
    // How far off each pixel's colour lies along a way a byte a pixel.
    let off = |down: bool, throw: u32| {
        let places = if down { [0, 0, 0, 255 << 8] } else { [0, 0, 255 << 8, 0] };
        let out = held(&chained(tiles(|_, _| WHITE | 255 << 24), &[thrown(places, [0, WHITE], false, (WHOLE, throw))])
            .expect("chain"));
        let near = |at: i32| (28..228).contains(&at);
        pixels()
            .zip(out)
            .filter(|&((x, y), _)| near(x) && near(y))
            .map(|((x, y), shown)| f64::from((shown & 255) as i32 - if down { y } else { x }))
            .collect::<Vec<_>>()
    };
    let mean = |of: &[f64]| of.iter().sum::<f64>() / of.len() as f64;
    let [across, down] = [false, true].map(|down| off(down, THROW));
    for (way, thrown) in [("across", &across), ("down", &down)] {
        assert_eq!(thrown.len(), 200 * 200, "{way}");
        assert!(mean(thrown).abs() < 0.05, "{way}: {}", mean(thrown));
        let part = |far: f64| thrown.iter().filter(|off| off.abs() <= far).count() as f64 / thrown.len() as f64;
        // Of a bell of 2: within half a pixel, two and a half, four and a half.
        for (far, share) in [(0.0, 0.197), (2.0, 0.789), (4.0, 0.976)] {
            assert!((part(far) - share).abs() < 0.015, "{way}: {} of them {far} off", part(far));
        }
    }
    let both: Vec<_> = across.iter().zip(&down).map(|(across, down)| across * down).collect();
    assert!(mean(&both).abs() < 0.1, "across tells nothing of down: {}", mean(&both));
    assert!(off(false, 0).iter().all(|&off| off == 0.0), "none thrown");
}

#[test]
fn a_gradient_past_what_it_holds_is_refused() {
    let last = (1 << 28) - 1;
    let held: [u32; GRADIENT_NAMED] = [last, -(last as i32) as u32, last, last, WHITE, WHITE, 1, WHOLE, 65535];
    assert!(gradient_words(held).is_some());
    let past = [(0, last + 1), (1, -(1i32 << 28) as u32), (2, i32::MIN as u32), (3, last + 1)];
    for (at, word) in past.into_iter().chain([(4, 1 << 24), (5, 1 << 24), (6, 2), (7, 65536), (8, 65536)]) {
        let mut words = held;
        words[at] = word;
        assert!(gradient_words(words).is_none(), "word {at} of {word}");
    }
}
