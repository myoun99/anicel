//! The blend family on a real GPU, checked against the ledger and against
//! what the formulas give by hand — never against a CPU copy of them
//! (`kernels/mod.rs` has why).

use std::sync::OnceLock;


use super::BLEND_WGSL;
use super::mode::{ADD, DIFFERENCE, MULTIPLY, NORMAL};
use crate::device::Engine;
use crate::kernels::shared::{Encoded, ISQRT_WGSL, encode, flat, pipeline, pipeline_with, whole};
use crate::testing::{assert_pinned, first_engine, read_buffer};

// cases.wgsl's ids for one function each.
const ERASE: u32 = 100;
const MUL: u32 = 101;
const DIV: u32 = 102;
const TO8: u32 = 103;
const SQRT: u32 = 104;
const ATOP: u32 = 105;
const PACK: u32 = 106;
const UNPACK: u32 = 107;
const PLUS: u32 = 108;
const OVER_ALPHA: u32 = 109;
/// A mode laid within what there is of a picture.
const WITHIN: u32 = 200;

/// Every mode of blend.wgsl's table, with the name its ledger row carries.
const MODES: [(u32, &str); 29] = [
    (0, "behind"),
    (1, "add"),
    (2, "darken"),
    (3, "multiply"),
    (4, "color-burn"),
    (5, "lighten"),
    (6, "screen"),
    (7, "color-dodge"),
    (8, "overlay"),
    (9, "soft-light"),
    (10, "hard-light"),
    (11, "difference"),
    (12, "exclusion"),
    (13, "linear-burn"),
    (14, "subtract"),
    (15, "vivid-light"),
    (16, "linear-light"),
    (17, "pin-light"),
    (18, "hard-mix"),
    (19, "divide"),
    (20, "darker-color"),
    (21, "lighter-color"),
    (22, "hue"),
    (23, "saturation"),
    (24, "chroma"),
    (25, "luminosity"),
    (26, "glow-dodge"),
    (27, "glow-add"),
    (NORMAL, "normal"),
];

type Rgba = [u32; 4];

/// A byte on the 16-bit scale.
const fn wide(byte: u32) -> u32 {
    byte * 257
}

/// The device and the compiled cases every test here runs on.
struct Rig {
    engine: &'static Engine,
    pipeline: wgpu::ComputePipeline,
}

/// One rig for the whole test process, as the app opens one device: a
/// device and a compile per test put eighteen D3D12 devices up at once,
/// and the process died on a cold compile (exit 2173, RTX 4080,
/// 2026-11-05).
fn rig() -> &'static Rig {
    static RIG: OnceLock<Rig> = OnceLock::new();
    RIG.get_or_init(|| {
        let engine = first_engine();
        let sources = [ISQRT_WGSL, BLEND_WGSL, include_str!("cases.wgsl")];
        let pipeline = pipeline(engine, &sources, "run_cases");
        Rig { engine, pipeline }
    })
}

/// The cases compiled again with blend.wgsl's float division thrown
/// (`blend_divides_by_float`, the composite's variant 6).
fn float_rig() -> &'static Rig {
    static RIG: OnceLock<Rig> = OnceLock::new();
    RIG.get_or_init(|| {
        let engine = first_engine();
        let sources = [ISQRT_WGSL, BLEND_WGSL, include_str!("cases.wgsl")];
        let pipeline = pipeline_with(engine, &sources, "run_cases", &[("blend_divides_by_float", 1.0)]);
        Rig { engine, pipeline }
    })
}

/// Runs each `(run, src, dst)` on the GPU and returns what came out.
fn run(cases: &[(u32, Rgba, Rgba)]) -> Vec<Rgba> {
    run_on(rig(), cases)
}

