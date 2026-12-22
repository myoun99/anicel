//! Windows: Media Foundation's Source Reader, asked for the decoder's own
//! NV12 for every document — which comes as the file holds it (🔬Surface,
//! 2026-11-15: a red written 200·60·30 came back Y 101 · Cb 94 · Cr 191,
//! the colour law's own sum) — and made RGB, where a document hands RGBA,
//! by the law (`colour::Sums`). ↩️It asked RGB32 of the reader's advanced
//! video processing till 2026-11-16, and the colour was Media Foundation's
//! (card movie-frames-come-as-their-yuv-to-the-engine). A whole file goes
//! through its URL; a span through media's one byte stream
//! (`span_stream`), plain or framed.

use std::ffi::CStr;

use media::iso_box;
use media::media_foundation::span_stream;
use media::span::Span;
use windows::Win32::Media::MediaFoundation::*;
use windows::Win32::System::Com::StructuredStorage::PROPVARIANT;
use windows::Win32::System::Variant::{VT_I8, VT_UI8};
use windows::core::{GUID, PCWSTR};

use super::{
    NO_DECODER, Opened, PAST_THE_END, Pixels, Rate, Why, frame_ticks, no_decoder_for, sample_reaches, ticks_at,
};
use crate::colour::media_foundation::colours_of;
use crate::colour::{self, Colours, Decoded};
use crate::movie_box;

pub const SUPPORTED: bool = true;

/// Media Foundation's ticks: 100 ns.
const TICKS: i64 = 10_000_000;

/// How far before the presentation's end the video's last samples are
/// looked for, and how many are read at most before giving up on them.
const TAIL: i64 = 20_000_000;
const TAIL_READS: usize = 100_000;

/// How many samples a read walks toward its frame before it gives up.
const WALK: usize = 600;

const VIDEO: u32 = MF_SOURCE_READER_FIRST_VIDEO_STREAM.0 as u32;

/// The platform's own state for one movie: the reader, the size it stores, and
/// how Media Foundation lays out its rows.
pub struct Reader {
    reader: IMFSourceReader,
    stored: (usize, usize),
    layout: Layout,
    /// Where the pictures start on the reader's clock ([`pictures_start`]):
    /// frame 0's stamp, which every time asked of it is counted from.
    start: i64,
    /// How far in the reader can be moved ([`presentation`]) — 0 where the
    /// movie does not say how long it is, and may be moved anywhere.
    furthest: i64,
}

/// How Media Foundation lays a decoded frame out — read again whenever the
/// reader says its type changed ([`Layout::of`]).
#[derive(Clone, Copy)]
struct Layout {
    /// The row pitch, whichever way the rows run.
    stride: usize,
    /// A negative stride in the media type: the LAST row is stored first.
    bottom_up: bool,
    /// The rows a frame's buffer holds before its chroma (NV12): the coded
    /// height, which can pass the picture's.
    rows: usize,
}

impl Layout {
    /// What `current`, the reader's output type, says — the stride a luma
    /// row would have where it names none.
    ///
    /// 🔬A 1920×1080 H.264 movie read as NV12 says 1920×1080 at first, and
    /// with its first sample the type changes to 1920×1088 — its coded
    /// rows — and the picture 1080 of them (its minimum display aperture;
    /// measured on Surface, 2026-11-15). ↩️RGB32, asked till 2026-11-16, was
    /// cut to the picture by the conversion, and was never seen to change.
    fn of(current: &IMFMediaType, stored: (usize, usize)) -> Layout {
        // SAFETY (each): reading an attribute of a live type.
        let (_, rows) = halves(unsafe { current.GetUINT64(&MF_MT_FRAME_SIZE) }.unwrap_or(0));
        let stride =
            unsafe { current.GetUINT32(&MF_MT_DEFAULT_STRIDE) }.map_or(stored.0 as i32, |stride| stride as i32);
        Layout { stride: stride.unsigned_abs() as usize, bottom_up: stride < 0, rows: (rows as usize).max(stored.1) }
    }
}

// SAFETY: the source reader is a free-threaded MF object; a movie's is opened
// on the caller's thread and then called only from its reading thread
// (`reading.rs`), one call at a time.
unsafe impl Send for Reader {}

