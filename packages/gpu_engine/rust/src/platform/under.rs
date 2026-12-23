//! The canvas's picture on a screen of the engine's own, beneath the
//! app's window: put up as the engine draws it, in no frame of Flutter's —
//! which lays nothing over it where the picture is to be seen.
//!
//! 🗣️유저 2026-12-21 (card a-stroke-trails-three-times-tvpaints): 「일단
//! 최우선항목은 선이 펜을 늦게 따라오는점이야」. A step of a stroke that waits
//! for the app's next frame waits for all that frame holds besides.
//! 🔬Main PC, 2026-12-22, twelve test suites beside it: the line ran 32.4
//! ms behind the pen on this screen, 52.3 ms in the app's own frames —
//! 14.3 and 25.1 with the machine quiet.
//!
//! What is beneath a window is asked of the system's compositor
//! (`display::Beneath`), and how a picture goes up there is each one's own:
//! copied onto a swap chain's on Windows (under/composed.rs), the surface
//! itself handed over on Android and iOS (under/handed.rs). Elsewhere there
//! is none (under/none.rs), and the picture goes up in the app's frames as
//! every other does.

#[cfg(windows)]
#[path = "under/composed.rs"]
mod screen;
#[cfg(any(target_os = "android", target_os = "ios"))]
#[path = "under/handed.rs"]
mod screen;
#[cfg(not(any(windows, target_os = "android", target_os = "ios")))]
#[path = "under/none.rs"]
mod screen;
#[cfg(any(test, target_os = "android", target_os = "ios"))]
mod reads;

pub(crate) use screen::ReadBeneath;
pub use screen::Under;
#[cfg(all(test, windows))]
pub(crate) use screen::tests;

/// Who reads a surface beneath the window where the compositor is handed none
/// of the app's: nobody.
#[cfg(not(any(target_os = "android", target_os = "ios")))]
#[derive(Default)]
pub(crate) struct NotRead;

#[cfg(not(any(target_os = "android", target_os = "ios")))]
impl NotRead {
    fn unread(&self) -> u64 {
        0
    }
}

use super::Surface;
use crate::device::{Engine, Sent, let_go_unwaited};
use crate::fail;
use crate::told::{Listener, Telling};

/// How long a side of the spot is that the window is looked through at, in
/// the picture's texels.
const SPOT: u32 = 32;

/// What was asked of the screen came to ([`Telling`]), told once whatever
/// becomes of it: false where it is given up.
struct Came {
    telling: Telling,
    number: u64,
    so: bool,
}

impl Came {
    /// ⚠️Taken whole: a closure that sets the field alone takes the field
    /// alone, and the rest is told at once.
    #[cfg(any(windows, target_os = "android", target_os = "ios"))]
    fn to(mut self, so: bool) {
        self.so = so;
    }
}

impl Drop for Came {
    fn drop(&mut self) {
        self.telling.tell(self.number, self.so);
    }
}

/// A screen of `engine`'s beneath the app's window, showing nothing yet —
/// or null, where the platform has none or the app shows no window; see the
/// last error. Let go of with [`gpu_engine_under_free`].
///
/// # Safety
/// `engine` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_under_new(engine: *const Engine) -> *mut Under {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    #[cfg(any(windows, target_os = "android", target_os = "ios"))]
    let made = match display::Beneath::the_app() {
        Some(beneath) => engine.on_thread(|| Under::new(engine, beneath)),
        None => fail("the app shows no window whose pictures lie over a screen".to_owned()),
    };
    #[cfg(not(any(windows, target_os = "android", target_os = "ios")))]
    let made: Option<Under> = fail("this platform has no screen beneath the window".to_owned());
    made.map_or(std::ptr::null_mut(), |made| engine.hands(made))
}

