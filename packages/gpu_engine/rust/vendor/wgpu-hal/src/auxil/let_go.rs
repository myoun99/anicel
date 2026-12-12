//! ANICEL — not wgpu's: a shader module's naga IR let go once a pipeline is
//! made of it ([`LetGo`]), on a device asked to ([`LetGo::set`]).
//!
//! wgpu-hal keeps the IR wgpu-core hands it as long as the module, and wgpu
//! keeps a module as long as every pipeline made of it — for an app that
//! keeps its pipelines, for the app's life. A backend reads it only to
//! compile a pipeline of it, so where each module makes one pipeline, what
//! it holds after that compile is never read again. 🔬The engine's 63
//! kernels compiled ahead held 22.5 MB of it on the Rust heap — 75.9 and
//! 75.6 MB kept, 53.3 and 53.2 let go, by turns (RTX 4080, D3D12, release,
//! 2026-12-13); the first stroke's 38, 25.7 → 14.9.
//!
//! 🗣️관제 2026-12-12 (card an-empty-project-already-holds-1-8-gb ⓐ — 「대가
//! 없는 순수 덜기」).
//!
//! ⚖️ONE LAW, EVERY BACKEND THE ENGINE RUNS ON — D3D12, Vulkan and Metal by
//! this one code: a law kept on one platform alone is how the Galaxy Tab
//! went without the compile cache (compile_cache.rs).
//!
//! ⚠️A second pipeline of a module let go fails ([`Naga::read`]): a device
//! is asked to let go only by a caller that makes one pipeline of each
//! module. wgpu-core's own pipelines (indirect validation, timestamps) are
//! made as the device opens, before any caller can ask.

use core::sync::atomic::{
    AtomicBool, AtomicU64,
    Ordering::Relaxed,
};

use parking_lot::{MappedRwLockReadGuard, RwLock, RwLockReadGuard};

/// A module's naga IR, till the pipeline made of it lets it go
/// ([`LetGo::after_compiling`]).
#[derive(Debug)]
pub struct Naga(RwLock<Option<crate::NagaShader>>);

impl Naga {
    pub fn new(shader: crate::NagaShader) -> Self {
        Self(RwLock::new(Some(shader)))
    }

    /// The IR, for a compile of `stage` — or why not, once let go.
    pub fn read(
        &self,
        stage: wgt::ShaderStages,
    ) -> Result<MappedRwLockReadGuard<'_, crate::NagaShader>, crate::PipelineError> {
        // Recursive: a render pipeline's stages may read one module's at once.
        RwLockReadGuard::try_map(self.0.read_recursive(), Option::as_ref).map_err(|_| {
            crate::PipelineError::Linkage(
                stage,
                "its module's IR was let go after the pipeline made of it".into(),
            )
        })
    }
}

/// The modules a render pipeline of `desc` is compiled of, stage by stage
/// — each let go of after it ([`LetGo::after_compiling`]).
pub fn render_modules<'a, Pl, M, Pc>(
    desc: &crate::RenderPipelineDescriptor<'a, Pl, M, Pc>,
) -> impl Iterator<Item = &'a M>
where
    Pl: crate::DynPipelineLayout + ?Sized,
    M: crate::DynShaderModule + ?Sized,
    Pc: crate::DynPipelineCache + ?Sized,
{
    let vertex = match &desc.vertex_processor {
        crate::VertexProcessor::Standard { vertex_stage, .. } => [Some(vertex_stage.module), None],
        crate::VertexProcessor::Mesh {
            task_stage,
            mesh_stage,
        } => [task_stage.as_ref().map(|stage| stage.module), Some(mesh_stage.module)],
    };
    let fragment = desc.fragment_stage.as_ref().map(|stage| stage.module);
    vertex.into_iter().flatten().chain(fragment)
}

/// Whether a device lets go of its modules' IR once a pipeline is made of
/// them, and how many it has let go of.
#[derive(Debug, Default)]
pub struct LetGo {
    on: AtomicBool,
    let_go: AtomicU64,
}

impl LetGo {
    /// From now on, lets go of each module's IR once a pipeline is made of
    /// it, or keeps it, as wgpu-hal does.
    pub fn set(&self, on: bool) {
        self.on.store(on, Relaxed);
    }

    /// How many modules' IR was let go of.
    pub fn count(&self) -> u64 {
        self.let_go.load(Relaxed)
    }

    /// Lets go of the IR of `modules`, compiled into a pipeline, where the
    /// device does so — once each, a module two stages share as well.
    pub fn after_compiling<'m>(&self, modules: impl IntoIterator<Item = &'m Naga>) {
        if !self.on.load(Relaxed) {
            return;
        }
        for naga in modules {
            if naga.0.write().take().is_some() {
                self.let_go.fetch_add(1, Relaxed);
            }
        }
    }
}
