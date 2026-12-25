//! 🚨★**WHAT THIS CRATE ASKS OF A MOVIE BOX — ASKED IN ONE PLACE.** Where a
//! file's movie box is, a track by what its media says it is, a header's
//! time scale and length, and where a track's edit list says its media
//! starts: the export's edit list asks them of the movie the sink writer
//! finished (`export/edit_list.rs`), and Windows' and Android's readers of
//! a movie they open ([`Timing`]). ↩️The export's own until 2026-11-17,
//! when Windows' reader came to need them (card video-frame-count-two-past).
//!
//! ⚠️The sound decoder asks the same of a file it reads box by box (native/
//! audio `start.rs`: `first_sound`, `clock`, `edits`) — this
//! crate's are one reader with two callers. A third reader is the time to
//! make them one.

use std::ffi::CStr;
use std::ops::Range;

use media::iso_box::{self, Atom};
use media::span::Span;

use crate::decode::rate_to_fraction;

/// Where the movie box of a file of `length` bytes is — its first byte and
/// its size — its boxes' heads read through `read` (exactly as many bytes
/// as asked from where asked, or false). None where a head will not read
/// or a box does not fit before the movie box comes.
pub(crate) fn moov_in(length: u64, mut read: impl FnMut(u64, &mut [u8]) -> bool) -> Option<(u64, u64)> {
    let mut at = 0;
    loop {
        let mut head = [0u8; 16];
        let have = (length.checked_sub(at)?).min(16) as usize;
        if !read(at, &mut head[..have]) {
            return None;
        }
        let head = iso_box::head(&head[..have])?;
        let size = head.size_in(length - at)?;
        if &head.kind == b"moov" {
            return Some((at, size));
        }
        at += size;
    }
}

/// The largest movie box read whole ([`moov_read`]). A box that says it is
/// larger is not read: it is the memory, not the movie, that it would
/// cost. ⚠️Estimated, not measured: three hours at 60 a second keep their
/// tables in tens of MiB.
const MOVIE_BOX_READ: u64 = 256 << 20;

/// The movie at `path` — or in `span` of it, plain or framed — to be read
/// box by box.
pub(crate) fn movie_at(path: &CStr, span: Option<(i64, i64, bool)>) -> Option<Span> {
    match span {
        Some((offset, length, framed)) => Span::open(path, offset, length, framed),
        None => {
            let length = std::fs::metadata(media::path::file(path)?).ok()?.len();
            Span::open(path, 0, i64::try_from(length).ok()?, false)
        }
    }
}

/// `movie`'s movie box, whole — None where it has none, or one larger than
/// [`MOVIE_BOX_READ`]. Read for when the pictures are shown ([`Timing`])
/// and by ProRes's reader for all it says of them
/// (`decode/prores/movie.rs`).
pub(crate) fn moov_read(movie: &mut Span) -> Option<Vec<u8>> {
    let read_at = |movie: &mut Span, at: u64, out: &mut [u8]| movie.read(at as i64, out) == Some(out.len());
    let (at, size) = moov_in(movie.size() as u64, |at, head| read_at(movie, at, head))?;
    if size > MOVIE_BOX_READ {
        return None;
    }
    let mut moov = vec![0u8; size as usize];
    read_at(movie, at, &mut moov).then_some(moov)
}

/// The first track of `movie` whose media says it is `handler` — its
/// `hdlr`'s handler: `soun` for sound, `vide` for pictures.
///
/// ⚠️The sound decoder asks the same of a file it reads box by box
/// (native/audio `start.rs`, `first_sound`). Two readers — a third is the
/// time to make them one.
pub(crate) fn track(moov: &[u8], movie: &Atom, handler: &[u8; 4]) -> Option<Atom> {
    iso_box::atoms(moov, movie.body, movie.end).filter(|atom| &atom.kind == b"trak").find(|trak| {
        iso_box::find(moov, trak.body, trak.end, &[b"mdia", b"hdlr"])
            .is_some_and(|hdlr| hdlr.end - hdlr.body >= 12 && &moov[hdlr.body + 8..hdlr.body + 12] == handler)
    })
}

