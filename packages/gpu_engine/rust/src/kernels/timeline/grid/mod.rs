//! A frame grid's tile, drawn from the op stream the grids write
//! (timeline_grid_tile_ops.dart has the words) over an A8 atlas of the
//! letters, in `grid.wgsl` — the place the stream is drawn, and so what it
//! says. What a frame must show before its tile is up — the stand-in and
//! the grips — is drawn from the same stream on the CPU (`cpu.rs`, held to
//! the pass's bytes; `kernels/mod.rs` has the user's exception).
//!
//! ↩️The C rasterizer `qa_grid_raster_tile` drew it until
//! grid-on-the-engine ⑥. What the stream said was the C's, but for the
//! rounded rects: their field is taken here in q9 integers with
//! `isqrt_round`, not in doubles with the C library's square root, so an
//! edge pixel may differ from an old build's by a step — the same on every
//! device, which is the point.

pub(crate) mod abi;
pub(crate) mod cpu;
#[cfg(test)]
mod cpu_tests;
pub(crate) mod lay;
#[cfg(test)]
mod tests;


use std::sync::{Arc, OnceLock};

use crate::device::Engine;
use crate::fail;
use crate::kernels::blend::BLEND_WGSL;
use crate::kernels::composite::Work;
use crate::kernels::shared::{
    Encoded, ISQRT_WGSL, WIDE_WGSL, aligned, encode_on, fits, flat, pipeline, range,
    storage_format,
};
use crate::kernels::timeline::LAID_WGSL;

const FILL_RECT: i32 = 1;
const HLINE: i32 = 2;
const VLINE: i32 = 3;
const GLYPH: i32 = 4;
const RRECT_FILL: i32 = 5;
const RRECT_RING: i32 = 6;
const GRIP: i32 = 7;
const TRIANGLE_RING: i32 = 8;

/// The widest line a triangle ring may draw, in q9 (64 pixels): half a
/// pixel and the line, times the slant side's length shifted down to fit,
/// must leave the length a part in 2^13 of itself (`grid.wgsl`,
/// `triangle_ring_coverage`).
///
/// ⚠️Mine (I-185, 2026-12-04): a head's ring is a logical pixel wide — four
/// device pixels at the largest ratio the app meets — and one past this is
/// refused rather than drawn coarse (`TimelineGridTileOpWriter.triangleRing`
/// refuses first).
pub(crate) const MOST_LINE_Q9: i32 = 1 << 15;

/// The largest corner a rounded rect may wear, in q9 (64 pixels), once
/// held to what its box can hold.
///
/// ⚠️Mine (gpu-int-spec-timeline, 관제 15:42): the field's sum of squares
/// must stay in a u32, which this keeps it to (`grid.wgsl`'s cut). The
/// grids' corners are far inside it — a block's 6 logical pixels at the
/// largest ratio the app meets, 36 — and a stream past it is refused, not
/// drawn with a smaller corner: a corner cut quietly is a picture changed
/// with nobody told. The writer is to refuse to write one first
/// (`TimelineGridTileOpWriter.rrectFill` · `rrectRing`, at the bridge).
pub(crate) const MOST_RADIUS_Q9: i32 = 1 << 15;

/// The longest side a grip's box may have, in q9 (8192 pixels): half a
/// pixel times its far side's length must stay in an i32 — the bound past
/// which `grid.wgsl`'s `grip_coverage` reads a pixel as all in or all out
/// before it divides.
///
/// ⚠️Mine (F-604, 2026-11-17): a grip's box is half a block's paper across
/// — on the X-sheet half a column, a hundred device pixels and more at a
/// high ratio — and one past this is refused rather than drawn wrapped, as
/// a corner past [`MOST_RADIUS_Q9`] is (`TimelineGridTileOpWriter.grip`
/// refuses first).
pub(crate) const MOST_GRIP_SIDE_Q9: i32 = 1 << 22;