/// [`run`] on `rig`'s compile of the cases.
fn run_on(rig: &Rig, cases: &[(u32, Rgba, Rgba)]) -> Vec<Rgba> {
    let Rig { engine, pipeline } = rig;
    let words: Vec<u8> = cases
        .iter()
        .flat_map(|(run, src, dst)| std::iter::once(run).chain(src).chain(dst))
        .flat_map(|word| word.to_le_bytes())
        .collect();
    let input = engine.filled("blend cases", &words, wgpu::BufferUsages::STORAGE);
    let size = (cases.len() * 16) as u64;
    let results = engine.device().create_buffer(&wgpu::BufferDescriptor {
        label: Some("blend results"),
        size,
        usage: wgpu::BufferUsages::STORAGE | wgpu::BufferUsages::COPY_SRC,
        mapped_at_creation: false,
    });
    let bound = whole(&[(0, &input), (1, &results)]);
    let groups = flat(((cases.len() as u32).div_ceil(64), 1));
    encode(engine, &[Encoded { pipeline, bound, groups }]);
    read_buffer(engine, &results)
        .chunks_exact(16)
        .map(|texel| {
            let word = |k: usize| u32::from_le_bytes(texel[k * 4..k * 4 + 4].try_into().unwrap());
            [word(0), word(1), word(2), word(3)]
        })
        .collect()
}

/// One function of two words — cases.wgsl's 101 onwards — on each pair.
fn each(function: u32, pairs: &[(u32, u32)]) -> Vec<u32> {
    each_on(rig(), function, pairs)
}

/// [`each`] on `rig`'s compile of the cases.
fn each_on(rig: &Rig, function: u32, pairs: &[(u32, u32)]) -> Vec<u32> {
    let cases: Vec<_> = pairs
        .iter()
        .map(|&(a, b)| (function, [a, 0, 0, 0], [b, 0, 0, 0]))
        .collect();
    run_on(rig, &cases).into_iter().map(|out| out[0]).collect()
}

fn composite(mode: u32, src: Rgba, dst: Rgba) -> Rgba {
    run(&[(mode, src, dst)])[0]
}

// ---- The ledger ----

/// Colours of every kind a blend meets: black, white, primaries, greys
/// either side of half, bytes near the ends, and three that no byte widens
/// to — the stroke's wide plane holds those. The last sits on the edges
/// where a mode changes branch: 32767 is the last channel under W_HALF and
/// 32768 the first over, 16383 the last that soft light cubes (at 16384 the
/// cube and the root agree, 32768 both). Without it the grid passed with
/// W_HALF moved by one (11-05 mutant).
const COLOURS: [[u32; 3]; 9] = [
    [0, 0, 0],
    [65535, 65535, 65535],
    [65535, 0, 0],
    [0, wide(128), 65535],
    [wide(64), wide(192), wide(32)],
    [wide(127), wide(128), wide(129)],
    [wide(1), wide(254), wide(200)],
    [12345, 40000, 777],
    [32767, 32768, 16383],
];

/// Alphas from none to whole, half either side, and one no byte gives.
const ALPHAS: [u32; 7] = [0, wide(1), 12345, wide(127), wide(128), wide(254), 65535];

fn grid() -> Vec<(Rgba, Rgba)> {
    let pixels: Vec<Rgba> = COLOURS
        .iter()
        .flat_map(|&[r, g, b]| ALPHAS.iter().map(move |&a| [r, g, b, a]))
        .collect();
    pixels
        .iter()
        .flat_map(|&src| pixels.iter().map(move |&dst| (src, dst)))
        .collect()
}

fn bytes(results: &[Rgba]) -> Vec<u8> {
    results.iter().flatten().flat_map(|word| word.to_le_bytes()).collect()
}

#[test]
fn every_device_composites_the_pinned_grid_in_every_mode() {
    let grid = grid();
    for (mode, name) in MODES {
        let cases: Vec<_> = grid.iter().map(|&(src, dst)| (mode, src, dst)).collect();
        let id = format!("blend/grid-{mode:02}-{name}");
        assert_pinned(&id, &bytes(&run(&cases)));
    }
    let cases: Vec<_> = grid.iter().map(|&(src, dst)| (ERASE, src, dst)).collect();
    assert_pinned("blend/grid-erase", &bytes(&run(&cases)));
    let cases: Vec<_> = grid.iter().map(|&(src, dst)| (ATOP, src, dst)).collect();
    assert_pinned("blend/grid-atop", &bytes(&run(&cases)));
}

