//! The export's C ABI (screen-on-the-engine 2c, gpu-export-path ①): the
//! conversions a frame takes before its readback, each its own call and
//! each pass compiled where it is first asked, and what each put read out
//! (저장 23:17): mapped once, then copied row by row straight into wherever
//! its writer takes it — an encoder's planes, a codec's packed buffer, a
//! PNG's rows without their padding — with no copy between.
//!
//! A frame is one as the screen shows it ([`gpu_engine_export_shown`],
//! ①⑴) or one the export makes ([`gpu_engine_export_blank`], ①⑵).
//! 🚨NO VERB OF A FRAME WAITS FOR THE ENGINE'S THREAD (card the-ui-isolate-
//! still-waits-for-the-gpu-in-places, 2026-12-29): each hands its body to
//! that thread (`Engine::posted`) and what it makes to its caller at once —
//! a frame or a cover to come ([`ToCome`]), a readout to come
//! ([`readout_to_come`]) — and one refused is told by what reads it: a
//! frame laid of it is refused as it was, and the bytes at last by why
//! ([`gpu_engine_export_stands_then`], [`gpu_engine_readout_rows`]). ⛔None
//! of them alone: a verb that waits stands behind the bodies the others
//! handed over. 🔬Windowless on the main PC, a frame of 1920 × 1080: each
//! stood the app's isolate 0.5–1.4 ms (p50), five of them a frame, and
//! 12–61 ms where the engine's thread was at something else.
//!
//! ↩️Till 2026-11-17 each conversion had a second call, for a run's output
//! tiles (`Composited`): none of the app's reached them after 4f10d408f,
//! and they went (card the-export-s-tile-entries-have-no-caller).

#[cfg(test)]
mod spares_tests;
#[cfg(test)]
mod tests;

use std::sync::OnceLock;
use std::sync::atomic::{AtomicU64, Ordering};

use super::{
    Clear, Cover, Lay, Nv12, Nv12Shape, Opaque, OverGround, Picture, PngFilter, Shot, Shown, Source, Straight,
};
use crate::device::{Engine, Sent, let_go, let_go_unwaited};
use crate::{fail, take_last_error};
use crate::kernels::composite::{Lent, Spares};
use crate::kernels::shared::{Counted, buffer_holds};
use crate::platform::Surface;
use crate::told::Listener;

/// The export's passes, compiled ahead by the app once what a hand needs
/// is ([`gpu_engine_export_warm`]), and where one is first asked till
/// then.
///
/// ↩️Till 2026-11-14 the lay alone was compiled ahead (6696e3600: 「a
/// still asks no NV12, a movie no PNG」 — no one's word), and the first
/// file of a kind compiled its conversion on the thread the app's
/// frames are built on (🗣️관제 2026-11-10 18:14, gpu-canonical-store ⑦:
/// 「선 = UI 스레드가 직접 하는 커널 컴파일 0개」; 2026-11-14 03:33, card
/// a-first-mesh-warp-…: 「내보내기 변환 일곱은 뒤 목록」).
pub struct Export {
    nv12: Nv12,
    over_ground: OverGround,
    clear: Clear,
    opaque: Opaque,
    png: PngFilter,
    straight: Straight,
    lay: Lay,
    shot: Shot,
}

/// What a pass put: its buffer, the bytes of it its writer takes, and —
/// once [`gpu_engine_readout_map_then`] has — their copy the CPU maps.
pub struct Readout {
    /// What the pass put — none for a pool's tiles on their way, gathered
    /// and mapped on the engine's thread and handed to [`Self::mapped`]
    /// there ([`readout_to_come`]).
    out: Option<Lent>,
    bytes: u64,
    /// The spares its copy goes back to, where it is one of them
    /// ([`Self::staged`]).
    home: Option<Spares>,
    /// How its wait ended, once one has: the buffer the CPU maps — or why
    /// there is none, kept of a wait its caller did not stay for
    /// ([`gpu_engine_readout_map_then`]), which has no one to fail to.
    mapped: Option<Result<wgpu::Buffer, String>>,
}

impl Drop for Readout {
    /// Its copy goes back to the spares it was taken of, the CPU mapping it
    /// no more; one that was not mapped is let go of (`Spares::to_read`).
    fn drop(&mut self) {
        if let (Some(home), Some(Ok(mapped))) = (&self.home, &self.mapped) {
            mapped.unmap();
            home.given(mapped.clone());
        }
    }
}

/// The bytes every readout alive reads — of what a pass put, or of the
/// tiles a pool gathered —, counted where one is made and
/// freed ([`gpu_engine_readout_live_bytes`]). A readout is one read's:
/// what is still counted once the read is over was never freed.
static READOUT_BYTES: AtomicU64 = AtomicU64::new(0);

/// A readout handed to the engine's thread for the length of a wait its
/// caller did not stay for ([`Readout::map_then`], [`readout_to_come`]).
pub(crate) struct Waited(*mut Readout);

// SAFETY: nothing else has the readout till its wait has ended
// ([`Readout::map_then`]'s contract).
unsafe impl Send for Waited {}

