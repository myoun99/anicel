//! The frame grid's C ABI (grid-on-the-engine ①, 관제 2026-11-08 16:42):
//! the app hands a tile's op stream — the words `TimelineGridTileOpWriter`
//! writes — and the A8 atlas its GLYPH ops read its letters from, and the
//! engine draws them into a picture of its own that stays on the GPU for
//! the view's screen to lay: nothing comes back but whether it drew.

#[cfg(test)]
mod tests;
#[cfg(test)]
mod unwaited_tests;

use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Mutex, PoisonError};

use crate::device::{Engine, Sent, let_go, let_go_unwaited};
use crate::fail;
use crate::kernels::timeline::wave::{WavePeaks, WaveTile, WaveView, Waved};
use crate::platform::surface_format;
use crate::told::Listener;

use super::lay::{GridLay, Laid};
use super::{ATLAS_SIDE, Drawn, GridPicture, GridTile, Put, drawn_on_cpu};

/// A pass as the ABI hands it out — a grid's tiles' ([`GridPass`]) or a
/// batch's sounds' ([`WaveTile`]) — in the hands of the bodies its batches
/// hand the engine's thread alone ([`Engine::posted`]), and the bytes it
/// keeps, told there as they change: what the census reads on its own
/// thread while such a body is under way ([`gpu_engine_grid_kept_bytes`]).
///
/// As a screen and its bytes are (composite/abi.rs, `ScreenAndBytes`) —
/// ⛔not one with it till a third: that one counts toward the crate's kept
/// bytes too, and the pictures' pool weighs it.
pub(crate) struct Held<T> {
    pass: Mutex<T>,
    bytes: AtomicU64,
}

/// What a pass keeps between its batches, in bytes ([`Held`]).
pub(crate) trait KeepsBytes {
    fn kept_bytes(&self) -> u64;
}

impl<T: KeepsBytes> Held<T> {
    pub(crate) fn new(pass: T) -> Self {
        let bytes = AtomicU64::new(pass.kept_bytes());
        Self { pass: Mutex::new(pass), bytes }
    }

    /// What `work` makes of the pass, in its hands — and the bytes it keeps
    /// told after.
    pub(crate) fn with<R>(&self, work: impl FnOnce(&mut T) -> R) -> R {
        let mut pass = self.pass.lock().unwrap_or_else(PoisonError::into_inner);
        let worked = work(&mut pass);
        self.bytes.store(pass.kept_bytes(), Ordering::Relaxed);
        worked
    }

    /// The bytes it keeps, as last told.
    pub(crate) fn bytes(&self) -> u64 {
        self.bytes.load(Ordering::Relaxed)
    }
}

impl KeepsBytes for GridTile {
    fn kept_bytes(&self) -> u64 {
        GridTile::kept_bytes(self)
    }
}

impl KeepsBytes for WaveTile {
    fn kept_bytes(&self) -> u64 {
        WaveTile::kept_bytes(self)
    }
}

impl KeepsBytes for GridLay {
    fn kept_bytes(&self) -> u64 {
        GridLay::kept_bytes(self)
    }
}

/// A grid's tile pass as the ABI hands it out ([`Held`]), and the longest
/// side of a picture its device makes — read as it was made, so that what
/// asks it needs no hand on the pass a body may hold.
pub(crate) struct GridPass {
    tiles: Held<GridTile>,
    most_side: u32,
    /// The latest count of its caller's atlas started over under which a
    /// batch failed: every batch under it or before fails, nothing drawn,
    /// its letters standing on one that failed ([`gpu_engine_grid_flush`]'s
    /// 🚨). Its caller counts from 1, so 0 is none.
    failed_under: AtomicU64,
}

/// The tile pass, compiled here for the pictures it draws
/// (`gpu_engine_grid_pictures_new`) on the calling thread
/// ([`GridTile::for_pictures`]): an app asks off the thread its frames are
/// built on.
///
/// # Safety
/// `engine` is live; the pass is freed before it.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_grid_new(engine: *const Engine) -> *mut GridPass {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    engine.on_thread(|| {
        let tiles = GridTile::for_pictures(engine);
        let most_side = tiles.most_side();
        engine.hands(GridPass { tiles: Held::new(tiles), most_side, failed_under: AtomicU64::new(0) })
    })
}

