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
//! Windows alone: what is beneath a window is asked of its compositor
//! (`display::Beneath`). Elsewhere there is none, and the picture goes up
//! in the app's frames as every other does.

#[cfg(windows)]
use std::{
    sync::{Arc, Mutex, PoisonError},
    time::Duration,
};

use super::Surface;
#[cfg(windows)]
use super::surface_format;
use crate::device::{Encoding, Engine, Sent, let_go_unwaited};
use crate::fail;
#[cfg(windows)]
use crate::kernels::composite::drawn::Floor;
use crate::kernels::composite::{Paint, paint_of};
use crate::told::{Listener, Telling};

/// How long a side of the spot is that the window is looked through at, in
/// the picture's texels.
const SPOT: u32 = 32;

/// And one of the checks it is marked by.
#[cfg(windows)]
const CHECK: u32 = 8;

/// How far every other check of the spot is off the picture, a channel: seen
/// by no one, and told by whoever reads the window's pixels.
#[cfg(windows)]
const MARK: u8 = 3;

/// How long a look leaves the compositor to show what it was handed: some
/// frames of a 60 Hz screen's.
#[cfg(windows)]
const TILL_COMPOSED: Duration = Duration::from_millis(50);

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
    #[cfg(windows)]
    fn to(mut self, so: bool) {
        self.so = so;
    }
}

impl Drop for Came {
    fn drop(&mut self) {
        self.telling.tell(self.number, self.so);
    }
}

/// The spot of a picture the window is looked through at, as it is put up
/// beneath: its texels, every other check of them [`MARK`]ed.
///
/// 🚨MARKED, NOT AS THE PICTURE IS: the hole over it is not known to be
/// shown yet, and what Flutter draws there else is the picture itself. And
/// one colour — what a hole over nothing shows, 🔬2026-12-23 white in the
/// app and black in a window of a test's — is never two checks' at once.
#[cfg(windows)]
#[derive(Clone)]
struct Spot {
    /// Its corner on the picture.
    corner: (u32, u32),
    texels: Vec<u8>,
    /// Whether a texel's first channel is its blue, as the window's is.
    blue_first: bool,
}

#[cfg(windows)]
impl Spot {
    fn marked(corner: (u32, u32), mut texels: Vec<u8>, blue_first: bool) -> Self {
        for (n, texel) in texels.chunks_exact_mut(4).enumerate() {
            let (x, y) = (n as u32 % SPOT, n as u32 / SPOT);
            if (x / CHECK + y / CHECK) % 2 == 0 {
                for value in &mut texel[..3] {
                    *value = if *value < 128 { *value + MARK } else { *value - MARK };
                }
            }
        }
        Self { corner, texels, blue_first }
    }

    /// Whether `shown` has it, the picture's corner at `at` of the window's
    /// pixels: three quarters of it, for a brush's cursor may lie over the
    /// rest — more than the half the picture itself has of it, or one colour.
    fn is_in(&self, shown: &display::Shown, at: (i32, i32)) -> bool {
        let is = |(n, texel): &(usize, &[u8])| {
            let (x, y) = (*n as u32 % SPOT + self.corner.0, *n as u32 / SPOT + self.corner.1);
            let x = u32::try_from(at.0 + x as i32).ok().filter(|x| *x < shown.width);
            let y = u32::try_from(at.1 + y as i32).ok().filter(|y| *y < shown.height);
            let (Some(x), Some(y)) = (x, y) else { return false };
            let pixel = &shown.pixels[(y * shown.width + x) as usize * 4..][..3];
            (0..3).all(|channel| {
                pixel[if self.blue_first { channel } else { 2 - channel }].abs_diff(texel[channel]) <= 1
            })
        };
        self.texels.chunks_exact(4).enumerate().filter(is).count() * 4 >= self.texels.len() / 4 * 3
    }
}

/// How many pictures a screen holds: the one that is seen, the one that
/// waits for the compositor's next frame, and the one being drawn on — so
/// that one drawn before the last was seen goes up in its place, waiting
/// for nothing.
#[cfg(windows)]
const PICTURES: u32 = 3;

/// A screen beneath the app's window ([`gpu_engine_under_new`]).
#[cfg(windows)]
pub struct Under {
    /// Let go of before the place it stands in is ([`Self::beneath`]).
    screen: wgpu::Surface<'static>,
    beneath: display::Beneath,
    /// The picture it was last made for, as large and stored alike.
    made_for: Option<(wgpu::Extent3d, wgpu::TextureFormat)>,
    /// What lies under a picture there, by the format it is drawn on.
    floor: (wgpu::TextureFormat, Floor),
    /// The spot it is looked for by, once read off a picture
    /// ([`Self::reads`]).
    spot: Arc<Mutex<Option<Spot>>>,
    /// Where the picture with that spot marked was put up, till another is.
    marked: Option<(Spot, (i32, i32))>,
}

#[cfg(windows)]
impl Under {
    fn new(engine: &Engine, beneath: display::Beneath) -> Option<Self> {
        let target = wgpu::SurfaceTargetUnsafe::CompositionVisual(beneath.visual());
        // SAFETY: a live visual, which the surface takes a hold of its own on.
        match unsafe { engine.instance.create_surface_unsafe(target) } {
            // The app's own surfaces are of this format (`Surface`): compiled
            // before a picture is shown, whose hole is laid at once.
            Ok(screen) => {
                let format = surface_format(true);
                let floor = (format, Floor::onto(engine, format));
                Some(Self { screen, beneath, made_for: None, floor, spot: Arc::default(), marked: None })
            }
            Err(error) => fail(format!("no screen beneath the window: {error}")),
        }
    }

