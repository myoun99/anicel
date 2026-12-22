//! The stamp path (gpu-canonical-store stage 5 and 11-06 05:35): a stamp
//! dab's pixels as the tiles of a stroke row — what the executor lays on
//! the cel (R28), at the row's opacity, in its mode and under its mask.
//! stamp.wgsl has why nothing else is needed to land one: R10's stamp
//! composite is that laying. A stamp is made of
//! - a mask in a paint: a fill's colour stamp (`_colorStampDab`), and a
//!   selection's erase (`selectionEraseDab`, 「⛔ONE ERASE」) — its mask's
//!   bytes for an alpha under a colour the eraser never reads, laid by the
//!   eraser;
//! - or a picture, a box of straight RGBA8 at a place: a lift's
//!   (cel_pixel/lift.rs) landing where it moved, or a warp's window
//!   (kernels/warp — `transformStampDab` · `carryStampDab` · the quad's and
//!   the mesh's).
//!
//! The row is every tile the box meets. The app cuts a fill into pieces of
//! the tiles it covers (`_runsOf`) for its CPU's sake; here a tile it
//! covers none of is laid as nothing, and the write path keeps the cel's
//! tile there (`kernels/write`) — knowing which tiles those are before the
//! plan is made would wait for the GPU to say. The app clips a landing to
//! the pasteboard's wall: a picture says what the wall left of it (`within`),
//! a mask's box is made to it. ⛔Not the plan's extent, which cuts every row:
//! a cel laid past the wall (`laidBounds`) keeps what lies there.
//!
//! Under a gradient (I-160, `_gradientRgba`) each pixel is the gradient's
//! colour at its centre instead: this file turns the gradient's ends into
//! the integers stamp.wgsl reads — the one place they become integers —,
//! and makes its stops.

#[cfg(test)]
#[path = "stamp_tests.rs"]
pub(crate) mod tests;


use std::ops::Range;

use super::landing::{self, Asked, Finished, Laid, Landed, Over};
use crate::device::{Encoding, Engine};
use crate::fail;
use crate::kernels::composite::{Composite, TILE, TILE_BYTES, TileSet};
use crate::kernels::mask::{BYTE_WGSL, Mask};
use crate::kernels::mesh::{MeshGrid, MeshOwners};
use crate::kernels::pool::{Cel, Pool};
use crate::kernels::shared::{
    Encoded, PREMULTIPLY_WGSL, ResampleMap, ResampleMode, TILE_WGSL, WIDE_WGSL, encode_on,
    pipeline, plane, room, rows_a_binding, tiles_a_page, whole, words_bound, words_buffer,
};
use crate::kernels::warp::{Boxed, Warp, Window};
use crate::kernels::write::Write;

/// The stops a gradient is looked up in: four to each level a channel
/// takes — the count the app looked its gradient up in, when it painted
/// one (↩️till 2026-11-15).
const STOPS: i32 = 1024;
/// How far from the canvas's corner a gradient's ends and a graded mask's
/// box may lie, in pixels: a pixel's offset from an end in 1/256 px is then
/// an i32, and stamp.wgsl's sums of two products of them stay under 2^62.
const GRADED_REACH: f64 = 65536.0;
const LINE: u32 = 1;
const CIRCLE: u32 = 2;

/// What a stamp is made of: `mask` in `paint` — a pixel the mask covers at
/// all wholly where `whole` (no feather was asked for: the app's
/// `takeWholePixels`, the erase the twin of the lift's gather), else its
/// byte for an alpha —, or `picture` at `at`.
pub(crate) enum Source<'a> {
    Mask {
        mask: &'a Mask<'a>,
        paint: &'a Paint<'a>,
        whole: bool,
    },
    Picture {
        picture: &'a Boxed<'a>,
        at: (i32, i32),
        /// What of the canvas it lands on — [left, top, right, bottom).
        within: [i32; 4],
    },
}

/// What a stamp lays under its mask: a colour (red, green, blue), or a
/// gradient's colour at each pixel.
pub(crate) enum Paint<'a> {
    Colour([u8; 3]),
    Gradient(&'a Gradient),
}

/// A fill's gradient (`FillGradient`), in canvas pixels: `start` at
/// `from`, `end` at `to` and past it — and, along a line, `start` behind
/// `from` —, each straight RGBA.
pub(crate) struct Gradient {
    pub(crate) shape: Shape,
    pub(crate) from: (f64, f64),
    pub(crate) to: (f64, f64),
    pub(crate) start: [u8; 4],
    pub(crate) end: [u8; 4],
}

