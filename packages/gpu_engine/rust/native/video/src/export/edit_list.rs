//! 🚨★**THE EXPORT'S SOUND SAYS WHERE IT STARTS** (유저 2026-11-10, board
//! an-mp4-reopened-loses-its-first-9-ms-of-sound-Q2: 「ffmpeg처럼」).
//!
//! An AAC encoder cannot code the first samples it is handed whole, so a
//! writer hands it a frame to spend first — 1,024 samples — and says in the
//! movie that the sound starts after it: an edit list on the sound track
//! (`edts` · `elst`), as ffmpeg writes it — `test/fixtures/tone.m4a` is the
//! shape. Media Foundation's sink writer does neither and cannot be asked
//! to, so the frame goes in as sound (`windows.rs`) and the list is written
//! here, into the movie the sink has finished.
//!
//! And beside the list, on the same track, the roll group ffmpeg writes
//! (`sgpd` · `sbgp`): every sample comes out whole once the one before it
//! was decoded (ISO/IEC 14496-12, 10.1). 🚨**WITHOUT IT AFTER EFFECTS TAKES
//! THE FRAME OFF TWICE** — by itself, where a movie's AAC has no roll group,
//! and again as the list says: the sound came 1,024 samples early and lost
//! its first 21 ms (관제 2026-12-19, After Effects 2027, card
//! an-mp4s-sound-comes-21-ms-early-in-after-effects; copies of one file
//! with one box changed at a time). ↩️Left out till then as the decoder's
//! to know and not the list's, this engine's reader asking the list alone
//! (native/audio `start.rs`) — as it still does.
use std::fs::OpenOptions;
use std::io::{Read, Seek, SeekFrom, Write};
use std::path::Path;

use media::iso_box::{self, Atom};

use crate::movie_box::{self, length, length_field, scale, track};

/// Writes into the movie at `path` that its sound starts `lead` frames in
/// and plays `kept` frames from there — frames at `rate`. None, and nothing
/// written, where the movie is not as its writer lays one: no sound in it,
/// or one that says where it starts already.
pub(super) fn mark_the_lead(path: &Path, rate: i64, lead: i64, kept: i64) -> Option<()> {
    let mut file = OpenOptions::new().read(true).write(true).open(path).ok()?;
    let length = file.metadata().ok()?.len();
    let (at, size) = movie_box::moov_in(length, |at, head| {
        file.seek(SeekFrom::Start(at)).is_ok() && file.read_exact(head).is_ok()
    })?;
    let mut moov = vec![0u8; usize::try_from(size).ok()?];
    file.seek(SeekFrom::Start(at)).ok()?;
    file.read_exact(&mut moov).ok()?;
    let marked = marked(&moov, rate, lead, kept)?;
    // ⛔A movie box grows where it stands only if it closes the file: the
    // sample tables say where each chunk is from the file's start (`stco` ·
    // `co64`), and one before the samples would push every one of them. So
    // the sink writer's, which does (`ftyp` · `uuid` · `mdat` · `moov`,
    // measured 2026-11-10), is written over; and AMediaMuxer's, which it
    // keeps a place for before the samples (`ftyp` · `moov` · `free` ·
    // `mdat`, measured 2026-12-19), goes to the end, and where it stood is
    // free space — told last, so that the movie has one all along.
    let last = at + size == length;
    file.seek(SeekFrom::Start(if last { at } else { length })).ok()?;
    file.write_all(&marked).ok()?;
    if !last {
        file.seek(SeekFrom::Start(at + 4)).ok()?;
        file.write_all(b"free").ok()?;
    }
    Some(())
}

