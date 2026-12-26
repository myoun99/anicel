//! Windows' answers: the compositor's timing (DWM), the screens under the
//! app's window, the wait, and the compositor kept composing.
//!
//! dwmapi and dcomp are loaded the first time they are asked for: the
//! compositor's per-target statistics are Windows 11's alone, and a
//! function imported at load time that the system lacks would keep the whole
//! library — the GPU engine's, which carries this — from loading on Windows
//! 10.

use std::ffi::c_void;
use std::mem::transmute;
use std::ptr::null_mut;
use std::sync::{Arc, Mutex, OnceLock, PoisonError};

use windows::Win32::Devices::Display::{
    DISPLAYCONFIG_DEVICE_INFO_GET_SOURCE_NAME, DISPLAYCONFIG_MODE_INFO, DISPLAYCONFIG_PATH_INFO,
    DISPLAYCONFIG_SOURCE_DEVICE_NAME, DisplayConfigGetDeviceInfo, QDC_ONLY_ACTIVE_PATHS,
    QueryDisplayConfig,
};
use windows::Win32::Foundation::{
    DCOMPOSITION_ERROR_WINDOW_ALREADY_COMPOSED, ERROR_SUCCESS, FALSE, HANDLE, HWND, LPARAM, LUID, POINT, RECT, TRUE,
};
use windows::Win32::Graphics::DirectComposition::{
    COMPOSITION_FRAME_ID_COMPLETED, COMPOSITION_FRAME_ID_TYPE, COMPOSITION_FRAME_STATS,
    COMPOSITION_TARGET_ID, COMPOSITION_TARGET_STATS, IDCompositionAnimation,
    IDCompositionDesktopDevice, IDCompositionTarget, IDCompositionVisual2,
};
use windows::Win32::Graphics::Dwm::DWM_TIMING_INFO;
use windows::Win32::Graphics::Gdi::{
    BI_RGB, BITMAPINFO, BITMAPINFOHEADER, ClientToScreen, CreateCompatibleDC, CreateDIBSection,
    DIB_RGB_COLORS, DeleteDC, DeleteObject, EnumDisplayMonitors, GetMonitorInfoW, HDC, HMONITOR,
    MONITORINFO, MONITORINFOEXW, OffsetRect, SelectObject,
};
use windows::Win32::Storage::Xps::{PRINT_WINDOW_FLAGS, PW_CLIENTONLY, PrintWindow};
use windows::Win32::System::LibraryLoader::{GetProcAddress, LoadLibraryW};
use windows::Win32::System::Performance::{QueryPerformanceCounter, QueryPerformanceFrequency};
use windows::Win32::System::Threading::{
    CREATE_WAITABLE_TIMER_HIGH_RESOLUTION, CreateWaitableTimerExW, GetCurrentProcessId,
    SetWaitableTimer, TIMER_ALL_ACCESS, WaitForSingleObject,
};
use windows::Win32::UI::WindowsAndMessaging::{
    EnumWindows, FindWindowExW, GA_ROOT, GetAncestor, GetClassNameW, GetClientRect,
    GetWindowThreadProcessId, IsWindow, IsWindowVisible, PW_RENDERFULLCONTENT,
};
use windows::core::{BOOL, GUID, HRESULT, Interface, PCSTR, PCWSTR, s, w};

// Called with the whole size, as dwmapi.h declares it.
const _: () = assert!(size_of::<DWM_TIMING_INFO>() == 292);

/// The counter's ticks a second.
fn frequency() -> i64 {
    static FREQUENCY: OnceLock<i64> = OnceLock::new();
    *FREQUENCY.get_or_init(|| {
        let mut hz = 0;
        // SAFETY: a local to write.
        let _ = unsafe { QueryPerformanceFrequency(&mut hz) };
        hz
    })
}

/// Counter ticks to microseconds, the whole seconds and the remainder apart:
/// the product of the counter and a million overflows 64 bits within hours.
fn micros(ticks: i64) -> i64 {
    let hz = frequency();
    (ticks / hz) * 1_000_000 + (ticks % hz) * 1_000_000 / hz
}

pub(crate) fn now() -> i64 {
    let mut counter = 0;
    // SAFETY: a local to write.
    let _ = unsafe { QueryPerformanceCounter(&mut counter) };
    micros(counter)
}

/// `name` in the system library `dll`; None where the system has no such
/// function.
fn system_function(dll: PCWSTR, name: PCSTR) -> Option<unsafe extern "system" fn() -> isize> {
    // SAFETY: a system library by its name, and a name in it.
    let module = unsafe { LoadLibraryW(dll) }.ok()?;
    unsafe { GetProcAddress(module, name) }
}

