//! Linux (and anything else): no OS encoder story yet — the ffmpeg path
//! remains, chosen by the caller because `supported()` said so.

use super::{Job, Step, set_error};

pub const SUPPORTED: bool = false;

pub fn probe(_container: i32, _codec: i32) -> bool {
    false
}

pub fn open(_job: &Job) -> bool {
    set_error("video export: no OS encoder on this platform");
    false
}

/// # Safety
/// Nothing is read.
pub unsafe fn write_frame(_rgba: *const u8) -> bool {
    false
}

/// None: there is no writer to take a frame.
pub fn nv12_shape() -> Option<(usize, usize)> {
    None
}

/// # Safety
/// Nothing is read.
pub unsafe fn write_nv12(_bytes: *const u8, _stride: i64) -> bool {
    false
}

/// # Safety
/// Nothing is read.
pub unsafe fn write_audio(_interleaved: *const i16, _frames: i32) -> bool {
    false
}

pub fn takes() -> Step {
    Step::Refused
}

pub fn finish() -> Step {
    Step::Refused
}

pub fn abort() {}