/// `FillGradientShape` (유저 I-160-Q4 「직선 + 원형」).
#[derive(Clone, Copy)]
pub(crate) enum Shape {
    Line,
    Circle,
}

/// A stamp: its pages, each holding tiles of it slot after slot, and its
/// tiles on the canvas's grid at their pages and slots.
pub(crate) struct Stamped {
    pub(crate) pages: Vec<wgpu::Buffer>,
    pub(crate) set: TileSet,
}

/// stamp.wgsl's passes, compiled once.
pub(crate) struct Stamps {
    colour: wgpu::ComputePipeline,
    graded: wgpu::ComputePipeline,
    picture: wgpu::ComputePipeline,
}

/// What a stamp's pass reads: where its box lies, the box's words and the
/// pass that reads them, and the words past the tiles' (stamp.wgsl's
/// `Stamp` from `colour` on).
struct Read<'a> {
    at: (i32, i32),
    size: (u32, u32),
    stride: u32,
    given: &'a wgpu::Buffer,
    pipeline: &'a wgpu::ComputePipeline,
    rest: [u32; 8],
    stops: Option<wgpu::Buffer>,
}

/// Of a [`Read`]'s `rest`, stamp.wgsl's `origin`: the word of `given`'s
/// binding the box's first pixel is.
const ORIGIN: usize = 7;

impl Read<'_> {
    /// The rows of `given` the tiles `tiles` of `set` meet — the box's,
    /// those tiles' rows on the canvas — as one binding, and the word it
    /// begins on.
    fn rows_bound(
        &self,
        set: &TileSet,
        tiles: Range<usize>,
        step: u64,
    ) -> (wgpu::BindingResource<'_>, u64) {
        let columns = set.columns as usize;
        let canvas_row = |tile_row: usize| (set.y0 + tile_row as i32) * TILE as i32;
        let box_row = |y: i32| (y - self.at.1).clamp(0, self.size.1 as i32) as u64;
        let top = box_row(canvas_row(tiles.start / columns));
        let bottom = box_row(canvas_row((tiles.end - 1) / columns + 1));
        let (origin, stride) = (u64::from(self.rest[ORIGIN]), u64::from(self.stride));
        words_bound(self.given, origin + top * stride..origin + bottom * stride, step)
    }
}

/// The most tiles a page of `columns` tiles a row takes whose pixel rows
/// one binding holds, `rows` of them, wherever the page starts: a page
/// begun at a row's last tile reaches a row further than its count of
/// rows.
fn tiles_within(rows: u64, columns: u32) -> Option<usize> {
    match rows / u64::from(TILE) {
        0 => fail(format!("a row of tiles exceeds a binding of {rows} rows")),
        1 => Some(1),
        tile_rows => {
            let held = (tile_rows - 1).saturating_mul(u64::from(columns)).saturating_add(1);
            Some(usize::try_from(held).unwrap_or(usize::MAX))
        }
    }
}

impl Stamps {
    pub(crate) fn new(engine: &Engine) -> Self {
        let sources = [
            TILE_WGSL,
            WIDE_WGSL,
            PREMULTIPLY_WGSL,
            BYTE_WGSL,
            include_str!("stamp.wgsl"),
        ];
        Self {
            colour: pipeline(engine, &sources, "stamp_colour"),
            graded: pipeline(engine, &sources, "stamp_graded"),
            picture: pipeline(engine, &sources, "stamp_picture"),
        }
    }

    /// `source` — on the canvas — as the tiles of a row, on pages the plan
    /// will hold from its `first_page` on. Submits the work; the caller
    /// waits.
    pub(crate) fn stamp(
        &self,
        engine: &Engine,
        source: &Source,
        first_page: u16,
    ) -> Option<Stamped> {
        self.stamp_on(&mut Encoding::new(engine), engine, source, first_page)
    }

    /// [`Self::stamp`] encoded on `encoding`, and submitted with it: the
    /// first part of a landing's finish (`StampLanding::finished_then`).
    pub(crate) fn stamp_on(
        &self,
        encoding: &mut Encoding,
        engine: &Engine,
        source: &Source,
        first_page: u16,
    ) -> Option<Stamped> {
        // A pass a page, a tile a workgroup deep.
        let most = tiles_a_page(engine)?;
        self.stamp_by(encoding, engine, source, first_page, (most, room(engine)))
    }

