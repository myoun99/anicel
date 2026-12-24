//! Windows' reader of movies other programs lay out (card
//! some-mp4s-open-and-then-show-no-picture-on-windows): one movie's
//! pictures, the same bytes, laid in fragments and under other edit lists —
//! each is as long as its pictures, and a frame asked for after a jump is
//! that frame — and, its pictures said to be ones Windows' decoder does not
//! take, refused when it is opened, by name.
//!
//! The movie is `test/fixtures/ladder_two_frames_late.mp4`: twenty-four grey
//! pictures at 24 by x264, picture N at studio level 16 + 9N, the first
//! stored two frames into its media (B-frames) and one edit of its list
//! taking those off.
//! ⚠️Windows' alone: no check runs Android's reader. The same movies were
//! read by it on an emulator (2026-12-25, `decode/android.rs`: `shown`) and
//! each was its pictures too, a jump and all; Apple's was not asked.
#![cfg(windows)]

use std::ffi::{CStr, CString};

use oracle::TempFile;
use video::decode::{
    qa_video_decode_close, qa_video_decode_frame, qa_video_decode_info, qa_video_decode_last_error,
    qa_video_decode_open,
};

const PICTURES: usize = 24;
/// Where the first picture is stored, in ticks of its media: two frames in.
const LATE: i32 = 1024;
/// The last, the middle, back to the first, and on: each read after a jump.
const JUMPS: [i64; 5] = [23, 12, 0, 13, 22];

fn boxed(kind: &[u8; 4], body: &[&[u8]]) -> Vec<u8> {
    let body = body.concat();
    [&((8 + body.len()) as u32).to_be_bytes()[..], kind, &body].concat()
}

fn words(words: &[u32]) -> Vec<u8> {
    words.iter().flat_map(|word| word.to_be_bytes()).collect()
}

fn word(bytes: &[u8], at: usize) -> u32 {
    u32::from_be_bytes(bytes[at..at + 4].try_into().expect("four bytes"))
}

/// The first box of the last of `path` in `bytes`, each inside the one
/// before: the whole of it, head and all.
fn at<'a>(bytes: &'a [u8], path: &[&[u8; 4]]) -> &'a [u8] {
    let (kind, rest) = path.split_first().expect("a box named");
    let mut from = 0;
    loop {
        let size = word(bytes, from) as usize;
        if &bytes[from + 4..from + 8] == *kind {
            let found = &bytes[from..from + size];
            return if rest.is_empty() { found } else { at(&found[8..], rest) };
        }
        from += size;
    }
}

/// How the pictures are laid in the file.
enum Laid {
    /// In one table, as they were.
    Plain,
    /// In one fragment, as a movie recorded until it is stopped is — with
    /// the index of its fragments at the end, or without.
    Fragment { index: bool },
}

