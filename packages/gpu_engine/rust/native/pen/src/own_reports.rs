//! THE TABLET'S OWN REPORTS: where the pen is, before its driver has smoothed
//! it (card a-real-pens-line-trails-more-than-a-mouses, 2026-12-26).
//!
//! 🗣️유저 2026-12-26: 「마우스는 굉장히 빠른데 필압있어서 그런지 펜은 꽤
//! 느리거든?」 · 「우리는 그런거조차 극복해서 펜을 1자리ms대로 가고싶긴해. 뭐든
//! 극한으로해서」. 🔬A Cintiq under 유저's hand (검증/메인PC, thirty lines):
//! the tablet reports every 4 ms in a form of its maker's own, and its driver
//! answers each with the pen's report Windows makes a pointer of — whose place
//! is the plain mean of the last FOUR of the tablet's (what is left over is
//! the driver's own rounding: 0.074 px of 0.077), and whose pressure is the
//! tablet's of two reports before. Every program that hears the pen of
//! Windows, or of Wintab, draws that much behind it: 7 ms, and a landing 10 ms
//! late. And the mean takes nothing off that the eye would see: the tablet's
//! own place shakes 0.027 px from one report to the next under a slow hand,
//! the driver's 0.043.
//!
//! So a stroke's points are taken of the tablet's reports: the same points,
//! each where the pen was as its message came. ⛔NONE IS MADE UP (유저 12-14,
//! 예측 없음): each is a place the tablet said, and none is drawn over again
//! elsewhere.
//!
//! 🚨THE DRIVER'S PLACE IS WHAT IT IS LAID BY. The driver lays the tablet on
//! the screen as its user set the pen to — up to 5 px off a straight line on
//! that Cintiq, otherwise in every corner. So where the tablet's nought is on
//! the screen is told by the driver's newest words, each less the four reports
//! it was made of ([`Order`]), and a report's place from there
//! ([`Way::place`]).
//!
//! 🚨THE FORM IS FOUND, NOT WRITTEN DOWN ([`learn`]): no document says where
//! in its report a maker puts the pen, nor what a driver makes of it. So both
//! are looked for — the run of bits that goes as the driver's word goes,
//! across, down and in pressure, how many reports it is the mean of, and the
//! bit that turns as the pen lands and lifts. All of it found, or none is
//! used; and what the driver says from then on is held to it ([`Way::said`]).
//!
//! WHAT IS WINDOWS' TO SAY STAYS WINDOWS': whose the pen is, that a stroke
//! began, that it ended.

use std::collections::VecDeque;
use std::ops::RangeInclusive;

/// A report as the tablet sent it, and when it came — in microseconds, on the
/// clock the pen's points are stamped by.
#[derive(Clone, Debug, PartialEq)]
pub(crate) struct Report {
    pub(crate) micros: i64,
    pub(crate) bytes: Vec<u8>,
}

/// What the driver said of the pen: when; where, in the screen's pixels and
/// their parts; how hard, 0..1; and whether it is down.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(crate) struct Said {
    pub(crate) micros: i64,
    pub(crate) at: (f64, f64),
    pub(crate) pressure: f64,
    pub(crate) down: bool,
}

impl Said {
    fn place(&self) -> Place {
        Place { micros: self.micros, at: self.at, pressure: self.pressure }
    }
}

/// A point of a stroke's, in [`Said`]'s own terms.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(crate) struct Place {
    pub(crate) micros: i64,
    pub(crate) at: (f64, f64),
    pub(crate) pressure: f64,
}

/// A run of bits of a report, the lowest first: a number there.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) struct Field {
    pub(crate) from: usize,
    pub(crate) bits: usize,
}

impl Field {
    /// The number `report` has there; None where it is too short for it.
    fn of(self, report: &[u8]) -> Option<f64> {
        let (first, last) = (self.from / 8, (self.from + self.bits - 1) / 8);
        let bytes = report.get(first..=last)?;
        let whole = bytes.iter().rev().fold(0u64, |whole, &byte| whole << 8 | u64::from(byte));
        Some(((whole >> (self.from % 8)) & ((1 << self.bits) - 1)) as f64)
    }
}

/// What the driver makes a word of its own of: the mean of `of` reports, the
/// newest `past` of them left out — a report some way back is a mean of one.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) struct Mean {
    pub(crate) of: usize,
    pub(crate) past: usize,
}

/// The most reports a word of the driver's is looked for in, together.
const FURTHEST: usize = 8;

impl Mean {
    /// How many reports behind the newest its middle is, twice.
    fn twice_behind(self) -> u64 {
        (2 * self.past + self.of - 1) as u64
    }

    pub(crate) fn all() -> impl Iterator<Item = Self> {
        (1..=FURTHEST).flat_map(|of| (0..=FURTHEST - of).map(move |past| Self { of, past }))
    }

    /// As of the report at `nth`, of what `says` one says; None where those
    /// it is of are not all there, one right after another.
    pub(crate) fn at(self, heard: &VecDeque<Heard>, nth: usize, says: impl Fn(usize) -> Option<f64>) -> Option<f64> {
        let end = (nth + 1).checked_sub(self.past)?;
        let first = end.checked_sub(self.of)?;
        if heard.get(first)?.run != heard.get(nth)?.run {
            return None;
        }
        let sum: Option<f64> = (first..end).map(says).sum();
        Some(sum? / self.of as f64)
    }
}

/// A number of the report's, and what the driver makes of it.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(crate) struct Made {
    pub(crate) field: Field,
    pub(crate) mean: Mean,
    /// How much of the driver's one of it is.
    pub(crate) per: f64,
}

/// The number of the report's its pressure is, and what the driver makes of
/// it — by a [`Curve`]: its user sets how hard is hard.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) struct Hard {
    pub(crate) field: Field,
    pub(crate) mean: Mean,
}

/// How a tablet's reports say the pen.
#[derive(Clone, Debug, PartialEq)]
pub(crate) struct Form {
    pub(crate) across: Made,
    pub(crate) down: Made,
    pub(crate) pressure: Hard,
    pub(crate) curve: Curve,
    /// The bit that says the pen is on the glass.
    pub(crate) tip: Field,
}

/// A line that never falls through what was seen of it, straight between and
/// on past its ends.
#[derive(Clone, Debug, PartialEq)]
pub(crate) struct Curve(pub(crate) Vec<(f64, f64)>);

/// How many parts a curve's reach is seen in.
const PARTS: usize = 32;

