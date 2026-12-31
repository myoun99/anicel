//! What more than one area's kernels compute, one WGSL file per function
//! family, in one place (gpu-canonical-store, 관제 14:51): the same integer
//! formula written in two areas' folders is a copy however different the
//! text (CLAUDE.md, absolute rule 1). Before writing one, look here.
//!
//! A kernel prepends the files it uses, each once, in the order their
//! heads ask — a function prepended twice does not compile, so a second
//! copy has nowhere to hide. Each is pinned through its users' tests, or
//! here in `tests.rs` while a user reaches only part of it.

// ⏳R1's caller, the executor's rows (kernels/composite), is reached only
// by tests until the app's bridge round, and the canvas's transforms come
// after (gpu-canonical-store 14:51).
#![cfg_attr(not(test), allow(dead_code, unused_imports))]

mod copies;
mod counted;
mod dispatch;
#[cfg(test)]
mod every_free;
#[cfg(test)]
mod every_test_pool;
#[cfg(test)]
mod every_verb;
#[cfg(test)]
mod no_product_shifted_down;
#[cfg(test)]
mod no_structs_by_number_in_a_uniform;
#[cfg(test)]
mod one_builder;
#[cfg(test)]
mod one_checkout;
#[cfg(test)]
mod one_copy_in_runs;
#[cfg(test)]
mod one_device_open;
#[cfg(test)]
mod one_device_turn;
#[cfg(test)]
mod one_filler;
#[cfg(test)]
mod one_framing;
#[cfg(test)]
mod one_handing_out;
#[cfg(test)]
mod one_kept_or_made;
#[cfg(test)]
mod one_maths;
#[cfg(test)]
mod a_page_is_let_go_on_its_thread;
#[cfg(test)]
mod one_le_words;
#[cfg(test)]
mod one_name_to_a_place;
#[cfg(test)]
mod one_ndk_table;
#[cfg(test)]
mod one_pass;
#[cfg(test)]
mod one_poll;
#[cfg(test)]
mod one_premultiply;
#[cfg(test)]
mod one_side_by_side;
#[cfg(test)]
mod one_sixteen_bit;
#[cfg(test)]
mod one_stored_read;
mod paged;
mod pages;
mod resample;
#[cfg(test)]
mod source_scan;
#[cfg(test)]
pub(crate) mod tests;

use std::cell::Cell;
use std::sync::{Arc, OnceLock};

use crate::device::{CompilerTurn, Engine, KernelSource};

pub(crate) use copies::{Copied, copied};
pub(crate) use counted::Counted;
pub(crate) use dispatch::{
    Encoded, Laid, aligned, bands, buffer_holds, chunks, encode, encode_laid, encode_on, fits, flat, land_storage_writes, le_bytes, le_words, passes_on_the_plan, plane, range, room,
    rows_a_binding, tiles_a_page, tiles_a_pass, whole, words_bound, words_buffer,
};
pub(crate) use paged::{Given, Run, cut_by, encoded, given};
pub(crate) use pages::{NO_PAGE, Own, Pages, page_table, runs};
pub(crate) use resample::{CEILING, ResampleMap, ResampleMode, ResampleModes, q};