/// The side of the square atlas a batch's letters are put on
/// (`gpu_engine_grid_flush`), in pixels: where its caller places them.
#[unsafe(no_mangle)]
pub extern "C" fn gpu_engine_grid_atlas_side() -> u32 {
    ATLAS_SIDE
}

/// The longest side of a picture `grid`'s device makes
/// (`gpu_engine_grid_pictures_new`): read as the pass was made, so a
/// caller asks its pictures within it where it asks them, and no trip.
///
/// # Safety
/// `grid` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_grid_most_side(grid: *const GridPass) -> u32 {
    // SAFETY: see the function's contract.
    unsafe { &*grid }.most_side
}

/// `count` words of `ops` drawn on the CPU, on the calling thread with no
/// engine — the `width` × `height` pixels of the stream from (`x`, `y`),
/// straight RGBA8 row by row, into `bytes` with `rim` clear pixels round
/// them — for what a frame must show before its tile is up: the stand-in
/// and the grips (`drawn_on_cpu`). False, with nothing written, for a
/// stream the pass refuses, a letter, or `capacity` that is not the rimmed
/// picture's; see the last error.
///
/// # Safety
/// `ops` holds `count` words and `bytes` holds `capacity`.
#[unsafe(no_mangle)]
#[allow(clippy::too_many_arguments)]
pub unsafe extern "C" fn gpu_engine_grid_cpu_draw(
    x: i32,
    y: i32,
    width: u32,
    height: u32,
    rim: u32,
    ops: *const i32,
    count: usize,
    bytes: *mut u8,
    capacity: usize,
) -> bool {
    let ops = if count == 0 {
        &[][..]
    } else {
        // SAFETY: see the function's contract.
        unsafe { std::slice::from_raw_parts(ops, count) }
    };
    let out = if capacity == 0 {
        &mut [][..]
    } else {
        // SAFETY: see the function's contract.
        unsafe { std::slice::from_raw_parts_mut(bytes, capacity) }
    };
    drawn_on_cpu((x, y), width, height, rim, ops, out).is_some()
}

/// # Safety
/// `grid` came from `gpu_engine_grid_new`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_grid_free(grid: *mut GridPass) {
    // SAFETY: see the function's contract.
    unsafe { let_go(grid) };
}

/// Lets go of `picture` on the engine's thread, its caller waiting for none
/// of it: a picture is a texture and counts nothing to read as its free
/// returns (`device::let_go_unwaited` has which do). 🚨Waited for, a whole
/// cut's tiles baked again let go of theirs one trip at a time on the UI's
/// thread — 39–44 µs each on an idle engine (🔬타임라인/콘티 2026-11-15
/// 09:20, the main PC, debug), and behind every compose handed over where
/// one is (the-ui-thread-never-enters-the-driver).
///
/// # Safety
/// `picture` came from `gpu_engine_grid_pictures_new`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_grid_picture_free(picture: *mut GridPicture) {
    // SAFETY: see the function's contract.
    unsafe { let_go_unwaited(picture) };
}

/// Copies `picture`'s pixels — straight RGBA8, row by row — into `bytes`
/// once the GPU is done, `capacity` of them at most. False on failure; see
/// the last error.
///
/// # Safety
/// `engine` and `picture` are live and `bytes` holds `capacity`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_grid_picture_read(
    engine: *const Engine,
    picture: *const GridPicture,
    bytes: *mut u8,
    capacity: usize,
) -> bool {
    // SAFETY: see the function's contract.
    let (engine, picture) = unsafe { (&*engine, &*picture) };
    engine.on_thread(|| {
        let Some(read) = picture.texture().and_then(|texture| engine.read_texture(texture)) else {
            return false;
        };
        let count = read.len().min(capacity);
        // SAFETY: `bytes` holds `capacity`, and `count` is no more.
        unsafe { std::ptr::copy_nonoverlapping(read.as_ptr(), bytes, count) };
        true
    })
}