/// Where a movie's (`mvhd`), a track's (`tkhd`) or a media's (`mdhd`)
/// header says how long it runs: after its version and flags, its two dates
/// — 64 bits each in version 1, as the length is — and one thing more: a
/// movie's or a media's time scale, a track's id and the reserved word
/// after it.
///
/// ⚠️The sound decoder reads the time scale off the same layout
/// (native/audio `start.rs`, `clock`). Two readers — a third is the
/// time to make them one.
pub(crate) fn length_field(bytes: &[u8], header: &Atom) -> Option<Range<usize>> {
    let wide = *bytes.get(header.body)? == 1;
    let (dates, width) = if wide { (16, 8) } else { (8, 4) };
    let more = if &header.kind == b"tkhd" { 8 } else { 4 };
    let at = header.body + 4 + dates + more;
    (at + width <= header.end).then_some(at..at + width)
}

/// A movie's or a media's time scale: the word before its length. None for
/// a scale of 0, which counts nothing.
pub(crate) fn scale(bytes: &[u8], header: &Atom) -> Option<u32> {
    let length = length_field(bytes, header)?;
    let scale = u32::from_be_bytes(bytes[length.start - 4..length.start].try_into().ok()?);
    (scale > 0).then_some(scale)
}

// Windows' edit list reads it (export/edit_list.rs); ProRes's reader on
// Android does not.
#[cfg_attr(not(any(windows, test)), allow(dead_code))]
pub(crate) fn length(bytes: &[u8], header: &Atom) -> Option<u64> {
    let field = &bytes[length_field(bytes, header)?];
    let mut wide = [0u8; 8];
    wide[8 - field.len()..].copy_from_slice(field);
    Some(u64::from_be_bytes(wide))
}

/// One edit of a track's list.
pub(crate) struct Edit {
    /// How long it lasts, in ticks of the movie's scale — 0 where the movie
    /// does not say, as one written in fragments does not.
    pub(crate) lasts: u64,
    /// Where in the media it starts, in ticks of the media's own scale: -1
    /// for an empty one.
    pub(crate) starts: i64,
}

/// The edits of `trak`'s list, in order — none where it has no list.
pub(crate) fn edits(moov: &[u8], trak: &Atom) -> Vec<Edit> {
    let list = iso_box::find(moov, trak.body, trak.end, &[b"edts", b"elst"]).map(|elst| &moov[elst.body..elst.end]);
    let Some((list, count)) = list.and_then(|list| Some((list, list.get(4..8)?))) else { return Vec::new() };
    let wide = list[0] == 1;
    let entry = if wide { 20 } else { 12 };
    let count = count.iter().fold(0, |count, &byte| count << 8 | usize::from(byte));
    let edit = |index: usize| {
        let edit = list.get(8 + index * entry..8 + (index + 1) * entry)?;
        let word = |at: usize| edit[at..at + 4].iter().fold(0u32, |word, &byte| word << 8 | u32::from(byte));
        let long = |at: usize| u64::from(word(at)) << 32 | u64::from(word(at + 4));
        Some(if wide {
            Edit { lasts: long(0), starts: long(8) as i64 }
        } else {
            Edit { lasts: u64::from(word(0)), starts: i64::from(word(4) as i32) }
        })
    };
    (0..count).map_while(edit).collect()
}

/// Where `trak`'s edit list says its media starts: the media time of its
/// first edit that plays media, in ticks of the media's own scale. None
/// where it has no list, or no edit of it plays media.
///
/// A leading empty edit (media time -1) holds the track back on the
/// movie's timeline — where it is PLACED, not where it starts — and is
/// passed over: the pictures are counted from their first. The sound decoder
/// counts how much later than them its sound comes in (native/audio
/// `start.rs`, `late_by`).
///
/// ⚠️The sound decoder reads the same of its track's list (native/audio
/// `start.rs`, `edits`). Two readers — a third is the time to make
/// them one.
///
/// 🔬A movie x264 wrote with its B-frames stores its first picture two
/// frames into its media, and ffmpeg's list takes them off (11-17,
/// `test/fixtures/ladder_two_frames_late.mp4`: 1024 of 12288 at 24).
#[cfg_attr(not(any(windows, target_os = "android", test)), allow(dead_code))]
pub(crate) fn media_start(moov: &[u8], trak: &Atom) -> Option<i64> {
    edits(moov, trak).iter().map(|edit| edit.starts).find(|&starts| starts >= 0)
}