/// `isqrt_round` — the blend family's soft light, the timeline's coverage.
pub(crate) const ISQRT_WGSL: &str = include_str!("isqrt.wgsl");
/// How bright a colour is, by the app's weights.
pub(crate) const LUMA_WGSL: &str = include_str!("luma.wgsl");
/// Signed 64- and 128-bit integers on u32 words.
pub(crate) const WIDE_WGSL: &str = include_str!("wide.wgsl");
/// Where R1 lands a pixel, alone — after [`WIDE_WGSL`].
pub(crate) const RESAMPLE_PLACE_WGSL: &str = include_str!("resample_place.wgsl");
/// R1, the integer resample — after [`WIDE_WGSL`]; its host defines
/// `resample_texel`.
pub(crate) const RESAMPLE_WGSL: &str = concat!(include_str!("resample_place.wgsl"), include_str!("resample.wgsl"));
/// `tile_texel` and the tile's size — where a pixel sits in a tile: the
/// export kernels' frame (`kernels/export/frame.wgsl`) and the composite's
/// rows and output tiles.
pub(crate) const TILE_WGSL: &str = include_str!("tile.wgsl");
/// The box a tile's ink fills, folded by a workgroup a tile — after
/// [`TILE_WGSL`]: the ink scan's and the write test's, the one fold.
pub(crate) const INK_BOX_WGSL: &str = include_str!("ink_box.wgsl");
/// `premultiply8` — a straight word as a surface Flutter shows holds it,
/// and as the export lays it over a ground — and its rounding,
/// `div255_round`, which the cel pixel blend takes too. `one_premultiply.rs`
/// keeps it the one.
pub(crate) const PREMULTIPLY_WGSL: &str = include_str!("premultiply.wgsl");
/// `cover`, the vertex of one triangle over a whole target, whose scissor
/// says which pixels a draw makes: the grid screen's and the screen's
/// draws.
pub(crate) const COVER_WGSL: &str = include_str!("cover.wgsl");

/// A number on 0..=1 on the 16-bit scale — the scale a channel and an
/// alpha are on (blend.wgsl) — rounded once: a dab's opacity and flow, a
/// lens's threshold, a plugin's colour. `one_sixteen_bit.rs` keeps it the
/// one.
pub(crate) fn sixteen_bit(value: f64) -> u32 {
    (value * 65535.0).round() as u32
}

/// The pipeline of `sources`, one after another, whose entry point is
/// `entry` — its bindings as that entry uses them. The crate's one builder:
/// `one_builder.rs` reads the source for a copy.
#[track_caller]
pub(crate) fn pipeline(engine: &Engine, sources: &[&str], entry: &str) -> wgpu::ComputePipeline {
    pipeline_with(engine, sources, entry, &[])
}

/// [`pipeline`] with its sources' `override` constants named in
/// `constants` set; the rest keep their defaults.
#[track_caller]
pub(crate) fn pipeline_with(
    engine: &Engine,
    sources: &[&str],
    entry: &str,
    constants: &[(&str, f64)],
) -> wgpu::ComputePipeline {
    build(engine, sources, entry, constants, true)
}

/// The render pipeline of `sources`, one after another: `vertex`'s
/// positions, taken as `topology` says, and no vertex buffer, `fragment`'s
/// colour written onto what a target of `format` holds by `blend` — over it
/// where none. Compiled as the engine's
/// kernels are ([`Kernel::pipeline`]): on the engine's thread while the
/// caller waits, in the engine's turn at the compiler, counted where the
/// caller is ([`built_here`]). Kept by its caller: there is one of each it
/// draws with (the grid screen's, `timeline/grid/lay.rs`, and the
/// screen's draws, `composite/drawn.rs`).
#[track_caller]
pub(crate) fn render_pipeline(
    engine: &Engine,
    sources: &[&str],
    (vertex, fragment): (&str, &str),
    topology: wgpu::PrimitiveTopology,
    format: wgpu::TextureFormat,
    blend: Option<wgpu::BlendState>,
) -> wgpu::RenderPipeline {
    waited_here();
    let device = engine.device().clone();
    let (source, vertex, fragment) = (sources.join("\n"), vertex.to_owned(), fragment.to_owned());
    engine.compiling(move |turn| {
        turn.counted(&device, || {
            let module = device.create_shader_module(wgpu::ShaderModuleDescriptor {
                label: Some(&fragment),
                source: wgpu::ShaderSource::Wgsl(source.into()),
            });
            device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
                label: Some(&fragment),
                layout: None,
                vertex: wgpu::VertexState {
                    module: &module,
                    entry_point: Some(&vertex),
                    compilation_options: wgpu::PipelineCompilationOptions::default(),
                    buffers: &[],
                },
                primitive: wgpu::PrimitiveState { topology, ..Default::default() },
                depth_stencil: None,
                multisample: wgpu::MultisampleState::default(),
                fragment: Some(wgpu::FragmentState {
                    module: &module,
                    entry_point: Some(&fragment),
                    compilation_options: wgpu::PipelineCompilationOptions::default(),
                    targets: &[Some(wgpu::ColorTargetState {
                        format,
                        blend,
                        write_mask: wgpu::ColorWrites::ALL,
                    })],
                }),
                multiview_mask: None,
                cache: None,
            })
        })
    })
}

