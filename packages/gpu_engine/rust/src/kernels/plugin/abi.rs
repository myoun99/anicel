//! The C ABI of a GPU fx plugin (fx spec 2 ㉯ ②, an-endless-plugin-
//! stalls-the-app): opened from its WGSL source on the engine's device,
//! asked its reach on the CPU and run over a chain's tiles where they lie
//! on the device — what the app's `FxPluginRunner` asks of it —, what it
//! made landed in the pool as a stroke's is. A pixel is straight RGBA8, a
//! word as the engine's pool holds it. The doubles the app works out become
//! the plugin's integers here, once (design ③), and its floats beside them
//! (🗣️-Q15, 유저 2026-11-10: 「그리는 코드에서만 float 를 연다」): it reads
//! either (fx_wgsl's `Value`).

use std::sync::atomic::Ordering;

use fx_wgsl::{Cut, Frame, Value};

use super::{GivenUp, MADE_BYTES, Over, Plugin, PluginMade, Since, Tiled};
use crate::device::{Engine, let_go, let_go_unwaited};
use crate::fail;
use crate::kernels::chain::{ChainRead, Kept};
use crate::kernels::dab::abi::{reported, told_body};
use crate::kernels::dab::landing::placed;
use crate::kernels::effects::blur::{Hands, TileRect};
use crate::kernels::pool::{Cel, Pool};
use crate::kernels::shared::{q, sixteen_bit};
use crate::kernels::write::Change;
use crate::told::Listener;

/// A value's kind, which says how its four doubles become the four words
/// the plugin reads (prelude.wgsl's `AnicelFrame`): a whole number — a
/// menu's choice, a checkbox's 0 or 1, a layer's slot or -1.
pub(crate) const WHOLE: u32 = 0;
/// Q.16 — a number, an angle, a length in pixels, a point's canvas pixels —
/// as near as a word comes to one past its ±32768: its float is the whole
/// of it.
pub(crate) const FIXED: u32 = 1;
/// 16 bits a channel — a colour's four, each on 0..=1.
pub(crate) const CHANNELS: u32 = 2;

/// Past what an i32 holds: the plugin reads each word as one.
const WORD: f64 = 2_147_483_648.0;

/// What a plugin is asked with: its values, four words and four floats a
/// parameter, the moment's four — the frame's number, then its time in
/// seconds, the frames a second and the output pixels a canvas pixel, each
/// in Q.16 —, and the size of the paper it draws on, in its pixels.
#[derive(Debug, PartialEq)]
pub(crate) struct Asked {
    pub(crate) values: Vec<Value>,
    pub(crate) moment: [i32; 4],
    pub(crate) size: [i32; 2],
}

/// How many doubles the app hands over for `Asked::moment` and
/// `Asked::size`, one after another.
const ASKED_AT: usize = 6;

impl Asked {
    /// `values` — four doubles a parameter, its kind in `kinds` — as the
    /// plugin reads them, and `at`'s moment and paper; none where one of
    /// `at` is past an i32 or a kind is none of the three (the last error
    /// says which).
    pub(crate) fn new(values: &[f64], kinds: &[u32], at: [f64; ASKED_AT]) -> Option<Self> {
        let mut read = Vec::with_capacity(kinds.len());
        for (index, (four, &kind)) in values.chunks_exact(4).zip(kinds).enumerate() {
            let word: fn(f64) -> i32 = match kind {
                WHOLE => |x| nearest(x, 0),
                FIXED => |x| nearest(x, 16),
                CHANNELS => |x| sixteen_bit(x) as i32,
                _ => return fail(format!("value {index} is of kind {kind}, none the host knows")),
            };
            let four = [four[0], four[1], four[2], four[3]];
            read.push(Value { words: four.map(word), floats: four.map(|x| x as f32) });
        }
        let [frame, time, rate, scale, across, down] = at;
        let moment = [
            fixed(frame, 0, || "the frame's number".into())?,
            fixed(time, 16, || "the time".into())?,
            fixed(rate, 16, || "the frame rate".into())?,
            fixed(scale, 16, || "the scale".into())?,
        ];
        let size = [
            fixed(across, 0, || "the paper's width".into())?,
            fixed(down, 0, || "the paper's height".into())?,
        ];
        Some(Asked { values: read, moment, size })
    }

