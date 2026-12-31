//! A line over a show on a real GPU (line.rs, drawn.wgsl `line_dashes`): its
//! edge and its dashes' ends by what they cover of a pixel, told by hand on
//! lines that lie on the pixels, and a show of several boxes against the
//! show of each.

use super::drawn_tests::{CHECKER, WHOLE_SCREEN, boxed, screen_of, target};
use super::line::{Dashes, Lines, Part, Turn};
use super::screen::tests::{SCREEN, camera};
use super::screen::{Camera, Screen, ShowStep};
use super::shown::{Shown, walked};
use super::tests::{Rig, rig};
use super::WHOLE;
use crate::kernels::shared::ResampleMode;
use crate::testing::last_error;

/// White, a pixel wide, four black of every eight.
const ANTS: Dashes = Dashes { half: 0.5, period: 8.0, on: 4.0, from: 0.0, light: 0xffff_ffff, dark: 0xff00_0000 };

/// The strip of a straight line from `from` to `to`, `half` + ½ either side.
fn straight(from: [f32; 2], to: [f32; 2], half: f32) -> Vec<Turn> {
    let way = [to[0] - from[0], to[1] - from[1]];
    let long = way[0].hypot(way[1]);
    let aside = [-way[1] / long * (half + 0.5), way[0] / long * (half + 0.5)];
    [(from, 0.0), (to, long)]
        .map(|([x, y], along)| [x + aside[0], y + aside[1], x - aside[0], y - aside[1], along])
        .to_vec()
}

fn lines(dashes: Dashes, of: &[Vec<Turn>]) -> Lines {
    let each = of.iter().map(|line| line.len() as u32).collect();
    Lines::new(dashes, of.concat(), each).expect("lines")
}

/// `part` of a screen holding nothing drawn with a grey floor and the line,
/// read back.
fn over_grey(part: &Part) -> Vec<u8> {
    let Rig { engine, composite } = rig();
    let texture = target(engine, SCREEN);
    let screen = screen_of(3);
    let grey = super::Paint::Colour(0xff80_8080);
    let steps = [ShowStep::Quad { paint: grey, outline: boxed([0, 0, SCREEN.0 as i32, SCREEN.1 as i32]) }];
    Shown::default()
        .show(engine, composite, &[&screen], &steps, &texture, part, composite.widest())
        .expect("show");
    engine.read_texture(&texture).expect("read the screen back")
}

fn texel(read: &[u8], x: u32, y: u32) -> [u8; 4] {
    let at = ((y * SCREEN.0 + x) * 4) as usize;
    read[at..at + 4].try_into().expect("a texel")
}

const GREY: [u8; 4] = [0x80, 0x80, 0x80, 0xff];

// A line a pixel wide down the middles of a row of pixels is that row, light
// and dark by turns as its dashes go, and nothing beside it; the march moves
// the dashes along it.
#[test]
fn a_line_on_a_row_of_pixels_is_that_row_and_its_dashes_go_along_it() {
    let along_a_row = vec![straight([4.0, 10.5], [44.0, 10.5], 0.5)];
    for from in [0.0f32, 3.0] {
        let over = Some(lines(Dashes { from, ..ANTS }, &along_a_row));
        let read = over_grey(&Part { rects: vec![WHOLE_SCREEN], over });
        for x in 0..SCREEN.0 {
            assert_eq!([texel(&read, x, 9), texel(&read, x, 11)], [GREY; 2], "beside it at {x}");
            let want = match x {
                4..44 if (x - 4 + from as u32) % 8 < 4 => [0, 0, 0, 0xff],
                4..44 => [0xff; 4],
                _ => GREY,
            };
            assert_eq!(texel(&read, x, 10), want, "{x}, marched {from}");
        }
    }
}

