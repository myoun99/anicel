//! What is asked and answered, as the app's side has it — and the window put
//! up over a window of the test's own: what the app it belongs to does
//! meanwhile. ⚠️Those put real windows up and take the foreground, so none
//! runs unasked:
//! `cargo test -p file_window -- --ignored --nocapture --test-threads=1`.

use std::cell::RefCell;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex, PoisonError};
use std::thread;
use std::time::{Duration, Instant};

use windows::Win32::Foundation::{E_ACCESSDENIED, HWND, LPARAM, LRESULT, WPARAM};
use windows::Win32::System::LibraryLoader::GetModuleHandleW;
use windows::Win32::System::Threading::{AttachThreadInput, GetCurrentThreadId};
use windows::Win32::UI::Input::KeyboardAndMouse::{GetFocus, IsWindowEnabled, SetFocus};
use windows::Win32::UI::WindowsAndMessaging::{
    CreateWindowExW, DefWindowProcW, DestroyWindow, DispatchMessageW, EnumWindows, GA_ROOT, GW_OWNER, GetAncestor, GetForegroundWindow,
    GUITHREADINFO, GW_CHILD, GetGUIThreadInfo, GetMessageW, GetWindow, GetWindowThreadProcessId, IDCANCEL,
    IDOK, IsWindow, IsWindowVisible, MESSAGEBOX_RESULT, MSG, PostMessageW, RegisterClassW, SetForegroundWindow,
    SetTimer, TranslateMessage, WINDOW_EX_STYLE, WINDOW_STYLE, WM_ACTIVATE, WM_COMMAND, WM_TIMER, WNDCLASSW, WS_CHILD,
    WS_EX_NOACTIVATE, WS_OVERLAPPEDWINDOW, WS_VISIBLE,
};
use windows::core::{BOOL, HSTRING, w};

use crate::c::{FileWindowAsk, qa_file_window_forget, read, told};
use crate::win::{Answer, Ask, FileWindow, Held, Kind, answered};

fn words(of: &[&str]) -> Vec<u16> {
    of.iter().flat_map(|word| word.encode_utf16().chain([0])).collect()
}

#[test]
fn an_ask_is_read_as_the_app_wrote_it() {
    let (folder, name) = (words(&["C:\\컷"]), words(&["絵.png"]));
    let filters = words(&["", "*.png;*.jpg", "All", "*.*"]);
    let ask = FileWindowAsk {
        kind: 2,
        many: 1,
        folder: folder.as_ptr(),
        name: name.as_ptr(),
        button: std::ptr::null(),
        filters: filters.as_ptr(),
        filter_count: 2,
    };
    let read = unsafe { read(&ask) };
    assert_eq!((read.kind, read.many), (Kind::Place, true));
    assert_eq!(read.folder, Some(HSTRING::from("C:\\컷")));
    assert_eq!(read.name, Some(HSTRING::from("絵.png")));
    assert_eq!(read.button, None);
    let filter = |name: &str, patterns: &str| (HSTRING::from(name), HSTRING::from(patterns));
    assert_eq!(read.filters, [filter("", "*.png;*.jpg"), filter("All", "*.*")]);
}

#[test]
fn an_answer_is_told_with_every_path_it_has() {
    for (answer, status, filter, paths) in [
        (Answer::Cancelled, 0, 0, vec![]),
        (Answer::Failed(E_ACCESSDENIED), E_ACCESSDENIED.0, 0, vec![]),
        (
            Answer::Picked { paths: vec![HSTRING::from("C:\\컷\\a.png"), HSTRING::from("D:\\b")], filter: 2 },
            1,
            2,
            vec!["C:\\컷\\a.png", "D:\\b"],
        ),
    ] {
        let answer = told(answer);
        let read = unsafe { &*answer };
        assert_eq!((read.status, read.filter), (status, filter));
        let told = unsafe { std::slice::from_raw_parts(read.paths, read.length as usize) };
        assert_eq!(String::from_utf16(told).unwrap(), paths.join("\0"));
        unsafe { qa_file_window_forget(answer) };
    }
}

/// A window that is never shown, and takes the foreground from nobody.
fn unseen(style: WINDOW_STYLE, within: Option<HWND>) -> HWND {
    let made = unsafe {
        CreateWindowExW(WS_EX_NOACTIVATE, w!("STATIC"), w!(""), style, 0, 0, 9, 9, within, None, None, None)
    };
    made.unwrap()
}

