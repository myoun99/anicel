//! A pen message's points by its tablet's own reports (own_win.rs), heard on
//! one thread and laid on another, of the tablet made up in own_reports.rs.

use std::sync::{Mutex, MutexGuard, PoisonError};
use std::time::{Duration, Instant};

use super::own_kept::{CINTIQ_S, KeptIn, found};
use super::own_reports::{CINTIQ, EVERY, FORM, Hand, ROUNDED, draws, report};
use crate::own_kept::{Make, keep};
use crate::own_reports::{Counts, Missing, Told};
use crate::own_win::{counts, hear, hears, laid, turn};
use crate::points::{Driven, Placed, Point};
use crate::qa_pen_points_reports;

/// What is sent is the process's: one test of it at a time, each from off.
fn alone() -> MutexGuard<'static, ()> {
    static ALONE: Mutex<()> = Mutex::new(());
    let alone = ALONE.lock().unwrap_or_else(PoisonError::into_inner);
    turn(false);
    alone
}

/// Has more heard than waits for a message of the pen's, and nobody take any:
/// one report, over and over.
fn hears_more_than_waits() {
    let bytes = report(0, draws(1, 90)[0]);
    (0..100_000).for_each(|micros| hear(TABLET, &bytes, bytes.len(), micros));
}

/// Where the screen's nought is in the view.
const VIEW: (f64, f64) = (-100.0, 40.0);
const TABLET: isize = 7;

/// A driver's packet beside each point, leaning as the pen does.
const PACKET: Driven = Driven { pressure: 0.9, lean: Some((120.0, 0.5)), twist: Some(30.0), place: Some((1.0, 2.0)) };

/// The view's messages of `hands`, those from `from` on, as they come: each
/// message's points as the driver says them, and as they are laid.
fn plays(hands: &[Hand], from: usize) -> Vec<(Vec<Point>, Vec<Point>)> {
    goes_on(hands, from, false)
}

/// Turned to, with the form of the tablet's known from its first message on:
/// kept in a file by the name of `test`.
fn known(test: &str) -> KeptIn {
    let here = KeptIn::new(test);
    keep(found(0x10, FORM.clone()));
    turned_to();
    here
}

fn turned_to() {
    turn(true);
    hears(vec![(TABLET, CINTIQ_S)]);
}

/// [`plays`], with the pen `down` as it goes on.
fn goes_on(hands: &[Hand], from: usize, mut down: bool) -> Vec<(Vec<Point>, Vec<Point>)> {
    (from..hands.len()).filter_map(|nth| {
        let bytes = report(nth, hands[nth]);
        // Off this thread, as the receiver hears them.
        let long = bytes.len();
        let heard = || hear(TABLET, &bytes, long, nth as i64 * EVERY);
        std::thread::scope(|scope| scope.spawn(heard).join()).expect("heard");
        let said = CINTIQ.word(hands, nth)?;
        let told = match (down, said.down) {
            (false, true) => Told::Landed,
            (true, false) => Told::Lifted,
            _ => Told::Went,
        };
        down = said.down;
        let at = Point::at(said.at.0 + VIEW.0, said.at.1 + VIEW.1, said.micros);
        let packet = Point { driven: Some(PACKET), asked: Some((1, 2, 3)), ..at };
        let point = Point { pressure: said.pressure, tilt: 0.3, placed: Placed::Finer, ..packet };
        Some((vec![point], laid(vec![point], &[said.down], VIEW, told, 3)))
    }).collect()
}

/// Whether a message's points are laid as they came: a number none gave is
/// no other's equal.
fn as_the_driver_said((driver, points): &(Vec<Point>, Vec<Point>)) -> bool {
    format!("{driver:?}") == format!("{points:?}")
}

#[test]
fn nothing_is_heard_nor_laid_till_it_is_turned_on() {
    let _alone = alone();
    assert!(plays(&draws(1, 90), 0).iter().all(as_the_driver_said));
    assert_eq!(counts(), (0, Counts::default()));
}

