//! Lines over a picture — fx Focus Lines and Speed Lines —, on a real GPU, by
//! what the head of streaks.wgsl says, worked out here in reals.

use super::cells_tests::wandered;
use super::clouds_tests::{ALONE, ENDLESS, table_of, through, white};
use super::tests::{chained, held, tiles};
use super::{Colour, Op};
use crate::kernels::blend::mode;
use crate::kernels::effects::tests::rgba;
use crate::kernels::effects::{LATTICE_WORDS, STREAKS_NAMED, STREAKS_WORDS, streaks_words};
use crate::testing::assert_pinned;

/// Where lines lie.
#[derive(Clone, Copy)]
enum Placed {
    /// So many round a middle, from an ellipse so wide and so high.
    Round { middle: [f64; 2], half: [f64; 2], count: u32, drawn_by: u32 },
    /// Turned so many degrees, a place so long and so high, a corner of one at
    /// the first pixel but for so much.
    Along { degrees: f64, place: [f64; 2], first: [f64; 2] },
}

/// Lines as the app names them, told in plain numbers.
#[derive(Clone, Copy)]
struct Lines {
    placed: Placed,
    /// In cells of time.
    moment: f64,
    round: u32,
    /// Of the place one has.
    wide: f64,
    chance: f64,
    over: f64,
    blend: u32,
    colour: u32,
    laid: f64,
    paper: [i32; 4],
}

const ROUND: Placed = Placed::Round { middle: [40.3125, 90.8125], half: [60.0, 35.0], count: 40, drawn_by: 77 };
const ALONG: Placed = Placed::Along { degrees: 20.0, place: [150.0, 14.0], first: [-3.3137, 7.4529] };

impl Lines {
    /// White by themselves, all over the picture.
    fn of(placed: Placed) -> Self {
        Self {
            placed,
            moment: 0.4,
            round: ENDLESS,
            wide: 0.5,
            chance: 0.7,
            over: 1.0,
            blend: ALONE,
            colour: 0x00ff_ffff,
            laid: 1.0,
            paper: [-128, 0, 256, 256],
        }
    }

    /// The cells a pixel across, a pixel down and the first one lie at.
    fn cells(&self) -> [f64; 6] {
        let Placed::Along { degrees, place: [long, high], first } = self.placed else {
            let Placed::Round { drawn_by, .. } = self.placed else { unreachable!() };
            return [1.0, 0.0, f64::from(drawn_by), 0.0, 1.0, 0.0];
        };
        let (sine, cosine) = degrees.to_radians().sin_cos();
        [cosine / long, sine / long, first[0], -sine / high, cosine / high, first[1]]
    }

    fn words(&self) -> [u32; STREAKS_NAMED] {
        let parts = |of: f64, whole: f64| (of * whole).round() as i64 as u32;
        let mut words = vec![u32::from(matches!(self.placed, Placed::Along { .. })), self.blend, self.colour];
        words.push(parts(self.laid, 65535.0));
        words.extend(self.paper.map(|side| side as u32));
        words.extend([parts(self.moment, 65536.0), self.round]);
        words.extend([parts(self.wide, 32768.0), parts(self.chance, 65536.0), parts(self.over, 65536.0)]);
        words.extend(match self.placed {
            Placed::Round { middle, half, count, .. } => {
                let [x, y] = middle.map(|at| parts(at, 1024.0));
                let [across, down] = half.map(|half| (4194304.0 / half) as u32);
                [x, y, across, down, count, parts(std::f64::consts::TAU / f64::from(count), f64::from(1 << 28))]
            }
            Placed::Along { place, .. } => [parts(place[1], 1024.0), parts(1.0 / place[0], 524288.0), 0, 0, 0, 0],
        });
        assert_eq!(words.len(), STREAKS_WORDS);
        words.extend(&table_of(&(self.cells(), 0.0, 0.0))[..LATTICE_WORDS]);
        words.try_into().expect("the lines' words")
    }

