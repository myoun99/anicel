//! FFmpeg's ProRes decoder, loaded where it was built for this app: its
//! libavutil and libavcodec, configured with that one decoder and nothing
//! else, LGPL 2.1+ (관제 12-10, card a-prores-mov-does-not-open-on-windows —
//! `anicel-ffmpeg-out/build-scripts`). Opened at run time, not linked: a
//! build without them, or a device whose ABI they were not built for, still
//! opens every movie its OS reads and says what it cannot read
//! ([`Library::get`] is None — `decode/prores.rs` then leaves the movie to
//! the OS).
//!
//! 🚨★★**THE THREE STRUCTURES ARE READ BY THEIR LEADING FIELDS, AT THE ONE
//! VERSION THEY WERE BUILT AT.** No bindings are generated (a C compiler in
//! the build would be one more thing to install): a codec context's tag,
//! a frame's planes, rows, size and format, and a packet's bytes are read at
//! where libavcodec 63 and libavutil 61 lay them — the head of each
//! structure, which FFmpeg has not moved since 4.x — and a library of any
//! other major version is not used ([`Library::open`]).

use std::ffi::{CStr, c_char, c_int, c_uint, c_void};
use std::path::PathBuf;
use std::sync::OnceLock;

use libloading::Library as Loaded;

use super::super::Why;

/// The majors the structures are read at.
const AVCODEC_MAJOR: c_uint = 63;
const AVUTIL_MAJOR: c_uint = 61;

/// The libraries' file names: libavutil first — libavcodec needs it, and a
/// library already loaded under its name is the one it is given.
#[cfg(windows)]
const FILES: [&str; 2] = ["avutil_anicel-61.dll", "avcodec_anicel-63.dll"];
#[cfg(target_os = "android")]
const FILES: [&str; 2] = ["libavutil_anicel.so", "libavcodec_anicel.so"];

/// `AVERROR(EAGAIN)`, which a decoder answers when it wants more before it
/// has a frame: EAGAIN is 11 on both systems' C libraries.
const AGAIN: c_int = -11;

/// AV_LOG_QUIET: the decoder's warnings are not this app's log.
const QUIET: c_int = -8;

/// Where `AVCodecContext::codec_tag` lies: after the class, the log
/// level offset, the media type, the codec and its id.
const CONTEXT_TAG: usize = 28;

/// The head of `AVFrame`, as libavutil 61 lays it.
#[repr(C)]
struct FrameHead {
    data: [*mut u8; 8],
    linesize: [c_int; 8],
    extended_data: *mut *mut u8,
    width: c_int,
    height: c_int,
    nb_samples: c_int,
    format: c_int,
}

/// The head of `AVPacket`, as libavcodec 63 lays it.
#[repr(C)]
struct PacketHead {
    buf: *mut c_void,
    pts: i64,
    dts: i64,
    data: *mut u8,
    size: c_int,
}

type Context = c_void;

/// The calls this decoder makes, out of the two libraries.
pub(super) struct Library {
    find_decoder_by_name: unsafe extern "C" fn(*const c_char) -> *const c_void,
    alloc_context3: unsafe extern "C" fn(*const c_void) -> *mut Context,
    open2: unsafe extern "C" fn(*mut Context, *const c_void, *mut *mut c_void) -> c_int,
    free_context: unsafe extern "C" fn(*mut *mut Context),
    send_packet: unsafe extern "C" fn(*mut Context, *const PacketHead) -> c_int,
    receive_frame: unsafe extern "C" fn(*mut Context, *mut FrameHead) -> c_int,
    packet_alloc: unsafe extern "C" fn() -> *mut PacketHead,
    packet_free: unsafe extern "C" fn(*mut *mut PacketHead),
    new_packet: unsafe extern "C" fn(*mut PacketHead, c_int) -> c_int,
    packet_unref: unsafe extern "C" fn(*mut PacketHead),
    frame_alloc: unsafe extern "C" fn() -> *mut FrameHead,
    frame_free: unsafe extern "C" fn(*mut *mut FrameHead),
    frame_unref: unsafe extern "C" fn(*mut FrameHead),
    pix_fmt_name: unsafe extern "C" fn(c_int) -> *const c_char,
    opt_set: unsafe extern "C" fn(*mut c_void, *const c_char, *const c_char, c_int) -> c_int,
    /// Held so the calls above stay where they are.
    _loaded: [Loaded; 2],
}

