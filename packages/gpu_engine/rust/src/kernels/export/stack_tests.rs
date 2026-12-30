//! A frame made of its ground and the pictures over it (gpu-export-path
//! ①⑵): what a lay each would leave on it, put in one pass.

use super::lay_tests::{words, words_on};
use super::tests::{frame as uploaded, frame_on, premultiplied, rig};
use super::{Lay, Picture, Shown, Stack};
use crate::kernels::shared::{gpu_engine_kernels_built_here, room};
use crate::testing::{a_device_of_its_own, an_engine_of_its_own, last_error};

/// 101 x 21 — past one group of 64 across, and no whole number of them.
const PICTURE: Picture = Picture { width: 101, height: 21 };

const WHITE: u32 = 0xffff_ffff;
const RED: u32 = 0xff00_00ff;

/// Five pictures of [`PICTURE`], each its own mix of every alpha.
fn pictures() -> Vec<Shown> {
    (1..=5).map(|seed| uploaded(PICTURE.width, PICTURE.height, premultiplied(seed))).collect()
}

// A ground of straight 0x80 alpha, blue 0x40, green 0x80, red 0xff is kept
// premultiplied (premultiply.wgsl): red 255·128/255 = 128, green
// 128·128/255 = 64.25 → 64, blue 64·128/255 = 32.1 → 32.
#[test]
fn a_frame_of_no_picture_is_its_ground_premultiplied() {
    let rig = rig();
    assert_eq!(words(&rig.ground(Picture { width: 5, height: 3 }, 0x8040_80ff)), vec![0x8020_4080; 15]);
}

#[test]
fn a_ground_of_no_alpha_leaves_the_frame_clear() {
    let rig = rig();
    assert_eq!(words(&rig.ground(Picture { width: 5, height: 3 }, 0x00ff_ffff)), vec![0; 15]);
}

// Of none to more than a pass lays, over a ground there, half there and
// none, each of a pass's at a strength of its own: the frame each lay in
// turn leaves, to the byte.
#[test]
fn a_frame_is_what_a_lay_of_each_picture_in_turn_leaves() {
    let (rig, pictures) = (rig(), pictures());
    let strengths = [50_000, 40_000, 30_000, 65_534, 1];
    for ground in [WHITE, 0x8040_80ff, 0] {
        for many in 0..=pictures.len() {
            let laid: Vec<(&Shown, u16)> = pictures.iter().zip(strengths).take(many).collect();
            let by_turns = rig.ground(PICTURE, ground);
            for &(picture, strength) in &laid {
                rig.lay.run(rig.engine, &by_turns, (picture, (0, 0)), strength, None, None).expect("laid");
            }
            let made = rig.stack.run(rig.engine, &rig.lay, PICTURE, ground, &laid).expect("a stack");
            assert!(words(&made) == words(&by_turns), "{many} over {ground:x}");
        }
    }
}

// 🚨One pass puts a film's frame — its ground, an apron, the picture and
// the veils —, and one past them is laid by one more.
#[test]
fn a_frame_of_three_pictures_is_one_pass() {
    let engine = an_engine_of_its_own();
    let (stack, lay) = (Stack::new(), Lay::new());
    let four = Picture { width: 4, height: 4 };
    let picture = frame_on(&engine, (4, 4), |_, _| RED);
    let passes = |many: usize| {
        let before = engine.queue.submits.kept_now().len();
        stack.run(&engine, &lay, four, WHITE, &vec![(&picture, u16::MAX); many]).expect("a stack");
        engine.queue.submits.kept_now()[before..].iter().map(|submit| submit.dispatches).collect::<Vec<_>>()
    };

    assert_eq!([0, 1, 3].map(passes), [[1]; 3]);
    assert_eq!(passes(4), [1, 1]);
}

