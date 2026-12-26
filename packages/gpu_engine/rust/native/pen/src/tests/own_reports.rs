//! The tablet's own reports found out and drawn by (own_reports.rs), on a
//! tablet and a driver made up here to what 검증/메인PC measured of the
//! Cintiq's (card a-real-pens-line-trails-more-than-a-mouses): a report every
//! 4 ms, a word of the driver's of each, its place the mean of four and its
//! pressure and landing two reports late.

use std::collections::VecDeque;
use std::sync::LazyLock;

use crate::own_reports::{
    Counts, Curve, Field, Form, Heard, Line, Mean, Missing, Place, Report, Said, Told, Way, Ways, learn,
};

/// Where a hand has the pen as one report goes: in the tablet's own counts,
/// how hard of 8191, and whether it is on the glass.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(super) struct Hand {
    x: f64,
    y: f64,
    pub(super) hard: f64,
    pub(super) on: bool,
}

/// What a driver makes of a tablet's reports.
#[derive(Clone, Copy, Debug)]
pub(super) struct Driver {
    place: Mean,
    pressure: Mean,
    /// The screen's pixels a count is, across and down.
    per: (f64, f64),
    /// Where it lays the tablet's nought.
    from: (f64, f64),
    /// How hard is on the glass.
    lands_at: f64,
    /// How its user has the pen bent: hard, to this power.
    bend: f64,
}

pub(super) const CINTIQ: Driver = Driver {
    place: Mean { of: 4, past: 0 },
    pressure: Mean { of: 1, past: 2 },
    per: (0.0241, 0.0240),
    from: (-2560.0, 300.0),
    lands_at: 1.0,
    bend: 0.8,
};

/// How long there is between two reports, and from one to the driver's word.
pub(super) const EVERY: i64 = 4_000;
const WORD: i64 = 1_000;

/// A report of the tablet's: a number of its own, what else it says of the
/// pen, and the pen.
pub(super) fn report(nth: usize, hand: Hand) -> Vec<u8> {
    let (x, y, hard) = (hand.x.round() as u32, hand.y.round() as u32, hand.hard.round() as u16);
    let mut bytes = vec![0x10, 0x81, (nth % 7) as u8, u8::from(hand.on) | 0x20];
    bytes.extend(&x.to_le_bytes()[..3]);
    bytes.extend(&y.to_le_bytes()[..3]);
    bytes.extend(hard.to_le_bytes());
    bytes.extend([(nth * 37 % 251) as u8, (nth / 3 % 5) as u8, 0, 0]);
    bytes
}

/// A hand that hovers, then draws for `long` reports, then lifts, `times`
/// times over: round and round, never quite the same, harder and softer.
pub(super) fn draws(times: usize, long: usize) -> Vec<Hand> {
    let (over, whole) = (40, 40 + long);
    let hand = |nth: usize| {
        let (at, t) = (nth % whole, nth as f64 * 0.004);
        let on = at >= over;
        let part = (at.saturating_sub(over)) as f64 / long as f64;
        Hand {
            x: 60_000.0 + 30_000.0 * (t * 5.1).sin() + 9_000.0 * (t * 13.7).cos(),
            y: 30_000.0 + 17_000.0 * (t * 6.3).cos() + 5_000.0 * (t * 17.1).sin(),
            hard: if on { 200.0 + 6_000.0 * (part * 3.0).sin().abs() } else { 0.0 },
            on,
        }
    };
    (0..times * whole + over).map(hand).collect()
}

impl Driver {
    /// Its word of the report at `nth` of `hands`; None of the first few.
    pub(super) fn word(&self, hands: &[Hand], nth: usize) -> Option<Said> {
        let mean = |of: Mean, what: fn(&Hand) -> f64| {
            let end = (nth + 1).checked_sub(of.past)?;
            let of = hands.get(end.checked_sub(of.of)?..end)?;
            Some(of.iter().map(|hand| what(hand).round()).sum::<f64>() / of.len() as f64)
        };
        // Its own rounding, on a screen among others.
        let steps = |at: f64, step: f64| (at / step).round() * step;
        let (x, y) = (mean(self.place, |hand| hand.x)?, mean(self.place, |hand| hand.y)?);
        let hard = mean(self.pressure, |hand| hand.hard)?;
        let pressure = (hard / 8191.0).powf(self.bend);
        let at = (steps(self.from.0 + self.per.0 * x, 0.19), steps(self.from.1 + self.per.1 * y, 0.09));
        let (micros, down) = (nth as i64 * EVERY + WORD, hard >= self.lands_at);
        Some(Said { micros, at, pressure: if down { pressure } else { 0.0 }, down })
    }

    /// Where it would lay `hand`, were it to say it at once.
    pub(super) fn at_once(&self, hand: Hand) -> (f64, f64) {
        (self.from.0 + self.per.0 * hand.x, self.from.1 + self.per.1 * hand.y)
    }
}

/// A way that hears `hands` reported and `driver`'s words of them, each
/// message as it comes.
struct Played {
    way: Way,
    driver: Driver,
    hands: Vec<Hand>,
    nth: usize,
    down: bool,
    /// When the last report came, and when each was heard
    /// ([`Self::heard_by`]).
    clock: i64,
    came: Vec<(i64, usize)>,
}

/// The Cintiq's form, of its words as a way sets them beside its reports.
pub(super) static FORM: LazyLock<Form> = LazyLock::new(|| {
    let (mut way, hands) = (Way::default(), draws(2, 200));
    for (nth, &hand) in hands.iter().enumerate() {
        way.report(Report { micros: nth as i64 * EVERY, bytes: report(nth, hand) });
        CINTIQ.word(&hands, nth).map(|said| way.message(&[said], Told::Went));
    }
    learn(&way.to_learn().expect("words enough")).expect("found")
});

/// What one message put into a line: what it told, and the points — none
/// where the driver's word is its own.
type Message = (Told, Said, Option<Vec<Place>>);

impl Played {
    fn new(driver: Driver) -> Self {
        Self { way: Way::default(), driver, hands: Vec::new(), nth: 0, down: false, clock: 0, came: Vec::new() }
    }

    fn report(&mut self) {
        let bytes = report(self.nth, self.hands[self.nth]);
        self.way.report(Report { micros: self.nth as i64 * EVERY, bytes });
        self.nth += 1;
    }

    fn word(&mut self, nth: usize) -> Option<Message> {
        let said = self.driver.word(&self.hands, nth)?;
        Some(self.says(&[said]))
    }

    /// One message, of `words`.
    fn says(&mut self, words: &[Said]) -> Message {
        let said = *words.last().expect("a word");
        let told = match (self.down, said.down) {
            (false, true) => Told::Landed,
            (true, false) => Told::Lifted,
            _ => Told::Went,
        };
        self.down = said.down;
        (told, said, self.way.message(words, told))
    }

    /// Plays `hands` on, a form learnt as soon as one is asked for.
    fn play(&mut self, hands: &[Hand]) -> Vec<Message> {
        let from = self.nth;
        self.hands.extend(hands);
        (from..self.hands.len()).filter_map(|nth| {
            self.report();
            let message = self.word(nth);
            if let Some(heard) = self.way.to_learn() {
                self.way.looked(learn(&heard));
            }
            message
        }).collect()
    }

    /// One that knows the Cintiq's form, the pen over its glass.
    fn taught() -> Self {
        let mut played = Self::new(CINTIQ);
        played.way.looked(Ok(FORM.clone()));
        played.play(&draws(1, 90)[..30]);
        played
    }

    /// The strokes `messages` drew, each by its points — the driver's word
    /// itself where it has none.
    fn strokes(messages: &[Message]) -> Vec<Vec<Place>> {
        let mut strokes = Vec::new();
        for (told, said, points) in messages {
            if *told == Told::Landed {
                strokes.push(Vec::new());
            }
            let word = |said: &Said| Place { micros: said.micros, at: said.at, pressure: said.pressure };
            if let Some(stroke) = strokes.last_mut().filter(|_| said.down || points.is_some()) {
                stroke.extend(points.clone().unwrap_or_else(|| vec![word(said)]));
            }
        }
        strokes
    }

    /// Where the driver would have laid each hand of `run`.
    fn laid(&self, run: std::ops::Range<usize>) -> Vec<(f64, f64)> {
        run.map(|nth| self.driver.at_once(self.hands[nth])).collect()
    }
}

/// How far `points`, one after another the same left out, are from `hands`'
/// own places at the most; None where they are not as many.
fn furthest(points: &[Place], places: &[(f64, f64)]) -> Option<f64> {
    let mut points = points.to_vec();
    points.dedup();
    let far = |(point, place): (&Place, &(f64, f64))| (point.at.0 - place.0).hypot(point.at.1 - place.1);
    (points.len() == places.len()).then(|| points.iter().zip(places).map(far).fold(0.0, f64::max))
}

/// What the driver's rounding, and the tablet's, may lay a place off by: half
/// a step each way.
pub(super) const ROUNDED: f64 = 0.12;

/// `hands` heard, each with its word.
fn heard(driver: Driver, hands: &[Hand]) -> VecDeque<Heard> {
    let one = |(nth, &hand): (usize, &Hand)| Heard {
        report: Report { micros: nth as i64 * EVERY, bytes: report(nth, hand) },
        said: driver.word(hands, nth),
        run: 0,
    };
    hands.iter().enumerate().map(one).collect()
}

/// Whether `form` has the numbers of the pen's place, each as many pixels a
/// count as the Cintiq's.
fn lays_as_the_cintiq(form: &Form) -> bool {
    [(form.across, 32, CINTIQ.per.0), (form.down, 56, CINTIQ.per.1)].iter().all(|&(made, from, per)| {
        // As fine as the tablet has it: what stands below is less than one.
        let below = f64::from(from - i32::try_from(made.field.from).expect("a bit"));
        (0.0..=8.0).contains(&below) && (made.per * below.exp2() / per - 1.0).abs() < 0.002
    })
}