    /// The frame a run over `rect` — (left, top, width, height), the input
    /// and the output alike — is handed, each invocation's `fuel` its own.
    fn frame<'a>(&'a self, rect: [i32; 4], fuel: u32, input: &'a [u32], rows: &'a [u32]) -> Frame<'a> {
        let [left, top, width, height] = rect;
        let [frame, time_q16, rate_q16, scale_q16] = self.moment;
        Frame {
            out_origin: [left, top],
            out_size: [width, height],
            in_origin: [left, top],
            in_size: [width, height],
            frame,
            time_q16,
            rate_q16,
            scale_q16,
            size: self.size,
            fuel,
            input,
            rows,
            values: &self.values,
        }
    }
}

/// `x` with `k` bits of fraction as an i32, or none where it is past one
/// — `what` it is named in the last error.
fn fixed(x: f64, k: u32, what: impl FnOnce() -> String) -> Option<i32> {
    match q(x, k, WORD) {
        Some(word) => Some(word as i32),
        None => fail(format!("{} is {x}, past an i32 in Q.{k}", what())),
    }
}

/// `x` with `k` bits of fraction as the i32 nearest it: past either end of
/// one, that end.
fn nearest(x: f64, k: u32) -> i32 {
    q(x, k, f64::INFINITY).map_or(0, |word| word.clamp(i32::MIN.into(), i32::MAX.into()) as i32)
}

/// The words a picture of `rect` holds, or none where a side is negative.
fn area(rect: [i32; 4]) -> Option<usize> {
    let [_, _, width, height] = rect;
    if width < 0 || height < 0 {
        return fail(format!("a picture {width} by {height}"));
    }
    Some(width as usize * height as usize)
}

/// Opens the plugin whose WGSL is `source`'s `length` bytes of UTF-8 on
/// `engine`: checked and counted (fx_wgsl), then compiled by the device —
/// null where any refuses it, the last error saying why. Where `cut` is
/// false the device compiles it with no charge, so no run of it is cut
/// there (fx_wgsl's `open_uncut`, 🗣️-Q18).
///
/// # Safety
/// `engine` is live; `source` holds `length` bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_plugin_open(
    engine: *const Engine,
    source: *const u8,
    length: usize,
    cut: bool,
) -> *mut Plugin {
    // SAFETY: see the function's contract.
    let (engine, source) = unsafe { (&*engine, std::slice::from_raw_parts(source, length)) };
    engine.on_thread(|| {
        opened(engine, source, cut).map_or(std::ptr::null_mut(), |plugin| engine.hands(plugin))
    })
}

fn opened(engine: &Engine, source: &[u8], cut: bool) -> Option<Plugin> {
    let Ok(source) = std::str::from_utf8(source) else {
        return fail("the plugin's source is no UTF-8");
    };
    let read = if cut { fx_wgsl::open(source) } else { fx_wgsl::open_uncut(source) };
    match read.map_err(|refusal| refusal.to_string()).and_then(|kernel| Plugin::open(engine, kernel)) {
        Ok(plugin) => Some(plugin),
        Err(why) => fail(why),
    }
}

/// Whether this build reads a plugin that needs the Anicel `version`'s
/// `length` bytes name — `1.0.1`, as `anicel-fx pack` writes it: 1, or 0
/// where a later one does, or -1 where they name none. The SDK's table
/// answers, the one the command writes it by (fx_wgsl's `Anicel`).
///
/// # Safety
/// `version` holds `length` bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_plugin_reads_anicel(version: *const u8, length: usize) -> i32 {
    // SAFETY: see the function's contract.
    let version = unsafe { std::slice::from_raw_parts(version, length) };
    let named = std::str::from_utf8(version).ok().and_then(fx_wgsl::Anicel::named);
    named.map_or(-1, |anicel| i32::from(anicel.is_read_here()))
}

/// # Safety
/// `plugin` came from `gpu_engine_plugin_open`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_plugin_free(plugin: *mut Plugin) {
    // SAFETY: see the function's contract.
    unsafe { let_go(plugin) };
}

/// Whether the plugin reads the moment — the frame's number or its time
/// (fx_wgsl's `Kernel::reads_the_moment`): what the app signs a run of
/// it with (`FxPluginRun`).
///
/// # Safety
/// `plugin` came from `gpu_engine_plugin_open`, and is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_plugin_reads_the_moment(plugin: *const Plugin) -> bool {
    // SAFETY: see the function's contract.
    unsafe { &*plugin }.kernel.reads_the_moment()
}

