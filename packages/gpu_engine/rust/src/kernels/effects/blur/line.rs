//! A blur along a way — fx Directional Blur's line, Radial Blur's circle or
//! ray: the app's `directional_blur.frag` and its passes
//! (`directionalBlurPasses`, `radialBlurPasses`), by gpu-int-spec-canvas 1b
//! (4/4). The CPU works out every tap's map and shift here, in doubles with
//! products and sums alone — so the same on every device — and line.wgsl
//! takes them as integers.
//!
//! ⏳The turns and scales a pass's maps start from are the app's to give
//! (`LineBoxPass.firstMap` · `eachMap` — a cos, a sin and an exp: 대조 필요 ①,
//! the deterministic functions 관제 placed in gpu-same-formula). A
//! directional blur has none.
//!
//! Past its plate each pass reads as the blur's Border Type has it
//! (edge.wgsl, 🗣️I-226-Q4 A) — what the pass before it put, so a pass's
//! plane holds the rows of the plate its reads land on, however they
//! mirror or wrap (`Edge::hull`).
//!
//! 📐Between passes the pixels stay premultiplied on the 16-bit scale in a
//! plane, as the Gaussian's do — where 1b (4/4) had each pass round to the
//! chain's bytes (캔버스 베이스 11-05: one way in and out for both blurs).

#[cfg(test)]
#[path = "line_tests.rs"]
mod tests;

use std::collections::BTreeMap;

use super::{Dispatch, Edge, GROUP, Hands, Held, TileRect, bands, compile, run, words_buffer};
use crate::device::Engine;
use crate::fail;
use crate::kernels::composite::Lent;
use crate::kernels::shared::{WIDE_WGSL, q, room};

/// The most taps one pass takes — the app's `lineBoxTapsAPass`.
pub(crate) const MOST_TAPS: u32 = 32;
/// A map's entries are under 16 (Q.20 in 24 bits), and the plate, a
/// centre and a shift under 2^15 pixels each way (Q.16 in an i32): the
/// sums line.wgsl makes of them stay inside an i64.
const MAP_LIMIT: f64 = (1u64 << 24) as f64;
const PIXEL_LIMIT: i32 = 1 << 15;
const SHIFT_LIMIT: f64 = (1u64 << 31) as f64;
const IDENTITY: [f64; 4] = [1.0, 0.0, 0.0, 1.0];
/// The rows, or the columns, past where a pass's taps land, each side, that
/// are held for it besides: line.wgsl's Q.20 maps and Q.16 shifts land a
/// tap within 1/32 of a pixel of the doubles here (an entry 2^-21 off, a
/// way under 2^15 pixels), so one would do — two keep clear of it.
const SPARE: i32 = 2;

/// One pass of a blur along a way — the app's `LineBoxPass` with its maps
/// worked out (`DirectionalBlurShader.shaderFor`'s `first` and `each`):
/// `taps` taps, the i-th at centre + M_i·(at − centre) + step·(i − (taps −
/// 1)/2), M_i = each^i · first. A map is its columns as the app writes
/// them: where x goes, then where y goes.
#[derive(Clone, Copy, Debug)]
pub(crate) struct LinePass {
    pub(crate) taps: u32,
    pub(crate) step: [f64; 2],
    pub(crate) centre: [f64; 2],
    pub(crate) first: [f64; 4],
    pub(crate) each: [f64; 4],
}

impl LinePass {
    /// A directional blur's pass: no turn and no scale.
    // Only the tests make one so; the app gives every pass its maps.
    #[cfg_attr(not(test), allow(dead_code))]
    pub(crate) fn along(step: [f64; 2], taps: u32) -> Self {
        LinePass {
            taps,
            step,
            centre: [0.0, 0.0],
            first: IDENTITY,
            each: IDENTITY,
        }
    }