#[test]
fn the_form_of_a_report_is_found_by_what_the_driver_says_of_it() {
    let form = learn(&heard(CINTIQ, &draws(2, 200))).expect("found");
    assert!(lays_as_the_cintiq(&form), "{form:?}");
    assert_eq!((form.across.mean, form.down.mean), (CINTIQ.place, CINTIQ.place));
    assert_eq!(form.pressure.mean, Mean { of: 1, past: 2 });
    assert_eq!(form.tip, Field { from: 24, bits: 1 });
}

#[test]
fn whatever_a_driver_makes_of_the_reports_is_found() {
    for place in [Mean { of: 1, past: 0 }, Mean { of: 1, past: 2 }, Mean { of: 6, past: 0 }, Mean { of: 3, past: 1 }] {
        let form = learn(&heard(Driver { place, pressure: place, ..CINTIQ }, &draws(2, 200))).expect("found");
        assert_eq!((form.across.mean, form.down.mean, form.pressure.mean), (place, place, place));
    }
}

#[test]
fn a_form_is_found_whole_or_not_at_all() {
    let whole = draws(2, 200);
    let without = |lose: fn(&mut Vec<u8>)| {
        let mut heard = heard(CINTIQ, &whole);
        heard.iter_mut().for_each(|heard| lose(&mut heard.report.bytes));
        learn(&heard)
    };
    assert!(without(|_| {}).is_ok());
    assert_eq!(without(|bytes| bytes[4..7].fill(0)), Err(Missing::Across));
    assert_eq!(without(|bytes| bytes[7..10].fill(0)), Err(Missing::Down));
    assert_eq!(without(|bytes| bytes[10..12].fill(0)), Err(Missing::Pressure));
    assert_eq!(without(|bytes| bytes[3] = 0x20), Err(Missing::Tip));
    assert_eq!(without(Vec::clear), Err(Missing::Across));
}

// …and one a driver goes far beside — it steadies the hand, or draws on ahead
// of it — is not the tablet's: its words are the pen's place then.
#[test]
fn a_form_that_says_the_driver_s_words_badly_is_none() {
    let beside = |far: f64, hard: f64| {
        let mut heard = heard(CINTIQ, &draws(2, 200));
        for (nth, heard) in heard.iter_mut().enumerate() {
            let off = [1.0, -0.4, 0.3, -1.0, 0.1][nth * 7 % 5];
            if let Some(said) = heard.said.as_mut().filter(|said| said.down) {
                said.at = (said.at.0 + far * off, said.at.1 - far * off);
                said.pressure += hard * off;
            }
        }
        learn(&heard)
    };
    assert!(beside(0.2, 0.005).is_ok(), "as far as a rounding may");
    assert_eq!(beside(3.0, 0.0), Err(Missing::Across));
    assert_eq!(beside(0.0, 0.1), Err(Missing::Pressure));
}

// A tablet packs its numbers: what stands above one in its last byte is
// another's.
#[test]
fn a_number_is_found_short_of_the_bits_another_has_in_its_last_byte() {
    let mut heard = heard(CINTIQ, &draws(2, 200));
    for (nth, heard) in heard.iter_mut().enumerate() {
        heard.report.bytes[11] |= ((nth * 5 % 8) as u8) << 5;
    }
    let pressure = learn(&heard).expect("found").pressure;
    assert_eq!((pressure.field.from + pressure.field.bits, pressure.mean), (93, CINTIQ.pressure), "{pressure:?}");
}

// 🚨Nor short of the bits it takes elsewhere on the glass, or for a harder
// hand: those are nought for as long as the pen is not there.
#[test]
fn a_number_is_found_to_its_end_wherever_the_pen_went_and_however_light() {
    for (part, from) in [(0.06, 0.0), (0.25, 9_000.0)] {
        let there = |hand: Hand| Hand { x: from + hand.x * part, y: from + hand.y * part, hard: hand.hard * 0.4, ..hand };
        let hands: Vec<Hand> = draws(3, 200).into_iter().map(there).collect();
        let mut heard = heard(CINTIQ, &hands);
        for heard in &mut heard {
            // What a tablet has past it may say nothing yet; and Windows tells
            // how hard in parts of 1024, coarser than the tablet: a run from
            // some way above the number's first bit is as near then.
            heard.report.bytes[12..].fill(0);
            if let Some(said) = &mut heard.said {
                said.pressure = (said.pressure * 1024.0).round() / 1024.0;
            }
        }
        let form = learn(&heard).unwrap_or_else(|missing| panic!("{part} from {from}: {missing:?}"));
        let ends = [form.across.field, form.down.field, form.pressure.field].map(|field| field.from + field.bits);
        // Each to the end of its bytes: across begins at 32, down at 56 and
        // the pressure at 80.
        assert_eq!(ends, [56, 80, 96], "{part} from {from}: {form:?}");
    }
}

// 🔬A tablet says at times that the pen is at its nought, mostly as it lifts
// (검증/메인PC 2026-12-26, a hand on the Cintiq): a report that is no pen's
// place makes none of the others wrong. ⚖️A shorter mean, as far back on the
// whole, has fewer of those in it and may stand for the driver's.
#[test]
fn a_form_is_found_with_reports_among_them_that_are_not_where_the_pen_is() {
    let mut heard = heard(CINTIQ, &draws(2, 200));
    for heard in heard.iter_mut().skip(5).step_by(80) {
        heard.report.bytes[4..10].fill(0);
    }
    let form = learn(&heard).expect("found");
    assert!(lays_as_the_cintiq(&form), "{form:?}");
    let back = |mean: Mean| 2 * mean.past + mean.of;
    assert_eq!([back(form.across.mean), back(form.down.mean)], [back(CINTIQ.place); 2]);
}

// Its user may have it draw at its hardest long before the pen is pressed as
// hard as it goes: from there on the driver's word says nothing of the pen.
#[test]
fn a_pressure_is_found_where_the_driver_has_the_pen_at_its_hardest_early() {
    let mut heard = heard(CINTIQ, &draws(5, 200));
    let mut at_most = 0;
    for said in heard.iter_mut().filter_map(|heard| heard.said.as_mut()) {
        said.pressure = (said.pressure * 2.0).min(1.0);
        at_most += usize::from(said.pressure == 1.0);
    }
    assert!(at_most > 400, "premise: {at_most} of 1000");
    assert_eq!(learn(&heard).expect("found").pressure.mean, CINTIQ.pressure);
}

// Of two bits that turn as the pen lands and lifts, the one that says it
// first; ⛔none that turns long before: the pen come near, a button of its.
#[test]
fn the_tip_is_the_first_to_say_it_within_a_few_reports() {
    let hands = draws(2, 200);
    let beside = |bit: fn(&[Hand], usize) -> bool| {
        let mut heard = heard(CINTIQ, &hands);
        for (nth, heard) in heard.iter_mut().enumerate() {
            heard.report.bytes[14] = u8::from(bit(&hands, nth));
        }
        learn(&heard).expect("found").tip
    };
    let tip = Field { from: 24, bits: 1 };
    assert_eq!(beside(|hands, nth| nth > 0 && hands[nth - 1].on), tip, "one that says it a report later");
    assert_eq!(beside(|hands, nth| hands.get(nth + 12).is_some_and(|hand| hand.on)), tip, "and long before");
}

// A driver smooths what came one right after another: the first reports after
// a rest are of no mean with those before it.
#[test]
fn a_mean_is_of_reports_one_right_after_another() {
    let mut heard = heard(CINTIQ, &draws(1, 90)[..10]);
    heard.range_mut(5..).for_each(|heard| heard.run = 1);
    let mean = |nth| Mean { of: 3, past: 1 }.at(&heard, nth, |nth| Some(nth as f64));
    let own: Vec<Option<f64>> = (0..heard.len()).map(mean).collect();
    assert_eq!(own, [None, None, None, Some(1.0), Some(2.0), None, None, None, Some(6.0), Some(7.0)]);
}

// A pen pressed harder draws no lighter, whatever a few words said of it.
#[test]
fn a_curve_goes_through_what_was_seen_and_never_falls() {
    let light = 100.0..110.0;
    let seen: Vec<(f64, f64)> =
        (0..=320).map(f64::from).map(|x| (x, if light.contains(&x) { 0.05 } else { x / 320.0 })).collect();
    let curve = Curve::through(&seen).expect("of many");
    let along: Vec<f64> = (0..=320).map(|x| curve.at(f64::from(x))).collect();
    assert!(along.is_sorted(), "{along:?}");
    for (at, y) in along.iter().enumerate().filter(|(at, _)| !(90..120).contains(at)) {
        assert!((y - at as f64 / 320.0).abs() < 0.005, "{at}: {y}");
    }
}

// The driver's words are heard over the app's own window alone.
#[test]
fn what_the_pen_did_in_another_window_hides_nothing() {
    let mut heard = heard(CINTIQ, &draws(4, 200));
    let elsewhere = 250..500;
    heard.range_mut(elsewhere).for_each(|heard| heard.said = None);
    assert_eq!(learn(&heard).expect("found").tip, Field { from: 24, bits: 1 });
}

