//! A pattern of one colour laid over a picture — fx Checkerboard, Grid and
//! Circle — and four colours of four places — fx 4-Color Gradient — on a
//! real GPU, by what the heads of pattern.wgsl and four_colours.wgsl say.

use super::tests::{chained, held, pixels, tiles};
use super::{Colour, Op};
use crate::kernels::blend::mode;
use crate::kernels::effects::tests::rgba;
use crate::kernels::effects::change_tests::oklab_table;
use crate::kernels::effects::{FOUR_NAMED, PATTERN_NAMED, SOFT_WORDS, four_words, pattern_words};
use crate::kernels::shared::sixteen_bit;

const SQUARES: u32 = 0;
const LINES: u32 = 1;
const DISC: u32 = 2;
/// Laid by itself, the picture gone.
const ALONE: u32 = 32;

/// All the pixels the tiles hold.
const ALL: [i32; 4] = [-128, 0, 256, 256];

/// How much of a pixel a shape takes by how far from its middle that lies:
/// all of it as far as it `begins`, and none `wide` pixels on.
#[derive(Clone, Copy)]
struct Shape {
    begins: f64,
    wide: f64,
    eased: bool,
}

impl Shape {
    const NONE: Self = Self { begins: -9000.0, wide: 1.0, eased: false };

    /// `half` a bar, or a disc's radius, its edge a pixel's own.
    fn hard(half: f64) -> Self {
        Self { begins: half - 0.5, wide: 1.0, eased: false }
    }

    /// The table's numbers, 0…1.
    fn told(&self) -> [f64; SOFT_WORDS] {
        std::array::from_fn(|at| {
            let past = at as f64 / 64.0;
            1.0 - if self.eased { past * past * (3.0 - 2.0 * past) } else { past }
        })
    }

    /// Between two of those.
    fn taken(&self, far: f64) -> f64 {
        let on = ((far - self.begins) / self.wide * 64.0).clamp(0.0, 64.0);
        let at = (on as usize).min(63);
        let told = self.told();
        told[at] + (told[at + 1] - told[at]) * (on - at as f64)
    }
}

/// A pattern as the app names it, in pixels.
#[derive(Clone, Copy)]
struct Laid {
    what: u32,
    blend: u32,
    colour: u32,
    share: u32,
    paper: [i32; 4],
    place: [f64; 2],
    apart: [f64; 2],
    shapes: [Shape; 2],
    turned: bool,
}

impl Laid {
    /// White by itself.
    fn of(what: u32, place: [f64; 2], apart: [f64; 2], shapes: [Shape; 2]) -> Self {
        Self { what, blend: ALONE, colour: 0x00ff_ffff, share: 65535, paper: ALL, place, apart, shapes, turned: false }
    }

    /// White by itself, a disc of so many pixels about a place.
    fn disc(place: [f64; 2], radius: f64) -> Self {
        Self::of(DISC, place, [1.0; 2], [Shape::hard(radius), Shape::NONE])
    }

    fn words(&self) -> [u32; PATTERN_NAMED] {
        let mut words = vec![self.what, self.blend, self.colour, self.share];
        words.extend(self.paper.map(|side| side as u32));
        let parts = |pixels: f64| (pixels * 1024.0).round() as i32 as u32;
        // Of a disc, how much of a pixel one counts: all of it 65536.
        let every = self.apart.map(|each| if self.what == DISC { each * 64.0 } else { each });
        words.extend([self.place, every, self.shapes.map(|shape| shape.begins)].concat().into_iter().map(parts));
        words.extend(self.shapes.map(|shape| (64.0 * f64::from(1 << 24) / shape.wide).round() as u32));
        words.push(u32::from(self.turned));
        words.extend(self.shapes.iter().flat_map(Shape::told).map(sixteen_bit));
        words.try_into().expect("its words")
    }

