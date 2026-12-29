//! A place beneath the app's window on Android: a surface of the system's
//! compositor beneath the one Flutter draws on, which is handed buffers
//! outright (`ASurfaceTransaction`, surface_control.h — all of it API 31
//! or before, older than the oldest Android the app runs on).
//!
//! The window is the surface of Flutter's view, which the plugin hands over
//! as it comes and goes (`GpuEnginePlugin.seenThrough`): Android takes it
//! away while the app is out of sight, with whatever lies beneath it, and
//! gives another as the app comes back.

use std::ffi::{CStr, c_char, c_int, c_void};
use std::os::fd::{AsRawFd, FromRawFd, OwnedFd};
use std::ptr::NonNull;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex, MutexGuard, PoisonError};

/// ANativeWindow, AHardwareBuffer, ASurfaceControl, ASurfaceTransaction and
/// ASurfaceTransactionStats: the system's own, never looked into.
#[repr(C)]
struct Opaque {
    _none: [u8; 0],
}

/// ASURFACE_TRANSACTION_VISIBILITY_SHOW (surface_control.h).
const SHOW: i8 = 1;
/// ASURFACE_TRANSACTION_TRANSPARENCY_OPAQUE (surface_control.h).
const OPAQUE: i8 = 2;

type OnComplete = unsafe extern "C" fn(context: *mut c_void, stats: *mut Opaque);

#[link(name = "android")]
unsafe extern "C" {
    fn ANativeWindow_fromSurface(env: *mut c_void, surface: *mut c_void) -> *mut Opaque;
    fn ANativeWindow_release(window: *mut Opaque);
    fn AHardwareBuffer_acquire(buffer: *mut Opaque);
    fn AHardwareBuffer_release(buffer: *mut Opaque);
    fn ASurfaceControl_createFromWindow(parent: *mut Opaque, name: *const c_char) -> *mut Opaque;
    fn ASurfaceControl_release(control: *mut Opaque);
    fn ASurfaceTransaction_create() -> *mut Opaque;
    fn ASurfaceTransaction_delete(transaction: *mut Opaque);
    fn ASurfaceTransaction_apply(transaction: *mut Opaque);
    fn ASurfaceTransaction_setOnCommit(transaction: *mut Opaque, context: *mut c_void, then: OnComplete);
    fn ASurfaceTransaction_setOnComplete(transaction: *mut Opaque, context: *mut c_void, then: OnComplete);
    fn ASurfaceTransaction_reparent(transaction: *mut Opaque, control: *mut Opaque, parent: *mut Opaque);
    fn ASurfaceTransaction_setVisibility(transaction: *mut Opaque, control: *mut Opaque, visibility: i8);
    fn ASurfaceTransaction_setZOrder(transaction: *mut Opaque, control: *mut Opaque, order: i32);
    fn ASurfaceTransaction_setBuffer(
        transaction: *mut Opaque,
        control: *mut Opaque,
        buffer: *mut Opaque,
        acquire_fence: c_int,
    );
    fn ASurfaceTransaction_setPosition(transaction: *mut Opaque, control: *mut Opaque, x: i32, y: i32);
    fn ASurfaceTransaction_setBufferTransparency(transaction: *mut Opaque, control: *mut Opaque, transparency: i8);
    fn ASurfaceTransactionStats_getASurfaceControls(
        stats: *mut Opaque,
        controls: *mut *mut *mut Opaque,
        count: *mut usize,
    );
    fn ASurfaceTransactionStats_releaseASurfaceControls(controls: *mut *mut Opaque);
    fn ASurfaceTransactionStats_getPreviousReleaseFenceFd(stats: *mut Opaque, control: *mut Opaque) -> c_int;
}

/// What passes once the display reads a buffer no more.
pub struct Fence(OwnedFd);