/// Hands out `count` clear pictures, the i-th `sizes[2i]` × `sizes[2i + 1]`
/// pixels, into `made` at once, and makes them on the engine's thread, its
/// caller waiting for none of it ([`Engine::posted`]): every body handed
/// there after reads them made — or why not, a side of none or past what
/// the device makes, which it tells as its own failure
/// ([`GridPicture::texture`]).
///
/// 🚨WAITS FOR NO TURN (card a-grid-screen-present-blocks-the-ui-thread —
/// stage 2 of the-ui-thread-never-enters-the-driver): 🔬2026-12-08, the
/// Surface Pro 11, the user's OP file, a zoom step in the conte panel —
/// this trip, asked in a grid screen's present on the UI's thread, waited
/// 168–214 ms behind a frame's compose the frame picture store had handed
/// the engine's thread, and the UI's thread with it. ↩️Made on a trip its
/// caller waited for, false with none made for a side refused, till then.
///
/// ↩️One picture a trip (`gpu_engine_grid_picture_new`): 🔬0.41 ms of a
/// cold tile's 3.3 on the main PC (measure-cold-tiles, 11-15).
///
/// # Safety
/// `engine` is live, `sizes` holds `2 × count` words and `made` room
/// for `count` pictures; each is freed before the engine.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_grid_pictures_new(
    engine: *const Engine,
    sizes: *const u32,
    count: usize,
    made: *mut *mut GridPicture,
) {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    if count == 0 {
        return;
    }
    // SAFETY: see the function's contract.
    let (sizes, made) =
        unsafe { (std::slice::from_raw_parts(sizes, 2 * count), std::slice::from_raw_parts_mut(made, count)) };
    let makings: Vec<_> = sizes
        .chunks_exact(2)
        .zip(made)
        .map(|(side, slot)| {
            let picture = GridPicture::unmade(side[0], side[1]);
            let making = picture.made();
            *slot = engine.hands(picture);
            making
        })
        .collect();
    let handed = Sent((engine.clone(), makings));
    engine.posted(move || {
        let (engine, makings) = handed.taken();
        for making in makings {
            making.make(&engine);
        }
        Some(())
    });
}

/// A sound's view as `gpu_engine_grid_flush` hands it — eleven words, in
/// [`WaveView`]'s order, a bool and the unsigned ones as their bits.
fn view_of(words: &[i32]) -> WaveView {
    WaveView {
        along0: words[0],
        length: words[1],
        vertical: words[2] != 0,
        frame_q8: words[3],
        fps: (words[4] as u32, words[5] as u32),
        buckets_per_second: words[6] as u32,
        leading_frames: words[7],
        across_q8: words[8],
        gain_q16: words[9],
        rgba: words[10] as u32,
    }
}

