use super::{filter_id, predict, restore};

/// `length` bytes by xorshift from `seed`.
fn noise(length: usize, seed: u64) -> Vec<u8> {
    let mut state = seed;
    (0..length)
        .map(|_| {
            state ^= state << 13;
            state ^= state >> 7;
            state ^= state << 17;
            state as u8
        })
        .collect()
}

/// `frames` frames of `channels` channels, each a slow wave of its own —
/// PCM as a sound makes it, little-endian.
fn wave(frames: usize, channels: usize) -> Vec<u8> {
    let mut bytes = Vec::with_capacity(2 * frames * channels);
    for frame in 0..frames {
        for channel in 0..channels {
            let at = frame as f64 / (40.0 + 7.0 * channel as f64);
            let sample = (at.sin() * 12000.0 + (at * 3.1).sin() * 3000.0) as i16;
            bytes.extend_from_slice(&sample.to_le_bytes());
        }
    }
    bytes
}

fn round_trip(original: &[u8], channels: usize) -> Vec<u8> {
    let mut block = original.to_vec();
    predict(&mut block, channels);
    let mut scratch = vec![0u8; block.len()];
    assert!(restore(&mut block, &mut scratch, filter_id(channels).expect("a filter")));
    block
}

#[test]
fn any_bytes_come_back_as_they_went_in_for_every_channel_count() {
    for channels in 1..=15 {
        for length in [0, 1, 2, 3, 4, 5, 7, 63, 64, 65, 4097, 524_288] {
            let original = noise(length, 0x9E37_79B9_7F4A_7C15 ^ (channels * 1000 + length) as u64);
            assert_eq!(round_trip(&original, channels), original, "{channels} channels, {length} bytes");
        }
    }
}

#[test]
fn a_wave_comes_back_as_it_went_in() {
    for channels in [1, 2, 6] {
        let original = wave(30_000, channels);
        assert_eq!(round_trip(&original, channels), original, "{channels} channels");
    }
}

#[test]
fn the_layout_is_the_one_written_down() {
    // Mono 1, 2, 3, 4: residuals 1, −1, 0, 0 — zigzag 2, 1, 0, 0 — low
    // bytes, then high bytes.
    let mut mono: Vec<u8> = [1i16, 2, 3, 4].iter().flat_map(|s| s.to_le_bytes()).collect();
    predict(&mut mono, 1);
    assert_eq!(mono, [2, 1, 0, 0, 0, 0, 0, 0]);
    // Stereo (10, 4), (12, 5): (L − R, R) is (6, 4), (7, 5); residuals 6,
    // 4, 7 − 3·6, 5 − 3·4 — zigzag 12, 8, 21, 13.
    let mut stereo: Vec<u8> = [10i16, 4, 12, 5].iter().flat_map(|s| s.to_le_bytes()).collect();
    predict(&mut stereo, 2);
    assert_eq!(stereo, [12, 8, 21, 13, 0, 0, 0, 0]);
}

#[test]
fn an_odd_last_byte_stays_where_it_was() {
    let mut block: Vec<u8> = [100i16, -100, 7].iter().flat_map(|s| s.to_le_bytes()).collect();
    block.push(0xAB);
    predict(&mut block, 1);
    assert_eq!(block.last(), Some(&0xAB));
}

#[test]
fn a_wave_predicted_compresses_smaller_than_as_it_is() {
    let original = wave(131_072, 2);
    let mut predicted = original.clone();
    predict(&mut predicted, 2);
    let pressed = |bytes: &[u8]| {
        let mut out = vec![0u8; crate::compress_bound(bytes.len())];
        crate::compress(&mut out, bytes).expect("compressed")
    };
    let (as_is, after) = (pressed(&original), pressed(&predicted));
    assert!(after * 10 < as_is * 7, "predicted {after} bytes against {as_is} as it is");
}

#[test]
fn a_filter_id_names_its_channels_and_none_is_zero() {
    assert_eq!(filter_id(1), Some(0x11));
    assert_eq!(filter_id(2), Some(0x12));
    assert_eq!(filter_id(15), Some(0x1F));
    assert_eq!(filter_id(0), None);
    assert_eq!(filter_id(16), None);
}

#[test]
fn a_filter_this_build_does_not_know_is_refused() {
    let mut block = vec![1u8; 8];
    let mut scratch = vec![0u8; 8];
    for unknown in [0x00, 0x10, 0x21, 0xF2] {
        assert!(!restore(&mut block, &mut scratch, unknown), "{unknown:#x}");
    }
    assert!(!restore(&mut block, &mut [0u8; 4], 0x11), "a scratch too small");
}

#[test]
fn the_export_predicts_in_place_or_touches_nothing() {
    let original = wave(1000, 2);
    let mut expected = original.clone();
    predict(&mut expected, 2);
    let mut block = original.clone();
    // SAFETY: `block` holds the bytes named.
    assert_eq!(unsafe { crate::qa_pcm16_predict(block.as_mut_ptr(), block.len() as i64, 2) }, 1);
    assert_eq!(block, expected);
    for channels in [-1, 0, 16] {
        let mut block = original.clone();
        // SAFETY: as above.
        let answer = unsafe { crate::qa_pcm16_predict(block.as_mut_ptr(), block.len() as i64, channels) };
        assert_eq!((answer, &block), (0, &original), "{channels} channels");
    }
    // SAFETY: a null pointer is refused before it is read.
    assert_eq!(unsafe { crate::qa_pcm16_predict(std::ptr::null_mut(), 8, 2) }, 0);
    assert_eq!(crate::qa_pcm16_filter_id(2), 0x12);
    assert_eq!(crate::qa_pcm16_filter_id(-1), 0);
}