    fn op(&self) -> Op<'static> {
        Op::Colour(Colour::Streaks(streaks_words(self.words()).expect("lines")))
    }

    fn numbers(&self, node: [i64; 2]) -> [[f64; 3]; 2] {
        wandered(node.map(|side| side as u32), (self.moment, self.round))
    }

    /// As much as chance has a line lose, by one of its numbers.
    fn lost(&self, number: f64) -> f64 {
        (number + 0.5) * self.chance
    }

    /// How much of a pixel a line takes, `past` its point, one more a pixel
    /// on, its middle `off` from the pixel's in places `place` pixels wide —
    /// and to how much of 255 the kernel knows it: to a 1024th of a pixel at
    /// either side, and where a line lies, where its end does and how far it
    /// has grown to some 65536ths of a place.
    fn covered(&self, number: f64, [past, over, pixel]: [f64; 3], off: f64, place: f64) -> [f64; 2] {
        // As it is in the middle of what of the pixel it is in.
        let grown = (past.max((past + 0.5 * pixel) / 2.0) / over).clamp(0.0, 1.0);
        let half = 0.5 * self.wide * (1.0 - self.lost(number)) * grown * place;
        let across = (half.min(off.abs() * place + 0.5) - (-half).max(off.abs() * place - 0.5)).max(0.0);
        let ahead = (past / pixel + 0.5).clamp(0.0, 1.0);
        let part = 5.0 * 255.0 / 65536.0;
        let end = if past.abs() < pixel { 1.0 / pixel } else { 0.0 };
        let growing = if grown < 1.0 { 0.5 * self.wide * place / over } else { 0.0 };
        let known = 0.5 + part * (place + end + growing);
        [across * ahead, if across > 0.0 { known } else { 0.0 }]
    }

    /// How much of the pixel at (`x`, `y`) they take, 0 … 1, and to how much of
    /// 255 the kernel knows it.
    fn taken(&self, x: i32, y: i32) -> (f64, f64) {
        let at = [f64::from(x) + 0.5, f64::from(y) + 0.5];
        let lines: Vec<[f64; 2]> = match self.placed {
            Placed::Round { middle, half, count, drawn_by } => {
                let way = [at[0] - middle[0], at[1] - middle[1]];
                let far = way[0].hypot(way[1]);
                let out = (way[0] / half[0]).hypot(way[1] / half[1]);
                let place = (far * std::f64::consts::TAU / f64::from(count)).max(1.0);
                let along = turn(way) * f64::from(count);
                let line = |beside: i64| {
                    let which = (along.floor() as i64 + beside).rem_euclid(i64::from(count));
                    let [[aside, number, start], _] = self.numbers([which, i64::from(drawn_by)]);
                    let off = along.floor() + beside as f64 + 0.5 + aside * self.chance - along;
                    self.covered(number, [out - 1.0 - 0.5 * self.lost(start), self.over, out / far], off, place)
                };
                (-1..=1).map(line).collect()
            }
            Placed::Along { place, .. } => {
                let [a, b, c, d, e, f] = self.cells();
                let on = |[across, down, first]: [f64; 3]| across * f64::from(x) + down * f64::from(y) + first;
                let (along, across) = (on([a, b, c]), on([d, e, f]));
                let line = |cell: i64| {
                    let node = [along.floor() as i64 + cell % 3 - 1, across.floor() as i64 + cell / 3 - 1];
                    let [[aside, number, length], [ahead, ..]] = self.numbers(node);
                    let from = |side: i64, by: f64, at: f64| side as f64 + 0.5 + by * self.chance - at;
                    let long = 0.5 - 0.375 * self.lost(length);
                    let past = long - from(node[0], ahead, along).abs();
                    let over = (long * self.over).max(1.0 / 524288.0);
                    self.covered(number, [past, over, 1.0 / place[0]], from(node[1], aside, across), place[1])
                };
                (0..9).map(line).collect()
            }
        };
        let all = |of: usize| lines.iter().map(|line| line[of]).sum::<f64>();
        (all(0).min(1.0), all(1))
    }
}

/// Which way that lies, of a turn, clockwise from the right: as the paper the
/// kernel's is from has it.
fn turn(way: [f64; 2]) -> f64 {
    let [across, down] = way.map(f64::abs);
    let z = across.min(down) / across.max(down);
    let eighth = z * (0.125 + 182_240.0 / 4_194_304.0 * (1.0 - z));
    let quarter = if down > across { 0.25 - eighth } else { eighth };
    let half = if way[0] < 0.0 { 0.5 - quarter } else { quarter };
    if way[1] < 0.0 { 1.0 - half } else { half }
}

/// `lines` by themselves are as opaque as they take a pixel, some of it of
/// more than `parts` pixels.
fn stand(said: &str, lines: &Lines, parts: usize) {
    let mut some = 0;
    for ((x, y), out) in through(white, lines.op()) {
        let (taken, known) = lines.taken(x, y);
        let alpha = f64::from(out >> 24);
        let close = 1.1 + known;
        assert!((alpha - taken * 255.0).abs() < close, "{said} at {x},{y}: {alpha} for {}", taken * 255.0);
        assert!(out == 0 || out & 0x00ff_ffff == 0x00ff_ffff, "{said} at {x},{y}: {out:08x}");
        some += usize::from(alpha > 0.0);
    }
    assert!(some > parts, "{said}: {some}");
}

/// The way round is told to a hundredth of a radian by the paper's formula.
#[test]
fn a_way_lies_where_the_paper_says_it_is() {
    for degree in 0..720 {
        let way = f64::from(degree) / 2.0;
        let (sine, cosine) = way.to_radians().sin_cos();
        let off = (turn([cosine, sine]) - way / 360.0).abs();
        assert!(off.min(1.0 - off) * std::f64::consts::TAU < 0.004, "{way}: {off}");
    }
}

