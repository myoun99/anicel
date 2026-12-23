//! The screen drawn from sheets (sheet.rs) in one render pass a buffer,
//! by the GPU's own filter and blender: each step of a show as the walk
//! lays it in normal (composite.wgsl) — a sheet through its camera, a
//! buffer opened and closed at an opacity, a quadrilateral's colour or
//! checker and a cut to one by the walk's own outline (outline.wgsl).
//!
//! 🗣️유저 2026-12-13 (the-galaxy-tab-canvas-went-slow-on-build-1095-Q18
//! 「합성본 한 장을 GPU 필터로 줄이기(구조)」): 🔬on the Galaxy Tab S9 the
//! walk took 7.7 ms over its 3584 × 2560 screen reading nothing but paper,
//! and a render pass drew a sheet over it at 2.1–7.0 ms all told (card,
//! 12-13 05:16).
//!
//! ⚠️THE WALK'S FILTERS, ON THE SCREENS COMPOSITED FIRST: under 100% a
//! pixel is R1's tent over the sheet's texels — R1's Bilinear its tent at
//! the floor —, the sampler reading two neighbours a tap between them
//! where their weights put it; the walk takes the same tent over each
//! screen's tiles before it lays them on one another, so the two part by
//! roundings, and where a layer mixes other than in normal by what mixing
//! before filtering makes of it (Q18's cost: 「섞고 나서 줄이기」). At 100%
//! and over, a pixel takes the texel its centre lands on, as R1's Nearest
//! does, rounded by the blender once a draw (drawn_tests.rs says by how
//! much).

use std::sync::{Mutex, OnceLock, PoisonError};

use crate::device::{Encoding, Engine};
use crate::fail;
use crate::kernels::blend::BLEND_WGSL;
use crate::kernels::shared::{
    CEILING, COVER_WGSL, ISQRT_WGSL, PREMULTIPLY_WGSL, RESAMPLE_WGSL, ResampleMap, ResampleMode, WIDE_WGSL,
    kept_or_made, render_pipeline, storage_format, words_buffer,
};

use super::screen::{Camera, affine};
use super::sheet::Sheet;
use super::spares::Lent;
use super::{OUTLINE_WGSL, OUTLINE_WORDS, Outline, Paint, STEP_WORDS, quad_step};

/// One step of a show drawn from sheets ([`Drawn::draw`]), bottom to top —
/// on the target's own pixels.
#[derive(Clone, Copy, Debug)]
pub(crate) enum DrawStep {
    /// Sheet `sheet` through `camera` — the target's pixel to the world's
    /// —, on Blend's radius `floor` (its screens'), laid in normal at
    /// `opacity` (65535 whole).
    Sheet { sheet: usize, camera: Camera, floor: f64, opacity: u32 },
    /// Opens a transparent buffer over the one on top.
    Open,
    /// Closes the buffer on top onto the one under it, in normal at
    /// `opacity`.
    Close { opacity: u32 },
    /// A colour or a checker over an outline.
    Quad { paint: Paint, outline: Outline },
    /// The buffer on top cut to an outline.
    Within { outline: Outline },
}

/// The words of a draw's own, past its step and outline (drawn.wgsl's
/// `DRAW_OWN`): a sheet's map, tent radii, opacity and filter, its
/// world's size (`Sheet::world_word`), and R1's map (`DRAW_MAP`, 11 on);
/// a closed buffer's opacity.
const OWN_WORDS: usize = 11 + ResampleMap::WORDS;
const RECORD_WORDS: usize = STEP_WORDS + OUTLINE_WORDS + OWN_WORDS;
const RECORD_BYTES: u64 = RECORD_WORDS as u64 * 4;

/// How a sheet is read: the texel a centre lands on at 100% and over,
/// R1's tent under it — at its floor down to 50%, Bilinear, and as wide as
/// a pixel spans under that, Blend (screen.rs `Camera`, ④ the app's
/// display law).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Filter {
    Nearest = 0,
    Tent = 1,
}

