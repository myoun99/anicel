//! fx Camera Lens Blur — the app's row_sum.frag, iris_table.frag and
//! iris_gather.frag with lens_light.glsl (`rowSumPasses`,
//! `IrisGatherPass`, `LensLight`), by gpu-int-spec-canvas 1b (4/4): every
//! pixel of the picture the exact sum of its row up to it, each read
//! through the light (`LensSums`); the iris's rows (iris.rs); and each
//! pixel the mean of the pixels its iris covers, each row of it two reads
//! of those sums, stored back through the light (`LensBlur`).
//!
//! 📐The light is worked on held.wgsl's 16-bit scale, where 1b (4/4) had
//! Q.16: so a pixel read with no light is read as the other blurs read it
//! (캔버스 베이스 11-05 — the threshold is a channel, 65535 at one).

#[cfg(test)]
#[path = "lens_tests.rs"]
mod tests;
#[cfg(test)]
#[path = "gather_tests.rs"]
mod gather_tests;

use super::iris::{Focus, Iris, IrisTable, reach_of};
use super::{
    Again, Edge, Encoded, GROUP, Hands, Held, Laid, Paper, TileRect, bands, checked, compile, encode, encode_laid,
    fits, flat, held_words, plane, whole, words_buffer,
};
use crate::device::Engine;
use crate::fail;
use crate::kernels::composite::{Lent, TILE, TILE_TEXELS};
use crate::kernels::plugin::{Batches, Chunked, Pace, Since, again, batched_then};
use crate::kernels::shared::{LUMA_WGSL, PREMULTIPLY_WGSL, WIDE_WGSL, chunks, q, room, sixteen_bit};

/// The most gain a light takes — the app's Highlight Gain's.
pub(crate) const MOST_GAIN: f64 = 100.0;
/// The most fringe a lens takes — the app's Diffraction Fringe's.
pub(crate) const MOST_FRINGE: f64 = 500.0;
/// gather.wgsl's `Gather`: the light's four words and eighteen of its own.
const GATHER_WORDS: usize = 22;
/// What a row of the iris a gather's invocation reads costs, in the
/// charges a device's [`Pace`] is measured in — what a chunk of the gather
/// is sized by, its invocations each reading every row of the table's
/// reach, twice where a fringe weighs the core.
///
/// 🔬Measured on the main PC (2026-11-23 04:29, `a_row_of_the_iris_charges`
/// three times — a new project's canvas at radii 75 and 150, no fringe):
/// 1089, 1156 and 1052 charges; the most of them, as a larger one only
/// makes chunks smaller. A radius it has drawn alone (관제 11-22,
/// lens-blur-sends-every-band-in-one-submit: ≤150 on the GPU during the
/// user's trip): a larger one is the same rows, more of them. ⚠️A ratio of
/// that device's — a row read against a division turned —: one whose
/// memory lags its arithmetic more may spend more per charge on a row.
const ROW_CHARGES: u32 = 1156;
/// sums.wgsl's SUMS_RUN.
const RUN: u32 = 64;
/// A pixel's sum's bytes: four channels of two words.
const SUM_BYTES: u64 = 32;
/// A run's total's: four channels of a word.
const TOTAL_BYTES: u64 = 16;

/// How a lens blur reads the light it spreads — the app's `LensLight`: its
/// gain (0 to 100), its threshold and saturation (0 to 1), and whether it
/// reads in linear light.
#[derive(Clone, Copy, Debug)]
pub(crate) struct Light {
    pub(crate) gain: f64,
    pub(crate) threshold: f64,
    pub(crate) saturation: f64,
    pub(crate) linear: bool,
}

impl Light {
    /// The light a picture is stored in, nothing boosted.
    #[cfg_attr(not(test), allow(dead_code))]
    pub(crate) const STORED: Light = Light {
        gain: 0.0,
        threshold: 1.0,
        saturation: 0.0,
        linear: false,
    };

