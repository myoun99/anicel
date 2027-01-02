//! The editing screen on the engine (screen-on-the-engine c6): the canvas's
//! composite kept on its own grid, made again where the canvas changed, and
//! shown through the camera. The canvas is composited at its own pixels
//! before the camera samples it, so a magnified screen shows the result's
//! pixels and a pan or a zoom shows again what is kept
//! (gpu-canonical-store ④⑤).

#[cfg(test)]
#[path = "screen_tests.rs"]
pub(crate) mod tests;

use crate::device::{Encoding, Engine};
use crate::fail;
use crate::kernels::blend::mode::NORMAL;
use crate::kernels::shared::{ResampleMap, ResampleMode};

use super::kept::{self, Kept};
use super::{Budget, Composite, Outline, Paint, Plan, Step, WHOLE, meets};

/// The camera the screen is shown through: `inverse`, screen pixel to
/// canvas pixel (pixel (x, y) spanning x..x+1) — `[a, b, c, d, e, f]`,
/// canvas x = a·x + b·y + c, y = d·x + e·y + f — in `mode`, Nearest at
/// 100% and over, Bilinear under it down to over 50%, and Blend at 50% and
/// under (④, the app's display law). Affine: a view pans, zooms, turns
/// and flips, and leans no plane away, so no screen's size bounds its w
/// (M11, 관제 11-08 16:27).
///
/// ↩️It carried the display's scale too till 2026-11-19, read for nothing
/// but which halving stage to show ([`show_screens`]).
#[derive(Clone, Copy, Debug)]
pub(crate) struct Camera {
    pub(crate) inverse: [f64; 6],
    pub(crate) mode: ResampleMode,
}

/// The affine map `[a, b, c, d, e, f]` as a full inverse, its homogeneous
/// row (0, 0, 1).
pub(crate) fn affine([a, b, c, d, e, f]: [f64; 6]) -> [f64; 9] {
    [a, b, c, d, e, f, 0.0, 0.0, 1.0]
}

/// Tile set `set` laid whole in normal at `opacity` through `map`: a
/// screen's row.
pub(crate) fn row(set: usize, map: ResampleMap, opacity: u32) -> Step {
    Step::Row {
        set,
        keys: None,
        chain: None,
        map,
        matrix: None,
        opacity,
        mode: NORMAL,
        masked: false,
    }
}

/// One step of a show of screens onto one target ([`show_screens`]),
/// bottom to top — on the target's own texels, the plan's pixels there.
#[derive(Clone, Copy, Debug)]
pub(crate) enum ShowStep {
    /// Screen `screen`'s canvas through `camera`, laid in normal at
    /// `opacity` (65535 whole).
    Screen { screen: usize, camera: Camera, opacity: u32 },
    /// [`ShowStep::Screen`], of its canvas's pixels `piece` alone — [left,
    /// top, right, bottom) —, a cell of a sheet beside another's: read past
    /// its edges as its edge pixels are, so a pixel that lies on two cells
    /// shows its own whole and no seam (drawn.rs `DrawStep::Piece`, which
    /// has the law).
    Piece { screen: usize, camera: Camera, opacity: u32, piece: [i32; 4] },
    /// Opens a transparent buffer over the one on top.
    Open,
    /// Closes the buffer on top onto the one under it, in normal at
    /// `opacity` — a cut's picture at its strength in an O.L.
    Close { opacity: u32 },
    /// [`Step::Quad`]: a colour or a checker over an outline.
    Quad { paint: Paint, outline: Outline },
    /// [`Step::Within`]: the buffer on top cut to an outline.
    Within { outline: Outline },
}

impl ShowStep {
    /// The plan's step it is, of `screens` — a screen's row through its
    /// camera on that screen's floor. None where it names no screen of
    /// them or the camera lands nothing, saying so.
    fn step(self, screens: &[&Screen]) -> Option<Step> {
        Some(match self {
            // ⚠️The walk reads a piece as the canvas it is of: it shows one
            // only where no sheet of the device's holds the canvas
            // (`Shown::show`).
            ShowStep::Screen { screen, camera, opacity } | ShowStep::Piece { screen, camera, opacity, .. } => {
                let Some(shown) = screens.get(screen) else {
                    return fail(format!("a show lays screen {screen} of {}", screens.len()));
                };
                let mode = camera.mode;
                let Some(map) = ResampleMap::new(affine(camera.inverse), shown.floor, mode, 1, 1) else {
                    return fail("the camera lands nothing on the screen");
                };
                row(screen, map, opacity)
            }
            ShowStep::Open => Step::Open,
            ShowStep::Close { opacity } => Step::Close { opacity, mode: NORMAL, matrix: None, chain: None },

            ShowStep::Quad { paint, outline } => Step::Quad { paint, outline },
            ShowStep::Within { outline } => Step::Within { outline },
        })
    }
}

