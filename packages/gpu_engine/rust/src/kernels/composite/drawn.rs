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
    kept_or_made, le_bytes, render_pipeline, storage_format,
};

use super::line::{Lines, Part};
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
    /// [`DrawStep::Sheet`], of the world's pixels `piece` alone — [left, top,
    /// right, bottom) —, drawn where it lands and read past its edges as its
    /// edge texels are.
    ///
    /// 🚨WHERE TWO PIECES MEET, EACH PIXEL SHOWS ONE OF THEM WHOLE (card
    /// a-stroke-over-two-rows-of-a-sheet-shows-a-seam): each is shown on a
    /// target of its own, no pixel of the page on two of them. Read as a
    /// sheet's, nothing beyond its edge, a pixel there took that nothing into
    /// its mean: ink that crossed from one cell to the next stood 43 to 226
    /// of 255 along the edge, at 75% to 25%.
    Piece { sheet: usize, camera: Camera, floor: f64, opacity: u32, piece: [i32; 4] },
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
/// `DRAW_OWN`): a sheet's map, tent radii and opacity, its world's size
/// (`Sheet::world_word`) and where its map begins on it, and R1's map
/// (`DRAW_MAP`), and the piece of it drawn (`DRAW_PIECE`); a closed buffer's
/// opacity.
const OWN_MAP: usize = 12;
const OWN_PIECE: usize = OWN_MAP + ResampleMap::WORDS;
const OWN_WORDS: usize = OWN_PIECE + 4;
const RECORD_WORDS: usize = STEP_WORDS + OUTLINE_WORDS + OWN_WORDS;
const RECORD_BYTES: u64 = RECORD_WORDS as u64 * 4;

/// The draws of one target format: [clear, a sheet read each way there is
/// ([`reading`]), quad, within, closed, a line over them all (line.rs), and
/// a piece of a sheet by the texel a centre lands on and by a tent].
type Pipelines = [wgpu::RenderPipeline; 10];
const CLEAR: usize = 0;
const NEAREST: usize = 1;
const BETWEEN: usize = 2;
const TENT: usize = 3;
const QUAD: usize = 4;
const WITHIN: usize = 5;
const CLOSED: usize = 6;
const LINE: usize = 7;
const PIECE_NEAREST: usize = 8;
const PIECE_TENT: usize = 9;