pub(crate) fn u32_at(bytes: &[u8], at: usize) -> Option<u32> {
    Some(u32::from_be_bytes(bytes.get(at..at + 4)?.try_into().ok()?))
}

/// A full box's entries, after its version, flags and count — `width`
/// bytes each, as many as it counts and no more than it holds.
pub(crate) fn entries(bytes: &[u8], table: &Atom, skip: usize, width: usize) -> Option<(usize, Range<usize>)> {
    let count = u32_at(bytes, table.body + 4 + skip)? as usize;
    let from = table.body + 8 + skip;
    let to = from.checked_add(count.checked_mul(width)?)?;
    (to <= table.end).then_some((count, from..to))
}

/// The time table's runs: how many samples, and how long each lasts — a run
/// of none left out, so that the last run is the last picture's.
pub(crate) fn times(bytes: &[u8], stts: &Atom) -> Option<Vec<(u32, u32)>> {
    let (_, at) = entries(bytes, stts, 0, 8)?;
    let runs = bytes[at].chunks_exact(8).map(|run| Some((u32_at(run, 0)?, u32_at(run, 4)?)));
    runs.filter(|run| !matches!(run, Some((0, _)))).collect()
}

/// How long most of the pictures of a time table's runs last: no more than
/// half of them less, nor more. None of one picture, or of none that lasts.
fn most_last(times: &[(u32, u32)]) -> Option<u32> {
    let mut lasting: Vec<(u32, u32)> = times.iter().copied().filter(|run| run.1 > 0).collect();
    lasting.sort_unstable_by_key(|run| run.1);
    let pictures: u64 = lasting.iter().map(|run| u64::from(run.0)).sum();
    let mut before = 0;
    let half = lasting.iter().find(|run| {
        before += u64::from(run.0);
        before * 2 >= pictures
    });
    half.filter(|_| pictures > 1).map(|run| run.1)
}

/// The rate pictures of a time table's runs are shown at: the media's
/// `scale` over how long one lasts — 24000/1001 for 23.976. None of one
/// picture, or of none that lasts.
///
/// 🚨**A RATE A FILE SAYS ROUNDED IS THE ONE IT ROUNDED** ([`standard`]).
/// Windows' own writer — this app's exports, on Windows — says 23.976 as a
/// scale of 23976 and pictures of 1000 (🔬2026-12-25; 29970 and 59940 for
/// the other two). ↩️Read as it stands for a day, that is a millionth
/// slower than 24000/1001: a project at that rate asked every picture a
/// hair before it came and was shown the one before it, the whole movie
/// through, and laid it a frame longer than it is.
///
/// 🚨**A PICTURE HELD IS NOT A SLOWER MOVIE.** How long one lasts is what
/// those lasting about as long as [`most_last`] do last between them — more
/// than half that, and less than one and a half times it. ↩️Windows and Android
/// divided how many there are by how long they run: twenty-four at 24, one
/// of them held a second, were 12.25 a second, and every other picture was
/// never shown (🔬2026-12-25, card a-movie-whose-last-picture-is-held-loses-
/// pictures). Between them, for a phone times its pictures one by one, a
/// hair longer and shorter in turn: the length any one of them has is not
/// their rate.
pub(crate) fn rate_of(scale: u32, times: &[(u32, u32)]) -> Option<(i32, i32)> {
    let most = u64::from(most_last(times)?);
    let about = || times.iter().filter(|run| (most + 1..most * 3).contains(&(u64::from(run.1) * 2)));
    let (per_second, lasts) = (f64::from(scale), most as f64);
    let pictures = about().map(|run| f64::from(run.0)).sum::<f64>();
    let ticks = about().map(|run| f64::from(run.0) * f64::from(run.1)).sum::<f64>();
    let said = pictures * per_second / ticks;
    let one_length = about().all(|run| u64::from(run.1) == most);
    // Its pictures' times are whole ticks, so that what lasts between two of
    // them is said within one — once, once more for the last one's own
    // length, and once for each picture held between them. Past one, some
    // picture's length says so.
    let held = times.iter().map(|run| f64::from(run.0)).sum::<f64>() - pictures;
    let within = if one_length { 1.0 } else { held + 2.0 };
    let rounded = standard(said, |rate| {
        // Or the ticks a second are the whole number, and no picture's
        // length is.
        (pictures * per_second / rate - ticks).abs() < within || one_length && (rate * lasts - per_second).abs() <= 0.5
    });
    if rounded.is_some() {
        return rounded;
    }
    if !one_length {
        return Some(rate_to_fraction(said));
    }
    let (mut a, mut b) = (u64::from(scale), most);
    while b != 0 {
        (a, b) = (b, a % b);
    }
    Some((i32::try_from(u64::from(scale) / a).ok()?, i32::try_from(most / a).ok()?))
}

