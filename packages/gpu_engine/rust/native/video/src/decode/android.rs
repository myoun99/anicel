//! Android: the NDK's MediaExtractor and MediaCodec, through `ndk-sys`.
//! A decoder hands back YUV in whichever layout the vendor's hardware
//! likes, described by STRIDE, SLICE HEIGHT and a colour format, easy to
//! assume and wrong to. Planar I420 and semi-planar NV12 are read — laid
//! as NV12 as they are ([`colour::nv12_of`]), which the law makes a
//! document's RGBA of (`colour::Sums`; ↩️this backend made it here in
//! BT.601 alone, whatever the movie named, till 2026-11-16); anything else
//! is refused by name instead of drawn as noise.
//!
//! ⚠️Not run on a device by these tests, as the C's was not: the law and
//! the colour arithmetic are what the bench proves.

use std::ffi::{CStr, c_char};
use std::fs::File;
use std::os::fd::AsRawFd;

use media::ndk::{Codec, Extractor, Format, ok, started_decoder};
use media::served_span::ServedSpan;
use media::span::Span;
use ndk_sys::{
    AMEDIACODEC_BUFFER_FLAG_END_OF_STREAM, AMEDIAFORMAT_KEY_COLOR_FORMAT, AMediaCodec,
    AMEDIAFORMAT_KEY_DURATION, AMEDIAFORMAT_KEY_FRAME_RATE, AMEDIAFORMAT_KEY_HEIGHT, AMEDIAFORMAT_KEY_MIME,
    AMEDIAFORMAT_KEY_ROTATION, AMEDIAFORMAT_KEY_SLICE_HEIGHT, AMEDIAFORMAT_KEY_STRIDE, AMEDIAFORMAT_KEY_WIDTH,
    AMediaCodec_dequeueInputBuffer, AMediaCodec_dequeueOutputBuffer, AMediaCodec_flush, AMediaCodec_getInputBuffer,
    AMediaCodec_getOutputBuffer, AMediaCodec_getOutputFormat, AMediaCodec_queueInputBuffer,
    AMediaCodec_releaseOutputBuffer,
    AMediaCodecBufferInfo, AMediaExtractor_advance, AMediaExtractor_getSampleTime,
    AMediaExtractor_getSampleTrackIndex, AMediaExtractor_getTrackCount,
    AMediaExtractor_getTrackFormat, AMediaExtractor_new, AMediaExtractor_readSampleData, AMediaExtractor_seekTo,
    AMediaExtractor_selectTrack, AMediaExtractor_setDataSourceCustom, AMediaExtractor_setDataSourceFd,
    AMediaFormat_getFloat, AMediaFormat_getInt32, AMediaFormat_getInt64, AMediaFormat_getString, SeekMode,
};

use super::walk::{Step, Walk};
use super::{
    Opened, Pixels, Rate, TAIL_READS, Tail, Why, frame_ticks, no_decoder_for, runs_for, ticks_at,
};
use crate::colour::{self, Decoded, media_format};
use crate::movie_box::Timing;

pub const SUPPORTED: bool = true;

/// MediaCodec's ticks: µs.
const TICKS: i64 = 1_000_000;
/// How many rounds a read walks toward its frame, each dequeue waiting this
/// long in µs — the C's.
const WALK: usize = 900;
const WAIT_US: i64 = 2000;

// MediaCodecInfo.CodecCapabilities — no NDK header carries these.
const PLANAR: i32 = 19;
const SEMI_PLANAR: i32 = 21;
const FLEXIBLE: i32 = 0x7F42_0888;

/// ⚠️FIELDS DROP IN ORDER, and the order is the C's close: the codec — the
/// pictures it handed over given back first —, the extractor, and only then
/// what the extractor reads through for as long as it lives, the served
/// span.
pub struct Reader {
    walk: Walk<Output>,
    /// Whether the codec was told that there is no more to feed it, and
    /// whether it said it has no more to hand over.
    fed: bool,
    drained: bool,
    codec: Codec,
    extractor: Extractor,
    _served: Option<ServedSpan>,
    stored: (usize, usize),
    /// Where the pictures start on the extractor's clock, in µs ([`shown`]).
    start: i64,
}