#[test]
fn a_pen_s_points_are_where_its_tablet_said_once_its_form_is_found() {
    let _alone = alone();
    let here = KeptIn::new("win");
    // Another had its number before it, as one pulled out has.
    hears(vec![(TABLET, Make { product: 1, ..CINTIQ_S })]);
    hears(vec![(TABLET, CINTIQ_S), (TABLET + 1, Make { product: 0, ..CINTIQ_S })]);
    // What was heard before it was turned off is no part of it. ↩️It was: with
    // the test beneath run ahead of this one, on a busy machine, a pen was
    // heard to rest as long as reports wait, and its pressure was found wrong.
    turn(true);
    hears_more_than_waits();
    turn(false);
    turn(true);
    // Three strokes by the first look, which is all it takes.
    let mut hands = draws(3, 100);
    plays(&hands, 0);
    // Looked for on a thread of its own that gives way to every other, the pen
    // going on over the glass: as long as a busy machine takes.
    let since = Instant::now();
    while counts().1.found == 0 {
        assert!(since.elapsed() < Duration::from_secs(600), "the form is found");
        std::thread::sleep(Duration::from_millis(20));
        let from = hands.len();
        hands.extend(&draws(1, 90)[..10]);
        plays(&hands, from);
    }
    let from = hands.len();
    hands.extend(draws(1, 90));
    let messages = plays(&hands, from);
    let mut points: Vec<Point> = messages.iter().flat_map(|message| &message.1).copied().collect();
    points.retain(|point| point.placed == Placed::ByReports);
    points.dedup_by_key(|point| point.micros);
    assert_eq!(points.len(), 90, "each report with the pen on the glass, once");
    for (point, nth) in points.iter().zip(from + 40..) {
        let at = CINTIQ.at_once(hands[nth]);
        assert!((point.x - VIEW.0 - at.0).hypot(point.y - VIEW.1 - at.1) < ROUNDED, "{point:?} of {at:?}");
        assert_eq!(point.micros, nth as i64 * EVERY);
        // The rest of the pen is the driver's to say; its pressure is not.
        assert_eq!((point.tilt, point.asked), (0.3, None));
        assert_eq!(point.driven, Some(Driven { pressure: point.pressure, place: None, ..PACKET }));
        assert!((point.pressure - (hands[nth].hard / 8191.0).powf(0.8)).abs() < 0.02);
    }
    // Off the glass the driver's words are the pen's place.
    assert!(messages[..30].iter().all(as_the_driver_said));
    let strokes = counts().0;
    assert!(strokes > 3 && counts().1.by_reports == 1, "{:?}", counts());
    // As the app reads them (qa_pen_points.dart `reports`).
    let mut told = [7; 12];
    // SAFETY: as many as there is room for.
    assert_eq!(unsafe { qa_pen_points_reports(told.as_mut_ptr(), told.len()) }, 11);
    let of = counts().1;
    let heard = [strokes, hands.len() as u64, hands.len() as u64 - 3, of.looks, 0, of.beside];
    assert_eq!(told[..6], heard);
    assert_eq!(told[6..], [1, 0, 1, of.went_over, of.came_back, 7]);
    assert!(of.looks > 0 && of.beside > 0, "{of:?}");
    // Turned off, all of it is let go of.
    turn(false);
    assert_eq!(counts(), (0, Counts::default()));
    // But what was found is there for the next run, whose first stroke goes by
    // it: of this tablet's reports alone.
    let since = Instant::now();
    while !here.file.exists() {
        assert!(since.elapsed() < Duration::from_secs(60), "it is kept");
        std::thread::sleep(Duration::from_millis(5));
    }
    for (tablet, by_reports) in [(CINTIQ_S, 1), (Make { version: 1, ..CINTIQ_S }, 0)] {
        turn(true);
        hears(vec![(TABLET, tablet)]);
        plays(&draws(1, 90), 0);
        assert_eq!((counts().1.by_reports, counts().1.looks), (by_reports, 0), "{tablet:?}");
        turn(false);
    }
}