type DwmTiming = unsafe extern "system" fn(HWND, *mut DWM_TIMING_INFO) -> HRESULT;

fn dwm_timing() -> Option<DwmTiming> {
    static TIMING: OnceLock<Option<DwmTiming>> = OnceLock::new();
    *TIMING.get_or_init(|| {
        let found = system_function(w!("dwmapi.dll"), s!("DwmGetCompositionTimingInfo"))?;
        // SAFETY: dwmapi.h's declaration.
        Some(unsafe { transmute::<unsafe extern "system" fn() -> isize, DwmTiming>(found) })
    })
}

pub(crate) fn vblank() -> Option<(i64, i64)> {
    let timing = dwm_timing()?;
    let mut info = DWM_TIMING_INFO { cbSize: size_of::<DWM_TIMING_INFO>() as u32, ..Default::default() };
    // SAFETY: the whole of a DWM_TIMING_INFO, its size in it.
    if unsafe { timing(HWND::default(), &mut info) }.is_err() {
        return None;
    }
    let (period, vblank) = (info.qpcRefreshPeriod, info.qpcVBlank);
    if period == 0 || vblank == 0 {
        return None;
    }
    Some((micros(vblank as i64), (period as f64 * 1e9 / frequency() as f64) as i64))
}

type FrameId = unsafe extern "system" fn(COMPOSITION_FRAME_ID_TYPE, *mut u64) -> HRESULT;
type Statistics = unsafe extern "system" fn(
    u64,
    *mut COMPOSITION_FRAME_STATS,
    u32,
    *mut COMPOSITION_TARGET_ID,
    *mut u32,
) -> HRESULT;
type TargetStatistics =
    unsafe extern "system" fn(u64, *const COMPOSITION_TARGET_ID, *mut COMPOSITION_TARGET_STATS) -> HRESULT;

/// dcomp's per-target statistics, all three or none — Windows 11's.
#[derive(Clone, Copy)]
struct Compositor {
    frame_id: FrameId,
    statistics: Statistics,
    target_statistics: TargetStatistics,
}

fn compositor() -> Option<Compositor> {
    static COMPOSITOR: OnceLock<Option<Compositor>> = OnceLock::new();
    *COMPOSITOR.get_or_init(|| {
        let frame_id = system_function(w!("dcomp.dll"), s!("DCompositionGetFrameId"))?;
        let statistics = system_function(w!("dcomp.dll"), s!("DCompositionGetStatistics"))?;
        let target = system_function(w!("dcomp.dll"), s!("DCompositionGetTargetStatistics"))?;
        // SAFETY: dcomp.h's declarations.
        unsafe {
            Some(Compositor {
                frame_id: transmute::<unsafe extern "system" fn() -> isize, FrameId>(frame_id),
                statistics: transmute::<unsafe extern "system" fn() -> isize, Statistics>(statistics),
                target_statistics: transmute::<unsafe extern "system" fn() -> isize, TargetStatistics>(
                    target,
                ),
            })
        }
    })
}

/// Whether this system keeps the per-target statistics a window's screens
/// are read from.
#[cfg(test)]
pub(crate) fn has_target_statistics() -> bool {
    compositor().is_some()
}

/// The app's window: the runner's (windows/runner/win32_window.cpp names its
/// class), shown, in this process.
const APP_WINDOW_CLASS: &str = "FLUTTER_RUNNER_WIN32_WINDOW";

unsafe extern "system" fn find_app_window(window: HWND, found: LPARAM) -> BOOL {
    let mut process = 0;
    let mut name = [0u16; 64];
    // SAFETY: a window the system enumerates, and locals to write.
    let length = unsafe {
        GetWindowThreadProcessId(window, Some(&mut process));
        if process != GetCurrentProcessId() || !IsWindowVisible(window).as_bool() {
            return TRUE;
        }
        GetClassNameW(window, &mut name)
    };
    if length <= 0 || !APP_WINDOW_CLASS.encode_utf16().eq(name[..length as usize].iter().copied()) {
        return TRUE;
    }
    // SAFETY: `found` is app_window's local.
    unsafe { *(found.0 as *mut HWND) = window };
    FALSE
}

