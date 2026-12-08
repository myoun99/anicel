//! A frame grid's tile drawn on the CPU: `grid.wgsl`'s op stream, pixel by
//! pixel, each op laid over the last by the blend family's normal composite
//! — the same integers, so the same bytes.
//!
//! 🗣️A CPU COPY OF A KERNEL'S FORMULA, AND KNOWN TO BE ONE (card a-fast-
//! vertical-timeline-scroll-paints-row-pictures-a-notch-behind-their-labels,
//! Q1 = 「블록 꼴의 래스터를 엔진의 CPU 한 벌로」 유저 2026-11-25 19:42 ·
//! Q2 = 「합성을 CPU 에 한 벌 더 두고, GPU 와 같은 바이트로 핀을 건다」
//! 유저 2026-11-26 02:1x). A block's paper, corners and grips must be drawn
//! in the frame that shows them — the row's stand-in while its tile is not
//! up (F-94), and the grips no tile holds — and the GPU's picture cannot be
//! had there; drawn twice, by Dart paths and by the shader, they differed at
//! the edges (④ on that card). So the shapes are drawn here, once, and the
//! normal composite and the integer root they lay by are spelled a second
//! time beside the GPU's (`blend.wgsl` · `isqrt.wgsl`) — held to the same
//! bytes over every input the pins can reach (tests.rs). The exception to
//! `kernels/mod.rs`'s rule is this file alone.
//!
//! Wide sums are i64 here, where `wide.wgsl` builds them of two words: both
//! are the exact sum, and the one division is taken only where it fits an
//! i32, as the shader's is.

/// The letters' atlas as the CPU holds it: a coverage byte a pixel, rows
/// top to bottom.
#[derive(Clone, Copy)]
pub(crate) struct Atlas<'a> {
    pub(crate) bytes: &'a [u8],
    pub(crate) width: u32,
    pub(crate) height: u32,
}

use super::{FILL_RECT, GLYPH, GRIP, HLINE, RRECT_FILL, RRECT_RING, VLINE};

const ONE: i32 = 512;
const HALF: i32 = 256;

const W_ONE: u32 = 65535;

/// The `width` × `height` pixels of `ops` from `(left, top)` over
/// `background` (an RGBA word), stored straight, red first — what the pass
/// stores to an Rgba8Unorm tile there: a tile is the window at (0, 0), and
/// a window from elsewhere is those pixels of it, a pixel's ops being its
/// own place's. The stream is one the pass takes (`GridTile`'s checks): an
/// op it does not know ends the stream here as there.
///
/// Op by op over the pixels each can reach ([`super::reach_of`]), where the
/// pass takes each pixel through its bin's ops: every pixel is still laid
/// its ops in the stream's order, and one past an op's reach is one it
/// covers none of — so the same bytes, without walking the whole stream at
/// every pixel.
pub(crate) fn raster(
    at: (i32, i32),
    width: u32,
    height: u32,
    background: u32,
    ops: &[i32],
    atlas: Atlas,
) -> Vec<u8> {
    let mut bytes = vec![0; (width * height * 4) as usize];
    raster_into(at, width, height, background, ops, atlas, &mut bytes, width as usize * 4);
    bytes
}

