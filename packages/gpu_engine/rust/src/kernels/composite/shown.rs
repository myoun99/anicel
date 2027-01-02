//! What a view shows its screens from, kept between its shows (card
//! the-galaxy-tab-canvas-went-slow-on-build-1095-Q18 「one」): a sheet for
//! each run of screens shown through one camera (sheet.rs), laid again
//! where what its screens hold changed since it was laid, and the show
//! drawn from them (drawn.rs).
//!
//! WHERE A SCREEN CHANGED IS TOLD BY THE SLOTS ITS TILES ARE HELD IN, AS A
//! SCREEN SHOWN IN ANOTHER'S PLACE IS ([`Kept::apart`]): a sheet holds
//! every slot it was laid from (the pool's holds, [`Pictures::hold`]), so
//! none of them is written over or handed to another tile while it names
//! them — a slot it holds that a screen names now is the bytes it laid.
//! What it holds it lets go of as it is laid again, or dropped.

use crate::device::{Encoding, Engine};
use crate::kernels::pool::Pictures;

use super::drawn::DrawStep;
use super::line::Part;
use super::screen::{Camera, Screen, ShowStep, show_screens};
use super::sheet::{Sheet, SheetRow};
use super::{Budget, Composite, TileSet, WHOLE};

/// A view's sheets, one a run of its last show's ([`Shown::show`]).
#[derive(Default)]
pub(crate) struct Shown {
    runs: Vec<Run>,
}

/// A sheet and what it was laid from: each row's screen's tiles by slot,
/// held, and the row's opacity.
struct Run {
    sheet: Sheet,
    rows: Vec<Held>,
}

struct Held {
    pictures: Pictures,
    set: TileSet,
    opacity: u32,
}

impl Drop for Held {
    fn drop(&mut self) {
        self.pictures.release(self.set.tiles.iter().flatten().copied(), std::iter::empty());
    }
}

/// A run of a show's screens: rows shown one over another through one
/// camera onto one world — of one `piece` of it, or all —, on one radius
/// floor, nothing between them.
struct Of {
    camera: Camera,
    world: [i32; 4],
    floor: f64,
    piece: Option<[i32; 4]>,
    rows: Vec<SheetRow>,
}

impl Shown {
    /// What its sheets keep: each one's texels.
    pub(crate) fn bytes(&self) -> u64 {
        self.runs.iter().map(|run| run.sheet.bytes()).sum()
    }

    /// Test seam: its sheets' textures, which compare as the one texture.
    #[cfg(test)]
    pub(crate) fn textures(&self) -> Vec<wgpu::Texture> {
        self.runs.iter().map(|run| run.sheet.texture().clone()).collect()
    }

    /// `steps` of `screens` drawn onto `part` of `target` from its sheets,
    /// each laid again first where its screens changed since (the module's
    /// doc): the walk's show ([`show_screens`]) drawn by the GPU's filter —
    /// and the part's line over it. Where a run's world is past what a sheet
    /// of the device holds, the walk's show itself ([`walked`]), and no
    /// sheet is kept. Submits the work — one submit, as the walk's show is —
    /// and waits for none of it.
    #[track_caller]
    pub(crate) fn show(
        &mut self,
        engine: &Engine,
        composite: &Composite,
        screens: &[&Screen],
        steps: &[ShowStep],
        target: &wgpu::Texture,
        part: &Part,
        budget: Budget,
    ) -> Option<()> {
        let (runs, drawn) = runs_of(screens, steps)?;
        if !runs.iter().all(|run| Sheet::fits(engine, run.world)) {
            self.runs.clear();
            return walked(engine, composite, screens, steps, target, part, budget);
        }
        let by = std::panic::Location::caller();
        engine.on_thread(|| {
            let mut encoding = Encoding::by(engine, by);
            self.runs.truncate(runs.len());
            for (at, run) in runs.iter().enumerate() {
                if self.runs.len() == at {
                    let sheet = Sheet::new(engine, run.world, target.format())?;
                    self.runs.push(Run { sheet, rows: Vec::new() });
                }
                let kept = &mut self.runs[at];
                kept.over(engine, run.world, target.format())?;
                kept.lay(&mut encoding, engine, composite, screens, &run.rows, budget)?;
            }
            let sheets: Vec<&Sheet> = self.runs.iter().map(|run| &run.sheet).collect();
            let drawn = composite.drawn.draw_on(&mut encoding, engine, &sheets, &drawn, target, part);
            encoding.submit();
            drawn
        })
    }
}

/// `steps` of `screens` shown onto each box of `part` of `target` by the walk
/// ([`show_screens`]), and the part's line over them after: the walk lays
/// none. Submits the work and waits for none of it.
#[track_caller]
#[allow(clippy::too_many_arguments)]
pub(crate) fn walked(
    engine: &Engine,
    composite: &Composite,
    screens: &[&Screen],
    steps: &[ShowStep],
    target: &wgpu::Texture,
    part: &Part,
    budget: Budget,
) -> Option<()> {
    for &rect in &part.rects {
        show_screens(screens, steps, engine, composite, target, rect, budget)?;
    }
    composite.drawn.line_over(engine, target, part)
}