    fn op(&self) -> Op<'static> {
        Op::Colour(Colour::Pattern(pattern_words(self.words()).expect("a pattern")))
    }

    /// How much of a pixel it takes, 0…1, by its head's own words.
    fn taken(&self, x: i32, y: i32) -> f64 {
        let way = [f64::from(x) + 0.5 - self.place[0], f64::from(y) + 0.5 - self.place[1]];
        let taken = if self.what == DISC {
            let out = (way[0] * self.apart[0]).hypot(way[1] * self.apart[1]);
            let [disc, hole] = self.shapes.map(|shape| shape.taken(out));
            (disc - hole).max(0.0)
        } else {
            let [across, down] = [0, 1].map(|axis| {
                let nearest = (way[axis] / self.apart[axis]).round() * self.apart[axis];
                self.shapes[axis].taken((way[axis] - nearest).abs())
            });
            let neither = (1.0 - across) * (1.0 - down);
            if self.what == SQUARES { across * down + neither } else { 1.0 - neither }
        };
        if self.turned { 1.0 - taken } else { taken }
    }
}

/// Every pixel of `pixel` through `op`.
fn through(pixel: fn(i32, i32) -> u32, op: Op<'static>) -> impl Iterator<Item = ((i32, i32), u32)> {
    pixels().zip(held(&chained(tiles(pixel), &[op]).expect("chain")))
}

fn grey(_: i32, _: i32) -> u32 {
    rgba(100, 100, 100, 255)
}

fn patterns() -> Vec<Laid> {
    let soft = |begins: f64, wide: f64| Shape { begins, wide, eased: true };
    let squares = Laid::of(SQUARES, [120.0, 102.5], [80.0, 48.0], [Shape::hard(20.0), Shape::hard(12.0)]);
    let lines = Laid::of(LINES, [-20.25, 60.0], [32.0, 25.5], [Shape::hard(2.0), Shape::hard(3.5)]);
    let disc = Laid::disc([70.0, 128.0], 75.25);
    vec![
        squares,
        Laid { shapes: [soft(14.5, 11.0), soft(0.0, 24.0)], ..squares },
        lines,
        Laid { turned: true, ..lines },
        Laid { shapes: [lines.shapes[0], soft(0.0, 7.0)], ..lines },
        disc,
        Laid { shapes: [soft(53.5, 41.5), Shape::hard(40.0)], ..disc },
        Laid { shapes: [Shape::hard(75.75), soft(50.0, 21.5)], turned: true, ..disc },
        // Ellipses: twice as wide as they are high, and near three times as
        // high as wide.
        Laid { apart: [0.5, 1.0], turned: true, ..disc },
        Laid { apart: [1.0, 0.35], shapes: [soft(20.0, 41.5), Shape::NONE], ..disc },
        // So soft that there is more of the hole in its middle than of it.
        Laid { shapes: [soft(-40.0, 120.0), Shape::hard(30.0)], ..disc },
    ]
}

/// By itself a pattern is its colour, as opaque as it takes the pixel.
#[test]
fn a_pattern_by_itself_is_as_opaque_as_it_takes_a_pixel() {
    for (which, laid) in patterns().into_iter().enumerate() {
        let mut parts = 0;
        for ((x, y), out) in through(grey, laid.op()) {
            let told = laid.taken(x, y) * 255.0;
            let alpha = f64::from(out >> 24);
            assert!((alpha - told).abs() < 1.01, "{which} at ({x}, {y}): {alpha} for {told}");
            assert!(out == 0 || out & 0x00ff_ffff == 0x00ff_ffff, "{which} at ({x}, {y}): {out:08x}");
            parts += u32::from(alpha > 0.0 && alpha < 255.0);
        }
        assert!(parts > 50, "{which}: {parts}");
    }
}

/// Over the picture it is laid by its blend, as much of it as is told, and
/// what is clear shows it too.
#[test]
fn a_pattern_over_a_picture_is_laid_by_its_blend() {
    let disc = Laid {
        blend: mode::NORMAL,
        colour: 0x0000_00c8,
        share: 32768,
        ..Laid::disc([70.0, 128.0], 75.0)
    };
    for ((x, y), out) in through(grey, disc.op()) {
        let told = 100.0 + 100.0 * disc.taken(x, y) * 32768.0 / 65535.0;
        assert_eq!(out >> 24, 255, "({x}, {y})");
        assert!((f64::from(out & 255) - told).abs() < 1.01, "({x}, {y}): {out:08x} for {told}");
    }
    let add = Laid { blend: mode::ADD, share: 65535, ..disc };
    for ((x, y), out) in through(grey, add.op()) {
        // As far toward the two together, all there is, as it is laid.
        let told = 100.0 + 155.0 * disc.taken(x, y);
        assert!((f64::from(out & 255) - told).abs() < 1.51, "({x}, {y}): {out:08x} for {told}");
        assert_eq!(out >> 8 & 255, 100, "({x}, {y})");
    }
    for ((x, y), out) in through(|_, _| 0, disc.op()) {
        let told = disc.taken(x, y) * 127.5;
        assert!((f64::from(out >> 24) - told).abs() < 1.01, "({x}, {y}): {out:08x} for {told}");
    }
}