/// A frame grid's tile as the engine keeps it: what the pass draws, stored
/// straight (grid.wgsl says why), for the view's screen to lay
/// ([`lay::GridLay`]; grid-on-the-engine ⓑ, 관제 2026-11-08 16:42) — never
/// read back for the app to raise again (관제 11-05 14:02).
///
/// 🚨ITS TEXTURE IS LAID IN A SLOT BY A BODY ON THE ENGINE'S THREAD (card
/// a-grid-screen-present-blocks-the-ui-thread, 브러시/렌더링 2026-12-08
/// 19:02 ⓑ): the trip that asks for it hands it out at once, its caller
/// waiting for no turn of that thread (`gpu_engine_grid_pictures_new`),
/// and every body that reads it is handed there after — so it finds it
/// made, or why not, and tells that as its own failure ([`Self::texture`]).
/// The shape of a stamp's picture a lift or a warp hands out unlaid
/// (`dab::abi`'s `PictureSlot`) — ⛔not one with it till a third holds a
/// slot so.
pub(crate) struct GridPicture {
    width: u32,
    height: u32,
    texture: Arc<OnceLock<Result<wgpu::Texture, String>>>,
}

impl GridPicture {
    /// What every tile's picture is made in: what the app's tile pass is
    /// compiled for before a tile is drawn ([`GridTile::for_pictures`]).
    pub(crate) const FORMAT: wgpu::TextureFormat = wgpu::TextureFormat::Rgba8Unorm;

    /// A clear picture `width` × `height` pixels, made where the caller is
    /// — None, with the last error, for a side of none or past what the
    /// device makes.
    #[cfg(test)]
    pub(crate) fn new(engine: &Engine, width: u32, height: u32) -> Option<Self> {
        let picture = Self::unmade(width, height);
        picture.made().make(engine);
        picture.texture().map(drop)?;
        Some(picture)
    }

    /// A picture `width` × `height` pixels whose texture is not made yet:
    /// what makes it, handed the engine's thread next ([`Self::made`]),
    /// lays it in the slot beside it.
    pub(crate) fn unmade(width: u32, height: u32) -> Self {
        Self { width, height, texture: Arc::default() }
    }

    /// What makes its texture into its slot, to be run on the engine's
    /// thread: clear, or why not — a side of none or past what the device
    /// makes.
    pub(crate) fn made(&self) -> GridPictureMaking {
        GridPictureMaking { size: (self.width, self.height), slot: self.texture.clone() }
    }

    /// Its texture — None, with the last error, where it was not made.
    pub(crate) fn texture(&self) -> Option<&wgpu::Texture> {
        match self.texture.get() {
            Some(Ok(texture)) => Some(texture),
            Some(Err(why)) => fail(why.clone()),
            None => {
                debug_assert!(false, "a grid tile read before the body that makes it ran");
                fail("a grid tile was read before the body that makes it ran: the engine's order broke")
            }
        }
    }
}

/// A grid tile's texture to be made into its slot ([`GridPicture::made`]).
pub(crate) struct GridPictureMaking {
    size: (u32, u32),
    slot: Arc<OnceLock<Result<wgpu::Texture, String>>>,
}

impl GridPictureMaking {
    /// Makes it on `engine`, where the caller is: the engine's thread.
    pub(crate) fn make(self, engine: &Engine) {
        let (width, height) = self.size;
        let most = engine.device().limits().max_texture_dimension_2d;
        let made = if width == 0 || height == 0 || width > most || height > most {
            Err(format!("a grid tile {width} × {height}: a side is 1 to {most} pixels"))
        } else {
            Ok(engine.device().create_texture(&wgpu::TextureDescriptor {
                label: Some("grid tile"),
                size: wgpu::Extent3d {
                    width,
                    height,
                    depth_or_array_layers: 1,
                },
                mip_level_count: 1,
                sample_count: 1,
                dimension: wgpu::TextureDimension::D2,
                format: GridPicture::FORMAT,
                // Drawn by the pass, laid by the screen, read for a fingerprint.
                usage: wgpu::TextureUsages::STORAGE_BINDING
                    | wgpu::TextureUsages::TEXTURE_BINDING
                    | wgpu::TextureUsages::COPY_SRC,
                view_formats: &[],
            }))
        };
        let _ = self.slot.set(made);
    }
}