/// THE GRID'S BATCH: puts `put_count` letters on `grid`'s atlas — the i-th
/// over `puts[4i .. 4i + 4]` (x, y, width, height), its bytes the next
/// width × height of `put_bytes` —, then draws `tile_count` streams into
/// their pictures over clear, the i-th `ops[ends[i - 1] .. ends[i]]`
/// (from 0) into `tiles[i]`, then lays `wave_count` sounds, the i-th
/// `peaks[i]` over what `waved[i]` holds as `views[11i .. 11i + 11]` shows
/// it ([`view_of`]): one body handed the engine's thread, its caller
/// waiting for none of it ([`Engine::posted`]), and one submit — what
/// reads a picture after comes after it on the same queue
/// ([`GridTile::encode`], [`WaveTile::encode`]). What it is handed is
/// copied as it is called. `told` is called from that thread once it has
/// run, with `number` and whether it drew; one that did not is told by the
/// caller's next done too — nothing drawn, for letters, a stream, a view
/// or a picture the passes refuse, and on failure (`Pool::lands_unwaited`,
/// the law it keeps). False, nothing handed over and `told` not called,
/// for streams that end before they begin; see the last error.
///
/// 🚨WAITS FOR NO TURN (card a-grid-screen-present-blocks-the-ui-thread,
/// `gpu_engine_grid_pictures_new` has the measure); ↩️a trip its caller
/// waited for, false for a refusal, till 2026-12-08.
///
/// 🚨A BATCH'S LETTERS STAND ON THE BATCHES BEFORE IT: the caller places
/// a word once and every stream after reads it where it was put. So once
/// a batch fails, every batch handed after it under the same `letters`
/// (its caller's count of its atlas started over) fails too, nothing
/// drawn — its words may be ones that batch was to put — till its caller,
/// told, starts its atlas over and puts its words again
/// ([`GridPass::failed_under`]). ⛔A batch drawn over letters never put
/// would be pictures baked wrong and kept, where nothing tells it (the
/// warning on `Engine::posted`; 브러시/렌더링 2026-12-08 19:02 ⓒ).
///
/// ⚠️Over clear, always: a tile lays over its view's sheet (the store's
/// contract, timeline_grid_tile_store.dart), so the pass's background word
/// is nobody's to hand. A sound lays over what its picture holds: it is
/// baked into its row's cell tile (the-waveform-is-drawn-on-the-cpu-beside-
/// its-kernel-Q2, 유저 2026-11-14 「(가)」), and a screen copies what it
/// lays (lay.wgsl) — a picture of the wave's own laid over the cells'
/// would clear them.
///
/// ↩️A tile and a sound each were drawn on a trip and a submit of their own
/// (`gpu_engine_grid_draw`, `gpu_engine_wave_draw`; a-grid-row-paints-its-
/// cells-on-a-canvas-beside-its-tiles-Q2, 유저 2026-11-15 「(라)」).
///
/// # Safety
/// Every pointer is live, made on `engine`, and let go of after this;
/// `puts` holds `4 × put_count` words and `put_bytes` their bytes, `tiles`
/// and `ends` `tile_count` each and `ops` the last end's words, `waved`
/// and `peaks` `wave_count` each and `views` `11 × wave_count` words;
/// `told` is one any thread may call.
#[unsafe(no_mangle)]
#[allow(clippy::too_many_arguments)]
pub unsafe extern "C" fn gpu_engine_grid_flush(
    grid: *const GridPass,
    wave: *const Held<WaveTile>,
    engine: *const Engine,
    puts: *const u32,
    put_count: usize,
    put_bytes: *const u8,
    tiles: *const *const GridPicture,
    ends: *const u32,
    tile_count: usize,
    ops: *const i32,
    waved: *const *const GridPicture,
    peaks: *const *const WavePeaks,
    views: *const i32,
    wave_count: usize,
    letters: u64,
    told: Listener,
    number: u64,
) -> bool {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    // A copy of `count` of what `from` holds: none, where its pointer may
    // be null, which no slice's may be.
    fn copied<T: Copy>(from: *const T, count: usize) -> Vec<T> {
        match count {
            0 => Vec::new(),
            // SAFETY: the caller's contract holds `count` there.
            count => unsafe { std::slice::from_raw_parts(from, count) }.to_vec(),
        }
    }
    let ends = copied(ends, tile_count);
    if ends.windows(2).any(|pair| pair[0] > pair[1]) {
        return fail::<()>("a batch's streams end before they begin").is_some();
    }
    let boxes = copied(puts, 4 * put_count);
    let length = boxes.chunks_exact(4).map(|at| at[2] as usize * at[3] as usize).sum();
    let batch = Batch {
        letters,
        bytes: copied(put_bytes, length),
        boxes,
        ops: copied(ops, ends.last().map_or(0, |&end| end as usize)),
        ends,
        tiles: copied(tiles, tile_count),
        waved: copied(waved, wave_count),
        peaks: copied(peaks, wave_count),
        views: copied(views, 11 * wave_count),
    };
    let told = told.now();
    let handed = Sent((grid, wave, engine.clone(), batch));
    engine.posted(move || {
        let (grid, wave, engine, batch) = handed.taken();
        // SAFETY: live till let go of, behind this (the function's
        // contract).
        let (grid, wave) = unsafe { (&*grid, &*wave) };
        let drew = grid.flushed(wave, &engine, &batch);
        told.tell(number, drew.is_some());
        drew
    });
    true
}

/// What a batch hands its body, copied as it is called
/// ([`gpu_engine_grid_flush`]).
struct Batch {
    /// Its caller's count of its atlas started over, under which it placed
    /// the words its streams read.
    letters: u64,
    boxes: Vec<u32>,
    bytes: Vec<u8>,
    ends: Vec<u32>,
    ops: Vec<i32>,
    tiles: Vec<*const GridPicture>,
    waved: Vec<*const GridPicture>,
    peaks: Vec<*const WavePeaks>,
    views: Vec<i32>,
}

impl GridPass {
    /// [`gpu_engine_grid_flush`]'s body, on the engine's thread: `batch`
    /// put, drawn and laid, its sounds' over `wave` — None, with the last
    /// error, where any of it was refused or a batch before it failed
    /// under its letters, nothing drawn then ([`Self::failed_under`]).
    fn flushed(&self, wave: &Held<WaveTile>, engine: &Engine, batch: &Batch) -> Option<()> {
        let drew = self.drawn(wave, engine, batch);
        if drew.is_none() {
            self.failed_under.fetch_max(batch.letters, Ordering::Relaxed);
        }
        drew
    }