/// `surface`'s picture up on `under`, its corner at (`x`, `y`) of the
/// window's pixels: as it stands once what was handed over before this has
/// drawn it, and seen from the compositor's next frame on, whatever Flutter
/// draws meanwhile. Waited for by none; a failure is the next done's
/// ([`Engine::posted`]).
///
/// `surface` may be drawn on again behind this, in turn, where it is read by
/// the compositor no more ([`gpu_engine_surface_unread`]): it is handed the
/// surface itself on Android and iOS, and a copy on Windows.
///
/// `marked`, the spot read last ([`gpu_engine_under_reads`]) is a little off,
/// every other check of it: nobody sees that, and [`gpu_engine_under_look`]
/// tells it.
///
/// # Safety
/// `engine`, `under` and `surface` are live, both made on `engine` and let
/// go of on its thread behind this.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_under_show(
    engine: *const Engine,
    under: *mut Under,
    surface: *const Surface,
    x: i32,
    y: i32,
    marked: bool,
) {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    let handed = Sent((engine.clone(), under, surface));
    engine.posted(move || {
        let (engine, under, surface) = handed.taken();
        // SAFETY: live till let go of, behind this, and read by this
        // thread alone (the function's contract).
        let (under, surface) = unsafe { (&mut *under, &*surface) };
        match marked {
            true => under.show_marked(&engine, surface, (x, y)),
            false => under.show(&engine, surface, (x, y)),
        }
    });
}

/// How many times the system's compositor reads `surface` still, shown to it
/// ([`gpu_engine_under_show`]): none where it was handed a copy, or none of
/// it.
///
/// # Safety
/// `surface` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_surface_unread(surface: *const Surface) -> u64 {
    // SAFETY: the function's contract.
    unsafe { &*surface }.beneath.unread()
}

/// How many surfaces more than a screen's in the app's own frames one seen
/// beneath the window is drawn on by turns, for the compositor holds them
/// too: none where it is handed copies.
#[unsafe(no_mangle)]
pub extern "C" fn gpu_engine_under_surfaces_more() -> u32 {
    screen::SURFACES_MORE
}

/// The side of the spot the window is looked through at, in texels: how large
/// a hole the app lays over it.
#[unsafe(no_mangle)]
pub extern "C" fn gpu_engine_under_spot_side() -> u32 {
    SPOT
}

/// Reads the spot of `surface`'s picture with its corner at (`x`, `y`), to
/// be marked ([`gpu_engine_under_show`]) — and tells `told` by `number` once
/// it has: false where it could not, the spot not whole on the picture among
/// it. Waited for by none.
///
/// # Safety
/// As [`gpu_engine_under_show`]'s; `told` is one any thread may call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_under_reads(
    engine: *const Engine,
    under: *mut Under,
    surface: *const Surface,
    x: u32,
    y: u32,
    told: Listener,
    number: u64,
) {
    let came = Came { telling: told.now(), number, so: false };
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    let handed = Sent((engine.clone(), under, surface));
    engine.posted(move || {
        let (engine, under, surface) = handed.taken();
        // SAFETY: as in [`gpu_engine_under_show`].
        let (under, surface) = unsafe { (&mut *under, &*surface) };
        under.reads(&engine, surface, (x, y), came)
    });
}

/// Tells `told` by `number`, once, whether the app's window shows the spot
/// marked beneath it, as the compositor has it — false as well where that
/// is not told: something of the app's lies over it, or it is up no more.
/// Waited for by none.
///
/// The app asks it once it has laid a hole over the spot, and shows nothing
/// beneath its window till one was found: where the compositor shows none of
/// what is there, a hole is all the user would see of the canvas.
///
/// # Safety
/// As [`gpu_engine_under_show`]'s; `told` is one any thread may call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_under_look(engine: *const Engine, under: *mut Under, told: Listener, number: u64) {
    let came = Came { telling: told.now(), number, so: false };
    let handed = Sent(under);
    // SAFETY: see the function's contract.
    unsafe { &*engine }.posted(move || {
        // SAFETY: as in [`gpu_engine_under_show`].
        unsafe { &mut *handed.taken() }.look(came);
        Some(())
    });
}

/// Lets go of `under`, behind what was handed over before.
///
/// # Safety
/// `under` came from [`gpu_engine_under_new`], and is let go of once.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_under_free(under: *mut Under) {
    // SAFETY: see the function's contract.
    unsafe { let_go_unwaited(under) };
}