impl Reader {
    pub fn open(path: &CStr, span: Option<(i64, i64, bool)>, _pixels: Pixels) -> Result<(Reader, Opened), Why> {
        let Some(wide) = media::path::wide(path) else { return Err("path is not valid UTF-8".into()) };
        if !media::media_foundation::up() {
            return Err("MFStartup failed".into());
        }
        // ENABLE_ADVANCED_VIDEO_PROCESSING is what lets NV12 be asked of a
        // decoder that hands another layout (4:2:2, ten bits) — without it
        // the reader refuses (⚠️not measured: every movie the tests write is
        // 4:2:0). ↩️It was what let RGB32 be asked of a YUV source, which
        // this reader asked till 2026-11-16 — the colour was Media
        // Foundation's then, and the law's now (`colour::Sums`).
        let mut attributes = None;
        // SAFETY (each MF call below): a plain COM call on live objects.
        unsafe { MFCreateAttributes(&mut attributes, 1) }.map_err(|_| "MFCreateAttributes failed")?;
        let attributes = attributes.ok_or("MFCreateAttributes failed")?;
        let _ = unsafe { attributes.SetUINT32(&MF_SOURCE_READER_ENABLE_ADVANCED_VIDEO_PROCESSING, 1) };
        // ⛔NO D3D MANAGER, ON PURPOSE (유저 12-12, -Q1 「이 길은 접는다」 —
        // card a-windows-movie-decodes-on-the-cpu-holding-100mb-each): Media
        // Foundation decodes here in software, holding ~100 MB of frames a
        // movie in the process. Handing the reader a D3D11 device
        // (MF_SOURCE_READER_D3D_MANAGER) was measured on an integrated GPU
        // (Surface, 12-11): three movies held 415 MB against software's
        // 313, and 381 MB stayed after they closed — that GPU's memory IS
        // the RAM, so the frames have nowhere else to go. Fewer decoder
        // threads (CODECAPI_AVDecNumWorkerThreads) were refused
        // (E_INVALIDARG), and MF_LOW_LATENCY held 31 MB but showed frames
        // two early from the 36th.
        // ⛔The URL form is not a shortcut kept for its own sake: Media
        // Foundation opening a file itself is faster and better tested than
        // anything wrapped around one. The stream exists where there is no
        // file to name.
        let source = || -> Result<IMFSourceReader, Why> {
            let reader = match span {
                Some((offset, length, framed)) => {
                    let span =
                        Span::open(path, offset, length, framed).ok_or("that span does not hold a readable movie")?;
                    unsafe { MFCreateSourceReaderFromByteStream(&span_stream::open(span), &attributes) }
                }
                None => unsafe { MFCreateSourceReaderFromURL(PCWSTR(wide.as_ptr()), &attributes) },
            }
            .map_err(|_| "this file has no readable video stream")?;
            // Only the video: audio left selected comes back from every read
            // and is skipped past on every seek.
            let _ = unsafe { reader.SetStreamSelection(MF_SOURCE_READER_ALL_STREAMS.0 as u32, false) };
            let _ = unsafe { reader.SetStreamSelection(VIDEO, true) };
            Ok(reader)
        };
        let reader = source()?;
        // Measured while the reader has no output type: a sample read now is
        // the stored bytes, and decodes nothing.
        let first = first_stamp(&reader);
        let presentation = presentation(&reader);
        let video_end = video_end(&reader, presentation);
        // What the FILE says its pictures are — the stored type's, which
        // the container and the stream fill in (🔬a movie this app wrote
        // names all four there; `tone_with_video.mp4` names none).
        let stored_type = unsafe { reader.GetNativeMediaType(VIDEO, 0) }.ok();
        let colours = stored_type.as_ref().map_or(Colours::NONE, colours_of);

        let refused = || no_decoder(stored_type.as_ref());
        ask_for_nv12(&reader).map_err(|_| refused())?;
        // 🚨**A DECODER THAT TAKES THE TYPE MAY STILL TURN AWAY EVERY
        // PICTURE** (🗣️유저 2026-12-20 「mp4 임포트 … 되는지 안되는지」, card
        // some-mp4s-open-and-then-show-no-picture-on-windows): Windows'
        // H.264 takes 4:2:2, 4:4:4 and ten bits here and fails at the first
        // picture (`E_FAIL`), so such a movie opened, and every frame of it
        // was refused. One whose stored type does not promise its pictures
        // is asked for the first of them before it is called open — of a
        // reader of its own, which was never moved (`reading.rs`: a read
        // after a seek back can stand for good).
        if !stored_type.as_ref().is_some_and(promises_pictures) {
            let trial = source()?;
            ask_for_nv12(&trial).map_err(|_| refused())?;
            if next_stamp(&trial).is_none() {
                return Err(refused());
            }
        }
        let current =
            unsafe { reader.GetCurrentMediaType(VIDEO) }.map_err(|_| "the reader would not describe its output")?;
        let (width, height) = halves(unsafe { current.GetUINT64(&MF_MT_FRAME_SIZE) }.unwrap_or(0));
        let (num, den) = halves(unsafe { current.GetUINT64(&MF_MT_FRAME_RATE) }.unwrap_or(0));
        // 🚨MF_MT_VIDEO_ROTATION is an MFVideoRotationFormat, whose values ARE
        // the clockwise angle in degrees. Absent is none.
        let rotation = unsafe { current.GetUINT32(&MF_MT_VIDEO_ROTATION) }.unwrap_or(0);

        // 🚨★★★**THE PRESENTATION IS AS LONG AS ITS LONGEST TRACK, AND THAT IS
        // ALMOST NEVER THE VIDEO**: AAC ends tens of ms past the last picture,
        // and counted, that is a frame with no picture in it (유저 2026-08-31
        // 「72프레임짜리 비디오인데 73프레임째의 빈 화면」). The video's own
        // samples say where it ends; ⛔where they do not, the presentation
        // keeps the old count rather than none. Their end is on the reader's
        // clock, and the movie runs from where its pictures start there.
        let start = pictures_start(path, span, first);
        let length = if video_end > 0 { video_end - start } else { presentation };
        let opened = Opened {
            stored_width: width as i32,
            stored_height: height as i32,
            colours,
            decodes: Pixels::Nv12,
            rotation: rotation as i32,
            // Media Foundation hands the rate over as a ratio already — the
            // one backend with nothing to reconstruct.
            rate: Rate::Fraction(num as i32, den as i32),
            length: (length, TICKS),
        };
        let stored = (width as usize, height as usize);
        let layout = Layout::of(&current, stored);
        Ok((Reader { reader, stored, layout, start, furthest: presentation }, opened))
    }

