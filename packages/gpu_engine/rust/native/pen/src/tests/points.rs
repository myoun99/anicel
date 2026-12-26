//! The book of the points the OS saw, and how a datum is paired with its
//! batch, on answers worked out here.

use crate::points::{
    Batch, Book, Driven, Kind, LATE_WITHIN, LATES, LOSSES, Lost, MOST_BATCHES, PLACERS, POINT_WORDS, Placed,
    Point, book,
};

/// A message's batch: its points at `xs` along y 0, one microsecond apart
/// from `from`, handed to Flutter at the last of them — of contact 1, a pen.
fn batch(from: i64, xs: &[f64]) -> Batch {
    of((1, Kind::Pen), from, xs)
}

/// [`batch`], of `contact` of a kind.
fn of((contact, kind): (u64, Kind), from: i64, xs: &[f64]) -> Batch {
    let points: Vec<_> =
        xs.iter().enumerate().map(|(at, &x)| Point::at(x, 0.0, from + at as i64)).collect();
    let told = points.last().expect("a point").micros;
    Batch { contact, kind, handed: (*xs.last().expect("a point"), 0.0), told, points }
}

/// When a datum is stamped, where a case is not of when: after every batch.
const BY_NOW: i64 = i64::MAX;

fn xs(points: &[Point]) -> Vec<f64> {
    points.iter().map(|point| point.x).collect()
}

#[test]
fn a_datum_is_handed_the_points_of_the_batch_that_ends_where_it_is_oldest_first() {
    let mut book = Book::EMPTY;
    book.write(batch(0, &[1.0, 2.0, 3.0]));
    book.write(batch(10, &[4.0, 5.0]));
    let first = book.take(Kind::Pen, (3.0, 0.0), BY_NOW).expect("the first batch ends at 3");
    assert_eq!(xs(&first), [1.0, 2.0, 3.0]);
    assert_eq!(first.iter().map(|point| point.micros).collect::<Vec<_>>(), [0, 1, 2]);
    assert_eq!(xs(&book.take(Kind::Pen, (5.0, 0.0), BY_NOW).expect("then the second")), [4.0, 5.0]);
    assert_eq!(book.passed(), 0);
}

#[test]
fn the_newest_of_a_kind_is_the_one_written_last_and_stays_in_the_book() {
    let mut book = Book::EMPTY;
    assert_eq!(book.newest(Kind::Mouse), None);
    book.write(of((9, Kind::Mouse), 0, &[1.0]));
    book.write(of((9, Kind::Mouse), 10, &[2.0]));
    book.write(batch(20, &[3.0]));
    let newest = book.newest(Kind::Mouse).expect("the mouse's second");
    assert_eq!(xs(&newest.points), [2.0]);
    assert_eq!(xs(&book.take(Kind::Mouse, (2.0, 0.0), BY_NOW).expect("still there")), [2.0]);
    assert_eq!(book.newest(Kind::Mouse), None, "the pen's alone waits");
}

#[test]
fn a_datum_no_batch_ends_at_reads_nothing_and_its_own_point_is_all_there_is() {
    let mut book = Book::EMPTY;
    book.write(batch(0, &[1.0, 2.0]));
    assert_eq!(book.take(Kind::Pen, (7.0, 0.0), BY_NOW), None);
    assert_eq!(xs(&book.take(Kind::Pen, (2.0, 0.0), BY_NOW).expect("still there")), [1.0, 2.0]);
    assert_eq!(book.passed(), 0);
}

#[test]
fn the_batches_before_a_datum_s_are_passed_by_and_counted() {
    let mut book = Book::EMPTY;
    book.write(batch(0, &[1.0]));
    book.write(batch(1, &[2.0]));
    book.write(batch(2, &[3.0]));
    assert_eq!(xs(&book.take(Kind::Pen, (3.0, 0.0), BY_NOW).expect("the third")), [3.0]);
    assert_eq!(book.passed(), 2, "each a message whose points the stroke did not get");
    assert_eq!(book.take(Kind::Pen, (1.0, 0.0), BY_NOW), None, "a passed batch is gone");
}