impl Filter {
    fn of(mode: ResampleMode) -> Self {
        match mode {
            ResampleMode::Blend | ResampleMode::Bilinear => Filter::Tent,
            ResampleMode::Nearest | ResampleMode::Pick => Filter::Nearest,
        }
    }
}

/// The draws of one target format: [clear, sheet, quad, within, closed].
type Pipelines = [wgpu::RenderPipeline; 5];
const CLEAR: usize = 0;
const SHEET: usize = 1;
const QUAD: usize = 2;
const WITHIN: usize = 3;
const CLOSED: usize = 4;

/// What the draws are compiled of.
const SOURCES: [&str; 8] = [
    ISQRT_WGSL,
    BLEND_WGSL,
    WIDE_WGSL,
    RESAMPLE_WGSL,
    PREMULTIPLY_WGSL,
    OUTLINE_WGSL,
    COVER_WGSL,
    include_str!("drawn.wgsl"),
];

/// A buffer's format: what a group is laid on before it closes.
pub(crate) const BUFFER: wgpu::TextureFormat = wgpu::TextureFormat::Rgba8Unorm;

/// The screen's draws, compiled once a target format ([`Drawn::ready`]
/// ahead), and the sampler a tent reads two texels a tap by.
pub(crate) struct Drawn {
    made: Mutex<Vec<(wgpu::TextureFormat, Pipelines)>>,
    sampler: OnceLock<wgpu::Sampler>,
}

impl Drawn {
    pub(crate) fn new() -> Self {
        Self { made: Mutex::new(Vec::new()), sampler: OnceLock::new() }
    }

    /// Compiles the draws onto a target of `format` where the caller is,
    /// if they are not — so the first show compiles nothing
    /// (`Composite::showing`).
    pub(crate) fn ready(&self, engine: &Engine, format: wgpu::TextureFormat) {
        let _ = self.pipelines(engine, format);
    }

    /// The draws onto a target of `format`: those made, or made here —
    /// under no lock (`shared::kept_or_made` has why); two made at once
    /// keep the first through.
    fn pipelines(&self, engine: &Engine, format: wgpu::TextureFormat) -> Option<Pipelines> {
        let kept = |made: &[(wgpu::TextureFormat, Pipelines)]| {
            made.iter().find(|(of, _)| *of == format).map(|(_, kept)| kept.clone())
        };
        if let Some(kept) = kept(&self.made.lock().unwrap_or_else(PoisonError::into_inner)) {
            return Some(kept);
        }
        if storage_format(format).is_none() {
            return fail(format!("a screen cannot be drawn on {format:?}"));
        }
        let over = wgpu::BlendComponent {
            src_factor: wgpu::BlendFactor::One,
            dst_factor: wgpu::BlendFactor::OneMinusSrcAlpha,
            operation: wgpu::BlendOperation::Add,
        };
        let times = wgpu::BlendComponent {
            src_factor: wgpu::BlendFactor::Zero,
            dst_factor: wgpu::BlendFactor::Src,
            operation: wgpu::BlendOperation::Add,
        };
        let over = Some(wgpu::BlendState { color: over, alpha: over });
        let times = Some(wgpu::BlendState { color: times, alpha: times });
        let draws = [
            ("drawn_clear", None),
            ("drawn_sheet", over),
            ("drawn_quad", over),
            ("drawn_within", times),
            ("drawn_closed", over),
        ];
        let pipelines = draws.map(|(entry, blend)| render_pipeline(engine, &SOURCES, ("cover", entry), format, blend));
        let mut made = self.made.lock().unwrap_or_else(PoisonError::into_inner);
        if let Some(first) = kept(&made) {
            return Some(first);
        }
        made.push((format, pipelines.clone()));
        Some(pipelines)
    }

    fn sampler(&self, engine: &Engine) -> &wgpu::Sampler {
        kept_or_made(&self.sampler, || {
            engine.device().create_sampler(&wgpu::SamplerDescriptor {
                label: Some("a sheet's"),
                mag_filter: wgpu::FilterMode::Linear,
                min_filter: wgpu::FilterMode::Linear,
                ..Default::default()
            })
        })
    }