impl Waited {
    /// What a pass put, or why it put nothing, as the readout's bytes come.
    ///
    /// # Safety
    /// The readout is live, and nothing else reads what it was put.
    unsafe fn puts(self, put: Option<Lent>) {
        // SAFETY: see the function's contract.
        match put {
            Some(out) => unsafe { (*self.0).out = Some(out) },
            None => unsafe { self.end(Err(take_last_error())) },
        }
    }

    /// # Safety
    /// The readout is live, and nothing else has it.
    pub(crate) unsafe fn end(self, ended: Result<wgpu::Buffer, String>) {
        // SAFETY: see the function's contract.
        unsafe { (*self.0).mapped = Some(ended) };
    }
}

/// The readout of `bytes` of what `pass` puts, handed out at once: the pass
/// runs on the engine's thread, before any body handed there after this one
/// reads it. Where it puts nothing, the readout's rows are refused by why.
///
/// `pass` reads what it was lent there, let go of behind it.
#[track_caller]
fn put_unwaited(
    engine: &Engine,
    bytes: u64,
    pass: impl FnOnce(&Engine) -> Option<Lent> + 'static,
) -> *mut Readout {
    let (readout, waited) = readout_to_come(engine, bytes);
    let handed = Sent((engine.clone(), waited, pass));
    engine.posted(move || {
        let (engine, waited, pass) = handed.taken();
        // SAFETY: the readout is freed on this thread, after this, and what
        // reads what it was put is handed there after this.
        unsafe { waited.puts(pass(&engine)) };
        Some(())
    });
    readout
}

/// What a verb here hands out as it is asked, before the body it hands the
/// engine's thread has made it: a frame, a cover. Read on that thread
/// alone, by bodies handed there after — but whether it stands.
pub struct ToCome<T> {
    made: OnceLock<T>,
    /// Why it is refused: it was not made, or something laid on it was
    /// refused. The first why is kept.
    refused: OnceLock<String>,
}

impl<T> ToCome<T> {
    /// What it is; none, with why, where it is refused.
    fn its(&self) -> Option<&T> {
        match self.refused.get() {
            Some(why) => fail(why.clone()),
            None => self.made.get().or_else(|| fail("a frame is asked of before it is made")),
        }
    }

    /// It is refused from here on, by the last error of the thread that
    /// makes it.
    fn is_refused(&self) {
        let _ = self.refused.set(take_last_error());
    }
}

/// What `make` makes on the engine's thread, handed out at once
/// ([`ToCome`]).
#[track_caller]
fn made_unwaited<T: 'static>(
    engine: &Engine,
    make: impl FnOnce(&Engine) -> Option<T> + 'static,
) -> *mut ToCome<T> {
    let to_come = engine.hands(ToCome { made: OnceLock::new(), refused: OnceLock::new() });
    let handed = Sent((engine.clone(), to_come, make));
    engine.posted(move || {
        let (engine, to_come, make) = handed.taken();
        // SAFETY: it is let go of on this thread, after this.
        let to_come: &ToCome<T> = unsafe { &*to_come };
        match make(&engine) {
            Some(made) => drop(to_come.made.set(made)),
            None => to_come.is_refused(),
        }
        Some(())
    });
    to_come
}

/// `lay` run on `onto` on the engine's thread, its caller waiting for none
/// of it: where it is refused, `onto` is, and what is laid on it after is
/// not.
///
/// # Safety
/// `onto` and what `lay` reads are live, let go of after this.
#[track_caller]
unsafe fn laid_unwaited(
    engine: &Engine,
    onto: *const ToCome<Shown>,
    lay: impl FnOnce(&Engine, &Shown) -> Option<()> + 'static,
) {
    let handed = Sent((engine.clone(), onto, lay));
    engine.posted(move || {
        let (engine, onto, lay) = handed.taken();
        // SAFETY: it is let go of on this thread, after this (the
        // function's contract).
        let onto = unsafe { &*onto };
        if onto.its().and_then(|frame| lay(&engine, frame)).is_none() {
            onto.is_refused();
        }
        Some(())
    });
}

/// A readout of `bytes` whose bytes are still on their way — gathered and
/// mapped on the engine's thread, its caller waiting for none of it
/// (`gpu_engine_pool_readout_then`) — and where they come to it once they
/// are, or why they did not ([`Waited::end`]).
pub(crate) fn readout_to_come(engine: &Engine, bytes: u64) -> (*mut Readout, Waited) {
    let counted = Counted::among(&READOUT_BYTES, bytes);
    let readout = engine.hands_counted(Readout { out: None, bytes, home: None, mapped: None }, counted);
    (readout, Waited(readout))
}

/// The export's passes, none compiled yet, `engine`'s to let go of.
///
/// # Safety
/// `engine` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_export_new(engine: *const Engine) -> *mut Export {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    engine.hands(Export {
        nv12: Nv12::new(),
        over_ground: OverGround::new(),
        clear: Clear::new(),
        opaque: Opaque::new(),
        png: PngFilter::new(),
        straight: Straight::new(),
        lay: Lay::new(),
        shot: Shot::new(),
    })
}

