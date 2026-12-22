//! fx Gaussian Blur — AE's, and the walk's (Flutter's `ImageFilter.blur`):
//! each way one pass of the Gaussian itself, the rows' first (🗣️유저
//! gpu-canonical-store-Q2, 2026-11-08: 「모든 흐림을 진짜 가우시안」 — at
//! every Blurriness, on the picture as it is: Impeller blurs a picture made
//! smaller past a sigma, and that is not done here).
//!
//! ↩️It went by the blur brush's three boxes (gpu-canonical-store ⑦, 관제
//! 11-05 12:19) — the AI's choice, never the user's: three boxes blur no
//! thinner than about two pixels, so a Blurriness under 6 spread a line
//! past what the screen shows (Q2: up to 190 apart). The boxes are the
//! brush's alone now (`boxes`).
//!
//! A way's weights are the Gaussian's at the whole pixels its reach holds,
//! integers summing to 65536 ([`weights`]), and a pass's pixel their sum
//! over the pixels about it on held.wgsl's premultiplied 16-bit scale,
//! rounded half up once: a sum of integers, the same in any order on any
//! device. The plane between the passes holds those 16-bit pixels.
//!
//! A way that reaches far goes in two ([`taps_of`]): every pixel through a
//! cubic B-spline, then a Gaussian of the pixels each some pixels on from
//! the last.
//!
//! What a blur reads is its picture: past it nothing — the walk's decal —
//! or as its edge has it (`Edge`, edge.wgsl): its nearest pixel — Repeat Edge
//! Pixels, the walk's clamp —, its pixels mirrored, or its far side. What it
//! puts is a rectangle of its own, and nothing outside it: the picture,
//! where the walk's raster is the picture, or the picture grown by the
//! reach, where the walk's filter paints past the image it is drawn from
//! (composite_tree_plan.dart's `_chainOf` says which).

#[cfg(test)]
#[path = "gaussian_tests.rs"]
mod tests;

use super::{Dispatch, Edge, Hands, Held, TileRect, bands, compile_unzeroed, run, words_buffer};
use crate::device::Engine;
use crate::fail;
use crate::kernels::composite::Lent;
use crate::kernels::shared::room;

/// The farthest a way's weights reach: the picture's coordinates are i32s,
/// and a reach past this would be a picture no plane holds.
pub(crate) const MOST_REACH: u32 = 32767;
/// The weights' sum: 65535 under each of them is 65535·65536 at most, and
/// with half of one for the rounding it stays a u32 (gaussian.wgsl).
const WHOLE: u32 = 65536;

/// A workgroup's threads (gaussian.wgsl's `GAUSSIAN_THREADS`).
const THREADS: u32 = 256;

/// One way of a Gaussian: its sigma in pixels, and how many pixels either
/// side of a pixel its weights reach — none where the way is not blurred.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(crate) struct Way {
    pub(crate) sigma: f64,
    pub(crate) reach: u32,
}

/// A Gaussian as a chain runs it: its ways, the picture it reads —
/// [left, top, right, bottom) — and how past it, and the rectangle it
/// puts, nothing outside it.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(crate) struct Blur {
    pub(crate) across: Way,
    pub(crate) down: Way,
    pub(crate) picture: [i32; 4],
    pub(crate) edge: Edge,
    pub(crate) puts: [i32; 4],
}

/// The weights of a way of `sigma` reaching `reach` pixels: e^(−i²/2σ²)
/// at i = 0 ..= reach — `libm`'s, the same Rust on every device, where
/// `f64::exp` is the device's maths library's (shared/one_maths.rs) —
/// scaled so the 2·reach + 1 of them sum to 65536, taken as integers
/// ([`integers`]).
pub(crate) fn weights(sigma: f64, reach: u32) -> Vec<u32> {
    let twice_variance = 2.0 * sigma * sigma;
    let gaussian: Vec<f64> =
        (0..=reach).map(|i| libm::exp(-f64::from(i * i) / twice_variance)).collect();
    let total = gaussian[0] + 2.0 * gaussian[1..].iter().sum::<f64>();
    integers(&gaussian.iter().map(|g| g * f64::from(WHOLE) / total).collect::<Vec<f64>>())
}

