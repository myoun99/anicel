//! Android: NDK AMediaCodec (H.264 + AAC) and AMediaMuxer, through `ndk-sys`
//! — the NDK's own headers, never a hand table (media's `served_span.rs`).
//! An export's frames come as the GPU engine's NV12 and a trimmed piece's
//! as its movie's decoder made it, each only laid (`nv12`) and named as
//! it is (`crate::colour`); ↩️RGBA was converted here in the app's colour
//! law till 2026-11-15. Hardware encoders overwhelmingly accept
//! COLOR_FormatYUV420SemiPlanar; the planar variant is the fallback.
//!
//! 🪦The C once resolved its own NDK table, and its constants were wrong
//! where it mattered: 「output format changed」 was spelled -1012 and
//! 「buffers changed」 -1014, where the NDK says -2 and -3. A format change is
//! the moment a codec's track can be ADDED to the muxer, so no track was ever
//! added and the muxer never started — Android export had not been able to
//! finish a file since that backend was written (#646).

use std::collections::VecDeque;
use std::ffi::{OsStr, c_int};
use std::os::unix::ffi::OsStrExt;
use std::path::PathBuf;
use std::ptr::null_mut;
use std::sync::Mutex;

use ndk_sys::{
    AMEDIACODEC_BUFFER_FLAG_CODEC_CONFIG, AMEDIACODEC_BUFFER_FLAG_END_OF_STREAM, AMEDIACODEC_CONFIGURE_FLAG_ENCODE,
    AMEDIACODEC_INFO_OUTPUT_BUFFERS_CHANGED, AMEDIACODEC_INFO_OUTPUT_FORMAT_CHANGED, AMEDIACODEC_INFO_TRY_AGAIN_LATER,
    AMEDIAFORMAT_KEY_AAC_PROFILE, AMEDIAFORMAT_KEY_BIT_RATE, AMEDIAFORMAT_KEY_CHANNEL_COUNT,
    AMEDIAFORMAT_KEY_COLOR_FORMAT, AMEDIAFORMAT_KEY_FRAME_RATE, AMEDIAFORMAT_KEY_HEIGHT,
    AMEDIAFORMAT_KEY_I_FRAME_INTERVAL, AMEDIAFORMAT_KEY_MIME, AMEDIAFORMAT_KEY_SAMPLE_RATE, AMEDIAFORMAT_KEY_WIDTH,
    AMediaCodec, AMediaCodec_configure, AMediaCodec_createEncoderByType, AMediaCodec_delete,
    AMediaCodec_dequeueInputBuffer, AMediaCodec_dequeueOutputBuffer, AMediaCodec_getInputBuffer,
    AMediaCodec_getOutputBuffer, AMediaCodec_getOutputFormat, AMediaCodec_queueInputBuffer,
    AMediaCodec_releaseOutputBuffer, AMediaCodec_start, AMediaCodec_stop, AMediaCodecBufferInfo, AMediaFormat_delete,
    AMediaFormat_new, AMediaFormat_setInt32, AMediaFormat_setString, AMediaMuxer, AMediaMuxer_addTrack,
    AMediaMuxer_delete, AMediaMuxer_new, AMediaMuxer_start, AMediaMuxer_stop, AMediaMuxer_writeSampleData,
    OutputFormat, media_status_t,
};

use media::ndk::Codec;

use super::{
    BAD_OPEN, CODEC_H264, CODEC_HEVC, CONTAINER_MP4, H26X_TAKES_NV12, Job, Step, aac_lead, bitrate, edit_list, lock,
    set_error,
};
use super::nv12;
use crate::colour::{Colours, Planes, media_format};

const AMEDIA_OK: media_status_t = media_status_t::AMEDIA_OK;

/// What a codec has not filled in yet.
const NO_INFO: AMediaCodecBufferInfo = AMediaCodecBufferInfo { offset: 0, size: 0, presentationTimeUs: 0, flags: 0 };

pub const SUPPORTED: bool = true;

/// COLOR_FormatYUV420SemiPlanar (NV12) — what hardware encoders
/// overwhelmingly take — and COLOR_FormatYUV420Planar (I420), the fallback.
const SEMI_PLANAR: i32 = 21;
const PLANAR: i32 = 19;

#[derive(Clone, Copy, PartialEq)]
enum Track {
    Video,
    Audio,
}

impl Track {
    const BOTH: [Track; 2] = [Track::Video, Track::Audio];