/// The app's window, or None where this process shows none.
///
/// ⛔ONE FINDER FOR EVERY CRATE THAT ASKS (관제 2026-11-08 03:50,
/// connection-round-checklist H): the pen's Wintab context asks it too. The
/// pen had a finder of its own — this process's first shown window with no
/// owner, carried over from its C on 2026-07-20 with no word of who chose it
/// — which bound the context to another top-level window where one came
/// first; the runner's class is the question itself.
pub fn app_window() -> Option<HWND> {
    let mut window = HWND::default();
    // SAFETY: the callback writes `window` alone, before this returns.
    let _ = unsafe { EnumWindows(Some(find_app_window), LPARAM(&mut window as *mut HWND as isize)) };
    (!window.is_invalid()).then_some(window)
}

/// The window Flutter draws the app in: the one its engine makes inside the
/// app's (flutter_window.cc names its class) — or None where this process
/// shows none.
fn flutter_window() -> Option<HWND> {
    // SAFETY: a window of this process, and the class's name.
    unsafe { FindWindowExW(Some(app_window()?), None, w!("FLUTTERVIEW"), None) }.ok()
}

/// What the compositor shows of a window: rows from the top left, a pixel's
/// blue, green, red and a byte that says nothing.
pub struct Shown {
    pub width: u32,
    pub height: u32,
    pub pixels: Vec<u8>,
}

/// What the compositor shows where `window` — one of this process's
/// ([`Beneath::window`]) — lies, all that is beneath and over it in it:
/// whatever of the screen covers it left out. None where it is not told,
/// a window gone among them.
///
/// ⚠️The whole of it read, 33 MB of a 4K screen, and the window's own thread
/// asked before it is told: on a thread nobody waits for.
pub fn shown_of(window: isize) -> Option<Shown> {
    let window = HWND(window as *mut c_void);
    // SAFETY: a window's own numbers, into locals.
    let (whole, corner, size) = unsafe {
        // Asked of the top one: a child's alone is not told.
        let whole = GetAncestor(window, GA_ROOT);
        let (mut of_whole, mut here, mut client) = (POINT::default(), POINT::default(), RECT::default());
        (ClientToScreen(whole, &mut of_whole).as_bool() && ClientToScreen(window, &mut here).as_bool()).then_some(())?;
        GetClientRect(window, &mut client).ok()?;
        (whole, (here.x - of_whole.x, here.y - of_whole.y), (client.right, client.bottom))
    };
    let all = printed(whole)?;
    let (left, top) = (u32::try_from(corner.0).ok()?, u32::try_from(corner.1).ok()?);
    let width = u32::try_from(size.0).ok()?.min(all.width.checked_sub(left)?);
    let height = u32::try_from(size.1).ok()?.min(all.height.checked_sub(top)?);
    if (left, top, width, height) == (0, 0, all.width, all.height) {
        return Some(all);
    }
    let row = |y: u32| ((y * all.width + left) * 4) as usize..((y * all.width + left + width) * 4) as usize;
    let pixels = (top..top + height).flat_map(|y| &all.pixels[row(y)]).copied().collect();
    Some(Shown { width, height, pixels })
}

/// The client area of `window`, a top one, as the compositor has it.
fn printed(window: HWND) -> Option<Shown> {
    // SAFETY: what is made here is let go of here; the bitmap's rows are
    // read while it lives, as many as it was made with.
    unsafe {
        let mut client = RECT::default();
        GetClientRect(window, &mut client).ok()?;
        let (width, height) = (u32::try_from(client.right).ok()?, u32::try_from(client.bottom).ok()?);
        if width == 0 || height == 0 {
            return None;
        }
        let asked = BITMAPINFO {
            bmiHeader: BITMAPINFOHEADER {
                biSize: size_of::<BITMAPINFOHEADER>() as u32,
                biWidth: client.right,
                // Rows from the top.
                biHeight: -client.bottom,
                biPlanes: 1,
                biBitCount: 32,
                biCompression: BI_RGB.0,
                ..Default::default()
            },
            ..Default::default()
        };
        let onto = CreateCompatibleDC(None);
        let mut rows = null_mut();
        let made = CreateDIBSection(Some(onto), &asked, DIB_RGB_COLORS, &mut rows, None, 0);
        let shown = made.ok().and_then(|bitmap| {
            let before = SelectObject(onto, bitmap.into());
            let flags = PRINT_WINDOW_FLAGS(PW_CLIENTONLY.0 | PW_RENDERFULLCONTENT);
            let told = PrintWindow(window, onto, flags).as_bool();
            let pixels = told.then(|| {
                std::slice::from_raw_parts(rows.cast::<u8>(), (width * height * 4) as usize).to_vec()
            });
            SelectObject(onto, before);
            let _ = DeleteObject(bitmap.into());
            pixels
        });
        let _ = DeleteDC(onto);
        Some(Shown { width, height, pixels: shown? })
    }
}