/// The stack a compile of sources the engine did not write runs on.
/// 🔬D3D12's compiler runs in this process and takes stack with a shader's
/// size: a plugin of 48 thousand IR expressions and 80 loops overflowed
/// 4 MiB and compiled on 8, one of 12 thousand overflowed 1 MiB (Surface
/// Pro 11, release, 2026-11-08) — and Windows gives a process's main
/// thread 1 MiB. Reserved, not committed: only what the compile touches
/// is memory.
const FOREIGN_COMPILE_STACK: usize = 64 << 20;

/// [`pipeline`] of sources the engine did not write — a plugin's —, or why
/// the device would not take them: what its compiler and its pipeline
/// refuse is caught here, where wgpu would raise it on the device, and the
/// compile runs on a thread of its own, whose stack the compiler cannot
/// outgrow ([`FOREIGN_COMPILE_STACK`]) whatever thread asked — in the
/// engine's turn at the compiler, as its own kernels' are
/// (`CompilerTurn`, in `device.rs`).
///
/// ⚠️A pipeline the driver would not make reaches a scope only where wgpu
/// does not take it for a lost device — which no scope hears: on Vulkan
/// that is the engine's own patch (vendor/wgpu-hal, vulkan/mod.rs
/// `map_pipeline_err`; board fx-plugin-sdk-publish, 2026-12-17).
#[track_caller]
pub(crate) fn pipeline_or_why(engine: &Engine, sources: &[&str], entry: &str) -> Result<wgpu::ComputePipeline, String> {
    waited_here();
    let (device, source, entry) = (engine.device().clone(), sources.join("\n"), entry.to_owned());
    engine.compiling(move |turn| {
        std::thread::scope(|scope| {
            let compile = std::thread::Builder::new()
                .name("foreign compile".into())
                .stack_size(FOREIGN_COMPILE_STACK)
                .spawn_scoped(scope, move || {
                    let refused = device.push_error_scope(wgpu::ErrorFilter::Validation);
                    let failed = device.push_error_scope(wgpu::ErrorFilter::Internal);
                    let pipeline = compiled(turn, &device, source, &entry, &[], true);
                    let failed = pollster::block_on(failed.pop());
                    let refused = pollster::block_on(refused.pop());
                    match failed.or(refused) {
                        Some(error) => Err(error.to_string()),
                        None => Ok(pipeline),
                    }
                })
                .map_err(|error| format!("no thread to compile on: {error}"))?;
            compile.join().unwrap_or_else(|_| Err("the device's compile panicked".to_string()))
        })
    })
}

/// [`pipeline_with`], its workgroup memory left as the device hands it —
/// for a shader that writes each word of it before any thread reads that
/// word.
///
/// 🔬wgpu zeroes it at the top of every workgroup otherwise, and that was
/// the Gaussian's whole cost at a small reach: its 16 KiB window zeroed
/// took Blurriness 2 from 0.36 to 0.55 ms on the RTX 4080, past what the
/// shared window saved (gaussian-shared-rows, 2026-11-08). ⚠️A word read
/// before it is written would hold what the last workgroup left there.
#[track_caller]
pub(crate) fn pipeline_unzeroed(
    engine: &Engine,
    sources: &[&str],
    entry: &str,
    constants: &[(&str, f64)],
) -> wgpu::ComputePipeline {
    build(engine, sources, entry, constants, false)
}