/// A pixel of 201, 60 and 40, each a quarter more there than the one to its
/// left: clear, twice half-clear and whole.
fn by_quarters(x: i32, _: i32) -> u32 {
    let alpha = [0, 64, 128, 255][x.rem_euclid(4) as usize];
    if alpha == 0 { 0 } else { rgba(201, 60, 40, alpha) }
}

/// What a mode makes of two channels, 0…1, straight.
type Mode = fn(f64, f64) -> f64;

fn modes() -> [(u32, Mode); 5] {
    [
        (mode::MULTIPLY, |s, d| s * d),
        (mode::SCREEN, |s, d| s + d - s * d),
        (mode::ADD, |s, d| (s + d).min(1.0)),
        (mode::DIFFERENCE, |s, d| (s - d).abs()),
        (mode::OVERLAY, |s, d| if d < 0.5 { 2.0 * s * d } else { 1.0 - 2.0 * (1.0 - s) * (1.0 - d) }),
    ]
}

/// By any blend but Normal a pattern changes the picture's colour and none of
/// how clear it is, a half-clear pixel's as a whole one's: where the picture
/// is clear there is nothing of it. By Normal it covers what is clear too.
#[test]
fn by_a_blend_but_normal_a_pattern_lies_within_the_picture() {
    let disc = Laid { colour: 0x0033_4dcc, share: 39321, ..Laid::disc([70.0, 128.0], 75.0) };
    for (blend, of) in modes() {
        for ((x, y), out) in through(by_quarters, Laid { blend, ..disc }.op()) {
            let was = by_quarters(x, y);
            assert_eq!(out >> 24, was >> 24, "{blend} at ({x}, {y}): {out:08x}");
            if was == 0 {
                assert_eq!(out, 0, "{blend} at ({x}, {y})");
                continue;
            }
            let taken = disc.taken(x, y) * 0.6;
            for (made, (colour, was)) in channels(out).into_iter().zip([(204.0, 201.0), (77.0, 60.0), (51.0, 40.0)]) {
                let told = was * (1.0 - taken) + 255.0 * taken * of(colour / 255.0, was / 255.0);
                // A byte of a quarter clear one is four of its colour.
                assert!((made - told).abs() < 2.51, "{blend} at ({x}, {y}): {made} for {told}");
            }
        }
    }
    for ((x, y), out) in through(by_quarters, Laid { blend: mode::NORMAL, ..disc }.op()) {
        let there = f64::from(by_quarters(x, y) >> 24) / 255.0;
        let taken = disc.taken(x, y) * 0.6;
        let all = taken + there * (1.0 - taken);
        assert!((f64::from(out >> 24) - 255.0 * all).abs() < 1.01, "({x}, {y}): {out:08x}");
    }
}

/// Past the paper nothing is laid: a picture stays as it was, and by itself
/// a pattern leaves none.
#[test]
fn a_pattern_is_laid_on_its_paper_alone() {
    let paper = [-10, 20, 90, 200];
    let whole = Laid { paper, ..Laid::disc([0.0; 2], 2000.0) };
    let on = |x: i32, y: i32| (-10..90).contains(&x) && (20..200).contains(&y);
    for ((x, y), out) in through(grey, whole.op()) {
        assert_eq!(out, if on(x, y) { u32::MAX } else { 0 }, "({x}, {y})");
    }
    let over = Laid { blend: mode::NORMAL, ..whole };
    for ((x, y), out) in through(grey, over.op()) {
        assert_eq!(out, if on(x, y) { u32::MAX } else { grey(x, y) }, "({x}, {y})");
    }
}