    /// Moves the reader to `index`'s time on the movie's own clock — never
    /// past it: the read walks on to its picture by its stamp.
    ///
    /// 🚨**NOT TO THE STAMP THE PICTURE WEARS** ([`pictures_start`]). The
    /// stamps run late by where the pictures start, and the presentation's
    /// length does not: a seek past that length is refused (🔬2026-11-17,
    /// `0xC00D36E5` for 1.0417 s in a 1 s movie two frames late), and its
    /// last two frames could not be asked for. At the movie's own time the
    /// seek lands no later than the picture, a keyframe before it.
    ///
    /// 🚨**NOR PAST THAT LENGTH, WHICH MAY BE SHORT OF THE PICTURES**: a
    /// fragmented movie's is where its LAST FRAGMENT STARTS, as the index at
    /// its end (`mfra`) says it (🔬2026-12-20: 83 ms of a two-second movie
    /// written as one fragment, 5.07 s of a six-second one). Refused, the
    /// reader stayed where it was — at the end, in one just opened, which
    /// measures itself to there — so every jump into the last fragment was
    /// 「the end」 twice, and the movie answered nothing from then on (card
    /// some-mp4s-open-and-then-show-no-picture-on-windows). Moved as far as
    /// it goes, it walks on from there.
    pub fn reposition(&mut self, index: i64, rate: (i32, i32)) -> Result<(), Why> {
        let asked = ticks_at(index, TICKS, rate);
        let position = position(if self.furthest > 0 { asked.min(self.furthest) } else { asked });
        // ⚠️Its answer is not asked, as the C did not: a seek Media
        // Foundation refuses leaves the read below to walk from where it is,
        // and that walk says whether the frame was reached.
        // SAFETY: a plain COM call; the position outlives it.
        let _ = unsafe { self.reader.SetCurrentPosition(&GUID::zeroed(), &position) };
        Ok(())
    }

