//! What a step costs a composite pass on the device the engine opened, in
//! the charges its pace is measured in: what a walk that pass lays is cut
//! into submits by ([`Composite::a_submit`]).
//!
//! 🚨MEASURED, EVERY PASS'S, AND NO NUMBER WRITTEN DOWN (🗣️유저 2026-12-19,
//! card the-galaxy-loses-its-gpu-under-every-onion-row-and-the-engine-
//! stays-dead-Q1 「셈이 맞을 때까지 연다」; 관제 the same day: 「걸음 값은
//! 어느 패스든 잰 값에서 온다(한 법)」): how much dearer one pass is than
//! another is the device's. 🔬Galaxy Tab S9 Ultra, 12-19, the charges a
//! step took (`what_a_laid_step_charges`) as it is, posed, and of a row
//! closed in place: 126, 235 and 95 by a plan's own pass; 717, 820 and 588
//! by one compiled for every way a map is read in; 3,367, 3,793 and 1,781
//! by the full one ([`Compiled::full`]), which stood in for 0.6–1.8 s while
//! each plan's own compiled. ↩️All were cut as 361 a step, the main PC's
//! dearest: a walk of 68 steps over 512 tiles by the full one, in one
//! submit, never came back, and the driver lost the device.
//!
//! THE FULL ONE AS THE APP COMPILES AHEAD ([`Composite::paced`]), A PLAN'S
//! OWN ONCE THE HAND RESTS, on the thread that compiles it apart
//! ([`CompilesApart::begin`]) — a run at a time on the engine's thread, and
//! none past the one under way once a hand is at work again. Till then a
//! walk it lays is cut by what the full one costs, which none is past.
//! 🔬Cut so for good, nothing measured but the full one, a step of a drag
//! over twelve rows went to the Tab in 29 submits where it goes in 5, and
//! took 7 to 13% longer (12-19).
//!
//! By the one way a device is timed (plugin/pace.rs): more and more steps
//! laid, till what they add is past what a run costs of its own
//! ([`turn_time_of`]), each run by the GPU's clock where it has one
//! ([`seconds_of`]).

use std::cell::Cell;

use super::{
    Budget, Compiled, Composite, NO_EDGE, Plan, Step, TILE, TILE_TEXELS, TileAt, TileSet, WHOLE,
};
use crate::device::Engine;
use crate::kernels::blend::mode::NORMAL;
use crate::kernels::plugin::{Pace, seconds_of, turn_time_of};
use crate::kernels::shared::{ResampleMap, stored_as};

/// The tiles the steps are laid over, across and down: 512 pixels a side,
/// as the pace's own probe fills the device with.
const ACROSS: u32 = 4;

/// The steps the first run lays, and the most one does.
const STEPS: (u32, u32) = (4, 1 << 12);

/// A hand came back before a pass was timed ([`Composite::charges`]): what
/// a step costs it is the next rest's to say.
pub(super) struct CutShort;

impl Composite {
    /// The engine's pace measured, and what a step costs the pass that
    /// takes any plan in its charges — once each, kept on the engine and
    /// here. Where one could not be, a walk goes as one of an engine not
    /// measured does ([`Composite::a_submit`]).
    ///
    /// 🚨A BAKE MAKES THE KERNELS TIMED HERE AND RUNS NONE (card
    /// the-arm64-bake-ends-before-its-test-does, 2026-12-22): it cuts no
    /// walk by what it would time, and its device is whatever the build
    /// machine has. ↩️It timed them, and round 1113's ARM64 build stopped:
    /// on that runner, whose one device is WARP, the first run of the pass
    /// that takes any plan ended the process (0xC0000409) with its DXIL
    /// made for shader model 6.0 or 6.2 — a model the bake says, not the
    /// device's own; made for 6.6 or 6.8 it ran, as it did for 6.0 on the
    /// main PC's WARP, x64.
    pub(crate) fn paced(&self, engine: &Engine) -> Option<()> {
        engine.on_thread(|| {
            if engine.bakes {
                return Pace::compiled(engine);
            }
            Pace::of(engine)?;
            let full = Compiled::full(None, self.pages.per_pass());
            if self.passes.charges(full).is_none() {
                let charges = self.charges(engine, full, &|| true).ok().flatten()?;
                self.passes.cost(full, Some(charges));
            }
            Some(())
        })
    }