/// A place in a window beneath what the window puts up on top
/// ([`Self::is_beneath`]), for a picture another draws: seen where the
/// window draws nothing, and put up in no frame of the window's.
///
/// Its picture is what is set as [`Self::visual`]'s content — a swap
/// chain, by whoever draws it —, seen once [`Self::stands`].
pub struct Beneath {
    window: HWND,
    device: IDCompositionDesktopDevice,
    target: IDCompositionTarget,
    /// What stands in the place: the picture's visual, and what lies over
    /// that ([`Self::over`]).
    all: IDCompositionVisual2,
    visual: IDCompositionVisual2,
    at: Option<(i32, i32)>,
    /// Held while the device is told of a change and commits it
    /// ([`Over`]).
    turn: Arc<Mutex<()>>,
}

// SAFETY: DirectComposition's objects are called on from any thread, and
// this is in one's hands at a time.
unsafe impl Send for Beneath {}

impl Beneath {
    /// Beneath what Flutter draws of the app — None where this process
    /// shows no app, what it draws would not lie over ([`Self::is_beneath`]),
    /// or the system has no compositor to ask.
    pub fn the_app() -> Option<Self> {
        Self::of(flutter_window()?).filter(Self::is_beneath)
    }

    /// Beneath what `window`, one of this process's, draws — where that lies
    /// over ([`Self::is_beneath`]).
    pub fn of(window: HWND) -> Option<Self> {
        let device = composition_device()?;
        // SAFETY: a window of this process's — beneath its children, where
        // the swaying visual ([`Composing`]) lies over: a window takes one
        // of each.
        let target = unsafe { device.CreateTargetForHwnd(window, false) }.ok()?;
        // SAFETY: objects of this device.
        let (all, visual) = unsafe {
            let (all, visual) = (device.CreateVisual().ok()?, device.CreateVisual().ok()?);
            all.AddVisual(&visual, false, None).ok()?;
            (all, visual)
        };
        Some(Self { window, device, target, all, visual, at: None, turn: Arc::default() })
    }

    /// A place over the picture's, for a small picture another draws that
    /// moves by itself — None where the compositor would not lay it.
    pub fn over(&self) -> Option<Over> {
        let _turn = self.turn.lock().unwrap_or_else(PoisonError::into_inner);
        // SAFETY: objects of this device.
        let visual = unsafe { self.device.CreateVisual() }.ok()?;
        Some(Over {
            device: self.device.clone(),
            all: self.all.clone(),
            under: self.visual.clone(),
            visual,
            at: Mutex::new(None),
            turn: self.turn.clone(),
        })
    }

    /// Whether what the window draws lies over it now.
    ///
    /// 🚨ASKED OF THE COMPOSITOR, NOT OF THE ENGINE BY ITS NAME (card
    /// the-whole-app-is-hidden-while-the-stroke-shows-beneath-the-window,
    /// 2026-12-25). It lays a window up from the bottom: what is drawn
    /// straight to it, this place, its children, and its one place on top.
    /// The engine we ship puts Flutter's pictures up on top (its change
    /// 0010) and this lies beneath them; Flutter's own draws them straight to
    /// the window, as ours does where that fails — and this lay over the
    /// whole of the app: 🔬검증/서피스 12-25, an app built with it, no panel,
    /// no menu and no timeline to be seen, the paper alone. So the place on
    /// top is asked for: taken, somebody's pictures are there; handed over,
    /// it was empty, and it is given back at once, nothing shown on it.
    /// ⏱️Main PC, debug: 0.8 µs taken, 40 µs empty (the middle of 200).
    pub fn is_beneath(&self) -> bool {
        // SAFETY: the window this was made on.
        let top = unsafe { self.device.CreateTargetForHwnd(self.window, true) };
        top.is_err_and(|error| error.code() == DCOMPOSITION_ERROR_WINDOW_ALREADY_COMPOSED)
    }

    /// The window it is beneath, as a number another thread can hold
    /// ([`shown_of`]).
    pub fn window(&self) -> isize {
        self.window.0 as isize
    }

    /// Whether a picture is seen there.
    pub fn is_seen(&self) -> bool {
        self.at.is_some()
    }

    /// The visual the picture is set on, live as long as this is.
    pub fn visual(&self) -> *mut c_void {
        self.visual.as_raw()
    }