    /// `picture` laid on the screen's next one, whole, over `floor`.
    ///
    /// 🚨THE FLOOR IS LAID HERE, AND NOT SEEN THROUGH A PICTURE: nothing of
    /// Flutter's lies beneath the app's window. What it lays under the
    /// canvas is the floor (`StageFloorPainter`), and the hole takes that
    /// away with the canvas's own texture. ↩️The picture went up alone, as
    /// one nothing is seen through: black wherever it shows its floor — past
    /// the pasteboard, through a pasteboard or a paper in part, and where a
    /// backdrop is absent (유저 2026-12-23: 「줌인/아웃하면 페이스트보드 밖?
    /// 배경쪽이 밝아졋다가 선 그리기 시작하면 다시 정상적으로 돌아와」).
    ///
    /// None where it would lie over the window: asked at each, for Flutter
    /// may make its surface again while the app runs.
    fn laid(&mut self, engine: &Engine, picture: &wgpu::Texture, floor: Paint) -> Option<wgpu::SurfaceTexture> {
        if !self.beneath.is_beneath() {
            self.stands(None)?;
            return fail("the screen would lie over the app's window, not beneath it".to_owned());
        }
        let asked = (picture.size(), picture.format());
        if self.made_for != Some(asked) {
            self.screen.configure(&engine.device(), &wgpu::SurfaceConfiguration {
                usage: wgpu::TextureUsages::COPY_DST
                    | wgpu::TextureUsages::COPY_SRC
                    | wgpu::TextureUsages::RENDER_ATTACHMENT,
                format: asked.1,
                color_space: wgpu::SurfaceColorSpace::Srgb,
                width: asked.0.width,
                height: asked.0.height,
                present_mode: wgpu::PresentMode::Mailbox,
                desired_maximum_frame_latency: PICTURES - 1,
                // Nothing is seen through a picture on its floor.
                alpha_mode: wgpu::CompositeAlphaMode::Opaque,
                view_formats: Vec::new(),
            });
            self.made_for = Some(asked);
        }
        use wgpu::CurrentSurfaceTexture::{Success, Suboptimal};
        let next = match self.screen.get_current_texture() {
            Success(next) | Suboptimal(next) => next,
            none => return fail(format!("the screen beneath the window has no picture to draw on: {none:?}")),
        };
        // With what drew the picture, in one submit ([`Encoding`]).
        let mut encoding = Encoding::new(engine);
        encoding.encoder().copy_texture_to_texture(picture.as_image_copy(), next.texture.as_image_copy(), asked.0);
        if self.floor.0 != asked.1 {
            self.floor = (asked.1, Floor::onto(engine, asked.1));
        }
        self.floor.1.lie_under(&mut encoding, &next.texture, floor)?;
        encoding.submit();
        Some(next)
    }

    /// `picture` up on the screen over `floor`, its corner at `at` of the
    /// window's pixels.
    fn show(&mut self, engine: &Engine, picture: &wgpu::Texture, floor: Paint, at: (i32, i32)) -> Option<()> {
        let laid = self.laid(engine, picture, floor)?;
        engine.queue.puts_up(laid);
        self.marked = None;
        self.stands(Some(at))
    }

    /// Reads the spot at `corner` off `picture` on `floor`, for
    /// [`Self::show_marked`], and tells `came` once it has: waited for by
    /// none. ⚠️Read off this screen, laid as [`Self::show`] lays it: what the
    /// mark is off is what a hole over it is to show, the floor with it.
    fn reads(
        &mut self,
        engine: &Engine,
        picture: &wgpu::Texture,
        floor: Paint,
        corner: (u32, u32),
        came: Came,
    ) -> Option<()> {
        let (width, height) = (picture.width(), picture.height());
        if corner.0.saturating_add(SPOT) > width || corner.1.saturating_add(SPOT) > height {
            return Some(());
        }
        let laid = self.laid(engine, picture, floor)?;
        let padded = (SPOT * 4).next_multiple_of(wgpu::COPY_BYTES_PER_ROW_ALIGNMENT);
        let buffer = engine.device().create_buffer(&wgpu::BufferDescriptor {
            label: Some("the spot the window is looked through at"),
            size: u64::from(padded * SPOT),
            usage: wgpu::BufferUsages::COPY_DST | wgpu::BufferUsages::COPY_SRC,
            mapped_at_creation: false,
        });
        let mut encoder = engine.device().create_command_encoder(&wgpu::CommandEncoderDescriptor::default());
        encoder.copy_texture_to_buffer(
            wgpu::TexelCopyTextureInfo {
                origin: wgpu::Origin3d { x: corner.0, y: corner.1, z: 0 },
                ..laid.texture.as_image_copy()
            },
            wgpu::TexelCopyBufferInfo {
                buffer: &buffer,
                layout: wgpu::TexelCopyBufferLayout { offset: 0, bytes_per_row: Some(padded), rows_per_image: None },
            },
            wgpu::Extent3d { width: SPOT, height: SPOT, depth_or_array_layers: 1 },
        );
        engine.queue.submit([encoder.finish()]);
        // Seen by no one: Flutter shows the very picture over it.
        engine.queue.puts_up(laid);
        let spot = self.spot.clone();
        let blue_first = picture.format() == wgpu::TextureFormat::Bgra8Unorm;
        engine.read_buffer_then(&buffer, move |read| {
            let Some(read) = read else { return came.to(false) };
            let rows = read.chunks_exact(padded as usize).flat_map(|row| &row[..(SPOT * 4) as usize]);
            let marked = Spot::marked(corner, rows.copied().collect(), blue_first);
            *spot.lock().unwrap_or_else(PoisonError::into_inner) = Some(marked);
            came.to(true);
        });
        Some(())
    }