impl Curve {
    /// Through the middle of `seen` in each part of its reach; None where it
    /// is of no two.
    pub(crate) fn through(seen: &[(f64, f64)]) -> Option<Self> {
        let least = seen.iter().map(|at| at.0).fold(f64::MAX, f64::min);
        let part = (seen.iter().map(|at| at.0).fold(f64::MIN, f64::max) - least) / PARTS as f64;
        let mut parts: [Vec<(f64, f64)>; PARTS] = Default::default();
        for &(x, y) in seen {
            // The last is its reach's own end's too.
            parts[(((x - least) / part) as usize).min(PARTS - 1)].push((x, y));
        }
        let mut line: Vec<(f64, f64)> = Vec::new();
        for part in parts.iter().filter(|part| !part.is_empty()) {
            let before = line.last().map_or(f64::MIN, |last| last.1);
            line.push((middle(part.iter().map(|at| at.0))?, middle(part.iter().map(|at| at.1))?.max(before)));
        }
        (line.len() > 1).then_some(Self(line))
    }

    /// The one `line` is, as [`Self::through`] makes them; None where it is
    /// none such.
    pub(crate) fn of(line: Vec<(f64, f64)>) -> Option<Self> {
        let goes_on = line.windows(2).all(|two| two[0].0 < two[1].0 && two[0].1 <= two[1].1);
        (goes_on && (2..=PARTS).contains(&line.len())).then_some(Self(line))
    }

    pub(crate) fn at(&self, x: f64) -> f64 {
        let line = &self.0;
        let after = line.partition_point(|knot| knot.0 < x).clamp(1, line.len() - 1);
        let ((x0, y0), (x1, y1)) = (line[after - 1], line[after]);
        y0 + (x - x0) / (x1 - x0) * (y1 - y0)
    }
}

/// A report, and the driver's word set beside it — None where none is.
#[derive(Clone, Debug, PartialEq)]
pub(crate) struct Heard {
    pub(crate) report: Report,
    pub(crate) said: Option<Said>,
    /// Which run of reports it is of: those that came one right after another
    /// ([`A_REST`]), which a driver smooths together.
    pub(crate) run: u64,
}

/// How long after the one before it, in microseconds, a report begins a run
/// of its own, and a word of the driver's is of no report heard: the pen was
/// away, or some went unheard.
const A_REST: i64 = 20_000;

/// How many reports to either side of the one it seems to answer, by when
/// they came, a word may be of.
const REACH: i64 = 3;

/// How many of the driver's words a form is told by.
const TOLD_BY: usize = 200;
/// How many reports on a step is of, that the pen's going is told by: what
/// the driver lays the tablet by hardly changes in so few.
const STEP: usize = 4;
/// How far such a step is to go to tell one run of bits from another, in the
/// screen's pixels and in pressure, and how many are to.
const WENT: f64 = 4.0;
const PRESSED: f64 = 0.02;
const FAR: usize = 50;
/// How far the driver's words may be off what a form foretells, on the whole,
/// for it to be the tablet's: in pixels, and in pressure.
const NEAR: f64 = 0.5;
const AS_HARD: f64 = 0.02;

/// What of a form was not found, in the order they are looked for: for
/// whoever asks why a pen is drawn by its driver's words.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub(crate) enum Missing {
    Across = 1,
    Down,
    Pressure,
    Tip,
}

/// The form of the reports `heard`, the oldest first, by what the driver said
/// of them; else what of it there is too little to tell by, or is not there.
pub(crate) fn learn(heard: &VecDeque<Heard>) -> Result<Form, Missing> {
    let places = |heard: &VecDeque<Heard>, near: f64| {
        let across = place(heard, |said| Some(said.at.0), near).ok_or(Missing::Across)?;
        Ok([across, place(heard, |said| Some(said.at.1), near).ok_or(Missing::Down)?])
    };
    // The words are about where they belong yet, and so is the place.
    let heard = &settled(heard, &places(heard, f64::MAX)?);
    let [across, down] = places(heard, NEAR)?;
    let (pressure, curve) = pressure(heard).ok_or(Missing::Pressure)?;
    Ok(Form { across, down, pressure, curve, tip: tip(heard).ok_or(Missing::Tip)? })
}

/// `heard` with each of its words beside the report it is of ([`Order`]), by
/// the pen's place as the two `roughly` tell it, across and down; those it is
/// not told of beside none.
fn settled(heard: &VecDeque<Heard>, roughly: &[Made; 2]) -> VecDeque<Heard> {
    let says = roughly.map(|made| all(heard, made.field));
    let along = |of: usize, nth: usize| {
        Some(roughly[of].per * roughly[of].mean.at(heard, nth, |nth| Some(says[of][nth]))?)
    };
    let mut settled = heard.clone();
    let words = settled.iter_mut().enumerate().filter_map(|(nth, heard)| Some((nth as i64, heard.said.take()?)));
    let words: Vec<(i64, Said)> = words.collect();
    let mut order = Order::default();
    for (number, &(nth, said)) in (0..).zip(&words) {
        let before = usize::try_from(number - 1).ok().map(|before| words[before].1);
        let about = nth - number;
        if rested(before, said) {
            order.anew();
        }
        order.turns_to(about);
        let of = |ahead: i64| usize::try_from(number + ahead).ok().filter(|&nth| nth < heard.len());
        order.set(about, |ahead| Some((said.at.0 - along(0, of(ahead)?)?, said.at.1 - along(1, of(ahead)?)?)));
        if let Some(nth) = order.ahead().and_then(of) {
            settled[nth].said = Some(said);
        }
    }
    settled
}

/// How many bits there are in each of `heard`.
fn bits(heard: &VecDeque<Heard>) -> usize {
    heard.iter().map(|heard| heard.report.bytes.len()).min().unwrap_or(0) * 8
}

/// What each of `heard` says at `field`, which each has.
fn all(heard: &VecDeque<Heard>, field: Field) -> Vec<f64> {
    heard.iter().filter_map(|heard| field.of(&heard.report.bytes)).collect()
}

/// The middle one of `values`; None of none.
fn middle(values: impl Iterator<Item = f64>) -> Option<f64> {
    let mut all: Vec<f64> = values.collect();
    let half = all.len() / 2;
    (half < all.len()).then(|| *all.select_nth_unstable_by(half, f64::total_cmp).1)
}

/// How much of the second of each of `pairs` one of the first is: by the
/// middle of those that go far, so that no few of them that are another's
/// say it.
fn slope(pairs: &[(f64, f64)]) -> Option<f64> {
    let far = middle(pairs.iter().map(|pair| pair.0.abs()))?;
    middle(pairs.iter().filter(|pair| pair.0.abs() > far).map(|pair| pair.1 / pair.0))
}

