//! THE POINTS THE OS SAW (H56) — every point a platform saw of a contact,
//! each with its own time, written down BEFORE Flutter hears of the message
//! that carries the newest of them, and read where that message's pointer
//! datum comes into the app (lib/src/native/qa_pen_points.dart).
//!
//! An embedder hands Flutter one point a message: the newest. The points
//! the OS merged into that message while the thread that takes the messages
//! was busy — Windows' pointer history and the mouse's move points, AppKit's
//! coalescing, UIKit's coalesced touches, Android's historical samples,
//! GDK's motion compression — none of the five embedders asks for (Flutter
//! 3.47.4), so a stroke drawn from the messages joined what was left with
//! long straight steps whenever the UI's thread was slow (🗣️유저 2026-11-14,
//! H56: 「점이 들어오는 길이 이상하지 않냐」 → 「플랫폼 구분없이
//! 통합해결」).
//!
//! One book for every platform, and no platform in it: a platform's reader
//! writes each message's points as one batch, the newest last, with the
//! point the embedder hands Flutter for that message and when; the app
//! pairs a pointer datum with its own message's batch ([`Book::take`]). Its
//! cases run on every host.
//!
//! Why FFI and not a channel: as the pen ledger's (ledger.rs) — a channel
//! message and a pointer event travel two queues with no order between
//! them, and a batch written before its message reaches Flutter, read while
//! its datum is handled, cannot arrive late.

use std::collections::VecDeque;
use std::sync::{Mutex, MutexGuard, PoisonError};

/// One point of a contact, as the OS saw it.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(crate) struct Point {
    /// Where, in the view's physical pixels, as finely as the OS or the
    /// tablet's driver says it ([`Point::finer`]).
    pub(crate) x: f64,
    pub(crate) y: f64,
    /// When the OS saw it, in microseconds on the clock Flutter stamps that
    /// platform's pointer data by.
    pub(crate) micros: i64,
    /// What a pointer datum carries of the pen, in a datum's own units —
    /// the pressure as a part of the device's range, 0..1; the tilt from
    /// upright and the orientation, in radians — and NaN where the reader
    /// gives none: the message's own datum says it then, as it did.
    pub(crate) pressure: f64,
    pub(crate) tilt: f64,
    pub(crate) orientation: f64,
    /// What the tablet DRIVER's packet that put the pen at the point says
    /// ([`Driven`]) — where the point is the pen's or a mouse's (a pen the
    /// OS hands over as a mouse) and a Wintab context heard that packet;
    /// None elsewhere.
    pub(crate) driven: Option<Driven>,
    /// Where that packet is asked for: the move as the OS kept it — the
    /// screen's pixel and the message clock's millisecond —, asked again as
    /// the app reads the point while it has no [`Point::driven`] yet
    /// (wintab.rs `pair`). None where no driver is asked.
    #[cfg_attr(not(windows), allow(dead_code))]
    pub(crate) asked: Option<(i32, i32, u32)>,
    /// Who told the place.
    pub(crate) placed: Placed,
}

/// Who told a point's place ([`Point::finer`]). Counted, and read loud
/// ([`Book::placed`]): a device whose every finer place is refused draws
/// through whole pixels as it did, and nothing else would say so.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum Placed {
    /// The OS, and nothing told it finer.
    ByTheOs,
    /// The digitizer or the tablet's driver, within a pixel of the OS's.
    Finer,
    /// The OS: a finer one was further than a pixel from it.
    Refused,
    /// The tablet's own report, before its driver smoothed it
    /// (own_reports.rs).
    #[cfg_attr(not(windows), allow(dead_code))]
    ByReports,
}

/// How many tellers a place has ([`Placed`]).
pub(crate) const PLACERS: usize = 4;

