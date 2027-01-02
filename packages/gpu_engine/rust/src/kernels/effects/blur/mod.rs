//! The blurs an effect runs, each a spatial pass of its own that the
//! executor runs before a plan lays its result as a row: it reads tiles a
//! composite put and puts blurred tiles in their place
//! (gpu-canonical-store ② (a)).
//! - `ways` — what a blur laid a way at a time goes by, whatever it sums:
//!   where each pass reads and puts. fx Gaussian Blur is one (`gaussian`,
//!   the Gaussian itself a way a pass), fx Fast Box Blur (`boxed`) and fx
//!   Minimax (`extreme`).
//! - `boxes` — the box law, and the blur brush's boxes, which its dab runs
//!   (kernels/dab/blur.rs).
//! - `mosaic` — fx Mosaic: the paper in blocks of one colour each.
//! - `median` — fx Median: the middle of the square about each pixel, found
//!   by counts, a block of tiles at a time.
//! - `line` — a blur along a way: fx Directional Blur and Radial Blur.
//! - `lens` — fx Camera Lens Blur: its row sums, its light, and the mean
//!   of each pixel's iris over them.
//! - `iris` — the lens blur's iris, the table its gather reads rows by.
//! - `colour` — no blur: a chain's colour matrix where a blur hands it a
//!   plane or it hands one to a blur, and its colour changes wherever they
//!   stand, kept here as it reads and stores a pixel as they do (I-226 ①).
//! - `mix` — no blur: what an op of a chain put laid against what it was
//!   handed, or what the chain was — AE's Effect Opacity, an adjustment's
//!   mix (I-226 ②) —, kept here as `colour` is.
//! - `lays` — no blur: what an effect makes of its picture and that
//!   blurred, a law a file: fx Glow's light laid with the picture it comes
//!   of, or the picture laid under a matte.
//! - `told` — what another row's picture tells of each pixel, a law a file:
//!   no blur in fx Displacement Map, Set Matte, Gradient Wipe and Texturize,
//!   and one in Compound Blur (`compound`).
//!
//! They read and store a pixel alike, and keep it premultiplied on the
//! 16-bit scale in planes between their passes (`held.wgsl`) — one way in
//! and one way out, so two blurs of one picture cannot store it apart.

pub(crate) mod boxed;
pub(crate) mod boxes;
pub(crate) mod colour;
mod compound;

pub(crate) mod extreme;
pub(crate) mod gaussian;
pub(crate) mod iris;
pub(crate) mod lays;
pub(crate) mod disc;
pub(crate) mod lens;
pub(crate) mod line;
pub(crate) mod median;
pub(crate) mod mix;
pub(crate) mod mosaic;
#[cfg(test)]
mod pictures;
pub(crate) mod placed;
pub(crate) mod rough;
pub(crate) mod stirred;
#[cfg(test)]
mod submits_tests;
pub(crate) mod told;
pub(crate) mod warped;
pub(crate) mod ways;

use std::time::Duration;

use crate::device::{Engine, behind};
use crate::fail;
use crate::kernels::blend::BLEND_WGSL;
use crate::kernels::composite::{Lent, TILE, TILE_TEXELS};
use crate::kernels::plugin::Pace;
use crate::kernels::shared::{
    Encoded, ISQRT_WGSL, Laid, TILE_WGSL, chunks, encode_laid, fits, flat, pipeline,
    pipeline_unzeroed, plane, whole, words_buffer,
};

/// The workgroup's side in both passes' shaders.
const GROUP: u32 = 8;

/// A rectangle of the canvas's tiles, its top-left tile at column `x0`, row
/// `y0` — what a blur reads and puts: one straight RGBA8 tile after
/// another, row after row of them.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) struct TileRect {
    pub(crate) x0: i32,
    pub(crate) y0: i32,
    pub(crate) columns: u32,
    pub(crate) rows: u32,
}

impl TileRect {
    /// Its pixels, [left, top, right, bottom).
    pub(crate) fn pixels(&self) -> [i32; 4] {
        let side = TILE as i32;
        [
            self.x0 * side,
            self.y0 * side,
            (self.x0 + self.columns as i32) * side,
            (self.y0 + self.rows as i32) * side,
        ]
    }