/// The square of how far `one` is from `other`: what is asked of it is
/// whether it is past a length, and the device's `hypot` is not asked for it.
fn apart(one: (f64, f64), other: (f64, f64)) -> f64 {
    let (x, y) = (one.0 - other.0, one.1 - other.1);
    x * x + y * y
}

/// How far `off` are on the whole, none counted for further than `most`: a
/// report not the pen's, or a word beside another's, is as far off whatever
/// is looked for.
fn on_the_whole(off: impl Iterator<Item = f64>, most: f64) -> f64 {
    let (sum, count) = off.fold((0.0, 0.0), |(sum, count), off| (sum + off.abs().min(most).powi(2), count + 1.0));
    (sum / count).sqrt()
}

/// How far the driver's words went in [`STEP`] reports, each beside how far a
/// mean of the reports went — of what each says at a field, all of them.
fn steps(heard: &VecDeque<Heard>, says: &[f64], mean: Mean, of: Word) -> Vec<(f64, f64)> {
    let step = |nth: usize| {
        let before = nth.checked_sub(STEP).filter(|&before| heard[before].run == heard[nth].run)?;
        let went = heard[nth].said.as_ref().and_then(of)? - heard[before].said.as_ref().and_then(of)?;
        let at = |nth| mean.at(heard, nth, |nth| Some(says[nth]));
        Some((at(nth)? - at(before)?, went))
    };
    (0..heard.len()).filter_map(step).collect()
}

/// What of a word of the driver's is told by a number of the reports'.
type Word = fn(&Said) -> Option<f64>;

/// The number of the reports' that goes with the driver's words `of` the pen,
/// what the driver makes of it, and how far its words are `off` that: the
/// nearest of every run of bits that goes with them at all, and of everything
/// a driver may make of one.
///
/// ⚖️Of the runs that begin at one bit, the LONGEST that goes with them: a
/// shorter one is as near for as long as the pen has not been where it takes
/// the next bit. And the nearest may begin in the bits below the number's
/// own, which is less than one of the tablet's own counts.
///
/// 🚨BUT IT ENDS WHERE THE NUMBER DOES ([`whole`]): so long a run from some way
/// below it stops as far short of its end. Found while the pen went about one
/// part of the glass, or drew with a light hand, it was the number till the pen
/// took the bits above, and began from nought again there. ↩️So a hand twice as
/// hard as any it was found of drew with next to no pressure (a test,
/// 2026-12-27) — and so was the place found in one part of three of 유저's
/// morning on the Cintiq, to begin again every 790 px across.
fn nearest(
    heard: &VecDeque<Heard>,
    long: RangeInclusive<usize>,
    of: Word,
    went: f64,
    off: impl Fn(&[f64], Mean) -> Option<f64>,
) -> Option<(Field, Mean, f64)> {
    // Two reports back is near any mean of so few: near enough to pass by
    // what does not go with them at all.
    let roughly = Mean { of: 1, past: 2 };
    let goes = |says: &[f64]| {
        let words = steps(heard, says, roughly, of);
        let per = slope(&words).unwrap_or(0.0);
        let with = |&&(own, word): &&(f64, f64)| (per * own - word).abs() < went + word.abs() / 2.0;
        words.iter().filter(with).count() * 5 > words.len() * 4
    };
    let words = steps(heard, &vec![0.0; heard.len()], roughly, of);
    if words.len() < TOLD_BY || words.iter().filter(|word| word.1.abs() > went).count() < FAR {
        return None;
    }
    let end = bits(heard);
    let mut near: Vec<(Field, Mean, f64)> = Vec::new();
    for from in 0..end {
        let runs = long.clone().rev().filter(|bits| from + bits <= end).map(|bits| Field { from, bits });
        let Some((field, says)) = runs.map(|field| (field, all(heard, field))).find(|run| goes(&run.1)) else {
            continue;
        };
        let every = Mean::all().filter_map(|mean| Some((field, mean, off(&says, mean)?)));
        near.extend(every.min_by(|one, other| one.2.total_cmp(&other.2)));
    }
    let (field, mean, off) = near.iter().min_by(|one, other| one.2.total_cmp(&other.2)).copied()?;
    let end = |run: Field| if run.bits == *long.end() { at_a_byte(heard, run) } else { run.from + run.bits };
    Some((whole(field, off, &near, end), mean, off))
}

/// The run the number of `field` is told by, which has it as near as `off`: to
/// where the longest ends of those that begin in it, further up, and are as
/// `near` to a tenth, each to its own `end`. The number's own first bit is one
/// of them, and what begins below it takes none of its end.
fn whole(field: Field, off: f64, near: &[(Field, Mean, f64)], end: impl Fn(Field) -> usize) -> Field {
    let of_it = |run: &&(Field, Mean, f64)| {
        (field.from..field.from + field.bits).contains(&run.0.from) && run.2 <= 1.1 * off
    };
    let end = near.iter().filter(of_it).map(|run| end(run.0)).max();
    Field { bits: end.map_or(field.bits, |end| end - field.from), ..field }
}

/// Where a `run` ends that is as long as any is looked for, and so ended by
/// nothing the reports say: with the byte before its end, where no bit past
/// that ever changed — it may be another number's, that has not yet.
fn at_a_byte(heard: &VecDeque<Heard>, run: Field) -> usize {
    let end = run.from + run.bits;
    let still = |from: usize| {
        let bit = |heard: &Heard| Field { from, bits: 1 }.of(&heard.report.bytes);
        heard.iter().all(|one| bit(one) == bit(&heard[0]))
    };
    if (end / 8 * 8..end).all(still) { end / 8 * 8 } else { end }
}

/// The number the pen's place is told by, where `of` is that of the driver's
/// word: by its steps, as `near` as that.
fn place(heard: &VecDeque<Heard>, of: Word, near: f64) -> Option<Made> {
    let off = |says: &[f64], mean| {
        let steps = steps(heard, says, mean, of);
        let per = slope(&steps)?;
        Some(on_the_whole(steps.iter().map(|&(own, word)| per * own - word), 2.0 * NEAR))
    };
    let (field, mean, _) = nearest(heard, 12..=24, of, WENT, off).filter(|found| found.2 < near)?;
    Some(Made { field, mean, per: slope(&steps(heard, &all(heard, field), mean, of))? })
}

