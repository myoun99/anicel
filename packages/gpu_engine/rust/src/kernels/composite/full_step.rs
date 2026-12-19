//! What a step costs the pass that takes any plan ([`Compiled::full`]), on
//! the device the engine opened: what a walk that pass lays is cut into
//! submits by ([`Composite::a_submit`]).
//!
//! 🚨MEASURED, NOT WRITTEN DOWN (관제 2026-12-19, card the-galaxy-loses-
//! its-gpu-under-every-onion-row-and-the-engine-stays-dead: 「대역 패스의
//! 값은 잰 기기의 상수로 박지 않는다」): how much dearer that pass is than a
//! plan's own is the device's. 🔬Galaxy Tab S9 Ultra, 12-19, the charges a
//! step took (`what_a_laid_step_charges`): 125 as it is, 235 posed and 95
//! of a row closed in place by the plan's own pass — 3,289, 3,714 and
//! 1,772 by the full one, which stood in for 0.6–1.8 s while each plan's
//! own compiled and was cut as if it cost what they do. A walk of 68 steps
//! over 512 tiles by it, in one submit, never came back: the driver lost
//! the device.
//!
//! By the one way a device is timed (plugin/pace.rs): more and more steps
//! laid, till what they add is past what a run costs of its own
//! ([`turn_time_of`]), each run by the GPU's clock where it has one
//! ([`seconds_of`]).

use super::{Budget, Composite, NO_EDGE, Plan, Step, TILE, TILE_TEXELS, TileAt, TileSet, WHOLE};
use crate::device::Engine;
use crate::kernels::blend::mode::NORMAL;
use crate::kernels::plugin::{Pace, seconds_of, turn_time_of};
use crate::kernels::shared::{ResampleMap, ResampleMode};

/// The tiles the steps are laid over, across and down: 512 pixels a side,
/// as the pace's own probe fills the device with.
const ACROSS: u32 = 4;

/// The steps the first run lays, and the most one does.
const STEPS: (u32, u32) = (4, 1 << 12);

impl Composite {
    /// The engine's pace measured, and what a step costs the pass that
    /// takes any plan in its charges — once each, kept on the engine and
    /// here. Where one could not be, a walk goes as one of an engine not
    /// measured does ([`Composite::a_submit`]).
    pub(crate) fn paced(&self, engine: &Engine) -> Option<()> {
        engine.on_thread(|| {
            let pace = Pace::of(engine)?;
            if self.full_charges.get().is_none() {
                let charges = (self.full_step(engine)? / pace.pixel()).ceil();
                let _ = self.full_charges.set((charges as u32).max(1));
            }
            Some(())
        })
    }

    /// The seconds a step costs a pixel by the full pass: a row under a
    /// pose, the dearest of the three kinds measured (above).
    fn full_step(&self, engine: &Engine) -> Option<f64> {
        let side = ACROSS * TILE;
        let pixels = u64::from(ACROSS * ACROSS) * TILE_TEXELS;
        let page: Vec<u8> =
            (0..pixels as u32).flat_map(|at| at.wrapping_mul(2654435761).to_le_bytes()).collect();
        let pages = [engine.filled("what a full pass's steps read", &page, wgpu::BufferUsages::STORAGE)];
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
        let posed = Step::Row {
            set: 0,
            keys: None,
            chain: None,
            map: ResampleMap::new(smaller, 1.0, ResampleMode::Nearest, side, side)?,
            matrix: None,
            opacity: WHOLE,
            mode: NORMAL,
            masked: false,
        };
        let by_the_full = Budget { full: true, ..self.widest() };
        let laid = |steps: u32| {
            let steps = vec![posed.clone(); steps as usize];
            let plan = Plan {
                pages: &pages,
                sets: &sets,
                keys: &[],
                matrices: &[],
                chains: &[],
                steps: &steps,
                mask: None,
                stamps: None,
                variant: 0,
            };
            let ((), took) = seconds_of(engine, || {
                self.run(engine, &plan, &tiles, NO_EDGE, by_the_full)?;
                engine.wait().map(|_| ())
            })?;
            Some(took)
        };
        let quicker = |steps| Some(laid(steps)?.min(laid(steps)?));
        Some(turn_time_of(quicker, STEPS.0, STEPS.1)? / pixels as f64)
    }
}