#[test]
fn a_message_handed_a_point_at_a_time_is_one_batch_at_its_end() {
    let mut book = Book::EMPTY;
    book.point(Point::at(1.0, 0.0, 0));
    book.point(Point::at(2.0, 0.0, 1));
    book.end(3, Kind::Pen, (2.0, 0.0));
    book.point(Point::at(5.0, 0.0, 2));
    book.end(3, Kind::Pen, (5.0, 0.0));
    assert_eq!(book.take(Kind::Pen, (2.0, 0.0), 0), None, "told when its newest was, and not before");
    assert_eq!(xs(&book.take(Kind::Pen, (2.0, 0.0), BY_NOW).expect("the first message")), [1.0, 2.0]);
    assert_eq!(xs(&book.take(Kind::Pen, (5.0, 0.0), BY_NOW).expect("the second, alone")), [5.0]);
}

#[test]
fn another_contact_s_batch_waits_for_its_own_datum() {
    // Two fingers in one UIKit set, handed in another order than written.
    let mut book = Book::EMPTY;
    book.write(of((1, Kind::Touch), 0, &[1.0, 2.0]));
    book.write(of((2, Kind::Touch), 0, &[7.0, 8.0]));
    let second = book.take(Kind::Touch, (8.0, 0.0), BY_NOW).expect("the second finger's");
    assert_eq!(xs(&second), [7.0, 8.0]);
    let first = book.take(Kind::Touch, (2.0, 0.0), BY_NOW).expect("the first's, kept");
    assert_eq!(xs(&first), [1.0, 2.0]);
    assert_eq!(book.passed(), 0);
}

// 🗣️H61 (유저 2026-11-18): 「정기적으로 일정구간에서 스트로크가 2개
// 겹쳐지는거같은데」. On Windows the cursor follows the pen: its move came
// in ahead of the pen's message that got there, on the same pixel, with
// the cursor's history since its last move — places the pen's batches had
// already handed the stroke.
#[test]
fn a_pen_s_datum_takes_the_pen_s_batch_not_the_cursor_s_that_ends_alike() {
    let mut book = Book::EMPTY;
    book.write(of((1, Kind::Pen), 0, &[1.0, 2.0]));
    book.write(of((u64::MAX, Kind::Mouse), 0, &[1.0, 2.0, 3.0, 4.0]));
    book.write(of((1, Kind::Pen), 3, &[3.0, 4.0]));
    assert_eq!(xs(&book.take(Kind::Pen, (2.0, 0.0), BY_NOW).expect("the pen's first")), [1.0, 2.0]);
    let pen = book.take(Kind::Pen, (4.0, 0.0), BY_NOW).expect("the pen's own");
    assert_eq!(xs(&pen), [3.0, 4.0], "not the cursor's way back over 1 and 2");
    let cursor = book.take(Kind::Mouse, (4.0, 0.0), BY_NOW).expect("the cursor's, for its own datum");
    assert_eq!(xs(&cursor), [1.0, 2.0, 3.0, 4.0]);
    assert_eq!(book.passed(), 0, "each read by its own");
}

#[test]
fn a_datum_of_a_kind_no_batch_there_is_of_reads_nothing() {
    let mut book = Book::EMPTY;
    book.write(of((1, Kind::Pen), 0, &[1.0, 2.0]));
    for kind in [Kind::Touch, Kind::Mouse, Kind::Trackpad, Kind::Unknown] {
        assert_eq!(book.take(kind, (2.0, 0.0), BY_NOW), None, "{kind:?}");
    }
    assert_eq!(book.passed(), 0, "and passes none by");
    assert!(book.take(Kind::Pen, (2.0, 0.0), BY_NOW).is_some(), "still the pen's");
}

#[test]
fn each_kind_is_named_by_its_own_number_and_no_other() {
    for kind in [Kind::Touch, Kind::Mouse, Kind::Pen, Kind::Trackpad, Kind::Unknown] {
        assert_eq!(Kind::named(kind as i32), Some(kind));
    }
    assert_eq!(Kind::named(-1), None);
    assert_eq!(Kind::named(5), None);
}