/// Given back as its window goes, the app is pressed before it hears what was
/// picked, and may ask for another window: 🚨the first, let go of then, would
/// give it back under that one.
#[test]
fn an_app_given_back_is_not_given_back_again() {
    let app = unseen(WS_OVERLAPPEDWINDOW, None);
    let enabled = || unsafe { IsWindowEnabled(app) }.as_bool();
    let first = Held::hold(app).unwrap();
    assert!(first.disabled.give_back());
    assert!(enabled());
    let next = Held::hold(app).expect("the app's again, to be held");
    drop(first);
    assert!(!enabled(), "the next one's to let go");
    drop(next);
    assert!(enabled());
    let _ = unsafe { DestroyWindow(app) };
}

/// The app draws in a window within its own (the runner's), and that one is
/// typed into: 🚨its frame alone held, the keys pressed while the window is on
/// its way — the same shortcut again — would be the app's still.
#[test]
fn an_app_held_is_not_typed_into_and_let_go_is_again() {
    let app = unseen(WS_OVERLAPPEDWINDOW, None);
    let drawn = unseen(WS_CHILD | WS_VISIBLE, Some(app));
    let _ = unsafe { SetFocus(Some(drawn)) };
    assert_eq!(unsafe { GetFocus() }, drawn, "⛔premise: it is typed into");
    let held = Held::hold(app);
    assert!(!unsafe { IsWindowEnabled(app) }.as_bool());
    assert!(unsafe { GetFocus() }.is_invalid(), "typed into, held");
    assert!(Held::hold(app).is_none(), "held already: the first's to let go");
    drop(held);
    assert!(unsafe { IsWindowEnabled(app) }.as_bool());
    assert_eq!(unsafe { GetFocus() }, drawn, "and typed into again");
    let _ = unsafe { DestroyWindow(app) };
}

thread_local! {
    /// When the app's window had its last turn, and the longest it went
    /// without one.
    static BEAT: RefCell<Option<(Instant, Duration)>> = const { RefCell::new(None) };
}

unsafe extern "system" fn beats(window: HWND, message: u32, w: WPARAM, l: LPARAM) -> LRESULT {
    if message == WM_TIMER {
        BEAT.with_borrow_mut(|beat| {
            let now = Instant::now();
            let longest = beat.map_or(Duration::ZERO, |(last, longest)| longest.max(now - last));
            *beat = Some((now, longest));
        });
        return LRESULT(0);
    }
    if message == WM_ACTIVATE {
        // As the runner's own window does (win32_window.cpp).
        if let Ok(drawn) = unsafe { GetWindow(window, GW_CHILD) } {
            let _ = unsafe { SetFocus(Some(drawn)) };
        }
        return LRESULT(0);
    }
    unsafe { DefWindowProcW(window, message, w, l) }
}

/// A window of this thread's, in front, given a turn every ten milliseconds,
/// and typed into where it draws: a window within it, as the app's is.
fn an_app() -> HWND {
    unsafe {
        let class = w!("anicel file window test");
        RegisterClassW(&WNDCLASSW {
            lpfnWndProc: Some(beats),
            hInstance: GetModuleHandleW(None).unwrap().into(),
            lpszClassName: class,
            ..Default::default()
        });
        let window = CreateWindowExW(
            WINDOW_EX_STYLE(0), class, w!("file window test"), WS_OVERLAPPEDWINDOW | WS_VISIBLE,
            80, 80, 640, 420, None, None, None, None,
        )
        .unwrap();
        let drawn = CreateWindowExW(
            WINDOW_EX_STYLE(0), w!("STATIC"), w!(""), WS_CHILD | WS_VISIBLE,
            0, 0, 640, 420, Some(window), None, None, None,
        )
        .unwrap();
        let front = GetWindowThreadProcessId(GetForegroundWindow(), None);
        let _ = AttachThreadInput(front, GetCurrentThreadId(), true);
        let _ = SetForegroundWindow(window);
        let _ = AttachThreadInput(front, GetCurrentThreadId(), false);
        let _ = SetFocus(Some(drawn));
        BEAT.with_borrow_mut(|beat| *beat = None);
        SetTimer(Some(window), 1, 10, None);
        window
    }
}

/// The visible windows `owner` owns, the last found.
fn owned_by(owner: HWND) -> Option<HWND> {
    unsafe extern "system" fn look(window: HWND, l: LPARAM) -> BOOL {
        let sought = unsafe { &mut *(l.0 as *mut (HWND, Option<HWND>)) };
        if unsafe { GetWindow(window, GW_OWNER) } == Ok(sought.0) && unsafe { IsWindowVisible(window) }.as_bool() {
            sought.1 = Some(window);
        }
        true.into()
    }
    let mut sought = (owner, None);
    let _ = unsafe { EnumWindows(Some(look), LPARAM(&raw mut sought as isize)) };
    sought.1
}

