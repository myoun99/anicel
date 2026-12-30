//! Whether a Mac keeps every point of a pen for an app whose main thread is
//! busy — on a Mac alone, which no machine of ours is (card F-749, 유저
//! 2026-12-25: whether every point is taken comes before how the line joins
//! them). Flutter's own thread on a Mac is the main one
//! (`FLTEnableMergedPlatformUIThread`, on from the engine's side): while the
//! app builds a frame there, nobody takes the pen's events off the queue,
//! and what the window server and AppKit do with those that wait is written
//! nowhere. Krita's lines came out jagged on a Mac while its main thread
//! stood (krita.org, 2018-06-04).
//!
//! So it is counted: a window of its own, pressed on; the drags a tablet's
//! driver sends, each with its number, posted to the window server while the
//! main thread sleeps; and then what is left of them on the queue. As AppKit
//! comes, and as the app asks it to be ([`pen::qa_pen_points_start`]).
//!
//! ⛔No `#[test]`: AppKit gives its events to the process's first thread
//! alone, which the harness keeps for itself — so this file is its own
//! (`harness = false`), and does nothing anywhere else.

#[cfg(not(target_os = "macos"))]
fn main() {}

#[cfg(target_os = "macos")]
fn main() {
    mac::main();
}

#[cfg(target_os = "macos")]
mod mac {
    use std::ffi::c_void;
    use std::time::{Duration, Instant};

    use objc2::encode::{Encode, Encoding, RefEncode};
    use objc2::rc::{Allocated, Retained, autoreleasepool};
    use objc2::runtime::{AnyClass, AnyObject, Bool};
    use objc2::msg_send;

    #[repr(C)]
    #[derive(Clone, Copy, Debug, PartialEq)]
    struct Point {
        x: f64,
        y: f64,
    }

    #[repr(C)]
    #[derive(Clone, Copy)]
    struct Size {
        width: f64,
        height: f64,
    }

    #[repr(C)]
    #[derive(Clone, Copy)]
    struct Rect {
        origin: Point,
        size: Size,
    }

    // SAFETY: CGPoint's, CGSize's and CGRect's own encodings.
    unsafe impl Encode for Point {
        const ENCODING: Encoding = Encoding::Struct("CGPoint", &[f64::ENCODING, f64::ENCODING]);
    }
    // SAFETY: as above.
    unsafe impl Encode for Size {
        const ENCODING: Encoding = Encoding::Struct("CGSize", &[f64::ENCODING, f64::ENCODING]);
    }
    // SAFETY: as above.
    unsafe impl Encode for Rect {
        const ENCODING: Encoding = Encoding::Struct("CGRect", &[Point::ENCODING, Size::ENCODING]);
    }

    /// A CGEventRef's target.
    #[repr(C)]
    struct CgEvent([u8; 0]);

    // SAFETY: CGEventRef's own encoding.
    unsafe impl RefEncode for CgEvent {
        const ENCODING_REF: Encoding = Encoding::Pointer(&Encoding::Struct("__CGEvent", &[]));
    }

    #[link(name = "AppKit", kind = "framework")]
    unsafe extern "C" {}

    #[link(name = "Foundation", kind = "framework")]
    unsafe extern "C" {
        static NSDefaultRunLoopMode: *const AnyObject;
    }

    #[link(name = "CoreGraphics", kind = "framework")]
    unsafe extern "C" {
        fn CGEventCreateMouseEvent(source: *const c_void, kind: u32, at: Point, button: u32) -> *mut CgEvent;
        fn CGEventSetIntegerValueField(event: *mut CgEvent, field: u32, value: i64);
        fn CGEventGetIntegerValueField(event: *mut CgEvent, field: u32) -> i64;
        fn CGEventSetDoubleValueField(event: *mut CgEvent, field: u32, value: f64);
        fn CGEventPost(tap: u32, event: *mut CgEvent);
        fn CGPreflightPostEventAccess() -> bool;
        fn CGMainDisplayID() -> u32;
        fn CGDisplayBounds(display: u32) -> Rect;
    }