#[test]
fn a_pattern_past_what_the_sums_hold_is_refused() {
    let whole = Laid::of(SQUARES, [0.0; 2], [32.0, 16.0], [Shape::hard(8.0), Shape::hard(4.0)]).words();
    assert!(pattern_words(whole).is_some());
    let far = 1 << 26;
    for (at, past) in [
        (0, 3),
        (1, 0),
        (1, 33),
        (2, 1 << 24),
        (3, 65536),
        (4, 256),
        (4, (-(1 << 16)) as u32),
        (6, 1 << 16),
        (7, 0),
        (8, far),
        (9, (-(1 << 26)) as u32),
        (10, 1023),
        (11, 1023),
        (12, far),
        (13, far),
        (14, 0),
        (14, (64 << 24) + 1),
        (15, 0),
        (16, 2),
        (17, 65536),
        (17 + 64, 65536),
        (17 + 65, 65536),
        (17 + 129, 65536),
    ] {
        let mut words = whole;
        words[at] = past;
        assert!(pattern_words(words).is_none(), "{at}: {past}");
    }
    // A disc lies no way apart from another: how much of a pixel one counts
    // is told there, some of it and no more than all.
    for (at, each, held) in [(10, 1, true), (11, 1 << 16, true), (10, 0, false), (11, 0, false), (10, (1 << 16) + 1, false)] {
        let mut disc = Laid::disc([0.0; 2], 9.0).words();
        disc[at] = each;
        assert_eq!(pattern_words(disc).is_some(), held, "{at}: {each}");
    }
}

const PLACES: [[f64; 2]; 4] = [[25.5, 25.5], [230.0, 26.0], [-60.0, 230.0], [230.0, 230.0]];
/// Colours whose mixtures a screen has.
const COLOURS: [[u32; 3]; 4] = [[230, 210, 60], [60, 190, 90], [190, 60, 180], [60, 90, 200]];

/// Where a colour of bytes lies in OKLab, 2^18 at one: Ottosson's matrices.
pub(super) fn lab_of(colour: [u32; 3]) -> [f64; 3] {
    let [red, green, blue] = colour.map(|byte| {
        let value = f64::from(byte) / 255.0;
        if value <= 0.04045 { value / 12.92 } else { ((value + 0.055) / 1.055).powf(2.4) }
    });
    let [long, middle, short] = [
        0.412_221_47 * red + 0.536_332_54 * green + 0.051_445_99 * blue,
        0.211_903_50 * red + 0.680_699_55 * green + 0.107_396_96 * blue,
        0.088_302_46 * red + 0.281_718_84 * green + 0.629_978_70 * blue,
    ]
    .map(f64::cbrt);
    [
        0.210_454_26 * long + 0.793_617_79 * middle - 0.004_072_05 * short,
        1.977_998_50 * long - 2.428_592_21 * middle + 0.450_593_71 * short,
        0.025_904_04 * long + 0.782_771_77 * middle - 0.808_675_77 * short,
    ]
}

/// The bytes of what lies there: the way back.
pub(super) fn bytes_of([light, red, yellow]: [f64; 3]) -> [f64; 3] {
    let [long, middle, short] = [
        light + 0.396_337_78 * red + 0.215_803_76 * yellow,
        light - 0.105_561_35 * red - 0.063_854_17 * yellow,
        light - 0.089_484_18 * red - 1.291_485_55 * yellow,
    ]
    .map(|cone| cone * cone * cone);
    [
        4.076_741_66 * long - 3.307_711_59 * middle + 0.230_969_93 * short,
        -1.268_438_00 * long + 2.609_757_40 * middle - 0.341_319_40 * short,
        -0.004_196_09 * long - 0.703_418_61 * middle + 1.707_614_70 * short,
    ]
    .map(|light| 255.0 * if light <= 0.003_130_8 { 12.92 * light } else { 1.055 * light.powf(1.0 / 2.4) - 0.055 })
}

