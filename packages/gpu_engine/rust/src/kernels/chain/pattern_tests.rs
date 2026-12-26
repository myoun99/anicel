//! A pattern of one colour laid over a picture — fx Checkerboard, Grid and
//! Circle — and four colours of four places — fx 4-Color Gradient — on a
//! real GPU, by what the heads of pattern.wgsl and four_colours.wgsl say.

use super::tests::{chained, held, pixels, tiles};
use super::{Colour, Op};
use crate::kernels::blend::mode;
use crate::kernels::effects::tests::rgba;
use crate::kernels::effects::{FOUR_WORDS, PATTERN_WORDS, four_words, pattern_words};

const SQUARES: u32 = 0;
const LINES: u32 = 1;
const DISC: u32 = 2;
/// Laid by itself, the picture gone.
const ALONE: u32 = 32;

const TURNED: u32 = 1;
const SOFT_ACROSS: u32 = 2;
const SOFT_DOWN: u32 = 4;

/// All the pixels the tiles hold.
const ALL: [i32; 4] = [-128, 0, 256, 256];

/// A pattern as the app names it, in pixels.
#[derive(Clone, Copy)]
struct Laid {
    what: u32,
    blend: u32,
    colour: u32,
    share: u32,
    paper: [i32; 4],
    place: [f64; 2],
    sizes: [f64; 2],
    begins: [f64; 2],
    wide: [f64; 2],
    how: u32,
}

impl Laid {
    /// White by itself, hard at its edges.
    fn of(what: u32, place: [f64; 2], sizes: [f64; 2], begins: [f64; 2]) -> Self {
        Self {
            what,
            blend: ALONE,
            colour: 0x00ff_ffff,
            share: 65535,
            paper: ALL,
            place,
            sizes,
            begins,
            wide: [1.0; 2],
            how: 0,
        }
    }

    fn words(&self) -> [u32; PATTERN_WORDS] {
        let mut words = vec![self.what, self.blend, self.colour, self.share];
        words.extend(self.paper.map(|side| side as u32));
        let parts = |pixels: f64| (pixels * 1024.0).round() as i32 as u32;
        words.extend([self.place, self.sizes, self.begins].concat().into_iter().map(parts));
        words.extend(self.wide.map(|wide| (f64::from(1 << 24) / wide).round() as u32));
        words.push(self.how);
        words.try_into().expect("seventeen words")
    }

    fn op(&self) -> Op<'static> {
        Op::Colour(Colour::Pattern(pattern_words(self.words()).expect("a pattern")))
    }

    /// How much of a pixel it takes, 0…1, by its head's own words.
    fn taken(&self, x: i32, y: i32) -> f64 {
        let way = [f64::from(x) - self.place[0], f64::from(y) - self.place[1]];
        let taken = if self.what == DISC {
            let out = (way[0] + 0.5).hypot(way[1] + 0.5);
            let part = |at: usize| edge(self.sizes[at] - out, self.wide[at], true);
            part(0) * (1.0 - part(1))
        } else {
            let soft = [SOFT_ACROSS, SOFT_DOWN].map(|bit| self.how & bit != 0);
            let [across, down] = [0, 1].map(|axis| self.along(way[axis], axis, soft[axis]));
            if self.what == SQUARES {
                across.min(down).max(1.0 - across.max(down))
            } else if soft == [false, false] {
                (across + down).min(1.0)
            } else {
                1.0 - (1.0 - across) * (1.0 - down)
            }
        };
        if self.how & TURNED != 0 { 1.0 - taken } else { taken }
    }

    fn along(&self, way: f64, axis: usize, soft: bool) -> f64 {
        let size = self.sizes[axis];
        let nearest = (way / size + 0.5).floor();
        let past = way - nearest * size;
        if self.what == LINES {
            return edge(self.begins[axis] - past.abs(), self.wide[axis], soft);
        }
        let there = edge(self.begins[axis] + past, self.wide[axis], soft);
        if nearest.rem_euclid(2.0) == 0.0 { there } else { 1.0 - there }
    }
}

/// How much is there `far` past where an edge `wide` pixels wide begins.
fn edge(far: f64, wide: f64, eased: bool) -> f64 {
    let part = (far / wide).clamp(0.0, 1.0);
    if eased { part * part * (3.0 - 2.0 * part) } else { part }
}

/// Every pixel of `pixel` through `op`.
fn through(pixel: fn(i32, i32) -> u32, op: Op<'static>) -> impl Iterator<Item = ((i32, i32), u32)> {
    pixels().zip(held(&chained(tiles(pixel), &[op]).expect("chain")))
}

fn grey(_: i32, _: i32) -> u32 {
    rgba(100, 100, 100, 255)
}