    /// light.wgsl's `Light`, or none where a value is out of its range.
    fn words(&self) -> Option<[u32; 4]> {
        let in_range = (0.0..=MOST_GAIN).contains(&self.gain)
            && (0.0..=1.0).contains(&self.threshold)
            && (0.0..=1.0).contains(&self.saturation);
        if !in_range {
            return None;
        }
        Some([
            q(self.gain, 16, f64::MAX)? as u32,
            sixteen_bit(self.threshold),
            q(self.saturation, 16, f64::MAX)? as u32,
            u32::from(self.linear),
        ])
    }
}

/// The row sums' two passes, compiled once.
#[derive(Clone)]
pub(crate) struct LensSums {
    runs: wgpu::ComputePipeline,
    carry: wgpu::ComputePipeline,
}

impl LensSums {
    pub(crate) fn new(engine: &Engine) -> Self {
        let more = [WIDE_WGSL, LUMA_WGSL, include_str!("light.wgsl")];
        let own = include_str!("sums.wgsl");
        Self {
            runs: compile(engine, &more, own, "sums_runs"),
            carry: compile(engine, &more, own, "sums_carry"),
        }
    }

    /// The sums of `tiles` — straight RGBA8 over `rect` — read in `light`,
    /// over the `picture`, [left, top, right, bottom) inside them: a plane
    /// of its pixels row after row, each four channels of two words, low
    /// first. Submits the work; the caller waits.
    // Only the tests run the sums alone; the blur runs them in its own.
    #[cfg_attr(not(test), allow(dead_code))]
    pub(crate) fn run(
        &self,
        engine: &Engine,
        tiles: &wgpu::Buffer,
        rect: TileRect,
        picture: [i32; 4],
        light: Light,
    ) -> Option<wgpu::Buffer> {
        let read = ([picture[1], picture[3]], Edge::Nothing);
        let laid = self.lay(engine, tiles, (rect, [Hands::Tiles; 2], room(engine)), (picture, read), light)?;
        let sums = plane(engine, "lens sums", laid.bytes[0]);
        let totals = plane(engine, "lens run totals", laid.bytes[1]);
        encode(engine, &self.passes(tiles, &laid, [&sums, &totals]));
        Some(sums)
    }

    /// The sums' two passes over `plane` as `run` lays them — what is
    /// handed in read as `hands[0]` says, the blur handing on as `hands[1]`
    /// —, on bindings of `room` bytes: none where it refuses them. A row of
    /// the plane past `rows` is summed as the row `edge` reads there
    /// (edge.wgsl) — the plane's own where it reads nothing past them.
    fn lay(
        &self,
        engine: &Engine,
        tiles: &wgpu::Buffer,
        (rect, hands, room): (TileRect, [Hands; 2], u64),
        (plane, (rows, edge)): ([i32; 4], ([i32; 2], Edge)),
        light: Light,
    ) -> Option<Sums> {
        let [left, top, right, _] = plane;
        let read = if edge == Edge::Nothing { plane } else { [left, rows[0], right, rows[1]] };
        let light_words = summed(rect, read, light)?;
        let (width, plane_rows) = sums_rows(plane);
        let runs = width.div_ceil(RUN);
        let groups = (runs.div_ceil(GROUP), plane_rows.div_ceil(GROUP));
        let bytes = sums_bytes(plane);
        checked(engine, tiles, (rect, hands, room), &bytes, [groups].into_iter())?;
        let to = Held::Plane {
            x0: left,
            y0: top,
            width,
        };
        let uniform = wgpu::BufferUsages::UNIFORM;
        let held = held_words(hands[0].held(rect), to, rect);
        let held = words_buffer(engine, "lens held", &held, uniform);
        let mut own = light_words.to_vec();
        own.extend([plane_rows, runs, edge.word()]);
        own.extend(rows.map(|row| row as u32));
        let own = words_buffer(engine, "lens sums pass", &own, uniform);
        Some(Sums {
            bytes,
            held,
            own,
            groups,
        })
    }