/// Four colours whose Gaussians are `spread` pixels wide, thrown so far.
fn four(spread: f64, thrown: [u32; 2], laid: u32, by: u32) -> [u32; FOUR_NAMED] {
    let parts = |pixels: f64| (pixels * 16.0).round() as i32 as u32;
    let mut words: Vec<u32> = PLACES.concat().into_iter().map(parts).collect();
    let goes = 2f64.powi(48) / (512.0 * std::f64::consts::LN_2 * spread * spread);
    words.extend([goes.round() as u32, thrown[0], thrown[1], laid, by]);
    words.extend(oklab_table());
    words.extend(COLOURS.map(lab_of).concat().into_iter().map(|at| (at * f64::from(1 << 18)).round() as i32 as u32));
    words.try_into().expect("its words")
}

fn coloured(words: [u32; FOUR_NAMED]) -> Op<'static> {
    Op::Colour(Colour::Four(four_words(words).expect("four colours")))
}

/// What the four make of a pixel, by the head's own words.
fn shown(spread: f64, x: i32, y: i32) -> [f64; 3] {
    let far = PLACES.map(|[across, down]| {
        let (right, under) = (f64::from(x) + 0.5 - across, f64::from(y) + 0.5 - down);
        right * right + under * under
    });
    let nearest = far.into_iter().fold(f64::MAX, f64::min);
    let goes = far.map(|far| ((nearest - far) / (2.0 * spread * spread)).exp());
    let all: f64 = goes.iter().sum();
    let labs = COLOURS.map(lab_of);
    bytes_of([0, 1, 2].map(|at| goes.iter().zip(labs).map(|(go, lab)| go * lab[at]).sum::<f64>() / all))
}

fn channels(pixel: u32) -> [f64; 3] {
    [0, 8, 16].map(|shift| f64::from(pixel >> shift & 255))
}

/// A half-clear pixel, and a clear one every other line.
fn lines(_: i32, y: i32) -> u32 {
    if y & 1 == 0 { rgba(10, 20, 30, 128) } else { 0 }
}

/// Four colours go in by how near their places lie, each pixel as opaque as
/// it was, by themselves or over it; what is clear stays clear.
#[test]
fn four_colours_go_in_by_how_near_they_lie() {
    for spread in [15.0, 100.0, 9000.0] {
        for by in [ALONE, mode::NORMAL] {
            for ((x, y), out) in through(lines, coloured(four(spread, [0; 2], 65535, by))) {
                if y & 1 == 1 {
                    assert_eq!(out, 0, "({x}, {y})");
                    continue;
                }
                assert_eq!(out >> 24, 128, "({x}, {y})");
                for (made, told) in channels(out).into_iter().zip(shown(spread, x, y)) {
                    assert!((made - told).abs() < 1.51, "{spread} at ({x}, {y}): {made} for {told}");
                }
            }
        }
    }
}

/// One whose place lies so much farther that the sums hold no such number
/// goes in by nothing: at a place's own pixel, of no blend, 4096 pixels and a
/// sixteenth from the others'.
#[test]
fn a_colour_too_far_to_count_goes_in_by_nothing() {
    let mut words = four(1.0, [0; 2], 65535, ALONE);
    let far = 8 + 65537;
    words[..8].copy_from_slice(&[8, 8, far, 8, 8, far, far, far]);
    words[8] = u32::MAX;
    let out = through(lines, coloured(words)).into_iter().find(|&(at, _)| at == (0, 0)).expect("a pixel").1;
    for (made, told) in channels(out).into_iter().zip(COLOURS[0]) {
        assert!((made - f64::from(told)).abs() < 1.01, "{out:08x}");
    }
}