/// How far across and down the letters' atlas is ([`GridTile::put_letters`]):
/// one R8 square a grid pass holds for as long as it is, its words put on
/// it once each and read by every tile drawn after.
///
/// ⏳Mine (a-grid-row-paints-its-cells-on-a-canvas-beside-its-tiles-Q2,
/// 유저 2026-11-15 「(라)」 — the engine holds the atlas for the session,
/// not one a tile): never grown, so its 4 MiB is all it ever holds (관제
/// 06:1x: a kept byte that grows grows unseen). The app's ledger starts it
/// over when it fills, its batch drawn first. ↩️Each tile brought an atlas
/// of its own words, made and uploaded with it (`atlas_of`): 🔬with its
/// stream's buffer and its submit, 2.1 ms of a cold tile's 3.3 on the main
/// PC (measure-cold-tiles, 11-15).
pub(crate) const ATLAS_SIDE: u32 = 2048;

/// Letters a batch puts on the atlas before it draws: `bytes`, a coverage
/// a pixel row by row, over `at` — [x, y, width, height].
#[derive(Clone, Copy)]
pub(crate) struct Put<'a> {
    pub(crate) at: [u32; 4],
    pub(crate) bytes: &'a [u8],
}

/// A tile a batch draws: `ops` into `tile` over `background` (an RGBA
/// word).
pub(crate) struct Drawn<'a> {
    pub(crate) tile: &'a wgpu::Texture,
    pub(crate) background: u32,
    pub(crate) ops: &'a [i32],
}

/// A frame grid's tile pass, one pipeline per texture format: compiled
/// where the pass first runs on one, or ahead of it for a tile's picture
/// ([`GridTile::for_pictures`]).
pub(crate) struct GridTile {
    /// The longest side of a picture the device makes, read as the pass is
    /// made: what a batch asks its pictures within, where it asks them.
    most_side: u32,
    /// What the atlas binding holds where no letters were put yet.
    no_atlas: wgpu::Texture,
    atlas: Option<wgpu::Texture>,
    /// The plane a batch's words and streams lie on, a part a tile.
    work: Work,
    pipelines: Vec<(wgpu::TextureFormat, wgpu::ComputePipeline)>,
}

/// How far an op's places and lengths may reach either way: 2^28 — a
/// rect's pixels, a rounded rect's q8, a million pixels. Doubled to q9,
/// summed and pushed out by a ring's open side, they stay inside an i32.
///
/// ⚠️Mine, as [`MOST_RADIUS_Q9`] is: a tile is a few hundred pixels, and a
/// word past this is refused rather than drawn wrapped.
pub(crate) const MOST_REACH: i32 = 1 << 28;

/// An op's length in words and which of them are places and lengths —
/// None for no grid op.
fn shape_of(op: i32) -> Option<(usize, &'static [usize])> {
    match op {
        FILL_RECT | HLINE | VLINE => Some((6, &[1, 2, 3, 4])),
        GLYPH => Some((8, &[1, 2, 3, 4, 5, 6])),
        // x, y, w, h and the radius — and a ring's line.
        RRECT_FILL => Some((8, &[1, 2, 3, 4, 5])),
        RRECT_RING => Some((10, &[1, 2, 3, 4, 5, 7])),
        // x, y, w, h, the paper's corner and its bleed.
        GRIP => Some((9, &[1, 2, 3, 4, 5, 6])),
        // x, y, w, h and the line.
        TRIANGLE_RING => Some((7, &[1, 2, 3, 4, 5])),
        _ => None,
    }
}

/// The op at `at`'s length in words and the pixels it may cover — [x0, y0,
/// x1, y1), a pixel wider each way than a q8 box's own for its half-pixel
/// edge — or None for an op the pass does not know. One reach for the CPU's
/// walk ([`cpu::raster`]) and the pass's bins ([`binned`]): a pixel the CPU
/// lays an op on is one the pass looks at it for.
pub(crate) fn reach_of(ops: &[i32], at: usize) -> Option<(usize, [i32; 4])> {
    let (words, _) = shape_of(ops[at])?;
    let boxed = |x: i32, y: i32, w: i32, h: i32| [x, y, x.saturating_add(w), y.saturating_add(h)];
    let q8 = |x: i32, y: i32, w: i32, h: i32| {
        let (x, y, w, h) = (i64::from(x), i64::from(y), i64::from(w), i64::from(h));
        let pixel = |q: i64| q.div_euclid(256).clamp(i64::from(i32::MIN / 2), i64::from(i32::MAX / 2)) as i32;
        [pixel(x) - 1, pixel(y) - 1, pixel(x + w) + 2, pixel(y + h) + 2]
    };
    let (o1, o2, o3, o4) = (ops[at + 1], ops[at + 2], ops[at + 3], ops[at + 4]);
    let reach = match ops[at] {
        FILL_RECT | HLINE => boxed(o1, o2, o3, o4),
        VLINE => boxed(o1, o2, o4, o3),
        GLYPH => boxed(o1, o2, ops[at + 5], ops[at + 6]),
        _ => q8(o1, o2, o3, o4),
    };
    Some((words, reach))
}

