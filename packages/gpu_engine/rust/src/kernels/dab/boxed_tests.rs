//! A picture tip averaged over its step's box (dab.wgsl `dab_tip_boxed`,
//! H60): the kernel against the law worked here in doubles, texel by
//! texel — each texel's tent, read linearly between texels, taken over the
//! box —, not by the kernel's parts and summed table.

use super::super::{Dab, Paper, Shape, Texture, Turn};
use super::{ONE_PAGE, on_paper, laid, new_dabs, pile_into, piled, read, tipped, tried};

/// A 16-texel tip with no two neighbours alike, opaque and clear
/// among them and up to its edge.
fn grain() -> Vec<u8> {
    (0..16 * 16)
        .map(|at| {
            let (x, y) = (at % 16, at / 16);
            match (x * 37 + y * 91 + x * y * 13) % 7 {
                0 => 0,
                1 => 255,
                rest => ((x * 29 + y * 53 + rest * 17) % 256) as u8,
            }
        })
        .collect()
}

/// What of a texel's tent, read linearly between texels, lies before `s`
/// texels from its centre.
fn before(s: f64) -> f64 {
    match s {
        _ if s <= -1.0 => 0.0,
        _ if s <= 0.0 => (1.0 + s).powi(2) / 2.0,
        _ if s <= 1.0 => 1.0 - (1.0 - s).powi(2) / 2.0,
        _ => 1.0,
    }
}

/// What a box from `low` to `high` takes of texel `k`'s tent.
fn taken(k: usize, low: f64, high: f64) -> f64 {
    before(high - k as f64) - before(low - k as f64)
}

/// The 16-bit level a box `width` × `height` texels about (x, y) — texel
/// k's centre at k — lays of `alphas`, `side` a side: summed over the
/// texels whose tents reach the box, the rest taking none.
fn law(alphas: &[u8], side: usize, [x, y]: [f64; 2], [width, height]: [f64; 2]) -> u32 {
    let reached = |centre: f64, half: f64| {
        let first = (centre - half - 1.0).floor().max(0.0) as usize;
        first..((centre + half + 1.0).ceil().max(0.0) as usize + 1).min(side)
    };
    let mut sum = 0.0;
    for row in reached(y, height / 2.0) {
        let down = taken(row, y - height / 2.0, y + height / 2.0);
        for column in reached(x, width / 2.0) {
            let across = taken(column, x - width / 2.0, x + width / 2.0);
            sum += across * down * f64::from(alphas[row * side + column]);
        }
    }
    (sum / (width * height) * 257.0).round() as u32
}

/// A dab of the tip `table` — a summed one — `radius` px at `centre`, its
/// minor axis `roundness` of its major, over a box `across` × `down`.
fn boxed<'a>(table: &'a Texture, radius: f64, centre: [f64; 2], roundness: f64, box_: [f64; 2]) -> Dab<'a> {
    let turn = Turn { cos: 1.0, sin: 0.0, roundness };
    let [across, down] = box_;
    Dab { shape: Shape::Tip { texture: table, radius, across, down }, ..tipped(table, radius, turn, centre) }
}

/// The most `dab` — of `alphas`, 16 a side, 8 px a radius, so a texel a
/// pixel — lays off the law at any pixel of its tile, nothing laid past its
/// square.
fn off_the_law(alphas: &[u8], dab: Dab) -> u32 {
    let Shape::Tip { radius, across, down, .. } = dab.shape else { panic!("a tip") };
    let roundness = dab.turn.roundness;
    let piled = piled(&[(0, 0)], [0; 4], &[dab]);
    let mut most = 0;
    for y in 0..32 {
        for x in 0..32 {
            let dx = x as f64 + 0.5 - dab.centre[0];
            let dy = y as f64 + 0.5 - dab.centre[1];
            let stretched = dy / roundness;
            let within = dx.abs() <= radius && dy.abs() <= radius * roundness && stretched.abs() <= radius;
            let at = [dx + radius - 0.5, stretched + radius - 0.5];
            let expected = if within { law(alphas, 16, at, [across, down]) } else { 0 };
            most = most.max(piled.at(0, x, y).0[3].abs_diff(expected));
        }
    }
    most
}

