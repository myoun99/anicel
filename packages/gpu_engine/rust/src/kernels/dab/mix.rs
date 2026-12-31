//! A mixing brush's colours on the GPU (밑바탕 혼색 — the law beside
//! `BrushGroundColorMixer`; board
//! `the-mixing-brush-reads-a-whole-tile-back-for-its-ground`, 11-17):
//! `mix.wgsl` reads the canvas under each step's dab as it stands there
//! and moves what the brush carries, in the stroke's order, and puts what
//! each step lays in the pile's records before the pile reads them.
//!
//! ↩️Till 11-17 the app read the ground itself, an 8×8 grid of the cel's
//! pixels a dab: a tile the engine had made was read back whole the first
//! time a dab met it — a wait for all the GPU had been handed, the stroke's
//! own dabs among it, mid-stroke —, and kept on the CPU besides. The ground
//! is the GPU's, so reading it is the GPU's (🗣️유저: 「cpu로하는거 최대한
//! 전부 gpu로 · 진짜 cpu가 빠를수밖에 없는거만 cpu로」).
//!
//! The canvas is read at POINTS, pixels of its own a power of two apart by
//! the dab's size ([`Reads`]): the cel's under them, and the stroke's planes
//! as the pile before left them, are gathered off their pages
//! (`mix_gather.wgsl`), and the walk lays this pile's dabs on them as it
//! goes. ↩️Till 2027-01-01 a step read the cel as the stroke began, copied
//! whole a tile (card a-mixing-brush-mixes-as-clip-studio-does: Clip Studio
//! lifts what the stroke itself has laid as well).
//!
//! A stroke's book — what the brush carries and the colour each step laid —
//! is kept on the GPU from pile to pile and read once, at pen-up
//! ([`Book::read`]), where the app bakes the colours into the dabs it keeps.

#[cfg(test)]
#[path = "mix_tests.rs"]
mod tests;

use std::collections::HashMap;

use super::{Dab, TILE, paper_at};
use crate::device::Engine;
use crate::fail;
use crate::kernels::blend::BLEND_WGSL;
use crate::kernels::composite::TileAt;
use crate::kernels::shared::{
    Encoded, ISQRT_WGSL, Own, Pages, TILE_WGSL, WIDE_WGSL, encode, le_words, passes_on_the_plan,
    pipeline, plane, range, runs, whole, words_buffer,
};

/// The most points a step reads across its dab: 16 to 17 a row, two hundred
/// or so in its circle.
const ACROSS: f64 = 16.0;
/// The most steps a pass of the walk takes: a stroke laid again whole is
/// one pile of thousands, and a pass is not to hold the device.
const STEPS_A_PASS: usize = 64;
/// mix.wgsl's MIX_NONE.
const NONE: u32 = u32::MAX;
/// mix.wgsl's head and book words.
const HEAD_WORDS: usize = 11;
const BOOK_LOG: usize = 8;

/// A dab of a mixing brush as the app resolved it (`BrushDabMix`): where it
/// reads the canvas — `centre`, `radius` —, its drawing colour and what its
/// curves and dice made of the brush's paint.
#[derive(Clone, Copy, Debug)]
pub(crate) struct Step {
    pub(crate) centre: [f64; 2],
    pub(crate) radius: f64,
    /// Red, green, blue, alpha, from the low byte.
    pub(crate) colour: [u8; 4],
    /// The share of the drawing colour in what it lays, 0 to 1: the rest is
    /// what the brush carries, as much of it as there is.
    pub(crate) paint: f64,
    /// How far what the brush carries moves toward the canvas under it.
    pub(crate) pull: f64,
    /// How thick it lays whatever it holds, 0 to 1.
    pub(crate) density: f64,
    /// The opacity the stroke is shown at.
    pub(crate) over: f64,
}

/// The pixels a step reads: those `apart` along the canvas's rows and
/// columns — a power of two, the canvas's own lattice, so two steps of one
/// size read the same pixels where they overlap — from (`left`, `top`),
/// `wide` across and `tall` down, that lie in its circle.
#[derive(Clone, Copy, Debug, PartialEq)]
struct Reads {
    left: i32,
    top: i32,
    wide: u32,
    tall: u32,
    apart: u32,
    radius: f64,
}

