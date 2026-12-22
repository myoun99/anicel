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
use std::time::Duration;

use super::Surface;
use crate::device::{Engine, Sent, let_go_unwaited};
use crate::fail;
use crate::told::{Listener, Telling};

/// The rows of a picture looked at ([`Under::look`]).
#[cfg(windows)]
const ROWS_LOOKED_AT: u32 = 24;

/// How long a look leaves the compositor to show what it was handed: some
/// frames of a 60 Hz screen's.
#[cfg(windows)]
const TILL_COMPOSED: Duration = Duration::from_millis(50);

/// What a look found ([`gpu_engine_under_look`]), told once whatever becomes
/// of it: that the picture is seen, wherever it could not tell.
struct Looked {
    telling: Telling,
    number: u64,
    seen: bool,
}

impl Looked {
    /// ⚠️Taken whole: a closure that sets the field alone takes the field
    /// alone, and the rest is told at once.
    #[cfg(windows)]
    fn finds(mut self, seen: bool) {
        self.seen = seen;
    }
}

impl Drop for Looked {
    fn drop(&mut self) {
        self.telling.tell(self.number, self.seen);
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
    /// Where the picture shown last has its corner.
    at: (i32, i32),
}

#[cfg(windows)]
impl Under {
    fn new(engine: &Engine, beneath: display::Beneath) -> Option<Self> {
        let target = wgpu::SurfaceTargetUnsafe::CompositionVisual(beneath.visual());
        // SAFETY: a live visual, which the surface takes a hold of its own on.
        match unsafe { engine.instance.create_surface_unsafe(target) } {
            Ok(screen) => Some(Self { screen, beneath, made_for: None, at: (0, 0) }),
            Err(error) => fail(format!("no screen beneath the window: {error}")),
        }
    }

    /// `picture` laid on the screen's next one, whole.
    fn laid(&mut self, engine: &Engine, picture: &wgpu::Texture) -> Option<wgpu::SurfaceTexture> {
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
                // Nothing is seen through the canvas's picture.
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
        let mut encoder = engine.device().create_command_encoder(&wgpu::CommandEncoderDescriptor::default());
        encoder.copy_texture_to_texture(picture.as_image_copy(), next.texture.as_image_copy(), asked.0);
        engine.queue.submit([encoder.finish()]);
        Some(next)
    }

    /// `picture` up on the screen, its corner at `at` of the window's
    /// pixels.
    fn show(&mut self, engine: &Engine, picture: &wgpu::Texture, at: (i32, i32)) -> Option<()> {
        let laid = self.laid(engine, picture)?;
        engine.queue.puts_up(laid);
        self.at = at;
        self.stands(Some(at))
    }