    /// Each tap's map M_i and shift o_i, in doubles — what its words hold
    /// and where it lands alike.
    fn maps(&self) -> impl Iterator<Item = ([f64; 4], [f64; 2])> + '_ {
        let middle = (f64::from(self.taps) - 1.0) / 2.0;
        let e = self.each;
        (0..self.taps).scan(self.first, move |m, i| {
            let here = *m;
            *m = [
                e[0] * m[0] + e[2] * m[1],
                e[1] * m[0] + e[3] * m[1],
                e[0] * m[2] + e[2] * m[3],
                e[1] * m[2] + e[3] * m[3],
            ];
            let along = f64::from(i) - middle;
            Some((here, [self.step[0] * along, self.step[1] * along]))
        })
    }

    /// The taps as line.wgsl reads them, six words each — M_i's rows, then
    /// the shift — or none where a value passes what its words hold.
    fn words(&self) -> Option<Vec<u32>> {
        let mut words = Vec::with_capacity(self.taps as usize * 6);
        for (m, shift) in self.maps() {
            for entry in [m[0], m[2], m[1], m[3]] {
                words.push(q(entry, 20, MAP_LIMIT)? as i32 as u32);
            }
            for shift in shift {
                words.push(q(shift, 16, SHIFT_LIMIT)? as i32 as u32);
            }
        }
        Some(words)
    }

    /// The pixels its taps fall on round any pixel, where none of them turns
    /// or scales — so each falls as far from every pixel —: how far across
    /// and down each lies, and its weight, all the taps' shares of it by
    /// line.wgsl's own `line_tap`. None where a map does more than shift, or
    /// a shift passes what its word holds.
    ///
    /// 🔬A line's taps a pixel apart fall between the same pixels, four
    /// reads a tap: `what_a_line_costs` has what reading each once takes.
    fn texels(&self) -> Option<Vec<[u32; 3]>> {
        if self.first != IDENTITY || self.each != IDENTITY {
            return None;
        }
        // By rows, as the pixels lie.
        let mut weights = BTreeMap::<(i32, i32), u32>::new();
        for (_, shift) in self.maps() {
            let mut near = [(0, 0); 2];
            for (near, shift) in near.iter_mut().zip(shift) {
                let shift = q(shift, 16, SHIFT_LIMIT)? as i32;
                *near = (shift >> 16, ((shift & 0xffff) as u32 + 128) >> 8);
            }
            let [(x, across), (y, down)] = near;
            for (y, down) in [(y, 256 - down), (y + 1, down)] {
                for (x, across) in [(x, 256 - across), (x + 1, across)] {
                    if across * down > 0 {
                        *weights.entry((y, x)).or_default() += across * down;
                    }
                }
            }
        }
        Some(weights.into_iter().map(|((y, x), weight)| [x as u32, y as u32, weight]).collect())
    }

    /// Where the taps of the pixels of `columns` × `rows` land, each first
    /// to last: from the lowest x a tap lands at to the highest, then y's —
    /// a map moves a rectangle's corners furthest.
    fn lands(&self, [left, right]: [i32; 2], [first, last]: [i32; 2]) -> [[f64; 2]; 2] {
        let [cx, cy] = self.centre;
        let corners = [(left, first), (right - 1, first), (left, last), (right - 1, last)];
        let mut lands = [[f64::INFINITY, f64::NEG_INFINITY]; 2];
        for (m, shift) in self.maps() {
            for (x, y) in corners {
                let (dx, dy) = (f64::from(x) + 0.5 - cx, f64::from(y) + 0.5 - cy);
                let at = [
                    cx + m[0] * dx + m[2] * dy + shift[0],
                    cy + m[1] * dx + m[3] * dy + shift[1],
                ];
                for (way, at) in lands.iter_mut().zip(at) {
                    *way = [way[0].min(at), way[1].max(at)];
                }
            }
        }
        lands
    }

    /// The columns, then the rows, this pass reads putting the pixels `put`:
    /// from the one before the first tap to the one after the last, SPARE
    /// more each side — on the plate or past it.
    pub(crate) fn spans(&self, [left, top, right, bottom]: [i32; 4]) -> [[i32; 2]; 2] {
        // A tap at y falls between rows ⌊y − ½⌋ and the one after it.
        let first = |low: f64| (low - 0.5).floor() as i32 - SPARE;
        let end = |high: f64| (high - 0.5).floor() as i32 + 2 + SPARE;
        self.lands([left, right], [top, bottom - 1]).map(|[low, high]| [first(low), end(high)])
    }

    /// The rows of `plate` this pass reads putting its rows `put`, every
    /// column of them ([`Self::spans`]) — the rows of the plate those are
    /// where `edge` reads past it ([`Edge::hull`]). None where it puts none.
    fn reads(&self, (plate, edge): ([i32; 4], Edge), put: [i32; 2]) -> [i32; 2] {
        let [left, top, right, bottom] = plate;
        if put[0] >= put[1] {
            return [put[0], put[0]];
        }
        let [_, rows] = self.spans([left, put[0], right, put[1]]);
        edge.hull(rows, [top, bottom])
    }
}

/// The rows each of `passes` puts for `band` of `plate`, first to last: the
/// last's the band, each before it what the next reads ([`LinePass::reads`]).
fn puts(passes: &[LinePass], plate: ([i32; 4], Edge), band: [i32; 2]) -> Vec<[i32; 2]> {
    let mut puts = vec![band];
    for pass in passes.iter().skip(1).rev() {
        let next = puts[puts.len() - 1];
        puts.push(pass.reads(plate, next));
    }
    puts.reverse();
    puts
}

/// The bytes a plane holds for `band` of `plate`: every column of the most
/// rows a pass but the last puts — none for a pass alone.
fn planes(passes: &[LinePass], plate: ([i32; 4], Edge), band: [i32; 2]) -> u64 {
    let width = u64::from((plate.0[2] - plate.0[0]) as u32);
    let puts = puts(passes, plate, band);
    let rows = puts[..puts.len() - 1].iter().map(|put| put[1] - put[0]).max().unwrap_or(0);
    width * u64::from(rows as u32) * 8
}