    /// What its encoder is called where one is said to have failed.
    fn encoder(self) -> &'static str {
        match self {
            Track::Video => "the video encoder",
            Track::Audio => "the AAC encoder",
        }
    }
}

/// A step that will not be done, its reason said ([`set_error`]).
struct Refused;

/// [`Refused`], and `why`.
fn refused(why: &str) -> Refused {
    set_error(&format!("video export: {why}"));
    Refused
}

/// One deferred encoder sample: output that arrived before the muxer had
/// every track and could start.
struct Pending {
    track: Track,
    info: AMediaCodecBufferInfo,
    data: Vec<u8>,
}

struct Writer {
    video_codec: *mut AMediaCodec,
    audio_codec: *mut AMediaCodec,
    muxer: *mut AMediaMuxer,
    fd: c_int,
    /// Where the movie is, and how many samples the encoder puts before its
    /// sound: what the movie is told once it is closed ([`Writer::close`]).
    path: PathBuf,
    lead: Option<i64>,
    muxer_started: bool,
    /// The muxer's index of each track, -1 until its format is known.
    video_track: isize,
    audio_track: isize,
    pending: VecDeque<Pending>,
    /// The conversion buffer, reused frame to frame, and which layout the
    /// codec took.
    yuv: Vec<u8>,
    semi_planar: bool,
    /// Whether `yuv` holds a frame no input buffer has taken yet, and the
    /// sound none has: what [`Writer::hand_on`] hands on once there is room.
    held_frame: bool,
    held_sound: Vec<u8>,
    /// Which codecs were told that no more comes ([`Writer::end`]), and which
    /// have said their last — a track a place.
    told: [bool; 2],
    ended: [bool; 2],
    width: usize,
    height: usize,
    fps_num: i64,
    fps_den: i64,
    frame_index: i64,
    audio_samples: i64,
    sample_rate: i64,
    channels: usize,
    /// What the pictures are named (`Job::named`).
    colours: Colours,
}

// SAFETY: the codecs and the muxer are called one call at a time under the
// lock, from whichever thread Dart is on — as the C's process global was.
unsafe impl Send for Writer {}

impl Drop for Writer {
    fn drop(&mut self) {
        // SAFETY: each handle is null or ours, and released once.
        unsafe {
            for codec in [self.video_codec, self.audio_codec] {
                if !codec.is_null() {
                    AMediaCodec_stop(codec);
                    AMediaCodec_delete(codec);
                }
            }
            if !self.muxer.is_null() {
                if self.muxer_started {
                    AMediaMuxer_stop(self.muxer);
                }
                AMediaMuxer_delete(self.muxer);
            }
            if self.fd >= 0 {
                libc::close(self.fd);
            }
        }
    }
}

static WRITER: Mutex<Option<Writer>> = Mutex::new(None);

/// MP4 only (AMediaMuxer's one format here); HEVC answered by actually
/// asking the codec list — a missing encoder is a capability answer.
pub fn probe(container: i32, codec: i32) -> bool {
    if container != CONTAINER_MP4 {
        return false;
    }
    if codec == CODEC_H264 {
        return true;
    }
    if codec != CODEC_HEVC {
        return false;
    }
    // SAFETY: a codec made only to be asked about, then deleted.
    unsafe {
        let probe = AMediaCodec_createEncoderByType(c"video/hevc".as_ptr());
        if probe.is_null() {
            return false;
        }
        AMediaCodec_delete(probe);
    }
    true
}

/// The AAC encoder for a mix of `channels` at `rate`, started, or null.
fn aac_encoder(rate: i32, channels: i32) -> *mut AMediaCodec {
    // SAFETY: plain NDK calls on handles made and released here.
    unsafe {
        let codec = AMediaCodec_createEncoderByType(c"audio/mp4a-latm".as_ptr());
        if codec.is_null() {
            return null_mut();
        }
        let format = AMediaFormat_new();
        AMediaFormat_setString(format, AMEDIAFORMAT_KEY_MIME, c"audio/mp4a-latm".as_ptr());
        AMediaFormat_setInt32(format, AMEDIAFORMAT_KEY_SAMPLE_RATE, rate);
        AMediaFormat_setInt32(format, AMEDIAFORMAT_KEY_CHANNEL_COUNT, channels);
        AMediaFormat_setInt32(format, AMEDIAFORMAT_KEY_BIT_RATE, 192_000);
        // 2 = AAC LC.
        AMediaFormat_setInt32(format, AMEDIAFORMAT_KEY_AAC_PROFILE, 2);
        let configured =
            AMediaCodec_configure(codec, format, null_mut(), null_mut(), AMEDIACODEC_CONFIGURE_FLAG_ENCODE as u32);
        AMediaFormat_delete(format);
        if configured != AMEDIA_OK || AMediaCodec_start(codec) != AMEDIA_OK {
            AMediaCodec_delete(codec);
            return null_mut();
        }
        codec
    }
}