/// A picture the codec handed over, which is this app's until it is given
/// back — as it drops. ⛔Never kept past a flush or the codec.
struct Output {
    codec: *mut AMediaCodec,
    index: usize,
}

impl Drop for Output {
    fn drop(&mut self) {
        // SAFETY: the buffer dequeued of a live codec, handed back once.
        unsafe { AMediaCodec_releaseOutputBuffer(self.codec, self.index, false) };
    }
}

// SAFETY: the NDK's media objects belong to no thread; a movie's is opened
// on the caller's thread and then called only from its reading thread
// (`reading.rs`), one call at a time.
unsafe impl Send for Reader {}

impl Reader {
    pub fn open(path: &CStr, span: Option<(i64, i64, bool)>, _pixels: Pixels) -> Result<(Reader, Opened), Why> {
        // SAFETY: no arguments.
        let extractor = Extractor(unsafe { AMediaExtractor_new() });
        if extractor.0.is_null() {
            return Err("could not open the container".into());
        }
        // A FRAMED span is served through a source of our own; anything else
        // opens by descriptor — a plain span over its range, a whole file over
        // all of it. 🐞⛔NOT by path (`setDataSource`): it makes an HTTP
        // service through JNI, which only a thread the JVM knows can, and
        // every decode runs on a Dart worker's — every movie picked as a file
        // failed to open (build 1084, API 37; 유저 10-30, Galaxy Tab).
        let served = match span {
            Some((offset, length, true)) => {
                let served = Span::open(path, offset, length, true)
                    .and_then(ServedSpan::open)
                    .ok_or("that span does not hold a readable movie")?;
                // SAFETY: a live extractor and source; the source outlives it.
                ok(unsafe { AMediaExtractor_setDataSourceCustom(extractor.0, served.source()) })
                    .ok_or("could not open the container")?;
                Some(served)
            }
            plain => {
                let file = media::path::file(path).and_then(|path| File::open(path).ok());
                let file = file.ok_or("could not open the container")?;
                let (offset, length) = match plain {
                    Some((offset, length, _)) => (offset, length),
                    None => (0, file.metadata().map_or(0, |file| file.len() as i64)),
                };
                if length <= 0 {
                    return Err("could not open the container".into());
                }
                // SAFETY: a live extractor and descriptor. ⚠️The file closes
                // as this ends: `setDataSourceFd` dups what it needs.
                ok(unsafe { AMediaExtractor_setDataSourceFd(extractor.0, file.as_raw_fd(), offset, length) })
                    .ok_or("could not open the container")?;
                None
            }
        };
        let (index, track, mime) = video_track(&extractor).ok_or("this file has no readable video stream")?;
        let (mut width, mut height, mut rate, mut rate_f, mut duration, mut rotation) = (0, 0, 0, 0.0f32, 0i64, 0);
        // SAFETY: a live format; the keys are the NDK's own statics. ⚠️Read
        // BEFORE the format goes, and the rotation off the EXTRACTOR's track —
        // the codec's output has forgotten it.
        unsafe {
            AMediaFormat_getInt32(track.0, AMEDIAFORMAT_KEY_WIDTH, &mut width);
            AMediaFormat_getInt32(track.0, AMEDIAFORMAT_KEY_HEIGHT, &mut height);
            AMediaFormat_getInt32(track.0, AMEDIAFORMAT_KEY_FRAME_RATE, &mut rate);
            AMediaFormat_getFloat(track.0, AMEDIAFORMAT_KEY_FRAME_RATE, &mut rate_f);
            AMediaFormat_getInt64(track.0, AMEDIAFORMAT_KEY_DURATION, &mut duration);
            AMediaFormat_getInt32(track.0, AMEDIAFORMAT_KEY_ROTATION, &mut rotation);
        }
        // What the movie says its pictures are, off the same track: the
        // extractor fills them in from the container and the stream.
        // SAFETY: a live format.
        let colours = unsafe { media_format::colours_of(track.0) };
        // SAFETY: plain NDK calls on live objects; `mime` points into `track`.
        let codec = unsafe {
            let Some(codec) = started_decoder(track.0, mime) else {
                // The codec named by the extractor's MIME, as the Windows
                // reader names it by its four letters.
                return Err(no_decoder_for(&CStr::from_ptr(mime).to_string_lossy()));
            };
            AMediaExtractor_selectTrack(extractor.0, index);
            codec
        };
        let timing = Timing::of(path, span);
        // 🚨★★★**29.97 IS NOT 30, AND THE EXTRACTOR SAYS WHOLE NUMBERS**:
        // it divides how many samples a movie has by how long its header
        // says it is, and rounds (🔬2026-12-25, emulator, API 37: twenty-four
        // pictures under a header one frame too long were 23 a second, and
        // from the middle on each frame was the picture after it). So it is
        // the extractor's only where it is no movie box, or one in
        // fragments: read as a FLOAT, and as the integer some store it as.
        let said = if rate_f > 0.0 { f64::from(rate_f) } else { f64::from(rate) };
        let rate = Rate::of(timing.as_ref(), Rate::Nominal(said));
        let (start, length) = shown(&extractor, timing.as_ref(), frame_ticks(TICKS, rate.fraction()), duration);
        let opened = Opened {
            stored_width: width,
            stored_height: height,
            colours,
            decodes: Pixels::Nv12,
            rotation,
            rate,
            length: (length, TICKS),
        };
        let stored = (width.max(0) as usize, height.max(0) as usize);
        let walk = Walk::new(None);
        Ok((Reader { walk, fed: false, drained: false, codec, extractor, _served: served, stored, start }, opened))
    }