/// The number its pressure is told by, and the driver's by it.
fn pressure(heard: &VecDeque<Heard>) -> Option<(Hard, Curve)> {
    let of: Word = |said| (said.down && said.pressure < 1.0).then_some(said.pressure);
    let beside = |says: &[f64], mean: Mean| {
        let word = |nth| Some((mean.at(heard, nth, |nth| Some(says[nth]))?, heard[nth].said.as_ref().and_then(of)?));
        (0..heard.len()).filter_map(word).collect::<Vec<_>>()
    };
    let off = |says: &[f64], mean| {
        let words = beside(says, mean);
        let curve = Curve::through(&words)?;
        Some(on_the_whole(words.iter().map(|&(own, word)| curve.at(own) - word), 2.0 * AS_HARD))
    };
    let (field, mean, _) = nearest(heard, 8..=16, of, PRESSED, off).filter(|found| found.2 < AS_HARD)?;
    Some((Hard { field, mean }, Curve::through(&beside(&all(heard, field), mean))?))
}

/// Where of the first `many` reports what `down` says turns, and what to;
/// those it says nothing of passed by.
fn turns(many: usize, down: impl Fn(usize) -> Option<bool>) -> Vec<(usize, bool)> {
    let mut was = None;
    let mut turns = Vec::new();
    for nth in 0..many {
        let Some(is) = down(nth) else { continue };
        if was.replace(is).is_some_and(|was| was != is) {
            turns.push((nth, is));
        }
    }
    turns
}

/// The bit that turns as the pen lands and lifts: as often as the driver says
/// it does, and each time a few reports before — of two, the one that says it
/// first. ⚖️Only where the driver's words are heard: a pen draws in other
/// windows too, and says it there.
fn tip(heard: &VecDeque<Heard>) -> Option<Field> {
    let said = turns(heard.len(), |nth| heard[nth].said.map(|said| said.down));
    let mut last = None;
    let mut worded: Vec<bool> = (0..heard.len()).rev().map(|nth| {
        last = heard[nth].said.map(|_| nth).or(last);
        last.is_some_and(|last| last - nth <= FURTHEST)
    }).collect();
    worded.reverse();
    let early = |field: Field| {
        let on = |nth: usize| field.of(&heard[nth].report.bytes).map(|bit| bit == 1.0);
        let own = turns(heard.len(), |nth| on(nth).filter(|_| worded[nth]));
        let before = |(own, said): (&(usize, bool), &(usize, bool))| {
            (own.1 == said.1 && own.0 <= said.0 && said.0 - own.0 <= FURTHEST).then(|| said.0 - own.0)
        };
        let early = own.iter().zip(&said).map(before).sum::<Option<usize>>();
        early.filter(|_| own.len() == said.len() && said.len() > 1)
    };
    let bits = (0..bits(heard)).map(|from| Field { from, bits: 1 });
    bits.filter_map(|bit| Some((early(bit)?, bit))).max_by_key(|bit| bit.0).map(|bit| bit.1)
}

/// What a pointer's message says its pen did.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum Told {
    Landed,
    Went,
    Lifted,
}

/// What a stroke goes by.
#[derive(Clone, Copy, Debug, PartialEq)]
enum By {
    /// The reports: the number of the next to go, and the point that went
    /// last.
    Reports { next: u64, last: Place },
    /// The driver's words, from where they pass the point that went last: a
    /// report's, and its number.
    Words { past: Option<(u64, Place)> },
}

/// How many reports are kept: some seconds of a pen.
const KEPT: usize = 1500;
/// How many of the driver's words are heard before a form is looked for, and
/// before it is again.
const AGAIN: usize = 400;
/// How many of the driver's newest words the tablet is laid by: the middle one
/// of them, so that a word beside another's report lays nothing.
const LAID_BY: usize = 7;
/// How far a word may be from where its report foretells it, in pixels, and
/// how many in a row may be further before the form is let go of.
const ASTRAY: f64 = 2.0;
const TOO_MANY: usize = 16;

/// How far off a word's pressure is from what the form makes of its report,
/// where the driver makes it otherwise than the form has it. 🔬A form of a
/// quarter of 유저's morning on the Cintiq, held to all of it: 0.008 for 95 of
/// 100, 0.04 at the most where its words had been harder than any it was of,
/// and one of 5,036 at 0.08.
const BENT: f64 = 0.1;
/// How far a pen may go from one report to the next, in pixels: further is no
/// pen's going, and the driver's words have the line. ⚠️Mine:
/// 유저's quickest was 19 (4,700 px in a second).
const LEAP: f64 = 200.0;

/// How much of how far a [`Beside`] was off is left as of the next word.
const FADES: f64 = 0.8;
/// How much further off than the least a [`Beside`] is, in pixels, to be none
/// of the ways the words may go; and how near two of them lay the tablet for
/// it to be all one which it is.
const FURTHER: f64 = 1.2;
const ALL_ONE: f64 = 0.75;
/// How much nearer another way is to have a word, in pixels, for the tablet
/// not to be laid by it.
const NEARER: f64 = 0.2;
/// How much further off a word puts a way for each report that is from where
/// the word came, in pixels: less than any going of the pen's tells, and
/// enough that no words and reports that went unheard, one after another
/// under a slow hand, add up.
const HAIR: f64 = 0.3;

/// Where the tablet's nought is by the few newest words that lay it.
#[derive(Clone, Debug, Default)]
struct Laid(VecDeque<(f64, f64)>);

impl Laid {
    fn by(&mut self, nought: (f64, f64)) {
        if self.0.len() == LAID_BY {
            self.0.pop_front();
        }
        self.0.push_back(nought);
    }

    fn at(&self) -> Option<(f64, f64)> {
        Some((middle(self.0.iter().map(|at| at.0))?, middle(self.0.iter().map(|at| at.1))?))
    }

    /// Whether words enough laid it, for one that is another's not to.
    fn is_told(&self) -> bool {
        self.0.len() > LAID_BY / 2
    }
}

/// One way the driver's words may go beside the reports: each by the report
/// whose number is its own and `ahead`.
#[derive(Clone, Debug)]
struct Beside {
    ahead: i64,
    laid: Laid,
    /// How far the newest word had the tablet from where those before it did,
    /// and each of late.
    now: f64,
    off: f64,
    /// How far each word of late was from where it would have come.
    late: f64,
}

impl Beside {
    fn at(ahead: i64, off: f64) -> Self {
        Self { ahead, laid: Laid::default(), now: off, off, late: 0.0 }
    }

    fn whole(&self) -> f64 {
        self.off + self.late
    }
}