// ---- Within what there is of a picture ----

// 204, 77 and 51 at 60 % over 201, 60 and 40, by hand: six tenths of the way
// from what lay there to what the mode makes of the two — 201 + 204 past all
// there is, 201 · 204 / 255, 201 off 204 —, half clear as whole.
#[test]
fn an_effect_is_laid_by_a_mode_within_the_picture() {
    let laid = |mode: u32, alpha: u32| {
        let [r, g, b, a] =
            composite(WITHIN + mode, [wide(204), wide(77), wide(51), 39321], [wide(201), wide(60), wide(40), alpha]);
        assert_eq!(a, alpha);
        [r, g, b].map(|channel| (f64::from(channel) / 257.0).round() as i32)
    };
    for alpha in [65535, wide(128), wide(3)] {
        assert_eq!(laid(ADD, alpha), [233, 106, 71]);
        assert_eq!(laid(MULTIPLY, alpha), [177, 35, 21]);
        assert_eq!(laid(DIFFERENCE, alpha), [82, 34, 23]);
        assert_eq!(laid(NORMAL, alpha), [203, 70, 47]);
    }
}

// Over what is all there it is a row's own composite, by every mode; and
// over anything else what it would be over that colour whole, as clear as it
// was.
#[test]
fn within_a_whole_picture_a_mode_lays_as_a_row_is_laid() {
    for (mode, name) in MODES {
        let by = |run_by: u32, dst_alpha: Option<u32>| {
            let of = |(src, [r, g, b, a]): (Rgba, Rgba)| (run_by, src, [r, g, b, dst_alpha.unwrap_or(a)]);
            run(&grid().into_iter().map(of).collect::<Vec<_>>())
        };
        for ((&(_, dst), within), row) in grid().iter().zip(by(WITHIN + mode, None)).zip(by(mode, Some(65535))) {
            let told = if dst[3] == 0 { [0; 4] } else { [row[0], row[1], row[2], dst[3]] };
            assert_eq!(within, told, "{name} over {dst:?}");
        }
    }
}

// By Normal it is a clip's own (blend_atop), to what each rounds.
#[test]
fn within_a_picture_normal_is_atop_it() {
    let grid = grid();
    let by = |run_by: u32| run(&grid.iter().map(|&(src, dst)| (run_by, src, dst)).collect::<Vec<_>>());
    for ((&(src, dst), within), atop) in grid.iter().zip(by(WITHIN + NORMAL)).zip(by(ATOP)) {
        assert_eq!(within[3], atop[3]);
        // A part of what is hardly there is rounded as much the more.
        let near = 1 + 65535 / dst[3].max(1);
        assert!((0..3).all(|at| within[at].abs_diff(atop[at]) <= near), "{src:?} over {dst:?}: {within:?}, {atop:?}");
    }
}

// ---- By hand, from the formulas ----

// round(a·b / 65535): whole times x is x, nothing times x is nothing, and
// the halves round as they lie — 1·32767/65535 is just under a half, and
// 1·32768/65535 just over. 32896² / 65535 = 16512.502.
#[test]
fn a_product_is_rounded_over_65535() {
    let pairs = [
        (65535, 0),
        (65535, 777),
        (65535, 65535),
        (0, 40000),
        (32768, 65535),
        (1, 32767),
        (1, 32768),
        (32896, 32896),
    ];
    assert_eq!(
        each(MUL, &pairs),
        [0, 777, 65535, 0, 32768, 0, 1, 16513]
    );
}

// round(n·65535 / d): a whole is 65535, nothing is nothing, a half rounds
// up, a third is 65535/3 exactly.
#[test]
fn a_ratio_is_a_channel() {
    let pairs = [(1, 1), (2, 2), (300, 300), (65535, 65535), (0, 5), (1, 2), (1, 3)];
    assert_eq!(
        each(DIV, &pairs),
        [65535, 65535, 65535, 65535, 0, 32768, 21845]
    );
}