/// The side of the square of a tile's pixels that walk one list of ops
/// ([`binned`]), in pixels: a whole number of the pass's 8 × 8 workgroups,
/// so a workgroup's threads walk the one list alike.
const BIN: u32 = 16;

/// `ops`' bins over a `width` × `height` tile, as `grid.wgsl` reads them: a
/// word a bin — rows of [`BIN`]-pixel squares, `width.div_ceil(BIN)` across
/// — and one past the last, each where its list starts in these words; then
/// the lists, each the word at which every op whose reach ([`reach_of`])
/// meets that bin starts, in the stream's order. A pixel laid the ops its
/// bin lists is laid every op that covers any of it, in order — the bytes
/// of the whole walk.
///
/// 🗣️「칸마다 진짜 그림을 빠르게 — 구조로」(F-658-Q3, 유저 2026-12-08 —
/// 「늘리지 않고, 진짜 칸이 그 칸 안에 오르도록 늦게 하는 원인을 고친다」):
/// a zoom bakes every shown tile again at each step, and a step's tiles
/// must be up inside the screen's bound. ↩️Every pixel walked its tile's
/// whole stream — a span of 512 logical pixels and more, its paper and
/// every letter on it: 🔬the bake took p50 5.8 · p90 14.5 ms of the GPU a
/// step against the bound's 4 (Surface Pro 11, an OP copy, 38 notches with
/// every step baked, 12-08).
fn binned(ops: &[i32], width: u32, height: u32) -> Vec<u32> {
    let across = width.div_ceil(BIN);
    let bins = (across * height.div_ceil(BIN)) as usize;
    // Each op the tile holds any of, and the bins it meets: first column
    // and row, last column and row.
    let mut met: Vec<(u32, [u32; 4])> = Vec::new();
    let mut at = 0;
    while at < ops.len() {
        let Some((words, [x0, y0, x1, y1])) = reach_of(ops, at) else {
            break;
        };
        let (x0, y0) = (x0.max(0), y0.max(0));
        let (x1, y1) = (x1.min(width as i32), y1.min(height as i32));
        if x0 < x1 && y0 < y1 {
            let last = |far: i32| (far - 1) as u32 / BIN;
            met.push((at as u32, [x0 as u32 / BIN, y0 as u32 / BIN, last(x1), last(y1)]));
        }
        at += words;
    }
    let bins_of = move |[left, top, right, bottom]: [u32; 4]| {
        (top..=bottom).flat_map(move |row| (left..=right).map(move |column| (row * across + column) as usize))
    };
    // Each bin's count a word after its own, summed from the header's end:
    // where each list starts.
    let mut starts = vec![0u32; bins + 1];
    for bin in met.iter().flat_map(|&(_, meets)| bins_of(meets)) {
        starts[bin + 1] += 1;
    }
    starts[0] = (bins + 1) as u32;
    for bin in 0..bins {
        starts[bin + 1] += starts[bin];
    }
    let mut words = starts.clone();
    words.resize(starts[bins] as usize, 0);
    for (at, meets) in met {
        for bin in bins_of(meets) {
            words[starts[bin] as usize] = at;
            starts[bin] += 1;
        }
    }
    words
}