    pub(crate) fn tiles(&self) -> u64 {
        u64::from(self.columns) * u64::from(self.rows)
    }

    /// The place among its tiles, row by row, of the tile at (`column`,
    /// `row`) of the grid — none, the last error, off it: where a picture
    /// laid over these tiles is landed from, tile by tile (the letters'
    /// plate, a plug-in's picture).
    pub(crate) fn index_of(&self, column: i32, row: i32) -> Option<usize> {
        let TileRect { x0, y0, columns, rows } = *self;
        let (across, down) = (column - x0, row - y0);
        if !(0..columns as i32).contains(&across) || !(0..rows as i32).contains(&down) {
            return crate::fail(format!("tile ({column}, {row}) is off the {columns} × {rows} tiles at ({x0}, {y0})"));
        }
        Some(down as usize * columns as usize + across as usize)
    }

    /// Whether `inside`, [left, top, right, bottom), holds a pixel and lies
    /// within these tiles.
    fn holds(&self, inside: [i32; 4]) -> bool {
        let [left, top, right, bottom] = inside;
        let grid = self.pixels();
        left < right
            && top < bottom
            && left >= grid[0]
            && top >= grid[1]
            && right <= grid[2]
            && bottom <= grid[3]
    }

    /// Its tiles that `pixels` — [left, top, right, bottom) — lie on.
    pub(crate) fn lain_on(&self, [left, top, right, bottom]: [i32; 4]) -> TileRect {
        let side = TILE as i32;
        let [x0, y0] = [left, top].map(|first| first.div_euclid(side));
        let [x1, y1] = [right, bottom].map(|end| (end + side - 1).div_euclid(side));
        let (x0, y0) = (x0.max(self.x0), y0.max(self.y0));
        let x1 = x1.min(self.x0 + self.columns as i32);
        let y1 = y1.min(self.y0 + self.rows as i32);
        TileRect { x0, y0, columns: (x1 - x0).max(0) as u32, rows: (y1 - y0).max(0) as u32 }
    }

    /// Whether each of its tiles is one of `outer`'s.
    pub(crate) fn lies_in(&self, outer: TileRect) -> bool {
        let ([left, top, right, bottom], grid) = (self.pixels(), outer.pixels());
        left >= grid[0] && top >= grid[1] && right <= grid[2] && bottom <= grid[3]
    }
}

/// Of a run's rectangle, the `tiles` it puts again, what it puts lying
/// first as `under` holds it — what a run before put over the same
/// rectangle, laid out as this one puts — or as nothing where none is.
#[derive(Clone, Copy)]
pub(crate) struct Again<'a> {
    pub(crate) tiles: TileRect,
    pub(crate) under: Option<&'a wgpu::Buffer>,
}

/// What a chain's op hands the next (`kernels::chain`): the tiles,
/// straight RGBA8 over its rectangle — or, from one blur to the next, the
/// rectangle's pixels as a blur keeps them between its own passes, two
/// words a pixel premultiplied on the 16-bit scale (held.wgsl), so no byte
/// is rounded between the two.
///
/// 🗣️I-226-Q1 (유저 2026-12-16): 「공통 바닥부터」 — fx 사이 16bit 이상
/// first, 「기반부터 튼튼하게」.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum Hands {
    Tiles,
    Plane,
}

impl Hands {
    /// Where a pass finds what is handed over `rect`.
    fn held(self, rect: TileRect) -> Held {
        match self {
            Hands::Tiles => Held::Tiles,
            Hands::Plane => {
                let [left, top, right, _] = rect.pixels();
                Held::Handed {
                    x0: left,
                    y0: top,
                    width: (right - left) as u32,
                }
            }
        }
    }

    /// The bytes it hands over `rect`.
    pub(crate) fn bytes(self, rect: TileRect) -> u64 {
        let per_pixel = match self {
            Hands::Tiles => 4,
            Hands::Plane => 8,
        };
        rect.tiles() * TILE_TEXELS * per_pixel
    }
}