#[test]
fn a_form_is_not_told_by_a_little() {
    // Too few words, a pen that hardly goes, and one as hard all along.
    assert_eq!(learn(&heard(CINTIQ, &draws(1, 100))), Err(Missing::Across));
    let mut slow = draws(2, 200);
    for hand in &mut slow {
        (hand.x, hand.y) = (60_000.0 + hand.x / 1_000.0, 30_000.0 + hand.y / 1_000.0);
    }
    assert_eq!(learn(&heard(CINTIQ, &slow)), Err(Missing::Across));
    assert_eq!(learn(&heard(CINTIQ, &draws(1, 500)[50..450])), Err(Missing::Pressure));
    // …or that landed once, harder and softer all along, and is down yet.
    let mut hands = draws(1, 400);
    for (nth, hand) in hands.iter_mut().enumerate().filter(|hand| hand.1.on) {
        hand.hard = 3_500.0 + 3_000.0 * (nth as f64 * 0.1).sin();
    }
    assert_eq!(learn(&heard(CINTIQ, &hands[..440])), Err(Missing::Tip));
    assert!(learn(&heard(CINTIQ, &hands)).is_ok(), "found as it lifts");
}

#[test]
fn a_stroke_is_every_report_with_the_pen_on_the_glass_and_no_other() {
    let mut played = Played::taught();
    let from = played.nth;
    let messages = played.play(&draws(2, 90));
    let strokes = Played::strokes(&messages);
    assert_eq!(strokes.len(), 2);
    for (nth, stroke) in strokes.iter().enumerate() {
        let first = from + 40 + nth * 130;
        let off = furthest(stroke, &played.laid(first..first + 90)).expect("as many as were on the glass");
        assert!(off < ROUNDED, "{off}");
        // Each when it came, and as hard as the driver is to say.
        for (point, at) in { let mut once = stroke.clone(); once.dedup(); once }.iter().zip(first..) {
            assert_eq!(point.micros, at as i64 * EVERY);
            let hard = (played.hands[at].hard / 8191.0).powf(0.8);
            assert!((point.pressure - hard).abs() < 0.02, "{} of {hard}", point.pressure);
        }
    }
    assert_eq!((played.way.counts.by_reports, played.way.counts.went_over, played.way.counts.lost), (2, 0, 0));
}

#[test]
fn a_message_s_line_ends_where_the_pen_is_as_it_comes() {
    let mut played = Played::taught();
    let messages = played.play(&draws(1, 90));
    let went: Vec<_> = messages.iter().filter(|(told, said, _)| *told == Told::Went && said.down).collect();
    assert_eq!(went.len(), 89);
    // Till the pen is off the glass, which the driver says two reports late.
    for (_, said, points) in &went[..87] {
        let newest = points.as_ref().and_then(|points| points.last()).expect("a point");
        assert_eq!(newest.micros, said.micros - WORD);
        let nth = (newest.micros / EVERY) as usize;
        let place = CINTIQ.at_once(played.hands[nth]);
        assert!((newest.at.0 - place.0).hypot(newest.at.1 - place.1) < ROUNDED);
    }
}

#[test]
fn a_press_is_one_point_and_the_rest_goes_with_the_next_message() {
    let mut played = Played::taught();
    let messages = played.play(&draws(1, 90));
    let press = messages.iter().position(|message| message.0 == Told::Landed).expect("a press");
    let many = |at: usize| messages[at].2.as_ref().map(Vec::len);
    // It came down two reports before; one more came with the next message.
    assert_eq!((many(press), many(press + 1), many(press + 2)), (Some(1), Some(3), Some(1)));
}

#[test]
fn a_tap_over_before_the_driver_says_it_landed_is_a_point_of_it() {
    let mut played = Played::taught();
    let mut tap = draws(1, 90)[..60].to_vec();
    for (nth, hand) in tap.iter_mut().enumerate() {
        (hand.on, hand.hard) = if nth == 50 { (true, 900.0) } else { (false, 0.0) };
    }
    let from = played.nth;
    let messages = played.play(&tap);
    let strokes = Played::strokes(&messages);
    assert_eq!(strokes.len(), 1);
    let off = furthest(&strokes[0], &played.laid(from + 50..from + 51)).expect("one point");
    assert!(off < ROUNDED, "{off}");
}

// How hard is on the glass is the user's own, in the driver.
#[test]
fn a_touch_too_light_for_the_driver_is_no_part_of_a_stroke_s_beginning() {
    let firm = Driver { lands_at: 1_000.0, ..CINTIQ };
    let mut played = Played::taught();
    played.driver = firm;
    let from = played.nth;
    let mut hands = draws(1, 90);
    for (nth, hand) in hands.iter_mut().enumerate().skip(40).take(20) {
        hand.hard = 200.0 + 45.0 * (nth - 40) as f64;
    }
    let messages = played.play(&hands);
    let strokes = Played::strokes(&messages);
    let first = strokes[0].first().expect("a press");
    let landed = hands.iter().position(|hand| hand.hard >= 1_000.0).expect("firm");
    assert_eq!(first.micros, (from + landed) as i64 * EVERY);
}

/// `hands` played on, the report at `late` of them heard with the one after
/// it: which of the two a word answers is not certain.
fn two_at_once(played: &mut Played, hands: &[Hand], late: usize) -> Vec<Message> {
    let from = played.nth;
    played.hands.extend(hands);
    (from..played.hands.len()).filter_map(|nth| {
        let came = if nth == from + late { nth + 1 } else { nth };
        if nth != from + late {
            if nth == from + late + 1 {
                let bytes = report(nth - 1, played.hands[nth - 1]);
                played.way.report(Report { micros: came as i64 * EVERY, bytes });
            }
            let bytes = report(nth, played.hands[nth]);
            played.way.report(Report { micros: came as i64 * EVERY, bytes });
        }
        played.nth += 1;
        played.word(nth)
    }).collect()
}

#[test]
fn a_landing_told_beside_two_reports_is_the_one_as_hard_as_the_driver_says() {
    let mut played = Played::taught();
    played.driver.lands_at = 1_000.0;
    let from = played.nth;
    let mut hands = draws(1, 90);
    for (nth, hand) in hands.iter_mut().enumerate().skip(40).take(20) {
        hand.hard = 200.0 + 45.0 * (nth - 40) as f64;
    }
    let landed = hands.iter().position(|hand| hand.hard >= 1_000.0).expect("firm");
    let messages = two_at_once(&mut played, &hands, landed + 1);
    let first = Played::strokes(&messages)[0][0];
    // ⛔Not the lightest there is, on the glass a while before.
    assert_eq!(first.micros, (from + landed) as i64 * EVERY);
}

#[test]
fn a_landing_is_none_of_the_reports_the_stroke_before_took() {
    let mut played = Played::taught();
    let from = played.nth;
    let mut hands = draws(1, 90)[..90].to_vec();
    for (nth, hand) in hands.iter_mut().enumerate() {
        // As hard all along, and up for four reports between.
        (hand.on, hand.hard) = if nth < 40 || (60..64).contains(&nth) { (false, 0.0) } else { (true, 900.0) };
    }
    let messages = two_at_once(&mut played, &hands, 65);
    let strokes = Played::strokes(&messages);
    assert_eq!(strokes.len(), 2);
    assert_eq!(strokes[1][0].micros, (from + 64) as i64 * EVERY);
}

// Its user may have the driver let the pen up where the tablet has it on the
// glass yet, and for no longer than one report: the line of before took that
// one and those since, up to the word that says so.
#[test]
fn a_lift_the_driver_alone_tells_puts_no_report_in_two_strokes() {
    let mut played = Played::taught();
    played.driver.lands_at = 500.0;
    let from = played.nth;
    let mut hands = draws(1, 90)[..90].to_vec();
    for (nth, hand) in hands.iter_mut().enumerate().skip(40) {
        hand.hard = if nth == 60 { 300.0 } else { 900.0 };
    }
    let messages = played.play(&hands);
    let strokes = Played::strokes(&messages);
    let ends: Vec<_> = strokes.iter().map(|stroke| [stroke[0], stroke[stroke.len() - 1]].map(|at| at.micros / EVERY)).collect();
    let from = from as i64;
    assert_eq!(ends, [[from + 40, from + 62], [from + 63, from + 89]], "{:?}", played.way.counts);
    assert_eq!(played.way.counts.by_reports, 2);
}

// Of a word or two alone: the tablet may lie anywhere yet.
#[test]
fn a_pen_that_lands_as_it_comes_back_is_drawn_by_the_driver_s_words() {
    let mut played = Played::taught();
    let hands = &draws(1, 90)[37..];
    played.hands.extend(vec![hands[0]; 100]);
    played.nth += 100;
    let messages = played.play(hands);
    let press = messages.iter().find(|message| message.0 == Told::Landed).expect("a press");
    assert_eq!((press.2.as_ref(), played.way.counts.by_reports), (None, 0));
    assert_eq!(played.way.counts.came_back, 1, "and by the reports from where they are certain");
}

// …not by where the last stroke had it, though its driver says nothing of it
// till it is on the glass.
#[test]
fn a_pen_the_driver_first_tells_of_on_the_glass_is_drawn_by_its_words_till_told() {
    let mut played = Played::taught();
    played.heard_by(QUIETLY, &draws(1, 60)[30..]);
    let before = played.way.counts;
    played.clock += 200_000;
    let from = played.nth;
    let hear = Pc { unsaid: (from, from + 14), ..QUIETLY };
    let messages = played.heard_by(hear, &draws(1, 90)[30..]);
    let counts = played.way.counts;
    assert_eq!((messages[0].0, &messages[0].2), (Told::Landed, &None), "premise: its first word");
    assert_eq!((counts.by_reports - before.by_reports, counts.went_over, counts.came_back), (0, 0, 1), "{counts:?}");
}