// Between two rows it covers half of each, and a dash that ends in a pixel's
// middle is half of it.
#[test]
fn a_line_between_two_rows_covers_half_of_each_and_a_dash_ends_where_it_ends() {
    let between = vec![straight([4.0, 11.0], [44.0, 11.0], 0.5)];
    let read = over_grey(&Part { rects: vec![WHOLE_SCREEN], over: Some(lines(ANTS, &between)) });
    for y in [10, 11] {
        assert!(texel(&read, 5, y)[0].abs_diff(0x40) <= 1, "dark: {:?}", texel(&read, 5, y));
        assert!(texel(&read, 9, y)[0].abs_diff(0xc0) <= 1, "light: {:?}", texel(&read, 9, y));
    }
    let on_a_row = vec![straight([4.0, 10.5], [44.0, 10.5], 0.5)];
    let half_a_step = Dashes { from: 0.5, ..ANTS };
    let read = over_grey(&Part { rects: vec![WHOLE_SCREEN], over: Some(lines(half_a_step, &on_a_row)) });
    // The dash ends at 7.5 and the next begins at 11.5.
    for x in [7, 11] {
        assert!(texel(&read, x, 10)[0].abs_diff(0x80) <= 1, "{x}: {:?}", texel(&read, x, 10));
    }
    // Marched ¼, the next begins at 11.75: past the middle of the pixel it is
    // the last quarter of, which is no less dark for that.
    let a_quarter = Dashes { from: 0.25, ..ANTS };
    let read = over_grey(&Part { rects: vec![WHOLE_SCREEN], over: Some(lines(a_quarter, &on_a_row)) });
    assert!(texel(&read, 11, 10)[0].abs_diff(0xbf) <= 1, "11: {:?}", texel(&read, 11, 10));
    assert_eq!(texel(&read, 12, 10), [0, 0, 0, 0xff]);
}

// A line that slants covers as many pixels as it is long and wide, light and
// dark alike.
#[test]
fn a_slanted_line_covers_what_it_is_long_and_wide() {
    let (from, to) = ([6.0, 5.0], [46.0, 35.0]);
    for half in [0.5f32, 1.0] {
        let light_alone = Dashes { half, on: 0.0, dark: 0xffff_ffff, ..ANTS };
        let over = Some(lines(light_alone, &[straight(from, to, half)]));
        let read = over_grey(&Part { rects: vec![WHOLE_SCREEN], over });
        let covered: f64 = read.chunks(4).map(|texel| f64::from(texel[0] - 0x80) / f64::from(0xffu8 - 0x80)).sum();
        let want = 50.0 * 2.0 * f64::from(half);
        assert!((covered - want).abs() < want * 0.03, "{covered} of {want}");
    }
}

// Each line of several is laid from its own first turn to its own last: none
// is joined to the next.
#[test]
fn several_lines_are_each_laid_apart() {
    let (one, other) = (straight([4.0, 10.5], [20.0, 10.5], 0.5), straight([30.0, 30.5], [50.0, 30.5], 0.5));
    let both = over_grey(&Part { rects: vec![WHOLE_SCREEN], over: Some(lines(ANTS, &[one.clone(), other.clone()])) });
    let alone = |line| over_grey(&Part { rects: vec![WHOLE_SCREEN], over: Some(lines(ANTS, &[line])) });
    let (one, other) = (alone(one), alone(other));
    assert!(one != other, "the premise: two lines");
    for (at, both) in both.chunks(4).enumerate() {
        let (one, other) = (&one[at * 4..][..4], &other[at * 4..][..4]);
        assert_eq!(both, if one == GREY { other } else { one }, "texel {at}");
    }
}

