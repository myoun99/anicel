//! A view's composite of the screens it shows through one camera, kept as
//! one texture of their world's pixels: made again where what it shows
//! changed, by the composite's one walk, and drawn through the camera by
//! the GPU's own filter (drawn.rs).
//!
//! 🗣️유저 2026-12-13 (the-galaxy-tab-canvas-went-slow-on-build-1095-Q18,
//! 「합성본 한 장을 GPU 필터로 줄이기(구조)」 — 「겸사겸사 다른플랫폼도
//! 좋아지는 근본적인 통일안」): 🔬on the Galaxy Tab S9 a show read the
//! pool's tiles through the camera at 21–48 ms a frame, the one texture
//! drawn by a render pass at 2–7 ms (Surface Pro 11: 5–17 against 1.0–1.5).
//! ⚠️What it costs: the world's pixels once more, RGBA8, for each run of
//! screens a view shows at once (shown.rs).
//!
//! 🚨ONE TEXTURE, NO HALVINGS (F-610-Q4, 🗣️유저 2026-11-19: 「6.25밑에서
//! 두번째소재 만들고 들고있는게 별로잖아」 · F-610 「소재는 딱 하나만」 — the
//! rendering law's 「축소용 그림을 따로 만들어 들지 않는다」): a draw under 50%
//! takes R1's tent over the sheet's own texels (drawn.wgsl). ↩️12-13 it
//! kept its halvings down to 1/16, a third more, and read between two —
//! brought back past that law unasked, and taken out the same day.

use crate::device::{Encoding, Engine};
use crate::fail;
use crate::kernels::shared::{ResampleMode, storage_format};

use super::screen::{Camera, Screen, ShowStep, show_screens_on};
use super::{Budget, Composite};

/// The world pixels `world` composited, premultiplied as a surface holds
/// them, its texel (0, 0) the world's pixel (left, top).
pub(crate) struct Sheet {
    texture: wgpu::Texture,
    world: [i32; 4],
}

/// A screen a sheet lays: which of the screens, at what opacity in
/// normal — 65535 whole.
#[derive(Clone, Copy, Debug)]
pub(crate) struct SheetRow {
    pub(crate) screen: usize,
    pub(crate) opacity: u32,
}

impl Sheet {
    /// A sheet of nothing laid yet over the world pixels `world`, [left,
    /// top, right, bottom), stored as a screen of `format` is — so the walk
    /// that lays it is the pass compiled for the screens (`Composite::
    /// showing`). None over no pixel, past the most texels a side the
    /// device holds — a world a view shows the way it did before
    /// (`GpuScreen.showStack`) —, or of a format the composite stores none
    /// of, saying so.
    pub(crate) fn new(engine: &Engine, world: [i32; 4], format: wgpu::TextureFormat) -> Option<Self> {
        if storage_format(format).is_none() {
            return fail(format!("a sheet cannot be stored as {format:?}"));
        }
        let [left, top, right, bottom] = world.map(i64::from);
        if left >= right || top >= bottom {
            return fail(format!("a sheet over {world:?} holds no pixel"));
        }
        let most = i64::from(engine.device().limits().max_texture_dimension_2d);
        if right - left > most || bottom - top > most {
            return fail(format!("a sheet over {world:?} is past the device's {most} texels a side"));
        }
        let (width, height) = ((right - left) as u32, (bottom - top) as u32);
        let texture = engine.device().create_texture(&wgpu::TextureDescriptor {
            label: Some("a sheet"),
            size: wgpu::Extent3d { width, height, depth_or_array_layers: 1 },
            mip_level_count: 1,
            sample_count: 1,
            dimension: wgpu::TextureDimension::D2,
            format,
            usage: wgpu::TextureUsages::TEXTURE_BINDING
                | wgpu::TextureUsages::STORAGE_BINDING
                | wgpu::TextureUsages::COPY_SRC,
            view_formats: &[],
        });
        Some(Self { texture, world })
    }

    /// Whether a sheet over the world pixels `world` is one the device
    /// holds: some pixel, and no more texels a side than it takes.
    pub(crate) fn fits(engine: &Engine, world: [i32; 4]) -> bool {
        let [left, top, right, bottom] = world.map(i64::from);
        let most = i64::from(engine.device().limits().max_texture_dimension_2d);
        left < right && top < bottom && right - left <= most && bottom - top <= most
    }

    /// The world pixels it holds, [left, top, right, bottom).
    pub(crate) fn world(&self) -> [i32; 4] {
        self.world
    }

    /// The format it is stored in.
    pub(crate) fn format(&self) -> wgpu::TextureFormat {
        self.texture.format()
    }

    /// What it keeps: its texels, four bytes each.
    pub(crate) fn bytes(&self) -> u64 {
        u64::from(self.texture.width()) * u64::from(self.texture.height()) * 4
    }

    pub(crate) fn texture(&self) -> &wgpu::Texture {
        &self.texture
    }

    /// `rows` of `screens` composited in normal, bottom to top, onto its
    /// texels over the world pixels `changed` — [left, top, right, bottom)
    /// — by the composite's walk, each screen's canvas copied pixel for
    /// pixel ([`ShowStep::Screen`] through no camera but the sheet's place),
    /// encoded on `encoding` after what it holds, on the engine's thread.
    /// The rest is kept as it was.
    #[allow(clippy::too_many_arguments)]
    pub(crate) fn lay(
        &self,
        encoding: &mut Encoding,
        engine: &Engine,
        composite: &Composite,
        screens: &[&Screen],
        rows: &[SheetRow],
        changed: [i32; 4],
        budget: Budget,
    ) -> Option<()> {
        let [left, top, right, bottom] = self.world;
        let [x0, y0, x1, y1] = changed;
        let inside = [x0.max(left), y0.max(top), x1.min(right), y1.min(bottom)];
        if inside[0] >= inside[2] || inside[1] >= inside[3] {
            return Some(());
        }
        let rect = [inside[0] - left, inside[1] - top, inside[2] - left, inside[3] - top].map(|edge| edge as u32);
        let camera = Camera {
            inverse: [1.0, 0.0, f64::from(left), 0.0, 1.0, f64::from(top)],
            mode: ResampleMode::Nearest,
        };
        let steps: Vec<ShowStep> = rows
            .iter()
            .map(|row| ShowStep::Screen { screen: row.screen, camera, opacity: row.opacity })
            .collect();
        show_screens_on(encoding, screens, &steps, engine, composite, &self.texture, rect, budget).map(drop)
    }

    /// Test seam: [`Self::lay`] submitted on its own.
    #[cfg(test)]
    pub(crate) fn laid(
        &self,
        engine: &Engine,
        composite: &Composite,
        screens: &[&Screen],
        rows: &[SheetRow],
        changed: [i32; 4],
        budget: Budget,
    ) -> Option<()> {
        engine.on_thread(|| {
            let mut encoding = Encoding::new(engine);
            let laid = self.lay(&mut encoding, engine, composite, screens, rows, changed, budget);
            encoding.submit();
            laid
        })
    }
}