/// The rate movies are made at that a file's `said` rounds — a whole number
/// a second, or one over 1.001 — by whether it `fits` what the file says;
/// of two that do, the nearer. None past a thousand a second.
fn standard(said: f64, fits: impl Fn(f64) -> bool) -> Option<(i32, i32)> {
    if said > 1000.0 {
        return None;
    }
    let whole = (said.round() as i32, 1);
    let pulled = ((said * 1.001).round() as i32 * 1000, 1001);
    let of = |(num, den): (i32, i32)| f64::from(num) / f64::from(den);
    let off = |rate: &(i32, i32)| (of(*rate) - said).abs();
    let fitting = [whole, pulled].into_iter().filter(|rate| rate.0 > 0 && fits(of(*rate)));
    fitting.min_by(|a, b| off(a).total_cmp(&off(b)))
}

/// What a movie's box says of when its pictures are shown — read of the
/// file itself, for what an OS's own reader does not hand on.
pub(crate) struct Timing {
    /// The media's ticks a second.
    scale: u32,
    /// The movie's, which its edits' lengths are in; None where its header
    /// does not read.
    movie_scale: Option<u32>,
    /// The time table's runs ([`times`]) — none in a movie in fragments.
    times: Vec<(u32, u32)>,
    /// Its edit, where its list is that one alone and says how long it
    /// lasts — what nearly every movie with a list has. ⚠️One lasting 0, as
    /// a movie in fragments says it, says nothing here.
    edit: Option<Edit>,
}

impl Timing {
    /// Of the movie at `path`, or in `span` of it — None where it is not an
    /// ISO or QuickTime movie, or its box does not read.
    #[cfg(any(windows, target_os = "android", target_vendor = "apple"))]
    pub(crate) fn of(path: &CStr, span: Option<(i64, i64, bool)>) -> Option<Timing> {
        Timing::said(&moov_read(&mut movie_at(path, span)?)?)
    }

    /// What the movie box `moov` says.
    pub(crate) fn said(moov: &[u8]) -> Option<Timing> {
        let whole = iso_box::atom(moov, 0, moov.len())?;
        let trak = track(moov, &whole, b"vide")?;
        let of_the_media = |path: &[&[u8; 4]]| iso_box::find(moov, trak.body, trak.end, path);
        let mut list = edits(moov, &trak);
        Some(Timing {
            scale: scale(moov, &of_the_media(&[b"mdia", b"mdhd"])?)?,
            movie_scale: iso_box::find(moov, whole.body, whole.end, &[b"mvhd"]).and_then(|mvhd| scale(moov, &mvhd)),
            times: of_the_media(&[b"mdia", b"minf", b"stbl", b"stts"])
                .and_then(|stts| times(moov, &stts))
                .unwrap_or_default(),
            edit: if list.len() == 1 { list.pop().filter(|edit| edit.lasts != 0) } else { None },
        })
    }

    /// Where its one edit says its media starts, in ticks of `per_second`.
    #[cfg_attr(not(any(windows, test)), allow(dead_code))]
    pub(crate) fn starts(&self, per_second: i64) -> Option<i64> {
        ticks_of(self.edit.as_ref()?.starts.into(), self.scale, per_second)
    }

    /// How long its one edit says is shown, in ticks of `per_second`.
    #[cfg_attr(not(any(windows, target_os = "android", test)), allow(dead_code))]
    pub(crate) fn lasts(&self, per_second: i64) -> Option<i64> {
        ticks_of(self.edit.as_ref()?.lasts.into(), self.movie_scale?, per_second)
    }