/// [`raster`]'s pixels written into `out`, a row every `stride` bytes from
/// its start — for a caller that holds the picture with room round it (the
/// stand-in's clear rim, [`super::drawn_on_cpu`]), so it is drawn where it
/// goes and not copied there. `out` holds the last row's pixels.
#[allow(clippy::too_many_arguments)]
pub(crate) fn raster_into(
    (left, top): (i32, i32),
    width: u32,
    height: u32,
    background: u32,
    ops: &[i32],
    atlas: Atlas,
    out: &mut [u8],
    stride: usize,
) {
    if width == 0 || height == 0 {
        return;
    }
    let (w, h) = (width as i32, height as i32);
    let (right, bottom) = (left.saturating_add(w), top.saturating_add(h));
    let mut plane = vec![unpack8(background); (width * height) as usize];
    let mut at = 0usize;
    while at < ops.len() {
        let Some((words, [x0, y0, x1, y1])) = super::reach_of(ops, at) else {
            break;
        };
        at += words;
        let (x0, x1) = (x0.max(left), x1.min(right));
        if x0 >= x1 {
            continue;
        }
        let op = Op::at(ops, at - words);
        let whole = op.wholly_covered();
        for y in y0.max(top)..y1.min(bottom) {
            let start = ((y - top) * w) as usize;
            let row = &mut plane[start..start + w as usize];
            // The row's run the box covers whole, laid as one — the rest
            // pixel by pixel.
            let run = whole.as_ref().and_then(|(inner, rgba, alpha)| Some((inner.on_row(y)?, rgba, alpha)));
            let (from, to) = match run {
                Some((columns, rgba, alpha)) => {
                    let from = (*columns.start()).clamp(x0, x1);
                    let to = (*columns.end() + 1).clamp(from, x1);
                    let run = &mut row[(from - left) as usize..(to - left) as usize];
                    if *alpha == W_ONE {
                        let cs = unpack8(*rgba);
                        run.fill([cs[0], cs[1], cs[2], W_ONE]);
                    } else {
                        for pixel in run {
                            *pixel = laid(*pixel, *rgba, *alpha);
                        }
                    }
                    (from, to)
                }
                _ => (x1, x1),
            };
            for x in (x0..from).chain(to..x1) {
                let pixel = &mut row[(x - left) as usize];
                *pixel = op.laid_over(*pixel, (x, y), atlas);
            }
        }
    }
    for (y, row) in plane.chunks_exact(width as usize).enumerate() {
        let line = &mut out[y * stride..y * stride + width as usize * 4];
        for (bytes, pixel) in line.chunks_exact_mut(4).zip(row) {
            bytes.copy_from_slice(&pack8(*pixel).to_le_bytes());
        }
    }
}

/// [`raster`]'s tile at (0, 0) with every pixel walked through the whole
/// stream, no reach asked — what the pass did till it took its pixels by
/// bins (F-658-Q3): what holds a reach to every pixel its op covers, the
/// pass and the CPU asking the one reach now.
#[cfg(test)]
pub(super) fn walked_whole(width: u32, height: u32, background: u32, ops: &[i32], atlas: Atlas) -> Vec<u8> {
    let mut bytes = Vec::with_capacity((width * height * 4) as usize);
    for y in 0..height as i32 {
        for x in 0..width as i32 {
            let mut pixel = unpack8(background);
            let mut at = 0;
            while let Some((words, _)) = (at < ops.len()).then(|| super::reach_of(ops, at)).flatten() {
                pixel = Op::at(ops, at).laid_over(pixel, (x, y), atlas);
                at += words;
            }
            bytes.extend_from_slice(&pack8(pixel).to_le_bytes());
        }
    }
    bytes
}

/// An op as its pixels read it: what `grid.wgsl` works out of its words at
/// every pixel, worked out once — a pixel reads the same numbers.
enum Op<'a> {
    Rect { at: (i32, i32, i32, i32), rgba: u32 },
    Glyph { ops: &'a [i32], rgba: u32 },
    Fill { field: Option<Field>, rgba: u32 },
    Ring { outer: Option<Field>, hole: Option<Field>, rgba: u32 },
    Grip { grip: Option<Grip>, rgba: u32 },
    Triangle { triangle: Option<Triangle>, rgba: u32 },
}

