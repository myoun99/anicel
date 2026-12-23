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
    sync::{
        Arc,
        atomic::{AtomicBool, Ordering},
        mpsc,
    },
    time::Duration,
};

use super::Surface;
#[cfg(windows)]
use super::surface_format;
use crate::device::{Engine, Sent, let_go_unwaited};
use crate::fail;
#[cfg(windows)]
use crate::kernels::composite::drawn::Floor;
use crate::kernels::composite::{Paint, paint_of};
use crate::told::{Listener, Telling};

/// How far apart the rows of a picture stand that a look reads ([`Rows`]).
#[cfg(windows)]
const ROWS_APART: usize = 4;

/// How far apart the two texels of an [`Edge`] stand, along a row or down:
/// further than a soft brush's rim is steep.
#[cfg(windows)]
const EDGE: usize = 8;

/// How far a channel goes over an [`Edge`], at the least: what is fainter is
/// told from nothing by no one.
#[cfg(windows)]
const STEEP: i32 = 24;

/// How many edges a look tells by, at the least: a line's over some rows.
#[cfg(windows)]
const TELLING: usize = 64;

/// How long a look rests before it reads the picture again.
#[cfg(windows)]
const BETWEEN_READS: Duration = Duration::from_millis(100);

/// How long a look leaves the compositor to show what it was handed: some
/// frames of a 60 Hz screen's.
#[cfg(windows)]
const TILL_COMPOSED: Duration = Duration::from_millis(50);

/// What a look found ([`gpu_engine_under_look`]), told once whatever becomes
/// of it: that the picture is seen, where it is given up.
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

/// Some rows of a picture that is up, as they stood when they were read:
/// each [`ROWS_APART`]th.
#[cfg(windows)]
#[derive(Clone)]
struct Rows {
    /// Where the picture has its corner, in the window's pixels.
    at: (i32, i32),
    /// Its texels a row, and the bytes from one row to the next.
    width: usize,
    stride: usize,
    /// Whether a texel's first channel is its blue, as the window's is.
    blue_first: bool,
    texels: Vec<u8>,
}

/// Where a picture goes from one colour to another: from the texel `x` of
/// the read row `line` to the one [`EDGE`] further along it, or down from
/// it, `channel` goes as far as `goes`.
#[cfg(windows)]
struct Edge {
    x: usize,
    line: usize,
    down: bool,
    channel: usize,
    goes: i32,
}

#[cfg(windows)]
impl Edge {
    /// The texel it goes to, and the read row of it.
    fn to(x: usize, line: usize, down: bool) -> (usize, usize) {
        if down { (x, line + EDGE / ROWS_APART) } else { (x + EDGE, line) }
    }

    /// Whether what goes as far as `goes` where it stands goes its way, a
    /// `part`th as far at the least.
    fn is_gone(&self, goes: i32, part: i32) -> bool {
        goes * self.goes.signum() * part >= self.goes.abs()
    }
}

#[cfg(windows)]
impl Rows {
    /// Whether these lie where `other` does, texel on texel.
    fn lie_as(&self, other: &Self) -> bool {
        (self.at, self.width, self.texels.len()) == (other.at, other.width, other.texels.len())
    }

    /// How far `channel` goes there ([`Edge`]) — none past the picture.
    fn goes(&self, x: usize, line: usize, down: bool, channel: usize) -> Option<i32> {
        let value = |(x, line): (usize, usize)| {
            (x < self.width).then(|| self.texels.get(line * self.stride + x * 4 + channel).copied().map(i32::from))?
        };
        Some(value(Edge::to(x, line, down))? - value((x, line))?)
    }

    /// The edges these have that `first`, which lie as they do, have not.
    fn edges_since(&self, first: &Self) -> Vec<Edge> {
        let lines = self.texels.len().div_ceil(self.stride);
        let places = (0..lines).flat_map(|line| (0..self.width).flat_map(move |x| [(x, line, false), (x, line, true)]));
        places
            .filter_map(|(x, line, down)| {
                let (channel, goes) = (0..3)
                    .filter_map(|channel| Some((channel, self.goes(x, line, down, channel)?)))
                    .max_by_key(|(_, goes)| goes.abs())?;
                let went = first.goes(x, line, down, channel)?;
                (goes.abs() >= STEEP && (goes - went).abs() >= STEEP).then_some(Edge { x, line, down, channel, goes })
            })
            .collect()
    }