    /// The picture's corner at `at`, in the window's pixels, from the
    /// compositor's next frame on — or, with none, no picture. Whether the
    /// compositor took it; nothing is asked of it where the picture stands
    /// so already.
    pub fn stands(&mut self, at: Option<(i32, i32)>) -> bool {
        if at == self.at {
            return true;
        }
        let _turn = self.turn.lock().unwrap_or_else(PoisonError::into_inner);
        // SAFETY: objects of this device, each live while it is called.
        let took = unsafe {
            let laid = match at {
                Some((x, y)) => self
                    .visual
                    .SetOffsetX2(x as f32)
                    .and_then(|()| self.visual.SetOffsetY2(y as f32))
                    .and_then(|()| self.target.SetRoot(&self.all)),
                None => self.target.SetRoot(None),
            };
            laid.and_then(|()| self.device.Commit())
        };
        if took.is_ok() {
            self.at = at;
        }
        took.is_ok()
    }
}

/// A place for a small picture over the one beneath a window
/// ([`Beneath::over`]): seen where that is, and moved by itself — by the
/// compositor alone, nothing drawn for it and no frame of the window's or of
/// the picture's waited for.
///
/// 🚨MOVED FROM ANY THREAD, WHILE THE PICTURE'S IS AT ITS OWN: the
/// compositor takes what a device was told at the commit, whoever told it,
/// and one amid another's words takes half of them — a place across and not
/// yet down. So each takes the device's turn for its words and their commit.
pub struct Over {
    device: IDCompositionDesktopDevice,
    all: IDCompositionVisual2,
    under: IDCompositionVisual2,
    visual: IDCompositionVisual2,
    at: Mutex<Option<(i32, i32)>>,
    turn: Arc<Mutex<()>>,
}

// SAFETY: DirectComposition's objects are called on from any thread, one at
// a time (`turn`).
unsafe impl Send for Over {}
// SAFETY: as above.
unsafe impl Sync for Over {}

impl Over {
    /// The visual the picture is set on, live as long as this is — shown
    /// what was set on it from the next [`Self::takes`] or [`Self::stands`]
    /// on.
    pub fn visual(&self) -> *mut c_void {
        self.visual.as_raw()
    }

    /// Has the compositor take what was set on the visual since.
    pub fn takes(&self) -> bool {
        let _turn = self.turn.lock().unwrap_or_else(PoisonError::into_inner);
        // SAFETY: a live device.
        unsafe { self.device.Commit() }.is_ok()
    }

    /// The picture's corner at `at`, in the window's pixels, from the
    /// compositor's next frame on — or, with none, no picture. Whether the
    /// compositor took it; nothing is asked of it where the picture stands
    /// so already.
    pub fn stands(&self, at: Option<(i32, i32)>) -> bool {
        let mut stood = self.at.lock().unwrap_or_else(PoisonError::into_inner);
        if *stood == at {
            return true;
        }
        let _turn = self.turn.lock().unwrap_or_else(PoisonError::into_inner);
        // SAFETY: objects of this device, each live while it is called.
        let took = unsafe {
            let laid = match (*stood, at) {
                (_, None) => self.all.RemoveVisual(&self.visual),
                (before, Some((x, y))) => self
                    .visual
                    .SetOffsetX2(x as f32)
                    .and_then(|()| self.visual.SetOffsetY2(y as f32))
                    .and_then(|()| match before {
                        Some(_) => Ok(()),
                        None => self.all.AddVisual(&self.visual, true, &self.under),
                    }),
            };
            laid.and_then(|()| self.device.Commit())
        };
        if took.is_ok() {
            *stood = at;
        }
        took.is_ok()
    }
}

impl Drop for Over {
    fn drop(&mut self) {
        self.stands(None);
    }
}

/// At most this many screens and the compositor's targets.
const MAX_TARGETS: usize = 16;

#[derive(Clone, Copy)]
struct Screen {
    adapter: LUID,
    target: u32,
    period_ns: i64,
}

/// A monitor's name as GetMonitorInfoW and the display configuration both
/// give it.
type DeviceName = [u16; 32];

unsafe extern "system" fn monitor_named(
    monitor: HMONITOR,
    _: HDC,
    _: *mut RECT,
    names: LPARAM,
) -> BOOL {
    // SAFETY: `names` is screens_under's local.
    let names = unsafe { &mut *(names.0 as *mut Vec<DeviceName>) };
    let mut info = MONITORINFOEXW::default();
    info.monitorInfo.cbSize = size_of::<MONITORINFOEXW>() as u32;
    // SAFETY: a monitor the system enumerates, and the whole of an info.
    if names.len() < MAX_TARGETS
        && unsafe { GetMonitorInfoW(monitor, &mut info as *mut MONITORINFOEXW as *mut MONITORINFO) }
            .as_bool()
    {
        names.push(info.szDevice);
    }
    TRUE
}