/// Which draw reads a sheet through `camera` on the radius `floor`: the
/// texel a centre lands on at 100% and over, R1's tent under it — at its
/// floor down to 50%, Bilinear, and as wide as a pixel spans under that,
/// Blend (screen.rs `Camera`, ④ the app's display law). A tent a texel wide
/// each way of its centre is one read between two.
fn reading(camera: Camera, floor: f64) -> usize {
    match camera.mode {
        ResampleMode::Nearest | ResampleMode::Pick => NEAREST,
        ResampleMode::Blend | ResampleMode::Bilinear if radii(camera, floor) == [1.0; 2] => BETWEEN,
        ResampleMode::Blend | ResampleMode::Bilinear => TENT,
    }
}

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
        let (whole, strip) = (wgpu::PrimitiveTopology::TriangleList, wgpu::PrimitiveTopology::TriangleStrip);
        let draws = [
            (("cover", "drawn_clear"), whole, None),
            (("cover", "drawn_nearest"), whole, over),
            (("cover", "drawn_between"), whole, over),
            (("cover", "drawn_tent"), whole, over),
            (("cover", "drawn_quad"), whole, over),
            (("cover", "drawn_within"), whole, times),
            (("cover", "drawn_closed"), whole, over),
            (("line_strip", "line_dashes"), strip, over),
            (("cover", "drawn_piece_nearest"), whole, over),
            (("cover", "drawn_piece_tent"), whole, over),
        ];
        let pipelines = draws
            .map(|(entries, topology, blend)| render_pipeline(engine, &SOURCES, entries, topology, format, blend));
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
            let drawn = self.draw_on(&mut encoding, engine, sheets, steps, target, &rect.into());
            encoding.submit();
            drawn
        })
    }

    /// The line over `part` of `target` ([`Part`]), where there is one, over
    /// what `target` holds: the walk's show has it laid so, which lays none.
    /// Submits the work and waits for none of it.
    #[track_caller]
    pub(crate) fn line_over(&self, engine: &Engine, target: &wgpu::Texture, part: &Part) -> Option<()> {
        let Some(lines) = &part.over else { return Some(()) };
        let by = std::panic::Location::caller();
        engine.on_thread(|| {
            may_be_drawn_on(target, &part.rects)?;
            let onto = self.pipelines(engine, target.format())?;
            let mut encoding = Encoding::by(engine, by);
            let records = records(&mut encoding, &[], &[], Some((lines, target)))?;
            let view = target.create_view(&wgpu::TextureViewDescriptor::default());
            let mut pass = begun(encoding.encoder(), &view, wgpu::LoadOp::Load);
            lay_the_line(&mut pass, engine, &onto[LINE], &records, lines, &part.rects);
            drop(pass);
            encoding.submit();
            Some(())
        })
    }

    /// [`Drawn::draw`] over all of `part`, its line over it, encoded on
    /// `encoding` after what it holds, on the engine's thread.
    pub(crate) fn draw_on(
        &self,
        encoding: &mut Encoding,
        engine: &Engine,
        sheets: &[&Sheet],
        steps: &[DrawStep],
        target: &wgpu::Texture,
        part: &Part,
    ) -> Option<()> {
        may_be_drawn_on(target, &part.rects)?;
        let segments = segments(steps)?;
        let onto = self.pipelines(engine, target.format())?;
        let buffered = if segments.len() > 1 { Some(self.pipelines(engine, BUFFER)?) } else { None };
        let records = records(encoding, sheets, steps, part.over.as_ref().map(|lines| (lines, target)))?;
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
        for (nth, segment) in segments.iter().enumerate() {
            let pipelines = if segment.onto == 0 { &onto } else { buffered.as_ref()? };
            let load = if segment.cleared { wgpu::LoadOp::Clear(wgpu::Color::TRANSPARENT) } else { wgpu::LoadOp::Load };
            let mut pass = begun(encoder, &views[segment.onto], load);
            for draw in &segment.draws {
                // A buffer is the target's size, its pixels the target's: the
                // rects are all any draw makes of either.
                let on: Vec<[u32; 4]> = part
                    .rects
                    .iter()
                    .filter_map(|&rect| match *draw {
                        Draw::Clear => Some(rect),
                        Draw::Step(at, _) => shows_on(sheets, &steps[at], rect),
                    })
                    .collect();
                if on.is_empty() {
                    continue;
                }
                let (kind, group) = match *draw {
                    Draw::Clear => (CLEAR, None),
                    Draw::Step(at, closed) => {
                        let kind = kind_of(&steps[at]);
                        let texture = match (&steps[at], closed) {
                            (DrawStep::Sheet { sheet, .. } | DrawStep::Piece { sheet, .. }, _) => {
                                Some(sheets_read.get(*sheet)?)
                            }
                            (_, Some(buffer)) => Some(&views[buffer]),
                            _ => None,
                        };
                        let sampler = matches!(kind, BETWEEN | TENT | PIECE_TENT).then_some(sampler);
                        (kind, Some(bound(engine, &pipelines[kind], &records, at, texture, sampler)))
                    }
                };
                pass.set_pipeline(&pipelines[kind]);
                if let Some(group) = &group {
                    pass.set_bind_group(0, group, &[]);
                }
                for [left, top, right, bottom] in on {
                    pass.set_scissor_rect(left, top, right - left, bottom - top);
                    pass.draw(0..3, 0..1);
                }
            }
            // The last segment is the target's ([`segments`]): over all of it.
            if let Some(lines) = part.over.as_ref().filter(|_| nth + 1 == segments.len()) {
                lay_the_line(&mut pass, engine, &onto[LINE], &records, lines, &part.rects);
            }
        }
        Some(())
    }
}

/// None, saying so, where one of `rects` is not in `target` or it was made to
/// be no render target.
fn may_be_drawn_on(target: &wgpu::Texture, rects: &[[u32; 4]]) -> Option<()> {
    for rect @ &[left, top, right, bottom] in rects {
        if left >= right || top >= bottom || right > target.width() || bottom > target.height() {
            return fail(format!("{rect:?} is no rectangle of a {} × {} screen", target.width(), target.height()));
        }
    }
    if !target.usage().contains(wgpu::TextureUsages::RENDER_ATTACHMENT) {
        return fail(format!("a {:?} screen made to be no render target is not drawn on", target.format()));
    }
    Some(())
}

/// A pass onto `view`, beginning as `load` says.
fn begun<'a>(
    encoder: &'a mut wgpu::CommandEncoder,
    view: &wgpu::TextureView,
    load: wgpu::LoadOp<wgpu::Color>,
) -> wgpu::RenderPass<'a> {
    encoder.begin_render_pass(&wgpu::RenderPassDescriptor {
        label: Some("screen drawn"),
        color_attachments: &[Some(wgpu::RenderPassColorAttachment {
            view,
            depth_slice: None,
            resolve_target: None,
            ops: wgpu::Operations { load, store: wgpu::StoreOp::Store },
        })],
        ..Default::default()
    })
}