    /// Walks forward to the picture for `index` and writes it at the stored
    /// size, as NV12 padded even ([`Self::copy_nv12`]).
    pub fn read(&mut self, index: i64, rate: (i32, i32), out: &mut [u8], alive: &dyn Fn()) -> Result<(), Why> {
        let target = self.start + ticks_at(index, TICKS, rate);
        let frame = frame_ticks(TICKS, rate);
        for _ in 0..WALK {
            let (mut flags, mut stamp, mut sample) = (0, 0, None);
            // SAFETY: a plain COM call; the out-parameters are this frame's.
            unsafe { self.reader.ReadSample(VIDEO, 0, None, Some(&mut flags), Some(&mut stamp), Some(&mut sample)) }
                .map_err(|_| "the reader failed mid-stream")?;
            alive();
            if flags & MF_SOURCE_READERF_ENDOFSTREAM.0 as u32 != 0 {
                return Err(PAST_THE_END.into());
            }
            if flags & MF_SOURCE_READERF_CURRENTMEDIATYPECHANGED.0 as u32 != 0 {
                // SAFETY: a plain COM call.
                let current = unsafe { self.reader.GetCurrentMediaType(VIDEO) }
                    .map_err(|_| "the reader would not describe its output")?;
                self.layout = Layout::of(&current, self.stored);
            }
            // None is a gap or a format change: keep reading.
            let Some(sample) = sample else { continue };
            if sample_reaches(stamp, target, frame) {
                return self.copy(&sample, out);
            }
        }
        Err("no picture reached that frame".into())
    }

    fn copy(&self, sample: &IMFSample, out: &mut [u8]) -> Result<(), Why> {
        // SAFETY (each): a plain COM call on live objects.
        let buffer = unsafe { sample.ConvertToContiguousBuffer() }.map_err(|_| "the decoded frame has no buffer")?;
        let (mut data, mut length) = (std::ptr::null_mut(), 0);
        unsafe { buffer.Lock(&mut data, None, Some(&mut length)) }.map_err(|_| "the decoded frame would not lock")?;
        // SAFETY: the locked buffer holds `length` bytes until Unlock.
        let source = unsafe { std::slice::from_raw_parts(data, length as usize) };
        let wrote = self.copy_nv12(source, out);
        let _ = unsafe { buffer.Unlock() };
        wrote
    }

    /// The decoder's NV12 as it is, padded even (`colour::nv12_of`). NV12
    /// is laid top-down: a type that says otherwise is refused rather than
    /// read upside down.
    fn copy_nv12(&self, source: &[u8], nv12: &mut [u8]) -> Result<(), Why> {
        let ((width, height), Layout { stride, bottom_up, rows }) = (self.stored, self.layout);
        let frame = Decoded::in_one_buffer(source, stride, rows, true);
        if bottom_up || !colour::nv12_of(&frame, width, height, nv12) {
            return Err("the decoded frame was short".into());
        }
        Ok(())
    }
}

/// What the reader says when no decoder on this machine takes the movie's
/// codec ([`NO_DECODER`]) — the codec named, where its stored type names
/// it.
///
/// ↩️It said 「no NV12 from this codec」 till 2026-12-10: true of the call
/// that failed, and no use to the person reading it — the viewer shows this
/// sentence, and a ProRes movie, or an HEVC one on a PC without Microsoft's
/// HEVC extension, is refused here (card a-prores-mov-does-not-open-on-windows).
pub(super) fn no_decoder(stored: Option<&IMFMediaType>) -> Why {
    // SAFETY: a plain COM call on a live media type.
    let subtype = stored.and_then(|stored| unsafe { stored.GetGUID(&MF_MT_SUBTYPE) }.ok());
    match subtype.and_then(four_letters) {
        Some(code) => match h264_pictures(stored).or(family_of(&code)) {
            Some(family) => no_decoder_for(&format!("{family} '{code}'")),
            None => no_decoder_for(&format!("'{code}'")),
        },
        None => NO_DECODER.into(),
    }
}