/// Whether two places are one as two tellers round a pen's place: a pixel
/// apart at most on each axis. The history and the message tell a move so
/// (points_win.rs `told_alike`), the driver's packet and the cursor it put
/// there (wintab.rs `Heard::along`), and a finer place and the OS's
/// ([`Point::finer`]).
#[cfg_attr(not(windows), allow(dead_code))]
pub(crate) fn a_pixel_apart(a: (i32, i32), b: (i32, i32)) -> bool {
    a.0.abs_diff(b.0) <= 1 && a.1.abs_diff(b.1) <= 1
}

/// The pixel `place` is in.
#[cfg_attr(not(windows), allow(dead_code))]
pub(crate) fn pixel_of((x, y): (f64, f64)) -> (i32, i32) {
    (x.floor() as i32, y.floor() as i32)
}

/// What the tablet DRIVER's packet that put the pen at a point says of the
/// pen (wintab.rs `Heard::at`, read as `Scales::reading` reads it): its
/// pressure, 0..1 of the device's axis; the pen top's compass bearing in
/// degrees (0 toward the top of the tablet, clockwise) and its altitude as
/// a part of a right angle (1 upright; below 0 with the eraser end down) —
/// None while the device declares no orientation —; and its twist about
/// the barrel in degrees, clockwise — None while it declares none.
///
/// 🚨ONE PACKET FOR THE WHOLE PEN (pen-points-are-taken-off-the-ui-thread,
/// 2026-11-18): the packet that gives a point its pressure gives it its
/// lean and its twist. The app read those off the driver's NEWEST packet
/// after the pressure had become the point's own, so a stall's merged
/// points leant as the pen leant when the message was handled.
#[cfg_attr(not(windows), allow(dead_code))]
#[derive(Clone, Copy, Debug, PartialEq)]
pub(crate) struct Driven {
    pub(crate) pressure: f64,
    pub(crate) lean: Option<(f64, f64)>,
    pub(crate) twist: Option<f64>,
    /// Where the packet has the pen on the screen, where the driver lays
    /// its packets finer than the screen's pixels.
    pub(crate) place: Option<(f64, f64)>,
}

/// The numbers a point is handed to the app as ([`Point::words`]).
pub(crate) const POINT_WORDS: usize = 11;

impl Point {
    /// A point the OS says nothing of but where and when.
    #[cfg_attr(target_os = "linux", allow(dead_code))]
    pub(crate) fn at(x: f64, y: f64, micros: i64) -> Self {
        Self {
            x,
            y,
            micros,
            pressure: f64::NAN,
            tilt: f64::NAN,
            orientation: f64::NAN,
            driven: None,
            asked: None,
            placed: Placed::ByTheOs,
        }
    }

    /// The point, told at the whole pixel `pixel` of the screen, where
    /// `place` has it there — or as it was, where that is no place of the
    /// pixel's ([`a_pixel_apart`]).
    ///
    /// 🚨A PEN'S PLACE IS NOT THE PIXEL IT IS ON (F-749, 🗣️유저 2026-12-24:
    /// 「스트로크 떨림 확인하니 tvp보다 더 우리앱이 떨리는거같기도하고?
    /// 보정off인상황에서」): Windows tells a move at a whole pixel of the
    /// screen, and a line through whole pixels is a staircase — of two
    /// canvas pixels a step at half its size. 🔬Main PC, the tablet over
    /// three screens: 8.6 of its units a pixel across and 10.4 down. Eleven
    /// curves of 유저's, how far the points strayed from the curve through
    /// their neighbours: 0.37 of a pixel at the whole ones, 0.10 at these.
    ///
    /// ⛔IT ONLY REFINES: a finer place is another teller's, laid on the
    /// screen by the tablet's own range, and where that is laid otherwise —
    /// a part of the tablet, another screen, another scale — it names
    /// another place. The pixel is the cursor's.
    #[cfg_attr(not(windows), allow(dead_code))]
    pub(crate) fn finer(self, pixel: (i32, i32), place: Option<(f64, f64)>) -> Self {
        let Some(place) = place else { return self };
        let (right, down) = (place.0 - f64::from(pixel.0), place.1 - f64::from(pixel.1));
        if !(right + down).is_finite() || !a_pixel_apart(pixel_of(place), pixel) {
            return Self { placed: Placed::Refused, ..self };
        }
        Self { x: self.x + right, y: self.y + down, placed: Placed::Finer, ..self }
    }