// Boxes under two texels each way (dab.wgsl `dab_near_sum`) — inside a
// texel, the centre an eighth or a quarter off a texel's, across one
// texel's centre or two each way, out past the tip's edges at its rim —,
// then two texels and more (`dab_box_sum`), across many, and past the tip
// whole; a tip squeezed to half, its box down its own columns: each pixel
// the law, to its rounding.
#[test]
fn a_tips_box_lays_its_picture_averaged_over_the_box() {
    let alphas = grain();
    let table = Texture::summed(&alphas, 16).expect("table");
    let near = [[0.375, 0.125], [0.75, 0.875], [0.75, 1.0], [1.5, 1.875], [1.96875, 1.25]];
    let whole = [[1.5, 2.5], [2.0, 2.0], [3.0, 5.0], [40.0, 24.0]];
    for box_ in near.into_iter().chain(whole) {
        let off = off_the_law(&alphas, boxed(&table, 8.0, [10.25, 10.125], 1.0, box_));
        assert!(off <= 1, "{box_:?}: {off} off");
    }
    for box_ in [[0.9, 1.8], [1.5, 2.5]] {
        let off = off_the_law(&alphas, boxed(&table, 8.0, [10.25, 10.125], 0.5, box_));
        assert!(off <= 1, "squeezed {box_:?}: {off} off");
    }
}

// A big dab's box — a tip 256 texels a side laid 400 px across, its box
// under two texels (dab.wgsl `dab_near_sum`) and over —, laid again and
// again on one tile inside it: each time each pixel the law, to its
// rounding.
// 🔬THE TESTS ABOVE HELD ON THE GALAXY TAB AND THIS DID NOT (board
// a-big-picture-tips-box-lays-other-bytes-each-time-on-the-galaxy,
// 브러시/렌더링 12-15): of a 16-texel tip 16 px across, its Adreno laid the
// law; of this, other bytes each time, a tenth of the pixels up to 8% over.
#[test]
fn a_big_dabs_box_lays_the_law_each_time() {
    let side = 256;
    let alphas: Vec<u8> = (0..side * side).map(|at| ((at * 7919) % 256) as u8).collect();
    let table = Texture::summed(&alphas, side as u32).expect("table");
    let (radius, centre) = (200.0, [256.0, 256.0]);
    let texel = |pixel: usize, centre: f64| (pixel as f64 + 0.5 - centre + radius) * side as f64 / (2.0 * radius) - 0.5;
    let kernel = &mut new_dabs();
    for box_ in [[0.63, 0.63], [3.0, 3.0]] {
        for turn in 0..3 {
            let dab = boxed(&table, radius, centre, 1.0, box_);
            let buffers = pile_into(kernel, (&[(1, 1)], ONE_PAGE), [0; 4], None, None, &[dab]).expect("pile");
            let laid = read(&buffers, 1, 1);
            let (mut off, mut most) = (0, 0);
            for y in 0..128 {
                for x in 0..128 {
                    let expected = law(&alphas, side, [texel(128 + x, centre[0]), texel(128 + y, centre[1])], box_);
                    let apart = laid.at(0, x, y).0[3].abs_diff(expected);
                    off += usize::from(apart > 1);
                    most = most.max(apart);
                }
            }
            assert!(most <= 1, "{box_:?}, time {turn}: {off} pixels off, at most {most}");
        }
    }
}

