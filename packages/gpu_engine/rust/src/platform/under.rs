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

use super::Surface;
use crate::device::{Engine, Sent, let_go_unwaited};
use crate::fail;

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
}

#[cfg(windows)]
impl Under {
    fn new(engine: &Engine, beneath: display::Beneath) -> Option<Self> {
        let target = wgpu::SurfaceTargetUnsafe::CompositionVisual(beneath.visual());
        // SAFETY: a live visual, which the surface takes a hold of its own on.
        match unsafe { engine.instance.create_surface_unsafe(target) } {
            Ok(screen) => Some(Self { screen, beneath, made_for: None }),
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
        self.stands(Some(at))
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
    fn show(&mut self, _: &Engine, _: &wgpu::Texture, _: (i32, i32)) -> Option<()> {
        match *self {}
    }

    fn stands(&mut self, _: Option<(i32, i32)>) -> Option<()> {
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
    use windows::Win32::Foundation::HWND;
    use windows::Win32::UI::WindowsAndMessaging::{
        CreateWindowExW, DestroyWindow, WINDOW_EX_STYLE, WS_POPUP,
    };
    use windows::core::w;

    use super::Under;
    use crate::device::{Engine, storage_texture};
    use crate::testing::a_device_of_its_own;

    /// A window of the test's own, never shown.
    pub(crate) struct Hidden(HWND);

    impl Hidden {
        fn new() -> Self {
            // SAFETY: a class of the system's, and a window of no parent.
            let made = unsafe {
                CreateWindowExW(
                    WINDOW_EX_STYLE(0),
                    w!("STATIC"),
                    w!("beneath"),
                    WS_POPUP,
                    0,
                    0,
                    64,
                    64,
                    None,
                    None,
                    None,
                    None,
                )
            };
            Self(made.expect("a window"))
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
    fn picture(engine: &Engine, (width, height): (u32, u32), format: wgpu::TextureFormat, seed: u8) -> wgpu::Texture {
        let made = storage_texture(&engine.device(), width, height, format);
        let texels: Vec<u8> = (0..height)
            .flat_map(|y| (0..width).flat_map(move |x| [x as u8 ^ seed, y as u8, (x + 3 * y) as u8, 255]))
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
}