/// `moov` — a whole movie box — with an edit list on its sound track that
/// takes `lead` frames off its front and plays `kept` — frames at `rate` —
/// and the track and the movie as long as that makes them (ISO/IEC
/// 14496-12, 8.3.2: a track with a list is as long as its edits; 8.2.2: a
/// movie as its longest track), and the roll group of its samples. None
/// where it has no sound track, the track has a list or a group of samples
/// already, or a header is not there to read and write.
fn marked(moov: &[u8], rate: i64, lead: i64, kept: i64) -> Option<Vec<u8>> {
    let movie = iso_box::atom(moov, 0, moov.len())?;
    let trak = track(moov, &movie, b"soun")?;
    let inside = |from: &Atom, kind: &[u8; 4]| iso_box::find(moov, from.body, from.end, &[kind]);
    if inside(&trak, b"edts").is_some() {
        return None;
    }
    let tkhd = inside(&trak, b"tkhd")?;
    let mdia = inside(&trak, b"mdia")?;
    let minf = inside(&mdia, b"minf")?;
    let stbl = inside(&minf, b"stbl")?;
    if inside(&stbl, b"sgpd").is_some() || inside(&stbl, b"sbgp").is_some() {
        return None;
    }
    let movie_scale = scale(moov, &inside(&movie, b"mvhd")?)?;
    let media_scale = scale(moov, &inside(&mdia, b"mdhd")?)?;
    let played = ticks(kept, movie_scale, rate)?;
    let list = edit(played, ticks(lead, media_scale, rate)?);
    let group = roll(samples(moov, &inside(&stbl, b"stsz")?)?);
    // Each where ffmpeg puts it: the list straight after the track's
    // header, the group at the end of its sample table.
    let mut out = Vec::with_capacity(moov.len() + list.len() + group.len());
    out.extend_from_slice(&moov[..tkhd.end]);
    out.extend_from_slice(&list);
    out.extend_from_slice(&moov[tkhd.end..stbl.end]);
    out.extend_from_slice(&group);
    out.extend_from_slice(&moov[stbl.end..]);
    // The movie, the track and its header start before the list, so they
    // stand where they stood, and the boxes the group is in stand a list
    // further; the rest is found again.
    let (listed, grouped) = (list.len(), group.len() as u64);
    for (at, by) in [
        (movie.at, listed as u64 + grouped),
        (trak.at, listed as u64 + grouped),
        (mdia.at + listed, grouped),
        (minf.at + listed, grouped),
        (stbl.at + listed, grouped),
    ] {
        iso_box::grow(&mut out, at, by)?;
    }
    set_length(&mut out, &tkhd, played)?;
    let movie = iso_box::atom(&out, 0, out.len())?;
    let longest = iso_box::atoms(&out, movie.body, movie.end)
        .filter(|atom| &atom.kind == b"trak")
        .filter_map(|trak| length(&out, &iso_box::find(&out, trak.body, trak.end, &[b"tkhd"])?))
        .max()?;
    let mvhd = iso_box::find(&out, movie.body, movie.end, &[b"mvhd"])?;
    set_length(&mut out, &mvhd, longest)?;
    Some(out)
}

/// How many samples the size table `stsz` counts (8.7.3.2: after its
/// version, its flags and the one size for all).
fn samples(moov: &[u8], stsz: &Atom) -> Option<u32> {
    let count = moov.get(stsz.body + 8..stsz.body + 12)?;
    Some(u32::from_be_bytes(count.try_into().ok()?))
}

/// None where the header's field is too narrow to say `ticks`.
fn set_length(bytes: &mut [u8], header: &Atom, ticks: u64) -> Option<()> {
    let field = length_field(bytes, header)?;
    let wide = ticks.to_be_bytes();
    let (over, said) = wide.split_at(8 - field.len());
    if over.iter().any(|&byte| byte != 0) {
        return None;
    }
    bytes[field].copy_from_slice(said);
    Some(())
}

/// `frames` at `rate` as ticks of `scale`, to the nearest tick — as the
/// reader turns them back, to the nearest frame. The sink writer's scales,
/// the movie's and the sound's, are the sound's own rate (measured
/// 2026-11-10), where a tick is a frame.
fn ticks(frames: i64, scale: u32, rate: i64) -> Option<u64> {
    if frames < 0 || rate <= 0 {
        return None;
    }
    u64::try_from(frames.checked_mul(i64::from(scale))?.checked_add(rate / 2)? / rate).ok()
}

/// A box of `kind` holding `parts`, one after another.
fn boxed(kind: &[u8; 4], parts: &[&[u8]]) -> Vec<u8> {
    let size = 8 + parts.iter().map(|part| part.len()).sum::<usize>();
    let mut out = Vec::with_capacity(size);
    out.extend_from_slice(&(size as u32).to_be_bytes());
    out.extend_from_slice(kind);
    for part in parts {
        out.extend_from_slice(part);
    }
    out
}