// 🔬In 유저's own record a tablet reports on for a little once its driver says
// no more of a pen that goes, and as that comes back its first words are heard
// before any report since: ⛔beside those of before it went, the tablet was
// laid elsewhere till they were astray — a twentieth of all the points 0.4 px
// out, 0.24 so.
#[test]
fn a_word_heard_before_any_report_since_a_rest_is_of_none_before_it() {
    let mut played = Played::taught();
    let hands = draws(1, 90)[30..].to_vec();
    played.hands.extend(vec![hands[0]; 50]);
    let from = played.nth + 50;
    played.hands.extend(&hands);
    (0..12).for_each(|_| played.report());
    let mut messages: Vec<_> = (from + 2..from + 4).filter_map(|nth| played.word(nth)).collect();
    for nth in from..from + 4 {
        let bytes = report(nth, played.hands[nth]);
        played.way.report(Report { micros: (from + 4) as i64 * EVERY, bytes });
    }
    played.nth = from + 4;
    while played.nth < played.hands.len() {
        played.report();
        messages.extend(played.word(played.nth - 1));
    }
    let off = furthest(&Played::strokes(&messages)[0], &played.laid(from + 10..from + 100)).expect("each once");
    assert!(off < 2.0 * ROUNDED, "{off}");
    let counts = played.way.counts;
    assert_eq!((counts.by_reports, counts.went_over), (1, 0), "{counts:?}");
}

#[test]
fn reports_that_come_at_once_lay_no_point_elsewhere() {
    let mut played = Played::taught();
    let from = played.nth;
    played.hands.extend(draws(1, 200));
    let mut messages = Vec::new();
    // Three and four at once, and the driver's words of them after.
    let mut nth = from;
    for many in [1, 1, 3, 1, 4].into_iter().cycle() {
        let many = many.min(played.hands.len() - nth);
        if many == 0 {
            break;
        }
        let came = (nth + many - 1) as i64 * EVERY;
        for of in nth..nth + many {
            let bytes = report(of, played.hands[of]);
            played.way.report(Report { micros: came + (of - nth) as i64 * 20, bytes });
        }
        for of in nth..nth + many {
            let mut said = played.driver.word(&played.hands, of).expect("a word");
            said.micros = came + WORD + (of - nth) as i64 * 20;
            let told = match (played.down, said.down) {
                (false, true) => Told::Landed,
                (true, false) => Told::Lifted,
                _ => Told::Went,
            };
            played.down = said.down;
            messages.push((told, said, played.way.message(&[said], told)));
        }
        nth += many;
    }
    let strokes = Played::strokes(&messages);
    let off = furthest(&strokes[0], &played.laid(from + 40..from + 240)).expect("each once");
    assert!(off < 2.0 * ROUNDED, "{off}");
    assert_eq!(played.way.counts.lost, 0);
}

// 🚨A UI's thread that stood hears of strokes long over, and every report of
// them has come.
#[test]
fn two_strokes_in_one_stand_are_each_their_own() {
    let mut played = Played::taught();
    let from = played.nth;
    let hands = draws(2, 60);
    played.hands.extend(&hands);
    while played.nth < played.hands.len() {
        played.report();
    }
    let messages: Vec<_> = (from..played.hands.len()).filter_map(|nth| played.word(nth)).collect();
    let strokes = Played::strokes(&messages);
    assert_eq!(strokes.len(), 2);
    for (nth, stroke) in strokes.iter().enumerate() {
        let first = from + 40 + nth * 100;
        let off = furthest(stroke, &played.laid(first..first + 60)).expect("its own, each once");
        assert!(off < ROUNDED, "{off}");
    }
}

// ⛔A stroke that is the driver's words has none of the reports past its own
// lift: the next stroke's are among those.
#[test]
fn a_stroke_after_one_of_the_driver_s_words_in_the_same_stand_has_its_reports() {
    let mut played = Played::taught();
    // It lands as the pen comes back, laid by no word yet.
    let hands = draws(2, 60)[37..].to_vec();
    played.hands.extend(vec![hands[0]; 100]);
    played.nth += 100;
    let from = played.nth;
    played.hands.extend(&hands);
    while played.nth < played.hands.len() {
        played.report();
    }
    let messages: Vec<_> = (from..played.hands.len()).filter_map(|nth| played.word(nth)).collect();
    let strokes = Played::strokes(&messages);
    assert_eq!((strokes.len(), played.way.counts.by_reports), (2, 1));
    let off = furthest(&strokes[1], &played.laid(from + 103..from + 163)).expect("its own, each once");
    assert!(off < ROUNDED, "{off}");
}

#[test]
fn reports_that_stop_in_a_stroke_leave_it_to_the_driver_with_no_step_back() {
    let mut played = Played::taught();
    let from = played.nth;
    let mut hands = draws(1, 90);
    straight_on(&mut hands);
    played.hands.extend(&hands);
    let messages: Vec<_> = (from..played.hands.len()).filter_map(|nth| {
        if nth < from + 80 {
            played.report();
        }
        played.word(nth)
    }).collect();
    let stroke = Played::strokes(&messages).remove(0);
    assert!(stroke.windows(2).all(|two| two[1].at.0 > two[0].at.0 - ROUNDED), "{stroke:?}");
    // The last it said was down is the mean of the two before and after.
    let end = CINTIQ.at_once(played.hands[from + 129]).0;
    let to = stroke.last().expect("a point").at.0;
    assert!((to - end).abs() < 400.0 * CINTIQ.per.0, "{to}, and not the driver's own end {end}");
    assert_eq!(played.way.counts.went_over, 1);
    // No step longer than the reports that went unheard and the driver's own.
    let longest = stroke.windows(2).map(|two| two[1].at.0 - two[0].at.0).fold(0.0, f64::max);
    assert!(longest < 8.0 * 400.0 * CINTIQ.per.0, "{longest}");
}

// The driver says again what the reports had: known by how many it said since,
// where its words are late.
#[test]
fn words_that_come_late_past_reports_that_stopped_take_no_step_back() {
    let mut played = Played::taught();
    let from = played.nth;
    let mut hands = draws(1, 90);
    straight_on(&mut hands);
    played.hands.extend(&hands);
    let messages: Vec<_> = (from..played.hands.len()).map(|nth| {
        let mut said = played.driver.word(&played.hands, nth).expect("a word");
        if nth < from + 80 {
            played.report();
        } else {
            said.micros += 20_000;
        }
        played.says(&[said])
    }).collect();
    assert_eq!(played.way.counts.went_over, 1);
    let stroke = Played::strokes(&messages).remove(0);
    assert!(stroke.windows(2).all(|two| two[1].at.0 > two[0].at.0 - ROUNDED), "{stroke:?}");
}

// Windows says a word over: a pointer that comes in, or lands, is told by a
// message of its own beside the one that has it go there.
#[test]
fn a_word_said_over_is_one_word() {
    let mut played = Played::taught();
    let from = played.nth;
    played.hands.extend(draws(1, 90));
    let mut messages = Vec::new();
    for nth in from..played.hands.len() {
        played.report();
        messages.extend(played.word(nth));
        if nth % 5 == 0 {
            messages.extend(played.word(nth));
        }
    }
    let off = furthest(&Played::strokes(&messages)[0], &played.laid(from + 40..from + 130)).expect("each once");
    assert!(off < ROUNDED, "{off}");
}

/// 🔬How long after the one before it each report of a stroke of 유저's came
/// (2026-12-26, evening, the tests of others running), and how long after it
/// its driver's word did, in microseconds: the roughest there were, and the
/// times alone.
const BUSY: [(i64, i64); 48] = [
    (4040, 1680), (3960, 2170), (3940, 1390), (5180, 1110), (4520, 710), (3290, 4510), (4980, 900), (3080, 2900),
    (3920, 2470), (4610, 700), (3410, 1350), (5080, 660), (3950, 1400), (5100, 420), (2890, 2300), (5180, 2940),
    (3780, 1380), (4460, 430), (3550, 2170), (4030, 1200), (4370, 400), (3860, 2320), (3720, 1800), (5110, 2990),
    (4350, 260), (3660, 2850), (3920, 6380), (6810, 1050), (2140, 1410), (4130, 1580), (4180, 1470), (3870, 3710),
    (4140, 1710), (3860, 2970), (3930, 4650), (4870, 3240), (4030, 2700), (4810, 400), (3220, 2770), (6200, 340),
    (2870, 1240), (3940, 1820), (2040, 2170), (2260, 5090), (5680, 1000), (4150, 6310), (9320, -910), (110, -830),
];
/// …and on a quiet one, all alike.
const QUIET: [(i64, i64); 1] = [(4_100, 340)];
/// How long before its word came Windows stamped it.
const STAMPED: i64 = 650;

/// How a PC hears a tablet and its driver.
#[derive(Clone, Copy)]
struct Pc {
    times: &'static [(i64, i64)],
    /// How much longer than that a word takes, and the most the app is late
    /// to hear a report.
    slower: i64,
    late: i64,
    /// Which report, and which word, is not heard: each one of so many — and
    /// from which report to which the driver says nothing.
    unheard: (usize, usize),
    unsaid: (usize, usize),
}

const QUIETLY: Pc = Pc { times: &QUIET, slower: 1, late: 0, unheard: (usize::MAX, usize::MAX), unsaid: (0, 0) };
const BUSILY: Pc = Pc { times: &BUSY, ..QUIETLY };