/// The kept canvases of `screens` shown onto the pixels `rect` of `target`
/// — [left, top, right, bottom) — by `steps`, bottom to top, as one plan:
/// each screen's row through its own camera, buffers, solids,
/// quadrilaterals and cuts to them, mixed in the composite's one law; the
/// rest of `target` left as it was. Submits the work and waits for none of
/// it ([`Composite::show`]); returns how many passes it took.
///
/// 🗣️유저 (card a-cut-change-remounts-every-timeline-row-Q2): 「한 화면에 섞어
/// 그린다(근본)」 — EACH CUT KEEPS ITS ONE PICTURE (F-610 「같은 타일은 한
/// 벌만」), AND THE TWO OF AN O.L ARE MIXED AS THEY ARE SHOWN, as an export
/// shows each cut's picture and mixes them (export/lay.wgsl). ↩️Each cut
/// was shown on a texture of its own, a panel's size, and Flutter laid the
/// two: 🔬198 MB at 4608 × 3584, opened as the playhead came into the O.L
/// and freed as it left — the step the Surface measured heavy. ↩️Then one
/// screen was shown over a ground (`show_over`, 2026-12-01: a cut thinned
/// as one with its pasteboard, 🗣️유저 「이 ol부분 자주 무겁거나
/// 튕기는거같은데」 — 🔬Flutter thinning the two on a layer the panel's size
/// took the raster thread's p95 to 21.5–23.9 ms a frame inside an O.L
/// against 4.0 outside); the ground is a step of the show now, as every
/// part a cut lays is.
///
/// THE ONE COMPOSITE AT EVERY SCALE (F-610-Q4, 🗣️유저 2026-11-19:
/// 「애초에 12.5%밑에서는 정확도는 의미없어. 안정확해도되 … 6.25밑에서
/// 두번째소재 만들고 들고있는게 별로잖아」). One read reaches no
/// further than Blend's ceiling, 16 px a side (`shared::resample`'s
/// `CEILING`), so under 1/16 a pixel's tent is cut short of what it
/// spans and the screen aliases there: a line a pixel wide shows
/// fainter or not at all by where it lies between two screen pixels'
/// centres. That is the price decided on, not a fault to mend with a
/// second picture.
///
/// ↩️Under 1/16 it read the composite halved, stage after stage, kept
/// beside it — ⅓ of its tiles at most — from 2026-11-07
/// (connection-round-checklist 11-07 02:04 (a), 캔버스 베이스 패널's ①
/// ②; halvings.rs, gone with this): each stage Blend at a half of the
/// one above, the screen reading the finest whose scale was back at
/// 1/16 or over, so a tent stayed whole at any scale — a line at 1/40
/// held its alpha wherever it lay. 🔬What ruled out the third way, a
/// ceiling at what each pixel spans (backup `work/gpu-shrink-ceiling`):
/// each output pixel walks its (2/s)² taps, and a pasteboard of nine S5
/// canvases took 118 ms at 1/160 and 456 ms at 1/320 on an RTX 4080
/// (11-07 01:52).
///
/// The screens' pictures are laid from the one pool's pages, taken once for
/// all of them ([`kept::laid`]): screen k's tiles are set k of the plan.
#[allow(clippy::too_many_arguments)]
pub(crate) fn show_screens(
    screens: &[&Screen],
    steps: &[ShowStep],
    engine: &Engine,
    composite: &Composite,
    target: &wgpu::Texture,
    rect: [u32; 4],
    budget: Budget,
) -> Option<usize> {
    shown_by(screens, steps, |plan| composite.show(engine, plan, target, rect, budget))
}