    /// The sums' two passes as `lay` laid them, into `sums` and `totals` —
    /// planes that hold at least its bytes.
    fn passes<'a>(
        &'a self,
        tiles: &'a wgpu::Buffer,
        laid: &'a Sums,
        [sums, totals]: [&'a wgpu::Buffer; 2],
    ) -> [Encoded<'a>; 2] {
        let Sums { held, own, groups, .. } = laid;
        [
            Encoded {
                pipeline: &self.runs,
                bound: whole(&[(0, held), (1, tiles), (2, sums), (3, own), (4, totals)]),
                groups: flat(*groups),
            },
            Encoded {
                pipeline: &self.carry,
                bound: whole(&[(0, held), (2, sums), (3, own), (4, totals)]),
                groups: flat(*groups),
            },
        ]
    }
}

/// A picture's row sums as their passes lay them: the plane's bytes and
/// the totals', and the passes' words and workgroups.
struct Sums {
    bytes: [u64; 2],
    held: wgpu::Buffer,
    own: wgpu::Buffer,
    groups: (u32, u32),
}

/// The light's words where `rect` holds `picture` and the light is in its
/// range — what sums take — or none.
fn summed(rect: TileRect, picture: [i32; 4], light: Light) -> Option<[u32; 4]> {
    if !rect.holds(picture) {
        return fail(format!("{picture:?} is no picture inside {rect:?}"));
    }
    let Some(words) = light.words() else {
        return fail(format!("{light:?} is past what a light takes"));
    };
    Some(words)
}

/// A picture's width and rows.
fn sums_rows(picture: [i32; 4]) -> (u32, u32) {
    let [left, top, right, bottom] = picture;
    ((right - left) as u32, (bottom - top) as u32)
}

/// The bytes the sums of `picture` hold, and its runs' totals.
fn sums_bytes(picture: [i32; 4]) -> [u64; 2] {
    let (width, rows) = sums_rows(picture);
    let runs = width.div_ceil(RUN);
    [
        u64::from(width) * u64::from(rows) * SUM_BYTES,
        u64::from(runs) * u64::from(rows) * TOTAL_BYTES,
    ]
}

/// Of `rect`'s tiles, those `picture` — [left, top, right, bottom) —
/// lies on.
fn lain_on(rect: TileRect, [left, top, right, bottom]: [i32; 4]) -> TileRect {
    let side = TILE as i32;
    let [x0, y0] = [left, top].map(|first| first.div_euclid(side));
    let [x1, y1] = [right, bottom].map(|end| (end + side - 1).div_euclid(side));
    let (x0, y0) = (x0.max(rect.x0), y0.max(rect.y0));
    let x1 = x1.min(rect.x0 + rect.columns as i32);
    let y1 = y1.min(rect.y0 + rect.rows as i32);
    TileRect { x0, y0, columns: (x1 - x0).max(0) as u32, rows: (y1 - y0).max(0) as u32 }
}

/// The most one invocation of a gather spends, in charges
/// ([`ROW_CHARGES`]): every row of the table's `reach` either way of its
/// pixel, twice where `fringed` — the core read beside the outline
/// (gather.wgsl) — whatever level a blur map names, as none reaches past
/// the table's.
fn gather_share(reach: u32, fringed: bool) -> u32 {
    let rows = (2 * reach + 1) * if fringed { 2 } else { 1 };
    rows.saturating_mul(ROW_CHARGES)
}

/// What of a blur map's pixel names its level — the app's
/// `IrisMapChannel`: one of its channels, or its luma. Each is gather.wgsl's
/// word for it (MAP_LUMA).
#[derive(Clone, Copy, Debug)]
pub(crate) enum MapChannel {
    Red = 0,
    Green = 1,
    Blue = 2,
    Alpha = 3,
    Luminance = 4,
}

/// A blur map — the app's `IrisMap`: its tiles — straight RGBA8 over the
/// blur's own rectangle as the kernel reads them, or what a chain draws
/// them from (kernels/chain) —, the channel it is read through, and its
/// focus.
#[derive(Clone, Copy)]
pub(crate) struct BlurMap<T> {
    pub(crate) tiles: T,
    pub(crate) channel: MapChannel,
    pub(crate) focus: Focus,
}

/// A camera lens blur's settings — the app's `IrisGatherPass` but its map:
/// its iris and radius (raster pixels), its fringe (0 to 500), its light,
/// and the paper it keeps to, reading past it as its edge has it — or none,
/// where past the picture there is nothing.
#[derive(Clone, Copy, Debug)]
pub(crate) struct Lens {
    pub(crate) iris: Iris,
    pub(crate) radius: f64,
    pub(crate) fringe: f64,
    pub(crate) light: Light,
    pub(crate) paper: Option<Paper>,
}

