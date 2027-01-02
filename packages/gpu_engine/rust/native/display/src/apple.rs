//! A place beneath the app's window on iOS and macOS: a layer of Core
//! Animation's beneath Flutter's view, which is handed pixel buffers
//! outright. The layer is the plugin's to make and to show on
//! (darwin/Classes/GpuEnginePlugin.m, `gpu_engine_beneath_*`): views are
//! UIKit's and AppKit's, on the main thread, and asked for by name, as the
//! plugin asks for the engine's.

use std::ffi::{CStr, c_void};
use std::ptr::NonNull;
use std::sync::{Arc, Mutex, OnceLock, PoisonError};

#[link(name = "CoreFoundation", kind = "framework")]
unsafe extern "C" {
    fn CFRetain(held: *const c_void) -> *const c_void;
    fn CFRelease(held: *const c_void);
}

/// The plugin's.
struct Shim {
    new: unsafe extern "C" fn() -> *mut c_void,
    show: unsafe extern "C" fn(beneath: *mut c_void, pixels: *mut c_void, x: i32, y: i32),
    is_read: unsafe extern "C" fn(pixels: *mut c_void) -> bool,
    over_lays: unsafe extern "C" fn(beneath: *mut c_void, texels: *const u8, width: u32, height: u32) -> bool,
    over_stands: unsafe extern "C" fn(beneath: *mut c_void, seen: bool, x: i32, y: i32),
    free: unsafe extern "C" fn(beneath: *mut c_void),
}

/// None in an app with no such plugin.
fn shim() -> Option<&'static Shim> {
    static SHIM: OnceLock<Option<Shim>> = OnceLock::new();
    let named = |name: &CStr| {
        // SAFETY: a name, looked up in what the process has loaded.
        NonNull::new(unsafe { libc::dlsym(libc::RTLD_DEFAULT, name.as_ptr()) })
    };
    let look_up = || {
        let (new, show) = (named(c"gpu_engine_beneath_new")?, named(c"gpu_engine_beneath_show")?);
        let (is_read, free) = (named(c"gpu_engine_beneath_is_read")?, named(c"gpu_engine_beneath_free")?);
        let (over_lays, over_stands) =
            (named(c"gpu_engine_beneath_over_lays")?, named(c"gpu_engine_beneath_over_stands")?);
        // SAFETY: the plugin's functions, of these very shapes.
        Some(unsafe {
            Shim {
                new: std::mem::transmute::<*mut c_void, unsafe extern "C" fn() -> *mut c_void>(new.as_ptr()),
                show: std::mem::transmute::<
                    *mut c_void,
                    unsafe extern "C" fn(*mut c_void, *mut c_void, i32, i32),
                >(show.as_ptr()),
                is_read: std::mem::transmute::<*mut c_void, unsafe extern "C" fn(*mut c_void) -> bool>(
                    is_read.as_ptr(),
                ),
                over_lays: std::mem::transmute::<
                    *mut c_void,
                    unsafe extern "C" fn(*mut c_void, *const u8, u32, u32) -> bool,
                >(over_lays.as_ptr()),
                over_stands: std::mem::transmute::<
                    *mut c_void,
                    unsafe extern "C" fn(*mut c_void, bool, i32, i32),
                >(over_stands.as_ptr()),
                free: std::mem::transmute::<*mut c_void, unsafe extern "C" fn(*mut c_void)>(free.as_ptr()),
            }
        })
    };
    SHIM.get_or_init(look_up).as_ref()
}

/// A reference of its own to a CVPixelBuffer.
pub struct Buffer(NonNull<c_void>);

// SAFETY: a pixel buffer is held and let go of on any thread.
unsafe impl Send for Buffer {}

impl Buffer {
    /// # Safety
    /// `pixels` is a live CVPixelBuffer.
    pub unsafe fn of(pixels: NonNull<c_void>) -> Self {
        // SAFETY: the caller's word.
        unsafe { CFRetain(pixels.as_ptr()) };
        Self(pixels)
    }
}

impl Drop for Buffer {
    fn drop(&mut self) {
        // SAFETY: the reference it holds, let go of once.
        unsafe { CFRelease(self.0.as_ptr()) };
    }
}

/// What passes once the display reads a buffer no more.
pub struct Fence(Buffer);