/// [`show_screens`] encoded on `encoding` after what it holds, on the
/// engine's thread ([`Composite::show_on`]).
#[allow(clippy::too_many_arguments)]
pub(crate) fn show_screens_on(
    encoding: &mut Encoding,
    screens: &[&Screen],
    steps: &[ShowStep],
    engine: &Engine,
    composite: &Composite,
    target: &wgpu::Texture,
    rect: [u32; 4],
    budget: Budget,
) -> Option<usize> {
    shown_by(screens, steps, |plan| composite.show_on(encoding, engine, plan, target, rect, budget))
}

/// What `show` answers of the plan `steps` of `screens` are shown by.
fn shown_by<T>(screens: &[&Screen], steps: &[ShowStep], show: impl FnOnce(&Plan) -> Option<T>) -> Option<T> {
    let canvases = screens.iter().map(|screen| screen.shows()).collect::<Option<Vec<&Kept>>>()?;
    let steps = steps.iter().map(|step| step.step(screens)).collect::<Option<Vec<Step>>>()?;
    let laid = kept::laid(&canvases)?;
    show(&laid.plan(&steps))
}

/// A canvas's screen: its composite over the pixels it covers once one is
/// laid — the page and what lies past it, a frame's world.
pub(crate) struct Screen {
    extent: [i32; 4],
    /// Blend's radius floor the camera samples on.
    floor: f64,
    /// What it shows, or why it shows nothing ([`Screen::shows`]).
    canvas: Result<Kept, String>,
}

impl Screen {
    /// Nothing composed yet, for a composite over the pixels `extent`,
    /// [left, top, right, bottom), shown on Blend's radius `floor` at
    /// least. None over no pixel — an extent of no width or no height, or
    /// turned inside out —, saying so.
    pub(crate) fn new(extent: [i32; 4], floor: f64) -> Option<Self> {
        let [left, top, right, bottom] = extent;
        if left >= right || top >= bottom {
            return fail(format!("a screen over {extent:?} holds no pixel"));
        }
        Some(Self { extent, floor, canvas: Err("a screen is shown before anything is composed on it".to_owned()) })
    }

    /// `plan` composited onto the kept canvas over its tiles that meet the
    /// pixels `changed`, [left, top, right, bottom) — the whole canvas the
    /// first time. Where the composite changed is the caller's to say: the
    /// kept tiles `changed` meets none of are kept as they were. An empty
    /// `changed` composites nothing on a canvas laid already. Submits the
    /// work, and waits for none of it.
    ///
    /// 🚨A CANVAS A COMPOSE FAILED ON IS NONE: made again in part, it would
    /// show a frame that is no frame's — so it is let go of, a show fails
    /// by name till a compose lays it whole again, and a screen's frame is
    /// not put up meanwhile (`ScreenTexture.present`). ↩️Till 2026-11-15 a
    /// compose's failure was thrown where it was asked, before the show
    /// (the-ui-thread-never-enters-the-driver B1-a: a compose is handed
    /// over unwaited now, and the show after it is handed over before its
    /// failure is told).
    ///
    /// 🚨AND THE SHOW FAILS BY WHY THAT COMPOSE DID: it is one refusal, told
    /// by two (card a-tall-wave-warp-is-refused-by-the-engine-and-blanks-
    /// the-canvas, 2026-12-24). ↩️By 「a screen is shown before anything is
    /// composed on it」 — so the app heard a cause besides the one there was,
    /// and could not tell the frame's own reason from it.
    pub(crate) fn compose(
        &mut self,
        engine: &Engine,
        composite: &Composite,
        plan: &Plan,
        changed: [i32; 4],
        budget: Budget,
    ) -> Option<()> {
        let made = match &mut self.canvas {
            Err(_) => Kept::made(engine, composite, plan, self.extent, budget).map(Some),
            Ok(canvas) => {
                let meets = |tile| meets(tile, changed);
                canvas.made_again(engine, composite, plan, meets, budget).map(|()| None)
            }
        };
        self.holds(made)
    }

    /// `made` — what a compose made anew, none of it where it made again
    /// what is here — kept, or nothing at all where the compose failed: why
    /// it did is why a show does till the next.
    fn holds(&mut self, made: Option<Option<Kept>>) -> Option<()> {
        match made {
            Some(None) => {}
            Some(Some(anew)) => self.canvas = Ok(anew),
            None => {
                self.canvas = Err(crate::last_error());
                return None;
            }
        }
        Some(())
    }