/// Why `ops` cannot be drawn, if it cannot: an op the stream does not
/// have, one cut short, a letter with no atlas, a place or length past
/// [`MOST_REACH`], a corner below square or past [`MOST_RADIUS_Q9`], or a
/// grip or a triangle past its own bounds.
///
/// ⚠️Mine: a stream the C rasterizer stopped part-way through is refused
/// whole here — a pass cannot stop at an op — so nothing of it is drawn.
fn fault_in(ops: &[i32], has_atlas: bool) -> Option<String> {
    let mut at = 0;
    while at < ops.len() {
        let op = ops[at];
        let Some((words, reaches)) = shape_of(op) else {
            return Some(format!("op {op} at word {at} is no grid op"));
        };
        if at + words > ops.len() {
            return Some(format!("op {op} at word {at} is cut short"));
        }
        if op == GLYPH && !has_atlas {
            return Some(format!("the letter at word {at} has no atlas"));
        }
        let far = MOST_REACH.unsigned_abs();
        if reaches.iter().any(|&word| ops[at + word].unsigned_abs() >= far) {
            return Some(format!("op {op} at word {at} reaches too far"));
        }
        if matches!(op, RRECT_FILL | RRECT_RING) {
            if ops[at + 5] < 0 {
                return Some(format!("the corner at word {at} is below square"));
            }
            let corner = (2 * ops[at + 5]).min(ops[at + 3]).min(ops[at + 4]);
            if corner > MOST_RADIUS_Q9 {
                return Some(format!("the corner at word {at} is past 64 pixels"));
            }
        }
        if op == GRIP {
            if let Some(fault) = grip_fault(&ops[at..at + words]) {
                return Some(format!("the grip at word {at} {fault}"));
            }
        }
        if op == TRIANGLE_RING {
            if let Some(fault) = triangle_fault(&ops[at..at + words]) {
                return Some(format!("the triangle at word {at} {fault}"));
            }
        }
        at += words;
    }
    None
}

/// The `width` × `height` pixels of `ops` from `at`, over clear, drawn on
/// the CPU ([`cpu::raster_into`]) into `out` with `rim` clear pixels round
/// them — straight RGBA8 row by row, as the pass stores a tile — or None,
/// with the last error and nothing written, for a stream the pass refuses
/// ([`fault_in`]), a picture past what a length can count, or `out` that
/// is not the rimmed picture's length. The CPU holds no letters: a GLYPH op
/// is refused, as the pass refuses one with no atlas.
///
/// 🗣️Only what a frame must show before its tile is up (Q3, `kernels/mod.rs`):
/// a tile is the pass's.
///
/// 🔬DRAWN WHERE IT GOES UP: the caller's bytes are the ones its picture is
/// made from (the app's `paintTimelineGridShapes`). ↩️Drawn into a picture
/// of its own and copied — here into the caller's bytes, there into the
/// app's heap, and there again into a buffer with the rim — the copies were
/// two thirds of a stand-in's cost on a zoom step (F-658, Surface Pro 11,
/// the user's OP, 12-09: 4.8% of the main isolate of 7.2%). Drawn here,
/// the same build either way, two runs each of 40 steps: a stand-in 7.2 ·
/// 7.0% → 2.5 · 2.5% of the main isolate, a step 64.0 · 60.5 → 60.2 ·
/// 60.3 ms of it.
pub(crate) fn drawn_on_cpu(
    at: (i32, i32),
    width: u32,
    height: u32,
    rim: u32,
    ops: &[i32],
    out: &mut [u8],
) -> Option<()> {
    if let Some(fault) = fault_in(ops, false) {
        return fail(format!("the stream drawn on the CPU: {fault}"));
    }
    // The plane is four words a pixel (`cpu::raster`).
    if width.checked_mul(height).and_then(|pixels| pixels.checked_mul(16)).is_none() {
        return fail(format!("a picture {width} × {height} on the CPU is past a length"));
    }
    let rimmed = |side: u32| rim.checked_mul(2).and_then(|both| side.checked_add(both));
    let length = rimmed(width)
        .zip(rimmed(height))
        .and_then(|(w, h)| (w as usize).checked_mul(h as usize)?.checked_mul(4));
    let Some(length) = length else {
        return fail(format!("a picture {width} × {height} with a rim of {rim} is past a length"));
    };
    if out.len() != length {
        return fail(format!(
            "a picture {width} × {height} with a rim of {rim} is {length} bytes, not {}",
            out.len()
        ));
    }
    let stride = (width + 2 * rim) as usize * 4;
    let (rim_rows, rim_side) = (rim as usize * stride, rim as usize * 4);
    out[..rim_rows].fill(0);
    out[length - rim_rows..].fill(0);
    for row in (0..height as usize).map(|y| rim_rows + y * stride) {
        out[row..row + rim_side].fill(0);
        out[row + stride - rim_side..row + stride].fill(0);
    }
    let no_letters = cpu::Atlas {
        bytes: &[],
        width: 0,
        height: 0,
    };
    cpu::raster_into(at, width, height, 0, ops, no_letters, &mut out[rim_rows + rim_side..], stride);
    Some(())
}

