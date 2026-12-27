//! A picture lit by how it rises — fx Bevel Alpha — on a real GPU, by what
//! bevel.wgsl's head says of it, worked out by hand. What stands for the
//! picture blurred is, here, what a cast puts: one colour, as opaque as the
//! picture where it lies.

use super::tests::{AS_IT_IS, chained, held, pixels, tiles};
use super::{Against, Colour, Op};
use crate::kernels::effects::blur::lays::Lays;
use crate::kernels::effects::tests::rgba;
use crate::kernels::effects::{BEVEL_WORDS, bevel_words, cast_words};
use crate::testing::assert_pinned;

/// All of a colour.
const WHOLE: u32 = 65536;

/// The picture lit `times` what it rises on the `way` from the light, by so
/// much of each colour, of all of it.
fn lit(times: f64, way: [f64; 2], lights: [f64; 3]) -> Op<'static> {
    let [across, down] = way.map(|by| (by * 4096.0) as i32 as u32);
    let [red, green, blue] = lights.map(|light| (light * f64::from(WHOLE)) as u32);
    let words = bevel_words([(times * 256.0) as u32, across, down, red, green, blue]).expect("a bevel");
    Op::Laid { lays: Lays::Bevel(words), against: Against::Back(1) }
}

/// What the picture casts where it lies, all of it.
fn height() -> Op<'static> {
    Op::Colour(Colour::Cast(cast_words([0x123456, 65535, 0, 0, 0]).expect("a cast")))
}

/// How opaque the picture is: a wall every sixteen across, rising by eights
/// between, and one every eight down, by fives.
fn alpha(x: i32, y: i32) -> i32 {
    let there = (-128..256).contains(&x) && (0..256).contains(&y);
    if there { 60 + (x & 15) * 8 + (y & 7) * 5 } else { 0 }
}

fn ink(x: i32, y: i32) -> u32 {
    rgba(100, 150, 30, alpha(x, y) as u32)
}

/// Each pixel by how much the picture rises along the light's way between
/// the two beside it, past the grid nothing: more of a light's colour where
/// it rises away from it, less where it falls, none past all or nothing, and
/// as opaque — handed tiles, or a plane.
#[test]
fn a_picture_is_lit_by_how_it_rises() {
    for (times, way, lights) in [
        (2.0, [1.0, 0.0], [1.0, 1.0, 1.0]),
        (3.0, [0.0, -1.0], [1.0, 0.5, 0.0]),
        (1.5, [-0.6, 0.8], [0.25, 1.0, 0.75]),
        (100.0, [1.0, 0.0], [0.5, 0.2, 1.0]),
    ] {
        let ops = [height(), lit(times, way, lights)];
        let of_tiles = held(&chained(tiles(ink), &ops).expect("chain"));
        let of_a_plane = held(&chained(tiles(ink), &[&[AS_IT_IS], &ops[..]].concat()).expect("chain"));
        for (at, (x, y)) in pixels().enumerate() {
            let rises = [alpha(x + 1, y) - alpha(x - 1, y), alpha(x, y + 1) - alpha(x, y - 1)].map(f64::from);
            let by = ((rises[0] * way[0] + rises[1] * way[1]) * times).clamp(-255.0, 255.0);
            let want = [0, 1, 2].map(|c| ([100.0, 150.0, 30.0][c] + by * lights[c]).clamp(0.0, 255.0));
            for got in [of_tiles[at], of_a_plane[at]] {
                assert_eq!(got >> 24, alpha(x, y) as u32, "({x}, {y})");
                let off = [0, 1, 2].map(|c| (f64::from(got >> (8 * c) & 255) - want[c]).abs());
                assert!(off.iter().all(|&off| off < 1.3), "({x}, {y}) of {times} times: {got:08x}, not {want:?}");
            }
        }
    }
}

/// What is clear stays so, however steep it is beside it.
#[test]
fn what_is_clear_is_not_lit() {
    let edge = |x: i32, _: i32| if x < 10 { rgba(50, 60, 70, 255) } else { 0 };
    let out = held(&chained(tiles(edge), &[height(), lit(1.0, [-1.0, 0.0], [0.4; 3])]).expect("chain"));
    let at = |x: i32| pixels().position(|pixel| pixel == (x, 100)).map(|at| out[at]).expect("a pixel");
    assert_eq!([8, 9, 10, 11].map(at), [rgba(50, 60, 70, 255), rgba(152, 162, 172, 255), 0, 0]);
}

#[test]
fn every_device_lights_the_pinned_bevel() {
    let light = lit(1.75, [-0.866, 0.5], [0.9, 0.4, 0.1]);
    let out = held(&chained(tiles(ink), &[height(), light]).expect("chain"));
    let bytes: Vec<u8> = out.iter().flat_map(|word| word.to_le_bytes()).collect();
    assert_pinned("effects/a-bevel", &bytes);
}

#[test]
fn a_bevel_past_what_its_sums_hold_is_refused() {
    let held: [u32; BEVEL_WORDS] = [1 << 15, 4096, -4096i32 as u32, WHOLE, WHOLE, WHOLE];
    assert_eq!(bevel_words(held), Some(held));
    for (at, past) in [(0, (1 << 15) + 1), (1, 4097), (2, -4097i32 as u32), (1, i32::MIN as u32), (3, WHOLE + 1), (5, u32::MAX)] {
        let mut words = held;
        words[at] = past;
        assert_eq!(bevel_words(words), None, "word {at} of {past}");
    }
}
