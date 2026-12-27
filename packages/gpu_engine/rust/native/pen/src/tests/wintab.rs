//! The Wintab half played a driver (wintab_fake) and asked as the bridge
//! asks: what it answers and what it asks the driver, bit for bit, as the
//! C's were measured on the same packets (2026-11-07) and on answers worked
//! out here.

use std::sync::{Mutex, MutexGuard, OnceLock, PoisonError};

use windows::Win32::Foundation::{HMODULE, HWND, LPARAM, LRESULT, WPARAM};
use windows::Win32::System::LibraryLoader::{GetModuleHandleW, GetProcAddress, LoadLibraryW};
use windows::Win32::Foundation::{POINT, RECT, TRUE};
use windows::Win32::Graphics::Dwm::{DWMWA_CLOAK, DWMWA_CLOAKED, DwmGetWindowAttribute, DwmSetWindowAttribute};
use windows::Win32::Graphics::Gdi::ClientToScreen;
use windows::Win32::UI::Input::Pointer::POINTER_INFO;
use windows::Win32::UI::WindowsAndMessaging::{
    CreateWindowExW, DefWindowProcW, DestroyWindow, GetCursorPos, GetMessageTime, MSG, PM_REMOVE, PT_MOUSE, PT_PEN, PT_TOUCH, PT_TOUCHPAD,
    PeekMessageW, PostMessageW, RegisterClassW, SW_SHOWNOACTIVATE, ShowWindow, WM_CAPTURECHANGED,
    WM_LBUTTONDBLCLK, WM_LBUTTONDOWN, WM_LBUTTONUP, WM_MBUTTONDBLCLK, WM_MBUTTONDOWN, WM_MBUTTONUP,
    WM_MOUSEMOVE, WM_NCDESTROY, WM_NULL, WM_POINTERDOWN, WM_POINTERENTER, WM_POINTERLEAVE, WM_POINTERUP,
    WM_POINTERUPDATE, WM_RBUTTONDBLCLK, WM_RBUTTONDOWN, WM_RBUTTONUP, WM_TIMER, WM_XBUTTONDBLCLK, WM_XBUTTONDOWN, WM_XBUTTONUP, WNDCLASSW, WS_CHILD,
    WS_EX_NOACTIVATE, WS_EX_NOREDIRECTIONBITMAP, WS_EX_TOOLWINDOW, WS_POPUP, WS_VISIBLE,
    SWP_NOACTIVATE, SWP_NOSIZE, SWP_NOZORDER, SetMessageExtraInfo, SetWindowPos,
};
use windows::core::{HSTRING, PCWSTR, s, w};
use wintab32::{
    Axis, Context, IN_EXTENT, MOVE_MASK, OPTIONS, OUT_EXTENT, OUT_ORIGIN, PACKET_DATA, PACKET_MODE,
    Packet, Script, Seen,
};

use super::cursor_along::{ON_THE_GLASS, Stood};
use crate::mouse_kept::{Read, Sent, WM_MOUSELEAVE};
use crate::points::{Driven, Point};
use crate::points_win::{Digitizer, Move};
use crate::wintab::{self, Heard, Output, QUEUE, Refusal, Scales, Screen};

/// The `qat_*` exports of one reader.
#[derive(Clone, Copy)]
struct Reader {
    abi_version: unsafe extern "C" fn() -> i32,
    available: unsafe extern "C" fn() -> i32,
    device_name: unsafe extern "C" fn(*mut u16, i32) -> i32,
    open: unsafe extern "C" fn(i32) -> i32,
    poll: unsafe extern "C" fn(*mut f32, i32) -> i32,
    close: unsafe extern "C" fn(),
}

const RUST: Reader = Reader {
    abi_version: crate::qat_abi_version,
    available: crate::qat_available,
    device_name: crate::qat_device_name,
    open: crate::qat_open,
    poll: crate::qat_poll,
    close: crate::qat_close,
};

/// The fake driver's own exports.
struct Driver {
    play: unsafe extern "C" fn(*const Script),
    seen: unsafe extern "C" fn(*mut Seen),
}

/// The fake driver, loaded before the reader looks for wintab32.dll — and
/// so the one it finds — with the tests that play it one at a time: the
/// driver, the reader's context and the app's window are the process's own.
fn driver() -> (&'static Driver, MutexGuard<'static, ()>) {
    static DRIVER: OnceLock<Driver> = OnceLock::new();
    static ONE_AT_A_TIME: Mutex<()> = Mutex::new(());
    let turn = ONE_AT_A_TIME.lock().unwrap_or_else(PoisonError::into_inner);
    let driver = DRIVER.get_or_init(|| {
        let exe = std::env::current_exe().expect("the test binary");
        let path = exe.with_file_name("wintab32.dll");
        assert!(path.is_file(), "no fake driver beside the test — {}", path.display());
        // SAFETY: the fake driver, which runs nothing as it loads.
        let fake = unsafe { LoadLibraryW(&HSTRING::from(path.as_os_str())) }.expect("the fake");
        // SAFETY: a query of a loaded module, by its name.
        let found = unsafe { GetModuleHandleW(w!("wintab32.dll")) }.expect("a wintab32");
        assert_eq!(found, fake, "LIVENESS — the reader would find another wintab32.dll");
        let entry = |name| {
            // SAFETY: the fake's own export of that name.
            unsafe { GetProcAddress(fake, name) }.unwrap_or_else(|| panic!("the fake's {name:?}"))
        };
        // SAFETY: the fake's declarations of each.
        unsafe {
            Driver {
                play: std::mem::transmute::<_, unsafe extern "C" fn(*const Script)>(entry(s!(
                    "fake_wintab_play"
                ))),
                seen: std::mem::transmute::<_, unsafe extern "C" fn(*mut Seen)>(entry(s!(
                    "fake_wintab_seen"
                ))),
            }
        }
    });
    (driver, turn)
}

impl Driver {
    fn play(&self, script: &Script) {
        // SAFETY: a script.
        unsafe { (self.play)(script) };
    }

    fn seen(&self) -> Seen {
        let mut seen = Seen::NOTHING;
        // SAFETY: room for what was seen.
        unsafe { (self.seen)(&mut seen) };
        seen
    }
}

/// A window the app's would be found as: of the runner's class, shown, of
/// this process (display's app_window) — and cloaked, as the engine's own
/// tests' are (platform/under/composed.rs): never on the screen of whoever is
/// at the machine. ↩️It stood there, a pixel of it, once a test. Found as 유저
/// was put out of a full-screen game again and again (2026-12-26) beside a run
/// of these; ⏳whether they did it is not known.
struct AppWindow(HWND);

unsafe extern "system" fn answer(window: HWND, message: u32, w: WPARAM, l: LPARAM) -> LRESULT {
    // SAFETY: what the system handed this window.
    unsafe { DefWindowProcW(window, message, w, l) }
}

/// The class the runner gives its window (windows/runner/win32_window.cpp).
const RUNNER: PCWSTR = w!("FLUTTER_RUNNER_WIN32_WINDOW");

impl AppWindow {
    fn show() -> Self {
        Self::make(RUNNER, true)
    }

    /// Two windows of this process the app's is not: one of the runner's
    /// class not shown, and one shown of another class.
    fn not_the_apps() -> [Self; 2] {
        [Self::make(RUNNER, false), Self::make(w!("AnicelPenTestWindow"), true)]
    }

    fn make(class: PCWSTR, shown: bool) -> Self {
        // SAFETY: this process's module, a class of it, and a window of that
        // class, shown without taking the focus.
        unsafe {
            let module: HMODULE = GetModuleHandleW(None).expect("this module");
            let kind = WNDCLASSW {
                lpfnWndProc: Some(answer),
                hInstance: module.into(),
                lpszClassName: class,
                ..Default::default()
            };
            // 0 when an earlier test registered it: the class is there.
            RegisterClassW(&kind);
            let window = CreateWindowExW(
                WS_EX_NOREDIRECTIONBITMAP | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE,
                class,
                w!(""),
                WS_POPUP,
                0,
                0,
                1,
                1,
                None,
                None,
                Some(module.into()),
                None,
            )
            .expect("a window");
            if shown {
                let cloaked = TRUE;
                DwmSetWindowAttribute(window, DWMWA_CLOAK, (&raw const cloaked).cast(), size_of_val(&cloaked) as u32)
                    .expect("cloaked before it is shown");
                let _ = ShowWindow(window, SW_SHOWNOACTIVATE);
            }
            Self(window)
        }
    }
}

impl AppWindow {
    /// The view Flutter makes in the app's window: a child of its class.
    fn with_a_view(&self) -> Self {
        let class = w!("FLUTTERVIEW");
        // SAFETY: this process's module, a class of it, and a child of the
        // window shown.
        unsafe {
            let module: HMODULE = GetModuleHandleW(None).expect("this module");
            RegisterClassW(&WNDCLASSW {
                lpfnWndProc: Some(answer),
                hInstance: module.into(),
                lpszClassName: class,
                ..Default::default()
            });
            let parent = Some(self.0);
            let style = WS_CHILD | WS_VISIBLE;
            let view = CreateWindowExW(Default::default(), class, w!(""), style, 0, 0, 1, 1, parent, None, None, None);
            Self(view.expect("a view"))
        }
    }
}

impl Drop for AppWindow {
    fn drop(&mut self) {
        // SAFETY: the window this made, on the thread that made it.
        let _ = unsafe { DestroyWindow(self.0) };
    }
}

/// The floats a poll of `cap` records was handed, as bits, and its count.
type Polled = (i32, Vec<u32>);

/// Room no reader wrote: a NaN no record holds.
const UNWRITTEN: u32 = 0x7FC0_DEAD;

#[derive(Debug, PartialEq)]
struct Reading {
    available: i32,
    names: Vec<(i32, Vec<u16>)>,
    opened: [i32; 2],
    polls: Vec<Polled>,
    seen: Seen,
}

/// What `reader` answers and asks the driver as `script` plays: its name
/// into rooms of none to a hundred characters, opened twice, the queue
/// drained as a press drains it ([`wintab::drain`]) — so what was queued is
/// heard whenever the receiver drains —, polled for records
/// `polls` at a time, closed twice.
fn read(driver: &Driver, reader: Reader, script: &Script, polls: &[i32]) -> Reading {
    driver.play(script);
    // SAFETY: each export of its declaration, with the room it is told of.
    unsafe {
        let available = (reader.available)();
        let mut names = vec![((reader.device_name)(std::ptr::null_mut(), 64), vec![])];
        for cap in [0, 1, 5, 64, 100] {
            let mut room = vec![0xFFFF_u16; 101];
            let length = (reader.device_name)(room.as_mut_ptr(), cap);
            names.push((length, room));
        }
        let opened = [(reader.open)(150), (reader.open)(150)];
        wintab::drain();
        let polls = polls
            .iter()
            .map(|&cap| {
                let mut room = vec![f32::from_bits(UNWRITTEN); 8 * (cap.max(0) as usize + 1)];
                let count = (reader.poll)(room.as_mut_ptr(), cap);
                (count, room.iter().map(|value| value.to_bits()).collect())
            })
            .collect();
        (reader.close)();
        (reader.close)();
        Reading { available, names, opened, polls, seen: driver.seen() }
    }
}

/// A reading as it reads, step by step: each room as what was written and
/// how much after it was left as it was, each record as its eight values,
/// the context as the system's and the words it changed, and whether a
/// window was handed — not which: its handle is each run's.
fn told(reading: &Reading) -> Vec<String> {
    let mut told = vec![format!("available {}", reading.available)];
    for (length, room) in &reading.names {
        let untouched = room.iter().rev().take_while(|&&unit| unit == 0xFFFF).count();
        let written = String::from_utf16_lossy(&room[..room.len() - untouched]);
        told.push(format!("name {length} {written:?} +{untouched}"));
    }
    told.push(format!("opened {:?}", reading.opened));
    for (count, room) in &reading.polls {
        let unwritten = room.iter().rev().take_while(|&&bits| bits == UNWRITTEN).count();
        let records: Vec<Vec<f32>> = room[..room.len() - unwritten]
            .chunks(8)
            .map(|record| record.iter().map(|&bits| f32::from_bits(bits)).collect())
            .collect();
        told.push(format!("poll {count} {records:?} +{unwritten}"));
    }
    let seen = &reading.seen;
    let handed = if seen.window == 0 { "no window" } else { "a window" };
    let (opens, closes, queue, enable) = (seen.opens, seen.closes, seen.queue_size, seen.enable);
    told.push(format!("seen {opens} opens, {closes} closes, queue {queue}, enable {enable}, {handed}"));
    let system = system_context();
    let context = if seen.context.0 == [0; 53] {
        "none".to_owned()
    } else {
        let changed: Vec<_> = (0..53)
            .filter(|&at| seen.context.0[at] != system.0[at])
            .map(|at| format!("{at}={:#x}", seen.context.0[at]))
            .collect();
        format!("the system's but {}", changed.join(" "))
    };
    told.push(format!("context {context}"));
    // How many times it was asked is the receiver's to say: what
    // each drain asked for, told once.
    let mut asked = seen.asked[..seen.asks.clamp(0, 8) as usize].to_vec();
    asked.dedup();
    told.push(format!("asked {asked:?}"));
    told
}

/// The lines of a reading, in order.
fn tells(parts: &[&[&str]]) -> Vec<String> {
    parts.concat().into_iter().map(str::to_owned).collect()
}

// What the readers told of the fake driver, measured of the C 2026-11-07 —
// so held once it is gone (connection-round-checklist A); the driver is
// this crate's, and lives on after it.

/// An installed driver's, before anything opens: there, and its name into
/// each room — none at all, of nothing, one, five, 64 and 100.
const INSTALLED: [&str; 7] = [
    "available 1",
    r#"name 0 "" +0"#,
    r#"name 0 "" +101"#,
    r#"name 0 "\0" +100"#,
    r#"name 4 "Waco\0" +96"#,
    r#"name 19 "Wacom Cintiq 24 Pen\0" +81"#,
    r#"name 19 "Wacom Cintiq 24 Pen\0" +81"#,
];

/// A driver nothing was asked of.
const NOT_ASKED: [&str; 2] = ["seen 0 opens, 0 closes, queue 0, enable 0, no window", "context none"];

