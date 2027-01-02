//! THE PASSES THE PLANS OF RUNS BEFORE ASKED FOR, kept from run to run, so
//! that a build whose shaders are others makes them as the hand rests, not
//! each under the hand that first asks for it.
//!
//! 🔬Card a-new-builds-first-day-makes-each-shader-under-the-hand
//! (2026-12-24): at the user's lunch their app made some seventy pipelines
//! in trains, most of them the composite's own passes, 5–10 s each and of
//! that up to 3.6 s in the driver, each as a stroke or a zoom first asked
//! for it. The folder that keeps what was made (`platform::keep_shaders`)
//! answered none of them: the composite's shaders were others that day. A
//! hand draws on meanwhile — on a pass that takes its plan, or the full one
//! (`Composite::pass`) —, slower, beside a compiler at work.
//!
//! What is kept is what a pass is ASKED BY ([`Compiled`]), never what was
//! made of it: that is the folder's. A run made of what the last one was
//! finds each there as a plan asks, and asks for none ahead: a pipeline is
//! kept as long as the engine (`Kernels`, in `device.rs`), and those no
//! plan of the run comes to would be memory for nothing. A run made of
//! others asks for all of them behind (`Passes::asked_behind`), once.

use std::path::{Path, PathBuf};

use super::{Compiled, DEPTH};
use crate::kernels::shared::{ResampleModes, stored_token};

/// How many passes are kept, the ones asked for longest ago going first.
///
/// ⏳Estimated: a lunch of the user's asked for some seventy, a third of
/// them by plans.
const MOST: usize = 64;

/// The file's first line: what it is, and which layout follows.
const HEAD: &str = "anicel composite passes 1";

/// The passes plans asked for, kept in a file.
#[derive(Debug, Default)]
pub(super) struct AskedBefore {
    file: PathBuf,
    /// What this run's passes are made of ([`super::made_of`]).
    made_of: u64,
    /// The outputs passes are kept for: the tiles', and what the app's
    /// screens are stored as.
    shown: Option<&'static str>,
    /// The most pages a pass binds here.
    widest: usize,
    /// Whether the file was read.
    recalled: bool,
    /// The passes asked for, the latest last — this run's after those of
    /// the runs before.
    asked: Vec<Compiled>,
    /// Whether the file says something else than this.
    unwritten: bool,
}

/// What is to be done for the list at a rest.
#[derive(Debug, PartialEq)]
pub(super) enum Step {
    /// Read the file, and hand [`AskedBefore::recalled`] what it said.
    Recall(PathBuf),
    /// Write what the file is to say.
    Write(PathBuf, String),
}

impl AskedBefore {
    /// The list `file` keeps, for passes made of `made_of`, shown on
    /// surfaces stored as `shown` and binding `widest` pages at most.
    /// Nothing is read here.
    pub(super) fn kept_in(file: PathBuf, made_of: u64, shown: Option<&'static str>, widest: usize) -> Self {
        Self { file, made_of, shown, widest, ..Self::default() }
    }

    /// A plan asked for `wanted`, the first of this run.
    pub(super) fn asks(&mut self, wanted: Compiled) {
        // A variant is a measurement's, not the app's.
        if wanted.variant != 0 {
            return;
        }
        self.asked.retain(|asked| *asked != wanted);
        self.asked.push(wanted);
        self.let_go_past_most();
        self.unwritten = true;
    }

    /// Whether there is anything to do for the list.
    pub(super) fn has_to_do(&self) -> bool {
        !self.recalled || self.unwritten
    }

    /// The next thing to do, taken: whoever takes it does it. ⚠️Asked for
    /// once every pass asked for is made: a run that ends before leaves the
    /// file as it was, and the next asks for them all again — those made by
    /// then a read each.
    pub(super) fn next(&mut self) -> Option<Step> {
        if !self.recalled {
            // Said once, whatever comes of it: a file nobody can read is one
            // this run writes anew.
            self.recalled = true;
            return Some(Step::Recall(self.file.clone()));
        }
        std::mem::take(&mut self.unwritten).then(|| Step::Write(self.file.clone(), self.said()))
    }