/// `lines` laid on each of `rects`, whose words `records` ends with.
fn lay_the_line(
    pass: &mut wgpu::RenderPass<'_>,
    engine: &Engine,
    pipeline: &wgpu::RenderPipeline,
    records: &Records,
    lines: &Lines,
    rects: &[[u32; 4]],
) {
    let words = wgpu::BufferBinding { buffer: &records.buffer, offset: records.line, size: None };
    pass.set_pipeline(pipeline);
    pass.set_bind_group(0, &grouped(engine, pipeline, words, None, None), &[]);
    for &rect in rects {
        let [left, top, right, bottom] = rect;
        pass.set_scissor_rect(left, top, right - left, bottom - top);
        for strip in lines.strips_on(rect) {
            pass.draw(strip, 0..1);
        }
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
        DrawStep::Sheet { camera, floor, .. } => reading(*camera, *floor),
        DrawStep::Piece { camera, floor, .. } => match reading(*camera, *floor) {
            NEAREST => PIECE_NEAREST,
            _ => PIECE_TENT,
        },
        DrawStep::Quad { .. } => QUAD,
        DrawStep::Within { .. } => WITHIN,
        DrawStep::Close { .. } => CLOSED,
        DrawStep::Open => CLEAR,
    }
}

/// The pixels of `rect` on which `step` lays anything — none where that is
/// nowhere on it —: where its sheet lands or its outline reaches, and all of
/// it for one that closes a buffer or cuts one, which also takes away what it
/// does not cover.
///
/// ⚡A draw shades every pixel it is let onto, where it lays nothing too:
/// under 100% most of a screen may be past its canvas.
pub(super) fn shows_on(sheets: &[&Sheet], step: &DrawStep, rect: [u32; 4]) -> Option<[u32; 4]> {
    let lands = match *step {
        DrawStep::Sheet { sheet, camera, floor, .. } => {
            landing(sheets.get(sheet)?.world(), camera, radii(camera, floor))
        }
        // A pixel past where it lands, and no more: its edge texels are read
        // as far as it is drawn.
        DrawStep::Piece { camera, piece, .. } => landing(piece, camera, [0.0; 2]),
        DrawStep::Quad { outline, .. } => Some(outline.reach().map(f64::from)),
        DrawStep::Within { .. } | DrawStep::Close { .. } | DrawStep::Open => None,
    };
    let Some(lands) = lands else { return Some(rect) };
    // [left, top] no less than the rect's, [right, bottom] no more.
    let within = |at: usize| lands[at].clamp(f64::from(rect[at % 2]), f64::from(rect[at % 2 + 2])) as u32;
    let on = [0, 1, 2, 3].map(within);
    (on[0] < on[2] && on[1] < on[3]).then_some(on)
}