/// The engine's own pipeline of these: [`Kernel::pipeline`]'s.
#[track_caller]
fn build(
    engine: &Engine,
    sources: &[&str],
    entry: &str,
    constants: &[(&str, f64)],
    zeroed: bool,
) -> wgpu::ComputePipeline {
    Kernel::kept(engine, sources, entry, constants, zeroed).pipeline(engine).clone()
}

/// What `kept` holds — what `make` makes, where it holds nothing yet.
///
/// ⛔NOT `OnceLock::get_or_init` where `make` compiles: that holds the cell
/// against every other thread as long as `make` takes, and a verb's body
/// that came for the cell meanwhile would wait on the engine's thread for
/// the cell — not for a compile, which it leaves that thread for — and
/// every body behind it with it (`EngineThread::stands_aside`, in
/// `device.rs`; `one_kept_or_made.rs` reads the sources for one). Two that
/// come at once each make theirs — the kernels under them are compiled
/// once all the same ([`Kernel::pipeline`]) — and the first through is the
/// one kept.
pub(crate) fn kept_or_made<T>(kept: &OnceLock<T>, make: impl FnOnce() -> T) -> &T {
    if let Some(made) = kept.get() {
        return made;
    }
    let made = make();
    kept.get_or_init(|| made)
}

/// One of the engine's own kernels, compiled or still to be: the one it
/// has of these sources, entry and constants (`Kernels`, in `device.rs`).
/// Held so by what runs without it meanwhile and takes it up once it is
/// there ([`Kernel::compiled`]): the blur brush's strips, a dab going a
/// pass a dispatch till they are (`dab/blur.rs`).
pub(crate) struct Kernel {
    of: KernelSource,
    kept: Arc<OnceLock<wgpu::ComputePipeline>>,
}

impl Kernel {
    /// [`pipeline`]'s kernel, compiled only where the engine has it.
    pub(crate) fn of(engine: &Engine, sources: &[&str], entry: &str) -> Self {
        Self::kept(engine, sources, entry, &[], true)
    }

    /// [`pipeline_unzeroed`]'s kernel, compiled only where the engine has
    /// it.
    pub(crate) fn of_unzeroed(engine: &Engine, sources: &[&str], entry: &str) -> Self {
        Self::kept(engine, sources, entry, &[], false)
    }

    fn kept(
        engine: &Engine,
        sources: &[&str],
        entry: &str,
        constants: &[(&str, f64)],
        zeroed: bool,
    ) -> Self {
        let of = KernelSource {
            source: sources.join("\n"),
            entry: entry.to_owned(),
            constants: constants
                .iter()
                .map(|&(name, value)| (name.to_owned(), value.to_bits()))
                .collect(),
            zeroed,
        };
        let kept = engine.kernels.slot(&of);
        Self { of, kept }
    }

    /// Its pipeline where the engine has it: whoever compiled it, through
    /// this one or another of the same sources.
    pub(crate) fn compiled(&self) -> Option<&wgpu::ComputePipeline> {
        self.kept.get()
    }

    /// Its pipeline, compiled on the engine's thread (`EngineThread`, in
    /// `device.rs`, says why) while the caller waits where the engine has
    /// none — and where another caller's compile of it is under way, waited
    /// for behind that one. A kernel the engine has is no thread's wait.
    #[track_caller]
    pub(crate) fn pipeline(&self, engine: &Engine) -> &wgpu::ComputePipeline {
        if let Some(made) = self.kept.get() {
            return made;
        }
        let (device, of, kept) = (engine.device().clone(), self.of.clone(), Arc::clone(&self.kept));
        waited_here();
        let made = engine.compiling(move |turn| {
            let made = kept.get_or_init(|| {
                let constants: Vec<_> = of
                    .constants
                    .iter()
                    .map(|(name, bits)| (name.as_str(), f64::from_bits(*bits)))
                    .collect();
                compiled(turn, &device, of.source, &of.entry, &constants, of.zeroed)
            });
            made.clone()
        });
        self.kept.get_or_init(|| made)
    }
}