    /// The point with what the driver's packet at its place says of the
    /// pen — at the packet's finer place, where nothing told one before.
    #[cfg_attr(not(windows), allow(dead_code))]
    pub(crate) fn driven_by(self, driven: Option<Driven>) -> Self {
        let told = self.placed == Placed::Finer;
        let finer = driven.and_then(|driven| driven.place).filter(|_| !told);
        let at = self.asked.map(|(x, y, _)| (x, y));
        let point = at.map_or(self, |at| self.finer(at, finer));
        Self { driven, ..point }
    }

    /// The point as the app reads it (`qa_pen_points_take`): x, y, its time
    /// in microseconds — whole, below 2⁵³ for 285 years of a clock — the
    /// pressure, the tilt, the orientation, and the driver's pressure,
    /// bearing, altitude and twist ([`Driven`]); NaN for each that is none —
    /// and 1 where it is the pen's place in a report of its tablet's own.
    pub(crate) fn words(&self) -> [f64; POINT_WORDS] {
        let driven = self.driven;
        let lean = driven.and_then(|driven| driven.lean);
        [
            self.x,
            self.y,
            self.micros as f64,
            self.pressure,
            self.tilt,
            self.orientation,
            driven.map_or(f64::NAN, |driven| driven.pressure),
            lean.map_or(f64::NAN, |(bearing, _)| bearing),
            lean.map_or(f64::NAN, |(_, altitude)| altitude),
            driven.and_then(|driven| driven.twist).unwrap_or(f64::NAN),
            f64::from(u8::from(self.placed == Placed::ByReports)),
        ]
    }
}

/// 🚨WHAT MADE A CONTACT, AS ITS EMBEDDER NAMES A DATUM'S KIND TO FLUTTER
/// (H61): a datum's batch is one a contact of ITS OWN kind wrote
/// ([`Book::take`]) — a pen's two ends one kind, as the app reads them.
///
/// 🗣️유저 2026-11-18: 「정기적으로 일정구간에서 스트로크가 2개
/// 겹쳐지는거같은데」. Windows hands a pen over twice: its pointer messages,
/// and the moves of the cursor that follows it, which carry no pen's
/// signature and come in as a mouse (F-400) — the two ending on the same
/// pixel. The book paired by the pixel alone, and a mouse move hands the
/// cursor's NEWEST place however many of the pen's messages still wait
/// behind it, so a pen's datum could take the cursor's batch: the cursor's
/// history, every place the pen had gone since the cursor's last move —
/// and the stroke drew that stretch over again. ⚠️Read off the code and the
/// embedder (flutter_window.cc), not yet seen with a pen.
///
/// The number each is handed across the FFI by is its own.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
#[repr(i32)]
pub(crate) enum Kind {
    Touch = 0,
    Mouse = 1,
    Pen = 2,
    Trackpad = 3,
    Unknown = 4,
}

impl Kind {
    const ALL: [Self; 5] = [Self::Touch, Self::Mouse, Self::Pen, Self::Trackpad, Self::Unknown];

    /// The kind the app names a datum by (`qa_pen_points_take`) — none for
    /// a number no kind has.
    pub(crate) fn named(number: i32) -> Option<Self> {
        Self::ALL.into_iter().find(|kind| *kind as i32 == number)
    }

    /// A Windows pointer's, by its `POINTER_INFO.pointerType`, as
    /// flutter_window.cc names the datum (Flutter 3.47.4): a finger, a pen
    /// and a touchpad by theirs, every other a mouse. The mouse's own moves
    /// are a mouse's.
    #[cfg_attr(not(windows), allow(dead_code))]
    pub(crate) fn of_windows_pointer(pointer_type: i32) -> Self {
        match pointer_type {
            2 => Self::Touch,    // PT_TOUCH
            3 => Self::Pen,      // PT_PEN
            5 => Self::Trackpad, // PT_TOUCHPAD
            _ => Self::Mouse,
        }
    }

