//! The picture of a mask drawn on a row — AE's mask: how much of each pixel
//! its shape covers, its outline moved out or in (Mask Expansion), white
//! with the coverage its alpha, as the tiles a row's picture is made of
//! (plate.wgsl). What cuts by it — its mode, inverted or not, at its
//! opacity — is the executor's, which lays a picture and cuts one by
//! another already.
//!
//! The shape is a ring of points on the canvas, the even-odd rule saying
//! what is in it as it says for a selection (region.rs, whose fold lays
//! it). Only the tiles its outline passes through are made: one all in is
//! white whole and one all out holds nothing, whatever the shape
//! ([`TileKind`]), and the app lays one white tile for every one all in.

#[cfg(test)]
#[path = "plate_tests.rs"]
mod tests;

use super::MaskBox;
use super::region::{Combine, Operand, RegionMask, Step};
use crate::device::Engine;
use crate::kernels::composite::{TILE, TILE_BYTES};
use crate::kernels::effects::blur::TileRect;
use crate::kernels::shared::{Encoded, WIDE_WGSL, encode, fits, pipeline, plane, whole, words_buffer};

/// plate.wgsl's workgroup side.
const GROUP: u32 = 8;
/// How far from the canvas's origin a point is read, in pixels: as far as
/// a selection's is (region.rs's `REACH`). One past it is read there.
const REACH: f64 = 32767.0;
/// The same in tiles: the grid's square a shape is made in.
const TILES: i32 = 256;
/// How far, in pixels, a tile's middle is from its corners, and a hair.
const TO_A_CORNER: f64 = 90.51;

/// What a tile of a shape's picture holds.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum TileKind {
    /// None of it is covered.
    Nothing = 0,
    /// Its outline may pass through: its pixels are made.
    Part = 1,
    /// All of it is.
    Whole = 2,
}

/// A shape laid out over the grid: the tiles that may hold any of it, row
/// by row of `rect`, what each holds, and the edges of each that is made
/// ([`TileKind::Part`]).
pub struct MaskPlate {
    ring: Vec<[f64; 2]>,
    /// How far its outline is moved out, 256ths of a pixel; in, below 0.
    expansion: i32,
    pub(crate) rect: TileRect,
    pub(crate) kinds: Vec<TileKind>,
    /// The edges its pixels can lie nearest to, of each tile of `rect`.
    edges: Vec<Vec<Edge>>,
}

/// A straight piece of an outline: where it starts, which way it goes and
/// how far.
#[derive(Clone, Copy)]
struct Edge {
    from: [f64; 2],
    way: [f64; 2],
    length: f64,
}

impl Edge {
    /// From `from` to `to` — none where they are one point.
    fn between(from: [f64; 2], to: [f64; 2]) -> Option<Self> {
        let (dx, dy) = (to[0] - from[0], to[1] - from[1]);
        let length = (dx * dx + dy * dy).sqrt();
        (length > 0.0).then(|| Edge { from, way: [dx / length, dy / length], length })
    }

    /// How far off its line `at` lies, and how far along it.
    fn lies(&self, at: [f64; 2]) -> (f64, f64) {
        let (x, y) = (at[0] - self.from[0], at[1] - self.from[1]);
        (y * self.way[0] - x * self.way[1], x * self.way[0] + y * self.way[1])
    }

    /// How far `at` is from it.
    fn distance(&self, at: [f64; 2]) -> f64 {
        let (off, along) = self.lies(at);
        let beyond = (-along).max(along - self.length).max(0.0);
        (off * off + beyond * beyond).sqrt()
    }

    /// Whether any of it lies `reach` or less, each way, from the tile
    /// whose middle is `middle`.
    fn meets(&self, middle: [f64; 2], reach: f64) -> bool {
        let half = f64::from(TILE) / 2.0 + reach;
        // The stretch of it between the tile's sides, each way: cut at
        // both, it is empty where it meets none of the tile.
        let (mut from, mut to) = (0.0f64, self.length);
        for axis in [0, 1] {
            let (at, way) = (self.from[axis] - middle[axis], self.way[axis]);
            if way == 0.0 {
                if at.abs() > half {
                    return false;
                }
                continue;
            }
            let (one, other) = ((-half - at) / way, (half - at) / way);
            from = from.max(one.min(other));
            to = to.min(one.max(other));
        }
        from <= to
    }

