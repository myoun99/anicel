//! ProRes read by FFmpeg's decoder, of movies built here: a ProRes frame
//! of flat colour written by hand — DC coefficients alone, each slice one
//! macroblock (SMPTE RDD 36 as FFmpeg's decoder reads it) — in a QuickTime
//! movie whose tables this module also lays out by hand. ⛔No movie of
//! anybody's work: what each frame holds is what the test wrote.
//!
//! ⚠️The decoder is FFmpeg's libraries as the app bundles them; cargo's
//! tests load the copy build.rs fetched (`library.rs`), and a target it
//! pins none for marks the tests that decode ignored.

use super::library::{Decoder, Library, format_of};
use super::movie::{Movie, PRORES, Sample};
use crate::colour::{Colours, UNSPECIFIED};

/// Bits written most significant first.
#[derive(Default)]
struct Bits {
    bytes: Vec<u8>,
    used: u32,
}

impl Bits {
    fn put(&mut self, value: u32, count: u32) {
        for bit in (0..count).rev() {
            if self.used == 0 {
                self.bytes.push(0);
            }
            let last = self.bytes.last_mut().expect("a byte to write into");
            *last |= (((value >> bit) & 1) as u8) << (7 - self.used);
            self.used = (self.used + 1) % 8;
        }
    }

    /// `value` in a ProRes codebook — Rice below its switch, exponential
    /// Golomb above it (FFmpeg's `DECODE_CODEWORD`, read backwards).
    fn codeword(&mut self, value: u32, codebook: u8) {
        let rice = u32::from(codebook >> 5);
        let exp = u32::from((codebook >> 2) & 7);
        let switch = u32::from(codebook & 3);
        if value < (switch + 1) << rice {
            self.put(0, value >> rice);
            self.put(1, 1);
            self.put(value & ((1 << rice) - 1), rice);
        } else {
            let x = value - ((switch + 1) << rice) + (1 << exp);
            let length = 32 - x.leading_zeros();
            self.put(0, length - exp + switch);
            self.put(x, length);
        }
    }
}

/// The first DC's codebook, and the next ones' by the code before.
const FIRST_DC: u8 = 0xB8;
const DC_CODEBOOK: [u8; 7] = [0x04, 0x28, 0x28, 0x4D, 0x4D, 0x70, 0x70];

/// `blocks` blocks of one component, every DC `dc` and nothing else: the
/// first DC, then each next one's difference — none — in the codebook the
/// code before chooses, the first difference's as if that code were 5.
fn component(dc: i32, blocks: usize) -> Vec<u8> {
    let code = if dc >= 0 { (dc as u32) << 1 } else { ((-dc as u32) << 1) - 1 };
    let mut bits = Bits::default();
    bits.codeword(code, FIRST_DC);
    let mut before = 5;
    for _ in 1..blocks {
        bits.codeword(0, DC_CODEBOOK[before.min(6) as usize]);
        before = 0;
    }
    bits.bytes
}

/// A `width`×`height` ProRes frame (each a multiple of 16), every pixel the
/// DCs `dc` make — Y, Cb, Cr — its chroma 4:2:2 or, `whole`, 4:4:4.
fn frame(width: u16, height: u16, dc: [i32; 3], whole: bool, alpha: Option<u8>) -> Vec<u8> {
    let macroblocks = usize::from(width / 16) * usize::from(height / 16);
    let chroma_blocks = if whole { 4 } else { 2 };
    let slice = {
        let [y, cb, cr] = [component(dc[0], 4), component(dc[1], chroma_blocks), component(dc[2], chroma_blocks)];
        let a = alpha.map_or_else(Vec::new, flat_alpha);
        let mut slice = vec![if alpha.is_some() { 8 << 3 } else { 6 << 3 }, 1];
        slice.extend((y.len() as u16).to_be_bytes());
        slice.extend((cb.len() as u16).to_be_bytes());
        if alpha.is_some() {
            slice.extend((cr.len() as u16).to_be_bytes());
        }
        [slice, y, cb, cr, a].concat()
    };
    let mut picture = vec![8 << 3];
    let picture_size = 8 + macroblocks * 2 + macroblocks * slice.len();
    picture.extend((picture_size as u32).to_be_bytes());
    picture.extend((macroblocks as u16).to_be_bytes());
    picture.push(0);
    for _ in 0..macroblocks {
        picture.extend((slice.len() as u16).to_be_bytes());
    }
    for _ in 0..macroblocks {
        picture.extend(&slice);
    }
    let mut header = vec![0, 20, 0, 0];
    header.extend(b"anic");
    header.extend(width.to_be_bytes());
    header.extend(height.to_be_bytes());
    header.extend([if whole { 0xC0 } else { 0x80 }, 0, 1, 1, 1, u8::from(alpha.is_some()), 0, 0]);
    let size = 8 + header.len() + picture.len();
    [(size as u32).to_be_bytes().to_vec(), b"icpf".to_vec(), header, picture].concat()
}

