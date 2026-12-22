//! 🚨★**HOW LONG AN ANDROID ENCODER'S OWN FRONT IS — MEASURED, FOR IT IS
//! SAID NOWHERE** (card an-android-movie-export-plays-its-sound-43-ms-late,
//! 2026-12-20).
//!
//! An AAC encoder puts samples of its own before the sound it is handed.
//! Android's names them to no one — its platform encoder reports no delay
//! and stamps its first unit with the first input's time (AOSP
//! `C2SoftAacEnc.cpp`) — and AMediaMuxer writes the units as they come, so
//! an exported movie played its sound that much late: 2,048 samples, 43 ms,
//! on the emulator's encoder. Another device's may be another length, so a
//! known sound goes through the device's own encoder and decoder, and how
//! far it moved is the answer. The movie then says it, as Windows' does
//! (`edit_list`).

use ndk_sys::{
    AMEDIACODEC_BUFFER_FLAG_CODEC_CONFIG, AMEDIACODEC_BUFFER_FLAG_END_OF_STREAM,
    AMEDIACODEC_INFO_OUTPUT_FORMAT_CHANGED, AMediaCodec_dequeueInputBuffer, AMediaCodec_dequeueOutputBuffer,
    AMediaCodec_getInputBuffer, AMediaCodec_getOutputBuffer, AMediaCodec_getOutputFormat,
    AMediaCodec_queueInputBuffer, AMediaCodec_releaseOutputBuffer, AMediaCodecBufferInfo,
};

use std::sync::Mutex;

use media::ndk::{Codec, Format, ok, started_decoder};

use super::lead_heard::{FRAMES, heard_late, sweep};
use super::lock;

/// A unit of AAC, in samples: what the encoder is handed at a time.
const UNIT: usize = 1024;
/// How long one ask of a codec may stand, and how many rounds in a row may
/// bring nothing: ten seconds at the least, as long as the writer itself is
/// waited for (`lib/src/native/encoder_patience.dart`) — a device just woken
/// was silent past four (🔬2026-12-20), and the movie went out untold. The
/// caller is the worker the writer is opened on.
const WAIT_US: i64 = 10_000;
const IDLE: u32 = 1000;

/// The shape measured last, and its answer — one device has one. What did not
/// come back is asked again.
static LAST: Mutex<Option<((i32, i32), i64)>> = Mutex::new(None);

/// The samples the device's AAC encoder puts before `channels` of sound at
/// `rate`, `encoder` opening it as the writer does. None where the sound
/// did not come back to be found.
pub(super) fn of(rate: i32, channels: i32, encoder: impl FnOnce() -> Option<Codec>) -> Option<i64> {
    let mut last = lock(&LAST);
    if let Some((shape, lead)) = *last
        && shape == (rate, channels)
    {
        return Some(lead);
    }
    let lead = measured(channels as usize, encoder)?;
    *last = Some(((rate, channels), lead));
    Some(lead)
}

fn measured(channels: usize, encoder: impl FnOnce() -> Option<Codec>) -> Option<i64> {
    let sound: Vec<u8> = sweep().iter().flat_map(|sample| sample.to_ne_bytes().repeat(channels)).collect();
    let pieces: Vec<&[u8]> = sound.chunks(UNIT * channels * 2).collect();
    let (units, format) = through(&encoder()?, &pieces)?;
    let format = format?;
    // SAFETY: the encoder's own format, live; a C string.
    let decoder = unsafe { started_decoder(format.0, c"audio/mp4a-latm".as_ptr()) }?;
    let units: Vec<&[u8]> = units.iter().map(Vec::as_slice).collect();
    let (heard, _) = through(&decoder, &units)?;
    let heard: Vec<f32> = heard
        .concat()
        .chunks_exact(channels * 2)
        .map(|frame| f32::from(i16::from_ne_bytes([frame[0], frame[1]])))
        .collect();
    heard_late(&heard)
}

/// What comes out of `codec` for `pieces`, one a buffer, to the end, and
/// the format it said on the way.
fn through(codec: &Codec, pieces: &[&[u8]]) -> Option<(Vec<Vec<u8>>, Option<Format>)> {
    let (mut out, mut format) = (Vec::new(), None);
    let (mut next, mut idle) = (0, 0);
    while idle < IDLE {
        idle += 1;
        // SAFETY: our codec; each buffer is one it just handed out, filled
        // within what it holds and given back once; `info` is a local.
        unsafe {
            if next <= pieces.len()
                && let Ok(input) = usize::try_from(AMediaCodec_dequeueInputBuffer(codec.codec, WAIT_US))
            {
                let piece = pieces.get(next).copied().unwrap_or_default();
                let mut room = 0;
                let target = AMediaCodec_getInputBuffer(codec.codec, input, &mut room);
                if target.is_null() || room < piece.len() {
                    return None;
                }
                target.copy_from_nonoverlapping(piece.as_ptr(), piece.len());
                let flags = if next == pieces.len() { AMEDIACODEC_BUFFER_FLAG_END_OF_STREAM as u32 } else { 0 };
                let time = (next * UNIT * 1_000_000 / FRAMES) as u64;
                ok(AMediaCodec_queueInputBuffer(codec.codec, input, 0, piece.len(), time, flags))?;
                next += 1;
                idle = 0;
            }
            let mut info = AMediaCodecBufferInfo { offset: 0, size: 0, presentationTimeUs: 0, flags: 0 };
            let index = AMediaCodec_dequeueOutputBuffer(codec.codec, &mut info, WAIT_US);
            if index == AMEDIACODEC_INFO_OUTPUT_FORMAT_CHANGED as isize {
                format = Some(Format(AMediaCodec_getOutputFormat(codec.codec)));
                continue;
            }
            let Ok(output) = usize::try_from(index) else {
                continue;
            };
            idle = 0;
            let flagged = |flag: i32| info.flags & flag as u32 != 0;
            let mut room = 0;
            let bytes = AMediaCodec_getOutputBuffer(codec.codec, output, &mut room);
            if !bytes.is_null() && info.size > 0 && !flagged(AMEDIACODEC_BUFFER_FLAG_CODEC_CONFIG as i32) {
                out.push(std::slice::from_raw_parts(bytes.add(info.offset as usize), info.size as usize).to_vec());
            }
            AMediaCodec_releaseOutputBuffer(codec.codec, output, false);
            if flagged(AMEDIACODEC_BUFFER_FLAG_END_OF_STREAM as i32) {
                return Some((out, format));
            }
        }
    }
    None
}