// 🔬The float division is the integer one (blend.wgsl's blend_quotient —
// the composite's variant 6, card a-transform-drag-over-folder-rows-draws-
// a-frame-in-a-third-of-a-second): blend_over_alpha gives through either
// the quotient the formula gives by hand, min(⌊(n + a/2) / a⌋, 65535) —
// at every rounding step of every alpha tried, the words either side of
// it, the sums an alpha out can carry and past them up to the u32's top,
// and a spread of pairs between.
#[test]
fn the_float_division_gives_the_integer_ones_quotient() {
    let pairs = over_alpha_pairs();
    let by_hand: Vec<u32> =
        pairs.iter().map(|&(n, a)| ((u64::from(n) + u64::from(a / 2)) / u64::from(a)).min(65535) as u32).collect();
    let first_off = |got: Vec<u32>| {
        got.iter().zip(&by_hand).zip(&pairs).find(|((got, want), _)| got != want).map(|((got, want), pair)| {
            format!("(n, a) = {pair:?}: {got}, by hand {want}")
        })
    };
    assert_eq!(first_off(each(OVER_ALPHA, &pairs)), None, "premise: the integer division is the formula");
    assert_eq!(first_off(each_on(float_rig(), OVER_ALPHA, &pairs)), None, "of {} pairs", pairs.len());
}

/// [`the_float_division_gives_the_integer_ones_quotient`]'s `(n, a)`:
/// every n + a/2 inside the u32.
fn over_alpha_pairs() -> Vec<(u32, u32)> {
    const ONE: i64 = 65535;
    let mut alphas: Vec<i64> = (1..=300).chain((1..=ONE).step_by(997)).collect();
    for shift in 9..=16 {
        alphas.extend([(1 << shift) - 1, 1 << shift, (1 << shift) + 1]);
    }
    alphas.retain(|&a| (1..=ONE).contains(&a));
    let quotients = [0, 1, 2, 3, 7, 8, 127, 128, 129, 255, 256, 257, 1000, 4095, 4096, 32767, 32768, 32769];
    let quotients = quotients.into_iter().chain([65533, 65534, 65535, 65536, 65537, 1 << 22, 1 << 24]);
    let fits = |n: i64, a: i64| n >= 0 && n + a / 2 <= i64::from(u32::MAX);
    let mut pairs = Vec::new();
    for &a in &alphas {
        for k in quotients.clone() {
            for delta in -2..=2 {
                let n = k * a - a / 2 + delta;
                if fits(n, a) {
                    pairs.push((n as u32, a as u32));
                }
            }
        }
        for n in [a * ONE, a * ONE - 1, i64::from(u32::MAX) - a / 2] {
            if fits(n, a) {
                pairs.push((n as u32, a as u32));
            }
        }
    }
    // A spread between, the same each run: an alpha and a sum it carries.
    let mut seed = 0x9e37_79b9_u64;
    for _ in 0..50_000 {
        seed = seed.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);
        let a = (seed >> 33) as i64 % ONE + 1;
        seed = seed.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);
        let n = (seed >> 16) as i64 % (a * ONE + 1);
        pairs.push((n as u32, a as u32));
    }
    pairs
}

// round(w / 257) has no tie, so every byte widened comes back as itself;
// the step from 0 to 1 lies between 128 and 129.
#[test]
fn every_byte_widened_comes_back_as_itself() {
    let pairs: Vec<_> = (0..=255).map(|byte| (wide(byte), 0)).collect();
    assert_eq!(each(TO8, &pairs), (0..=255).collect::<Vec<_>>());
    assert_eq!(each(TO8, &[(128, 0), (129, 0)]), [0, 1]);
}

// round(√(x·65535)): √0 = 0; √(65535²) = 65535; √65535 = 255.998;
// √(16384·65535) = 32767.75.
#[test]
fn a_root_is_rounded() {
    let pairs = [(0, 0), (65535, 0), (1, 0), (16384, 0)];
    assert_eq!(each(SQRT, &pairs), [0, 65535, 256, 32768]);
}