#[test]
fn the_app_s_number_of_a_kind_no_batch_has_takes_nothing() {
    // A place no other case hands at: the book is the app's one.
    let handed = (-1357.5, 2468.25);
    book().write(Batch { contact: 8, kind: Kind::Pen, handed, told: 0, points: vec![] });
    assert_eq!(crate::qa_pen_points_take(Kind::Mouse as i32, handed.0, handed.1, BY_NOW), -1);
    assert_eq!(crate::qa_pen_points_take(99, handed.0, handed.1, BY_NOW), -1);
    let before_it = crate::qa_pen_points_take(Kind::Pen as i32, handed.0, handed.1, -1);
    assert_eq!(before_it, -1, "a datum stamped before it was told");
    // Read past the FFI: what it takes it holds for one other case to read.
    assert_eq!(book().take(Kind::Pen, handed, BY_NOW), Some(vec![]), "still there");
}

/// Each reader names its contact's kind as its embedder names the datum's
/// to Flutter (3.47.4): flutter_window.cc's `pointerType` switch,
/// FlutterViewController.mm's `DeviceKindFromTouchType` and
/// AndroidTouchProcessor.java's `getPointerDeviceTypeForToolType`.
#[test]
fn each_reader_names_a_kind_as_its_embedder_names_the_datum_s() {
    // PT_POINTER 1 · PT_TOUCH 2 · PT_PEN 3 · PT_MOUSE 4 · PT_TOUCHPAD 5
    let windows: Vec<Kind> = (1..=5).map(Kind::of_windows_pointer).collect();
    assert_eq!(windows, [Kind::Mouse, Kind::Touch, Kind::Pen, Kind::Mouse, Kind::Trackpad]);
    // UITouchType: direct · indirect · pencil · indirectPointer · past them
    let uikit: Vec<Kind> = (0..=4).map(Kind::of_uikit_touch).collect();
    assert_eq!(uikit, [Kind::Touch, Kind::Touch, Kind::Pen, Kind::Mouse, Kind::Touch]);
    // TOOL_TYPE_: UNKNOWN 0 · FINGER 1 · STYLUS 2 · MOUSE 3 · ERASER 4
    let android: Vec<Kind> = (0..=4).map(Kind::of_android_tool).collect();
    assert_eq!(android, [Kind::Unknown, Kind::Touch, Kind::Pen, Kind::Mouse, Kind::Pen]);
}

#[test]
fn of_batches_that_end_alike_each_datum_takes_the_one_told_last_before_it() {
    // A pen held still: message after message ends on the same pixel.
    let mut book = Book::EMPTY;
    book.write(batch(0, &[1.0, 2.0]));
    book.write(batch(10, &[3.0, 2.0]));
    book.write(batch(20, &[4.0, 2.0]));
    assert_eq!(book.take(Kind::Pen, (2.0, 0.0), 0), None, "none told by then");
    assert_eq!(xs(&book.take(Kind::Pen, (2.0, 0.0), 1).expect("the first's")), [1.0, 2.0]);
    assert_eq!(xs(&book.take(Kind::Pen, (2.0, 0.0), 21).expect("the third's")), [4.0, 2.0]);
    assert_eq!(book.take(Kind::Pen, (2.0, 0.0), BY_NOW), None, "no datum is to come of the second");
    assert_eq!(book.passed(), 1);
}