/// The weights one pass of a way sums by, from its middle's, and how many
/// pixels lie from each pixel it reads to the next.
#[derive(Clone, Debug, PartialEq)]
struct Taps {
    stride: u32,
    weights: Vec<u32>,
}

impl Taps {
    /// How many it reads either side of a pixel.
    fn each_side(&self) -> u32 {
        self.weights.len() as u32 - 1
    }

    /// How far either side of a pixel they lie.
    fn reach(&self) -> u32 {
        self.stride * self.each_side()
    }
}

/// What the passes of `way` sum by, one after another — none where it does
/// not reach.
///
/// 🚨★★A FAR REACH IS NOT SUMMED PIXEL BY PIXEL (a-big-blur-lays-one-
/// picture-a-second-while-dragged, 캔버스 베이스 2026-12-19): 2·reach + 1
/// taps a pixel each way, Blurriness 500 was 1001 of them twice over. A
/// Gaussian is, to far less than a byte, cubic B-splines `stride` pixels
/// apart under a Gaussian of their own — a spline's variance is stride²/3,
/// so theirs is what is left of it —, and the splines' middles are the same
/// for every pixel a stride on: so one pass lays the spline over every
/// pixel, and one sums what it put a stride apart. 122 taps for the 1001.
/// 🔬The Surface's Arc 140V, 2340 × 1654 both ways (`what_a_blur_costs_by_
/// its_reach`, 2026-12-20): a reach of 500 193 → 26.5 ms, 250 76 → 17.4,
/// 100 26 → 11.3, and the least that goes in two, 50, 14 → 10.
///
/// ⛔It is the Gaussian still, of the picture as it is (🗣️유저
/// gpu-canonical-store-Q2): nothing is made smaller, and every pixel is
/// read. At a stride a 25th of the reach or less, an edge of white and black
/// blurs to within half of one in 255 of the one sum, which is itself cut
/// at its reach, three sigma, and a third of one off the Gaussian.
fn taps_of(way: Way) -> Vec<Taps> {
    if way.reach == 0 {
        return Vec::new();
    }
    let stride = stride_of(way);
    if stride == 1 {
        return vec![Taps { stride, weights: weights(way.sigma, way.reach) }];
    }
    let apart = f64::from(stride);
    let left = (way.sigma * way.sigma - apart * apart / 3.0).sqrt();
    let spline = 2 * stride - 1;
    vec![
        Taps { stride: 1, weights: spline_weights(stride) },
        Taps { stride, weights: weights(left / apart, (way.reach - spline) / stride) },
    ]
}

/// How far apart the splines of `way` lie: the most of 1, 2, 4, 8 … that
/// goes into what it reaches of its Gaussian 25 times ([`taps_of`]).
fn stride_of(way: Way) -> u32 {
    let spread = f64::from(way.reach).min(3.0 * way.sigma);
    let mut stride = 1;
    while f64::from(stride * 2) * STRIDES <= spread {
        stride *= 2;
    }
    stride
}

/// How many strides a way that goes in two reaches at least.
const STRIDES: f64 = 25.0;

/// The cubic B-spline of knots `stride` pixels apart at 0 ..= 2·stride − 1
/// pixels from its middle, scaled and taken as integers as a Gaussian's
/// weights are.
fn spline_weights(stride: u32) -> Vec<u32> {
    let apart = f64::from(stride);
    let shares: Vec<f64> = (0..2 * stride)
        .map(|i| {
            let t = f64::from(i) / apart;
            let share = if t < 1.0 {
                2.0 / 3.0 - t * t + t * t * t / 2.0
            } else {
                (2.0 - t) * (2.0 - t) * (2.0 - t) / 6.0
            };
            share * f64::from(WHOLE) / apart
        })
        .collect();
    integers(&shares)
}