const SOME: Rgba = [12345, 40000, 777, wide(128)];

// Over nothing, ad = 0: the destination's weights are 0 and the source's
// is its whole alpha, in every mode — a glow's too.
#[test]
fn over_nothing_every_mode_lands_the_source() {
    for (mode, name) in MODES {
        let out = composite(mode, SOME, [65535, 0, 32896, 0]);
        assert_eq!(out, SOME, "{name}");
    }
}

// as = 0: the alpha out is the destination's, and only cd has weight —
// a glow's B of nothing is the destination's own channel.
#[test]
fn a_clear_source_leaves_every_destination_as_it_was() {
    for (mode, name) in MODES {
        let out = composite(mode, [65535, 0, 32896, 0], SOME);
        assert_eq!(out, SOME, "{name}");
    }
}

// Nothing over nothing ends with no alpha, and so with no colour.
#[test]
fn nothing_over_nothing_is_nothing_whatever_it_held() {
    for (mode, name) in MODES {
        let out = composite(mode, [65535, 1, 2, 0], [3, 65535, 4, 0]);
        assert_eq!(out, [0, 0, 0, 0], "{name}");
    }
}

// ABI 40's rule by the formula: the three weights sum to the alpha out, so
// a colour over itself is itself at any pair of alphas.
#[test]
fn normal_over_its_own_colour_keeps_it_exactly() {
    for a_s in ALPHAS.into_iter().filter(|&a| a > 0) {
        for a_d in ALPHAS {
            let out = composite(NORMAL, [12345, 40000, 777, a_s], [12345, 40000, 777, a_d]);
            assert_eq!(out[..3], [12345, 40000, 777], "as {a_s} ad {a_d}");
        }
    }
}

// Half-opaque red over opaque blue: ad(1 - as) = round(65535·32639/65535)
// = 32639, so the alpha out is whole; red is 32896·65535/65535 and blue
// 32639·65535/65535 — bytes 128 and 127.
#[test]
fn half_red_over_opaque_blue() {
    let out = composite(NORMAL, [65535, 0, 0, wide(128)], [0, 0, 65535, 65535]);
    assert_eq!(out, [32896, 0, 32639, 65535]);
}

// Both opaque, the composite is B itself: 32896 times 32896 is 16513.
#[test]
fn multiply_of_two_opaque_greys_is_their_product() {
    let grey = [32896, 32896, 32896, 65535];
    assert_eq!(composite(3, grey, grey), [16513, 16513, 16513, 65535]);
}

// Byte pairs summing to 255 widen to exactly 65535 and go white; 254 is
// short and goes black.
#[test]
fn hard_mix_whitens_where_two_bytes_reach_255() {
    let src = [wide(128), wide(127), 0, 65535];
    let dst = [wide(127), wide(127), wide(255), 65535];
    assert_eq!(composite(18, src, dst), [65535, 0, 65535, 65535]);
}

// Equal channel totals are a tie, and a tie keeps what is there.
#[test]
fn darker_colour_keeps_the_destination_on_a_tie() {
    let src = [wide(100), wide(50), wide(150), 65535];
    let dst = [wide(150), wide(100), wide(50), 65535];
    assert_eq!(composite(20, src, dst), dst);
}

// A grey's luminosity is the grey (the weights sum to 65536), so a grey's
// luminosity laid on another grey is the first grey, unclipped.
#[test]
fn luminosity_of_a_grey_on_a_grey_is_that_grey() {
    let src = [40000, 40000, 40000, 65535];
    let dst = [777, 777, 777, 65535];
    assert_eq!(composite(25, src, dst), src);
}

// A grey has no saturation, so its hue on pure red is red's luminosity as
// a grey: (19661·65535 + 32768) >> 16 = 19661.
#[test]
fn a_grey_hue_on_red_is_reds_luminosity() {
    let src = [wide(90), wide(90), wide(90), 65535];
    let dst = [65535, 0, 0, 65535];
    assert_eq!(composite(22, src, dst), [19661, 19661, 19661, 65535]);
}