/// The four letters a Media Foundation subtype is made of, as the file
/// writes them, where it is made of four:
///
/// - a FourCC subtype (`XXXXXXXX-0000-0010-8000-00AA00389B71`, `HEVC`,
///   `H264`) — its first letter in the LOW byte;
/// - what the MPEG-4 source names a sample entry it has no subtype for:
///   its four letters with the HIGH byte first, then
///   `767A-494D-B478-F29D25DC9037` (🔬Surface 2026-12-10: a ProRes LT
///   movie's stored type is `61706373-767A-…`, 'apcs').
fn four_letters(subtype: GUID) -> Option<String> {
    const FOURCC: GUID = GUID::from_u128(0x0000_0000_0000_0010_8000_00aa_0038_9b71);
    const SAMPLE_ENTRY: GUID = GUID::from_u128(0x0000_0000_767a_494d_b478_f29d_25dc_9037);
    let tail = |base: GUID| (subtype.data2, subtype.data3, subtype.data4) == (base.data2, base.data3, base.data4);
    let letters = if tail(FOURCC) {
        subtype.data1.to_le_bytes()
    } else if tail(SAMPLE_ENTRY) {
        subtype.data1.to_be_bytes()
    } else {
        return None;
    };
    letters
        .iter()
        .all(|&letter| letter.is_ascii_graphic() || letter == b' ')
        .then(|| letters.iter().map(|&letter| char::from(letter)).collect())
}

/// The H.264 of `stored` by its pictures, for the ones Windows' decoder
/// turns away — H.264 alone would be no reason to anyone whose other H.264
/// movies open.
fn h264_pictures(stored: Option<&IMFMediaType>) -> Option<&'static str> {
    let stored = stored?;
    // SAFETY (each): a plain COM call on a live media type.
    if unsafe { stored.GetGUID(&MF_MT_SUBTYPE) }.ok()? != MFVideoFormat_H264 {
        return None;
    }
    match unsafe { stored.GetUINT32(&MF_MT_MPEG2_PROFILE) }.ok()? {
        110 => Some("H.264 4:2:0 10-bit"),
        122 => Some("H.264 4:2:2"),
        44 | 244 => Some("H.264 4:4:4"),
        _ => None,
    }
}

/// The family a codec's four letters belong to, for the ones a PC can lack
/// a decoder for.
fn family_of(code: &str) -> Option<&'static str> {
    match code {
        "apco" | "apcs" | "apcn" | "apch" | "ap4h" | "ap4x" => Some("ProRes"),
        "HEVC" | "hvc1" | "hev1" => Some("HEVC"),
        "AV01" | "av01" => Some("AV1"),
        "VP90" | "vp09" => Some("VP9"),
        _ => None,
    }
}

/// A packed attribute's two halves, high word first — what `MFGetAttributeSize`
/// and `MFGetAttributeRatio` unpack.
fn halves(packed: u64) -> (u32, u32) {
    ((packed >> 32) as u32, packed as u32)
}

/// A position in 100 ns, as `SetCurrentPosition` takes one.
fn position(ticks: i64) -> PROPVARIANT {
    let mut position = PROPVARIANT::default();
    // SAFETY: the zeroed variant's tagged member, the one every member but
    // `decVal` sits in; the tag written below names the integer written.
    let fields = unsafe { &mut *position.Anonymous.Anonymous };
    fields.vt = VT_I8;
    fields.Anonymous.hVal = ticks;
    position
}

/// Whether `stored` is of the pictures Windows' own decoder of it is
/// documented to take, so that it need not be tried: H.264's Baseline, Main
/// and High — 4:2:0 of eight bits — and HEVC's Main and Main 10. These are
/// what nearly every movie is, and a first picture is not free to ask for
/// (🔬Surface, 2026-12-20: 20 ms at 720p, 144 at 4K).
fn promises_pictures(stored: &IMFMediaType) -> bool {
    // SAFETY (each): a plain COM call on a live media type.
    let subtype = unsafe { stored.GetGUID(&MF_MT_SUBTYPE) }.unwrap_or_default();
    let profile = unsafe { stored.GetUINT32(&MF_MT_MPEG2_PROFILE) }.unwrap_or(0);
    (subtype == MFVideoFormat_H264 && matches!(profile, 66 | 77 | 100))
        || (subtype == MFVideoFormat_HEVC && matches!(profile, 1 | 2))
}

