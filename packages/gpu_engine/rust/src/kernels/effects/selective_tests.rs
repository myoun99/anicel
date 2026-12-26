//! A colour's inks moved by its groups on a real GPU, checked against what
//! is worked out by hand from selective.wgsl's head and against the ledger —
//! never against a CPU copy of the kernel (`kernels/mod.rs` has why; the one
//! the app's eyedropper keeps is held against this kernel on the app's
//! side).

use super::change_tests::oklab_table;
use super::tests::{Pixel, hashed, law, through_table};
use super::{
    LINEAR_WGSL, OKLAB_WGSL, OKLAB_WORDS, SELECTIVE_NAMED, SELECTIVE_TABLE, SELECTIVE_WGSL, SELECTIVE_WORDS,
    SIXTHS_WGSL, selective_words,
};

use crate::testing::assert_pinned;

const FULL: u32 = 65535;

/// The six as a screen has them, and where each lies, how red and how
/// yellow.
const SIX: [([u32; 3], [f64; 2]); 6] = [
    ([FULL, 0, 0], [0.22486, 0.12585]),
    ([FULL, FULL, 0], [-0.07137, 0.19857]),
    ([0, FULL, 0], [-0.23389, 0.17950]),
    ([0, FULL, FULL], [-0.14944, -0.03940]),
    ([0, 0, FULL], [-0.03246, -0.31153]),
    ([FULL, 0, FULL], [0.27457, -0.16916]),
];

const WHITES: usize = 6;
const NEUTRALS: usize = 7;
const BLACKS: usize = 8;

/// Each group's moves of the three inks, of the whole.
type Moves = [[f64; 3]; 9];

const NONE: Moves = [[0.0; 3]; 9];

/// Of one group alone.
fn only(group: usize, by: [f64; 3]) -> Moves {
    let mut moves = NONE;
    moves[group] = by;
    moves
}

/// The words of `moves`, by what there is of an ink or by the whole.
fn named(of_what_there_is: bool, moves: &Moves) -> [u32; SELECTIVE_NAMED] {
    let mut words = vec![u32::from(of_what_there_is)];
    words.extend(oklab_table());
    for at in 0..6 {
        let next = (at + 1) % 6;
        let ([x, y], [to_x, to_y]) = (SIX[at].1, SIX[next].1);
        let turned = x * to_y - y * to_x;
        for ink in 0..4 {
            let [first, then] = [at, next].map(|of| if ink == 3 { 1.0 } else { moves[of][ink] });
            let pair = [(first * to_y - then * y) / turned, (then * x - first * to_x) / turned];
            words.extend(pair.map(|by| (by * 16384.0).round() as i32 as u32));
        }
    }
    words.extend(moves[6..].iter().flatten().map(|by| (by * 8192.0).round() as i32 as u32));
    words.try_into().expect("as many as the law takes")
}

/// `pixels` through `moves` on the GPU.
fn through(of_what_there_is: bool, moves: &Moves, pixels: &[Pixel]) -> Vec<Pixel> {
    let sources = [LINEAR_WGSL, OKLAB_WGSL, SIXTHS_WGSL, SELECTIVE_WGSL];
    let words = named(of_what_there_is, moves);
    assert!(selective_words(words).is_some(), "moves in range");
    let table: [u32; SELECTIVE_TABLE] = words[SELECTIVE_WORDS..].try_into().expect("its table");
    let cases: Vec<_> = pixels.iter().map(|&pixel| ([words[0]], pixel)).collect();
    through_table(&law("selective_16(pixel)", SELECTIVE_WORDS, &sources), &table, &cases)
}

/// What the whole's `moves` make of one colour, its alpha as it was.
fn moved(moves: &Moves, [red, green, blue]: [u32; 3]) -> [u32; 3] {
    let [r, g, b, a] = through(false, moves, &[[red, green, blue, 300]])[0];
    assert_eq!(a, 300);
    [r, g, b]
}

fn assert_near(is: [u32; 3], says: [f64; 3], what: &str) {
    for (is, says) in is.into_iter().zip(says) {
        assert!((f64::from(is) - says).abs() < 40.0, "{what}: {is} for {says}");
    }
}

/// Each of the six is all of its group and of no other.
#[test]
fn each_of_the_six_goes_by_its_own_group_alone() {
    let by = [0.25, -0.5, 0.125];
    for (at, &(colour, _)) in SIX.iter().enumerate() {
        for group in 0..9 {
            let out = moved(&only(group, by), colour);
            let says: [f64; 3] = std::array::from_fn(|c| {
                let goes = if group == at { by[c] * 65535.0 } else { 0.0 };
                (f64::from(colour[c]) - goes).clamp(0.0, 65535.0)
            });
            assert_near(out, says, &format!("{at} by {group}"));
        }
    }
}