/// Round a middle: few and many, wide and narrow ellipses, each where chance
/// has it and none of it left to that.
#[test]
fn lines_go_round_a_middle() {
    let round = |half: [f64; 2], count: u32| Placed::Round { middle: [40.3125, 90.8125], half, count, drawn_by: 5 };
    for (half, count) in [([60.0, 35.0], 40), ([8.0, 8.0], 4), ([20.0, 90.0], 300), ([30.0, 30.0], 5000)] {
        for chance in [0.0, 0.7, 1.0] {
            for over in [1.0 / 65536.0, 1.0, 4.5] {
                let lines = Lines { chance, over, ..Lines::of(round(half, count)) };
                stand(&format!("{count} from {half:?} by {chance} over {over}"), &lines, 3000);
            }
        }
    }
}

/// And round one far from the paper: which way a pixel lies from it is told
/// as well as from one on it.
#[test]
fn lines_go_round_a_middle_far_off() {
    for (middle, count) in [([-9000.3125, 4000.8125], 2000), ([300.5, -30000.25], 6000)] {
        let lines = Lines::of(Placed::Round { middle, half: [500.0, 700.0], count, drawn_by: 5 });
        stand(&format!("{count} from {middle:?}"), &lines, 3000);
    }
}

/// Along any way, however long and near each other.
#[test]
fn lines_go_along_a_way() {
    for (degrees, place) in [(0.0, [150.0, 14.0]), (20.0, [90.0, 6.5]), (-135.0, [900.0, 60.0]), (90.0, [30.0, 1.0])] {
        for chance in [0.0, 0.7, 1.0] {
            for over in [0.0, 0.3, 1.0] {
                let placed = Placed::Along { degrees, place, first: [-3.3137, 7.4529] };
                let lines = Lines { chance, over, ..Lines::of(placed) };
                stand(&format!("{degrees}, {place:?} by {chance} over {over}"), &lines, 3000);
            }
        }
    }
}

/// Lines that end where the next begin, left to no chance and cut off straight,
/// are one: nothing shows where they meet.
#[test]
fn lines_that_touch_are_one() {
    let placed = Placed::Along { degrees: 0.0, place: [37.0, 20.0], first: [0.0, 0.5] };
    let lines = Lines { chance: 0.0, over: 0.0, ..Lines::of(placed) };
    for ((x, y), out) in through(white, lines.op()) {
        let says = if (y + 10).rem_euclid(20) >= 6 && (y + 10).rem_euclid(20) <= 14 { 254 } else { continue };
        assert!(out >> 24 >= says, "at {x},{y}: {out:08x}");
    }
}

/// None as wide as nothing, and all there is where they are as wide as their
/// places and none of it is left to chance.
#[test]
fn lines_are_as_wide_as_they_are_told() {
    for placed in [ROUND, ALONG] {
        let none = Lines { wide: 0.0, ..Lines::of(placed) };
        assert!(through(white, none.op()).all(|(_, out)| out == 0));
        for wide in [0.05, 1.0] {
            stand(&format!("as wide as {wide}"), &Lines { wide, ..Lines::of(placed) }, 2000);
        }
    }
    let whole = Lines { wide: 1.0, chance: 0.0, over: 1.0 / 65536.0, ..Lines::of(ROUND) };
    let past = |x: i32, y: i32| (f64::from(x) - 40.3125).hypot(f64::from(y) - 90.8125) > 70.0;
    for ((x, y), out) in through(white, whole.op()) {
        // To the last byte but one: an edge lies on another to a rounding.
        assert!(!past(x, y) || out >> 24 >= 254, "at {x},{y}: {out:08x}");
    }
}

/// On and on as their moment does, and round again where they are told to.
#[test]
fn lines_go_on_by_their_moment() {
    for placed in [ROUND, ALONG] {
        let mut seen: Vec<Vec<u32>> = Vec::new();
        for (moment, round) in [(0.25, ENDLESS), (0.75, ENDLESS), (65535.5, ENDLESS), (2.75, 3)] {
            let lines = Lines { moment, round, ..Lines::of(placed) };
            stand(&format!("at {moment} of {round}"), &lines, 3000);
            let shown = held(&chained(tiles(white), &[lines.op()]).expect("chain"));
            assert!(!seen.contains(&shown), "at {moment} of {round}");
            seen.push(shown);
        }
    }
}