    /// plate.wgsl's `PlateEdge` for the tile whose first pixel's middle is
    /// `first`.
    fn words(&self, first: [f64; 2]) -> [u32; 8] {
        let (off, along) = self.lies(first);
        let off_unit = |value: f64| (value * 65536.0).round() as i32;
        let along_unit = |value: f64| (value * 16384.0).round() as i32;
        [
            off_unit(off),
            off_unit(-self.way[1]),
            off_unit(self.way[0]),
            along_unit(along),
            along_unit(self.way[0]),
            along_unit(self.way[1]),
            along_unit(self.length),
            0,
        ]
        .map(i32::cast_unsigned)
    }
}

impl MaskPlate {
    /// The shape `ring` draws, its outline moved out `expansion` 256ths of
    /// a pixel, over the tiles of `within` it can cover — none where it
    /// covers none of them, or is no shape: no edge, or a point that is no
    /// number.
    pub(crate) fn laid(ring: &[[f64; 2]], expansion: i32, within: TileRect) -> Option<Self> {
        if ring.iter().flatten().any(|value| !value.is_finite()) {
            return None;
        }
        // As the bits are folded (region.rs): in 256ths of a pixel.
        let held = |value: f64| (value.clamp(-REACH, REACH) * 256.0).round() / 256.0;
        let ring: Vec<[f64; 2]> = ring.iter().map(|&[x, y]| [held(x), held(y)]).collect();
        let edges: Vec<Edge> = (0..ring.len())
            .filter_map(|at| Edge::between(ring[(at + ring.len() - 1) % ring.len()], ring[at]))
            .collect();
        let moved = f64::from(expansion) / 256.0;
        let rect = tiles_reached(&ring, moved.max(0.0) + 1.0, within)?;
        if edges.is_empty() {
            return None;
        }
        let (kinds, edges) = sorted(rect, &ring, &edges, moved);
        kinds
            .iter()
            .any(|&kind| kind != TileKind::Nothing)
            .then_some(MaskPlate { ring, expansion, rect, kinds, edges })
    }

    /// What the GPU is told to draw its tiles at `tiles` — places in its
    /// `rect` —, one after another.
    pub(crate) fn pass_over(&self, tiles: &[usize]) -> PlatePass {
        let TileRect { x0, y0, columns, rows } = self.rect;
        let mut words = Vec::with_capacity(tiles.len() * 4);
        let mut edges: Vec<u32> = Vec::new();
        for &index in tiles {
            let (across, down) = (index as u32 % columns, index as u32 / columns);
            let first = [x0 + across as i32, y0 + down as i32].map(|at| f64::from(at) * f64::from(TILE) + 0.5);
            let told = &self.edges[index];
            words.extend([across * TILE, down * TILE, edges.len() as u32 / 8, told.len() as u32]);
            edges.extend(told.iter().flat_map(|edge| edge.words(first)));
        }
        PlatePass {
            ring: self.ring.clone(),
            expansion: self.expansion,
            at: (x0 * TILE as i32, y0 * TILE as i32),
            size: MaskBox { width: columns * TILE, height: rows * TILE },
            tiles: words,
            edges,
        }
    }
}

/// Tiles of a shape's picture as the GPU is told them: the shape, its
/// outline moved, the box its bits are folded over, and plate.wgsl's
/// `PlateTile`s and `PlateEdge`s.
pub(crate) struct PlatePass {
    ring: Vec<[f64; 2]>,
    expansion: i32,
    at: (i32, i32),
    size: MaskBox,
    tiles: Vec<u32>,
    edges: Vec<u32>,
}