impl<'a> Op<'a> {
    fn at(ops: &'a [i32], at: usize) -> Self {
        let drawn = ops[at + 3] > 0 && ops[at + 4] > 0;
        match ops[at] {
            FILL_RECT | HLINE => Op::Rect {
                at: (ops[at + 1], ops[at + 2], ops[at + 3], ops[at + 4]),
                rgba: ops[at + 5] as u32,
            },
            VLINE => Op::Rect {
                at: (ops[at + 1], ops[at + 2], ops[at + 4], ops[at + 3]),
                rgba: ops[at + 5] as u32,
            },
            GLYPH => Op::Glyph {
                ops: &ops[at..at + 8],
                rgba: ops[at + 7] as u32,
            },
            RRECT_FILL => Op::Fill {
                field: drawn.then(|| field_at(ops, at)),
                rgba: ops[at + 7] as u32,
            },
            RRECT_RING => {
                let outer = drawn.then(|| field_at(ops, at));
                let hole = outer
                    .as_ref()
                    .map(|outer| hole_of(outer, 2 * ops[at + 7], ops[at + 8]))
                    .filter(|hole| hole.half.0 > 0 && hole.half.1 > 0);
                Op::Ring {
                    outer,
                    hole,
                    rgba: ops[at + 9] as u32,
                }
            }
            GRIP => Op::Grip {
                grip: drawn.then(|| Grip::at(ops, at)),
                rgba: ops[at + 8] as u32,
            },
            _ => Op::Triangle {
                triangle: drawn.then(|| Triangle::at(ops, at)),
                rgba: ops[at + 6] as u32,
            },
        }
    }

    /// Where a rounded box covers the whole of every pixel, and its colour
    /// and alpha there — what most of a block's paper is. A pixel centre
    /// half a pixel in from both sides, and its widest corner farther in
    /// from one of them, has `coverage` come to all of it whatever its
    /// corner: past that corner's straight edge on the one axis by no more
    /// than its radius less half a pixel, and inside on the other, its
    /// distance outside is at most that and inside it is none — or, inside
    /// both, it is inside by half a pixel less the radius. A cross: a band
    /// the box's whole width less half a pixel, and one its whole height.
    fn wholly_covered(&self) -> Option<(Inner, u32, u32)> {
        let Op::Fill { field: Some(field), rgba } = self else {
            return None;
        };
        let widest = field.radii.into_iter().max().unwrap_or(0);
        // The pixels whose centre p·512 + 256 lies within `reach` of
        // `centre` — none for a reach below nothing.
        let band = |centre: i32, reach: i32| {
            let first = (centre - reach - HALF + ONE - 1).div_euclid(ONE);
            first..=(centre + reach - HALF).div_euclid(ONE)
        };
        let inner = Inner {
            wide: band(field.centre.0, field.half.0 - HALF),
            narrow: band(field.centre.0, field.half.0 - widest - HALF),
            tall: band(field.centre.1, field.half.1 - HALF),
            short: band(field.centre.1, field.half.1 - widest - HALF),
        };
        Some((inner, *rgba, covered(*rgba, ONE)))
    }

    /// `pixel` at `p` with this op laid over it — `grid.wgsl`'s case for it.
    fn laid_over(&self, pixel: [u32; 4], p: (i32, i32), atlas: Atlas) -> [u32; 4] {
        let (rgba, c) = match self {
            Op::Rect { at: (x, y, w, h), rgba } => {
                if inside(p, *x, *y, *w, *h) {
                    return laid(pixel, *rgba, (rgba >> 24) * 257);
                }
                return pixel;
            }
            Op::Glyph { ops, rgba } => {
                let dest = (ops[1], ops[2]);
                let source = (ops[3] + p.0 - dest.0, ops[4] + p.1 - dest.1);
                if inside(p, dest.0, dest.1, ops[5], ops[6])
                    && source.0 >= 0
                    && source.1 >= 0
                    && source.0 < atlas.width as i32
                    && source.1 < atlas.height as i32
                {
                    let c = u32::from(atlas.bytes[(source.1 as u32 * atlas.width + source.0 as u32) as usize]);
                    return laid(pixel, *rgba, mul((rgba >> 24) * 257, c * 257));
                }
                return pixel;
            }
            Op::Fill { field, rgba } => (*rgba, field.as_ref().map_or(0, |field| coverage(field, p))),
            Op::Ring { outer, hole, rgba } => {
                let mut c = outer.as_ref().map_or(0, |outer| coverage(outer, p));
                if c > 0
                    && let Some(hole) = hole
                {
                    c -= coverage(hole, p);
                }
                (*rgba, c)
            }
            Op::Grip { grip, rgba } => (*rgba, grip.as_ref().map_or(0, |grip| grip.coverage(p))),
            Op::Triangle { triangle, rgba } => (*rgba, triangle.as_ref().map_or(0, |triangle| triangle.coverage(p))),
        };
        if c > 0 { laid(pixel, rgba, covered(rgba, c)) } else { pixel }
    }
}