/// The samples the AAC encoder puts before a mix, as the device's own does
/// ([`aac_lead`]).
fn lead_of(job: &Job) -> Option<i64> {
    aac_lead::of(job.sample_rate, job.channels, || {
        let codec = aac_encoder(job.sample_rate, job.channels);
        (!codec.is_null()).then_some(Codec { codec, started: true })
    })
}

impl Writer {
    fn open_video_codec(&self, mime: &std::ffi::CStr, color_format: i32, bitrate_bps: i32) -> *mut AMediaCodec {
        let bitrate = bitrate(bitrate_bps, self.width as i32, self.height as i32, self.fps_num as i32, self.fps_den as i32);
        // SAFETY: a codec and a format of our own; the format is deleted
        // once the codec took it, the codec when it would not start.
        unsafe {
            let codec = AMediaCodec_createEncoderByType(mime.as_ptr());
            if codec.is_null() {
                return null_mut();
            }
            let format = AMediaFormat_new();
            AMediaFormat_setString(format, AMEDIAFORMAT_KEY_MIME, mime.as_ptr());
            AMediaFormat_setInt32(format, AMEDIAFORMAT_KEY_WIDTH, self.width as i32);
            AMediaFormat_setInt32(format, AMEDIAFORMAT_KEY_HEIGHT, self.height as i32);
            AMediaFormat_setInt32(format, AMEDIAFORMAT_KEY_BIT_RATE, bitrate as i32);
            AMediaFormat_setInt32(
                format,
                AMEDIAFORMAT_KEY_FRAME_RATE,
                ((self.fps_num + self.fps_den / 2) / self.fps_den) as i32,
            );
            AMediaFormat_setInt32(format, AMEDIAFORMAT_KEY_I_FRAME_INTERVAL, 1);
            AMediaFormat_setInt32(format, AMEDIAFORMAT_KEY_COLOR_FORMAT, color_format);
            // What the pictures are, named as every writer names them
            // (`colour`) — the law's four, or a piece's movie's, and none
            // that movie does not name. ⚠️Not read back on a device: none is
            // here.
            media_format::name(format, self.colours);
            let configured =
                AMediaCodec_configure(codec, format, null_mut(), null_mut(), AMEDIACODEC_CONFIGURE_FLAG_ENCODE as u32);
            AMediaFormat_delete(format);
            if configured != AMEDIA_OK || AMediaCodec_start(codec) != AMEDIA_OK {
                AMediaCodec_delete(codec);
                return null_mut();
            }
            codec
        }
    }

    fn muxer_track(&self, track: Track) -> usize {
        (if track == Track::Video { self.video_track } else { self.audio_track }) as usize
    }

    /// Queues `info` + `data` for the muxer, writing immediately once it has
    /// started — which it does the moment it knows every track.
    fn emit(&mut self, track: Track, data: &[u8], info: &AMediaCodecBufferInfo) -> bool {
        let want_tracks = if self.channels > 0 { 2 } else { 1 };
        let have_tracks = usize::from(self.video_track >= 0) + usize::from(self.audio_track >= 0);
        if !self.muxer_started && have_tracks == want_tracks {
            // SAFETY: our muxer, every track added.
            if unsafe { AMediaMuxer_start(self.muxer) } != AMEDIA_OK {
                set_error("video export: the MP4 muxer refused to start");
                return false;
            }
            self.muxer_started = true;
            // Flush everything that queued while tracks were still being
            // added.
            while let Some(pending) = self.pending.pop_front() {
                let muxer_track = self.muxer_track(pending.track);
                // SAFETY: a started muxer; the data is the sample's own.
                unsafe { AMediaMuxer_writeSampleData(self.muxer, muxer_track, pending.data.as_ptr(), &pending.info) };
            }
        }
        let info = AMediaCodecBufferInfo { offset: 0, ..*info };
        if self.muxer_started {
            // SAFETY: a started muxer; `data` holds `info.size` bytes.
            let wrote =
                unsafe { AMediaMuxer_writeSampleData(self.muxer, self.muxer_track(track), data.as_ptr(), &info) };
            if wrote != AMEDIA_OK {
                set_error("video export: the MP4 muxer would not write a sample");
            }
            return wrote == AMEDIA_OK;
        }
        self.pending.push_back(Pending { track, info, data: data.to_vec() });
        true
    }