/// Where a pass keeps its pixels: the tiles, or a plane of two words a
/// pixel whose top-left pixel is `x0`, `y0` — one of the blur's own two
/// between its passes, or the one a chain hands in or out ([`Hands`]),
/// bound where the tiles would be.
#[derive(Clone, Copy)]
enum Held {
    Tiles,
    Plane { x0: i32, y0: i32, width: u32 },
    Handed { x0: i32, y0: i32, width: u32 },
    /// A lens's light between its two circles (lit.wgsl), four words a
    /// pixel.
    Lit { x0: i32, y0: i32, width: u32 },
}

impl Held {
    fn words(self) -> [u32; 4] {
        match self {
            Held::Tiles => [1, 0, 0, 0],
            Held::Plane { x0, y0, width } | Held::Handed { x0, y0, width } => {
                [0, x0 as u32, y0 as u32, width]
            }
            Held::Lit { x0, y0, width } => [2, x0 as u32, y0 as u32, width],
        }
    }
}

/// One dispatch: where it reads and puts, the words of its own pass
/// (binding 3), its workgroups, and what one spends at most ([`Spends`]).
struct Dispatch {
    from: Held,
    to: Held,
    words: Vec<u32>,
    groups: (u32, u32),
    spends: Spends,
}

/// What a workgroup of a pass spends at most: how many invocations it is,
/// and what each does, in the charges a device's [`Pace`] is measured in —
/// what a submit of the pass is sized by ([`submits`]).
///
/// 🚨EACH KIND OF PASS BY ITS OWN NUMBERS, no less than it took either
/// device measured (`what_a_pixel_of_a_pass_charges`): the Surface Pro 11,
/// and the Galaxy Tab S9 Ultra, which took a fifth to four fifths as many
/// (검증/메인PC 2026-12-25). ↩️One pair held them all, a line's: a Gaussian
/// was taken to cost the Tab eight times what it does, and went in as many
/// more submits.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) struct Spends {
    threads: u32,
    charges: u64,
}

impl Spends {
    /// A workgroup of [`GROUP`] a side, each invocation putting a pixel by
    /// the `reads` it reads, as dear as the dearest kind met.
    ///
    /// 🔬The Surface, 2026-12-25: a line of 8 taps, four pixels each, 3,965
    /// a pixel and of 32 taps 8,441; a matrix 1,232, a Wave Warp 3,744.
    fn square(reads: u32) -> Self {
        Self { threads: GROUP * GROUP, charges: 4500 + 40 * u64::from(reads) }
    }

    /// The most workgroups one submit held to `budget` holds at `pace`.
    fn a_submit(self, budget: Duration, pace: Pace) -> u64 {
        pace.within(budget, u32::try_from(self.charges).unwrap_or(u32::MAX), self.threads)
    }
}

/// The longest one submit of a chain's passes keeps the device: a fourth of
/// what Windows resets one at that answers nothing.
///
/// 🚨★★NOT A PLUG-IN'S ([`crate::kernels::plugin::CHUNK_BUDGET`], a fifth of
/// it): A SHORT PASS CUT IN PARTS GOES SLOWER THAN WHOLE (card
/// a-blur-takes-twice-as-long-on-the-galaxy-since-chains-go-in-parts,
/// 2026-12-25). 🔬The Galaxy Tab S9 Ultra leaves its GPU's clock at 220 to
/// 401 MHz under submits of some ten milliseconds, however close they come,
/// and raises it to 719 at once under one: a Gaussian over 2340 × 1654 in
/// four to ten submits took 63–109, 95–114 and 151–161 ms at 30, 100 and
/// 500, and whole 34, 42 and 97. What a plug-in may spend has no end known;
/// what a pass does is measured ([`Spends`]), so one submit may hold more
/// of it.
pub(crate) const SUBMIT_BUDGET: Duration = Duration::from_millis(500);

/// The pixels a pass that lays one law on each reads, at most: one laid by
/// words, tables or the pixels round it.
const LAW_READS: u32 = 16;

/// A part of a dispatch one submit runs: which, its first workgroup across
/// and down, and how many.
type Piece = (usize, [u32; 2], [u32; 2]);