/// The name up to its terminating nul.
fn named(name: &DeviceName) -> &[u16] {
    &name[..name.iter().position(|&c| c == 0).unwrap_or(name.len())]
}

/// The screens under the window's CLIENT area: its outer rect stands 8 pixels
/// past a maximized window's screen, onto whatever lies beside it.
fn screens_under(window: HWND) -> Vec<Screen> {
    let mut client = RECT::default();
    let mut origin = POINT::default();
    // SAFETY: the app's window, and locals to write.
    unsafe {
        if GetClientRect(window, &mut client).is_err() || !ClientToScreen(window, &mut origin).as_bool() {
            return Vec::new();
        }
        let _ = OffsetRect(&mut client, origin.x, origin.y);
    }
    let mut names: Vec<DeviceName> = Vec::new();
    // SAFETY: the callback pushes to `names` alone, before this returns.
    let _ = unsafe {
        EnumDisplayMonitors(None, Some(&client), Some(monitor_named), LPARAM(&mut names as *mut _ as isize))
    };

    // SAFETY: plain data, all zero a valid value.
    let mut paths: [DISPLAYCONFIG_PATH_INFO; MAX_TARGETS] = unsafe { std::mem::zeroed() };
    let mut modes: [DISPLAYCONFIG_MODE_INFO; MAX_TARGETS * 2] = unsafe { std::mem::zeroed() };
    let mut path_count = MAX_TARGETS as u32;
    let mut mode_count = (MAX_TARGETS * 2) as u32;
    // SAFETY: the arrays and their lengths.
    let queried = unsafe {
        QueryDisplayConfig(
            QDC_ONLY_ACTIVE_PATHS,
            &mut path_count,
            paths.as_mut_ptr(),
            &mut mode_count,
            modes.as_mut_ptr(),
            None,
        )
    };
    if queried != ERROR_SUCCESS {
        return Vec::new();
    }
    let mut screens = Vec::new();
    for path in &paths[..path_count as usize] {
        let mut source = DISPLAYCONFIG_SOURCE_DEVICE_NAME::default();
        source.header.r#type = DISPLAYCONFIG_DEVICE_INFO_GET_SOURCE_NAME;
        source.header.size = size_of::<DISPLAYCONFIG_SOURCE_DEVICE_NAME>() as u32;
        source.header.adapterId = path.sourceInfo.adapterId;
        source.header.id = path.sourceInfo.id;
        // SAFETY: the whole of a source name, its size in its header.
        if unsafe { DisplayConfigGetDeviceInfo(&mut source.header) } != ERROR_SUCCESS.0 as i32 {
            continue;
        }
        let rate = path.targetInfo.refreshRate;
        if rate.Numerator != 0
            && names.iter().any(|name| named(name) == named(&source.viewGdiDeviceName))
        {
            screens.push(Screen {
                adapter: path.targetInfo.adapterId,
                target: path.targetInfo.id,
                period_ns: (1e9 * rate.Denominator as f64 / rate.Numerator as f64) as i64,
            });
        }
    }
    screens
}

/// Where the window lies, read at most this often: a look asks every frame,
/// and a window moves far less often than that.
const SCREENS_FRESH_US: i64 = 250_000;

fn screens_now() -> Vec<Screen> {
    static HELD: Mutex<(i64, Vec<Screen>)> = Mutex::new((0, Vec::new()));
    let now = now();
    let mut held = HELD.lock().unwrap_or_else(PoisonError::into_inner);
    if held.0 == 0 || now - held.0 >= SCREENS_FRESH_US {
        held.0 = now;
        held.1 = app_window().map_or_else(Vec::new, screens_under);
    }
    held.1.clone()
}

