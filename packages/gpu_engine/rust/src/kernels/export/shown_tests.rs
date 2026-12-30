//! A frame as the screen shows it (gpu-export-path ①⑴): each pass reads
//! its rows by one law — a picture smaller than its frame among them — and
//! takes them straight where a writer keeps the alpha.

use super::tests::{frame, frame_on, mixed, premultiplied, put_in, rig};
use super::{Clear, Nv12, Nv12Shape, Opaque, OverGround, Picture, PngFilter, Shown, Straight};
use crate::device::Engine;
use crate::kernels::composite::Lent;
use crate::testing::{a_device_of_its_own, last_error};

/// 37 x 21: no side a tile's or a word's.
const WIDTH: u32 = 37;
const HEIGHT: u32 = 21;

/// What a frame holds past the picture: no pixel of these pictures.
const PAST: u32 = 0xff12_3456;

/// `picture`, of `pixel`, at the top-left of a frame of its own size and
/// of one 27 pixels wider and 3 taller, [`PAST`] beyond it — a read that
/// took the picture's width for the frame's would read other pixels.
fn framed(engine: &Engine, picture: Picture, pixel: impl Fn(u32, u32) -> u32) -> [Shown; 2] {
    let Picture { width, height } = picture;
    let wider = |x, y| if x < width && y < height { pixel(x, y) } else { PAST };
    [frame_on(engine, (width, height), &pixel), frame_on(engine, (width + 27, height + 3), wider)]
}

/// Every pass, compiled on the device that runs it.
type Passes<'a> = (&'a Nv12, &'a OverGround, &'a Clear, &'a Opaque, &'a PngFilter, &'a Straight);

/// What each pass puts for `picture` in `frame`, in one list: NV12, the
/// picture over a ground and cut over it, its clear bits, whether it is
/// opaque, its PNG rows of four and of three bytes a pixel, its pixels
/// straight, and the PNG rows of those.
fn every_pass(frame: &Shown, picture: Picture) -> Vec<Vec<u8>> {
    let rig = rig();
    let passes = (&rig.nv12, &rig.over_ground, &rig.clear, &rig.opaque, &rig.png, &rig.straight);
    every_pass_on(rig.engine, passes, frame, picture)
}

/// [`every_pass`] of `passes`, on `engine`.
fn every_pass_on(engine: &Engine, passes: Passes, frame: &Shown, picture: Picture) -> Vec<Vec<u8>> {
    let (nv12, over_ground, clear, opaque, png, straight) = passes;
    let read = |out: Option<Lent>, bytes: u64| {
        put_in(engine, &out.unwrap_or_else(|| panic!("the pass runs: {}", last_error())), bytes)
    };
    let (width, height) = (picture.width.next_multiple_of(2), picture.height.next_multiple_of(2));
    let shape = Nv12Shape {
        src_width: picture.width,
        src_height: picture.height,
        width,
        height,
        y_stride: width.next_multiple_of(4),
    };
    let rgb = over_ground.run(engine, frame, picture, [9, 99, 199], None).expect("over ground");
    let rgba = straight.run(engine, frame, picture).expect("straight");
    vec![
        read(nv12.run(engine, frame, shape), shape.bytes()),
        put_in(engine, &rgb, picture.rgb_words_bytes()),
        read(over_ground.run(engine, frame, picture, [9, 99, 199], Some(128)), picture.rgb_words_bytes()),
        read(clear.run(engine, frame, picture, 128), picture.clear_bytes()),
        read(opaque.run(engine, frame, picture), 4),
        read(png.rgba(engine, frame, picture), picture.png_bytes(4)),
        read(png.packed(engine, (rgb.buffer(), picture.rgb_bytes()), picture, 3), picture.png_bytes(3)),
        put_in(engine, &rgba, picture.rgba_bytes()),
        read(png.packed(engine, (rgba.buffer(), picture.rgba_bytes()), picture, 4), picture.png_bytes(4)),
    ]
}

/// A picture of 480 x 400 on a device that binds 512 KiB: less than its
/// frame (1,920 bytes a row, or 2,028 of the wider one), and than what the
/// passes over the ground, straight and of PNG rows put and read — so each
/// binds them a band of rows at a time.
const BANDED: (Picture, u64) = (Picture { width: 480, height: 400 }, 512 << 10);

// On a device whose binding holds less than a frame, every pass puts what
// one that binds the frame whole puts, and the device refuses no binding
// (board conversions-bind-a-frame-past-the-device-limit, 2026-11-17).
#[test]
fn every_pass_puts_a_frame_past_a_binding_as_it_puts_one_bound_whole() {
    let (picture, rig) = (BANDED.0, rig());
    let whole = framed(rig.engine, picture, mixed(9)).map(|frame| every_pass(&frame, picture));

    let turn = a_device_of_its_own();
    let engine = turn.engine_binding(BANDED.1);
    let own = (Nv12::new(), OverGround::new(), Clear::new(), Opaque::new(), PngFilter::new(), Straight::new());
    let passes = (&own.0, &own.1, &own.2, &own.3, &own.4, &own.5);
    for (at, frame) in framed(&engine, picture, mixed(9)).iter().enumerate() {
        assert!(every_pass_on(&engine, passes, frame, picture) == whole[at], "frame {at}");
    }
    engine.wait().expect("the device refused no binding");
}