/// The target's pixels, [left, top, right, bottom), that the canvas's
/// `world` is read on through `camera` by a tent of the radii `across` and
/// `down`, a pixel past them all round; none where the camera lays it on a
/// line.
fn landing(world: [i32; 4], camera: Camera, [across, down]: [f64; 2]) -> Option<[f64; 4]> {
    let [a, b, c, d, e, f] = camera.inverse;
    let whole = a * e - b * d;
    let [left, top, right, bottom] = world.map(f64::from);
    let (sides, levels) = ([left - across - c, right + across - c], [top - down - f, bottom + down - f]);
    let corners = [(0, 0), (1, 0), (0, 1), (1, 1)]
        .map(|(side, level)| (sides[side], levels[level]))
        .map(|(x, y)| [(e * x - b * y) / whole, (a * y - d * x) / whole]);
    let least = |way: usize| corners.iter().fold(f64::INFINITY, |least, at| least.min(at[way])).floor() - 1.0;
    let most = |way: usize| corners.iter().fold(f64::NEG_INFINITY, |most, at| most.max(at[way])).ceil() + 1.0;
    corners.iter().flatten().all(|at| at.is_finite()).then(|| [least(0), least(1), most(0), most(1)])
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

/// Every step's record in one buffer (drawn.wgsl's `plan`), each a stride
/// past the one before, at an offset the device binds — and, from `line` on,
/// the words of the line over them.
struct Records {
    buffer: wgpu::Buffer,
    stride: u64,
    line: u64,
}

/// `steps`' records and the words of the lines `over` them, if any, on the
/// target they are laid on.
///
/// ⛔ONE BUFFER FOR THE TWO: a pass reads what was put before it began, and
/// the next words asked for are put in the one kept ([`Work::of_words`]).
///
/// [`Work::of_words`]: super::Work::of_words
fn records(
    encoding: &mut Encoding,
    sheets: &[&Sheet],
    steps: &[DrawStep],
    over: Option<(&Lines, &wgpu::Texture)>,
) -> Option<Records> {
    let engine = encoding.engine();
    let align = u64::from(engine.device().limits().min_storage_buffer_offset_alignment);
    let stride = RECORD_BYTES.next_multiple_of(align);
    let mut words = vec![0u32; steps.len().max(1) * (stride / 4) as usize];
    for (record, step) in words.chunks_exact_mut((stride / 4) as usize).zip(steps) {
        record[..RECORD_WORDS].copy_from_slice(&record_of(sheets, step)?);
    }
    let line = words.len() as u64 * 4;
    if let Some((lines, target)) = over {
        words.extend(lines.words(target.width(), target.height()));
    }
    Some(Records { buffer: engine.plans.of_words(encoding, &le_bytes(&words)), stride, line })
}

/// A step's record (drawn.wgsl): a quadrilateral's or a cut's step and
/// outline as the plan lays them, its outline right after its step; a
/// sheet's map from the target's pixel to the canvas's, from the whole one
/// the camera begins at on, its tent's radius along x, its opacity and its
/// tent's radius along y, its world's size, which of its texels that one is,
/// R1's map to its texels where one is taken whole, and a piece's texels; a
/// close's opacity.
fn record_of(sheets: &[&Sheet], step: &DrawStep) -> Option<[u32; RECORD_WORDS]> {
    let mut record = [0u32; RECORD_WORDS];
    let own = STEP_WORDS + OUTLINE_WORDS;
    let opacity = |opacity: u32| (f64::from(opacity) / 65535.0) as f32;
    match *step {
        DrawStep::Quad { paint, outline } => {
            record[..STEP_WORDS].copy_from_slice(&quad_step(Some(paint), &outline, STEP_WORDS as u32));
            record[STEP_WORDS..own].copy_from_slice(&outline.words());
        }
        DrawStep::Within { outline } => {
            record[..STEP_WORDS].copy_from_slice(&quad_step(None, &outline, STEP_WORDS as u32));
            record[STEP_WORDS..own].copy_from_slice(&outline.words());
        }
        DrawStep::Sheet { sheet, camera, floor, opacity: strength }
        | DrawStep::Piece { sheet, camera, floor, opacity: strength, .. } => {
            let Some(sheet) = sheets.get(sheet) else {
                return fail(format!("a show draws sheet {sheet} of {}", sheets.len()));
            };
            let [left, top, ..] = sheet.world();
            let [a, b, c, d, e, f] = camera.inverse;
            let begins = [c.floor(), f.floor()];
            let [across, down] = radii(camera, floor);
            for (at, value) in [a, b, c - begins[0], d, e, f - begins[1], across].into_iter().enumerate() {
                record[own + at] = (value as f32).to_bits();
            }
            record[own + 7] = opacity(strength).to_bits();
            record[own + 8] = (down as f32).to_bits();
            record[own + 9] = sheet.world_word();
            for (way, corner) in [left, top].into_iter().enumerate() {
                record[own + 10 + way] = (begins[way] as i32).wrapping_sub(corner) as u32;
            }
            if reading(camera, floor) == NEAREST {
                let map = [a, b, c - f64::from(left), d, e, f - f64::from(top)];
                let Some(r1) = ResampleMap::new(affine(map), 1.0, ResampleMode::Nearest, 1, 1) else {
                    return fail("the camera lands nothing on the sheet");
                };
                record[own + OWN_MAP..][..ResampleMap::WORDS].copy_from_slice(&r1.words());
            }
            if let DrawStep::Piece { piece, .. } = *step {
                // In the sheet's texels, and on it. A piece that goes past its
                // sheet — a cel's screen holds what of it the panel shows —
                // ends at the sheet's ring, on which nothing is drawn.
                let [_, _, right, bottom] = sheet.world();
                for at in 0..4 {
                    let corner = [left, top][at % 2];
                    let within = piece[at].clamp(corner, [right, bottom][at % 2]);
                    record[own + OWN_PIECE + at] = within.wrapping_sub(corner) as u32;
                }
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
    records: &Records,
    at: usize,
    texture: Option<&wgpu::TextureView>,
    sampler: Option<&wgpu::Sampler>,
) -> wgpu::BindGroup {
    let record = wgpu::BufferBinding {
        buffer: &records.buffer,
        offset: at as u64 * records.stride,
        size: std::num::NonZeroU64::new(RECORD_BYTES),
    };
    grouped(engine, pipeline, record, texture, sampler)
}

/// The bindings `pipeline` takes: the words it reads, and the texture and
/// sampler where it reads them.
fn grouped(
    engine: &Engine,
    pipeline: &wgpu::RenderPipeline,
    record: wgpu::BufferBinding<'_>,
    texture: Option<&wgpu::TextureView>,
    sampler: Option<&wgpu::Sampler>,
) -> wgpu::BindGroup {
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