/// The pixels a box covers whole ([`Op::wholly_covered`]): the `wide`
/// columns on the `short` rows, the `narrow` ones on the rest of the
/// `tall` ones.
struct Inner {
    wide: std::ops::RangeInclusive<i32>,
    narrow: std::ops::RangeInclusive<i32>,
    tall: std::ops::RangeInclusive<i32>,
    short: std::ops::RangeInclusive<i32>,
}

impl Inner {
    fn on_row(&self, y: i32) -> Option<&std::ops::RangeInclusive<i32>> {
        if self.short.contains(&y) {
            Some(&self.wide)
        } else if self.tall.contains(&y) {
            Some(&self.narrow)
        } else {
            None
        }
    }
}

fn inside(p: (i32, i32), x: i32, y: i32, w: i32, h: i32) -> bool {
    p.0 >= x && p.1 >= y && p.0 < x + w && p.1 < y + h
}

/// A rounded box in q9: centre, halves, corner radii (top left, top right,
/// bottom left, bottom right).
struct Field {
    centre: (i32, i32),
    half: (i32, i32),
    radii: [i32; 4],
}

fn field_at(ops: &[i32], at: usize) -> Field {
    let (x, y, w, h) = (ops[at + 1], ops[at + 2], ops[at + 3], ops[at + 4]);
    let radius = (2 * ops[at + 5]).min(w.min(h));
    let mask = ops[at + 6];
    let mut radii = [0; 4];
    for (i, r) in radii.iter_mut().enumerate() {
        if mask & (1 << i) != 0 {
            *r = radius;
        }
    }
    Field {
        centre: (2 * x + w, 2 * y + h),
        half: (w, h),
        radii,
    }
}

fn hole_of(outer: &Field, line: i32, open: i32) -> Field {
    let past = line + 2 * ONE;
    let side = |bit: i32| if open & bit != 0 { -past } else { line };
    let low = (
        outer.centre.0 - outer.half.0 + side(1),
        outer.centre.1 - outer.half.1 + side(2),
    );
    let high = (
        outer.centre.0 + outer.half.0 - side(4),
        outer.centre.1 + outer.half.1 - side(8),
    );
    let half = ((high.0 - low.0) / 2, (high.1 - low.1) / 2);
    Field {
        centre: (low.0 + half.0, low.1 + half.1),
        half,
        radii: outer.radii.map(|r| (r - line).max(0)),
    }
}

fn coverage(f: &Field, p: (i32, i32)) -> i32 {
    let offset = (p.0 * ONE + HALF - f.centre.0, p.1 * ONE + HALF - f.centre.1);
    let radius = match (offset.0 < 0, offset.1 < 0) {
        (true, true) => f.radii[0],
        (true, false) => f.radii[2],
        (false, true) => f.radii[1],
        (false, false) => f.radii[3],
    };
    let reach = (offset.0.abs() - (f.half.0 - radius), offset.1.abs() - (f.half.1 - radius));
    let past = (reach.0.max(0), reach.1.max(0));
    if past.0 > radius + HALF || past.1 > radius + HALF {
        return 0;
    }
    let square = (past.0 as u32 * past.0 as u32, past.1 as u32 * past.1 as u32);
    let outside = isqrt_round(square.0 + square.1) as i32;
    let within = reach.0.max(reach.1).min(0);
    (HALF - (outside + within - radius)).clamp(0, ONE)
}

