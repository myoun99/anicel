//! Lossy WebP — libwebp's own encoder (build.rs), asked through its
//! simple API: straight RGB or RGBA in, a WebP file out, the colour lossy
//! at the quality asked and the alpha, where the picture has any, kept
//! whole (`WebPEncodeRGBA` writes it as a lossless `ALPH` chunk, and none
//! where every pixel is opaque).

use std::ffi::{c_int, c_void};
use std::ptr::null_mut;

unsafe extern "C" {
    fn WebPEncodeRGB(
        rgb: *const u8,
        width: c_int,
        height: c_int,
        stride: c_int,
        quality_factor: f32,
        output: *mut *mut u8,
    ) -> usize;
    fn WebPEncodeRGBA(
        rgba: *const u8,
        width: c_int,
        height: c_int,
        stride: c_int,
        quality_factor: f32,
        output: *mut *mut u8,
    ) -> usize;
    fn WebPFree(ptr: *mut c_void);
}

/// The largest side libwebp encodes (`WEBP_MAX_DIMENSION`).
pub const MAX_SIDE: usize = 16383;

/// `pixels` — `width` × `height` straight RGB (`channels` 3) or RGBA (4),
/// top row first — as a lossy WebP at `quality`, clamped to 1..=100; None
/// for what libwebp refuses (an empty picture, a side past [`MAX_SIDE`])
/// or an encode that fails.
pub fn encode(pixels: &[u8], width: usize, height: usize, channels: usize, quality: i32) -> Option<Vec<u8>> {
    let encoder = match channels {
        3 => WebPEncodeRGB,
        4 => WebPEncodeRGBA,
        _ => return None,
    };
    if width == 0 || height == 0 || width > MAX_SIDE || height > MAX_SIDE || pixels.len() < width * height * channels
    {
        return None;
    }
    let mut output: *mut u8 = null_mut();
    // SAFETY: `pixels` holds `height` rows of `width * channels` bytes;
    // libwebp writes its buffer's address to `output` and returns its
    // length.
    let size = unsafe {
        encoder(
            pixels.as_ptr(),
            width as c_int,
            height as c_int,
            (width * channels) as c_int,
            quality.clamp(1, 100) as f32,
            &mut output,
        )
    };
    if output.is_null() {
        return None;
    }
    // SAFETY: libwebp handed `size` bytes at `output`, given back below.
    let bytes = (size > 0).then(|| unsafe { std::slice::from_raw_parts(output, size) }.to_vec());
    // SAFETY: what libwebp handed out, given back once.
    unsafe { WebPFree(output.cast()) };
    bytes
}