// On a device that binds less than a frame, whether every pixel is opaque
// is asked of every band: an opaque frame is, and one clear pixel on its
// last row tells.
#[test]
fn whether_a_frame_past_a_binding_is_opaque_is_asked_of_every_band() {
    let turn = a_device_of_its_own();
    let engine = turn.engine_binding(BANDED.1);
    let (picture, opaque) = (BANDED.0, Opaque::new());
    let answer = |clear: Option<(u32, u32)>| {
        let pixel = |x, y| if Some((x, y)) == clear { 0 } else { 0xff00_0000 | x };
        let frame = frame_on(&engine, (picture.width, picture.height), pixel);
        let out = opaque.run(&engine, &frame, picture).expect("opaque");
        put_in(&engine, &out, 4)[0]
    };

    assert_eq!(answer(None), 255);
    assert_eq!(answer(Some((7, picture.height - 1))), 0);
    engine.wait().expect("the device refused no binding");
}

// Where a binding holds less than a row a pass reads or puts, the pass is
// refused, with why — not bound past.
#[test]
fn a_pass_whose_row_exceeds_a_binding_is_refused() {
    let turn = a_device_of_its_own();
    let engine = turn.engine_binding(1 << 16);
    let picture = Picture { width: 20_000, height: 2 };
    let rows = engine.exported.of_a_frame(&engine, picture.rgba_bytes());
    let frame = Shown::made(rows, picture);

    assert!(Straight::new().run(&engine, &frame, picture).is_none());
    assert_eq!(last_error(), "a row of a pass binds 80000 bytes, past a binding of 65536");
    engine.wait().expect("the device refused no binding");
}

// A picture at the top-left of a frame wider and taller is the picture
// alone: every pass puts the same bytes of both, its rows read as far
// apart as the frame's lie.
#[test]
fn every_pass_reads_a_picture_in_a_wider_frame_as_it_reads_it_alone() {
    let picture = Picture { width: WIDTH, height: HEIGHT };
    let [alone, wider] = framed(rig().engine, picture, premultiplied(5));

    assert_eq!(every_pass(&wider, picture), every_pass(&alone, picture));
}

/// The PNG row of four bytes a pixel of the one premultiplied `pixel`:
/// its filter's byte — 0, which every filter ties with on a lone pixel —
/// and the pixel straight.
fn straight(pixel: u32) -> Vec<u8> {
    let rig = rig();
    let picture = Picture { width: 1, height: 1 };
    let one = frame(1, 1, |_, _| pixel);
    let out = rig.png.rgba(rig.engine, &one, picture).expect("png rgba");
    put_in(rig.engine, &out, 5)
}

// ---- By hand, from the law (frame_shown.wgsl: c·255 / a, half up) ----

// 50·255 + 100 = 12,850, over 200 is 64; 100·255 + 100 = 25,600, over 200
// is 128. Opaque, a pixel is its own; clear, nothing — a colour left at
// alpha 0 too, which no premultiply leaves.
#[test]
fn a_shown_pixel_is_made_straight_by_its_alpha() {
    assert_eq!(straight(0xc864_0032), [0, 64, 0, 128, 200]);
    assert_eq!(straight(0xff1e_140a), [0, 10, 20, 30, 255]);
    assert_eq!(straight(0), [0, 0, 0, 0, 0]);
    assert_eq!(straight(0x0000_0010), [0, 0, 0, 0, 0]);
}

// Every alpha, each colour of it — none, half, all of it and one between
// — made straight as the law says, read through a GIF's cut at 1, which
// lays each pixel that is not clear whole, in its straight colour.
#[test]
fn every_alpha_makes_its_colours_straight_by_the_law() {
    let rig = rig();
    let picture = Picture { width: 255, height: 4 };
    let colours = |x: u32, y: u32| {
        let alpha = x + 1;
        [0, alpha / 2, alpha, (alpha * 7 + y) % (alpha + 1)][y as usize]
    };
    let frame = frame(255, 4, |x, y| {
        let c = colours(x, y);
        u32::from_le_bytes([c as u8, (x + 1 - c) as u8, (c / 3) as u8, (x + 1) as u8])
    });
    let out = rig.over_ground.run(rig.engine, &frame, picture, [7, 7, 7], Some(1));
    let rgb = put_in(rig.engine, &out.expect("over ground"), picture.rgb_bytes());
    let law = |c: u32, a: u32| ((c * 255 + a / 2) / a).min(255) as u8;
    for y in 0..4 {
        for x in 0..255 {
            let (a, c) = (x + 1, colours(x, y));
            let at = ((y * 255 + x) * 3) as usize;
            assert_eq!(rgb[at..at + 3], [law(c, a), law(a - c, a), law(c / 3, a)], "({x}, {y})");
        }
    }
}

