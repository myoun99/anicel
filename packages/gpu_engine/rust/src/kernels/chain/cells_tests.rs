//! Cells over a picture — fx Cell Pattern —, on a real GPU, by what Worley's
//! paper says ("A Cellular Texture Basis Function", 1996), worked out here in
//! reals: a point drawn in each cell of a lattice, and how far off they lie —
//! of as many cells round as could matter and more, not of those the kernel
//! looks in.

use super::clouds_tests::{ALONE, BACK, CLIP, ENDLESS, PRESSED, TURNED, drawn, table_of, through, toned, white};
use super::{Colour, Op};
use super::tests::{chained, held, tiles};
use crate::kernels::blend::mode;
use crate::kernels::effects::tests::rgba;
use crate::kernels::effects::{CELLS_NAMED, CELLS_WORDS, LATTICE_WORDS, cells_words, points_drawn};
use crate::testing::assert_pinned;

const BUBBLES: u32 = 0;
const CRYSTALS: u32 = 1;
const PLATES: u32 = 2;
const PILLOW: u32 = 3;
const TUBULAR: u32 = 4;
const KINDS: [u32; 5] = [BUBBLES, CRYSTALS, PLATES, PILLOW, TUBULAR];

/// The six numbers the corner `node` of a lattice holds at a moment of so many
/// cells of time that come round, a half off nothing at the most: from one
/// drawn to the next, by its own time.
pub(super) fn wandered(node: [u32; 2], (moment, round): (f64, u32)) -> [[f64; 3]; 2] {
    let [x, y] = node;
    let own = x.wrapping_mul(49471).wrapping_add(y.wrapping_mul(37345)) & 0xffff;
    let time = moment + f64::from(own) / 65536.0;
    let at = |later: i64| drawn([x, y, (time.floor() as i64 + later).rem_euclid(i64::from(round)) as u32]);
    let (from, to, part) = (at(0), at(1), time - time.floor());
    let eased = part * part * part * (part * (part * 6.0 - 15.0) + 10.0);
    [16, 0].map(|down| {
        [0, 1, 2].map(|which| {
            let [from, to] = [from, to].map(|drawn| f64::from(drawn[which] >> down & 0xffff) / 65536.0 - 0.5);
            from + (to - from) * eased
        })
    })
}

/// Cells as the app names them, told in plain numbers.
#[derive(Clone)]
struct Cells {
    /// In cells of time.
    moment: f64,
    round: u32,
    kind: u32,
    /// How far apart a point's places lie, of a cell.
    apart: f64,
    strong: f64,
    bright: f64,
    past: u32,
    /// How many pixels a cell is wide, and where the first one lies.
    pixels: f64,
    first: [f64; 2],
    blend: u32,
    laid: f64,
}

impl Cells {
    fn plain(kind: u32) -> Self {
        Self {
            moment: 0.4,
            round: ENDLESS,
            kind,
            apart: 1.0,
            strong: 1.0,
            bright: 0.0,
            past: CLIP,
            pixels: 24.0,
            first: [-3.3, 7.45],
            blend: ALONE,
            laid: 1.0,
        }
    }

    fn words(&self) -> [u32; CELLS_NAMED] {
        let parts = |of: f64, whole: f64| (of * whole).round() as i64 as u32;
        let mut words = vec![
            parts(self.moment, 65536.0),
            self.round,
            self.kind,
            parts(self.apart, 65536.0),
            if self.apart <= 0.2 { 1 } else { 2 + u32::from(self.apart > 1.0) },
            parts(self.strong, 65536.0),
            parts(self.bright, 65535.0),
            self.past,
            parts(self.pixels, 16.0),
            self.blend,
            parts(self.laid, 65535.0),
        ];
        let each = 1.0 / self.pixels;
        let lattice = ([each, 0.0, self.first[0], 0.0, each, self.first[1]], 0.0, 0.0);
        words.extend(&table_of(&lattice)[..LATTICE_WORDS]);
        words.try_into().expect("the cells' words")
    }