/// Messages of one pen as a device had them, and the datums Flutter handed
/// the app of them, all once the app had stood: each message is written, and
/// then each datum asks. The hover Flutter makes up ahead of a press asks for
/// nothing (pen_path.dart `_pairs`) and is left out.
///
/// `messages`: where each ended, when its first point and its last were, and
/// how many it had. `datums`: where and when each was, and the message whose
/// points are its — none where a datum of its place and time took them.
fn after_a_stall(messages: &[((f64, f64), (i64, i64), usize)], datums: &[((f64, f64), i64, Option<usize>)]) -> Book {
    let mut book = Book::EMPTY;
    for &(handed, (first, last), count) in messages {
        let when = |nth: usize| match count {
            1 => last,
            _ => first + (last - first) * nth as i64 / (count as i64 - 1),
        };
        let points = (0..count).map(|nth| Point::at(handed.0, handed.1, when(nth))).collect();
        book.write(Batch { contact: 0, kind: Kind::Pen, handed, told: last, points });
    }
    for (nth, &(handed, at, its)) in datums.iter().enumerate() {
        let of = |points: Vec<Point>| (points[0].micros, points[points.len() - 1].micros, points.len());
        let meant = its.map(|message| {
            let (_, (first, last), count) = messages[message];
            (first, last, count)
        });
        assert_eq!(book.take(Kind::Pen, handed, at).map(of), meant, "datum {nth}");
    }
    book
}

// 🔬card a-stroke-that-ends-where-it-landed-loses-its-way-in-a-stall,
// 검증/메인PC 2026-12-25: a Galaxy Tab (SM-X910, Android 15) whose app stood
// for 3 s, its MotionEvents and its packets as they came. Two strokes that end
// where they landed; five of six had 4 to 16 of their 101 points.
#[test]
fn strokes_that_end_where_they_landed_have_every_point_a_galaxy_tab_had_of_them() {
    let ms = |ms: i64| 50_500_000_000 + ms * 1000;
    let one = |at, time| (at, (ms(time), ms(time)), 1);
    let (landed, landed_next) = ((660.0, 490.0), (660.0, 499.0));
    let messages = [
        ((796.25, 746.0), (ms(3154), ms(3185)), 9),
        one((797.5, 734.0), 3190),
        one(landed, 3251),
        ((661.25, 496.0), (ms(3256), ms(3687)), 109),
        one(landed, 3692),
        one(landed_next, 3753),
        ((697.5, 505.0), (ms(3757), ms(4073)), 80),
        ((666.25, 505.0), (ms(4077), ms(4173)), 25),
        ((661.25, 505.0), (ms(4177), ms(4189)), 4),
        one(landed_next, 4193),
    ];
    let datums = [
        ((796.25, 746.0), ms(3185), Some(0)),
        // The move Flutter makes up ahead of a lift, and the lift.
        ((797.5, 734.0), ms(3190), Some(1)),
        ((797.5, 734.0), ms(3190), None),
        (landed, ms(3251), Some(2)),
        ((661.25, 496.0), ms(3687), Some(3)),
        (landed, ms(3692), Some(4)),
        (landed, ms(3692), None),
        (landed_next, ms(3753), Some(5)),
        ((697.5, 505.0), ms(4073), Some(6)),
        ((666.25, 505.0), ms(4173), Some(7)),
        ((661.25, 505.0), ms(4189), Some(8)),
        (landed_next, ms(4193), Some(9)),
        (landed_next, ms(4193), None),
    ];
    let book = after_a_stall(&messages, &datums);
    assert_eq!(book.passed(), 0, "every message's points were some datum's");
    assert_eq!(book.batches(), 0, "and none is left");
}

// 🔬card an-old-pen-bunch-is-taken-at-the-same-pixel, 검증/서피스 2026-12-25: a
// Surface's pen over one pixel, a message every 5 ms, Flutter keeping to
// itself each that moved nowhere; the app stood, and the press took the first
// of them. (What this stroke's line was the view was never told, or not read:
// two-pen-strokes-in-one-stall-leave-a-thread.)
#[test]
fn a_press_takes_its_own_point_and_none_of_a_surface_pen_s_hovers_on_its_pixel() {
    let landed = (1491.0, 609.0);
    let us = |tenths: i64| 1_097_093_000_000 + tenths * 100;
    let mut messages: Vec<_> =
        (0..26).map(|nth| (landed, (us(-1000 + nth * 50), us(-1000 + nth * 50)), 1)).collect();
    messages.push((landed, (us(300), us(8689)), 9));
    let press = messages.len();
    messages.push((landed, (us(8700), us(8700)), 1));
    messages.push(((1536.0, 669.0), (us(8724), us(8724)), 1));
    let datums = [
        (landed, us(8709), Some(press)),
        ((1536.0, 669.0), us(8745), Some(press + 1)),
        ((1536.0, 669.0), us(8748), None),
    ];
    let book = after_a_stall(&messages, &datums);
    assert_eq!(book.batches(), 0, "none of the hovers is left for a later press");
}