    /// How long the last picture stored lasts, in ticks of `per_second` —
    /// where it is held: for half as long again as most last, or more.
    #[cfg_attr(not(any(windows, target_os = "android", test)), allow(dead_code))]
    pub(crate) fn last_held(&self, per_second: i64) -> Option<i64> {
        let lasts = self.times.last()?.1;
        let held = most_last(&self.times).is_none_or(|most| u64::from(lasts) * 2 >= u64::from(most) * 3);
        if held { ticks_of(lasts.into(), self.scale, per_second) } else { None }
    }

    /// The rate its pictures are shown at ([`rate_of`]).
    pub(crate) fn rate(&self) -> Option<(i32, i32)> {
        rate_of(self.scale, &self.times)
    }
}

/// `ticks` of `scale` a second in ticks of `per_second`, to the nearest.
fn ticks_of(ticks: i128, scale: u32, per_second: i64) -> Option<i64> {
    let ticks = ticks * i128::from(per_second);
    i64::try_from((ticks + i128::from(scale / 2)).div_euclid(i128::from(scale))).ok()
}

/// A file of this checkout's own test fixtures.
#[cfg(test)]
pub(crate) fn fixture(name: &str) -> Vec<u8> {
    let crate_dir = std::env::var("CARGO_MANIFEST_DIR").expect("cargo runs the test");
    let path = std::path::PathBuf::from(crate_dir).join("../../../../../test/fixtures").join(name);
    std::fs::read(&path).unwrap_or_else(|why| panic!("{}: {why}", path.display()))
}