    fn codec(&self, track: Track) -> *mut AMediaCodec {
        if track == Track::Video { self.video_codec } else { self.audio_codec }
    }

    /// Drains one codec's ready output into the muxer (or the pending
    /// queue): whether there was any.
    fn drain(&mut self, track: Track) -> Result<bool, Refused> {
        let codec = self.codec(track);
        let mut took = false;
        while !codec.is_null() && !self.ended[track as usize] {
            let mut info = NO_INFO;
            // SAFETY: our codec; `info` is a local.
            let index = unsafe { AMediaCodec_dequeueOutputBuffer(codec, &mut info, 0) };
            if index == AMEDIACODEC_INFO_TRY_AGAIN_LATER as isize {
                break;
            }
            if index == AMEDIACODEC_INFO_OUTPUT_BUFFERS_CHANGED as isize {
                continue;
            }
            took = true;
            if index == AMEDIACODEC_INFO_OUTPUT_FORMAT_CHANGED as isize {
                // SAFETY: the codec's format, handed to the muxer and deleted.
                let added = unsafe {
                    let format = AMediaCodec_getOutputFormat(codec);
                    let added = AMediaMuxer_addTrack(self.muxer, format);
                    AMediaFormat_delete(format);
                    added
                };
                if added < 0 {
                    return Err(refused("the muxer rejected a track"));
                }
                if track == Track::Video {
                    self.video_track = added;
                } else {
                    self.audio_track = added;
                }
                continue;
            }
            // ↩️Any other answer below zero was asked again at once, and a
            // codec that has failed gives nothing else.
            if index < 0 {
                return Err(refused(&format!("{} failed ({index})", track.encoder())));
            }
            if !self.take_output(codec, track, index as usize, &info) {
                return Err(Refused);
            }
            self.ended[track as usize] = info.flags & AMEDIACODEC_BUFFER_FLAG_END_OF_STREAM != 0;
        }
        Ok(took)
    }

    /// The input buffer `track`'s codec has free now: none while it is busy.
    fn input(&self, track: Track) -> Result<Option<usize>, Refused> {
        // SAFETY: our codec, asked without waiting.
        let index = unsafe { AMediaCodec_dequeueInputBuffer(self.codec(track), 0) };
        if index == AMEDIACODEC_INFO_TRY_AGAIN_LATER as isize {
            return Ok(None);
        }
        usize::try_from(index).map(Some).map_err(|_| refused(&format!("{} failed ({index})", track.encoder())))
    }

    /// `bytes` into input buffer `index` of `track`'s codec, to show or
    /// sound at `time_us`: as many whole `unit`s as it holds. How many bytes
    /// went in.
    fn fill(&self, track: Track, index: usize, bytes: &[u8], unit: usize, time_us: i64) -> Result<usize, Refused> {
        let mut capacity = 0usize;
        // SAFETY: our codec; a buffer it just handed out, filled within its
        // capacity and queued once.
        unsafe {
            let target = AMediaCodec_getInputBuffer(self.codec(track), index, &mut capacity);
            let room = if target.is_null() { 0 } else { bytes.len().min(capacity) / unit * unit };
            if room == 0 {
                return Err(refused(&format!("{}'s buffer holds {capacity} bytes of {unit}", track.encoder())));
            }
            target.copy_from_nonoverlapping(bytes.as_ptr(), room);
            self.queue(track, index, room, time_us, 0)?;
            Ok(room)
        }
    }

    /// Input buffer `index`, `size` bytes of it filled, given to its codec.
    ///
    /// # Safety
    /// `index` is one `track`'s codec handed out and has not had back.
    unsafe fn queue(&self, track: Track, index: usize, size: usize, time_us: i64, flags: u32) -> Result<(), Refused> {
        // SAFETY: the caller's contract.
        let queued = unsafe { AMediaCodec_queueInputBuffer(self.codec(track), index, 0, size, time_us as u64, flags) };
        if queued == AMEDIA_OK { Ok(()) } else { Err(refused(&format!("{} took no buffer ({})", track.encoder(), queued.0))) }
    }