/// Over the picture by Normal, where it is clear too; by another blend within
/// it; and on their paper alone.
#[test]
fn lines_are_laid_as_a_pattern_is() {
    let half = |x: i32, _: i32| if x < 60 { rgba(100, 100, 100, 255) } else { 0 };
    let paper = [-100, 10, 200, 250];
    for placed in [ROUND, ALONG] {
        let lines = Lines { blend: mode::NORMAL, colour: 0x0000_00c8, laid: 0.5, paper, ..Lines::of(placed) };
        for (blend, clear) in [(mode::NORMAL, 0.5), (mode::ADD, 0.0)] {
            for ((x, y), out) in through(half, Lines { blend, ..lines }.op()) {
                let on = (-100..200).contains(&x) && (10..250).contains(&y);
                let (taken, known) = lines.taken(x, y);
                let taken = if on { taken * 0.5 } else { 0.0 };
                let close = 1.1 + known;
                if x >= 60 {
                    let says = 255.0 * taken * clear * 2.0;
                    assert!((f64::from(out >> 24) - says).abs() < close, "{blend} at {x},{y}: {out:08x} for {says}");
                    continue;
                }
                let more = if blend == mode::ADD { 155.0 } else { 100.0 };
                let says = 100.0 + more * taken;
                assert!((f64::from(out & 255) - says).abs() < close, "{blend} at {x},{y}: {out:08x} for {says}");
            }
        }
    }
}

#[test]
fn lines_past_what_their_sums_hold_are_refused() {
    let but = |of: &Lines, at: usize, word: u32| {
        let mut words = of.words();
        words[at] = word;
        streaks_words(words).is_some()
    };
    let (round, along) = (Lines::of(ROUND), Lines::of(ALONG));
    for of in [&round, &along] {
        for (at, held, past) in [
            (0, 0, 2),
            (1, ALONE, 0),
            (2, 0x00ff_ffff, 1 << 24),
            (3, 65535, 65536),
            (4, 0, 1 << 16),
            (9, ENDLESS, ENDLESS + 1),
            (10, 1 << 15, (1 << 15) + 1),
            (11, 1 << 16, (1 << 16) + 1),
            (STREAKS_NAMED - 1, 65535, 65536),
        ] {
            assert!(at == 0 || but(of, at, held), "word {at} of {held}");
            assert!(!but(of, at, past), "word {at} of {past}");
        }
    }
    let quarter = 421_657_428;
    for (at, held, past) in [
        (12, 1, 0),
        (12, (1 << 19) - 1, 1 << 19),
        (13, (1 << 26) - 1, 1 << 26),
        (14, -((1 << 26) - 1) as u32, -(1 << 26) as u32),
        (15, 1, 0),
        (15, 1 << 19, (1 << 19) + 1),
        (16, 1 << 19, (1 << 19) + 1),
        (17, 4, 3),
        (17, 65535, 65536),
        (18, 1, 0),
        (18, quarter, quarter + 1),
    ] {
        assert!(but(&round, at, held), "word {at} of {held}");
        assert!(!but(&round, at, past), "word {at} of {past}");
    }
    for (at, held, past) in [
        (12, 0, (1 << 16) + 1),
        (12, 1 << 16, 1 << 17),
        (13, 1024, 1023),
        (13, (1 << 26) - 1, 1 << 26),
        (14, 1, 0),
        (14, 1 << 19, (1 << 19) + 1),
    ] {
        assert!(but(&along, at, held), "word {at} of {held}");
        assert!(!but(&along, at, past), "word {at} of {past}");
    }
}

/// 📌: lines the same on any device, whoever draws them.
#[test]
fn every_device_lays_the_pinned_lines() {
    let picture = |x: i32, y: i32| {
        let ramp = |v: i32| (v & 255) as u32;
        rgba(ramp(x * 3), ramp(y * 2), ramp(x + y), ramp(255 - x / 2))
    };
    let all = [
        Lines { blend: mode::NORMAL, colour: 0x0000_00c8, laid: 0.8, ..Lines::of(ROUND) },
        Lines { blend: mode::MULTIPLY, colour: 0x0060_c020, moment: 1.3, chance: 1.0, over: 0.4, ..Lines::of(ALONG) },
        Lines {
            blend: mode::NORMAL,
            colour: 0,
            moment: 2.6,
            round: 3,
            over: 3.0,
            ..Lines::of(Placed::Round { middle: [300.0, -20.0], half: [200.0, 90.0], count: 900, drawn_by: 0x7fff_ffff })
        },
        Lines {
            blend: mode::NORMAL,
            colour: 0x00ff_ffff,
            wide: 0.9,
            over: 0.0,
            ..Lines::of(Placed::Along { degrees: -70.0, place: [333.3, 41.7], first: [0.2, 0.9] })
        },
    ];
    let ops: Vec<_> = all.iter().map(Lines::op).collect();
    let out = held(&chained(tiles(picture), &ops).expect("chain"));
    let bytes: Vec<u8> = out.iter().flat_map(|word| word.to_le_bytes()).collect();
    assert_pinned("effects/speed-lines", &bytes);
}