    fn op(&self) -> Op<'static> {
        Op::Colour(Colour::Cells(cells_words(self.words()).expect("cells")))
    }

    /// Where the point of the cell `node` lies.
    fn point(&self, node: [i64; 2]) -> [f64; 2] {
        let [at, _] = wandered(node.map(|side| side as u32), (self.moment, self.round));
        [0, 1].map(|way| node[way] as f64 + 0.5 + at[way] * self.apart)
    }

    /// How bright they are at (`x`, `y`), before their tone, and to how much
    /// of that the kernel knows it — as it is by the nearest point and by each
    /// that lies as near to what the kernel tells: a third plate's border is
    /// another by the one of two and by the other.
    fn bright_at(&self, x: i32, y: i32) -> Vec<(f64, f64)> {
        let at = [f64::from(x) / self.pixels + self.first[0], f64::from(y) / self.pixels + self.first[1]];
        let cell = at.map(|side| side.floor() as i64);
        let long = |way: [f64; 2]| {
            if self.kind == CRYSTALS { way[0].abs().max(way[1].abs()) } else { way[0].hypot(way[1]) }
        };
        let mut points: Vec<_> = (0..81)
            .map(|which| [cell[0] + which % 9 - 4, cell[1] + which / 9 - 4])
            .map(|node| (self.point(node), node))
            .map(|(point, node)| ([point[0] - at[0], point[1] - at[1]], node))
            .map(|(way, node)| (long(way), way, node))
            .collect();
        points.sort_by(|one, other| one.0.total_cmp(&other.0));
        let as_near = points.iter().take_while(|(far, ..)| *far < points[0].0 + 3.0 / 8192.0).count();
        (0..as_near).map(|which| self.bright_by(which, &points)).collect()
    }

    /// That by the point `which` of `points`, how far each lies, that way and
    /// its cell, the nearest first.
    fn bright_by(&self, which: usize, points: &[(f64, [f64; 2], [i64; 2])]) -> (f64, f64) {
        let (far, near, node) = points[which];
        let others = || points.iter().enumerate().filter(|(at, _)| *at != which).map(|(_, one)| one);
        // Half of what the squares of the two are apart, over what they are.
        let border = |(there, way, _): &(f64, [f64; 2], [i64; 2])| {
            ((there * there - far * far) / (2.0 * (way[0] - near[0]).hypot(way[1] - near[1]))).max(0.0)
        };
        let own = |node: [i64; 2]| f64::from(drawn([node[0] as u32, node[1] as u32, u32::MAX])[2] >> 16) / 65536.0;
        // Where a border lies is known to an 8192nd of a cell, as where a point
        // does, and as much worse as the two are nearer each other than they
        // are to the pixel.
        let worse = |(there, way, _): &(f64, [f64; 2], [i64; 2])| {
            (1.0 + 1.5 * there / (way[0] - near[0]).hypot(way[1] - near[1])) / 8192.0
        };
        let bright = match self.kind {
            BUBBLES => 1.0 - (far * far).min(1.0),
            CRYSTALS => 1.0 - far.min(1.0),
            PLATES => {
                // As much of the pixel as lies past each border, of what lies
                // on this side of it.
                let past = |one: &(f64, [f64; 2], [i64; 2])| {
                    let part = (0.5 - border(one) * self.pixels).max(0.0);
                    (part / (1.0 - part), own(one.2))
                };
                let shown: Vec<_> = std::iter::once((1.0, own(node))).chain(others().map(past)).collect();
                let through = |one: &&(f64, [f64; 2], [i64; 2])| border(one) * self.pixels < 0.5;
                let known = self.pixels * others().filter(through).map(worse).sum::<f64>();
                let all = shown.iter().map(|(share, _)| share).sum::<f64>();
                return (shown.iter().map(|(share, own)| share * own).sum::<f64>() / all, known);
            }
            PILLOW => (points[1].0 - points[0].0).min(1.0),
            _ => {
                let (nearest, known) = others()
                    .map(|one| (border(one), worse(one)))
                    .min_by(|one, other| one.0.total_cmp(&other.0))
                    .expect("eighty more");
                return (1.0 - (4.0 * nearest).min(1.0).powi(2), 32.0 * nearest.min(0.25) * known);
            }
        };
        (bright, 0.0)
    }

    /// The grey a brightness is, 0 … 1.
    fn grey(&self, bright: f64) -> f64 {
        toned(bright - 0.5, self.strong, self.bright, self.past)
    }
}