/// A grip's words in q9, and its far side's length — the same at every
/// pixel it reaches.
struct Grip {
    x: i32,
    y: i32,
    w: i32,
    h: i32,
    radius: i32,
    bleed: i32,
    corner: i32,
    side: i32,
}

impl Grip {
    fn at(ops: &[i32], at: usize) -> Self {
        let (w, h) = (2 * ops[at + 3], 2 * ops[at + 4]);
        let longer = w.max(h) as u32;
        let shift = (31 - longer.leading_zeros() as i32 - 14).max(0) as u32;
        let (ws, hs) = (w as u32 >> shift, h as u32 >> shift);
        Grip {
            x: 2 * ops[at + 1],
            y: 2 * ops[at + 2],
            w,
            h,
            radius: 2 * ops[at + 5],
            bleed: 2 * ops[at + 6],
            corner: ops[at + 7],
            side: (isqrt_round(ws * ws + hs * hs) << shift) as i32,
        }
    }

    fn coverage(&self, p: (i32, i32)) -> i32 {
        let Grip { x, y, w, h, radius, bleed, corner, side } = *self;
        let centre = (p.0 * ONE + HALF, p.1 * ONE + HALF);
        let u = if corner & 10 != 0 { x + w - centre.0 } else { centre.0 - x };
        let v = if corner & 12 != 0 { y + h - centre.1 } else { centre.1 - y };
        if u < -HALF || v < -HALF || u > w + HALF || v > h + HALF {
            return 0;
        }
        let legs = (HALF + u.min(v)).clamp(0, ONE);
        let sum = i64::from(h) * i64::from(u) + i64::from(w) * i64::from(v - h);
        let reach = i64::from(HALF * side);
        let far = if sum >= reach {
            0
        } else if sum <= -reach {
            ONE
        } else {
            (HALF - sum as i32 / side).clamp(0, ONE)
        };
        let past = ((radius - u).max(0), (radius - v).max(0));
        let mut cut = ONE;
        if past.0 > 0 && past.1 > 0 {
            let square = (past.0 as u32 * past.0 as u32, past.1 as u32 * past.1 as u32);
            let beyond = isqrt_round(square.0 + square.1) as i32 - (radius + bleed);
            cut = (HALF - beyond).clamp(0, ONE);
        }
        legs.min(far.min(cut))
    }
}

/// A triangle ring's words in q9, its slant side's length, and how far its
/// sums are shifted down — the same at every pixel it reaches.
struct Triangle {
    x: i32,
    y: i32,
    h: i32,
    half: i32,
    line: i32,
    length: i32,
    shift: u32,
}

impl Triangle {
    fn at(ops: &[i32], at: usize) -> Self {
        let (half, h, line) = (ops[at + 3], 2 * ops[at + 4], 2 * ops[at + 5]);
        let longer = half.max(h) as u32;
        let shift = (31 - longer.leading_zeros() as i32 - 14).max(0) as u32;
        let (hs, ws) = (h as u32 >> shift, half as u32 >> shift);
        let side = (isqrt_round(hs * hs + ws * ws) << shift) as i32;
        let index = |n: i32| 31 - (n as u32).leading_zeros() as i32;
        let down = (index(HALF + line) + index(side) + 2 - 30).max(0) as u32;
        Triangle {
            x: 2 * ops[at + 1],
            y: 2 * ops[at + 2],
            h,
            half,
            line,
            length: side >> down,
            shift: down,
        }
    }

