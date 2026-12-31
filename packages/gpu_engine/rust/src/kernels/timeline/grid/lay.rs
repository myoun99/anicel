//! A view's screen of frame grid tiles (grid-on-the-engine ⓑ, 관제
//! 2026-11-08 16:42 · 16:46): the tiles a sheet's rows lay — each its own
//! span's, or the part of another a span stands on while it is rastered
//! (timeline_grid_tile_store.dart `standInFor`) — through R1, the engine's
//! one resampler (resample.wgsl), onto the screen's pixels each covers, the
//! rest of what the screen makes clear, in `lay.wgsl`.

#[cfg(test)]
#[path = "lay_tests.rs"]
mod tests;

use crate::device::Engine;
use crate::fail;
use crate::kernels::composite::Work;
use crate::kernels::shared::{
    COVER_WGSL, PREMULTIPLY_WGSL, RESAMPLE_WGSL, ResampleMap, ResampleMode, WIDE_WGSL, land_storage_writes,
    le_bytes, render_pipeline, storage_format,
};

use crate::platform::stores;

use super::GridPicture;

/// A tile laid on a screen: the part `from` of its picture, [left, top,
/// right, bottom) in the picture's pixels, onto the part `onto` of the
/// screen, in the screen's — boxes of doubles, as a row's cells fall.
pub(crate) struct Laid<'a> {
    pub(crate) picture: &'a GridPicture,
    pub(crate) from: [f64; 4],
    pub(crate) onto: [f64; 4],
}

/// The screen pass, its two draws compiled once per format: where it
/// first lays onto one, or ahead of it ([`GridLay::ready`]) — and the
/// buffer its tiles' records go on, kept from one lay to the next
/// ([`Work`]).
pub(crate) struct GridLay {
    pipelines: Vec<(wgpu::TextureFormat, [wgpu::RenderPipeline; 2])>,
    records: Work,
}

impl GridLay {
    pub(crate) fn new() -> Self {
        Self { pipelines: Vec::new(), records: Work::default() }
    }

    /// The bytes it keeps between its lays: its records' buffer.
    pub(crate) fn kept_bytes(&self) -> u64 {
        self.records.bytes()
    }

    /// What it keeps between its lays, let go: the next makes its own.
    pub(crate) fn let_go_kept(&mut self) {
        self.records.let_go();
    }

    /// Compiles the entries that lay onto a screen of `format` where the
    /// caller is, so that the first screen laid compiles nothing: the app
    /// asks off the thread its frames are built on (🗣️관제 2026-11-10
    /// 18:14, gpu-canonical-store ⑦ — 🔬the two were the first 2.9–3.5 s
    /// of a stopped UI at launch on the Surface Pro 11). Nothing where
    /// this adapter stores to no such screen: none is made there
    /// (`platform::Surface`).
    pub(crate) fn ready(&mut self, engine: &Engine, format: wgpu::TextureFormat) {
        if stores(engine, format) {
            self.pipelines(engine, format);
        }
    }

    /// The clear and the tile draws for `format`.
    ///
    /// ⚠️A unorm format, and not its sRGB twin: what a draw returns is
    /// written as it is there, n/255 as n — what a store wrote —, where an
    /// sRGB target would encode it. BGRA8 and RGBA8 unorm are what a surface
    /// is made of (`platform::Surface`), and nothing else is laid on.
    fn pipelines(&mut self, engine: &Engine, format: wgpu::TextureFormat) -> Option<[wgpu::RenderPipeline; 2]> {
        if let Some((_, made)) = self.pipelines.iter().find(|(of, _)| *of == format) {
            return Some(made.clone());
        }
        if storage_format(format).is_none() {
            return fail(format!("a grid screen cannot be laid on {format:?}"));
        }
        let sources = [WIDE_WGSL, RESAMPLE_WGSL, PREMULTIPLY_WGSL, COVER_WGSL, include_str!("lay.wgsl")];
        let made = ["lay_clear", "lay_tile"]
            .map(|entry| render_pipeline(engine, &sources, ("cover", entry), Default::default(), format, None));
        self.pipelines.push((format, made.clone()));
        Some(made)
    }