    /// `stamp`, a page holding no more than `per_page` tiles and binding no
    /// more than `room` bytes of what it reads — a test's fewer than the
    /// device's, to see a stamp go on to its next page.
    ///
    /// 🚨A PAGE BINDS THE ROWS OF THE BOX ITS TILES MEET, NOT ALL OF IT, and
    /// holds no more tiles than those rows fit a binding (board
    /// the-engine-binds-a-plane-past-the-device-limit, 2026-11-17: a dab of
    /// 7,988² was bound whole, 255 MB, past lavapipe's 128 MiB — a wgpu
    /// validation error, no refusal before it).
    fn stamp_by(
        &self,
        encoding: &mut Encoding,
        engine: &Engine,
        source: &Source,
        first_page: u16,
        (per_page, room): (usize, u64),
    ) -> Option<Stamped> {
        let read = self.read(engine, source)?;
        let step = u64::from(engine.device().limits().min_storage_buffer_offset_alignment);
        let rows = rows_a_binding(room, step, u64::from(read.stride) * 4)?;
        let wide = TileSet::paged(read.at, read.size, first_page, per_page)?;
        let per_page = per_page.min(tiles_within(rows, wide.columns)?);
        let set = TileSet::paged(read.at, read.size, first_page, per_page)?;
        let mut pages = Vec::new();
        let mut first = 0;
        while first < set.tiles.len() {
            let count = per_page.min(set.tiles.len() - first);
            let (given, base) = read.rows_bound(&set, first..first + count, step);
            let mut rest = read.rest;
            rest[ORIGIN] = rest[ORIGIN].wrapping_sub(base as u32);
            let mut words = vec![
                read.at.0 as u32,
                read.at.1 as u32,
                read.size.0,
                read.size.1,
                read.stride,
                set.x0 as u32,
                set.y0 as u32,
                set.columns,
                first as u32,
            ];
            words.extend(rest);
            let words = &words_buffer(engine, "stamp", &words, wgpu::BufferUsages::UNIFORM);
            let page = plane(engine, "stamp page", count as u64 * TILE_BYTES);
            let side = TILE / 16;
            let mut owned = vec![(0, words), (2, &page)];
            owned.extend(read.stops.as_ref().map(|stops| (3, stops)));
            let mut bound = whole(&owned);
            bound.push(wgpu::BindGroupEntry { binding: 1, resource: given });
            encode_on(
                engine,
                encoding.encoder(),
                &[Encoded {
                    pipeline: read.pipeline,
                    bound,
                    groups: (side, side, count as u32),
                }],
            );
            pages.push(page);
            first += count;
        }
        Some(Stamped { pages, set })
    }

    /// What `source`'s passes read, or nothing where its buffer holds less
    /// than its box.
    fn read<'a>(&'a self, engine: &Engine, source: &Source<'a>) -> Option<Read<'a>> {
        match *source {
            Source::Mask { mask, paint, whole } => {
                mask.checked()?;
                let (pipeline, colour, ends, stops) = match paint {
                    Paint::Colour(colour) => (&self.colour, *colour, [0; 5], None),
                    Paint::Gradient(gradient) => {
                        let (ends, stops) = graded(gradient, mask)?;
                        let usage = wgpu::BufferUsages::STORAGE;
                        let stops = words_buffer(engine, "stops", &stops, usage);
                        (&self.graded, [0; 3], ends, Some(stops))
                    }
                };
                let [red, green, blue] = colour.map(u32::from);
                let [shape, from_x, from_y, along_x, along_y] = ends;
                Some(Read {
                    at: mask.at,
                    size: (mask.size.width, mask.size.height),
                    stride: mask.size.stride(),
                    given: mask.plane,
                    pipeline,
                    rest: [
                        red | green << 8 | blue << 16,
                        shape,
                        from_x,
                        from_y,
                        along_x,
                        along_y,
                        u32::from(whole),
                        0,
                    ],
                    stops,
                })
            }
            Source::Picture { picture, at, within } => {
                picture.checked()?;
                let (width, height) = (picture.size.0 as i32, picture.size.1 as i32);
                let left = at.0.max(within[0]);
                let top = at.1.max(within[1]);
                let right = (at.0 + width).min(within[2]);
                let bottom = (at.1 + height).min(within[3]);
                if right <= left || bottom <= top {
                    return fail(format!("nothing of a picture at {at:?} lies in {within:?}"));
                }
                let origin = (top - at.1) as u32 * picture.size.0 + (left - at.0) as u32;
                Some(Read {
                    at: (left, top),
                    size: ((right - left) as u32, (bottom - top) as u32),
                    stride: picture.size.0,
                    given: picture.pixels,
                    pipeline: &self.picture,
                    rest: [0, 0, 0, 0, 0, 0, 0, origin],
                    stops: None,
                })
            }
        }
    }
}