fn patterns() -> Vec<Laid> {
    let squares = Laid::of(SQUARES, [100.0, 90.5], [40.0, 24.0], [0.5, 0.5]);
    let lines = Laid::of(LINES, [-20.25, 60.0], [32.0, 25.5], [2.5, 4.0]);
    let disc = Laid::of(DISC, [70.0, 128.0], [75.0, -1.0], [0.0; 2]);
    vec![
        squares,
        Laid { begins: [5.5, 3.5], wide: [11.0, 7.0], how: SOFT_ACROSS | SOFT_DOWN, ..squares },
        Laid { begins: [5.5, 0.5], wide: [11.0, 1.0], how: SOFT_ACROSS, ..squares },
        lines,
        Laid { how: TURNED, ..lines },
        Laid { wide: [1.0, 7.0], how: SOFT_DOWN, ..lines },
        Laid { wide: [1.5, 1.5], ..disc },
        Laid { sizes: [95.0, 40.0], wide: [41.5, 1.5], ..disc },
        Laid { sizes: [75.75, 60.0], wide: [1.5, 21.5], how: TURNED, ..disc },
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
        ..Laid::of(DISC, [70.0, 128.0], [75.0, -1.0], [0.0; 2])
    };
    for ((x, y), out) in through(grey, disc.op()) {
        let told = 100.0 + 100.0 * disc.taken(x, y) * 32768.0 / 65535.0;
        assert_eq!(out >> 24, 255, "({x}, {y})");
        assert!((f64::from(out & 255) - told).abs() < 1.01, "({x}, {y}): {out:08x} for {told}");
    }
    let add = Laid { blend: mode::ADD, share: 65535, ..disc };
    for ((x, y), out) in through(grey, add.op()) {
        // As much of it as is laid is added, up to all there is.
        let told = (100.0 + 200.0 * disc.taken(x, y)).min(255.0);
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

/// What a mode makes of two channels, 0…1, straight — or, some of them, of
/// what there is of each (`true`).
type Mode = (fn(f64, f64) -> f64, bool);

fn modes() -> [(u32, Mode); 4] {
    [
        (mode::MULTIPLY, (|s, d| s * d, false)),
        (mode::SCREEN, (|s, d| s + d - s * d, false)),
        (mode::ADD, (|s, d| s + d, true)),
        (mode::DIFFERENCE, (|s, d| (s - d).abs(), true)),
    ]
}

/// `colour`, `share` of it, laid over `was` that is as opaque as `alpha`, by
/// a mode: what each channel is, and how opaque it all is.
fn laid_over((of, there): Mode, (colour, share): (f64, f64), (was, alpha): (f64, f64)) -> (f64, f64) {
    let out = share + alpha * (1.0 - share);
    let made = if there {
        of(colour * share, was * alpha)
    } else {
        share * (1.0 - alpha) * colour + alpha * (share * of(colour, was) + (1.0 - share) * was)
    };
    ((made / out).min(1.0), out)
}

/// By any blend but Normal a pattern changes the picture's colour and none of
/// how clear it is: where that is clear there is nothing of it. After
/// Effects' own (🔬2026-12-26, card
/// a-pattern-laid-by-a-blend-stays-within-the-drawing).
#[test]
fn by_a_blend_a_pattern_lies_within_the_picture() {
    let disc = Laid { colour: 0x0033_4dcc, share: 39321, ..Laid::of(DISC, [70.0, 128.0], [75.0, -1.0], [0.0; 2]) };
    for (blend, of) in modes() {
        for ((x, y), out) in through(by_quarters, Laid { blend, ..disc }.op()) {
            let was = by_quarters(x, y);
            assert_eq!(out >> 24, was >> 24, "{blend} at ({x}, {y}): {out:08x}");
            let (taken, alpha) = (disc.taken(x, y) * 0.6, f64::from(was >> 24) / 255.0);
            if alpha == 0.0 {
                continue;
            }
            for (made, (colour, was)) in channels(out).into_iter().zip([(204.0, 201.0), (77.0, 60.0), (51.0, 40.0)]) {
                let (told, _) = laid_over(of, (colour / 255.0, taken), (was / 255.0, alpha));
                assert!((made - told * 255.0).abs() < 1.51, "{blend} at ({x}, {y}): {made} for {}", told * 255.0);
            }
        }
    }
}

/// Past the paper nothing is laid: a picture stays as it was, and by itself
/// a pattern leaves none.
#[test]
fn a_pattern_is_laid_on_its_paper_alone() {
    let paper = [-10, 20, 90, 200];
    let whole = Laid { paper, ..Laid::of(DISC, [0.0; 2], [2000.0, -1.0], [0.0; 2]) };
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
    let whole = Laid::of(SQUARES, [0.0; 2], [16.0, 8.0], [0.5; 2]).words();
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
        (14, (1 << 24) + 1),
        (15, 0),
        (16, 8),
    ] {
        let mut words = whole;
        words[at] = past;
        assert!(pattern_words(words).is_none(), "{at}: {past}");
    }
    // A disc of no hole, and one that is none.
    let mut disc = Laid::of(DISC, [0.0; 2], [0.0, -1.0], [0.0; 2]).words();
    assert!(pattern_words(disc).is_some());
    disc[11] = far;
    assert!(pattern_words(disc).is_none());
}

const PLACES: [[f64; 2]; 4] = [[25.5, 25.5], [230.0, 26.0], [-60.0, 230.0], [230.0, 230.0]];
const COLOURS: [[u32; 3]; 4] = [[255, 255, 0], [0, 255, 0], [255, 0, 255], [0, 30, 255]];

fn four(blend: f64, wide: u32, laid: u32, by: u32) -> [u32; FOUR_WORDS] {
    let parts = |pixels: f64| (pixels * 16.0).round() as i32 as u32;
    let mut words: Vec<u32> = PLACES.concat().into_iter().map(parts).collect();
    words.extend(COLOURS.map(|[red, green, blue]| red | green << 8 | blue << 16));
    words.extend([parts(blend), wide, laid, by]);
    words.try_into().expect("sixteen words")
}

fn coloured(words: [u32; FOUR_WORDS]) -> Op<'static> {
    Op::Colour(Colour::Four(four_words(words).expect("four colours")))
}