    /// The frame that waits, if one does, into the video codec: whether it
    /// went.
    fn hand_frame(&mut self) -> Result<bool, Refused> {
        if !self.held_frame {
            return Ok(false);
        }
        let Some(input) = self.input(Track::Video)? else {
            return Ok(false);
        };
        let time_us = self.frame_index * 1_000_000 * self.fps_den / self.fps_num;
        self.fill(Track::Video, input, &self.yuv, self.yuv.len(), time_us)?;
        self.frame_index += 1;
        self.held_frame = false;
        Ok(true)
    }

    /// [`Self::hand_frame`] for the sound that waits, a buffer at a time —
    /// whole PCM frames only, so channel alignment never shifts.
    fn hand_sound(&mut self) -> Result<bool, Refused> {
        let mut went = false;
        while !self.held_sound.is_empty() {
            let Some(input) = self.input(Track::Audio)? else {
                break;
            };
            let time_us = self.audio_samples * 1_000_000 / self.sample_rate;
            let frame_bytes = self.channels * 2;
            let taken = self.fill(Track::Audio, input, &self.held_sound, frame_bytes, time_us)?;
            self.held_sound.drain(..taken);
            self.audio_samples += (taken / frame_bytes) as i64;
            went = true;
        }
        Ok(went)
    }

    /// Takes what the codecs have ready and hands them what waits, as far as
    /// they take it now: whether anything moved.
    fn pass(&mut self) -> Result<bool, Refused> {
        let mut moved = false;
        for track in Track::BOTH {
            moved |= self.drain(track)?;
        }
        moved |= self.hand_frame()?;
        moved |= self.hand_sound()?;
        Ok(moved)
    }

    fn holds_back(&self) -> bool {
        self.held_frame || !self.held_sound.is_empty()
    }

    /// [`Self::pass`], done once nothing waits.
    fn hand_on(&mut self) -> Step {
        match self.pass() {
            Err(Refused) => Step::Refused,
            Ok(_) if !self.holds_back() => Step::Done,
            Ok(moved) => self.not_yet(moved),
        }
    }

    /// The job's end, a pass at a time: what waits goes in, each codec is
    /// told that no more comes, and it is done once each has said its last.
    ///
    /// ↩️A codec that gave no buffer within 100 ms was never told, and the
    /// first 10 ms without a picture ended the movie there — a busy
    /// encoder's last frames, and the last of its sound, were left out of a
    /// movie said to be whole.
    fn end(&mut self) -> Step {
        match self.ending_pass() {
            Err(Refused) => Step::Refused,
            Ok(_) if Track::BOTH.iter().all(|track| self.codec(*track).is_null() || self.ended[*track as usize]) => {
                self.close()
            }
            Ok(moved) => self.not_yet(moved),
        }
    }

    /// The movie closed, each codec having said its last: whether it came
    /// out.
    fn close(&mut self) -> Step {
        if !self.muxer_started {
            set_error("video export: the encoders never produced a stream");
            return Step::Refused;
        }
        self.muxer_started = false;
        // SAFETY: our muxer, started and stopped once.
        if unsafe { AMediaMuxer_stop(self.muxer) } != AMEDIA_OK {
            set_error("video export: the MP4 failed to finalize");
            return Step::Refused;
        }
        self.tell_the_lead();
        Step::Done
    }

    /// Says in the closed movie where its sound starts ([`edit_list`]) — the
    /// muxer says nothing of what the encoder put before it. A movie that
    /// would not be told is left as the muxer closed it: it is whole, its
    /// sound as late as every movie's was before this.
    fn tell_the_lead(&mut self) {
        if let Some(lead) = self.lead.filter(|&lead| lead > 0 && self.audio_samples > 0) {
            let _ = edit_list::mark_the_lead(&self.path, self.sample_rate, lead, self.audio_samples);
        }
    }

    fn ending_pass(&mut self) -> Result<bool, Refused> {
        let mut moved = self.pass()?;
        for track in Track::BOTH {
            if self.holds_back() || self.codec(track).is_null() || self.told[track as usize] {
                continue;
            }
            if let Some(input) = self.input(track)? {
                // SAFETY: the buffer just handed out; an empty one marks the
                // end.
                unsafe { self.queue(track, input, 0, 0, AMEDIACODEC_BUFFER_FLAG_END_OF_STREAM)? };
                self.told[track as usize] = true;
                moved = true;
            }
        }
        Ok(moved)
    }