/// How far past itself the plugin reads, in output pixels, for its `count`
/// values — four doubles each in `values`, its kind in `kinds` ([`WHOLE`],
/// [`FIXED`] or [`CHANNELS`]) — at `at`'s six (the frame's number, its
/// time in seconds, the frames a second, the output pixels a canvas pixel,
/// and the paper's size across and down in output pixels), on `share` — an
/// invocation's, as a pixel's is (the reach is a call too): to the left,
/// the top, the right and the bottom, in `reach`. False, and nothing
/// written, where the moment does not fit or the reach spent its share (the
/// last error says).
///
/// # Safety
/// `plugin` is live; `values` holds `4 * count` doubles, `kinds` `count`
/// and `at` six; `reach` holds four writable words.
#[unsafe(no_mangle)]
#[allow(clippy::too_many_arguments)]
pub unsafe extern "C" fn gpu_engine_plugin_reach(
    plugin: *const Plugin,
    values: *const f64,
    kinds: *const u32,
    count: usize,
    at: *const f64,
    share: u32,
    reach: *mut u32,
) -> bool {
    // SAFETY: see the function's contract.
    let (plugin, values, kinds, at) = unsafe {
        (
            &*plugin,
            std::slice::from_raw_parts(values, 4 * count),
            std::slice::from_raw_parts(kinds, count),
            *at.cast::<[f64; ASKED_AT]>(),
        )
    };
    let Some(asked) = Asked::new(values, kinds, at) else {
        return false;
    };
    let Ok(sides) = plugin.reach(&asked.frame([0; 4], share, &[], &[])) else {
        fail::<()>(format!("the plugin's reach spent its share of {share} and was cut"));
        return false;
    };
    // SAFETY: see the function's contract.
    unsafe { *reach.cast::<[u32; 4]>() = sides };
    true
}

