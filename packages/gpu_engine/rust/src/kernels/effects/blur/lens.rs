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

use super::iris::{Focus, Iris, IrisTable};
use super::{
    Edge, Encoded, GROUP, Hands, Held, Paper, TileRect, bands, checked, compile, encode, encode_cleared,
    fits, flat, held_words, plane, whole, words_buffer,
};
use crate::device::Engine;
use crate::fail;
use crate::kernels::composite::{Lent, TILE_TEXELS};
use crate::kernels::plugin::Pace;
use crate::kernels::shared::{PREMULTIPLY_WGSL, WIDE_WGSL, chunks, q, room, sixteen_bit};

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
pub(crate) struct LensSums {
    runs: wgpu::ComputePipeline,
    carry: wgpu::ComputePipeline,
}

impl LensSums {
    pub(crate) fn new(engine: &Engine) -> Self {
        let more = [WIDE_WGSL, include_str!("light.wgsl")];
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
        let more = [WIDE_WGSL, PREMULTIPLY_WGSL, include_str!("light.wgsl")];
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
        let Some(bands) = bands([top, bottom], |band| sums_bytes(sums_over(band))[0] <= room)
        else {
            let row = sums_bytes(sums_over([top, top + 1]))[0];
            return fail(format!("a band of one row sums {row} bytes, past a binding of {room}"));
        };
        let width = (right - left) as u32;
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
        let uniform = wgpu::BufferUsages::UNIFORM;
        let held = held_words(hands[0].held(rect), hands[1].held(rect), rect);
        let held = words_buffer(engine, "lens held", &held, uniform);
        // Nothing outside the pixels the gather puts: zeroed with the passes.
        let put_bytes = hands[1].bytes(rect);
        let out = engine.spares.of(engine, put_bytes);
        let map_tiles = map.map_or(tiles, |map| map.tiles);
        let most = pace.chunk(gather_share(laid.reach, fringe > 0), GROUP * GROUP);
        let both = [planes[0].buffer(), planes[1].buffer()];
        let mut clear = Some((out.buffer(), put_bytes));
        // A band's sums, then its gather out of them a chunk at a time —
        // the next band's sums go in the same plane after its last.
        for (&band, laid_sums) in bands.iter().zip(&sums) {
            encode_cleared(engine, clear.take().as_slice(), &self.sums.passes(tiles, laid_sums, both));
            let (across, down) = groups(band);
            for ([column, row], [wide, high]) in chunks([across, down], most) {
                let mut own = own.clone();
                let first = [left + (column * GROUP) as i32, band[0] + (row * GROUP) as i32];
                let words = [sums_over(band)[1], first[0], first[1], band[1]];
                own.extend(words.map(|word| word as u32));
                debug_assert_eq!(own.len(), GATHER_WORDS);
                let own = words_buffer(engine, "lens gather", &own, uniform);
                let bound = [
                    (0, &held),
                    (1, tiles),
                    (2, out.buffer()),
                    (3, &own),
                    (4, planes[0].buffer()),
                    (5, &laid.table),
                    (6, map_tiles),
                ];
                let gather = Encoded {
                    pipeline: &self.gather,
                    bound: whole(&bound),
                    groups: (wide, high, 1),
                };
                encode(engine, &[gather]);
            }
        }
        Some(out)
    }
}