pub(crate) fn window_screens(max: i32) -> Vec<(i64, i64)> {
    let Some(compositor) = compositor() else {
        return Vec::new();
    };
    let screens = screens_now();
    let mut frame = 0;
    let mut stats = COMPOSITION_FRAME_STATS::default();
    let mut ids = [COMPOSITION_TARGET_ID::default(); MAX_TARGETS];
    let mut id_count = 0;
    // SAFETY: locals to write, and the array with its length.
    if screens.is_empty()
        || unsafe { (compositor.frame_id)(COMPOSITION_FRAME_ID_COMPLETED, &mut frame) }.is_err()
        || unsafe {
            (compositor.statistics)(frame, &mut stats, MAX_TARGETS as u32, ids.as_mut_ptr(), &mut id_count)
        }
        .is_err()
    {
        return Vec::new();
    }
    let ids = &ids[..(id_count as usize).min(MAX_TARGETS)];
    let mut answered = Vec::new();
    for screen in &screens {
        if answered.len() as i64 >= i64::from(max) {
            break;
        }
        for id in ids {
            if id.vidPnTargetId != screen.target
                || id.displayAdapterLuid.LowPart != screen.adapter.LowPart
                || id.displayAdapterLuid.HighPart != screen.adapter.HighPart
            {
                continue;
            }
            let mut target = COMPOSITION_TARGET_STATS::default();
            // SAFETY: an id the compositor gave, and a local to write.
            if unsafe { (compositor.target_statistics)(frame, id, &mut target) }.is_err()
                || target.presentedStats.time == 0
            {
                continue;
            }
            // 🚨THE MODE'S PERIOD, NOT THE LAST REFRESH'S (2026-11-02): a screen
            // that stretches a refresh for a late picture says so in
            // vblankDuration — 16.68ms, then 18.6 — and a grid laid at 18.6 is
            // off by two milliseconds a refresh.
            answered.push((micros(target.presentedStats.time as i64), screen.period_ns));
            break;
        }
    }
    answered
}

/// The timer the wait sleeps on: high-resolution where the system has one
/// (Windows 10 1803 on), the plain one otherwise — it only wakes coarser,
/// and the spin at the end takes up the rest. Held as its address: a handle
/// is not shared between threads by type, and this one is the process's.
fn timer() -> Option<HANDLE> {
    static TIMER: OnceLock<usize> = OnceLock::new();
    let held = *TIMER.get_or_init(|| {
        let access = TIMER_ALL_ACCESS.0;
        // SAFETY: an unnamed timer with no attributes.
        unsafe {
            CreateWaitableTimerExW(None, PCWSTR::null(), CREATE_WAITABLE_TIMER_HIGH_RESOLUTION, access)
                .or_else(|_| CreateWaitableTimerExW(None, PCWSTR::null(), 0, access))
        }
        .map_or(0, |timer| timer.0 as usize)
    });
    (held != 0).then_some(HANDLE(held as *mut c_void))
}

pub(crate) fn wait_until(deadline_us: i64) {
    const SPIN_US: i64 = 500;
    let sleep_us = deadline_us - SPIN_US - now();
    if sleep_us > 0
        && let Some(timer) = timer()
    {
        // Relative due times are negative, in 100ns units.
        let due = -sleep_us * 10;
        // SAFETY: the process's timer, and a local due time.
        unsafe {
            if SetWaitableTimer(timer, &due, 0, None, None, false).is_ok() {
                WaitForSingleObject(timer, (sleep_us / 1000 + 2) as u32);
            }
        }
    }
    while now() < deadline_us {
        std::hint::spin_loop();
    }
}

type CreateDevice = unsafe extern "system" fn(*mut c_void, *const GUID, *mut *mut c_void) -> HRESULT;

fn create_device() -> Option<CreateDevice> {
    static CREATE: OnceLock<Option<CreateDevice>> = OnceLock::new();
    *CREATE.get_or_init(|| {
        let found = system_function(w!("dcomp.dll"), s!("DCompositionCreateDevice2"))?;
        // SAFETY: dcomp.h's declaration.
        Some(unsafe { transmute::<unsafe extern "system" fn() -> isize, CreateDevice>(found) })
    })
}

