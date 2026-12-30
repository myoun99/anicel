//! A colour under a picture — fx Solid Composite — on a real GPU, by what
//! the head of solid.wgsl says.

use super::tests::{chained, held, pixels, tiles};
use super::{Colour, Op};
use crate::kernels::blend::mode;
use crate::kernels::effects::tests::rgba;
use crate::kernels::effects::{SOLID_WORDS, solid_words};
use crate::testing::assert_pinned;

/// A paper inside the tiles, some of each side past it.
const PAPER: [i32; 4] = [-100, 10, 240, 250];

fn solid(blend: u32, colour: u32, shares: [u32; 2]) -> [u32; SOLID_WORDS] {
    let [left, top, right, bottom] = PAPER.map(|side| side as u32);
    [blend, colour, shares[0], shares[1], left, top, right, bottom]
}

fn under(blend: u32, colour: u32, shares: [u32; 2]) -> Op<'static> {
    Op::Colour(Colour::Solid(solid_words(solid(blend, colour, shares)).expect("a solid")))
}

/// The picture over it by its alpha, half of it left and four fifths of the
/// colour: the two's alphas together, and each colour by how much of it is
/// seen. Off the paper there is the picture alone.
#[test]
fn a_solid_lies_under_the_picture_on_the_paper() {
    let picture = |x: i32, _: i32| if x < 0 { 0 } else { rgba(200, 100, 0, 204) };
    let laid = |blend| -> Vec<_> {
        let op = under(blend, 0x0064_32ff, [52428, 32768]);
        pixels().zip(held(&chained(tiles(picture), &[op]).expect("chain"))).collect()
    };
    let normal = laid(mode::NORMAL);
    let at = |asked| normal.iter().find(|&&(at, _)| at == asked).map(|&(_, out)| out).expect("a pixel");
    // Alone it is itself, .8 of it.
    assert_eq!(at((-50, 60)), rgba(255, 50, 100, 204));
    // .4 of the picture over that: .88, and 200 · .4 + 255 · .48 over it.
    assert_eq!(at((50, 60)), rgba(230, 73, 55, 224));
    assert_eq!(at((-101, 60)), 0);
    assert_eq!(at((50, 9)), rgba(200, 100, 0, 102));
    assert_eq!([at((-100, 10)), at((239, 249))], [rgba(255, 50, 100, 204), rgba(230, 73, 55, 224)]);
    assert_eq!([at((240, 60)), at((50, 250))], [rgba(200, 100, 0, 102); 2]);
    // By Multiply what lies over the colour, .32 of it all, is the two's
    // product: 100 · .08 + 50 · .48 + 20 · .32, of .88.
    let there = laid(mode::MULTIPLY).into_iter().find(|&(at, _)| at == (50, 60)).expect("a pixel").1;
    assert_eq!(there, rgba(230, 43, 55, 224));
}

#[test]
fn a_solid_past_its_words_is_refused() {
    let whole = solid(mode::NORMAL, 0x00ff_ffff, [65535; 2]);
    assert_eq!(solid_words(whole), Some(whole));
    for (at, past) in [(0, 32), (1, 1 << 24), (2, 65536), (3, 65536), (4, 240), (5, 250)] {
        let mut words = whole;
        words[at] = past;
        assert_eq!(solid_words(words), None, "word {at} of {past}");
    }
}

#[test]
fn every_device_lays_the_pinned_solid() {
    let ink = |x: i32, y: i32| {
        rgba((x * 7 & 255) as u32, (x * y & 255) as u32, (y * 5 & 255) as u32, (x * 3 + y & 255) as u32)
    };
    let ops = [under(mode::OVERLAY, 0x0030_90c0, [40000, 50000]), under(mode::NORMAL, 0x0010_2030, [9000, 65535])];
    let out = held(&chained(tiles(ink), &ops).expect("chain"));
    let bytes: Vec<u8> = out.iter().flat_map(|word| word.to_le_bytes()).collect();
    assert_pinned("effects/a-solid", &bytes);
}