/// `cells` as they are worked out, to a byte's own rounding and what an
/// 8192th of a cell makes of each kind, whose greys run over `runs` of 255 at
/// the least.
fn stand(said: &str, cells: &Cells, runs: u32) {
    let [mut least, mut most] = [255, 0];
    for ((x, y), out) in through(white, cells.op()) {
        let [red, green, blue, alpha] = out.to_le_bytes();
        assert_eq!([green, blue, alpha], [red, red, 255], "{said} at {x},{y}");
        let says = cells.bright_at(x, y);
        let is = |(bright, known): &(f64, f64)| {
            let close = 0.5 + cells.strong.max(1.0) * (0.6 + 255.0 * known);
            (f64::from(red) - cells.grey(*bright) * 255.0).abs() < close
        };
        assert!(says.iter().any(is), "{said} at {x},{y}: {red} for {says:?}");
        [least, most] = [least.min(u32::from(red)), most.max(u32::from(red))];
    }
    assert!(most - least >= runs, "{said}: from {least} to {most}");
}

/// Each kind, its points in the middle of their cells, a little off it,
/// anywhere in them and past them.
#[test]
fn cells_are_as_their_paper_says_by_every_kind() {
    for kind in KINDS {
        for apart in [0.0, 0.2, 1.0, 1.5] {
            let runs = if kind == BUBBLES || kind == CRYSTALS { 80 } else { 150 };
            stand(&format!("{kind}, {apart} apart"), &Cells { apart, ..Cells::plain(kind) }, runs);
        }
    }
}

/// Where three plates meet each has a third of a pixel, and four a quarter: no
/// one of them comes first.
#[test]
fn plates_share_the_pixel_they_meet_in() {
    // The first pixel's middle is a corner of four.
    let cells = Cells { apart: 0.0, first: [0.0, 0.0], pixels: 16.0, ..Cells::plain(PLATES) };
    let own = |x: i64, y: i64| f64::from(drawn([x as u32, y as u32, u32::MAX])[2] >> 16) / 257.0;
    let four = (own(0, 0) + own(-1, 0) + own(0, -1) + own(-1, -1)) / 4.0;
    let ((_, _), out) = through(white, cells.op()).find(|((x, y), _)| (*x, *y) == (0, 0)).expect("the first pixel");
    assert!((f64::from(out & 255) - four).abs() < 1.5, "{} for {four}", out & 255);
}

/// However large a cell is: of two pixels, and larger than the picture.
#[test]
fn cells_are_as_large_as_they_are_told() {
    for kind in KINDS {
        for pixels in [2.0, 7.3, 700.5] {
            let cells = Cells { pixels, first: [0.4, 0.6], ..Cells::plain(kind) };
            // One of 700 pixels is told to the twelfth of one.
            let slack = Cells { strong: if pixels > 700.0 { 1.0 } else { 1.5 }, ..cells };
            stand(&format!("{kind} of {pixels}"), &slack, 0);
        }
    }
}

/// On and on as their moment does, and round again where they are told to.
#[test]
fn points_go_on_by_their_moment() {
    let mut seen = Vec::new();
    for (moment, round) in [(0.25, ENDLESS), (0.75, ENDLESS), (3.4, ENDLESS), (65535.5, ENDLESS), (2.75, 3), (0.5, 1)] {
        let cells = Cells { moment, round, ..Cells::plain(PILLOW) };
        stand(&format!("at {moment} of {round}"), &cells, 150);
        seen.push(held(&chained(tiles(white), &[cells.op()]).expect("chain")));
    }
    for (one, other) in seen.iter().enumerate().flat_map(|(at, one)| seen[..at].iter().map(move |other| (one, other))) {
        assert_ne!(one, other);
    }
}

/// As strong and as bright as they are told, and past black and white as the
/// clouds are.
#[test]
fn cells_take_the_clouds_own_tone() {
    for past in [CLIP, PRESSED, BACK, PRESSED | TURNED, BACK | TURNED] {
        let cells = Cells { past, strong: 2.5, bright: 0.3, ..Cells::plain(PILLOW) };
        stand(&format!("by {past}"), &cells, 60);
    }
}