/// What the four make of a pixel, by the head's own words.
fn shown(blend: f64, x: i32, y: i32) -> [f64; 3] {
    let goes = PLACES.map(|[across, down]| {
        let (right, under) = (f64::from(x) - across, f64::from(y) - down);
        1.0 / (right * right + under * under + blend * blend)
    });
    let all: f64 = goes.iter().sum();
    [0, 1, 2].map(|channel| {
        goes.iter().zip(COLOURS).map(|(go, colour)| go * f64::from(colour[channel])).sum::<f64>() / all
    })
}

fn channels(pixel: u32) -> [f64; 3] {
    [0, 8, 16].map(|shift| f64::from(pixel >> shift & 255))
}

/// A half-clear pixel, and a clear one every other line.
fn lines(_: i32, y: i32) -> u32 {
    if y & 1 == 0 { rgba(10, 20, 30, 128) } else { 0 }
}

/// Four colours go in by how near their places lie, each pixel as opaque as
/// it was by themselves, and as much more over it; what is clear stays clear.
#[test]
fn four_colours_go_in_by_how_near_they_lie() {
    for blend in [5.0, 100.0, 9000.0] {
        for by in [ALONE, mode::NORMAL] {
            for ((x, y), out) in through(lines, coloured(four(blend, 0, 65535, by))) {
                if y & 1 == 1 {
                    assert_eq!(out, 0, "({x}, {y})");
                    continue;
                }
                assert_eq!(out >> 24, if by == ALONE { 128 } else { 192 }, "({x}, {y})");
                for ((made, told), was) in channels(out).into_iter().zip(shown(blend, x, y)).zip([10.0, 20.0, 30.0]) {
                    let told = if by == ALONE { told } else { (128.0 * told + 63.75 * was) / 191.75 };
                    assert!((made - told).abs() < 1.51, "{blend} at ({x}, {y}): {made} for {told}");
                }
            }
        }
    }
}

/// Half of them is half of them over the colour that was there — or, by
/// themselves, half as opaque.
#[test]
fn as_much_of_four_colours_is_laid_as_is_told() {
    for ((x, y), out) in through(grey, coloured(four(100.0, 0, 32768, mode::NORMAL))) {
        assert_eq!(out >> 24, 255);
        for (made, told) in channels(out).into_iter().zip(shown(100.0, x, y)) {
            let told = f64::midpoint(100.0, told);
            assert!((made - told).abs() < 1.01, "({x}, {y}): {made} for {told}");
        }
    }
    for ((x, y), out) in through(grey, coloured(four(100.0, 0, 32768, ALONE))) {
        assert_eq!(out >> 24, 128, "({x}, {y})");
    }
    // Over a half-clear pixel as much of it as that is there, and it is that
    // much less clear after: After Effects' own (🔬2026-12-26).
    for (blend, of) in modes() {
        for ((x, y), out) in through(by_quarters, coloured(four(100.0, 0, 39321, blend))) {
            let alpha = f64::from(by_quarters(x, y) >> 24) / 255.0;
            if alpha == 0.0 {
                assert_eq!(out, 0, "({x}, {y})");
                continue;
            }
            for ((made, colour), was) in channels(out).into_iter().zip(shown(100.0, x, y)).zip([201.0, 60.0, 40.0]) {
                let (told, thick) = laid_over(of, (colour / 255.0, 0.6 * alpha), (was / 255.0, alpha));
                assert!((f64::from(out >> 24) - thick * 255.0).abs() < 0.51, "{blend} at ({x}, {y}): {out:08x}");
                assert!((made - told * 255.0).abs() < 1.51, "{blend} at ({x}, {y}): {made} for {}", told * 255.0);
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
    for ((x, y), out) in through(grey, coloured(four(100.0, wide, 65535, ALONE))) {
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

#[test]
fn four_colours_past_what_the_sums_hold_are_refused() {
    let whole = four(100.0, 0, 65535, ALONE);
    assert!(four_words(whole).is_some());
    for (at, past) in [
        (0, 1 << 20),
        (7, (-(1 << 20)) as u32),
        (8, 1 << 24),
        (12, 0),
        (12, 1 << 20),
        (13, 65536),
        (14, 65536),
        (15, 0),
        (15, 33),
    ] {
        let mut words = whole;
        words[at] = past;
        assert!(four_words(words).is_none(), "{at}: {past}");
    }
}