    /// Looks whether `picture` is what the window shows where it was shown
    /// last, and tells `looked` of it: some rows of it read as they are now,
    /// held against what the compositor has on a thread of its own.
    fn look(&mut self, engine: &Engine, picture: &wgpu::Texture, looked: Looked) -> Option<()> {
        let row = picture.width() * 4;
        let padded = row.div_ceil(wgpu::COPY_BYTES_PER_ROW_ALIGNMENT) * wgpu::COPY_BYTES_PER_ROW_ALIGNMENT;
        let rows: Vec<u32> = (0..ROWS_LOOKED_AT).map(|i| picture.height() * i / ROWS_LOOKED_AT).collect();
        let buffer = engine.device().create_buffer(&wgpu::BufferDescriptor {
            label: Some("a look at the screen beneath"),
            size: u64::from(padded) * rows.len() as u64,
            usage: wgpu::BufferUsages::COPY_DST | wgpu::BufferUsages::COPY_SRC,
            mapped_at_creation: false,
        });
        let mut encoder = engine.device().create_command_encoder(&wgpu::CommandEncoderDescriptor::default());
        for (line, y) in rows.iter().enumerate() {
            encoder.copy_texture_to_buffer(
                wgpu::TexelCopyTextureInfo {
                    origin: wgpu::Origin3d { x: 0, y: *y, z: 0 },
                    ..picture.as_image_copy()
                },
                wgpu::TexelCopyBufferInfo {
                    buffer: &buffer,
                    layout: wgpu::TexelCopyBufferLayout {
                        offset: u64::from(padded) * line as u64,
                        bytes_per_row: Some(padded),
                        rows_per_image: None,
                    },
                },
                wgpu::Extent3d { width: picture.width(), height: 1, depth_or_array_layers: 1 },
            );
        }
        engine.queue.submit([encoder.finish()]);
        let (red, blue) = match picture.format() {
            wgpu::TextureFormat::Bgra8Unorm => (2, 0),
            _ => (0, 2),
        };
        let (window, at) = (self.beneath.window(), self.at);
        engine.read_buffer_then(&buffer, move |texels| {
            let Some(texels) = texels.map(<[u8]>::to_vec) else { return };
            std::thread::spawn(move || {
                std::thread::sleep(TILL_COMPOSED);
                let Some(shown) = display::shown_of(window) else { return };
                let points = rows.iter().zip(texels.chunks(padded as usize)).flat_map(|(y, line)| {
                    line[..row as usize].chunks_exact(4).enumerate().map(move |(x, texel)| {
                        ((at.0 + x as i32, at.1 + *y as i32), [texel[blue], texel[1], texel[red]])
                    })
                });
                looked.finds(is_seen(points, &shown));
            });
        });
        Some(())
    }

    fn stands(&mut self, at: Option<(i32, i32)>) -> Option<()> {
        match self.beneath.stands(at) {
            true => Some(()),
            false => fail("the compositor did not take the screen beneath the window".to_owned()),
        }
    }
}

/// Whether `points` — each a pixel of the window's and the blue, green and
/// red a picture has there — are what the window shows: a sixteenth of them,
/// for the docks lie over the most of the canvas in a small window — and of
/// a picture nobody sees, next to none is.
///
/// ⚠️Not told by a point as good as black, which is also what the window
/// shows where nothing is seen; too few of the others say nothing against
/// the picture.
#[cfg(windows)]
fn is_seen(points: impl Iterator<Item = ((i32, i32), [u8; 3])>, shown: &display::Shown) -> bool {
    let (mut told, mut alike) = (0usize, 0usize);
    for ((x, y), color) in points {
        let (Ok(x), Ok(y)) = (u32::try_from(x), u32::try_from(y)) else { continue };
        if x >= shown.width || y >= shown.height || color.iter().all(|&channel| channel < 24) {
            continue;
        }
        told += 1;
        let at = ((y * shown.width + x) * 4) as usize;
        alike += usize::from(color.iter().zip(&shown.pixels[at..at + 3]).all(|(a, b)| a.abs_diff(*b) <= 8));
    }
    told < 64 || alike * 16 >= told
}

/// Elsewhere there is no screen beneath the window, and none is made.
#[cfg(not(windows))]
pub enum Under {}

#[cfg(not(windows))]
impl Under {
    fn show(&mut self, _: &Engine, _: &wgpu::Texture, _: (i32, i32)) -> Option<()> {
        match *self {}
    }

    fn stands(&mut self, _: Option<(i32, i32)>) -> Option<()> {
        match *self {}
    }

    fn look(&mut self, _: &Engine, _: &wgpu::Texture, _: Looked) -> Option<()> {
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
        None => fail("the app shows no window a screen could stand beneath".to_owned()),
    };
    #[cfg(not(windows))]
    let made: Option<Under> = fail("this platform has no screen beneath the window".to_owned());
    made.map_or(std::ptr::null_mut(), |made| engine.hands(made))
}

/// `surface`'s picture up on `under`, its corner at (`x`, `y`) of the
/// window's pixels: copied whole as it stands once what was handed over
/// before this has drawn it, and seen from the compositor's next frame on,
/// whatever Flutter draws meanwhile. `surface` may be drawn on again
/// behind this, in turn. Waited for by none; a failure is the next done's
/// ([`Engine::posted`]).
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
) {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    let handed = Sent((engine.clone(), under, surface));
    engine.posted(move || {
        let (engine, under, surface) = handed.taken();
        // SAFETY: live till let go of, behind this, and read by this
        // thread alone (the function's contract).
        let (under, surface) = unsafe { (&mut *under, &*surface) };
        under.show(&engine, &surface.texture, (x, y))
    });
}