/// # Safety
/// `export` came from `gpu_engine_export_new`, and its engine is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_export_free(export: *mut Export) {
    // SAFETY: see the function's contract.
    unsafe { let_go(export) };
}

/// Compiles every pass for the frames the export makes and for frames
/// shown on surfaces laid `bgra` or not — on the thread that asks, which an
/// app keeps off the one its frames are built on — so no frame laid, and
/// none converted for a file of any kind, compiles where it is first
/// asked.
///
/// ⏳Each conversion for both reads, as the lay — 브러시/렌더링 2026-11-14,
/// the user asleep; theirs to overturn. The app hands a conversion the
/// frames the export made alone today (read, not pinned), and the six
/// pipelines of the other read are compiled for no run; but a frame
/// shown is one the bindings take there, and what compiles here is no
/// one's wait.
///
/// # Safety
/// Both are live, `export` on `engine`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_export_warm(export: *const Export, engine: *const Engine, bgra: bool) {
    // SAFETY: see the function's contract.
    let (export, engine) = unsafe { (&*export, &*engine) };
    engine.on_thread(|| {
        let read_a_frame = [
            &export.lay.pipelines,
            &export.nv12.pipelines,
            &export.over_ground.pipelines,
            &export.clear.pipelines,
            &export.opaque.pipelines,
            &export.straight.pipelines,
        ];
        for pass in read_a_frame {
            pass.warm(engine, bgra);
        }
        export.png.warm(engine, bgra);
        export.shot.warm(engine);
    })
}

/// The picture of `width` × `height` from the top-left texel of
/// `surface` — a frame as the screen shows it, premultiplied — copied on
/// the GPU for the conversions of a frame shown (`gpu_engine_export_shown_*`):
/// what the canvas shows is what a file is made of, and nothing crosses to
/// the CPU before a writer's bytes. Handed out at once ([`ToCome`]).
///
/// # Safety
/// Both are live, `surface` made on `engine`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_export_shown(
    engine: *const Engine,
    surface: *const Surface,
    width: u32,
    height: u32,
) -> *mut ToCome<Shown> {
    // SAFETY: see the function's contract.
    let (engine, texture) = unsafe { (&*engine, (*surface).texture.clone()) };
    made_unwaited(engine, move |engine| Shown::of(engine, &texture, Picture { width, height }))
}

/// Lets `shown` go behind every body handed over before — those that make
/// it and read it among them —, its caller waiting for none of it.
///
/// # Safety
/// `shown` came from one of the calls that hand a frame out, and its engine
/// is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_export_shown_free(shown: *mut ToCome<Shown>) {
    // SAFETY: see the function's contract.
    unsafe { let_go_unwaited(shown) };
}

/// Tells `then` of `wait` once every body handed over for `frame` before
/// this has run, and whether it stands: a frame made and laid, none of it
/// refused. From the engine's thread, its caller waiting for none of it —
/// and for no GPU. Why it does not, [`gpu_engine_export_stands`] says.
///
/// # Safety
/// Both are live, `frame` let go of after this. `then` is one any thread
/// may call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_export_stands_then(
    engine: *const Engine,
    frame: *const ToCome<Shown>,
    then: Listener,
    wait: u64,
) {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    let (then, handed) = (then.now(), Sent(frame));
    engine.posted(move || {
        let frame = handed.taken();
        // SAFETY: it is let go of on this thread, after this (the contract).
        then.tell(wait, unsafe { gpu_engine_export_stands(frame) });
        Some(())
    });
}

/// Whether `frame` stands, as the last body run for it left it; false says
/// why in the last error.
///
/// # Safety
/// `frame` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_export_stands(frame: *const ToCome<Shown>) -> bool {
    // SAFETY: see the function's contract.
    unsafe { &*frame }.its().is_some()
}

/// A `width` × `height` frame the export makes, laid with `ground` —
/// straight RGBA8, red the low byte; an alpha of 0 leaves it clear — for
/// pictures to be laid over (`gpu_engine_export_lay`): its last picture,
/// which the conversions read as they read a frame shown. Handed out at
/// once ([`ToCome`]).
///
/// # Safety
/// Both are live, `export` on `engine`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_export_blank(
    export: *const Export,
    engine: *const Engine,
    width: u32,
    height: u32,
    ground: u32,
) -> *mut ToCome<Shown> {
    // SAFETY: see the function's contract.
    made_unwaited(unsafe { &*engine }, move |engine| {
        let frame = Shown::blank(engine, Picture { width, height })?;
        // SAFETY: the export is let go of with its engine, after this.
        unsafe { &*export }.lay.run(engine, &frame, Source::Solid(ground), u16::MAX, None, None)?;
        Some(frame)
    })
}

