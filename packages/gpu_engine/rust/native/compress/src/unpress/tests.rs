//! [`Unpress`] held to [`crate::decompress`]: what it answers a stretch at
//! a time is what that answers whole, and what that refuses it refuses.

use super::Unpress;
use crate::Corrupt;
use crate::frame::BLOCK_SIZE_MAX;
use crate::tests::{Noise, kept_frame, kinds};

fn pressed(data: &[u8]) -> Vec<u8> {
    kept_frame(data, 9).expect("the compressor's own")
}

/// What `frame` holds, `step`'s many bytes at a time had one after another,
/// in a buffer of `room` bytes more than that asks; and whether the frame is
/// whole.
fn read(frame: &[u8], room: usize, mut step: impl FnMut() -> usize) -> Result<(Vec<u8>, bool), Corrupt> {
    let mut unpress = Unpress::new(frame).ok_or(Corrupt)?;
    let (mut data, mut out) = (Vec::new(), Vec::new());
    let (mut read, mut have) = (0, 0);
    loop {
        let count = step().min(have - read + unpress.left());
        if count == 0 {
            return Ok((data, unpress.whole()));
        }
        if have - read < count {
            let wide = unpress.room_for(count) + room;
            if out.len() < wide {
                out.resize(wide, 0);
            }
            // Nothing a block may read is past what it was left.
            out[have..].fill(0xEE);
            unpress.fill(&mut out, &mut read, &mut have)?;
            assert!(have - read >= count, "{count} asked for, {} had", have - read);
        }
        data.extend_from_slice(&out[read..read + count]);
        read += count;
    }
}

/// An input many windows long: a cel, letters, the cel again at a window's
/// edge, and past it.
fn long() -> Vec<u8> {
    let cel = kinds(1 << 20, 11).into_iter().find(|(kind, _)| *kind == "cel").expect("a cel").1;
    let mut noise = Noise(0x4A7F_2C1D_93E6_B805);
    let mut data = Vec::new();
    for round in 0..3 {
        data.extend_from_slice(&cel);
        data.extend((0..(3 << 20) + 32 * round - 32).map(|_| b'!' + (noise.next() >> 58) as u8));
    }
    data.extend_from_slice(&cel[..700_001]);
    data
}

// ⛔Mutation: a block told it may reach further back than is kept, or given
// less room than it decodes whole with.
#[test]
fn a_frame_read_in_stretches_is_the_frame_whole() {
    let mut noise = Noise(0x1F83_D9AB_FB41_BD6B);
    for size in [1, 3, 4096, BLOCK_SIZE_MAX, BLOCK_SIZE_MAX + 1, 900_001] {
        for (kind, data) in kinds(size, 7) {
            let read = read(&pressed(&data), 0, || size);
            assert!(read == Ok((data, true)), "{size} of {kind}");
        }
    }
    let data = long();
    let frame = pressed(&data);
    assert!(read(&frame, 0, || 1) == Ok((data.clone(), true)), "no more room than it asks");
    assert!(read(&frame, 0, || 65_536) == Ok((data.clone(), true)), "a tile at a time");
    assert!(read(&frame, 1 << 20, || noise.below(1 << 20) + 1) == Ok((data, true)), "any number at a time");
}

// 🚨What `Unpress` is for: a buffer of a window and a block's room is
// enough, however much the frame holds.
#[test]
fn a_frame_is_read_holding_its_window_and_not_all_of_it() {
    let frame = pressed(&vec![7; 40 << 20]);
    let mut unpress = Unpress::new(&frame).expect("one it reads");
    assert_eq!(unpress.room_for(100), (4 << 20) + BLOCK_SIZE_MAX + 100);
    let small = pressed(&vec![7; 5000]);
    assert_eq!(Unpress::new(&small).expect("one it reads").room_for(100), 5000, "no more than it holds");
    // What a block may reach not kept, more kept than there is room for, and
    // more read than there is: refused.
    let mut out = vec![0; unpress.room_for(0)];
    let (mut read, mut have) = (0, 0);
    unpress.fill(&mut out, &mut read, &mut have).expect("it decodes");
    assert!(read == 0 && have > 4 << 20 && !unpress.whole());
    for (read, have) in [(0, (4 << 20) - 1), (0, out.len() + 1), (have + 1, have)] {
        assert_eq!(unpress.fill(&mut out, &mut { read }, &mut { have }), Err(Corrupt), "{read} of {have}");
    }
}

// Each byte of a frame's changed in turn, and the frame cut short: read, it
// is what the whole decoder answers, and refused where that refuses it.
#[test]
fn a_damaged_frame_is_read_as_it_is_decoded_whole() {
    let mut noise = Noise(0x9B05_688C_2B3E_6C1F);
    let mut read_so = 0;
    for (kind, data) in kinds(3000, 5) {
        let frame = pressed(&data);
        let mut cases: Vec<Vec<u8>> = (0..frame.len().min(500))
            .map(|at| {
                let mut damaged = frame.clone();
                damaged[at] ^= 1 << noise.below(8);
                damaged
            })
            .collect();
        cases.extend((0..frame.len()).step_by(7).map(|end| frame[..end].to_vec()));
        cases.push([&frame[..], b"more"].concat());
        for (at, case) in cases.iter().enumerate() {
            // One that says a checksum follows, or no size, is not read so.
            if Unpress::new(case).is_none() {
                continue;
            }
            read_so += 1;
            // What the app asks room for: the size it states.
            let size = crate::frame_header::content_size(case) as usize;
            let whole = (size <= 1 << 24).then(|| vec![0; size]).and_then(|mut out| {
                let written = crate::decompress(&mut out, case)?;
                (written == size).then_some(out)
            });
            let stretches = match read(case, 0, || 700) {
                Ok((data, true)) => Some(data),
                _ => None,
            };
            assert!(stretches == whole, "{kind}, case {at}: whole {}, so {}", whole.is_some(), stretches.is_some());
        }
    }
    assert!(read_so > 1000, "⛔premise: {read_so} cases");
}

#[test]
fn a_frame_this_does_not_read_is_none() {
    assert!(Unpress::new(&[]).is_none());
    assert!(Unpress::new(b"not a frame at all").is_none());
    // A frame of three raw bytes: its descriptor's bits say the rest.
    let header = |descriptor: u8, rest: &[u8]| {
        let mut frame = 0xFD2F_B528u32.to_le_bytes().to_vec();
        frame.push(descriptor);
        frame.extend_from_slice(rest);
        frame.extend_from_slice(&[3 << 3 | 1, 0, 0, 1, 2, 3]);
        frame
    };
    const SINGLE: u8 = 1 << 5;
    assert!(read(&header(SINGLE, &[3]), 0, || 2) == Ok((vec![1, 2, 3], true)), "⛔premise");
    // A block past what the frame says it holds is refused as it comes,
    // however much room there is.
    let mut short = header(SINGLE, &[2]);
    short[6] &= !1;
    let mut unpress = Unpress::new(&short).expect("it begins as one");
    assert_eq!(unpress.fill(&mut [0; 100], &mut 0, &mut 0), Err(Corrupt));
    assert!(Unpress::new(&header(SINGLE | 1 << 2, &[3])).is_none(), "a checksum follows");
    assert!(Unpress::new(&header(0, &[0])).is_none(), "of no stated size");
    let far = |log: u8| header(2 << 6, &[&[(log - 10) << 3][..], &(1u32 << 24).to_le_bytes()].concat());
    assert!(Unpress::new(&far(23)).is_some(), "a window it holds");
    assert!(Unpress::new(&far(24)).is_none(), "one it does not");
}