    /// `picture` up as [`Self::show`] has it, the spot read last marked —
    /// for a look to find ([`Self::look`]).
    fn show_marked(
        &mut self,
        engine: &Engine,
        picture: &wgpu::Texture,
        floor: Paint,
        at: (i32, i32),
    ) -> Option<()> {
        let Some(spot) = self.spot.lock().unwrap_or_else(PoisonError::into_inner).take() else {
            return fail("no spot was read to mark");
        };
        let laid = self.laid(engine, picture, floor)?;
        engine.queue.write_texture(
            wgpu::TexelCopyTextureInfo {
                origin: wgpu::Origin3d { x: spot.corner.0, y: spot.corner.1, z: 0 },
                ..laid.texture.as_image_copy()
            },
            &spot.texels,
            wgpu::TexelCopyBufferLayout { offset: 0, bytes_per_row: Some(SPOT * 4), rows_per_image: None },
            wgpu::Extent3d { width: SPOT, height: SPOT, depth_or_array_layers: 1 },
        );
        // Written at the head of a submit, behind the copy's.
        engine.queue.submit([]);
        engine.queue.puts_up(laid);
        self.marked = Some((spot, at));
        self.stands(Some(at))
    }

    /// Tells `came` whether the window shows the spot marked
    /// ([`Self::show_marked`]): read off it on a thread of its own.
    fn look(&mut self, came: Came) {
        let Some((spot, at)) = self.marked.clone() else { return };
        let window = self.beneath.window();
        std::thread::spawn(move || {
            std::thread::sleep(TILL_COMPOSED);
            came.to(display::shown_of(window).is_some_and(|shown| spot.is_in(&shown, at)));
        });
    }

    fn stands(&mut self, at: Option<(i32, i32)>) -> Option<()> {
        match self.beneath.stands(at) {
            true => Some(()),
            false => fail("the compositor did not take the screen beneath the window".to_owned()),
        }
    }
}

/// Elsewhere there is no screen beneath the window, and none is made.
#[cfg(not(windows))]
pub enum Under {}

#[cfg(not(windows))]
impl Under {
    fn show(&mut self, _: &Engine, _: &wgpu::Texture, _: Paint, _: (i32, i32)) -> Option<()> {
        match *self {}
    }

    fn show_marked(&mut self, _: &Engine, _: &wgpu::Texture, _: Paint, _: (i32, i32)) -> Option<()> {
        match *self {}
    }

    fn reads(&mut self, _: &Engine, _: &wgpu::Texture, _: Paint, _: (u32, u32), _: Came) -> Option<()> {
        match *self {}
    }