/// `dispatches` cut into submits, one after another: each as many of their
/// workgroups as the device finishes within `budget` at `pace`
/// ([`Spends::a_submit`]) — a dispatch of more goes in several, and as many
/// as one holds go in one.
///
/// 🚨ONE LAW FOR WHAT ONE SUBMIT HOLDS (`shared::chunks` has it, and whose
/// word it is): the plug-ins', a lens blur's gather's, a walk's, and every
/// pass of a chain's (캔버스 베이스 2026-12-25). ↩️A pass went in one
/// dispatch till then, however many pixels it read: a page of the engine's
/// holds 32,767 tiles, and 🔬a Wave Warp takes the Surface some 50 µs a
/// tile — a second and a half in one, where Windows resets a device that
/// answers nothing for two. A device whose pace is not measured is taken
/// to be the slowest met ([`Pace::UNTOLD`]).
fn submits(dispatches: &[((u32, u32), Spends)], budget: Duration, pace: Pace) -> Vec<(f64, Vec<Piece>)> {
    let mut submits: Vec<(f64, Vec<Piece>)> = Vec::new();
    for (at, &((across, down), spends)) in dispatches.iter().enumerate() {
        let most = spends.a_submit(budget, pace);
        for (first, size) in chunks([across, down], most) {
            let share = f64::from(size[0]) * f64::from(size[1]) / most as f64;
            match submits.last_mut().filter(|(taken, _)| taken + share <= 1.0) {
                Some((taken, pieces)) => {
                    *taken += share;
                    pieces.push((at, first, size));
                }
                None => submits.push((share, vec![(at, first, size)])),
            }
        }
    }
    submits
}

/// One pass over a rectangle's tiles: its kernel, where it reads and puts,
/// its own words (binding 3), what it binds beside them, its workgroups and
/// what one spends at most.
struct Pass<'a> {
    pipeline: &'a wgpu::ComputePipeline,
    from: Held,
    to: Held,
    words: wgpu::Buffer,
    bound: Vec<(u32, &'a wgpu::Buffer)>,
    groups: (u32, u32),
    spends: Spends,
}

/// Runs `passes` over `rect` in turn, `laid` before the first of them, in as
/// many submits as the device's pace has them ([`submits`]) — a
/// [`behind::PIECE`] each where no hand waits for them, one more handed than
/// the GPU is through with ([`Engine::piece_went`]).
fn submit(engine: &Engine, rect: TileRect, passes: &[Pass<'_>], laid: &[Laid<'_>]) {
    let costs: Vec<_> = passes.iter().map(|pass| (pass.groups, pass.spends)).collect();
    let budget = if behind::goes_behind() { behind::PIECE } else { SUBMIT_BUDGET };
    let pace = Pace::known(engine).unwrap_or(Pace::UNTOLD);
    for (nth, (share, pieces)) in submits(&costs, budget, pace).iter().enumerate() {
        let held: Vec<wgpu::Buffer> = pieces
            .iter()
            .map(|&(at, first, _)| uniform(engine, &held_words(passes[at].from, passes[at].to, rect, first)))
            .collect();
        let encoded = pieces.iter().zip(&held).map(|(&(at, _, size), held)| {
            let Pass { pipeline, words, bound, .. } = &passes[at];
            let mut all = vec![(0, held), (3, words)];
            all.extend(bound);
            Encoded { pipeline, bound: whole(&all), groups: flat(size.into()) }
        });
        encode_laid(engine, if nth == 0 { laid } else { &[] }, &encoded.collect::<Vec<_>>());
        engine.piece_went(*share);
    }
}

/// A pass's `words`, bound as its uniform.
fn uniform(engine: &Engine, words: &[u32]) -> wgpu::Buffer {
    words_buffer(engine, "blur pass", words, wgpu::BufferUsages::UNIFORM)
}

/// A blur's pipeline: held.wgsl and what it needs, then `own`, whose entry
/// point is `entry` — after `more`, what `own` alone needs.
fn compile(engine: &Engine, more: &[&str], own: &str, entry: &str) -> wgpu::ComputePipeline {
    pipeline(engine, &sources(more, own), entry)
}