/// One macroblock's alpha, every sample `alpha` at eight bits (alpha
/// mode 1): the first sample as a whole value added to the 255 the run
/// starts from, then a run of the other 255 (FFmpeg's `unpack_alpha`, read
/// backwards).
fn flat_alpha(alpha: u8) -> Vec<u8> {
    let mut bits = Bits::default();
    bits.put(1, 1);
    bits.put(u32::from(alpha.wrapping_add(1)), 8);
    bits.put(0, 1);
    bits.put(0, 4);
    bits.put(255, 11);
    bits.bytes
}

/// A box of `kind` around `body`.
fn boxed(kind: &[u8; 4], body: &[u8]) -> Vec<u8> {
    [((body.len() + 8) as u32).to_be_bytes().as_slice(), kind, body].concat()
}

/// A full box: its version and flags, then `body`.
fn full(kind: &[u8; 4], version: u8, body: &[u8]) -> Vec<u8> {
    boxed(kind, &[&[version, 0, 0, 0], body].concat())
}

fn words(values: &[u32]) -> Vec<u8> {
    values.iter().flat_map(|value| value.to_be_bytes()).collect()
}

/// How a test movie is laid out.
struct Layout {
    kind: [u8; 4],
    size: (u16, u16),
    /// The media's ticks a second and each picture's length in them.
    scale: u32,
    lasts: u32,
    /// Pictures a chunk: the first chunk's count, then every other's.
    chunked: (u32, u32),
    /// The colour box's three codes, where it has one.
    colr: Option<[u16; 3]>,
    /// The track header's matrix's first two words.
    turn: [i32; 2],
    /// Which picture is held, and for how many pictures' length.
    held: (u32, u32),
    /// The edit list's media time, where it has one.
    starts: Option<i32>,
    /// How many pictures' length the list says is shown, where that is not
    /// the whole.
    ends: Option<u32>,
}

impl Default for Layout {
    fn default() -> Self {
        Layout {
            kind: *b"apcn",
            size: (32, 16),
            scale: 24000,
            lasts: 1001,
            chunked: (2, 1),
            colr: None,
            turn: [0x0001_0000, 0],
            held: (0, 1),
            starts: None,
            ends: None,
        }
    }
}