/// A shade of red whose channel is half has .59986 of its strength and of
/// its lightness: so much is red, and of the rest, which lies at .37668, a
/// quarter — .24662 — black and what is left neutral.
#[test]
fn a_shade_is_as_much_of_its_group_as_it_is_strong_and_grey_for_the_rest() {
    let shade = [32896, 0, 0];
    let less = [0.2, 0.0, 0.0];
    let grey = 1.0 - 0.59986;
    for (group, share) in [(0, 0.59986), (1, 0.0), (5, 0.0), (WHITES, 0.0), (NEUTRALS, grey * 0.75338), (BLACKS, grey * 0.24662)] {
        let says = [32896.0 - 0.2 * 65535.0 * share, 0.0, 0.0];
        assert_near(moved(&only(group, less), shade), says, &format!("by {group}"));
    }
}

/// A grey is white by how far it is over the middle of how light it looks,
/// black by how far under it, and neutral for the rest: one of 48000 of
/// 65535, .4956 of the light, is .79135 as light, one of 12000 .30396.
#[test]
fn a_grey_goes_by_how_light_it_looks() {
    let less = [0.3, 0.0, -0.1];
    for (level, light) in [(48000, 0.79135), (12000, 0.30396)] {
        let over = 2.0 * light - 1.0_f64;
        for (group, share) in [(WHITES, over.max(0.0)), (NEUTRALS, 1.0 - over.abs()), (BLACKS, (-over).max(0.0)), (3, 0.0)] {
            let says = less.map(|by| f64::from(level) - by * 65535.0 * share);
            assert_near(moved(&only(group, less), [level; 3]), says, &format!("{level} by {group}"));
        }
    }
}

/// What is asked of every group alike is done to every colour alike.
#[test]
fn what_every_group_is_asked_is_done_to_every_colour() {
    let by = [0.1, -0.05, 0.02];
    let pixels: Vec<_> = hashed(4096).collect();
    for (was, is) in pixels.iter().zip(through(false, &[by; 9], &pixels)) {
        for at in 0..3 {
            let says = (f64::from(was[at]) - by[at] * 65535.0).clamp(0.0, 65535.0);
            assert!((f64::from(is[at]) - says).abs() < 24.0, "{was:?}: {is:?}");
        }
        assert_eq!(was[3], is[3]);
    }
}

/// Ten hundredths of what there is of an ink are five of a half, and of
/// none none.
#[test]
fn an_ink_moved_by_what_there_is_of_it_goes_by_so_much_of_that() {
    let out = through(true, &[[0.1; 3]; 9], &[[FULL, 32768, 0, FULL]])[0];
    assert_near([out[0], out[1], out[2]], [65535.0, 32768.0 - 3276.7, 0.0], "more");
    let out = through(true, &[[-1.0, -0.5, -0.5]; 9], &[[10000, 0, 45535, FULL]])[0];
    assert_near([out[0], out[1], out[2]], [65535.0, 32767.5, 55535.0], "less");
}

#[test]
fn a_move_of_inks_past_its_words_is_refused() {
    let whole = named(true, &NONE);
    assert!(selective_words(whole).is_some());
    let (round, greys) = (1 + OKLAB_WORDS, 1 + OKLAB_WORDS + 48);
    let refused = [
        (0, 2),
        (1 + 7, 0),
        (round, (1 << 19) + 1),
        (greys - 1, (1u32 << 19).wrapping_neg() - 1),
        (greys, (2 << 13) + 1),
        (SELECTIVE_NAMED - 1, (2u32 << 13).wrapping_neg() - 1),
    ];
    for (at, past) in refused {
        let mut words = whole;
        words[at] = past;
        assert!(selective_words(words).is_none(), "word {at} of {past}");
    }
}

/// Inks of a hashed picture: the ledger's.
#[test]
fn every_device_runs_the_pinned_moves_of_inks() {
    let moves = [
        [0.3, -0.9, 1.7],
        [-0.4, 0.2, 0.6],
        [1.0, -1.0, 0.25],
        [-0.7, 0.35, -0.1],
        [0.15, 0.45, -2.0],
        [-0.2, 0.8, 0.5],
        [-0.3, 0.1, -0.6],
        [0.05, -0.25, 0.4],
        [0.9, 0.7, -0.5],
    ];
    let pixels: Vec<_> = hashed(8192).collect();
    let out = [false, true].map(|by| through(by, &moves, &pixels)).concat();
    let bytes: Vec<u8> = out.iter().flatten().flat_map(|channel| (*channel as u16).to_le_bytes()).collect();
    assert_pinned("effects/selective", &bytes);
}
