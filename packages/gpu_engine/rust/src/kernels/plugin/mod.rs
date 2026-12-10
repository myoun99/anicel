//! A GPU fx plugin's run on the engine's device (fx spec 2 ㉯,
//! an-endless-plugin-stalls-the-app): the kernel fx_wgsl checked and
//! counted, compiled by the device with its checks on — an index past an
//! array's end is held at its last element, as the CPU's run holds it
//! (wgpu's `Restrict`) — and its workgroup memory zeroed (Q6 ⓒ), then
//! dispatched over the frame's output with the buffers its render reaches,
//! each holding the words fx_wgsl's frame binds there. The CPU's run of the
//! same kernel is the picture this one is held to (tests.rs).
//!
//! 🗣️-Q19 (유저 2026-11-10 16:36): 「화소 하나의 몫으로 고정하고, 그리기를
//! 덩어리로 나눠 넘긴다」 — the output is dispatched a chunk of workgroups
//! at a time, each chunk a submit of its own and as many groups as the
//! device finishes within a budget were each to spend its whole share
//! ([`pace`]), so no plugin keeps the device past it; the counted render
//! sees the ids of one dispatch of the whole (fx_wgsl's count.rs), its
//! chunk's first group in the frame. The cut is read once a batch of
//! chunks ([`pace::Batches`]), and a run cut stops at the end of its batch.

pub(crate) mod abi;
#[cfg(test)]
mod abi_tests;
mod pace;
#[cfg(test)]
mod sdk_copy_tests;
#[cfg(test)]
mod tests;
mod tiles;

use std::borrow::Cow;
use std::time::Instant;

use fx_wgsl::{Bound, CHUNK_WORD, Cut, FRAME, Frame, INPUT, Kernel, OUTPUT, RENDER, ROWS, TOLD};

use crate::device::{Engine, Sent};
use crate::kernels::composite::TILE;
use crate::kernels::effects::blur::TileRect;
use crate::kernels::shared::{
    Encoded, chunks, encode, fits, le_bytes, le_words, pipeline_or_why, plane, whole, words_buffer,
};

use pace::Batches;
pub(crate) use pace::{CHUNK_BUDGET, Pace};
pub(crate) use tiles::Tiled;
use tiles::Tiles;

/// The fewest words a host binding holds: the widest element of one, a
/// value's `vec4<i32>`. An empty picture or no values is bound so, its
/// count in the frame 0, so no word of it is read.
const LEAST_WORDS: usize = 4;

/// A plugin the device compiled, and the passes that hand it a chain's
/// tiles and lay what it made back on them ([`Tiles`]).
pub(crate) struct Plugin {
    kernel: Kernel,
    pipeline: wgpu::ComputePipeline,
    tiles: Tiles,
}

/// What a plug-in made over a chain's tiles ([`Plugin::render_tiled`]):
/// straight RGBA8 tiles over `rect` — the chain's rectangle, or of it the
/// tiles a run [`Since`] another drew again —, tile after tile row by row,
/// kept for the app to land in the pool (abi.rs); and `far`, how far the
/// picture they are of read, which a run after it is told.
pub(crate) struct PluginMade {
    pub(crate) rect: TileRect,
    pub(crate) tiles: wgpu::Buffer,
    pub(crate) far: u32,
}

/// What changed of a run's pictures since a run before it over the same
/// frame, values and moment — its input's tiles and its rows' under
/// `changed`, on the chain's grid —, and `far`, what that run's
/// [`PluginMade::far`] was.
#[derive(Clone, Copy, Debug)]
pub(crate) struct Since {
    pub(crate) changed: TileRect,
    pub(crate) far: u32,
}

/// How a run over a chain's tiles lays its pictures
/// ([`Plugin::render_tiled_then`]): what its pixels can ask where none
/// asks farther than the run it is since did — whole where it is since
/// none —, or whole.
#[derive(Clone, Copy, PartialEq, Eq)]
enum Laid {
    Asked,
    Whole,
}