/// Whether the pen was away between the word `before` and `said`: it comes
/// back anywhere, and its driver may lay the tablet a little otherwise there.
fn rested(before: Option<Said>, said: Said) -> bool {
    before.is_none_or(|before| !before.down && said.micros - before.micros > A_REST)
}

/// Which report each of the driver's words is of.
///
/// 🚨THE DRIVER SAYS ONE WORD OF EACH REPORT, IN THEIR ORDER, and that is what
/// tells which is whose — never by how long after it one came. Either is late
/// as the PC is busy: 🔬a word came 0.3 ms after its report on a quiet one,
/// and 1.3 ms after, or up to 5, beside tests that ran — and Windows stamps
/// it before the app hears of the report (유저's own hand, 2026-12-26: not
/// one stroke of twelve went by its reports while they were told together by
/// when they came).
///
/// So all that is asked is how far ahead of a word's number its report's is.
/// 🚨IT IS THE ONE BY WHICH THE TABLET'S NOUGHT STANDS STILL: beside
/// another's report a word has the tablet as far off as the pen went between
/// the two, now this way and now that. Where the pen hardly goes it is all
/// one which it is.
#[derive(Clone, Debug, Default)]
struct Order {
    /// The ways it may be, one after another.
    besides: Vec<Beside>,
    /// The one it is, and where that lays the tablet; None till that is told.
    told: Option<(i64, Laid)>,
    /// How many words in a row were not where they were foretold.
    astray: usize,
}

impl Order {
    /// Lost, or its pen away since: which word is of which report is to be
    /// told by the words from here on.
    fn anew(&mut self) {
        self.told = None;
        self.besides.clear();
    }

    /// The next word came `about` so far from its report: where nothing says
    /// which is whose, it may be anything about that.
    fn turns_to(&mut self, about: i64) {
        if self.besides.is_empty() {
            self.besides = (about - REACH..=about + REACH).map(|ahead| Beside::at(ahead, 0.0)).collect();
        }
    }

    /// How far ahead the last it may be is.
    fn furthest(&self) -> i64 {
        self.besides.last().map_or(0, |last| last.ahead)
    }

    /// How far ahead of a word's number its report's is, where that is told.
    fn ahead(&self) -> Option<i64> {
        self.told.as_ref().map(|told| told.0)
    }

    /// Where the tablet's nought is on the screen, about where the pen is.
    fn nought(&self) -> Option<(f64, f64)> {
        self.told.as_ref()?.1.at()
    }

    /// The next word, which came `about` so far from its report, and `lays`
    /// the tablet's nought there if that is so far ahead.
    fn set(&mut self, about: i64, lays: impl Fn(i64) -> Option<(f64, f64)>) {
        let stands = self.nought();
        for beside in &mut self.besides {
            let Some(nought) = lays(beside.ahead) else { continue };
            let from = stands.or_else(|| beside.laid.at()).unwrap_or(nought);
            beside.now = apart(nought, from).sqrt().min(2.0 * ASTRAY);
            beside.off = beside.off * FADES + beside.now;
            beside.late = beside.late * FADES + HAIR * (beside.ahead - about).abs().min(REACH) as f64;
            beside.laid.by(nought);
        }
        let Some(least) = self.besides.iter().min_by(|one, other| one.whole().total_cmp(&other.whole())).cloned() else {
            return;
        };
        if self.told.is_some() {
            self.lay(&least);
            self.reach();
        } else if self.is_told(&least) {
            self.told = Some((least.ahead, least.laid));
            self.astray = 0;
        } else if least.laid.is_told() {
            self.strays(least.now >= ASTRAY);
        }
    }

    /// Lays the tablet by the word set last, beside the report `least` has it
    /// of: another than the last's where a word or a report went unheard.
    fn lay(&mut self, least: &Beside) {
        let Some((ahead, laid)) = &mut self.told else { return };
        *ahead = least.ahead;
        // Nor is it laid by a word that may be the next report's as well.
        let nearest = self.besides.iter().map(|beside| beside.now).fold(f64::MAX, f64::min);
        if least.now > nearest + NEARER {
            return;
        }
        let (Some(&nought), Some(stands)) = (least.laid.0.back(), laid.at()) else { return };
        let strays = apart(nought, stands) >= ASTRAY * ASTRAY;
        if !strays {
            laid.by(nought);
        }
        self.strays(strays);
    }

    /// As many ways to either side of the one it is, for as long as words and
    /// reports go unheard.
    fn reach(&mut self) {
        let Some(ahead) = self.ahead().filter(|ahead| ahead + REACH != self.furthest()) else { return };
        let most = self.besides.iter().map(Beside::whole).fold(0.0, f64::max);
        let had = std::mem::take(&mut self.besides);
        let beside = |ahead| {
            let had = had.iter().find(|beside| beside.ahead == ahead).cloned();
            had.unwrap_or_else(|| Beside::at(ahead, most))
        };
        self.besides = (ahead - REACH..=ahead + REACH).map(beside).collect();
    }

    /// Whether the word set last was not where it was foretold. A report that
    /// is not the pen's place puts as many out as the driver takes the mean
    /// of; more than any may, and all of it is told anew.
    fn strays(&mut self, does: bool) {
        self.astray = if does { self.astray + 1 } else { 0 };
        if does && self.astray.is_multiple_of(FURTHEST + 1) {
            self.anew();
        }
    }

    /// Whether it is `least` for certain: that has the tablet stand still, and
    /// each other has it further off, or as good as where this one does.
    fn is_told(&self, least: &Beside) -> bool {
        let is_no_other = |other: &Beside| {
            let near = |(other, one)| apart(other, one) < ALL_ONE * ALL_ONE;
            other.whole() > least.whole() + FURTHER || other.laid.at().zip(least.laid.at()).is_some_and(near)
        };
        least.laid.is_told() && least.off < FURTHER && self.besides.iter().all(is_no_other)
    }
}

/// How many words go together by when they came: so few that hardly any
/// report went unheard among them, so many that no few that came late are
/// beside another's.
const TOGETHER: usize = 48;

/// A report that is further from the one before than a pen goes.
struct Leap;

/// The way a pen's points come by the tablet's own reports.
#[derive(Debug, Default)]
pub(crate) struct Way {
    heard: VecDeque<Heard>,
    /// The number of the first of [`Self::heard`] among every report.
    first: u64,
    /// How many of the driver's words were heard since a form was looked for,
    /// and how many times one was in vain.
    since: usize,
    in_vain: u32,
    form: Option<Form>,
    /// The driver's words, and the number of the first of them among every
    /// word; and of the first not set beside its report yet.
    words: VecDeque<Said>,
    first_word: u64,
    unset: u64,
    /// Which report each is of, and where that lays the tablet.
    order: Order,
    /// How many of them in a row were as hard as the form has no report
    /// ([`BENT`]) — kept, once too many were, till the stroke ends.
    bent: usize,
    stroke: Option<By>,
    /// The number of the report after the last a stroke took.
    taken: u64,
    pub(crate) counts: Counts,
}