/// Whether `window` is one of this process's.
fn is_ours(window: HWND) -> bool {
    let mut of = 0;
    unsafe { GetWindowThreadProcessId(window, Some(&raw mut of)) };
    of == std::process::id()
}

/// Whether the app of `app` is typed into: a window of it has the keys.
fn typed_into(app: HWND) -> bool {
    unsafe {
        let mut said = GUITHREADINFO { cbSize: size_of::<GUITHREADINFO>() as u32, ..Default::default() };
        let read = GetGUIThreadInfo(GetWindowThreadProcessId(app, None), &raw mut said);
        read.is_ok() && !said.hwndFocus.is_invalid() && GetAncestor(said.hwndFocus, GA_ROOT) == app
    }
}

/// What was seen from outside: when the window came up, whether the app was
/// held till then and under it, whether it was typed into till the window was
/// gone, and what stood in front, each as it came.
#[derive(Default, Debug)]
struct Seen {
    up_after: Option<Duration>,
    held_meanwhile: bool,
    held_under_it: bool,
    typed_into: bool,
    /// How long after the window was gone the app was typed into again.
    back_after: Option<Duration>,
    in_front: Vec<&'static str>,
}

/// Watches `app` from a thread of its own, and presses `button` of the
/// window it finds a second after it came up.
fn watched(app: HWND, button: MESSAGEBOX_RESULT, over: Arc<AtomicBool>) -> thread::JoinHandle<Seen> {
    let (app, started) = (app.0 as isize, Instant::now());
    thread::spawn(move || {
        let app = HWND(app as *mut _);
        let mut seen = Seen { held_meanwhile: true, ..Default::default() };
        let mut gone = None;
        let mut pressed = false;
        // Some turns past the end, for what comes to the front then.
        let mut after = 0;
        while after < 150 && started.elapsed() < Duration::from_secs(120) {
            let window = owned_by(app);
            let front = unsafe { GetForegroundWindow() };
            let name = match front {
                _ if front == app => "app",
                _ if front.is_invalid() => "none",
                // Its own on its way and as it goes too, when it is not
                // yet shown or no more.
                _ if is_ours(front) => "file window",
                _ => "another",
            };
            if seen.in_front.last() != Some(&name) {
                seen.in_front.push(name);
            }
            let held = !unsafe { IsWindowEnabled(app) }.as_bool();
            match window {
                None if seen.up_after.is_none() && started.elapsed() > Duration::from_millis(30) => {
                    seen.held_meanwhile &= held;
                }
                Some(window) => {
                    let up = *seen.up_after.get_or_insert_with(|| started.elapsed());
                    seen.held_under_it = held;
                    if !pressed && started.elapsed() > up + Duration::from_secs(1) {
                        pressed = true;
                        let _ = unsafe { PostMessageW(Some(window), WM_COMMAND, WPARAM(button.0 as usize), LPARAM(0)) };
                    }
                }
                None => {}
            }
            if seen.up_after.is_some() && window.is_none() {
                let gone = gone.get_or_insert_with(Instant::now);
                if seen.back_after.is_none() && !held && typed_into(app) {
                    seen.back_after = Some(gone.elapsed());
                }
            }
            // Till it is gone: the app in front again takes its keys back.
            if seen.up_after.is_none() || window.is_some() {
                seen.typed_into |= held && typed_into(app);
            }
            if over.load(Ordering::Relaxed) {
                after += 1;
            }
            thread::sleep(Duration::from_millis(2));
        }
        seen
    })
}

fn an_ask(folder: Option<&str>) -> Ask {
    Ask {
        kind: Kind::File,
        many: true,
        folder: folder.map(HSTRING::from),
        name: None,
        button: None,
        filters: vec![(HSTRING::from("All"), HSTRING::from("*.*"))],
    }
}

/// This thread's messages, till `done`.
fn pump(done: impl Fn() -> bool) {
    let mut message = MSG::default();
    while !done() && unsafe { GetMessageW(&mut message, None, 0, 0) }.as_bool() {
        unsafe {
            let _ = TranslateMessage(&message);
            DispatchMessageW(&message);
        }
    }
}

fn pump_for(time: Duration) {
    let started = Instant::now();
    pump(|| started.elapsed() > time);
}

fn longest_without_a_turn() -> Duration {
    BEAT.with_borrow(|beat| beat.map_or(Duration::MAX, |(last, longest)| longest.max(last.elapsed())))
}