    /// ⛔The flush goes WITH the seek: flushing without seeking would throw
    /// away the very frames the codec holds for us. The ones it handed over
    /// go back before it: a flush takes every one, and gives their places to
    /// others.
    pub fn reposition(&mut self, index: i64, rate: (i32, i32)) -> Result<(), Why> {
        self.walk.restart();
        (self.fed, self.drained) = (false, false);
        // SAFETY: plain NDK calls on the live extractor and codec.
        unsafe {
            let at = self.start.saturating_add(ticks_at(index, TICKS, rate));
            AMediaExtractor_seekTo(self.extractor.0, at, SeekMode::AMEDIAEXTRACTOR_SEEK_PREVIOUS_SYNC);
            AMediaCodec_flush(self.codec.codec);
        }
        Ok(())
    }

    pub fn read(&mut self, index: i64, rate: (i32, i32), pixels: &mut [u8], alive: &dyn Fn()) -> Result<(), Why> {
        let target = self.start.saturating_add(ticks_at(index, TICKS, rate));
        let frame = frame_ticks(TICKS, rate);
        let Reader { walk, fed, drained, codec, extractor, stored, .. } = self;
        let output = walk.to(target, frame, WALK, || step(codec, extractor, (fed, drained), alive))?;
        copy(output, *stored, pixels)
    }
}