    /// Not done yet — and, where nothing `moved`, what is waited for, said
    /// for a caller that stops asking.
    fn not_yet(&self, moved: bool) -> Step {
        if moved {
            return Step::Moving;
        }
        let video_ended = self.ended[Track::Video as usize];
        refused(&if self.held_frame {
            format!("{} took nothing at frame {}", Track::Video.encoder(), self.frame_index)
        } else if !self.held_sound.is_empty() {
            format!("{} took nothing at sample {}", Track::Audio.encoder(), self.audio_samples)
        } else {
            format!("{} never finished the movie", if video_ended { Track::Audio } else { Track::Video }.encoder())
        });
        Step::Still
    }

    /// Emits output buffer `index` — not a codec-config one, which the
    /// muxer learns from the format — and gives it back.
    fn take_output(&mut self, codec: *mut AMediaCodec, track: Track, index: usize, info: &AMediaCodecBufferInfo) -> bool {
        let mut capacity = 0usize;
        // SAFETY: an index the codec just handed out; its bytes are read
        // before it is given back.
        let data = unsafe { AMediaCodec_getOutputBuffer(codec, index, &mut capacity) };
        let mut ok = true;
        if !data.is_null() && info.size > 0 && info.flags & AMEDIACODEC_BUFFER_FLAG_CODEC_CONFIG == 0 {
            // SAFETY: the codec says `size` bytes from `offset`.
            let bytes = unsafe { std::slice::from_raw_parts(data.add(info.offset as usize), info.size as usize) };
            ok = self.emit(track, bytes, info);
        }
        // SAFETY: given back once.
        unsafe { AMediaCodec_releaseOutputBuffer(codec, index, false) };
        ok
    }
}

pub fn open(job: &Job) -> bool {
    let mut held = lock(&WRITER);
    if held.is_some() {
        set_error(BAD_OPEN);
        return false;
    }
    let path = job.path;
    if job.container != CONTAINER_MP4 || (job.codec != CODEC_H264 && job.codec != CODEC_HEVC) {
        set_error("video export: Android writes MP4 H.264/H.265 only");
        return false;
    }
    let (width, height) = ((job.width + (job.width & 1)) as usize, (job.height + (job.height & 1)) as usize);
    let mut writer = Writer {
        video_codec: null_mut(),
        audio_codec: null_mut(),
        muxer: null_mut(),
        fd: -1,
        path: PathBuf::from(OsStr::from_bytes(path.to_bytes())),
        lead: None,
        muxer_started: false,
        video_track: -1,
        audio_track: -1,
        pending: VecDeque::new(),
        yuv: vec![0; width * height * 3 / 2],
        semi_planar: true,
        held_frame: false,
        held_sound: Vec::new(),
        told: [false; 2],
        ended: [false; 2],
        width,
        height,
        fps_num: i64::from(job.fps_num),
        fps_den: i64::from(job.fps_den),
        frame_index: 0,
        audio_samples: 0,
        sample_rate: i64::from(job.sample_rate),
        channels: job.channels as usize,
        colours: job.named(),
    };
    // SAFETY: a NUL-terminated path; the fd is the writer's to close.
    writer.fd = unsafe { libc::open(path.as_ptr(), libc::O_CREAT | libc::O_TRUNC | libc::O_RDWR, 0o644 as libc::c_uint) };
    if writer.fd < 0 {
        set_error("video export: the output file could not be created");
        return false;
    }
    // SAFETY: an open fd, which the muxer writes and the writer closes.
    writer.muxer = unsafe { AMediaMuxer_new(writer.fd, OutputFormat::AMEDIAMUXER_OUTPUT_FORMAT_MPEG_4) };
    if writer.muxer.is_null() {
        set_error("video export: the MP4 muxer could not be created");
        return false;
    }
    let mime = if job.codec == CODEC_HEVC { c"video/hevc" } else { c"video/avc" };
    writer.video_codec = writer.open_video_codec(mime, SEMI_PLANAR, job.bitrate_bps);
    if writer.video_codec.is_null() {
        writer.video_codec = writer.open_video_codec(mime, PLANAR, job.bitrate_bps);
        writer.semi_planar = false;
    }
    // The size is named, not that the device has no encoder: one that
    // exists turns a size away at configure, as the main PC's H.265 encoder
    // did 64×48 on Windows where the probe said it had one (관제
    // 2026-11-15, board trimmed-movie-decodes-to-nv12). ↩️「no H.265
    // encoder on this device」.
    if writer.video_codec.is_null() {
        let name = if job.codec == CODEC_HEVC { "H.265" } else { "H.264" };
        set_error(&format!("video export: no {name} encoder accepted {width}x{height} frames"));
        return false;
    }
    if job.channels > 0 {
        writer.lead = lead_of(job);
        writer.audio_codec = aac_encoder(job.sample_rate, job.channels);
        if writer.audio_codec.is_null() {
            set_error("video export: no AAC encoder accepted the mix");
            return false;
        }
    }
    *held = Some(writer);
    true
}