/// The blur along a way, compiled once.
pub(crate) struct LineBlur {
    pipeline: wgpu::ComputePipeline,
}

impl LineBlur {
    pub(crate) fn new(engine: &Engine) -> Self {
        Self {
            pipeline: compile(engine, &[WIDE_WGSL], include_str!("line.wgsl"), "line_blur"),
        }
    }

    /// Blurs `tiles` — what is handed in over `rect`, as `hands[0]` says —
    /// by `passes` in turn over the `plate`, [left, top, right, bottom)
    /// inside them: past it a pass reads as `edge` has it, and nothing is
    /// put. Returns what it blurred over the same rectangle, as `hands[1]`
    /// says; submits the work, the caller waits.
    pub(crate) fn run(
        &self,
        engine: &Engine,
        (tiles, rect, hands): (&wgpu::Buffer, TileRect, [Hands; 2]),
        (plate, edge): ([i32; 4], Edge),
        passes: &[LinePass],
    ) -> Option<Lent> {
        self.run_in(engine, (tiles, rect, hands), (plate, edge), passes, room(engine))
    }

    /// `run`, in bands whose planes a binding of `room` bytes holds
    /// ([`bands`]).
    fn run_in(
        &self,
        engine: &Engine,
        (tiles, rect, hands): (&wgpu::Buffer, TileRect, [Hands; 2]),
        (plate, edge): ([i32; 4], Edge),
        passes: &[LinePass],
        room: u64,
    ) -> Option<Lent> {
        if passes.is_empty() {
            return fail("a blur of no pass changes no pixel — a plan leaves it out");
        }
        if let Some(pass) = passes.iter().find(|pass| !(1..=MOST_TAPS).contains(&pass.taps)) {
            return fail(format!("{} taps a pass; one takes 1 to {MOST_TAPS}", pass.taps));
        }
        if !rect.holds(plate) || plate.iter().any(|side| side.abs() >= PIXEL_LIMIT) {
            return fail(format!("{plate:?} is no plate inside {rect:?}"));
        }
        let [left, top, right, bottom] = plate;
        // Read past the plate, a tap lands where line.wgsl takes it: as a
        // whole pixel inside an i32 of Q.16, the pixel after it too.
        let held = f64::from(PIXEL_LIMIT - 1);
        let lands_held = |pass: &LinePass| {
            pass.lands([left, right], [top, bottom - 1])
                .iter()
                .all(|&[low, high]| low > -held && high < held)
        };
        if edge != Edge::Nothing
            && let Some(pass) = passes.iter().find(|pass| !lands_held(pass))
        {
            return fail(format!("{pass:?} lands a tap past what line.wgsl's words hold"));
        }
        let mut taps = Vec::new();
        // Each pass's own words but the rows it puts, which are its band's.
        let mut own: Vec<[u32; 10]> = Vec::with_capacity(passes.len());
        for pass in passes {
            let texels = pass.texels().unwrap_or_default();
            let words = if texels.is_empty() { pass.words() } else { Some(texels.concat()) };
            let (Some(words), Some(x), Some(y)) =
                (words, q(pass.centre[0], 16, SHIFT_LIMIT), q(pass.centre[1], 16, SHIFT_LIMIT))
            else {
                return fail(format!("{pass:?} reaches past what its words hold"));
            };
            own.push([
                taps.len() as u32,
                pass.taps,
                texels.len() as u32,
                x as i32 as u32,
                y as i32 as u32,
                left as u32,
                top as u32,
                right as u32,
                bottom as u32,
                edge.word(),
            ]);
            taps.extend(words);
        }
        let fits = |band| planes(passes, (plate, edge), band) <= room;
        let Some(bands) = bands([top, bottom], fits) else {
            let row = planes(passes, (plate, edge), [top, top + 1]);
            return fail(format!("a band of one row holds {row} bytes, past a binding of {room}"));
        };
        let width = (right - left) as u32;
        let plane_of = |put: [i32; 2]| Held::Plane { x0: left, y0: put[0], width };
        let mut dispatches: Vec<Dispatch> = Vec::new();
        for &band in &bands {
            let puts = puts(passes, (plate, edge), band);
            for (k, (words, put)) in own.iter().zip(&puts).enumerate() {
                dispatches.push(Dispatch {
                    from: if k == 0 { hands[0].held(rect) } else { plane_of(puts[k - 1]) },
                    to: if k + 1 == puts.len() { hands[1].held(rect) } else { plane_of(*put) },
                    words: [&words[..], &[put[0] as u32, put[1] as u32]].concat(),
                    groups: (width.div_ceil(GROUP), ((put[1] - put[0]) as u32).div_ceil(GROUP)),
                });
            }
        }
        let taps = words_buffer(engine, "line blur taps", &taps, wgpu::BufferUsages::STORAGE);
        let plane = bands.iter().map(|&band| planes(passes, (plate, edge), band)).max().unwrap_or(0);
        run(engine, &self.pipeline, (tiles, rect, hands), (plane, room), &dispatches, (&[&taps], None))
    }
}