/// fx Camera Lens Blur, whole: its sums, its iris's table and the gather,
/// compiled once.
pub(crate) struct LensBlur {
    sums: LensSums,
    table: IrisTable,
    gather: wgpu::ComputePipeline,
}

impl LensBlur {
    pub(crate) fn new(engine: &Engine) -> Self {
        let more = [WIDE_WGSL, LUMA_WGSL, PREMULTIPLY_WGSL, include_str!("light.wgsl")];
        Self {
            sums: LensSums::new(engine),
            table: IrisTable::new(engine),
            gather: compile(engine, &more, include_str!("gather.wgsl"), "iris_gather"),
        }
    }

    /// Blurs what is handed in over `rect` (`hands[0]`: straight RGBA8
    /// tiles, or a plane a blur before it put unrounded) by `lens` over the
    /// `picture`, [left, top, right, bottom) inside them, each pixel at the
    /// level `map` names where there is one. Returns what it puts over the
    /// same rectangle as `hands[1]` says, nothing outside the picture — or
    /// the paper, where it keeps to one. Submits the work; the caller
    /// waits. The sums and what it puts are the engine's spares, as a
    /// Gaussian's planes and tiles are ([`super::run`]). Its gather goes in
    /// chunks the device's pace sizes, each a submit of its own
    /// ([`Self::run_in`]).
    pub(crate) fn run(
        &self,
        engine: &Engine,
        (tiles, rect, hands): (&wgpu::Buffer, TileRect, [Hands; 2]),
        picture: [i32; 4],
        lens: &Lens,
        map: Option<BlurMap<&wgpu::Buffer>>,
    ) -> Option<Lent> {
        let pace = Pace::of(engine)?;
        self.run_in(engine, (tiles, rect, hands), picture, (lens, map), (room(engine), pace))
    }

    /// `run`, in bands whose sums a binding of `room` bytes holds
    /// ([`bands`]): a band's sums are its rows and the iris's reach past
    /// them each side, inside the picture or past the paper as its edge
    /// reads them — every row its gather reads —, one plane of them each
    /// band's in turn. Each band's gather goes in chunks of as many
    /// workgroups as `pace` finishes within the budget, every invocation
    /// reading every row of the table's reach ([`ROW_CHARGES`]), each chunk
    /// a submit of its own (the shared `chunks`) after the band's sums, a
    /// submit of theirs — the first band's with the clear of what the
    /// gather puts.
    ///
    /// 🗣️관제 2026-11-22 (lens-blur-sends-every-band-in-one-submit): 「한
    /// 제출을 일의 크기로 자른다 — 다른 커널 가족에 「한 제출의 상한」이 이미
    /// 있으면 그 법을 쓴다」 — the plug-ins' (`kernels/plugin`). ↩️Every
    /// band's sums and gather went in one submit till then: a new
    /// project's canvas, 2340 × 1654, at a radius of 500 with a fringe
    /// read some 7.7 billion rows of sums in it — reckoned, never run
    /// (camera-lens-blur-on-an-empty-image-row-reset-the-gpu-driver 11-22
    /// 17:22) — more than a slow device may do inside Windows' ~2 s reset.
    fn run_in(
        &self,
        engine: &Engine,
        (tiles, rect, hands): (&wgpu::Buffer, TileRect, [Hands; 2]),
        picture: [i32; 4],
        (lens, map): (&Lens, Option<BlurMap<&wgpu::Buffer>>),
        (room, pace): (u64, Pace),
    ) -> Option<Lent> {
        let mut gathering = self.gathering(engine, (tiles, rect, hands), picture, (lens, map), (room, pace), None)?;
        while gathering.goes_on() {
            gathering.submit_next(engine);
        }
        Some(gathering.out)
    }