/// The compositor kept composing on every vblank while a clock runs — what
/// lands a clock's frame on the glass on the same vblank after the one it
/// claimed, every time (the app's PresentPacing).
///
/// 🚨WINDOWS' COMPOSITOR COMPOSES ON DEMAND (measured 2026-10-13 on a 144Hz
/// screen, the compositor's own per-frame statistics against the vblank a
/// frame claimed): a composition frame reaches the glass on the second
/// vblank after it STARTS, and an idle compositor starts one the moment a
/// picture is handed to it, a busy one only at the next vblank. So the same
/// hand-off reached the glass two vblanks on or three, as the rest of the
/// desktop happened to keep the compositor idle or busy — 39-47 film frames
/// in a hundred a refresh off their neighbours. A compositor that is never
/// idle takes every picture at the vblank after it is handed over: one
/// visual with nothing in it, swaying forever on a composition target of the
/// app's own window, gives it a change to show at every vblank and nothing
/// to see.
/// 🔬A flip-model test window handed over 0.5-5.5ms past a vblank: on the
/// glass three vblanks on, 100 in a hundred, with a swaying visual of any
/// window of any process on the screen; 45-56 in a hundred off without.
///
/// Released in this order: the sway, the visual, the target, the device.
///
/// ⛔MADE ONCE, NOT AT EVERY CLOCK'S START: it is kept, the visual taken off
/// its target while the compositor rests ([rest]) and put back on as a clock
/// starts ([sway]), till the window it was made on is gone. 🔬Made anew at
/// each start, a run started in place spent 55% of its first frame's 6-8ms
/// here (main PC, profile, 2026-12-12 — card playback-start-frame-is-heavy):
/// a device, a target and a visual, each a trip to the compositor. On the
/// Surface Pro 11, 0.6-3.1ms to make it; 25-46µs to put it back on, which
/// a start asked while composing does again rather than keep a flag.
struct Composing {
    _sway: IDCompositionAnimation,
    visual: IDCompositionVisual2,
    target: IDCompositionTarget,
    device: IDCompositionDesktopDevice,
    /// The app's window the target is of.
    window: HWND,
}

// SAFETY: one process-wide set, asked from one thread at a time behind
// COMPOSING's lock.
unsafe impl Send for Composing {}

static COMPOSING: Mutex<Option<Composing>> = Mutex::new(None);

/// How many sets this process has made ([start]): what the tests hold the
/// keeping to.
#[cfg(test)]
pub(crate) static MADE: std::sync::atomic::AtomicUsize = std::sync::atomic::AtomicUsize::new(0);

/// Takes the swaying visual off the target, so the compositor rests.
fn rest(target: &IDCompositionTarget, device: &IDCompositionDesktopDevice) {
    // SAFETY: a live target and its device.
    unsafe {
        let _ = target.SetRoot(None);
        let _ = device.Commit();
    }
}

/// Puts the swaying visual back on its target: whether the compositor is
/// kept composing again — not where the window it was made on is gone.
fn sway(kept: &Composing) -> bool {
    // SAFETY: a handle asked of, live or not; objects of one device, live
    // while kept.
    unsafe {
        IsWindow(Some(kept.window)).as_bool()
            && kept.target.SetRoot(&kept.visual).is_ok()
            && kept.device.Commit().is_ok()
    }
}

/// A device of the compositor's, whose visuals show what is handed them and
/// draw nothing of their own: no rendering device stands behind it — or
/// None where the system has no compositor to ask (before Windows 8.1).
fn composition_device() -> Option<IDCompositionDesktopDevice> {
    let create = create_device()?;
    let mut raw = null_mut();
    // SAFETY: dcomp.h's contract — a device of the interface asked for.
    unsafe { create(null_mut(), &IDCompositionDesktopDevice::IID, &mut raw) }.ok().ok()?;
    // SAFETY: what the call above handed over, owned from here.
    Some(unsafe { IDCompositionDesktopDevice::from_raw(raw) })
}

fn start() -> Option<Composing> {
    let window = app_window()?;
    let device = composition_device()?;
    // SAFETY: the app's window, in this process.
    let target = unsafe { device.CreateTargetForHwnd(window, true) }.ok()?;
    // SAFETY: objects of this device, each live while it is called.
    let built = unsafe {
        (|| {
            let visual = device.CreateVisual()?;
            let sway = device.CreateAnimation()?;
            sway.AddSinusoidal(0.0, 0.0, 1.0, 31.0, 0.0)?;
            visual.SetOffsetX(&sway)?;
            target.SetRoot(&visual)?;
            device.Commit()?;
            windows::core::Result::Ok((visual, sway))
        })()
    };
    match built {
        Ok((visual, sway)) => {
            #[cfg(test)]
            MADE.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
            Some(Composing { _sway: sway, visual, target, device, window })
        }
        Err(_) => {
            rest(&target, &device);
            None
        }
    }
}

pub(crate) fn compose(on: bool) -> bool {
    let mut composing = COMPOSING.lock().unwrap_or_else(PoisonError::into_inner);
    if !on {
        if let Some(kept) = composing.as_ref() {
            rest(&kept.target, &kept.device);
        }
        return false;
    }
    if composing.as_ref().is_some_and(sway) {
        return true;
    }
    // None kept, or the one kept is of a window gone: made anew, the old
    // one let go first.
    *composing = None;
    *composing = start();
    composing.is_some()
}