    /// The pixels `rect` of `target`, [left, top, right, bottom): clear, and
    /// each of `laid` over the pixels whose centres its `onto` holds, by R1
    /// from its `from` ([`laid_by`]) — where two hold one pixel either may land,
    /// which no row lays —, premultiplied as Flutter reads a surface. The rest of `target` is left
    /// as it was. Submits the work and returns. None, with the last error, for a rect
    /// not in the target, a target made to be no render target or of a format
    /// none is laid on, or a tile laid from past its picture, from no box or
    /// onto none.
    ///
    /// DRAWN, the clear and then each tile, in ONE render pass: a draw lands
    /// before the next on the pixels both make, and nothing stands between
    /// them. 🔬F-658-Q3 (유저 2026-12-08, 「칸마다 진짜 그림을 빠르게 —
    /// 구조로」), the Surface Pro 11: the tiles were a compute dispatch each
    /// onto the one storage screen, and DX12 puts a barrier between two
    /// dispatches that store to one texture (wgpu-hal 30.0.1) — one
    /// dispatch over a tile's pixels took 564 µs of the GPU, the same
    /// pixels as 36 dispatches 1794 µs. Agreed with 브러시/렌더링 (F-658,
    /// 12-08 23:45): the bytes are a store's where the target is unorm,
    /// nothing blends and a fragment returns the word a store put.
    ///
    /// 🚨IT DOES NOT WAIT, as the screen's composite does not
    /// ([`Composite::show`](crate::kernels::composite::Composite::show) has
    /// why): what hands the screen to Flutter waits off the thread that
    /// asked ([`Engine::done_then`], the app's screen texture). ↩️It waited
    /// here till 2026-11-12 — on the thread that builds the app's frames,
    /// whenever a row changed, a scroll passed what the screen held or the
    /// panel grew (the-grid-lay-waits-on-the-ui-thread; the same law as
    /// a-float-in-hand-draws-the-frame-as-it-stands-Q2).
    pub(crate) fn lay(&mut self, engine: &Engine, target: &wgpu::Texture, rect: [u32; 4], laid: &[Laid]) -> Option<()> {
        let [left, top, right, bottom] = rect;
        if left >= right || top >= bottom || right > target.width() || bottom > target.height() {
            return fail(format!(
                "{rect:?} is no rectangle of a {} × {} screen",
                target.width(),
                target.height()
            ));
        }
        if !target.usage().contains(wgpu::TextureUsages::RENDER_ATTACHMENT) {
            return fail(format!(
                "a {:?} screen made to be no render target is not laid on",
                target.format()
            ));
        }
        let [clear, tile] = self.pipelines(engine, target.format())?;
        let mut made = Vec::with_capacity(laid.len());
        for one in laid {
            let (picture, map) = mapped(one, target)?;
            if let Some(pixels) = covered(one.onto, rect) {
                made.push((pixels, picture, map));
            }
        }
        let drawn = drawn(engine, &self.records, &tile, &made);
        let screen = target.create_view(&wgpu::TextureViewDescriptor::default());
        let mut encoder = engine.device().create_command_encoder(&wgpu::CommandEncoderDescriptor::default());
        {
            let mut pass = encoder.begin_render_pass(&wgpu::RenderPassDescriptor {
                label: Some("grid lay"),
                color_attachments: &[Some(wgpu::RenderPassColorAttachment {
                    view: &screen,
                    depth_slice: None,
                    resolve_target: None,
                    ops: wgpu::Operations { load: wgpu::LoadOp::Load, store: wgpu::StoreOp::Store },
                })],
                ..Default::default()
            });
            pass.set_pipeline(&clear);
            scissored(&mut pass, rect);
            pass.set_pipeline(&tile);
            for (pixels, group) in &drawn {
                pass.set_bind_group(0, group, &[]);
                scissored(&mut pass, *pixels);
            }
        }
        // ⚠️Mine (12-09): the screen goes on to Flutter as the stores left
        // it till now — a storage image, not a render target, whose memory
        // a driver may keep in a layout of its own. One barrier.
        land_storage_writes(&mut encoder, target);
        engine.queue.submit([encoder.finish()]);
        Some(())
    }
}

/// The bytes of a tile's record (lay.wgsl `Laid`): its size, and R1's
/// words.
const RECORD_BYTES: u64 = (2 + ResampleMap::WORDS as u64) * 4;

/// Each of `made` — the pixels it makes, its picture and R1's map — with
/// the group `tile` draws it by: its picture, and its record on the ONE
/// buffer of the lay's records, kept from one lay to the next
/// ([`GridLay::records`]) and written on the queue ahead of the lay's one
/// submit, as the grid's tiles' words are (`GridTile::encode`) — at an
/// offset the device binds.
///
/// 🔬F-658-Q3 (the Surface Pro 11, 12-09, the q3 hand on AMMI OP): the
/// lay's body on the engine's thread took 1.4–3.6 ms of a zoom step's
/// first present, past the GPU's own 3.5 ms at the median — and the step
/// waits 4 ms for both. ↩️It made a buffer for each tile's record, each
/// one mapped, filled and unmapped. ↩️Then one for each lay, till
/// 브러시/렌더링 (F-658, 12-09 01:11) named the stops a buffer made costs
/// (`EngineThread` has them: every stop of 33 ms and more as S5_BA's first
/// frame was filled was the allocator making a block for one buffer).
fn drawn(
    engine: &Engine,
    records: &Work,
    tile: &wgpu::RenderPipeline,
    made: &[([u32; 4], &wgpu::Texture, ResampleMap)],
) -> Vec<([u32; 4], wgpu::BindGroup)> {
    if made.is_empty() {
        return Vec::new();
    }
    let align = u64::from(engine.device().limits().min_storage_buffer_offset_alignment);
    let stride = RECORD_BYTES.next_multiple_of(align);
    let mut words = vec![0u32; made.len() * (stride / 4) as usize];
    for (record, (_, picture, map)) in words.chunks_exact_mut((stride / 4) as usize).zip(made) {
        record[0] = picture.width();
        record[1] = picture.height();
        record[2..2 + ResampleMap::WORDS].copy_from_slice(&map.words());
    }
    let bytes = le_bytes(&words);
    let records = records.of(engine, bytes.len() as u64);
    engine.queue.write_buffer(&records, 0, &bytes);
    let layout = tile.get_bind_group_layout(0);
    let size = std::num::NonZeroU64::new(RECORD_BYTES);
    (0..)
        .zip(made)
        .map(|(at, (pixels, picture, _))| {
            let view = picture.create_view(&wgpu::TextureViewDescriptor::default());
            let record = wgpu::BufferBinding { buffer: &records, offset: at * stride, size };
            let group = engine.device().create_bind_group(&wgpu::BindGroupDescriptor {
                label: None,
                layout: &layout,
                entries: &[
                    wgpu::BindGroupEntry { binding: 0, resource: wgpu::BindingResource::Buffer(record) },
                    wgpu::BindGroupEntry { binding: 1, resource: wgpu::BindingResource::TextureView(&view) },
                ],
            });
            (*pixels, group)
        })
        .collect()
}