/// Half of them is half of them over the colour that was there — or, by
/// themselves, half as opaque.
#[test]
fn as_much_of_four_colours_is_laid_as_is_told() {
    for ((x, y), out) in through(grey, coloured(four(100.0, [0; 2], 32768, mode::NORMAL))) {
        assert_eq!(out >> 24, 255);
        for (made, told) in channels(out).into_iter().zip(shown(100.0, x, y)) {
            let told = f64::midpoint(100.0, told);
            assert!((made - told).abs() < 1.01, "({x}, {y}): {made} for {told}");
        }
    }
    for ((x, y), out) in through(grey, coloured(four(100.0, [0; 2], 32768, ALONE))) {
        assert_eq!(out >> 24, 128, "({x}, {y})");
    }
    // Over a half-clear pixel as much of it as over a whole one, and it is as
    // clear after as before.
    for (blend, of) in modes().into_iter().chain([(mode::NORMAL, (|s, _| s) as Mode)]) {
        for ((x, y), out) in through(by_quarters, coloured(four(100.0, [0; 2], 39321, blend))) {
            assert_eq!(out >> 24, by_quarters(x, y) >> 24, "{blend} at ({x}, {y}): {out:08x}");
            if out == 0 {
                continue;
            }
            for ((made, colour), was) in channels(out).into_iter().zip(shown(100.0, x, y)).zip([201.0, 60.0, 40.0]) {
                let told = 0.4 * was + 153.0 * of(colour / 255.0, was / 255.0);
                assert!((made - told).abs() < 2.51, "{blend} at ({x}, {y}): {made} for {told}");
            }
        }
    }
}

/// A jitter throws each channel by itself, half as far down as it is wide and
/// half up, and no farther — each pixel by itself too.
#[test]
fn a_jitter_throws_each_channel_by_itself() {
    let wide = 20 * 257;
    let mut thrown = [[0_u32; 2]; 3];
    let mut apart = [0; 3];
    let mut before = std::collections::HashMap::new();
    let mut beside = [0; 2];
    for ((x, y), out) in through(grey, coloured(four(100.0, [0, wide], 65535, ALONE))) {
        let off: Vec<f64> = channels(out).into_iter().zip(shown(100.0, x, y)).map(|(made, told)| made - told).collect();
        for (channel, off) in off.iter().enumerate() {
            assert!(off.abs() < 11.01, "({x}, {y}): {off}");
            thrown[channel][0] += u32::from(*off < -7.0);
            thrown[channel][1] += u32::from(*off > 7.0);
        }
        for (channel, apart) in apart.iter_mut().enumerate() {
            *apart += u32::from((off[channel] - off[(channel + 1) % 3]).abs() > 5.0);
        }
        for (way, near) in [(x - 1, y), (x, y - 1)].iter().enumerate() {
            let near = before.get(near).copied().unwrap_or(off[0]);
            beside[way] += u32::from((off[0] - near).abs() > 5.0);
        }
        before.insert((x, y), off[0]);
    }
    for [down, up] in thrown {
        assert!(down > 3000 && up > 3000, "{thrown:?}");
    }
    assert!(apart.iter().chain(&beside).all(|&many| many > 10_000), "{apart:?} {beside:?}");
}

/// Its two throws are two numbers, so the two together are thrown farther
/// the less often: a quarter of them past half as far as both go.
#[test]
fn two_throws_of_a_channel_are_two_numbers() {
    let wide = 10 * 257;
    let (mut far, mut all) = (0, 0);
    for ((x, y), out) in through(grey, coloured(four(100.0, [wide; 2], 65535, ALONE))) {
        for (made, told) in channels(out).into_iter().zip(shown(100.0, x, y)) {
            // One held at black or white is thrown no farther.
            if (12.0..243.0).contains(&told) {
                assert!((made - told).abs() < 11.01, "({x}, {y}): {made} for {told}");
                far += u32::from((made - told).abs() > 5.0);
                all += 1;
            }
        }
    }
    let share = f64::from(far) / f64::from(all);
    assert!(all > 50_000 && (0.2..0.3).contains(&share), "{share} of {all}");
}

#[test]
fn four_colours_past_what_the_sums_hold_are_refused() {
    let whole = four(100.0, [0; 2], 65535, ALONE);
    assert!(four_words(whole).is_some());
    for (at, past) in [
        (0, 1 << 20),
        (7, (-(1 << 20)) as u32),
        (9, 65536),
        (10, 65536),
        (11, 65536),
        (12, 0),
        (12, 33),
        (13 + 256, (1 << 24) + 1),
        (13 + 257 + 5, 0),
        (13 + 514, (1 << 18) + 1),
        (13 + 525, (-(1 << 18) - 1) as u32),
    ] {
        let mut words = whole;
        words[at] = past;
        assert!(four_words(words).is_none(), "{at}: {past}");
    }
}
