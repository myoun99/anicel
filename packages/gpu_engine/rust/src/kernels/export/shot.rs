//! A frame the export makes of a shot (gpu-export-path ①⑵): the picture a
//! surface shows laid over the frame's ground, cut at the canvas's edge
//! where a view cuts it — `shot.wgsl` has the pass, `laid_over.wgsl` the
//! law.

use std::sync::OnceLock;

use super::lay::region;
use super::{Cover, Dispatch, Picture, Plane, Shown, over_bands};
use crate::device::Engine;
use crate::fail;
use crate::kernels::blend::BLEND_WGSL;
use crate::kernels::shared::{
    ISQRT_WGSL, PREMULTIPLY_WGSL, TILE_WGSL, buffer_holds, kept_or_made, pipeline_with, room,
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
                include_str!("covering.wgsl"),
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
        // Every word of it is put here, over what its last holder left.
        let frame = Shown::made(engine.exported.of_a_frame(engine, bytes), picture);
        let [left, top, right, bottom] = region(&frame, within).map(|edge| edge.max(0) as u32);
        let words = picture.rows_words();
        let view = texture.create_view(&wgpu::TextureViewDescriptor::default());
        over_bands(
            engine,
            self.pipeline(engine),
            (Dispatch { rows: 0..height, unit: 1, across: width.div_ceil(64) }, room),
            [
                (2, Some(Plane { rows: frame.rows.buffer(), words: &words })),
                (3, Cover::plane(cover, &Cover::under(&words))),
            ],
            &[wgpu::BindGroupEntry { binding: 1, resource: wgpu::BindingResource::TextureView(&view) }],
            |band, bases| {
                let [frame_base, cover_base] = bases.map(|base| base as u32);
                let covered = u32::from(cover.is_some());
                vec![width, band.start, ground, left, top, right, bottom, covered, frame_base, cover_base, 0, 0]
            },
        )?;
        Some(frame)
    }
}