    /// What a step costs `by`, made already or the full one, in the pace's
    /// charges — the pace measured first, where it was not —, none where the
    /// device refused, or [`CutShort`] once it no longer `goes_on`, asked
    /// ahead of each run.
    ///
    /// Each run is a body of the engine's thread, the others' between them.
    pub(super) fn charges(
        &self,
        engine: &Engine,
        by: Compiled,
        goes_on: &dyn Fn() -> bool,
    ) -> Result<Option<u32>, CutShort> {
        let Some(pace) = engine.on_thread(|| Pace::of(engine)) else {
            return Ok(None);
        };
        let cut = Cell::new(false);
        let took = self.a_step(engine, by, || {
            cut.set(!goes_on());
            !cut.get()
        });
        if cut.get() {
            return Err(CutShort);
        }
        Ok(took.map(|took| ((took / pace.pixel()).ceil() as u32).max(1)))
    }

    /// The seconds a step costs a pixel by `by`: a row under a pose, read in
    /// the dearest way that pass reads a map in — the dearest of the three
    /// kinds measured (above) — or moved whole, by one that reads in none.
    fn a_step(&self, engine: &Engine, by: Compiled, goes_on: impl Fn() -> bool) -> Option<f64> {
        let side = ACROSS * TILE;
        let pixels = u64::from(ACROSS * ACROSS) * TILE_TEXELS;
        let page: Vec<u8> =
            (0..pixels as u32).flat_map(|at| at.wrapping_mul(2654435761).to_le_bytes()).collect();
        let pages = [engine.filled("what a pass's steps read", &page, wgpu::BufferUsages::STORAGE)];
        let slots = 0..(ACROSS * ACROSS) as u16;
        let sets = [TileSet {
            x0: 0,
            y0: 0,
            columns: ACROSS,
            rows: ACROSS,
            tiles: slots.map(|slot| Some(TileAt { page: 0, slot })).collect(),
        }];
        let tiles: Vec<(i32, i32)> =
            (0..ACROSS as i32).flat_map(|row| (0..ACROSS as i32).map(move |column| (column, row))).collect();
        let smaller = [0.96, 0.0, 3.5, 0.0, 0.96, 2.5, 0.0, 0.0, 1.0];
        let map = match by.modes.dearest() {
            Some(mode) => ResampleMap::new(smaller, 1.0, mode, side, side)?,
            None => ResampleMap::moved(3, 2),
        };
        let step = Step::Row {
            set: 0,
            keys: None,
            chain: None,
            map,
            matrix: None,
            opacity: WHOLE,
            mode: NORMAL,
            masked: false,
        };
        let surface = by.surface.map(|token| {
            engine.device().create_texture(&wgpu::TextureDescriptor {
                label: Some("what a pass's steps are laid on"),
                size: wgpu::Extent3d { width: side, height: side, depth_or_array_layers: 1 },
                mip_level_count: 1,
                sample_count: 1,
                dimension: wgpu::TextureDimension::D2,
                format: stored_as(token),
                usage: wgpu::TextureUsages::STORAGE_BINDING,
                view_formats: &[],
            })
        });
        let budget = Budget { by: Some(by), ..self.widest() };
        let laid = |steps: u32| {
            if !goes_on() {
                return None;
            }
            let steps = vec![step; steps as usize];
            let plan = Plan {
                pages: &pages,
                sets: &sets,
                keys: &[],
                matrices: &[],
                chains: &[],
                steps: &steps,
                mask: None,
                stamps: None,
                variant: by.variant,
            };
            engine.on_thread(|| {
                let ((), took) = seconds_of(engine, || {
                    match &surface {
                        Some(surface) => self.show(engine, &plan, surface, [0, 0, side, side], budget).map(drop)?,
                        None => self.run(engine, &plan, &tiles, NO_EDGE, budget).map(drop)?,
                    }
                    engine.wait()
                })?;
                Some(took)
            })
        };
        let quicker = |steps| Some(laid(steps)?.min(laid(steps)?));
        Some(turn_time_of(quicker, STEPS.0, STEPS.1)? / pixels as f64)
    }
}