/// What became of the reports, for whoever reads the pen's workings: how far
/// a pen that is drawn by its driver's words got with its own.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub(crate) struct Counts {
    /// The reports heard, and the words of the driver's.
    pub(crate) reports: u64,
    pub(crate) words: u64,
    /// The times a form was looked for, and what the last look did not find.
    pub(crate) looks: u64,
    pub(crate) missing: Option<Missing>,
    /// The words told which report they are of, a form known.
    pub(crate) beside: u64,
    /// The times a form was found, and let go of.
    pub(crate) found: u64,
    pub(crate) lost: u64,
    /// The strokes that began by the reports; and the times one went over to
    /// the driver's words as those stopped, and to the reports.
    pub(crate) by_reports: u64,
    pub(crate) went_over: u64,
    pub(crate) came_back: u64,
}

impl Way {
    /// A report came.
    pub(crate) fn report(&mut self, report: Report) {
        self.counts.reports += 1;
        let run = self.heard.back().map_or(0, |before| {
            before.run + u64::from(report.micros - before.report.micros > A_REST)
        });
        self.heard.push_back(Heard { report, said: None, run });
        if self.heard.len() > KEPT {
            self.heard.pop_front();
            self.first += 1;
        }
    }

    /// Where a report of a number is in [`Self::heard`].
    fn nth(&self, number: u64) -> Option<usize> {
        usize::try_from(number.checked_sub(self.first)?).ok()
    }

    /// The number the next report is to have.
    fn next(&self) -> u64 {
        self.first + self.heard.len() as u64
    }

    /// What to look for a form in ([`learn`], off the thread that asks), where
    /// it is time to: what it finds is [`Self::looked`]'s.
    pub(crate) fn to_learn(&mut self) -> Option<VecDeque<Heard>> {
        // A line of reports that is no pen's is looked through seldomer and
        // seldomer.
        if self.form.is_some() || self.since < AGAIN << self.in_vain.min(5) {
            return None;
        }
        self.since = 0;
        self.in_vain += 1;
        self.counts.looks += 1;
        Some(self.by_when_they_came())
    }

    /// The reports, each with the word that came nearest to it: as many of
    /// them together, one right after another, as hardly any report went
    /// unheard among, so that no few that came late are beside another's.
    fn by_when_they_came(&self) -> VecDeque<Heard> {
        let mut heard = self.heard.clone();
        let words: Vec<(i64, Said)> = (0..).zip(self.words.iter().copied()).collect();
        let runs = words.chunk_by(|one, next| next.1.micros - one.1.micros <= A_REST);
        for few in runs.flat_map(|run| run.chunks(TOGETHER)) {
            let ahead = self.nearest_ahead(few);
            for &(nth, said) in few {
                if let Some(heard) = usize::try_from(nth + ahead).ok().and_then(|nth| heard.get_mut(nth)) {
                    heard.said = Some(said);
                }
            }
        }
        heard
    }

    /// How far ahead of its own number the report is that each of a `few`
    /// words came nearest to, on the whole.
    ///
    /// 🚨AND ONE FURTHER: a report is heard when the app gets to it, which may
    /// be after its word was stamped. A word beside a later report than its
    /// own is only made of some further back; beside an earlier one it would
    /// be made of what had not come.
    fn nearest_ahead(&self, few: &[(i64, Said)]) -> i64 {
        let Some(&(first, said)) = few.first() else { return 0 };
        let about = self.by(said.micros).map_or(0, |nth| nth as i64) - first;
        let off = |ahead: i64| {
            let apart = |&(nth, said): &(i64, Said)| {
                let report = usize::try_from(nth + ahead).ok().and_then(|nth| self.heard.get(nth));
                report.map_or(A_REST, |heard| (heard.report.micros - said.micros).abs().min(A_REST))
            };
            few.iter().map(apart).sum::<i64>()
        };
        (about - 2 * REACH..=about + 2 * REACH).min_by_key(|&ahead| off(ahead)).unwrap_or(about) + 1
    }

    /// What a look for a form came to.
    pub(crate) fn looked(&mut self, found: Result<Form, Missing>) {
        self.counts.missing = found.as_ref().err().copied();
        if let Ok(form) = found {
            self.form = Some(form);
            self.in_vain = 0;
            self.counts.found += 1;
        }
    }

    /// The form a run before found (own_kept.rs): gone by from here on, and
    /// held to the driver's words as one just found is — but where this run
    /// found one of its own, or let go of one.
    pub(crate) fn known(&mut self, form: Form) {
        if self.counts.found + self.counts.lost == 0 {
            self.form = Some(form);
        }
    }

    /// The driver's `words` of one message, the oldest first: the points its
    /// stroke has by the reports instead — none where the words are to be
    /// taken as they are.
    ///
    /// 🚨EACH REPORT GOES INTO THE LINE ONCE, WITH THE FIRST MESSAGE AFTER IT:
    /// a message with none since the last says the last point over, for its
    /// own is where the pen was before that.
    pub(crate) fn message(&mut self, words: &[Said], told: Told) -> Option<Vec<Place>> {
        for said in words {
            self.said(*said);
        }
        let newest = words.last()?;
        let points = match told {
            Told::Landed => self.landed(newest),
            Told::Went | Told::Lifted => self.went(words, newest),
        };
        if told == Told::Lifted {
            self.ended();
        }
        points
    }

    /// Takes `said`, one of the driver's: it is said over by a message of the
    /// same moment, and is one word.
    fn said(&mut self, said: Said) {
        if self.words.back().is_some_and(|last| said.micros <= last.micros) {
            return;
        }
        self.since += 1;
        self.counts.words += 1;
        self.words.push_back(said);
        if self.words.len() > KEPT {
            self.words.pop_front();
            self.first_word += 1;
        }
        self.sets();
    }