    /// A `UITouch`'s, by its `type`, as FlutterViewController.mm names the
    /// datum (`DeviceKindFromTouchType`): a finger direct or not a touch,
    /// the Pencil a pen, a pointer a mouse, any other a touch.
    #[cfg_attr(not(target_os = "ios"), allow(dead_code))]
    pub(crate) fn of_uikit_touch(touch_type: isize) -> Self {
        match touch_type {
            2 => Self::Pen,   // UITouchTypePencil
            3 => Self::Mouse, // UITouchTypeIndirectPointer
            _ => Self::Touch,
        }
    }

    /// An Android pointer's, by `MotionEvent.getToolType`, as
    /// AndroidTouchProcessor.java names the datum
    /// (`getPointerDeviceTypeForToolType`): the eraser a pen's other end,
    /// a tool it does not know unknown.
    #[cfg_attr(not(target_os = "android"), allow(dead_code))]
    pub(crate) fn of_android_tool(tool: i32) -> Self {
        match tool {
            1 => Self::Touch,     // TOOL_TYPE_FINGER
            2 | 4 => Self::Pen,   // TOOL_TYPE_STYLUS · TOOL_TYPE_ERASER
            3 => Self::Mouse,     // TOOL_TYPE_MOUSE
            _ => Self::Unknown,
        }
    }
}

/// A message's points, the newest last, and where the embedder hands
/// Flutter its point — in the shape the embedder hands it (Windows: the
/// message's whole screen pixels, put in the view; iOS: `locationInView`,
/// not the finer place; Android: `getX`/`getY`), and when: the key a datum
/// is paired with its batch by, among its [`Kind`]'s ([`Book::take`]). And
/// the OS's own name of the contact (a pointer's id; the mouse's one).
#[derive(Clone, Debug, PartialEq)]
pub(crate) struct Batch {
    pub(crate) contact: u64,
    pub(crate) kind: Kind,
    pub(crate) handed: (f64, f64),
    /// The time its datum is stamped, in microseconds: the message's own,
    /// where the embedder stamps a datum by it (iOS, Android) — or when the
    /// batch is written, where it stamps the moment it hands a message on
    /// (Windows): after this, and before the next message's.
    pub(crate) told: i64,
    /// None where the message says nowhere the contact has been: a mouse's
    /// button.
    pub(crate) points: Vec<Point>,
}

/// Far more messages than Flutter is ever behind by: a batch waits only
/// from its message's reading to its datum's.
pub(crate) const MOST_BATCHES: usize = 256;

/// 🚨WHY A MESSAGE'S POINTS DID NOT ALL REACH THE BOOK (H59 법 A — counted
/// first, before anything is done of them, card
/// pen-points-are-taken-off-the-ui-thread): each a message whose line has
/// a stretch the OS saw and no stroke got, read loud beside the batches
/// [`Book::passed`] by ([`Book::lost`]). Counted where the reader knows it
/// — one count a way, in this order. The book itself keeps every point a
/// reader writes ([`Book::write`]).
#[derive(Clone, Copy, Debug, PartialEq)]
pub(crate) enum Lost {
    /// The OS kept no more before them: every move Windows' mouse history
    /// handed back (`GetMouseMovePointsEx`, from the move asked) newer than
    /// the one written last (points_win.rs `mouse_lost`).
    Full,
    /// The history could not be read — the message's own point alone, or
    /// nothing of a pointer's message the OS would say nothing of. A mouse
    /// move Windows made and keeps none of reads so too.
    Unread,
}

/// How many ways a message's points are lost ([`Lost`]).
pub(crate) const LOSSES: usize = 2;

/// How late a pen's message was heard, in milliseconds, is counted within
/// each of these — and past them all ([`Book::heard`]).
pub(crate) const LATE_WITHIN: [i64; 7] = [1, 2, 4, 8, 16, 32, 64];
pub(crate) const LATES: usize = LATE_WITHIN.len() + 1;