/// What `step` reads: nothing where it has no circle.
fn reads_of(step: &Step) -> Reads {
    let nothing = Reads { left: 0, top: 0, wide: 0, tall: 0, apart: 1, radius: 0.0 };
    if step.radius <= 0.0 || !step.radius.is_finite() || !step.centre.iter().all(|at| at.is_finite()) {
        return nothing;
    }
    // Never so small that it holds no pixel's centre: half a pixel's
    // diagonal, and a hair.
    let radius = step.radius.max(0.7072);
    let mut apart = 1u32;
    while 2.0 * radius / f64::from(apart) > ACROSS && apart < 1 << 20 {
        apart *= 2;
    }
    // The first pixel of the lattice whose centre is within `radius` of `at`,
    // and how many are.
    let along = |at: f64| {
        let first = ((at - radius - 0.5) / f64::from(apart)).ceil();
        let last = ((at + radius - 0.5) / f64::from(apart)).floor();
        ((first * f64::from(apart)) as i32, (last - first + 1.0).max(0.0) as u32)
    };
    let ((left, wide), (top, tall)) = (along(step.centre[0]), along(step.centre[1]));
    if wide == 0 || tall == 0 {
        return nothing;
    }
    Reads { left, top, wide, tall, apart, radius }
}

/// The tile `pixel` is on.
fn tile_of((x, y): (i32, i32)) -> (i32, i32) {
    (x.div_euclid(TILE), y.div_euclid(TILE))
}

/// The tiles of the canvas the pixels `steps` read are on, each once, in the
/// order met: the ones the app finds the cel's for.
pub(crate) fn ground_of(steps: &[Step]) -> Vec<(i32, i32)> {
    let mut met = Vec::new();
    for step in steps {
        let reads = reads_of(step);
        for index in 0..reads.wide * reads.tall {
            let x = reads.left + (index % reads.wide * reads.apart) as i32;
            let y = reads.top + (index / reads.wide * reads.apart) as i32;
            let away = libm::hypot(
                f64::from(x) + 0.5 - step.centre[0],
                f64::from(y) + 0.5 - step.centre[1],
            );
            // Past the circle by what the kernel's floats may take of it.
            let tile = tile_of((x, y));
            if away <= reads.radius * 1.001 + 0.01 && !met.contains(&tile) {
                met.push(tile);
            }
        }
    }
    met
}

/// The kernels: the walk, and what gathers the points of the cel's tiles
/// and of the stroke's.
pub(crate) struct Mixes {
    walk: wgpu::ComputePipeline,
    cel: Gather,
    ink: Gather,
}

/// `mix_gather.wgsl` compiled to read one kind of page.
struct Gather {
    pipeline: wgpu::ComputePipeline,
    pages: Pages,
    /// The words of a pixel there.
    words: u32,
}

/// A stroke's mixing: the steps handed and not yet run, the ground tiles
/// they read, and the book.
#[derive(Default)]
pub(crate) struct Mixing {
    steps: Vec<Step>,
    ground: Vec<(i32, i32)>,
    book: Book,
}

impl Mixing {
    /// Hands `steps`, `first` the first's place in the stroke's chain — the
    /// next after those already run —, to be run with the next pile; gives
    /// the ground tiles they read ([`ground_of`]).
    pub(crate) fn hand(&mut self, steps: &[Step], first: u32) -> Option<&[(i32, i32)]> {
        if first != self.book.steps {
            return fail(format!(
                "mixing steps from {first}, where the stroke has run {}",
                self.book.steps
            ));
        }
        self.steps = steps.to_vec();
        self.ground = ground_of(steps);
        Some(&self.ground)
    }

    /// Whether steps are waiting to run.
    pub(crate) fn waits(&self) -> bool {
        !self.steps.is_empty()
    }

    /// Lets the stroke's book go to its start, for the next stroke; the
    /// buffer stays.
    pub(crate) fn clear(&mut self, encoder: &mut wgpu::CommandEncoder) {
        self.steps.clear();
        self.ground.clear();
        self.book.clear(encoder);
    }