impl Played {
    /// Plays `hands` on as `pc` hears them, a form looked for as soon as one
    /// is asked for.
    fn heard_by(&mut self, pc: Pc, hands: &[Hand]) -> Vec<Message> {
        let from = self.nth;
        self.hands.extend(hands);
        self.nth = self.hands.len();
        let (mut came, mut heard, mut said) = (self.clock.max(from as i64 * EVERY), i64::MIN, i64::MIN);
        let mut all = Vec::new();
        for nth in from..self.nth {
            let (after, word) = pc.times[nth % pc.times.len()];
            came += after;
            // Each in its order, however late.
            heard = heard.max(came + pc.late * (nth * 7 % 11) as i64 / 10);
            said = (said + 30).max(came + word * pc.slower);
            all.extend([(heard, false, nth), (said, true, nth)]);
        }
        self.clock = came;
        all.sort_unstable();
        let mut messages = Vec::new();
        for (at, is_word, nth) in all {
            if !is_word {
                if nth % pc.unheard.0 != 1 {
                    let bytes = report(nth, self.hands[nth]);
                    self.way.report(Report { micros: at, bytes });
                    self.came.push((at, nth));
                }
                continue;
            }
            let is_said = nth % pc.unheard.1 != 1 && !(pc.unsaid.0..pc.unsaid.1).contains(&nth);
            if let Some(word) = self.driver.word(&self.hands, nth).filter(|_| is_said) {
                messages.push(self.says(&[Said { micros: at - STAMPED, ..word }]));
            }
            if let Some(heard) = self.way.to_learn() {
                self.way.looked(learn(&heard));
            }
        }
        messages
    }
}

// 🚨유저's twelve strokes of 2026-12-26: a tablet heard well, and not one by
// its reports — each word was set beside the report that came last before it
// was stamped, which is the one before its own.
#[test]
fn a_form_is_found_and_drawn_by_however_late_a_busy_pc_hears() {
    for pc in [QUIETLY, BUSILY, Pc { late: 3_000, ..BUSILY }, Pc { slower: 2, late: 1_000, ..BUSILY }] {
        let mut played = Played::new(CINTIQ);
        played.heard_by(pc, &draws(5, 200));
        assert_eq!((played.way.counts.found, played.way.counts.lost), (1, 0), "{:?}", played.way.counts);
        let from = played.nth;
        let messages = played.heard_by(pc, &draws(2, 90));
        let strokes = Played::strokes(&messages);
        assert_eq!(strokes.len(), 2);
        for (nth, stroke) in strokes.iter().enumerate() {
            let first = from + 40 + nth * 130;
            let off = furthest(stroke, &played.laid(first..first + 90)).expect("each once");
            assert!(off < 2.0 * ROUNDED, "{off}");
        }
        assert_eq!(played.way.counts.went_over, 0);
    }
}

// Beside reports heard later yet, the words are to be set by where the pen is
// before a form is told by them.
#[test]
fn a_form_is_found_on_a_pc_busier_than_that() {
    for (slower, late) in [(2, 3_000), (3, 9_000)] {
        let mut played = Played::new(CINTIQ);
        played.heard_by(Pc { slower, late, ..BUSILY }, &draws(6, 200));
        assert_eq!(played.way.counts.found, 1, "{:?}", played.way.counts);
    }
}

// 🔬In 유저's own record a driver says nothing of a pen that comes back for
// its first few reports, and now and then one goes unheard: the words fall
// further and further behind their reports' numbers. ⛔Set beside them over a
// rest as if none had, no form was found in three of twenty-four ways the
// evening's PC may have heard it.
#[test]
fn a_form_is_found_by_strokes_whose_first_reports_have_no_words() {
    for (unsaid, pc) in [(7, QUIETLY), (11, BUSILY), (5, Pc { slower: 2, late: 1_000, ..BUSILY })] {
        let mut played = Played::new(CINTIQ);
        for nth in 0..9 {
            played.clock = played.clock.max(played.nth as i64 * EVERY) + 100_000;
            let hands = &draws(1, 60 + 13 * nth)[..100 + 13 * nth];
            let from = played.nth;
            played.heard_by(Pc { unheard: (97, usize::MAX), unsaid: (from, from + unsaid), ..pc }, hands);
        }
        assert_eq!(played.way.counts.found, 1, "{unsaid} unsaid: {:?}", played.way.counts);
    }
}

// …and by strokes that have a report in a hundred go unheard besides: no
// more words are set together than came by one, and none over a rest.
#[test]
fn a_form_is_found_though_reports_go_unheard_all_along() {
    for (pc, unheard, unsaid, long, over) in [
        (BUSILY, 97, 11, 90, 20),
        (BUSILY, 41, 11, 90, 20),
        (BUSILY, 97, 7, 90, 20),
        (BUSILY, 41, 0, 90, 20),
        (QUIETLY, usize::MAX, 11, 40, 15),
        (QUIETLY, 97, 11, 25, 15),
    ] {
        let mut played = Played::new(CINTIQ);
        for nth in 0..480 / (long + over) + 2 {
            played.clock = played.clock.max(played.nth as i64 * EVERY) + 100_000;
            let hands = draws(1, long + 3 * (nth % 7));
            let from = played.nth;
            let hear = Pc { unheard: (unheard, usize::MAX), unsaid: (from, from + unsaid), ..pc };
            played.heard_by(hear, &hands[40 - over..hands.len() - 20]);
        }
        assert_eq!(played.way.counts.found, 1, "1 in {unheard}, {unsaid} unsaid of {long}: {:?}", played.way.counts);
    }
}

// 🔬In the strokes of 유저's hand the tablet and its driver stop together for
// some 30 ms now and then: which word is of which report is as it was. ⛔Not
// so once the pen was off the glass: it comes back anywhere.
#[test]
fn a_stroke_goes_on_by_its_reports_after_a_moment_with_none() {
    let mut played = Played::taught();
    let hands = draws(1, 90);
    played.clock = played.nth as i64 * EVERY;
    played.heard_by(QUIETLY, &hands[..80]);
    played.clock += 30_000;
    played.heard_by(QUIETLY, &hands[80..]);
    let counts = played.way.counts;
    assert_eq!((counts.by_reports, counts.went_over, counts.came_back), (1, 0, 0), "{counts:?}");
}

// Its pressure further behind than its place: the driver has the pen on the
// glass for as long after the tablet has it off.
#[test]
fn a_driver_that_says_a_lift_late_has_no_stroke_go_over_to_its_words() {
    let mut played = Played::new(Driver { pressure: Mean { of: 1, past: 3 }, ..CINTIQ });
    played.play(&draws(5, 200));
    let counts = played.way.counts;
    assert_eq!((counts.found, counts.went_over), (1, 0));
    assert!(counts.by_reports > 0);
}

/// A line drawn straight on, that a step back shows on.
fn straight_on(hands: &mut [Hand]) {
    for (nth, hand) in hands.iter_mut().enumerate() {
        (hand.x, hand.y) = (20_000.0 + 400.0 * nth as f64, 30_000.0);
    }
}

// 🔬Of twelve strokes of 유저's five had reports heard 20 to 50 ms late,
// their words in time.
#[test]
fn reports_heard_late_and_all_at_once_have_the_line_back_with_no_step_back() {
    let mut played = Played::taught();
    let from = played.nth;
    let mut hands = draws(1, 90);
    straight_on(&mut hands);
    played.hands.extend(&hands);
    let late = from + 80..from + 92;
    let mut messages = Vec::new();
    for nth in from..played.hands.len() {
        if nth == late.end {
            for nth in late.clone() {
                let bytes = report(nth, played.hands[nth]);
                played.way.report(Report { micros: late.end as i64 * EVERY, bytes });
            }
            played.nth = late.end;
        }
        if !late.contains(&nth) {
            played.report();
        }
        messages.extend(played.word(nth));
    }
    assert_eq!((played.way.counts.went_over, played.way.counts.came_back, played.way.counts.lost), (1, 1, 0));
    let stroke = Played::strokes(&messages).remove(0);
    assert!(stroke.windows(2).all(|two| two[1].at.0 >= two[0].at.0), "{stroke:?}");
    assert!(stroke.windows(2).all(|two| two[1].micros >= two[0].micros), "{stroke:?}");
    // It stood for hardly longer than the driver is behind.
    let longest = stroke.windows(2).map(|two| two[1].at.0 - two[0].at.0).fold(0.0, f64::max);
    assert!(longest < 2.6 * 400.0 * CINTIQ.per.0, "{longest}");
    // And ends where the tablet had it last, which the driver never says.
    let end = CINTIQ.at_once(played.hands[from + 129]).0;
    assert!((stroke.last().expect("a point").at.0 - end).abs() < ROUNDED);
}

// A stroke the UI's thread stood in for longer than its reports are kept.
#[test]
fn a_stand_longer_than_the_reports_are_kept_goes_by_the_driver_till_those_that_are() {
    let mut played = Played::taught();
    let from = played.nth;
    let mut hands = draws(1, 2_000);
    for (nth, hand) in hands.iter_mut().enumerate() {
        (hand.x, hand.y) = (20_000.0 + 40.0 * nth as f64, 30_000.0);
    }
    let mut messages = played.play(&hands[..140]);
    played.hands.extend(&hands[140..]);
    while played.nth < from + 2_000 {
        played.report();
    }
    messages.extend((from + 140..from + 2_000).filter_map(|nth| played.word(nth)));
    for nth in from + 2_000..played.hands.len() {
        played.report();
        messages.extend(played.word(nth));
    }
    let stroke = Played::strokes(&messages).remove(0);
    assert!(stroke.windows(2).all(|two| (-ROUNDED..4.0).contains(&(two[1].at.0 - two[0].at.0))), "no leap, none back");
    assert_eq!((played.way.counts.went_over, played.way.counts.came_back), (1, 1));
}