// A show of several boxes draws in each what the whole show draws there and
// nothing past them — a buffer opened and closed among its steps, and the
// line over them —, from a view's sheets as by the walk.
#[test]
fn a_show_of_several_boxes_is_the_whole_show_in_each_of_them() {
    let Rig { engine, composite } = rig();
    let screen = screen_of(23);
    let camera = Camera { mode: ResampleMode::Nearest, ..camera(1.0, (1.0, 0.0), (-37.0, -21.0)) };
    let steps = [
        ShowStep::Quad { paint: CHECKER, outline: boxed([0, 0, SCREEN.0 as i32, SCREEN.1 as i32]) },
        ShowStep::Open,
        ShowStep::Screen { screen: 0, camera, opacity: WHOLE },
        ShowStep::Close { opacity: 40000 },
    ];
    let line = lines(ANTS, &[straight([2.0, 3.0], [58.0, 44.0], 0.5)]);
    let rects = vec![[4, 4, 20, 12], [20, 4, 28, 30], [40, 20, 57, 44]];
    let by_sheets = |part: &Part, screens: &[&Screen]| {
        let texture = target(engine, SCREEN);
        Shown::default().show(engine, composite, screens, &steps, &texture, part, composite.widest()).expect("show");
        engine.read_texture(&texture).expect("read")
    };
    let by_the_walk = |part: &Part, screens: &[&Screen]| {
        let texture = target(engine, SCREEN);
        walked(engine, composite, screens, &steps, &texture, part, composite.widest()).expect("show");
        engine.read_texture(&texture).expect("read")
    };
    // The line lies over all of it, the buffer's too, whichever way it is.
    let all = Part { rects: vec![WHOLE_SCREEN], over: Some(line.clone()) };
    let apart = std::iter::zip(by_sheets(&all, &[&screen]), by_the_walk(&all, &[&screen]))
        .map(|(sheets, walk)| sheets.abs_diff(walk))
        .max();
    assert!(apart <= Some(2), "the two ways are {apart:?} apart");
    let shows: [(&str, &dyn Fn(&Part, &[&Screen]) -> Vec<u8>); 2] = [("sheets", &by_sheets), ("walk", &by_the_walk)];
    for (by, show) in shows {
        let whole = show(&Part { rects: vec![WHOLE_SCREEN], over: Some(line.clone()) }, &[&screen]);
        let unlined = show(&WHOLE_SCREEN.into(), &[&screen]);
        assert!(whole != unlined, "the premise: a line over it, {by}");
        let in_parts = show(&Part { rects: rects.clone(), over: Some(line.clone()) }, &[&screen]);
        for (y, x) in (0..SCREEN.1).flat_map(|y| (0..SCREEN.0).map(move |x| (y, x))) {
            let inside = rects.iter().any(|rect| rect[0] <= x && x < rect[2] && rect[1] <= y && y < rect[3]);
            let want = if inside { texel(&whole, x, y) } else { [0; 4] };
            assert_eq!(texel(&in_parts, x, y), want, "({x}, {y}) by {by}");
        }
    }
}

// Lines counted wrong, or of dashes none can be laid by, are none.
#[test]
fn lines_counted_wrong_or_dashed_by_nothing_are_refused() {
    let turns = straight([0.0, 0.0], [9.0, 0.0], 0.5);
    assert!(Lines::new(ANTS, turns.clone(), vec![3]).is_none());
    assert!(last_error().contains("2 turns, not 3"), "{}", last_error());
    let none_to_lay = [
        Dashes { period: 0.0, on: 0.0, ..ANTS },
        Dashes { on: 9.0, ..ANTS },
        Dashes { half: 0.0, ..ANTS },
        Dashes { from: f32::NAN, ..ANTS },
    ];
    for dashes in none_to_lay {
        assert!(Lines::new(dashes, turns.clone(), vec![2]).is_none(), "{dashes:?}");
        assert!(last_error().contains("dash no line"), "{}", last_error());
    }
}

// A line's own colour may be seen through: it is laid as straight alpha says.
#[test]
fn a_line_seen_through_is_laid_by_its_own_alpha() {
    let seen_through = Dashes { on: 0.0, light: 0x80ff_ffff, ..ANTS };
    let over = Some(lines(seen_through, &[straight([4.0, 10.5], [44.0, 10.5], 0.5)]));
    let read = over_grey(&Part { rects: vec![WHOLE_SCREEN], over });
    let [red, .., alpha] = texel(&read, 9, 10);
    assert!(red.abs_diff(0xc0) <= 1 && alpha == 0xff, "{:?}", texel(&read, 9, 10));
}

// One box of several past the target is no part of it, and nothing is drawn.
#[test]
fn a_box_past_the_target_is_refused_whichever_it_is() {
    let Rig { engine, composite } = rig();
    let screen = screen_of(3);
    let steps = [ShowStep::Quad { paint: CHECKER, outline: boxed([0, 0, SCREEN.0 as i32, SCREEN.1 as i32]) }];
    let texture = target(engine, SCREEN);
    for past in [[4, 4, SCREEN.0 + 1, 9], [9, 4, 9, 8]] {
        for rects in [vec![[0, 0, 4, 4], past], vec![past, [0, 0, 4, 4]]] {
            let part = Part { rects, over: None };
            let widest = composite.widest();
            assert!(Shown::default().show(engine, composite, &[&screen], &steps, &texture, &part, widest).is_none());
            assert!(last_error().contains("no rectangle of a"), "{}", last_error());
        }
    }
}