/// As clear as the picture is and leaving it so, as much of them as is said.
#[test]
fn cells_lie_on_the_picture_alone() {
    let picture = |x: i32, y: i32| if y < 40 { 0 } else { rgba(200, 100, 20, if x < 60 { 255 } else { 102 }) };
    let cells = Cells { laid: 0.6, blend: mode::NORMAL, ..Cells::plain(BUBBLES) };
    for ((x, y), out) in through(picture, cells.op()) {
        let [red, green, blue, alpha] = out.to_le_bytes().map(f64::from);
        let was = picture(x, y).to_le_bytes().map(f64::from);
        assert_eq!(alpha, was[3], "at {x},{y}");
        if alpha == 0.0 {
            continue;
        }
        for (there, was) in [red, green, blue].into_iter().zip(was) {
            let says = cells.grey(cells.bright_at(x, y)[0].0) * 255.0 * 0.6 + was * 0.4;
            assert!((there - says).abs() < 1.6, "at {x},{y}: {there} for {says}");
        }
    }
}

#[test]
fn cells_past_what_their_sums_hold_are_refused() {
    let but = |of: &Cells, at: usize, word: u32| {
        let mut words = of.words();
        words[at] = word;
        cells_words(words).is_some()
    };
    let most = Cells { apart: 1.5, ..Cells::plain(TUBULAR) };
    for (at, held, past) in [
        (0, u32::MAX, None),
        (1, 1, Some(0)),
        (1, ENDLESS, Some(ENDLESS + 1)),
        (2, 4, Some(5)),
        (3, 98304, Some(98305)),
        (4, 3, Some(4)),
        (4, 3, Some(2)),
        (4, 3, Some(0)),
        (5, (1 << 23) - 1, Some(1 << 23)),
        (6, (1 << 23) - 1, Some(1 << 23)),
        (7, BACK | TURNED, Some(3)),
        (7, 0, Some(8)),
        (8, 1, Some(0)),
        (8, (1 << 17) - 1, Some(1 << 17)),
        (9, ALONE, Some(0)),
        (10, 65535, Some(65536)),
        (CELLS_WORDS + LATTICE_WORDS - 1, 65535, Some(65536)),
    ] {
        // Only an endless one's moment runs so far.
        let of = if at == 1 { Cells { moment: 0.5, ..most.clone() } } else { most.clone() };
        assert!(but(&of, at, held), "word {at} of {held}");
        assert!(past.is_none_or(|past| !but(&of, at, past)), "word {at} of {past:?}");
    }
    // Looked for as far as points lie apart, and no less.
    for (apart, reach) in [(0.2, 1), (1.0, 2)] {
        let cells = Cells { apart, ..Cells::plain(PILLOW) };
        assert_eq!(cells.words()[4], reach);
        assert!(!but(&cells, 3, cells.words()[3] + 1), "{apart}");
    }
}

/// How long one is at a pixel is told by how many points it draws.
#[test]
fn a_tube_and_a_plate_draw_their_points_twice() {
    let drawn = |kind: u32, apart: f64| points_drawn(&cells_words(Cells { apart, ..Cells::plain(kind) }.words()).expect("cells"));
    assert_eq!([drawn(PILLOW, 0.1), drawn(PILLOW, 1.0), drawn(PILLOW, 1.5)], [18, 50, 98]);
    assert_eq!(KINDS.map(|kind| drawn(kind, 1.0)), [50, 50, 100, 50, 100]);
}

/// 📌: cells the same on any device, whoever draws them.
#[test]
fn every_device_lays_the_pinned_cells() {
    let picture = |x: i32, y: i32| {
        let ramp = |v: i32| (v & 255) as u32;
        rgba(ramp(x * 3), ramp(y * 2), ramp(x + y), ramp(255 - x / 2))
    };
    let normal = |kind: u32| Cells { blend: mode::NORMAL, laid: 0.6, ..Cells::plain(kind) };
    let all = [
        Cells { moment: 1.3, ..normal(BUBBLES) },
        Cells { apart: 1.5, pixels: 31.7, ..normal(CRYSTALS) },
        Cells { blend: mode::MULTIPLY, pixels: 50.0, ..normal(PLATES) },
        Cells { moment: 2.6, round: 3, past: PRESSED, strong: 1.7, ..normal(PILLOW) },
        Cells { past: BACK | TURNED, strong: 2.5, apart: 0.8, ..normal(TUBULAR) },
    ];
    let ops: Vec<_> = all.iter().map(Cells::op).collect();
    let out = held(&chained(tiles(picture), &ops).expect("chain"));
    let bytes: Vec<u8> = out.iter().flat_map(|word| word.to_le_bytes()).collect();
    assert_pinned("effects/cells", &bytes);
}
