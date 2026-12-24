//! A ProRes movie's pictures as its movie box lays them: which of the six
//! ProRes kinds its first video track holds, how big a picture is, what its
//! colours are called and which way it turns, and where in the file each
//! picture lies and when it is shown — read off the track's sample table
//! (ISO/IEC 14496-12 8.6–8.7, which QuickTime's tables are).
//!
//! ⚠️The sound decoder reads a sample table too (native/audio
//! `movie_pcm.rs`: chunks, their runs and their offsets). Two readers — a
//! third is the time to make them one.

use media::iso_box::{self, Atom};

use crate::colour::{Colours, UNSPECIFIED};
use crate::decode::{Tail, runs_for};
use crate::movie_box::{self, Timing, entries, rate_of, times, u32_at};

/// The sample entries ProRes is stored under: Proxy, LT, 422, HQ, 4444 and
/// 4444 XQ.
pub(super) const PRORES: [[u8; 4]; 6] = [*b"apco", *b"apcs", *b"apcn", *b"apch", *b"ap4h", *b"ap4x"];

/// One picture: where its bytes are, how many, and when it is shown on the
/// media's clock.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(super) struct Sample {
    pub(super) offset: u64,
    pub(super) size: u32,
    pub(super) time: i64,
}

/// What a ProRes movie's box says of its pictures.
#[derive(Debug, PartialEq)]
pub(super) struct Movie {
    /// Its sample entry, one of [`PRORES`] — what the decoder is told it is.
    pub(super) kind: [u8; 4],
    pub(super) stored: (i32, i32),
    pub(super) colours: Colours,
    /// Clockwise, in degrees: 0, 90, 180 or 270.
    pub(super) rotation: i32,
    /// The media's ticks a second.
    pub(super) scale: u32,
    /// The rate its pictures are shown at ([`rate_of`]); 0/0 where its table
    /// does not say.
    pub(super) rate: (i32, i32),
    /// Where its edit list says its media starts, in media ticks.
    pub(super) start: i64,
    /// How long it runs from there, in media ticks ([`runs_for`]).
    pub(super) length: i64,
    pub(super) samples: Vec<Sample>,
}

impl Movie {
    /// The ProRes movie `moov` describes — None where its first video track
    /// holds something else, or its tables do not add up.
    pub(super) fn of(moov: &[u8]) -> Option<Movie> {
        let whole = iso_box::atom(moov, 0, moov.len())?;
        let trak = movie_box::track(moov, &whole, b"vide")?;
        let stbl = iso_box::find(moov, trak.body, trak.end, &[b"mdia", b"minf", b"stbl"])?;
        let stsd = iso_box::find(moov, stbl.body, stbl.end, &[b"stsd"])?;
        let entry = iso_box::atom(moov, stsd.body + 8, stsd.end)?;
        if !PRORES.contains(&entry.kind) {
            return None;
        }
        let mdhd = iso_box::find(moov, trak.body, trak.end, &[b"mdia", b"mdhd"])?;
        let scale = movie_box::scale(moov, &mdhd)?;
        let table = |kind: &[u8; 4]| iso_box::find(moov, stbl.body, stbl.end, &[kind]);
        let times = times(moov, &table(b"stts")?)?;
        let sizes = sizes(moov, &table(b"stsz")?)?;
        let chunks = match table(b"co64") {
            Some(co64) => offsets(moov, &co64, 8)?,
            None => offsets(moov, &table(b"stco")?, 4)?,
        };
        let samples = laid_out(moov, &table(b"stsc")?, &chunks, &sizes, &times)?;
        let last = samples.last()?;
        let lasts = times.last().map_or(0, |run| run.1);
        let start = movie_box::media_start(moov, &trak).unwrap_or(0);
        // Each stands by itself: the last stored is the last shown, and the
        // table says how long that one lasts.
        let tail = Tail { end: last.time + i64::from(lasts), stored_last: last.time };
        let said = Timing::said(moov).and_then(|timing| timing.lasts(scale.into()));
        Some(Movie {
            kind: entry.kind,
            stored: (i32::from(u16_at(moov, entry.body + 24)?), i32::from(u16_at(moov, entry.body + 26)?)),
            colours: colours_of(moov, &entry),
            rotation: rotation_of(moov, &trak),
            scale,
            rate: rate_of(scale, &times).unwrap_or((0, 0)),
            start,
            length: runs_for(start, tail, None, said),
            samples,
        })
    }
}

fn u16_at(bytes: &[u8], at: usize) -> Option<u16> {
    Some(u16::from_be_bytes(bytes.get(at..at + 2)?.try_into().ok()?))
}