/// The tiles of `within` that lie `reach` pixels or less from the box
/// `ring` fills.
fn tiles_reached(ring: &[[f64; 2]], reach: f64, within: TileRect) -> Option<TileRect> {
    let side = f64::from(TILE);
    let span = |axis: usize, from: i32, count: u32| {
        let of = ring.iter().map(|point| point[axis]);
        let low = of.clone().fold(f64::INFINITY, f64::min);
        let high = of.fold(f64::NEG_INFINITY, f64::max);
        let first = (((low - reach) / side).floor() as i32).max(from).max(-TILES);
        let end = (((high + reach) / side).ceil() as i32).min(from + count as i32).min(TILES);
        (first < end).then(|| (first, (end - first) as u32))
    };
    let (x0, columns) = span(0, within.x0, within.columns)?;
    let (y0, rows) = span(1, within.y0, within.rows)?;
    Some(TileRect { x0, y0, columns, rows })
}

/// An edge near a tile: how far it lies from the tile's middle, and whether
/// it meets the tile itself.
#[derive(Clone, Copy)]
struct Near {
    edge: Edge,
    distance: f64,
    in_it: bool,
}

/// What each tile of `rect` holds of the shape `ring`, moved out `moved`
/// pixels, and the edges of it each that is made is told: the ones that can
/// be nearest to a pixel of the tile and near enough to part-cover it.
fn sorted(rect: TileRect, ring: &[[f64; 2]], edges: &[Edge], moved: f64) -> (Vec<TileKind>, Vec<Vec<Edge>>) {
    let (columns, rows) = (rect.columns as usize, rect.rows as usize);
    let side = f64::from(TILE);
    let middle = |index: usize| {
        let (across, down) = ((index % columns) as f64, (index / columns) as f64);
        [(f64::from(rect.x0) + across + 0.5) * side, (f64::from(rect.y0) + down + 0.5) * side]
    };
    // A pixel farther from every edge than the outline is moved, and one
    // more, is covered whole or not at all.
    let reach = moved.abs() + 1.0;
    let mut near: Vec<Vec<Near>> = vec![Vec::new(); columns * rows];
    for &edge in edges {
        let to = [0, 1].map(|axis| edge.from[axis] + edge.way[axis] * edge.length);
        let span = |axis: usize, first: i32, count: usize| {
            let (low, high) = (edge.from[axis].min(to[axis]) - reach, edge.from[axis].max(to[axis]) + reach);
            let at = |value: f64| (value / side - f64::from(first)).floor().clamp(0.0, count as f64) as usize;
            at(low)..(at(high) + 1).min(count)
        };
        for down in span(1, rect.y0, rows) {
            for across in span(0, rect.x0, columns) {
                let index = down * columns + across;
                let middle = middle(index);
                let distance = edge.distance(middle);
                if distance <= reach + TO_A_CORNER && edge.meets(middle, reach) {
                    near[index].push(Near { edge, distance, in_it: edge.meets(middle, 0.0) });
                }
            }
        }
    }
    let inside = middles_inside(rect, ring);
    let mut kinds = Vec::with_capacity(near.len());
    let mut told = Vec::with_capacity(near.len());
    for (near, inside) in near.into_iter().zip(inside) {
        let kind = kind_of(&near, inside, moved);
        let nearest = nearest(&near);
        kinds.push(kind);
        told.push(match kind {
            // An edge farther from the middle than the nearest one by the
            // tile's width is the nearest to none of its pixels.
            TileKind::Part => near
                .into_iter()
                .filter(|near| near.distance <= nearest + 2.0 * TO_A_CORNER)
                .map(|near| near.edge)
                .collect(),
            _ => Vec::new(),
        });
    }
    (kinds, told)
}

/// How far the nearest of `near` lies from their tile's middle.
fn nearest(near: &[Near]) -> f64 {
    near.iter().fold(f64::INFINITY, |least, near| least.min(near.distance))
}