/// `shares` — the middle's, then each pair's one — summing to 65536 both
/// sides, as integers each within one of its share: the floors, then what
/// they fall short given a pair at a time — a weight stands either side —
/// to the largest remainders, the nearer first among equals, and the odd
/// one left to the middle.
fn integers(shares: &[f64]) -> Vec<u32> {
    let mut weights: Vec<u32> = shares.iter().map(|share| share.floor() as u32).collect();
    let mut short = WHOLE - weights[0] - 2 * weights[1..].iter().sum::<u32>();
    let remainder = |i: usize| shares[i] - f64::from(weights[i]);
    let mut pairs: Vec<usize> = (1..weights.len()).collect();
    pairs.sort_by(|&a, &b| remainder(b).total_cmp(&remainder(a)).then(a.cmp(&b)));
    for i in pairs {
        if short < 2 {
            break;
        }
        weights[i] += 1;
        short -= 2;
    }
    weights[0] += short;
    weights
}

/// One pass: along the rows or down the columns, how many pixels it reads
/// either side and how far apart ([`Taps`]), where its weights begin, the
/// pixels it writes — [first, end) along, lines [line_first, line_end)
/// across — and the picture's edge it reads past, along and across.
struct Pass {
    down: bool,
    taps: u32,
    stride: u32,
    weights: u32,
    along: [i32; 2],
    lines: [i32; 2],
    edge: u32,
    edge_along: [i32; 2],
    edge_across: [i32; 2],
    from: Held,
    to: Held,
}

impl Pass {
    /// gaussian.wgsl's `GaussianPass`.
    fn words(&self) -> Vec<u32> {
        vec![
            u32::from(self.down),
            self.taps,
            self.stride,
            self.along[0] as u32,
            self.along[1] as u32,
            self.lines[0] as u32,
            self.lines[1] as u32,
            self.edge,
            self.edge_along[0] as u32,
            self.edge_along[1] as u32,
            self.edge_across[0] as u32,
            self.edge_across[1] as u32,
            self.weights,
        ]
    }

    /// Its dispatch: a workgroup of 256 threads, as many of them side by
    /// side along a row as gaussian.wgsl's `gaussian_beside` says, the rest
    /// a stride on from each other: the columns' eight lines 32 down, the
    /// rows' one line 256 along — or, where they go strides, up to eight
    /// pixels of it. The groups between two strides take the pixels
    /// between.
    fn dispatch(&self) -> Dispatch {
        let along = (self.along[1] - self.along[0]) as u32;
        let lines = (self.lines[1] - self.lines[0]) as u32;
        let beside = if self.down { 8 } else { self.stride.min(8) };
        let (lines_a_group, between) =
            if self.down { (beside, self.stride) } else { (1, self.stride / beside) };
        let along_groups = along.div_ceil(THREADS / beside * self.stride) * between;
        let line_groups = lines.div_ceil(lines_a_group);
        Dispatch {
            from: self.from,
            to: self.to,
            words: self.words(),
            groups: if self.down {
                (line_groups, along_groups)
            } else {
                (along_groups, line_groups)
            },
        }
    }
}

/// What `blur` sums by, pass by pass: the rows' along it, then the columns'
/// down it — whether each goes down, its taps, and where in one list of
/// them all its weights begin ([`weighed`]).
fn ways(blur: &Blur) -> Vec<(bool, Taps, u32)> {
    let mut begins = 0;
    [(false, blur.across), (true, blur.down)]
        .into_iter()
        .flat_map(|(down, way)| taps_of(way).into_iter().map(move |taps| (down, taps)))
        .map(|(down, taps)| {
            let at = begins;
            begins += taps.weights.len() as u32;
            (down, taps, at)
        })
        .collect()
}