/// Why a GRIP op's `words` cannot be drawn, if they cannot: a side past
/// [`MOST_GRIP_SIDE_Q9`], a corner below square or past [`MOST_RADIUS_Q9`],
/// a bleed below none, or a corner that is not one of the box's four.
fn grip_fault(words: &[i32]) -> Option<&'static str> {
    if 2 * words[3] >= MOST_GRIP_SIDE_Q9 || 2 * words[4] >= MOST_GRIP_SIDE_Q9 {
        return Some("is 8192 pixels or more across");
    }
    if words[5] < 0 {
        return Some("has a corner below square");
    }
    if 2 * words[5] > MOST_RADIUS_Q9 {
        return Some("has a corner past 64 pixels");
    }
    if words[6] < 0 {
        return Some("bleeds less than nothing");
    }
    if !matches!(words[7], 1 | 2 | 4 | 8) {
        return Some("names no one corner");
    }
    None
}

/// Why a TRIANGLE_RING op's `words` cannot be drawn, if they cannot: a side
/// past [`MOST_GRIP_SIDE_Q9`], as a grip's, or a line below none or past
/// [`MOST_LINE_Q9`].
fn triangle_fault(words: &[i32]) -> Option<&'static str> {
    if 2 * words[3] >= MOST_GRIP_SIDE_Q9 || 2 * words[4] >= MOST_GRIP_SIDE_Q9 {
        return Some("is 8192 pixels or more across");
    }
    if words[5] < 0 {
        return Some("has a line below none");
    }
    if 2 * words[5] > MOST_LINE_Q9 {
        return Some("has a line past 64 pixels");
    }
    None
}

/// Why `put` cannot go on the atlas, if it cannot: a box past its sides,
/// or bytes that are not the box's.
fn put_fault(put: &Put) -> Option<String> {
    let [x, y, width, height] = put.at;
    let inside = |from: u32, side: u32| from.checked_add(side).is_some_and(|to| to <= ATLAS_SIDE);
    if !inside(x, width) || !inside(y, height) {
        return Some(format!("letters {width} × {height} at ({x}, {y}) are past the atlas's {ATLAS_SIDE}"));
    }
    if put.bytes.len() as u64 != u64::from(width) * u64::from(height) {
        return Some(format!("letters {width} × {height} of {} bytes", put.bytes.len()));
    }
    None
}

impl GridTile {
    pub(crate) fn new(engine: &Engine) -> Self {
        let no_atlas = engine.device().create_texture(&wgpu::TextureDescriptor {
            label: Some("grid no atlas"),
            size: wgpu::Extent3d {
                width: 1,
                height: 1,
                depth_or_array_layers: 1,
            },
            mip_level_count: 1,
            sample_count: 1,
            dimension: wgpu::TextureDimension::D2,
            format: wgpu::TextureFormat::R8Uint,
            usage: wgpu::TextureUsages::TEXTURE_BINDING,
            view_formats: &[],
        });
        Self {
            most_side: engine.device().limits().max_texture_dimension_2d,
            no_atlas,
            atlas: None,
            work: Work::default(),
            pipelines: Vec::new(),
        }
    }

    /// The pass with its pipeline for a tile's picture compiled where the
    /// caller is, so that the first tile drawn compiles nothing: the app
    /// makes it off the thread its frames are built on (🗣️관제 2026-11-10
    /// 18:14, gpu-canonical-store ⑦: 「UI 스레드가 직접 하는 커널 컴파일
    /// 0개」 — 🔬the row that first drew a tile waited 0.17 s for it at
    /// launch on the Surface Pro 11, and 1.9–2.2 s where S5 opened).
    pub(crate) fn for_pictures(engine: &Engine) -> Self {
        let mut tile = Self::new(engine);
        tile.pipeline(engine, GridPicture::FORMAT);
        tile
    }

