//! The NDK's media objects, each let go of once on every way out: an
//! extractor, a format, a codec — through `ndk-sys` (`served_span.rs` says
//! why never a table by hand). One holding for the decoders that read
//! through MediaCodec (저장 2026-11-07): the sound's held these three in a
//! file of its own, and the movie's would have been a second. And one
//! opening of the decoder they read with ([started_decoder]).

use std::ffi::{CStr, c_char};

use ndk_sys::{
    AMediaCodec, AMediaCodec_configure, AMediaCodec_createCodecByName, AMediaCodec_createDecoderByType,
    AMediaCodec_delete, AMediaCodec_start, AMediaCodec_stop, AMediaExtractor, AMediaExtractor_delete, AMediaFormat,
    AMediaFormat_delete, media_status_t,
};

use crate::software_decoder::software_decoder_of;

/// A started decoder for the track `format` describes, whose MIME is
/// `mime`: the one the device lists first for it, and where that one will
/// not configure or start, the platform's own software decoder
/// ([software_decoder_of]); None where neither starts.
///
/// 🚨The first is most often a HARDWARE decoder, and it refuses what lies
/// outside its own list: the Galaxy Tab S9's c2.qti.avc.decoder will not
/// go under 96×96, so a 64×48 H.264 was 「no decoder on this device」
/// though the device's c2.android.avc.decoder (min 2×2) reads it
/// (검증/메인PC 12-17, card an-android-movie-the-hardware-decoder-refuses-
/// opens-on-the-software-one). The NDK has no list of a type's decoders
/// (MediaCodecList is Java's), so the second is named. One opening for
/// the sound's reader and the movie's, as the codec is one holding.
///
/// # Safety
/// `format` is a live format and `mime` a C string; both outlive the call.
pub unsafe fn started_decoder(format: *mut AMediaFormat, mime: *const c_char) -> Option<Codec> {
    // SAFETY: as the caller promised.
    unsafe {
        if let Some(codec) = started(AMediaCodec_createDecoderByType(mime), format) {
            return Some(codec);
        }
        let name = software_decoder_of(CStr::from_ptr(mime).to_str().ok()?)?;
        started(AMediaCodec_createCodecByName(name.as_ptr()), format)
    }
}

/// `codec` configured for `format` and started, or None — the codec let go
/// of as it drops ([Codec]) on every way out.
///
/// # Safety
/// `codec` is null or a codec handed over to this; `format` is live.
unsafe fn started(codec: *mut AMediaCodec, format: *mut AMediaFormat) -> Option<Codec> {
    let mut codec = Codec { codec, started: false };
    if codec.codec.is_null() {
        return None;
    }
    // SAFETY: a live codec and format.
    unsafe {
        ok(AMediaCodec_configure(codec.codec, format, std::ptr::null_mut(), std::ptr::null_mut(), 0))?;
        ok(AMediaCodec_start(codec.codec))?;
    }
    codec.started = true;
    Some(codec)
}

/// `Some` where the NDK said OK — for `?` on every way out.
pub fn ok(status: media_status_t) -> Option<()> {
    (status == media_status_t::AMEDIA_OK).then_some(())
}

/// An extractor, deleted as it drops. Null is held as null: a caller asks
/// `.0.is_null()` straight after `AMediaExtractor_new`.
pub struct Extractor(pub *mut AMediaExtractor);

impl Drop for Extractor {
    fn drop(&mut self) {
        if !self.0.is_null() {
            // SAFETY: the extractor handed to this, deleted once.
            unsafe { AMediaExtractor_delete(self.0) };
        }
    }
}

/// A format handed over by the NDK, or null, deleted as it drops.
pub struct Format(pub *mut AMediaFormat);

impl Drop for Format {
    fn drop(&mut self) {
        if !self.0.is_null() {
            // SAFETY: a format handed over to this, deleted once.
            unsafe { AMediaFormat_delete(self.0) };
        }
    }
}

/// A codec, stopped if it started and deleted as it drops.
pub struct Codec {
    pub codec: *mut AMediaCodec,
    pub started: bool,
}

impl Drop for Codec {
    fn drop(&mut self) {
        if self.codec.is_null() {
            return;
        }
        // SAFETY: the codec handed to this, stopped if it started, deleted
        // once.
        unsafe {
            if self.started {
                AMediaCodec_stop(self.codec);
            }
            AMediaCodec_delete(self.codec);
        }
    }
}