    /// `steps` drawn from `sheets` onto the pixels `rect` of `target` —
    /// [left, top, right, bottom) —, bottom to top, over nothing: the rest
    /// of `target` left as it was. Submits the work and waits for none of
    /// it. None, with the last error, for a rect not in the target, a
    /// target made to be no render target or of a format none is drawn on,
    /// a step naming no sheet of them, or buffers opened and closed out of
    /// turn.
    #[track_caller]
    pub(crate) fn draw(
        &self,
        engine: &Engine,
        sheets: &[&Sheet],
        steps: &[DrawStep],
        target: &wgpu::Texture,
        rect: [u32; 4],
    ) -> Option<()> {
        let by = std::panic::Location::caller();
        engine.on_thread(|| {
            let mut encoding = Encoding::by(engine, by);
            let drawn = self.draw_on(&mut encoding, engine, sheets, steps, target, rect);
            encoding.submit();
            drawn
        })
    }

    /// [`Drawn::draw`] encoded on `encoding` after what it holds, on the
    /// engine's thread.
    pub(crate) fn draw_on(
        &self,
        encoding: &mut Encoding,
        engine: &Engine,
        sheets: &[&Sheet],
        steps: &[DrawStep],
        target: &wgpu::Texture,
        rect: [u32; 4],
    ) -> Option<()> {
        let [left, top, right, bottom] = rect;
        if left >= right || top >= bottom || right > target.width() || bottom > target.height() {
            return fail(format!("{rect:?} is no rectangle of a {} × {} screen", target.width(), target.height()));
        }
        if !target.usage().contains(wgpu::TextureUsages::RENDER_ATTACHMENT) {
            return fail(format!("a {:?} screen made to be no render target is not drawn on", target.format()));
        }
        let segments = segments(steps)?;
        let onto = self.pipelines(engine, target.format())?;
        let buffered = if segments.len() > 1 { Some(self.pipelines(engine, BUFFER)?) } else { None };
        let records = records(engine, sheets, steps)?;
        // This show is the compose of the buffers it takes: what it did not
        // take of those kept is let go of as it ends (spares.rs) — after
        // its own are back, as they are let go of before it.
        let _drawing = engine.drawn_spares.composing();
        let buffers: Vec<Lent<wgpu::Texture>> = (1..segments.iter().map(|each| each.onto + 1).max().unwrap_or(1))
            .map(|_| buffer(engine, target.width(), target.height()))
            .collect();
        let views: Vec<wgpu::TextureView> = std::iter::once(target)
            .chain(buffers.iter().map(Lent::texture))
            .map(|texture| texture.create_view(&wgpu::TextureViewDescriptor::default()))
            .collect();
        let sheets_read = sheets
            .iter()
            .map(|sheet| sheet.texture().create_view(&wgpu::TextureViewDescriptor::default()))
            .collect::<Vec<_>>();
        let sampler = self.sampler(engine);
        let encoder = encoding.encoder();
        for segment in &segments {
            let pipelines = if segment.onto == 0 { &onto } else { buffered.as_ref()? };
            let load = if segment.cleared { wgpu::LoadOp::Clear(wgpu::Color::TRANSPARENT) } else { wgpu::LoadOp::Load };
            let mut pass = encoder.begin_render_pass(&wgpu::RenderPassDescriptor {
                label: Some("screen drawn"),
                color_attachments: &[Some(wgpu::RenderPassColorAttachment {
                    view: &views[segment.onto],
                    depth_slice: None,
                    resolve_target: None,
                    ops: wgpu::Operations { load, store: wgpu::StoreOp::Store },
                })],
                ..Default::default()
            });
            // A buffer is the target's size, its pixels the target's: the
            // rect is all any draw makes of either.
            pass.set_scissor_rect(left, top, right - left, bottom - top);
            for draw in &segment.draws {
                let (kind, group) = match *draw {
                    Draw::Clear => (CLEAR, None),
                    Draw::Step(at, closed) => {
                        let kind = kind_of(&steps[at]);
                        let texture = match (&steps[at], closed) {
                            (DrawStep::Sheet { sheet, .. }, _) => Some(sheets_read.get(*sheet)?),
                            (_, Some(buffer)) => Some(&views[buffer]),
                            _ => None,
                        };
                        let sampler = match &steps[at] {
                            DrawStep::Sheet { .. } => Some(sampler),
                            _ => None,
                        };
                        (kind, Some(bound(engine, &pipelines[kind], &records, at, texture, sampler)))
                    }
                };
                pass.set_pipeline(&pipelines[kind]);
                if let Some(group) = &group {
                    pass.set_bind_group(0, group, &[]);
                }
                pass.draw(0..3, 0..1);
            }
        }
        Some(())
    }
}