// dab.wgsl's `dab_axis` chooses a box's takes with no branch: the test
// above goes red only on an Adreno, which no CI runs, so the source is
// read for the branch that laid other bytes there.
#[test]
fn a_boxs_takes_are_chosen_with_no_branch() {
    let source = include_str!("dab.wgsl");
    let start = source.find("fn dab_axis(").expect("dab_axis");
    let body = &source[start..][..source[start..].find("\n}").expect("its end")];
    assert!(!body.contains("if ("), "dab_axis branches:\n{body}");
}

// A box 2^-9 texel wide within a texel lays the picture as it is read
// between its texels (dab_tip), the box's one rounding against the read's
// two.
#[test]
fn the_narrowest_box_lays_the_picture_as_it_is_read() {
    let alphas = grain();
    let table = Texture::summed(&alphas, 16).expect("table");
    let texels: Vec<f64> = alphas.iter().map(|&alpha| f64::from(alpha) / 255.0).collect();
    let tip = super::texture(&texels, 16);
    let narrowest = 1.0 / 512.0;
    let centre = [10.25, 10.125];
    let boxed = piled(&[(0, 0)], [0; 4], &[boxed(&table, 8.0, centre, 1.0, [narrowest; 2])]);
    let read = piled(&[(0, 0)], [0; 4], &[tipped(&tip, 8.0, Turn::STRAIGHT, centre)]);
    for y in 0..32 {
        for x in 0..32 {
            let (boxed, read) = (boxed.at(0, x, y).0[3], read.at(0, x, y).0[3]);
            assert!(boxed.abs_diff(read) <= 1, "({x}, {y}): {boxed} for {read}");
        }
    }
}

// The table: each word the alphas above and left of it, a row and a column
// of nothing first; then the picture two texels on each way, two 0s before
// it and three after, four bytes a word, and a word more.
#[test]
fn a_summed_tip_holds_what_lies_above_and_left_of_each_word() {
    let table = Texture::summed(&[1, 2, 3, 4], 2).expect("table");
    assert_eq!(table.kept.words[..9], [0, 0, 0, 0, 1, 3, 0, 4, 10]);
    let picture: Vec<u8> = table.kept.words[9..].iter().flat_map(|word| word.to_le_bytes()).collect();
    let mut drawn = [0u8; 56];
    drawn[16..18].copy_from_slice(&[1, 2]);
    drawn[23..25].copy_from_slice(&[3, 4]);
    assert_eq!(picture, drawn);
}

// A box reads a summed table and a summed table is read by a box alone —
// nor is one the paper —, and a table is no wider than its sums hold
// (4096) nor short of its alphas: each is refused, not read wrong.
#[test]
fn a_box_and_a_summed_table_go_together() {
    let alphas = grain();
    let table = Texture::summed(&alphas, 16).expect("table");
    let texels: Vec<f64> = alphas.iter().map(|&alpha| f64::from(alpha) / 255.0).collect();
    let tip = super::texture(&texels, 16);
    let refused = |dab: Dab| tried(&[(0, 0)], [0; 4], &[dab]).is_none();
    let centre = [10.0, 10.0];
    assert!(refused(boxed(&tip, 8.0, centre, 1.0, [1.0, 1.0])));
    assert!(refused(boxed(&table, 8.0, centre, 1.0, [0.0, 0.0])));
    assert!(refused(boxed(&table, 8.0, centre, 1.0, [-1.0, 1.0])));
    assert!(refused(boxed(&table, 8.0, centre, 1.0, [f64::NAN, 1.0])));
    assert!(!refused(boxed(&table, 8.0, centre, 1.0, [1.0, 1.0])));
    let paper = Paper { texture: &table, scale: 1.0, height: false };
    assert!(laid(&mut new_dabs(), &[(0, 0)], [0; 4], Some(&paper), &[on_paper(1.0)]).is_none());
    assert!(Texture::summed(&[], 0).is_none());
    assert!(Texture::summed(&alphas[1..], 16).is_none());
    assert!(Texture::summed(&vec![0; 4097 * 4097], 4097).is_none());
    assert!(Texture::summed(&vec![255; 4096 * 4096], 4096).is_some());
}