/// The stamp of the next sample `reader` hands over — a picture, once it was
/// asked for pictures ([`ask_for_nv12`]), and the stored bytes before. None
/// when it has no more, or fails.
fn next_stamp(reader: &IMFSourceReader) -> Option<i64> {
    loop {
        let (mut flags, mut stamp, mut sample) = (0, 0, None);
        // SAFETY: a plain COM call; the out-parameters are this loop's.
        unsafe { reader.ReadSample(VIDEO, 0, None, Some(&mut flags), Some(&mut stamp), Some(&mut sample)) }.ok()?;
        if sample.is_some() {
            return Some(stamp);
        }
        if flags & MF_SOURCE_READERF_ENDOFSTREAM.0 as u32 != 0 {
            return None;
        }
    }
}

/// The stamp of the movie's first picture, as a reader not yet moved hands
/// it over: the first one stored, which the others are drawn from. 0 when it
/// hands none.
fn first_stamp(reader: &IMFSourceReader) -> i64 {
    next_stamp(reader).unwrap_or(0)
}

/// The presentation's length in 100 ns — as long as its LONGEST track,
/// which is seldom the video. 0 when it does not say.
fn presentation(reader: &IMFSourceReader) -> i64 {
    // SAFETY: a plain COM call.
    let source = MF_SOURCE_READER_MEDIASOURCE.0 as u32;
    let Ok(duration) = (unsafe { reader.GetPresentationAttribute(source, &MF_PD_DURATION) }) else { return 0 };
    // SAFETY: reading the member the variant's own tag names.
    unsafe {
        let duration = &duration.Anonymous.Anonymous;
        if duration.vt == VT_UI8 { duration.Anonymous.uhVal as i64 } else { 0 }
    }
}

/// Where the pictures start on the reader's clock, in 100 ns: where the
/// video track's edit list says its media starts ([`movie_box::edits`]), and
/// never before `first`, the first picture's own stamp — where the movie
/// says nothing, or is not an ISO or QuickTime movie, there.
///
/// 🚨★★★**MEDIA FOUNDATION PLAYS NO LIST OF ONE EDIT THAT SAYS HOW LONG IT
/// LASTS** — what nearly every movie with a list has (card
/// video-frame-count-two-past, measured 2026-11-17 on the main PC as the
/// Surface saw it 11-07): a movie x264 wrote with its B-frames stores its
/// first picture two frames into its media and its list says so, and every
/// stamp the reader handed back was two frames late — 240 frames counted
/// 242, and a frame read after a jump was the one two before it (120 showed
/// 118). The sound is read so too (native/audio `os/media_foundation.rs`:
/// an edit list's 1,024 came back as 1,024 frames before the sound), and
/// where it starts is the file's to say there as here.
///
/// 🚨**AND IT PLAYS EVERY OTHER** (🔬2026-12-20, Surface): told an empty edit
/// and then one from tick 1024 — or that one alone, lasting 0, as a movie
/// in fragments says it — its first picture is stamped 0: the first edit
/// that plays media taken off, how long the empty one lasts asked of
/// nobody. Taken off again here, a movie ffmpeg had only copied into a plain
/// MP4 lost its last two frames, and each was the picture two after it
/// (card some-mp4s-open-and-then-show-no-picture-on-windows).
///
/// Nothing is shown before the first picture: a fragmented movie that names
/// no list stores it two frames in as well, and those two were counted — a
/// frame read on was the one, and after a jump the one two before it.
fn pictures_start(path: &CStr, span: Option<(i64, i64, bool)>, first: i64) -> i64 {
    let said = || -> Option<i64> {
        let moov = movie_box::moov_read(&mut movie_box::movie_at(path, span)?)?;
        let whole = iso_box::atom(&moov, 0, moov.len())?;
        let trak = movie_box::track(&moov, &whole, b"vide")?;
        let scale = movie_box::scale(&moov, &iso_box::find(&moov, trak.body, trak.end, &[b"mdia", b"mdhd"])?)?;
        let edits = movie_box::edits(&moov, &trak);
        let [edit] = edits.as_slice() else { return None };
        if edit.lasts == 0 {
            return None;
        }
        let ticks = i128::from(edit.starts) * i128::from(TICKS);
        i64::try_from((ticks + i128::from(scale / 2)) / i128::from(scale)).ok()
    };
    said().unwrap_or(0).max(first)
}