/// Nothing seen on `under` till it is shown on again. As
/// [`gpu_engine_under_show`], waited for by none.
///
/// # Safety
/// As [`gpu_engine_under_show`]'s.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_under_hide(engine: *const Engine, under: *mut Under) {
    let handed = Sent(under);
    // SAFETY: see the function's contract.
    unsafe { &*engine }.posted(move || {
        // SAFETY: as in [`gpu_engine_under_show`].
        unsafe { &mut *handed.taken() }.stands(None)
    });
}

/// Looks whether `surface`'s picture, shown on `under` last, is what the
/// app's window shows there as the compositor has it a moment from now, and
/// tells `told` so by `number`, once: false where something else is, true
/// where the picture is — or where it could not be told. Waited for by none.
///
/// The app asks it once it has laid a hole over the picture: where the
/// compositor shows none of what is beneath a window, that hole is all the
/// user would see of the canvas.
///
/// # Safety
/// As [`gpu_engine_under_show`]'s; `told` is one any thread may call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_under_look(
    engine: *const Engine,
    under: *mut Under,
    surface: *const Surface,
    told: Listener,
    number: u64,
) {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    let looked = Looked { telling: told.now(), number, seen: true };
    let handed = Sent((engine.clone(), under, surface));
    engine.posted(move || {
        let (engine, under, surface) = handed.taken();
        // SAFETY: as in [`gpu_engine_under_show`].
        let (under, surface) = unsafe { (&mut *under, &*surface) };
        under.look(&engine, &surface.texture, looked)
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
    use std::ops::Range;
    use std::sync::Mutex;
    use std::time::{Duration, Instant};

    use windows::Win32::Foundation::{HWND, TRUE};
    use windows::Win32::Graphics::Dwm::{DWMWA_CLOAK, DwmSetWindowAttribute};
    use windows::Win32::UI::WindowsAndMessaging::{
        CreateWindowExW, DestroyWindow, DispatchMessageW, MSG, PM_REMOVE, PeekMessageW,
        SW_SHOWNOACTIVATE, ShowWindow, WINDOW_STYLE, WS_CHILD, WS_EX_NOACTIVATE, WS_EX_TOOLWINDOW,
        WS_POPUP, WS_VISIBLE,
    };
    use windows::core::w;

    use super::{Looked, Under, is_seen};
    use crate::told::Listener;
    use crate::device::{Engine, storage_texture};
    use crate::testing::a_device_of_its_own;

    /// A window of the test's own, never shown.
    pub(crate) struct Hidden(HWND);

    impl Hidden {
        /// A window that draws nothing, and is never the one in front. ⚠️One of
        /// this class with no redirection bitmap is composed by nobody.
        fn new() -> Self {
            Self::made(WS_POPUP, (0, 0), (100, 80), None)
        }

        /// One in this one, some way in: as Flutter's stands in the app's.
        fn within(&self) -> Self {
            Self::made(WS_CHILD | WS_VISIBLE, (7, 3), (80, 70), Some(self.0))
        }

        fn made(style: WINDOW_STYLE, at: (i32, i32), size: (i32, i32), parent: Option<HWND>) -> Self {
            // SAFETY: a class of the system's, and this thread's windows.
            let made = unsafe {
                CreateWindowExW(
                    WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW,
                    w!("STATIC"),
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
            Self(made.expect("a window"))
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
        (width, height): (u32, u32),
        format: wgpu::TextureFormat,
        texel: impl Fn(u32, u32) -> [u8; 3],
    ) -> wgpu::Texture {
        let made = storage_texture(&engine.device(), width, height, format);
        let texels: Vec<u8> = (0..height)
            .flat_map(|y| (0..width).map(move |x| (x, y)))
            .flat_map(|(x, y)| {
                let [first, second, third] = texel(x, y);
                [first, second, third, 255]
            })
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

    /// What each look of the tests' found, by its number.
    static FOUND: Mutex<Vec<(u64, bool)>> = Mutex::new(Vec::new());

    extern "C" fn found(number: u64, seen: bool) {
        FOUND.lock().unwrap().push((number, seen));
    }

    /// What looks at `picture`, asked one after another as long as they say
    /// other than `wanted`, say in the end — the window's thread, this one,
    /// answering meanwhile. Each tells once.
    fn found_by_looks(under: &mut Under, engine: &Engine, picture: &wgpu::Texture, numbers: Range<u64>, wanted: bool) -> bool {
        let mut last = !wanted;
        for number in numbers {
            let looked = Looked { telling: Listener::of(found).now(), number, seen: true };
            under.look(engine, picture, looked).expect("a look");
            let end = Instant::now() + Duration::from_secs(5);
            let told = || FOUND.lock().unwrap().iter().filter(|(of, _)| *of == number).map(|(_, seen)| *seen).collect::<Vec<_>>();
            while told().is_empty() {
                assert!(Instant::now() < end, "a look that tells nothing");
                answers_its_window();
                std::thread::sleep(Duration::from_millis(5));
            }
            assert_eq!(told().len(), 1, "told once");
            last = told()[0];
            if last == wanted {
                break;
            }
        }
        last
    }

    #[test]
    fn a_look_tells_a_picture_the_window_shows_from_one_it_does_not() {
        let turn = a_device_of_its_own();
        let engine = turn.engine();
        let app = Hidden::new();
        let flutters = app.within();
        app.composed_unseen();
        let beneath = display::Beneath::of(flutters.0).expect("a place beneath the window");
        let mut under = Under::new(&engine, beneath).expect("a screen beneath the window");
        let formats = [wgpu::TextureFormat::Bgra8Unorm, wgpu::TextureFormat::Rgba8Unorm];
        for (format, numbers) in formats.into_iter().zip([0u64, 100]) {
            // No red of it near a blue.
            let shown = painted(&engine, (48, 40), format, |x, y| [x as u8, y as u8, 200 - x as u8]);
            under.show(&engine, &shown, (9, 5)).expect("shown");
            let mut looks = |from: u64, wanted| {
                let numbers = numbers + from..numbers + from + 20;
                found_by_looks(&mut under, &engine, &shown, numbers, wanted)
            };
            assert!(looks(0, true), "it is seen, in {format:?}");
            let other = picture(&engine, (48, 40), format, 17);
            let numbers = numbers + 40..numbers + 60;
            assert!(!found_by_looks(&mut under, &engine, &other, numbers, false), "another is not");
        }

        under.stands(None).expect("nothing beneath");
        let shown = picture(&engine, (48, 40), formats[1], 90);
        assert!(!found_by_looks(&mut under, &engine, &shown, 200..220, false), "nothing is");
    }

    #[test]
    fn a_picture_is_seen_where_a_sixteenth_of_it_is() {
        let shown = display::Shown { width: 200, height: 2, pixels: [200, 100, 50, 0].repeat(400) };
        let points = |alike: i32, other: i32, black: i32| {
            (0..alike).map(|x| ((x, 0), [200, 100, 50]))
                .chain((0..other).map(|x| ((x, 1), [200, 100, 80])))
                .chain((0..black).map(|x| ((x, 1), [0, 0, 0])))
        };
        assert!(is_seen(points(10, 150, 0), &shown));
        assert!(!is_seen(points(9, 150, 0), &shown));
        assert!(is_seen(points(10, 150, 200), &shown), "black says nothing");
        assert!(is_seen(points(0, 60, 200), &shown), "too few to tell");
        let off = (0..200).map(|x| ((x - 300, 0), [1, 100, 200]));
        assert!(is_seen(off, &shown), "past the window");
    }
}
