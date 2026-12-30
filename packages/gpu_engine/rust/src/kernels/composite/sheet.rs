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
/// them, its texel (0, 0) the world's pixel (left, top) — on a texture that
/// may be larger than the world, whose texels past it nothing reads: a draw
/// is told the world's size (drawn.rs `record_of`), not the texture's.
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

/// `world` and the pixels round it, on which nothing is drawn: what a tent
/// reads past a picture's edge, read off the sheet as any other
/// (drawn.wgsl) — a sheet has no edge of its own to a picture.
fn ringed([left, top, right, bottom]: [i32; 4]) -> [i32; 4] {
    [left.saturating_sub(1), top.saturating_sub(1), right.saturating_add(1), bottom.saturating_add(1)]
}

/// The width and height of the world pixels `world`, [left, top, right,
/// bottom): none across where it holds no pixel.
fn size_of([left, top, right, bottom]: [i32; 4]) -> (u32, u32) {
    ((right - left).max(0) as u32, (bottom - top).max(0) as u32)
}

/// How many texels a texture of `size` holds.
fn texels((width, height): (u32, u32)) -> u64 {
    u64::from(width) * u64::from(height)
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
        Self::sized(engine, world, format, (0, 0))
    }

    /// [`Self::new`] on a texture of `size` texels, or the ringed world's
    /// where it has more.
    fn sized(engine: &Engine, world: [i32; 4], format: wgpu::TextureFormat, size: (u32, u32)) -> Option<Self> {
        if storage_format(format).is_none() {
            return fail(format!("a sheet cannot be stored as {format:?}"));
        }
        let [left, top, right, bottom] = world;
        if left >= right || top >= bottom {
            return fail(format!("a sheet over {world:?} holds no pixel"));
        }
        if !Self::fits(engine, world) {
            let most = engine.device().limits().max_texture_dimension_2d;
            return fail(format!("a sheet over {world:?} is past the device's {most} texels a side"));
        }
        let world = ringed(world);
        let of_it = size_of(world);
        let (width, height) = (size.0.max(of_it.0), size.1.max(of_it.1));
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
        let most = i64::from(engine.device().limits().max_texture_dimension_2d) - 2;
        left < right && top < bottom && right - left <= most && bottom - top <= most
    }

    /// The world pixels it holds, [left, top, right, bottom), their ring
    /// ([`ringed`]) with them.
    pub(crate) fn world(&self) -> [i32; 4] {
        self.world
    }

    /// It over the world pixels `world` stored as `format`: itself where
    /// that is what it holds; its texture over `world` where that is
    /// stored so and holds it, no more than twice over — none of what it
    /// laid stays, each texel lying at the new world's place; else a sheet
    /// of its own, as large as its texture and `world` both
    /// where that holds `world` no more than twice over, else `world`'s
    /// size. Whether it is as it was laid: where it is itself; none of it
    /// is otherwise. None, saying why, where no sheet of the device's is one
    /// over `world` — it stays as it was.
    ///
    /// 🔬A SHEET IS NOT MADE AGAIN FOR EACH FRAME'S WORLD (card
    /// a-twelve-row-screen-stack-takes-38-ms-of-the-galaxys-engine-thread,
    /// 브러시/렌더링 12-15): a played cut's frames each hold the page and
    /// what their rows reach past it (the app's `StackedFrame.extent`), a
    /// world of their own — and a sheet of each world's size was a texture
    /// of tens of MB made at every frame. On the Galaxy Tab S9 a probe of
    /// two frames a tile apart held the engine's thread 21.7–23.1 ms a
    /// frame against 3.0–3.5 for two of one world, its GPU 34.7–36.8 ms
    /// against 15.0–15.6 (`drawn_cost.rs`) — and a 12-row cut's playback
    /// held it 38 ms (the debug window; an atrace: some 40 ms running on
    /// its biggest core, none of it waiting). As large as both, two worlds
    /// shown by turns come to one texture. ⏳That the playback's frames
    /// stand on worlds apart was read from the app's code, not measured in
    /// it: the debug window says after this.
    ///
    /// ⏳TWICE OVER IS MY NUMBER, NOT MEASURED: the frames of one cut reach
    /// past their page by what their rows hold, well within it of each
    /// other; a view gone on to a world far smaller keeps no texture of the
    /// one before.
    pub(crate) fn over(&mut self, engine: &Engine, world: [i32; 4], format: wgpu::TextureFormat) -> Option<bool> {
        let ring = ringed(world);
        if (self.world, self.format()) == (ring, format) {
            return Some(true);
        }
        let (width, height) = size_of(ring);
        let (kept_width, kept_height) = (self.texture.width(), self.texture.height());
        let twice = |(across, down): (u32, u32)| u64::from(across) * u64::from(down) <= 2 * texels((width, height));
        if self.format() == format && kept_width >= width && kept_height >= height && twice((kept_width, kept_height)) {
            self.world = ring;
            return Some(false);
        }
        let both = (kept_width.max(width), kept_height.max(height));
        let size = if self.format() == format && twice(both) { both } else { (0, 0) };
        *self = Self::sized(engine, world, format, size)?;
        Some(false)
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

    /// The world's width and height in a draw's record word (drawn.rs
    /// `record_of`): the width in the low half — the device holds no more
    /// than 2^16 texels a side.
    pub(crate) fn world_word(&self) -> u32 {
        let (width, height) = size_of(self.world);
        width | height << 16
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