/// The picture of `width` × `height` from the top-left texel of `surface` —
/// a frame as the screen shows it, premultiplied — laid over `ground`,
/// straight RGBA8, red the low byte: a frame the export makes
/// ([`gpu_engine_export_blank`]), for more to be laid over it and for the
/// conversions. Each pixel takes of the picture what `cover` says, all of
/// it where that is null, within the pixels `within` names — [left, top,
/// right, bottom) — where that is not. Handed out at once ([`ToCome`]).
///
/// # Safety
/// Every pointer is live, made on `engine` and let go of after this, but
/// `cover` and `within`, which may be null; `within` holds four where it is
/// not.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_export_shot(
    export: *const Export,
    engine: *const Engine,
    surface: *const Surface,
    width: u32,
    height: u32,
    ground: u32,
    cover: *const ToCome<Cover>,
    within: *const i32,
) -> *mut ToCome<Shown> {
    // SAFETY: see the function's contract.
    let (engine, texture, within) =
        unsafe { (&*engine, (*surface).texture.clone(), edges(within)) };
    made_unwaited(engine, move |engine| {
        // SAFETY: both are let go of on this thread, after this.
        let (export, cover) = unsafe { (&*export, its_cover(cover)?) };
        export.shot.run(engine, &texture, Picture { width, height }, ground, (cover, within))
    })
}

/// The `length` bytes at `bytes`: none where it is null.
///
/// # Safety
/// `bytes` holds `length` bytes where it is not null.
unsafe fn held_bytes<'a>(bytes: *const u8, length: usize) -> &'a [u8] {
    if bytes.is_null() {
        return &[];
    }
    // SAFETY: see the function's contract.
    unsafe { std::slice::from_raw_parts(bytes, length) }
}

/// The `length` bytes at `rgba` — `width` × `height` premultiplied pixels,
/// four bytes each, red first, row after row — copied to the GPU as a
/// picture to lay over a frame (`gpu_engine_export_lay`): what the app
/// rasters of what it draws over one. Handed out at once ([`ToCome`]), the
/// bytes copied as they are handed over; refused where `length` is not the
/// picture's.
///
/// # Safety
/// `engine` is live; `rgba` holds `length` bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_export_upload(
    engine: *const Engine,
    rgba: *const u8,
    length: usize,
    width: u32,
    height: u32,
) -> *mut ToCome<Shown> {
    // SAFETY: see the function's contract.
    let (engine, rgba) = unsafe { (&*engine, held_bytes(rgba, length).to_vec()) };
    made_unwaited(engine, move |engine| Shown::uploaded(engine, &rgba, Picture { width, height }))
}

/// The `length` bytes at `alpha` — a byte for each of `width` × `height`
/// pixels, row after row: how much of what is laid each takes — copied to
/// the GPU as a frame's cover (`gpu_engine_export_lay`). Handed out at once
/// ([`ToCome`]), the bytes copied as they are handed over; refused where
/// `length` is not the frame's pixels.
///
/// # Safety
/// `engine` is live; `alpha` holds `length` bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_export_cover(
    engine: *const Engine,
    alpha: *const u8,
    length: usize,
    width: u32,
    height: u32,
) -> *mut ToCome<Cover> {
    // SAFETY: see the function's contract.
    let (engine, alpha) = unsafe { (&*engine, held_bytes(alpha, length).to_vec()) };
    made_unwaited(engine, move |engine| Cover::of(engine, &alpha, Picture { width, height }))
}

/// Lets `cover` go as [`gpu_engine_export_shown_free`] does a frame.
///
/// # Safety
/// `cover` came from `gpu_engine_export_cover`, and its engine is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_export_cover_free(cover: *mut ToCome<Cover>) {
    // SAFETY: see the function's contract.
    unsafe { let_go_unwaited(cover) };
}

/// What a frame the export made as `width` × `height`
/// (`gpu_engine_export_blank`) holds, to read back: its premultiplied RGBA,
/// red first, row after row with nothing between. Handed out at once
/// ([`put_unwaited`]).
///
/// # Safety
/// `engine` and `frame` are live, `frame` let go of after this.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_export_read(
    engine: *const Engine,
    frame: *const ToCome<Shown>,
    width: u32,
    height: u32,
) -> *mut Readout {
    let picture = Picture { width, height };
    // SAFETY: see the function's contract.
    put_unwaited(unsafe { &*engine }, picture.rgba_bytes(), move |_| {
        // SAFETY: it is let go of on this thread, after this.
        unsafe { &*frame }.its()?.laid_rows(picture)
    })
}

/// The pixels `within` names — [left, top, right, bottom), four of them —
/// or none where it is null.
///
/// # Safety
/// `within` holds four where it is not null.
unsafe fn edges(within: *const i32) -> Option<[i32; 4]> {
    // SAFETY: see the function's contract.
    unsafe { within.cast::<[i32; 4]>().as_ref() }.copied()
}