    fn look(&mut self, _: Came) {
        match *self {}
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
    #[cfg(windows)]
    let made = match display::Beneath::the_app() {
        Some(beneath) => engine.on_thread(|| Under::new(engine, beneath)),
        None => fail("the app shows no window whose pictures lie over a screen".to_owned()),
    };
    #[cfg(not(windows))]
    let made: Option<Under> = fail("this platform has no screen beneath the window".to_owned());
    made.map_or(std::ptr::null_mut(), |made| engine.hands(made))
}

/// `surface`'s picture up on `under`, its corner at (`x`, `y`) of the
/// window's pixels, over the floor `light`, `dark`, `cell`, `origin_x` and
/// `origin_y` say ([`paint_of`]): copied whole as it stands once what was
/// handed over before this has drawn it, and seen from the compositor's next
/// frame on, whatever Flutter draws meanwhile. `surface` may be drawn on again
/// behind this, in turn. Waited for by none; a failure is the next done's
/// ([`Engine::posted`]).
///
/// `marked`, the spot read last ([`gpu_engine_under_reads`]) is a little off,
/// every other check of it: nobody sees that, and [`gpu_engine_under_look`]
/// tells it.
///
/// # Safety
/// `engine`, `under` and `surface` are live, both made on `engine` and let
/// go of on its thread behind this.
#[unsafe(no_mangle)]
#[allow(clippy::too_many_arguments)]
pub unsafe extern "C" fn gpu_engine_under_show(
    engine: *const Engine,
    under: *mut Under,
    surface: *const Surface,
    x: i32,
    y: i32,
    light: u32,
    dark: u32,
    cell: i32,
    origin_x: i32,
    origin_y: i32,
    marked: bool,
) {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    let floor = paint_of(light, dark, cell, [origin_x, origin_y]);
    let handed = Sent((engine.clone(), under, surface));
    engine.posted(move || {
        let (engine, under, surface) = handed.taken();
        // SAFETY: live till let go of, behind this, and read by this
        // thread alone (the function's contract).
        let (under, surface) = unsafe { (&mut *under, &*surface) };
        match marked {
            true => under.show_marked(&engine, &surface.texture, floor, (x, y)),
            false => under.show(&engine, &surface.texture, floor, (x, y)),
        }
    });
}

/// The side of the spot the window is looked through at, in texels: how large
/// a hole the app lays over it.
#[unsafe(no_mangle)]
pub extern "C" fn gpu_engine_under_spot_side() -> u32 {
    SPOT
}

/// Reads the spot of `surface`'s picture with its corner at (`x`, `y`), on
/// the floor [`gpu_engine_under_show`] is told of, to be marked there — and
/// tells `told` by `number` once it has: false where it could not, the spot
/// not whole on the picture among it. Waited for by none.
///
/// # Safety
/// As [`gpu_engine_under_show`]'s; `told` is one any thread may call.
#[unsafe(no_mangle)]
#[allow(clippy::too_many_arguments)]
pub unsafe extern "C" fn gpu_engine_under_reads(
    engine: *const Engine,
    under: *mut Under,
    surface: *const Surface,
    x: u32,
    y: u32,
    light: u32,
    dark: u32,
    cell: i32,
    origin_x: i32,
    origin_y: i32,
    told: Listener,
    number: u64,
) {
    let came = Came { telling: told.now(), number, so: false };
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    let floor = paint_of(light, dark, cell, [origin_x, origin_y]);
    let handed = Sent((engine.clone(), under, surface));
    engine.posted(move || {
        let (engine, under, surface) = handed.taken();
        // SAFETY: as in [`gpu_engine_under_show`].
        let (under, surface) = unsafe { (&mut *under, &*surface) };
        under.reads(&engine, &surface.texture, floor, (x, y), came)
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

#[cfg(all(test, windows))]
pub(crate) mod tests {
    use std::sync::Mutex;
    use std::time::{Duration, Instant};

    use windows::Win32::Foundation::{COLORREF, HWND, LPARAM, LRESULT, TRUE, WPARAM};
    use windows::Win32::Graphics::DirectComposition::{
        DCompositionCreateDevice2, IDCompositionDesktopDevice, IDCompositionTarget,
    };
    use windows::Win32::Graphics::Dwm::{DWMWA_CLOAK, DwmSetWindowAttribute};
    use windows::Win32::Graphics::Gdi::CreateSolidBrush;
    use windows::Win32::UI::WindowsAndMessaging::{
        CreateWindowExW, DefWindowProcW, DestroyWindow, DispatchMessageW, MSG, PM_REMOVE,
        PeekMessageW, RegisterClassW, SW_SHOWNOACTIVATE, ShowWindow, WINDOW_STYLE, WNDCLASSW, WS_CHILD,
        WS_EX_NOACTIVATE, WS_EX_TOOLWINDOW, WS_POPUP, WS_VISIBLE,
    };
    use windows::core::{HSTRING, PCWSTR, w};

    use super::{Came, MARK, Paint, SPOT, Spot, Under};
    use crate::told::Listener;
    use crate::device::{Engine, storage_texture};
    use crate::testing::a_device_of_its_own;

    /// A window of the test's own, never shown — and its place on top taken,
    /// as Flutter's is by its pictures, till it is let go of.
    pub(crate) struct Hidden(HWND, Option<IDCompositionTarget>);

    impl Hidden {
        /// A window that draws nothing, and is never the one in front. ⚠️One of
        /// this class with no redirection bitmap is composed by nobody.
        fn new() -> Self {
            Self::made(w!("STATIC"), WS_POPUP, (0, 0), (100, 80), None)
        }

        /// One in this one, some way in: as Flutter's stands in the app's.
        fn within(&self) -> Self {
            self.holds(w!("STATIC"))
        }

        /// One in this one, as far in, that is one colour and nothing else.
        fn within_painted(&self, [blue, green, red]: [u8; 3]) -> Self {
            unsafe extern "system" fn painted(window: HWND, asked: u32, w: WPARAM, l: LPARAM) -> LRESULT {
                // SAFETY: as it was handed over.
                unsafe { DefWindowProcW(window, asked, w, l) }
            }
            let name = HSTRING::from(format!("beneath {blue} {green} {red}"));
            // SAFETY: a class of the process's, its name copied; the brush is
            // the class's from here on.
            let class = unsafe {
                RegisterClassW(&WNDCLASSW {
                    lpfnWndProc: Some(painted),
                    hbrBackground: CreateSolidBrush(COLORREF(u32::from_le_bytes([red, green, blue, 0]))),
                    lpszClassName: PCWSTR(name.as_ptr()),
                    ..Default::default()
                })
            };
            assert_ne!(class, 0, "a class of its own");
            self.holds(PCWSTR(name.as_ptr()))
        }

        fn holds(&self, class: PCWSTR) -> Self {
            Self::made(class, WS_CHILD | WS_VISIBLE, (7, 3), (80, 70), Some(self.0))
        }

        fn made(class: PCWSTR, style: WINDOW_STYLE, at: (i32, i32), size: (i32, i32), parent: Option<HWND>) -> Self {
            // SAFETY: a class of the system's, and this thread's windows.
            let made = unsafe {
                CreateWindowExW(
                    WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW,
                    class,
                    w!("beneath"),
                    style,
                    at.0,
                    at.1,
                    size.0,
                    size.1,
                    parent,
                    None,
                    None,
                    None,
                )
            };
            let window = made.expect("a window");
            // SAFETY: a window of this thread's.
            let top = unsafe {
                let device: IDCompositionDesktopDevice = DCompositionCreateDevice2(None).expect("the compositor's");
                device.CreateTargetForHwnd(window, true).expect("on top")
            };
            Self(window, Some(top))
        }

        /// The compositor has it from here on as any window that is up — and
        /// keeps it off the screen, cloaked before it is.
        fn composed_unseen(&self) {
            let cloaked = TRUE;
            // SAFETY: this thread's window, and a word that says true.
            unsafe {
                DwmSetWindowAttribute(self.0, DWMWA_CLOAK, (&raw const cloaked).cast(), size_of_val(&cloaked) as u32)
                    .expect("cloaked: never shown to whoever is at the machine");
                let _ = ShowWindow(self.0, SW_SHOWNOACTIVATE);
            }
        }
    }

    impl Drop for Hidden {
        fn drop(&mut self) {
            // SAFETY: made by this thread, and let go of once.
            let _ = unsafe { DestroyWindow(self.0) };
        }
    }

    /// A screen of `engine`'s beneath a window of the test's own, which
    /// stands as long as it does.
    pub(crate) fn beneath_a_window(engine: &Engine) -> (Under, Hidden) {
        let window = Hidden::new();
        let beneath = display::Beneath::of(window.0).expect("a place beneath the window");
        (Under::new(engine, beneath).expect("a screen beneath the window"), window)
    }

    /// A picture no two of whose rows or columns are alike, from `seed`.
    fn picture(engine: &Engine, size: (u32, u32), format: wgpu::TextureFormat, seed: u8) -> wgpu::Texture {
        painted(engine, size, format, |x, y| [x as u8 ^ seed, y as u8, (x + 3 * y) as u8])
    }

    /// A picture of the three channels `texel` says at each place, as
    /// `format` stores them.
    fn painted(
        engine: &Engine,
        size: (u32, u32),
        format: wgpu::TextureFormat,
        texel: impl Fn(u32, u32) -> [u8; 3],
    ) -> wgpu::Texture {
        stored(engine, size, format, |x, y| {
            let [first, second, third] = texel(x, y);
            [first, second, third, 255]
        })
    }

    /// A picture of the four channels `texel` says at each place, as
    /// `format` stores them.
    fn stored(
        engine: &Engine,
        (width, height): (u32, u32),
        format: wgpu::TextureFormat,
        texel: impl Fn(u32, u32) -> [u8; 4],
    ) -> wgpu::Texture {
        let made = storage_texture(&engine.device(), width, height, format);
        let texels: Vec<u8> = (0..height)
            .flat_map(|y| (0..width).map(move |x| (x, y)))
            .flat_map(|(x, y)| texel(x, y))
            .collect();
        engine.queue.write_texture(
            made.as_image_copy(),
            &texels,
            wgpu::TexelCopyBufferLayout { offset: 0, bytes_per_row: Some(width * 4), rows_per_image: None },
            made.size(),
        );
        made
    }

    /// ⚠️On a device of its own: a screen is made for another size only
    /// while nothing is submitted to its device (wgpu's own wait, refused
    /// by name) — so in the app, whose submits all enter on the engine's
    /// one thread, and not on the device these tests share.
    #[test]
    fn a_screen_beneath_a_window_takes_each_picture_texel_for_texel() {
        let turn = a_device_of_its_own();
        let engine = turn.engine();
        let (mut under, _window) = beneath_a_window(&engine);
        use wgpu::TextureFormat::{Bgra8Unorm, Rgba8Unorm};
        // More of one size than the screen holds, then one larger, one
        // smaller, and one stored the other way.
        let asked = [
            ((40, 24), Bgra8Unorm),
            ((40, 24), Bgra8Unorm),
            ((40, 24), Bgra8Unorm),
            ((40, 24), Bgra8Unorm),
            ((40, 24), Bgra8Unorm),
            ((300, 170), Bgra8Unorm),
            ((17, 90), Bgra8Unorm),
            ((17, 90), Rgba8Unorm),
        ];
        for (seed, (size, format)) in asked.into_iter().enumerate() {
            let drawn = picture(&engine, size, format, seed as u8);
            let laid = under.laid(&engine, &drawn, GREEN).expect("laid");
            assert_eq!(laid.texture.size(), drawn.size());
            assert_eq!(laid.texture.format(), format);
            assert!(
                engine.read_texture(&laid.texture).expect("the screen's") == engine.read_texture(&drawn).expect("drawn"),
                "picture {seed} is not on the screen as it was drawn"
            );
            engine.queue.puts_up(laid);
            under.stands(Some((seed as i32, 3))).expect("stands");
        }
        under.stands(None).expect("nothing seen");
    }

    /// Where the window's own pictures lie on top no more, or never did, a
    /// screen would hide them.
    #[test]
    fn no_picture_goes_up_where_it_would_lie_over_the_window() {
        let turn = a_device_of_its_own();
        let engine = turn.engine();
        let (mut under, mut window) = beneath_a_window(&engine);
        let drawn = picture(&engine, (40, 24), wgpu::TextureFormat::Bgra8Unorm, 0);
        under.show(&engine, &drawn, GREEN, (1, 1)).expect("beneath");
        assert!(under.beneath.is_seen());
        window.1 = None;
        assert_eq!(under.show(&engine, &drawn, GREEN, (1, 1)), None);
        assert_eq!(crate::testing::last_error(), "the screen would lie over the app's window, not beneath it");
        assert!(!under.beneath.is_seen(), "and what was seen there is taken away");
    }

    /// A floor no picture here is of.
    const GREEN: Paint = Paint::Colour(0xFF20_C040);

    /// What a picture shows through is the floor, by as much as it does —
    /// each channel what it holds and the floor's share of the rest, as
    /// Flutter lays the app's texture on the floor it draws — and nothing
    /// is seen through both: 유저 2026-12-23, 「페이스트보드 밖? 배경쪽이
    /// 밝아졋다가 선 그리기 시작하면 다시 정상적으로 돌아와」, black there
    /// while a line was drawn.
    #[test]
    fn what_a_picture_shows_through_is_the_floor_it_lies_on() {
        let turn = a_device_of_its_own();
        let engine = turn.engine();
        let (mut under, _window) = beneath_a_window(&engine);
        use wgpu::TextureFormat::{Bgra8Unorm, Rgba8Unorm};
        let size = (48, 40);
        // Every strength along a row, premultiplied; opaque at its end.
        let through = |x: u32, y: u32| {
            let alpha = (x * 255 / 47) as u8;
            [alpha, alpha / 2, if y.is_multiple_of(2) { alpha } else { 0 }, alpha]
        };
        // A checker of cells of 5½ texels, its grid off the corner.
        let checker = Paint::Checker { light: 0xFFFF_FFFF, dark: 0xFFD8_D8D8, cell: 1408, origin: [640, -384] };
        let floors = [GREEN, Paint::Colour(0xFF00_0000), Paint::Colour(0xFFFF_FFFF), checker];
        for (format, paint) in [Bgra8Unorm, Rgba8Unorm].into_iter().flat_map(|format| floors.map(|floor| (format, floor))) {
            let drawn = stored(&engine, size, format, through);
            let laid = under.laid(&engine, &drawn, paint).expect("laid");
            let seen = engine.read_texture(&laid.texture).expect("the screen's");
            for (at, texel) in seen.chunks_exact(4).enumerate() {
                let (x, y) = (at as u32 % size.0, at as u32 / size.0);
                let colour = match paint {
                    Paint::Colour(colour) => colour,
                    Paint::Checker { light, dark, cell, origin: [left, top] } => {
                        let column = ((x as i32 * 256 + 128) - left).div_euclid(cell);
                        let row = ((y as i32 * 256 + 128) - top).div_euclid(cell);
                        if (column + row).rem_euclid(2) == 0 { light } else { dark }
                    }
                };
                let [red, green, blue, _] = colour.to_le_bytes();
                let floor = if format == Bgra8Unorm { [blue, green, red, 255] } else { [red, green, blue, 255] };
                let over = through(x, y);
                for channel in 0..4 {
                    let rest = f32::from(floor[channel]) * (1.0 - f32::from(over[3]) / 255.0);
                    let asked = f32::from(over[channel]) + rest;
                    assert!(
                        (f32::from(texel[channel]) - asked).abs() <= 1.0,
                        "{format:?} on {paint:?} at ({x}, {y}): {texel:?}, channel {channel} asked {asked}"
                    );
                }
                assert_eq!(texel[3], 255, "nothing is seen through both");
            }
            engine.queue.puts_up(laid);
        }
    }

    /// What is asked of this thread's window answered, as the app's thread
    /// does all the while: the compositor's print of it waits for that.
    fn answers_its_window() {
        let mut asked = MSG::default();
        // SAFETY: this thread's messages, into a local.
        while unsafe { PeekMessageW(&mut asked, None, 0, 0, PM_REMOVE) }.as_bool() {
            // SAFETY: as it was handed over.
            unsafe { DispatchMessageW(&asked) };
        }
    }

    /// What each ask of the tests' came to, by its number.
    static TOLD: Mutex<Vec<(u64, bool)>> = Mutex::new(Vec::new());

    extern "C" fn told(number: u64, so: bool) {
        TOLD.lock().unwrap().push((number, so));
    }

    /// What `ask` comes to, told once by `number` — this thread, the window's,
    /// answering meanwhile.
    fn told_of(number: u64, ask: impl FnOnce(Came)) -> bool {
        ask(Came { telling: Listener::of(told).now(), number, so: false });
        let end = Instant::now() + Duration::from_secs(20);
        loop {
            answers_its_window();
            let of: Vec<_> = TOLD.lock().unwrap().iter().filter(|(of, _)| *of == number).map(|(_, so)| *so).collect();
            if let [so] = of[..] {
                return so;
            }
            assert!(of.is_empty(), "told once");
            assert!(Instant::now() < end, "ask {number} is told of by nothing");
            std::thread::sleep(Duration::from_millis(5));
        }
    }

    /// What `read` reads of the window once it is `so`, or in five seconds
    /// where it never is: the compositor shows what it was handed some
    /// frames after, and on a busy machine some more — till then the window
    /// is read as it was.
    ///
    /// ↩️Read at once where no look came between, a picture put up was
    /// the marked one before it, no value off (a landing gate on the main
    /// PC, 2026-12-24).
    fn once_shown(read: impl Fn() -> Vec<u8>, so: impl Fn(&[u8]) -> bool) -> Vec<u8> {
        let end = Instant::now() + Duration::from_secs(5);
        loop {
            answers_its_window();
            let shown = read();
            if so(&shown) || Instant::now() > end {
                return shown;
            }
            std::thread::sleep(Duration::from_millis(5));
        }
    }

    /// Paper, its three channels as they are stored: no one near another.
    const PAPER: [u8; 3] = [200, 100, 20];

    #[test]
    fn a_marked_spot_is_found_where_the_window_shows_what_is_beneath_it_and_nowhere_else() {
        let turn = a_device_of_its_own();
        let engine = turn.engine();
        let app = Hidden::new();
        app.composed_unseen();
        let beneath = |window: &Hidden| {
            let beneath = display::Beneath::of(window.0).expect("a place beneath the window");
            Under::new(&engine, beneath).expect("a screen beneath the window")
        };
        const SIZE: (u32, u32) = (64, 56);
        const CORNER: (u32, u32) = (20, 11);
        const AT: (i32, i32) = (9, 5);
        const FLOOR: Paint = Paint::Checker { light: 0xFFFF_FFFF, dark: 0xFFD8_D8D8, cell: 1408, origin: [640, -384] };
        // What the window shows of the picture up, but for its alpha: a
        // window's says nothing.
        let seen = |under: &Under| {
            let shown = display::shown_of(under.beneath.window()).expect("shown");
            let rows = (AT.1 as usize..).take(SIZE.1 as usize);
            let across = AT.0 as usize * 4..(AT.0 as usize + SIZE.0 as usize) * 4;
            let texels = rows.flat_map(|y| &shown.pixels[y * shown.width as usize * 4..][across.clone()]);
            texels.enumerate().filter(|(n, _)| n % 4 != 3).map(|(_, value)| *value).collect::<Vec<u8>>()
        };
        use wgpu::TextureFormat::{Bgra8Unorm, Rgba8Unorm};
        let flutters = app.within();
        let mut under = beneath(&flutters);
        for (format, number) in [(Bgra8Unorm, 0), (Rgba8Unorm, 10)] {
            for (drawn, number) in [
                (painted(&engine, SIZE, format, |_, _| PAPER), number),
                (picture(&engine, SIZE, format, 7), number + 4),
                // Nothing drawn: what is seen there is its floor.
                (stored(&engine, SIZE, format, |_, _| [0; 4]), number + 7),
            ] {
                assert!(told_of(number, |came| {
                    under.reads(&engine, &drawn, FLOOR, CORNER, came).expect("asked");
                }), "read");
                let before = seen(&under);
                under.show_marked(&engine, &drawn, FLOOR, AT).expect("shown");
                let marked = once_shown(|| seen(&under), |now| now != before);
                assert!(told_of(number + 1, |came| under.look(came)), "it is seen, in {format:?}");
                // The picture as it is, in its place: a look finds no mark,
                // and no eye did.
                under.show(&engine, &drawn, FLOOR, AT).expect("shown");
                assert!(!told_of(number + 2, |came| under.look(came)), "none is marked");
                let plain = once_shown(|| seen(&under), |now| now != marked);
                let off = plain.iter().zip(&marked).map(|(is, was)| is.abs_diff(*was)).max();
                assert_eq!(off, Some(MARK), "the mark is off the picture on its floor, and by that much");
            }
        }

        let drawn = painted(&engine, SIZE, Bgra8Unorm, |_, _| PAPER);
        let marked = |under: &mut Under, number: u64| {
            assert!(told_of(number, |came| {
                under.reads(&engine, &drawn, FLOOR, CORNER, came).expect("asked");
            }), "read");
            under.show_marked(&engine, &drawn, FLOOR, AT).expect("shown");
        };
        // Nothing beneath the window, and what a hole over it shows: what the
        // system has there, white, and what the paper is.
        marked(&mut under, 20);
        under.stands(None).expect("nothing beneath");
        assert!(!told_of(21, |came| under.look(came)), "nothing is");
        // The first of a window's children lies over the next.
        drop((under, flutters));
        for (color, number) in [([255; 3], 30), (PAPER, 40)] {
            let hole = app.within_painted(color);
            let mut under = beneath(&hole);
            let whole = || display::shown_of(under.beneath.window()).expect("shown").pixels;
            let shown = once_shown(whole, |now| now[..3] == color);
            assert_eq!(shown[..3], color, "⛔premise: what the window shows");
            marked(&mut under, number);
            under.stands(None).expect("nothing beneath");
            assert!(!told_of(number + 1, |came| under.look(came)), "{color:?} is not the spot");
        }

        // A spot that is not whole on the picture is not read, and none is
        // marked by one read before.
        let last = app.within();
        let mut under = beneath(&last);
        // The last as the app has one that begins before the picture does.
        for (corner, number) in [((SIZE.0 - SPOT + 1, 0), 50), ((0, SIZE.1 - SPOT + 1), 51), ((u32::MAX, 0), 52)] {
            // Nor is one asked of the GPU, which would refuse it: whoever
            // waits for the GPU next is told that, whatever it is of — a
            // stroke's own done.
            let (tell, told) = std::sync::mpsc::channel();
            let held = engine.polls_held();
            engine.done_then(move |done| {
                let _ = tell.send(done);
            });
            engine.on_thread(|| ());
            assert!(!told_of(number, |came| {
                under.reads(&engine, &drawn, FLOOR, corner, came).expect("asked");
                drop(held);
            }));
            assert_eq!(told.recv(), Ok(Ok(())), "a done asked before it");
        }
        assert_eq!(under.show_marked(&engine, &drawn, FLOOR, AT), None);
        assert_eq!(crate::testing::last_error(), "no spot was read to mark");
    }

    /// A window 60 pixels wide and 50 high with `texel` at each place, blue
    /// first as a window's are.
    fn window(texel: impl Fn(i32, i32) -> [u8; 3]) -> display::Shown {
        let places = (0..50).flat_map(|y| (0..60).map(move |x| (x, y)));
        let pixels = places.flat_map(|(x, y)| {
            let [blue, green, red] = texel(x, y);
            [blue, green, red, 0]
        });
        display::Shown { width: 60, height: 50, pixels: pixels.collect() }
    }

    /// The spot a picture of `texel` has at (5, 2), marked.
    fn spot(texel: impl Fn(i32, i32) -> [u8; 3], blue_first: bool) -> Spot {
        let places = (0..SPOT as i32).flat_map(|y| (0..SPOT as i32).map(move |x| (x + 5, y + 2)));
        let texels = places.flat_map(|(x, y)| {
            let [first, second, third] = texel(x, y);
            [first, second, third, 255]
        });
        Spot::marked((5, 2), texels.collect(), blue_first)
    }

    /// `texel` as the mark has it, by hand: the first check of the spot, and
    /// every other one, off by [`MARK`] towards the middle.
    fn marked(texel: impl Fn(i32, i32) -> [u8; 3]) -> impl Fn(i32, i32) -> [u8; 3] {
        move |x, y| {
            let checks = ((x - 5).div_euclid(8) + (y - 2).div_euclid(8)) % 2 == 0;
            texel(x, y).map(|value| match checks {
                true if value < 128 => value + MARK,
                true => value - MARK,
                false => value,
            })
        }
    }

    /// The window with the picture `texel` says up, its corner at (3, 4).
    fn over(texel: impl Fn(i32, i32) -> [u8; 3]) -> display::Shown {
        window(|x, y| texel(x - 3, y - 4))
    }

    #[test]
    fn a_spot_is_in_the_window_that_shows_it_marked_and_in_none_that_shows_the_picture_or_one_colour() {
        let busy = |x: i32, y: i32| [(x * 7) as u8, (y * 5) as u8, (x + y) as u8];
        let flat = |colour: [u8; 3]| move |_: i32, _: i32| colour;
        const AT: (i32, i32) = (3, 4);
        for paper in [[255; 3], [0; 3], [128, 127, 60]] {
            let spot = spot(flat(paper), true);
            assert!(spot.is_in(&over(marked(flat(paper))), AT), "{paper:?}");
            assert!(!spot.is_in(&over(flat(paper)), AT), "the picture itself, {paper:?}");
            for hole in [paper, marked(flat(paper))(5, 2), [255; 3], [0; 3]] {
                assert!(!spot.is_in(&window(flat(hole)), AT), "one colour {hole:?} over {paper:?}");
            }
        }
        let of_it = spot(busy, true);
        assert!(of_it.is_in(&over(marked(busy)), AT));
        assert!(!of_it.is_in(&over(busy), AT));
        // One off, as a compositor that rounds has it — and no further.
        let off = |by: u8| move |x: i32, y: i32| marked(busy)(x, y).map(|value| value.saturating_add(by));
        assert!(of_it.is_in(&over(off(1)), AT));
        assert!(!of_it.is_in(&over(off(2)), AT));
        // Stored the other way round.
        let red_first = spot(busy, false);
        let turned = |x: i32, y: i32| {
            let [red, green, blue] = marked(busy)(x, y);
            [blue, green, red]
        };
        assert!(red_first.is_in(&over(turned), AT));
        assert!(!red_first.is_in(&over(marked(busy)), AT));
    }

    #[test]
    fn a_spot_is_told_by_three_quarters_of_it() {
        let paper = |_: i32, _: i32| [250; 3];
        let covered = |rows: i32| move |x: i32, y: i32| if y < 2 + rows { [90; 3] } else { marked(paper)(x, y) };
        let of_it = spot(paper, true);
        assert!(of_it.is_in(&over(covered(8)), (3, 4)), "a cursor over a quarter");
        assert!(!of_it.is_in(&over(covered(9)), (3, 4)));
        // Past the window, or elsewhere in it.
        assert!(!of_it.is_in(&over(marked(paper)), (-20, 4)));
        assert!(!of_it.is_in(&over(marked(paper)), (3, 30)));
        assert!(!of_it.is_in(&over(marked(paper)), (7, 4)));
    }
}