    /// What the file `said` as it was read: the passes of the runs before.
    /// Answers those to be made at the rest, the latest asked for first: all
    /// this run has not asked for itself, where they were made of anything
    /// else than this run's.
    pub(super) fn recalled(&mut self, said: &str) -> Vec<Compiled> {
        let mut lines = said.lines();
        let whole = lines.next() == Some(HEAD);
        let made_of = lines.next().and_then(|line| u64::from_str_radix(line, 16).ok());
        let (true, Some(made_of)) = (whole, made_of) else { return vec![] };
        // Each as one is asked for here: a run that bound others, by another
        // adapter or before they went by steps, named what comes to one now.
        let named = lines.filter_map(named).filter(|pass| self.keeps(pass)).map(|pass| pass.by_steps(self.widest));
        let mut before: Vec<Compiled> = Vec::new();
        for pass in named.filter(|pass| !self.asked.contains(pass)) {
            before.retain(|earlier| *earlier != pass);
            before.push(pass);
        }
        let others = made_of != self.made_of;
        self.unwritten |= others;
        let again = if others { before.iter().rev().copied().collect() } else { vec![] };
        before.append(&mut self.asked);
        self.asked = before;
        self.let_go_past_most();
        again
    }

    /// Whether `pass` is one this run's screens ask for: another adapter's
    /// may be stored as this one stores none.
    fn keeps(&self, pass: &Compiled) -> bool {
        pass.surface.is_none() || pass.surface == self.shown
    }

    fn let_go_past_most(&mut self) {
        let past = self.asked.len().saturating_sub(MOST);
        self.asked.drain(..past);
    }

    /// What the file is to say.
    fn said(&self) -> String {
        let passes = self.asked.iter().map(name);
        let lines = [HEAD.to_owned(), format!("{:016x}", self.made_of)];
        lines.into_iter().chain(passes).map(|line| line + "\n").collect()
    }
}

/// What `file` says — nothing where there is none, or none that is text.
pub(super) fn read(file: &Path) -> String {
    std::fs::read_to_string(file).unwrap_or_default()
}

/// Has `file` say `said`, whole or not at all: a run beside this one reads
/// it. One that will not go costs the next run what this list saves.
///
/// Its folder is made where there is none: what keeps the shaders makes it on
/// D3D12 and on Vulkan, and nothing does on Metal. ↩️Till 2027-01-03 no list
/// was ever written on a Mac (card
/// the-list-of-passes-asked-for-is-never-written-on-apple).
pub(super) fn write(file: &Path, said: &str) {
    if let Some(folder) = file.parent() {
        // One that cannot be made is one the write below cannot go in.
        let _ = std::fs::create_dir_all(folder);
    }
    let part = file.with_extension(format!("{}.part", std::process::id()));
    let written = std::fs::write(&part, said).and_then(|()| std::fs::rename(&part, file));
    if written.is_err() {
        let _ = std::fs::remove_file(&part);
    }
}

/// `pass` on one line: its output, its modes, its levels, its switches and
/// its pages.
fn name(pass: &Compiled) -> String {
    let Compiled { surface, modes, levels, masked, windowed, normal, outlined, matted, still, pages, variant: _ } =
        *pass;
    let switches: String = [masked, windowed, normal, outlined, matted, still]
        .map(|on| if on { '1' } else { '0' })
        .iter()
        .collect();
    format!("{} {:x} {levels} {switches} {pages}", surface.unwrap_or("tiles"), modes.bits())
}

/// The pass `line` names ([`name`]) — none where it names no pass that could
/// be asked for: a line cut short, or a build's whose passes were others.
fn named(line: &str) -> Option<Compiled> {
    let words: Vec<&str> = line.split(' ').collect();
    let [surface, modes, levels, switches, pages] = words[..] else { return None };
    let surface = match surface {
        "tiles" => None,
        stored => Some(stored_token(stored)?),
    };
    let on: Vec<bool> = switches.chars().map(|on| on == '1').collect();
    let [masked, windowed, normal, outlined, matted, still] = on[..] else { return None };
    let levels = levels.parse().ok().filter(|levels| (1..=DEPTH).contains(levels))?;
    let pages = pages.parse().ok().filter(|&pages| pages > 0)?;
    let modes = ResampleModes::of_bits(u32::from_str_radix(modes, 16).ok()?)?;
    Some(Compiled { surface, modes, levels, masked, windowed, normal, outlined, matted, still, pages, variant: 0 })
}
