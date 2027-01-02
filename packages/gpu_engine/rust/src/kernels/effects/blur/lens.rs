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
//!
//! 🗣️a-tamaboke-is-made-with-the-lens-blur-Q1 a (유저 2026-12-30): what a
//! lamp out of focus shows — a rim of colour, an edge as hard or as soft as
//! asked, and a colour that is not all gone where it is brightest. The rim
//! is a circle for each colour ([`Lens::colours`]); the edge a
//! second blur by a small circle of the same iris ([`Lens::circles`]); the
//! colour is kept as the light is stored (light.wgsl's `light_covered`).
//! Each begins at none, the blur then what it was before them, to the byte.

#[cfg(test)]
#[path = "lens_tests.rs"]
mod tests;
#[cfg(test)]
#[path = "gather_tests.rs"]
mod gather_tests;
#[path = "spectrum.rs"]
mod spectrum;

use self::spectrum::{Spectrum, Turn, Turned, Turning};
use super::iris::{Focus, Iris, IrisLaid, IrisTable, reach_of};
use super::{
    Edge, Encoded, GROUP, Hands, Held, Laid, Paper, TileRect, bands, checked, compile, encode_laid,
    fits, flat, held_words, plane, whole, words_buffer,
};
use crate::device::Engine;
use crate::fail;
use crate::kernels::composite::{Lent, TILE_TEXELS};
use crate::kernels::plugin::{Batches, CHUNK_BUDGET, Chunked, GivenUp, Pace, Since, again, batched_then};
use crate::kernels::shared::{LUMA_WGSL, PREMULTIPLY_WGSL, WIDE_WGSL, chunks, encode, q, room, sixteen_bit};

/// The most gain a light takes — the app's Highlight Gain's.
pub(crate) const MOST_GAIN: f64 = 100.0;
/// The most fringe a lens takes — the app's Diffraction Fringe's.
pub(crate) const MOST_FRINGE: f64 = 500.0;
/// gather.wgsl's `Gather`: the light's four words and twenty-two of its own.
const GATHER_WORDS: usize = 26;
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
/// A pixel's light's from one circle to the next (lit.wgsl).
const LIT_BYTES: u64 = 16;

/// The bytes a band's sums take at the most, where a band may be cut to as
/// few and not read its rows over and over for it ([`Passed::holds`]).
///
/// 🚨A LENS HOLDS NO MORE THAN ITS WORK NEEDS AT A TIME (card a-stroke-on-a-
/// lens-frame-just-stepped-to-waits-for-its-picture, 2027-01-03). A band was
/// as tall as a binding let it be till then: the sums of a new project's
/// canvas are some 125 MB in one, made anew after each rest, and whatever came
/// after the lens stood behind the making of them: what goes to the GPU was
/// cut by time already (`Pace::chunk`), and the memory it works in by nothing.
/// 🔬Its memory made at a radius of 20 (the Surface, release, quiet): 38 ms in
/// one, 12 in bands of 32 MB made apart (`Spares`), the whole lens 79 → 59;
/// at 60 15 → 22 and 66 → 71, at 150 45 → 24 and 111 → 92. ⛔Not 16: at 60,
/// whose bands then read their rows over, the whole took 126.
const EASILY_MADE: u64 = 32 << 20;

/// How far past an iris's reach a pixel it covers may lie: a centre within
/// 2^-10 of it is on it (iris_table.wgsl's `iris_most`).
const ON_THE_EDGE: i32 = 1;

/// What a run puts again since the one before ([`LensBlur::put_again`]):
/// the `pixels` its iris reaches, [left, top, right, bottom), and the
/// `tiles` they lie in.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) struct PutAgain {
    pub(crate) tiles: TileRect,
    pub(crate) pixels: [i32; 4],
}

/// The `pixels` alone a run gathers, [left, top, right, bottom), what it
/// puts lying first as `under` holds it — what a run before put over the
/// same rectangle, laid out as this one puts — or as nothing where none is.
#[derive(Clone, Copy)]
pub(crate) struct PutOver<'a> {
    pub(crate) pixels: [i32; 4],
    pub(crate) under: Option<&'a wgpu::Buffer>,
}

/// What of `pixels` lies in `within`, both [left, top, right, bottom).
fn inside([left, top, right, bottom]: [i32; 4], within: [i32; 4]) -> [i32; 4] {
    [left.max(within[0]), top.max(within[1]), right.min(within[2]), bottom.min(within[3])]
}