thread_local! {
    /// The kernels this thread has waited on a compile of
    /// ([`gpu_engine_kernels_built_here`]).
    static BUILT_HERE: Cell<u64> = const { Cell::new(0) };
}

/// One more kernel whose compile the calling thread waits on.
fn waited_here() {
    BUILT_HERE.with(|built| built.set(built.get() + 1));
}

/// The calling thread's count ([`BUILT_HERE`]): a verb's body runs on a
/// thread of the engine's with its caller's, and the caller has what the
/// body made of it (`Callers`, in `device.rs`).
pub(crate) fn built_here() -> u64 {
    BUILT_HERE.with(Cell::get)
}

/// `built`, the calling thread's count from here on ([`built_here`]).
pub(crate) fn put_built_here(built: u64) {
    BUILT_HERE.with(|here| here.set(built));
}

/// How many kernels the calling thread has waited on a compile of since it
/// began — what the thread an app's frames are built on is not to do: a
/// compile is seconds on a slow device and the app stands still under it
/// (🗣️관제 2026-11-10 18:14, gpu-canonical-store ⑦: 「UI 스레드가 직접
/// 하는 커널 컴파일 0개」; 🔬Surface Pro 11, S5 opening: eleven of them,
/// 15.2–15.5 s in all). The app's pin reads it there — the kernels the
/// bodies it handed over unwaited waited on among them, as far as they
/// have run (`device::built_by_posted_here`): such a body keeps the
/// engine's thread through a compile (`EngineThread::stands_aside`).
#[unsafe(no_mangle)]
pub extern "C" fn gpu_engine_kernels_built_here() -> u64 {
    BUILT_HERE.with(Cell::get) + crate::device::built_by_posted_here()
}

/// The module and the pipeline of `source`, on the thread that asks — which
/// has the compiler to itself, by the turn it shows, which counts it
/// (`CompilerTurn::counted`).
fn compiled(
    turn: &CompilerTurn,
    device: &wgpu::Device,
    source: String,
    entry: &str,
    constants: &[(&str, f64)],
    zeroed: bool,
) -> wgpu::ComputePipeline {
    turn.counted(device, || {
        let module = device.create_shader_module(wgpu::ShaderModuleDescriptor {
            label: Some(entry),
            source: wgpu::ShaderSource::Wgsl(source.into()),
        });
        device.create_compute_pipeline(&wgpu::ComputePipelineDescriptor {
            label: Some(entry),
            layout: None,
            module: &module,
            entry_point: Some(entry),
            compilation_options: wgpu::PipelineCompilationOptions {
                constants,
                zero_initialize_workgroup_memory: zeroed,
                ..Default::default()
            },
            cache: None,
        })
    })
}

/// The WGSL name of a surface's format, as a pass storing to it declares
/// it: BGRA8 or RGBA8 unorm, what `platform::Surface` makes, and no other.
pub(crate) fn storage_format(format: wgpu::TextureFormat) -> Option<&'static str> {
    match format {
        wgpu::TextureFormat::Bgra8Unorm => Some("bgra8unorm"),
        wgpu::TextureFormat::Rgba8Unorm => Some("rgba8unorm"),
        _ => None,
    }
}

/// The token `named` is, as [`storage_format`] hands them out — none where
/// it hands out no such one.
pub(crate) fn stored_token(named: &str) -> Option<&'static str> {
    ["bgra8unorm", "rgba8unorm"].into_iter().find(|&token| token == named)
}

/// The format `token` names ([`storage_format`]).
pub(crate) fn stored_as(token: &str) -> wgpu::TextureFormat {
    match token {
        "bgra8unorm" => wgpu::TextureFormat::Bgra8Unorm,
        _ => wgpu::TextureFormat::Rgba8Unorm,
    }
}