    /// Sets the words beside their reports, as many as have come — from the
    /// first there is, once a form is found: it is of them that it was, and
    /// they tell which is whose before the next stroke.
    fn sets(&mut self) {
        if self.form.is_none() {
            return;
        }
        self.unset = self.unset.max(self.first_word);
        while let Some(&said) = self.word(self.unset) {
            let number = self.unset as i64;
            let before = self.unset.checked_sub(1).and_then(|before| self.word(before)).copied();
            // 🚨Before anything is waited for: a stroke may begin with it, and
            // is not to be laid by what was so before the pen went.
            if rested(before, said) {
                self.order.anew();
            }
            // Which came nearest to it is told by one that came after it: the
            // last there is may be of before the pen went.
            if self.heard.back().is_none_or(|last| last.report.micros <= said.micros) {
                return;
            }
            let about = self.nearest_ahead(&[(0, said)]) + self.first as i64 - number;
            self.order.turns_to(about);
            if number + self.order.furthest() >= self.next() as i64 {
                return;
            }
            let mut order = std::mem::take(&mut self.order);
            order.set(about, |ahead| self.lays(&said, self.nth(u64::try_from(number + ahead).ok()?)?));
            self.counts.beside += u64::from(order.ahead().is_some());
            self.order = order;
            if let Some(nth) = self.order.ahead().and_then(|ahead| self.nth(u64::try_from(number + ahead).ok()?)) {
                self.presses(&said, nth);
            }
            self.unset += 1;
        }
    }

    /// Holds the form to how hard `said` has the pen, a word of the report at
    /// `nth`.
    ///
    /// ⚠️ITS USER SETS HOW HARD IS HARD, and may set it otherwise at any time —
    /// between two runs of the app as within one.
    fn presses(&mut self, said: &Said, nth: usize) {
        let Some(form) = self.form.as_ref().filter(|_| said.down && self.bent < TOO_MANY) else { return };
        let says = |nth: usize| form.pressure.field.of(&self.heard.get(nth)?.report.bytes);
        let Some(own) = form.pressure.mean.at(&self.heard, nth, says) else { return };
        let off = (form.curve.at(own).clamp(0.0, 1.0) - said.pressure).abs();
        self.bent = if off > BENT { self.bent + 1 } else { 0 };
    }

    /// The word of a number; None where it is not kept.
    fn word(&self, number: u64) -> Option<&Said> {
        self.words.get(usize::try_from(number.checked_sub(self.first_word)?).ok()?)
    }

    /// The last report that came by `micros`.
    fn by(&self, micros: i64) -> Option<usize> {
        self.heard.partition_point(|heard| heard.report.micros <= micros).checked_sub(1)
    }

    /// The number of the report `said` is of: by the order they go in, or
    /// till that is told by when it came.
    fn answered(&self, said: &Said) -> u64 {
        let number = self.first_word + self.words.partition_point(|word| word.micros < said.micros) as u64;
        let by_order = self.order.ahead().and_then(|ahead| u64::try_from(number as i64 + ahead).ok());
        by_order.unwrap_or_else(|| self.first + self.by(said.micros).unwrap_or(0) as u64)
    }

    /// Where the driver laid the tablet's nought, if `said` answers the report
    /// at `nth`.
    fn lays(&self, said: &Said, nth: usize) -> Option<(f64, f64)> {
        let form = self.form.as_ref()?;
        let along = |made: &Made| {
            let says = |nth: usize| made.field.of(&self.heard[nth].report.bytes);
            Some(made.per * made.mean.at(&self.heard, nth, says)?)
        };
        Some((said.at.0 - along(&form.across)?, said.at.1 - along(&form.down)?))
    }

    /// Where the report of a number has the pen; None where it has it off the
    /// glass.
    fn place(&self, number: u64) -> Option<Place> {
        let (form, nought) = (self.form.as_ref()?, self.order.nought()?);
        let report = &self.heard.get(self.nth(number)?)?.report;
        let along = |made: &Made| Some(made.per * made.field.of(&report.bytes)?);
        if form.tip.of(&report.bytes)? != 1.0 {
            return None;
        }
        Some(Place {
            micros: report.micros,
            at: (nought.0 + along(&form.across)?, nought.1 + along(&form.down)?),
            pressure: form.curve.at(form.pressure.field.of(&report.bytes)?).clamp(0.0, 1.0),
        })
    }

    /// The pen landed, by the driver's word: the stroke is the reports from the
    /// one whose pressure that word was made of, two before it on the Cintiq.
    ///
    /// ⚖️How hard a landing is is the driver's to say, as its user set it: a
    /// report before that one may say the pen is on the glass already.
    fn landed(&mut self, said: &Said) -> Option<Vec<Place>> {
        let landing = self.landing(said);
        let Some((number, place)) = landing else {
            self.stroke = Some(By::Words { past: None });
            return None;
        };
        self.counts.by_reports += 1;
        self.takes(number + 1, place);
        // A press is one point: the rest goes with the message after it.
        Some(vec![place])
    }

    fn landing(&self, said: &Said) -> Option<(u64, Place)> {
        let past = self.form.as_ref()?.pressure.mean.past as u64;
        let from = self.answered(said).saturating_sub(past).max(self.taken);
        (from..self.next()).find_map(|number| Some((number, self.place(number)?)))
    }

    /// The pen went, or lifted.
    fn went(&mut self, words: &[Said], newest: &Said) -> Option<Vec<Place>> {
        let (next, last) = match self.stroke? {
            By::Reports { next, last } => (next, last),
            By::Words { past } => return self.by_words(words, newest, past),
        };
        let onward = self.onward(next, last.at);
        if let Ok([.., last]) = onward.as_deref() {
            self.takes(next + onward.as_ref().map_or(0, Vec::len) as u64, *last);
            return onward.ok();
        }
        if onward.is_ok() && !self.left_behind(next, newest) {
            return Some(vec![last]);
        }
        self.counts.went_over += 1;
        Some(self.past(words, (next - 1, last)))
    }

    /// The line has every report before the one of `next`, whose `last` that
    /// is.
    fn takes(&mut self, next: u64, last: Place) {
        self.taken = next;
        self.stroke = Some(By::Reports { next, last });
    }

    /// The reports from `next` on, as long as they have the pen on the glass;
    /// an error where one goes further than a pen does, from `at` on.
    fn onward(&self, next: u64, mut at: (f64, f64)) -> Result<Vec<Place>, Leap> {
        let mut points = Vec::new();
        for point in (next..self.next()).map_while(|number| self.place(number)) {
            if apart(point.at, at) > LEAP * LEAP {
                return Err(Leap);
            }
            at = point.at;
            points.push(point);
        }
        Ok(points)
    }