impl Fence {
    pub fn passed(&self) -> bool {
        let mut asked = libc::pollfd { fd: self.0.as_raw_fd(), events: libc::POLLIN, revents: 0 };
        // SAFETY: one descriptor, live, and no wait.
        unsafe { libc::poll(&mut asked, 1, 0) != 0 }
    }
}

/// A reference of its own to an ANativeWindow.
struct Window(NonNull<Opaque>);

// SAFETY: a native window is used and let go of on any thread.
unsafe impl Send for Window {}

impl Drop for Window {
    fn drop(&mut self) {
        // SAFETY: the reference it holds, let go of once.
        unsafe { ANativeWindow_release(self.0.as_ptr()) };
    }
}

/// A reference of its own to an AHardwareBuffer.
pub struct Buffer(NonNull<Opaque>);

// SAFETY: as [`Window`]'s (hardware_buffer.h).
unsafe impl Send for Buffer {}

impl Buffer {
    /// # Safety
    /// `buffer` is a live AHardwareBuffer.
    pub unsafe fn of(buffer: NonNull<c_void>) -> Self {
        // SAFETY: the caller's word.
        unsafe { AHardwareBuffer_acquire(buffer.as_ptr().cast()) };
        Self(buffer.cast())
    }
}

impl Drop for Buffer {
    fn drop(&mut self) {
        // SAFETY: the reference it holds, let go of once.
        unsafe { AHardwareBuffer_release(self.0.as_ptr()) };
    }
}

/// What is asked of the compositor at once.
struct Transaction(NonNull<Opaque>);

impl Transaction {
    fn new() -> Option<Self> {
        // SAFETY: asked for nothing.
        NonNull::new(unsafe { ASurfaceTransaction_create() }).map(Self)
    }

    fn apply(self) {
        // SAFETY: a live transaction.
        unsafe { ASurfaceTransaction_apply(self.0.as_ptr()) };
    }
}

impl Drop for Transaction {
    fn drop(&mut self) {
        // SAFETY: live till here, and let go of once.
        unsafe { ASurfaceTransaction_delete(self.0.as_ptr()) };
    }
}

/// A surface of the compositor's beneath what a window draws.
struct Surface(NonNull<Opaque>);

// SAFETY: named in transactions from any thread, and let go of once.
unsafe impl Send for Surface {}
// SAFETY: as above; it is a name, and nothing of it is changed.
unsafe impl Sync for Surface {}

impl Surface {
    fn beneath(window: &Window) -> Option<Self> {
        const NAME: &CStr = c"beneath the app";
        // SAFETY: a live window, and a name the call copies.
        let made = unsafe { ASurfaceControl_createFromWindow(window.0.as_ptr(), NAME.as_ptr()) };
        NonNull::new(made).map(Self)
    }

    /// Off the window, whoever names it still ([`Asked`]). ⚠️Let go of alone,
    /// it is up as long as the window is (surface_control.h,
    /// ASurfaceControl_release).
    fn goes(&self) {
        if let Some(transaction) = Transaction::new() {
            // SAFETY: both live.
            unsafe { ASurfaceTransaction_reparent(transaction.0.as_ptr(), self.0.as_ptr(), std::ptr::null_mut()) };
            transaction.apply();
        }
    }
}

impl Drop for Surface {
    fn drop(&mut self) {
        // SAFETY: made by this, and let go of once.
        unsafe { ASurfaceControl_release(self.0.as_ptr()) };
    }
}

/// A picture, and where: its corner's pixel of the window's.
struct Up {
    buffer: Buffer,
    at: (i32, i32),
}

/// The app's window, and what lies beneath it.
struct App {
    window: Option<Window>,
    /// Made with the first picture put up in this window.
    surface: Option<Arc<Surface>>,
    up: Option<Up>,
    /// Whose it is: the last [`Beneath`] asked for.
    whose: u64,
}

static APP: Mutex<App> = Mutex::new(App { window: None, surface: None, up: None, whose: 0 });