    #[link(name = "CoreFoundation", kind = "framework")]
    unsafe extern "C" {
        fn CFRelease(object: *const c_void);
    }

    /// kCGEventLeftMouseDown, -Up and -Dragged — NSEvent's types too.
    const DOWN: u32 = 1;
    const UP: u32 = 2;
    const DRAGGED: u32 = 6;
    /// kCGMouseEventPressure and kCGMouseEventSubtype, kCGTabletEventPointPressure,
    /// kCGEventSourceUserData.
    const MOUSE_PRESSURE: u32 = 2;
    const MOUSE_SUBTYPE: u32 = 7;
    const POINT_PRESSURE: u32 = 19;
    const NUMBER: u32 = 42;
    const SUBTYPE_TABLET_POINT: i64 = 1;

    /// The window, in AppKit's points from the screen's lower left.
    const WINDOW: Rect = Rect { origin: Point { x: 160.0, y: 160.0 }, size: Size { width: 700.0, height: 400.0 } };

    /// How far apart a pen's points are: 250 a second.
    const APART: Duration = Duration::from_millis(4);

    fn class(name: &std::ffi::CStr) -> &'static AnyClass {
        AnyClass::get(name).unwrap_or_else(|| panic!("no {name:?}"))
    }

    /// The `number`th point's place, in CoreGraphics' points from the
    /// screen's top left: within the window, between two whole points.
    fn place(screen: f64, number: i64) -> Point {
        let along = (number % 600) as f64;
        Point { x: 200.0 + along + 0.375, y: screen - 360.0 + (number % 7) as f64 + 0.625 }
    }

    /// Posts what a tablet's driver does of its pen, wearing `number`.
    fn post(kind: u32, at: Point, number: i64) {
        // SAFETY: CoreGraphics' own calls, the event let go of once posted.
        unsafe {
            let event = CGEventCreateMouseEvent(std::ptr::null(), kind, at, 0);
            assert!(!event.is_null(), "no CGEvent");
            CGEventSetIntegerValueField(event, MOUSE_SUBTYPE, SUBTYPE_TABLET_POINT);
            CGEventSetDoubleValueField(event, MOUSE_PRESSURE, 0.5);
            CGEventSetDoubleValueField(event, POINT_PRESSURE, 0.5);
            CGEventSetIntegerValueField(event, NUMBER, number);
            // kCGHIDEventTap: where a driver's own come in.
            CGEventPost(0, event);
            CFRelease(event.cast());
        }
    }

    /// The button held down, and let go of however what holds it ends.
    ///
    /// ⚠️THE BUTTON IS THE MACHINE'S, NOT THIS PROCESS'S: one left down stays
    /// so for whoever sits at it. A press that never came to the window
    /// ended the run with no word up, and left the user's Mac with its left
    /// button held (검증/맥 2026-12-29, card a-pen-test-that-could-not-
    /// measure-leaves-the-mouse-button-down).
    struct Held {
        /// Where it is let go of.
        at: Point,
    }

    impl Held {
        fn down(at: Point) -> Self {
            let held = Held { at };
            post(DOWN, at, -1);
            held
        }
    }

    impl Drop for Held {
        fn drop(&mut self) {
            post(UP, self.at, -1);
            // On its way still: the process may end right behind this.
            std::thread::sleep(Duration::from_millis(50));
        }
    }

    /// Whether a press at `at` — CoreGraphics' points, from the screen's top
    /// left — would come to `window`: it is the one in front there. A system
    /// that keeps this app from the front (macOS 27 does one started by
    /// another's tool) hands the press to whatever stands there instead —
    /// somebody else's window.
    fn in_front(window: &AnyObject, screen: f64, at: Point) -> bool {
        let at = Point { x: at.x, y: screen - at.y };
        // SAFETY: +[NSWindow windowNumberAtPoint:belowWindowWithWindowNumber:]
        // and -[NSWindow windowNumber].
        unsafe {
            let there: isize =
                msg_send![class(c"NSWindow"), windowNumberAtPoint: at, belowWindowWithWindowNumber: 0isize];
            let own: isize = msg_send![window, windowNumber];
            there == own
        }
    }

    /// An event of the mouse's, as AppKit handed it.
    struct Came {
        kind: u32,
        number: i64,
        at: Point,
        time: f64,
    }

    /// Takes the app's events off its queue till none has come for
    /// `quiet`, or till `done` says so.
    fn take(app: &AnyObject, quiet: Duration, done: impl Fn(&[Came]) -> bool) -> Vec<Came> {
        let mut came = Vec::new();
        let mut last = Instant::now();
        while last.elapsed() < quiet && !done(&came) {
            autoreleasepool(|_| {
                // SAFETY: AppKit's own calls, on the main thread; the
                // event's place, time and CGEvent are read while the pool
                // holds it.
                unsafe {
                    let till: Retained<AnyObject> = msg_send![class(c"NSDate"), dateWithTimeIntervalSinceNow: 0.02f64];
                    let event: Option<Retained<AnyObject>> = msg_send![
                        app,
                        nextEventMatchingMask: u64::MAX,
                        untilDate: &*till,
                        inMode: &*NSDefaultRunLoopMode,
                        dequeue: Bool::YES,
                    ];
                    let Some(event) = event else { return };
                    let kind: usize = msg_send![&*event, type];
                    if ![DOWN, UP, DRAGGED].contains(&(kind as u32)) {
                        let _: () = msg_send![app, sendEvent: &*event];
                        return;
                    }
                    let made_of: *mut CgEvent = msg_send![&*event, CGEvent];
                    came.push(Came {
                        kind: kind as u32,
                        number: CGEventGetIntegerValueField(made_of, NUMBER),
                        at: msg_send![&*event, locationInWindow],
                        time: msg_send![&*event, timestamp],
                    });
                    last = Instant::now();
                }
            });
        }
        came
    }

    /// The app and its window, up and in front.
    fn open() -> (Retained<AnyObject>, Retained<AnyObject>) {
        // SAFETY: AppKit's own calls, on the main thread.
        unsafe {
            let app: Retained<AnyObject> = msg_send![class(c"NSApplication"), sharedApplication];
            // NSApplicationActivationPolicyRegular.
            let _: Bool = msg_send![&*app, setActivationPolicy: 0isize];
            let _: () = msg_send![&*app, finishLaunching];
            let raw: Allocated<AnyObject> = msg_send![class(c"NSWindow"), alloc];
            // Borderless, NSBackingStoreBuffered.
            let window: Retained<AnyObject> = msg_send![
                raw,
                initWithContentRect: WINDOW,
                styleMask: 0usize,
                backing: 2usize,
                defer: Bool::NO,
            ];
            let _: () = msg_send![&*window, setReleasedWhenClosed: Bool::NO];
            // NSPopUpMenuWindowLevel: over whatever the machine shows.
            let _: () = msg_send![&*window, setLevel: 101isize];
            let _: () = msg_send![&*window, orderFrontRegardless];
            let _: () = msg_send![&*app, activateIgnoringOtherApps: Bool::YES];
            (app, window)
        }
    }

    fn merges() -> bool {
        // SAFETY: +[NSEvent isMouseCoalescingEnabled].
        let merges: Bool = unsafe { msg_send![class(c"NSEvent"), isMouseCoalescingEnabled] };
        merges.as_bool()
    }

    /// A stroke of `points`, its drags posted `APART` while the main thread
    /// stands for all of them — or takes them as they come, `standing` not.
    /// How many never came; none where the press itself did not.
    fn stroke(app: &AnyObject, window: &AnyObject, screen: f64, points: i64, standing: bool) -> Option<i64> {
        if !in_front(window, screen, place(screen, 0)) {
            println!("  another window stands in front where the press would go: nothing was pressed");
            return None;
        }
        let mut held = Held::down(place(screen, 0));
        let pressed = take(app, Duration::from_secs(3), |came| came.iter().any(|event| event.kind == DOWN));
        if !pressed.iter().any(|event| event.kind == DOWN) {
            return None;
        }
        let posting = std::thread::spawn(move || {
            let from = Instant::now();
            for number in 0..points {
                let due = APART * (number as u32 + 1);
                std::thread::sleep(due.saturating_sub(from.elapsed()));
                post(DRAGGED, place(screen, number), number);
            }
        });
        let came = if standing {
            posting.join().expect("the pen's points posted");
            // What was posted last is on its way still.
            std::thread::sleep(Duration::from_millis(50));
            take(app, Duration::from_millis(600), |_| false)
        } else {
            let came = take(app, Duration::from_millis(600), |_| false);
            posting.join().expect("the pen's points posted");
            came
        };
        held.at = place(screen, points - 1);
        drop(held);
        take(app, Duration::from_secs(3), |came| came.iter().any(|event| event.kind == UP));

        let drags: Vec<&Came> = came.iter().filter(|event| event.kind == DRAGGED).collect();
        let numbers: Vec<i64> = drags.iter().map(|event| event.number).collect();
        let lost = (0..points).filter(|number| !numbers.contains(number)).count() as i64;
        let mut hole = 0;
        let mut longest = 0;
        for number in 0..points {
            hole = if numbers.contains(&number) { 0 } else { hole + 1 };
            longest = longest.max(hole);
        }
        let whole = drags.iter().filter(|event| event.at.x.fract() == 0.0 && event.at.y.fract() == 0.0).count();
        let apart = drags.windows(2).map(|two| (two[1].time - two[0].time) * 1000.0).fold(0.0, f64::max);
        println!(
            "  merging {} · main thread {} for {:>4} ms: posted {points}, came {}, lost {lost} (longest hole {longest}), \
             in order {}, on whole points {whole}, their own times at most {apart:.1} ms apart",
            if merges() { "on " } else { "off" },
            if standing { "stands" } else { "takes " },
            points * APART.as_millis() as i64,
            drags.len(),
            numbers.is_sorted(),
        );
        Some(lost)
    }

    pub(crate) fn main() {
        let (app, window) = open();
        // SAFETY: CoreGraphics' own calls.
        let (may, screen) = unsafe { (CGPreflightPostEventAccess(), CGDisplayBounds(CGMainDisplayID()).size.height) };
        println!("a pen's points through a busy app: may post events {may}, the screen {screen} points high");
        take(&app, Duration::from_millis(500), |_| false);
        // ⚠️Of a process with an app alone: with none, AppKit says it merges
        // nothing (🔬the CI's Mac, 2026-12-26: the unit tests' process was
        // answered false by a class nobody had told, this one true).
        assert!(merges(), "premise: AppKit merges an app's events till it is told");

        // A press that never comes is no word on the points: said, and red,
        // so it is not read as all of them having come.
        let not_measured = || -> ! {
            println!("  NOT MEASURED: no press came to the window");
            std::process::exit(1)
        };
        let strokes = [(50, false), (12, true), (50, true), (250, true), (750, true)];
        for (points, standing) in strokes {
            stroke(&app, &window, screen, points, standing).unwrap_or_else(|| not_measured());
        }
        assert_eq!(pen::qa_pen_points_start(), 1, "the app's own asking");
        assert!(!merges(), "AppKit merges them yet");
        let mut lost = Vec::new();
        for (points, standing) in strokes {
            lost.push(stroke(&app, &window, screen, points, standing).unwrap_or_else(|| not_measured()));
        }
        assert!(lost.iter().all(|&lost| lost == 0), "points lost with merging off, a stroke each: {lost:?}");
        println!("every point came, whatever the main thread did");
    }
}