/// A QuickTime movie of `frames`, laid out as `layout` says: `ftyp`, the
/// pictures in `mdat`, then `moov` — with what QuickTime itself writes
/// around them: an enabled track, a movie matrix, both handlers named, a
/// data reference to this file, and the field and pixel shape of a ProRes
/// entry.
///
/// ↩️Till 2026-12-11 it wrote the tables FFmpeg reads and nothing more —
/// no data reference, a disabled track, a zero movie matrix — and the Mac's
/// reader opened `test/fixtures/flat_prores_422.mov` (written here) but
/// failed on its first frame (관제, Apple engine run 48730908764). ⚠️Which of
/// those the Mac's reader needs was not measured: there is no Mac here.
fn movie(frames: &[Vec<u8>], layout: &Layout) -> Vec<u8> {
    let ftyp = boxed(b"ftyp", b"qt  \0\0\0\0qt  ");
    let mdat_at = ftyp.len() as u32 + 8;
    let mut chunks = Vec::new();
    let mut runs = vec![1, layout.chunked.0, 1];
    let (mut at, mut left) = (mdat_at, frames);
    let mut per = layout.chunked.0 as usize;
    while !left.is_empty() {
        chunks.push(at);
        let (chunk, rest) = left.split_at(per.min(left.len()));
        at += chunk.iter().map(|frame| frame.len() as u32).sum::<u32>();
        left = rest;
        if chunks.len() == 1 {
            per = layout.chunked.1 as usize;
            runs.extend([2, layout.chunked.1, 1]);
        }
    }
    let mdat = boxed(b"mdat", &frames.concat());
    let (width, height) = layout.size;
    let mut entry = vec![0; 6];
    entry.extend([0, 1]);
    entry.extend([0; 16]);
    entry.extend(width.to_be_bytes());
    entry.extend(height.to_be_bytes());
    entry.extend(words(&[0x0048_0000, 0x0048_0000, 0]));
    entry.extend([0, 1]);
    entry.extend([0; 32]);
    entry.extend([0, 24, 0xff, 0xff]);
    if let Some(codes) = layout.colr {
        let body: Vec<u8> = b"nclc".iter().copied().chain(codes.iter().flat_map(|code| code.to_be_bytes())).collect();
        entry.extend(boxed(b"colr", &body));
    }
    // One field, progressive; square pixels.
    entry.extend(boxed(b"fiel", &[1, 0]));
    entry.extend(boxed(b"pasp", &words(&[1, 1])));
    let count = frames.len() as u32;
    let (at, held) = layout.held;
    let times = [at, layout.lasts, 1, held * layout.lasts, count - at - 1, layout.lasts];
    let stbl = boxed(
        b"stbl",
        &[
            full(b"stsd", 0, &[words(&[1]), boxed(&layout.kind, &entry)].concat()),
            full(b"stts", 0, &[words(&[3]), words(&times)].concat()),
            full(b"stsc", 0, &[words(&[(runs.len() / 3) as u32]), words(&runs)].concat()),
            full(b"stsz", 0, &[words(&[0, count]), words(&frames.iter().map(|f| f.len() as u32).collect::<Vec<_>>())].concat()),
            full(b"stco", 0, &[words(&[chunks.len() as u32]), words(&chunks)].concat()),
        ]
        .concat(),
    );
    let duration = (count - 1 + held) * layout.lasts;
    // A handler: its component type and subtype, three empty words, and an
    // empty name.
    let handler = |kind: &[u8; 4], subtype: &[u8; 4]| full(b"hdlr", 0, &[&kind[..], &subtype[..], &[0; 13]].concat());
    // The one data reference, to this very file (the `alis` entry's flag 1).
    let dinf = boxed(b"dinf", &full(b"dref", 0, &[words(&[1]), boxed(b"alis", &words(&[1]))].concat()));
    // vmhd's flag 1 is QuickTime's 「no lean ahead」, which ISO requires.
    let vmhd = boxed(b"vmhd", &[words(&[1]), vec![0; 8]].concat());
    let minf = boxed(b"minf", &[vmhd, handler(b"dhlr", b"alis"), dinf, stbl].concat());
    let mdia = boxed(
        b"mdia",
        &[
            full(b"mdhd", 0, &[words(&[0, 0, layout.scale, duration]), vec![0; 4]].concat()),
            handler(b"mhlr", b"vide"),
            minf,
        ]
        .concat(),
    );
    let [a, b] = layout.turn;
    let matrix = words(&[a as u32, b as u32, 0, (-b) as u32, a as u32, 0, 0, 0, 0x4000_0000]);
    // Version 0, flags 3: enabled, and in the movie.
    let tkhd = boxed(
        b"tkhd",
        &[
            words(&[3, 0, 0, 1, 0, duration, 0, 0]),
            vec![0; 8],
            matrix,
            words(&[u32::from(width) << 16, u32::from(height) << 16]),
        ]
        .concat(),
    );
    let edts = layout.starts.map_or_else(Vec::new, |starts| {
        let shown = layout.ends.map_or(duration, |ends| ends * layout.lasts);
        boxed(b"edts", &full(b"elst", 0, &words(&[1, shown, starts as u32, 0x0001_0000])))
    });
    let trak = boxed(b"trak", &[tkhd, edts, mdia].concat());
    // Its rate and volume at one, ten reserved bytes, the unit matrix, six
    // empty times, and the next track's id.
    let unit = words(&[0x0001_0000, 0, 0, 0, 0x0001_0000, 0, 0, 0, 0x4000_0000]);
    let mvhd = full(
        b"mvhd",
        0,
        &[words(&[0, 0, layout.scale, duration, 0x0001_0000]), vec![1, 0], vec![0; 10], unit, vec![0; 24], words(&[2])]
            .concat(),
    );
    let moov = boxed(b"moov", &[mvhd, trak].concat());
    [ftyp, mdat, moov].concat()
}