// The eraser takes alpha and leaves colour: 65535 times 65535 - 32896 is
// 32639. A whole eraser leaves nothing, colour included.
#[test]
fn the_eraser_takes_alpha_and_keeps_colour() {
    let dst = [12345, 40000, 777, 65535];
    assert_eq!(
        run(&[(ERASE, [0, 0, 0, wide(128)], dst), (ERASE, [0, 0, 0, 65535], dst)]),
        [[12345, 40000, 777, 32639], [0, 0, 0, 0]]
    );
}

// Plus sums the premultiplied colours over the alphas summed. Half red plus
// the half of blue left is whole: red 32896·65535 and blue 32639·65535 over
// it. Over nothing it is the source, two equal colours give that colour,
// and nothing plus nothing is nothing. It divides once: 1 at 40000 plus 4
// at 25535 is 142140 over 65535, 2 — each premultiplied apart and summed is
// 1 + 2. Past one the alpha is whole and each premultiplied sum is held:
// opaque red plus half blue is red and 32896 of blue, white plus white
// white.
#[test]
fn plus_adds_the_premultiplied_colours_and_the_alphas() {
    let white = [65535; 4];
    assert_eq!(
        run(&[
            (PLUS, [65535, 0, 0, wide(128)], [0, 0, 65535, 65535 - wide(128)]),
            (PLUS, SOME, [65535, 0, 32896, 0]),
            (PLUS, [12345, 40000, 777, 12345], [12345, 40000, 777, 20000]),
            (PLUS, [65535, 1, 2, 0], [3, 65535, 4, 0]),
            (PLUS, [1, 0, 0, 40000], [4, 0, 0, 25535]),
            (PLUS, [65535, 0, 0, 65535], [0, 0, 65535, wide(128)]),
            (PLUS, white, white),
        ]),
        [
            [32896, 0, 32639, 65535],
            SOME,
            [12345, 40000, 777, 32345],
            [0, 0, 0, 0],
            [2, 0, 0, 65535],
            [65535, 0, 32896, 65535],
            white,
        ]
    );
}

// srcATop: the alpha out is the base's. On an opaque base it is normal
// over it (half red over blue as above); on a half base an opaque source
// is its own colour at the base's alpha; a clear source leaves the base;
// where there is no base there is nothing.
#[test]
fn a_clipped_source_lands_by_the_base_alpha() {
    let blue = [0, 0, 65535, 65535];
    let half_blue = [0, 0, 65535, wide(128)];
    let red = [65535, 0, 0, 65535];
    assert_eq!(
        run(&[
            (ATOP, [65535, 0, 0, wide(128)], blue),
            (ATOP, red, half_blue),
            (ATOP, [65535, 0, 0, 0], half_blue),
            (ATOP, red, [0, 0, 65535, 0]),
        ]),
        [
            [32896, 0, 32639, 65535],
            [65535, 0, 0, wide(128)],
            half_blue,
            [0, 0, 0, 0],
        ]
    );
}

// A stored pixel is RGBA8 with red in the low byte, each channel c·257 on
// the wide scale; packing rounds each once, and an alpha that rounds to no
// byte (128 does, 129 does not) takes the colour with it.
#[test]
fn a_pixel_is_stored_as_rgba8_and_read_back_wide() {
    assert_eq!(
        run(&[(UNPACK, [0x8040_2010, 0, 0, 0], [0; 4])]),
        [[wide(0x10), wide(0x20), wide(0x40), wide(0x80)]]
    );
    let packed: Vec<u32> = run(&[
        (PACK, [65535, 32896, 0, 65535], [0; 4]),
        (PACK, [65535, 65535, 65535, 128], [0; 4]),
        (PACK, [65535, 65535, 65535, 129], [0; 4]),
    ])
    .into_iter()
    .map(|out| out[0])
    .collect();
    assert_eq!(packed, [0xff00_80ff, 0, 0x01ff_ffff]);
}