/// Runs the plugin over what `read` kept of a chain ([`Op::Read`]) — its
/// tiles, and its rows' as the layers its layer values name, by slot — at
/// `picture`'s (left, top, width, height), the input and the output alike,
/// in the plug-in's pixels: the paper's, which lie `at` (two words) from
/// the tiles' grid; with no wait for its caller, the run handed to the
/// engine's thread, which waits for none of it either — each batch's cut
/// read there unwaited ([`Plugin::render_tiled_then`]). `told` is called
/// with `number` from a thread of the engine's once the last batch's cut
/// is read, `out`, `rect` and `far` written first: what the run made on
/// the device, its caller's to land ([`gpu_engine_plugin_made_land`]) and
/// to free, the chain's rectangle of tiles — (column, row, columns, rows),
/// clear past the picture and wherever its alpha is 0 — and how far the
/// picture read; or null, and `told` false, where no plan ran through
/// `read`, the run was cut or the device failed. False where a value does
/// not fit or the picture has a negative side (the last error says):
/// nothing is handed over, and `told` is not called. Where `changed` is
/// not null, its four words are the tiles (column, row, columns, rows)
/// whose input or rows changed since a run over the same picture, values
/// and moment that read `far_before` — what it wrote to `far` —, and the
/// rectangle written is of the tiles drawn again ([`Since`]): the rest are
/// as that run made them. The values and `asked_at` are as
/// `gpu_engine_plugin_reach` takes its values and `at`; each pixel's share
/// is `share`,
/// however many there are, or what the plugin says one spends where that
/// is less (fx_wgsl's `Kernel::held`) — for a plugin opened not to be cut,
/// what its chunks are sized for alone, whatever it says.
///
/// 🚨WHY UNWAITED (card the-first-stroke-on-a-frame-come-to-runs-its-
/// plugins-once, 관제 2026-11-25): `batched_then` in pace.rs has it — a run
/// held the engine's thread for each batch's cut, and every body handed
/// the engine meanwhile stood behind it. ↩️Till 2026-11-25 the run waited
/// on the engine's thread and its caller with it — the app asked it on a
/// worker (`gpu_engine_plugin_render_read`).
///
/// 🗣️an-endless-plugin-stalls-the-app-Q19 (유저 2026-11-10 16:36): 「화소
/// 하나의 몫으로 고정하고, 그리기를 덩어리로 나눠 넘긴다」 — ↩️the share was
/// the limit over the pixels (Q5) till then, so the same plugin was cut
/// first on the biggest picture: a 3×3 blur was all a 4K frame allowed.
///
/// ↩️Till 2026-11-15 the app read the chain back to the CPU, read each
/// row's tiles there, handed both here and read what it made back again,
/// to put it as bytes (a-plugin-step-goes-through-the-cpu-and-back).
///
/// [`Op::Read`]: crate::kernels::chain::Op::Read
///
/// # Safety
/// `plugin`, `engine` and `read` are live, `plugin` opened on `engine`,
/// and `plugin` and `read` live till `told` is called; `picture` holds four
/// words, `at` two, `values` `4 * count` doubles, `kinds` `count`,
/// `asked_at` six and `changed` four or is null; `rect` four writable words,
/// `far` one and `out` one, each live till `told` is called; and `told`
/// is one any thread may call.
#[unsafe(no_mangle)]
#[allow(clippy::too_many_arguments)]
pub unsafe extern "C" fn gpu_engine_plugin_render_read_unwaited(
    plugin: *const Plugin,
    engine: *const Engine,
    read: *const ChainRead,
    picture: *const i32,
    at: *const i32,
    values: *const f64,
    kinds: *const u32,
    count: usize,
    asked_at: *const f64,
    share: u32,
    changed: *const i32,
    far_before: u32,
    given_up: *const u32,
    rect: *mut i32,
    far: *mut u32,
    out: *mut *mut PluginMade,
    told: Listener,
    number: u64,
) -> bool {
    // SAFETY: see the function's contract.
    let since = unsafe { changed.cast::<[i32; 4]>().as_ref() }.map(|&[x0, y0, columns, rows]| Since {
        changed: TileRect { x0, y0, columns: columns.max(0) as u32, rows: rows.max(0) as u32 },
        far: far_before,
    });
    // SAFETY: see the function's contract.
    let (engine, picture, at, values, kinds, asked_at) = unsafe {
        (
            &*engine,
            *picture.cast::<[i32; 4]>(),
            *at.cast::<[i32; 2]>(),
            std::slice::from_raw_parts(values, 4 * count),
            std::slice::from_raw_parts(kinds, count),
            *asked_at.cast::<[f64; ASKED_AT]>(),
        )
    };
    let Some(asked) = area(picture).and_then(|_| Asked::new(values, kinds, asked_at)) else {
        return false;
    };
    // SAFETY: live till `told` is called (the function's contract).
    let given_up = unsafe { GivenUp::told_by(given_up) };
    let run = move |engine: &Engine, _: &[wgpu::Buffer], then: Box<dyn FnOnce(Option<PluginMade>) + Send>| {
        // SAFETY: each lives till `told` is called (the function's
        // contract).
        let (plugin, read) = unsafe { (&*plugin, &*read) };
        let Some(kept) = read.kept() else {
            return then(None);
        };
        if kept.hands != Hands::Tiles {
            return then(fail("a plug-in reads its SDK's RGBA8, and the read kept the chain unrounded"));
        }
        let over = Asking { kept, asked, picture, share };
        plugin.render_tiled_then(engine, over, at, (since, given_up), move |_, ran| {
            then(match ran {
                None => None,
                Some(Ok(made)) => Some(made),
                Some(Err(Cut)) => fail(format!(
                    "the plugin spent what a pixel may — {share}, or what it says one spends where that is less — and was cut"
                )),
            });
        });
    };
    let answer = move |engine: &Engine, made: Option<PluginMade>| {
        let Some(made) = made else {
            // SAFETY: live till `told` is called (the function's contract).
            unsafe { *out = std::ptr::null_mut() };
            return false;
        };
        let TileRect { x0, y0, columns, rows } = made.rect;
        // SAFETY: live till `told` is called (the function's contract).
        unsafe {
            *rect.cast::<[i32; 4]>() = [x0, y0, columns as i32, rows as i32];
            *far = made.far;
            *out = made.handed(engine);
        }
        true
    };
    // SAFETY: what `run` holds lives till `told` is called; `out`, `rect`,
    // `far` and `told` are the function's contract.
    engine.posted(unsafe { told_body(engine, &[], (told, number), run, answer) });
    true
}

/// What a run asked through the C ABI runs over ([`Over`]): what its read
/// kept of the chain, and its values and moment at `picture`, each
/// pixel's share `share`.
struct Asking {
    kept: Kept,
    asked: Asked,
    picture: [i32; 4],
    share: u32,
}