    /// The colour each of the stroke's first `count` steps laid, ARGB.
    pub(crate) fn read(&self, engine: &Engine, count: usize) -> Option<Vec<u32>> {
        self.book.read(engine, count)
    }
}

/// What the brush carries as the last step left it, and the colour each step laid,
/// on the GPU (mix.wgsl's book).
#[derive(Default)]
struct Book {
    buffer: Option<wgpu::Buffer>,
    /// The steps its log has room for.
    room: usize,
    /// How many steps have run.
    steps: u32,
}

impl Book {
    /// Room for `steps` in the log, the steps logged kept.
    fn grow(&mut self, engine: &Engine, steps: usize) -> &wgpu::Buffer {
        if self.buffer.is_none() || steps > self.room {
            let room = steps.max(2 * self.room).max(1024);
            let grown = engine.device().create_buffer(&wgpu::BufferDescriptor {
                label: Some("mixing book"),
                size: ((BOOK_LOG + room) * 4) as u64,
                usage: wgpu::BufferUsages::STORAGE
                    | wgpu::BufferUsages::COPY_SRC
                    | wgpu::BufferUsages::COPY_DST,
                mapped_at_creation: false,
            });
            let mut encoder = engine.device().create_command_encoder(&Default::default());
            match &self.buffer {
                Some(old) => encoder.copy_buffer_to_buffer(old, 0, &grown, 0, old.size()),
                None => encoder.clear_buffer(&grown, 0, Some((BOOK_LOG * 4) as u64)),
            }
            engine.queue.submit([encoder.finish()]);
            self.buffer = Some(grown);
            self.room = room;
        }
        self.buffer.as_ref().expect("a book")
    }

    fn clear(&mut self, encoder: &mut wgpu::CommandEncoder) {
        if let Some(buffer) = &self.buffer {
            encoder.clear_buffer(buffer, 0, Some((BOOK_LOG * 4) as u64));
        }
        self.steps = 0;
    }

    fn read(&self, engine: &Engine, count: usize) -> Option<Vec<u32>> {
        if count > self.steps as usize {
            return fail(format!("{count} steps' colours, of {} run", self.steps));
        }
        let Some(buffer) = &self.buffer.as_ref().filter(|_| count > 0) else {
            return Some(Vec::new());
        };
        let words = BOOK_LOG + count;
        let staged = engine.staged(buffer, (words * 4) as u64);
        let mut bytes = vec![0; words * 4];
        engine.mapped_into(&staged, &mut bytes)?;
        Some(le_words(&bytes)[BOOK_LOG..].to_vec())
    }
}

/// A pile's mixing: the stroke's kernels and steps, the cel they read and
/// the stroke's own planes, and which of the pile's dabs — by their index —
/// take which step's colour.
pub(crate) struct MixRun<'a> {
    pub(crate) mixes: &'a Mixes,
    pub(crate) mixing: &'a mut Mixing,
    pub(crate) ground: Ground<'a>,
    pub(crate) ink: Ink<'a>,
    pub(crate) colours: &'a [(usize, u32)],
}

/// The cel a run reads: its tiles, `under` the stroke's handed ground tile
/// at each, on the pool's `pages`.
pub(crate) struct Ground<'a> {
    pub(crate) pages: &'a [wgpu::Buffer],
    pub(crate) under: &'a [Option<TileAt>],
}

/// The stroke as the pile before left it: its planes' `pages`, and where
/// each of its tiles is on them.
pub(crate) struct Ink<'a> {
    pub(crate) pages: &'a [wgpu::Buffer],
    pub(crate) tiles: &'a HashMap<(i32, i32), TileAt>,
}

/// A dab of the pile as the walk lays it on the points: its record's place
/// in the pile's plan, the step whose colour it takes, and the pixels it may
/// touch.
#[derive(Clone, Copy, Debug)]
pub(crate) struct Lays {
    record: u32,
    step: Option<u32>,
    region: [i32; 4],
}

/// `dabs` as the walk lays them, `records` their places and `colours` the
/// ones that take a step's colour, by index.
pub(super) fn laid(dabs: &[Dab], records: &[u32], colours: &[(usize, u32)]) -> Vec<Lays> {
    let mut laid: Vec<Lays> = dabs
        .iter()
        .zip(records)
        .map(|(dab, &record)| Lays { record, step: None, region: dab.region })
        .collect();
    for &(dab, step) in colours {
        laid[dab].step = Some(step);
    }
    laid
}

