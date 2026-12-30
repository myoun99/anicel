//! The platform's own software decoder of a MIME type — the one a
//! MediaCodec reader opens by name when the decoder the device lists first
//! will not take a stream (`ndk::started_decoder`).
//!
//! Compiled on every host, so the table's test runs where the crate's
//! tests run; only Android opens what it names.

use std::ffi::CStr;

/// The AOSP software decoder of `mime`, or None where AOSP has none.
///
/// 🔎The names are `media_codecs_sw.xml`'s (frameworks/av
/// media/libstagefright/data), read 2026-12-18 at android10-release —
/// older than the app's least (android/app/build.gradle.kts) — and at main:
/// every name here is in both. Codec2's software decoders ship with every Android 10 and
/// later, as part of the platform rather than of a vendor's list, which is
/// what lets them be named rather than asked for by type.
pub fn software_decoder_of(mime: &str) -> Option<&'static CStr> {
    Some(match mime {
        "video/avc" => c"c2.android.avc.decoder",
        "video/hevc" => c"c2.android.hevc.decoder",
        "video/x-vnd.on2.vp8" => c"c2.android.vp8.decoder",
        "video/x-vnd.on2.vp9" => c"c2.android.vp9.decoder",
        "video/av01" => c"c2.android.av1.decoder",
        "video/mp4v-es" => c"c2.android.mpeg4.decoder",
        "video/3gpp" => c"c2.android.h263.decoder",
        "video/mpeg2" => c"c2.android.mpeg2.decoder",
        "audio/mp4a-latm" => c"c2.android.aac.decoder",
        "audio/mpeg" => c"c2.android.mp3.decoder",
        "audio/vorbis" => c"c2.android.vorbis.decoder",
        "audio/opus" => c"c2.android.opus.decoder",
        "audio/flac" => c"c2.android.flac.decoder",
        "audio/raw" => c"c2.android.raw.decoder",
        "audio/3gpp" => c"c2.android.amrnb.decoder",
        "audio/amr-wb" => c"c2.android.amrwb.decoder",
        "audio/g711-alaw" => c"c2.android.g711.alaw.decoder",
        "audio/g711-mlaw" => c"c2.android.g711.mlaw.decoder",
        "audio/gsm" => c"c2.android.gsm.decoder",
        _ => return None,
    })
}

#[cfg(test)]
mod tests {
    use super::software_decoder_of;

    fn named(mime: &str) -> Option<&str> {
        software_decoder_of(mime).map(|name| name.to_str().unwrap())
    }

    // The H.264 the Galaxy Tab S9's hardware decoder refuses under 96×96
    // (card an-android-movie-the-hardware-decoder-refuses-opens-on-the-
    // software-one) — the one this table was made for.
    #[test]
    fn h264_falls_back_on_the_platforms_avc_decoder() {
        assert_eq!(named("video/avc"), Some("c2.android.avc.decoder"));
    }

    #[test]
    fn each_movie_and_sound_type_names_its_own_decoder() {
        for (mime, name) in [
            ("video/hevc", "c2.android.hevc.decoder"),
            ("video/x-vnd.on2.vp8", "c2.android.vp8.decoder"),
            ("video/x-vnd.on2.vp9", "c2.android.vp9.decoder"),
            ("video/av01", "c2.android.av1.decoder"),
            ("video/mp4v-es", "c2.android.mpeg4.decoder"),
            ("video/3gpp", "c2.android.h263.decoder"),
            ("video/mpeg2", "c2.android.mpeg2.decoder"),
            ("audio/mp4a-latm", "c2.android.aac.decoder"),
            ("audio/mpeg", "c2.android.mp3.decoder"),
            ("audio/vorbis", "c2.android.vorbis.decoder"),
            ("audio/opus", "c2.android.opus.decoder"),
            ("audio/flac", "c2.android.flac.decoder"),
            ("audio/raw", "c2.android.raw.decoder"),
            ("audio/3gpp", "c2.android.amrnb.decoder"),
            ("audio/amr-wb", "c2.android.amrwb.decoder"),
            ("audio/g711-alaw", "c2.android.g711.alaw.decoder"),
            ("audio/g711-mlaw", "c2.android.g711.mlaw.decoder"),
            ("audio/gsm", "c2.android.gsm.decoder"),
        ] {
            assert_eq!(named(mime), Some(name), "{mime}");
        }
    }

    // ProRes has no software decoder in AOSP: a refused one stays refused.
    #[test]
    fn a_type_aosp_decodes_nowhere_names_none() {
        assert_eq!(named("video/prores"), None);
        assert_eq!(named(""), None);
    }
}