/// Lays `source`, its top-left at (`x`, `y`) of `onto`, over `onto` at `opacity` — 65535
/// whole, as the composite lays a row — each pixel taking of it what `cover` says, or all of it
/// where `cover` is null — only within the pixels `within` names, [left, top, right, bottom), where
/// it is not null — and submits the work, its caller waiting for none of it.
/// `onto` is a frame the export made (`gpu_engine_export_blank`), refused
/// from here on where this is.
///
/// # Safety
/// Every pointer is live, made on `engine` and let go of after this, but
/// `cover` and `within`, which may be null; `within` holds four where it is
/// not.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_export_lay(
    export: *const Export,
    engine: *const Engine,
    onto: *const ToCome<Shown>,
    source: *const ToCome<Shown>,
    x: i32,
    y: i32,
    opacity: u16,
    cover: *const ToCome<Cover>,
    within: *const i32,
) {
    // SAFETY: see the function's contract.
    let (engine, within) = unsafe { (&*engine, edges(within)) };
    // SAFETY: each is let go of on the engine's thread, after this.
    unsafe {
        laid_unwaited(engine, onto, move |engine, onto| {
            let (frame, cover) = ((*source).its()?, its_cover(cover)?);
            (*export).lay.run(engine, onto, Source::Frame { frame, x, y }, opacity, cover, within)
        })
    }
}

/// The cover at `cover`, none of it where it is null; none at all, with
/// why, where it is refused.
///
/// # Safety
/// `cover` is null or live.
unsafe fn its_cover<'a>(cover: *const ToCome<Cover>) -> Option<Option<&'a Cover>> {
    // SAFETY: see the function's contract.
    match unsafe { cover.as_ref() } {
        None => Some(None),
        Some(cover) => cover.its().map(Some),
    }
}

/// [`gpu_engine_export_lay`] of one colour over the whole of `onto` —
/// straight RGBA8, red the low byte.
///
/// # Safety
/// Every pointer is live, made on `engine`, but `cover` and `within`, which
/// may be null; `within` holds four where it is not.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_export_lay_colour(
    export: *const Export,
    engine: *const Engine,
    onto: *const ToCome<Shown>,
    colour: u32,
    opacity: u16,
    cover: *const ToCome<Cover>,
    within: *const i32,
) {
    // SAFETY: see the function's contract.
    let (engine, within) = unsafe { (&*engine, edges(within)) };
    // SAFETY: each is let go of on the engine's thread, after this.
    unsafe {
        laid_unwaited(engine, onto, move |engine, onto| {
            (*export).lay.run(engine, onto, Source::Solid(colour), opacity, its_cover(cover)?, within)
        })
    }
}

/// Converts the picture in `frame` into the encoder's NV12 frame of
/// `shape`: the picture's width and height, the frame's (even, at least
/// the picture's — the writer's, as it opened its encoder) and the bytes
/// from one row to the next (a multiple of 4, at least the frame's width):
/// `height` Y rows, then `height / 2` CbCr rows, `nv12.wgsl`'s law. Handed
/// out at once ([`put_unwaited`]), as every conversion.
///
/// # Safety
/// Every pointer is live, made on `engine`; `shape` holds five words.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_export_shown_nv12(
    export: *const Export,
    engine: *const Engine,
    frame: *const ToCome<Shown>,
    shape: *const u32,
) -> *mut Readout {
    // SAFETY: see the function's contract.
    let (engine, [src_width, src_height, width, height, y_stride]) =
        unsafe { (&*engine, *shape.cast::<[u32; 5]>()) };
    let shape = Nv12Shape { src_width, src_height, width, height, y_stride };
    put_unwaited(engine, shape.bytes(), move |engine| {
        // SAFETY: both are let go of on this thread, after this.
        unsafe { (*export).nv12.run(engine, (*frame).its()?, shape) }
    })
}

/// Lays the picture of `width` × `height` in `frame` over `ground` — red,
/// green and blue, red the low byte — its alpha cut at `cut` where a GIF
/// cuts it (-1 for none: its shades; 0 is a GIF with no clear colour),
/// into three bytes a pixel, row after row with nothing between: width ×
/// height × 3 bytes.
///
/// # Safety
/// Every pointer is live, made on `engine`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_export_shown_over_ground(
    export: *const Export,
    engine: *const Engine,
    frame: *const ToCome<Shown>,
    width: u32,
    height: u32,
    ground: u32,
    cut: i32,
) -> *mut Readout {
    let picture = Picture { width, height };
    // SAFETY: see the function's contract.
    put_unwaited(unsafe { &*engine }, picture.rgb_bytes(), move |engine| {
        let [red, green, blue, _] = ground.to_le_bytes();
        let cut = match cut {
            -1 => None,
            0..=255 => Some(cut as u8),
            _ => return fail(format!("a cut is an alpha or -1, not {cut}")),
        };
        // SAFETY: both are let go of on this thread, after this.
        unsafe { (*export).over_ground.run(engine, (*frame).its()?, picture, [red, green, blue], cut) }
    })
}

/// Marks the pixels of the picture of `width` × `height` in `frame` whose
/// alpha is under `cut`: pixel i is bit i % 8 of byte i / 8, low bit first,
/// row after row with nothing between — ⌈width × height / 32⌉ × 4 bytes.
///
/// # Safety
/// Every pointer is live, made on `engine`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_export_shown_clear(
    export: *const Export,
    engine: *const Engine,
    frame: *const ToCome<Shown>,
    width: u32,
    height: u32,
    cut: u8,
) -> *mut Readout {
    let picture = Picture { width, height };
    // SAFETY: see the function's contract.
    put_unwaited(unsafe { &*engine }, picture.clear_bytes(), move |engine| {
        // SAFETY: both are let go of on this thread, after this.
        unsafe { (*export).clear.run(engine, (*frame).its()?, picture, cut) }
    })
}