/// The movie box of `movie`, whole — found as a file's is ([`moov_in`]).
#[cfg(test)]
pub(crate) fn moov_of(movie: &[u8]) -> &[u8] {
    let (at, size) = moov_in(movie.len() as u64, |at, head| {
        let at = at as usize;
        movie.get(at..at + head.len()).map(|bytes| head.copy_from_slice(bytes)).is_some()
    })
    .expect("a movie box");
    &movie[at as usize..(at + size) as usize]
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Where `movie`'s pictures start, as their media's ticks and scale.
    fn pictures_start(movie: &[u8]) -> Option<(i64, u32)> {
        let moov = moov_of(movie);
        let box_of_it = iso_box::atom(moov, 0, moov.len())?;
        let trak = track(moov, &box_of_it, b"vide")?;
        let mdhd = iso_box::find(moov, trak.body, trak.end, &[b"mdia", b"mdhd"])?;
        Some((media_start(moov, &trak)?, scale(moov, &mdhd)?))
    }

    #[test]
    fn a_list_that_takes_two_frames_off_says_its_media_starts_there() {
        assert_eq!(pictures_start(&fixture("ladder_two_frames_late.mp4")), Some((1024, 12288)));
    }

    #[test]
    fn a_box_says_when_its_pictures_are_shown() {
        let ladder = Timing::said(moov_of(&fixture("ladder_two_frames_late.mp4"))).expect("its timing");
        assert_eq!(ladder.starts(12288), Some(1024), "in the media's own ticks");
        assert_eq!(ladder.starts(1_000_000), Some(83_333), "in µs");
        assert_eq!(ladder.lasts(1_000_000), Some(1_000_000));
        assert_eq!(ladder.last_held(12288), None, "as long as the others");
        assert_eq!(ladder.rate(), Some((24, 1)));
        // The sink writer's: no list on its pictures.
        let tone = Timing::said(moov_of(&fixture("tone_with_video.mp4"))).expect("its timing");
        assert_eq!((tone.starts(24000), tone.lasts(24000)), (None, None));
        assert_eq!((tone.last_held(24000), tone.rate()), (None, Some((24, 1))));
    }

    #[test]
    fn only_a_list_of_one_edit_that_says_how_long_it_lasts_is_taken() {
        // The ladder's own list is one edit: a second, its length, its start.
        let mut movie = fixture("ladder_two_frames_late.mp4");
        let list = movie.windows(4).position(|kind| kind == b"elst").expect("its list") + 4;
        let said = |movie: &[u8]| {
            let timing = Timing::said(moov_of(movie)).expect("its timing");
            (timing.starts(12288), timing.lasts(1000))
        };
        assert_eq!(said(&movie), (Some(1024), Some(1000)), "LIVENESS: as it is");
        movie[list + 8..list + 12].copy_from_slice(&0u32.to_be_bytes());
        assert_eq!(said(&movie), (None, None), "one that does not say how long");
        movie[list + 8..list + 12].copy_from_slice(&1000u32.to_be_bytes());
        movie[list + 4..list + 8].copy_from_slice(&0u32.to_be_bytes());
        assert_eq!(said(&movie), (None, None), "a list of none");
    }

    #[test]
    fn a_last_picture_is_held_where_it_lasts_half_as_long_again_as_most() {
        let held = |times: &[(u32, u32)]| {
            Timing { scale: 12288, movie_scale: None, times: times.to_vec(), edit: None }.last_held(1_000_000)
        };
        assert_eq!(held(&[(23, 512), (1, 12288)]), Some(1_000_000));
        assert_eq!(held(&[(23, 512), (1, 768)]), Some(62_500), "half as long again");
        assert_eq!(held(&[(23, 512), (1, 767)]), None, "a hair less");
        assert_eq!(held(&[(23, 512), (1, 1)]), None, "cut short");
        assert_eq!(held(&[(8, 512), (1, 12288), (15, 512)]), None, "one before it held");
        assert_eq!(held(&[(1, 512)]), Some(41_667), "one picture, to the nearest");
        assert_eq!(held(&[]), None, "a movie in fragments");
    }

    #[test]
    fn a_rate_is_how_long_most_pictures_last() {
        assert_eq!(rate_of(24000, &[(120, 1001)]), Some((24000, 1001)));
        assert_eq!(rate_of(12288, &[(60, 512), (60, 512)]), Some((24, 1)), "one length in two runs");
        assert_eq!(rate_of(12288, &[(119, 512), (1, 12288)]), Some((24, 1)), "the last held");
        assert_eq!(rate_of(12288, &[(8, 512), (1, 12288), (15, 512)]), Some((24, 1)), "one in the middle held");
        assert_eq!(rate_of(12288, &[(40, 512), (30, 1024), (29, 5120)]), Some((12, 1)), "most of them two frames long");
        assert_eq!(rate_of(12288, &[(1, 512), (1, 9999)]), Some((24, 1)), "two pictures, the last held");
        assert_eq!(rate_of(12288, &[(50, 512), (49, 256)]), Some((24, 1)), "half as long is not about as long");
        assert_eq!(rate_of(12288, &[(50, 512), (49, 768)]), Some((24, 1)), "nor half as long again");
        // A phone's, or a container that counts in thousandths: between them.
        assert_eq!(rate_of(1000, &[(1, 41), (2, 42), (1, 41), (2, 42)]), Some((24, 1)));
        assert_eq!(rate_of(90000, &[(20, 2990), (20, 3010), (20, 3000)]), Some((30, 1)));
        assert_eq!(rate_of(90000, &[(20, 2993), (1, 90000), (20, 3013), (20, 3003)]), Some((30000, 1001)));
        assert_eq!(rate_of(u32::MAX, &[(9, 1)]), None, "more than a rate holds");
        assert_eq!(rate_of(2_000_000_000, &[(9, 1)]), Some((2_000_000_000, 1)), "no rate a movie is made at");
        // Neither: as the file says it.
        assert_eq!(rate_of(12800, &[(9, 1024)]), Some((25, 2)), "12.5");
        assert_eq!(rate_of(1000, &[(90, 400)]), Some((5, 2)), "2.5");
        assert_eq!(rate_of(1000, &[(10, 60), (10, 61)]), Some((16545, 1001)), "none it is made at");
        assert_eq!(rate_of(1000, &[(1, 10_000)]), None, "one picture has no rate");
        assert_eq!(rate_of(1000, &[]), None, "a movie in fragments");
        assert_eq!(rate_of(1000, &[(5, 0)]), None, "no length");
    }

    /// The runs of `count` pictures at `rate`, their times whole ticks of
    /// `scale` — cut down to one, or the nearest.
    fn table(scale: i64, (num, den): (i64, i64), count: i64, nearest: bool) -> Vec<(u32, u32)> {
        let half = if nearest { num / 2 } else { 0 };
        let at = |picture: i64| (picture * scale * den + half) / num;
        (0..count).map(|picture| (1, (at(picture + 1) - at(picture)) as u32)).collect()
    }

    const MADE_AT: [(i64, i64); 9] =
        [(24, 1), (25, 1), (30, 1), (50, 1), (60, 1), (12, 1), (24000, 1001), (30000, 1001), (60000, 1001)];

    #[test]
    fn a_rate_said_rounded_is_the_one_it_rounded() {
        // As Windows' own writer says them, of two pictures and of hours.
        for (scale, rate) in [(23976, (24000, 1001)), (29970, (30000, 1001)), (59940, (60000, 1001))] {
            for count in [2, 8, 7200, 1_000_000] {
                assert_eq!(rate_of(scale, &[(count, 1000)]), Some(rate), "{count} at {scale}/1000");
            }
        }
        assert_eq!(rate_of(2398, &[(50, 100)]), Some((24000, 1001)), "23.98");
        assert_eq!(rate_of(2397, &[(50, 100)]), Some((2397, 100)), "past what 23.976 rounds to");

        // In whole ticks too few to say them: a thousand a second, and the
        // ones a rate is no whole count of.
        for scale in [1000, 600, 12288, 90000, 10_000_000] {
            for (rate, nearest) in MADE_AT.into_iter().flat_map(|rate| [(rate, false), (rate, true)]) {
                // Long enough that 24 and 24/1.001 are told apart by it.
                let told_apart = 3000 * rate.0 / (scale * rate.1) + 2;
                for count in [told_apart, 240, 7200].into_iter().filter(|&count| count >= told_apart) {
                    let times = table(scale, rate, count, nearest);
                    let (num, den) = rate_of(scale as u32, &times).expect("a rate");
                    assert_eq!((i64::from(num), i64::from(den)), rate, "{count} pictures in {scale}ths, nearest: {nearest}");
                }
            }
        }
    }

    #[test]
    fn a_rate_said_in_whole_ticks_is_told_past_a_picture_held() {
        for (rate, held_at) in MADE_AT.into_iter().flat_map(|rate| [(rate, 0), (rate, 100), (rate, 239)]) {
            let mut times = table(1000, rate, 240, false);
            times[held_at].1 += 5000;
            let (num, den) = rate_of(1000, &times).expect("a rate");
            assert_eq!((i64::from(num), i64::from(den)), rate, "picture {held_at} held");
        }
        // Each held takes its own rounding off the rest: these, all short.
        let mut times = table(1000, (24, 1), 240, false);
        for held_at in [0, 3, 6, 9, 12] {
            assert_eq!(times[held_at].1, 41, "⛔premise: of 41 and two thirds");
            times[held_at].1 += 5000;
        }
        assert_eq!(rate_of(1000, &times), Some((24, 1)), "five held");
    }

    // The sink writer's movie has no list on its pictures; its sound's is
    // not theirs.
    #[test]
    fn pictures_with_no_list_say_nothing() {
        assert_eq!(pictures_start(&fixture("tone_with_video.mp4")), None);
    }

    #[test]
    fn a_leading_empty_edit_is_passed_over_and_a_wide_list_is_read() {
        // A movie box of one picture track: its media's header (version 0,
        // scale 600) and a version-1 list — an empty edit, then one from 90.
        fn boxed(kind: &[u8; 4], body: &[u8]) -> Vec<u8> {
            [&((8 + body.len()) as u32).to_be_bytes()[..], kind, body].concat()
        }
        let hdlr = boxed(b"hdlr", &[[0u8; 8].as_slice(), b"vide", &[0; 12]].concat());
        let mdhd = boxed(b"mdhd", &[[0u8; 12].as_slice(), &600u32.to_be_bytes(), &[0; 8]].concat());
        let edits: Vec<u8> = [-1i64, 90]
            .iter()
            .flat_map(|time| [&48u64.to_be_bytes()[..], &time.to_be_bytes(), &[0, 1, 0, 0]].concat())
            .collect();
        let elst = boxed(b"elst", &[[1u8, 0, 0, 0].as_slice(), &2u32.to_be_bytes(), &edits].concat());
        let trak = boxed(b"trak", &[boxed(b"edts", &elst), boxed(b"mdia", &[hdlr, mdhd].concat())].concat());
        let moov = boxed(b"moov", &trak);
        assert_eq!(pictures_start(&moov), Some((90, 600)));
    }
}
