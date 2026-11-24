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
mod tests;
mod tiles;

use std::borrow::Cow;
use std::time::Instant;

use fx_wgsl::{Bound, CHUNK_WORD, Cut, FRAME, Frame, INPUT, Kernel, OUTPUT, RENDER, ROWS, TOLD};

use crate::device::Engine;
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

    /// [`Self::render`] over pictures that stay on the device: `input`'s
    /// tiles and each of `rows`' — a layer's, by slot — read at `frame`'s
    /// input place (its `in_origin` and `in_size`; its `input` and `rows`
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
    pub(crate) fn render_tiled(
        &self,
        engine: &Engine,
        frame: &Frame<'_>,
        at: [i32; 2],
        input: Tiled,
        rows: &[Tiled],
        since: Option<Since>,
    ) -> Option<Result<PluginMade, Cut>> {
        let since = since.filter(|_| !self.kernel.shares_a_group());
        let rect = since.map_or(input.rect, |since| again(input.rect, since));
        if rect.columns == 0 || rect.rows == 0 {
            let far = since.map_or(0, |since| since.far);
            let tiles = plane(engine, "plugin tiles", 4 * LEAST_WORDS as u64);
            return Some(Ok(PluginMade { rect, tiles, far }));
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
        if let Some(planes) = buffer(INPUT) {
            self.tiles.rows_of(engine, input, read, planes, 0);
        }
        if let Some(planes) = buffer(ROWS) {
            for (slot, &row) in rows.iter().enumerate() {
                self.tiles.rows_of(engine, row, read, planes, (area * slot as u64) as u32);
            }
        }
        let batches = Batches::default();
        let read = match self.chunked(engine, &bindings, &buffers, under, most, batches)? {
            Ok(read) => read,
            Err(cut) => return Some(Err(cut)),
        };
        let made = match buffer(OUTPUT) {
            Some(made) => made,
            // A render that writes no pixel made a clear picture.
            None => &plane(engine, OUTPUT, pictured(drawn_area)),
        };
        let tiles = self.tiles.tiles_of(engine, made, 0, drawn, rect)?;
        let far = since.map_or(read, |since| since.far.max(read));
        Some(Ok(PluginMade { rect, tiles, far }))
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
    fn chunked(
        &self,
        engine: &Engine,
        bindings: &[Bound],
        buffers: &[wgpu::Buffer],
        ([x, y], groups): ([u32; 2], [u32; 2]),
        most: u64,
        mut batches: Batches,
    ) -> Option<Result<u32, Cut>> {
        let bound: Vec<_> = bindings.iter().zip(buffers).map(|(bound, buffer)| (bound.number, buffer)).collect();
        let buffer = |name: &str| bindings.iter().position(|bound| bound.name == name).map(|at| &buffers[at]);
        let framed = buffer(FRAME).expect("every render reads its frame as it enters");
        let told = buffer(TOLD).expect("every render reads the cut as it enters");
        let mut left = chunks(groups, most).into_iter().map(|([left, top], size)| ([x + left, y + top], size)).peekable();
        let mut far = 0;
        while left.peek().is_some() {
            let began = Instant::now();
            // A write is laid at the next submit, ahead of its work.
            for (first, size) in left.by_ref().take(batches.size()) {
                engine.queue.write_buffer(framed, 4 * CHUNK_WORD as u64, &le_bytes(&first));
                let groups = (size[0], size[1], 1);
                let chunk = Encoded { pipeline: &self.pipeline, bound: whole(&bound), groups };
                encode(engine, &[chunk]);
            }
            // The prelude's AnicelTold, its words padded to the least a
            // binding holds ([`least`]).
            let [cut, read, ..] = le_words(&engine.read_buffer(told)?)[..] else {
                unreachable!("a binding holds {LEAST_WORDS} words at the least")
            };
            if cut != 0 {
                return Some(Err(Cut));
            }
            far = read;
            batches.took(began.elapsed());
        }
        Some(Ok(far))
    }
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