impl Over for Asking {
    fn over<T>(&self, run: impl FnOnce(&Frame<'_>, Tiled, &[Tiled]) -> T) -> T {
        let Kept { tiles, rect, rows, .. } = &self.kept;
        let frame = self.asked.frame(self.picture, self.share, &[], &[]);
        let rows: Vec<Tiled> = rows.iter().map(|tiles| Tiled { tiles: tiles.buffer(), rect: *rect }).collect();
        run(&frame, Tiled { tiles: tiles.buffer(), rect: *rect }, &rows)
    }
}

/// Puts each of `made`'s tiles that `asks` names — its column and row on
/// the grid, `count` of them — in a fresh slot of `cel`, as a landing puts
/// what it made ([`placed`]): the engine's alone, with no wait for the
/// GPU. Returns as [`gpu_engine_stroke_land`] does, each landed inked. A
/// plane — a lens blur's — lands nowhere: -1, the last error saying so.
///
/// ↩️The letters' plate landed so too, its own entry over the one door,
/// till its laying went to the engine's thread unwaited
/// (`gpu_engine_letters_land`, 2026-11-18).
///
/// [`gpu_engine_stroke_land`]: crate::kernels::dab::abi::gpu_engine_stroke_land
///
/// # Safety
/// `engine`, `made` and `pool` are live, the pool made on `engine`; `asks`
/// holds `2 × count`, and `places` and `changes` hold `count`.
#[unsafe(no_mangle)]
#[allow(clippy::too_many_arguments)]
pub unsafe extern "C" fn gpu_engine_plugin_made_land(
    engine: *const Engine,
    made: *const PluginMade,
    pool: *mut Pool,
    cel: u32,
    asks: *const i32,
    count: usize,
    places: *mut u32,
    changes: *mut u8,
    inks: *mut i32,
) -> isize {
    // SAFETY: see the function's contract.
    let (engine, made, pool) = unsafe { (&*engine, &*made, &mut *pool) };
    engine.on_thread(|| {
        // SAFETY: see the function's contract.
        let asks = unsafe { std::slice::from_raw_parts(asks, 2 * count) };
        if made.hands != Hands::Tiles {
            // SAFETY: see the function's contract.
            return unsafe { reported(fail("a plane lands nowhere: a plan puts it as it is"), places, changes, inks) };
        }
        let landed = asks
            .chunks_exact(2)
            .map(|tile| made.rect.index_of(tile[0], tile[1]))
            .collect::<Option<Vec<usize>>>()
            .and_then(|indices| {
                let inked = indices.into_iter().map(|index| (index, Change::Inked, None));
                placed(engine, (pool, Cel(cel)), made.tiles.buffer(), inked)
            });
        // SAFETY: see the function's contract.
        unsafe { reported(landed, places, changes, inks) }
    })
}

/// Lets go of `made` on its engine's thread, in turn behind the bodies
/// handed there before it, its caller waiting for none of it
/// ([`let_go_unwaited`]): its bytes are counted off as this returns
/// ([`MADE_BYTES`]). The app frees one it kept with the object that kept
/// it — on whatever thread its collector runs (`GpuPluginMade`).
///
/// ↩️Waited for (`let_go`) till a lens blur's came to be kept (-Q2 a of
/// lens-blur-sends-every-band-in-one-submit, 2026-12-18): each lay freed
/// as it landed, on the UI's thread.
///
/// # Safety
/// `made` came from `gpu_engine_plugin_render_read_unwaited` or
/// `gpu_engine_lens_render_read_unwaited`, and is freed once.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_plugin_made_free(made: *mut PluginMade) {
    // SAFETY: see the function's contract.
    unsafe { let_go_unwaited(made) };
}

/// The bytes `made` holds: its buffer, as a spare's ([`PluginMade::handed`]).
///
/// # Safety
/// `made` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_plugin_made_bytes_of(made: *const PluginMade) -> u64 {
    // SAFETY: see the function's contract.
    unsafe { &*made }.tiles.buffer().size()
}

/// The bytes of what every step run apart made, handed to the app and not
/// yet freed ([`MADE_BYTES`]).
#[unsafe(no_mangle)]
pub extern "C" fn gpu_engine_plugin_made_bytes() -> u64 {
    MADE_BYTES.load(Ordering::Relaxed)
}