/// What lands a stamp on a cel: the stamp's passes and the write path's, and
/// the warp a picture is carried by on its way to one.
pub(crate) struct StampLanding {
    stamps: Stamps,
    write: Write,
    warp: Warp,
    /// Compiled with the rest, as the app launches under its wait window:
    /// a mesh's warp is a hand's tool, and has no lighter way to go by
    /// meanwhile (🗣️관제 2026-11-11, `app_kernels_ahead.dart`: 「「준비가
    /// 끝난」 = 손이 쓰는 커널 전부 … 그래야 고리가 걷힌 뒤 어느 도구도 안
    /// 멈춘다」; 2026-11-14 03:33, card a-first-mesh-warp-…: 「준비 창 아래
    /// 목록에 넣고」).
    ///
    /// ↩️Till 2026-11-14 compiled where a mesh was first carried, the
    /// thread the app's frames are built on waiting for both (d4ad640cd:
    /// 「a mesh's warp is the one most never make」 — no one's word).
    /// 🔬The two (`mesh_clear`, `mesh_own`), main PC (RTX 4080), release,
    /// no window, once beside four other suites, 2026-11-14: 75 ms cold
    /// where the rest of the landing took 2,575 ms, 11 ms from the DXIL
    /// kept on disk where it took 37–40 ms. ⚠️Not measured on the
    /// Surface.
    owners: MeshOwners,
}

impl StampLanding {
    /// Its kernels compiled — or nothing, where the device binds too few
    /// storage buffers a stage for them.
    pub(crate) fn new(engine: &Engine) -> Option<Self> {
        Some(Self {
            stamps: Stamps::new(engine),
            write: Write::new(engine)?,
            warp: Warp::new(engine)?,
            owners: MeshOwners::new(engine),
        })
    }

    /// `picture` carried through `map`, the `window` of the output it maps
    /// to: what a box's affine or quad makes of a float (the app's
    /// `transformStampDab` · `transformStampDabQuad`, a window of it where
    /// only that much shows) and the picture a posed row's landing lays
    /// (`carryStampDab`), nothing of it where there is no map. Submits the
    /// warp; what lands the picture, or reads it, waits.
    ///
    /// 🗣️gpu-canonical-store ⑪ (관제 2026-11-10 18:14: 「자세 있음 … 선 =
    /// master 이하」): a float carried over a posed row shows as its landing
    /// at each step of the hand, and that landing crossed into the row on
    /// the CPU and came up again whole — 🔬55–68 ms of resample and 32–44 ms
    /// of upload a step for a 26.7 MB stamp, main PC, 2026-11-11. The
    /// float's picture is here once; the crossing is one pass over it.
    pub(crate) fn carried(
        &self,
        engine: &Engine,
        picture: &Boxed,
        map: Option<&ResampleMap>,
        window: Window,
    ) -> Option<wgpu::Buffer> {
        self.warp.one(engine, picture, map, window)
    }

    /// `picture`, its top-left pixel at `source_at` on the canvas, through
    /// `mesh`: the `window` of the canvas its triangles paint, each pixel by
    /// its triangle's map with `radius_floor` and `mode` (the app's
    /// `transformStampDabMesh`). Submits the warp; what lands the picture,
    /// or reads it, waits.
    pub(crate) fn meshed(
        &self,
        engine: &Engine,
        mesh: &MeshGrid,
        (picture, source_at): (&Boxed, (f64, f64)),
        window: Window,
        (radius_floor, mode): (f64, ResampleMode),
    ) -> Option<wgpu::Buffer> {
        self.warp.mesh(engine, (&self.owners, mesh), picture, source_at, window, radius_floor, mode)
    }