/// The edit box (`edts`) of one edit: `played` ticks of the movie's scale,
/// from `lead` ticks of the media's in, at the media's own speed. In 32
/// bits — version 0, as ffmpeg writes it — where the length fits them, in
/// 64 where it does not (24 hours of sound at 48 kHz).
fn edit(played: u64, lead: u64) -> Vec<u8> {
    const ONE_EDIT: [u8; 4] = [0, 0, 0, 1];
    const OWN_SPEED: [u8; 4] = [0, 1, 0, 0];
    let narrow = u32::try_from(played).ok().zip(i32::try_from(lead).ok());
    let (version, times) = match narrow {
        Some((played, lead)) => (0u8, [played.to_be_bytes(), lead.to_be_bytes()].concat()),
        None => (1, [played.to_be_bytes(), lead.to_be_bytes()].concat()),
    };
    boxed(b"edts", &[&boxed(b"elst", &[&[version, 0, 0, 0], &ONE_EDIT, &times, &OWN_SPEED])])
}

/// The roll group (`sgpd` · `sbgp`) of a track of `samples`, as ffmpeg
/// writes it of AAC: one group, its roll distance one sample back, and all
/// of them in it.
fn roll(samples: u32) -> Vec<u8> {
    const ONE: [u8; 4] = [0, 0, 0, 1];
    const TWO_BYTES: [u8; 4] = [0, 0, 0, 2];
    const ONE_BACK: [u8; 2] = (-1i16).to_be_bytes();
    let described = boxed(b"sgpd", &[&[1, 0, 0, 0], b"roll", &TWO_BYTES, &ONE, &ONE_BACK]);
    let all = boxed(b"sbgp", &[&[0; 4], b"roll", &ONE, &samples.to_be_bytes(), &ONE]);
    [described, all].concat()
}

#[cfg(test)]
mod tests {
    use oracle::TempFile;

    use super::*;
    use crate::movie_box::{fixture, moov_of};

    /// The tracks of `moov`, a whole movie box, in its order.
    fn tracks(moov: &[u8]) -> Vec<Atom> {
        let movie = iso_box::atom(moov, 0, moov.len()).expect("a movie box");
        iso_box::atoms(moov, movie.body, movie.end).filter(|atom| &atom.kind == b"trak").collect()
    }