/// Refused: this writer writes H.264 and H.265 alone, and they come as NV12
/// ([`write_nv12`], `H26X_TAKES_NV12`) — said where a job is open and a
/// frame handed; out of turn, refused without a word, as before. ↩️Till
/// 2026-11-15 RGBA was made YUV 4:2:0 here in the app's colour law, the
/// padding white.
///
/// # Safety
/// Nothing is read of `rgba`.
pub unsafe fn write_frame(rgba: *const u8) -> bool {
    if lock(&WRITER).is_some() && !rgba.is_null() {
        set_error(H26X_TAKES_NV12);
    }
    false
}

/// The frame the open writer takes as NV12: the codec's, padded even.
pub fn nv12_shape() -> Option<(usize, usize)> {
    lock(&WRITER).as_ref().map(|writer| (writer.width, writer.height))
}

/// # Safety
/// `bytes` is null or holds the frame `nv12_shape` says, rows `stride`
/// bytes apart.
pub unsafe fn write_nv12(bytes: *const u8, stride: i64) -> bool {
    let mut held = lock(&WRITER);
    let Some(writer) = held.as_mut().filter(|_| !bytes.is_null() && stride > 0) else {
        return false;
    };
    // SAFETY: the caller's contract.
    let Some(frame) = (unsafe { nv12::handed(bytes, stride as usize, writer.width, writer.height) }) else {
        return false;
    };
    if writer.held_frame {
        set_error("video export: a frame came before the last was taken");
        return false;
    }
    // The bytes as they are — the engine's, or a piece's movie's: the
    // semi-planar codec takes them row for row, the planar one with CbCr
    // parted — no sum either way.
    nv12::lay(&frame, &mut planes_of(writer));
    writer.held_frame = true;
    !matches!(writer.hand_on(), Step::Refused)
}

/// The conversion buffer as the codec lays a frame: Y, then CbCr side by
/// side (semi-planar) or Cb's plane and Cr's (planar).
fn planes_of(writer: &mut Writer) -> Planes<'_> {
    let (width, luma) = (writer.width, writer.width * writer.height);
    let (y, chroma) = writer.yuv.split_at_mut(luma);
    if writer.semi_planar {
        Planes { y, y_stride: width, chroma, cb: 0, cr: 1, chroma_stride: width, chroma_step: 2 }
    } else {
        Planes { y, y_stride: width, chroma, cb: 0, cr: luma / 4, chroma_stride: width / 2, chroma_step: 1 }
    }
}

/// # Safety
/// `interleaved` is null or holds `frames` × the channels `open` was given.
pub unsafe fn write_audio(interleaved: *const i16, frames: i32) -> bool {
    let mut held = lock(&WRITER);
    let Some(writer) =
        held.as_mut().filter(|writer| !writer.audio_codec.is_null() && !interleaved.is_null() && frames > 0)
    else {
        return false;
    };
    // SAFETY: the caller's contract.
    let pcm = unsafe { std::slice::from_raw_parts(interleaved.cast::<u8>(), frames as usize * writer.channels * 2) };
    writer.held_sound.extend_from_slice(pcm);
    !matches!(writer.hand_on(), Step::Refused)
}

pub fn takes() -> Step {
    lock(&WRITER).as_mut().map_or(Step::Refused, Writer::hand_on)
}

pub fn finish() -> Step {
    let mut held = lock(&WRITER);
    let Some(writer) = held.as_mut() else {
        return Step::Refused;
    };
    let step = writer.end();
    if matches!(step, Step::Refused | Step::Done) {
        held.take();
    }
    step
}

pub fn abort() {
    lock(&WRITER).take();
}