/// `movie`'s movie box, read as a file's is.
fn moov(movie: &[u8]) -> &[u8] {
    crate::movie_box::moov_of(movie)
}

// FFmpeg's name for a frame's format says how its planes are read — 10
// or 12 bits, halved or whole chroma, an alpha plane — and nothing else
// is read.
#[test]
fn a_format_is_read_by_its_name() {
    assert_eq!(format_of("yuv422p10le"), Some((10, 1, false)));
    assert_eq!(format_of("yuv444p12le"), Some((12, 0, false)));
    assert_eq!(format_of("yuva444p10le"), Some((10, 0, true)));
    for refused in ["yuv420p", "yuv422p10be", "yuv420p10le", "rgb48le", "yuv422p", "yuva444p"] {
        assert_eq!(format_of(refused), None, "{refused}");
    }
}

// The movie's box says which ProRes, its size, its rate, and where each
// picture is and when — the chunks' runs walked in order — and a movie of
// anything else is not this reader's.
#[test]
fn a_prores_movie_says_where_each_picture_is() {
    let frames: Vec<Vec<u8>> = (0..5).map(|index| vec![index as u8; 100 + index]).collect();
    let layout = Layout { colr: Some([1, 1, 1]), turn: [0, 0x0001_0000], starts: Some(2002), ..Layout::default() };
    let built = movie(&frames, &layout);
    let read = Movie::of(moov(&built)).expect("a ProRes movie");
    assert_eq!(read.kind, *b"apcn");
    assert_eq!(read.stored, (32, 16));
    assert_eq!(read.rate, (24000, 1001));
    assert_eq!((read.scale, read.start, read.length), (24000, 2002, 3 * 1001));
    assert_eq!(read.colours, Colours { primaries: 1, transfer: 1, matrix: 1, range: 0 });
    assert_eq!(read.rotation, 90);
    let first = 20 + 8;
    let at = |index: usize| first + (0..index).map(|before| 100 + before).sum::<usize>();
    let want: Vec<Sample> = (0..5)
        .map(|index| Sample { offset: at(index) as u64, size: 100 + index as u32, time: index as i64 * 1001 })
        .collect();
    assert_eq!(read.samples, want);
    for (index, sample) in read.samples.iter().enumerate() {
        assert_eq!(built[sample.offset as usize], index as u8, "picture {index} lies where its table says");
    }
    for kind in PRORES {
        assert_eq!(Movie::of(moov(&movie(&frames, &Layout { kind, ..Layout::default() }))).map(|read| read.kind), Some(kind));
    }
    assert_eq!(Movie::of(moov(&movie(&frames, &Layout { kind: *b"avc1", ..Layout::default() }))), None);
}

// A movie that names no colours is read by its size, as every movie is —
// in studio range, which ProRes always is — and one whose turn is no
// quarter turn stands as stored.
#[test]
fn a_movie_that_names_nothing_is_studio_and_upright() {
    let read = Movie::of(moov(&movie(&[vec![0; 40]], &Layout::default()))).expect("a ProRes movie");
    assert_eq!(read.colours, Colours { primaries: UNSPECIFIED, transfer: UNSPECIFIED, matrix: UNSPECIFIED, range: 0 });
    assert_eq!((read.rotation, read.start), (0, 0));
    for (turn, rotation) in [([-0x0001_0000, 0], 180), ([0, -0x0001_0000], 270), ([0x0000_b505, 0x0000_b505], 0)] {
        let read = Movie::of(moov(&movie(&[vec![0; 40]], &Layout { turn, ..Layout::default() }))).expect("a movie");
        assert_eq!(read.rotation, rotation, "{turn:?}");
    }
}

// The targets build.rs pins FFmpeg for decode with it — never with the
// decoding tests below marked ignored, which only a target with none is.
// ⚠️The pins' targets, said again: a target added to build.rs's table is
// added here.
#[test]
fn a_target_with_a_pinned_ffmpeg_decodes_with_it() {
    let pinned = cfg!(all(windows, any(target_arch = "x86_64", target_arch = "aarch64")))
        || cfg!(all(target_os = "android", target_arch = "aarch64"));
    assert_eq!(cfg!(ffmpeg), pinned);
}

/// FFmpeg's decoder, which these tests need.
fn library() -> &'static Library {
    Library::get().expect("FFmpeg's libraries, which build.rs fetched")
}