/// A driver whose context was opened once and closed once.
const OPENED_ONCE: [&str; 2] = [
    "seen 1 opens, 1 closes, queue 1024, enable 1, a window",
    "context the system's but 20=0x5a15 26=0x15c6 27=0x0 28=0x15c6",
];

fn name(text: &str) -> [u16; 80] {
    let mut name = [0; 80];
    for (at, unit) in text.encode_utf16().enumerate() {
        name[at] = unit;
    }
    name
}

fn axis(min: i32, max: i32) -> Axis {
    Axis { min, max, units: 0, resolution: 0 }
}

fn packet(pressure: u32, azimuth: i32, altitude: i32, twist: i32) -> Packet {
    Packet { status: 0, time: 123_456, buttons: 3, x: 40, y: 50, pressure, azimuth, altitude, twist }
}

/// The default system context, every word told apart.
fn system_context() -> Context {
    let mut words = [0; 53];
    for (at, word) in words.iter_mut().enumerate() {
        *word = 0x5A00 + at as u32;
    }
    Context(words)
}

/// A driver with a device, its context and the queue `packets`.
fn installed(packets: &[Packet]) -> Script {
    let mut script = Script {
        installed: true,
        name: name("Wacom Cintiq 24 Pen"),
        has_context: true,
        context: system_context(),
        opens: true,
        queued: packets.len() as i32,
        ..Script::QUIET
    };
    script.packets[..packets.len()].copy_from_slice(packets);
    script
}

/// The record a reader makes of a packet, as bits.
fn bits(record: [f32; 8]) -> Vec<u32> {
    record.iter().map(|value| value.to_bits()).collect()
}

// What these tests stand in for the app's window is found as it, and is on
// nobody's screen: not in the picture, and nothing a mouse there is over.
#[test]
fn the_window_of_a_test_is_the_apps_and_never_on_the_screen() {
    let (_driver, _turn) = driver();
    let window = AppWindow::show();
    let mut cloaked = 0_u32;
    // SAFETY: this thread's window, and a local of the size told.
    unsafe {
        DwmGetWindowAttribute(window.0, DWMWA_CLOAKED, (&raw mut cloaked).cast(), size_of_val(&cloaked) as u32)
    }
    .expect("the compositor's word of it");
    assert_ne!(cloaked, 0);
    assert_ne!(crate::mouse_seen::under((0, 0)), window.0);
    assert_eq!(display::app_window(), Some(window.0));
}

#[test]
fn both_halves_keep_the_abi_their_bridge_asks_for() {
    let asks = super::bridge_asks("abiVersion");
    // SAFETY: an int out.
    assert_eq!(unsafe { (RUST.abi_version)() }, asks);
}

#[test]
fn each_answer_of_an_open_says_the_number_the_bridge_reads_for_it() {
    let refusals = [
        ("noDriver", Refusal::NoDriver),
        ("noWindow", Refusal::NoWindow),
        ("noSystemContext", Refusal::NoSystemContext),
        ("notOpened", Refusal::NotOpened),
    ];
    for (name, refusal) in refusals {
        assert_eq!(refusal as i32, super::bridge_reads(name), "{name}");
    }
    assert_eq!(super::bridge_reads("opened"), 1, "what qat_open says of an open");
}