    fn drawn(&self, wave: &Held<WaveTile>, engine: &Engine, batch: &Batch) -> Option<()> {
        let failed = self.failed_under.load(Ordering::Relaxed);
        if batch.letters <= failed {
            return fail(format!(
                "a batch under letters {} stood on one that failed under {failed}",
                batch.letters
            ));
        }
        let lengths = batch.boxes.chunks_exact(4).map(|at| at[2] as usize * at[3] as usize);
        let mut from = 0;
        let letters: Vec<Put> = batch
            .boxes
            .chunks_exact(4)
            .zip(lengths)
            .map(|(at, length)| {
                from += length;
                Put {
                    at: [at[0], at[1], at[2], at[3]],
                    bytes: &batch.bytes[from - length..from],
                }
            })
            .collect();
        let mut from = 0;
        let drawn: Vec<Drawn> = batch
            .tiles
            .iter()
            .zip(&batch.ends)
            .map(|(&tile, &end)| {
                let stream = &batch.ops[from..end as usize];
                from = end as usize;
                // SAFETY: each picture is live (the function's contract).
                let tile = unsafe { &*tile }.texture()?;
                Some(Drawn { tile, background: 0, ops: stream })
            })
            .collect::<Option<_>>()?;
        let waves: Vec<Waved> = batch
            .waved
            .iter()
            .zip(&batch.peaks)
            .zip(batch.views.chunks_exact(11))
            .map(|((&tile, &peaks), view)| {
                Some(Waved {
                    // SAFETY: each picture and sound is live (the contract).
                    tile: unsafe { &*tile }.texture()?,
                    peaks: unsafe { &*peaks },
                    view: view_of(view),
                })
            })
            .collect::<Option<_>>()?;
        self.tiles.with(|grid| {
            wave.with(|wave| {
                grid.put_letters(engine, &letters)?;
                let mut encoder = engine
                    .device()
                    .create_command_encoder(&wgpu::CommandEncoderDescriptor::default());
                grid.encode(engine, &mut encoder, &drawn)?;
                wave.encode(engine, &mut encoder, &waves)?;
                engine.queue.submit([encoder.finish()]);
                Some(())
            })
        })
    }
}

/// The bytes `grid` and `wave` keep between their batches — the atlas,
/// the planes, the unders — for the memory census: as the last body that
/// held each told them ([`Held`]), no device asked and no hand on a pass
/// a body may hold.
///
/// # Safety
/// `grid` and `wave` are live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_grid_kept_bytes(grid: *const GridPass, wave: *const Held<WaveTile>) -> u64 {
    // SAFETY: see the function's contract.
    let (grid, wave) = unsafe { (&*grid, &*wave) };
    grid.tiles.bytes() + wave.bytes()
}

/// Lets go of what `grid` and `wave` keep between their batches — the OS
/// says memory is tight: the next batch makes its own, and the atlas holds
/// no letters till they are put again.
///
/// # Safety
/// Every pointer is live, made on `engine`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_grid_let_go_kept(
    grid: *const GridPass,
    wave: *const Held<WaveTile>,
    engine: *const Engine,
) {
    // SAFETY: see the function's contract.
    let (grid, wave, engine) = unsafe { (&*grid, &*wave, &*engine) };
    engine.on_thread(|| {
        grid.tiles.with(GridTile::let_go_kept);
        wave.with(WaveTile::let_go_kept);
    });
}

/// The screen pass that lays tiles on a view's screen ([`GridLay`]),
/// compiled for a format the first time it lays onto one, or ahead of it
/// (`gpu_engine_grid_lay_ready`) — in the hands of the bodies its lays
/// hand the engine's thread, the bytes it keeps told there ([`Held`]).
///
/// # Safety
/// `engine` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_grid_lay_new(engine: *const Engine) -> *mut Held<GridLay> {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    engine.hands(Held::new(GridLay::new()))
}

/// The bytes `lay` keeps between its lays — its records' buffer — as the
/// last body that held it told them ([`Held`]): for the memory census,
/// no device asked and no hand on the pass a body may hold.
///
/// # Safety
/// `lay` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_grid_lay_kept_bytes(lay: *const Held<GridLay>) -> u64 {
    // SAFETY: see the function's contract.
    unsafe { &*lay }.bytes()
}