impl Gather {
    fn new(engine: &Engine, stored: bool) -> Option<Self> {
        let pages = Pages::new(engine, Own { storage: 2, uniform: 1 }, 3)?;
        let (pages, word, words) = if stored {
            (pages, "stored_word(k, slot, texel)", 1)
        } else {
            (pages.named("planes"), "planes_word(k, (slot * TILE_TEXELS + texel) * 2u + word)", 2)
        };
        let read = if stored { pages.stored() } else { pages.source() };
        let word = format!(
            "fn gather_word(k: u32, slot: u32, texel: u32, word: u32) -> u32 {{\n  return {word};\n}}\n"
        );
        let sources = [TILE_WGSL, &read, &word, include_str!("mix_gather.wgsl")];
        Some(Self { pipeline: pipeline(engine, &sources, "gather"), pages, words })
    }

    /// The passes that put the points of `tiles` — each where it is kept and
    /// its slot among the points —, `side` a tile's side `apart` pixels
    /// apart, in the points from word `to` on.
    fn run<'a>(&self, engine: &Engine, tiles: &[(TileAt, u32)], (side, apart): (u32, u32), to: u32) -> Gathering {
        let most = engine.device().limits().max_compute_workgroups_per_dimension as usize;
        let at = tiles.iter().map(|(at, _)| Some(at.page));
        let runs = runs(at, None, self.pages.per_pass(), most);
        let mut words = Vec::new();
        for (run, pages) in &runs {
            for &(at, slot) in &tiles[run.clone()] {
                let k = pages.iter().position(|&page| page == at.page).unwrap_or(0);
                words.extend([k as u32, u32::from(at.slot), slot]);
            }
        }
        let passes = runs
            .iter()
            .map(|(run, _)| [run.start as u32, apart, side, self.words, to, 0, 0, 0]);
        let starts = passes_on_the_plan(engine, 0, &mut words, passes);
        let usage = wgpu::BufferUsages::STORAGE | wgpu::BufferUsages::UNIFORM;
        Gathering { plan: words_buffer(engine, "mix gather", &words, usage), runs, starts }
    }

    fn encoded<'a>(
        &'a self,
        gathering: &'a Gathering,
        pages: &'a [wgpu::Buffer],
        points: &'a wgpu::Buffer,
        side: u32,
    ) -> impl Iterator<Item = Encoded<'a>> {
        gathering.runs.iter().zip(&gathering.starts).map(move |((run, bound), &start)| {
            let at = start as u64 * 4;
            let mut entries = whole(&[(0, &gathering.plan), (1, points)]);
            entries.push(wgpu::BindGroupEntry {
                binding: 2,
                resource: range(&gathering.plan, at..at + 32),
            });
            entries.extend(self.pages.entries(super::of_pages(pages, bound)));
            let groups = ((side * side).div_ceil(64), run.len() as u32, 1);
            Encoded { pipeline: &self.pipeline, bound: entries, groups }
        })
    }
}

/// A gather's plan, the runs of tiles its passes take, and where each
/// pass's own words are on it.
struct Gathering {
    plan: wgpu::Buffer,
    runs: Vec<(std::ops::Range<usize>, Vec<u16>)>,
    starts: Vec<usize>,
}

impl Mixes {
    /// The kernels — or nothing, where the device binds too few storage
    /// buffers a stage for them.
    pub(crate) fn new(engine: &Engine) -> Option<Self> {
        // The pile's own law of a dab, over a plan the walk colours.
        let dab = include_str!("dab.wgsl").replace("var<storage, read> plan", "var<storage, read_write> plan");
        let sources = [ISQRT_WGSL, WIDE_WGSL, BLEND_WGSL, TILE_WGSL, &dab, include_str!("mix.wgsl")];
        Some(Self {
            walk: pipeline(engine, &sources, "mix_steps"),
            cel: Gather::new(engine, true)?,
            ink: Gather::new(engine, false)?,
        })
    }