// Bottom up: the last of them is what shows, and one at half shows what is
// under it — 32768 of 65535, green and blue (32767 + 128) / 257 → 127.
#[test]
fn the_last_of_a_stack_lies_over_the_others() {
    let rig = rig();
    let one = Picture { width: 1, height: 1 };
    let [white, red] = [WHITE, RED].map(|word| uploaded(1, 1, |_, _| word));
    let made = |laid: &[(&Shown, u16)]| {
        words(&rig.stack.run(rig.engine, &rig.lay, one, 0, laid).expect("a stack"))
    };

    assert_eq!(made(&[(&white, u16::MAX), (&red, u16::MAX)]), [RED]);
    assert_eq!(made(&[(&red, u16::MAX), (&white, u16::MAX)]), [WHITE]);
    assert_eq!(made(&[(&white, u16::MAX), (&red, 32768)]), [0xff7f_7fff]);
}

// A binding of three of its rows makes it three rows a pass, each band's
// frame and pictures bound from where the device lets a binding begin.
#[test]
fn a_frame_past_a_binding_is_made_a_band_of_rows_at_a_time() {
    let (rig, pictures) = (rig(), pictures());
    let step = u64::from(rig.engine.device().limits().min_storage_buffer_offset_alignment);
    let laid = [(&pictures[0], u16::MAX), (&pictures[1], 30_000), (&pictures[2], 50_000)];
    let made = |room: u64| {
        words(&rig.stack.made_by(rig.engine, PICTURE, WHITE, &laid, room).expect("a stack"))
    };

    assert!(made(step + 3 * 4 * u64::from(PICTURE.width)) == made(room(rig.engine)));
}

// On a device whose binding holds less than the frame and its picture: the
// device refuses no binding.
#[test]
fn a_frame_past_the_device_s_binding_is_made() {
    let turn = a_device_of_its_own();
    let engine = turn.engine_binding(1 << 16);
    let picture = Picture { width: 330, height: 200 };
    let word = |x: u32, y: u32| 0xff00_0000 | x << 8 | y;
    let over = frame_on(&engine, (330, 200), word);
    let made = Stack::new().run(&engine, &Lay::new(), picture, WHITE, &[(&over, u16::MAX)]).expect("a stack");

    engine.wait().expect("the device refused no binding");
    let expected: Vec<u32> = (0..200).flat_map(|y| (0..330).map(move |x| word(x, y))).collect();
    assert!(words_on(&engine, &made) == expected);
}

// Each picture is the frame's size, those a pass lays and those past them.
#[test]
fn a_picture_not_the_frame_s_size_is_refused() {
    let rig = rig();
    let (own, wide, tall) = (
        uploaded(4, 4, |_, _| RED),
        uploaded(5, 4, |_, _| RED),
        uploaded(4, 3, |_, _| RED),
    );
    let four = Picture { width: 4, height: 4 };
    let refused = |laid: &[(&Shown, u16)]| {
        assert!(rig.stack.run(rig.engine, &rig.lay, four, WHITE, laid).is_none());
        last_error()
    };
    let whole = |picture| (picture, u16::MAX);

    assert_eq!(refused(&[whole(&wide)]), "a 5x4 picture is not a 4x4 frame's");
    assert_eq!(refused(&[whole(&own), whole(&own), whole(&tall)]), "a 4x3 picture is not a 4x4 frame's");
    let past = [whole(&own), whole(&own), whole(&own), whole(&wide)];
    assert_eq!(refused(&past), "a 5x4 picture is not a 4x4 frame's");
    assert!(rig.stack.run(rig.engine, &rig.lay, Picture { width: 0, height: 4 }, WHITE, &[]).is_none());
    assert_eq!(last_error(), "a picture is not empty, not 0x4");
}

// Warmed on another thread, a stack compiles nothing on the one it is made
// on (lay_tests has why).
#[test]
fn a_stack_warmed_on_another_thread_compiles_nothing_where_it_is_made() {
    let (rig, stack) = (rig(), Stack::new());
    std::thread::scope(|scope| {
        scope.spawn(|| stack.warm(rig.engine));
    });
    let picture = uploaded(2, 1, |_, _| RED);
    let before = gpu_engine_kernels_built_here();

    let made = stack
        .run(rig.engine, &rig.lay, Picture { width: 2, height: 1 }, WHITE, &[(&picture, u16::MAX)])
        .expect("a stack");

    assert_eq!(gpu_engine_kernels_built_here(), before);
    assert_eq!(words(&made), vec![RED; 2]);
}