    /// [`Self::run`] apart: its sums and gather go to the device a batch at
    /// a time, the next once the last is through, told back unwaited on the
    /// engine's thread ([`batched_then`]) — so the bodies handed the engine
    /// meanwhile go between its batches, and a wait for the GPU waits for a
    /// batch of it, not the whole blur. `then` is told there what it put —
    /// none where it failed (the last error says). Its gather puts only the
    /// pixels of the tiles `again` says, where it says any — their rows'
    /// sums alone summed —, the rest as it lays them ([`Self::put_again`]).
    pub(crate) fn run_then(
        &self,
        engine: &Engine,
        (tiles, rect, hands): (&wgpu::Buffer, TileRect, [Hands; 2]),
        picture: [i32; 4],
        (lens, map): (&Lens, Option<BlurMap<&wgpu::Buffer>>),
        again: Option<Again<'_>>,
        then: impl FnOnce(&Engine, Option<Lent>) + Send + 'static,
    ) {
        let handed = (tiles, rect, hands);
        let laid = |pace| self.gathering(engine, handed, picture, (lens, map), (room(engine), pace), again);
        match Pace::of(engine).and_then(laid) {
            Some(gathering) => batched_then(engine, gathering, Batches::default(), then),
            None => then(engine, None),
        }
    }

    /// Of `rect`'s tiles, those a run of `lens` over `picture` puts again
    /// since a run of the same over the same — but for the tiles `changed`
    /// under it: those its iris reaches from them ([`again`]), and across
    /// the paper where its edge wraps round, of those the picture lies on.
    /// None where that is every one: so it is run whole.
    ///
    /// 🗣️관제 2026-12-19 (a-stroke-under-a-lens-blurs-the-whole-row-again):
    /// 「부분이 전체보다 싸지 않을 때는 전체로 돈다 — 그 갈림은 상수가 아니라 덮는
    /// 넓이로」. 🔬What a run put again takes goes as its tiles do, the copy
    /// of what lies under it with it (the Surface, release, 2340×1654 at
    /// the device's own pace, two tiles changed at the middle: 5.4 · 9.4 ·
    /// 11.8 · 30.3 ms against 36.2 · 71.2 · 125.9 · 182.3 whole at radii
    /// 20 · 50 · 100 · 150, 4.9 · 4.9 · 4.9 · 12.1% of the tiles; at 300
    /// 99 against 344, 22.7%; at the most, 497.7, 250 against 518, 36.4%):
    /// a part is run wherever it is one.
    pub(crate) fn put_again(rect: TileRect, picture: [i32; 4], lens: &Lens, changed: TileRect) -> Option<TileRect> {
        let lain = lain_on(rect, picture);
        let far = reach_of(lens.radius);
        let mut tiles = again(lain, Since { changed, far });
        let [left, top, right, bottom] = changed.pixels();
        let far = far as i32;
        if let Some(Paper { rect: paper, edge: Edge::Wrap }) = lens.paper.filter(|_| tiles.columns > 0 && tiles.rows > 0) {
            // A pixel past one side reads the other's: what changed within
            // its reach of a side, the iris reads past the other.
            if left - far < paper[0] || right + far > paper[2] {
                (tiles.x0, tiles.columns) = (lain.x0, lain.columns);
            }
            if top - far < paper[1] || bottom + far > paper[3] {
                (tiles.y0, tiles.rows) = (lain.y0, lain.rows);
            }
        }
        (tiles != lain).then_some(tiles)
    }