/// The draw of a floor: a quadrilateral's own (drawn.wgsl `drawn_quad`),
/// laid UNDER what a whole target holds — so it is seen where that shows
/// through, by as much as it does, and the target ends opaque where the
/// floor is. Kept by its caller, onto targets of one format
/// (`platform/under.rs`).
#[cfg(windows)]
pub(crate) struct Floor(wgpu::RenderPipeline);

#[cfg(windows)]
impl Floor {
    pub(crate) fn onto(engine: &Engine, format: wgpu::TextureFormat) -> Self {
        let under = wgpu::BlendComponent {
            src_factor: wgpu::BlendFactor::OneMinusDstAlpha,
            dst_factor: wgpu::BlendFactor::One,
            operation: wgpu::BlendOperation::Add,
        };
        let under = Some(wgpu::BlendState { color: under, alpha: under });
        Self(render_pipeline(engine, &SOURCES, ("cover", "drawn_quad"), format, under))
    }

    /// `paint` under all `target` holds, encoded on `encoder`.
    pub(crate) fn lie_under(
        &self,
        engine: &Engine,
        encoder: &mut wgpu::CommandEncoder,
        target: &wgpu::Texture,
        paint: Paint,
    ) -> Option<()> {
        // A surface's sides are far within Outline::REACH.
        let [right, bottom] = [target.width(), target.height()].map(|side| (side * 256) as i32);
        let outline = Outline::new([[0, 0], [right, 0], [right, bottom], [0, bottom]])?;
        let records = records(engine, &[], &[DrawStep::Quad { paint, outline }])?;
        let mut pass = encoder.begin_render_pass(&wgpu::RenderPassDescriptor {
            label: Some("floor drawn"),
            color_attachments: &[Some(wgpu::RenderPassColorAttachment {
                view: &target.create_view(&wgpu::TextureViewDescriptor::default()),
                depth_slice: None,
                resolve_target: None,
                ops: wgpu::Operations { load: wgpu::LoadOp::Load, store: wgpu::StoreOp::Store },
            })],
            ..Default::default()
        });
        pass.set_pipeline(&self.0);
        pass.set_bind_group(0, &bound(engine, &self.0, &records, 0, None, None), &[]);
        pass.draw(0..3, 0..1);
        Some(())
    }
}

/// A draw of a segment: the rect's clear, or step `at` of the show —
/// a close with the buffer it closes.
#[derive(Clone, Copy, Debug)]
enum Draw {
    Clear,
    Step(usize, Option<usize>),
}

/// The draws laid on one buffer in a run — the target's is 0 —, cleared
/// first where it is a buffer just opened.
#[derive(Debug)]
struct Segment {
    onto: usize,
    cleared: bool,
    draws: Vec<Draw>,
}