/// [`compile`], its workgroup memory not zeroed first — for a pass that
/// writes what it reads of it (shared's `pipeline_unzeroed`).
fn compile_unzeroed(
    engine: &Engine,
    more: &[&str],
    own: &str,
    entry: &str,
) -> wgpu::ComputePipeline {
    pipeline_unzeroed(engine, &sources(more, own), entry, &[])
}

/// What a blur reads past its paper — Resolve's Border Type, the app's
/// menu of four (🗣️I-226-Q4 A, 유저 2026-12-16), written once for every blur
/// in edge.wgsl.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum Edge {
    /// Nothing (Black — the walk's decal).
    Nothing,
    /// The nearest pixel inside (Replicate — AE's Repeat Edge Pixels, the
    /// walk's clamp).
    Repeat,
    /// The pixels inside mirrored about the edge, the edge pixel the first
    /// again (Reflect, fedcba|abcdef).
    Reflect,
    /// The paper's other side (Wrap Around).
    Wrap,
}

impl Edge {
    /// The app's menu, in its order: Black, Replicate, Reflect, Wrap Around
    /// — the ABI's word for each, none past them.
    pub(crate) fn of_menu(word: u32) -> Option<Self> {
        [Self::Nothing, Self::Repeat, Self::Reflect, Self::Wrap].get(word as usize).copied()
    }

    /// edge.wgsl's word for it.
    pub(crate) fn word(self) -> u32 {
        match self {
            Self::Nothing => 1,
            Self::Repeat => 2,
            Self::Reflect => 3,
            Self::Wrap => 4,
        }
    }

    /// The run of the paper's lines, [first, end), that reads over the
    /// lines `span`, [from, to), take as edge.wgsl's `edge_at` has them —
    /// one run, first to last: held to the paper where nothing is read
    /// past it; past it its nearest line where it repeats; where it mirrors
    /// or wraps, the lines they land on, or the whole paper once that run
    /// would break in two.
    pub(crate) fn hull(self, [from, to]: [i32; 2], [first, end]: [i32; 2]) -> [i32; 2] {
        let n = end - first;
        match self {
            Self::Nothing => {
                let from = from.clamp(first, end);
                [from, to.clamp(from, end)]
            }
            Self::Repeat => [from.clamp(first, end - 1), (to - 1).clamp(first, end - 1) + 1],
            Self::Reflect | Self::Wrap => {
                let period = if self == Self::Wrap { n } else { 2 * n };
                // Where edge_at takes a read at `p` (edge.wgsl's own sum —
                // a wrap's never mirrors), and the paper's length the
                // line lies in, counted from its first.
                let at = |p: i32| {
                    let q = (p - first).rem_euclid(period);
                    first + if q >= n { period - 1 - q } else { q }
                };
                let piece = |p: i32| (p - first).div_euclid(n);
                let (a, b) = (at(from), at(to - 1));
                let (low, high) = (a.min(b), a.max(b));
                match (self, piece(to - 1) - piece(from)) {
                    (_, 0) => [low, high + 1],
                    // Over one fold: the paper's last line where it turns
                    // back from going on, its first where it turns again.
                    (Self::Reflect, 1) => {
                        let fold = if piece(from).rem_euclid(2) == 0 { end - 1 } else { first };
                        [low.min(fold), high.max(fold) + 1]
                    }
                    _ => [first, end],
                }
            }
        }
    }

    /// The run of the paper's lines, [first, end), a cut of the paper holds
    /// for reads over the lines `span`, [from, to), to take there what they
    /// take on all of it: those they take ([`Edge::hull`]) — the edge among
    /// them where one past it repeats it — but all of them where one past it
    /// mirrors or wraps, taken by how long the paper is.
    pub(crate) fn kept(self, span: [i32; 2], paper: [i32; 2]) -> [i32; 2] {
        let past = span[0] < paper[0] || span[1] > paper[1];
        match self {
            Self::Reflect | Self::Wrap if past => paper,
            _ => self.hull(span, paper),
        }
    }
}