// A lift may be heard ahead of the tablet's last reports: where its word has
// the pen is over the glass by then, and no part of the line.
#[test]
fn a_lift_heard_before_the_last_reports_puts_nothing_past_the_line_s_end() {
    let mut played = Played::taught();
    let from = played.nth;
    let mut hands = draws(1, 90);
    straight_on(&mut hands);
    played.hands.extend(&hands);
    let mut messages = Vec::new();
    // The driver has it off the glass two reports after the tablet's own.
    for nth in from..from + 133 {
        if nth < from + 129 {
            played.report();
        }
        messages.extend(played.word(nth));
    }
    assert_eq!(messages.last().map(|message| message.0), Some(Told::Lifted), "⛔premise");
    let off = furthest(&Played::strokes(&messages)[0], &played.laid(from + 40..from + 129)).expect("each once");
    assert!(off < 2.0 * ROUNDED, "{off}");
    assert_eq!((played.way.counts.by_reports, played.way.counts.went_over), (1, 0));
}

// The tablet laid elsewhere under a stroke: once that is seen its line goes on
// by the driver's words, and stands for no report more.
#[test]
fn a_line_whose_words_go_astray_goes_on_by_them_as_soon_as_that_is_told() {
    // How many messages had it go nowhere, the tablet laid so far aside.
    let stands = |aside: f64| {
        let mut played = Played::taught();
        let from = played.nth;
        let mut hands = draws(1, 90);
        straight_on(&mut hands);
        played.hands.extend(&hands);
        let mut ends = Vec::new();
        for nth in from..played.hands.len() {
            if nth == from + 90 {
                played.driver.from.0 += aside;
            }
            played.report();
            let message = played.word(nth);
            ends.extend(message.filter(|message| message.1.down).and_then(|message| message.2?.last().copied()));
        }
        (ends.windows(2).filter(|two| two[0] == two[1]).count(), played.way.counts.went_over)
    };
    // Two past the tablet's last on the glass, as the driver is behind it; and
    // two till a word of the driver's is past what the line had.
    assert_eq!((stands(0.0), stands(300.0)), ((2, 0), (4, 1)));
}

#[test]
fn a_report_further_than_a_pen_goes_is_in_no_line() {
    let mut played = Played::taught();
    let from = played.nth;
    let mut hands = draws(1, 90);
    straight_on(&mut hands);
    played.hands.extend(&hands);
    let mut messages = Vec::new();
    for nth in from..played.hands.len() {
        // The driver leaves out what its tablet never said of the pen.
        let odd = Hand { x: 0.0, y: 0.0, ..played.hands[nth] };
        let bytes = report(nth, if nth == from + 90 { odd } else { played.hands[nth] });
        played.way.report(Report { micros: nth as i64 * EVERY, bytes });
        played.nth += 1;
        messages.extend(played.word(nth));
    }
    let stroke = Played::strokes(&messages).remove(0);
    assert!(stroke.windows(2).all(|two| (-ROUNDED..30.0).contains(&(two[1].at.0 - two[0].at.0))), "{stroke:?}");
    assert_eq!((played.way.counts.went_over, played.way.counts.came_back, played.way.counts.lost), (1, 1, 0));
}

#[test]
fn a_tablet_the_driver_lays_elsewhere_is_laid_there_with_its_form_kept() {
    let mut played = Played::taught();
    // Another of its user's settings: as large, a hand's breadth to the side.
    played.driver.from.0 += 300.0;
    played.play(&draws(1, 90)[..30]);
    let from = played.nth;
    let messages = played.play(&draws(1, 90));
    let off = furthest(&Played::strokes(&messages)[0], &played.laid(from + 40..from + 130)).expect("each once");
    assert!(off < ROUNDED, "{off}");
    assert_eq!((played.way.counts.found, played.way.counts.lost), (1, 0));
}

// A word heard before the report it is of answers none, not the one before.
#[test]
fn a_stroke_whose_reports_each_come_after_their_word_is_where_they_say() {
    let mut played = Played::taught();
    let from = played.nth;
    played.hands.extend(draws(1, 90));
    let messages: Vec<_> = (from..played.hands.len()).filter_map(|nth| {
        let message = played.word(nth);
        let bytes = report(nth, played.hands[nth]);
        played.way.report(Report { micros: nth as i64 * EVERY + WORD + 500, bytes });
        message
    }).collect();
    let off = furthest(&Played::strokes(&messages)[0], &played.laid(from + 40..from + 130)).expect("each once");
    assert!(off < ROUNDED, "{off}");
}

// The tablet is laid by the middle one of a few words: one a little off, that
// was another report's, moves no line.
#[test]
fn a_word_a_little_off_moves_no_line() {
    let mut played = Played::taught();
    let from = played.nth;
    played.hands.extend(draws(1, 90));
    let mut messages = Vec::new();
    for nth in from..played.hands.len() {
        played.report();
        let mut said = played.driver.word(&played.hands, nth).expect("a word");
        said.at.0 += if nth % 9 == 0 { 1.5 } else { 0.0 };
        messages.push(played.says(&[said]));
    }
    let off = furthest(&Played::strokes(&messages)[0], &played.laid(from + 40..from + 130)).expect("each once");
    assert!(off < ROUNDED, "{off}");
}

// ⛔Nor do words far from where they were foretold undo a form, a driver's now
// and then: so many one after another do.
#[test]
fn words_far_out_now_and_then_undo_nothing_however_many() {
    let mut played = Played::taught();
    let from = played.nth;
    played.hands.extend(draws(1, 400));
    for nth in from..played.hands.len() {
        played.report();
        let mut said = played.driver.word(&played.hands, nth).expect("a word");
        said.at.0 += if nth % 15 == 0 { 5.0 } else { 0.0 };
        played.says(&[said]);
    }
    let counts = played.way.counts;
    assert_eq!((counts.by_reports, counts.went_over, counts.lost), (1, 0, 0), "{counts:?}");
}

/// `hands` as a slow hand goes, a tenth as far.
fn slowly(mut hands: Vec<Hand>) -> Vec<Hand> {
    for hand in &mut hands {
        (hand.x, hand.y) = (50_000.0 + hand.x / 10.0, 30_000.0 + hand.y / 10.0);
    }
    hands
}

impl Played {
    /// How many of `points` are reports', by when each came, and how far the
    /// furthest of them is from where its report had the pen.
    fn off(&self, points: &[Place]) -> (usize, f64) {
        let off = |point: &Place| {
            let at = self.came.partition_point(|came| came.0 < point.micros);
            let of = self.came[at..].iter().take_while(|came| came.0 == point.micros);
            let far = |&(_, nth): &(i64, usize)| {
                let place = self.driver.at_once(self.hands[nth]);
                (point.at.0 - place.0).hypot(point.at.1 - place.1)
            };
            of.map(far).min_by(f64::total_cmp)
        };
        let all: Vec<f64> = points.iter().filter_map(off).collect();
        (all.len(), all.iter().copied().fold(0.0, f64::max))
    }
}

// Now and then a word or a report is not heard: the next is another's from
// there, and a slow hand shows it by a pixel each — ⛔which is not to add up,
// nor to lay the tablet by the pixel meanwhile. ↩️Which it was held on to till
// another was much the nearer: 🔬here 7.6 px at the furthest, and beside 유저's
// own evening three times in eight 0.8 px of twenty points one, 0.2 now.
#[test]
fn words_and_reports_that_go_unheard_put_no_point_out() {
    for pc in [QUIETLY, BUSILY] {
        for unheard in [(usize::MAX, 41), (97, usize::MAX), (149, 151)] {
            let mut played = Played::taught();
            played.clock = played.nth as i64 * EVERY;
            let messages = played.heard_by(Pc { unheard, ..pc }, &slowly(draws(3, 700)));
            for stroke in Played::strokes(&messages) {
                let (reports, off) = played.off(&stroke);
                assert!(reports > 600, "{reports} of 700, {:?}", played.way.counts);
                assert!(off < 0.5, "{off} px off, {unheard:?} unheard");
            }
            assert_eq!((played.way.counts.by_reports, played.way.counts.lost), (3, 0));
        }
    }
}

// By when they came a word is beside one two or three off its own on a busy
// PC, and a pen that comes back is told anew by the first word it has.
#[test]
fn a_pen_that_comes_back_to_a_busy_pc_is_where_its_reports_say() {
    for (slower, late) in [(1, 0), (2, 3_000), (3, 6_000)] {
        let mut played = Played::taught();
        for nth in 0..12 {
            played.clock = played.clock.max(played.nth as i64 * EVERY) + 100_000 + nth * 700;
            let messages = played.heard_by(Pc { slower, late, ..BUSILY }, &slowly(draws(1, 60 + nth as usize))[20..]);
            for stroke in Played::strokes(&messages) {
                let (reports, off) = played.off(&stroke);
                assert_eq!(reports, stroke.len(), "the {nth}th, {slower} {late}");
                assert!(reports > 60 && off < ROUNDED, "{off} off, the {nth}th, {slower} {late}");
            }
        }
        assert_eq!((played.way.counts.by_reports, played.way.counts.lost), (12, 0), "{slower} {late}");
    }
}

// Straight on and as fast all along from where the pen comes in, no going of
// it tells which report a word is of. When it came does on a quiet PC, and on
// a busy one to within one at the best: a place told 4 ms too soon or too late
// is on the line yet, and what is not told goes by the driver's words.
#[test]
fn a_quick_line_straight_on_from_where_the_pen_comes_in_has_no_step_in_it() {
    let step = 400.0 * CINTIQ.per.0;
    for (pc, begins) in [(QUIETLY, 1), (BUSILY, 1), (Pc { slower: 2, late: 1_000, ..BUSILY }, 0)] {
        let mut played = Played::taught();
        let mut hands = draws(1, 90);
        straight_on(&mut hands);
        played.clock = played.nth as i64 * EVERY + 500_000;
        let messages = played.heard_by(pc, &hands);
        let stroke = Played::strokes(&messages).remove(0);
        assert_eq!((played.way.counts.by_reports, played.way.counts.went_over), (begins, 0));
        let (reports, off) = played.off(&stroke);
        assert!(reports >= 90 * begins as usize && off < 1.1 * step, "{reports} of 90, {off} of {step} a report");
        assert!(stroke.windows(2).all(|two| two[1].at.0 >= two[0].at.0 - ROUNDED), "{stroke:?}");
    }
}