    /// Whether `edge` is an edge of these still.
    fn have(&self, edge: &Edge) -> bool {
        self.goes(edge.x, edge.line, edge.down, edge.channel).is_some_and(|goes| edge.is_gone(goes, 2))
    }

    /// Whether `shown` has `edges`, which are these rows': a quarter of
    /// them, for the docks lie over much of the canvas, and a quarter as
    /// steep, for what Flutter dims it by.
    fn are_seen(&self, edges: &[Edge], shown: &display::Shown) -> bool {
        let value = |(x, line): (usize, usize), channel: usize| {
            let x = u32::try_from(self.at.0 + x as i32).ok().filter(|x| *x < shown.width)?;
            let y = u32::try_from(self.at.1 + (line * ROWS_APART) as i32).ok().filter(|y| *y < shown.height)?;
            let channel = if self.blue_first { channel } else { 2 - channel };
            shown.pixels.get((y * shown.width + x) as usize * 4 + channel).copied().map(i32::from)
        };
        let (mut told, mut seen) = (0, 0);
        for edge in edges {
            let from = value((edge.x, edge.line), edge.channel);
            let to = value(Edge::to(edge.x, edge.line, edge.down), edge.channel);
            if let (Some(from), Some(to)) = (from, to) {
                told += 1;
                seen += usize::from(edge.is_gone(to - from, 4));
            }
        }
        seen * 4 >= told
    }
}

/// Whether what the window shows (`shown`) is the picture that is up, whose
/// rows `next` reads as it stands from then on: by the edges it comes to
/// have as it is drawn on, which the window has too where it is seen. None
/// where no more is read or shown before it is told.
///
/// 🚨BY WHAT IS DRAWN, NOT BY WHAT COLOUR IS SEEN: where nothing is beneath
/// the window a hole over it shows one colour, and which is not known —
/// 🔬2026-12-23 white in the app, and black in a window of a test's. ↩️Till
/// that day this asked whether the picture's colours were there, black left
/// out: white paper was seen through five holes of five over nothing. One
/// colour has no edges, and what Flutter draws over the hole has others.
///
/// ⛔NOT TOLD BY WHAT DOES NOT TELL (관제 2026-12-23: 「멀쩡한데 지금 길로
/// 돌아가 버리는 것도 틀린 것입니다」): a line as good as its paper has no
/// edge, and it goes on to what is drawn next. An edge gone again by the
/// time the window was read — of a box that is dragged — tells nothing
/// either; and unseen is what two changes say one after another, for the
/// most of one may lie beneath the docks.
#[cfg(windows)]
fn looks(mut next: impl FnMut() -> Option<Rows>, mut shown: impl FnMut() -> Option<display::Shown>) -> Option<bool> {
    let mut first = next()?;
    let mut unseen = 0;
    loop {
        let now = next()?;
        if !now.lie_as(&first) {
            first = now;
            continue;
        }
        let mut edges = now.edges_since(&first);
        if edges.len() < TELLING {
            continue;
        }
        let shown = shown()?;
        let after = next()?;
        edges.retain(|edge| after.lie_as(&now) && after.have(edge));
        if edges.len() < TELLING {
            continue;
        }
        if now.are_seen(&edges, &shown) {
            return Some(true);
        }
        unseen += 1;
        if unseen == 2 {
            return Some(false);
        }
        first = after;
    }
}

/// A look on its way ([`Under::look`]): whether it wants the rows of the
/// picture shown next, and where they go.
#[cfg(windows)]
struct Looking {
    wants: Arc<AtomicBool>,
    rows: mpsc::Sender<Rows>,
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
    /// The look the pictures shown are read for, till it has told.
    looking: Option<Looking>,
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
                Some(Self { screen, beneath, made_for: None, floor: (format, Floor::onto(engine, format)), looking: None })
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
    fn laid(&mut self, engine: &Engine, picture: &wgpu::Texture, floor: Paint) -> Option<wgpu::SurfaceTexture> {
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
        let mut encoder = engine.device().create_command_encoder(&wgpu::CommandEncoderDescriptor::default());
        encoder.copy_texture_to_texture(picture.as_image_copy(), next.texture.as_image_copy(), asked.0);
        if self.floor.0 != asked.1 {
            self.floor = (asked.1, Floor::onto(engine, asked.1));
        }
        self.floor.1.lie_under(engine, &mut encoder, &next.texture, floor)?;
        engine.queue.submit([encoder.finish()]);
        Some(next)
    }