/// The thread a window is put up on.
#[derive(Clone, Copy, PartialEq, Debug)]
enum On {
    ItsOwn,
    /// As the plugin has it: what this is held against.
    TheApps,
}

/// A window put up for `ask` and pressed at `button`: the answer, the longest
/// the app went without a turn, and what was seen from outside.
fn asked(on: On, ask: Ask, button: MESSAGEBOX_RESULT) -> (Answer, Duration, Seen) {
    let app = an_app();
    pump_for(Duration::from_millis(200));
    let over = Arc::new(AtomicBool::new(false));
    let seen = watched(app, button, over.clone());
    let folder = ask.folder.clone();
    let answer = Arc::new(Mutex::new(None));
    if on == On::TheApps {
        *answer.lock().unwrap() = Some(answered(Some(app), &ask));
    } else {
        let mut window = FileWindow::open(Some(app), ask).unwrap();
        let answering = window.answering();
        let taker = {
            let answer = answer.clone();
            thread::spawn(move || {
                let taken = answering.answer();
                // The answer on its way to the app, late.
                thread::sleep(Duration::from_millis(300));
                *answer.lock().unwrap_or_else(PoisonError::into_inner) = Some(taken);
            })
        };
        pump(|| answer.lock().unwrap().is_some());
        taker.join().unwrap();
        drop(window);
    }
    pump_for(Duration::from_millis(100));
    let longest = longest_without_a_turn();
    over.store(true, Ordering::Relaxed);
    pump(|| seen.is_finished());
    let seen = seen.join().unwrap();
    assert!(unsafe { IsWindow(Some(app)) }.as_bool());
    assert!(unsafe { IsWindowEnabled(app) }.as_bool(), "the app is let go of");
    assert_eq!(unsafe { GetFocus() }, unsafe { GetWindow(app, GW_CHILD) }.unwrap(), "and typed into where it draws");
    let _ = unsafe { DestroyWindow(app) };
    let answer = answer.lock().unwrap().take().unwrap();
    println!("{on:?}, {folder:?}: {answer:?}, longest without a turn {longest:?}, {seen:?}");
    (answer, longest, seen)
}

fn it_goes_on(folder: Option<&str>) {
    let (answer, longest, seen) = asked(On::ItsOwn, an_ask(folder), IDCANCEL);
    assert_eq!(answer, Answer::Cancelled);
    assert!(seen.up_after.is_some(), "a window came up");
    assert!(seen.held_meanwhile && seen.held_under_it, "nothing of the app is pressed meanwhile");
    assert!(!seen.typed_into, "nor typed into");
    assert!(longest < Duration::from_millis(100), "{longest:?}");
    assert!(
        seen.back_after.is_some_and(|after| after < Duration::from_millis(50)),
        "typed into as the window goes, not once it is answered: {:?}",
        seen.back_after
    );
    assert_eq!(seen.in_front, ["app", "file window", "app"], "and it is in front again after");
}

#[test]
#[ignore = "puts a window up and takes the foreground"]
fn the_app_goes_on_while_the_window_is_built() {
    it_goes_on(None);
}

/// A place that answers late: a machine no road leads to.
#[test]
#[ignore = "puts a window up and takes the foreground"]
fn the_app_goes_on_while_the_place_does_not_answer() {
    let folder = Some(r"\\10.255.255.1\nowhere");
    let (_, stood, _) = asked(On::TheApps, an_ask(folder), IDCANCEL);
    assert!(stood > Duration::from_secs(1), "⛔premise: on the app's own thread it stands: {stood:?}");
    it_goes_on(folder);
}

#[test]
#[ignore = "puts a window up and takes the foreground"]
fn a_place_picked_is_told_whole() {
    let folder = std::env::temp_dir();
    let folder = folder.to_str().unwrap().trim_end_matches('\\');
    let ask = Ask { kind: Kind::Place, name: Some(HSTRING::from("絵 컷.png")), many: false, ..an_ask(Some(folder)) };
    let (answer, longest, _) = asked(On::ItsOwn, ask, IDOK);
    let Answer::Picked { paths, filter } = answer else { panic!("{answer:?}") };
    assert_eq!(filter, 1);
    assert_eq!(paths.len(), 1);
    let path = paths[0].to_string();
    assert!(path.ends_with("\\絵 컷.png"), "{path}");
    assert!(!std::path::Path::new(&path).exists(), "asked for, and not made");
    assert!(longest < Duration::from_millis(100), "{longest:?}");
}