/// The ladder's pictures under a list of `edits` (how long each lasts, in
/// thousandths, and the media time it starts at; -1 an empty one), `laid`.
fn relaid(edits: &[(u32, i32)], laid: Laid) -> Vec<u8> {
    let crate_dir = std::env::var("CARGO_MANIFEST_DIR").expect("cargo runs the test");
    let fixture = format!("{crate_dir}/../../../../../test/fixtures/ladder_two_frames_late.mp4");
    let movie = std::fs::read(fixture).expect("the fixture");
    let trak = [b"moov", b"trak"];
    let media = [&trak[..], &[b"mdia"]].concat();
    let table = [&media[..], &[b"minf", b"stbl"]].concat();
    let of = |path: &[&[u8; 4]], kind| at(&movie, &[path, &[kind]].concat());
    let pictures = &at(&movie, &[b"mdat"])[8..];

    let list: Vec<u32> = edits.iter().flat_map(|&(lasts, start)| [lasts, start as u32, 0x0001_0000]).collect();
    let list = boxed(b"elst", &[&words(&[0, edits.len() as u32]), &words(&list)]);
    let edts = if edits.is_empty() { Vec::new() } else { boxed(b"edts", &[&list]) };
    let ftyp = boxed(b"ftyp", &[b"iso5", &words(&[512]), b"iso5iso6mp41"]);
    let box_of = |stbl: &[u8], lasts: [&[u8]; 2], more: &[u8]| {
        let minf = boxed(b"minf", &[at(&movie, &[&media[..], &[b"minf", b"vmhd"]].concat()), at(&movie, &[&media[..], &[b"minf", b"dinf"]].concat()), stbl]);
        let mdia = boxed(b"mdia", &[lasts[1], of(&media, b"hdlr"), &minf]);
        boxed(b"moov", &[lasts[0], &boxed(b"trak", &[of(&trak, b"tkhd"), &edts, &mdia]), more])
    };
    let (mvhd, mdhd) = (at(&movie, &[b"moov", b"mvhd"]), of(&media, b"mdhd"));
    let described = of(&table, b"stsd");

    if let Laid::Plain = laid {
        let stco = boxed(b"stco", &[&words(&[0, 1, (ftyp.len() + 8) as u32])]);
        let tables = [b"stts", b"stss", b"ctts", b"stsc", b"stsz"].map(|kind| of(&table, kind));
        let stbl = boxed(b"stbl", &[&[described], &tables[..], &[&stco]].concat());
        return [ftyp, boxed(b"mdat", &[pictures]), box_of(&stbl, [mvhd, mdhd], &[])].concat();
    }

    // Each picture's size, and how far past its turn it is shown.
    let sizes: Vec<u32> = (0..PICTURES).map(|k| word(of(&table, b"stsz"), 20 + 4 * k)).collect();
    let ctts = of(&table, b"ctts");
    let shown: Vec<u32> = (0..word(ctts, 12) as usize)
        .flat_map(|run| vec![word(ctts, 20 + 8 * run); word(ctts, 16 + 8 * run) as usize])
        .collect();
    let lasts = word(of(&table, b"stts"), 20);

    // Nothing in the movie box's own tables, and no length said.
    let unsaid = |header: &[u8], at: usize| [&header[..at], &[0; 4], &header[at + 4..]].concat();
    let empty = [b"stts", b"stsc", b"stco"].map(|kind| boxed(kind, &[&words(&[0, 0])]));
    let sizeless = boxed(b"stsz", &[&words(&[0, 0, 0])]);
    let stbl = boxed(b"stbl", &[described, &empty[0], &empty[1], &sizeless, &empty[2]]);
    let mvex = boxed(b"mvex", &[&boxed(b"trex", &[&words(&[0, 1, 1, 0, 0, 0])])]);
    let moov = box_of(&stbl, [&unsaid(mvhd, 24), &unsaid(mdhd, 24)], &mvex);

    let fragment = |data: u32| {
        let run: Vec<u32> = (0..PICTURES)
            // The first stands by itself; the rest are drawn from others.
            .flat_map(|k| [lasts, sizes[k], if k == 0 { 0x0200_0000 } else { 0x0101_0000 }, shown[k]])
            .collect();
        let trun = boxed(b"trun", &[&words(&[0x0000_0f01, PICTURES as u32, data]), &words(&run)]);
        let tfhd = boxed(b"tfhd", &[&words(&[0x0002_0000, 1])]);
        let traf = boxed(b"traf", &[&tfhd, &boxed(b"tfdt", &[&words(&[0, 0])]), &trun]);
        boxed(b"moof", &[&boxed(b"mfhd", &[&words(&[0, 1])]), &traf])
    };
    let moof = fragment(fragment(0).len() as u32 + 8);
    let starts = (ftyp.len() + moov.len()) as u32;
    // Where each fragment starts: what Media Foundation takes for how long
    // the movie is, where it is said.
    let tfra = boxed(b"tfra", &[&words(&[0, 1, 0, 1, LATE as u32, starts]), &[1, 1, 1]]);
    let mfro = boxed(b"mfro", &[&words(&[0, (tfra.len() + 24) as u32])]);
    let index = boxed(b"mfra", &[&tfra, &mfro]);
    let said = matches!(laid, Laid::Fragment { index: true });
    [ftyp, moov, moof, boxed(b"mdat", &[pictures]), if said { index } else { Vec::new() }].concat()
}

fn error() -> String {
    // SAFETY: the decoder's own NUL-terminated buffer.
    unsafe { CStr::from_ptr(qa_video_decode_last_error()) }.to_string_lossy().into_owned()
}

/// `movie` opened from a file of its own: the handle, and the file.
fn opened(name: &str, movie: &[u8]) -> (i32, TempFile) {
    let file = TempFile::new(&format!("{name}.mp4"), movie);
    let path = CString::new(file.path().to_str().expect("UTF-8")).expect("no NUL");
    // SAFETY: a NUL-terminated path.
    (unsafe { qa_video_decode_open(path.as_ptr()) }, file)
}