/// How a lens blur reads the light it spreads — the app's `LensLight`: its
/// gain (0 to 100), its threshold and saturation (0 to 1), whether it reads
/// in linear light, and how much of its own colour what comes out brighter
/// than white keeps (0, white, to 1).
#[derive(Clone, Copy, Debug)]
pub(crate) struct Light {
    pub(crate) gain: f64,
    pub(crate) threshold: f64,
    pub(crate) saturation: f64,
    pub(crate) linear: bool,
    pub(crate) preserves: f64,
}

impl Light {
    /// The light a picture is stored in, nothing boosted.
    #[cfg_attr(not(test), allow(dead_code))]
    pub(crate) const STORED: Light = Light {
        gain: 0.0,
        threshold: 1.0,
        saturation: 0.0,
        linear: false,
        preserves: 0.0,
    };

    /// light.wgsl's `Light`, or none where a value is out of its range.
    fn words(&self) -> Option<[u32; 4]> {
        let in_range = (0.0..=MOST_GAIN).contains(&self.gain)
            && (0.0..=1.0).contains(&self.threshold)
            && (0.0..=1.0).contains(&self.saturation)
            && (0.0..=1.0).contains(&self.preserves);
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
        let own = concat!(include_str!("lit.wgsl"), include_str!("sums.wgsl"));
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
        checked(engine, tiles, (rect, [Hands::Tiles; 2], room(engine)), &[], [].into_iter())?;
        let light = summed(rect, picture, light)?;
        let read = ([picture[1], picture[3]], Edge::Nothing);
        let laid = self.lay(engine, (rect, Held::Tiles), (picture, read), light)?;
        let sums = plane(engine, "lens sums", laid.bytes[0]);
        let totals = plane(engine, "lens run totals", laid.bytes[1]);
        encode(engine, &self.passes(tiles, &laid, [&sums, &totals]));
        Some(sums)
    }