    /// Runs `mixing`'s waiting steps over the canvas — the cel's `ground`
    /// and the stroke's `ink` — and colours the records of the pile's `plan`
    /// that name one, `laid` its dabs in their order and `paper` the step
    /// and the sides of the paper it has: the plan written, the pile's
    /// passes not yet submitted. Submits the work, the caller waits.
    pub(crate) fn run(
        &self,
        engine: &Engine,
        mixing: &mut Mixing,
        (ground, ink): (Ground, Ink),
        (plan, laid, paper): (&wgpu::Buffer, &[Lays], Option<(u32, [u32; 2])>),
    ) -> Option<()> {
        let steps = std::mem::take(&mut mixing.steps);
        let tiles = std::mem::take(&mut mixing.ground);
        if ground.under.len() != tiles.len() {
            return fail(format!(
                "mixing told of {} tiles under the {} its steps read",
                ground.under.len(),
                tiles.len()
            ));
        }
        // Handed from the steps run (`Mixing::hand`).
        let first = mixing.book.steps;
        let run = first + steps.len() as u32;
        if let Some(step) = laid.iter().filter_map(|lays| lays.step).find(|&step| step >= run) {
            return fail(format!("a record of step {step}, of {run} run"));
        }
        if steps.is_empty() && laid.iter().all(|lays| lays.step.is_none()) {
            return Some(());
        }
        let points = Points::of(&steps, &tiles);
        let bytes = points.words() * 4;
        let most = engine.device().limits().max_storage_buffer_binding_size as u64;
        if bytes > most {
            return fail(format!("mixing over {bytes} bytes of points exceeds a binding's {most}"));
        }
        let kept = plane(engine, "mix points", bytes);
        let on = |tile: &dyn Fn(usize) -> Option<TileAt>| -> Vec<(TileAt, u32)> {
            (0..tiles.len()).filter_map(|slot| tile(slot).map(|at| (at, slot as u32))).collect()
        };
        let cel = on(&|slot| ground.under[slot]);
        let inked = on(&|slot| ink.tiles.get(&tiles[slot]).copied());
        let grid = (points.side, points.pitch);
        let cel = self.cel.run(engine, &cel, grid, 0);
        let inked = self.ink.run(engine, &inked, grid, points.ink_at());
        let mut words = planned(&steps, first, (&points, &tiles, paper), laid);
        let cuts = (0..steps.len().max(1)).step_by(STEPS_A_PASS);
        let passes = cuts.map(|from| [from as u32, (from + STEPS_A_PASS).min(steps.len()) as u32, 0, 0]);
        let starts = passes_on_the_plan(engine, 0, &mut words, passes);
        let usage = wgpu::BufferUsages::STORAGE | wgpu::BufferUsages::UNIFORM;
        let mix_plan = words_buffer(engine, "mix plan", &words, usage);
        let book = mixing.book.grow(engine, run as usize);
        let mut dispatches: Vec<Encoded> = Vec::new();
        dispatches.extend(self.cel.encoded(&cel, ground.pages, &kept, points.side));
        dispatches.extend(self.ink.encoded(&inked, ink.pages, &kept, points.side));
        dispatches.extend(starts.iter().map(|&start| {
            let at = start as u64 * 4;
            let mut bound = whole(&[(0, plan), (1, &mix_plan), (2, &kept), (3, book)]);
            bound.push(wgpu::BindGroupEntry { binding: 4, resource: range(&mix_plan, at..at + 16) });
            Encoded { pipeline: &self.walk, bound, groups: (1, 1, 1) }
        }));
        encode(engine, &dispatches);
        mixing.book.steps = run;
        Some(())
    }
}

/// How the points of a run are kept: the tiles' in their order, `pitch`
/// pixels apart — as near as the nearest any of its steps reads —, `side` a
/// side of each.
struct Points {
    pitch: u32,
    side: u32,
    tiles: u32,
}

impl Points {
    fn of(steps: &[Step], tiles: &[(i32, i32)]) -> Self {
        let nearest = steps.iter().map(|step| reads_of(step).apart).min();
        let pitch = nearest.unwrap_or(TILE as u32).min(TILE as u32);
        Self { pitch, side: TILE as u32 / pitch, tiles: tiles.len() as u32 }
    }