static WINDOWS: AtomicU64 = AtomicU64::new(0);

/// How many windows the app had: what was put up in one that went is the
/// compositor's no more, but for the picture up last.
pub fn windows() -> u64 {
    WINDOWS.load(Ordering::Acquire)
}

fn app() -> MutexGuard<'static, App> {
    APP.lock().unwrap_or_else(PoisonError::into_inner)
}

/// Told as the compositor has a picture in its frame.
type Composed = Box<dyn FnOnce(Option<Fence>) + Send>;

/// Told as the compositor has taken a picture for its frame.
type Taken = Box<dyn FnOnce() + Send>;

/// ⚠️On a thread of the system's, as [`composed`].
///
/// # Safety
/// `asked` is a [`Taken`] boxed for this call.
unsafe extern "C" fn taken(asked: *mut c_void, _: *mut Opaque) {
    // SAFETY: the function's contract.
    let then = *unsafe { Box::from_raw(asked.cast::<Taken>()) };
    then();
}

/// Who is told of a transaction ([`composed`]).
struct Asked {
    /// Named in it, and so live till it is told of.
    surface: Arc<Surface>,
    then: Composed,
}

/// ⚠️On a thread of the system's, which tells Flutter of its own frames too:
/// nothing here waits.
///
/// # Safety
/// `asked` is an [`Asked`] handed over for this call, and `stats` are the
/// system's, live through it.
unsafe extern "C" fn composed(asked: *mut c_void, stats: *mut Opaque) {
    // SAFETY: the function's contract.
    let Asked { surface, then } = *unsafe { Box::from_raw(asked.cast::<Asked>()) };
    let mut named = std::ptr::null_mut();
    let mut count = 0;
    // SAFETY: the system's stats, and two places to write.
    unsafe { ASurfaceTransactionStats_getASurfaceControls(stats, &mut named, &mut count) };
    // ⚠️Asked of a surface the stats hold alone: of another the call ends the
    // process.
    // SAFETY: as many as it said, till they are let go of below.
    let told = !named.is_null()
        && unsafe { std::slice::from_raw_parts(named, count) }.contains(&surface.0.as_ptr());
    // SAFETY: the system's stats and a surface of theirs; the descriptor is
    // handed over, and -1 where there is none to wait for.
    let fence = match told {
        true => unsafe { ASurfaceTransactionStats_getPreviousReleaseFenceFd(stats, surface.0.as_ptr()) },
        false => -1,
    };
    if !named.is_null() {
        // SAFETY: handed over by the call above.
        unsafe { ASurfaceTransactionStats_releaseASurfaceControls(named) };
    }
    // SAFETY: a descriptor of this's own.
    then((fence >= 0).then(|| Fence(unsafe { OwnedFd::from_raw_fd(fence) })));
}

impl App {
    /// Nothing is beneath the window.
    fn is_bare(&mut self) {
        if let Some(surface) = self.surface.take() {
            surface.goes();
        }
    }