// The straight pass takes each pixel by the same law, its alpha kept:
// every alpha over every colour, past its alpha too, in each of a pixel's
// three — the division the law asks for is a device's own, set right after
// (frame_shown.wgsl), so no pair of the two stands for another; and the
// pixel the PNG's row takes straight, the same four bytes.
#[test]
fn the_straight_pass_makes_every_pixel_straight_by_the_law() {
    let rig = rig();
    let picture = Picture { width: 255, height: 256 };
    let colours = |y: u32| [y, 255 - y, y * 97 % 256];
    let laid = frame(255, 256, |x, y| {
        let [r, g, b] = colours(y).map(|c| c as u8);
        u32::from_le_bytes([r, g, b, (x + 1) as u8])
    });
    let out = rig.straight.run(rig.engine, &laid, picture);
    let rgba = put_in(rig.engine, &out.expect("straight"), picture.rgba_bytes());
    let law = |c: u32, a: u32| ((c * 255 + a / 2) / a).min(255) as u8;
    for y in 0..256 {
        for x in 0..255 {
            let [r, g, b] = colours(y).map(|c| law(c, x + 1));
            let at = ((y * 255 + x) * 4) as usize;
            assert_eq!(rgba[at..at + 4], [r, g, b, (x + 1) as u8], "({x}, {y})");
        }
    }
    let one = frame(1, 1, |_, _| 0xc864_0032);
    let pixel = rig.straight.run(rig.engine, &one, Picture { width: 1, height: 1 });
    assert_eq!(put_in(rig.engine, &pixel.expect("straight"), 4), straight(0xc864_0032)[1..]);
}

// A shown frame's alpha is the top byte of its words wherever it lies: a
// pixel of 100 is under a cut at 128, and a picture all opaque is opaque.
#[test]
fn a_shown_frame_reads_each_alpha_where_it_lies() {
    let rig = rig();
    let one = frame(1, 1, |_, _| 0x6432_0a05);
    let bits = rig.clear.run(rig.engine, &one, Picture { width: 1, height: 1 }, 128);
    assert_eq!(put_in(rig.engine, &bits.expect("clear"), 4)[0] & 1, 1);
    let opaque = frame(WIDTH, HEIGHT, |x, y| mixed(3)(x, y) | 0xff00_0000);
    let picture = Picture { width: WIDTH, height: HEIGHT };
    let answer = put_in(rig.engine, &rig.opaque.run(rig.engine, &opaque, picture).expect("opaque"), 4);
    assert_eq!(answer, [255, 0, 0, 0]);
}

// 1·255 + 1 = 256, over 2 is 128: 127.5 goes up. A colour past its alpha
// — no premultiplied pixel — stops at 255: (200·255 + 50) / 100 is 510.
#[test]
fn half_rounds_up_and_a_colour_stops_at_255() {
    assert_eq!(straight(0x0200_0001), [0, 128, 0, 0, 2]);
    assert_eq!(straight(0x6400_00c8), [0, 255, 0, 0, 100]);
}

// Where a pass takes a pixel straight it takes the shown one straight: a
// movie's luma from (64, 0, 128) — ((66·64 + 25·128 + 128) >> 8) + 16 =
// 45, not 39 from (50, 0, 100) — and a GIF's cut pixel in the colour it
// was laid with, whole.
#[test]
fn a_pass_that_takes_a_pixel_straight_takes_the_shown_one_straight() {
    let rig = rig();
    let picture = Picture { width: 1, height: 1 };
    let shown = frame(1, 1, |_, _| 0xc864_0032);
    let shape = Nv12Shape { src_width: 1, src_height: 1, width: 2, height: 2, y_stride: 4 };
    let nv12 = put_in(rig.engine, &rig.nv12.run(rig.engine, &shown, shape).expect("nv12"), shape.bytes());
    assert_eq!(nv12[0], 45);
    let cut = rig.over_ground.run(rig.engine, &shown, picture, [255, 255, 255], Some(128));
    assert_eq!(put_in(rig.engine, &cut.expect("over ground"), 3), [64, 0, 128]);
}

// A pass over the shades lays the premultiplied pixel as it is: 50 + 255 ·
// 55 / 255, 0 + 55, 100 + 55.
#[test]
fn over_the_ground_a_shown_pixel_is_laid_as_it_is_premultiplied() {
    let rig = rig();
    let shown = frame(1, 1, |_, _| 0xc864_0032);
    let picture = Picture { width: 1, height: 1 };
    let out = rig.over_ground.run(rig.engine, &shown, picture, [255, 255, 255], None);
    assert_eq!(put_in(rig.engine, &out.expect("over ground"), 3), [105, 55, 155]);
}

// What a shown frame cannot be is refused, and says why.
#[test]
fn a_picture_the_frame_does_not_hold_is_refused() {
    let rig = rig();
    let frame = frame(WIDTH, HEIGHT, |_, _| 0);
    let tall = Picture { width: WIDTH, height: HEIGHT + 1 };
    assert!(rig.opaque.run(rig.engine, &frame, tall).is_none());
    assert_eq!(crate::testing::last_error(), "a 37x22 picture is not in a 37x21 frame");
}