/// The DC that makes `sample` at `depth` bits: 🔬512 + DC/8 at ten, 2048 +
/// DC/2 at twelve — FFmpeg's inverse transform of a DC alone at quantiser
/// 1 and the default matrix of fours (measured 12-10, these tests' frames).
fn dc_of(sample: i32, depth: u32) -> i32 {
    if depth == 10 { (sample - 512) * 8 } else { (sample - 2048) * 2 }
}

/// What a whole `frame` decodes to: its format, and the one value each
/// plane holds everywhere — None where a plane is not flat.
fn flat(decoder: &mut Decoder, frame: &[u8]) -> ((u32, u32, bool), (usize, usize), Option<[u16; 3]>) {
    decoder
        .decode(frame, |picture| {
            let (width, height) = picture.size;
            let flat = |plane: usize| {
                let across = if plane == 0 { width } else { width >> picture.chroma_shift };
                let rows = (0..height).map(|y| &picture.planes[plane][y * picture.strides[plane]..][..across]);
                let first = picture.planes[plane][0];
                rows.flatten().all(|&sample| sample == first).then_some(first)
            };
            let planes = match (flat(0), flat(1), flat(2)) {
                (Some(y), Some(cb), Some(cr)) => Some([y, cb, cr]),
                _ => None,
            };
            ((picture.depth, picture.chroma_shift, picture.alpha), picture.size, planes)
        })
        .expect("a ProRes frame")
}

// FFmpeg reads a frame as the movie's kind says: 422 at ten bits with
// halved chroma, 4444 at twelve with whole chroma — every sample what its
// DC makes, over every slice.
#[test]
#[cfg_attr(not(ffmpeg), ignore = "no FFmpeg is pinned for this target (build.rs)")]
fn a_prores_frame_decodes_as_its_kind_says() {
    let mut half = Decoder::new(library(), *b"apcn").expect("a 422 decoder");
    let made = flat(&mut half, &frame(64, 32, [dc_of(720, 10), dc_of(400, 10), dc_of(800, 10)], false, None));
    assert_eq!(made, ((10, 1, false), (64, 32), Some([720, 400, 800])));
    let mut whole = Decoder::new(library(), *b"ap4h").expect("a 4444 decoder");
    let made = flat(&mut whole, &frame(32, 16, [dc_of(2880, 12), dc_of(1600, 12), dc_of(3200, 12)], true, None));
    assert_eq!(made, ((12, 0, false), (32, 16), Some([2880, 1600, 3200])));
}

/// Three frames of 8-bit studio values four times over at ten bits, so
/// that what the law makes of them is `by_hand`'s: grey, then two colours.
const SHOWN: [[u8; 3]; 3] = [[60, 128, 128], [180, 100, 200], [120, 200, 64]];

fn shown_frames() -> Vec<Vec<u8>> {
    SHOWN.iter().map(|ycc| frame(32, 16, ycc.map(|value| dc_of(i32::from(value) * 4, 10)), false, None)).collect()
}

/// Frame `index` of the open document `handle`, `bytes` long.
fn frame_of(handle: i32, index: i64, bytes: usize) -> Vec<u8> {
    let mut out = vec![0u8; bytes];
    // SAFETY: `out` holds `bytes`.
    let read = unsafe { super::super::qa_video_decode_frame(handle, index, out.as_mut_ptr(), bytes as i32) };
    assert_eq!(read, 1, "frame {index}");
    out
}

