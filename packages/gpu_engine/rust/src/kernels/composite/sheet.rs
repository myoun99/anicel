//! A view's composite of the screens it shows through one camera, kept as
//! one texture of their world's pixels with its halvings: made again where
//! what it shows changed, by the composite's one walk, and drawn through
//! the camera by the GPU's own filter (drawn.rs).
//!
//! 🗣️유저 2026-12-13 (the-galaxy-tab-canvas-went-slow-on-build-1095-Q18,
//! 「합성본 한 장을 GPU 필터로 줄이기(구조)」 — 「겸사겸사 다른플랫폼도
//! 좋아지는 근본적인 통일안」): 🔬on the Galaxy Tab S9 a show read the
//! pool's tiles through the camera at 21–48 ms a frame, the one texture
//! drawn by a render pass at 2–7 ms (Surface Pro 11: 5–17 against 1.0–1.5).
//! ⚠️What it costs: the world's pixels once more, RGBA8, and a third of
//! that for the halvings, for each camera a view shows at once.

use std::num::NonZeroU64;
use std::sync::{Mutex, PoisonError};

use crate::device::{Encoding, Engine};
use crate::fail;
use crate::kernels::shared::{
    CEILING, Encoded, Kernel, ResampleMode, encode_on, flat, storage_format, words_buffer,
};

use super::screen::{Camera, Screen, ShowStep, show_screens_on};
use super::{Budget, Composite};

/// The world pixels `world` composited, premultiplied as a surface holds
/// them, its texel (0, 0) the world's pixel (left, top), and each halving
/// of it on a level of its own down to [`HALVINGS`].
pub(crate) struct Sheet {
    texture: wgpu::Texture,
    world: [i32; 4],
    /// The WGSL format its texels are stored in ([`storage_format`]).
    token: &'static str,
    /// Each of its levels, for a halving to read or make.
    levels: Vec<wgpu::TextureView>,
    /// For each halving, the texels of its first level — [left, top,
    /// right, bottom) — laid since it was last made of them: each made as a
    /// draw reads it ([`Sheet::halved`]). Its first level's is none.
    ///
    /// 🔬NOT AS IT IS LAID (Galaxy Tab S9, 12-13, `drawn_cost.rs`): a pen's
    /// show laid a tile, halved it and drew it in 5.8 ms where the walk drew
    /// it in 2.5 — 2.8 of them the halvings, which a screen read at 50% or
    /// over reads none of, and one at 40% two of four.
    unhalved: Mutex<Vec<Option<[u32; 4]>>>,
}

/// The halvings a sheet keeps: down to Blend's ceiling, 1/16, which the
/// walk's tent reaches no further than either — under it a screen aliases,
/// the price decided on (F-610-Q4, 🗣️유저 2026-11-19: 「애초에 12.5%밑에서는
/// 정확도는 의미없어」; screen.rs `show_screens`). 🔬Each level is a dispatch
/// of a sheet laid again: on the Galaxy Tab S9, one tile laid again with
/// every halving down to a texel took 7.3 ms.
const HALVINGS: u32 = (CEILING as u32).ilog2();