/// The cover triangle (shared/cover.wgsl) drawn with what `pass` has
/// set onto the pixels [left, top, right, bottom) alone — those whose
/// centres lie in the scissor's rectangle, which are exactly its pixels.
fn scissored(pass: &mut wgpu::RenderPass, [left, top, right, bottom]: [u32; 4]) {
    pass.set_scissor_rect(left, top, right - left, bottom - top);
    pass.draw(0..3, 0..1);
}

/// `laid`'s picture, and R1's map from `target`'s pixels to the part of it laid
/// — None, with the last error, where its boxes cannot be laid or its
/// picture was not made ([`GridPicture::texture`]).
fn mapped<'a>(laid: &Laid<'a>, target: &wgpu::Texture) -> Option<(&'a wgpu::Texture, ResampleMap)> {
    let Laid { picture, from, onto } = laid;
    let texture = picture.texture()?;
    let (width, height) = (f64::from(texture.width()), f64::from(texture.height()));
    let [x0, y0, x1, y1] = *from;
    let inside = 0.0 <= x0 && x0 < x1 && x1 <= width && 0.0 <= y0 && y0 < y1 && y1 <= height;
    if !inside {
        return fail(format!("a tile laid from {from:?} of its {width} × {height} pixels"));
    }
    let [u0, v0, u1, v1] = *onto;
    if !(u0 < u1 && v0 < v1 && onto.iter().all(|edge| edge.is_finite())) {
        return fail(format!("a tile laid onto {onto:?}"));
    }
    let (along, down) = ((x1 - x0) / (u1 - u0), (y1 - y0) / (v1 - v0));
    let inverse = [along, 0.0, x0 - u0 * along, 0.0, down, y0 - v0 * down, 0.0, 0.0, 1.0];
    ResampleMap::new(inverse, 1.0, laid_by(), target.width(), target.height())
        .or_else(|| fail(format!("a tile laid from {from:?} onto {onto:?} lands nothing")))
        .map(|map| (texture, map))
}

/// The pixels of `rect` whose centres `onto` holds, [left, top, right,
/// bottom) — None where it holds none.
fn covered(onto: [f64; 4], [left, top, right, bottom]: [u32; 4]) -> Option<[u32; 4]> {
    // A pixel p's centre p + ½ is in [a, b) when ⌈a − ½⌉ ≤ p < ⌈b − ½⌉.
    let first = |edge: f64, low: u32, high: u32| (edge - 0.5).ceil().clamp(f64::from(low), f64::from(high)) as u32;
    let [u0, v0, u1, v1] = onto;
    let pixels = [first(u0, left, right), first(v0, top, bottom), first(u1, left, right), first(v1, top, bottom)];
    (pixels[0] < pixels[2] && pixels[1] < pixels[3]).then_some(pixels)
}

/// How a tile is laid: the one texel where a screen pixel's centre lands
/// — at whole pixels R1's copy, which any mode takes there.
///
/// ⚠️Mine (11-08): NOT BLEND. R1 reads nothing past a tile's edges (its
/// host's texel is 0 there, resample.wgsl's contract), so Blend's tent
/// fades a tile toward its edge wherever it lands off whole pixels or is
/// stretched — a line of less ink at every span's edge, where a row's
/// paint (`drawImageRect`, FilterQuality.low) clamps to the edge and joins
/// its tiles. Nearest joins them as they are. What it costs: a tile a span
/// stands on while it is rastered (a zoom's) is stretched by whole texels,
/// not smoothed, and a tile at a fraction of a pixel stands on the nearest
/// pixel, not between two (`standInFor`, timeline_grid_tile_store.dart).
/// ↩️Its host's texel has not been 0 past an edge since 11-09: a hair past
/// one reads the tile's own (lay.wgsl's `resample_texel`). Whether that
/// ends Blend's fade was not tried.
fn laid_by() -> ResampleMode {
    ResampleMode::Nearest
}
