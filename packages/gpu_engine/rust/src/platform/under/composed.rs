//! The screen beneath the app's window on Windows: a swap chain in the place
//! the compositor has there (`display::Beneath`), which each picture is
//! copied onto whole — and what a window shows is read there off the window
//! itself.

use std::{
    sync::{Arc, Mutex, PoisonError},
    time::Duration,
};

use super::super::Surface;
use super::{Came, SPOT};
use crate::device::{Encoding, Engine};
use crate::fail;

/// And one of the checks it is marked by.
const CHECK: u32 = 8;

/// How far every other check of the spot is off the picture, a channel: seen
/// by no one, and told by whoever reads the window's pixels.
const MARK: u8 = 3;

/// How long a look leaves the compositor to show what it was handed: some
/// frames of a 60 Hz screen's.
const TILL_COMPOSED: Duration = Duration::from_millis(50);

/// The spot of a picture the window is looked through at, as it is put up
/// beneath: its texels, every other check of them [`MARK`]ed.
///
/// 🚨MARKED, NOT AS THE PICTURE IS: the hole over it is not known to be
/// shown yet, and what Flutter draws there else is the picture itself. And
/// one colour — what a hole over nothing shows, 🔬2026-12-23 white in the
/// app and black in a window of a test's — is never two checks' at once.
#[derive(Clone)]
struct Spot {
    /// Its corner on the picture.
    corner: (u32, u32),
    texels: Vec<u8>,
    /// Whether a texel's first channel is its blue, as the window's is.
    blue_first: bool,
}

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

pub(crate) use super::NotRead as ReadBeneath;

/// The compositor is handed copies.
pub(super) const SURFACES_MORE: u32 = 0;

/// How many pictures a screen holds: the one that is seen, the one that
/// waits for the compositor's next frame, and the one being drawn on — so
/// that one drawn before the last was seen goes up in its place, waiting
/// for nothing.
const PICTURES: u32 = 3;

/// A screen beneath the app's window ([`gpu_engine_under_new`]).
pub struct Under {
    /// Let go of before the place it stands in is ([`Self::beneath`]).
    screen: wgpu::Surface<'static>,
    beneath: display::Beneath,
    /// The picture it was last made for, as large and stored alike.
    made_for: Option<(wgpu::Extent3d, wgpu::TextureFormat)>,
    /// The spot it is looked for by, once read off a picture
    /// ([`Self::reads`]).
    spot: Arc<Mutex<Option<Spot>>>,
    /// Where the picture with that spot marked was put up, till another is.
    marked: Option<(Spot, (i32, i32))>,
}

impl Under {
    pub(super) fn new(engine: &Engine, beneath: display::Beneath) -> Option<Self> {
        let target = wgpu::SurfaceTargetUnsafe::CompositionVisual(beneath.visual());
        // SAFETY: a live visual, which the surface takes a hold of its own on.
        match unsafe { engine.instance.create_surface_unsafe(target) } {
            Ok(screen) => Some(Self { screen, beneath, made_for: None, spot: Arc::default(), marked: None }),
            Err(error) => fail(format!("no screen beneath the window: {error}")),
        }
    }