// …and where it hardly goes, it is all one which it is.
#[test]
fn a_pen_that_stands_before_it_lands_goes_by_its_reports() {
    let mut played = Played::taught();
    let from = played.nth + 100;
    let mut hands = draws(1, 90);
    let lands = hands[40];
    for hand in &mut hands[..40] {
        (hand.x, hand.y) = (lands.x, lands.y);
    }
    played.hands.extend(vec![hands[0]; 100]);
    played.nth = from;
    let messages = played.play(&hands);
    let off = furthest(&Played::strokes(&messages)[0], &played.laid(from + 40..from + 130)).expect("each once");
    assert!(off < ROUNDED, "{off}");
    assert_eq!(played.way.counts.by_reports, 1);
}

// Its words are told of once they are.
#[test]
fn a_word_counts_as_beside_its_report_from_when_that_is_told() {
    let mut played = Played::new(CINTIQ);
    played.way.looked(Ok(FORM.clone()));
    let mut told = Vec::new();
    for hand in &draws(1, 90)[..30] {
        let before = played.way.counts.beside;
        played.play(&[*hand]);
        told.push(played.way.counts.beside - before);
    }
    let first = told.iter().position(|&words| words > 0).expect("told");
    assert_eq!(told[first..], vec![1; 30 - first], "each from there: {told:?}");
    // The first there is goes beside a report with the eighth, once the last it
    // may be of has come: which it is, the fifth of them tells.
    assert_eq!(first, 11, "none before it: {told:?}");
}

// How far a pen that is drawn by its driver's words got with its own reports.
#[test]
fn what_a_look_did_not_find_is_told() {
    let hands = &draws(2, 200)[..430];
    let mut ways = Ways::default();
    for nth in 0..hands.len() {
        // One that says no place, one that never says it is on the glass, and
        // one of keys.
        let [mut placeless, mut over] = [report(nth, hands[nth]), report(nth, hands[nth])];
        placeless[4..7].fill(0);
        over[3] = 0x20;
        for (device, bytes) in [(1, placeless), (2, over), (3, vec![0x11, 0])] {
            ways.report(device, Report { micros: nth as i64 * EVERY, bytes });
        }
        if let Some(said) = CINTIQ.word(hands, nth) {
            ways.message(&[said], Told::Went);
        }
        for (line, heard) in ways.to_learn() {
            ways.looked(line, learn(&heard));
        }
    }
    let told = Counts { reports: 3 * 430, words: 427, looks: 3, missing: Some(Missing::Tip), ..Counts::default() };
    assert_eq!(ways.counts(), (0, told));
    // Found at last, nothing is.
    ways.looked(Line { device: 2, id: 0x10, long: 16 }, Ok(FORM.clone()));
    assert_eq!(ways.counts().1.missing, Some(Missing::Across), "of the line that has none yet");
    ways.looked(Line { device: 1, id: 0x10, long: 16 }, Ok(FORM.clone()));
    assert_eq!(ways.counts().1.missing, Some(Missing::Across), "…and the keys'");
    ways.looked(Line { device: 3, id: 0x11, long: 2 }, Ok(FORM.clone()));
    assert_eq!(ways.counts().1.missing, None);
}

/// How many reports of a stroke go where the driver laid them before, once it
/// lays the tablet `by` pixels to the side and down.
fn before_it_follows(by: (f64, f64)) -> usize {
    let mut played = Played::taught();
    let from = played.nth;
    played.hands.extend(draws(1, 90));
    let mut messages = Vec::new();
    for nth in from..played.hands.len() {
        if nth == from + 80 {
            played.driver.from = (CINTIQ.from.0 + by.0, CINTIQ.from.1 + by.1);
        }
        played.report();
        messages.extend(played.word(nth));
    }
    let since = (from + 80) as i64 * EVERY;
    let as_before = |point: &&Place| {
        let hand = played.hands[(point.micros / EVERY) as usize];
        let (before, now) = (CINTIQ.at_once(hand), played.driver.at_once(hand));
        let off = |at: (f64, f64)| (point.at.0 - at.0).hypot(point.at.1 - at.1);
        point.micros >= since && off(before) < off(now)
    };
    let mut late: Vec<_> = Played::strokes(&messages)[0].iter().filter(as_before).copied().collect();
    late.dedup();
    late.len()
}

// Two pixels are as foretold, and are followed as soon as most of a few words
// say them; further, only once it is no report that was not the pen's place.
#[test]
fn a_tablet_laid_a_little_to_the_side_is_followed_sooner_than_one_laid_far() {
    for way in [(1.0, 0.0), (0.0, 1.0)] {
        let [near, far] = [1.8, 2.4].map(|by| before_it_follows((way.0 * by, way.1 * by)));
        assert!(near < 8 && far > near + 4, "{near} and {far} reports, {way:?}");
    }
}

// A pen that was away comes back anywhere, and a driver may lay the tablet a
// little otherwise there: what it said before is let go of at once.
#[test]
fn a_stroke_after_a_rest_is_laid_by_what_is_said_since() {
    let mut played = Played::taught();
    let hands = &draws(1, 90)[30..];
    let away = 100;
    played.hands.extend(vec![hands[0]; away]);
    played.nth += away;
    played.driver.from.0 += 10.0;
    let from = played.nth;
    let messages = played.play(hands);
    let off = furthest(&Played::strokes(&messages)[0], &played.laid(from + 10..from + 100)).expect("each once");
    assert!(off < ROUNDED, "{off}");
}

#[test]
fn a_line_of_reports_that_is_no_pen_s_is_looked_through_seldomer_and_seldomer() {
    let hands = draws(20, 200);
    let mut way = Way::default();
    let mut looks = Vec::new();
    for nth in 0..hands.len() {
        way.report(Report { micros: nth as i64 * EVERY, bytes: vec![0x11, 0, 0, 0] });
        let word = CINTIQ.word(&hands, nth);
        word.map(|said| way.message(&[said], Told::Went));
        if way.to_learn().is_some() {
            looks.push(nth);
        }
    }
    let between: Vec<_> = looks.windows(2).map(|two| two[1] - two[0]).collect();
    assert_eq!(between, [800, 1_600]);
}

/// Every line of a tablet's: its pen's, each by its device and which of
/// `hands` it tells — one that begins later than the first is known already —,
/// and what its keys say meanwhile.
fn ways(hands: &[Hand], lines: &[(isize, std::ops::Range<usize>)]) -> (Ways, Vec<Message>) {
    let (mut ways, mut messages, mut down) = (Ways::default(), Vec::new(), false);
    for nth in 0..hands.len() {
        let micros = nth as i64 * EVERY;
        ways.report(1, Report { micros, bytes: vec![0x11, (nth % 3) as u8] });
        for (device, _) in lines.iter().filter(|line| line.1.contains(&nth)) {
            ways.report(*device, Report { micros, bytes: report(nth, hands[nth]) });
        }
        for (device, _) in lines.iter().filter(|line| line.1.start == nth && nth > 0) {
            ways.looked(Line { device: *device, id: 0x10, long: 16 }, Ok(FORM.clone()));
        }
        let Some(said) = CINTIQ.word(hands, nth) else { continue };
        let told = match (down, said.down) {
            (false, true) => Told::Landed,
            (true, false) => Told::Lifted,
            _ => Told::Went,
        };
        down = said.down;
        messages.push((told, said, ways.message(&[said], told)));
        for (line, heard) in ways.to_learn() {
            ways.looked(line, learn(&heard));
        }
    }
    (ways, messages)
}

#[test]
fn a_stroke_goes_by_one_line_of_reports_whichever_others_there_are() {
    let hands = draws(3, 200);
    let laid: Vec<_> = hands[2 * 240 + 40..3 * 240].iter().map(|&hand| CINTIQ.at_once(hand)).collect();
    let whole = || 0..hands.len();
    // The pen's own beside the keys'; told twice, as a tablet's of two
    // collections may be; the other heard from as the pen lands, that is the
    // driver's words at first and has reports of its own later; and the other
    // alone from here on.
    let lines = [
        vec![(2, whole())],
        vec![(2, whole()), (3, whole())],
        vec![(2, whole()), (3, 2 * 240 + 39..hands.len())],
        vec![(2, 0..2 * 240), (3, whole())],
    ];
    for lines in &lines {
        let (ways, messages) = ways(&hands, lines);
        let stroke = Played::strokes(&messages).remove(2);
        let off = furthest(&stroke, &laid).expect("each once");
        assert!(off < ROUNDED, "{off}");
        let (strokes, counts) = ways.counts();
        assert_eq!((strokes, counts.found, counts.lost), (3, lines.len() as u64, 0));
    }
}

#[test]
fn no_more_lines_are_heard_than_a_tablet_has() {
    let mut ways = Ways::default();
    for id in 0..=255 {
        ways.report(1, Report { micros: 0, bytes: vec![id, 0] });
    }
    let form = learn(&heard(CINTIQ, &draws(2, 200))).expect("found");
    (0..=255).for_each(|id| ways.looked(Line { device: 1, id, long: 2 }, Ok(form.clone())));
    assert_eq!(ways.counts().1.found, 8);
}