    /// `picture` up on the screen over `floor`, its corner at `at` of the
    /// window's pixels.
    fn show(&mut self, engine: &Engine, picture: &wgpu::Texture, floor: Paint, at: (i32, i32)) -> Option<()> {
        let laid = self.laid(engine, picture, floor)?;
        if let Some(looking) = &self.looking
            && looking.wants.swap(false, Ordering::Relaxed)
        {
            Self::read(engine, &laid.texture, at, looking.rows.clone());
        }
        engine.queue.puts_up(laid);
        self.stands(Some(at))
    }

    /// Looks whether the pictures shown from here on are what the window
    /// shows, on a thread of its own ([`looks`]), and tells `looked` of it.
    /// The look before it, where that has not told, is given up.
    fn look(&mut self, looked: Looked) {
        let wants = Arc::new(AtomicBool::new(false));
        let (to, rows) = mpsc::channel();
        self.looking = Some(Looking { wants: wants.clone(), rows: to });
        let window = self.beneath.window();
        std::thread::spawn(move || {
            let next = || {
                std::thread::sleep(BETWEEN_READS);
                wants.store(true, Ordering::Relaxed);
                rows.recv().ok()
            };
            let shown = || {
                std::thread::sleep(TILL_COMPOSED);
                display::shown_of(window)
            };
            if let Some(seen) = looks(next, shown) {
                looked.finds(seen);
            }
        });
    }