impl Run {
    /// Its sheet over the world pixels `world` stored as `format`
    /// ([`Sheet::over`]) — laid anew where it is not as it was, what it
    /// holds let go of. None, saying why, where no sheet of the device's is
    /// one over `world`: it is then as it was.
    fn over(&mut self, engine: &Engine, world: [i32; 4], format: wgpu::TextureFormat) -> Option<()> {
        if !self.sheet.over(engine, world, format)? {
            self.rows.clear();
        }
        Some(())
    }

    /// Its sheet laid again where `rows` of `screens` show otherwise than
    /// what it holds — all of it where the rows are others —, and holding
    /// theirs from here on.
    fn lay(
        &mut self,
        encoding: &mut Encoding,
        engine: &Engine,
        composite: &Composite,
        screens: &[&Screen],
        rows: &[SheetRow],
        budget: Budget,
    ) -> Option<()> {
        let world = self.sheet.world();
        let mut changed: Option<[i32; 4]> = None;
        let mut grow = |part: [i32; 4]| {
            if part[0] < part[2] && part[1] < part[3] {
                changed = Some(changed.map_or(part, |[l, t, r, b]| {
                    [l.min(part[0]), t.min(part[1]), r.max(part[2]), b.max(part[3])]
                }));
            }
        };
        let alike = self.rows.len() == rows.len();
        for (at, row) in rows.iter().enumerate() {
            let kept = screens[row.screen].canvas()?;
            let (pictures, _) = kept.held();
            match self.rows.get(at).filter(|_| alike) {
                Some(held) if held.opacity == row.opacity && held.pictures.is(pictures) => {
                    grow(kept.apart_from(&held.set));
                }
                _ => grow(world),
            }
        }
        let Some(changed) = changed else {
            return Some(());
        };
        self.sheet.lay(encoding, engine, composite, screens, rows, changed, budget)?;
        let mut held = Vec::with_capacity(rows.len());
        for row in rows {
            let (pictures, set) = screens[row.screen].canvas()?.held();
            let places: Vec<_> = set.tiles.iter().flatten().copied().collect();
            pictures.hold(engine, &places)?;
            held.push(Held { pictures: pictures.clone(), set: set.clone(), opacity: row.opacity });
        }
        self.rows = held;
        Some(())
    }
}

/// `steps` cut into runs — each the screens' rows one over another through
/// one camera onto one piece of one world, on one floor, nothing between
/// them — and the steps drawn from their sheets: a run's first row its
/// sheet, laid whole; its others nothing. None where a step names no screen of them or one nothing is
/// composed on, saying so.
fn runs_of(screens: &[&Screen], steps: &[ShowStep]) -> Option<(Vec<Of>, Vec<DrawStep>)> {
    let (mut runs, mut drawn): (Vec<Of>, Vec<DrawStep>) = (Vec::new(), Vec::new());
    let mut open = false;
    for step in steps {
        let other = match *step {
            ShowStep::Screen { screen, camera, opacity } => Err((screen, camera, opacity, None)),
            ShowStep::Piece { screen, camera, opacity, piece } => Err((screen, camera, opacity, Some(piece))),
            ShowStep::Open => Ok(DrawStep::Open),
            ShowStep::Close { opacity } => Ok(DrawStep::Close { opacity }),
            ShowStep::Quad { paint, outline } => Ok(DrawStep::Quad { paint, outline }),
            ShowStep::Within { outline } => Ok(DrawStep::Within { outline }),
        };
        let (screen, camera, opacity, piece) = match other {
            Err(row) => row,
            Ok(step) => {
                open = false;
                drawn.push(step);
                continue;
            }
        };
        let Some(shown) = screens.get(screen) else {
            return crate::fail(format!("a show lays screen {screen} of {}", screens.len()));
        };
        shown.shows()?;
        let (world, floor) = (shown.extent(), shown.floor());
        let row = SheetRow { screen, opacity };
        match runs.last_mut() {
            Some(run)
                if open
                    && same(run.camera, camera)
                    && (run.world, run.floor, run.piece) == (world, floor, piece) =>
            {
                run.rows.push(row);
            }
            _ => {
                let (sheet, opacity) = (runs.len(), WHOLE);
                drawn.push(match piece {
                    None => DrawStep::Sheet { sheet, camera, floor, opacity },
                    Some(piece) => DrawStep::Piece { sheet, camera, floor, opacity, piece },
                });
                runs.push(Of { camera, world, floor, piece, rows: vec![row] });
                open = true;
            }
        }
    }
    Some((runs, drawn))
}

/// Whether two cameras show alike: one map, one filter.
fn same(one: Camera, other: Camera) -> bool {
    one.inverse == other.inverse && one.mode == other.mode
}
