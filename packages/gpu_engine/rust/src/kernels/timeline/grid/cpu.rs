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

const FILL_RECT: i32 = 1;
const HLINE: i32 = 2;
const VLINE: i32 = 3;
const GLYPH: i32 = 4;
const RRECT_FILL: i32 = 5;
const RRECT_RING: i32 = 6;
const GRIP: i32 = 7;

const ONE: i32 = 512;
const HALF: i32 = 256;

const W_ONE: u32 = 65535;

/// `width` × `height` pixels of `ops` over `background` (an RGBA word),
/// stored straight, red first — what the pass stores to an Rgba8Unorm tile.
/// The stream is one the pass takes (`GridTile`'s checks): an op it does
/// not know ends the stream here as there.
pub(crate) fn raster(width: u32, height: u32, background: u32, ops: &[i32], atlas: Atlas) -> Vec<u8> {
    let mut bytes = Vec::with_capacity((width * height * 4) as usize);
    for y in 0..height as i32 {
        for x in 0..width as i32 {
            bytes.extend_from_slice(&pixel_at(x, y, background, ops, atlas).to_le_bytes());
        }
    }
    bytes
}

fn pixel_at(x: i32, y: i32, background: u32, ops: &[i32], atlas: Atlas) -> u32 {
    let p = (x, y);
    let mut pixel = unpack8(background);
    let mut at = 0usize;
    while at < ops.len() {
        match ops[at] {
            FILL_RECT | HLINE => {
                let rgba = ops[at + 5] as u32;
                if inside(p, ops[at + 1], ops[at + 2], ops[at + 3], ops[at + 4]) {
                    pixel = laid(pixel, rgba, (rgba >> 24) * 257);
                }
                at += 6;
            }
            VLINE => {
                let rgba = ops[at + 5] as u32;
                if inside(p, ops[at + 1], ops[at + 2], ops[at + 4], ops[at + 3]) {
                    pixel = laid(pixel, rgba, (rgba >> 24) * 257);
                }
                at += 6;
            }
            GLYPH => {
                let rgba = ops[at + 7] as u32;
                let dest = (ops[at + 1], ops[at + 2]);
                let source = (ops[at + 3] + p.0 - dest.0, ops[at + 4] + p.1 - dest.1);
                if inside(p, dest.0, dest.1, ops[at + 5], ops[at + 6])
                    && source.0 >= 0
                    && source.1 >= 0
                    && source.0 < atlas.width as i32
                    && source.1 < atlas.height as i32
                {
                    let c = u32::from(atlas.bytes[(source.1 as u32 * atlas.width + source.0 as u32) as usize]);
                    pixel = laid(pixel, rgba, mul((rgba >> 24) * 257, c * 257));
                }
                at += 8;
            }
            RRECT_FILL => {
                let rgba = ops[at + 7] as u32;
                if ops[at + 3] > 0 && ops[at + 4] > 0 {
                    let c = coverage(&field_at(ops, at), p);
                    if c > 0 {
                        pixel = laid(pixel, rgba, covered(rgba, c));
                    }
                }
                at += 8;
            }
            RRECT_RING => {
                let rgba = ops[at + 9] as u32;
                let line = 2 * ops[at + 7];
                if ops[at + 3] > 0 && ops[at + 4] > 0 {
                    let outer = field_at(ops, at);
                    let mut c = coverage(&outer, p);
                    let hole = hole_of(&outer, line, ops[at + 8]);
                    if c > 0 && hole.half.0 > 0 && hole.half.1 > 0 {
                        c -= coverage(&hole, p);
                    }
                    if c > 0 {
                        pixel = laid(pixel, rgba, covered(rgba, c));
                    }
                }
                at += 10;
            }
            GRIP => {
                let rgba = ops[at + 8] as u32;
                if ops[at + 3] > 0 && ops[at + 4] > 0 {
                    let c = grip_coverage(ops, at, p);
                    if c > 0 {
                        pixel = laid(pixel, rgba, covered(rgba, c));
                    }
                }
                at += 9;
            }
            _ => break,
        }
    }
    pack8(pixel)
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

fn grip_coverage(ops: &[i32], at: usize, p: (i32, i32)) -> i32 {
    let x = 2 * ops[at + 1];
    let y = 2 * ops[at + 2];
    let w = 2 * ops[at + 3];
    let h = 2 * ops[at + 4];
    let radius = 2 * ops[at + 5];
    let bleed = 2 * ops[at + 6];
    let corner = ops[at + 7];
    let centre = (p.0 * ONE + HALF, p.1 * ONE + HALF);
    let u = if corner & 10 != 0 { x + w - centre.0 } else { centre.0 - x };
    let v = if corner & 12 != 0 { y + h - centre.1 } else { centre.1 - y };
    if u < -HALF || v < -HALF || u > w + HALF || v > h + HALF {
        return 0;
    }
    let legs = (HALF + u.min(v)).clamp(0, ONE);
    let longer = w.max(h) as u32;
    let shift = (31 - longer.leading_zeros() as i32 - 14).max(0) as u32;
    let (ws, hs) = (w as u32 >> shift, h as u32 >> shift);
    let side = (isqrt_round(ws * ws + hs * hs) << shift) as i32;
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

fn covered(rgba: u32, c: i32) -> u32 {
    (c as u32 * (rgba >> 24) * 257 + HALF as u32) >> 9
}

/// `isqrt.wgsl`'s `isqrt_round`: round(√n), digit by digit.
pub(crate) fn isqrt_round(n: u32) -> u32 {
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