/// The paper a blur keeps to — [left, top, right, bottom), nothing put past
/// it — and what it reads past it: one of the menu's edges but Black, a
/// blur that reads nothing past its picture keeping to none.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) struct Paper {
    pub(crate) rect: [i32; 4],
    pub(crate) edge: Edge,
}

/// A blur's sources: held.wgsl, edge.wgsl and what they need, `more`, then
/// `own`.
fn sources<'a>(more: &[&'a str], own: &'a str) -> Vec<&'a str> {
    [ISQRT_WGSL, BLEND_WGSL, TILE_WGSL]
        .iter()
        .chain(more)
        .chain(&[include_str!("held.wgsl"), include_str!("edge.wgsl"), own])
        .copied()
        .collect()
}

/// Whether a blur can lay its passes at all: `tiles` hold `rect`, a
/// binding of `room` bytes holds them — the tiles a blur puts are as many
/// —, a binding holds each of `planes` (bytes), and a dispatch reaches each
/// of `groups`.
///
/// ⚠️THE TILES ARE ASKED TOO since a picture goes in bands ([`bands`]): a
/// band's planes are what it holds of the picture, but the tiles in and
/// out are bound whole — before, the planes were the larger and refused
/// first.
fn checked(
    engine: &Engine,
    tiles: &wgpu::Buffer,
    (rect, [from, to], room): (TileRect, [Hands; 2], u64),
    planes: &[u64],
    groups: impl Iterator<Item = (u32, u32)>,
) -> Option<()> {
    let bytes = from.bytes(rect);
    if rect.tiles() == 0 || tiles.size() < bytes {
        return fail(format!(
            "{rect:?} is {} tiles; the buffer holds {} bytes",
            rect.tiles(),
            tiles.size()
        ));
    }
    if tiles.size() > room {
        return fail(format!("tiles of {} bytes exceed a binding of {room}", tiles.size()));
    }
    if to.bytes(rect) > room {
        let put = to.bytes(rect);
        return fail(format!("what it puts, {put} bytes, exceeds a binding of {room}"));
    }
    fits(engine, planes, groups)
}

/// The rows `rows`, [top, bottom), cut into as few bands as `fits` lets a
/// blur's planes hold, [top, bottom) each, one after another: the whole,
/// or halves, quarters and on, each cut inside the one before it — none
/// where a band of one row does not fit.
///
/// 🚨★★WHY A PICTURE GOES IN BANDS (connection-round-checklist ④ —
/// 캔버스 베이스's, 관제 11-07 04:36): a plane is bound whole, and a
/// picture whose plane passed a binding was refused — a camera lens blur's
/// sums, 32 bytes a pixel, past 2048² on a binding of 128 MiB. A band's
/// planes hold the rows it puts and those its passes read past them, so
/// the bands put what the whole would, byte for byte.
///
/// ⛔Not [`crate::kernels::shared::tiles_a_pass`]'s count: what a band holds
/// is not so many bytes a row — the Gaussian's plane runs its reach past
/// the band, and a blur along a way reads where its taps land — so each
/// blur says whether a band fits, and the cut halves until every band
/// does.
fn bands(rows: [i32; 2], fits: impl Fn([i32; 2]) -> bool) -> Option<Vec<[i32; 2]>> {
    let [top, bottom] = rows;
    let height = i64::from(bottom - top);
    let mut count = 1i64;
    loop {
        let at = |i: i64| top + (i * height / count) as i32;
        let cut: Vec<[i32; 2]> = (0..count).map(|i| [at(i), at(i + 1)]).collect();
        if cut.iter().all(|&band| fits(band)) {
            return Some(cut);
        }
        if count >= height {
            return None;
        }
        count = (count * 2).min(height);
    }
}

/// held.wgsl's `Held` for a pass reading `from` and putting `to` over
/// `rect`'s tiles, a submit of its workgroups from the `first` on.
fn held_words(from: Held, to: Held, rect: TileRect, first: [u32; 2]) -> Vec<u32> {
    let grid = rect.pixels();
    let mut words = Vec::with_capacity(16);
    words.extend(from.words());
    words.extend(to.words());
    words.extend([grid[0] as u32, grid[1] as u32, rect.columns, rect.rows]);
    words.extend([first[0], first[1], 0, 0]);
    words
}