/// What a tile holds whose middle is `inside` the outline or not, `near`
/// its edges a pixel of the tile may be part-covered by, the outline moved
/// out `moved`.
fn kind_of(near: &[Near], inside: bool, moved: f64) -> TileKind {
    if near.is_empty() {
        return if inside { TileKind::Whole } else { TileKind::Nothing };
    }
    // How deep in the outline its pixels lie, at the least and the most: all
    // of it is on its middle's side where the outline passes through none.
    let nearest = nearest(near);
    let (close, far) = ((nearest - TO_A_CORNER).max(0.0), nearest + TO_A_CORNER);
    let (least, most) = match (near.iter().any(|near| near.in_it), inside) {
        (true, _) => (-far, far),
        (false, true) => (close, far),
        (false, false) => (-far, -close),
    };
    if least + moved >= 0.5 {
        TileKind::Whole
    } else if most + moved <= -0.5 {
        TileKind::Nothing
    } else {
        TileKind::Part
    }
}

/// Whether the middle of each tile of `rect` is in the shape `ring`, by the
/// even-odd rule, as the bits hold it (region.wgsl).
fn middles_inside(rect: TileRect, ring: &[[f64; 2]]) -> Vec<bool> {
    let side = f64::from(TILE);
    let mut inside = Vec::with_capacity((rect.columns * rect.rows) as usize);
    for down in 0..rect.rows {
        let y = (f64::from(rect.y0) + f64::from(down) + 0.5) * side;
        let crossings: Vec<f64> = (0..ring.len())
            .filter_map(|at| {
                let ([ax, ay], [bx, by]) = (ring[at], ring[(at + ring.len() - 1) % ring.len()]);
                ((ay > y) != (by > y)).then(|| ax + (bx - ax) * (y - ay) / (by - ay))
            })
            .collect();
        for across in 0..rect.columns {
            let x = (f64::from(rect.x0) + f64::from(across) + 0.5) * side;
            inside.push(crossings.iter().filter(|&&crossing| crossing > x).count() % 2 == 1);
        }
    }
    inside
}

/// The plate's pass, compiled once.
pub(crate) struct MaskPlates {
    pass: wgpu::ComputePipeline,
}

impl MaskPlates {
    pub(crate) fn new(engine: &Engine) -> Self {
        let source = [WIDE_WGSL, include_str!("plate.wgsl")];
        Self { pass: pipeline(engine, &source, "mask_plate") }
    }

    /// The pixels of the tiles `told`, tile after tile, straight RGBA8, the
    /// shape's bits folded by `region`. Submits the work; the caller waits.
    pub(crate) fn drawn(&self, engine: &Engine, region: &RegionMask, told: &PlatePass) -> Option<wgpu::Buffer> {
        let count = told.tiles.len() as u64 / 4;
        let bytes = count * TILE_BYTES;
        let across = TILE / GROUP;
        let held = [bytes, told.tiles.len() as u64 * 4, told.edges.len() as u64 * 4];
        fits(engine, &held, std::iter::once((across, count as u32)))?;
        let shape = [Step { combine: Combine::Replace, operand: Operand::Copies(vec![told.ring.clone()]) }];
        let folded = region.folded(engine, &shape, told.at, told.size)?;
        let out = plane(engine, "mask plate", bytes);
        let head = [folded.stride, told.expansion.cast_unsigned(), 0, 0];
        let head = &words_buffer(engine, "mask plate", &head, wgpu::BufferUsages::UNIFORM);
        let storage = wgpu::BufferUsages::STORAGE;
        let tiles = &words_buffer(engine, "mask plate tiles", &told.tiles, storage);
        let edges = &words_buffer(engine, "mask plate edges", &told.edges, storage);
        let bound = [(0, head), (1, tiles), (2, edges), (3, &folded.plane), (4, &out)];
        let groups = (across, across, count as u32);
        encode(engine, &[Encoded { pipeline: &self.pass, bound: whole(&bound), groups }]);
        Some(out)
    }
}