/// Asks whether every pixel of the picture of `width` × `height` in
/// `frame` is opaque: four bytes, one little-endian word, 255 when every
/// pixel is and less when one is not.
///
/// # Safety
/// Every pointer is live, made on `engine`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_export_shown_opaque(
    export: *const Export,
    engine: *const Engine,
    frame: *const ToCome<Shown>,
    width: u32,
    height: u32,
) -> *mut Readout {
    let picture = Picture { width, height };
    // SAFETY: see the function's contract.
    put_unwaited(unsafe { &*engine }, 4, move |engine| {
        // SAFETY: both are let go of on this thread, after this.
        unsafe { (*export).opaque.run(engine, (*frame).its()?, picture) }
    })
}

/// The pixels of the picture of `width` × `height` in `frame` straight —
/// four bytes each, red first, row after row with nothing between: what a
/// writer that keeps the alpha takes.
///
/// # Safety
/// Every pointer is live, made on `engine`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_export_shown_straight(
    export: *const Export,
    engine: *const Engine,
    frame: *const ToCome<Shown>,
    width: u32,
    height: u32,
) -> *mut Readout {
    let picture = Picture { width, height };
    // SAFETY: see the function's contract.
    put_unwaited(unsafe { &*engine }, picture.rgba_bytes(), move |engine| {
        // SAFETY: both are let go of on this thread, after this.
        unsafe { (*export).straight.run(engine, (*frame).its()?, picture) }
    })
}

/// Filters the rows of a PNG of the picture of `width` × `height` in
/// `frame`, four bytes a pixel, straight: each row its filter's byte and
/// its own under it, [`gpu_engine_export_png_row_bytes`] from the last.
///
/// # Safety
/// Every pointer is live, made on `engine`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_export_shown_png_rgba(
    export: *const Export,
    engine: *const Engine,
    frame: *const ToCome<Shown>,
    width: u32,
    height: u32,
) -> *mut Readout {
    let picture = Picture { width, height };
    // SAFETY: see the function's contract.
    put_unwaited(unsafe { &*engine }, picture.png_bytes(4), move |engine| {
        // SAFETY: both are let go of on this thread, after this.
        unsafe { (*export).png.rgba(engine, (*frame).its()?, picture) }
    })
}

/// [`gpu_engine_export_shown_png_rgba`] of the bytes that lie in `source`,
/// `pixel_bytes` a pixel — what a call here put for the same picture, which
/// never crosses to the CPU: three, over a ground
/// ([`gpu_engine_export_shown_over_ground`]); four, a frame's own
/// ([`gpu_engine_export_read`]), for a PNG whose colour is asked multiplied
/// by its alpha.
///
/// # Safety
/// Every pointer is live, made on `engine`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_export_png_of(
    export: *const Export,
    engine: *const Engine,
    source: *const Readout,
    width: u32,
    height: u32,
    pixel_bytes: u32,
) -> *mut Readout {
    let picture = Picture { width, height };
    // SAFETY: see the function's contract.
    put_unwaited(unsafe { &*engine }, picture.png_bytes(pixel_bytes), move |engine| {
        // SAFETY: both are let go of on this thread, after this.
        let (export, source) = unsafe { (&*export, &*source) };
        export.png.packed(engine, (source.put()?.buffer(), source.bytes), picture, pixel_bytes)
    })
}

/// [`gpu_engine_export_shown_png_rgba`] for a picture of `width` ×
/// `height` straight pixels — the `length` bytes at `rgba`, four a pixel,
/// red first, row after row — copied to the GPU as they are: an animated
/// PNG's frame (`encodeAnimatedPng`), whose alpha a frame's premultiplied
/// colour would not carry back as it was. Refused where `length` is not the
/// picture's bytes.
///
/// ↩️Till 2026-11-16 the app filtered such a frame's rows itself, five
/// filters a row in Dart (card the-trimmed-apng-filters-its-rows-in-dart).
///
/// # Safety
/// `export` and `engine` are live, made one on the other; `rgba` holds
/// `length` bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_export_png_straight(
    export: *const Export,
    engine: *const Engine,
    rgba: *const u8,
    length: usize,
    width: u32,
    height: u32,
) -> *mut Readout {
    // SAFETY: see the function's contract.
    let (engine, rgba) = unsafe { (&*engine, held_bytes(rgba, length).to_vec()) };
    let picture = Picture { width, height };
    put_unwaited(engine, picture.png_bytes(4), move |engine| {
        let bytes = straight_bytes(engine, &rgba, picture)?;
        // SAFETY: the export is let go of on this thread, after this.
        unsafe { &*export }.png.packed(engine, (&bytes, picture.rgba_bytes()), picture, 4)
    })
}