    fn coverage(&self, p: (i32, i32)) -> i32 {
        let Triangle { x, y, h, half, line, length, shift } = *self;
        let centre = (p.0 * ONE + HALF, p.1 * ONE + HALF);
        let u = (centre.0 - (x + half)).abs();
        let v = y + h - centre.1;
        if v < -HALF || v > h + HALF || u > half + HALF {
            return 0;
        }
        let sum = (i64::from(h) * i64::from(u) + i64::from(half) * i64::from(v - h)) >> shift;
        let reach = i64::from((HALF + line) * length);
        let (slant, slant_in) = if sum <= -reach {
            (ONE, ONE)
        } else if sum < reach {
            let past = sum as i32 / length;
            ((HALF - past).clamp(0, ONE), (HALF - past - line).clamp(0, ONE))
        } else {
            (0, 0)
        };
        let foot = (HALF + v).clamp(0, ONE);
        let foot_in = (HALF + v - line).clamp(0, ONE);
        foot.min(slant) - foot_in.min(slant_in)
    }
}

fn covered(rgba: u32, c: i32) -> u32 {
    (c as u32 * (rgba >> 24) * 257 + HALF as u32) >> 9
}

/// `isqrt.wgsl`'s `isqrt_round`: round(√n), digit by digit.
pub(crate) fn isqrt_round(n: u32) -> u32 {
    // A pixel inside a box asks the root of none, most of them.
    if n == 0 {
        return 0;
    }
    let mut rest = n;
    let mut root = 0u32;
    let mut bit = 1u32 << 30;
    while bit > rest {
        bit >>= 2;
    }
    while bit != 0 {
        if rest >= root + bit {
            rest -= root + bit;
            root = (root >> 1) + bit;
        } else {
            root >>= 1;
        }
        bit >>= 2;
    }
    if rest > root { root + 1 } else { root }
}

/// `blend.wgsl`'s `blend_mul`: round(a·b / 65535).
pub(crate) fn mul(a: u32, b: u32) -> u32 {
    let t = a * b + 32768;
    (t + (t >> 16)) >> 16
}

/// `blend.wgsl`'s `blend_unpack8`.
pub(crate) fn unpack8(texel: u32) -> [u32; 4] {
    [texel & 0xff, (texel >> 8) & 0xff, (texel >> 16) & 0xff, texel >> 24].map(|c| c * 257)
}

/// `blend.wgsl`'s `blend_pack8`.
pub(crate) fn pack8(pixel: [u32; 4]) -> u32 {
    let to8 = |w: u32| (w + 128) / 257;
    let a = to8(pixel[3]);
    if a == 0 {
        return 0;
    }
    to8(pixel[0]) | to8(pixel[1]) << 8 | to8(pixel[2]) << 16 | a << 24
}

/// `laid.wgsl`'s `laid` — `blend_composite(BLEND_NORMAL, …)`: straight
/// `rgba` at the 16-bit `alpha` over `under`.
pub(crate) fn laid(under: [u32; 4], rgba: u32, alpha: u32) -> [u32; 4] {
    let cs = unpack8(rgba);
    // What the sums come to at the two ends, taken as they come to it: all
    // of the source is its own colour, none of it leaves what was under
    // (and nothing under nothing). Most of a tile's pixels are laid by one
    // or the other — a block's paper inside its edges.
    if alpha == W_ONE {
        return [cs[0], cs[1], cs[2], W_ONE];
    }
    if alpha == 0 {
        return if under[3] == 0 { [0; 4] } else { under };
    }
    let (a_s, a_d) = (alpha, under[3]);
    let a_o = a_s + mul(a_d, W_ONE - a_s);
    if a_o == 0 {
        return [0; 4];
    }
    let below = a_o - a_s;
    let own = mul(a_s, W_ONE - a_d);
    let both = a_s - own;
    let over = |s: u32, d: u32| ((own * s + below * d + both * s + a_o / 2) / a_o).min(W_ONE);
    [over(cs[0], under[0]), over(cs[1], under[1]), over(cs[2], under[2]), a_o]
}
