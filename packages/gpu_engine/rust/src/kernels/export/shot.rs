//! A frame the export makes of a shot (gpu-export-path ①⑵): the picture a
//! surface shows laid over the frame's ground, cut at the canvas's edge
//! where a view cuts it — `shot.wgsl` has the pass, `laid_over.wgsl` the
//! law.

use std::ops::Range;
use std::sync::OnceLock;

use super::lay::region;
use super::{Cover, Picture, Shown};
use crate::device::Engine;
use crate::fail;
use crate::kernels::blend::BLEND_WGSL;
use crate::kernels::shared::{
    Encoded, ISQRT_WGSL, PREMULTIPLY_WGSL, TILE_WGSL, bands, buffer_holds, encode, fits, flat, kept_or_made,
    pipeline_with, plane, room, whole, words_bound, words_buffer,
};

/// The pass that makes a frame of a shot.
pub(crate) struct Shot {
    pipeline: OnceLock<wgpu::ComputePipeline>,
}

/// What of a shot a frame takes: what a cover says of each pixel, all of it
/// where there is none, within the pixels named — [left, top, right,
/// bottom), all of them where none are.
pub(crate) type Cut<'a> = (Option<&'a Cover>, Option<[i32; 4]>);

impl Shot {
    pub(crate) const fn new() -> Self {
        Self { pipeline: OnceLock::new() }
    }

    /// Compiles the pass, so no shot waits for it.
    pub(super) fn warm(&self, engine: &Engine) {
        self.pipeline(engine);
    }

    fn pipeline(&self, engine: &Engine) -> &wgpu::ComputePipeline {
        kept_or_made(&self.pipeline, || {
            let sources = [
                TILE_WGSL,
                PREMULTIPLY_WGSL,
                ISQRT_WGSL,
                BLEND_WGSL,
                include_str!("laid_over.wgsl"),
                include_str!("shot.wgsl"),
            ];
            pipeline_with(engine, &sources, "shot_pass", &[])
        })
    }

    /// A frame of `picture`, from the top-left texel of `texture`, laid over
    /// `ground` — straight, red the low byte — as `cut` says, and the work
    /// submitted. None, with why, unless the texture is one a pass reads —
    /// a shot's (`device::storage_texture`), not a screen's —, holding the
    /// picture in 8-bit RGBA or BGRA texels, and the cover is its size.
    pub(crate) fn run(
        &self,
        engine: &Engine,
        texture: &wgpu::Texture,
        picture: Picture,
        ground: u32,
        cut: Cut,
    ) -> Option<Shown> {
        self.made_by(engine, (texture, picture), ground, cut, room(engine))
    }

    /// [`Self::run`], each pass binding no more than `room` bytes of a
    /// plane — a test's fewer than the device's, to see a frame made a band
    /// of rows at a time.
    pub(super) fn made_by(
        &self,
        engine: &Engine,
        (texture, picture): (&wgpu::Texture, Picture),
        ground: u32,
        (cover, within): Cut,
        room: u64,
    ) -> Option<Shown> {
        picture.check()?;
        let Picture { width, height } = picture;
        if !matches!(texture.format(), wgpu::TextureFormat::Rgba8Unorm | wgpu::TextureFormat::Bgra8Unorm) {
            return fail(format!("a frame shown is 8-bit RGBA or BGRA, not {:?}", texture.format()));
        }
        if !texture.usage().contains(wgpu::TextureUsages::TEXTURE_BINDING) {
            return fail("a frame is made of a shot's surface, not of a screen's".to_owned());
        }
        if width > texture.width() || height > texture.height() {
            return fail(format!(
                "a {width}x{height} picture is not in a {}x{} surface",
                texture.width(),
                texture.height()
            ));
        }
        if let Some(cover) = cover {
            cover.is_of(picture)?;
        }
        let bytes = picture.pixels() * 4;
        buffer_holds(engine, bytes)?;
        let words = |band: &Range<u32>| u64::from(band.start) * u64::from(width)..u64::from(band.end) * u64::from(width);
        let covers = |frame: &Range<u64>| cover.map(|_| frame.start / 4..frame.end.div_ceil(4));
        let step = u64::from(engine.device().limits().min_storage_buffer_offset_alignment);
        let bands = bands(0..height, 1, (room, step), |band| {
            let frame = words(&band);
            let cover = covers(&frame);
            [Some(frame), cover].into_iter().flatten().collect()
        })?;
        let groups = |band: &Range<u32>| (width.div_ceil(64), band.end - band.start);
        fits(engine, &[], bands.iter().map(groups))?;
        // Every word of it is put here, over what its last holder left.
        let frame = Shown::made(engine.exported.of_a_frame(engine, bytes), picture);
        let within = region(&frame, within).map(|edge| edge.max(0) as u32);
        // What a pass that takes no cover binds in its place.
        let nothing = plane(engine, "export shot nothing", 4);
        let mut params = Vec::new();
        let mut bound = Vec::new();
        for band in &bands {
            let frame_words = words(band);
            let (cover_bound, cover_base) = match (cover, covers(&frame_words)) {
                (Some(cover), Some(words)) => words_bound(cover.bytes(), words, step),
                _ => (nothing.as_entire_binding(), 0),
            };
            let (frame_bound, frame_base) = words_bound(frame.rows.buffer(), frame_words, step);
            let [left, top, right, bottom] = within;
            let (first_row, rows) = (band.start, band.end - band.start);
            let covered = u32::from(cover.is_some());
            let (frame_base, cover_base) = (frame_base as u32, cover_base as u32);
            let words = [
                width, first_row, rows, ground, left, top, right, bottom, covered, frame_base, cover_base, 0,
            ];
            params.push(words_buffer(engine, "export shot params", &words, wgpu::BufferUsages::UNIFORM));
            bound.push([(2, frame_bound), (3, cover_bound)]);
        }
        let view = texture.create_view(&wgpu::TextureViewDescriptor::default());
        let pipeline = self.pipeline(engine);
        let passes: Vec<Encoded> = params
            .iter()
            .zip(bound)
            .zip(&bands)
            .map(|((params, planes), band)| {
                let mut entries = whole(&[(0, params)]);
                entries.push(wgpu::BindGroupEntry { binding: 1, resource: wgpu::BindingResource::TextureView(&view) });
                entries.extend(planes.map(|(binding, resource)| wgpu::BindGroupEntry { binding, resource }));
                Encoded { pipeline, bound: entries, groups: flat(groups(band)) }
            })
            .collect();
        encode(engine, &passes);
        Some(frame)
    }
}