    /// [`Self::run_in`]'s sums and gather laid, none submitted: its gather
    /// over the pixels of the tiles `again` says alone, where it says any.
    fn gathering(
        &self,
        engine: &Engine,
        (tiles, rect, hands): (&wgpu::Buffer, TileRect, [Hands; 2]),
        picture: [i32; 4],
        (lens, map): (&Lens, Option<BlurMap<&wgpu::Buffer>>),
        (room, pace): (u64, Pace),
        again: Option<Again<'_>>,
    ) -> Option<Gathering> {
        let in_range = (0.0..=MOST_FRINGE).contains(&lens.fringe);
        let fringe = in_range.then(|| q(lens.fringe / MOST_FRINGE, 16, f64::MAX));
        let Some(fringe) = fringe.flatten() else {
            return fail(format!("a fringe of {} is past 0 to {MOST_FRINGE}", lens.fringe));
        };
        let paper = lens.paper.map_or(picture, |paper| paper.rect);
        let edge = lens.paper.map_or(Edge::Nothing, |paper| paper.edge);
        let [left, top, right, bottom] = picture;
        let within = paper[0] >= left && paper[1] >= top && paper[2] <= right && paper[3] <= bottom;
        if paper[0] >= paper[2] || paper[1] >= paper[3] || !within {
            return fail(format!("{paper:?} is no paper inside the picture {picture:?}"));
        }
        if map.is_some_and(|map| map.tiles.size() < rect.tiles() * TILE_TEXELS * 4) {
            return fail(format!("a blur map's tiles hold less than {rect:?}"));
        }
        // Bound whole, as the tiles are ([`checked`]).
        if let Some(map) = map.filter(|map| map.tiles.size() > room) {
            let bytes = map.tiles.size();
            return fail(format!("a blur map's tiles of {bytes} bytes exceed a binding of {room}"));
        }
        let light = summed(rect, picture, lens.light)?;
        // The pixels its gather puts: the picture's — or those of the tiles
        // it puts again, what it puts lying first as what is under it.
        let put_bytes = hands[1].bytes(rect);
        let put = again.map_or(picture, |again| {
            let [l, t, r, b] = again.tiles.pixels();
            [l.max(left), t.max(top), r.min(right), b.min(bottom)]
        });
        if again.is_some_and(|again| !again.tiles.lies_in(rect)) || put[0] >= put[2] || put[1] >= put[3] {
            return fail(format!("{:?} put again put no pixel of {picture:?} in {rect:?}", again.map(|a| a.tiles)));
        }
        let under = again.and_then(|again| again.under);
        if under.is_some_and(|under| under.size() < put_bytes) {
            return fail(format!("what lies under a lens blur holds less than {rect:?}"));
        }
        let laid = self.table.run(engine, lens.iris, lens.radius, map.map(|map| map.focus))?;
        let reach = laid.reach as i32;
        // A band's sums: its rows and the iris's reach past them each side,
        // inside the picture where past it there is nothing; else each row
        // summed as the edge reads it there (sums.wgsl), so the gather reads
        // every row as it is — the band and its reach, as many rows as a
        // band in the picture's midst sums.
        let sums_over = |[first, end]: [i32; 2]| {
            let (from, to) = (first - reach, end + reach);
            match edge {
                Edge::Nothing => [left, top.max(from), right, bottom.min(to)],
                _ => [left, from, right, to],
            }
        };
        let Some(bands) = bands([put[1], put[3]], |band| sums_bytes(sums_over(band))[0] <= room)
        else {
            let row = sums_bytes(sums_over([put[1], put[1] + 1]))[0];
            return fail(format!("a band of one row sums {row} bytes, past a binding of {room}"));
        };
        let width = (put[2] - put[0]) as u32;
        let groups = |[first, end]: [i32; 2]| {
            (width.div_ceil(GROUP), ((end - first) as u32).div_ceil(GROUP))
        };
        fits(engine, &[], bands.iter().copied().map(groups))?;
        let sums: Vec<Sums> = bands
            .iter()
            .map(|&band| {
                let plane = (sums_over(band), ([paper[1], paper[3]], edge));
                self.sums.lay(engine, tiles, (rect, hands, room), plane, lens.light)
            })
            .collect::<Option<_>>()?;
        let most = [0, 1].map(|k| sums.iter().map(|laid| laid.bytes[k]).max().unwrap_or(0));
        let planes = most.map(|bytes| engine.spares.of(engine, bytes));
        let mut own = light.to_vec();
        own.extend(picture.iter().chain(&paper).map(|&edge| edge as u32));
        own.extend([edge.word(), fringe as u32, laid.reach, laid.rows]);
        own.extend([laid.levels, map.map_or(0, |map| map.channel as u32)]);
        let held = held_words(hands[0].held(rect), hands[1].held(rect), rect);
        let held = words_buffer(engine, "lens held", &held, wgpu::BufferUsages::UNIFORM);
        let out = engine.spares.of(engine, put_bytes);
        let map_tiles = map.map_or(tiles, |map| map.tiles).clone();
        let most = pace.chunk(gather_share(laid.reach, fringe > 0), GROUP * GROUP);
        // A band's sums, then its gather out of them a chunk at a time —
        // the next band's sums go in the same plane after its last.
        let mut pieces = Vec::new();
        for (at, &band) in bands.iter().enumerate() {
            pieces.push(Piece::Sums(at));
            let (across, down) = groups(band);
            let gathered = chunks([across, down], most).into_iter();
            pieces.extend(gathered.map(|(first, size)| Piece::Gather { band: at, first, size }));
        }
        Some(Gathering {
            sums: self.sums.clone(),
            gather: self.gather.clone(),
            tiles: tiles.clone(),
            laid: sums,
            planes,
            out,
            held,
            table: laid.table,
            map_tiles,
            own,
            bands: bands.iter().map(|&band| (band, sums_over(band)[1])).collect(),
            left: put[0],
            lies: Some((put_bytes, under.cloned())),
            pieces: pieces.into_iter(),
        })
    }
}

