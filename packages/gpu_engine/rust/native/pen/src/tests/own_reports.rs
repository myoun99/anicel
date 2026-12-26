//! The tablet's own reports found out and drawn by (own_reports.rs), on a
//! tablet and a driver made up here to what 검증/메인PC measured of the
//! Cintiq's (card a-real-pens-line-trails-more-than-a-mouses): a report every
//! 4 ms, a word of the driver's a millisecond after each, its place the mean
//! of four and its pressure and landing two reports late.

use std::collections::VecDeque;
use std::sync::LazyLock;

use crate::own_reports::{Counts, Field, Form, Heard, Line, Mean, Place, Report, Said, Told, Way, Ways, learn};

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
}

pub(super) const CINTIQ: Driver = Driver {
    place: Mean { of: 4, past: 0 },
    pressure: Mean { of: 1, past: 2 },
    per: (0.0241, 0.0240),
    from: (-2560.0, 300.0),
    lands_at: 1.0,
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
        // Its user pressed the pen to be bent a little.
        let pressure = (hard / 8191.0).powf(0.8);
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
}

/// What one message put into a line: what it told, and the points — none
/// where the driver's word is its own.
type Message = (Told, Said, Option<Vec<Place>>);

impl Played {
    fn new(driver: Driver) -> Self {
        Self { way: Way::default(), driver, hands: Vec::new(), nth: 0, down: false }
    }

    fn report(&mut self) {
        let bytes = report(self.nth, self.hands[self.nth]);
        self.way.report(Report { micros: self.nth as i64 * EVERY, bytes });
        self.nth += 1;
    }

    fn word(&mut self, nth: usize) -> Option<Message> {
        let said = self.driver.word(&self.hands, nth)?;
        let told = match (self.down, said.down) {
            (false, true) => Told::Landed,
            (true, false) => Told::Lifted,
            _ => Told::Went,
        };
        self.down = said.down;
        Some((told, said, self.way.message(&[said], told)))
    }

    /// Plays `hands` on, a form learnt as soon as one is asked for.
    fn play(&mut self, hands: &[Hand]) -> Vec<Message> {
        let from = self.nth;
        self.hands.extend(hands);
        (from..self.hands.len()).filter_map(|nth| {
            self.report();
            let message = self.word(nth);
            if let Some(form) = self.way.to_learn().and_then(|heard| learn(&heard)) {
                self.way.found(form);
            }
            message
        }).collect()
    }

    /// One that knows the Cintiq's form, the pen over its glass.
    fn taught() -> Self {
        static FORM: LazyLock<Form> = LazyLock::new(|| learn(&heard(CINTIQ, &draws(2, 200))).expect("found"));
        let mut played = Self::new(CINTIQ);
        played.way.found(FORM.clone());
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

#[test]
fn the_form_of_a_report_is_found_by_what_the_driver_says_of_it() {
    let form = learn(&heard(CINTIQ, &draws(2, 200))).expect("found");
    for (made, from, per) in [(form.across, 32, 0.0241), (form.down, 56, 0.0240)] {
        assert_eq!(made.mean, Mean { of: 4, past: 0 });
        // As fine as the tablet has it: what stands below is less than one.
        let below = f64::from(from - i32::try_from(made.field.from).expect("a bit"));
        assert!((0.0..=8.0).contains(&below), "{made:?}");
        assert!((made.per * below.exp2() / per - 1.0).abs() < 0.002, "{made:?}");
    }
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
    assert!(without(|_| {}).is_some());
    assert_eq!(without(|bytes| bytes[4..7].fill(0)), None, "no word of across");
    assert_eq!(without(|bytes| bytes[7..10].fill(0)), None, "nor down");
    assert_eq!(without(|bytes| bytes[10..12].fill(0)), None, "nor how hard");
    assert_eq!(without(|bytes| bytes[3] = 0x20), None, "nor whether it is on the glass");
    assert_eq!(without(Vec::clear), None);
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
    // Too few words, a pen that hardly goes, and one that never lifts.
    assert_eq!(learn(&heard(CINTIQ, &draws(1, 100))), None);
    let mut slow = draws(2, 200);
    for hand in &mut slow {
        (hand.x, hand.y) = (60_000.0 + hand.x / 1_000.0, 30_000.0 + hand.y / 1_000.0);
    }
    assert_eq!(learn(&heard(CINTIQ, &slow)), None);
    assert_eq!(learn(&heard(CINTIQ, &draws(1, 500)[50..450])), None);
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
    // It stood for no longer than the driver is behind.
    let longest = stroke.windows(2).map(|two| two[1].at.0 - two[0].at.0).fold(0.0, f64::max);
    assert!(longest < 2.1 * 400.0 * CINTIQ.per.0, "{longest}");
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

/// Every line of a tablet's: its pen's, and what its keys say meanwhile.
fn ways(hands: &[Hand], lines: &[isize]) -> (Ways, Vec<Message>) {
    let (mut ways, mut messages, mut down) = (Ways::default(), Vec::new(), false);
    for nth in 0..hands.len() {
        let micros = nth as i64 * EVERY;
        ways.report(1, Report { micros, bytes: vec![0x11, (nth % 3) as u8] });
        lines.iter().for_each(|&device| ways.report(device, Report { micros, bytes: report(nth, hands[nth]) }));
        let Some(said) = CINTIQ.word(hands, nth) else { continue };
        let told = match (down, said.down) {
            (false, true) => Told::Landed,
            (true, false) => Told::Lifted,
            _ => Told::Went,
        };
        down = said.down;
        messages.push((told, said, ways.message(&[said], told)));
        for (line, heard) in ways.to_learn() {
            if let Some(form) = learn(&heard) {
                ways.found(line, form);
            }
        }
    }
    (ways, messages)
}

#[test]
fn a_stroke_goes_by_one_line_of_reports_whichever_others_there_are() {
    let hands = draws(3, 200);
    let laid: Vec<_> = hands[2 * 240 + 40..3 * 240].iter().map(|&hand| CINTIQ.at_once(hand)).collect();
    // The pen's own beside the keys'; and told twice, as a tablet's of two
    // collections may be.
    for lines in [&[2][..], &[2, 3]] {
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
    (0..=255).for_each(|id| ways.found(Line { device: 1, id, long: 2 }, form.clone()));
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
fn a_tablet_whose_form_is_not_found_is_drawn_by_the_driver_s_words() {
    let mut played = Played::new(CINTIQ);
    let messages = played.play(&draws(1, 150));
    assert!(messages.iter().all(|message| message.2.is_none()));
    assert_eq!(played.way.counts, Counts::default());
}