// Android's clock is of whole milliseconds, and a message's two may be one.
#[test]
fn of_two_told_at_one_time_the_earlier_is_the_first_datum_s() {
    let mut book = Book::EMPTY;
    let told = |xs: &[f64]| Batch { told: 5_000, ..batch(0, xs) };
    book.write(told(&[1.0, 2.0]));
    book.write(told(&[2.0]));
    assert_eq!(xs(&book.take(Kind::Pen, (2.0, 0.0), 5_000).expect("the move's")), [1.0, 2.0]);
    assert_eq!(xs(&book.take(Kind::Pen, (2.0, 0.0), 5_000).expect("the lift's")), [2.0]);
    assert_eq!(book.passed(), 0);
}

// …and where the later one's datum comes, none is to come of the earlier: a
// contact's datums come in as its messages did.
#[test]
fn of_two_a_contact_told_at_one_time_the_one_passed_by_goes() {
    let mut book = Book::EMPTY;
    let told = |xs: &[f64]| Batch { told: 5_000, ..batch(0, xs) };
    book.write(told(&[1.0]));
    book.write(told(&[2.0]));
    assert!(book.take(Kind::Pen, (2.0, 0.0), 5_000).is_some());
    assert_eq!(book.take(Kind::Pen, (1.0, 0.0), 5_000), None);
    assert_eq!(book.passed(), 1);
}

// 관제 12-25: a pen and a finger down together, and none of either's points
// go with the other's.
#[test]
fn a_finger_s_batches_wait_for_their_own_datums_beside_a_pen_s() {
    let mut book = Book::EMPTY;
    let finger = |from, xs: &[f64]| of((2, Kind::Touch), from, xs);
    book.write(finger(0, &[70.0]));
    book.write(batch(9, &[1.0, 2.0]));
    book.write(finger(10, &[71.0, 72.0]));
    book.write(batch(20, &[3.0]));
    assert_eq!(xs(&book.take(Kind::Pen, (3.0, 0.0), 20).expect("the pen's second")), [3.0]);
    assert_eq!(xs(&book.take(Kind::Touch, (70.0, 0.0), 0).expect("the finger's first")), [70.0]);
    assert_eq!(xs(&book.take(Kind::Touch, (72.0, 0.0), 11).expect("and its second")), [71.0, 72.0]);
    assert_eq!(book.passed(), 1, "the pen's first");
}

// …and of two fingers', one's told at one time with the other's, or written
// after it, are still to be asked for.
#[test]
fn another_finger_s_batch_goes_where_it_was_written_and_told_before() {
    let finger = |contact, told, at: f64| of((contact, Kind::Touch), told, &[at]);
    let mut book = Book::EMPTY;
    book.write(finger(1, 5, 10.0));
    book.write(finger(1, 9, 11.0));
    book.write(finger(2, 9, 20.0));
    // Its clock behind the other's: written after it all the same.
    book.write(finger(1, 7, 12.0));
    assert!(book.take(Kind::Touch, (20.0, 0.0), 9).is_some());
    assert_eq!(book.take(Kind::Touch, (10.0, 0.0), 5), None, "its datum came before, or never");
    assert!(book.take(Kind::Touch, (11.0, 0.0), 9).is_some(), "of one message");
    assert!(book.take(Kind::Touch, (12.0, 0.0), 7).is_some());
    assert_eq!(book.passed(), 1);
}