/// Every sample's size: one for all of them where the table says one.
fn sizes(bytes: &[u8], stsz: &Atom) -> Option<Vec<u32>> {
    let every = u32_at(bytes, stsz.body + 4)?;
    if every != 0 {
        let count = u32_at(bytes, stsz.body + 8)? as usize;
        // ⚠️No more than the file could hold, of a table that holds none.
        return (count <= 1 << 24).then(|| vec![every; count]);
    }
    let (_, at) = entries(bytes, stsz, 4, 4)?;
    bytes[at].chunks_exact(4).map(|size| u32_at(size, 0)).collect()
}

/// Where each chunk starts, its offsets `width` bytes each.
fn offsets(bytes: &[u8], table: &Atom, width: usize) -> Option<Vec<u64>> {
    let (_, at) = entries(bytes, table, 0, width)?;
    let mut wide = [0u8; 8];
    bytes[at]
        .chunks_exact(width)
        .map(|offset| {
            wide[8 - width..].copy_from_slice(offset);
            Some(u64::from_be_bytes(wide))
        })
        .collect()
}

/// Each sample at its place: the chunks in order, each holding as many
/// samples as its run of the sample-to-chunk table says, one after
/// another, as many as the size table counts — and each shown when the time
/// table's runs say. None where the tables disagree on the count.
fn laid_out(bytes: &[u8], stsc: &Atom, chunks: &[u64], sizes: &[u32], times: &[(u32, u32)]) -> Option<Vec<Sample>> {
    let (_, at) = entries(bytes, stsc, 0, 12)?;
    let runs: Vec<(usize, usize)> = bytes[at]
        .chunks_exact(12)
        .map(|run| Some((u32_at(run, 0)? as usize, u32_at(run, 4)? as usize)))
        .collect::<Option<_>>()?;
    let timed: u64 = times.iter().map(|run| u64::from(run.0)).sum();
    if timed != sizes.len() as u64 {
        return None;
    }
    let mut stamps = times.iter().flat_map(|&(count, lasts)| std::iter::repeat_n(lasts, count as usize));
    let (mut samples, mut time) = (Vec::with_capacity(sizes.len()), 0i64);
    let (mut left, mut run) = (sizes.iter(), 0);
    for (index, &chunk) in chunks.iter().enumerate() {
        let number = index + 1;
        while runs.get(run + 1).is_some_and(|next| next.0 <= number) {
            run += 1;
        }
        let held = runs.get(run).filter(|run| run.0 <= number)?.1;
        let mut offset = chunk;
        for _ in 0..held {
            let Some(&size) = left.next() else { break };
            samples.push(Sample { offset, size, time });
            offset = offset.checked_add(u64::from(size))?;
            time = time.checked_add(i64::from(stamps.next()?))?;
        }
    }
    (samples.len() == sizes.len()).then_some(samples)
}

/// What the sample entry's `colr` calls its pictures — QuickTime's `nclc`
/// or the ISO's `nclx` (H.273's code points either way) — and studio range:
/// ProRes is coded in it whatever a box says (Apple's ProRes white paper;
/// FFmpeg's decoder says so of every frame).
fn colours_of(bytes: &[u8], entry: &Atom) -> Colours {
    let code = |at: usize| u16_at(bytes, at).and_then(|code| u8::try_from(code).ok()).unwrap_or(UNSPECIFIED);
    let named = iso_box::atoms(bytes, entry.body + 78, entry.end)
        .filter(|atom| &atom.kind == b"colr" && atom.end - atom.body >= 10)
        .find(|colr| matches!(&bytes[colr.body..colr.body + 4], b"nclc" | b"nclx"));
    let Some(colr) = named else { return Colours { range: 0, ..Colours::NONE } };
    Colours { primaries: code(colr.body + 4), transfer: code(colr.body + 6), matrix: code(colr.body + 8), range: 0 }
}

/// The quarter turn the track header's matrix asks for, clockwise — its
/// first row's angle, as players read it: 0 where it is not a quarter turn.
fn rotation_of(bytes: &[u8], trak: &Atom) -> i32 {
    let Some(tkhd) = iso_box::find(bytes, trak.body, trak.end, &[b"tkhd"]) else { return 0 };
    let matrix = tkhd.body + if bytes.get(tkhd.body) == Some(&1) { 52 } else { 40 };
    let fixed = |at: usize| u32_at(bytes, matrix + at * 4).map(|word| word as i32);
    match (fixed(0), fixed(1)) {
        (Some(0), Some(0x0001_0000)) => 90,
        (Some(-0x0001_0000), Some(0)) => 180,
        (Some(0), Some(-0x0001_0000)) => 270,
        _ => 0,
    }
}
