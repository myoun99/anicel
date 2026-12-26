//! THE TABLET'S OWN REPORTS: where the pen is, before its driver has smoothed
//! it (card a-real-pens-line-trails-more-than-a-mouses, 2026-12-26).
//!
//! 🗣️유저 2026-12-26: 「마우스는 굉장히 빠른데 필압있어서 그런지 펜은 꽤
//! 느리거든?」 · 「우리는 그런거조차 극복해서 펜을 1자리ms대로 가고싶긴해. 뭐든
//! 극한으로해서」. 🔬A Cintiq under 유저's hand (검증/메인PC, thirty lines):
//! the tablet reports every 4 ms in a form of its maker's own, and its driver
//! answers each a millisecond later with the pen's report Windows makes a
//! pointer of — whose place is the plain mean of the last FOUR of the
//! tablet's (what is left over is the driver's own rounding: 0.074 px of
//! 0.077), and whose pressure is the tablet's of two reports before. Every
//! program that hears the pen of Windows, or of Wintab, draws that much
//! behind it: 7 ms, and a landing 10 ms late. And the mean takes nothing off
//! that the eye would see: the tablet's own place shakes 0.027 px from one
//! report to the next under a slow hand, the driver's 0.043.
//!
//! So a stroke's points are taken of the tablet's reports: the same points,
//! each where the pen was as its message came. ⛔NONE IS MADE UP (유저 12-14,
//! 예측 없음): each is a place the tablet said, and none is drawn over again
//! elsewhere.
//!
//! 🚨THE DRIVER'S PLACE IS WHAT IT IS LAID BY. The driver lays the tablet on
//! the screen as its user set the pen to — up to 5 px off a straight line on
//! that Cintiq, otherwise in every corner. So where the
//! tablet's nought is on the screen is told by the driver's newest words, each
//! less the four reports it was made of, and a report's place from there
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
    fn all() -> impl Iterator<Item = Self> {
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
pub(crate) struct Curve(Vec<(f64, f64)>);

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

    pub(crate) fn at(&self, x: f64) -> f64 {
        let line = &self.0;
        let after = line.partition_point(|knot| knot.0 < x).clamp(1, line.len() - 1);
        let ((x0, y0), (x1, y1)) = (line[after - 1], line[after]);
        y0 + (x - x0) / (x1 - x0) * (y1 - y0)
    }
}

/// A report, and the driver's word that answered it — None where which did is
/// not certain.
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

/// The form of the reports `heard`, the oldest first, by what the driver said
/// of them; None where there is too little to tell it by, or it is not found
/// whole.
pub(crate) fn learn(heard: &VecDeque<Heard>) -> Option<Form> {
    let across = place(heard, |said| Some(said.at.0))?;
    let down = place(heard, |said| Some(said.at.1))?;
    let (pressure, curve) = pressure(heard)?;
    Some(Form { across, down, pressure, curve, tip: tip(heard)? })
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
    let whole = bits(heard);
    let mut best: Option<(Field, Mean, f64)> = None;
    for from in 0..whole {
        let runs = long.clone().rev().filter(|bits| from + bits <= whole).map(|bits| Field { from, bits });
        let Some((field, says)) = runs.map(|field| (field, all(heard, field))).find(|run| goes(&run.1)) else {
            continue;
        };
        for mean in Mean::all() {
            let Some(off) = off(&says, mean) else { continue };
            if best.is_none_or(|best| off < best.2) {
                best = Some((field, mean, off));
            }
        }
    }
    best
}

/// The number the pen's place is told by, where `of` is that of the driver's
/// word: by its steps.
fn place(heard: &VecDeque<Heard>, of: Word) -> Option<Made> {
    let off = |says: &[f64], mean| {
        let steps = steps(heard, says, mean, of);
        let per = slope(&steps)?;
        Some(on_the_whole(steps.iter().map(|&(own, word)| per * own - word), 2.0 * NEAR))
    };
    let (field, mean, _) = nearest(heard, 12..=24, of, WENT, off).filter(|found| found.2 < NEAR)?;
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
    /// The driver's words, from where they pass the point that went last.
    Words { past: Option<Place> },
}