    /// `picture` laid on the screen's next one, whole.
    ///
    /// 🚨IT HAS ITS FLOOR IN IT, FOR NOTHING IS SEEN THROUGH IT THERE:
    /// nothing of Flutter's lies beneath the app's window, and the hole
    /// takes what it lays under the canvas away with the canvas's own
    /// texture. The app draws the floor with the picture (`StackedFloor`),
    /// wherever that is shown. ↩️Till 2026-12-23 there was none here: black
    /// past the pasteboard and through whatever of the canvas is seen
    /// through (유저: 「줌인/아웃하면 페이스트보드 밖? 배경쪽이 밝아졋다가 선
    /// 그리기 시작하면 다시 정상적으로 돌아와」) — and then one laid under
    /// the picture by this screen, told of it apart, as Flutter laid its own.
    ///
    /// None where it would lie over the window: asked at each, for Flutter
    /// may make its surface again while the app runs.
    fn laid(&mut self, engine: &Engine, picture: &wgpu::Texture) -> Option<wgpu::SurfaceTexture> {
        if !self.beneath.is_beneath() {
            self.stands(None)?;
            return fail("the screen would lie over the app's window, not beneath it".to_owned());
        }
        let asked = (picture.size(), picture.format());
        if self.made_for != Some(asked) {
            self.screen.configure(&engine.device(), &wgpu::SurfaceConfiguration {
                usage: wgpu::TextureUsages::COPY_DST | wgpu::TextureUsages::COPY_SRC,
                format: asked.1,
                color_space: wgpu::SurfaceColorSpace::Srgb,
                width: asked.0.width,
                height: asked.0.height,
                present_mode: wgpu::PresentMode::Mailbox,
                desired_maximum_frame_latency: PICTURES - 1,
                // Its floor is in it.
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
        encoding.submit();
        Some(next)
    }

    /// `surface`'s picture up on the screen, its corner at `at` of the
    /// window's pixels.
    pub(super) fn show(&mut self, engine: &Engine, surface: &Surface, at: (i32, i32)) -> Option<()> {
        let laid = self.laid(engine, &surface.texture)?;
        engine.queue.puts_up(laid);
        self.marked = None;
        self.stands(Some(at))
    }

    /// Reads the spot at `corner` off `surface`'s picture, for
    /// [`Self::show_marked`], and tells `came` once it has: waited for by
    /// none.
    pub(super) fn reads(
        &mut self,
        engine: &Engine,
        surface: &Surface,
        corner: (u32, u32),
        came: Came,
    ) -> Option<()> {
        let picture = &surface.texture;
        let (width, height) = (picture.width(), picture.height());
        if corner.0.saturating_add(SPOT) > width || corner.1.saturating_add(SPOT) > height {
            return Some(());
        }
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
                ..picture.as_image_copy()
            },
            wgpu::TexelCopyBufferInfo {
                buffer: &buffer,
                layout: wgpu::TexelCopyBufferLayout { offset: 0, bytes_per_row: Some(padded), rows_per_image: None },
            },
            wgpu::Extent3d { width: SPOT, height: SPOT, depth_or_array_layers: 1 },
        );
        engine.queue.submit([encoder.finish()]);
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

    /// `surface`'s picture up as [`Self::show`] has it, the spot read last
    /// marked — for a look to find ([`Self::look`]).
    pub(super) fn show_marked(&mut self, engine: &Engine, surface: &Surface, at: (i32, i32)) -> Option<()> {
        let Some(spot) = self.spot.lock().unwrap_or_else(PoisonError::into_inner).take() else {
            return fail("no spot was read to mark");
        };
        let laid = self.laid(engine, &surface.texture)?;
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
    pub(super) fn look(&mut self, came: Came) {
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

    pub(super) fn over(&self, engine: &Engine) -> Option<Over> {
        let Some(place) = self.beneath.over() else {
            return fail("the compositor has no place over the screen beneath the window".to_owned());
        };
        let target = wgpu::SurfaceTargetUnsafe::CompositionVisual(place.visual());
        // SAFETY: a live visual, which the surface takes a hold of its own on.
        match unsafe { engine.instance.create_surface_unsafe(target) } {
            Ok(screen) => Some(Over { screen: Mutex::new((screen, None)), place }),
            Err(error) => fail(format!("no screen over the one beneath the window: {error}")),
        }
    }
}

/// A small picture over the one beneath the window
/// ([`super::gpu_engine_under_over`]).
pub struct Over {
    /// Its screen, and the size that was last made for: the engine's
    /// thread's alone.
    screen: Mutex<(wgpu::Surface<'static>, Option<(u32, u32)>)>,
    /// Where it stands: any thread's.
    place: display::Over,
}

impl Over {
    pub(super) fn lays(&self, engine: &Engine, texels: &[u8], size: (u32, u32)) -> Option<()> {
        let mut screen = self.screen.lock().unwrap_or_else(PoisonError::into_inner);
        let (screen, made_for) = &mut *screen;
        if *made_for != Some(size) {
            screen.configure(&engine.device(), &wgpu::SurfaceConfiguration {
                usage: wgpu::TextureUsages::COPY_DST | wgpu::TextureUsages::COPY_SRC,
                format: wgpu::TextureFormat::Rgba8Unorm,
                color_space: wgpu::SurfaceColorSpace::Srgb,
                width: size.0,
                height: size.1,
                present_mode: wgpu::PresentMode::Mailbox,
                // The one seen, and the one laid in its place.
                desired_maximum_frame_latency: 1,
                // The picture beneath is seen past it, and through it.
                alpha_mode: wgpu::CompositeAlphaMode::PreMultiplied,
                view_formats: Vec::new(),
            });
            *made_for = Some(size);
        }
        use wgpu::CurrentSurfaceTexture::{Success, Suboptimal};
        let next = match screen.get_current_texture() {
            Success(next) | Suboptimal(next) => next,
            none => return fail(format!("the screen over the one beneath the window has no picture to draw on: {none:?}")),
        };
        engine.queue.write_texture(
            next.texture.as_image_copy(),
            texels,
            wgpu::TexelCopyBufferLayout { offset: 0, bytes_per_row: Some(size.0 * 4), rows_per_image: None },
            next.texture.size(),
        );
        engine.queue.submit([]);
        engine.queue.puts_up(next);
        match self.place.takes() {
            true => Some(()),
            false => fail("the compositor did not take the picture over the one beneath the window".to_owned()),
        }
    }

    pub(super) fn stands(&self, at: Option<(i32, i32)>) -> bool {
        self.place.stands(at)
    }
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

    use super::{Came, MARK, SPOT, Spot, Surface, Under};
    use crate::device::Engine;
    use crate::platform::Laid;
    use crate::told::Listener;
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
    fn picture(engine: &Engine, size: (u32, u32), format: wgpu::TextureFormat, seed: u8) -> Surface {
        painted(engine, size, format, |x, y| [x as u8 ^ seed, y as u8, (x + 3 * y) as u8])
    }

    /// A picture of the three channels `texel` says at each place, as
    /// `format` stores them.
    fn painted(
        engine: &Engine,
        (width, height): (u32, u32),
        format: wgpu::TextureFormat,
        texel: impl Fn(u32, u32) -> [u8; 3],
    ) -> Surface {
        let made = Surface::new(engine, width, height, format, Laid::AsTheDriverChooses).expect("a surface");
        let texels: Vec<u8> = (0..height)
            .flat_map(|y| (0..width).map(move |x| (x, y)))
            .flat_map(|(x, y)| {
                let [first, second, third] = texel(x, y);
                [first, second, third, 255]
            })
            .collect();
        engine.queue.write_texture(
            made.texture.as_image_copy(),
            &texels,
            wgpu::TexelCopyBufferLayout { offset: 0, bytes_per_row: Some(width * 4), rows_per_image: None },
            made.texture.size(),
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
            let drawn = picture(&engine, size, format, seed as u8).texture;
            let laid = under.laid(&engine, &drawn).expect("laid");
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
        under.show(&engine, &drawn, (1, 1)).expect("beneath");
        assert!(under.beneath.is_seen());
        window.1 = None;
        assert_eq!(under.show(&engine, &drawn, (1, 1)), None);
        assert_eq!(crate::testing::last_error(), "the screen would lie over the app's window, not beneath it");
        assert!(!under.beneath.is_seen(), "and what was seen there is taken away");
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
            ] {
                assert!(told_of(number, |came| {
                    under.reads(&engine, &drawn, CORNER, came).expect("asked");
                }), "read");
                let before = seen(&under);
                under.show_marked(&engine, &drawn, AT).expect("shown");
                let marked = once_shown(|| seen(&under), |now| now != before);
                assert!(told_of(number + 1, |came| under.look(came)), "it is seen, in {format:?}");
                // The picture as it is, in its place: a look finds no mark,
                // and no eye did.
                under.show(&engine, &drawn, AT).expect("shown");
                assert!(!told_of(number + 2, |came| under.look(came)), "none is marked");
                let plain = once_shown(|| seen(&under), |now| now != marked);
                let off = plain.iter().zip(&marked).map(|(is, was)| is.abs_diff(*was)).max();
                assert_eq!(off, Some(MARK), "the mark is off the picture, and by that much");
            }
        }

        let drawn = painted(&engine, SIZE, Bgra8Unorm, |_, _| PAPER);
        let marked = |under: &mut Under, number: u64| {
            assert!(told_of(number, |came| {
                under.reads(&engine, &drawn, CORNER, came).expect("asked");
            }), "read");
            under.show_marked(&engine, &drawn, AT).expect("shown");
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
                under.reads(&engine, &drawn, corner, came).expect("asked");
                drop(held);
            }));
            assert_eq!(told.recv(), Ok(Ok(())), "a done asked before it");
        }
        assert_eq!(under.show_marked(&engine, &drawn, AT), None);
        assert_eq!(crate::testing::last_error(), "no spot was read to mark");
    }

    /// The window of `under`, its three channels a pixel, red first.
    fn window_of(under: &Under) -> (u32, Vec<[u8; 3]>) {
        let shown = display::shown_of(under.beneath.window()).expect("shown");
        (shown.width, shown.pixels.chunks_exact(4).map(|pixel| [pixel[2], pixel[1], pixel[0]]).collect())
    }

    /// What lies over the picture is a picture of its own: seen through as
    /// its alpha says, at a place of the window's and not of the picture's,
    /// and moved, taken away and laid again with nothing drawn beneath it.
    #[test]
    fn a_small_picture_stands_over_the_one_beneath_at_a_place_of_its_own() {
        let turn = a_device_of_its_own();
        let engine = turn.engine();
        let app = Hidden::new();
        app.composed_unseen();
        let flutters = app.within();
        let beneath = display::Beneath::of(flutters.0).expect("a place beneath the window");
        let mut under = Under::new(&engine, beneath).expect("a screen beneath the window");
        const PICTURE: (u32, u32) = (64, 56);
        let paper = painted(&engine, PICTURE, wgpu::TextureFormat::Rgba8Unorm, |_, _| PAPER);
        // Whole, half seen through, and not there: a third of its rows each.
        let of_row = |row: u32, rows: u32, colour: [u8; 3]| match row * 3 / rows {
            0 => [colour[0], colour[1], colour[2], 255],
            1 => [colour[0] / 2, colour[1] / 2, colour[2] / 2, 128],
            _ => [0; 4],
        };
        let texels = |(width, height): (u32, u32), colour: [u8; 3]| -> Vec<u8> {
            (0..height).flat_map(|y| (0..width).flat_map(move |_| of_row(y, height, colour))).collect()
        };
        // Every pixel of the picture's as the window should show it.
        let shows = |at: (i32, i32), over: Option<((i32, i32), (u32, u32), [u8; 3])>, seen: &(u32, Vec<[u8; 3]>)| {
            (0..PICTURE.1 as i32).flat_map(|y| (0..PICTURE.0 as i32).map(move |x| (x + at.0, y + at.1))).all(|(x, y)| {
                let laid = over.and_then(|(corner, size, colour)| {
                    let (across, down) = (x - corner.0, y - corner.1);
                    let on = (0..size.0 as i32).contains(&across) && (0..size.1 as i32).contains(&down);
                    on.then(|| of_row(down as u32, size.1, colour))
                });
                let [red, green, blue, alpha] = laid.unwrap_or([0; 4]);
                let meant = [red, green, blue].into_iter().zip(PAPER).map(|(of_it, paper)| {
                    u32::from(of_it) + (u32::from(paper) * (255 - u32::from(alpha)) + 127) / 255
                });
                let pixel = seen.1[(y as u32 * seen.0 + x as u32) as usize];
                meant.zip(pixel).all(|(meant, is)| meant.abs_diff(u32::from(is)) <= 1)
            })
        };
        let comes = |under: &Under, at: (i32, i32), over: Option<((i32, i32), (u32, u32), [u8; 3])>, what: &str| {
            let end = Instant::now() + Duration::from_secs(5);
            while !shows(at, over, &window_of(under)) {
                assert!(Instant::now() < end, "{what}");
                answers_its_window();
                std::thread::sleep(Duration::from_millis(5));
            }
        };
        const AT: (i32, i32) = (9, 5);
        under.show(&engine, &paper, AT).expect("shown");
        comes(&under, AT, None, "the picture alone");

        const RED: [u8; 3] = [240, 30, 10];
        const BLUE: [u8; 3] = [6, 20, 250];
        let over = under.over(&engine).expect("a place over it");
        over.lays(&engine, &texels((12, 9), RED), (12, 9)).expect("laid");
        assert!(over.stands(Some((20, 12))));
        comes(&under, AT, Some(((20, 12), (12, 9), RED)), "over it where it was put");
        assert!(over.stands(Some((33, 40))));
        comes(&under, AT, Some(((33, 40), (12, 9), RED)), "moved, and gone from where it was");
        // The picture beneath goes elsewhere; what lies over it stays.
        const ELSEWHERE: (i32, i32) = (12, 9);
        under.show(&engine, &paper, ELSEWHERE).expect("shown");
        comes(&under, ELSEWHERE, Some(((33, 40), (12, 9), RED)), "it stands at the window's place");
        // Another picture, larger, in its place — while it stands.
        over.lays(&engine, &texels((21, 15), BLUE), (21, 15)).expect("laid");
        comes(&under, ELSEWHERE, Some(((33, 40), (21, 15), BLUE)), "another picture there");
        assert!(over.stands(None));
        comes(&under, ELSEWHERE, None, "none there");
        assert!(over.stands(Some((15, 30))));
        comes(&under, ELSEWHERE, Some(((15, 30), (21, 15), BLUE)), "it stands again, the picture as it was");
        drop(over);
        comes(&under, ELSEWHERE, None, "let go of, it is gone");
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