#[test]
fn a_contact_s_clock_that_goes_back_is_its_messages_all_the_same() {
    let mut book = Book::EMPTY;
    book.write(batch(100, &[1.0, 2.0]));
    book.write(batch(50, &[3.0, 4.0]));
    book.write(batch(200, &[5.0, 6.0]));
    assert_eq!(xs(&book.take(Kind::Pen, (2.0, 0.0), 101).expect("the first")), [1.0, 2.0]);
    assert_eq!(xs(&book.take(Kind::Pen, (4.0, 0.0), 51).expect("told before it")), [3.0, 4.0]);
    assert_eq!(xs(&book.take(Kind::Pen, (6.0, 0.0), 201).expect("the third")), [5.0, 6.0]);
    assert_eq!(book.passed(), 0);
}

// A platform that stamps nothing writes no book (macOS, Linux): the datum's
// own point is all there is.
#[test]
fn a_datum_stamped_at_no_time_takes_none_of_what_was_told_since() {
    let mut book = Book::EMPTY;
    assert_eq!(book.take(Kind::Pen, (2.0, 0.0), 0), None);
    book.write(batch(1, &[1.0, 2.0]));
    assert_eq!(book.take(Kind::Pen, (2.0, 0.0), 0), None);
}

#[test]
fn a_message_that_says_nowhere_is_no_loss_as_it_goes() {
    let mut book = Book::EMPTY;
    let button = |told| Batch { contact: 1, kind: Kind::Pen, handed: (0.0, 0.0), told, points: vec![] };
    book.write(button(0));
    book.write(batch(1, &[1.0]));
    assert!(book.take(Kind::Pen, (1.0, 0.0), BY_NOW).is_some());
    for told in 0..=MOST_BATCHES {
        book.write(button(told as i64));
    }
    assert_eq!(book.passed(), 0);
}

// A stall of eight seconds of a 240 Hz pen: the book cut a batch to its
// newest 512 till 11-17, which no one asked for.
#[test]
fn a_batch_keeps_every_point_however_long_the_stall() {
    let mut book = Book::EMPTY;
    let many: Vec<f64> = (0..2000).map(|x| x as f64).collect();
    book.write(batch(0, &many));
    let kept = book.take(Kind::Pen, (*many.last().expect("many"), 0.0), BY_NOW).expect("kept");
    assert_eq!(xs(&kept), many);
    assert_eq!(book.lost(), [0; LOSSES], "nothing lost");
}

#[test]
fn the_app_reads_every_point_of_a_batch_it_takes_however_many() {
    // A place no other case hands at: the book is the app's one.
    let handed = (-4321.25, 9876.5);
    let mut last: Vec<_> = (0..1500).map(|at| Point::at(at as f64, handed.1, at)).collect();
    last.push(Point::at(handed.0, handed.1, 1500));
    book().write(Batch { contact: 7, kind: Kind::Pen, handed, told: 1500, points: last.clone() });

    let count = crate::qa_pen_points_take(Kind::Pen as i32, handed.0, handed.1, BY_NOW);
    let mut out = vec![0.0; POINT_WORDS * count as usize];
    // SAFETY: room for `count` points.
    let read = unsafe { crate::qa_pen_points_taken(out.as_mut_ptr(), count as usize) };

    assert_eq!(count, 1501);
    assert_eq!(read, 1501);
    // Bit for bit: a point the OS says nothing more of reads NaN.
    let bits = |words: &[f64]| words.iter().map(|word| word.to_bits()).collect::<Vec<_>>();
    let words: Vec<f64> = last.iter().flat_map(|point| point.words()).collect();
    assert_eq!(bits(&out), bits(&words));
    let mut again = vec![0.0; POINT_WORDS];
    // SAFETY: room for one point.
    let after = unsafe { crate::qa_pen_points_taken(again.as_mut_ptr(), 1) };
    assert_eq!(after, 0, "read once, let go of");
}

#[test]
fn a_loss_is_counted_by_its_why() {
    let mut book = Book::EMPTY;
    book.lose(Lost::Full);
    book.lose(Lost::Full);
    book.lose(Lost::Unread);
    assert_eq!(book.lost(), [2, 1]);
}