/// A camera lens blur's sums and gather as they go to the device
/// ([`LensBlur::gathering`]), each a submit of its own: what they bind,
/// each band's rows and the first its sums hold, the left of the pixels
/// it puts, the bytes the first band's sums lay of what the gather puts —
/// zeroed, or copied from what lies under it ([`Again`]) —, and the
/// submits still to go.
struct Gathering {
    sums: LensSums,
    gather: wgpu::ComputePipeline,
    tiles: wgpu::Buffer,
    laid: Vec<Sums>,
    planes: [Lent; 2],
    out: Lent,
    held: wgpu::Buffer,
    table: wgpu::Buffer,
    map_tiles: wgpu::Buffer,
    own: Vec<u32>,
    bands: Vec<([i32; 2], i32)>,
    left: i32,
    lies: Option<(u64, Option<wgpu::Buffer>)>,
    pieces: std::vec::IntoIter<Piece>,
}

/// A submit of a lens blur's ([`Gathering`]): a band's sums, or a chunk of
/// its gather — its first workgroup across and down, and how many.
enum Piece {
    Sums(usize),
    Gather { band: usize, first: [u32; 2], size: [u32; 2] },
}

impl Chunked for Gathering {
    type Ended = Lent;

    fn goes_on(&self) -> bool {
        self.pieces.len() > 0
    }

    fn submit_next(&mut self, engine: &Engine) {
        let Some(piece) = self.pieces.next() else {
            return;
        };
        let planes = [self.planes[0].buffer(), self.planes[1].buffer()];
        match piece {
            Piece::Sums(band) => {
                let lies = self.lies.take();
                let lies = lies.as_ref().map(|(bytes, under)| Laid {
                    buffer: self.out.buffer(),
                    bytes: *bytes,
                    under: under.as_ref(),
                });
                let passes = self.sums.passes(&self.tiles, &self.laid[band], planes);
                encode_laid(engine, lies.as_slice(), &passes);
            }
            Piece::Gather { band, first: [column, row], size: [wide, high] } => {
                let ([top, end], sums_top) = self.bands[band];
                let first = [self.left + (column * GROUP) as i32, top + (row * GROUP) as i32];
                let mut own = self.own.clone();
                own.extend([sums_top, first[0], first[1], end].map(|word| word as u32));
                debug_assert_eq!(own.len(), GATHER_WORDS);
                let own = words_buffer(engine, "lens gather", &own, wgpu::BufferUsages::UNIFORM);
                let bound = [
                    (0, &self.held),
                    (1, &self.tiles),
                    (2, self.out.buffer()),
                    (3, &own),
                    (4, planes[0]),
                    (5, &self.table),
                    (6, &self.map_tiles),
                ];
                let gather = Encoded {
                    pipeline: &self.gather,
                    bound: whole(&bound),
                    groups: (wide, high, 1),
                };
                encode(engine, &[gather]);
            }
        }
    }

    fn told(&self) -> Option<wgpu::Buffer> {
        None
    }

    fn heard(&mut self, _: &[u8]) -> Option<Lent> {
        (!self.goes_on()).then(|| self.out.clone())
    }
}