    /// The edit list's body under `trak`: its version and flags, its count
    /// and its edits.
    fn list<'a>(moov: &'a [u8], trak: &Atom) -> Option<&'a [u8]> {
        iso_box::find(moov, trak.body, trak.end, &[b"edts", b"elst"]).map(|elst| &moov[elst.body..elst.end])
    }

    /// What the two boxes of a roll group say under `trak`, one after the
    /// other as they lie.
    fn group(moov: &[u8], trak: &Atom) -> Option<Vec<u8>> {
        let stbl = iso_box::find(moov, trak.body, trak.end, &[b"mdia", b"minf", b"stbl"])?;
        let said = iso_box::atoms(moov, stbl.body, stbl.end).filter(|atom| [*b"sgpd", *b"sbgp"].contains(&atom.kind));
        Some(said.flat_map(|atom| moov[atom.at..atom.end].to_vec()).collect::<Vec<_>>()).filter(|said| !said.is_empty())
    }

    fn header_length(moov: &[u8], start: usize, end: usize, kind: &[u8; 4]) -> u64 {
        length(moov, &iso_box::find(moov, start, end, &[kind]).expect("the header")).expect("its length")
    }

    // The fixtures' movie is the sink writer's own: 12 pictures at 24 and
    // half a second of 44.1 kHz sound, its movie scale the sound's rate.
    // The list it gets is the one ffmpeg wrote into `tone.m4a`, but for how
    // long it plays — said in each movie's own scale.
    #[test]
    fn the_sink_writer_s_movie_gets_the_list_ffmpeg_writes() {
        let movie = fixture("tone_with_video.mp4");
        let before = moov_of(&movie);
        let after = marked(before, 44100, 1024, 21000).expect("it is marked");
        let (pictures, sound) = (tracks(&after)[0], tracks(&after)[1]);
        let said = list(&after, &sound).expect("the sound's list");
        let ffmpeg = fixture("tone.m4a");
        let ffmpeg_moov = moov_of(&ffmpeg);
        let ffmpeg_said = list(ffmpeg_moov, &tracks(ffmpeg_moov)[0]).expect("ffmpeg's list");
        assert_eq!(said[..8], ffmpeg_said[..8], "its version and its one edit");
        assert_eq!(said[8..12], 21000u32.to_be_bytes(), "how long it plays, in the movie's scale");
        assert_eq!(said[12..], ffmpeg_said[12..], "1,024 in, at the media's own speed");
        assert_eq!(said[12..16], 1024u32.to_be_bytes());
        assert_eq!(list(&after, &pictures), None, "the pictures get none");
        let kinds: Vec<_> = iso_box::atoms(&after, sound.body, sound.end).map(|atom| atom.kind).collect();
        assert_eq!(kinds, [*b"tkhd", *b"edts", *b"mdia"], "where ffmpeg puts it");
    }

    // The group it gets is the one ffmpeg wrote into `tone.m4a` byte for
    // byte, but for how many samples it counts — each movie's own.
    #[test]
    fn the_sink_writer_s_movie_gets_the_roll_group_ffmpeg_writes() {
        let movie = fixture("tone_with_video.mp4");
        let after = marked(moov_of(&movie), 44100, 1024, 21000).expect("it is marked");
        let (pictures, sound) = (tracks(&after)[0], tracks(&after)[1]);
        let said = group(&after, &sound).expect("the sound's group");
        let ffmpeg = fixture("tone.m4a");
        let ffmpeg_moov = moov_of(&ffmpeg);
        let ffmpeg_track = tracks(ffmpeg_moov)[0];
        let ffmpeg_said = group(ffmpeg_moov, &ffmpeg_track).expect("ffmpeg's group");
        let count_of = |moov: &[u8], trak: &Atom| {
            samples(moov, &iso_box::find(moov, trak.body, trak.end, &[b"mdia", b"minf", b"stbl", b"stsz"]).unwrap())
        };
        assert_eq!((said.len(), ffmpeg_said.len()), (54, 54));
        assert_eq!(said[..46], ffmpeg_said[..46], "one group, one sample back");
        assert_eq!(said[50..], ffmpeg_said[50..], "and the samples are of it");
        assert_eq!(Some(u32::from_be_bytes(said[46..50].try_into().unwrap())), count_of(&after, &sound));
        assert_eq!(Some(u32::from_be_bytes(ffmpeg_said[46..50].try_into().unwrap())), count_of(ffmpeg_moov, &ffmpeg_track));
        assert_eq!(group(&after, &pictures), None, "the pictures get none");
        let last = iso_box::find(&after, sound.body, sound.end, &[b"mdia", b"minf", b"stbl"])
            .and_then(|stbl| iso_box::atoms(&after, stbl.body, stbl.end).last());
        assert_eq!(last.map(|atom| (atom.kind, atom.end)), Some((*b"sbgp", sound.end)), "where ffmpeg puts it");
    }

    // Every box still ends where the one after it starts, and nothing but
    // the list, the group, the sizes that hold them and two lengths is new.
    #[test]
    fn a_marked_movie_is_the_same_movie_with_the_list_and_the_group_in_it() {
        let movie = fixture("tone_with_video.mp4");
        let before = moov_of(&movie);
        let after = marked(before, 44100, 1024, 21000).expect("it is marked");
        let whole = iso_box::atom(&after, 0, after.len()).expect("a movie box");
        assert_eq!((whole.end, after.len()), (before.len() + 36 + 54, before.len() + 36 + 54));
        let (was, is) = (tracks(before), tracks(&after));
        assert_eq!(is.len(), 2);
        assert_eq!(after[is[0].at..is[0].end], before[was[0].at..was[0].end], "the pictures' track, byte for byte");
        assert_eq!((is[1].at, is[1].end), (was[1].at, was[1].end + 36 + 54));
        assert_eq!(after[is[1].end..], before[was[1].end..], "what follows the sound's track");
        let tkhd = iso_box::find(&after, is[1].body, is[1].end, &[b"tkhd"]).expect("its header");
        let changed: Vec<_> = (0..tkhd.end).filter(|&at| after[at] != before[at]).collect();
        let mvhd = iso_box::find(&after, whole.body, whole.end, &[b"mvhd"]).expect("the movie's header");
        let fields = [0..4, length_field(&after, &mvhd).unwrap(), is[1].at..is[1].at + 4, length_field(&after, &tkhd).unwrap()];
        assert!(changed.iter().all(|at| fields.iter().any(|field| field.contains(at))), "{changed:?} in {fields:?}");
        assert!(!changed.is_empty());
        // The sound's media: what it was, and the group after it, in the
        // three boxes that end where the track does.
        let mut media = before[tkhd.end..was[1].end].to_vec();
        let group = group(&after, &is[1]).expect("its group");
        for path in [&[b"mdia"][..], &[b"mdia", b"minf"], &[b"mdia", b"minf", b"stbl"]] {
            let holds = iso_box::find(before, was[1].body, was[1].end, path).expect("a box the group is in");
            assert_eq!(holds.end, was[1].end, "the sink writer lays it last");
            let at = holds.at - tkhd.end;
            let size = (holds.end - holds.at + group.len()) as u32;
            media[at..at + 4].copy_from_slice(&size.to_be_bytes());
        }
        media.extend_from_slice(&group);
        assert_eq!(after[tkhd.end + 36..is[1].end], media);
    }

    // A track with a list is as long as its edits, and a movie as its
    // longest track: the pictures' 22,049 ticks where the sound plays
    // fewer, the sound's where it plays more.
    #[test]
    fn the_track_and_the_movie_are_as_long_as_the_list_says() {
        let movie = fixture("tone_with_video.mp4");
        let before = moov_of(&movie);
        for (kept, movie_length) in [(21000, 22049), (22050, 22050), (30000, 30000)] {
            let after = marked(before, 44100, 1024, kept).expect("it is marked");
            let whole = iso_box::atom(&after, 0, after.len()).unwrap();
            let sound = tracks(&after)[1];
            assert_eq!(header_length(&after, sound.body, sound.end, b"tkhd"), kept as u64, "the sound's track");
            assert_eq!(header_length(&after, whole.body, whole.end, b"mvhd"), movie_length, "the movie, {kept} kept");
        }
    }

    // What is not the sink writer's movie is left alone: ffmpeg's, whose
    // sound has its list; a movie box with no sound in it.
    #[test]
    fn a_movie_that_is_not_the_sink_writer_s_is_not_marked() {
        let ffmpeg = fixture("tone.m4a");
        assert_eq!(marked(moov_of(&ffmpeg), 44100, 1024, 21000), None, "a list is there already");
        let movie = fixture("tone_with_video.mp4");
        let moov = moov_of(&movie);
        let pictures = tracks(moov)[0];
        let mut silent = moov[..pictures.end].to_vec();
        silent[..4].copy_from_slice(&(pictures.end as u32).to_be_bytes());
        assert_eq!(marked(&silent, 44100, 1024, 21000), None, "no sound track");
        let mut grouped = moov.to_vec();
        let sound = tracks(moov)[1];
        let described = iso_box::find(moov, sound.body, sound.end, &[b"mdia", b"minf", b"stbl", b"stts"]).unwrap();
        grouped[described.at + 4..described.at + 8].copy_from_slice(b"sgpd");
        assert_eq!(marked(&grouped, 44100, 1024, 21000), None, "a group of samples is there already");
        assert_eq!(marked(moov, 0, 1024, 21000), None, "no rate to count by");
        assert_eq!(marked(moov, 44100, 1024, -1), None, "fewer frames than none");
    }

    // The file: a movie box that closes it is rewritten where it stood, the
    // rest as it was.
    #[test]
    fn the_file_grows_by_what_is_marked_and_nothing_before_the_movie_box_moves() {
        let movie = fixture("tone_with_video.mp4");
        let laid = TempFile::new("edit-list.mp4", &movie);
        let path = laid.path();
        assert_eq!(mark_the_lead(&path, 44100, 1024, 21000), Some(()));
        let written = std::fs::read(&path).unwrap();
        let moov = iso_box::find(&movie, 0, movie.len(), &[b"moov"]).unwrap();
        assert_eq!(written.len(), movie.len() + 36 + 54);
        assert_eq!(written[..moov.at], movie[..moov.at], "everything before the movie box");
        assert_eq!(written[moov.at..], marked(moov_of(&movie), 44100, 1024, 21000).unwrap()[..]);

        std::fs::write(&path, &movie[..moov.at]).unwrap();
        assert_eq!(mark_the_lead(&path, 44100, 1024, 21000), None, "no movie box at all");
        assert_eq!(std::fs::read(&path).unwrap(), movie[..moov.at], "and the file is as it was");
        std::fs::remove_file(&path).unwrap();
    }

    // AMediaMuxer's: what follows the movie box stays where the sample
    // tables say it is — the marked one goes to the end, and the one before
    // it is free space of the size it was.
    #[test]
    fn a_movie_box_before_the_samples_goes_to_the_end_and_they_stay() {
        let movie = fixture("tone_with_video.mp4");
        let moov = moov_of(&movie);
        let mut early = movie[..24].to_vec();
        let at = early.len();
        early.extend_from_slice(moov);
        let samples = early.len();
        early.extend_from_slice(&[0, 0, 0, 12, b'm', b'd', b'a', b't', 1, 2, 3, 4]);
        let laid = TempFile::new("edit-list-early.mp4", &early);
        let path = laid.path();
        assert_eq!(mark_the_lead(&path, 44100, 1024, 21000), Some(()));
        let written = std::fs::read(&path).unwrap();
        let marked = marked(moov, 44100, 1024, 21000).unwrap();
        assert_eq!(written[early.len()..], marked[..], "the marked one, at the end");
        assert_eq!(written[samples..early.len()], early[samples..], "the samples, where they were");
        assert_eq!(written[..at + 4], early[..at + 4], "the old one's place and its size");
        let boxes: Vec<_> = iso_box::atoms(&written, at, written.len()).map(|atom| atom.kind).collect();
        assert_eq!(boxes, [*b"free", *b"mdat", *b"moov"], "one movie box, and it is the new one");
        assert_eq!(mark_the_lead(&path, 44100, 1024, 21000), None, "told once");
        assert_eq!(std::fs::read(&path).unwrap(), written);
        std::fs::remove_file(&path).unwrap();
    }

    #[test]
    fn a_list_is_said_in_32_bits_where_they_hold_it_and_in_64_where_not() {
        let narrow = edit(48000, 1024);
        let mut want = vec![0, 0, 0, 36];
        want.extend_from_slice(b"edts");
        want.extend_from_slice(&[0, 0, 0, 28]);
        want.extend_from_slice(b"elst");
        want.extend_from_slice(&[0, 0, 0, 0, 0, 0, 0, 1]);
        want.extend_from_slice(&48000u32.to_be_bytes());
        want.extend_from_slice(&1024u32.to_be_bytes());
        want.extend_from_slice(&[0, 1, 0, 0]);
        assert_eq!(narrow, want);
        let long = u64::from(u32::MAX) + 1;
        let wide = edit(long, 1024);
        let mut want = vec![0, 0, 0, 44];
        want.extend_from_slice(b"edts");
        want.extend_from_slice(&[0, 0, 0, 36]);
        want.extend_from_slice(b"elst");
        want.extend_from_slice(&[1, 0, 0, 0, 0, 0, 0, 1]);
        want.extend_from_slice(&long.to_be_bytes());
        want.extend_from_slice(&1024u64.to_be_bytes());
        want.extend_from_slice(&[0, 1, 0, 0]);
        assert_eq!(wide, want);
    }

    #[test]
    fn frames_are_ticks_to_the_nearest() {
        assert_eq!(ticks(48000, 48000, 48000), Some(48000), "the sink writer's scales: a tick is a frame");
        assert_eq!(ticks(22050, 1000, 44100), Some(500), "ffmpeg's movie scale");
        assert_eq!(ticks(22071, 1000, 44100), Some(500));
        assert_eq!(ticks(22073, 1000, 44100), Some(501), "half a tick and over rounds up");
        assert_eq!(ticks(0, 48000, 48000), Some(0));
    }
}