/// What a run over a chain's tiles runs over ([`Plugin::render_tiled_then`]),
/// handed as often as the run asks — again where a run since another
/// asked farther than was laid: its frame, the input's tiles and each
/// row's, at the frame's input place.
pub(crate) trait Over: Send + 'static {
    fn over<T>(&self, run: impl FnOnce(&Frame<'_>, Tiled, &[Tiled]) -> T) -> T;
}

impl Plugin {
    /// Compiles `kernel` on `engine`'s device, or says why the device
    /// would not — the tile passes with it, so no render waits for one.
    pub(crate) fn open(engine: &Engine, kernel: Kernel) -> Result<Self, String> {
        let pipeline = pipeline_or_why(engine, &[kernel.source()], RENDER)?;
        let tiles = Tiles::of(engine);
        tiles.compile(engine);
        Ok(Plugin { kernel, pipeline, tiles })
    }

    /// The plugin's reach for `frame`'s values and moment, run on the CPU
    /// (fx_wgsl's `Kernel::reach`): the chain's plan asks it before a run.
    pub(crate) fn reach(&self, frame: &Frame<'_>) -> Result<u32, Cut> {
        self.kernel.reach(frame)
    }

    /// [`Self::run`] in chunks the device's pace sizes for `frame`'s share
    /// — for a kernel opened uncut, what the chunks are sized for alone:
    /// the tests' run from words, beside the CPU's.
    #[cfg(test)]
    pub(crate) fn render(&self, engine: &Engine, frame: &Frame<'_>, output: &mut [u32]) -> Option<Result<u32, Cut>> {
        let most = self.most(engine, frame)?;
        self.run(engine, frame, output, most, Batches::default())
    }

    /// Runs the render over `frame`'s output into `output` — its pixels as
    /// the host started them, so a pixel nothing wrote keeps its word —, as
    /// the CPU's `Kernel::render_far` does, and says how far it read, in
    /// chunks of `most` workgroups at most; none where the device could not
    /// (the last error says why). A run cut leaves `output` as it was. The
    /// run from words — what the
    /// pace's probe times ([`pace`]) and the tests hold to the CPU's: the
    /// app's runs are over a chain's tiles ([`Self::render_tiled`]), the
    /// chunks one loop for both ([`Self::chunked`]), in `batches`.
    fn run(
        &self,
        engine: &Engine,
        frame: &Frame<'_>,
        output: &mut [u32],
        most: u64,
        batches: Batches,
    ) -> Option<Result<u32, Cut>> {
        let bindings = self.kernel.bindings();
        let words: Vec<Cow<[u32]>> = bindings
            .iter()
            .map(|bound| least(frame.bound(bound.name, output).expect("the prelude binds it")))
            .collect();
        let bytes: Vec<u64> = words.iter().map(|words| 4 * words.len() as u64).collect();
        let groups = self.fitting(engine, frame, &bytes)?;
        let buffers: Vec<_> = bindings
            .iter()
            .zip(&words)
            .map(|(bound, words)| words_buffer(engine, bound.name, words, usage(bound)))
            .collect();
        let far = match self.chunked(engine, &bindings, &buffers, ([0, 0], groups), most, batches)? {
            Ok(far) => far,
            Err(cut) => return Some(Err(cut)),
        };
        if let Some(at) = bindings.iter().position(|bound| bound.name == OUTPUT) {
            output.copy_from_slice(&le_words(&engine.read_buffer(&buffers[at])?)[..output.len()]);
        }
        Some(Ok(far))
    }

    /// [`Self::render`] over pictures that stay on the device, as `over`
    /// hands them ([`Over`]): `input`'s tiles and each of `rows`' — a
    /// layer's, by slot — read at `frame`'s input place (its `in_origin` and `in_size`; its `input` and `rows`
    /// words are not read), the output started clear, and what the render
    /// made at its output place laid on tiles over `input`'s rectangle,
    /// clear past it and wherever its alpha is 0 — what a chain lays of a
    /// plug-in's step (`Op::Put`). A place of `frame`'s lies `at` from its
    /// place on the tiles' grid: the plug-in is told the paper's pixels,
    /// the tiles lie on the canvas's. Submits the work; the caller waits
    /// for what it reads of the tiles.
    ///
    /// [`Since`] a run before it, the tiles under that run's reach of what
    /// changed are drawn again, and no others.
    ///
    /// 🚨★WHERE A PIXEL ASKS, NOT WHAT IT SITS NEXT TO (card first-ink ②,
    /// design accepted by 관제 2026-11-25 07:3x · 07:4x): an invocation
    /// reads the pictures through `anicel_in` and `anicel_row` alone,
    /// writes only its own pixel (`anicel_out`), keeps the rest of what it
    /// holds its own — a plugin whose group shares memory runs whole
    /// ([`Kernel::shares_a_group`]) — and is handed what every other is.
    /// So a pixel farther than the run before's reach from all that changed
    /// asks first where it asked then, reads what it read then and so asks
    /// next where it asked next: it draws what it drew. The tiles that hold
    /// a pixel nearer are drawn again, by their whole workgroups and with
    /// the whole run's ids; the far told is the more of the two runs', the
    /// pixels not drawn again reading as far as they did (관제 07:4x ①).
    /// ⛔No reach the plugin answers stands in for it: what it asks is
    /// measured, as it asks (prelude `anicel_host_ask`).
    ///
    /// 🚨★OF ITS PICTURES, WHAT ITS PIXELS CAN ASK (card first-ink, 관제
    /// 2026-11-25 「입력 전체 깔기」): a run since another lays of its input
    /// and rows only what the workgroups it dispatches can read where no
    /// pixel asks farther than the run before's far ([`laid_for`]) — the
    /// rest of their planes is never read. A pixel drawn again may ask
    /// farther, its picture changed (above): where any did, what it read
    /// past what was laid was clear, so the run is run again over the same
    /// tiles with its pictures laid whole, and that run stands. 🔬Laid
    /// whole, a write's run over 1–2 of the picture's 240 tiles laid its
    /// input in 1.1–1.3 ms of the GPU's, as long as a whole run's (k2424,
    /// main PC, S5_BA cut 354, row D's invert, 11-25).
    ///
    /// 🚨ITS CALLER WAITS FOR NONE OF IT: `then` is told what it made — or
    /// that it was cut, or nothing where the device failed (the last error
    /// says) — back on the engine's thread once the last batch's cut is
    /// read, each batch's read there with no wait ([`chunked_then`]).
    /// The plug-in's run is the caller's to keep till then.
    pub(crate) fn render_tiled_then(
        &self,
        engine: &Engine,
        over: impl Over,
        at: [i32; 2],
        since: Option<Since>,
        then: impl FnOnce(&Engine, Option<Result<PluginMade, Cut>>) + Send + 'static,
    ) {
        self.rendered_then(engine, over, at, (since, Laid::Asked), then);
    }

    /// [`Self::render_tiled_then`] since `since`, its pictures laid as
    /// `laid` says.
    fn rendered_then(
        &self,
        engine: &Engine,
        over: impl Over,
        at: [i32; 2],
        (since, laid): (Option<Since>, Laid),
        then: impl FnOnce(&Engine, Option<Result<PluginMade, Cut>>) + Send + 'static,
    ) {
        let begun = over.over(|frame, input, rows| self.begun(engine, frame, at, input, rows, (since, laid)));
        let rendering = match begun {
            None => return then(engine, None),
            Some(Begun::Made(made)) => return then(engine, Some(Ok(made))),
            Some(Begun::Rendering(rendering)) => rendering,
        };
        let Rendering { chunking, made, drawn, rect, since: drawn_since, reach: laid_to } = rendering;
        let plugin = Sent(std::ptr::from_ref(self));
        chunked_then(engine, chunking, move |engine, chunked| {
            // SAFETY: the plug-in is its caller's to keep till `then` is
            // told (above).
            let plugin = unsafe { &*plugin.taken() };
            let made = match chunked {
                None => None,
                Some(Err(cut)) => Some(Err(cut)),
                Some(Ok(read)) if laid_to.is_some_and(|reach| read > reach) => {
                    return plugin.rendered_then(engine, over, at, (since, Laid::Whole), then);
                }
                Some(Ok(read)) => plugin.tiles.tiles_of(engine, &made, 0, drawn, rect).map(|tiles| {
                    let far = drawn_since.map_or(read, |since| since.far.max(read));
                    Ok(PluginMade { rect, tiles, far })
                }),
            };
            then(engine, made);
        });
    }

    /// [`Self::rendered_then`] as far as its chunks: what it made at once,
    /// where it draws no tile again; else the run with its chunks still to
    /// go — none where the device failed.
    fn begun(
        &self,
        engine: &Engine,
        frame: &Frame<'_>,
        at: [i32; 2],
        input: Tiled,
        rows: &[Tiled],
        (since, laid): (Option<Since>, Laid),
    ) -> Option<Begun> {
        let since = since.filter(|_| !self.kernel.shares_a_group());
        let reach = since.filter(|_| laid == Laid::Asked).map(|since| since.far);
        let rect = since.map_or(input.rect, |since| again(input.rect, since));
        if rect.columns == 0 || rect.rows == 0 {
            let far = since.map_or(0, |since| since.far);
            let tiles = plane(engine, "plugin tiles", 4 * LEAST_WORDS as u64);
            return Some(Begun::Made(PluginMade { rect, tiles, far }));
        }
        let most = self.most(engine, frame)?;
        let place = |[left, top]: [i32; 2], [width, height]: [i32; 2]| {
            ([left + at[0], top + at[1], width, height], width.max(0) as u64 * height.max(0) as u64)
        };
        let (read, area) = place(frame.in_origin, frame.in_size);
        let (drawn, drawn_area) = place(frame.out_origin, frame.out_size);
        let bindings = self.kernel.bindings();
        // The words a binding is laid from, or none for a picture the
        // device holds.
        let words = |bound: &Bound| match bound.name {
            FRAME => Some(Cow::Owned(frame.words_of_layers(rows.len()))),
            INPUT | ROWS | OUTPUT => None,
            name => Some(least(frame.bound(name, &[]).expect("the prelude binds it"))),
        };
        let pictured = |words: u64| 4 * words.max(LEAST_WORDS as u64);
        let bytes: Vec<u64> = bindings
            .iter()
            .map(|bound| match (bound.name, words(bound)) {
                (_, Some(words)) => 4 * words.len() as u64,
                (ROWS, None) => pictured(area * rows.len() as u64),
                (OUTPUT, None) => pictured(drawn_area),
                (_, None) => pictured(area),
            })
            .collect();
        let groups = self.fitting(engine, frame, &bytes)?;
        let [across, down, _] = self.kernel.workgroup_size();
        let under = match since {
            Some(_) => groups_under(rect.pixels(), [drawn[0], drawn[1]], [across, down], groups),
            None => ([0, 0], groups),
        };
        // A new buffer is zeros: the output as the render starts it.
        let buffers: Vec<_> = bindings
            .iter()
            .zip(&bytes)
            .map(|(bound, &bytes)| match words(bound) {
                Some(words) => words_buffer(engine, bound.name, &words, usage(bound)),
                None => plane(engine, bound.name, bytes),
            })
            .collect();
        let buffer = |name: &str| bindings.iter().position(|bound| bound.name == name).map(|at| &buffers[at]);
        let laid = match reach {
            Some(reach) => laid_for(frame, under, [across, down], reach),
            None => [0, 0, frame.in_size[0], frame.in_size[1]],
        };
        if let Some(planes) = buffer(INPUT) {
            self.tiles.rows_of(engine, input, read, laid, planes, 0);
        }
        if let Some(planes) = buffer(ROWS) {
            for (slot, &row) in rows.iter().enumerate() {
                self.tiles.rows_of(engine, row, read, laid, planes, (area * slot as u64) as u32);
            }
        }
        let made = match buffer(OUTPUT) {
            Some(made) => made.clone(),
            // A render that writes no pixel made a clear picture.
            None => plane(engine, OUTPUT, pictured(drawn_area)),
        };
        let chunking = Chunking::new(&self.pipeline, &bindings, &buffers, under, most, Batches::default());
        Some(Begun::Rendering(Rendering { chunking, made, drawn, rect, since, reach }))
    }

    /// The most workgroups a chunk of a render over `frame` takes.
    fn most(&self, engine: &Engine, frame: &Frame<'_>) -> Option<u64> {
        let [across, down, _] = self.kernel.workgroup_size();
        Some(Pace::of(engine)?.chunk(frame.fuel, across * down))
    }

    /// The workgroups across and down a render over `frame` is dispatched
    /// over, where its bindings of `bytes` fit the device.
    fn fitting(&self, engine: &Engine, frame: &Frame<'_>, bytes: &[u64]) -> Option<[u32; 2]> {
        let [across, down, _] = self.kernel.groups(frame);
        fits(engine, bytes, std::iter::once((across, down)))?;
        Some([across, down])
    }

    /// Dispatches the render over `groups` — the first, then how many
    /// across and down — with `bindings`' `buffers`, in chunks of `most`
    /// workgroups at most, each a submit of its own, what the run told
    /// ([`TOLD`]) read once a batch of them (`batches`): a run cut stops at
    /// the end of its batch — a chunk after the cut enters with no share
    /// (the prelude's `anicel_host_enter`) and ends at its first charge. Of
    /// a run not cut, the farthest it read — 0 where it dispatched nothing.
    /// One loop whichever pictures the run is handed.
    ///
    /// ↩️The cut was read after every chunk till 11-17: a plug-in that
    /// spends next to nothing waited for the device as many times as its
    /// picture had chunks — 🔬main PC, the measuring scene with the
    /// fixture's invert on a row others wear, the band filled: 176 renders
    /// waited p50 33 times each (p90 48), 11.9 ms each on the engine's
    /// thread, where the band with the plug-in off waited 41 times in all
    /// (a-plugin-step-is-keyed-by-a-moment-it-may-not-read, 11-17).
    ///
    /// The run from words waits here for each batch's cut — the pace's
    /// probe, as the device is opened, and the tests. A chain's run waits
    /// for none ([`chunked_then`]): one [`Chunking`] for both.
    fn chunked(
        &self,
        engine: &Engine,
        bindings: &[Bound],
        buffers: &[wgpu::Buffer],
        under: ([u32; 2], [u32; 2]),
        most: u64,
        batches: Batches,
    ) -> Option<Result<u32, Cut>> {
        let mut chunking = Chunking::new(&self.pipeline, bindings, buffers, under, most, batches);
        while chunking.goes_on() {
            chunking.batch(engine);
            if let Heard::Ended(ended) = chunking.heard(&engine.read_buffer(&chunking.told)?) {
                return Some(ended);
            }
        }
        Some(Ok(0))
    }
}

/// What [`Plugin::begun`] made of a run: what it made at once, where it
/// draws no tile again, or the run with its chunks still to go.
enum Begun {
    Made(PluginMade),
    Rendering(Rendering),
}

/// A run over a chain's tiles with its chunks still to go
/// ([`Plugin::render_tiled_then`]): the chunks, the plane its output is
/// drawn on, the place of that output on the tiles' grid, the tiles it
/// lays, the run it is one since and how far round what it draws its
/// pictures were laid — none, whole.
struct Rendering {
    chunking: Chunking,
    made: wgpu::Buffer,
    drawn: [i32; 4],
    rect: TileRect,
    since: Option<Since>,
    reach: Option<u32>,
}

/// A render's chunks as they go, a batch at a time ([`Plugin::chunked`],
/// [`chunked_then`]): what each chunk binds, the frame a chunk's first
/// group is written to, the cut the run tells ([`TOLD`]), the chunks
/// still to go, how many the next batch takes and when the last began.
struct Chunking {
    pipeline: wgpu::ComputePipeline,
    bound: Vec<(u32, wgpu::Buffer)>,
    framed: wgpu::Buffer,
    told: wgpu::Buffer,
    left: std::vec::IntoIter<([u32; 2], [u32; 2])>,
    batches: Batches,
    began: Instant,
}

/// What a batch's cut says comes next ([`Chunking::heard`]).
enum Heard {
    Again,
    Ended(Result<u32, Cut>),
}

impl Chunking {
    /// The chunks of `most` workgroups at most of a render over `groups`
    /// — the first, then how many across and down — with `bindings`'
    /// `buffers`, in `batches`.
    fn new(
        pipeline: &wgpu::ComputePipeline,
        bindings: &[Bound],
        buffers: &[wgpu::Buffer],
        ([x, y], groups): ([u32; 2], [u32; 2]),
        most: u64,
        batches: Batches,
    ) -> Self {
        let buffer = |name: &str| bindings.iter().position(|bound| bound.name == name).map(|at| buffers[at].clone());
        let left: Vec<_> = chunks(groups, most).into_iter().map(|([left, top], size)| ([x + left, y + top], size)).collect();
        Chunking {
            pipeline: pipeline.clone(),
            bound: bindings.iter().zip(buffers).map(|(bound, buffer)| (bound.number, buffer.clone())).collect(),
            framed: buffer(FRAME).expect("every render reads its frame as it enters"),
            told: buffer(TOLD).expect("every render reads the cut as it enters"),
            left: left.into_iter(),
            batches,
            began: Instant::now(),
        }
    }

    /// Whether a chunk is still to go.
    fn goes_on(&self) -> bool {
        self.left.len() > 0
    }

    /// Submits the next batch, each chunk a submit of its own.
    fn batch(&mut self, engine: &Engine) {
        self.began = Instant::now();
        let bound: Vec<_> = self.bound.iter().map(|(number, buffer)| (*number, buffer)).collect();
        // A write is laid at the next submit, ahead of its work.
        for (first, size) in self.left.by_ref().take(self.batches.size()) {
            engine.queue.write_buffer(&self.framed, 4 * CHUNK_WORD as u64, &le_bytes(&first));
            let groups = (size[0], size[1], 1);
            encode(engine, &[Encoded { pipeline: &self.pipeline, bound: whole(&bound), groups }]);
        }
    }

    /// What the last batch's cut — `told`, the prelude's AnicelTold, its
    /// words padded to the least a binding holds ([`least`]) — says comes
    /// next: the run cut, another batch, or the farthest it read.
    fn heard(&mut self, told: &[u8]) -> Heard {
        let [cut, read, ..] = le_words(told)[..] else {
            unreachable!("a binding holds {LEAST_WORDS} words at the least")
        };
        if cut != 0 {
            return Heard::Ended(Err(Cut));
        }
        self.batches.took(self.began.elapsed());
        if self.goes_on() { Heard::Again } else { Heard::Ended(Ok(read)) }
    }
}

/// [`Plugin::chunked`] with no wait for the GPU: a batch submitted, its
/// cut read and told back on the engine's thread ([`Engine::read_back`]) —
/// in turn behind what else it was handed meanwhile — and the next batch
/// submitted there; `then` told how the run ended, back on that thread:
/// nothing where a read failed.
///
/// 🚨WHY UNWAITED (card the-first-stroke-on-a-frame-come-to-runs-its-
/// plugins-once, 관제 2026-11-25 순서 「told 막고 읽기 → 안 막게」): the
/// cut was read with a wait on the engine's thread, a batch at a time —
/// 🔬4.3–5.6 ms a write of the measuring scene's after the double
/// composite went (k2439, 6.1–10.7 before), every body handed the engine
/// meanwhile standing behind it. ↩️Waited for till 2026-11-25
/// (`Plugin::chunked`, which the run from words keeps).
fn chunked_then(
    engine: &Engine,
    mut chunking: Chunking,
    then: impl FnOnce(&Engine, Option<Result<u32, Cut>>) + Send + 'static,
) {
    if !chunking.goes_on() {
        return then(engine, Some(Ok(0)));
    }
    chunking.batch(engine);
    let told = chunking.told.clone();
    let going = Sent((chunking, then));
    engine.read_back(&told, move |engine, read| {
        let (mut chunking, then) = going.taken();
        match read.map(|read| chunking.heard(&read)) {
            None => then(engine, None),
            Some(Heard::Ended(ended)) => then(engine, Some(ended)),
            Some(Heard::Again) => chunked_then(engine, chunking, then),
        }
    });
}

/// Of `rect`'s tiles, the ones within `since.far` pixels of one it
/// changed under — none where none changed.
fn again(rect: TileRect, Since { changed, far }: Since) -> TileRect {
    let none = TileRect { columns: 0, rows: 0, ..rect };
    if changed.columns == 0 || changed.rows == 0 {
        return none;
    }
    let wide = i64::from(far.div_ceil(TILE));
    let span = |first: i32, count: u32, within: i32, within_count: u32| {
        let start = (i64::from(first) - wide).max(i64::from(within));
        let end = (i64::from(first) + i64::from(count) + wide).min(i64::from(within) + i64::from(within_count));
        (start, end)
    };
    let (left, right) = span(changed.x0, changed.columns, rect.x0, rect.columns);
    let (top, bottom) = span(changed.y0, changed.rows, rect.y0, rect.rows);
    if right <= left || bottom <= top {
        return none;
    }
    TileRect { x0: left as i32, y0: top as i32, columns: (right - left) as u32, rows: (bottom - top) as u32 }
}

/// Of `frame`'s input — (left, top, width, height) from its top-left —
/// what the workgroups `under` (the first, then how many across and
/// down), each `size` pixels, can ask where no pixel asks farther than
/// `reach`: the pixels they draw, `reach` round them, inside the input.
fn laid_for(frame: &Frame<'_>, ([x, y], [across, down]): ([u32; 2], [u32; 2]), size: [u32; 2], reach: u32) -> [i32; 4] {
    let reach = i64::from(reach);
    let axis = |first: u32, count: u32, side: u32, (out_at, out_size): (i32, i32), (in_at, in_size): (i32, i32)| {
        let side = i64::from(side);
        let drawn_from = i64::from(first) * side;
        let drawn_to = ((i64::from(first) + i64::from(count)) * side).min(i64::from(out_size));
        if drawn_to <= drawn_from {
            return (0, 0);
        }
        let from = (i64::from(out_at) + drawn_from - reach - i64::from(in_at)).max(0);
        let to = (i64::from(out_at) + drawn_to + reach - i64::from(in_at)).min(i64::from(in_size));
        (from as i32, (to - from).max(0) as i32)
    };
    let (left, width) = axis(x, across, size[0], (frame.out_origin[0], frame.out_size[0]), (frame.in_origin[0], frame.in_size[0]));
    let (top, height) = axis(y, down, size[1], (frame.out_origin[1], frame.out_size[1]), (frame.in_origin[1], frame.in_size[1]));
    [left, top, width, height]
}

/// The workgroups — the first, then how many across and down — of a
/// dispatch of `whole` groups of `size` whose output starts at `origin` on
/// the tiles' grid that draw a pixel of `pixels` (left, top, right,
/// bottom) on it.
fn groups_under(pixels: [i32; 4], origin: [i32; 2], size: [u32; 2], whole: [u32; 2]) -> ([u32; 2], [u32; 2]) {
    let axis = |low: i32, high: i32, origin: i32, side: u32, most: u32| {
        let (side, most) = (i64::from(side), i64::from(most));
        let first = (i64::from(low) - i64::from(origin)).div_euclid(side).clamp(0, most);
        let end = (i64::from(high) - i64::from(origin) + side - 1).div_euclid(side).clamp(first, most);
        (first as u32, (end - first) as u32)
    };
    let (x, across) = axis(pixels[0], pixels[2], origin[0], size[0], whole[0]);
    let (y, down) = axis(pixels[1], pixels[3], origin[1], size[1], whole[1]);
    ([x, y], [across, down])
}

/// How the buffer of `bound` is made: a uniform or storage buffer, read
/// back where the run writes it, written a chunk at a time where it is the
/// frame.
fn usage(bound: &Bound) -> wgpu::BufferUsages {
    let kind = if bound.uniform { wgpu::BufferUsages::UNIFORM } else { wgpu::BufferUsages::STORAGE };
    let back = if bound.written { wgpu::BufferUsages::COPY_SRC } else { wgpu::BufferUsages::empty() };
    let chunked = if bound.name == FRAME { wgpu::BufferUsages::COPY_DST } else { wgpu::BufferUsages::empty() };
    kind | back | chunked
}

/// `words`, with zeros after them where they are fewer than
/// [`LEAST_WORDS`].
fn least(words: Cow<[u32]>) -> Cow<[u32]> {
    if words.len() >= LEAST_WORDS {
        return words;
    }
    let mut padded = words.into_owned();
    padded.resize(LEAST_WORDS, 0);
    Cow::Owned(padded)
}