#[test]
fn without_a_driver_nothing_opens() {
    let (driver, _turn) = driver();
    let _window = AppWindow::show();
    let reading = read(driver, RUST, &Script::QUIET, &[64]);
    assert_eq!((reading.available, reading.opened, reading.polls[0].0), (0, [0, 0], 0));
    assert_eq!(reading.seen, Seen::NOTHING);
    let nameless = [r#"name 0 "" +101"#; 5];
    let nothing = ["opened [0, 0]", "poll 0 [] +520"];
    let none = ["available 0", r#"name 0 "" +0"#];
    assert_eq!(told(&reading), tells(&[&none, &nameless, &nothing, &NOT_ASKED, &["asked []"]]));
}

#[test]
fn without_the_apps_window_nothing_opens() {
    let (driver, _turn) = driver();
    let _others = AppWindow::not_the_apps();
    let reading = read(driver, RUST, &installed(&[packet(500, 0, 0, 0)]), &[64]);
    assert_eq!((reading.available, reading.opened), (1, [-1, -1]), "no window, said");
    assert_eq!(reading.seen.opens, 0, "the driver is not asked without a window");
    let nothing = ["opened [-1, -1]", "poll 0 [] +520"];
    assert_eq!(told(&reading), tells(&[&INSTALLED, &nothing, &NOT_ASKED, &["asked []"]]));
}

#[test]
fn a_driver_without_a_system_context_or_that_opens_none() {
    let (driver, _turn) = driver();
    let window = AppWindow::show();
    let script = Script { has_context: false, ..installed(&[packet(500, 0, 0, 0)]) };
    let reading = read(driver, RUST, &script, &[64]);
    assert_eq!(reading.opened, [-2, -2], "no system context, said");
    let nothing = ["opened [-2, -2]", "poll 0 [] +520"];
    assert_eq!(told(&reading), tells(&[&INSTALLED, &nothing, &NOT_ASKED, &["asked []"]]));
    let script = Script { opens: false, ..installed(&[packet(500, 0, 0, 0)]) };
    let reading = read(driver, RUST, &script, &[64]);
    assert_eq!((reading.opened, reading.polls[0].0), ([-3, -3], 0), "none opened, said");
    let nothing = ["opened [-3, -3]", "poll 0 [] +520"];
    assert_eq!((reading.seen.opens, reading.seen.window), (2, window.0.0 as isize));
    let refused = [
        "seen 2 opens, 0 closes, queue 0, enable 1, a window",
        "context the system's but 20=0x5a15 26=0x15c6 27=0x0 28=0x15c6",
        "asked []",
    ];
    assert_eq!(told(&reading), tells(&[&INSTALLED, &nothing, &refused]));
}

#[test]
fn the_context_asked_for_is_the_systems_observing_alongside_it() {
    let (driver, _turn) = driver();
    let window = AppWindow::show();
    let reading = read(driver, RUST, &installed(&[]), &[]);
    assert_eq!(reading.opened, [1, 1]);
    let seen = reading.seen;
    assert_eq!((seen.opens, seen.closes, seen.queue_size), (1, 1, QUEUE as i32), "once each");
    assert_eq!((seen.window, seen.enable), (window.0.0 as isize, 1));
    let mut asked = system_context();
    asked.0[OPTIONS] |= 0x0001; // CXO_SYSTEM
    // STATUS | TIME | BUTTONS | X | Y | NORMAL_PRESSURE | ORIENTATION
    asked.0[PACKET_DATA] = 0x15C6;
    asked.0[PACKET_MODE] = 0; // absolute
    asked.0[MOVE_MASK] = 0x15C6;
    assert_eq!(seen.context, asked);
    assert_eq!(told(&reading), tells(&[&INSTALLED, &["opened [1, 1]"], &OPENED_ONCE, &["asked [1024]"]]));
}

#[test]
fn the_name_is_what_room_there_is_for() {
    let (driver, _turn) = driver();
    let reading = read(driver, RUST, &installed(&[]), &[]);
    let lengths: Vec<_> = reading.names.iter().map(|(length, _)| *length).collect();
    assert_eq!(lengths, [0, 0, 0, 4, 19, 19], "no room, none, one, five, 64, 100");
    // No app window is shown here, and the opens say so.
    let closed = ["opened [-1, -1]", NOT_ASKED[0], NOT_ASKED[1], "asked []"];
    assert_eq!(told(&reading), tells(&[&INSTALLED, &closed]));
    let long = "x".repeat(63);
    let script = Script { name: name(&long), ..installed(&[]) };
    let reading = read(driver, RUST, &script, &[]);
    assert_eq!(reading.names[5].0, 63);
    let named = [
        "available 1",
        r#"name 0 "" +0"#,
        r#"name 0 "" +101"#,
        r#"name 0 "\0" +100"#,
        r#"name 4 "xxxx\0" +96"#,
        r#"name 63 "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\0" +37"#,
        r#"name 63 "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\0" +37"#,
    ];
    assert_eq!(told(&reading), tells(&[&named, &closed]));
}

#[test]
fn a_name_longer_than_the_c_had_room_for_is_cut_where_it_cut() {
    // The C handed the driver 64 characters of room, and a longer name ran
    // past them: the C was never played one.
    let (driver, _turn) = driver();
    let script = Script { name: name(&"y".repeat(79)), ..installed(&[]) };
    let reading = read(driver, RUST, &script, &[]);
    assert_eq!(reading.names[5].0, 63);
    assert_eq!(reading.names[5].1[63], 0, "and a NUL after");
}

#[test]
fn a_pen_that_leans_and_turns() {
    let (driver, _turn) = driver();
    let _window = AppWindow::show();
    let packets = [
        packet(1024, 900, 450, 270),
        packet(0, 3599, -300, 0),
        packet(2047, 0, 900, 359),
        packet(9000, 1800, 0, 90),
        packet(1, 2, 3, 4),
    ];
    let script = Script {
        has_pressure: true,
        pressure: axis(0, 2047),
        has_orientation: true,
        orientation: [axis(0, 3599), axis(-900, 900), axis(0, 359)],
        ..installed(&packets)
    };
    let reading = read(driver, RUST, &script, &[0, 100, 1]);
    let counts: Vec<_> = reading.polls.iter().map(|(count, _)| *count).collect();
    assert_eq!(counts, [0, 5, 0], "none asked, all five, none new");
    let asked = &reading.seen.asked[..reading.seen.asks.clamp(0, 8) as usize];
    assert!(!asked.is_empty() && asked.iter().all(|&size| size == 1024), "each drain asks for the whole queue");
    let records = &reading.polls[1].1;
    let want = [(1024.0 * (1.0 / 2047.0)) as f32, 90.0, 0.5, 123_456.0, 3.0, 1.0, 270.0, 1.0];
    assert_eq!(records[..8], bits(want), "answers worked out here");
    let second = [0.0, 359.9, -300.0 / 900.0, 123_456.0, 3.0, 1.0, 0.0, 1.0];
    assert_eq!(records[8..16], bits(second));
    assert_eq!(records[24], 1.0f32.to_bits(), "pressure past the axis is whole, not more");
    assert!(records[40..].iter().all(|&value| value == UNWRITTEN), "five records, no more");
    let polled = [
        "opened [1, 1]",
        "poll 0 [] +8",
        "poll 5 [[0.50024426, 90.0, 0.5, 123456.0, 3.0, 1.0, 270.0, 1.0], \
         [0.0, 359.9, -0.33333334, 123456.0, 3.0, 1.0, 0.0, 1.0], \
         [1.0, 0.0, 1.0, 123456.0, 3.0, 1.0, 359.0, 1.0], \
         [1.0, 180.0, 0.0, 123456.0, 3.0, 1.0, 90.0, 1.0], \
         [0.0004885198, 0.2, 0.0033333334, 123456.0, 3.0, 1.0, 4.0, 1.0]] +768",
        "poll 0 [] +16",
    ];
    let asked = ["asked [1024]"];
    assert_eq!(told(&reading), tells(&[&INSTALLED, &polled, &OPENED_ONCE, &asked]));
}

#[test]
fn a_pen_with_no_lean_or_turn_reads_as_none() {
    let (driver, _turn) = driver();
    let _window = AppWindow::show();
    let packets = [packet(512, 900, 450, 270)];
    // No orientation axes; then an azimuth without an altitude, and a
    // twist of no span; then an altitude without an azimuth; then circles
    // so wide their count wraps; then no pressure axis at all, and one of no
    // span.
    let bare = Script { has_pressure: true, pressure: axis(0, 1023), ..installed(&packets) };
    let flat = Script {
        has_orientation: true,
        orientation: [axis(0, 3599), axis(-900, 0), axis(5, 5)],
        ..bare
    };
    let aimless = Script { orientation: [axis(5, 5), axis(-900, 900), axis(0, 0)], ..flat };
    let all = axis(i32::MIN, i32::MAX);
    let boundless = Script { orientation: [all, axis(-900, 900), all], ..flat };
    let unscaled = Script { has_pressure: false, ..flat };
    let narrow = Script { pressure: axis(7, 7), ..bare };
    let polled = ["opened [1, 1]", "poll 1 [[0.50048876, 0.0, 0.0, 123456.0, 3.0, 0.0, 0.0, 0.0]] +512"];
    for script in [bare, flat, aimless, boundless, unscaled, narrow] {
        let reading = read(driver, RUST, &script, &[64]);
        let want = [(512.0 * (1.0 / 1023.0)) as f32, 0.0, 0.0, 123_456.0, 3.0, 0.0, 0.0, 0.0];
        assert_eq!(reading.polls[0].1[..8], bits(want));
        assert_eq!(told(&reading), tells(&[&INSTALLED, &polled, &OPENED_ONCE, &["asked [1024]"]]));
    }
}

#[test]
fn a_pressure_axis_below_zero_counts_from_its_bottom() {
    let (driver, _turn) = driver();
    let _window = AppWindow::show();
    let script = Script {
        has_pressure: true,
        pressure: axis(-100, 100),
        ..installed(&[packet(50, 0, 0, 0), packet(u32::MAX, 0, 0, 0)])
    };
    let reading = read(driver, RUST, &script, &[64]);
    let record = &reading.polls[0].1;
    assert_eq!(record[0], 0.25f32.to_bits());
    assert_eq!(record[8], 1.0f32.to_bits(), "a count past i32 is still past the top");
    let polled = [
        "opened [1, 1]",
        "poll 2 [[0.25, 0.0, 0.0, 123456.0, 3.0, 0.0, 0.0, 0.0], [1.0, 0.0, 0.0, 123456.0, 3.0, 0.0, 0.0, 0.0]] +504",
    ];
    assert_eq!(told(&reading), tells(&[&INSTALLED, &polled, &OPENED_ONCE, &["asked [1024]"]]));
}

#[test]
fn a_driver_is_not_read_past_what_it_was_asked_for() {
    // The C read on past its room for a count it was handed: it was never
    // played a driver that says it gave more than the room it was asked to
    // fill — the whole queue's.
    let (driver, _turn) = driver();
    let _window = AppWindow::show();
    let packets = [packet(100, 0, 0, 0), packet(200, 0, 0, 0), packet(300, 0, 0, 0)];
    let script = Script { claims_more: QUEUE as i32, ..installed(&packets) };
    let reading = read(driver, RUST, &script, &[2]);
    let (count, room) = &reading.polls[0];
    assert_eq!(*count, 2);
    assert!(room[16..].iter().all(|&value| value == UNWRITTEN), "two records, no more");
}

#[test]
fn a_poll_is_handed_the_newest_of_the_packets_it_was_not_handed() {
    // ↩️A poll took the OLDEST 64 queued and left the rest to the next: after
    // a stall, the packet the app read as the pen now was the 64th oldest.
    let (driver, _turn) = driver();
    let _window = AppWindow::show();
    let packets: Vec<Packet> =
        (1..=70).map(|at| Packet { time: at, ..packet(at, 0, 0, 0) }).collect();
    let script = Script { has_pressure: true, pressure: axis(0, 100), ..installed(&packets) };
    let reading = read(driver, RUST, &script, &[2, 64]);
    let counts: Vec<_> = reading.polls.iter().map(|(count, _)| *count).collect();
    assert_eq!(counts, [2, 0], "the newest two, then none new");
    let records = &reading.polls[0].1;
    let newest = |at: u32| bits([(f64::from(at) * (1.0 / 100.0)) as f32, 0.0, 0.0, at as f32, 3.0, 0.0, 0.0, 0.0]);
    assert_eq!(records[..8], newest(69));
    assert_eq!(records[8..16], newest(70));
}

#[test]
fn the_queue_asked_for_halves_till_the_driver_takes_one() {
    // A size refused leaves no queue at all (Wintab 1.4): the next is asked.
    let (driver, _turn) = driver();
    let _window = AppWindow::show();
    for (most, taken) in [(i32::MAX, 1024), (1023, 512), (300, 256), (1, 1), (0, 1)] {
        let script = Script { queue_most: most, ..installed(&[]) };
        let reading = read(driver, RUST, &script, &[]);
        assert_eq!(reading.seen.queue_size, taken, "a driver taking {most} at most");
    }
}

/// A packet heard at `time` on the message clock, of `pressure`, at the
/// output's (0, 0) — [`HERE`] on [`SCREEN`].
fn heard_at(time: u32, pressure: u32) -> wintab::Packet {
    wintab::Packet { time, normal_pressure: pressure, ..Default::default() }
}

/// A system context's output over a screen 100 pixels on a side.
const SCREEN: Output = laid([0, 0], [100, 100]);

/// An output laid on the screen a unit a pixel.
const fn laid(origin: [i32; 2], extent: [i32; 2]) -> Output {
    Output { origin, extent, screen: Screen { origin, extent } }
}

/// The screen pixel the output's (0, 0) is: its bottom row's first.
const HERE: (i32, i32) = (0, 99);

/// The pressure of the packet that put the cursor at [`HERE`] at `time`.
fn here(heard: &Heard, time: u32, within: u32) -> Option<u32> {
    pressure_at(heard, (HERE.0, HERE.1, time), within)
}

/// The pressure of the packet that put the cursor where `place` is.
fn pressure_at(heard: &Heard, place: Move, within: u32) -> Option<u32> {
    pressures_along(heard, &[place], within, SCREEN)[0]
}

/// The pressures of the packets that put the cursor at `moves`, the newest
/// first.
fn pressures_along(heard: &Heard, moves: &[Move], within: u32, output: Output) -> Vec<Option<u32>> {
    let packets = heard.along(moves, within, output);
    packets.into_iter().map(|packet| packet.map(|packet| packet.normal_pressure)).collect()
}

/// What was heard of `packets`, in their order.
fn hearing(packets: &[wintab::Packet]) -> Heard {
    let mut heard = Heard::default();
    heard.hear(packets);
    heard
}

/// The times of the packets handed to a poll of `room`.
fn handed(heard: &mut Heard, room: usize) -> Vec<u32> {
    heard.hand(room).map(|packet| packet.time).collect()
}

#[test]
fn what_was_heard_is_handed_the_newest_first_and_once() {
    let mut heard = hearing(&(1..=5).map(|at| heard_at(at, 0)).collect::<Vec<_>>());
    assert_eq!(handed(&mut heard, 2), [4, 5]);
    assert_eq!(handed(&mut heard, 10), [] as [u32; 0], "and the older ones not after");
    heard.hear(&[heard_at(6, 0), heard_at(7, 0)]);
    assert_eq!(handed(&mut heard, 10), [6, 7], "what came since");
    assert_eq!(handed(&mut heard, 0), [] as [u32; 0]);
}

#[test]
fn the_most_heard_is_a_queue_s_worth_the_oldest_going_first() {
    let mut heard = hearing(&(1..=QUEUE as u32 + 5).map(|at| heard_at(at, at)).collect::<Vec<_>>());
    assert_eq!(here(&heard, 5, 0), None, "the five oldest went");
    assert_eq!(here(&heard, 6, 0), Some(6));
    let all = handed(&mut heard, usize::MAX);
    assert_eq!((all.len(), all[0]), (QUEUE, 6), "a queue's worth handed, and no more");
}

#[test]
fn a_packet_that_says_the_queue_overflowed_is_counted() {
    let statuses = [0, 0x2, 0x3, 0x1, 0x12, 0x4];
    let packets: Vec<_> = statuses.iter().map(|&status| wintab::Packet { status, ..heard_at(1, 0) }).collect();
    assert_eq!(hearing(&packets).overflowed, 3, "TPS_QUEUE_ERR, whatever else beside it");
}

#[test]
fn a_move_is_given_the_packet_at_its_place_nearest_it_within_the_window() {
    let heard = hearing(&[heard_at(100, 1), heard_at(110, 2), heard_at(120, 3), heard_at(500, 4)]);
    let near = |time, within| here(&heard, time, within);
    assert_eq!(near(104, 150), Some(1));
    assert_eq!(near(106, 150), Some(2));
    assert_eq!(near(105, 150), Some(2), "of two as near, the newer");
    assert_eq!(near(270, 150), Some(3), "at the window's edge");
    assert_eq!(near(271, 150), None, "past it");
    assert_eq!(near(0, 150), Some(1), "a move before every packet");
    assert_eq!(near(500, 0), Some(4));
    assert_eq!(near(499, 0), None, "a window of nothing is the same millisecond");
}

#[test]
fn a_packet_elsewhere_gives_a_move_nothing_however_near_in_time() {
    let away = |time, (x, y), pressure| wintab::Packet { x, y, ..heard_at(time, pressure) };
    let heard = hearing(&[heard_at(100, 1), away(104, (2, 0), 2), away(105, (1, 1), 3)]);
    assert_eq!(pressure_at(&heard, (0, 97, 104), 150), Some(3), "a pixel round its place is its place");
    assert_eq!(pressure_at(&heard, (50, 50, 104), 150), None, "no packet put it there");
    assert_eq!(here(&heard, 104, 150), Some(1), "its own pixel's before the one round it");
    // Within the clock's two steps: a packet of another time is another's.
    let still = hearing(&[heard_at(100, 1), away(150, (1, 1), 2)]);
    assert_eq!(here(&still, 150, 150), Some(2), "fifty milliseconds are further than a pixel");
    assert_eq!(here(&still, 125, 150), Some(1));
}

// F-749: a pen moved slowly is at a pixel and the next within one step of
// the message clock, and each packet is a pixel round both.
#[test]
fn moves_of_a_step_take_a_packet_each_in_their_order() {
    let put = |time, x, pressure| wintab::Packet { x, ..heard_at(time, pressure) };
    let heard = hearing(&[put(100, 10, 1), put(104, 11, 2), put(108, 12, 3), put(112, 13, 4)]);
    let at = |x| (x, HERE.1, 116);
    let along = |moves: &[Move]| pressures_along(&heard, moves, 150, SCREEN);
    assert_eq!(along(&[at(13), at(12), at(11), at(10)]), [4, 3, 2, 1].map(Some));
    // The pen came back over its own places: the later move's are the later.
    let back = hearing(&[put(100, 10, 1), put(104, 11, 2), put(108, 10, 3), put(112, 11, 4)]);
    let again = pressures_along(&back, &[at(11), at(10), at(11), at(10)], 150, SCREEN);
    assert_eq!(again, [4, 3, 2, 1].map(Some));
    // More moves than packets at a place: a packet is given again, never
    // none — and the older moves' order is kept past it.
    assert_eq!(along(&[at(13), at(13), at(13), at(13), at(12)]), [4, 3, 4, 4, 2].map(Some));
}

// The packets of a driver as fine as its tablet: the one whose place is
// the move's, not one at the pixel's far side.
#[test]
fn a_move_is_the_packet_s_nearest_its_middle() {
    let fine = Output { origin: [0, 0], extent: [1000, -1000], screen: Screen { origin: [0, 0], extent: [100, -100] } };
    // Three packets a way, a pixel's middle apart at most: across, then down.
    let laid = [295, 304, 318];
    let put = |x, y, pressure| wintab::Packet { x, y, ..heard_at(100, pressure) };
    let across = hearing(&[put(laid[0], 305, 1), put(laid[1], 305, 2), put(laid[2], 305, 3)]);
    let down = hearing(&[put(305, laid[0], 1), put(305, laid[1], 2), put(305, laid[2], 3)]);
    for (at, pressure) in [(29, 1), (30, 2), (31, 3)] {
        assert_eq!(pressures_along(&across, &[(at, 30, 100)], 150, fine), [Some(pressure)]);
        assert_eq!(pressures_along(&down, &[(30, at, 100)], 150, fine), [Some(pressure)]);
    }
}

#[test]
fn a_move_of_a_step_of_the_message_clock_takes_the_packet_at_its_own_place() {
    // 🔬H61, main PC, a pen as a mouse (k-h61, 11-18): moves the history
    // told at two steps of the message clock (…843 · …859), and the packets
    // the driver put them with, one every 4 ms — over a virtual screen
    // −2,560, 0 · 6,200 × 2,880, where a packet's y is 2,879 less the move's.
    let screen = laid([-2560, 0], [6200, 2880]);
    let put = |time, x, y, pressure| wintab::Packet { x, y, ..heard_at(time, pressure) };
    let heard = hearing(&[
        put(841, 1174, 713, 8652),
        put(845, 1165, 711, 8660),
        put(849, 1157, 709, 8676),
        put(853, 1149, 707, 8684),
        put(858, 1142, 705, 8685),
        put(862, 1134, 704, 8653),
    ]);
    let moves = [
        (1174, 2167, 843),
        (1166, 2168, 843),
        (1158, 2170, 843),
        (1150, 2172, 843),
        (1142, 2174, 859),
        (1134, 2176, 859),
    ];
    let newest_first: Vec<Move> = moves.into_iter().rev().collect();
    let pressures = pressures_along(&heard, &newest_first, 150, screen);
    assert_eq!(pressures, [8653, 8685, 8684, 8676, 8660, 8652].map(Some), "each its own packet's");
}

#[test]
fn the_message_clock_wraps_for_a_packet_as_for_a_move() {
    let heard = hearing(&[heard_at(u32::MAX - 5, 1), heard_at(4, 2)]);
    let near = |time| here(&heard, time, 150);
    assert_eq!(near(u32::MAX), Some(2), "five either side of the wrap: the newer");
    assert_eq!(near(u32::MAX - 6), Some(1));
    assert_eq!(near(3), Some(2));
}

#[test]
fn a_packet_older_than_the_window_ends_the_search() {
    // The packets run in time: one older than the window has none newer
    // before it.
    let heard = hearing(&[heard_at(300, 1), heard_at(100, 2), heard_at(200, 3)]);
    assert_eq!(here(&heard, 300, 50), None);
}

#[test]
fn a_system_context_s_y_runs_up_and_a_negative_extent_s_down() {
    let packet = wintab::Packet { x: 40, y: 50, ..Default::default() };
    assert_eq!(SCREEN.place_of(&packet), (40.5, 49.5), "the middle of a pixel");
    let below = laid([-2560, 100], [6200, 2880]);
    assert_eq!(below.place_of(&wintab::Packet { y: 100, ..packet }), (40.5, 2979.5), "its bottom row");
    let down = laid([0, 0], [100, -100]);
    assert_eq!(down.place_of(&packet), (40.5, 50.5));
}

/// The main PC's tablet over its three screens, as its driver says its
/// default system context (12-24).
fn over_three_screens() -> Context {
    let mut context = system_context();
    let mut put = |from: usize, words: [i32; 2]| {
        for (at, word) in words.into_iter().enumerate() {
            context.0[from + at] = word as u32;
        }
    };
    put(IN_EXTENT, [53_085, 30_035]);
    put(OUT_ORIGIN, [-2560, 0]);
    put(OUT_EXTENT, [6200, 2880]);
    context
}

/// What a point the mouse told at (520, 1779) is given of a packet a
/// driver over three screens lays at `(x, y)`: whether a pressure, and
/// the place.
fn given_at(x: i32, y: i32, keeps_its_output: bool) -> Option<Option<(f64, f64)>> {
    let (driver, _turn) = driver();
    let _window = AppWindow::show();
    let put = Packet { x, y, ..queued(1000, 100) };
    driver.play(&Script { keeps_its_output, context: over_three_screens(), ..installed(&[put]) });
    assert_eq!(crate::qat_open(20), 1);
    wintab::drain();
    let readings = wintab::readings_at(1000, &[(520, 1779, 1000)]);
    crate::qat_close();
    readings[0].map(|reading| reading.place)
}

// F-749: the driver's own output is the screen's pixels, and a line through
// them a staircase.
#[test]
fn the_context_is_asked_its_own_output_as_fine_as_the_tablet() {
    let (driver, _turn) = driver();
    let _window = AppWindow::show();
    let script = Script { context: over_three_screens(), ..installed(&[]) };
    let seen = read(driver, RUST, &script, &[]).seen;
    let words = |from: usize| [seen.context.0[from] as i32, seen.context.0[from + 1] as i32];
    // 8.6 of the tablet's units a pixel across and 10.4 down.
    assert_eq!(words(OUT_EXTENT), [6200 * 11, 2880 * 11]);
    assert_eq!(words(OUT_ORIGIN), [-2560 * 11, 0]);
    assert_eq!(words(IN_EXTENT), [53_085, 30_035], "the tablet's part is the driver's own");
}

#[test]
fn a_move_is_given_the_place_its_packet_has_the_pen_at() {
    // The unit 3 of the pixel's 11 across, and the unit 4 down: 1,100 rows
    // up of 2,880, less the 7 below it.
    let place = given_at(520 * 11 + 3, 1100 * 11 + 6, false).flatten().expect("the packet's");
    assert!((place.0 - (520.0 + 3.5 / 11.0)).abs() < 1e-9, "{place:?}");
    assert!((place.1 - (1779.0 + 4.5 / 11.0)).abs() < 1e-9, "{place:?}");
    // Held to the cursor as its pixel is: a pixel round it, and no more.
    assert!(given_at(519 * 11, 1100 * 11, false).is_some());
    assert!(given_at(522 * 11 - 1, 1100 * 11, false).is_some());
    assert!(given_at(522 * 11, 1100 * 11, false).is_none());
    assert!(given_at(519 * 11 - 1, 1100 * 11, false).is_none());
}

#[test]
fn a_driver_that_lays_its_packets_by_the_pixel_gives_the_pressure_and_no_place() {
    assert_eq!(given_at(520, 1100, true), Some(None));
}

#[test]
fn how_far_the_newest_packet_is_behind_a_message_is_noted() {
    let mut heard = Heard::default();
    heard.behind(100);
    assert_eq!(heard.gap, None, "nothing heard");
    heard.hear(&[heard_at(100, 0), heard_at(120, 0)]);
    heard.behind(130);
    assert_eq!(heard.gap, Some(10));
    heard.behind(110);
    assert_eq!(heard.gap, Some(-10), "a packet newer than the message");
}

/// A system context whose output's y runs down: a packet's place is the
/// screen's own pixel.
fn running_down() -> Context {
    high(-1)
}

/// A system context `high` pixels high, of a tablet as coarse as the screen.
fn high(high: i32) -> Context {
    let mut context = system_context();
    context.0[OUT_ORIGIN + 1] = 0;
    context.0[OUT_EXTENT + 1] = high as u32;
    context.0[IN_EXTENT + 1] = high.unsigned_abs();
    context
}

/// A packet of the fake driver's, at `time` on the message clock, of
/// `pressure`.
fn queued(time: u32, pressure: u32) -> Packet {
    Packet { time, ..packet(pressure, 0, 0, 0) }
}

/// The pressure `reading` gives: NaN where no packet gave one.
fn pressure_of(reading: &Option<Driven>) -> f64 {
    reading.map_or(f64::NAN, |reading| reading.pressure)
}

/// The pressure the packet at each of `moves` gives ([`wintab::readings_at`]).
fn pressures_at(message: u32, moves: &[Move]) -> Vec<f64> {
    wintab::readings_at(message, moves).iter().map(pressure_of).collect()
}

/// A device axis from `min` to `max`, as the reader keeps it.
fn kept_axis(min: i32, max: i32) -> wintab::Axis {
    let mut axis = wintab::Axis::default();
    (axis.min, axis.max) = (min, max);
    axis
}

#[test]
fn a_reading_leans_and_turns_only_where_the_device_declares_it() {
    let orientation = wintab::Orientation { azimuth: 900, altitude: 450, twist: 270 };
    let pen = wintab::Packet { orientation, ..heard_at(0, 512) };
    let pressure = 512.0 * (1.0 / 1023.0);
    let scales = |twist| Scales::of(Some(kept_axis(0, 1023)), Some([kept_axis(0, 3599), kept_axis(-900, 900), twist]));
    let bare = Scales::of(Some(kept_axis(0, 1023)), None);
    assert_eq!(bare.reading(&pen, None), Driven { pressure, lean: None, twist: None, place: None });
    let leaning = scales(kept_axis(5, 5)).reading(&pen, None);
    assert_eq!(leaning, Driven { pressure, lean: Some((90.0, 0.5)), twist: None, place: None });
    assert_eq!(scales(kept_axis(0, 359)).reading(&pen, None).twist, Some(270.0));
}

// The packet that gives a move its pressure gives it its lean and its twist
// — the newest is another place's.
#[test]
fn a_move_is_given_the_lean_and_twist_of_the_packet_at_its_place_as_its_pressure() {
    let (driver, _turn) = driver();
    let _window = AppWindow::show();
    let at_place = Packet { time: 1000, ..packet(500, 900, 450, 90) };
    let newest = Packet { x: 60, time: 1004, ..packet(800, 2700, -300, 180) };
    // An output 100 high: the fake's packets, at its (40, 50), are the
    // screen's (40, 49).
    let context = high(100);
    let script = Script {
        has_pressure: true,
        pressure: axis(0, 1000),
        has_orientation: true,
        orientation: [axis(0, 3599), axis(-900, 900), axis(0, 359)],
        context,
        ..installed(&[at_place, newest])
    };
    driver.play(&script);
    assert_eq!(crate::qat_open(20), 1);
    wintab::drain();
    let readings = wintab::readings_at(1005, &[(40, 49, 1004), (60, 49, 1004)]);
    crate::qat_close();
    let read = |pressure: f64, bearing, altitude, twist| Driven {
        pressure: pressure * (1.0 / 1000.0),
        lean: Some((bearing, altitude)),
        twist: Some(twist),
        place: None,
    };
    let want = [Some(read(500.0, 90.0, 0.5, 90.0)), Some(read(800.0, 270.0, -300.0 / 900.0, 180.0))];
    assert_eq!(readings, want);
}

#[test]
fn a_mouse_move_is_given_the_pressure_of_the_packet_at_its_place() {
    let (driver, _turn) = driver();
    let _window = AppWindow::show();
    let packets = [queued(1000, 100), queued(1010, 200), queued(1020, 300)];
    // An output 100 high: the fake's packets, at its (40, 50), are the
    // screen's (40, 49).
    let context = high(100);
    let script = Script { has_pressure: true, pressure: axis(0, 1000), context, ..installed(&packets) };
    driver.play(&script);
    let mut gap = 0;
    // SAFETY: room for an int.
    let gapped = unsafe { crate::qat_clock_gap(&mut gap) };
    assert_eq!((crate::qat_open(20), gapped), (1, 0), "no gap before a message");
    wintab::drain();
    let at = |time| (40, 49, time);
    let moves = [at(1004), at(1016), at(1040), at(1041), at(980), at(979), (40, 47, 1010)];
    let pressures = pressures_at(1030, &moves);
    let scale = |pressure: f64| pressure * (1.0 / 1000.0);
    let want = [scale(100.0), scale(300.0), scale(300.0), f64::NAN, scale(100.0), f64::NAN, f64::NAN];
    let bits = |values: &[f64]| values.iter().map(|value| value.to_bits()).collect::<Vec<_>>();
    assert_eq!(bits(&pressures), bits(&want), "at its place, within the 20 ms the app opened with");
    // SAFETY: room for an int.
    let gapped = unsafe { crate::qat_clock_gap(&mut gap) };
    assert_eq!((gapped, gap, crate::qat_overflowed()), (1, 10, 0));
    crate::qat_close();
    let closed = pressures_at(1030, &[at(1020)]);
    assert!(closed[0].is_nan(), "no context, no pressure");
    // SAFETY: room for an int.
    assert_eq!(unsafe { crate::qat_clock_gap(&mut gap) }, 0);
}

#[test]
fn the_overflows_the_driver_said_are_counted_from_the_opening() {
    let (driver, _turn) = driver();
    let _window = AppWindow::show();
    let overflowed = Packet { status: 0x2, ..queued(1000, 100) };
    driver.play(&installed(&[overflowed, queued(1001, 100), overflowed]));
    assert_eq!(crate::qat_open(150), 1);
    wintab::drain();
    assert_eq!(crate::qat_overflowed(), 2);
    crate::qat_close();
    assert_eq!(crate::qat_overflowed(), 0, "none open");
}

#[test]
fn a_mouse_message_gives_its_point_the_driver_s_pressure() {
    let (driver, _turn) = driver();
    let window = AppWindow::show();
    // SAFETY: the time of the last message this thread took.
    let time = unsafe { GetMessageTime() } as u32;
    // A place no mouse is: no history of it kept, the message's own move
    // alone — and the packet that put the cursor there.
    let far: i16 = -20_000;
    let mut there = POINT { x: far.into(), y: far.into() };
    // SAFETY: the window shown, and a local.
    let _ = unsafe { ClientToScreen(window.0, &mut there) };
    let put = Packet { x: there.x, y: there.y, ..queued(time.wrapping_sub(3), 250) };
    let script = Script { has_pressure: true, pressure: axis(0, 1000), context: running_down(), ..installed(&[put]) };
    driver.play(&script);
    assert_eq!(crate::qat_open(150), 1);
    wintab::drain();
    let word = (far as u16) as isize;
    let words = word | (word << 16);
    crate::points_win::mouse(window.0, LPARAM(words));
    crate::qat_close();
    let at = (f64::from(far), f64::from(far));
    let pen = crate::points::book().take(crate::points::Kind::Pen, at, crate::points_win::now_micros());
    assert_eq!(pen, None, "a mouse's batch is a mouse's datum's alone (H61)");
    let points = crate::points::book().take(crate::points::Kind::Mouse, at, crate::points_win::now_micros());
    let points = points.expect("the message's");
    let driven: Vec<f64> = points.iter().map(|point| pressure_of(&point.driven)).collect();
    assert_eq!(driven, [250.0 * (1.0 / 1000.0)]);
    assert!(points[0].pressure.is_nan(), "a mouse says no pressure of its own");
}

/// Polls of up to eight records until one is handed, for two seconds at
/// most: their count.
fn handed_soon() -> i32 {
    handed_within(std::time::Duration::from_secs(2))
}

/// Polls of up to eight records until one is handed, for `most` at most:
/// their count.
fn handed_within(most: std::time::Duration) -> i32 {
    let mut room = [0.0f32; 64];
    let deadline = std::time::Instant::now() + most;
    loop {
        // SAFETY: room for eight records.
        let count = unsafe { crate::qat_poll(room.as_mut_ptr(), 8) };
        if count > 0 || std::time::Instant::now() > deadline {
            return count;
        }
        std::thread::sleep(std::time::Duration::from_millis(1));
    }
}

/// Whether `done` came true within `most`, asked every millisecond.
///
/// 🚨A PIN OF WHETHER WORK GOES ON ASKS FOR THE WORK, NOT FOR HOW MUCH OF IT
/// FITS A SPAN OF THE CLOCK: the crate's gate runs at idle priority, and
/// beside a wide check it starves — 「9 reads in 100ms with the UI standing」
/// went red against a reader that never stood (관제 2026-12-17 11:59,
/// timing-pins-flake-in-the-idle-gate-beside-the-wide-check). A worker that
/// stands does no work in any span; one starved does it later.
fn came_within(most: std::time::Duration, done: impl Fn() -> bool) -> bool {
    let deadline = std::time::Instant::now() + most;
    while !done() {
        if std::time::Instant::now() > deadline {
            return false;
        }
        std::thread::sleep(std::time::Duration::from_millis(1));
    }
    true
}

#[test]
fn the_reader_s_own_thread_hears_the_queue_unasked() {
    let (driver, _turn) = driver();
    let _window = AppWindow::show();
    driver.play(&installed(&[queued(1000, 100), queued(1004, 200)]));
    assert_eq!(crate::qat_open(150), 1);
    let count = handed_soon();
    crate::qat_close();
    assert_eq!(count, 2, "heard with no poll, no move and no press draining it");
}

/// Longer than any test runs: the receiver, past its first
/// drain, drains again only where it is woken.
const ASLEEP: std::time::Duration = std::time::Duration::from_secs(10);

/// A driver of `packets` whose output is 100 high: the fake's packets, at
/// its (40, 50), are the screen's (40, 49).
fn a_hundred_high(packets: &[Packet]) -> Script {
    Script { has_pressure: true, pressure: axis(0, 1000), context: high(100), ..installed(packets) }
}

#[test]
fn a_poll_and_a_point_ask_the_driver_nothing() {
    // 🔬A call into the driver is a quarter of a millisecond (F-600): the
    // app's thread reads what was heard.
    let (driver, _turn) = driver();
    let _window = AppWindow::show();
    driver.play(&a_hundred_high(&[queued(1000, 100)]));
    assert_eq!(wintab::open_drained_every(150, ASLEEP), Ok(()));
    wintab::drain();
    let before = driver.seen().asks;
    let mut room = [0.0f32; 64];
    for _ in 0..1000 {
        // SAFETY: room for eight records.
        let _ = unsafe { crate::qat_poll(room.as_mut_ptr(), 8) };
        let _ = pressures_at(1001, &[(40, 49, 1000), (40, 49, 1001)]);
    }
    let asks = driver.seen().asks - before;
    crate::qat_close();
    assert!(asks <= 1, "{asks} asks in a thousand polls and points — the reader's first drain at most");
}

#[test]
fn a_move_whose_packet_is_not_heard_yet_wakes_the_reader() {
    let (driver, _turn) = driver();
    let _window = AppWindow::show();
    // The pen at hand: a packet a moment before the move.
    driver.play(&a_hundred_high(&[queued(1000, 100)]));
    assert_eq!(wintab::open_drained_every(150, ASLEEP), Ok(()));
    // The receiver's first drain hears it, and it sleeps from then.
    assert_eq!(handed_soon(), 1);
    // The packet that put the cursor at the move, queued as it moved.
    driver.play(&a_hundred_high(&[Packet { x: 60, ..queued(1004, 200) }]));
    // A message of two moves, the one before it heard: the other wakes it.
    let pressures = pressures_at(1005, &[(40, 49, 1000), (60, 49, 1004)]);
    let count = handed_soon();
    crate::qat_close();
    assert_eq!(pressures[0], 100.0 * (1.0 / 1000.0), "heard at the move before");
    assert!(pressures[1].is_nan(), "not heard at the move");
    assert_eq!(count, 1, "heard with the reader asleep for the test's length");
}

#[test]
fn a_move_with_no_pen_at_hand_wakes_no_reader() {
    let (driver, _turn) = driver();
    let _window = AppWindow::show();
    // The pen last heard two seconds before: a mouse's move is a mouse's.
    driver.play(&a_hundred_high(&[queued(1000, 100)]));
    assert_eq!(wintab::open_drained_every(150, ASLEEP), Ok(()));
    // The receiver's first drain hears it, and it sleeps from then.
    assert_eq!(handed_soon(), 1);
    driver.play(&a_hundred_high(&[Packet { x: 60, ..queued(3004, 200) }]));
    let pressures = pressures_at(3005, &[(70, 49, 3004)]);
    let count = handed_within(std::time::Duration::from_millis(200));
    crate::qat_close();
    assert!(pressures[0].is_nan());
    assert_eq!(count, 0, "no drain but the receiver's, asleep");
}

#[test]
fn a_move_s_packet_heard_after_its_message_is_its_reading_as_the_app_reads_it() {
    let (driver, _turn) = driver();
    let window = AppWindow::show();
    // SAFETY: the time of the last message this thread took.
    let time = unsafe { GetMessageTime() } as u32;
    // A place no mouse is: the message's own move alone.
    let far: i16 = -20_000;
    let mut there = POINT { x: far.into(), y: far.into() };
    // SAFETY: the window shown, and a local.
    let _ = unsafe { ClientToScreen(window.0, &mut there) };
    // A tablet of four units a pixel.
    let mut context = running_down();
    for way in 0..2 {
        let pixels = context.0[OUT_EXTENT + way] as i32;
        context.0[IN_EXTENT + way] = 4 * pixels.unsigned_abs();
    }
    let script = |packets: &[Packet]| Script {
        has_pressure: true,
        pressure: axis(0, 1000),
        has_orientation: true,
        orientation: [axis(0, 3599), axis(-900, 900), axis(0, 359)],
        context,
        ..installed(packets)
    };
    // The pen at hand elsewhere: nothing heard at the move's place.
    driver.play(&script(&[queued(time.wrapping_sub(5), 100)]));
    assert_eq!(wintab::open_drained_every(150, ASLEEP), Ok(()));
    wintab::drain();
    let word = (far as u16) as isize;
    crate::points_win::mouse(window.0, LPARAM(word | (word << 16)));
    // The packet that put the cursor there, heard after the message.
    let leaning = Packet { azimuth: 900, altitude: 450, twist: 90, ..queued(time.wrapping_sub(1), 250) };
    driver.play(&script(&[Packet { x: 4 * there.x + 1, y: 4 * there.y + 2, ..leaning }]));
    wintab::drain();
    let counted = crate::points::book().placed();
    let count = {
        let (mouse, now) = (crate::points::Kind::Mouse as i32, crate::points_win::now_micros());
        crate::qa_pen_points_take(mouse, f64::from(far), f64::from(far), now)
    };
    let mut placed = [0; crate::points::PLACERS];
    // SAFETY: room for each teller's count.
    let tellers = unsafe { crate::qa_pen_points_placed(placed.as_mut_ptr(), placed.len()) };
    let mut words = [0.0; crate::points::POINT_WORDS];
    // SAFETY: room for one point.
    let read = unsafe { crate::qa_pen_points_taken(words.as_mut_ptr(), 1) };
    crate::qat_close();
    assert_eq!((count, read), (1, 1));
    let read_of_pen = [250.0 * (1.0 / 1000.0), 90.0, 0.5, 90.0, 0.0];
    assert_eq!(words[6..], read_of_pen, "what the driver's packet says of the pen, as the point is read");
    let place = [f64::from(far) + 0.375, f64::from(far) + 0.625];
    assert_eq!(words[..2], place, "and where it has the pen");
    let finer = crate::points::Placed::Finer as usize;
    assert_eq!((tellers, placed[finer]), (placed.len(), counted[finer] + 1), "counted as the app takes it");
}

// A batch as the app reads it, the oldest first, all of one millisecond at
// one place: the points nothing was heard for at the message take what is
// heard now in their order, and one that had a packet keeps what it said.
#[test]
fn the_points_a_batch_had_no_packet_for_take_theirs_in_their_order() {
    let (driver, _turn) = driver();
    let _window = AppWindow::show();
    let put = |time, pressure| Packet { x: 10, y: 10, ..queued(time, pressure) };
    driver.play(&Script {
        has_pressure: true,
        pressure: axis(0, 1000),
        context: running_down(),
        ..installed(&[put(1000, 100), put(1004, 200), put(1008, 300)])
    });
    assert_eq!(crate::qat_open(20), 1);
    wintab::drain();
    let unheard = Point { asked: Some((10, 10, 1008)), ..Point::at(0.0, 0.0, 0) };
    let had = Driven { pressure: 0.9, lean: None, twist: None, place: None };
    let paired = |mut points: [Point; 3]| {
        wintab::pair(&mut points);
        points.map(|point| (pressure_of(&point.driven) * 1000.0).round())
    };
    let none_heard = paired([unheard; 3]);
    let newest_heard = paired([unheard, unheard, Point { driven: Some(had), ..unheard }]);
    crate::qat_close();
    assert_eq!(none_heard, [100.0, 200.0, 300.0]);
    assert_eq!(newest_heard, [100.0, 200.0, 900.0]);
}

// 🚨card an-old-pen-bunch-is-taken-at-the-same-pixel: a button's message says
// nowhere the mouse has been, and its datum took the batch of a move that
// ended on its pixel — one Flutter had kept to itself, of whenever.
#[test]
fn a_button_s_datum_takes_its_own_message_s_batch_not_a_move_s_that_ended_there() {
    let (_driver, _turn) = driver();
    let window = AppWindow::show();
    let far: i16 = -19_000;
    let word = (far as u16) as isize;
    let there = LPARAM(word | (word << 16));
    let take = |by| {
        let at = (f64::from(far), f64::from(far));
        crate::points::book().take(crate::points::Kind::Mouse, at, by)
    };
    let now = crate::points_win::now_micros;
    let buttons = [
        [WM_LBUTTONDOWN, WM_LBUTTONDBLCLK, WM_LBUTTONUP],
        [WM_RBUTTONDOWN, WM_RBUTTONDBLCLK, WM_RBUTTONUP],
        [WM_MBUTTONDOWN, WM_MBUTTONDBLCLK, WM_MBUTTONUP],
        [WM_XBUTTONDOWN, WM_XBUTTONDBLCLK, WM_XBUTTONUP],
    ];
    for message in buttons.concat() {
        let before = now() - 1;
        crate::points_win::hear(window.0, WM_MOUSEMOVE, WPARAM(0), there);
        assert_eq!(take(before), None, "{message:#x}: the move is told when it is written");
        // One message takes the window longer than the clock's one step; two
        // written here may be told at one, and the earlier is its (`Book::take`).
        let written = now();
        while now() == written {}
        crate::points_win::hear(window.0, message, WPARAM(0), there);
        assert_eq!(take(now()), Some(vec![]), "{message:#x}: its own, of no point");
        assert_eq!(take(now()), None, "{message:#x}: and the move's is gone");
    }
    // One Windows made of a pen's is no mouse's: the embedder leaves it, and
    // no datum is to come of it.
    // SAFETY: this thread's own word, put back.
    let word = unsafe { SetMessageExtraInfo(LPARAM(0xFF51_5700)) };
    crate::points_win::hear(window.0, WM_LBUTTONDOWN, WPARAM(0), there);
    unsafe { SetMessageExtraInfo(word) };
    assert_eq!(take(now()), None, "a pen's own message carries its points");
}

// Card the-brush-cursor-stands-at-a-strokes-first-point: the view puts the
// cursor where its pen is, and what Windows tells of that is no mouse's.
#[test]
fn the_cursor_put_along_with_a_pen_is_no_mouse_over_the_view() {
    let (_driver, _turn) = driver();
    let window = AppWindow::show();
    let far: i16 = -18_000;
    let still = SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE;
    // SAFETY: this thread's window.
    unsafe { SetWindowPos(window.0, None, 40, 30, 0, 0, still) }.expect("moved");
    // In the view's own pixels, and the same place on the screen.
    let client = |right: i16| {
        LPARAM((((far as u16) as isize) << 16) | ((far + right) as u16) as isize)
    };
    let on_screen = |right: i16| {
        let mut at = POINT { x: i32::from(far + right), y: i32::from(far) };
        // SAFETY: this thread's window, and a local.
        assert!(unsafe { ClientToScreen(window.0, &mut at) }.as_bool());
        at
    };
    let pen = |right: i16| {
        let at = on_screen(right);
        LPARAM(((at.y as u16 as isize) << 16) | at.x as u16 as isize)
    };
    let place = |right: i16| (on_screen(right).x, on_screen(right).y);
    let cursor = Stood::at(place(0));
    let hear = |message, w, l| crate::points_win::hear(window.0, message, w, l);
    let take = |right: i16| {
        let at = (f64::from(far + right), f64::from(far));
        crate::points::book().take(crate::points::Kind::Mouse, at, crate::points_win::now_micros())
    };
    assert!(hear(WM_POINTERDOWN, ON_THE_GLASS, pen(0)));
    assert!(hear(WM_POINTERUPDATE, ON_THE_GLASS, pen(30)));
    assert_eq!(cursor.taken(), [place(30)]);

    // Windows' own move of a pen's cursor there is marked, and goes on.
    // SAFETY: this thread's own word, put back.
    let word = unsafe { SetMessageExtraInfo(LPARAM(0xFF51_5700)) };
    assert!(hear(WM_MOUSEMOVE, WPARAM(0), client(30)));
    unsafe { SetMessageExtraInfo(word) };
    assert!(!hear(WM_MOUSEMOVE, WPARAM(0), client(30)), "what putting it says goes no further");
    assert_eq!(take(30), None, "and is written nowhere");
    // The next there is a mouse's, as one anywhere else is.
    for right in [30, 31] {
        assert!(hear(WM_MOUSEMOVE, WPARAM(0), client(right)));
        assert!(take(right).is_some_and(|points| !points.is_empty()));
    }

    // A driver may have made the mouse a pointer: then that says it.
    let told = |kind, message, l| crate::points_win::hear_of(window.0, message, ON_THE_GLASS, l, Some(kind));
    assert!(told(PT_PEN, WM_POINTERUPDATE, pen(60)));
    assert_eq!(cursor.taken(), [place(60)]);
    assert!(told(PT_MOUSE, WM_POINTERUPDATE, pen(61)), "the mouse's own");
    assert!(!told(PT_MOUSE, WM_POINTERUPDATE, pen(60)));
    // A finger's stroke has no cursor.
    for (message, right) in [(WM_POINTERDOWN, 60), (WM_POINTERUPDATE, 90)] {
        assert!(told(PT_TOUCH, message, pen(right)));
    }
    assert_eq!(cursor.taken(), []);
    crate::cursor_along::watch_with(None);
    crate::points_win::hear(window.0, WM_MOUSELEAVE, WPARAM(0), LPARAM(0));
}

// A pointer's message the OS will say nothing of writes no batch, and is no
// silent loss.
#[test]
fn a_pointer_s_message_that_cannot_be_read_is_counted_lost() {
    let (_driver, _turn) = driver();
    let window = AppWindow::show();
    let unread = || crate::points::book().lost()[crate::points::Lost::Unread as usize];
    for message in [WM_POINTERDOWN, WM_POINTERUPDATE, WM_POINTERUP] {
        let before = unread();
        // No pointer of the system's has that number.
        crate::points_win::hear(window.0, message, WPARAM(0), LPARAM(0));
        assert_eq!(unread(), before + 1, "{message:#x}");
    }
}

#[test]
fn a_press_drains_the_queue_before_its_point_is_read() {
    let (driver, _turn) = driver();
    let window = AppWindow::show();
    let script = installed(&[]);
    driver.play(&script);
    assert_eq!(crate::qat_open(150), 1);
    wintab::drain();
    // The pen touches down: its packet is queued as the press comes.
    driver.play(&installed(&[queued(1000, 900)]));
    crate::points_win::hear(window.0, WM_LBUTTONDOWN, WPARAM(0), LPARAM(0));
    let mut room = [0.0f32; 64];
    // SAFETY: room for eight records.
    let count = unsafe { crate::qat_poll(room.as_mut_ptr(), 8) };
    crate::qat_close();
    crate::points_win::hear(window.0, WM_MOUSELEAVE, WPARAM(0), LPARAM(0));
    assert_eq!(count, 1, "the contact heard at the press, not a drain later");
}

/// The message `window`'s thread takes next, posted now, waited on for
/// `wait` before it is taken: the thread's message clock at its post
/// (`GetMessageTime`) — as a message the UI took late.
fn a_message_taken_after(window: &AppWindow, wait: std::time::Duration) {
    // SAFETY: the window shown.
    let _ = unsafe { PostMessageW(Some(window.0), WM_NULL, WPARAM(0), LPARAM(0)) };
    std::thread::sleep(wait);
    let mut message = MSG { message: u32::MAX, ..MSG::default() };
    for _ in 0..64 {
        // SAFETY: the window shown, and a local.
        let _ = unsafe { PeekMessageW(&mut message, Some(window.0), 0, 0, PM_REMOVE) };
        if message.message == WM_NULL {
            return;
        }
    }
}

/// The message clock steps 15.6 ms: a message's time, and the tick it is
/// handled at, are each that far from the moment at most.
const A_TICK_EITHER_WAY: i64 = 32_000;

#[test]
fn a_mouse_press_in_the_view_keeps_its_history_till_the_mouse_leaves() {
    let (_driver, _turn) = driver();
    let window = AppWindow::show();
    nothing_kept();
    let before = crate::points_win::now_micros();
    a_message_taken_after(&window, std::time::Duration::ZERO);
    crate::points_win::hear(window.0, WM_LBUTTONDOWN, WPARAM(0), LPARAM(0));
    let (pressed, read_at) = (crate::mouse_kept::is_kept(), crate::mouse_kept::read_at());
    let after = crate::points_win::now_micros();
    crate::points_win::hear(window.0, WM_LBUTTONUP, WPARAM(0), LPARAM(0));
    crate::points_win::hear(window.0, WM_CAPTURECHANGED, WPARAM(0), LPARAM(0));
    let let_up = crate::mouse_kept::is_kept();
    crate::points_win::hear(window.0, WM_MOUSELEAVE, WPARAM(0), LPARAM(0));
    assert!(pressed, "kept from the press");
    assert!(let_up, "kept on with the button let go: the next press may be made while the UI stands");
    let read_at = read_at.unwrap_or_default();
    let from = before - A_TICK_EITHER_WAY;
    assert!((from..=after).contains(&read_at), "heard from the press on: {from} ≤ {read_at} ≤ {after}");
    assert!(!crate::mouse_kept::is_kept(), "let go as the mouse left");
}

// 🚨A PRESS THE UI TOOK LATE IS KEPT FROM WHEN IT WAS MADE (mouse_kept.rs
// `press`): the moves made while it waited are timed since then, not all
// in the 4 ms before the first read.
#[test]
fn a_press_taken_late_is_kept_from_when_its_message_was_made() {
    let (_driver, _turn) = driver();
    let window = AppWindow::show();
    nothing_kept();
    let posted = crate::points_win::now_micros();
    a_message_taken_after(&window, std::time::Duration::from_millis(600));
    crate::points_win::hear(window.0, WM_LBUTTONDOWN, WPARAM(0), LPARAM(0));
    let read_at = crate::mouse_kept::read_at().unwrap_or_default();
    crate::points_win::hear(window.0, WM_MOUSELEAVE, WPARAM(0), LPARAM(0));
    let off = read_at - posted;
    assert!(off.abs() <= A_TICK_EITHER_WAY, "kept from the press's post, not its taking: {} ms off", off / 1000);
}

// 🔬The mouse's history is read every 4 ms, not at the system's clock
// tick — 15.6 ms on Surface Pro 11, past the 8 ms an 8 kHz mouse's 64 moves
// last. The best of five spans: a busy machine may hold the thread up in one.
#[test]
fn the_mouse_s_history_is_read_well_inside_an_8_khz_mouse_s_64_moves() {
    let (_driver, _turn) = driver();
    let window = AppWindow::show();
    let reads = || crate::mouse_seen::LOOKS.load(std::sync::atomic::Ordering::Relaxed);
    let span = std::time::Duration::from_millis(100);
    let best = (0..5)
        .map(|_| {
            // Kept anew each time: a mouse still for longer is looked at
            // less often (mouse_seen.rs `RESTS_AFTER`).
            crate::mouse_kept::release();
            crate::points_win::hear(window.0, WM_LBUTTONDOWN, WPARAM(0), LPARAM(0));
            let from = reads();
            std::thread::sleep(span);
            reads() - from
        })
        .max()
        .unwrap_or(0);
    crate::points_win::hear(window.0, WM_MOUSELEAVE, WPARAM(0), LPARAM(0));
    let eight_khz = std::time::Duration::from_millis(8);
    assert!(span < eight_khz * u32::try_from(best).unwrap(), "{best} reads in {span:?}");
}

// 🚨THE RECEIVER NEVER STANDS ON THE UI'S THREAD (pen-receive-threads-are-one,
// 관제 03:0x): 🔬the UI's thread stood holding what the mouse's reader shared
// with it, and the reader stood 218 ms with it — 1 of 20 stalls. Held here
// as a UI that stands holds it, on purpose and not by a thread suspended.
#[test]
fn a_ui_that_stands_holding_what_is_kept_never_stands_the_mouse_s_reads() {
    let (_driver, _turn) = driver();
    let window = AppWindow::show();
    let reads = || crate::mouse_seen::LOOKS.load(std::sync::atomic::Ordering::Relaxed);
    crate::points_win::hear(window.0, WM_LBUTTONDOWN, WPARAM(0), LPARAM(0));
    let held = crate::mouse_kept::hold();
    let from = reads();
    // Past the one read that may have been under way as the UI took hold.
    // ↩️It asked for a read every 8 ms of 100 ms: how often is
    // `the_mouse_s_history_is_read_well_inside_an_8_khz_mouse_s_64_moves`'s
    // question; this one is whether the reads go on at all (`came_within`).
    let read_on = came_within(std::time::Duration::from_secs(2), || reads() - from >= 3);
    let read = reads() - from;
    drop(held);
    crate::points_win::hear(window.0, WM_MOUSELEAVE, WPARAM(0), LPARAM(0));
    assert!(read_on, "{read} reads in 2 s with the UI standing");
}

#[test]
fn a_ui_that_stands_holding_what_was_heard_never_stands_the_drain() {
    let (driver, _turn) = driver();
    let _window = AppWindow::show();
    driver.play(&installed(&[queued(1000, 100)]));
    assert_eq!(crate::qat_open(150), 1);
    assert_eq!(handed_soon(), 1, "the first drain heard");
    driver.play(&installed(&[queued(1004, 200), queued(1008, 300)]));
    let held = wintab::hold();
    let before = driver.seen().asks;
    // Whether the drains go on, not how many fit 100 ms (`came_within`).
    let drained_on = came_within(std::time::Duration::from_secs(2), || driver.seen().asks - before >= 5);
    let asks = driver.seen().asks - before;
    drop(held);
    let count = handed_soon();
    crate::qat_close();
    assert!(drained_on, "{asks} drains in 2 s with the UI standing");
    assert_eq!(count, 2, "what was taken while it stood, heard once it was let go");
}

// 🔬공통 11-23 08:06, the crate's gate in debug: a move's packet, taken by
// the drain it woke while a poll held what was heard, waited for the drain
// after — ten seconds here (`a_move_whose_packet_is_not_heard_yet_wakes_the_reader`
// went red), 4 ms in the app, past the move's own pairing
// (pen-receive-threads-are-one).
#[test]
fn what_the_drain_took_while_the_ui_held_what_was_heard_is_heard_at_its_next_read() {
    let (driver, _turn) = driver();
    let _window = AppWindow::show();
    driver.play(&installed(&[queued(1000, 100)]));
    assert_eq!(wintab::open_drained_every(150, ASLEEP), Ok(()));
    assert_eq!(handed_soon(), 1, "the first drain heard");
    driver.play(&installed(&[queued(1004, 200)]));
    let held = wintab::hold();
    let before = driver.seen().asks;
    crate::receiver::now(crate::receiver::Work::Drain, ASLEEP);
    let drained = came_within(std::time::Duration::from_secs(2), || driver.seen().asks > before);
    drop(held);
    let count = handed_within(std::time::Duration::from_millis(200));
    crate::qat_close();
    assert!(drained, "LIVENESS — the woken drain took the queue while the UI held");
    assert_eq!(count, 1, "taken while the UI held, heard at the UI's next read and not a drain later");
}

// 🚨NO CALL INTO THE DRIVER ON A CONTEXT ONCE IT IS CLOSED: the drain is
// taken away under its lock, so a drain the receiver is in ends first and
// none comes after — what the drain thread's join kept before
// (pen-receive-threads-are-one).
#[test]
fn a_context_closed_is_asked_nothing_more() {
    let (driver, _turn) = driver();
    let _window = AppWindow::show();
    driver.play(&installed(&[queued(1000, 100)]));
    assert_eq!(crate::qat_open(150), 1);
    assert_eq!(handed_soon(), 1, "LIVENESS — drained while open");
    crate::qat_close();
    let closed = driver.seen().asks;
    std::thread::sleep(std::time::Duration::from_millis(50));
    assert_eq!(driver.seen().asks, closed, "asked after the close");
}

// 🚨THE READS START WITH THE MOUSE OVER THE VIEW, NO BUTTON DOWN (card
// a-press-inside-a-stall-loses-its-first-moves) — AND END AS IT LEAVES: a
// work that no longer lasts leaves the receiver's schedule, and its timer
// with it (pen-receive-threads-are-one).
#[test]
fn the_mouse_s_reads_start_as_it_comes_over_the_view_and_end_as_it_leaves() {
    let (_driver, _turn) = driver();
    let window = AppWindow::show();
    let reads = || crate::mouse_seen::LOOKS.load(std::sync::atomic::Ordering::Relaxed);
    let wait = || std::thread::sleep(std::time::Duration::from_millis(30));
    let before = reads();
    crate::points_win::hear(window.0, WM_MOUSEMOVE, WPARAM(0), LPARAM(0));
    let read = came_within(std::time::Duration::from_secs(2), || reads() > before);
    crate::points_win::hear(window.0, WM_MOUSELEAVE, WPARAM(0), LPARAM(0));
    // A read already under way ends.
    wait();
    let let_go = reads();
    wait();
    assert!(read, "read with no button down");
    assert_eq!(reads(), let_go, "read with the mouse gone");
}

/// The view's place `far`, on the screen — where no mouse is: the OS keeps
/// no history of it —, and the thread's message clock at now.
fn a_place_no_mouse_is_at(window: &AppWindow, far: i16) -> Move {
    a_message_taken_after(window, std::time::Duration::ZERO);
    // SAFETY: the time of the last message this thread took.
    let time = unsafe { GetMessageTime() } as u32;
    let mut there = POINT { x: far.into(), y: far.into() };
    // SAFETY: the window shown, and a local.
    let _ = unsafe { ClientToScreen(window.0, &mut there) };
    (there.x, there.y, time)
}

/// Nothing kept, and nothing sent: a read already under way ends.
fn nothing_kept() {
    crate::mouse_kept::release();
    std::thread::sleep(std::time::Duration::from_millis(10));
    crate::mouse_kept::release();
}

// 🚨card a-press-inside-a-stall-loses-its-first-moves: what the receiver
// sent before the press was handled is the line's from the press on. It was
// let go of.
#[test]
fn a_press_the_ui_took_late_keeps_what_was_read_since_it_was_made() {
    let (_driver, _turn) = driver();
    let window = AppWindow::show();
    let far: i16 = -21_000;
    let (x, y, time) = a_place_no_mouse_is_at(&window, far);
    nothing_kept();
    let at = |dx: i32| (x + dx, y, time);
    crate::mouse_kept::keep_from(crate::mouse_kept::Kept::from(at(-60), 1_000));
    // The way to the press, the press at -40, and on to 0.
    crate::mouse_kept::sent(vec![at(-40), at(-50), at(-60)], 3, 3_000);
    crate::mouse_kept::sent(vec![at(0), at(-20), at(-40), at(-50), at(-60)], 5, 5_000);
    let word = |at: i16| (at as u16) as isize;
    let told = |dx: i16| LPARAM(word(far + dx) | (word(far) << 16));
    crate::points_win::hear(window.0, WM_LBUTTONDOWN, WPARAM(1), told(-40));
    crate::points_win::forget_written();
    crate::points_win::hear(window.0, WM_MOUSEMOVE, WPARAM(1), told(0));
    crate::points_win::hear(window.0, WM_MOUSELEAVE, WPARAM(0), LPARAM(0));
    let handed = (f64::from(far), f64::from(far));
    let points = crate::points::book().take(crate::points::Kind::Mouse, handed, crate::points_win::now_micros()).expect("the message's");
    let told: Vec<(f64, i64)> = points.iter().map(|point| (point.x - handed.0, point.micros)).collect();
    assert_eq!(told, [(-20.0, 4_000), (0.0, 5_000)]);
}

// 🚨A UI's thread that stands with what was sent heard and its own read not
// made — a busy machine gives its turn away there as anywhere — reads the
// newest 64 alone once it goes on: what the receiver read meanwhile is heard
// before that read, and not taken for older than it.
#[test]
fn what_was_sent_while_the_ui_s_own_read_waited_is_heard_before_it() {
    let (_driver, _turn) = driver();
    nothing_kept();
    let moved = |n: i32| (n, 0, 1_000 + n as u32);
    let history = |newest: i32| (0..=newest).rev().take(64).map(moved).collect::<Vec<Move>>();
    let read = |newest: i32, at: i64| Read { history: history(newest), found: 64, since: None, at };
    let mut kept = Some(crate::mouse_kept::Kept::from(moved(0), 0));
    crate::mouse_kept::hear_all(&mut kept, || {
        for newest in [50, 100, 150] {
            crate::mouse_kept::sent(history(newest), 64, i64::from(newest) * 1_000);
        }
        Some(read(200, 200_000))
    });
    let heard: Vec<Move> = kept.expect("kept").moves.iter().map(|&(at, _)| at).collect();
    assert_eq!(heard, (1..=200).map(moved).collect::<Vec<Move>>());
}

// …and what was sent before it says whether there is anything to read for:
// a mouse that came over the view has its moves read by the first message.
#[test]
fn a_mouse_heard_to_come_has_its_moves_read_at_once() {
    let (_driver, _turn) = driver();
    nothing_kept();
    let moved = |n: i32| (n, 0, 1_000 + n as u32);
    crate::mouse_kept::send(Sent::Came { from: moved(0), at: 0 });
    let mut kept = None;
    crate::mouse_kept::hear_all(&mut kept, || {
        let history = (0..=9).rev().map(moved).collect();
        Some(Read { history, found: 10, since: None, at: 9_000 })
    });
    nothing_kept();
    let heard: Vec<Move> = kept.expect("kept from where it came").moves.iter().map(|&(at, _)| at).collect();
    assert_eq!(heard, (1..=9).map(moved).collect::<Vec<Move>>());
}

// What the mouse did first after a rest is timed since the receiver last saw
// it at rest: a look that found it still sent nothing.
#[test]
fn a_read_heard_after_a_rest_is_timed_since_the_look_before_it() {
    let (_driver, _turn) = driver();
    let window = AppWindow::show();
    let (x, y, time) = a_place_no_mouse_is_at(&window, -21_000);
    nothing_kept();
    let at = |dx: i32| (x + dx, y, time);
    let history = vec![at(0), at(-10), at(-20)];
    crate::mouse_kept::keep_from(crate::mouse_kept::Kept::from(at(-20), 1_000));
    crate::mouse_kept::send(Sent::Read(Read { history, found: 3, since: Some(900_000), at: 904_000 }));
    // A press elsewhere, made before them: heard, and let go of nothing.
    crate::mouse_kept::press((x - 500, y, time.wrapping_sub(500)));
    let kept = crate::mouse_kept::hold().as_ref().map(|kept| kept.moves.iter().map(|&(_, at)| at).collect::<Vec<_>>());
    crate::mouse_kept::release();
    assert_eq!(kept, Some(vec![902_000, 904_000]));
}

// 🚨card a-press-inside-a-stall-loses-its-first-moves, 관제 12-25: the mouse
// came over the view and was pressed there in one stand — no message of it
// was handled before.
#[test]
fn a_press_in_the_stand_the_mouse_came_over_the_view_in_keeps_its_line() {
    let (_driver, _turn) = driver();
    let window = AppWindow::show();
    let far: i16 = -21_000;
    let (x, y, time) = a_place_no_mouse_is_at(&window, far);
    nothing_kept();
    let at = |dx: i32| (x + dx, y, time);
    crate::mouse_kept::send(Sent::Came { from: at(-60), at: 1_000 });
    crate::mouse_kept::sent(vec![at(-40), at(-50), at(-60)], 3, 3_000);
    crate::mouse_kept::sent(vec![at(0), at(-20), at(-40), at(-50), at(-60)], 5, 5_000);
    let word = |at: i16| (at as u16) as isize;
    let told = |dx: i16| LPARAM(word(far + dx) | (word(far) << 16));
    crate::points_win::hear(window.0, WM_LBUTTONDOWN, WPARAM(1), told(-40));
    let held = crate::mouse_kept::held(crate::mouse_kept::keeping());
    crate::points_win::forget_written();
    crate::points_win::hear(window.0, WM_MOUSEMOVE, WPARAM(1), told(0));
    crate::points_win::hear(window.0, WM_MOUSELEAVE, WPARAM(0), LPARAM(0));
    let handed = (f64::from(far), f64::from(far));
    let points = crate::points::book().take(crate::points::Kind::Mouse, handed, crate::points_win::now_micros()).expect("the message's");
    let told: Vec<(f64, i64)> = points.iter().map(|point| (point.x - handed.0, point.micros)).collect();
    assert_eq!(told, [(-20.0, 4_000), (0.0, 5_000)]);
    assert!(held, "and the receiver is told something is kept");
}

/// The points the datum handed at `handed` takes now, as how far each is from
/// it, and its time.
fn taken_at(handed: (f64, f64)) -> Option<Vec<(f64, i64)>> {
    let points = crate::points::book().take(crate::points::Kind::Mouse, handed, crate::points_win::now_micros())?;
    Some(points.iter().map(|point| (point.x - handed.0, point.micros)).collect())
}

// 🚨card a-stroke-tangles-in-a-stall-once-the-tablet-driver-made-the-mouse-a-
// pointer: a driver's DLL has the mouse come as a pointer, and its own
// messages after it. The line's points were written of both.
#[test]
fn a_mouse_told_as_a_pointer_and_as_itself_goes_its_way_once() {
    let (_driver, _turn) = driver();
    let window = AppWindow::show();
    // Where the view's corner is not the screen's.
    let as_it_is = SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE;
    // SAFETY: the window shown, moved alone.
    unsafe { SetWindowPos(window.0, None, 37, 21, 0, 0, as_it_is) }.expect("moved");
    let far: i16 = -21_000;
    let (x, y, time) = a_place_no_mouse_is_at(&window, far);
    nothing_kept();
    crate::points_win::forget_written();
    let at = |dx: i32| (x + dx, y, time);
    crate::mouse_kept::keep_from(crate::mouse_kept::Kept::from(at(-60), 1_000));
    // The way to the press, the press at -40, on to -20, and on to 0.
    crate::mouse_kept::sent(vec![at(-40), at(-50), at(-60)], 3, 3_000);
    crate::mouse_kept::sent(vec![at(-20), at(-30), at(-40), at(-50), at(-60)], 5, 5_000);
    crate::mouse_kept::sent(vec![at(0), at(-10), at(-20), at(-30), at(-40), at(-50), at(-60)], 7, 7_000);
    let word = |at: i32| (at as i16 as u16) as isize;
    // A pointer's message says its place on the screen, the mouse's own in
    // the view.
    let as_a_pointer = |message, dx: i32| {
        let there = LPARAM(word(x + dx) | (word(y) << 16));
        crate::points_win::hear_of(window.0, message, WPARAM(1), there, Some(PT_MOUSE));
    };
    let as_itself = |message, w, dx: i32| {
        let there = LPARAM(word(i32::from(far) + dx) | (word(far.into()) << 16));
        crate::points_win::hear(window.0, message, WPARAM(w), there);
    };
    let handed = |dx: i32| (f64::from(far) + f64::from(dx), f64::from(far));

    as_a_pointer(WM_POINTERDOWN, -40);
    let pressed = taken_at(handed(-40));
    as_itself(WM_LBUTTONDOWN, 1, -40);
    let pressed_again = taken_at(handed(-40));
    as_a_pointer(WM_POINTERUPDATE, -20);
    let moved = taken_at(handed(-20));
    as_itself(WM_MOUSEMOVE, 1, -20);
    let moved_again = taken_at(handed(-20));
    as_a_pointer(WM_POINTERUPDATE, 0);
    as_itself(WM_MOUSEMOVE, 1, 0);
    let moved_on = taken_at(handed(0));
    as_a_pointer(WM_POINTERUP, 0);
    let lifted = taken_at(handed(0));
    crate::points_win::hear(window.0, WM_MOUSELEAVE, WPARAM(0), LPARAM(0));
    crate::points_win::forget_written();

    assert_eq!(pressed, Some(vec![]), "a button says nowhere it has been");
    assert_eq!(pressed_again, Some(vec![]));
    assert_eq!(moved, Some(vec![(-10.0, 4_000), (0.0, 5_000)]), "from the press on");
    assert_eq!(moved_again, Some(vec![(0.0, 5_000)]), "the same point, at the time it had");
    // The datum told last by then: the mouse's own, the pointer's passed by.
    assert_eq!(moved_on, Some(vec![(0.0, 7_000)]));
    assert_eq!(lifted, Some(vec![]));
}

// …and what is no telling of it over is a move as every other.
#[test]
fn a_mouse_s_message_where_no_pointer_told_it_is_its_own() {
    let (_driver, _turn) = driver();
    let window = AppWindow::show();
    let far: i16 = -21_000;
    let (x, y, time) = a_place_no_mouse_is_at(&window, far);
    nothing_kept();
    crate::points_win::forget_written();
    let word = |at: i32| (at as i16 as u16) as isize;
    let on_the_screen = |dx: i32| LPARAM(word(x + dx) | (word(y) << 16));
    let in_the_view = |dx: i32| LPARAM(word(i32::from(far) + dx) | (word(far.into()) << 16));
    let handed = |dx: i32| (f64::from(far) + f64::from(dx), f64::from(far));
    crate::points_win::hear_of(window.0, WM_POINTERUPDATE, WPARAM(1), on_the_screen(-40), Some(PT_MOUSE));
    taken_at(handed(-40));
    let mut kept = crate::mouse_kept::Kept::from((x - 40, y, time), 1_000);
    kept.hear(&[(x, y, time), (x - 10, y, time)], 2, 3_000);
    crate::mouse_kept::keep_from(kept);
    crate::points_win::hear(window.0, WM_MOUSEMOVE, WPARAM(0), in_the_view(0));
    let moved = taken_at(handed(0));
    // What enters tells no place over: the press after it is its own, not
    // the move there the mouse told itself.
    crate::points_win::hear(window.0, WM_MOUSEMOVE, WPARAM(0), in_the_view(0));
    crate::points_win::hear_of(window.0, WM_POINTERENTER, WPARAM(1), on_the_screen(0), Some(PT_MOUSE));
    crate::points_win::hear(window.0, WM_LBUTTONDOWN, WPARAM(1), in_the_view(0));
    let pressed = taken_at(handed(0));
    crate::points_win::hear(window.0, WM_MOUSELEAVE, WPARAM(0), LPARAM(0));
    crate::points_win::forget_written();
    assert_eq!(moved, Some(vec![(-10.0, 2_000), (0.0, 3_000)]));
    assert_eq!(pressed, Some(vec![]));
}

// What shows at the mouse's place is what it is over: a view beneath another
// window there is not — till it came over it, and then for as long as it is
// in the view's rectangle.
#[test]
fn the_mouse_is_over_the_window_that_shows_where_it_is() {
    let (_driver, _turn) = driver();
    let corner = (0, 0);
    let hidden = AppWindow::make(RUNNER, false);
    // On a desktop locked nothing shows anywhere.
    let shows = |place| Some(crate::mouse_seen::under(place)).filter(|window| !window.is_invalid());
    if let Some(shown) = shows(corner) {
        assert!(crate::mouse_seen::is_over(shown, corner, false));
    }
    assert!(!crate::mouse_seen::is_over(hidden.0, corner, false), "another shows there, or none");
    assert!(crate::mouse_seen::is_over(hidden.0, corner, true));
    for out in [(1, 0), (0, 1), (-1, 0), (0, -1)] {
        assert!(!crate::mouse_seen::is_over(hidden.0, out, true), "{out:?}");
    }
}

// A look at the mouse come over a view sends where it came from, and what it
// did there.
#[test]
fn a_look_sends_that_the_mouse_came_and_what_it_did() {
    let (_driver, _turn) = driver();
    nothing_kept();
    let none_kept = crate::mouse_kept::keeping();
    // Whatever window the mouse is over: it is asked, and not moved. A hand
    // may be moving it, so its history is of a place it is at no more.
    let looks: Vec<_> = (0..20)
        .filter_map(|_| {
            let now = crate::mouse_seen::stands()?;
            let view = Some(crate::mouse_seen::under(now.0)).filter(|view| !view.is_invalid())?;
            crate::mouse_kept::unheard();
            crate::mouse_seen::look(&mut Default::default(), view, none_kept, now);
            let sent = crate::mouse_kept::unheard();
            // Windows tells no history of a cursor a program put there.
            let read = crate::mouse_seen::read(none_kept).is_some_and(|read| read.found > 0);
            Some((((now.0.0, now.0.1, now.1), read), sent))
        })
        .collect();
    let whole = |((stood, read), sent): &((Move, bool), Vec<Sent>)| {
        let came = matches!(sent.first(), Some(Sent::Came { from, .. }) if from == stood);
        came && *read == matches!(sent.get(1), Some(Sent::Read(_)))
    };
    // A desktop locked tells no place.
    assert!(looks.is_empty() || looks.iter().any(whole), "{looks:?}");
}

// The leave was told late, and the mouse is back over the view: what it made
// there since is a line's.
#[test]
fn a_leave_told_with_the_mouse_back_over_the_view_keeps_what_was_made_since() {
    let (_driver, _turn) = driver();
    let kept_after = |view: HWND| {
        nothing_kept();
        let mut kept = crate::mouse_kept::Kept::from((0, 0, 100), 0);
        kept.moves.extend([((1, 0, 140), 40_000), ((2, 0, 150), 50_000), ((3, 0, 160), 60_000)]);
        crate::mouse_kept::keep_from(kept);
        crate::mouse_kept::leave(view, 150);
        let moves = |kept: &crate::mouse_kept::Kept| kept.moves.iter().map(|&(at, _)| at.0).collect::<Vec<_>>();
        let kept = crate::mouse_kept::hold().as_ref().map(moves);
        crate::mouse_kept::release();
        kept
    };
    // Whatever window the mouse is over: it is asked, and not moved. A hand
    // may be moving it.
    let mut came_back = Vec::new();
    for _ in 0..20 {
        let mut place = POINT::default();
        // SAFETY: a local to write.
        let told = unsafe { GetCursorPos(&mut place) }.is_ok();
        let view = crate::mouse_seen::under((place.x, place.y));
        if told && !view.is_invalid() {
            came_back.push(kept_after(view));
        }
    }
    let gone = kept_after(AppWindow::make(RUNNER, false).0);
    // A desktop locked tells no place.
    assert!(came_back.is_empty() || came_back.contains(&Some(vec![3])), "{came_back:?}");
    assert_eq!(gone, None);
}

// 🚨THE VIEW IS WATCHED WITH NO MESSAGE OF ITS OWN (mouse_seen.rs): from when
// the reader starts on it till it is gone.
#[test]
fn a_view_is_watched_for_the_mouse_till_it_is_gone() {
    let (_driver, _turn) = driver();
    let window = AppWindow::show();
    nothing_kept();
    let looks = || crate::mouse_seen::LOOKS.load(std::sync::atomic::Ordering::Relaxed);
    let before = looks();
    crate::mouse_seen::watch(window.0);
    let looked = came_within(std::time::Duration::from_secs(2), || looks() - before >= 3);
    // Whether it moved or not, and whether anything was read of it.
    let told = crate::mouse_seen::looked(crate::mouse_kept::keeping());
    let told_on = came_within(std::time::Duration::from_secs(2), || {
        crate::mouse_seen::looked(crate::mouse_kept::keeping()) > told
    });
    let of_another = crate::mouse_seen::looked(crate::mouse_kept::keeping().wrapping_add(1));
    crate::points_win::hear(window.0, WM_NCDESTROY, WPARAM(0), LPARAM(0));
    std::thread::sleep(std::time::Duration::from_millis(30));
    let gone = looks();
    std::thread::sleep(std::time::Duration::from_millis(100));
    assert!(looked, "looked at with nothing kept");
    // A desktop locked tells no place, and nothing is seen.
    let mut place = POINT::default();
    // SAFETY: a local to write.
    if unsafe { GetCursorPos(&mut place) }.is_ok() {
        assert!(told.is_some() && told_on, "each look says when it was: {told:?}");
    }
    assert_eq!(of_another, None, "and in which keeping: none looked in the next");
    assert_eq!(looks(), gone, "looked at with the view gone");
}

// …and the reader the app starts is what watches it: the Flutter view of the
// app's window, from its start till the view goes.
#[test]
fn the_reader_the_app_starts_watches_its_view() {
    let (_driver, _turn) = driver();
    let window = AppWindow::show();
    nothing_kept();
    let looks = || crate::mouse_seen::LOOKS.load(std::sync::atomic::Ordering::Relaxed);
    let before = looks();
    let with_no_view = crate::qa_pen_points_start();
    let view = window.with_a_view();
    // The app asks till it is told: which window is its own is asked again
    // after a while alone.
    let started = came_within(std::time::Duration::from_secs(5), || crate::qa_pen_points_start() == 1);
    let looked = came_within(std::time::Duration::from_secs(2), || looks() - before >= 3);
    let as_it_comes = crate::cursor_along::watches();
    crate::qa_pen_cursor_along(1);
    let along = crate::cursor_along::watches();
    // The cursor of whoever is at the machine is not the test's to put.
    let _cursor = Stood::at((0, 0));
    drop(view);
    std::thread::sleep(std::time::Duration::from_millis(30));
    let gone = looks();
    std::thread::sleep(std::time::Duration::from_millis(100));
    assert_eq!(with_no_view, 0);
    assert!(along && !as_it_comes, "the cursor goes along with a pen over it once told to");
    assert!(!crate::cursor_along::watches(), "and with none once the view is gone");
    assert!(started && looked, "started {started}, looked at {looked}");
    assert_eq!(looks(), gone, "looked at with the view gone");
}

// The receiver sends every move of the cursor, a pen's too, and none of a
// pen's messages takes any.
#[test]
fn a_pen_s_message_lets_go_of_what_the_cursor_did_with_it() {
    let (_driver, _turn) = driver();
    let window = AppWindow::show();
    let (x, y, time) = a_place_no_mouse_is_at(&window, -21_000);
    nothing_kept();
    crate::mouse_kept::keep_from(crate::mouse_kept::Kept::from((x - 20, y, time), 1_000));
    crate::mouse_kept::sent(vec![(x, y, time), (x - 10, y, time)], 2, 3_000);
    crate::points_win::hear(window.0, WM_POINTERUPDATE, WPARAM(0), LPARAM(0));
    let kept = crate::mouse_kept::hold().as_ref().map(|kept| (kept.moves.len(), kept.newest));
    crate::points_win::hear(window.0, WM_MOUSELEAVE, WPARAM(0), LPARAM(0));
    assert_eq!(kept, Some((0, (x, y, time))), "heard, let go of, and kept on from there");
}

// …and a touchpad's is no hand's on the glass: what the mouse did stays.
#[test]
fn a_touchpad_s_message_lets_go_of_nothing_the_mouse_did() {
    let (_driver, _turn) = driver();
    let window = AppWindow::show();
    let (x, y, time) = a_place_no_mouse_is_at(&window, -21_000);
    nothing_kept();
    let mut kept = crate::mouse_kept::Kept::from((x - 20, y, time), 1_000);
    kept.hear(&[(x, y, time), (x - 10, y, time)], 2, 3_000);
    crate::mouse_kept::keep_from(kept);
    crate::points_win::hear_of(window.0, WM_POINTERUPDATE, WPARAM(0), LPARAM(0), Some(PT_TOUCHPAD));
    let kept = crate::mouse_kept::hold().as_ref().map(|kept| kept.moves.len());
    crate::points_win::hear(window.0, WM_MOUSELEAVE, WPARAM(0), LPARAM(0));
    assert_eq!(kept, Some(2));
}

// The embedder asks for WM_MOUSELEAVE at a mouse's move alone: what a pen's
// message started nothing would end.
#[test]
fn a_pen_s_message_starts_no_keeping() {
    let (_driver, _turn) = driver();
    let window = AppWindow::show();
    let (x, y, time) = a_place_no_mouse_is_at(&window, -21_000);
    nothing_kept();
    crate::mouse_kept::send(Sent::Came { from: (x - 20, y, time), at: 1_000 });
    crate::mouse_kept::sent(vec![(x, y, time), (x - 20, y, time)], 2, 3_000);
    crate::points_win::hear(window.0, WM_POINTERUPDATE, WPARAM(0), LPARAM(0));
    let at_the_pen_s = crate::mouse_kept::is_kept();
    crate::points_win::hear(window.0, WM_LBUTTONDOWN, WPARAM(1), LPARAM(0));
    let read_at = crate::mouse_kept::read_at();
    crate::points_win::hear(window.0, WM_MOUSELEAVE, WPARAM(0), LPARAM(0));
    assert!(!at_the_pen_s);
    assert!(read_at.is_some_and(|at| at > 3_000), "kept from the press, what the pen did let go of");
}

// What the view hears turns the touchpad's panning (panning.rs): a pen over
// it, a pad that came, its timer — and no more once the view is gone.
#[test]
fn what_the_view_hears_turns_the_touchpad_s_panning() {
    let (_driver, _turn) = driver();
    let _pad = super::panning::one_at_a_time();
    let window = AppWindow::show();
    let hear = |message, w| crate::points_win::hear(window.0, message, WPARAM(w), LPARAM(0));
    let turned = std::rc::Rc::new(super::panning::Turned::default());
    crate::panning::forget();
    crate::panning::pads(false);
    crate::panning::watch_with(window.0, turned.clone());
    let (over, on_the_glass) = (0x0002_0007, 0x0006_0007);
    hear(WM_MOUSEMOVE, 0);
    assert!(turned.taken().is_empty(), "the mouse");
    hear(WM_POINTERENTER, over);
    assert_eq!(turned.taken(), [false], "a pen over the glass");

    // The timer it was watched with, over: the next one is the pad's.
    let mut message = MSG::default();
    hear(WM_TIMER, crate::panning::QUIET_TIMER);
    // SAFETY: this thread's window, and a local.
    while unsafe { PeekMessageW(&mut message, Some(window.0), WM_TIMER, WM_TIMER, PM_REMOVE) }.as_bool() {}
    crate::panning::pads(true);
    hear(crate::panning::told(), 0);
    let by = std::time::Instant::now() + std::time::Duration::from_secs(20);
    // SAFETY: this thread's window, and a local.
    while !unsafe { PeekMessageW(&mut message, Some(window.0), WM_TIMER, WM_TIMER, PM_REMOVE) }.as_bool() {
        assert!(std::time::Instant::now() < by, "LIVENESS: the timer it asked for");
        std::thread::yield_now();
    }
    hear(WM_TIMER, 1);
    assert!(turned.taken().is_empty(), "the embedder's own timer");
    hear(WM_POINTERUPDATE, on_the_glass);
    hear(WM_TIMER, message.wParam.0);
    assert!(turned.taken().is_empty(), "a pen on the glass");
    hear(WM_POINTERLEAVE, over);
    hear(WM_TIMER, message.wParam.0);
    assert_eq!(turned.taken(), [true], "a pad came");

    hear(WM_NCDESTROY, 0);
    assert!(!crate::panning::watches());
}

// 🚨A stop of Raw Input lets go of the pen's reports, not of the receiver:
// the Wintab drain and the mouse's history are its work too.
#[test]
fn a_raw_input_stop_leaves_the_receiver_receiving() {
    let (_driver, _turn) = driver();
    let _raw = super::raw::one_at_a_time();
    let window = AppWindow::show();
    let reads = || crate::mouse_seen::LOOKS.load(std::sync::atomic::Ordering::Relaxed);
    let started = crate::qpr_start();
    crate::qpr_stop();
    crate::points_win::hear(window.0, WM_LBUTTONDOWN, WPARAM(0), LPARAM(0));
    let from = reads();
    let read = came_within(std::time::Duration::from_secs(2), || reads() > from);
    crate::points_win::hear(window.0, WM_MOUSELEAVE, WPARAM(0), LPARAM(0));
    assert_eq!(started, 1, "LIVENESS — Raw Input listened to, and stopped");
    assert!(read, "read after the stop");
}

#[test]
fn a_mouse_message_takes_its_moves_from_what_was_kept() {
    let (_driver, _turn) = driver();
    let window = AppWindow::show();
    // The thread's message clock at now: a message taken off its queue.
    // SAFETY: the window shown, and a local.
    unsafe {
        let _ = PostMessageW(Some(window.0), WM_NULL, WPARAM(0), LPARAM(0));
        let mut message = MSG::default();
        let _ = PeekMessageW(&mut message, Some(window.0), 0, 0, PM_REMOVE);
    }
    // SAFETY: the time of the last message this thread took.
    let time = unsafe { GetMessageTime() } as u32;
    // A place no mouse is, and no other test's: the OS keeps no history of
    // it, what is kept since a message there is two moves to it, and no move
    // another test wrote in the same tick of the message clock is told alike.
    let far: i16 = -21_000;
    let mut there = POINT { x: far.into(), y: far.into() };
    // SAFETY: the window shown, and a local.
    let _ = unsafe { ClientToScreen(window.0, &mut there) };
    let mut kept = crate::mouse_kept::Kept::from((there.x - 20, there.y, time), 1_000);
    kept.hear(&[(there.x, there.y, time), (there.x - 10, there.y, time)], 2, 3_000);
    crate::mouse_kept::keep_from(kept);
    // As the first mouse message of all — nothing written before it, what
    // the tests before it wrote forgotten: every move kept is handed on
    // (`handed_on`).
    crate::points_win::forget_written();
    let word = (far as u16) as isize;
    crate::points_win::mouse(window.0, LPARAM(word | (word << 16)));
    crate::points_win::hear(window.0, WM_MOUSELEAVE, WPARAM(0), LPARAM(0));
    let at = (f64::from(far), f64::from(far));
    let points = crate::points::book().take(crate::points::Kind::Mouse, at, crate::points_win::now_micros()).expect("the message's");
    let places: Vec<f64> = points.iter().map(|point| point.x).collect();
    assert_eq!(places, [f64::from(far) - 10.0, f64::from(far)], "the move kept before it, then its own");
    let times: Vec<i64> = points.iter().map(|point| point.micros).collect();
    assert_eq!(times, [2_000, 3_000], "each at when it was heard, not its millisecond");
}

// 🚨THE RECEIVER ONLY SENDS WHAT IT READ, AND A MESSAGE HEARS IT FIRST, IN
// THE ORDER READ (pen-receive-threads-are-one): it heard into what was kept
// itself, under the lock a message takes its moves with.
#[test]
fn a_mouse_message_hears_what_the_receiver_sent_before_it_in_the_order_read() {
    let (_driver, _turn) = driver();
    let window = AppWindow::show();
    // SAFETY: the window shown, and a local.
    unsafe {
        let _ = PostMessageW(Some(window.0), WM_NULL, WPARAM(0), LPARAM(0));
        let mut message = MSG::default();
        let _ = PeekMessageW(&mut message, Some(window.0), 0, 0, PM_REMOVE);
    }
    // SAFETY: the time of the last message this thread took.
    let time = unsafe { GetMessageTime() } as u32;
    let far: i16 = -21_000;
    let mut there = POINT { x: far.into(), y: far.into() };
    // SAFETY: the window shown, and a local.
    let _ = unsafe { ClientToScreen(window.0, &mut there) };
    nothing_kept();
    crate::mouse_kept::keep_from(crate::mouse_kept::Kept::from((there.x - 20, there.y, time), 1_000));
    let at = |dx: i32| (there.x + dx, there.y, time);
    crate::mouse_kept::sent(vec![at(-10), at(-20)], 2, 2_000);
    crate::mouse_kept::sent(vec![at(0), at(-10), at(-20)], 3, 3_000);
    crate::points_win::forget_written();
    let word = (far as u16) as isize;
    crate::points_win::mouse(window.0, LPARAM(word | (word << 16)));
    crate::points_win::hear(window.0, WM_MOUSELEAVE, WPARAM(0), LPARAM(0));
    let at = (f64::from(far), f64::from(far));
    let points = crate::points::book().take(crate::points::Kind::Mouse, at, crate::points_win::now_micros()).expect("the message's");
    let places: Vec<f64> = points.iter().map(|point| point.x).collect();
    assert_eq!(places, [f64::from(far) - 10.0, f64::from(far)], "the move read before it, then its own");
    let times: Vec<i64> = points.iter().map(|point| point.micros).collect();
    assert_eq!(times, [2_000, 3_000], "each at the read that heard it");
}

#[test]
fn a_pointer_s_points_are_where_its_digitizer_has_them() {
    let (_driver, _turn) = driver();
    let window = AppWindow::show();
    let mut corner = POINT::default();
    // SAFETY: the window shown, and a local.
    let _ = unsafe { ClientToScreen(window.0, &mut corner) };
    // A hundred units of the digitizer's a pixel, from the view's corner.
    let digitizer = Digitizer {
        range: RECT { left: 0, top: 0, right: 100_000, bottom: 100_000 },
        screen: RECT { left: corner.x, top: corner.y, right: corner.x + 1000, bottom: corner.y + 1000 },
    };
    let entry = |(x, y), (across, down)| POINTER_INFO {
        pointerType: PT_TOUCH,
        ptPixelLocation: POINT { x: corner.x + x, y: corner.y + y },
        ptHimetricLocation: POINT { x: across, y: down },
        PerformanceCount: 1,
        ..POINTER_INFO::default()
    };
    let history = [entry((12, 21), (1234, 2050)), entry((10, 20), (1025, 1975)), entry((10, 20), (1025, 1500))];
    let points = crate::points_win::points_of(window.0, &history, None, Some(digitizer));
    let places: Vec<_> = points.iter().map(|point| (point.x, point.y)).collect();
    assert_eq!(places, [(10.0, 20.0), (10.25, 19.75), (12.34, 20.5)], "the oldest first");
}

#[test]
fn a_pen_s_points_are_given_the_driver_s_pressure_as_a_mouse_s_are() {
    let (driver, _turn) = driver();
    let window = AppWindow::show();
    // Each packet where the pen's points are, as the screen counts.
    let put = |time, pressure| Packet { x: -20_000, y: -20_000, ..queued(time, pressure) };
    let script = Script {
        has_pressure: true,
        pressure: axis(0, 1000),
        context: running_down(),
        ..installed(&[put(1000, 100), put(1010, 200), put(1020, 300)])
    };
    driver.play(&script);
    assert_eq!(crate::qat_open(20), 1);
    wintab::drain();
    let entry = |kind, time| POINTER_INFO {
        pointerType: kind,
        dwTime: time,
        ptPixelLocation: POINT { x: -20_000, y: -20_000 },
        PerformanceCount: 1,
        ..POINTER_INFO::default()
    };
    // The newest first, as the OS keeps a pointer's history.
    let history = [entry(PT_PEN, 1019), entry(PT_PEN, 1004), entry(PT_PEN, 900)];
    let points = crate::points_win::points_of(window.0, &history, None, None);
    let finger = crate::points_win::points_of(window.0, &[entry(PT_TOUCH, 1019)], None, None);
    crate::qat_close();
    let driven: Vec<u64> = points.iter().map(|point| pressure_of(&point.driven).to_bits()).collect();
    let want = [f64::NAN, 100.0 * (1.0 / 1000.0), 300.0 * (1.0 / 1000.0)];
    assert_eq!(driven, want.map(f64::to_bits), "the oldest first, each the packet at its place within 20 ms");
    assert!(finger[0].driven.is_none(), "a finger is not the pen");
    let asked: Vec<_> = points.iter().map(|point| point.asked).collect();
    let at = |time| Some((-20_000, -20_000, time));
    assert_eq!(asked, [at(900), at(1004), at(1019)], "asked again as the app reads them");
    assert_eq!(finger[0].asked, None);
}