/// Whether a reader writes the book here: on Windows points_win.rs, on iOS
/// and Android the Runner. macOS and Linux hand Flutter every point as a
/// datum of its own, and nobody there knows of one that never came.
///
/// 🚨What nobody counts is no nought (card a-lost-point-reads-as-none-on-mac-
/// and-linux, 관제 2026-12-25): the counts are told where this holds, and
/// told as uncounted elsewhere.
pub(crate) const WRITTEN: bool = cfg!(any(windows, target_os = "ios", target_os = "android"));

pub(crate) struct Book {
    batches: VecDeque<Batch>,
    /// The points a Runner has handed of a message it has not ended
    /// ([`Book::point`]).
    #[cfg_attr(not(target_os = "android"), allow(dead_code))]
    gathered: Vec<Point>,
    /// Batches no datum was paired with, passed by for a later one's — or
    /// pushed out for room. The app reads it loud: each is a message whose
    /// points the stroke did not get.
    passed: u64,
    /// The messages whose points did not all reach the book, by why
    /// ([`Lost`]).
    lost: [u64; LOSSES],
    /// The points the app took, by who told their place ([`Placed`]).
    placed: [u64; PLACERS],
    /// The messages of a pen on its tablet, by how late they were heard
    /// ([`LATE_WITHIN`]).
    late: [u64; LATES],
}

static BOOK: Mutex<Book> = Mutex::new(Book::EMPTY);

/// The app's book.
pub(crate) fn book() -> MutexGuard<'static, Book> {
    BOOK.lock().unwrap_or_else(PoisonError::into_inner)
}

impl Book {
    pub(crate) const EMPTY: Self = Self {
        batches: VecDeque::new(),
        gathered: Vec::new(),
        passed: 0,
        lost: [0; LOSSES],
        placed: [0; PLACERS],
        late: [0; LATES],
    };

    /// A point of the message a Runner is handing over a point at a time:
    /// Android's, which JNI hands numbers.
    #[cfg_attr(not(target_os = "android"), allow(dead_code))]
    pub(crate) fn point(&mut self, point: Point) {
        self.gathered.push(point);
    }

    /// The end of that message: what was gathered, as its batch.
    #[cfg_attr(not(target_os = "android"), allow(dead_code))]
    pub(crate) fn end(&mut self, contact: u64, kind: Kind, handed: (f64, f64)) {
        let points = std::mem::take(&mut self.gathered);
        // The newest is the message's own (PenPoints.kt).
        let told = points.last().map_or(i64::MIN, |newest| newest.micros);
        self.write(Batch { contact, kind, handed, told, points });
    }

    /// Writes a message's batch, every point of it.
    ///
    /// ↩️A batch kept its newest 512 points till 11-17 — H56's guess at a
    /// stall of two seconds of a 240 Hz pen — and the rest was counted lost
    /// (`Lost::Cut`): no one asked for the cut (H59 법 A, card
    /// pen-points-are-taken-off-the-ui-thread).
    pub(crate) fn write(&mut self, batch: Batch) {
        if self.batches.len() == MOST_BATCHES {
            let pushed = self.batches.pop_front();
            self.passed += u64::from(pushed.is_some_and(|batch| !batch.points.is_empty()));
        }
        self.batches.push_back(batch);
    }