#[test]
fn a_tablet_laid_anew_is_found_again_after_the_stroke_that_showed_it() {
    let mut played = Played::taught();
    // On one screen of the three from here on.
    played.driver.per = (0.0241 / 2.0, 0.0240 / 2.0);
    played.play(&draws(1, 90));
    assert_eq!((played.way.counts.lost, played.way.counts.found), (1, 1));
    let by_reports = played.way.counts.by_reports;
    played.play(&draws(3, 200));
    assert_eq!((played.way.counts.lost, played.way.counts.found), (1, 2));
    let from = played.nth;
    let messages = played.play(&draws(1, 90));
    let off = furthest(&Played::strokes(&messages)[0], &played.laid(from + 40..from + 130)).expect("each once");
    assert!(off < ROUNDED, "{off}");
    assert!(played.way.counts.by_reports > by_reports);
}

#[test]
fn a_word_out_of_its_place_as_the_pen_lifts_lets_go_of_no_form() {
    let mut played = Played::taught();
    let from = played.nth;
    played.hands.extend(draws(1, 90));
    for nth in from..played.hands.len() {
        played.report();
        let mut said = played.driver.word(&played.hands, nth).expect("a word");
        said.at.0 += if played.down && !said.down { 30.0 } else { 0.0 };
        played.says(&[said]);
    }
    assert_eq!((played.way.counts.by_reports, played.way.counts.lost), (1, 0));
}

// 🚨HOW HARD IS HARD IS ITS USER'S TO SET, between two runs as within one: a
// form that has it otherwise is let go of, and the one found next has it so.
#[test]
fn a_pen_set_to_be_harder_is_found_again_after_the_stroke_that_showed_it() {
    let mut played = Played::taught();
    played.driver.bend = 1.6;
    // It ends as light as strokes do, where either has it about the same.
    let mut hands = draws(1, 90);
    hands[100..].iter_mut().for_each(|hand| hand.hard *= 0.05);
    played.play(&hands);
    assert_eq!((played.way.counts.lost, played.way.counts.found), (1, 1));
    played.play(&draws(3, 200));
    assert_eq!((played.way.counts.lost, played.way.counts.found), (1, 2));
    let from = played.nth;
    let messages = played.play(&draws(1, 90));
    let mut points = Played::strokes(&messages).remove(0);
    points.dedup_by_key(|point| point.micros);
    assert_eq!(points.len(), 90, "each report once");
    for (point, hand) in points.iter().zip(&played.hands[from + 40..]) {
        assert!((point.pressure - (hand.hard / 8191.0).powf(1.6)).abs() < 0.02, "{point:?} of {hand:?}");
    }
}

// ⛔But not by a pen that rests on the glass too light for its driver, whose
// word then is that it is as hard as nothing.
#[test]
fn a_touch_too_light_for_the_driver_lets_go_of_no_form() {
    let mut played = Played::taught();
    played.driver.lands_at = 1_500.0;
    let mut hands = draws(1, 90);
    hands[..40].iter_mut().for_each(|hand| (hand.on, hand.hard) = (true, 1_400.0));
    played.play(&hands);
    assert_eq!(played.way.counts.lost, 0);
}

// …nor by a stroke harder than any it was found of, or a word now and then.
// A driver set to have the pen at its hardest before its tablet does says no
// more than that however hard it is pressed: a form of lighter hands is no
// other for it.
#[test]
fn a_form_is_kept_where_its_driver_says_the_hardest_there_is() {
    let mut played = Played::new(CINTIQ);
    let presses = |played: &mut Played, hands: &[Hand]| {
        let from = played.nth;
        played.hands.extend(hands);
        for nth in from..played.hands.len() {
            played.report();
            let Some(said) = played.driver.word(&played.hands, nth) else { continue };
            // By half as hard again as its tablet has it, and no harder.
            let hard = said.pressure.powf(1.0 / CINTIQ.bend);
            played.says(&[Said { pressure: (hard * 1.5).min(1.0), ..said }]);
            if let Some(heard) = played.way.to_learn() {
                played.way.looked(learn(&heard));
            }
        }
    };
    let light = |hand: Hand| Hand { hard: hand.hard * 0.8, ..hand };
    presses(&mut played, &draws(3, 200).into_iter().map(light).collect::<Vec<_>>());
    assert_eq!(played.way.counts.found, 1, "⛔premise: of hands that came to no end of it");
    let hard = |hand: Hand| Hand { hard: if hand.on { 8_000.0 } else { 0.0 }, ..hand };
    presses(&mut played, &draws(2, 200).into_iter().map(hard).collect::<Vec<_>>());
    assert_eq!((played.way.counts.found, played.way.counts.lost), (1, 0), "{:?}", played.way.counts);
}

// The words heard before its form was found tell which is whose as well: the
// stroke that lands right after goes by its reports.
#[test]
fn a_stroke_goes_by_a_form_found_just_before_it() {
    let mut played = Played::new(CINTIQ);
    let hands = draws(1, 90);
    played.play(&hands[..40]);
    played.way.looked(Ok(FORM.clone()));
    played.play(&hands[40..]);
    assert_eq!((played.way.counts.by_reports, played.way.counts.went_over), (1, 0));
}

#[test]
fn a_form_is_kept_through_pressures_it_never_saw() {
    let light = |hand: Hand| Hand { hard: hand.hard / 2.0, ..hand };
    let mut played = Played::new(CINTIQ);
    played.play(&draws(3, 200).into_iter().map(light).collect::<Vec<_>>());
    assert_eq!(played.way.counts.found, 1, "premise: of a light hand");
    let from = played.nth;
    played.hands.extend(draws(2, 200));
    for nth in from..played.hands.len() {
        played.report();
        let mut said = played.driver.word(&played.hands, nth).expect("a word");
        said.pressure = if said.down && nth % 15 == 0 { 0.9 } else { said.pressure };
        played.says(&[said]);
    }
    let counts = played.way.counts;
    assert_eq!((counts.found, counts.lost), (1, 0), "{counts:?}");
}

/// A line known by a run before from the first, and `hands` over it.
fn known(form: &Form, hands: &[Hand]) -> (Ways, Vec<Message>) {
    let line = Line { device: 2, id: 0x10, long: 16 };
    let (mut ways, mut messages, mut down) = (Ways::default(), Vec::new(), false);
    ways.known(line, form.clone());
    for nth in 0..hands.len() {
        ways.report(2, Report { micros: nth as i64 * EVERY, bytes: report(nth, hands[nth]) });
        // As the tablets are looked for again.
        ways.known(line, form.clone());
        let Some(said) = CINTIQ.word(hands, nth) else { continue };
        let told = match (down, said.down) {
            (false, true) => Told::Landed,
            (true, false) => Told::Lifted,
            _ => Told::Went,
        };
        down = said.down;
        messages.push((told, said, ways.message(&[said], told)));
        for (line, heard) in ways.to_learn() {
            ways.looked(line, learn(&heard));
        }
    }
    (ways, messages)
}

#[test]
fn a_run_s_first_stroke_goes_by_a_form_a_run_before_found() {
    let hands = draws(1, 90);
    let (ways, messages) = known(&FORM, &hands);
    let laid: Vec<_> = hands[40..130].iter().map(|&hand| CINTIQ.at_once(hand)).collect();
    let off = furthest(&Played::strokes(&messages)[0], &laid).expect("each once");
    assert!(off < ROUNDED, "{off}");
    let counts = ways.counts().1;
    assert_eq!((counts.by_reports, counts.looks, counts.found, counts.lost), (1, 0, 0, 0));
}

// ⚠️One of another setting is let go of as any, and never taken up again by
// the run that did.
#[test]
fn a_form_of_a_run_before_that_is_the_driver_s_no_more_is_found_anew() {
    let mut stale = FORM.clone();
    (stale.across.per, stale.down.per) = (stale.across.per * 2.0, stale.down.per * 2.0);
    let (ways, _) = known(&stale, &draws(5, 200));
    let counts = ways.counts().1;
    assert_eq!((counts.found, counts.lost), (1, 1), "{counts:?}");
    // Nor does it take the place of one this run found itself.
    let mut played = Played::new(CINTIQ);
    played.play(&draws(5, 200));
    played.way.known(stale.clone());
    played.play(&draws(1, 90));
    assert_eq!((played.way.counts.found, played.way.counts.lost), (1, 0));
    let hands = draws(5, 200);
    let messages = known(&stale, &hands).1;
    let laid: Vec<_> = hands[4 * 240 + 40..5 * 240].iter().map(|&hand| CINTIQ.at_once(hand)).collect();
    let off = furthest(&Played::strokes(&messages)[4], &laid).expect("each once");
    assert!(off < ROUNDED, "{off}");
}

// …and looked for as soon as the first was, however long that took to find.
#[test]
fn a_form_let_go_of_is_looked_for_as_soon_as_any() {
    let mut played = Played::new(CINTIQ);
    // Once in vain: a pen over the glass alone says nothing of its tip.
    let over: Vec<Hand> = draws(1, 450).into_iter().map(|hand| Hand { hard: 0.0, on: false, ..hand }).collect();
    played.play(&over);
    assert_eq!(played.way.counts.found, 0);
    played.play(&draws(5, 200));
    assert_eq!(played.way.counts.found, 1);
    played.driver.per = (0.0241 / 2.0, 0.0240 / 2.0);
    played.play(&draws(1, 90));
    played.play(&draws(3, 200));
    assert_eq!((played.way.counts.lost, played.way.counts.found), (1, 2));
}

#[test]
fn a_tablet_whose_form_is_not_found_is_drawn_by_the_driver_s_words() {
    let mut played = Played::new(CINTIQ);
    let messages = played.play(&draws(1, 150));
    assert!(messages.iter().all(|message| message.2.is_none()));
    assert_eq!(played.way.counts, Counts { reports: 230, words: 227, ..Counts::default() });
}