    fn pipeline(
        &mut self,
        engine: &Engine,
        format: wgpu::TextureFormat,
    ) -> Option<wgpu::ComputePipeline> {
        if let Some((_, pipeline)) = self.pipelines.iter().find(|(made, _)| *made == format) {
            return Some(pipeline.clone());
        }
        let Some(token) = storage_format(format) else {
            return fail(format!("the grid pass cannot store to {format:?}"));
        };
        let body = include_str!("grid.wgsl").replace("__FORMAT__", token);
        let pipeline = pipeline(
            engine,
            &[ISQRT_WGSL, BLEND_WGSL, WIDE_WGSL, LAID_WGSL, &body],
            "grid",
        );
        self.pipelines.push((format, pipeline.clone()));
        Some(pipeline)
    }

    /// Puts each of `puts` on the atlas, made here the first time — on the
    /// queue, ahead of what is submitted next. None, with the last error,
    /// for one past the atlas or one whose bytes are not its box's: none is
    /// put then.
    pub(crate) fn put_letters(&mut self, engine: &Engine, puts: &[Put]) -> Option<()> {
        if let Some(fault) = puts.iter().find_map(put_fault) {
            return fail(fault);
        }
        if puts.is_empty() {
            return Some(());
        }
        let atlas = self.atlas.get_or_insert_with(|| {
            engine.device().create_texture(&wgpu::TextureDescriptor {
                label: Some("grid atlas"),
                size: wgpu::Extent3d {
                    width: ATLAS_SIDE,
                    height: ATLAS_SIDE,
                    depth_or_array_layers: 1,
                },
                mip_level_count: 1,
                sample_count: 1,
                dimension: wgpu::TextureDimension::D2,
                format: wgpu::TextureFormat::R8Uint,
                usage: wgpu::TextureUsages::TEXTURE_BINDING | wgpu::TextureUsages::COPY_DST,
                view_formats: &[],
            })
        });
        for put in puts {
            let [x, y, width, height] = put.at;
            if width == 0 || height == 0 {
                continue;
            }
            engine.queue.write_texture(
                wgpu::TexelCopyTextureInfo {
                    texture: atlas,
                    mip_level: 0,
                    origin: wgpu::Origin3d { x, y, z: 0 },
                    aspect: wgpu::TextureAspect::All,
                },
                put.bytes,
                wgpu::TexelCopyBufferLayout {
                    offset: 0,
                    bytes_per_row: Some(width),
                    rows_per_image: Some(height),
                },
                wgpu::Extent3d {
                    width,
                    height,
                    depth_or_array_layers: 1,
                },
            );
        }
        Some(())
    }

    /// The longest side of a picture its device makes ([`GridPicture`]).
    pub(crate) fn most_side(&self) -> u32 {
        self.most_side
    }

    /// The bytes it keeps between its batches: the atlas, and the plane.
    pub(crate) fn kept_bytes(&self) -> u64 {
        let atlas = self.atlas.as_ref().map_or(0, |_| u64::from(ATLAS_SIDE) * u64::from(ATLAS_SIDE));
        atlas + self.work.bytes()
    }

    /// What it keeps between its batches, let go: the next makes its own,
    /// and the atlas holds no letters till they are put again.
    pub(crate) fn let_go_kept(&mut self) {
        self.atlas = None;
        self.work.let_go();
    }