impl Library {
    /// The libraries, loaded once a process — None where they are not
    /// there or not the version their structures are read at.
    pub(super) fn get() -> Option<&'static Library> {
        static LIBRARY: OnceLock<Option<Library>> = OnceLock::new();
        LIBRARY.get_or_init(|| Library::open().ok()).as_ref()
    }

    fn open() -> Result<Library, Why> {
        let load = |file: &str| -> Result<Loaded, Why> {
            // SAFETY: FFmpeg's libraries run nothing of their own as they
            // load.
            unsafe { Loaded::new(path_of(file)) }.map_err(|why| format!("{file}: {why}").into())
        };
        let loaded = [load(FILES[0])?, load(FILES[1])?];
        let [avutil, avcodec] = &loaded;
        // SAFETY (each): the symbols are FFmpeg's, of the signatures its
        // headers give them at these majors.
        unsafe {
            let utilities: libloading::Symbol<unsafe extern "C" fn() -> c_uint> = avutil.get(b"avutil_version\0").map_err(missing)?;
            let codecs: libloading::Symbol<unsafe extern "C" fn() -> c_uint> = avcodec.get(b"avcodec_version\0").map_err(missing)?;
            if utilities() >> 16 != AVUTIL_MAJOR || codecs() >> 16 != AVCODEC_MAJOR {
                return Err("FFmpeg is not the version this app reads".into());
            }
            let quiet: libloading::Symbol<unsafe extern "C" fn(c_int)> = avutil.get(b"av_log_set_level\0").map_err(missing)?;
            quiet(QUIET);
            Ok(Library {
                find_decoder_by_name: *avcodec.get(b"avcodec_find_decoder_by_name\0").map_err(missing)?,
                alloc_context3: *avcodec.get(b"avcodec_alloc_context3\0").map_err(missing)?,
                open2: *avcodec.get(b"avcodec_open2\0").map_err(missing)?,
                free_context: *avcodec.get(b"avcodec_free_context\0").map_err(missing)?,
                send_packet: *avcodec.get(b"avcodec_send_packet\0").map_err(missing)?,
                receive_frame: *avcodec.get(b"avcodec_receive_frame\0").map_err(missing)?,
                packet_alloc: *avcodec.get(b"av_packet_alloc\0").map_err(missing)?,
                packet_free: *avcodec.get(b"av_packet_free\0").map_err(missing)?,
                new_packet: *avcodec.get(b"av_new_packet\0").map_err(missing)?,
                packet_unref: *avcodec.get(b"av_packet_unref\0").map_err(missing)?,
                frame_alloc: *avutil.get(b"av_frame_alloc\0").map_err(missing)?,
                frame_free: *avutil.get(b"av_frame_free\0").map_err(missing)?,
                frame_unref: *avutil.get(b"av_frame_unref\0").map_err(missing)?,
                pix_fmt_name: *avutil.get(b"av_get_pix_fmt_name\0").map_err(missing)?,
                opt_set: *avutil.get(b"av_opt_set\0").map_err(missing)?,
                _loaded: loaded,
            })
        }
    }
}

/// Why a call is not in a library — the loader's own words.
fn missing(why: libloading::Error) -> Why {
    why.to_string().into()
}

/// Where `file` is: beside the engine, where Flutter installs every
/// bundled code asset (media's `beside`).
#[cfg(all(windows, not(test)))]
fn path_of(file: &str) -> PathBuf {
    media::beside::named(file).unwrap_or_else(|| PathBuf::from(file))
}

/// Where `file` is for cargo's tests, whose engine is the test binary,
/// beside which nothing installs it: where build.rs put the pinned copy —
/// nowhere for a target it has none for.
#[cfg(test)]
fn path_of(file: &str) -> PathBuf {
    option_env!("VIDEO_FFMPEG").map_or_else(|| PathBuf::from(file), |folder| PathBuf::from(folder).join(file))
}

/// Where `file` is on Android: by its name alone, which the loader looks
/// for in the app's own library folder.
#[cfg(all(target_os = "android", not(test)))]
fn path_of(file: &str) -> PathBuf {
    PathBuf::from(file)
}

/// A frame as FFmpeg made it: each plane's samples and its row in them.
pub(super) struct Picture<'a> {
    pub(super) planes: [&'a [u16]; 4],
    pub(super) strides: [usize; 4],
    pub(super) size: (usize, usize),
    /// What its format's name says: the bits a sample, whether the chroma
    /// is halved across, and whether it has an alpha plane.
    pub(super) depth: u32,
    pub(super) chroma_shift: u32,
    pub(super) alpha: bool,
}

/// One movie's decoder: FFmpeg's ProRes decoder, told which ProRes the
/// movie says it holds, and the packet and frame it decodes through.
pub(super) struct Decoder {
    library: &'static Library,
    context: *mut Context,
    packet: *mut PacketHead,
    frame: *mut FrameHead,
}

// SAFETY: a decoder is used by one thread at a time — its reading thread.
unsafe impl Send for Decoder {}