// 🚨A ProRes movie opens through the one door every movie opens through,
// on Windows as it does on a Mac: its size, its count and its rate as its
// box says, each frame its own picture whatever order they are asked in,
// made RGB by the colours it names — and as NV12, and out of a span.
#[test]
#[cfg_attr(not(ffmpeg), ignore = "no FFmpeg is pinned for this target (build.rs)")]
fn a_prores_movie_is_read_through_the_one_door() {
    use super::super::{qa_video_decode_close, qa_video_decode_info, qa_video_decode_open, qa_video_decode_open_nv12};
    use super::super::{qa_video_decode_open_span, tests::one_at_a_time};
    use crate::colour::BT709;
    use crate::colour::tests::by_hand;
    use std::ffi::CString;

    library();
    let _one = one_at_a_time();
    let built = movie(&shown_frames(), &Layout { colr: Some([1, 1, 1]), ..Layout::default() });
    let file = oracle::TempFile::new("prores.mov", &built);
    let path = CString::new(file.path().to_str().expect("a path")).expect("no NUL");
    // SAFETY (each): a path of this test's, and out-parameters it holds.
    let handle = unsafe { qa_video_decode_open(path.as_ptr()) };
    assert_ne!(handle, 0, "{}", super::super::tests::last_error());
    let (mut width, mut height, mut count, mut num, mut den) = (0, 0, 0i64, 0, 0);
    assert_eq!(unsafe { qa_video_decode_info(handle, &mut width, &mut height, &mut count, &mut num, &mut den) }, 1);
    assert_eq!((width, height, count, num, den), (32, 16, 3, 24000, 1001));
    for index in [2, 0, 1] {
        let [y, cb, cr] = SHOWN[index];
        let want = by_hand(y, cb, cr, BT709[0]);
        let rgba = frame_of(handle, index as i64, 32 * 16 * 4);
        assert!(rgba.chunks_exact(4).all(|pixel| pixel == want), "frame {index}: {:?}, not {want:?}", &rgba[..4]);
    }
    qa_video_decode_close(handle);

    let handle = unsafe { qa_video_decode_open_nv12(path.as_ptr()) };
    assert_ne!(handle, 0);
    let nv12 = frame_of(handle, 1, 32 * 16 * 3 / 2);
    let (luma, pairs) = nv12.split_at(32 * 16);
    assert!(luma.iter().all(|&y| y == SHOWN[1][0]));
    assert!(pairs.chunks_exact(2).all(|pair| pair == [SHOWN[1][1], SHOWN[1][2]]));
    qa_video_decode_close(handle);

    let carried = oracle::TempFile::new("carried.anicel", &[vec![7u8; 100], built.clone()].concat());
    let path = CString::new(carried.path().to_str().expect("a path")).expect("no NUL");
    let handle = unsafe { qa_video_decode_open_span(path.as_ptr(), 100, built.len() as i64, 0) };
    assert_ne!(handle, 0, "{}", super::super::tests::last_error());
    let [y, cb, cr] = SHOWN[2];
    assert!(frame_of(handle, 2, 32 * 16 * 4).chunks_exact(4).all(|pixel| pixel == by_hand(y, cb, cr, BT709[0])));
    qa_video_decode_close(handle);
}

// Where the edit list says the media starts is frame 0, as every reader
// reads it (`movie_box::media_start`): the first picture is passed over
// and the movie is one frame shorter.
#[test]
#[cfg_attr(not(ffmpeg), ignore = "no FFmpeg is pinned for this target (build.rs)")]
fn a_movie_starts_where_its_edit_list_says() {
    use super::super::{qa_video_decode_close, qa_video_decode_info, qa_video_decode_open, tests::one_at_a_time};
    use crate::colour::BT601;
    use crate::colour::tests::by_hand;
    use std::ffi::CString;

    library();
    let _one = one_at_a_time();
    let built = movie(&shown_frames(), &Layout { starts: Some(1001), ..Layout::default() });
    let file = oracle::TempFile::new("prores-later.mov", &built);
    let path = CString::new(file.path().to_str().expect("a path")).expect("no NUL");
    // SAFETY (each): a path of this test's, and out-parameters it holds.
    let handle = unsafe { qa_video_decode_open(path.as_ptr()) };
    assert_ne!(handle, 0, "{}", super::super::tests::last_error());
    let mut count = 0i64;
    let none = std::ptr::null_mut();
    assert_eq!(unsafe { qa_video_decode_info(handle, none, none, &mut count, none, none) }, 1);
    assert_eq!(count, 2);
    let [y, cb, cr] = SHOWN[1];
    assert!(frame_of(handle, 0, 32 * 16 * 4).chunks_exact(4).all(|pixel| pixel == by_hand(y, cb, cr, BT601[0])));
    qa_video_decode_close(handle);
}

