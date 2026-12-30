//! A halftone over a picture — fx Halftone —, on a real GPU, by what the head
//! of screened.wgsl says, worked out here in reals — and, whatever it says, by
//! how much ink lies on a grey and where a dot's edge is.

use super::clouds_tests::{table_of, through, white};
use super::tests::{chained, held, tiles};
use super::{Colour, Op};
use crate::kernels::effects::tests::rgba;
use crate::kernels::effects::{LATTICE_WORDS, SCREENED_HEIGHTS, SCREENED_NAMED, SCREENED_WORDS, screened_words};
use crate::kernels::shared::sixteen_bit;
use crate::testing::assert_pinned;

const DOTS: u32 = 0;
const DIAMONDS: u32 = 1;
const LINES: u32 = 2;
const ONE: u32 = 0;
const OWN: u32 = 1;
const EACH: u32 = 2;

/// A screen as the app names it, in plain numbers.
#[derive(Clone, Copy)]
struct Screen {
    shape: u32,
    inks: u32,
    ink: u32,
    ground: u32,
    share: f64,
    /// In pixels.
    size: f64,
    degrees: [f64; 3],
}

impl Screen {
    /// Black by itself.
    fn of(shape: u32, size: f64) -> Self {
        Self { shape, inks: ONE, ink: 0, ground: 0x00ff_ffff, share: 0.0, size, degrees: [28.0, 88.0, 13.0] }
    }

    /// The cells a pixel across, a pixel down and the first one lie at, by the
    /// screen `which`.
    fn cells(&self, which: usize) -> [f64; 6] {
        let (sine, cosine) = self.degrees[which].to_radians().sin_cos();
        [cosine / self.size, sine / self.size, 0.313, -sine / self.size, cosine / self.size, -4.281]
    }

    fn words(&self) -> [u32; SCREENED_NAMED] {
        let mut words = vec![self.shape, self.inks, self.ink, self.ground];
        words.extend([sixteen_bit(self.share), (self.size * 16.0).round() as u32]);
        assert_eq!(words.len(), SCREENED_WORDS);
        let told = |height: &f64| (height * 65536.0).round() as i32 as u32;
        match self.shape {
            DOTS => words.extend(settled(self.size).iter().map(told)),
            _ => words.extend([0; SCREENED_HEIGHTS]),
        }
        for which in 0..3 {
            words.extend(&table_of(&(self.cells(which), 0.0, 0.0))[..LATTICE_WORDS]);
        }
        words.try_into().expect("the screen's words")
    }

    fn op(&self) -> Op<'static> {
        Op::Colour(Colour::Screened(screened_words(self.words()).expect("a screen")))
    }

    /// How far a place lies from the middle of its cell, of one, by the screen
    /// `which`.
    fn off(&self, which: usize, [x, y]: [f64; 2]) -> [f64; 2] {
        let [a, b, c, d, e, f] = self.cells(which);
        [a * x + b * y + c, d * x + e * y + f].map(|at| (at - at.floor() - 0.5).abs())
    }

    /// Whether `ink` of a cell covers a place.
    fn covers(&self, which: usize, at: [f64; 2], ink: f64) -> bool {
        let off = self.off(which, at);
        match self.shape {
            LINES => off[1] < ink / 2.0,
            DIAMONDS => off[0] + off[1] < across(ink),
            _ => high(off) > stands_over(dots(), ink),
        }
    }

    /// How much of the pixel at (`x`, `y`) `ink` covers, 0 … 1, by the screen
    /// `which`, as the kernel's head has it.
    fn taken(&self, which: usize, (x, y): (i32, i32), ink: f64) -> f64 {
        let off = self.off(which, [f64::from(x), f64::from(y)]);
        // Half as wide as `half`, its middle `far` off, both of a cell.
        let line = |half: f64, far: f64| {
            let [half, far] = [half * self.size, far * self.size];
            (half.min(far + 0.5) - (-half).max(far - 0.5)).max(0.0)
        };
        match self.shape {
            LINES => (line(ink / 2.0, off[1]) + line(ink / 2.0, 1.0 - off[1])).min(1.0),
            // Two lines across each other, and those of the cells beside it.
            DIAMONDS if ink > 0.5 => 1.0 - diamonds(line, off.map(|off| 0.5 - off), 1.0 - ink),
            DIAMONDS => diamonds(line, off, ink),
            _ => covered(high(off), falls(off, self.size), stands_over(&settled(self.size), ink), self.size),
        }
    }
}