    /// Lays `source` on the tiles `asked`, each result compared with the
    /// tile under it and in a fresh slot of `cel` where it differs: a stamp
    /// is a finished landing (`landing::land`).
    pub(crate) fn land(
        &self,
        engine: &Engine,
        (composite, pool, cel): (&Composite, &mut Pool, Cel),
        source: &Source,
        asked: &[Asked],
        laid: &Laid,
    ) -> Option<Vec<Landed>> {
        if asked.is_empty() {
            return Some(Vec::new());
        }
        let Stamped { pages, set } = self.stamps.stamp(engine, source, pool.pages().len() as u16)?;
        let over = Over { pages: &pages, set };
        landing::land(engine, (composite, pool, cel), over, asked, laid, Some(&self.write))
    }

    /// What `source` makes of the tiles `asked` over the cel, tile after
    /// tile in their order, as [`Self::land`] lays them before it puts them
    /// — `pages` the pool's as they stood where this was asked. Encoded on
    /// `encoding`, on the engine's thread, so what puts it, or compares it,
    /// is submitted with it ([`landing::made_on`]).
    pub(crate) fn made_on(
        &self,
        encoding: &mut Encoding,
        engine: &Engine,
        (composite, pages): (&Composite, &[wgpu::Buffer]),
        source: &Source,
        asked: &[Asked],
        laid: &Laid,
    ) -> Option<wgpu::Buffer> {
        let Stamped { pages: stamped, set } =
            self.stamps.stamp_on(encoding, engine, source, pages.len() as u16)?;
        let over = Over { pages: &stamped, set };
        landing::made_on(encoding, engine, composite, pages, over, asked, laid).map(|made| made.out)
    }

    /// [`Self::land`] as far as it asks the GPU, with no wait and no slot
    /// taken: `source` laid on the tiles `asked` over the cel's on
    /// `pool` — its pages as they stood where this was asked —, and
    /// `then` told the landing finished ([`landing::finished_then`]),
    /// or nothing where it failed, or no tile was asked.
    pub(crate) fn finished_then(
        &self,
        engine: &Engine,
        (composite, pool): (&Composite, &[wgpu::Buffer]),
        source: &Source,
        asked: &[Asked],
        laid: &Laid,
        then: impl FnOnce(Option<Finished>) + Send + 'static,
    ) {
        let mut encoding = Encoding::new(engine);
        let out = self.made_on(&mut encoding, engine, (composite, pool), source, asked, laid);
        landing::finished_then_on(&mut encoding, engine, pool, out, asked, &self.write, then);
    }
}

/// `gradient` as stamp.wgsl reads it over `mask`: its shape, its `from` and
/// `to − from` in 1/256 px — each rounded once —, and its stops, each
/// channel start + round((end − start) · i / 1023): 1023 is odd, so no
/// share is a half, and no way of rounding one is chosen.
/// Nothing where an end or the box lies past [`GRADED_REACH`].
fn graded(gradient: &Gradient, mask: &Mask) -> Option<([u32; 5], Vec<u32>)> {
    // No NaN or infinity is within a reach either.
    let fixed = |v: f64| (v.abs() <= GRADED_REACH).then(|| (v * 256.0).round());
    let ends = [gradient.from.0, gradient.from.1, gradient.to.0, gradient.to.1].map(fixed);
    let [Some(from_x), Some(from_y), Some(to_x), Some(to_y)] = ends else {
        return fail("a gradient's end lies past what its sums hold");
    };
    let (left, top) = (f64::from(mask.at.0), f64::from(mask.at.1));
    let (right, bottom) = (left + f64::from(mask.size.width), top + f64::from(mask.size.height));
    if [left, top, right, bottom].iter().any(|edge| edge.abs() > GRADED_REACH) {
        return fail("a graded mask's box lies past what its sums hold");
    }
    let shape = match gradient.shape {
        Shape::Line => LINE,
        Shape::Circle => CIRCLE,
    };
    let word = |v: f64| v as i32 as u32;
    let ends = [shape, word(from_x), word(from_y), word(to_x - from_x), word(to_y - from_y)];
    let stops = (0..STOPS)
        .map(|i| {
            let channel = |k: usize| {
                let (start, end) = (i32::from(gradient.start[k]), i32::from(gradient.end[k]));
                (start + (2 * (end - start) * i + STOPS - 1).div_euclid(2 * (STOPS - 1))) as u32
            };
            channel(0) | channel(1) << 8 | channel(2) << 16 | channel(3) << 24
        })
        .collect();
    Some((ends, stops))
}
