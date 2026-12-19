//! The composite's passes as it keeps them: the full ones and the move,
//! one to an output, each in a cell of its own ([`OnePerOutput`]), and a
//! plan's own, made by the thread that compiles them apart ([`Passes`]).
//!
//! 🚨NOTHING IS COMPILED UNDER A LOCK OF THESE. A verb's body runs on the
//! engine's thread, and one that waits there for a compile leaves that
//! thread to the bodies behind it — but one that waits for a lock another
//! holds across its compile waits for the lock, and every body behind it
//! with it (`EngineThread`, in `device.rs`). So the locks are in this file
//! and no further: nothing here is handed the engine, and without it
//! nothing compiles (🗣️관제 2026-11-14 02:29,
//! the-ui-thread-never-enters-the-driver: 「잠금 안에서 처음 컴파일되는 일이
//! 표현되지 않게」). A full pass is compiled outside its cell and put in it
//! (`kernels::shared`, `kept_or_made`, whose scan reads the sources for a
//! cell filled under its own lock).
//!
//! ↩️Till 2026-11-14 the full passes lay with a plan's own under one lock,
//! held by the composite itself, and the first full pass of an output the
//! executor was not made with was compiled under it.

use std::sync::{Arc, Mutex, MutexGuard, OnceLock, PoisonError};

use super::Compiled;

/// A pass's cell, of one made once to an output: empty till it is made.
pub(super) type Cell = Arc<OnceLock<wgpu::ComputePipeline>>;

/// A pass made once to an output — the tiles', and a surface's of each
/// format one is stored in: the one that takes any plan
/// (`Compiled::full`), and the one that moves a surface's texels
/// (`moved.rs`), each kept so.
#[derive(Default)]
pub(super) struct OnePerOutput(Mutex<Vec<(Option<&'static str>, Cell)>>);

impl OnePerOutput {
    fn held(&self) -> MutexGuard<'_, Vec<(Option<&'static str>, Cell)>> {
        self.0.lock().unwrap_or_else(PoisonError::into_inner)
    }

    /// The cell of the pass for `surface`'s output — the one cell that
    /// output has.
    pub(super) fn cell(&self, surface: Option<&'static str>) -> Cell {
        let mut cells = self.held();
        if let Some((_, cell)) = cells.iter().find(|(of, _)| *of == surface) {
            return Arc::clone(cell);
        }
        let cell = Cell::default();
        cells.push((surface, Arc::clone(&cell)));
        cell
    }

    /// The outputs that have a cell.
    #[cfg(test)]
    pub(super) fn outputs(&self) -> Vec<Option<&'static str>> {
        self.held().iter().map(|&(of, _)| of).collect()
    }
}

/// Every pass of a plan's own asked for, with its pipeline once the thread
/// that compiles passes apart has made it, and whether that thread runs.
#[derive(Default)]
pub(super) struct Passes(Mutex<Asked>);

#[derive(Default)]
struct Asked {
    passes: Vec<Ask>,
    /// What a step costs each pass measured, in the pace's charges
    /// (step_cost.rs) — none for one the device refused to time.
    costs: Vec<(Compiled, Option<u32>)>,
    compiling: bool,
    /// What the thread that compiles apart said as it panicked, till a
    /// wait for it hears it ([`Passes::broken`]).
    #[cfg_attr(not(test), allow(dead_code))]
    broke: Option<String>,
}

/// A pass asked for: what for, its pipeline once made, and whether it was
/// asked behind — for no plan now ([`Passes::asked_behind`]).
struct Ask {
    wanted: Compiled,
    made: Option<wgpu::ComputePipeline>,
    behind: bool,
}

impl Asked {
    /// A plan's own pass made, and what a step costs it not measured: the
    /// latest asked for.
    fn untimed(&self) -> Option<Compiled> {
        let made = self.passes.iter().rev().filter(|ask| ask.made.is_some() && !ask.behind);
        made.map(|ask| ask.wanted).find(|made| self.costs.iter().all(|(of, _)| of != made))
    }
}