/// Lets go of what `lay` keeps between its lays — the OS says memory is
/// tight: the next lay makes its own.
///
/// # Safety
/// `lay` and `engine` are live, `lay` made on `engine`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_grid_lay_let_go_kept(lay: *const Held<GridLay>, engine: *const Engine) {
    // SAFETY: see the function's contract.
    let (lay, engine) = unsafe { (&*lay, &*engine) };
    engine.on_thread(|| lay.with(GridLay::let_go_kept));
}

/// Compiles the pass for a screen of BGRA or RGBA 8-bit unorm texels — as
/// `gpu_engine_surface_new` makes for the same `bgra`, and a window is
/// RGBA — on the calling thread ([`GridLay::ready`]): an app asks off the
/// thread its frames are built on, and its first screen compiles nothing
/// there.
///
/// # Safety
/// `lay` and `engine` are live. The pass is taken in hand in the engine
/// thread's turn — behind every lay handed over before it, unwaited
/// ([`gpu_engine_grid_lay`]), whose body holds it there.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_grid_lay_ready(lay: *const Held<GridLay>, engine: *const Engine, bgra: bool) {
    // SAFETY: see the function's contract.
    let (lay, engine) = unsafe { (&*lay, &*engine) };
    engine.on_thread(|| lay.with(|lay| lay.ready(engine, surface_format(bgra))));
}

/// # Safety
/// `lay` came from `gpu_engine_grid_lay_new`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_grid_lay_free(lay: *mut Held<GridLay>) {
    // SAFETY: see the function's contract.
    unsafe { let_go(lay) };
}

/// The pixels `rect` of `target` — [left, top, right, bottom) — clear, and
/// the `count` tiles `pictures` laid over them, the i-th from `boxes[8i ..
/// 8i + 4]` of its own pixels onto `boxes[8i + 4 .. 8i + 8]` of the
/// screen's, each [left, top, right, bottom) ([`GridLay::lay`]): a body
/// handed the engine's thread, its caller waiting for none of it
/// ([`Engine::posted`]) — what it is handed copied as it is called. Its
/// failure — a rect past the target, a tile laid from past its picture or
/// onto no box, a picture not made — is the caller's next done's, the done
/// its screen puts its frame up by (`ScreenTexture.present`). `target` is
/// what the view shows: a surface's texture (`gpu_engine_surface_texture`).
///
/// 🚨WAITS FOR NO TURN (card a-grid-screen-present-blocks-the-ui-thread,
/// `gpu_engine_grid_pictures_new` has the measure — 🔬this trip's own body
/// held a present 35 ms, and 46 behind six pool puts): a frame whose body
/// stands behind another's goes up late, and its rows draw what it does
/// not show meanwhile, as one the GPU did not finish within the screen's
/// bound does (a-block-edge-hover-jumps-its-pictures-near-the-cursor-Q3).
/// ↩️A trip its caller waited for, false on failure, till 2026-12-08.
///
/// # Safety
/// Every pointer is live, made on `engine`, and let go of after this;
/// `rect` holds four words, `pictures` `count` tiles and `boxes` `8 ×
/// count` doubles.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_grid_lay(
    lay: *const Held<GridLay>,
    engine: *const Engine,
    target: *const wgpu::Texture,
    rect: *const u32,
    pictures: *const *const GridPicture,
    boxes: *const f64,
    count: usize,
) {
    // SAFETY: see the function's contract.
    let (engine, rect) = unsafe { (&*engine, *rect.cast::<[u32; 4]>()) };
    let (pictures, boxes) = match count {
        0 => (Vec::new(), Vec::new()),
        // SAFETY: see the function's contract.
        count => unsafe {
            (
                std::slice::from_raw_parts(pictures, count).to_vec(),
                std::slice::from_raw_parts(boxes, 8 * count).to_vec(),
            )
        },
    };
    let handed = Sent((lay, engine.clone(), target, pictures, boxes));
    engine.posted(move || {
        let (lay, engine, target, pictures, boxes) = handed.taken();
        // SAFETY: live till let go of, behind this (the function's
        // contract).
        let (lay, target) = unsafe { (&*lay, &*target) };
        let laid: Vec<Laid> = pictures
            .iter()
            .zip(boxes.chunks_exact(8))
            .map(|(&picture, edges)| Laid {
                // SAFETY: each tile is live (the function's contract).
                picture: unsafe { &*picture },
                from: [edges[0], edges[1], edges[2], edges[3]],
                onto: [edges[4], edges[5], edges[6], edges[7]],
            })
            .collect();
        lay.with(|lay| lay.lay(&engine, target, rect, &laid))
    });
}
