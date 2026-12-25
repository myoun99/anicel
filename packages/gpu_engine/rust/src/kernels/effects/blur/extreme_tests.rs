//! fx Minimax on a real GPU, checked against the ledger and against the
//! square about a pixel sorted out by hand from the picture itself.

use std::sync::OnceLock;

use super::super::pictures::{Blurred, LEDGER_TILES, ONE_TILE, pattern, tiles};
use super::super::{Edge, Hands, TileRect};
use super::{BACK, ExtremeBlur, ExtremeWay, Extremes};
use crate::testing::{assert_pinned, first_engine};
use crate::kernels::effects::tests::rgba;

const MOST: u32 = 1;
const COLOUR: u32 = 2 + 4 + 8;
const ALPHA: u32 = 16;

/// The tiles of `rect` holding `pixel`, through `blur` — `None` where it
/// refused them.
fn extreme(rect: TileRect, blur: &Extremes, pixel: impl Fn(i32, i32) -> u32) -> Option<Blurred> {
    static KERNEL: OnceLock<ExtremeBlur> = OnceLock::new();
    let engine = first_engine();
    let kernel = KERNEL.get_or_init(|| ExtremeBlur::new(engine));
    let out = kernel.run(engine, (&tiles(engine, rect, pixel), rect, [Hands::Tiles; 2]), blur)?;
    Some(Blurred::read(engine, rect, &out))
}

/// `what` of the square `reaches` either side, over the whole of `rect`.
fn whole(rect: TileRect, [across, down]: [u32; 2], what: u32) -> Extremes {
    let way = |reach| ExtremeWay { reach, what };
    Extremes {
        across: way(across),
        down: way(down),
        picture: rect.pixels(),
        edge: Edge::Nothing,
        puts: rect.pixels(),
    }
}

/// A pixel's channels, one that is clear black.
fn shown(word: u32) -> [u32; 4] {
    if word >> 24 == 0 { [0; 4] } else { [0, 8, 16, 24].map(|at| word >> at & 255) }
}

/// `what` of the square about (`x`, `y`) of the picture `at` tells, by every
/// pixel of it.
fn square(what: u32, [across, down]: [i32; 2], at: &dyn Fn(i32, i32) -> [u32; 4], x: i32, y: i32) -> [u32; 4] {
    let mut made = at(x, y);
    for by in -down..=down {
        for along in -across..=across {
            for (channel, near) in at(x + along, y + by).into_iter().enumerate() {
                if what & 2 << channel != 0 {
                    let own = made[channel];
                    made[channel] = if what & MOST != 0 { own.max(near) } else { own.min(near) };
                }
            }
        }
    }
    made
}

/// What `blur` makes of the pixel (`x`, `y`) of `pixel`'s picture, by every
/// pixel of its square — and where the other follows, by every pixel's of
/// its square: a word, clear where its alpha is none. Past the picture there
/// is nothing, or its last pixel over again, each time.
fn by_hand(blur: &Extremes, pixel: impl Fn(i32, i32) -> u32, x: i32, y: i32) -> u32 {
    let [left, top, right, bottom] = blur.picture;
    let again = blur.edge == Edge::Repeat;
    let held = |x: i32, y: i32| if again { (x.clamp(left, right - 1), y.clamp(top, bottom - 1)) } else { (x, y) };
    let handed = |x, y| {
        let (x, y) = held(x, y);
        let within = (left..right).contains(&x) && (top..bottom).contains(&y);
        if within { shown(pixel(x, y)) } else { [0; 4] }
    };
    let ExtremeWay { reach, what } = blur.across;
    let reaches = [reach, blur.down.reach].map(|reach| reach as i32);
    let first = |x, y| {
        let (x, y) = held(x, y);
        square(what, reaches, &handed, x, y)
    };
    let [r, g, b, a] = if what & BACK == 0 { first(x, y) } else { square(what ^ MOST, reaches, &first, x, y) };
    if a == 0 { 0 } else { rgba(r, g, b, a) }
}