/// What the thread that compiles passes apart does next ([`Passes::next`]).
pub(super) enum Next {
    Make(Compiled),
    /// Measure what a step costs a pass it made (step_cost.rs).
    Time(Compiled),
}

impl Passes {
    fn held(&self) -> MutexGuard<'_, Asked> {
        self.0.lock().unwrap_or_else(PoisonError::into_inner)
    }

    /// What a step costs `lays`, in the pace's charges, once measured.
    pub(super) fn charges(&self, lays: Compiled) -> Option<u32> {
        self.held().costs.iter().find(|(of, _)| *of == lays).and_then(|&(_, charges)| charges)
    }

    /// What a step was measured to cost `lays` — none where the device
    /// refused, and it is not timed again.
    pub(super) fn cost(&self, lays: Compiled, charges: Option<u32>) {
        let mut held = self.held();
        held.costs.retain(|(of, _)| *of != lays);
        held.costs.push((lays, charges));
    }

    /// `compiled`'s pipeline, once made.
    pub(super) fn made(&self, compiled: Compiled) -> Option<wgpu::ComputePipeline> {
        let held = self.held();
        let asked = held.passes.iter().find(|ask| ask.wanted == compiled);
        asked.and_then(|ask| ask.made.clone())
    }

    /// `wanted`'s pipeline, once made — asked for a plan from here on, if
    /// it was not, or only behind —, and whether the thread that compiles
    /// apart is the caller's to start: where `wanted` is a plan's to come
    /// anew and none runs. One thread at a time: a second would take a
    /// second core from the frames. No test sees it.
    pub(super) fn asked(&self, wanted: Compiled) -> (Option<wgpu::ComputePipeline>, bool) {
        let mut held = self.held();
        let at = held.passes.iter().position(|ask| ask.wanted == wanted);
        let ask = match at {
            Some(at) if held.passes[at].made.is_some() || !held.passes[at].behind => {
                // A plan's from here on, made at a rest or not: one made
                // behind kept the mark, counted with no plan's (🔬검증/메인PC
                // 12-16, card the-first-stretch-of-a-box-waits-for-the-lift-to-answer).
                held.passes[at].behind = false;
                return (held.passes[at].made.clone(), false);
            }
            // Asked behind, a plan's now: the latest asked.
            Some(at) => Ask { behind: false, ..held.passes.remove(at) },
            None => Ask { wanted, made: None, behind: false },
        };
        held.passes.push(ask);
        (None, !std::mem::replace(&mut held.compiling, true))
    }

    /// Asks for `wanted` behind every pass asked for, if it was not: for no
    /// plan now, so compiled while the hand rests alone ([`Passes::next`]),
    /// the thread that compiles apart started for it at a rest
    /// ([`Passes::begins_at_rest`]).
    pub(super) fn asked_behind(&self, wanted: Compiled) {
        let mut held = self.held();
        if held.passes.iter().all(|ask| ask.wanted != wanted) {
            held.passes.insert(0, Ask { wanted, made: None, behind: true });
        }
    }

    /// The pass to compile next — the latest asked for a plan and not made,
    /// else, where the hand `rests` (asked under this lock, so a rest that
    /// finds this thread running finds it taking one), a plan's own made
    /// and not timed, which is cut finer till it is (step_cost.rs), then
    /// the latest asked behind — or none: the thread that compiles apart
    /// ends on that word, and runs no longer.
    pub(super) fn next(&self, rests: impl FnOnce() -> bool) -> Option<Next> {
        let mut held = self.held();
        let latest = |behind: bool| {
            let to_make = held.passes.iter().rev().filter(|ask| ask.made.is_none());
            to_make.filter(|ask| ask.behind == behind).map(|ask| ask.wanted).next()
        };
        let next = match latest(false) {
            None if rests() => held.untimed().map(Next::Time).or_else(|| latest(true).map(Next::Make)),
            next => next.map(Next::Make),
        };
        if next.is_none() {
            held.compiling = false;
        }
        next
    }

    /// Whether the thread that compiles apart is the caller's to start as
    /// the hand rests: where a pass is to be made or timed and none runs.
    pub(super) fn begins_at_rest(&self) -> bool {
        let mut held = self.held();
        let to_do = held.passes.iter().any(|ask| ask.made.is_none()) || held.untimed().is_some();
        to_do && !std::mem::replace(&mut held.compiling, true)
    }

    /// A pass made that takes `wanted`'s plans ([`Compiled::takes`]), with
    /// what it was compiled for — of those, the one binding the fewest
    /// pages, then holding the fewest levels, then reading the fewest
    /// modes: the pages a pass binds are what its reads pay for on the
    /// Galaxy Tab (`Compiled::pages`), and a mode compiled in costs a pass
    /// whether it runs or not (resample.wgsl's overrides) — or none.
    pub(super) fn taking(&self, wanted: Compiled) -> Option<(Compiled, wgpu::ComputePipeline)> {
        let held = self.held();
        held.passes
            .iter()
            .filter(|ask| ask.wanted.takes(&wanted))
            .filter_map(|ask| ask.made.clone().map(|made| (ask.wanted, made)))
            .min_by_key(|(made_for, _)| (made_for.pages, made_for.levels, made_for.modes.count()))
    }

    /// How many passes asked for are made: one more each time what stood in
    /// for a plan's own may stand in no longer (still.rs).
    pub(super) fn count(&self) -> usize {
        self.held().passes.iter().filter(|ask| ask.made.is_some()).count()
    }

    /// `wanted`'s pipeline, made.
    pub(super) fn put(&self, wanted: Compiled, pipeline: wgpu::ComputePipeline) {
        let mut held = self.held();
        if let Some(ask) = held.passes.iter_mut().find(|ask| ask.wanted == wanted) {
            ask.made = Some(pipeline);
        }
    }

    /// The thread that compiles apart ended under `panic`: none runs now,
    /// so the next pass asked for starts another — which tries again the
    /// pass this one could not make, as it is still not made.
    ///
    /// 🚨Till 2026-12-15 a panic there left the thread said to run for
    /// ever: no pass compiled apart came again, and a wait for one stood
    /// its 600 s, then failed saying nothing of why (card
    /// the-engine-lib-tests-crashed-once-with-an-access-violation, 관제
    /// 12-14 04:31: 「죽은 컴파일 스레드가 compiling 을 붙든 채 남지 않게
    /// 하면서, 그 패닉 문구를 기다리는 쪽(settle)의 실패 메시지에 실어라」 —
    /// three land gates on the main PC that day stood so).
    pub(super) fn broke(&self, panic: &(dyn std::any::Any + Send)) {
        let said = panic
            .downcast_ref::<&str>()
            .map(|said| (*said).to_owned())
            .or_else(|| panic.downcast_ref::<String>().cloned())
            .unwrap_or_else(|| "a panic that said nothing in words".to_owned());
        let mut held = self.held();
        held.compiling = false;
        held.broke = Some(said);
    }

    /// What the thread that compiles apart said as it last panicked, once:
    /// heard here, it is no longer held.
    #[cfg(test)]
    pub(super) fn broken(&self) -> Option<String> {
        self.held().broke.take()
    }

    /// Whether the thread that compiles apart runs.
    #[cfg(test)]
    pub(super) fn compiling(&self) -> bool {
        self.held().compiling
    }

    /// The passes asked for.
    #[cfg(test)]
    pub(super) fn asked_for(&self) -> Vec<Compiled> {
        self.held().passes.iter().map(|ask| ask.wanted).collect()
    }

    /// The passes asked for by a plan: none asked behind alone
    /// ([`Passes::asked_behind`]).
    #[cfg(test)]
    pub(super) fn asked_by_plans(&self) -> Vec<Compiled> {
        self.held().passes.iter().filter(|ask| !ask.behind).map(|ask| ask.wanted).collect()
    }
}