    /// Sends `rows` those of `picture`, as they are now: waited for by none.
    fn read(engine: &Engine, picture: &wgpu::Texture, at: (i32, i32), rows: mpsc::Sender<Rows>) {
        let row = picture.width() * 4;
        let padded = row.div_ceil(wgpu::COPY_BYTES_PER_ROW_ALIGNMENT) * wgpu::COPY_BYTES_PER_ROW_ALIGNMENT;
        let read = (0..picture.height()).step_by(ROWS_APART);
        let buffer = engine.device().create_buffer(&wgpu::BufferDescriptor {
            label: Some("a look at the screen beneath"),
            size: u64::from(padded) * read.len() as u64,
            usage: wgpu::BufferUsages::COPY_DST | wgpu::BufferUsages::COPY_SRC,
            mapped_at_creation: false,
        });
        let mut encoder = engine.device().create_command_encoder(&wgpu::CommandEncoderDescriptor::default());
        for (line, y) in read.enumerate() {
            encoder.copy_texture_to_buffer(
                wgpu::TexelCopyTextureInfo { origin: wgpu::Origin3d { x: 0, y, z: 0 }, ..picture.as_image_copy() },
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
        let (width, stride) = (picture.width() as usize, padded as usize);
        let blue_first = picture.format() == wgpu::TextureFormat::Bgra8Unorm;
        engine.read_buffer_then(&buffer, move |texels| {
            if let Some(texels) = texels {
                // To no one where the look was given up meanwhile.
                let _ = rows.send(Rows { at, width, stride, blue_first, texels: texels.to_vec() });
            }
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

    fn stands(&mut self, _: Option<(i32, i32)>) -> Option<()> {
        match *self {}
    }

    fn look(&mut self, _: Looked) {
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
/// window's pixels, over the floor `light`, `dark`, `cell`, `origin_x` and
/// `origin_y` say ([`paint_of`]): copied whole as it stands once what was
/// handed over before this has drawn it, and seen from the compositor's next
/// frame on, whatever Flutter draws meanwhile. `surface` may be drawn on again
/// behind this, in turn. Waited for by none; a failure is the next done's
/// ([`Engine::posted`]).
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
        under.show(&engine, &surface.texture, floor, (x, y))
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

/// Looks whether what is shown on `under` from here on is what the app's
/// window shows there, as the compositor has it, and tells `told` so by
/// `number`, once: as soon as what is drawn on it tells — false where it is
/// not seen. True as well where the look is given up: for the next, or as
/// `under` is let go of. Waited for by none.
///
/// The app asks it once it has laid a hole over the picture: where the
/// compositor shows none of what is beneath a window, that hole is all the
/// user would see of the canvas.
///
/// # Safety
/// As [`gpu_engine_under_show`]'s; `told` is one any thread may call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_under_look(engine: *const Engine, under: *mut Under, told: Listener, number: u64) {
    let looked = Looked { telling: told.now(), number, seen: true };
    let handed = Sent(under);
    // SAFETY: see the function's contract.
    unsafe { &*engine }.posted(move || {
        // SAFETY: as in [`gpu_engine_under_show`].
        unsafe { &mut *handed.taken() }.look(looked);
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
    use std::cell::Cell;
    use std::sync::Mutex;
    use std::sync::atomic::Ordering;
    use std::time::{Duration, Instant};

    use windows::Win32::Foundation::{COLORREF, HWND, LPARAM, LRESULT, TRUE, WPARAM};
    use windows::Win32::Graphics::Dwm::{DWMWA_CLOAK, DwmSetWindowAttribute};
    use windows::Win32::Graphics::Gdi::CreateSolidBrush;
    use windows::Win32::UI::WindowsAndMessaging::{
        CreateWindowExW, DefWindowProcW, DestroyWindow, DispatchMessageW, MSG, PM_REMOVE,
        PeekMessageW, RegisterClassW, SW_SHOWNOACTIVATE, ShowWindow, WINDOW_STYLE, WNDCLASSW, WS_CHILD,
        WS_EX_NOACTIVATE, WS_EX_TOOLWINDOW, WS_POPUP, WS_VISIBLE,
    };
    use windows::core::{HSTRING, PCWSTR, w};

    use super::{Looked, Paint, ROWS_APART, Rows, Under, looks};
    use crate::told::Listener;
    use crate::device::{Engine, storage_texture};
    use crate::testing::a_device_of_its_own;

    /// A window of the test's own, never shown.
    pub(crate) struct Hidden(HWND);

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

    /// What each look of the tests' found, by its number.
    static FOUND: Mutex<Vec<(u64, bool)>> = Mutex::new(Vec::new());

    extern "C" fn found(number: u64, seen: bool) {
        FOUND.lock().unwrap().push((number, seen));
    }

    /// The size of the pictures the looks in a window are of.
    const LOOKED_AT: (u32, u32) = (64, 56);

    /// The paper and the ink of a picture looked at, as its three channels
    /// are stored: no channel of one near another's.
    const PAPER: [u8; 3] = [200, 100, 20];
    const INK: [u8; 3] = [20, 100, 200];

    /// Paper with as many bars of ink down it as `bars`.
    fn barred(engine: &Engine, format: wgpu::TextureFormat, bars: u32) -> wgpu::Texture {
        painted(engine, LOOKED_AT, format, |x, _| match (8..12).contains(&(x % 16)) && x / 16 < bars {
            true => INK,
            false => PAPER,
        })
    }

    /// What a look told by `number` finds of a picture a bar more is drawn on
    /// whenever it has read the last one twice — each shown at the corner
    /// `at` as the look asks for it, and `then` done to the window. The
    /// window's thread, this one, answers meanwhile. It tells once.
    fn found_by_a_look(
        under: &mut Under,
        engine: &Engine,
        format: wgpu::TextureFormat,
        number: u64,
        mut then: impl FnMut(&mut Under),
    ) -> bool {
        let told = || FOUND.lock().unwrap().iter().filter(|(of, _)| *of == number).map(|(_, seen)| *seen).collect::<Vec<_>>();
        under.look(Looked { telling: Listener::of(found).now(), number, seen: true });
        let end = Instant::now() + Duration::from_secs(20);
        let mut reads = 0;
        while told().is_empty() {
            assert!(Instant::now() < end, "a look that tells nothing after {reads} reads");
            answers_its_window();
            if under.looking.as_ref().is_some_and(|looking| looking.wants.load(Ordering::Relaxed)) {
                reads += 1;
                under.show(engine, &barred(engine, format, reads / 2), GREEN, (9, 5)).expect("shown");
                let wants = under.looking.as_ref().is_some_and(|looking| looking.wants.load(Ordering::Relaxed));
                assert!(!wants, "one read an ask");
                then(under);
            }
            std::thread::sleep(Duration::from_millis(5));
        }
        assert_eq!(told().len(), 1, "told once");
        told()[0]
    }

    #[test]
    fn a_look_tells_a_picture_the_window_shows_from_one_it_does_not() {
        let turn = a_device_of_its_own();
        let engine = turn.engine();
        let app = Hidden::new();
        app.composed_unseen();
        let beneath = |window: &Hidden| {
            let beneath = display::Beneath::of(window.0).expect("a place beneath the window");
            Under::new(&engine, beneath).expect("a screen beneath the window")
        };
        let flutters = app.within();
        let mut under = beneath(&flutters);
        use wgpu::TextureFormat::{Bgra8Unorm, Rgba8Unorm};
        for (format, number) in [(Bgra8Unorm, 0), (Rgba8Unorm, 1)] {
            assert!(found_by_a_look(&mut under, &engine, format, number, |_| ()), "it is seen, in {format:?}");
        }

        // Nothing beneath the window, and what a hole over it shows: what the
        // system has there, white, and what the paper is.
        let nothing = |under: &mut Under| under.stands(None).expect("nothing beneath");
        assert!(!found_by_a_look(&mut under, &engine, Bgra8Unorm, 2, nothing), "nothing is");
        // The first of a window's children lies over the next.
        drop((under, flutters));
        for (color, number) in [([255; 3], 3), (PAPER, 4)] {
            let hole = app.within_painted(color);
            let mut under = beneath(&hole);
            // Composed some frames after it is made.
            let end = Instant::now() + Duration::from_secs(5);
            loop {
                answers_its_window();
                let shown = display::shown_of(under.beneath.window()).expect("shown").pixels;
                if shown[..3] == color {
                    break;
                }
                assert!(Instant::now() < end, "⛔premise: the window shows {color:?}, and not {:?}", &shown[..3]);
                std::thread::sleep(Duration::from_millis(5));
            }
            assert!(!found_by_a_look(&mut under, &engine, Bgra8Unorm, number, nothing), "{color:?} is not the picture");
        }

        // Given up for the next, and as the screen goes: told all the same.
        let last = app.within();
        let mut under = beneath(&last);
        for number in [5, 6] {
            under.look(Looked { telling: Listener::of(found).now(), number, seen: true });
        }
        let given_up = |number: u64| {
            let end = Instant::now() + Duration::from_secs(5);
            while !FOUND.lock().unwrap().contains(&(number, true)) {
                assert!(Instant::now() < end, "look {number} is told of by nothing");
                std::thread::sleep(Duration::from_millis(5));
            }
        };
        given_up(5);
        assert!(!FOUND.lock().unwrap().iter().any(|(number, _)| *number == 6), "the next goes on");
        drop(under);
        given_up(6);
    }

    /// Rows of a picture 40 texels wide and 80 high, blue first, its corner
    /// at (2, 3) of the window, and what `texel` says at each place.
    fn rows(texel: impl Fn(usize, usize) -> [u8; 3]) -> Rows {
        let texels = (0..80).step_by(ROWS_APART).flat_map(|y| (0..40).map(move |x| (x, y)));
        let texels = texels.flat_map(|(x, y)| {
            let [blue, green, red] = texel(x, y);
            [blue, green, red, 255]
        });
        Rows { at: (2, 3), width: 40, stride: 160, blue_first: true, texels: texels.collect() }
    }

    /// The window with `texel` where those rows have it.
    fn window(texel: impl Fn(usize, usize) -> [u8; 3]) -> display::Shown {
        let pixels = (0..83usize).flat_map(|y| (0..42usize).map(move |x| (x, y))).flat_map(|(x, y)| {
            let [blue, green, red] = if x < 2 || y < 3 { [7; 3] } else { texel(x - 2, y - 3) };
            [blue, green, red, 0]
        });
        display::Shown { width: 42, height: 83, pixels: pixels.collect() }
    }

    /// What is told of `reads`, one after another, the window looking as
    /// `shown` — and how often it was read.
    fn told(reads: Vec<Rows>, shown: impl Fn() -> display::Shown) -> (Option<bool>, usize) {
        let (mut reads, looked) = (reads.into_iter(), Cell::new(0));
        let told = looks(
            || reads.next(),
            || {
                looked.set(looked.get() + 1);
                Some(shown())
            },
        );
        (told, looked.get())
    }

    /// Paper of one colour with a line of `ink` across it, down at `at`.
    fn lined(paper: [u8; 3], ink: [u8; 3], at: usize) -> impl Fn(usize, usize) -> [u8; 3] + Copy {
        move |x, _| if (at..at + 3).contains(&x) { ink } else { paper }
    }

    const WHITE: [u8; 3] = [255; 3];
    const BLACK: [u8; 3] = [0; 3];

    #[test]
    fn a_line_drawn_is_seen_where_the_window_has_it_and_not_where_it_shows_one_colour() {
        let line = lined(WHITE, BLACK, 12);
        let other = |x, y| if x < 20 { line(x, y) } else { lined(WHITE, BLACK, 28)(x, y) };
        let drawn = || vec![rows(|_, _| WHITE), rows(line), rows(line), rows(other), rows(other)];
        assert_eq!(told(drawn(), || window(line)), (Some(true), 1));
        // Half as bright, as Flutter's shade over it has it.
        assert_eq!(told(drawn(), || window(|x, y| line(x, y).map(|v| v / 2))), (Some(true), 1));
        // Along a row, where only what is above and below it tells.
        let along = |_, y: usize| if (20..26).contains(&y) { BLACK } else { WHITE };
        let reads = vec![rows(|_, _| WHITE), rows(along), rows(along)];
        assert_eq!(told(reads, || window(along)), (Some(true), 1));
        // Whatever one colour a hole over nothing shows.
        for hole in [WHITE, BLACK, [128; 3]] {
            assert_eq!(told(drawn(), || window(|_, _| hole)), (Some(false), 2), "{hole:?}");
        }
        // Edges of something else there: going the other way, and a few that
        // go alike.
        assert_eq!(told(drawn(), || window(|x, y| line(x, y).map(|v| 255 - v))), (Some(false), 2));
        let marks = |x, y| if y < 12 { line(x, y) } else { WHITE };
        assert_eq!(told(drawn(), || window(marks)), (Some(false), 2));
    }

    #[test]
    fn what_can_not_tell_says_nothing_and_goes_on_to_what_is_drawn_next() {
        let paper = || rows(|_, _| WHITE);
        let nothing = || window(|_, _| WHITE);
        // White on white, a tint, and a dot.
        let tint = |x, _| if x > 20 { [240; 3] } else { WHITE };
        let dot = |x, y| if x == 20 && y < 12 { BLACK } else { WHITE };
        assert_eq!(told(vec![paper(), paper(), rows(tint), rows(dot), rows(dot)], nothing), (None, 0));
        // And then a line: against what was read first.
        let line = lined(WHITE, BLACK, 12);
        let after = vec![paper(), rows(tint), rows(line), rows(line)];
        assert_eq!(told(after, || window(line)), (Some(true), 1));
        // What stood there as it was read first tells nothing.
        assert_eq!(told(vec![rows(line), rows(line), rows(line)], nothing), (None, 0));
        // Gone again by the time the window was read, as a box dragged has it.
        let dragged = (0..9).map(|at| rows(lined(WHITE, BLACK, at * 4))).collect();
        let (told, looked) = told(dragged, nothing);
        assert_eq!(told, None);
        assert!(looked > 1, "⛔premise: the window was read");
    }

    #[test]
    fn unseen_is_what_two_changes_say_one_after_another() {
        let (line, all) = (lined(WHITE, BLACK, 12), lined(BLACK, WHITE, 26));
        let reads = || vec![rows(|_, _| WHITE), rows(line), rows(line), rows(all), rows(all)];
        let looked = Cell::new(0);
        // The first beneath a dock, the second not.
        let docked = || {
            looked.set(looked.get() + 1);
            if looked.get() == 1 { window(|_, _| [30; 3]) } else { window(all) }
        };
        assert_eq!(told(reads(), docked), (Some(true), 2));
        // The same change is not asked of twice.
        let once = vec![rows(|_, _| WHITE), rows(line), rows(line), rows(line), rows(line)];
        assert_eq!(told(once, || window(|_, _| WHITE)), (None, 1));
        // Two thirds of a line beneath a dock.
        let reads = vec![rows(|_, _| WHITE), rows(line), rows(line)];
        assert_eq!(told(reads, || window(|x, y| if y < 52 { [30; 3] } else { line(x, y) })), (Some(true), 1));
    }

    #[test]
    fn a_picture_that_lies_elsewhere_is_looked_at_anew() {
        let line = lined(WHITE, BLACK, 12);
        let moved = |texel: &dyn Fn(usize, usize) -> [u8; 3]| Rows { at: (6, 3), ..rows(texel) };
        // Another picture elsewhere is no change of the one before it.
        let reads = vec![rows(|_, _| WHITE), moved(&line), moved(&line)];
        assert_eq!(told(reads, || window(|_, _| WHITE)), (None, 0));
        // Moved while the window was read: neither that change nor the one
        // after it, read once where it lies now, says anything.
        let more = lined(WHITE, BLACK, 26);
        let reads = vec![rows(|_, _| WHITE), rows(line), moved(&line), moved(&more), moved(&more)];
        assert_eq!(told(reads, || window(|_, _| WHITE)), (None, 1));
        // Past the window, none of it tells.
        let past = |texel: &dyn Fn(usize, usize) -> [u8; 3]| Rows { at: (-60, 3), ..rows(texel) };
        let reads = vec![past(&|_, _| WHITE), past(&line), past(&line)];
        assert_eq!(told(reads, || window(|_, _| WHITE)), (Some(true), 1));
    }
}