/// How many reports are kept: some seconds of a pen.
const KEPT: usize = 1500;
/// How many of the driver's words are heard before a form is looked for, and
/// before it is again.
const AGAIN: usize = 400;
/// How long after a report the driver's word of it comes at the most, and how
/// long before that report no other came, in microseconds, where the two are
/// told together by when they came. 🔬The Cintiq's comes 0.36 ± 0.06 ms after;
/// but reports are heard late at times, three or four at once, and a word
/// beside those is beside another's.
const ANSWERED: i64 = 1_500;
const ALONE: i64 = 2_500;
/// How many of the driver's newest words the tablet is laid by: the middle one
/// of them, so that a word beside another's report lays nothing.
const LAID_BY: usize = 7;
/// How far a word may be from where its report foretells it, in pixels, and
/// how many in a row may be further before the form is let go of.
const ASTRAY: f64 = 2.0;
const TOO_MANY: usize = 16;
/// How far a pen may go from one report to the next, in pixels: further is no
/// pen's going, and the driver's words have the line. ⚠️Mine:
/// 유저's quickest was 19 (4,700 px in a second).
const LEAP: f64 = 200.0;

/// How many of `words` came after `last`, a report's point.
fn after(words: &[Said], last: Place) -> usize {
    words.iter().filter(|said| said.micros > last.micros).count()
}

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
    /// Where the driver laid the tablet's nought by its newest words
    /// ([`LAID_BY`]), those of the run of reports the pen is in.
    laid: VecDeque<(f64, f64)>,
    run: u64,
    /// How many words in a row were not where they were foretold.
    astray: usize,
    stroke: Option<By>,
    /// The number of the report after the last a stroke took, and how many
    /// words of the driver's came since that one.
    taken: u64,
    since_taken: usize,
    pub(crate) counts: Counts,
}