/// How far from the middle of its cell a diamond of `ink` goes.
fn across(ink: f64) -> f64 {
    if ink > 0.5 { 1.0 - ((1.0 - ink) / 2.0).sqrt() } else { (ink / 2.0).sqrt() }
}

fn diamonds(line: impl Fn(f64, f64) -> f64, [x, y]: [f64; 2], ink: f64) -> f64 {
    let root = 0.5f64.sqrt();
    let one = |[x, y]: [f64; 2]| {
        line(across(ink) * root, (x + y) * root) * line(across(ink) * root, (x - y).abs() * root)
    };
    [[x, y], [1.0 - x, y], [x, 1.0 - y]].map(one).iter().sum::<f64>().min(1.0)
}

/// How high a round dot stands at a place so far from the middle of its cell,
/// two there and none where four cells meet.
fn high(off: [f64; 2]) -> f64 {
    off.map(|off| if off <= 0.25 { 1.0 - 8.0 * off * off } else { 8.0 * (0.5 - off).powi(2) }).iter().sum()
}

/// How steeply it falls there, no less than half a pixel from its top.
fn falls(off: [f64; 2], size: f64) -> f64 {
    let [x, y] = off.map(|off| 16.0 * off.min(0.5 - off));
    x.hypot(y).max(8.0 / size)
}

/// How much of a pixel is over a height, by how far its middle is from there.
fn covered(high: f64, falls: f64, over: f64, size: f64) -> f64 {
    (0.5 + (high - over) / falls * size).clamp(0.0, 1.0)
}

type Heights = [f64; SCREENED_HEIGHTS];

/// The height that so many 256ths of a cell stand over: of places all over one,
/// the one that so many are higher than.
fn dots() -> &'static Heights {
    static FOUND: std::sync::OnceLock<Heights> = std::sync::OnceLock::new();
    FOUND.get_or_init(|| {
        const SIDE: usize = 1024;
        let place = |at: usize| (at as f64 + 0.5) / (2 * SIDE) as f64;
        let mut all: Vec<f64> = (0..SIDE * SIDE).map(|at| high([place(at % SIDE), place(at / SIDE)])).collect();
        all.sort_by(|one, other| other.total_cmp(one));
        std::array::from_fn(|share| match share {
            0 => 2.0,
            256 => 0.0,
            share => all[share * SIDE * SIDE / 256],
        })
    })
}

/// The height that so many 256ths of the pixels over cells of `size` are
/// covered by, in the mean of all the places one may lie at.
fn settled(size: f64) -> Heights {
    static FOUND: std::sync::Mutex<Vec<(u64, Heights)>> = std::sync::Mutex::new(Vec::new());
    let mut found = FOUND.lock().expect("no test died holding it");
    if let Some((_, heights)) = found.iter().find(|(of, _)| *of == size.to_bits()) {
        return *heights;
    }
    const SIDE: usize = 160;
    let place = |at: usize| (at as f64 + 0.5) / (2 * SIDE) as f64;
    let all: Vec<_> = (0..SIDE * SIDE)
        .map(|at| [place(at % SIDE), place(at / SIDE)])
        .map(|off| (high(off), falls(off, size)))
        .collect();
    let most = 2.0 + 4.0 / (size * size);
    let over = |share: usize| {
        let [mut low, mut above] = [1.0, most];
        for _ in 0..20 {
            let middle = (low + above) / 2.0;
            let mean = all.iter().map(|&(high, falls)| covered(high, falls, middle, size)).sum::<f64>() / all.len() as f64;
            if mean > share as f64 / 256.0 { low = middle } else { above = middle }
        }
        (low + above) / 2.0
    };
    let lesser: Vec<f64> = (0..=128).map(|share| if share == 0 { most } else { over(share) }).collect();
    let heights = std::array::from_fn(|share| if share <= 128 { lesser[share] } else { 2.0 - lesser[256 - share] });
    found.push((size.to_bits(), heights));
    heights
}

/// That of `ink`, 0 … 1.
fn stands_over(heights: &Heights, ink: f64) -> f64 {
    let at = ink * 256.0;
    let below = (at as usize).min(255);
    heights[below] + (heights[below + 1] - heights[below]) * (at - below as f64)
}