/// The halving of a sheet stored in the WGSL format `token`
/// ([`storage_format`]), compiled where it is first asked for.
pub(crate) fn halving(engine: &Engine, token: &str) -> Kernel {
    Kernel::of(engine, &[&include_str!("halve.wgsl").replace("__FORMAT__", token)], "halve")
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
        let Some(token) = storage_format(format) else {
            return fail(format!("a sheet cannot be stored as {format:?}"));
        };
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
            mip_level_count: (32 - width.max(height).leading_zeros()).min(HALVINGS + 1),
            sample_count: 1,
            dimension: wgpu::TextureDimension::D2,
            format,
            usage: wgpu::TextureUsages::TEXTURE_BINDING
                | wgpu::TextureUsages::STORAGE_BINDING
                | wgpu::TextureUsages::COPY_SRC,
            view_formats: &[],
        });
        let levels = (0..texture.mip_level_count())
            .map(|at| {
                texture.create_view(&wgpu::TextureViewDescriptor {
                    base_mip_level: at,
                    mip_level_count: Some(1),
                    ..Default::default()
                })
            })
            .collect::<Vec<_>>();
        let unhalved = Mutex::new(vec![None; levels.len()]);
        Some(Self { texture, world, token, levels, unhalved })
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

    /// What it keeps: its texels and its halvings', four bytes each.
    pub(crate) fn bytes(&self) -> u64 {
        (0..self.texture.mip_level_count())
            .map(|at| {
                let side = |of: u32| u64::from((of >> at).max(1));
                side(self.texture.width()) * side(self.texture.height()) * 4
            })
            .sum()
    }

    pub(crate) fn texture(&self) -> &wgpu::Texture {
        &self.texture
    }

    /// `rows` of `screens` composited in normal, bottom to top, onto its
    /// texels over the world pixels `changed` — [left, top, right, bottom)
    /// — by the composite's walk, each screen's canvas copied pixel for
    /// pixel ([`ShowStep::Screen`] through no camera but the sheet's place),
    /// encoded on `encoding` after what it holds, on the engine's thread;
    /// its halvings are made of it as a draw reads them ([`Self::halved`]).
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
        show_screens_on(encoding, screens, &steps, engine, composite, &self.texture, rect, budget)?;
        let mut unhalved = self.unhalved.lock().unwrap_or_else(PoisonError::into_inner);
        for laid in unhalved.iter_mut().skip(1) {
            *laid = Some(laid.map_or(rect, |[l, t, r, b]| {
                [l.min(rect[0]), t.min(rect[1]), r.max(rect[2]), b.max(rect[3])]
            }));
        }
        Some(())
    }

    /// Its halvings down to level `through` made again over what was laid
    /// since each was last made, the finest first, encoded on `encoding`
    /// after what it holds (halve.wgsl): what a draw that reads them asks
    /// first (drawn.rs). One a draw reads none of is left as it is till one
    /// does — a level is made again over no less than the one above it, so
    /// each is made of one whole where it reads it.
    pub(crate) fn halved(&self, engine: &Engine, encoding: &mut Encoding, through: u32) {
        let mut unhalved = self.unhalved.lock().unwrap_or_else(PoisonError::into_inner);
        let through = (through as usize).min(unhalved.len() - 1);
        let made: Vec<(u32, [u32; 4])> = (1..=through)
            .filter_map(|at| Some((at as u32, unhalved[at].take()?)))
            .collect();
        drop(unhalved);
        if made.is_empty() {
            return;
        }
        let align = u64::from(engine.device().limits().min_uniform_buffer_offset_alignment);
        let stride = 16u64.next_multiple_of(align);
        let mut words = vec![0u32; made.len() * (stride / 4) as usize];
        let mut groups = Vec::with_capacity(made.len());
        for ((at, laid), record) in made.iter().zip(words.chunks_exact_mut((stride / 4) as usize)) {
            // What the texels `laid` reach of it, each halving's floor and
            // ceiling taken in turn: [l >> at, ⌈r / 2^at⌉), within its side.
            let side = |of: u32| (of >> at).max(1);
            let [left, top, right, bottom] = *laid;
            let right = right.div_ceil(1 << at).min(side(self.texture.width()));
            let bottom = bottom.div_ceil(1 << at).min(side(self.texture.height()));
            let (left, top) = (left >> at, top >> at);
            let (across, down) = (right - left, bottom - top);
            record[..4].copy_from_slice(&[left, top, across, down]);
            groups.push((across, down));
        }
        let records = words_buffer(engine, "halved", &words, wgpu::BufferUsages::UNIFORM);
        let kernel = halving(engine, self.token);
        let pass = kernel.pipeline(engine);
        for (k, (&(at, _), &(across, down))) in made.iter().zip(&groups).enumerate() {
            let record = wgpu::BufferBinding { buffer: &records, offset: k as u64 * stride, size: NonZeroU64::new(16) };
            let level = |at: u32| wgpu::BindingResource::TextureView(&self.levels[at as usize]);
            let bound = vec![
                wgpu::BindGroupEntry { binding: 0, resource: wgpu::BindingResource::Buffer(record) },
                wgpu::BindGroupEntry { binding: 1, resource: level(at - 1) },
                wgpu::BindGroupEntry { binding: 2, resource: level(at) },
            ];
            let groups = flat((across.div_ceil(8), down.div_ceil(8)));
            encode_on(engine, encoding.encoder(), &[Encoded { pipeline: pass, bound, groups }]);
        }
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

    /// Test seam: [`Self::halved`] submitted on its own.
    #[cfg(test)]
    pub(crate) fn halved_now(&self, engine: &Engine) {
        engine.on_thread(|| {
            let mut encoding = Encoding::new(engine);
            self.halved(engine, &mut encoding, u32::MAX);
            encoding.submit();
        });
    }
}