/// The weights of `ways`, one after another.
fn weighed(ways: &[(bool, Taps, u32)]) -> Vec<u32> {
    ways.iter().flat_map(|(_, taps, _)| taps.weights.iter().copied()).collect()
}

/// The passes putting rows `band` of `blur`'s rectangle by `ways`
/// ([`ways`]), each reading the plane the one before it put. The first
/// reads what is handed in, and the last puts what is handed out (`ends`).
///
/// A pass's plane holds what the next reads of it: along that one's way as
/// far as it reaches ([`read`]), across it what it puts itself — so across
/// its way a pass past the first reads no edge but its plane's own. Along
/// it, what it reads past is the picture as the passes before left it: a
/// spline laid over a picture with nothing past it, or its last pixel over
/// and over, reaches past it by its own reach, and past that the edge is as
/// it was; one mirrored or wrapped round is so still at the same edge.
fn passes(blur: &Blur, ways: &[(bool, Taps, u32)], band: [i32; 2], ends: [Held; 2]) -> Vec<Pass> {
    let [left, top, right, bottom] = blur.picture;
    let [put_left, _, put_right, _] = blur.puts;
    // The picture along each way, rows' then columns', as each pass finds it.
    let mut picture = [[left, right], [top, bottom]];
    let found: Vec<[[i32; 2]; 2]> = ways
        .iter()
        .map(|(down, taps, _)| {
            let found = picture;
            if matches!(blur.edge, Edge::Nothing | Edge::Repeat) {
                let along = &mut picture[usize::from(*down)];
                *along = grown(*along, taps.reach());
            }
            found
        })
        .collect();
    let mut puts = [[put_left, put_right], band];
    let mut to = ends[1];
    let mut passes: Vec<Pass> = Vec::with_capacity(ways.len());
    for (at, (down, taps, weights)) in ways.iter().enumerate().rev() {
        let way = usize::from(*down);
        let [along, lines] = [puts[way], puts[1 - way]];
        let (from, edge_along, edge_across) = if at == 0 {
            (ends[0], found[at][way], found[at][1 - way])
        } else {
            let (held, edge) = read(along, taps.reach(), found[at][way], blur.edge);
            puts[way] = held;
            let [[x0, x1], [y0, _]] = puts;
            (Held::Plane { x0, y0, width: (x1 - x0) as u32 }, edge, lines)
        };
        passes.push(Pass {
            down: *down,
            taps: taps.each_side(),
            stride: taps.stride,
            weights: *weights,
            along,
            lines,
            edge: blur.edge.word(),
            edge_along,
            edge_across,
            from,
            to,
        });
        to = from;
    }
    passes.reverse();
    passes
}

/// `span` and `reach` past it each side.
fn grown([first, end]: [i32; 2], reach: u32) -> [i32; 2] {
    [first - reach as i32, end + reach as i32]
}

/// What a pass reads of the `picture` along its way putting `span` by taps
/// reaching `reach` — and where its edge is, the edge it reads past it by.
///
/// The span and the reach past it each side, held to the picture — past it
/// the edge stands in, a line inside within the reach of it however it
/// mirrors, and nothing still reads its first or its last line. Save where
/// the `edge` wraps: the line it stands in for is the far side's, which a
/// band near the near side does not reach — so the plane holds the lines
/// past the picture, each as the pass before reads it there, as far as the
/// span reaches; or, where that is the picture or more, the picture's own,
/// the pass wrapping in it.
fn read(span: [i32; 2], reach: u32, picture: [i32; 2], edge: Edge) -> ([i32; 2], [i32; 2]) {
    let [first, end] = grown(span, reach);
    if edge == Edge::Wrap {
        let held = if end - first < picture[1] - picture[0] { [first, end] } else { picture };
        return (held, held);
    }
    let last = picture[1] - 1;
    ([first.clamp(picture[0], last), (end - 1).clamp(picture[0], last) + 1], picture)
}