/// `rgba` — the straight bytes of `picture` — in a buffer the PNG pass
/// reads, or none, with why, where they are not its bytes or the device
/// holds no buffer of them.
fn straight_bytes(engine: &Engine, rgba: &[u8], picture: Picture) -> Option<wgpu::Buffer> {
    picture.check()?;
    let bytes = picture.pixels() * 4;
    if rgba.len() as u64 != bytes {
        return fail(format!("a {}x{} picture is {bytes} bytes, not {}", picture.width, picture.height, rgba.len()));
    }
    buffer_holds(engine, bytes)?;
    Some(engine.filled("png straight bytes", rgba, wgpu::BufferUsages::STORAGE))
}


/// Where each row of a PNG's filtered rows starts from the last's, for a
/// picture `width` wide of `pixel_bytes` a pixel: its filter's byte and
/// its own, filled out to a whole word.
#[unsafe(no_mangle)]
pub extern "C" fn gpu_engine_export_png_row_bytes(width: u32, pixel_bytes: u32) -> u64 {
    Picture { width, height: 1 }.png_row_bytes(pixel_bytes)
}

/// The bytes of `readout` its writer takes.
///
/// # Safety
/// `readout` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_readout_bytes(readout: *const Readout) -> u64 {
    // SAFETY: see the function's contract.
    unsafe { &*readout }.bytes
}

/// Waits for the work behind `readout` and maps its bytes for
/// [`gpu_engine_readout_rows`] — once: a second call finds them mapped.
/// False on failure; see the last error. The crate's tests' alone: the
/// app reads by [`gpu_engine_readout_map_then`], and has no other way
/// (저장 2026-12-28).
///
/// # Safety
/// Both are live, `readout` made on `engine`.
#[cfg(test)]
unsafe fn gpu_engine_readout_map(engine: *const Engine, readout: *mut Readout) -> bool {
    // SAFETY: see the function's contract.
    let (engine, readout) = unsafe { (&*engine, &mut *readout) };
    engine.on_thread(|| {
        readout.map(engine).is_some()
    })
}

/// Maps the bytes of `readout` for [`gpu_engine_readout_rows`] — once: a
/// second call finds them mapped — with no wait for its caller, who goes
/// on, nor for the engine's thread's turn: the wait is handed to that
/// thread ([`Engine::posted`]), which waits for the work behind `readout`,
/// and calls `then` once they are mapped — or are not, which the rows then
/// fail by — with `wait`, the number its caller knows this wait by, and
/// whether they were: one `then` serves every wait of a caller. From that
/// thread.
///
/// 🚨THE TURN IS NOT WAITED FOR EITHER (the-ui-isolate-still-waits-for-
/// the-gpu-in-places ①, 관제 2026-12-18): the wait was handed over in a
/// body lent for it, so its caller — the app's isolate — stood behind
/// whatever held the engine's thread, a 16 s composite on the Galaxy Tab
/// among them (검증/메인PC 12-18 17:12).
///
/// # Safety
/// Both are live, `readout` made on `engine` — and `readout` is asked
/// nothing more, nor freed, till `then` is called. `then` is one any
/// thread may call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_readout_map_then(
    engine: *const Engine,
    readout: *mut Readout,
    then: Listener,
    wait: u64,
) {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    let (then, waited, handed) = (then.now(), Waited(readout), Sent(engine.clone()));
    engine.posted(move || {
        let (engine, Waited(readout)) = (handed.taken(), waited);
        // SAFETY: the readout is the caller's to leave alone till `then`
        // (the contract).
        unsafe { (*readout).map_then(&engine, move |mapped| then.tell(wait, mapped)) };
        Some(())
    });
}

/// Copies `rows` rows of `row_bytes` from the mapped bytes of `readout` —
/// the first at `offset`, each `stride` from the last — into `dst`, each
/// `dst_stride` from the last. False where the readout is not mapped or a
/// row reaches past the bytes it holds; see the last error.
///
/// # Safety
/// Both are live; `dst` holds (`rows` − 1) × `dst_stride` + `row_bytes`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_readout_rows(
    readout: *const Readout,
    offset: u64,
    stride: u64,
    row_bytes: u64,
    rows: u64,
    dst: *mut u8,
    dst_stride: u64,
) -> bool {
    // SAFETY: see the function's contract.
    let readout = unsafe { &*readout };
    // SAFETY: `dst` holds the rows (the contract).
    unsafe { readout.rows(Rows { offset, stride, row_bytes, rows }, dst, dst_stride) }.is_some()
}

/// Rows of a readout: `rows` of `row_bytes`, the first at `offset` and
/// each `stride` from the last.
#[derive(Clone, Copy)]
struct Rows {
    offset: u64,
    stride: u64,
    row_bytes: u64,
    rows: u64,
}

impl Rows {
    /// Where the last ends, or none past what a byte count holds.
    fn end(&self) -> Option<u64> {
        let Self { offset, stride, row_bytes, rows } = *self;
        match rows.checked_sub(1) {
            None => Some(offset),
            Some(last) => last.checked_mul(stride)?.checked_add(offset)?.checked_add(row_bytes),
        }
    }
}