/// Which of the two planes each of `dispatches` reads and puts — none
/// where it reads or puts the tiles: a read the plane the last put went
/// to, a put the other.
///
/// 🚨NOT BY ITS PLACE AMONG THE DISPATCHES (board a-gaussian-blur-in-bands-
/// lays-other-bytes-each-time-on-the-galaxy, 브러시/렌더링 12-15): bands of
/// two passes each put every band's plane in the first, the next band's
/// rows putting it right after the band before's columns read it — and on
/// the Galaxy Tab's Adreno the rows near the bands' edges came out other
/// bytes each time, though wgpu set a barrier between the two. A compute
/// pass a dispatch, or the next band's rows put in the other plane, laid
/// the same bytes each time and the whole's.
fn plane_turns(dispatches: &[Dispatch]) -> Vec<[Option<usize>; 2]> {
    let mut last = 1;
    dispatches
        .iter()
        .map(|dispatch| {
            let read = matches!(dispatch.from, Held::Plane { .. }).then_some(last);
            let put = matches!(dispatch.to, Held::Plane { .. }).then(|| {
                last ^= 1;
                last
            });
            [read, put]
        })
        .collect()
}

/// Runs `dispatches` of `pipeline` over `tiles` — what is handed in over
/// `rect` (`hands[0]`) — with planes of `plane` bytes between them, on
/// bindings of `room` bytes, and `more` bound from the fifth on; returns
/// what the last one put, as `hands[1]` says: where it put none, nothing
/// — or what `under` holds there, where given ([`Again`]).
/// Submits the work, as many times as the device's pace has it
/// ([`submits`]); the caller waits. The dispatches may be a picture's
/// bands one after another ([`bands`]), each reading what is handed in
/// first and putting what it hands out last: the planes go to each in
/// turn.
///
/// The planes and what it puts are the engine's spares
/// (`composite/spares.rs`): the planes come back as this returns, what it
/// puts as its holder lets go.
fn run(
    engine: &Engine,
    pipeline: &wgpu::ComputePipeline,
    (tiles, rect, hands): (&wgpu::Buffer, TileRect, [Hands; 2]),
    (plane_bytes, room): (u64, u64),
    dispatches: &[Dispatch],
    (more, under): (&[&wgpu::Buffer], Option<&wgpu::Buffer>),
) -> Option<Lent> {
    let groups = dispatches.iter().map(|d| d.groups);
    checked(engine, tiles, (rect, hands, room), &[plane_bytes], groups)?;
    // The planes its passes put in, as they take turns: none for a pass
    // alone, so its blur goes whole in one dispatch; one where a single
    // pass puts one — a Gaussian's rows, its columns reading them —, and
    // two where more do. ↩️Two wherever there were passes, the second
    // unread by a Gaussian of no bands — a plane's bytes held for nothing,
    // as many as one a blur hands on (I-226 ①, 캔버스 베이스 2026-12-16).
    let turns = plane_turns(dispatches);
    let held = turns.iter().flatten().flatten().max().map_or(0, |&last| last + 1);
    let planes: Vec<Lent> = (0..held).map(|_| engine.spares.of(engine, plane_bytes)).collect();
    // Nothing outside the pixels a blur puts — or what lies under it there:
    // laid with the passes.
    let put_bytes = hands[1].bytes(rect);
    let out = engine.spares.of(engine, put_bytes);
    let passes = dispatches.iter().zip(&turns).map(|(dispatch, [read, put])| {
        let source = read.map_or(tiles, |plane| planes[plane].buffer());
        let target = put.map_or(out.buffer(), |plane| planes[plane].buffer());
        let mut bound = vec![(1, source), (2, target)];
        bound.extend((4..).zip(more.iter().copied()));
        let Dispatch { from, to, groups, spends, .. } = *dispatch;
        Pass { pipeline, from, to, words: uniform(engine, &dispatch.words), bound, groups, spends }
    });
    let passes: Vec<_> = passes.collect();
    submit(engine, rect, &passes, &[Laid { buffer: out.buffer(), bytes: put_bytes, under }]);
    Some(out)
}