/// `steps` cut where a buffer opens or closes: each run of draws onto one
/// buffer a render pass. None where a close has no open under it or an
/// open is never closed, saying so.
///
/// A buffer is opened at its depth: one opened after another closed at
/// that depth is drawn in that one's buffer, cleared — closed, the other
/// was laid where it closes, and nothing reads it after. So a show takes
/// as many buffers as it opens one within another, not as it opens
/// (card the-release-engine-carries-the-read-signal, 2026-12-16).
fn segments(steps: &[DrawStep]) -> Option<Vec<Segment>> {
    let mut stack = vec![0usize];
    let mut segments = vec![Segment { onto: 0, cleared: false, draws: vec![Draw::Clear] }];
    for (at, step) in steps.iter().enumerate() {
        match step {
            DrawStep::Open => {
                let depth = stack.len();
                stack.push(depth);
                segments.push(Segment { onto: depth, cleared: true, draws: Vec::new() });
            }
            DrawStep::Close { .. } => {
                let closed = stack.pop().filter(|&buffer| buffer != 0);
                let (Some(closed), Some(&under)) = (closed, stack.last()) else {
                    return fail("a show closes a buffer it never opened");
                };
                segments.push(Segment { onto: under, cleared: false, draws: vec![Draw::Step(at, Some(closed))] });
            }
            _ => segments.last_mut()?.draws.push(Draw::Step(at, None)),
        }
    }
    if stack.len() != 1 {
        return fail("a show opens a buffer it never closes");
    }
    Some(segments)
}

fn kind_of(step: &DrawStep) -> usize {
    match step {
        DrawStep::Sheet { .. } => SHEET,
        DrawStep::Quad { .. } => QUAD,
        DrawStep::Within { .. } => WITHIN,
        DrawStep::Close { .. } => CLOSED,
        DrawStep::Open => CLEAR,
    }
}

/// A buffer a group is laid on, the target's size: a draw onto it lays
/// the target's pixels. One kept from an earlier show of that size where
/// one is (spares.rs), holding what that show left — an open clears it
/// before anything is drawn on it ([`segments`]).
///
/// ⚠️Mine (12-13): the rect's alone would hold what a part takes, but
/// every map and outline would be moved by its corner first.
///
/// One made is told as a part of the show, where it was asked
/// ([`crate::kernels::composite::Spares::of`]'s why).
#[track_caller]
fn buffer(engine: &Engine, width: u32, height: u32) -> Lent<wgpu::Texture> {
    let serves = |kept: &wgpu::Texture| (kept.width(), kept.height()) == (width, height);
    let asked = std::panic::Location::caller();
    engine.drawn_spares.taken(serves, || {
        let making = engine.part_begun();
        let made = made_buffer(engine, width, height);
        engine.part_ended(making, asked);
        made
    })
}

/// [`buffer`], new.
fn made_buffer(engine: &Engine, width: u32, height: u32) -> wgpu::Texture {
    engine.device().create_texture(&wgpu::TextureDescriptor {
        label: Some("a screen's buffer"),
        size: wgpu::Extent3d { width, height, depth_or_array_layers: 1 },
        mip_level_count: 1,
        sample_count: 1,
        dimension: wgpu::TextureDimension::D2,
        format: BUFFER,
        usage: wgpu::TextureUsages::RENDER_ATTACHMENT | wgpu::TextureUsages::TEXTURE_BINDING,
        view_formats: &[],
    })
}

/// Every step's record in one buffer, each at an offset the device binds
/// (drawn.wgsl's `plan`), and the stride between them.
fn records(engine: &Engine, sheets: &[&Sheet], steps: &[DrawStep]) -> Option<(wgpu::Buffer, u64)> {
    let align = u64::from(engine.device().limits().min_storage_buffer_offset_alignment);
    let stride = RECORD_BYTES.next_multiple_of(align);
    let mut words = vec![0u32; steps.len().max(1) * (stride / 4) as usize];
    for (record, step) in words.chunks_exact_mut((stride / 4) as usize).zip(steps) {
        record[..RECORD_WORDS].copy_from_slice(&record_of(sheets, step)?);
    }
    Some((words_buffer(engine, "screen drawn", &words, wgpu::BufferUsages::STORAGE), stride))
}