/// Feeds the codec one sample, when it has room and there is one, and takes
/// one picture of it, when it has one: `fed` and `drained` as the reader
/// keeps them.
fn step(
    codec: &Codec,
    extractor: &Extractor,
    (fed, drained): (&mut bool, &mut bool),
    alive: &dyn Fn(),
) -> Result<Step<Output>, Why> {
    if *drained {
        return Ok(Step::End);
    }
    if !*fed {
        *fed = feed(codec, extractor);
    }
    let mut info = AMediaCodecBufferInfo { offset: 0, size: 0, presentationTimeUs: 0, flags: 0 };
    // SAFETY: a plain NDK call; `info` is a local.
    let out = unsafe { AMediaCodec_dequeueOutputBuffer(codec.codec, &mut info, WAIT_US) };
    alive();
    // Below 0: try again, or a format change, read as a picture is copied.
    let Ok(index) = usize::try_from(out) else { return Ok(Step::Nothing) };
    let output = Output { codec: codec.codec, index };
    // The end can come on a picture as well as after the last.
    *drained = info.flags & AMEDIACODEC_BUFFER_FLAG_END_OF_STREAM != 0;
    if info.size > 0 {
        return Ok(Step::Picture(info.presentationTimeUs, output));
    }
    Ok(if *drained { Step::End } else { Step::Nothing })
}

/// Feeds the codec one sample from the extractor, when it has room: whether
/// that was the end.
fn feed(codec: &Codec, extractor: &Extractor) -> bool {
    // SAFETY: plain NDK calls on the live codec and extractor; the input
    // buffer is the codec's, `capacity` bytes.
    unsafe {
        let Ok(index) = usize::try_from(AMediaCodec_dequeueInputBuffer(codec.codec, WAIT_US)) else {
            return false;
        };
        let mut capacity = 0;
        let buffer = AMediaCodec_getInputBuffer(codec.codec, index, &mut capacity);
        let size = if buffer.is_null() { -1 } else { AMediaExtractor_readSampleData(extractor.0, buffer, capacity) };
        if size <= 0 {
            AMediaCodec_queueInputBuffer(codec.codec, index, 0, 0, 0, AMEDIACODEC_BUFFER_FLAG_END_OF_STREAM);
            true
        } else {
            let time = AMediaExtractor_getSampleTime(extractor.0) as u64;
            AMediaCodec_queueInputBuffer(codec.codec, index, 0, size as usize, time, 0);
            AMediaExtractor_advance(extractor.0);
            false
        }
    }
}

/// `output` at the stored size, as the decoder's own 4:2:0 laid as NV12, no
/// sum — a document of RGBA is made of it by the law.
fn copy(output: &Output, (width, height): (usize, usize), pixels: &mut [u8]) -> Result<(), Why> {
    let mut size = 0;
    // SAFETY: plain NDK calls on the live codec; the format handed over
    // is deleted as it drops.
    let (bytes, format) = unsafe {
        let bytes = AMediaCodec_getOutputBuffer(output.codec, output.index, &mut size);
        (bytes, Format(AMediaCodec_getOutputFormat(output.codec)))
    };
    let (mut colour, mut stride, mut slice) = (FLEXIBLE, width as i32, height as i32);
    if !format.0.is_null() {
        // SAFETY: a live format; the keys are the NDK's own statics.
        unsafe {
            AMediaFormat_getInt32(format.0, AMEDIAFORMAT_KEY_COLOR_FORMAT, &mut colour);
            AMediaFormat_getInt32(format.0, AMEDIAFORMAT_KEY_STRIDE, &mut stride);
            AMediaFormat_getInt32(format.0, AMEDIAFORMAT_KEY_SLICE_HEIGHT, &mut slice);
        }
    }
    let (stride, slice) = ((stride.max(0) as usize).max(width), (slice.max(0) as usize).max(height));
    if bytes.is_null() || ![PLANAR, SEMI_PLANAR, FLEXIBLE].contains(&colour) {
        return Err("this device's decoder uses a colour format we do not read".into());
    }
    // SAFETY: the codec's buffer holds `size` bytes until it is released.
    let data = unsafe { std::slice::from_raw_parts(bytes, size) };
    // ⚠️Measured, not assumed: the C read as far as stride and slice said,
    // whatever the buffer held.
    let semi_planar = colour == SEMI_PLANAR;
    let frame = Decoded::in_one_buffer(data, stride, slice, semi_planar);
    if !colour::nv12_of(&frame, width, height, pixels) {
        return Err("the decoded frame was short".into());
    }
    Ok(())
}