    /// Whether the driver's `newest` word is past the line, whose next report
    /// is `next`: that has not come though the driver made its word of later
    /// ones, or has the pen off the glass still while the driver has it on. Or
    /// which report that word is of is not told any more.
    ///
    /// ⚖️One that is late by less than the driver is behind is waited for: the
    /// word has nothing for the line that is not in it.
    fn left_behind(&self, next: u64, newest: &Said) -> bool {
        let past = |form: &Form| {
            let behind = form.across.mean.twice_behind().max(form.pressure.mean.twice_behind());
            2 * self.answered(newest) > 2 * next + behind
        };
        newest.down && (self.order.ahead().is_none() || self.form.as_ref().is_none_or(past))
    }

    /// Those of `words` whose place is past `last`, a report's of a number;
    /// that over of none. The driver says again what went already, for as long
    /// as it is behind.
    fn past(&mut self, words: &[Said], last: (u64, Place)) -> Vec<Place> {
        let behind = self.form.as_ref().map_or(0, |form| form.across.mean.twice_behind());
        let past = |said: &&Said| 2 * self.answered(said) > 2 * last.0 + behind;
        let points: Vec<Place> = words.iter().filter(past).map(Said::place).collect();
        let still = points.is_empty();
        self.stroke = Some(By::Words { past: still.then_some(last) });
        if still { vec![last.1] } else { points }
    }

    /// A message of a stroke that goes by the driver's words: those `past` a
    /// point of a report's, and once its newest is a report's for certain the
    /// reports further than it. A line goes over and back with no step in it:
    /// the driver's own word is what the reports are laid by.
    fn by_words(&mut self, words: &[Said], newest: &Said, past: Option<(u64, Place)>) -> Option<Vec<Place>> {
        let further = self.further(newest);
        if further.is_empty() {
            return past.map(|last| self.past(words, last));
        }
        let mut points = past.map_or_else(|| words.iter().map(Said::place).collect(), |last| self.past(words, last));
        // A word is stamped when it was said, of a place some reports old.
        let said = points.last().map_or(i64::MIN, |last| last.micros);
        points.extend(further.iter().map(|point| Place { micros: point.micros.max(said), ..*point }));
        self.counts.came_back += 1;
        self.takes(self.next(), *points.last()?);
        Some(points)
    }

    /// The reports the pen went on by since where `newest` has it: all that
    /// came; none where which it answers is not told.
    fn further(&self, newest: &Said) -> Vec<Place> {
        let of = || {
            let mean = self.form.as_ref()?.across.mean;
            // The first past the middle of those it is the mean of.
            let next = (self.answered(newest) + 1).checked_sub((mean.past + mean.of / 2) as u64)?.max(self.taken);
            let points = self.onward(next, newest.at).ok()?;
            (next + points.len() as u64 == self.next()).then_some(points)
        };
        of().unwrap_or_default()
    }

    /// The stroke is over: a form whose words went astray is let go of here,
    /// and no sooner — a line is of one form —, with all that was heard under
    /// it: the next is told by what is said from here on.
    fn ended(&mut self) {
        self.stroke = None;
        if self.order.astray >= TOO_MANY || self.bent >= TOO_MANY {
            *self = Self { counts: self.counts, ..Self::default() };
            self.counts.lost += 1;
        }
    }
}

/// Which line of reports one is of: the device's, the number its first byte
/// is — by HID, which of the device's reports it is — and how long it is.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) struct Line {
    pub(crate) device: isize,
    pub(crate) id: u8,
    pub(crate) long: usize,
}

/// How many lines of reports are heard: a tablet has one for its pen, and
/// some for its keys and its glass.
const LINES: usize = 8;

/// Every line of a tablet's own reports, and the way each may be the pen's.
#[derive(Debug, Default)]
pub(crate) struct Ways {
    ways: Vec<(Line, Way)>,
    /// The one the stroke goes by, from where it first gave a point.
    by: Option<Line>,
    strokes: u64,
}

impl Ways {
    pub(crate) fn report(&mut self, device: isize, report: Report) {
        let line = Line { device, id: report.bytes.first().copied().unwrap_or(0), long: report.bytes.len() };
        if let Some(way) = self.way(line) {
            way.report(report);
        }
    }

    /// The way of `line`, a new one where nothing was heard of it; None past
    /// as many as are heard.
    fn way(&mut self, line: Line) -> Option<&mut Way> {
        let nth = self.ways.iter().position(|way| way.0 == line).unwrap_or(self.ways.len());
        if nth == LINES {
            return None;
        }
        if nth == self.ways.len() {
            self.ways.push((line, Way::default()));
        }
        Some(&mut self.ways[nth].1)
    }

    /// [`Way::known`], of `line`.
    pub(crate) fn known(&mut self, line: Line, form: Form) {
        if let Some(way) = self.way(line) {
            way.known(form);
        }
    }

    /// [`Way::message`], by the one line the stroke is of.
    pub(crate) fn message(&mut self, words: &[Said], told: Told) -> Option<Vec<Place>> {
        if told == Told::Landed {
            self.by = None;
            self.strokes += 1;
        }
        let mut points = None;
        for (line, way) in &mut self.ways {
            let own = way.message(words, told);
            if own.is_some() && self.by.is_none_or(|by| by == *line) {
                self.by = Some(*line);
                points = own;
            }
        }
        points
    }

    /// Each line it is time to look for a form in, to be looked through off
    /// the thread that asks.
    pub(crate) fn to_learn(&mut self) -> Vec<(Line, VecDeque<Heard>)> {
        self.ways.iter_mut().filter_map(|(line, way)| Some((*line, way.to_learn()?))).collect()
    }

    pub(crate) fn looked(&mut self, line: Line, found: Result<Form, Missing>) {
        if let Some((_, way)) = self.ways.iter_mut().find(|way| way.0 == line) {
            way.looked(found);
        }
    }

    /// The strokes heard of, and what became of the reports of every line:
    /// what is missing is what the one that came furthest misses, and the
    /// driver's words are every line's.
    pub(crate) fn counts(&self) -> (u64, Counts) {
        let every = self.ways.iter().map(|way| way.1.counts);
        let sum = every.fold(Counts::default(), |sum, of| Counts {
            reports: sum.reports + of.reports,
            words: sum.words.max(of.words),
            looks: sum.looks + of.looks,
            missing: sum.missing.max(of.missing),
            beside: sum.beside + of.beside,
            found: sum.found + of.found,
            lost: sum.lost + of.lost,
            by_reports: sum.by_reports + of.by_reports,
            went_over: sum.went_over + of.went_over,
            came_back: sum.came_back + of.came_back,
        });
        (self.strokes, sum)
    }
}