    /// The sums' two passes over `plane` as `run` lays them, what they read
    /// found over `rect` as `from` says, through the light its words say
    /// ([`summed`]): none where a binding holds none of them. A row of the
    /// plane past `rows` is summed as the row `edge` reads there (edge.wgsl)
    /// — the plane's own where it reads nothing past them.
    fn lay(
        &self,
        engine: &Engine,
        (rect, from): (TileRect, Held),
        (plane, (rows, edge)): ([i32; 4], ([i32; 2], Edge)),
        light: [u32; 4],
    ) -> Option<Sums> {
        let [left, top, _, _] = plane;
        let (width, plane_rows) = sums_rows(plane);
        let runs = width.div_ceil(RUN);
        let groups = (runs.div_ceil(GROUP), plane_rows.div_ceil(GROUP));
        let bytes = sums_bytes(plane);
        fits(engine, &bytes, [groups].into_iter())?;
        let to = Held::Plane {
            x0: left,
            y0: top,
            width,
        };
        let uniform = wgpu::BufferUsages::UNIFORM;
        let held = held_words(from, to, rect, [0; 2]);
        let held = words_buffer(engine, "lens held", &held, uniform);
        let mut own = light.to_vec();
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
/// (gather.wgsl) —, and as many times as there are `circles`,
/// whatever level a blur map names, as none reaches past the table's.
///
/// 🔬Three circles take the Surface 1.7 times a circle's row, not three
/// (12-31, 365 and 393 charges against 215 and 226 a row): each channel reads
/// its own circle's run and no other's, but from three places of the sums.
/// Counted whole, for a device that waits longer on them; the chunks are but
/// smaller.
fn gather_share(reach: u32, fringed: bool, circles: u32) -> u32 {
    let rows = (2 * reach + 1) * if fringed { 2 } else { 1 } * circles;
    rows.saturating_mul(ROW_CHARGES)
}

/// The pixels a gather of `far` rows' and columns' reach takes to put `put`,
/// each [left, top, right, bottom). Its columns are those of `paper` it reads
/// as `edge` has them — the whole of its width where they go round or back
/// from it, taken by how long the paper is ([`Edge::kept`]). Its rows are its
/// own and its reach past them each side, one past the paper what `edge`
/// reads there — as many as a band in the picture's midst takes —, but none
/// where nothing is.
fn taken_by(put: [i32; 4], far: i32, (paper, edge): ([i32; 4], Edge)) -> [i32; 4] {
    let [left, top, right, bottom] = put;
    let [first, end] = edge.kept([left - far, right + far], [paper[0], paper[2]]);
    let rows = [top - far, bottom + far];
    let [over, under] = if edge == Edge::Nothing { edge.hull(rows, [paper[1], paper[3]]) } else { rows };
    [first, over, end, under]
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
/// its iris and radius (raster pixels), its fringe (0 to 500), how soft its
/// circle's edge is (0 to 1), how big each colour's circle is, of its own
/// (past 0, to 1), its light, and the paper it keeps to, reading past it as
/// its edge has it — or none, where past the picture there is nothing.
#[derive(Clone, Copy, Debug)]
pub(crate) struct Lens {
    pub(crate) iris: Iris,
    pub(crate) radius: f64,
    pub(crate) fringe: f64,
    pub(crate) softness: f64,
    /// Red's, green's — and the alpha's — and blue's: a rim of the colour
    /// whose circles are the largest (the app's `irisColoursOf`). None is
    /// larger than the lens's own ([`super::iris`] refuses one), so it reads
    /// no farther ([`reach_of`]).
    pub(crate) colours: [f64; 3],
    pub(crate) light: Light,
    pub(crate) paper: Option<Paper>,
}

impl Lens {
    /// The radii it is gathered at, one after another: its own — or, soft,
    /// that less the small circle's, and then the small circle's, up to half
    /// of it each.
    ///
    /// 📐One iris gathered after another of the same shape is that shape as
    /// big as the two together, its edge a slope as wide as the small one is
    /// (a convex shape added to itself scaled is itself scaled: Minkowski).
    /// So a soft circle is as large as a hard one and reads no farther
    /// ([`LensBlur::put_again`]), at the cost of a hard one and its sums
    /// again. ⚠️A small circle under a pixel covers its own pixel alone, and
    /// is not gathered: the picture is the same without.
    fn circles(&self) -> Vec<f64> {
        let small = self.radius * self.softness / 2.0;
        let own = self.radius - small;
        if small < 1.0 { vec![own] } else { vec![own, small] }
    }

    /// How big the circles are that each of those is drawn as: one for every
    /// colour, or one for each where it parts them.
    fn parted(&self) -> &[f64] {
        let apart = self.colours != [1.0; 3];
        &self.colours[..if apart { 3 } else { 1 }]
    }
}

/// The two ways a circle of a lens goes, the same bytes by either: a row of
/// it read for each pixel within its radius (gather.wgsl), or its spectrum
/// (spectrum.wgsl).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum By {
    Rows,
    Spectrum,
}

/// fx Camera Lens Blur, whole: its sums, its iris's table, the gather and
/// the spectrum's kernels, compiled once.
pub(crate) struct LensBlur {
    sums: LensSums,
    table: IrisTable,
    gather: wgpu::ComputePipeline,
    spectrum: Spectrum,
}

#[cfg(test)]
thread_local! {
    /// The way every circle that can goes, whatever it costs: a test's own.
    static ONLY: std::cell::Cell<Option<By>> = const { std::cell::Cell::new(None) };
}

impl LensBlur {
    pub(crate) fn new(engine: &Engine) -> Self {
        engine.at_once(|at_once| {
            let sums = at_once.begins(|| LensSums::new(engine));
            let table = at_once.begins(|| IrisTable::new(engine));
            let spectrum = at_once.begins(|| Spectrum::new(engine));
            let more = [WIDE_WGSL, LUMA_WGSL, PREMULTIPLY_WGSL, include_str!("light.wgsl")];
            let own = concat!(include_str!("lit.wgsl"), include_str!("gather.wgsl"));
            let gather = compile(engine, &more, own, "iris_gather");
            Self {
                sums: sums.made(),
                table: table.made(),
                gather,
                spectrum: spectrum.made(),
            }
        })
    }

    /// How `circle`, which puts `put` for so many `colours`, goes: the way
    /// reckoned to cost the least of a device's time, told by no device's
    /// name — each counted in what its [`Pace`] is measured in. By its rows
    /// where a blur map names a circle a pixel, or a binding of `room` bytes
    /// holds no block's points.
    fn goes_by(&self, circle: &Circle, put: [i32; 4], (colours, mapped): (u32, bool), room: u64) -> By {
        let turning = Turning::of(put, circle.reach(), colours);
        let Some(turning) = turning.filter(|turning| !mapped && turning.bytes()[0] <= room) else {
            return By::Rows;
        };
        #[cfg(test)]
        if let Some(only) = ONLY.get() {
            return only;
        }
        let rows = turning.gathered(circle.share(colours));
        if turning.charges() < rows { By::Spectrum } else { By::Rows }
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
        let handed = (tiles, rect, hands);
        let mut gathering =
            self.gathering(engine, handed, picture, (lens, map), (room, pace), (None, &GivenUp::NEVER))?;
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
    /// none where it failed, or was `given_up` (the last error says) — which
    /// cuts it finer where nobody waits for it yet ([`GivenUp::paced`]). Its
    /// gather puts only the
    /// pixels `again` says, where it says any — the sums it reads alone
    /// summed —, the rest as it lays them ([`Self::put_again`]).
    pub(crate) fn run_then(
        &self,
        engine: &Engine,
        (tiles, rect, hands): (&wgpu::Buffer, TileRect, [Hands; 2]),
        picture: [i32; 4],
        (lens, map): (&Lens, Option<BlurMap<&wgpu::Buffer>>),
        (again, given_up): (Option<PutOver<'_>>, GivenUp),
        then: impl FnOnce(&Engine, Option<Lent>) + Send + 'static,
    ) {
        let handed = (tiles, rect, hands);
        let laid = |pace| {
            let pace = given_up.paced(pace);
            self.gathering(engine, handed, picture, (lens, map), (room(engine), pace), (again, &given_up))
        };
        match Pace::of(engine).and_then(laid) {
            Some(gathering) => {
                let batches = gathering.batches();
                batched_then(engine, gathering, batches, given_up, then)
            }
            None => then(engine, None),
        }
    }

    /// Of `rect`, what a run of `lens` over `picture` puts again since a run
    /// of the same over the same — but for the tiles `changed` under it: the
    /// pixels its iris reaches from them, and across the paper where its
    /// edge wraps round, and the tiles they lie in ([`again`]), of those the
    /// picture lies on. None where that is every tile: so it is run whole.
    ///
    /// ↩️Those tiles whole, till 2026-12-31 (card a-stroke-under-a-lens-blur-
    /// lags-the-pen): at a radius of 10 sixteen of them for a stroke's four,
    /// 3.4 times the pixels the iris reached.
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
    pub(crate) fn put_again(rect: TileRect, picture: [i32; 4], lens: &Lens, changed: TileRect) -> Option<PutAgain> {
        let lain = rect.lain_on(picture);
        let far = reach_of(lens.radius);
        let mut tiles = again(lain, Since { changed, far });
        let [left, top, right, bottom] = changed.pixels();
        let far = far as i32 + ON_THE_EDGE;
        let mut pixels = [left - far, top - far, right + far, bottom + far];
        let whole = lain.pixels();
        if let Some(Paper { rect: paper, edge: Edge::Wrap }) = lens.paper.filter(|_| tiles.columns > 0 && tiles.rows > 0) {
            // A pixel past one side reads the other's: what changed within
            // its reach of a side, the iris reads past the other.
            if left - far < paper[0] || right + far > paper[2] {
                (tiles.x0, tiles.columns) = (lain.x0, lain.columns);
                (pixels[0], pixels[2]) = (whole[0], whole[2]);
            }
            if top - far < paper[1] || bottom + far > paper[3] {
                (tiles.y0, tiles.rows) = (lain.y0, lain.rows);
                (pixels[1], pixels[3]) = (whole[1], whole[3]);
            }
        }
        (tiles != lain).then(|| PutAgain { tiles, pixels: inside(pixels, tiles.pixels()) })
    }

    /// [`Self::run_in`]'s sums and gather laid, none submitted: its gather
    /// over the pixels `again` says alone, where it says any — and nothing
    /// more made of them once it is `given_up`.
    fn gathering(
        &self,
        engine: &Engine,
        (tiles, rect, hands): (&wgpu::Buffer, TileRect, [Hands; 2]),
        picture: [i32; 4],
        (lens, map): (&Lens, Option<BlurMap<&wgpu::Buffer>>),
        (room, pace): (u64, Pace),
        (again, given_up): (Option<PutOver<'_>>, &GivenUp),
    ) -> Option<Gathering> {
        let in_range = (0.0..=MOST_FRINGE).contains(&lens.fringe);
        let fringe = in_range.then(|| q(lens.fringe / MOST_FRINGE, 16, f64::MAX));
        let Some(fringe) = fringe.flatten() else {
            return fail(format!("a fringe of {} is past 0 to {MOST_FRINGE}", lens.fringe));
        };
        if !(0.0..=1.0).contains(&lens.softness) {
            return fail(format!("{lens:?} is softer than a lens is"));
        }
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
        let preserves = q(lens.light.preserves, 16, f64::MAX)? as u32;
        // The pixels its gather puts: the picture's — or those it puts again,
        // what it puts lying first as what is under it.
        let put_bytes = hands[1].bytes(rect);
        let put = again.map_or(picture, |again| inside(again.pixels, picture));
        if again.is_some_and(|again| !rect.holds(again.pixels)) || put[0] >= put[2] || put[1] >= put[3] {
            return fail(format!("{:?} put again put no pixel of {picture:?} in {rect:?}", again.map(|a| a.pixels)));
        }
        let under = again.and_then(|again| again.under);
        if under.is_some_and(|under| under.size() < put_bytes) {
            return fail(format!("what lies under a lens blur holds less than {rect:?}"));
        }
        checked(engine, tiles, (rect, hands, room), &[], [].into_iter())?;
        let colours = lens.parted();
        // The fringe is its own circle's: the one that softens it has none.
        let circles = lens.circles().into_iter().enumerate().map(|(at, radius)| {
            let laid = self.table.run(engine, (lens.iris, colours), radius, map.map(|map| map.focus))?;
            let fringe = if at == 0 { fringe as u32 } else { 0 };
            Some(Circle { laid, fringe })
        });
        let circles: Vec<Circle> = circles.collect::<Option<_>>()?;
        let reaches = circles.iter().map(Circle::reach).collect();
        let mut passed = Passed { across: [put[0], put[2]], paper, edge, reaches, by: Vec::new() };
        let colour_count = colours.len() as u32;
        let whole_puts = passed.puts([put[1], put[3]]);
        let ways = circles.iter().zip(whole_puts);
        passed.by = ways.map(|(circle, put)| self.goes_by(circle, put, (colour_count, map.is_some()), room)).collect();
        let Some(bands) = bands([put[1], put[3]], |band| passed.holds(band, room)) else {
            let row = passed.bound([put[1], put[1] + 1]);
            return fail(format!("a band of one row keeps {row} bytes, past a binding of {room}"));
        };
        let puts: Vec<_> = bands.iter().map(|&band| passed.puts(band)).collect();
        let spare = |bytes| given_up.unless_so(|| engine.spares.of(engine, bytes));
        // What a circle hands the next, each band's in turn.
        let lit = puts.iter().flat_map(|puts| puts.iter().rev().skip(1)).map(|&put| lit_bytes(put)).max();
        let lit = match lit {
            Some(bytes) => Some(spare(bytes)?),
            None => None,
        };
        let out = spare(put_bytes)?;
        let uniform = |words: &[u32]| words_buffer(engine, "lens held", words, wgpu::BufferUsages::UNIFORM);
        // The means of a last circle turned, till they are stored.
        let turned_last = passed.by.last() == Some(&By::Spectrum);
        let means = puts.iter().filter(|_| turned_last).map(|puts| lit_bytes(puts[puts.len() - 1])).max();
        let means = match means {
            Some(bytes) => Some(spare(bytes)?),
            None => None,
        };
        let mut runs = Vec::new();
        for puts in &puts {
            for (at, (circle, &put)) in circles.iter().zip(puts).enumerate() {
                let reads = if at == 0 { hands[0].held(rect) } else { lit_over(puts[at - 1]) };
                let last = at + 1 == puts.len();
                let writes = if last { hands[1].held(rect) } else { lit_over(put) };
                // Only the paper is drawn, whatever is handed on.
                let [l, t, r, b] = put;
                let on_paper = inside([l, t, r, b], paper);
                let drawn = if last { on_paper } else { put };
                let far = circle.reach();
                let sums = passed.sums(puts, at);
                let (paper, edge) = passed.sheet(puts, at);
                let reads_from = if at == 0 { tiles } else { lit.as_ref()?.buffer() };
                let puts_in = if last { out.buffer() } else { lit.as_ref()?.buffer() };
                if passed.by[at] == By::Spectrum {
                    let turning = Turning::of(put, far, colour_count)?;
                    let stored = last.then(|| uniform(&held_words(lit_over(put), writes, rect, [0; 2])));
                    let turns = turning.turns(pace, last.then_some(drawn));
                    runs.push(Run {
                        reads: reads_from.clone(),
                        puts: puts_in.clone(),
                        held: uniform(&held_words(reads, lit_over(put), rect, [0; 2])),
                        way: Way::Turned(Box::new(TurnedRun {
                            turning,
                            turns,
                            means: if last { means.as_ref()? } else { lit.as_ref()? }.buffer().clone(),
                            stored,
                            laid: circle.laid.clone(),
                            light,
                            paper,
                            edge,
                            fringe: circle.fringe,
                            preserves,
                        })),
                    });
                    continue;
                }
                // Where none of its columns is past the paper, none of its
                // rows is taken by how long the paper is: the sums hold the
                // columns it takes alone.
                let past = put[0] - far < paper[0] || put[2] + far > paper[2];
                let across = if past || edge == Edge::Nothing { edge } else { Edge::Repeat };
                let IrisLaid { table, reach, rows: table_rows, levels } = &circle.laid;
                let mut own = light.to_vec();
                own.extend(drawn.iter().chain(&paper).map(|&side| side as u32));
                own.extend([edge.word(), across.word(), circle.fringe, *reach, *table_rows, *levels]);
                own.extend([colour_count, map.map_or(0, |map| map.channel as u32), preserves]);
                own.extend([sums[0] as u32, (sums[2] - sums[0]) as u32, sums[1] as u32]);
                runs.push(Run {
                    reads: reads_from.clone(),
                    puts: puts_in.clone(),
                    held: uniform(&held_words(reads, writes, rect, [0; 2])),
                    way: Way::Gathered(GatheredRun {
                        laid: self.sums.lay(engine, (rect, reads), (sums, ([paper[1], paper[3]], edge)), light)?,
                        table: table.clone(),
                        own,
                        put,
                        most: pace.chunk(circle.share(colour_count), GROUP * GROUP),
                    }),
                });
            }
        }
        fits(engine, &[], runs.iter().filter_map(Run::gathered).map(GatheredRun::groups))?;
        let most = |k: usize| runs.iter().map(|run| run.bytes()[k]).max().unwrap_or(0);
        let planes = [spare(most(0))?, spare(most(1))?];
        let map_tiles = map.map_or(tiles, |map| map.tiles).clone();
        // A band's sums, then its gather out of them a chunk at a time —
        // the next's sums go in the same plane after its last.
        let mut pieces = Vec::new();
        for (at, run) in runs.iter().enumerate() {
            match &run.way {
                Way::Gathered(gathered) => {
                    pieces.push(Piece::Sums(at));
                    let gathered = chunks(gathered.groups().into(), gathered.most).into_iter();
                    pieces.extend(gathered.map(|(first, size)| Piece::Gather { run: at, first, size }));
                }
                Way::Turned(turned) => {
                    let together = spectrum::together(&turned.turns, pace).into_iter();
                    pieces.extend(together.map(|turns| Piece::Turns { run: at, turns }));
                }
            }
        }
        let share = runs.iter().map(|run| run.share(pace)).sum();
        Some(Gathering {
            sums: self.sums.clone(),
            gather: self.gather.clone(),
            spectrum: self.spectrum.clone(),
            share,
            runs,
            planes,
            out,
            _between: [lit, means],
            map_tiles,
            lies: Some((put_bytes, under.cloned())),
            pieces: pieces.into_iter(),
        })
    }
}

/// One of the circles a lens is gathered by, one after another
/// ([`Lens::circles`]): its iris's table, and the share of its core's light
/// it pushes out to its edge (Q.16).
struct Circle {
    laid: IrisLaid,
    fringe: u32,
}

impl Circle {
    fn reach(&self) -> i32 {
        self.laid.reach as i32
    }

    /// What a pixel of it gathered costs for so many `colours`
    /// ([`gather_share`]).
    fn share(&self, colours: u32) -> u32 {
        gather_share(self.laid.reach, self.fringe > 0, colours)
    }
}

/// What the circles of a lens put of a band, and read for it, one after
/// another: the columns it puts, the paper it keeps to, read past as `edge`
/// has it, how far each circle reaches, and the way each goes. Every
/// rectangle [left, top, right, bottom).
struct Passed {
    across: [i32; 2],
    paper: [i32; 4],
    edge: Edge,
    reaches: Vec<i32>,
    by: Vec<By>,
}

impl Passed {
    /// What each circle puts of the band of rows [first, end): the last the
    /// band itself, each before it all the one after it takes, past the
    /// paper too.
    fn puts(&self, [first, end]: [i32; 2]) -> Vec<[i32; 4]> {
        let mut puts = vec![[self.across[0], first, self.across[1], end]];
        for &far in self.reaches.iter().skip(1).rev() {
            let [left, top, right, bottom] = puts[puts.len() - 1];
            puts.push([left - far, top - far, right + far, bottom + far]);
        }
        puts.reverse();
        puts
    }

    /// What circle `at` reads, and what it reads past it: the paper as the
    /// lens has it, or the light handed it, which holds all it takes.
    fn sheet(&self, puts: &[[i32; 4]], at: usize) -> ([i32; 4], Edge) {
        match at {
            0 => (self.paper, self.edge),
            _ => (puts[at - 1], Edge::Nothing),
        }
    }

    /// The sums it reads for that, each row summed as the edge reads it
    /// (sums.wgsl), so the gather reads every one as it is.
    fn sums(&self, puts: &[[i32; 4]], at: usize) -> [i32; 4] {
        taken_by(puts[at], self.reaches[at], self.sheet(puts, at))
    }

    /// Whether `band` is cut no further, a binding taking `room` bytes: it
    /// binds no more, and is easily made — or as short as the rows it reads
    /// past itself twice over, where a shorter one sums those more often than
    /// its own.
    fn holds(&self, band: [i32; 2], room: u64) -> bool {
        let bytes = self.bound(band);
        let past = 2 * self.reaches.iter().max().copied().unwrap_or(0);
        bytes <= room && (bytes <= EASILY_MADE || band[1] - band[0] <= 2 * past)
    }

    /// The most bytes a band binds at once: a circle's sums — turned, its
    /// means —, or the light it hands the next.
    fn bound(&self, band: [i32; 2]) -> u64 {
        let puts = self.puts(band);
        let kept = self.by.iter().enumerate().map(|(at, by)| match by {
            By::Rows => sums_bytes(self.sums(&puts, at))[0],
            By::Spectrum => lit_bytes(puts[at]),
        });
        let lit = puts.iter().rev().skip(1).map(|&put| lit_bytes(put));
        kept.chain(lit).max().unwrap_or(0)
    }
}

/// The bytes of a lens's light over `put` between two of its circles.
fn lit_bytes([left, top, right, bottom]: [i32; 4]) -> u64 {
    (right - left) as u64 * (bottom - top) as u64 * LIT_BYTES
}

/// Where a pass finds a lens's light over `put`, or puts it.
fn lit_over([left, top, right, _]: [i32; 4]) -> Held {
    Held::Lit { x0: left, y0: top, width: (right - left) as u32 }
}

/// A band by one circle: what it reads and puts, where they are found
/// ([`held_words`]), and the way it goes.
struct Run {
    reads: wgpu::Buffer,
    puts: wgpu::Buffer,
    held: wgpu::Buffer,
    way: Way,
}

enum Way {
    Gathered(GatheredRun),
    Turned(Box<TurnedRun>),
}

/// A band's sums and gather by one circle: the sums' passes, its table, its
/// words but its chunk's, the pixels it puts, and the most workgroups of it
/// one submit holds.
struct GatheredRun {
    laid: Sums,
    table: wgpu::Buffer,
    own: Vec<u32>,
    put: [i32; 4],
    most: u64,
}

/// A band turned by one circle: its blocks and the dispatches of them, the
/// plane its means go in and where they are found as they are stored — none
/// where they are handed on —, and what its words say.
struct TurnedRun {
    turning: Turning,
    turns: Vec<Turn>,
    means: wgpu::Buffer,
    stored: Option<wgpu::Buffer>,
    laid: IrisLaid,
    light: [u32; 4],
    paper: [i32; 4],
    edge: Edge,
    fringe: u32,
    preserves: u32,
}

impl Run {
    fn gathered(&self) -> Option<&GatheredRun> {
        match &self.way {
            Way::Gathered(gathered) => Some(gathered),
            Way::Turned(_) => None,
        }
    }

    /// The bytes of the two planes it works in: its sums and their totals',
    /// or its points and its iris's.
    fn bytes(&self) -> [u64; 2] {
        match &self.way {
            Way::Gathered(gathered) => gathered.laid.bytes,
            Way::Turned(turned) => turned.turning.bytes(),
        }
    }

    /// How many chunks' budgets it is reckoned to take, at `pace`.
    fn share(&self, pace: Pace) -> f64 {
        match &self.way {
            Way::Gathered(gathered) => {
                let (across, down) = gathered.groups();
                (u64::from(across) * u64::from(down)) as f64 / gathered.most as f64
            }
            Way::Turned(turned) => turned.turning.charges() as f64 * pace.pixel() / CHUNK_BUDGET.as_secs_f64(),
        }
    }
}

impl GatheredRun {
    /// Its gather's workgroups.
    fn groups(&self) -> (u32, u32) {
        let [left, top, right, bottom] = self.put;
        (((right - left) as u32).div_ceil(GROUP), ((bottom - top) as u32).div_ceil(GROUP))
    }
}

/// A camera lens blur's sums and gather, or its blocks turned, as they go to
/// the device ([`LensBlur::gathering`]), each a submit of its own: each
/// band's, by one circle after another; how many chunks' budgets they are
/// reckoned to take; the planes they work in, and what one circle hands the
/// next and the means of the last, held till the last has gone; the bytes the
/// first lays of what the lens puts — zeroed, or copied from what lies under
/// it ([`PutOver`]) —, and the submits still to go.
struct Gathering {
    sums: LensSums,
    gather: wgpu::ComputePipeline,
    spectrum: Spectrum,
    share: f64,
    runs: Vec<Run>,
    planes: [Lent; 2],
    out: Lent,
    _between: [Option<Lent>; 2],
    map_tiles: wgpu::Buffer,
    lies: Option<(u64, Option<wgpu::Buffer>)>,
    pieces: std::vec::IntoIter<Piece>,
}

/// What of a lens blur's goes at a time ([`Gathering`]): a run's sums, a
/// chunk of its gather — its first workgroup across and down, and how many —,
/// or as many of its turns as a chunk's budget holds.
enum Piece {
    Sums(usize),
    Gather { run: usize, first: [u32; 2], size: [u32; 2] },
    Turns { run: usize, turns: std::ops::Range<usize> },
}

impl Gathering {
    /// How its submits go to the device: every one at once where its
    /// gathers together are reckoned to be back within half a chunk's
    /// budget, else its first sums alone, and twice as many each time.
    ///
    /// 🔬A stroke's write under a lens waits for nothing else (card a-stroke-
    /// under-a-lens-blur-lags-the-pen, the Surface, 2026-12-31: at a radius
    /// of 10, 15.1 ms from its first round to its second, 0.2 to record
    /// one), and it waited twice: for its sums, then for its gather.
    fn batches(&self) -> Batches {
        if self.share * 2.0 > 1.0 {
            return Batches::default();
        }
        Batches::beginning_with(self.pieces.len())
    }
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
        let lies = self.lies.take();
        let lies = lies.as_ref().map(|(bytes, under)| Laid {
            buffer: self.out.buffer(),
            bytes: *bytes,
            under: under.as_ref(),
        });
        let (Piece::Sums(run) | Piece::Gather { run, .. } | Piece::Turns { run, .. }) = piece;
        let Run { reads, puts, held, way } = &self.runs[run];
        match (piece, way) {
            (Piece::Turns { turns, .. }, Way::Turned(run)) => {
                let turned = Turned {
                    reads,
                    held,
                    means: &run.means,
                    stored: run.stored.as_ref().map(|held| (held, puts)),
                    laid: &run.laid,
                    light: run.light,
                    paper: run.paper,
                    edge: run.edge,
                    fringe: run.fringe,
                    preserves: run.preserves,
                    planes,
                };
                run.turning.submit(engine, &self.spectrum, &turned, &run.turns[turns], lies.as_slice());
            }
            (Piece::Sums(_), Way::Gathered(run)) => {
                encode_laid(engine, lies.as_slice(), &self.sums.passes(reads, &run.laid, planes));
            }
            (Piece::Gather { first: [column, row], size: [wide, high], .. }, Way::Gathered(run)) => {
                let GatheredRun { table, own, put: [left, top, ..], .. } = run;
                let first = [left + (column * GROUP) as i32, top + (row * GROUP) as i32];
                let mut own = own.clone();
                own.extend(first.map(|word| word as u32));
                debug_assert_eq!(own.len(), GATHER_WORDS);
                let own = words_buffer(engine, "lens gather", &own, wgpu::BufferUsages::UNIFORM);
                let bound = [
                    (0, held),
                    (1, reads),
                    (2, puts),
                    (3, &own),
                    (4, planes[0]),
                    (5, table),
                    (6, &self.map_tiles),
                ];
                let gather = Encoded {
                    pipeline: &self.gather,
                    bound: whole(&bound),
                    groups: (wide, high, 1),
                };
                encode(engine, &[gather]);
            }
            (Piece::Turns { .. }, Way::Gathered(_)) | (Piece::Sums(_) | Piece::Gather { .. }, Way::Turned(_)) => {
                unreachable!("a run goes one way")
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