    /// Encodes each of `drawn` on `encoder`, its letters read from the
    /// atlas ([`GridTile::put_letters`]): one compute pass, a dispatch a
    /// tile, each tile's words, stream and bins ([`binned`]) a part of the
    /// one plane the batch's dispatches share ([`Work`], [`range`]) — the
    /// caller submits.
    /// None, with the last error, where the pass refuses any stream or the
    /// batch is past what the device binds: nothing is encoded then.
    ///
    /// ↩️A tile was drawn and submitted alone, its stream on a buffer of
    /// its own (a-grid-row-paints-its-cells-on-a-canvas-beside-its-tiles-
    /// Q2, 유저 2026-11-15 「(라)」: a frame's cold tiles in one submit).
    /// ↩️It waited for the GPU after each tile: 🔬a zoom across S5_BA's cut
    /// 352 draws some 16 tiles a frame, in the row's paint, and the UI
    /// thread's build stood at a median of 11.6 ms a frame of it against
    /// 3.1 with the rows drawing their own cells (main PC, profile, 11-09).
    pub(crate) fn encode(
        &mut self,
        engine: &Engine,
        encoder: &mut wgpu::CommandEncoder,
        drawn: &[Drawn],
    ) -> Option<()> {
        let has_atlas = self.atlas.is_some();
        for (index, tile) in drawn.iter().enumerate() {
            if let Some(fault) = fault_in(tile.ops, has_atlas) {
                return fail(format!("tile {index}: {fault}"));
            }
        }
        if drawn.is_empty() {
            return Some(());
        }
        let align = engine.device().limits().min_storage_buffer_offset_alignment as usize;
        let atlas = self.atlas.as_ref().unwrap_or(&self.no_atlas);
        let mut bytes = Vec::new();
        let mut parts = Vec::with_capacity(drawn.len());
        for tile in drawn {
            let words_at = aligned(&mut bytes, align);
            let (width, height) = (tile.tile.width(), tile.tile.height());
            for value in [
                width,
                height,
                tile.background,
                BIN,
                width.div_ceil(BIN),
                atlas.width(),
                atlas.height(),
                0,
            ] {
                bytes.extend(value.to_le_bytes());
            }
            let stream_at = aligned(&mut bytes, align);
            // A binding holds at least a word: an empty stream binds one
            // it never reads.
            for word in if tile.ops.is_empty() { &[0][..] } else { tile.ops } {
                bytes.extend(word.to_le_bytes());
            }
            let stream = stream_at..bytes.len() as u64;
            let bins_at = aligned(&mut bytes, align);
            for word in binned(tile.ops, width, height) {
                bytes.extend(word.to_le_bytes());
            }
            parts.push((words_at..stream_at, stream, bins_at..bytes.len() as u64));
        }
        let groups: Vec<(u32, u32)> = drawn
            .iter()
            .map(|tile| (tile.tile.width().div_ceil(8), tile.tile.height().div_ceil(8)))
            .collect();
        fits(engine, &[bytes.len() as u64], groups.iter().copied())?;
        let mut pipelines = Vec::with_capacity(drawn.len());
        for tile in drawn {
            pipelines.push(self.pipeline(engine, tile.tile.format())?);
        }
        let plane = self.work.of(engine, bytes.len() as u64);
        engine.queue.write_buffer(&plane, 0, &bytes);
        let atlas = self.atlas.as_ref().unwrap_or(&self.no_atlas);
        let atlas_view = atlas.create_view(&wgpu::TextureViewDescriptor::default());
        let tile_views: Vec<wgpu::TextureView> = drawn
            .iter()
            .map(|tile| tile.tile.create_view(&wgpu::TextureViewDescriptor::default()))
            .collect();
        let encoded: Vec<Encoded> = parts
            .into_iter()
            .zip(&pipelines)
            .zip(&tile_views)
            .zip(groups)
            .map(|((((words, stream, bins), pipeline), tile_view), groups)| Encoded {
                pipeline,
                bound: vec![
                    wgpu::BindGroupEntry {
                        binding: 0,
                        resource: range(&plane, words),
                    },
                    wgpu::BindGroupEntry {
                        binding: 1,
                        resource: range(&plane, stream),
                    },
                    wgpu::BindGroupEntry {
                        binding: 2,
                        resource: wgpu::BindingResource::TextureView(&atlas_view),
                    },
                    wgpu::BindGroupEntry {
                        binding: 3,
                        resource: wgpu::BindingResource::TextureView(tile_view),
                    },
                    wgpu::BindGroupEntry {
                        binding: 4,
                        resource: range(&plane, bins),
                    },
                ],
                groups: flat(groups),
            })
            .collect();
        encode_on(engine, encoder, &encoded);
        Some(())
    }

    /// `ops` drawn into `tile` over `background` alone — a batch of one,
    /// submitted.
    #[cfg(test)]
    pub(crate) fn run(&mut self, engine: &Engine, tile: &wgpu::Texture, background: u32, ops: &[i32]) -> Option<()> {
        let mut encoder = engine
            .device()
            .create_command_encoder(&wgpu::CommandEncoderDescriptor::default());
        self.encode(engine, &mut encoder, &[Drawn { tile, background, ops }])?;
        engine.queue.submit([encoder.finish()]);
        Some(())
    }
}