    /// The points of the datum of `kind` Flutter was handed at `handed` and
    /// stamped `at`: its own message's batch — of those of that kind that end
    /// there, the one told last by then ([`Batch::told`]). None where there is
    /// none, and nothing is read: the datum's own point is all there is of it
    /// (a message no reader wrote).
    ///
    /// 🚨BY WHEN, NOT WHERE ALONE (cards an-old-pen-bunch-is-taken-at-the-
    /// same-pixel and a-stroke-that-ends-where-it-landed-loses-its-way-in-a-
    /// stall; 🔬검증/서피스 and 검증/메인PC 2026-12-25). ↩️The oldest unread
    /// one that ended there was taken: a pen comes to a pixel again and
    /// again, and Flutter keeps to itself a hover that moved nowhere, so its
    /// batch stayed. A press took a hover's of minutes before — or, where a
    /// stroke ended on the pixel it began on, its lift's, and all of its line
    /// was passed by.
    ///
    /// 🚨AND WHAT WAS TOLD BEFORE IT GOES: datums come in as their messages
    /// did, so no datum is to come of a batch written before it — of its own
    /// contact, or of one of its kind told earlier: a pen that goes away and
    /// comes back is another contact. Another finger's told at one time with
    /// it waits: a message of several may be handed on in another order than
    /// written (UIKit's set of touches). ⛔Nothing of another kind's: a
    /// finger's beside a pen's, the cursor's that follows it, go with their
    /// own.
    pub(crate) fn take(&mut self, kind: Kind, handed: (f64, f64), at: i64) -> Option<Vec<Point>> {
        let its = |batch: &&Batch| batch.kind == kind && batch.handed == handed && batch.told <= at;
        let told = self.batches.iter().filter(its).map(|batch| batch.told).max()?;
        // Of two told at one time — a clock of whole milliseconds — the
        // earlier: the later is the next datum's.
        let nth = self.batches.iter().position(|batch| its(&batch) && batch.told == told)?;
        let batch = self.batches.remove(nth)?;
        let mut before = nth;
        self.batches.retain(|other| {
            let earlier = before > 0;
            before = before.saturating_sub(1);
            let went_before = other.kind == batch.kind && other.told < batch.told;
            let gone = earlier && (other.contact == batch.contact || went_before);
            self.passed += u64::from(gone && !other.points.is_empty());
            !gone
        });
        Some(batch.points)
    }

    /// The batch of `kind` written last, where it still waits.
    #[cfg_attr(not(windows), allow(dead_code))]
    pub(crate) fn newest(&self, kind: Kind) -> Option<Batch> {
        self.batches.iter().rev().find(|batch| batch.kind == kind).cloned()
    }

    /// How many batches wait for their datums.
    #[cfg(test)]
    pub(crate) fn batches(&self) -> usize {
        self.batches.len()
    }

    /// How many batches were passed by ([`Book::passed`]).
    pub(crate) fn passed(&self) -> u64 {
        self.passed
    }

    /// A message whose points did not all reach the book, for `why`.
    pub(crate) fn lose(&mut self, why: Lost) {
        self.lost[why as usize] += 1;
    }

    /// How many messages' points did not all reach the book, by why, in
    /// [`Lost`]'s order.
    pub(crate) fn lost(&self) -> [u64; LOSSES] {
        self.lost
    }

    /// Counts a pen's message heard `micros` after the driver stamped the
    /// point it hands on.
    ///
    /// 🚨WHAT NO POSTED STROKE SHOWS (card the-line-stands-within-ten-ms-of-
    /// the-pen, 2026-12-26): Windows hands a thread the messages posted to
    /// it before a device's own, and the engine's tasks wake it by a posted
    /// one — a pen waits behind them, a stroke a test posts goes in turn. So
    /// the hand's own strokes are counted, where they are drawn.
    #[cfg_attr(not(windows), allow(dead_code))]
    pub(crate) fn heard(&mut self, micros: i64) {
        let within = LATE_WITHIN.iter().position(|end| micros <= end * 1000);
        self.late[within.unwrap_or(LATE_WITHIN.len())] += 1;
    }

    /// How many messages of a pen were heard how late, in [`LATE_WITHIN`]'s
    /// order, those past it last.
    pub(crate) fn late(&self) -> [u64; LATES] {
        self.late
    }

    /// Counts `points`, as the app takes them, by who told their place.
    pub(crate) fn count_placed(&mut self, points: &[Point]) {
        for point in points {
            self.placed[point.placed as usize] += 1;
        }
    }

    /// How many points the app took, by who told their place, in
    /// [`Placed`]'s order.
    pub(crate) fn placed(&self) -> [u64; PLACERS] {
        self.placed
    }
}