    /// `plan` composited onto a canvas nothing is composed on yet, as
    /// [`Screen::compose`] does the first time, but on the tiles that meet
    /// the pixels `fresh` alone — [left, top, right, bottom) —: every other
    /// tile `film`'s canvas keeps is copied from it as it is
    /// ([`Kept::made_over`]). Over a film nothing is composed on, the whole
    /// canvas.
    pub(crate) fn compose_over(
        &mut self,
        engine: &Engine,
        composite: &Composite,
        plan: &Plan,
        film: &Screen,
        fresh: [i32; 4],
        budget: Budget,
    ) -> Option<()> {
        if self.canvas.is_ok() {
            return fail("a screen is composed over a film only before anything is composed on it");
        }
        let Ok(under) = &film.canvas else {
            return self.compose(engine, composite, plan, self.extent, budget);
        };
        let fresh = |tile| meets(tile, fresh);
        let made = Kept::made_over(engine, composite, plan, self.extent, under, fresh, budget);
        self.holds(made.map(Some))
    }

    /// `steps` of `screens`, as [`show_screens`] shows them, composited onto
    /// the kept canvas as [`Screen::compose`] does a plan's: what a show puts
    /// on a target's texels are this canvas's pixels, for a camera of its own
    /// to show. None of `screens` is this one.
    ///
    /// A conte's picture is a raster of its camera's pixels laid on the
    /// page (F-215-Q1, 유저 2026-10-08: 「둘 다 카메라 해상도로」): shown
    /// through one camera it would have the canvas's pixels, not those.
    pub(crate) fn compose_shown(
        &mut self,
        engine: &Engine,
        composite: &Composite,
        (screens, steps): (&[&Screen], &[ShowStep]),
        changed: [i32; 4],
        budget: Budget,
    ) -> Option<()> {
        let laid = shown_by(screens, steps, |plan| self.compose(engine, composite, plan, changed, budget));
        if laid.is_none() {
            // One of them shows nothing: nor does this one, by why.
            self.canvas = Err(crate::last_error());
        }
        laid
    }

    /// The canvas a show of it reads. Fails where there is none, by why:
    /// nothing is composed on it yet, or what the last compose failed by.
    pub(crate) fn shows(&self) -> Option<&Kept> {
        match &self.canvas {
            Ok(canvas) => Some(canvas),
            Err(why) => fail(why.as_str()),
        }
    }

    /// Its canvas, once one is laid.
    pub(crate) fn canvas(&self) -> Option<&Kept> {
        self.canvas.as_ref().ok()
    }

    /// The pixels its canvas covers, [left, top, right, bottom).
    pub(crate) fn extent(&self) -> [i32; 4] {
        self.extent
    }

    /// Blend's radius floor it is shown on.
    pub(crate) fn floor(&self) -> f64 {
        self.floor
    }

    /// The bytes it keeps: its canvas's tiles.
    pub(crate) fn bytes(&self) -> u64 {
        self.canvas().map_or(0, Kept::bytes)
    }

    /// The box round the pixels its canvas shows otherwise than `other`'s
    /// ([`Kept::apart`]) — empty where nowhere; none where one of the two
    /// has nothing composed on it, or they are not told apart so.
    pub(crate) fn apart(&self, other: &Screen) -> Option<[i32; 4]> {
        self.canvas()?.apart(other.canvas()?)
    }

    /// Its canvas's tiles weighed again, as the pool keeps them now
    /// ([`Kept::weighed_again`]).
    pub(crate) fn weighed_again(&mut self) {
        if let Ok(canvas) = &mut self.canvas {
            canvas.weighed_again();
        }
    }

    /// The kept canvas alone through `camera` onto the pixels `rect` of
    /// `target` — [`show_screens`] of its one row, whole —: the tests' show
    /// of one screen.
    #[cfg(test)]
    pub(crate) fn show(
        &self,
        engine: &Engine,
        composite: &Composite,
        camera: Camera,
        target: &wgpu::Texture,
        rect: [u32; 4],
        budget: Budget,
    ) -> Option<usize> {
        let row = ShowStep::Screen { screen: 0, camera, opacity: WHOLE };
        show_screens(&[self], &[row], engine, composite, target, rect, budget)
    }
}