#[test]
fn a_pen_s_message_is_counted_by_how_late_it_was_heard() {
    let mut book = Book::EMPTY;
    // Its stamp and the clock are two readings: one may lie before the other.
    for micros in [-3, 0, 1000, 1001, 2000, 15_999, 16_000, 64_000, 64_001, 3_000_000] {
        book.heard(micros);
    }
    assert_eq!(book.late(), [3, 2, 0, 0, 2, 0, 1, 2]);
    assert_eq!((LATE_WITHIN[4], LATES), (16, 8));
}

#[test]
fn a_full_book_pushes_its_oldest_batch_out_and_counts_it() {
    let mut book = Book::EMPTY;
    for at in 0..=MOST_BATCHES {
        book.write(batch(at as i64, &[at as f64]));
    }
    assert_eq!(book.passed(), 1);
    assert_eq!(book.take(Kind::Pen, (0.0, 0.0), BY_NOW), None, "the oldest is gone");
    assert!(book.take(Kind::Pen, (1.0, 0.0), BY_NOW).is_some());
}

#[test]
fn a_point_the_os_says_nothing_more_of_reads_none_for_the_pen() {
    let words = Point::at(1.0, 2.0, 3).words();
    assert_eq!(words[..3], [1.0, 2.0, 3.0]);
    assert!(words[3..10].iter().all(|word| word.is_nan()));
    assert_eq!(words[10], 0.0);
}

#[test]
fn a_point_is_handed_to_the_app_where_when_and_as_the_pen_read() {
    let driven = Driven { pressure: 0.75, lean: Some((90.0, 0.5)), twist: Some(270.0), place: None };
    let point = Point { pressure: 0.5, tilt: 0.25, orientation: -1.5, driven: Some(driven), ..Point::at(1.5, 2.25, 7) };
    assert_eq!(point.words(), [1.5, 2.25, 7.0, 0.5, 0.25, -1.5, 0.75, 90.0, 0.5, 270.0, 0.0]);
    let by_a_report = Point { placed: Placed::ByReports, ..point };
    assert_eq!((by_a_report.words()[10], by_a_report.words()[..10] == point.words()[..10]), (1.0, true));
    // The packet of a device that declares no orientation and no twist.
    let bare = Point { driven: Some(Driven { lean: None, twist: None, ..driven }), ..point };
    assert_eq!(bare.words()[..7], point.words()[..7]);
    assert!(bare.words()[7..10].iter().all(|word| word.is_nan()), "no lean and no twist read");
    // A performance counter's microseconds a day after boot stay whole.
    assert_eq!(Point::at(0.0, 0.0, 86_400_000_001).words()[2], 86_400_000_001.0);
}

/// A point the view has at (10, 20) and the screen at (110, 220), its every
/// number told: a point is another by any that is none.
fn at_a_pixel() -> Point {
    let point = Point { pressure: 0.5, tilt: 0.25, orientation: -1.5, ..Point::at(10.0, 20.0, 7) };
    Point { asked: Some((110, 220, 5)), ..point }
}

// F-749: a line through whole pixels is a staircase.
#[test]
fn a_point_told_at_a_pixel_is_at_the_finer_place_within_a_pixel_of_it() {
    let point = at_a_pixel();
    let at = |place| {
        let finer = point.finer((110, 220), place);
        let whole = Point { x: point.x, y: point.y, placed: point.placed, ..finer };
        assert_eq!(whole, point, "its place alone");
        (finer.x, finer.y, finer.placed)
    };
    assert_eq!(at(Some((110.25, 219.5))), (10.25, 19.5, Placed::Finer));
    // In a pixel round it at most, as a packet's is held to the cursor.
    assert_eq!(at(Some((109.0, 221.75))), (9.0, 21.75, Placed::Finer));
    // Another screen's, or a part of the tablet's.
    assert_eq!(at(Some((112.0, 220.0))), (10.0, 20.0, Placed::Refused));
    assert_eq!(at(Some((110.0, 218.75))), (10.0, 20.0, Placed::Refused));
    assert_eq!(at(Some((f64::NAN, 220.0))), (10.0, 20.0, Placed::Refused));
    // No number is in the pixel at nothing, were the point there.
    let corner = point.finer((0, 0), Some((f64::NAN, f64::NAN)));
    assert_eq!((corner.x, corner.y, corner.placed), (10.0, 20.0, Placed::Refused));
    assert_eq!(at(None), (10.0, 20.0, Placed::ByTheOs));
}