    /// The picture there is up on the window there is, `then` told once the
    /// compositor has it in its frame. Whether it was asked for.
    fn puts_up(&mut self, takes: Taken, then: Composed) -> bool {
        let (Some(window), Some(up)) = (&self.window, &self.up) else { return false };
        let first = self.surface.is_none();
        if first {
            self.surface = Surface::beneath(window).map(Arc::new);
        }
        let (Some(surface), Some(transaction)) = (self.surface.clone(), Transaction::new()) else { return false };
        let (asks, on) = (transaction.0.as_ptr(), surface.0.as_ptr());
        let (x, y) = up.at;
        let asked = Box::into_raw(Box::new(Asked { surface, then }));
        // SAFETY: a transaction, a surface and a buffer, each live; `asked`
        // is told of once.
        unsafe {
            if first {
                // Beneath what the window draws, not beside it: a surface of
                // a negative order lies below its parent
                // (SurfaceControl.Transaction.setLayer).
                ASurfaceTransaction_setZOrder(asks, on, -1);
                ASurfaceTransaction_setBufferTransparency(asks, on, OPAQUE);
                ASurfaceTransaction_setVisibility(asks, on, SHOW);
            }
            ASurfaceTransaction_setBuffer(asks, on, up.buffer.0.as_ptr(), -1);
            // 🚨PLACED, NEVER CUT: past an edge of the window's the compositor
            // leaves it out itself. ↩️It was handed the part that lies on the
            // window and the place for it (ASurfaceTransaction_setGeometry),
            // as large the one as the other, and still scaled: 🔬검증/메인PC
            // 2026-12-29, the Galaxy Tab's compositor, 2959.71 × 1847.81 of
            // its pixels over 2960 × 1848 at every zoom, 100% too — a line
            // one pixel thin lay over two (card the-canvas-is-softer-with-
            // the-stroke-beneath-the-window-on).
            ASurfaceTransaction_setPosition(asks, on, x, y);
            ASurfaceTransaction_setOnCommit(asks, Box::into_raw(Box::new(takes)).cast(), taken);
            ASurfaceTransaction_setOnComplete(asks, asked.cast(), composed);
        }
        transaction.apply();
        true
    }

    /// The app draws on `window` from here on — on none, till the next.
    ///
    /// What was beneath the last is beneath this at once: Flutter's first
    /// frame here may be the one that was up there, with its hole.
    fn draws_on(&mut self, window: Option<Window>) {
        self.is_bare();
        self.window = window;
        WINDOWS.fetch_add(1, Ordering::Release);
        self.puts_up(Box::new(|| ()), Box::new(|_| ()));
    }
}

/// A place in the app's window beneath all it draws, for pictures another
/// draws: seen where the window draws nothing, and put up in no frame of the
/// window's. The last made has it.
pub struct Beneath {
    number: u64,
}

impl Beneath {
    /// None where the app shows no window.
    pub fn the_app() -> Option<Self> {
        let mut app = app();
        app.window.as_ref()?;
        app.whose += 1;
        app.up = None;
        app.is_bare();
        Some(Self { number: app.whose })
    }

    /// `buffer`, an AHardwareBuffer drawn on by nobody any more, up
    /// from the compositor's next frame on, its corner at `at` of the
    /// window's pixels; `then` told once it is, with what passes as the one
    /// before is read no more. Whether it was asked for: while the app shows
    /// no window it is kept for the next, and nothing is told.
    pub fn puts_up(
        &self,
        buffer: Buffer,
        at: (i32, i32),
        takes: impl FnOnce() + Send + 'static,
        then: impl FnOnce(Option<Fence>) + Send + 'static,
    ) -> bool {
        let mut app = app();
        if app.whose != self.number {
            return false;
        }
        app.up = Some(Up { buffer, at });
        app.puts_up(Box::new(takes), Box::new(then))
    }
}

impl Drop for Beneath {
    fn drop(&mut self) {
        let mut app = app();
        if app.whose == self.number {
            app.up = None;
            app.is_bare();
        }
    }
}

/// Flutter's view draws on `surface` from here on, an `android.view.Surface`
/// — or, with none, on nothing till the next (`GpuEnginePlugin.seenThrough`).
///
/// # Safety
/// Called by the JVM, with the calling thread's `JNIEnv`.
#[unsafe(no_mangle)]
pub unsafe extern "system" fn Java_com_myoun_gpu_1engine_GpuEnginePlugin_drawsOn(
    env: *mut c_void,
    _class: *mut c_void,
    surface: *mut c_void,
) {
    let window = match surface.is_null() {
        true => None,
        // SAFETY: the function's contract; the window comes with a reference.
        false => NonNull::new(unsafe { ANativeWindow_fromSurface(env, surface) }).map(Window),
    };
    app().draws_on(window);
}
