//! The lossy WebP encoder asked through its export, the file read back by
//! its RIFF chunks and the VP8 frame header (RFC 9649) — no decoder here:
//! the app's own reads the pictures back (the Dart test
//! a_lossy_webp_reads_back_as_its_picture_test.dart). Its bytes are not
//! pinned: libwebp picks its SIMD as it runs, and the bytes follow.

use std::ptr::null_mut;

use super::{qa_image_encode_free, qa_image_encode_webp, webp::MAX_SIDE};

/// What the encoder answers for the picture, its bytes copied out and the
/// buffer given back; None when it refuses.
fn ask(pixels: *const u8, width: i32, height: i32, channels: i32, quality: i32) -> Option<Vec<u8>> {
    let mut data = null_mut();
    let mut size = -1;
    // SAFETY: `pixels` is null or holds the picture; the outs are locals.
    let ok = unsafe { qa_image_encode_webp(pixels, width, height, channels, quality, &mut data, &mut size) };
    if ok == 0 {
        assert!(data.is_null(), "a refusal hands nothing out");
        return None;
    }
    // SAFETY: what the encoder handed out, given back once.
    let bytes = unsafe { std::slice::from_raw_parts(data, size as usize) }.to_vec();
    unsafe { qa_image_encode_free(data) };
    Some(bytes)
}

fn webp(pixels: &[u8], width: usize, height: usize, channels: usize, quality: i32) -> Vec<u8> {
    ask(pixels.as_ptr(), width as i32, height as i32, channels as i32, quality).expect("it encodes")
}

/// The file's chunks after its RIFF head, each its four letters and data.
fn chunks(file: &[u8]) -> Vec<(String, &[u8])> {
    assert_eq!(&file[0..4], b"RIFF");
    assert_eq!(u32::from_le_bytes(file[4..8].try_into().unwrap()) as usize, file.len() - 8);
    assert_eq!(&file[8..12], b"WEBP");
    let mut at = 12;
    let mut found = Vec::new();
    while at < file.len() {
        let size = u32::from_le_bytes(file[at + 4..at + 8].try_into().unwrap()) as usize;
        found.push((String::from_utf8_lossy(&file[at..at + 4]).into_owned(), &file[at + 8..at + 8 + size]));
        at += 8 + size + size % 2;
    }
    found
}

fn names(file: &[u8]) -> Vec<String> {
    chunks(file).into_iter().map(|(name, _)| name).collect()
}

/// The width and height a lossy frame's header says (RFC 9649 §2.5: a
/// key frame's tag, its start code, two 14-bit sides).
fn sides(file: &[u8]) -> (usize, usize) {
    let (_, frame) = chunks(file).into_iter().find(|(name, _)| name == "VP8 ").expect("a lossy frame");
    assert_eq!(frame[0] & 1, 0, "a key frame");
    assert_eq!(&frame[3..6], [0x9d, 0x01, 0x2a], "its start code");
    let side = |at: usize| (u16::from_le_bytes([frame[at], frame[at + 1]]) & 0x3fff) as usize;
    (side(6), side(8))
}

fn mix(mut h: u32) -> u32 {
    h ^= h >> 16;
    h = h.wrapping_mul(0x7feb_352d);
    h ^= h >> 15;
    h = h.wrapping_mul(0x846c_a68b);
    h ^ (h >> 16)
}

/// A smooth picture with grain, `channels` per pixel (alpha opaque).
fn picture(width: usize, height: usize, channels: usize) -> Vec<u8> {
    let mut pixels = Vec::with_capacity(width * height * channels);
    for y in 0..height {
        for x in 0..width {
            let grain = (mix((y * width + x) as u32) % 24) as usize;
            pixels.push(((x * 255) / width + grain).min(255) as u8);
            pixels.push(((y * 255) / height) as u8);
            pixels.push((((x + y) * 127) / (width + height) + grain).min(255) as u8);
            if channels == 4 {
                pixels.push(255);
            }
        }
    }
    pixels
}

#[test]
fn an_rgb_picture_is_one_lossy_frame_of_its_size() {
    let file = webp(&picture(37, 21, 3), 37, 21, 3, 75);
    assert_eq!(names(&file), ["VP8 "]);
    assert_eq!(sides(&file), (37, 21));
}

#[test]
fn an_opaque_rgba_picture_keeps_no_alpha() {
    let file = webp(&picture(16, 16, 4), 16, 16, 4, 75);
    assert_eq!(names(&file), ["VP8 "]);
}

#[test]
fn a_picture_with_alpha_keeps_it_beside_the_lossy_frame() {
    let mut pixels = picture(20, 12, 4);
    for alpha in pixels.iter_mut().skip(3).step_by(4).take(20 * 6) {
        *alpha = 0;
    }
    let file = webp(&pixels, 20, 12, 4, 75);
    assert_eq!(names(&file), ["VP8X", "ALPH", "VP8 "]);
    let (_, head) = &chunks(&file)[0];
    assert_ne!(head[0] & 0x10, 0, "VP8X says the file has alpha");
    assert_eq!(sides(&file), (20, 12));
}

#[test]
fn a_higher_quality_keeps_more() {
    let pixels = picture(96, 64, 3);
    let low = webp(&pixels, 96, 64, 3, 10).len();
    let high = webp(&pixels, 96, 64, 3, 95).len();
    assert!(high > low * 2, "quality 95 = {high} bytes, 10 = {low}");
}

#[test]
fn a_quality_past_its_ends_clamps() {
    let pixels = picture(24, 24, 3);
    assert_eq!(webp(&pixels, 24, 24, 3, 0), webp(&pixels, 24, 24, 3, 1));
    assert_eq!(webp(&pixels, 24, 24, 3, -40), webp(&pixels, 24, 24, 3, 1));
    assert_eq!(webp(&pixels, 24, 24, 3, 101), webp(&pixels, 24, 24, 3, 100));
}

#[test]
fn what_libwebp_cannot_write_is_refused() {
    let pixels = picture(4, 4, 4);
    for (at, width, height, channels) in [
        (std::ptr::null(), 4, 4, 4),
        (pixels.as_ptr(), 0, 4, 4),
        (pixels.as_ptr(), 4, 0, 4),
        (pixels.as_ptr(), -1, 4, 4),
        (pixels.as_ptr(), 4, 4, 2),
        (pixels.as_ptr(), 2, 2, 5),
    ] {
        assert_eq!(ask(at, width, height, channels, 75), None);
    }
    let wide = vec![0u8; (MAX_SIDE + 1) * 3];
    assert_eq!(ask(wide.as_ptr(), (MAX_SIDE + 1) as i32, 1, 3, 75), None);
    let widest = vec![0u8; MAX_SIDE * 3];
    assert!(ask(widest.as_ptr(), MAX_SIDE as i32, 1, 3, 75).is_some());
}