/// Where the pictures of `extractor`'s one selected track start and how long
/// they run ([`runs_for`]), in µs, a `frame` long each. `duration` is
/// what the extractor says of the track, near which the last are looked for
/// — and the length where they are not found. ⚠️A header's, and which is
/// Android's to choose: the media's on 16 (검증, Galaxy Tab), the track's on
/// 17 (🔬emulator), of files where the two differ (2026-12-25).
///
/// 🔬The extractor takes a list's start off its stamps itself, and puts an
/// empty edit before them (emulator, API 37, 2026-12-25). Where it does not,
/// the first picture's own stamp takes the same off: the pictures start
/// there either way. ↩️Read from 0 whatever the first was stamped: a movie
/// whose pictures start two frames in — no list, one with an empty edit, one
/// recorded in fragments — played on showed each, and after a jump the one
/// two before it. A list that starts past the first leaves it a stamp below
/// 0, and nothing is shown before that.
fn shown(extractor: &Extractor, timing: Option<&Timing>, frame: i64, duration: i64) -> (i64, i64) {
    // SAFETY: a plain NDK call on a live extractor.
    let start = unsafe { AMediaExtractor_getSampleTime(extractor.0) }.max(0);
    let said = timing.and_then(|timing| timing.lasts(TICKS));
    let held = timing.and_then(|timing| timing.last_held(TICKS));
    let length = match tail(extractor, duration, frame) {
        Some(tail) => runs_for(start, tail, held, said),
        None => said.unwrap_or(duration),
    };
    (start, length)
}

/// The track's last samples, a `frame` long each: read on from the last
/// sync sample by `near`, none decoded — None where the extractor has none
/// there, or no end within [`TAIL_READS`]. ⚠️The extractor is left at its
/// end: every read of a movie opened begins with a reposition.
fn tail(extractor: &Extractor, near: i64, frame: i64) -> Option<Tail> {
    // SAFETY (each): a plain NDK call on a live extractor.
    ok(unsafe { AMediaExtractor_seekTo(extractor.0, near, SeekMode::AMEDIAEXTRACTOR_SEEK_PREVIOUS_SYNC) })?;
    if unsafe { AMediaExtractor_getSampleTrackIndex(extractor.0) } < 0 {
        return None;
    }
    let mut latest = i64::MIN;
    for _ in 0..TAIL_READS {
        let stamp = unsafe { AMediaExtractor_getSampleTime(extractor.0) };
        latest = latest.max(stamp);
        if !unsafe { AMediaExtractor_advance(extractor.0) } {
            return Some(Tail { end: latest.saturating_add(frame), stored_last: stamp });
        }
    }
    None
}

/// The extractor's first video track: its index, its format, and its MIME
/// type — which points into that format, so the format is kept.
fn video_track(extractor: &Extractor) -> Option<(usize, Format, *const c_char)> {
    // SAFETY: a live extractor.
    let tracks = unsafe { AMediaExtractor_getTrackCount(extractor.0) };
    (0..tracks).find_map(|index| {
        // SAFETY: a live extractor and a track it has.
        let format = Format(unsafe { AMediaExtractor_getTrackFormat(extractor.0, index) });
        if format.0.is_null() {
            return None;
        }
        let mut mime: *const c_char = std::ptr::null();
        // SAFETY: a live format; the key is the NDK's own static; what it
        // hands back is a string inside the format.
        let video = unsafe {
            AMediaFormat_getString(format.0, AMEDIAFORMAT_KEY_MIME, &mut mime)
                && !mime.is_null()
                && CStr::from_ptr(mime).to_bytes().starts_with(b"video/")
        };
        video.then_some((index, format, mime))
    })
}