// A picture held stays until the next one's time, and is no slower movie;
// and a list that says where the movie ends is where it does — as every
// reader has it (`walk.rs`, `runs_for`).
#[test]
#[cfg_attr(not(ffmpeg), ignore = "no FFmpeg is pinned for this target (build.rs)")]
fn a_picture_held_stays_and_a_list_ends_the_movie() {
    use super::super::{qa_video_decode_close, qa_video_decode_info, qa_video_decode_open, tests::one_at_a_time};
    use crate::colour::BT601;
    use crate::colour::tests::by_hand;
    use std::ffi::CString;

    library();
    let _one = one_at_a_time();
    for (name, layout, shows) in [
        ("held", Layout { held: (1, 4), ..Layout::default() }, &[0, 1, 1, 1, 1, 2][..]),
        ("last-held", Layout { held: (2, 3), ..Layout::default() }, &[0, 1, 2, 2, 2]),
        ("ended", Layout { starts: Some(0), ends: Some(2), ..Layout::default() }, &[0, 1]),
        ("late", Layout { starts: Some(-1), ..Layout::default() }, &[0, 1, 2]),
    ] {
        let file = oracle::TempFile::new(&format!("prores-{name}.mov"), &movie(&shown_frames(), &layout));
        let path = CString::new(file.path().to_str().expect("a path")).expect("no NUL");
        // SAFETY (each): a path of this test's, and out-parameters it holds.
        let handle = unsafe { qa_video_decode_open(path.as_ptr()) };
        assert_ne!(handle, 0, "{name}: {}", super::super::tests::last_error());
        let (mut count, mut num, mut den, none) = (0i64, 0, 0, std::ptr::null_mut());
        assert_eq!(unsafe { qa_video_decode_info(handle, none, none, &mut count, &mut num, &mut den) }, 1);
        assert_eq!((count, num, den), (shows.len() as i64, 24000, 1001), "{name}");
        for (index, &picture) in shows.iter().enumerate() {
            let [y, cb, cr]: [u8; 3] = SHOWN[picture];
            let rgba = frame_of(handle, index as i64, 32 * 16 * 4);
            assert!(rgba.chunks_exact(4).all(|pixel| pixel == by_hand(y, cb, cr, BT601[0])), "{name}: frame {index}");
        }
        qa_video_decode_close(handle);
    }
}

// A table that counts more entries than it holds is not read past.
#[test]
fn a_table_that_counts_past_its_box_is_not_read() {
    let mut built = movie(&[vec![0; 40], vec![1; 40]], &Layout::default());
    let stsz = built.windows(4).position(|kind| kind == b"stsz").expect("a size table");
    built[stsz + 12..stsz + 16].copy_from_slice(&1000u32.to_be_bytes());
    assert_eq!(Movie::of(moov(&built)), None);
}

// 🚨A 4444 movie's alpha comes through: FFmpeg widens eight-bit alpha to
// twelve (0x80 → 0x808) and the document's RGBA carries it at eight
// again — straight, its colour untouched.
#[test]
#[cfg_attr(not(ffmpeg), ignore = "no FFmpeg is pinned for this target (build.rs)")]
fn a_4444_movie_keeps_its_alpha() {
    use super::super::{qa_video_decode_close, qa_video_decode_open, tests::one_at_a_time};
    use crate::colour::BT601;
    use crate::colour::tests::by_hand;
    use std::ffi::CString;

    let [y, cb, cr] = SHOWN[1];
    let dc = [y, cb, cr].map(|value| dc_of(i32::from(value) * 16, 12));
    let mut decoder = Decoder::new(library(), *b"ap4h").expect("a 4444 decoder");
    let alpha = decoder
        .decode(&frame(32, 16, dc, true, Some(0x80)), |picture| {
            let plane = picture.planes[3];
            let flat = (0..16).all(|row| plane[row * picture.strides[3]..][..32].iter().all(|&a| a == plane[0]));
            ((picture.depth, picture.chroma_shift, picture.alpha), flat.then_some(plane[0]))
        })
        .expect("a ProRes frame");
    assert_eq!(alpha, ((12, 0, true), Some(0x808)));

    let _one = one_at_a_time();
    let frames = vec![frame(32, 16, dc, true, Some(0x80)); 2];
    let built = movie(&frames, &Layout { kind: *b"ap4h", ..Layout::default() });
    let file = oracle::TempFile::new("prores-alpha.mov", &built);
    let path = CString::new(file.path().to_str().expect("a path")).expect("no NUL");
    // SAFETY: a path of this test's.
    let handle = unsafe { qa_video_decode_open(path.as_ptr()) };
    assert_ne!(handle, 0, "{}", super::super::tests::last_error());
    let [r, g, b, _] = by_hand(y, cb, cr, BT601[0]);
    let rgba = frame_of(handle, 1, 32 * 16 * 4);
    assert!(rgba.chunks_exact(4).all(|pixel| pixel == [r, g, b, 128]), "{:?}", &rgba[..4]);
    qa_video_decode_close(handle);
}