// The driver's words are where the pen was two reports and more ago: a line
// that went over to them in its middle would step back there.
#[test]
fn a_stroke_in_hand_as_it_is_turned_off_goes_on_by_its_reports_to_its_end() {
    let _alone = alone();
    let _here = known("mid");
    let by_reports = |messages: &[(Vec<Point>, Vec<Point>)]| {
        messages.iter().filter(|message| message.1.iter().any(|point| point.placed == Placed::ByReports)).count()
    };
    let hands = draws(1, 90);
    let on_glass = hands.iter().filter(|hand| hand.on).count();
    let whole = by_reports(&plays(&hands, 0));
    assert!(whole > on_glass / 2, "⛔premise: it goes by them, {whole} of {on_glass}");
    turn(false);
    turned_to();
    let half = 40 + on_glass / 2;
    let mut messages = plays(&hands[..half], 0);
    turn(false);
    assert_eq!(counts().0, 1, "the stroke in hand is still theirs");
    messages.extend(goes_on(&hands, half, true));
    assert_eq!(by_reports(&messages), whole);
    assert_eq!(counts(), (0, Counts::default()), "and nothing is once it is over");
    assert!(plays(&draws(1, 90), 0).iter().all(as_the_driver_said));
}

// …and one whose end the driver never told is over as the next lands.
#[test]
fn a_stroke_that_lands_after_it_is_turned_off_is_the_driver_s_whatever_was_in_hand() {
    let _alone = alone();
    let _here = known("lost");
    let hands = draws(1, 90);
    plays(&hands[..80], 0);
    turn(false);
    let lands = |&nth: &usize| CINTIQ.word(&hands, nth).is_some_and(|said| said.down);
    let landing = (0..hands.len()).find(lands).expect("it lands");
    assert!(plays(&hands, landing).iter().all(as_the_driver_said));
}

// …and one turned off and on again in the same stroke has lost nothing.
#[test]
fn a_stroke_in_hand_as_it_is_turned_off_and_on_again_is_as_if_it_never_was() {
    let _alone = alone();
    let _here = known("again");
    let hands = draws(1, 90);
    plays(&hands[..80], 0);
    turn(false);
    turn(true);
    goes_on(&hands, 80, true);
    assert_eq!((counts().0, counts().1.by_reports), (1, 1));
    turn(false);
    assert_eq!(counts(), (0, Counts::default()));
}

// Whoever reads the pen's workings has no other word of a look in vain.
#[test]
fn a_look_that_found_nothing_is_told_with_what_it_did_not_find() {
    let _alone = alone();
    turn(true);
    // A pen that stands over the glass says of no number which it is.
    let mut hands = vec![draws(1, 90)[0]; 450];
    plays(&hands, 0);
    let since = Instant::now();
    while counts().1.missing.is_none() {
        assert!(since.elapsed() < Duration::from_secs(600), "the look is told");
        std::thread::sleep(Duration::from_millis(5));
        let from = hands.len();
        hands.push(hands[0]);
        plays(&hands, from);
    }
    let mut told = [0; 11];
    // SAFETY: as many as there is room for.
    unsafe { qa_pen_points_reports(told.as_mut_ptr(), told.len()) };
    assert_eq!((told[3], told[4], told[6]), (1, Missing::Across as u64, 0));
    turn(false);
}

#[test]
fn the_app_reads_what_became_of_the_reports_as_it_is_written() {
    let dart = include_str!("../../../../../../../lib/src/native/qa_pen_points.dart");
    let between = |from: &str, to: &str| -> Vec<String> {
        let rest = dart.split_once(from).expect(from).1;
        let lines = rest.split_once(to).expect(to).0.lines().map(str::trim);
        lines.filter(|line| line.ends_with(',')).map(|line| line.trim_matches([',', '\'']).to_owned()).collect()
    };
    let read = between("_counts(_reports, 11) : const <int>[]) {", "] =>");
    let read: Vec<&str> = read.iter().map(|line| line.trim_start_matches("final ")).collect();
    // qa_pen_points_reports, in its order.
    let heard = ["strokes", "heard", "words", "looks", "missing", "beside"];
    assert_eq!(read, [heard.as_slice(), &["found", "lost", "byThem", "wentOver", "cameBack"]].concat());
    let parts = [Missing::Across, Missing::Down, Missing::Pressure, Missing::Tip];
    let said = between("static const List<String> missing = [", "];");
    assert_eq!(said.len(), 1 + parts.len());
    assert!(parts.iter().all(|part| said[*part as usize] == format!("{part:?}").to_lowercase()), "{said:?}");
}

#[test]
fn reports_nobody_takes_are_kept_to_a_number() {
    let _alone = alone();
    turn(true);
    let since = Instant::now();
    hears_more_than_waits();
    assert!(since.elapsed() < Duration::from_secs(20), "and none waited on");
    turn(false);
}