impl Readout {
    #[cfg(test)]
    fn map(&mut self, engine: &Engine) -> Option<()> {
        if self.mapped.is_some() {
            return self.mapped().map(|_| ());
        }
        let staged = self.staged(engine)?;
        engine.map(&staged)?;
        self.mapped = Some(Ok(staged));
        Some(())
    }

    /// Maps its bytes with no wait for its caller ([`Engine::map_then`]):
    /// `then` is told whether they were mapped once the wait has ended, how
    /// it did kept for [`Self::rows`] — at once where one had.
    ///
    /// # Safety
    /// `self` stays where it is, asked nothing, till `then` is called.
    unsafe fn map_then(&mut self, engine: &Engine, then: impl FnOnce(bool) + Send + 'static) {
        if let Some(mapped) = &self.mapped {
            return then(mapped.is_ok());
        }
        let Some(staged) = self.staged(engine) else {
            return then(false);
        };
        let waited = Waited(std::ptr::from_mut(self));
        engine.map_then(staged, move |ended| {
            let mapped = ended.is_ok();
            // SAFETY: the contract — nothing else has it till `then`.
            unsafe { waited.end(ended) };
            then(mapped);
        });
    }

    /// What the pass put; fails by why it put nothing, and for a readout
    /// whose bytes are on their way ([`readout_to_come`]), which no pass
    /// put.
    fn put(&self) -> Option<&Lent> {
        match (&self.out, &self.mapped) {
            (Some(out), _) => Some(out),
            (None, Some(Err(why))) => fail(why.clone()),
            (None, _) => fail("a readout's bytes on their way were taken for a pass's"),
        }
    }

    /// The buffer the CPU maps of what the pass put: the pass's own where
    /// it put one the CPU maps, else its copy, submitted, in one of the
    /// engine's spares (`Engine::read_back`). A copy is whole
    /// words; each pass's buffer is (its last filled out). None of a
    /// readout whose bytes are on their way ([`readout_to_come`]): those
    /// are mapped where they come.
    fn staged(&mut self, engine: &Engine) -> Option<wgpu::Buffer> {
        let out = self.put()?.buffer();
        if out.usage().contains(wgpu::BufferUsages::MAP_READ) {
            return Some(out.clone());
        }
        let size = self.bytes.next_multiple_of(4);
        let staged = engine.read_back.to_read(engine, size);
        engine.staged_in(out, &staged, size);
        self.home = Some(engine.read_back.clone());
        Some(staged)
    }

    /// The buffer mapped; fails by why there is none.
    fn mapped(&self) -> Option<&wgpu::Buffer> {
        match &self.mapped {
            Some(Ok(mapped)) => Some(mapped),
            Some(Err(why)) => fail(why.clone()),
            None => fail("a readout is mapped before its rows are read"),
        }
    }

    /// # Safety
    /// `dst` holds (`rows.rows` − 1) × `dst_stride` + `rows.row_bytes`.
    unsafe fn rows(&self, rows: Rows, dst: *mut u8, dst_stride: u64) -> Option<()> {
        let mapped = self.mapped()?;
        let Rows { offset, stride, row_bytes, rows: count } = rows;
        if rows.end().is_none_or(|end| end > self.bytes) {
            return fail(format!(
                "{count} rows of {row_bytes} from {offset}, {stride} apart, reach past the {} bytes read out",
                self.bytes
            ));
        }
        let view = match mapped.get_mapped_range(..) {
            Ok(view) => view,
            Err(error) => return fail(format!("get_mapped_range: {error}")),
        };
        for row in 0..count {
            let from = (offset + row * stride) as usize;
            let source = &view[from..from + row_bytes as usize];
            // SAFETY: `dst` holds row `row` (the contract).
            unsafe {
                std::ptr::copy_nonoverlapping(source.as_ptr(), dst.add((row * dst_stride) as usize), source.len())
            };
        }
        Some(())
    }
}

/// Lets `readout` go, its bytes counted off as this returns
/// ([`gpu_engine_readout_live_bytes`]) — the caller waiting for none of
/// it: what it holds of the device goes on the engine's thread, after
/// every body handed there before.
///
/// 🚨WAITS FOR NOTHING (card the-ui-isolate-still-waits-for-the-gpu-in-
/// places — the readout's family, its ask and its wait posted 12-18): a
/// readout is freed the moment its bytes are read. Waiting there stood the
/// UI behind every body ahead on the engine's thread — 🔬검증/메인PC
/// 12-18 22:3x, the Galaxy Tab, a camera-lens blur at 497.7: 13.9 s
/// behind the lens's compose, an ANR with a touch meanwhile.
///
/// # Safety
/// `readout` came from one of the export's calls, and is let go of once.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_readout_free(readout: *mut Readout) {
    // SAFETY: see the function's contract.
    unsafe { let_go_unwaited(readout) };
}

/// The bytes of the buffer every readout was made of, made and not yet
/// freed.
#[unsafe(no_mangle)]
pub extern "C" fn gpu_engine_readout_live_bytes() -> u64 {
    READOUT_BYTES.load(Ordering::Relaxed)
}