fn greys(x: i32, _: i32) -> u32 {
    let grey = (x + 128).clamp(0, 255) as u32;
    rgba(grey, grey, grey, 255)
}

/// Every shape and size over every grey: as opaque as it covers a pixel.
#[test]
fn a_screen_covers_what_its_head_says() {
    for shape in [DOTS, DIAMONDS, LINES] {
        for size in [2.0, 5.5, 12.0, 75.0, 500.0] {
            let screen = Screen::of(shape, size);
            // What a 65536th of a cell is, and a 256th of a height's step.
            let close = 1.1 + size * 0.02;
            for ((x, y), out) in through(greys, screen.op()) {
                let says = 255.0 * screen.taken(0, (x, y), 1.0 - f64::from(greys(x, y) & 255) / 255.0);
                let alpha = f64::from(out >> 24);
                assert!((alpha - says).abs() < close, "{shape} of {size} at {x},{y}: {alpha} for {says}");
                assert_eq!(out & 0x00ff_ffff, 0, "{shape} of {size} at {x},{y}");
            }
        }
    }
}

/// As much ink lies on a grey as it is dark, by any screen that is not too
/// coarse for the picture.
#[test]
fn as_much_ink_lies_on_a_grey_as_it_is_dark() {
    const GREYS: [fn(i32, i32) -> u32; 6] = [
        |_, _| rgba(2, 2, 2, 255),
        |_, _| rgba(40, 40, 40, 255),
        |_, _| rgba(120, 120, 120, 255),
        |_, _| rgba(130, 130, 130, 255),
        |_, _| rgba(200, 200, 200, 255),
        |_, _| rgba(252, 252, 252, 255),
    ];
    for shape in [DOTS, DIAMONDS, LINES] {
        for size in [2.0, 4.3, 11.0, 17.6] {
            for grey in GREYS {
                let (mut lies, mut all) = (0.0, 0.0);
                for (_, out) in through(grey, Screen::of(shape, size).op()) {
                    lies += f64::from(out >> 24) / 255.0;
                    all += 1.0;
                }
                let says = 1.0 - f64::from(grey(0, 0) & 255) / 255.0;
                assert!((lies / all - says).abs() < 0.012, "{shape} of {size}: {} for {says}", lies / all);
            }
        }
    }
}

/// A pixel an edge goes through is covered as far as that: counted at many
/// places of it.
#[test]
fn a_pixel_on_an_edge_is_covered_as_far_as_that_goes() {
    let grey = |_, _| rgba(170, 170, 170, 255);
    let ink = 1.0 - 170.0 / 255.0;
    for shape in [DOTS, DIAMONDS, LINES] {
        let screen = Screen::of(shape, 40.0);
        let mut edges = 0;
        for ((x, y), out) in through(grey, screen.op()) {
            if x.rem_euclid(3) != 0 || y % 3 != 0 {
                continue;
            }
            let place = |at: i32, part: i32| f64::from(at) + (f64::from(part) + 0.5) / 12.0 - 0.5;
            let covered = (0..144).filter(|at| screen.covers(0, [place(x, at % 12), place(y, at / 12)], ink)).count();
            let (covered, alpha) = (covered as f64 / 144.0, f64::from(out >> 24) / 255.0);
            assert!((alpha - covered).abs() < 0.09, "{shape} at {x},{y}: {alpha} for {covered}");
            edges += usize::from(covered > 0.0 && covered < 1.0);
        }
        assert!(edges > 200, "{shape}: {edges}");
    }
}

/// White has none and black is all of it, however large a cell is.
#[test]
fn white_and_black_are_let_be() {
    for shape in [DOTS, DIAMONDS, LINES] {
        for size in [2.0, 5.5, 12.3, 499.0] {
            let of = |grey: fn(i32, i32) -> u32| through(grey, Screen::of(shape, size).op()).map(|(_, out)| out >> 24);
            assert!(of(white).all(|alpha| alpha == 0), "{shape} of {size} over white");
            assert!(of(|_, _| rgba(0, 0, 0, 255)).all(|alpha| alpha == 255), "{shape} of {size} over black");
        }
    }
}

