//! THE ONE DOOR A NUMBER IS TOLD TO THE APP BY: every thread of the
//! engine's that tells the app's isolate something by its number — a wait
//! ended, a copy written, a kernel compiled — tells it through
//! [`Telling::tell`], and that tells no one once the app it was made for
//! has gone ([`gpu_engine_the_app_goes`]).
//!
//! 🚨★★★A LISTENER OF AN ISOLATE THAT HAS GONE ENDS THE PROCESS: the app's
//! isolate is told through a `NativeCallable.listener` (`_Told`,
//! gpu_engine.dart), and the VM deletes those as the isolate shuts down;
//! one called after that aborts — 🔬공통 2026-12-13, SDK 3.13.3 on Windows,
//! 3 of 3: 「runtime_entry.cc: 5380: error: Callback invoked after it has
//! been deleted.」 (an OS timer calling a listener 300 ms after the isolate
//! that made it exited; called while it stood, it was heard). Flutter shuts
//! the app's root isolate down as it closes whatever it keeps alive, and on
//! the desktop the VM after it (`shutdown_dart_vm_when_done`, each desktop
//! embedder) — so ⛔a native port is no way out either: `Dart_PostCObject`
//! may be called only before `Dart_Cleanup` (dart_native_api.h).
//!
//! So the app tells the engine it goes BEFORE its isolate does: each
//! platform's plugin as Flutter lets go of it — Windows calls a plugin's
//! destruction handler before it shuts the engine down
//! (`FlutterWindowsEngine::Stop`), Android a plugin's
//! `onDetachedFromEngine` before it destroys the engine (card
//! a-closing-app-waits-out-the-kernels-it-compiles-ahead, 관제 12-13 23:31
//! 「「앱이 간다」를 듣는 문은 한 곳 — 플랫폼마다 그 문에 넘기기만」).
//!
//! ⚠️What is left: an isolate that goes with no plugin let go — a debug
//! build's hot restart — is still told into, as before this door.

use std::sync::{PoisonError, RwLock};

/// What the app hands a verb to be told by: its listener's function
/// (`_Told.told`). ⛔Called through [`Self::now`]'s [`Telling`] only — the
/// function is this type's own, so no verb can call it past the door.
#[repr(transparent)]
#[derive(Clone, Copy)]
pub struct Listener(extern "C" fn(u64, bool));

impl Listener {
    /// Told by this from here on, for the app that is here now. 🚨Made as
    /// the verb is handed over, at its entry — made where its work tells,
    /// it is made for whatever app is here by then, and tells past the door.
    pub(crate) fn now(self) -> Telling {
        self.now_in(&THE_APP)
    }

    fn now_in(self, app: &'static App) -> Telling {
        Telling { to: self.0, app, made_for: app.here() }
    }

    /// A test's `to`, as the app hands its listener's.
    #[cfg(test)]
    pub(crate) const fn of(to: extern "C" fn(u64, bool)) -> Self {
        Self(to)
    }
}

/// A [`Listener`] for the app that was here as it was made ([`Listener::now`]).
#[derive(Clone, Copy)]
pub(crate) struct Telling {
    to: extern "C" fn(u64, bool),
    app: &'static App,
    made_for: u64,
}

impl Telling {
    /// Tells `number`, and whether what it stands for went well — to no one
    /// where the app it was made for has gone.
    pub(crate) fn tell(&self, number: u64, ok: bool) {
        let gone = self.app.gone.read().unwrap_or_else(PoisonError::into_inner);
        if *gone == self.made_for {
            (self.to)(number, ok);
        }
    }
}

/// How many times an app of this process has gone: the app a telling was
/// made for is still here while the count is what it was then.
struct App {
    gone: RwLock<u64>,
}

impl App {
    const fn new() -> Self {
        Self { gone: RwLock::new(0) }
    }

    fn here(&self) -> u64 {
        *self.gone.read().unwrap_or_else(PoisonError::into_inner)
    }

    /// 🚨Waits for no work, only for a telling under way — a call of a
    /// listener, which hands its number over and returns: what is still
    /// compiling goes on, and tells no one once it is through (관제 12-13
    /// 23:31 「컴파일이 끝나길 기다리지 않는다」).
    fn goes(&self) {
        *self.gone.write().unwrap_or_else(PoisonError::into_inner) += 1;
    }
}

/// The app of this process — a new one after it, on Android, in the same
/// process ([`gpu_engine_the_app_goes`]).
static THE_APP: App = App::new();

/// The app goes: nothing made for it is told from here on ([`Telling`]).
/// Called by each platform's plugin as Flutter lets go of it — before the
/// app's isolate goes.
#[unsafe(no_mangle)]
pub extern "C" fn gpu_engine_the_app_goes() {
    THE_APP.goes();
}

/// Test seam: tells `number` by `told`, through the door, `millis` after
/// this returns — from a thread of its own, as a verb's work does; false
/// where no thread could be made. What the door is for is pinned in Dart
/// (test/native/the_app_going_is_told_nothing_after_test.dart): an
/// isolate the number comes after has gone.
#[unsafe(no_mangle)]
pub extern "C" fn gpu_engine_debug_told_after(told: Listener, number: u64, millis: u32) -> bool {
    let telling = told.now();
    std::thread::Builder::new()
        .name("gpu_engine_told_after".into())
        .spawn(move || {
            std::thread::sleep(std::time::Duration::from_millis(u64::from(millis)));
            telling.tell(number, true);
        })
        .is_ok()
}

#[cfg(test)]
mod tests {
    use super::{App, Listener};
    use std::sync::Mutex;
    use std::sync::atomic::{AtomicU64, Ordering};
    use std::time::{Duration, Instant};

    /// What each test's listener heard, by the number it told.
    static HEARD: Mutex<Vec<u64>> = Mutex::new(Vec::new());

    extern "C" fn heard(number: u64, _: bool) {
        HEARD.lock().unwrap().push(number);
    }

    fn heard_of(number: u64) -> bool {
        HEARD.lock().unwrap().contains(&number)
    }

    /// An app of each test's own: THE_APP is every test's of the process.
    fn an_app() -> &'static App {
        Box::leak(Box::new(App::new()))
    }

    #[test]
    fn what_is_made_for_an_app_that_went_tells_no_one() {
        let app = an_app();
        let before = Listener::of(heard).now_in(app);
        before.tell(101, true);
        assert!(heard_of(101), "premise: told while its app is here");
        app.goes();
        before.tell(102, true);
        assert!(!heard_of(102), "told after its app went");
        let after = Listener::of(heard).now_in(app);
        after.tell(103, true);
        assert!(heard_of(103), "the app after it is told");
    }

    #[test]
    fn the_app_goes_at_once_while_its_work_goes_on() {
        static STARTED: AtomicU64 = AtomicU64::new(0);
        let app = an_app();
        let telling = Listener::of(heard).now_in(app);
        let working = std::thread::spawn(move || {
            STARTED.store(1, Ordering::SeqCst);
            std::thread::sleep(Duration::from_millis(1500));
            telling.tell(201, true);
        });
        while STARTED.load(Ordering::SeqCst) == 0 {
            std::thread::yield_now();
        }
        let began = Instant::now();
        app.goes();
        let took = began.elapsed();
        assert!(took < Duration::from_millis(200), "the app's going waited {took:?} for the work");
        working.join().unwrap();
        assert!(!heard_of(201), "the work told the app that went");
    }
}