/// Where the VIDEO ends, in 100 ns: the end of its last sample, read from a
/// little before `presentation`'s end — a seek and a few seconds of samples,
/// none decoded while the reader has no output type. 0 when they do not say.
///
/// 🚨★★★**MEDIA FOUNDATION DOES NOT ANSWER 「HOW LONG IS THE VIDEO」**: no
/// source has ever answered the video stream's `MF_PD_DURATION` (검증
/// 2026-10-23, windows-counts-a-movie-by-its-longest-track — refused for a
/// `.mov` and an `.mp4` alike). The samples are what says.
fn video_end(reader: &IMFSourceReader, presentation: i64) -> i64 {
    let from = position((presentation - TAIL).max(0));
    // SAFETY (each): a plain COM call; the out-parameters are this loop's.
    if unsafe { reader.SetCurrentPosition(&GUID::zeroed(), &from) }.is_err() {
        return 0;
    }
    let mut end = 0;
    for _ in 0..TAIL_READS {
        let (mut flags, mut stamp, mut sample) = (0, 0, None);
        let read = unsafe { reader.ReadSample(VIDEO, 0, None, Some(&mut flags), Some(&mut stamp), Some(&mut sample)) };
        if read.is_err() {
            return 0;
        }
        if let Some(sample) = sample {
            let length = unsafe { sample.GetSampleDuration() }.unwrap_or(0);
            end = end.max(stamp + length);
        }
        if flags & MF_SOURCE_READERF_ENDOFSTREAM.0 as u32 != 0 {
            return end;
        }
    }
    // ⛔Out of reads before the end: what was read is not where it ends.
    0
}

/// Asks `reader` for its pictures as NV12, at the rate the file stores.
fn ask_for_nv12(reader: &IMFSourceReader) -> windows::core::Result<()> {
    // SAFETY (each): a plain COM call on live objects.
    unsafe {
        let wanted = MFCreateMediaType()?;
        let _ = wanted.SetGUID(&MF_MT_MAJOR_TYPE, &MFMediaType_Video);
        let _ = wanted.SetGUID(&MF_MT_SUBTYPE, &MFVideoFormat_NV12);
        ask_for_the_stored_rate(reader, &wanted);
        reader.SetCurrentMediaType(VIDEO, None, &wanted)
    }
}

/// Asks the conversion for pictures at the rate the FILE stores, and leaves
/// it to choose where the file names none.
///
/// 🚨★★★**LEFT TO CHOOSE, THE CONVERSION TAKES THE DECODER'S RATE, AND A
/// DECODER MAY WORK ITS OWN OUT**: the MPEG-4 Part 2 decoder calls a stream
/// stored at 23.976 10000000/417188 and the conversion stamps every picture
/// on that clock (검증 2026-10-23, movie-23976-mpeg4-part2-asks-no-speed — a
/// 12-frame movie counted 11). ⚠️0/0 names none: asked for, it comes back
/// 0/0 from the conversion too (measured 2026-10-23).
fn ask_for_the_stored_rate(reader: &IMFSourceReader, wanted: &IMFMediaType) {
    // SAFETY (each): a plain COM call on live objects.
    let Ok(stored) = (unsafe { reader.GetNativeMediaType(VIDEO, 0) }) else { return };
    if let Ok(packed) = unsafe { stored.GetUINT64(&MF_MT_FRAME_RATE) }
        && halves(packed).0 != 0
        && halves(packed).1 != 0
    {
        let _ = unsafe { wanted.SetUINT64(&MF_MT_FRAME_RATE, packed) };
    }
}