impl Decoder {
    /// A decoder of the ProRes `kind` names (its sample entry): FFmpeg
    /// reads 10 or 12 bits off it.
    pub(super) fn new(library: &'static Library, kind: [u8; 4]) -> Result<Decoder, Why> {
        // SAFETY (each): FFmpeg's calls, on what they allocated.
        unsafe {
            let codec = (library.find_decoder_by_name)(c"prores".as_ptr());
            if codec.is_null() {
                return Err("FFmpeg has no ProRes decoder".into());
            }
            let mut context = (library.alloc_context3)(codec);
            if context.is_null() {
                return Err("out of memory opening the ProRes decoder".into());
            }
            context.cast::<u8>().add(CONTEXT_TAG).cast::<u32>().write_unaligned(u32::from_le_bytes(kind));
            // Slices on every core, one frame at a time: a frame's threads
            // would hold the picture back for the frames after it.
            (library.opt_set)(context, c"threads".as_ptr(), c"auto".as_ptr(), 0);
            (library.opt_set)(context, c"thread_type".as_ptr(), c"slice".as_ptr(), 0);
            if (library.open2)(context, codec, std::ptr::null_mut()) < 0 {
                (library.free_context)(&mut context);
                return Err("the ProRes decoder would not open".into());
            }
            let decoder = Decoder {
                library,
                context,
                packet: (library.packet_alloc)(),
                frame: (library.frame_alloc)(),
            };
            if decoder.packet.is_null() || decoder.frame.is_null() {
                return Err("out of memory opening the ProRes decoder".into());
            }
            Ok(decoder)
        }
    }

    /// `bytes`, one ProRes frame, decoded and handed to `take`.
    pub(super) fn decode<T>(&mut self, bytes: &[u8], take: impl FnOnce(&Picture) -> T) -> Result<T, Why> {
        let size = c_int::try_from(bytes.len()).map_err(|_| "a ProRes frame too large to read")?;
        let library = self.library;
        // SAFETY (each): FFmpeg's calls on this decoder's own packet and
        // frame; the packet holds `size` bytes once it is made.
        unsafe {
            if (library.new_packet)(self.packet, size) < 0 {
                return Err("out of memory reading a ProRes frame".into());
            }
            std::ptr::copy_nonoverlapping(bytes.as_ptr(), (*self.packet).data, bytes.len());
            let sent = (library.send_packet)(self.context, self.packet);
            (library.packet_unref)(self.packet);
            if sent < 0 {
                return Err("the ProRes frame would not decode".into());
            }
            match (library.receive_frame)(self.context, self.frame) {
                0 => {}
                AGAIN => return Err("the ProRes decoder held its frame back".into()),
                _ => return Err("the ProRes frame would not decode".into()),
            }
            let picture = self.picture();
            let taken = picture.as_ref().map(take);
            (library.frame_unref)(self.frame);
            taken.ok_or_else(|| "FFmpeg made a ProRes frame of a kind this app does not read".into())
        }
    }

    /// The frame just decoded, read by its format's name — None for a name
    /// this does not read.
    ///
    /// # Safety
    /// The frame holds a picture.
    unsafe fn picture(&self) -> Option<Picture<'_>> {
        // SAFETY: the caller's contract; the name is FFmpeg's own string.
        let (frame, name) = unsafe { (&*self.frame, CStr::from_ptr((self.library.pix_fmt_name)((*self.frame).format))) };
        let (depth, chroma_shift, alpha) = format_of(name.to_str().ok()?)?;
        let (width, height) = (usize::try_from(frame.width).ok()?, usize::try_from(frame.height).ok()?);
        let mut planes: [&[u16]; 4] = [&[]; 4];
        let mut strides = [0; 4];
        for plane in 0..3 + usize::from(alpha) {
            let stride = usize::try_from(frame.linesize[plane]).ok()? / 2;
            let across = if plane == 1 || plane == 2 { (width + (1 << chroma_shift) - 1) >> chroma_shift } else { width };
            let data = frame.data[plane];
            if data.is_null() || stride < across || height == 0 {
                return None;
            }
            // SAFETY: FFmpeg's plane holds `height` rows of `linesize`
            // bytes, aligned for its samples.
            planes[plane] = unsafe { std::slice::from_raw_parts(data.cast::<u16>(), (height - 1) * stride + across) };
            strides[plane] = stride;
        }
        Some(Picture { planes, strides, size: (width, height), depth, chroma_shift, alpha })
    }
}

impl Drop for Decoder {
    fn drop(&mut self) {
        let library = self.library;
        // SAFETY: each was allocated by its library and is freed once.
        unsafe {
            (library.frame_free)(&mut self.frame);
            (library.packet_free)(&mut self.packet);
            (library.free_context)(&mut self.context);
        }
    }
}

/// What a planar YUV format's FFmpeg name says: `yuv` or `yuva`, `422` or
/// `444`, `p`, its bits, and its byte order — `yuva444p12le` is 12 bits,
/// whole chroma, with alpha. None for any other name, or big-endian.
pub(super) fn format_of(name: &str) -> Option<(u32, u32, bool)> {
    let (alpha, rest) = match name.strip_prefix("yuva") {
        Some(rest) => (true, rest),
        None => (false, name.strip_prefix("yuv")?),
    };
    let chroma_shift = match rest.get(..3)? {
        "422" => 1,
        "444" => 0,
        _ => return None,
    };
    let depth: u32 = rest.get(3..)?.strip_prefix('p')?.strip_suffix("le")?.parse().ok()?;
    (9..=16).contains(&depth).then_some((depth, chroma_shift, alpha))
}