impl Fence {
    pub fn passed(&self) -> bool {
        // SAFETY: a live buffer.
        shim().is_none_or(|shim| !unsafe { (shim.is_read)(self.0.0.as_ptr()) })
    }
}

/// One window, for as long as the app runs: the layer stays as the app goes
/// out of sight.
pub fn windows() -> u64 {
    1
}

/// The plugin's place beneath the window, till nobody here names it.
struct Place(NonNull<c_void>);

// SAFETY: told what it shows from any thread — the picture's one at a time
// ([`Beneath::up`]), Core Animation the rest —, and let go of once; the
// plugin goes to the main thread itself.
unsafe impl Send for Place {}
// SAFETY: as above.
unsafe impl Sync for Place {}

impl Drop for Place {
    fn drop(&mut self) {
        if let Some(shim) = shim() {
            // SAFETY: the plugin's, let go of once.
            unsafe { (shim.free)(self.0.as_ptr()) };
        }
    }
}

/// A place in the app's window beneath all it draws, for pictures another
/// draws: seen where the window draws nothing, and put up in no frame of the
/// window's.
pub struct Beneath {
    place: Arc<Place>,
    up: Mutex<Option<Buffer>>,
}

impl Beneath {
    /// None where the app shows no view of Flutter's. ⚠️Asked on the main
    /// thread, which on both is Dart's (GpuEnginePlugin.m, `gTextures`).
    pub fn the_app() -> Option<Self> {
        // SAFETY: the plugin's, which answers null on another thread.
        let beneath = NonNull::new(unsafe { (shim()?.new)() })?;
        Some(Self { place: Arc::new(Place(beneath)), up: Mutex::new(None) })
    }

    /// `buffer`, a CVPixelBuffer drawn on by nobody any more, up from the
    /// display's next frame on, its corner at `at` of the window's pixels;
    /// `then` told at once, with what passes as the one before is read no
    /// more.
    pub fn puts_up(
        &self,
        buffer: Buffer,
        (x, y): (i32, i32),
        then: impl FnOnce(Option<Fence>) + Send + 'static,
    ) -> bool {
        let Some(shim) = shim() else { return false };
        let before = {
            let mut up = self.up.lock().unwrap_or_else(PoisonError::into_inner);
            // SAFETY: the plugin's, live till this is let go of, and a
            // buffer held through the call.
            unsafe { (shim.show)(self.place.0.as_ptr(), buffer.0.as_ptr(), x, y) };
            up.replace(buffer)
        };
        then(before.map(Fence));
        true
    }

    /// A place over the picture's, for a small picture that moves by itself.
    pub fn over(&self) -> Option<Over> {
        Some(Over { place: self.place.clone(), at: Mutex::new(None) })
    }
}

/// A small picture over the one beneath the app's window
/// ([`Beneath::over`]): seen through its alpha, and moved by the compositor
/// alone — in no frame of the window's, and waiting for none of the
/// picture's. On any thread.
pub struct Over {
    place: Arc<Place>,
    at: Mutex<Option<(i32, i32)>>,
}

impl Over {
    /// Shows `texels` from here on, `size` of them, four bytes each: red,
    /// green and blue times their alpha, and that.
    pub fn lays(&self, texels: &[u8], (width, height): (u32, u32)) -> bool {
        // SAFETY: the plugin's, live while it is named here; the texels are
        // copied by the call, as many as it is told.
        texels.len() == width as usize * height as usize * 4
            && shim().is_some_and(|shim| unsafe {
                (shim.over_lays)(self.place.0.as_ptr(), texels.as_ptr(), width, height)
            })
    }

    /// Its corner at `at` of the window's pixels from the display's next
    /// frame on — or, with none, not seen.
    pub fn stands(&self, at: Option<(i32, i32)>) -> bool {
        let Some(shim) = shim() else { return false };
        let mut stood = self.at.lock().unwrap_or_else(PoisonError::into_inner);
        if *stood != at {
            let (x, y) = at.unwrap_or_default();
            // SAFETY: the plugin's, live while it is named here.
            unsafe { (shim.over_stands)(self.place.0.as_ptr(), at.is_some(), x, y) };
            *stood = at;
        }
        true
    }
}

impl Drop for Over {
    fn drop(&mut self) {
        self.stands(None);
    }
}