/// The most and the least of every choice of channels, as far as a pass goes
/// and as far as two do, by every pixel of the square: across and down not
/// alike, over a picture of clear pixels — some with a colour under them —,
/// thin ones and opaque ones.
#[test]
fn a_pixel_is_the_most_or_the_least_of_its_square() {
    let picture = striped;
    let inside = [10, 20, 110, 90];
    for what in [COLOUR, COLOUR | ALPHA, 2, 4, 8, ALPHA] {
        for most in [0, MOST] {
            for reaches in [[1, 2], [8, 0], [0, 9], [11, 26]] {
                let blur = Extremes { picture: inside, ..whole(ONE_TILE, reaches, what | most) };
                let put = extreme(ONE_TILE, &blur, picture).expect("laid");
                for y in (0..128).step_by(7) {
                    for x in 0..128 {
                        let want = by_hand(&blur, picture, x, y);
                        assert_eq!(put.at(x, y), want, "({x}, {y}) of {what} {most} {reaches:?}");
                    }
                }
            }
        }
    }
}

/// The pattern, its alphas a stripe of one a column of eight, from none to
/// whole.
fn striped(x: i32, y: i32) -> u32 {
    let alpha = [0, 1, 40, 255, 255, 200, 0, 255][(x.div_euclid(3)).rem_euclid(8) as usize];
    pattern(x, y) & 0xff_ffff | alpha << 24
}

/// The one and then the other, by every pixel's square of every pixel's: a
/// pixel that is clear holds for the second what the first put there, past
/// the picture too — or, its edge over again, what it put on its last pixel.
#[test]
fn the_other_follows_over_what_the_first_put() {
    let inside = [10, 20, 110, 90];
    for edge in [Edge::Nothing, Edge::Repeat] {
        for what in [COLOUR, COLOUR | ALPHA, 4, ALPHA] {
            for most in [0, MOST] {
                for reaches in [[1, 2], [3, 0], [0, 9]] {
                    let blur = Extremes { picture: inside, edge, ..whole(ONE_TILE, reaches, what | most | BACK) };
                    let put = extreme(ONE_TILE, &blur, striped).expect("laid");
                    for y in [0, 18, 20, 21, 53, 87, 89, 90, 92] {
                        for x in 0..128 {
                            let want = by_hand(&blur, striped, x, y);
                            assert_eq!(put.at(x, y), want, "({x}, {y}) of {what} {most} {reaches:?} {edge:?}");
                        }
                    }
                }
            }
        }
    }
}

/// However far, a pixel takes in all of its way and no more: one white pixel
/// is a bar as long as it reaches either side.
#[test]
fn a_pixel_reaches_as_far_as_it_is_told() {
    let rows = TileRect { x0: -4, y0: 0, columns: 9, rows: 1 };
    let lit = |x: i32, y: i32| if (x, y) == (7, 60) { rgba(255, 255, 255, 255) } else { 0 };
    for reach in (1..=70).chain([127, 128, 255, 256, 500]) {
        let blur = whole(rows, [reach, 0], COLOUR | ALPHA | MOST);
        let put = extreme(rows, &blur, lit).expect("laid").row(60, -512..640);
        let bar = put.iter().filter(|&&word| word != 0).count() as u32;
        let first = put.iter().position(|&word| word != 0).expect("lit") as i32 - 512;
        assert_eq!((first, bar), (7 - reach as i32, 2 * reach + 1), "{reach}");
    }
}

#[test]
fn one_of_no_channel_or_of_no_reach_is_refused() {
    for (reaches, what) in [([0, 0], COLOUR), ([3, 3], 0), ([3, 3], MOST), ([3, 3], BACK), ([3, 3], 64)] {
        assert!(extreme(ONE_TILE, &whole(ONE_TILE, reaches, what), pattern).is_none(), "{what}");
    }
}

#[test]
fn every_device_lays_the_pinned_most_and_least() {
    let inside = [-100, 10, 90, 200];
    let scenes = [
        whole(LEDGER_TILES, [2, 2], COLOUR | ALPHA | MOST),
        Extremes { picture: inside, ..whole(LEDGER_TILES, [30, 5], COLOUR) },
        Extremes {
            picture: inside,
            edge: Edge::Repeat,
            puts: inside,
            ..whole(LEDGER_TILES, [0, 12], ALPHA | 4)
        },
    ];
    let bytes: Vec<u8> = scenes
        .iter()
        .flat_map(|blur| extreme(LEDGER_TILES, blur, pattern).expect("laid").words)
        .flat_map(|word| word.to_le_bytes())
        .collect();
    assert_pinned("effects/extremes", &bytes);
}