/// The bytes the largest plane holds for `band` of `blur` going by `ways` —
/// none where one pass goes alone.
fn planes(blur: &Blur, ways: &[(bool, Taps, u32)], band: [i32; 2]) -> u64 {
    passes(blur, ways, band, [Held::Tiles; 2])
        .iter()
        .filter(|pass| matches!(pass.to, Held::Plane { .. }))
        .map(|pass| {
            let [along, lines] = [pass.along, pass.lines].map(|[first, end]| u64::from((end - first) as u32));
            along * lines * 8
        })
        .max()
        .unwrap_or(0)
}

/// The Gaussian's pass, compiled once.
pub(crate) struct Gaussian {
    pipeline: wgpu::ComputePipeline,
}

impl Gaussian {
    pub(crate) fn new(engine: &Engine) -> Self {
        Self {
            // What a thread reads of the window its workgroup wrote in the
            // same stretch, before the barrier it reads after (gaussian.wgsl).
            pipeline: compile_unzeroed(
                engine,
                &[],
                include_str!("gaussian.wgsl"),
                "gaussian_blur",
            ),
        }
    }

    /// `tiles` — what is handed in over `rect`, as `hands[0]` says —
    /// through `blur`: what it put over the same rectangle, as `hands[1]`
    /// says (`Hands`). Submits the work; the caller waits.
    pub(crate) fn run(
        &self,
        engine: &Engine,
        (tiles, rect, hands): (&wgpu::Buffer, TileRect, [Hands; 2]),
        blur: &Blur,
    ) -> Option<Lent> {
        self.run_in(engine, (tiles, rect, hands), blur, room(engine))
    }

    /// `run`, in bands whose plane a binding of `room` bytes holds
    /// ([`bands`]).
    fn run_in(
        &self,
        engine: &Engine,
        (tiles, rect, hands): (&wgpu::Buffer, TileRect, [Hands; 2]),
        blur: &Blur,
        room: u64,
    ) -> Option<Lent> {
        let ways = [blur.across, blur.down];
        if ways.iter().all(|way| way.reach == 0) {
            return fail("a blur of no reach changes no pixel — a plan leaves it out");
        }
        if let Some(way) = ways.iter().find(|way| way.reach > MOST_REACH) {
            return fail(format!("{way:?}: a way reaches {MOST_REACH} pixels at most"));
        }
        if let Some(way) = ways.iter().find(|way| way.reach > 0 && !(way.sigma > 0.0)) {
            return fail(format!("{way:?}: a way that reaches has a sigma"));
        }
        if ways.iter().any(|way| !way.sigma.is_finite()) {
            return fail(format!("{ways:?}: a sigma is a number"));
        }
        for (name, inside) in [("picture", blur.picture), ("rectangle put", blur.puts)] {
            if !rect.holds(inside) {
                return fail(format!("{inside:?}: the {name} is no rectangle inside {rect:?}"));
            }
        }
        let ways = self::ways(blur);
        let [_, top, _, bottom] = blur.puts;
        let fits = |band| planes(blur, &ways, band) <= room;
        let Some(bands) = bands([top, bottom], fits) else {
            let row = planes(blur, &ways, [top, top + 1]);
            return fail(format!("a band of one row holds {row} bytes, past a binding of {room}"));
        };
        let ends = hands.map(|hand| hand.held(rect));
        let dispatches: Vec<Dispatch> = bands
            .iter()
            .flat_map(|&band| passes(blur, &ways, band, ends))
            .map(|pass| pass.dispatch())
            .collect();
        let weights =
            words_buffer(engine, "gaussian weights", &weighed(&ways), wgpu::BufferUsages::STORAGE);
        let plane = bands.iter().map(|&band| planes(blur, &ways, band)).max().unwrap_or(0);
        run(engine, &self.pipeline, (tiles, rect, hands), (plane, room), &dispatches, (&[&weights], None))
    }
}