/// What became of the reports, for whoever reads the pen's workings.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub(crate) struct Counts {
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
    /// it is time to: what it finds is [`Self::found`]'s.
    pub(crate) fn to_learn(&mut self) -> Option<VecDeque<Heard>> {
        // A line of reports that is no pen's is looked through seldomer and
        // seldomer.
        if self.form.is_some() || self.since < AGAIN << self.in_vain.min(5) {
            return None;
        }
        self.since = 0;
        self.in_vain += 1;
        Some(self.heard.clone())
    }

    pub(crate) fn found(&mut self, form: Form) {
        self.form = Some(form);
        self.in_vain = 0;
        self.counts.found += 1;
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

    /// Puts `said` beside the report it answers, and lays the tablet by it.
    fn said(&mut self, said: Said) {
        self.since += 1;
        let Some(nth) = self.answered(&said) else {
            return;
        };
        self.heard[nth].said = Some(said);
        let Some(laid) = self.lays(&said, nth) else {
            return;
        };
        // After a rest the pen may be anywhere, laid otherwise there.
        if self.run != self.heard[nth].run {
            self.run = self.heard[nth].run;
            self.laid.clear();
        }
        let as_foretold = self.nought().is_none_or(|nought| apart(laid, nought) < ASTRAY * ASTRAY);
        self.astray = if as_foretold { 0 } else { self.astray + 1 };
        // A report that is not the pen's place puts as many words out as the
        // driver takes the mean of; more than any may, and it is laid anew.
        if (1..=FURTHEST).contains(&self.astray) {
            return;
        }
        if self.laid.len() == LAID_BY {
            self.laid.pop_front();
        }
        self.laid.push_back(laid);
    }

    /// The last report that came by `micros`.
    fn by(&self, micros: i64) -> Option<usize> {
        self.heard.partition_point(|heard| heard.report.micros <= micros).checked_sub(1)
    }

    /// The report `said` answers, by when both came; None where that does not
    /// tell it.
    fn answered(&self, said: &Said) -> Option<usize> {
        let nth = self.by(said.micros)?;
        let came = self.heard[nth].report.micros;
        let alone = nth.checked_sub(1).is_none_or(|before| came - self.heard[before].report.micros > ALONE);
        (alone && said.micros - came <= ANSWERED).then_some(nth)
    }

    /// Whether words enough laid the tablet, for one that is another's not to.
    fn is_laid(&self) -> bool {
        self.laid.len() > LAID_BY / 2
    }

    /// Where the tablet's nought is on the screen, about where the pen is.
    fn nought(&self) -> Option<(f64, f64)> {
        Some((middle(self.laid.iter().map(|laid| laid.0))?, middle(self.laid.iter().map(|laid| laid.1))?))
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
        let (form, nought) = (self.form.as_ref()?, self.nought()?);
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
        self.takes(number + 1, place, &[*said]);
        // A press is one point: the rest goes with the message after it.
        Some(vec![place])
    }

    fn landing(&self, said: &Said) -> Option<(u64, Place)> {
        let past = self.form.as_ref().filter(|_| self.is_laid())?.pressure.mean.past;
        let newest = self.by(said.micros)?;
        if said.micros - self.heard[newest].report.micros > A_REST {
            return None;
        }
        let certain = self.answered(said).is_some();
        let back = |many: usize| (self.first + newest.saturating_sub(many) as u64).max(self.taken);
        let to = self.first + newest as u64;
        let on = |from: u64| (from..=to).filter_map(|number| Some((number, self.place(number)?)));
        if certain {
            return on(back(past)).next();
        }
        // Several came at once: the one that is as hard as the driver says.
        let off = |place: &Place| (place.pressure - said.pressure).abs();
        on(back(past + FURTHEST)).min_by(|one, other| off(&one.1).total_cmp(&off(&other.1)))
    }

    /// The pen went, or lifted.
    fn went(&mut self, words: &[Said], newest: &Said) -> Option<Vec<Place>> {
        let (next, last) = match self.stroke? {
            By::Reports { next, last } => (next, last),
            By::Words { past } => return self.by_words(words, newest, past),
        };
        let onward = self.onward(next, last.at);
        if let Ok([.., last]) = onward.as_deref() {
            self.takes(next + onward.as_ref().map_or(0, Vec::len) as u64, *last, words);
            return onward.ok();
        }
        self.since_taken += after(words, last);
        if onward.is_ok() && !self.left_behind(next, newest) {
            return Some(vec![last]);
        }
        self.counts.went_over += 1;
        Some(self.past(words, last))
    }

    /// The line has every report before the one of `next`, whose `last` that
    /// is; with the `words` of a message.
    fn takes(&mut self, next: u64, last: Place, words: &[Said]) {
        self.taken = next;
        self.since_taken = after(words, last);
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
    /// is `next`: that has not come though its word has, or has the pen off
    /// the glass still while the driver has it on.
    fn left_behind(&self, next: u64, newest: &Said) -> bool {
        let nth = self.nth(next).map(|nth| nth.min(self.heard.len().saturating_sub(1)));
        let came = nth.and_then(|nth| self.heard.get(nth)).map_or(i64::MIN, |heard| heard.report.micros);
        newest.down && self.form.as_ref().is_none_or(|form| {
            let behind = self.behind(form.across.mean).max(self.behind(form.pressure.mean));
            newest.micros - behind > came
        })
    }

    /// Those of `words` whose place is past `last`, a report's; `last` over of
    /// none. The driver says again what went already, for as long as it is
    /// behind: both by when it says it, and by how many it said since — a word
    /// may be late too.
    fn past(&mut self, words: &[Said], last: Place) -> Vec<Place> {
        let mean = self.form.as_ref().map_or(Mean { of: 1, past: 0 }, |form| form.across.mean);
        let behind = self.behind(mean);
        let before = self.since_taken.saturating_sub(words.len());
        let past = |&(nth, said): &(usize, &Said)| {
            said.micros - behind > last.micros && before + nth >= mean.past + mean.of.div_ceil(2)
        };
        let points: Vec<Place> = words.iter().enumerate().filter(past).map(|(_, said)| said.place()).collect();
        let still = points.is_empty();
        self.stroke = Some(By::Words { past: still.then_some(last) });
        if still { vec![last] } else { points }
    }

    /// A message of a stroke that goes by the driver's words: those `past` a
    /// point of a report's, and once its newest is a report's for certain the
    /// reports further than it. A line goes over and back with no step in it:
    /// the driver's own word is what the reports are laid by.
    fn by_words(&mut self, words: &[Said], newest: &Said, past: Option<Place>) -> Option<Vec<Place>> {
        self.since_taken += past.map_or(0, |last| after(words, last));
        let further = self.further(newest);
        if further.is_empty() {
            return past.map(|last| self.past(words, last));
        }
        let mut points = past.map_or_else(|| words.iter().map(Said::place).collect(), |last| self.past(words, last));
        // A word is stamped when it was said, of a place some reports old.
        let said = points.last().map_or(i64::MIN, |last| last.micros);
        points.extend(further.iter().map(|point| Place { micros: point.micros.max(said), ..*point }));
        self.counts.came_back += 1;
        self.takes(self.next(), *points.last()?, words);
        Some(points)
    }

    /// The reports the pen went on by since where `newest` has it: all that
    /// came; none where which it answers is not certain.
    fn further(&self, newest: &Said) -> Vec<Place> {
        let of = || {
            let mean = self.form.as_ref()?.across.mean;
            let answered = self.first + self.answered(newest).filter(|_| self.is_laid())? as u64;
            // The first past the middle of those it is the mean of.
            let next = (answered + 1).checked_sub((mean.past + mean.of / 2) as u64)?.max(self.taken);
            let points = self.onward(next, newest.at).ok()?;
            (next + points.len() as u64 == self.next()).then_some(points)
        };
        of().unwrap_or_default()
    }

    /// How far `mean` of the reports is behind the newest, in microseconds, at
    /// the pace they came last.
    fn behind(&self, mean: Mean) -> i64 {
        let last = self.heard.iter().rev().take(FURTHEST).map(|heard| heard.report.micros);
        let (first, newest) = (last.clone().min().unwrap_or(0), last.max().unwrap_or(0));
        (newest - first) * (2 * mean.past + mean.of - 1) as i64 / (2 * (FURTHEST - 1)) as i64
    }

    /// The stroke is over: a form whose words went astray is let go of here,
    /// and no sooner — a line is of one form —, with every report heard
    /// under it: the next is told by what is said from here on.
    fn ended(&mut self) {
        self.stroke = None;
        if self.astray >= TOO_MANY {
            self.form = None;
            self.laid.clear();
            (self.astray, self.since) = (0, 0);
            (self.first, self.taken) = (self.next(), self.next());
            self.heard.clear();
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
        let nth = self.ways.iter().position(|way| way.0 == line).unwrap_or(self.ways.len());
        if nth == LINES {
            return;
        }
        if nth == self.ways.len() {
            self.ways.push((line, Way::default()));
        }
        self.ways[nth].1.report(report);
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

    pub(crate) fn found(&mut self, line: Line, form: Form) {
        if let Some((_, way)) = self.ways.iter_mut().find(|way| way.0 == line) {
            way.found(form);
        }
    }

    /// The strokes heard of, and what became of the reports of every line.
    pub(crate) fn counts(&self) -> (u64, Counts) {
        let every = self.ways.iter().map(|way| way.1.counts);
        let sum = every.fold(Counts::default(), |sum, of| Counts {
            found: sum.found + of.found,
            lost: sum.lost + of.lost,
            by_reports: sum.by_reports + of.by_reports,
            went_over: sum.went_over + of.went_over,
            came_back: sum.came_back + of.came_back,
        });
        (self.strokes, sum)
    }
}