/// How many frames `movie` counts, and which picture each of `asked` shows —
/// by its grey, nine studio levels a picture.
fn shows(name: &str, movie: &[u8], asked: &[i64]) -> (i64, Vec<Result<i64, String>>) {
    let (handle, _file) = opened(name, movie);
    assert!(handle > 0, "{name} opens: {}", error());
    let (mut width, mut height, mut count, mut num, mut den) = (0, 0, 0, 0, 0);
    // SAFETY: each out-parameter is a local.
    unsafe { qa_video_decode_info(handle, &mut width, &mut height, &mut count, &mut num, &mut den) };
    assert_eq!((num, den), (24, 1), "{name}: its rate");
    let mut rgba = vec![0u8; (width * height * 4) as usize];
    let read = asked
        .iter()
        .map(|&index| {
            // SAFETY: room for the whole frame.
            if unsafe { qa_video_decode_frame(handle, index, rgba.as_mut_ptr(), rgba.len() as i32) } != 1 {
                return Err(error());
            }
            let reds: f64 = rgba.chunks_exact(4).map(|pixel| f64::from(pixel[0])).sum();
            Ok((reds / f64::from(width * height) / (9.0 * 255.0 / 219.0)).round() as i64)
        })
        .collect();
    qa_video_decode_close(handle);
    (count, read)
}

/// Every frame in order and then out of it is its own picture, and there
/// are as many as there are pictures.
fn assert_each_is_itself(name: &str, movie: &[u8]) {
    let on: Vec<i64> = (0..PICTURES as i64).collect();
    let each = |asked: &[i64]| (PICTURES as i64, asked.iter().map(|&index| Ok(index)).collect::<Vec<_>>());
    assert_eq!(shows(name, movie, &JUMPS), each(&JUMPS), "{name}: after a jump");
    assert_eq!(shows(name, movie, &on), each(&on), "{name}: played on");
}

// A recorder's movie: every picture in a fragment, the index at the end
// saying the movie ends where that fragment starts — 83 ms into a second.
// ↩️A jump anywhere past that was 「the end」, asked of the reader again and
// 「the movie stopped answering」 from then on; and with no list it counted
// the two frames before its first picture, 26.
#[test]
fn a_movie_in_one_fragment_is_read_wherever_it_is_asked() {
    for (name, index) in [("indexed", true), ("unindexed", false)] {
        assert_each_is_itself(name, &relaid(&[], Laid::Fragment { index }));
        // How long an edit lasts is not said of a movie still being written.
        assert_each_is_itself(&format!("{name}-listed"), &relaid(&[(0, LATE)], Laid::Fragment { index }));
    }
}

// The same pictures in one table, under each list another program writes:
// none, one edit, and an empty edit before it — what ffmpeg writes copying a
// movie whose pictures start after its sound. ↩️The last counted 22, each
// frame the picture two after it.
#[test]
fn a_movie_is_its_pictures_whatever_its_list_says_before_them() {
    for (name, edits) in [
        ("as-it-was", &[(1000, LATE)][..]),
        ("no-list", &[]),
        ("from-the-media's-start", &[(1000, 0)]),
        ("an-empty-edit-first", &[(83, -1), (1000, LATE)]),
        ("a-long-empty-edit-first", &[(500, -1), (1000, LATE)]),
        ("an-edit-of-no-length", &[(0, LATE)]),
    ] {
        assert_each_is_itself(name, &relaid(edits, Laid::Plain));
    }
}

// A list that starts past the first picture cuts what is before it off —
// four pictures here, six frames of media.
#[test]
fn a_list_that_starts_later_still_cuts_the_pictures_before_it() {
    let (count, read) = shows("cut", &relaid(&[(833, LATE + 4 * 512)], Laid::Plain), &[0, 19, 7, 8]);
    assert_eq!((count, read), (20, [4, 23, 11, 12].map(Ok).to_vec()));
}

// 🗣️유저 2026-12-20 「mp4 임포트 … 되는지 안되는지」: H.264 of 4:2:2, 4:4:4 or
// ten bits opened, and every frame of it was then refused. It is refused as
// it is opened, its pictures named. ⚠️The pictures here are the ladder's
// own, their stream said to be of that profile: what Windows goes by.
#[test]
fn h264_pictures_windows_does_not_take_are_refused_by_name_as_the_movie_opens() {
    for (profile, said) in [(110, "H.264 4:2:0 10-bit"), (122, "H.264 4:2:2"), (244, "H.264 4:4:4")] {
        let mut movie = relaid(&[(1000, LATE)], Laid::Plain);
        // High, where it is written: the decoder's record, and the stream.
        let record = movie.windows(4).position(|kind| kind == b"avcC").expect("its record") + 5;
        let stream = record + movie[record..].windows(2).position(|bytes| bytes == [0x67, 100]).expect("its SPS") + 1;
        assert_eq!((movie[record], movie[stream]), (100, 100), "LIVENESS: High where it is looked for");
        (movie[record], movie[stream]) = (profile, profile);
        let (handle, _file) = opened(&format!("profile-{profile}"), &movie);
        assert_eq!(handle, 0, "{said}: it does not open");
        assert_eq!(error(), format!("no decoder on this device for this codec ({said} 'H264')"));
    }
}