/// Between the dots lies the ground, as much of it as is told, and what is
/// clear is no more there than it was: one ink, the picture's colours, and an
/// ink a channel.
#[test]
fn a_screen_is_inked_as_it_is_told() {
    let picture = |x: i32, y: i32| {
        let colour = [[210, 90, 30], [40, 160, 220], [128, 128, 128], [255, 255, 0]][(y / 64) as usize];
        if x < -60 { 0 } else { rgba(colour[0], colour[1], colour[2], if x < 60 { 255 } else { 102 }) }
    };
    for shape in [DOTS, LINES] {
        for inks in [ONE, OWN, EACH] {
            for share in [0.0, 0.4, 1.0] {
                let screen = Screen { inks, ink: 0x0020_40c0, ground: 0x00f0_c8a0, share, ..Screen::of(shape, 9.0) };
                for ((x, y), out) in through(picture, screen.op()) {
                    let [red, green, blue, there] = picture(x, y).to_le_bytes().map(|side| f64::from(side) / 255.0);
                    let was = [red, green, blue];
                    let light = 0.2126 * red + 0.7152 * green + 0.0722 * blue;
                    let dark = |which: usize| if inks == EACH { 1.0 - was[which] } else { 1.0 - light };
                    let taken = [0, 1, 2].map(|which| screen.taken(if inks == EACH { which } else { 0 }, (x, y), dark(which)));
                    let any = taken.into_iter().fold(0.0, f64::max);
                    let unpacked = |colour: u32| colour.to_le_bytes().map(|side| f64::from(side) / 255.0);
                    let ground = (1.0 - any) * share;
                    let says = [0, 1, 2].map(|which| {
                        let inked = match inks {
                            ONE => unpacked(screen.ink)[which] * any,
                            OWN => was[which] * any,
                            _ => any - taken[which],
                        };
                        inked + unpacked(screen.ground)[which] * ground
                    });
                    let alpha = (any + ground) * there;
                    let [r, g, b, a] = out.to_le_bytes().map(f64::from);
                    assert!((a - alpha * 255.0).abs() < 1.6, "{shape} {inks} {share} at {x},{y}: {a} for {}", alpha * 255.0);
                    if a < 1.0 {
                        continue;
                    }
                    for (made, says) in [r, g, b].into_iter().zip(says) {
                        // As it lies on nothing: a byte's rounding of a colour
                        // little is there of.
                        let (made, says) = (made * a / 255.0, says * there * 255.0);
                        assert!((made - says).abs() < 2.2, "{shape} {inks} {share} at {x},{y}: {made} for {says}");
                    }
                }
            }
        }
    }
}

#[test]
fn a_screen_past_what_the_sums_hold_is_refused() {
    let of = Screen::of(DOTS, 12.0).words();
    let but = |at: usize, word: u32| {
        let mut words = of;
        words[at] = word;
        screened_words(words).is_some()
    };
    for (at, held, past) in [
        (0, LINES, 3),
        (1, EACH, 3),
        (2, 0x00ff_ffff, 1 << 24),
        (3, 0x00ff_ffff, 1 << 24),
        (4, 65535, 65536),
        (5, 32, 31),
        (5, 8000, 8001),
        (SCREENED_WORDS, 3 << 16, (3 << 16) + 1),
        (SCREENED_WORDS + SCREENED_HEIGHTS - 1, -(1 << 16) as u32, -(1 << 16) as u32 - 1),
    ] {
        assert!(but(at, held), "word {at} of {held}");
        assert!(!but(at, past), "word {at} of {past}");
    }
}

/// 📌: a halftone the same on any device, whoever draws it.
#[test]
fn every_device_lays_the_pinned_screens() {
    let picture = |x: i32, y: i32| {
        let ramp = |v: i32| (v & 255) as u32;
        rgba(ramp(x * 3), ramp(y * 2), ramp(x + y), ramp(255 - x / 2))
    };
    let mut bytes: Vec<u8> = Vec::new();
    for (shape, size) in [(DOTS, 11.3), (DIAMONDS, 30.0), (LINES, 7.7)] {
        for inks in [ONE, OWN, EACH] {
            let screen = Screen { inks, ink: 0x0020_40c0, ground: 0x00f0_c8a0, share: 0.7, ..Screen::of(shape, size) };
            let out = held(&chained(tiles(picture), &[screen.op()]).expect("chain"));
            bytes.extend(out.iter().flat_map(|word| word.to_le_bytes()));
        }
    }
    assert_pinned("effects/halftone", &bytes);
}