/// A step's record (drawn.wgsl): a quadrilateral's or a cut's step and
/// outline as the plan lays them, its outline right after its step; a
/// sheet's map from the target's pixel to its texel, its tent's radius
/// along x, its opacity and filter and its tent's radius along y, and
/// R1's map of it where a texel is taken whole; a close's opacity.
fn record_of(sheets: &[&Sheet], step: &DrawStep) -> Option<[u32; RECORD_WORDS]> {
    let mut record = [0u32; RECORD_WORDS];
    let own = STEP_WORDS + OUTLINE_WORDS;
    let opacity = |opacity: u32| (f64::from(opacity) / 65535.0) as f32;
    match *step {
        DrawStep::Quad { paint, outline } => {
            record[..STEP_WORDS].copy_from_slice(&quad_step(Some(paint), STEP_WORDS as u32));
            record[STEP_WORDS..own].copy_from_slice(&outline.words());
        }
        DrawStep::Within { outline } => {
            record[..STEP_WORDS].copy_from_slice(&quad_step(None, STEP_WORDS as u32));
            record[STEP_WORDS..own].copy_from_slice(&outline.words());
        }
        DrawStep::Sheet { sheet, camera, floor, opacity: strength } => {
            let Some(sheet) = sheets.get(sheet) else {
                return fail(format!("a show draws sheet {sheet} of {}", sheets.len()));
            };
            let [left, top, ..] = sheet.world();
            let [a, b, c, d, e, f] = camera.inverse;
            let map = [a, b, c - f64::from(left), d, e, f - f64::from(top)];
            let filter = Filter::of(camera.mode);
            let [across, down] = radii(camera, floor);
            for (at, value) in map.into_iter().chain([across]).enumerate() {
                record[own + at] = (value as f32).to_bits();
            }
            record[own + 7] = opacity(strength).to_bits();
            record[own + 8] = filter as u32;
            record[own + 9] = (down as f32).to_bits();
            record[own + 10] = sheet.world_word();
            if filter == Filter::Nearest {
                let Some(r1) = ResampleMap::new(affine(map), 1.0, ResampleMode::Nearest, 1, 1) else {
                    return fail("the camera lands nothing on the sheet");
                };
                record[own + 11..].copy_from_slice(&r1.words());
            }
        }
        DrawStep::Close { opacity: strength } => record[own + 7] = opacity(strength).to_bits(),
        DrawStep::Open => {}
    }
    Some(record)
}

/// R1's tent through `camera` on the radius `floor`, along x and along y
/// in the sheet's texels (resample.wgsl `resample_blend_radius`): as far
/// as a pixel reaches along each under Blend, none under Bilinear — each
/// held within the floor and Blend's ceiling.
fn radii(camera: Camera, floor: f64) -> [f64; 2] {
    let [a, b, _, d, e, _] = camera.inverse;
    let reach = if camera.mode == ResampleMode::Blend { [a.abs() + b.abs(), d.abs() + e.abs()] } else { [0.0; 2] };
    reach.map(|reach| reach.max(floor).min(CEILING))
}

/// The group draw `at` reads by: its record, and the texture and sampler
/// its draw reads where it reads them — the bindings `pipeline` takes.
fn bound(
    engine: &Engine,
    pipeline: &wgpu::RenderPipeline,
    (records, stride): &(wgpu::Buffer, u64),
    at: usize,
    texture: Option<&wgpu::TextureView>,
    sampler: Option<&wgpu::Sampler>,
) -> wgpu::BindGroup {
    let record = wgpu::BufferBinding {
        buffer: records,
        offset: at as u64 * stride,
        size: std::num::NonZeroU64::new(RECORD_BYTES),
    };
    let mut entries = vec![wgpu::BindGroupEntry { binding: 0, resource: wgpu::BindingResource::Buffer(record) }];
    if let Some(texture) = texture {
        entries.push(wgpu::BindGroupEntry { binding: 1, resource: wgpu::BindingResource::TextureView(texture) });
    }
    if let Some(sampler) = sampler {
        entries.push(wgpu::BindGroupEntry { binding: 2, resource: wgpu::BindingResource::Sampler(sampler) });
    }
    engine.device().create_bind_group(&wgpu::BindGroupDescriptor {
        label: None,
        layout: &pipeline.get_bind_group_layout(0),
        entries: &entries,
    })
}