    /// Where the stroke's points begin, past the cel's.
    fn ink_at(&self) -> u32 {
        self.tiles * self.side * self.side
    }

    /// The words they take — one at least, a binding holding something.
    fn words(&self) -> u64 {
        (u64::from(self.ink_at()) * 3).max(1)
    }
}

/// mix.wgsl's plan of `steps`, the first of them `first` in the stroke's
/// chain, their `points` on `tiles` under the pile's `paper`, and the pile's
/// dabs `laid`.
fn planned(
    steps: &[Step],
    first: u32,
    (points, tiles, paper): (&Points, &[(i32, i32)], Option<(u32, [u32; 2])>),
    laid: &[Lays],
) -> Vec<u32> {
    let bound = |along: fn(&(i32, i32)) -> i32| {
        let every = tiles.iter().map(along);
        (every.clone().min().unwrap_or(0), every.max().unwrap_or(-1))
    };
    let ((column, last_column), (row, last_row)) = (bound(|tile| tile.0), bound(|tile| tile.1));
    let across = (last_column - column + 1) as usize;
    let mut table = vec![[NONE, 0, 0]; across * (last_row - row + 1) as usize];
    for (slot, tile) in tiles.iter().enumerate() {
        let (over, down) = paper.map_or((0, 0), |(step, [over, down])| {
            (paper_at(tile.0 * TILE, step, over), paper_at(tile.1 * TILE, step, down))
        });
        table[(tile.1 - row) as usize * across + (tile.0 - column) as usize] = [slot as u32, over, down];
    }
    // Which records each step is followed by: those before the first that
    // waits for a later one. The last is followed by every one left.
    let waits = |step: u32, from: usize| {
        let later = |lays: &Lays| lays.step.is_some_and(|its| its > step);
        laid[from..].iter().position(later).map_or(laid.len(), |at| from + at)
    };
    let ahead = match first.checked_sub(1) {
        Some(run) => waits(run, 0),
        None => laid.iter().position(|lays| lays.step.is_some()).unwrap_or(laid.len()),
    };
    let reads: Vec<Reads> = steps.iter().map(reads_of).collect();
    let float = |value: f64| (value as f32).to_bits();
    let mut step_words = Vec::new();
    // Each record, how near the nearest step after it reads.
    let mut aparts = vec![points.pitch; ahead];
    let mut named = ahead;
    for (index, (step, read)) in steps.iter().zip(&reads).enumerate() {
        named = waits(first + index as u32, named);
        let after = reads[index + 1..].iter().map(|read| read.apart).min();
        aparts.resize(named, after.unwrap_or(points.pitch));
        let [red, green, blue, alpha] = step.colour.map(u32::from);
        step_words.extend([
            float(step.centre[0] - f64::from(read.left) - 0.5),
            float(step.centre[1] - f64::from(read.top) - 0.5),
            float(read.radius),
            red | green << 8 | blue << 16,
            alpha,
            float(step.paint),
            float(step.pull),
            float(step.density),
            float(step.over),
            read.left as u32,
            read.top as u32,
            read.wide,
            read.tall,
            read.apart,
            named as u32,
        ]);
    }
    aparts.resize(laid.len(), points.pitch);
    let steps_at = HEAD_WORDS + table.len() * 3;
    let records_at = steps_at + step_words.len();
    let mut words = vec![
        steps.len() as u32,
        first,
        steps_at as u32,
        records_at as u32,
        ahead as u32,
        column as u32,
        row as u32,
        across as u32,
        points.pitch,
        points.side,
        points.ink_at(),
    ];
    words.extend(table.iter().flatten());
    words.extend(step_words);
    for (lays, apart) in laid.iter().zip(aparts) {
        let [left, top, right, bottom] = lays.region;
        let first = |at: i32| at.div_euclid(apart as i32) + i32::from(at.rem_euclid(apart as i32) != 0);
        let ((x, y), (past_x, past_y)) = ((first(left), first(top)), (first(right), first(bottom)));
        words.extend([
            lays.record,
            lays.step.unwrap_or(NONE),
            (x * apart as i32) as u32,
            (y * apart as i32) as u32,
            (past_x - x).max(0) as u32,
            (past_y - y).max(0) as u32,
            apart,
        ]);
    }
    words
}