#[test]
fn a_point_is_at_its_packet_s_place_where_nothing_told_it_finer_before() {
    let packet = |place| Some(Driven { pressure: 0.5, lean: None, twist: None, place });
    let told = at_a_pixel();
    let driven = told.driven_by(packet(Some((110.25, 220.75))));
    assert_eq!((driven.x, driven.y, driven.driven), (10.25, 20.75, packet(Some((110.25, 220.75)))));
    // The app reads a point that waited for its packet: paired again, and
    // where the packet put it once.
    let again = driven.driven_by(packet(Some((110.5, 220.5))));
    assert_eq!((again.x, again.y), (10.25, 20.75));
    let bare = told.driven_by(packet(None));
    assert_eq!((bare.x, bare.y, bare.driven), (10.0, 20.0, packet(None)));
    assert_eq!(told.driven_by(None), told);
    // One refused at its message is asked again of the packet heard since.
    let refused = told.finer((110, 220), Some((300.0, 220.0)));
    assert_eq!(refused.driven_by(packet(Some((110.5, 220.5)))).placed, Placed::Finer);
}

#[test]
fn the_points_the_app_takes_are_counted_by_who_told_their_place() {
    let point = at_a_pixel();
    let by = |placed| Point { placed, ..point };
    let mut book = Book::EMPTY;
    assert_eq!(book.placed(), [0; PLACERS]);
    book.count_placed(&[by(Placed::Finer), by(Placed::Refused), by(Placed::Finer), point]);
    book.count_placed(&[by(Placed::Finer), by(Placed::ByReports), by(Placed::ByReports)]);
    assert_eq!(book.placed(), [1, 3, 1, 2], "the OS's own, the finer, the refused, the tablet's reports'");
}

#[test]
fn the_app_reads_a_point_in_as_many_numbers_as_it_is_handed() {
    let dart = include_str!("../../../../../../../lib/src/native/qa_pen_points.dart");
    let declared = "static const int _words = ";
    let line = dart.lines().map(str::trim_start).find(|line| line.starts_with(declared)).expect(declared);
    let words: usize = line[declared.len()..].trim_end_matches(';').parse().expect(line);
    assert_eq!(words, POINT_WORDS, "qa_pen_points.dart reads a point as the book writes it");
}

#[test]
fn the_app_names_each_kind_by_the_book_s_own_number() {
    let dart = include_str!("../../../../../../../lib/src/native/qa_pen_points.dart");
    let mut named: Vec<(&str, i32)> = dart
        .lines()
        .map(str::trim)
        .filter(|line| line.starts_with("PointerDeviceKind."))
        .filter_map(|line| line.trim_end_matches(',').split_once(" => "))
        .flat_map(|(kinds, number)| {
            let number: i32 = number.parse().expect(number);
            kinds.split(" || ").map(move |kind| (kind.trim_start_matches("PointerDeviceKind."), number))
        })
        .collect();
    named.sort_unstable();
    let mut book = vec![
        ("touch", Kind::Touch as i32),
        ("mouse", Kind::Mouse as i32),
        ("stylus", Kind::Pen as i32),
        ("invertedStylus", Kind::Pen as i32),
        ("trackpad", Kind::Trackpad as i32),
        ("unknown", Kind::Unknown as i32),
    ];
    book.sort_unstable();
    assert_eq!(named, book, "qa_pen_points.dart names a datum's kind as the book reads it");
}
